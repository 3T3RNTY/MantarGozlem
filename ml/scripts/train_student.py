"""Distil the teacher (frozen BioCLIP 2 embeddings + trained head) into a mobile student.

The student (MobileNetV4 + linear projection) learns to *reproduce the teacher's 768-d
embedding*, and is scored by the teacher's frozen classifier head. So the student is a drop-in
replacement: the same head, temperature, conformal threshold and retrieval gallery all keep working.

Loss = cosine(student emb, teacher emb)
     + kd_weight * T^2 * KL(teacher probs || student probs)   (both through the frozen head)
     + ce_weight * logit-adjusted CE(student logits, label)

Teacher targets come from the cached embeddings (extract_features.py): no teacher forward
passes during training. --extra adds the deduplicated train-only images of add_extra_data.py.
Checkpoints every epoch; re-running the same command resumes.

Example:
    uv run python scripts/train_student.py --head head_bioclip2_mlp2048
    uv run python scripts/train_student.py --max-steps 200     # throughput check
    uv run python scripts/train_student.py --size 256 --epochs 30 --extra --name student_mnv4m_v1
"""

import argparse
import json
import time

import numpy as np
import pandas as pd
import torch
import torch.nn.functional as F
from timm.utils import ModelEmaV3
from torch.utils.data import DataLoader
from tqdm import tqdm

from mantar.data import (
    IndexedDataset,
    load_manifest,
    load_taxonomy,
    student_transforms,
    to_input,
)
from mantar.metrics import classification_report
from mantar.models import StudentEncoder, load_head
from mantar.paths import CHECKPOINTS, FEATURES, PROCESSED


@torch.no_grad()
def evaluate(student, head, loader, log_prior, tax) -> dict:
    student.eval()
    logits, ys = [], []
    for img, y, _ in tqdm(loader, desc="eval", leave=False):
        with torch.autocast("cuda", dtype=torch.bfloat16):
            emb = student(to_input(img))
        logits.append(head(emb.float())[0].cpu())
        ys.append(y)
    lg = torch.cat(logits).numpy() + log_prior
    return classification_report(
        lg,
        torch.cat(ys).numpy(),
        tax["genus_idx"].to_numpy(),
        tax["family_idx"].to_numpy(),
        tax["poisonous"].to_numpy(dtype=float),
    )


def main() -> None:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawTextHelpFormatter)
    p.add_argument("--head", default="head_bioclip2_mlp2048")
    p.add_argument("--features", default="bioclip2")
    p.add_argument("--arch", default="mobilenetv4_conv_medium.e250_r384_in12k_ft_in1k")
    p.add_argument("--size", type=int, default=224)
    p.add_argument("--epochs", type=int, default=12)
    p.add_argument("--batch-size", type=int, default=192)
    p.add_argument("--lr", type=float, default=2e-3)
    p.add_argument("--wd", type=float, default=0.05)
    p.add_argument("--warmup-epochs", type=float, default=0.5)
    p.add_argument("--kd-weight", type=float, default=1.0)
    p.add_argument("--kd-temp", type=float, default=2.0)
    p.add_argument("--ce-weight", type=float, default=0.5)
    p.add_argument("--ema-decay", type=float, default=0.9998)
    p.add_argument("--val-images", type=int, default=20000, help="val subset per epoch")
    p.add_argument("--workers", type=int, default=4, help="each costs ~2 GB Windows commit")
    p.add_argument("--max-steps", type=int, default=0, help=">0: stop early (benchmark)")
    p.add_argument("--extra", action="store_true", help="add processed/extra_manifest.parquet")
    p.add_argument("--name", default="student_mnv4m")
    p.add_argument("--vram-fraction", type=float, default=0.9, help="cap on the GPU cache")
    args = p.parse_args()
    torch.manual_seed(0)
    torch.backends.cudnn.benchmark = True
    # Over the cap the allocator frees its cache and retries. Without it the cache grows at
    # every evaluation and WDDM silently pages the excess into system RAM (~20x slower).
    torch.cuda.set_per_process_memory_fraction(args.vram_fraction)

    # Teacher: frozen head + cached embeddings (on the GPU, indexed by manifest row).
    head, head_ckpt = load_head(CHECKPOINTS / f"{args.head}.pt")
    head = head.cuda().requires_grad_(False)
    log_prior = head_ckpt["log_prior"]
    feats = np.load(FEATURES / args.features / "feats.npy", mmap_mode="r")

    full = load_manifest()  # "row" indexes the full manifest = rows of feats.npy
    df = full[full["class_idx"] >= 0].rename_axis("row").reset_index()
    tax = load_taxonomy()
    train_df = df[df["split"] == "train"]
    val_df = df[df["split"] == "val"].sample(min(args.val_images, (df["split"] == "val").sum()),
                                              random_state=0)  # fmt: skip
    teacher_emb = torch.from_numpy(np.ascontiguousarray(feats[train_df["row"].to_numpy()]))
    n_rows = len(full)
    if args.extra:
        # Extra images get row numbers after the main manifest (only used inside this script).
        extra = pd.read_parquet(PROCESSED / "extra_manifest.parquet")
        extra_feats = np.load(FEATURES / args.features / "extra_feats.npy")
        keep = extra["keep"].to_numpy()
        extra = extra[keep].assign(row=n_rows + np.arange(keep.sum()))
        n_rows += len(extra)
        train_df = pd.concat([train_df, extra[["row", "path", "class_idx", "genus_idx",
                                               "family_idx"]]], ignore_index=True)  # fmt: skip
        teacher_emb = torch.cat([teacher_emb, torch.from_numpy(extra_feats[keep])])
        print(f"extra: {len(extra)} images")
    teacher_emb = teacher_emb.cuda()
    row_to_pos = torch.full((n_rows,), -1, dtype=torch.long)
    row_to_pos[torch.from_numpy(train_df["row"].to_numpy())] = torch.arange(len(train_df))
    row_to_pos = row_to_pos.cuda()

    student = StudentEncoder(args.arch, out_dim=teacher_emb.shape[1], pretrained=True)
    student = student.cuda().to(memory_format=torch.channels_last)
    # Warm-up: the EMA follows the raw weights closely at first (decay ~0.99 after 1k steps) and
    # averages over a longer window later; without it the EMA is ~untrained for the first epochs.
    ema = ModelEmaV3(student, decay=args.ema_decay, use_warmup=True)
    tf_train, tf_test = student_transforms(args.size)

    train_loader = DataLoader(
        IndexedDataset(train_df, tf_train), args.batch_size, shuffle=True, drop_last=True,
        num_workers=args.workers, persistent_workers=True, prefetch_factor=2,
    )  # fmt: skip
    # Evaluated in the main process: extra worker processes each load the CUDA DLLs, which can
    # exhaust the Windows commit limit at epoch end.
    val_loader = DataLoader(IndexedDataset(val_df, tf_test), args.batch_size, num_workers=0)

    opt = torch.optim.AdamW(student.parameters(), lr=args.lr, weight_decay=args.wd)
    steps_per_epoch = len(train_loader)
    total = args.epochs * steps_per_epoch
    warmup = int(args.warmup_epochs * steps_per_epoch)
    sched = torch.optim.lr_scheduler.LambdaLR(
        opt,
        lambda s: min(1.0, (s + 1) / warmup) * 0.5 * (1 + np.cos(np.pi * min(1.0, s / total))),
    )
    prior = torch.from_numpy(log_prior).cuda()

    ckpt_path = CHECKPOINTS / f"{args.name}_last.pt"
    start_epoch, best, history = 0, -1.0, []
    if ckpt_path.exists() and not args.max_steps:
        ck = torch.load(ckpt_path, map_location="cuda", weights_only=False)
        student.load_state_dict(ck["student"])
        ema.load_state_dict(ck["ema"])
        opt.load_state_dict(ck["opt"])
        sched.load_state_dict(ck["sched"])
        start_epoch, best, history = ck["epoch"] + 1, ck["best"], ck["history"]
        print(f"resumed after epoch {ck['epoch'] + 1}, best val top1 {best:.4f}")

    def save_resume_state(epoch: int, best: float) -> None:
        torch.save(
            {"student": student.state_dict(), "ema": ema.state_dict(), "opt": opt.state_dict(),
             "sched": sched.state_dict(), "epoch": epoch, "best": best, "history": history},
            ckpt_path,
        )  # fmt: skip

    for epoch in range(start_epoch, args.epochs):
        student.train()
        t0, seen = time.perf_counter(), 0
        bar = tqdm(train_loader, desc=f"epoch {epoch + 1}/{args.epochs}")
        for step, (img, y, rows) in enumerate(bar):
            if step == 0:  # time from the first batch (worker start-up takes minutes on Windows)
                t0, seen = time.perf_counter(), 0
            img = to_input(img)
            y = y.cuda(non_blocking=True)
            t_emb = teacher_emb[row_to_pos[rows.cuda(non_blocking=True)]].float()

            with torch.autocast("cuda", dtype=torch.bfloat16):
                s_emb = student(img)
            s_emb = s_emb.float()
            s_logits = head(s_emb)[0]
            with torch.no_grad():
                t_logits = head(t_emb)[0]

            loss_cos = (1 - F.cosine_similarity(s_emb, t_emb, dim=-1)).mean()
            tk = args.kd_temp
            loss_kd = F.kl_div(
                F.log_softmax(s_logits / tk, -1), F.log_softmax(t_logits / tk, -1),
                log_target=True, reduction="batchmean",
            ) * tk**2  # fmt: skip
            loss_ce = F.cross_entropy(s_logits + prior, y)
            loss = loss_cos + args.kd_weight * loss_kd + args.ce_weight * loss_ce

            opt.zero_grad(set_to_none=True)
            loss.backward()
            torch.nn.utils.clip_grad_norm_(student.parameters(), 5.0)
            opt.step()
            sched.step()
            ema.update(student, step=epoch * steps_per_epoch + step)

            seen += len(img)
            if step % 50 == 0:
                bar.set_postfix(
                    cos=f"{loss_cos.item():.3f}", kd=f"{loss_kd.item():.3f}",
                    ce=f"{loss_ce.item():.3f}", ips=f"{seen / (time.perf_counter() - t0):.0f}",
                )  # fmt: skip
            if args.max_steps and step + 1 >= args.max_steps:
                ips = seen / (time.perf_counter() - t0)
                minutes = len(train_df) / ips / 60
                print(f"benchmark: {ips:.0f} img/s -> {minutes:.0f} min/epoch")
                return

        ips = seen / (time.perf_counter() - t0)  # training only, before evaluation
        save_resume_state(epoch, best)  # before evaluation, so a crash there can't lose the epoch
        res = evaluate(ema.module, head, val_loader, log_prior, tax)
        torch.cuda.empty_cache()  # drop the evaluation's blocks before training reuses the cache
        res["epoch"] = epoch + 1
        history.append(res)
        print(" | ".join(f"{k} {v:.4f}" for k, v in res.items() if k != "epoch"))
        gb = torch.cuda.max_memory_reserved() / 2**30
        print(f"epoch {epoch + 1}: {ips:.0f} img/s, peak GPU {gb:.1f} GB")
        torch.cuda.reset_peak_memory_stats()
        if res["top1"] > best:
            best = res["top1"]
            torch.save(
                {"state_dict": ema.module.state_dict(), "arch": args.arch,
                 "out_dim": teacher_emb.shape[1], "size": args.size, "head": args.head, "val": res},
                CHECKPOINTS / f"{args.name}_best.pt",
            )  # fmt: skip
        save_resume_state(epoch, best)
        (CHECKPOINTS / f"{args.name}_history.json").write_text(json.dumps(history, indent=1))
    print(f"done, best val top1 {best:.4f}")


if __name__ == "__main__":
    main()
