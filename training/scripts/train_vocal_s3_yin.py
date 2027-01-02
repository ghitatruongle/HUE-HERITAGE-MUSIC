import os
from pathlib import Path

import torch
import torch.distributed as dist
from torch import nn

from train_vocal_s3_m0 import train_model


def pairs(data):
    features = torch.from_numpy(data["x"]).float()
    labels = torch.from_numpy(data["position"]).long()
    assert features.shape == (len(labels), 2, 4, 15)
    assert torch.isfinite(features).all() and ((labels >= 0) & (labels < 4)).all()
    return features, labels


def detector():
    return nn.Sequential(nn.Linear(15, 32), nn.GELU(), nn.Linear(32, 16), nn.GELU(), nn.Linear(16, 1))


def train(dataset, output, device):
    train_model(dataset, output, device, pairs=pairs, head_factory=detector,
                task="YIN DTW synthetic local pitch deviation", name="yin")


if __name__ == "__main__":
    if "LOCAL_RANK" in os.environ:
        rank = int(os.environ["LOCAL_RANK"])
        if int(os.environ["WORLD_SIZE"]) != 2 or torch.cuda.device_count() != 2 or "T4" not in torch.cuda.get_device_name(rank):
            raise RuntimeError("Expected two T4 GPUs")
        torch.cuda.set_device(rank)
        dist.init_process_group("nccl")
        try:
            dataset, = Path("/kaggle/input").rglob("s3_yin.npz")
            train(dataset, Path("/kaggle/working"), torch.device("cuda", rank))
        finally:
            dist.destroy_process_group()
    else:
        train(Path("datasets/ghm_vocal_v1_preview/a21/s3_yin.npz"),
              Path("scratch/a21/cpu"), torch.device("cpu"))
