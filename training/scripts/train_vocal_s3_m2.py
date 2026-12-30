import hashlib
import json
import os
import time
from pathlib import Path

import numpy as np
import torch
import torch.distributed as dist
from torch import nn
from torch.nn import functional as F

from train_vocal_s3_m0 import SEEDS, evaluate, fit
from train_vocal_s3_m1 import MelodyMatcher

RANK = 8
ALPHA = 16
LR = 5e-5


def checksum(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def prepare_inputs(data, device):
    lengths = data["lengths"].flatten()
    assert np.all(lengths >= 24) and sum(lengths) == len(data["frames"])
    width = int(lengths.max())
    frames = torch.zeros(len(lengths), width, 768, dtype=torch.float16)
    pool = torch.zeros(len(lengths), 24, width)
    offset = 0
    for i, length in enumerate(lengths):
        frames[i, :length] = torch.from_numpy(data["frames"][offset:offset+length])
        offset += length
        for j, part in enumerate(np.array_split(np.arange(length), 24)):
            pool[i, j, part[0]:part[-1]+1] = 1 / len(part)
    valid = torch.arange(width)[None, :] < torch.from_numpy(lengths)[:, None]
    pitch = torch.from_numpy(data["pitch"]).to(device)
    centers = torch.from_numpy(data["centers"]).unsqueeze(-1).to(device)
    frames = frames.view(-1, 3, width, 768).to(device)
    pool = pool.view(-1, 3, 24, width).to(device)
    valid = valid.view(-1, 3, width).to(device)

    def fetch(ids):
        return (frames[ids].flatten(0, 1).float(), valid[ids].flatten(0, 1),
                pool[ids].flatten(0, 1), pitch[ids], centers[ids])

    return fetch


class Adapter(nn.Module):
    def __init__(self):
        super().__init__()
        self.down = nn.Linear(768, RANK, bias=False)
        self.up = nn.Linear(RANK, 768, bias=False)
        nn.init.zeros_(self.up.weight)

    def forward(self, x):
        return self.up(self.down(F.dropout(x, p=0.05, training=self.training))) * (ALPHA / RANK)


class VocalM2(nn.Module):
    def __init__(self, initial, seed, fetch):
        super().__init__()
        self.fetch = fetch
        self.query = Adapter()
        self.value = Adapter()
        for key, tensor in initial["layer"].items():
            self.register_buffer(key.replace(".", "_"), tensor, persistent=False)
        base = initial["initial"][seed]
        self.matcher = MelodyMatcher()
        self.matcher.load_state_dict(base["head"])
        self.matcher.requires_grad_(False)
        self.register_buffer("mean", base["mean"], persistent=False)
        self.register_buffer("std", base["std"], persistent=False)

    def train(self, mode=True):
        super().train(mode)
        self.matcher.eval()
        return self

    def linear(self, x, name):
        return F.linear(x, getattr(self, name + "_weight"), getattr(self, name + "_bias"))

    def encode(self, frames, valid, pool):
        def heads(x):
            return x.reshape(len(x), x.size(1), 12, 64).transpose(1, 2)

        q = self.linear(frames, "attention_q_proj") + self.query(frames)
        k = self.linear(frames, "attention_k_proj")
        v = self.linear(frames, "attention_v_proj") + self.value(frames)
        scores = (heads(q) * 0.125) @ heads(k).transpose(-1, -2)
        weights = scores.masked_fill(~valid[:, None, None, :], -torch.inf).softmax(-1)
        attended = (weights @ heads(v)).transpose(1, 2).reshape_as(frames)
        residual = frames + self.linear(attended, "attention_out_proj")
        x = F.layer_norm(residual, (768,), self.layer_norm_weight, self.layer_norm_bias)
        hidden = F.gelu(self.linear(x, "feed_forward_intermediate_dense"))
        y = x + self.linear(hidden, "feed_forward_output_dense")
        output = F.layer_norm(y, (768,), self.final_layer_norm_weight, self.final_layer_norm_bias)
        return (pool @ output).reshape(-1, 3, 24, 768)

    def score(self, ids):
        frames, valid, pool, pitch, centers = self.fetch(ids)
        encoded = self.encode(frames, valid, pool)
        streams = torch.cat([encoded, pitch], dim=-1)
        reference = streams[:, :1].expand(-1, 2, -1, -1)
        pairs = torch.cat([reference, streams[:, 1:], centers], dim=-1)
        return self.matcher((pairs - self.mean) / self.std)

    def forward(self, indices):
        ids = indices.flatten().long()
        return torch.cat([self.score(part) for part in ids.split(2)])


def identity_stats(features, train):
    return torch.zeros(1), torch.ones(1)


def run(dataset, init_path, out, device):
    start = time.monotonic()
    torch.set_num_threads(2)
    torch.use_deterministic_algorithms(True)
    initial = torch.load(init_path, map_location="cpu", weights_only=True)
    with np.load(dataset) as source:
        fetch = prepare_inputs(dict(source), device)
        groups = torch.from_numpy(source["group"])
        train = torch.from_numpy(source["train"])
        target = torch.from_numpy(source["position"]).long()
    assert len(set(groups[train].tolist())) == 14 and len(set(groups[~train].tolist())) == 5
    assert set(groups[train].tolist()).isdisjoint(groups[~train].tolist())
    indices = torch.arange(len(groups), dtype=torch.float32)[:, None]
    digest = checksum(dataset)
    init_hash = checksum(init_path)
    out.mkdir(parents=True, exist_ok=True)
    report = dict(gpu=torch.cuda.get_device_name(device), workers=dist.get_world_size(),
                  digest=digest, init_hash=init_hash, torch_version=str(torch.__version__),
                  rank=RANK, alpha=ALPHA, lr=LR, dropout=0.05, train=int(train.sum()),
                  dev=int((~train).sum()), results={}, baseline={})
    for seed in SEEDS:
        def factory():
            return VocalM2(initial, seed, fetch)

        base = factory().to(device)
        report["parameters"] = {name: p.numel() for name, p in base.named_parameters() if p.requires_grad}
        assert sum(report["parameters"].values()) == 24576
        report["baseline"][str(seed)] = evaluate(base, indices[~train].to(device),
                                                 target[~train].to(device), groups[~train].to(device))
        del base
        result = fit(indices, target, groups, train, device, seed, out,
                     digest + ":" + init_hash, factory, identity_stats, LR)
        report["results"][str(seed)] = result
        if dist.get_rank() == 0:
            print(seed, result, flush=True)
    peak = torch.tensor([torch.cuda.max_memory_allocated(device)], device=device)
    peaks = [torch.zeros_like(peak) for _ in range(dist.get_world_size())]
    dist.all_gather(peaks, peak)
    report["worker_peak_bytes"] = [p.item() for p in peaks]
    report["seconds"] = time.monotonic() - start
    if dist.get_rank() == 0:
        (out / "m2_report.json").write_text(json.dumps(report, indent=2, allow_nan=False))


if __name__ == "__main__":
    if int(os.environ.get("WORLD_SIZE", 0)) != 2 or torch.cuda.device_count() != 2:
        raise RuntimeError("Two T4 workers required")
    rank = int(os.environ["LOCAL_RANK"])
    torch.cuda.set_device(rank)
    if "T4" not in torch.cuda.get_device_name(rank):
        raise RuntimeError("Tesla T4 required")
    dataset, = Path("/kaggle/input").rglob("s3_m2.npz")
    dist.init_process_group("nccl")
    try:
        run(dataset, dataset.with_name("m2_init.pt"), Path("/kaggle/working"), torch.device("cuda", rank))
    finally:
        dist.destroy_process_group()
