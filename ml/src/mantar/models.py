"""Model definitions shared by training, evaluation and export."""

from pathlib import Path

import timm
import torch
import torch.nn.functional as F
from torch import nn

# Frozen backbones used to cache embeddings (name -> open_clip model id).
BACKBONES = {"bioclip2": "hf-hub:imageomics/bioclip-2"}


def load_backbone(name: str) -> tuple[nn.Module, object]:
    """(open_clip model, eval preprocessing transform) for a backbone in BACKBONES."""
    import open_clip  # not needed (or installed) in the WSL export environment

    model, _, preprocess = open_clip.create_model_and_transforms(BACKBONES[name])
    return model.eval(), preprocess


class HierarchicalHead(nn.Module):
    """Species + genus + family classifier on top of (L2-normalised) embeddings."""

    def __init__(
        self, dim: int, n_species: int, n_genus: int, n_family: int, hidden: int, drop: float
    ):
        super().__init__()
        self.config = dict(
            dim=dim, n_species=n_species, n_genus=n_genus, n_family=n_family,
            hidden=hidden, drop=drop,
        )  # fmt: skip
        if hidden:
            self.trunk = nn.Sequential(nn.Linear(dim, hidden), nn.GELU(), nn.Dropout(drop))
            dim = hidden
        else:
            self.trunk = nn.Dropout(drop)
        self.species = nn.Linear(dim, n_species)
        self.genus = nn.Linear(dim, n_genus)
        self.family = nn.Linear(dim, n_family)

    def forward(self, x: torch.Tensor) -> tuple[torch.Tensor, torch.Tensor, torch.Tensor]:
        h = self.trunk(F.normalize(x, dim=-1))
        return self.species(h), self.genus(h), self.family(h)


class StudentEncoder(nn.Module):
    """Mobile backbone (timm) + linear projection into the teacher's embedding space.

    Input: RGB float in [0, 1], (N, 3, H, W). Mean/std normalisation happens inside the model,
    so the app only has to resize and scale pixels.
    """

    def __init__(self, arch: str, out_dim: int, pretrained: bool = False):
        super().__init__()
        self.backbone = timm.create_model(arch, pretrained=pretrained, num_classes=0)
        self.proj = nn.Linear(self.backbone.head_hidden_size or self.backbone.num_features, out_dim)
        cfg = self.backbone.pretrained_cfg
        self.register_buffer("mean", torch.tensor(cfg["mean"]).view(1, 3, 1, 1))
        self.register_buffer("std", torch.tensor(cfg["std"]).view(1, 3, 1, 1))

    def forward(self, x: torch.Tensor) -> torch.Tensor:
        return self.proj(self.backbone((x - self.mean) / self.std))


def load_head(path: Path) -> tuple[HierarchicalHead, dict]:
    """(head in eval mode, full checkpoint dict) from a train_head.py checkpoint."""
    ckpt = torch.load(path, map_location="cpu", weights_only=False)
    head = HierarchicalHead(**ckpt["config"])
    head.load_state_dict(ckpt["state_dict"])
    return head.eval(), ckpt
