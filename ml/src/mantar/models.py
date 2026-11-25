"""Model definitions shared by training, evaluation and export."""

from pathlib import Path

import open_clip
import torch
import torch.nn.functional as F
from torch import nn

# Frozen backbones used to cache embeddings (name -> open_clip model id).
BACKBONES = {"bioclip2": "hf-hub:imageomics/bioclip-2"}


def load_backbone(name: str) -> tuple[nn.Module, object]:
    """(open_clip model, eval preprocessing transform) for a backbone in BACKBONES."""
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


def load_head(path: Path) -> tuple[HierarchicalHead, dict]:
    """(head in eval mode, full checkpoint dict) from a train_head.py checkpoint."""
    ckpt = torch.load(path, map_location="cpu", weights_only=False)
    head = HierarchicalHead(**ckpt["config"])
    head.load_state_dict(ckpt["state_dict"])
    return head.eval(), ckpt
