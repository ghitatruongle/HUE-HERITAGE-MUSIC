import hashlib
import json
import os
import time
from copy import deepcopy
from pathlib import Path

import numpy as np
import torch
import torch.distributed as dist
from torch import nn
from torch.nn import functional as F
from torch.nn.parallel import DistributedDataParallel

os.environ["CUBLAS_WORKSPACE_CONFIG"] = ":4096:8"
os.environ["NCCL_P2P_DISABLE"] = "1"
os.environ["NCCL_IB_DISABLE"] = "1"
SEEDS = (73, 149)
EPOCHS = 24
BATCH = 2


def make_pairs(data):
    reference, shifted, alternate = torch.from_numpy(data["x"]).unbind(1)
    index = torch.from_numpy(data["altered"]).long()
    assert reference.shape == (len(index), 4, 768)
    assert torch.isfinite(torch.from_numpy(data["x"])).all()
    changed = shifted.clone()
    rows = torch.arange(len(index))
    changed[rows, index] = alternate[rows, index]
    differences = torch.stack([shifted - reference, changed - reference], dim=1)
    centered = differences - differences.mean(dim=2, keepdim=True)
    return centered.abs(), index


def evaluate(head, x, labels, groups):
    head.eval()
    with torch.no_grad():
        scores = head(x).squeeze(-1)
        peaks = scores.amax(-1)
        gap = peaks[:, 1] - peaks[:, 0]
        rank = (gap > 0).float() + 0.5 * (gap == 0).float()
        located = (scores[:, 1].argmax(-1) == labels).float()
        by_group = [rank[groups == g].mean() for g in groups.unique()]
        return dict(rank=float(rank.mean()), localization=float(located.mean()),
                    group_rank=float(torch.stack(by_group).mean()), margin=float(gap.mean()))


def save_state(state, path):
    temporary = path.with_suffix(".tmp")
    torch.save(state, temporary)
    temporary.replace(path)


def make_head():
    return nn.Sequential(nn.Linear(768, 32), nn.GELU(), nn.Linear(32, 1))


def normalization(features, train):
    return features[train].mean((0, 1, 2)), features[train].std((0, 1, 2)).clamp_min(1e-5)


def fit(features, positions, groups, train, device, seed, out, digest,
        head_factory=make_head, stats=normalization, learning_rate=3e-4):
    rank = dist.get_rank() if dist.is_initialized() else 0
    workers = dist.get_world_size() if dist.is_initialized() else 1
    torch.manual_seed(seed)
    head = head_factory().to(device)
    model = DistributedDataParallel(head, broadcast_buffers=False) if workers > 1 else head
    ema = deepcopy(head).requires_grad_(False)
    optimizer = torch.optim.AdamW([p for p in head.parameters() if p.requires_grad], lr=learning_rate)
    warm = torch.optim.lr_scheduler.LinearLR(optimizer, start_factor=0.2, total_iters=3)
    cosine = torch.optim.lr_scheduler.CosineAnnealingLR(optimizer, T_max=EPOCHS-3)
    schedule = torch.optim.lr_scheduler.SequentialLR(optimizer, [warm, cosine], milestones=[3])
    scaler = torch.amp.GradScaler("cuda", enabled=device.type == "cuda")
    mu, sigma = stats(features, train)
    x = ((features - mu) / sigma).to(device)
    labels = positions.to(device)
    train_ids = torch.where(train)[0]
    dev_ids = torch.where(~train)[0].to(device)
    best = None
    start = 0
    last = out / f"last-{seed}.pt"
    if last.exists():
        state = torch.load(last, map_location="cpu", weights_only=True)
        if state["digest"] != digest:
            raise ValueError("Checkpoint belongs to a different input")
        head.load_state_dict(state["head"])
        ema.load_state_dict(state.get("ema", state["head"]))
        optimizer.load_state_dict(state["optimizer"])
        schedule.load_state_dict(state["scheduler"])
        scaler.load_state_dict(state["scaler"])
        torch.set_rng_state(state["rng"])
        if device.type == "cuda" and state["cuda_rng"] is not None:
            torch.cuda.set_rng_state(state["cuda_rng"])
        start, best = state["epoch"], state["best"]
    if workers > 1:
        dist.barrier()
    for epoch in range(start, EPOCHS):
        if best is not None and epoch - best["epoch"] >= 6:
            break
        model.train()
        if device.type == "cuda":
            torch.cuda.manual_seed(seed + epoch * workers + rank)
        order = train_ids[torch.randperm(len(train_ids))].to(device)
        if workers > 1:
            dist.broadcast(order, src=0)
        for batch in order.split(BATCH):
            ids = batch[rank::workers] if len(batch) >= workers else batch
            optimizer.zero_grad(set_to_none=True)
            with torch.autocast(device.type, dtype=torch.float16, enabled=device.type == "cuda"):
                scores = model(x[ids]).squeeze(-1)
                targets = torch.zeros_like(scores)
                targets[torch.arange(len(ids), device=device), 1, labels[ids]] = 1
                local = F.cross_entropy(scores[:, 1], labels[ids])
                detect = F.binary_cross_entropy_with_logits(scores, targets)
                peak = scores.amax(-1)
                ranking_loss = F.softplus(peak[:, 0] - peak[:, 1]).mean()
                loss = local + detect + ranking_loss
            if not torch.isfinite(loss):
                raise ValueError("Invalid loss")
            scaler.scale(loss).backward()
            scaler.step(optimizer)
            scaler.update()
            with torch.no_grad():
                for average, current in zip(ema.parameters(), head.parameters()):
                    if current.requires_grad:
                        average.lerp_(current, 0.01)
        schedule.step()
        metrics = evaluate(head, x[dev_ids], labels[dev_ids], groups.to(device)[dev_ids])
        quality = (metrics["group_rank"] + metrics["localization"]) / 2
        if workers > 1:
            shared_quality = torch.tensor(quality, device=device, dtype=torch.float64)
            dist.broadcast(shared_quality, src=0)
            quality = shared_quality.item()
        if best is None or quality > best["quality"]:
            best = dict(epoch=epoch+1, quality=quality, **metrics)
            if rank == 0:
                save_state(dict(head=head.state_dict(), ema=ema.state_dict(), mean=mu, std=sigma,
                                digest=digest, seed=seed, best=best), out / f"best-{seed}.pt")
        if rank != 0:
            continue
        state = dict(head=head.state_dict(), ema=ema.state_dict(), optimizer=optimizer.state_dict(),
                     scheduler=schedule.state_dict(), scaler=scaler.state_dict(),
                     epoch=epoch+1, best=best, digest=digest, rng=torch.get_rng_state(),
                     cuda_rng=torch.cuda.get_rng_state() if device.type == "cuda" else None)
        save_state(state, last)
        if (epoch + 1) % 5 == 0:
            save_state(state, out / f"epoch-{epoch+1}-{seed}.pt")
    return best


def train_model(path, out, device, *, pairs=make_pairs, head_factory=make_head,
                stats=normalization, task="synthetic feature substitution only", name="m0"):
    started = time.monotonic()
    rank = dist.get_rank() if dist.is_initialized() else 0
    torch.set_num_threads(2)
    torch.use_deterministic_algorithms(True)
    digest = hashlib.sha256(path.read_bytes()).hexdigest()
    out.mkdir(exist_ok=True, parents=True)
    with np.load(path, allow_pickle=False) as data:
        features, labels = pairs(data)
        groups = torch.from_numpy(data["group"])
        train = torch.from_numpy(data["train"])
    train_groups, dev_groups = set(groups[train].tolist()), set(groups[~train].tolist())
    assert len(train_groups) == 14 and len(dev_groups) == 5 and train_groups.isdisjoint(dev_groups)
    report = dict(task=task, digest=digest,
                  torch_version=str(torch.__version__), gpu=torch.cuda.get_device_name(0) if device.type == "cuda" else "cpu",
                  train=int(train.sum()), dev=int((~train).sum()), results={})
    for seed in SEEDS:
        metrics = fit(features, labels, groups, train, device, seed, out, digest, head_factory, stats)
        report["results"][str(seed)] = metrics
        if rank == 0:
            print(seed, metrics, flush=True)
    report["seconds"] = time.monotonic() - started
    peak = torch.cuda.max_memory_allocated(device) if device.type == "cuda" else 0
    report["peak_bytes"] = peak
    if dist.is_initialized():
        report["workers"] = dist.get_world_size()
        memory = torch.tensor([peak], device=device)
        peaks = [torch.zeros_like(memory) for _ in range(report["workers"])]
        dist.all_gather(peaks, memory)
        report["worker_peak_bytes"] = [item.item() for item in peaks]
    if rank == 0:
        (out / f"{name}_report.json").write_text(json.dumps(report, indent=2, allow_nan=False))


if __name__ == "__main__":
    if int(os.environ.get("WORLD_SIZE", 0)) != 2 or torch.cuda.device_count() != 2:
        raise RuntimeError("Launch with torchrun --standalone --nproc-per-node=2 on two T4 GPUs")
    local_rank = int(os.environ["LOCAL_RANK"])
    torch.cuda.set_device(local_rank)
    if "T4" not in torch.cuda.get_device_name(local_rank):
        raise RuntimeError("Both workers require a T4")
    dataset, = Path("/kaggle/input").rglob("s3_m0.npz")
    dist.init_process_group("nccl")
    try:
        train_model(dataset, Path("/kaggle/working"), torch.device("cuda", local_rank))
    finally:
        dist.destroy_process_group()
