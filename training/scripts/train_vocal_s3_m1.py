import os
from pathlib import Path

import numpy as np
import torch
import torch.distributed as dist
from torch import nn

from train_vocal_s3_m0 import train_model


def make_pairs(data):
    features = torch.from_numpy(data["features"]).float()
    pitch = torch.from_numpy(data["pitch"]).float()
    centers = torch.from_numpy(data["centers"]).float()
    positions = torch.from_numpy(data["position"]).long()
    assert features.shape == (len(positions), 3, 24, 768)
    assert centers.shape == (len(positions), 2, 24)
    assert pitch.shape == (len(positions), 3, 24, 2)
    assert ((positions >= 0) & (positions < 4)).all()
    streams = torch.cat((features, pitch), dim=-1)
    reference = streams[:, :1].expand(-1, 2, -1, -1)
    pairs = torch.cat((reference, streams[:, 1:], centers.unsqueeze(-1)), dim=-1)
    assert torch.isfinite(pairs).all()
    return pairs, positions


def shared_stats(pairs, train):
    reference, take, _ = pairs[train].split([770, 770, 1], dim=-1)
    frames = torch.cat((reference[:, :1], take), dim=1)[..., :768]
    mean = frames.mean((0, 1, 2))
    scale = frames.std((0, 1, 2)).clamp_min(1e-5)
    mu = torch.cat([mean, torch.zeros(2), mean, torch.zeros(3)])
    sigma = torch.cat([scale, torch.ones(2), scale, torch.ones(3)])
    return mu, sigma


class MelodyMatcher(nn.Module):
    def __init__(self):
        super().__init__()
        self.project = nn.Sequential(nn.Linear(768, 128), nn.LayerNorm(128), nn.GELU())
        self.query = nn.Linear(128, 64)
        self.key = nn.Linear(128, 64)
        self.compare = nn.Sequential(nn.Linear(128, 24), nn.GELU(), nn.Dropout(0.05))
        self.score = nn.Sequential(nn.Linear(30, 32), nn.GELU(), nn.Linear(32, 1))

    def forward(self, pairs):
        reference, take, centers = pairs.flatten(0, 1).split([770, 770, 1], dim=-1)
        ref = self.project(reference[..., :768])
        user = self.project(take[..., :768])
        distance = torch.arange(ref.size(1), device=pairs.device) - centers
        similarity = self.query(user) @ self.key(ref).transpose(1, 2) / 8
        logits = similarity.float() - 0.5 * distance.square()
        attention = logits.masked_fill(distance.abs() > 3, -torch.inf).softmax(-1)
        difference = self.compare((user - attention @ ref).abs())
        ref_pitch, ref_voice = reference[..., 768:].unbind(-1)
        pitch, voice = take[..., 768:].unbind(-1)
        weights = attention * ref_voice.unsqueeze(1)
        confidence = weights.sum(-1)
        aligned = (weights * ref_pitch.unsqueeze(1)).sum(-1) / confidence.clamp_min(1e-5)
        error = (pitch - aligned) * voice * confidence
        direct = (pitch - ref_pitch).abs() * voice * ref_voice
        slope = torch.diff(error, dim=1, prepend=error[:, :1]).abs()
        contour = torch.stack([error.abs(), direct, slope, voice, confidence, error], dim=-1)
        frame_scores = self.score(torch.cat([difference, contour], dim=-1))
        return frame_scores.reshape(len(pairs), 2, 4, 6, 1).mean(3)


def train_m1(path, out, device):
    train_model(path, out, device, pairs=make_pairs, head_factory=MelodyMatcher,
                stats=shared_stats, task="paired waveform pitch alterations", name="m1")


if __name__ == "__main__":
    if int(os.environ.get("WORLD_SIZE", 0)) != 2 or torch.cuda.device_count() != 2:
        raise RuntimeError("Two GPU workers required")
    rank = int(os.environ["LOCAL_RANK"])
    torch.cuda.set_device(rank)
    if "T4" not in torch.cuda.get_device_name(rank):
        raise RuntimeError("Tesla T4 required")
    dataset, = Path("/kaggle/input").rglob("s3_m1.npz")
    dist.init_process_group("nccl")
    try:
        train_m1(dataset, Path("/kaggle/working"), torch.device("cuda", rank))
    finally:
        dist.destroy_process_group()
