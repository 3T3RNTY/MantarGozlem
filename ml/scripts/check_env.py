"""Sanity-check the training environment: GPU, CUDA, mixed precision, key libraries."""

import importlib
import time

import torch

from mantar.paths import DATA_ROOT, ensure_dirs


def main() -> None:
    print(f"torch {torch.__version__} | CUDA build {torch.version.cuda}")
    assert torch.cuda.is_available(), "CUDA not available - check NVIDIA driver / WSL GPU support"

    props = torch.cuda.get_device_properties(0)
    print(
        f"GPU: {props.name} | {props.total_memory / 2**30:.1f} GiB | SM {props.major}.{props.minor}"
    )
    print(f"bf16 supported: {torch.cuda.is_bf16_supported()}")

    # Quick matmul benchmark in bf16.
    a = torch.randn(4096, 4096, device="cuda", dtype=torch.bfloat16)
    b = torch.randn(4096, 4096, device="cuda", dtype=torch.bfloat16)
    torch.cuda.synchronize()
    t0 = time.perf_counter()
    for _ in range(50):
        a @ b
    torch.cuda.synchronize()
    tflops = 50 * 2 * 4096**3 / (time.perf_counter() - t0) / 1e12
    print(f"bf16 matmul: {tflops:.1f} TFLOPS")

    for mod in ("torchvision", "timm", "open_clip", "peft", "transformers", "ultralytics", "faiss"):
        m = importlib.import_module(mod)
        print(f"{mod:13s} {getattr(m, '__version__', 'ok')}")

    ensure_dirs()
    print(f"data root: {DATA_ROOT}")


if __name__ == "__main__":
    main()
