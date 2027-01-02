import argparse
import hashlib
import json
import os
import sys
from pathlib import Path

import numpy as np
import torch
from scipy.signal import resample_poly

from extract_vocal_s3_m0 import load_encoder, pitch_service
from vocal_s3_variants import FRAMES, RATE, alignment, melody, variants


def encode(model, audio, device):
    batch = torch.tensor(np.stack(audio), device=device)
    norm = (batch - batch.mean(1, keepdim=True)) / torch.sqrt(batch.var(1, unbiased=False, keepdim=True) + 1e-7)
    frames = model(norm, output_hidden_states=True).hidden_states[6].cpu().numpy()
    return np.stack([part.mean(1) for part in np.array_split(frames, FRAMES, axis=1)], axis=1)


def extract(voice, model, rmvpe, device, index):
    length = min(len(voice), 6 * RATE)
    start = max(range(0, len(voice) - length + 1, RATE // 4),
                key=lambda t: np.mean(voice[t:t+length] ** 2))
    ref = voice[start:start+length]
    ref16 = resample_poly(ref, 2, 3)
    ref_pitch = melody(rmvpe.infer_from_audio(ref16))
    rng = np.random.default_rng(11000 + index)
    rate = (0.85, 1.0, 1.15)[index % 3]
    takes, position, shift, delta = variants(ref, ref_pitch, rng, rate)
    samples = [ref16] + [resample_poly(t, 2, 3) for t in takes]
    f0 = np.stack([ref_pitch] + [melody(rmvpe.infer_from_audio(t)) for t in samples[1:]])
    yin = np.stack([melody(pitch_service.estimate_f0(t, 16000)[1]) for t in samples])
    features = np.concatenate([encode(model, [ref], device), encode(model, takes, device)])
    centers = np.stack([alignment(f0[0], p) for p in f0[1:]])
    if not np.isfinite(features).all() or not np.isfinite(centers).all():
        raise ValueError("Invalid features")
    return dict(features=features, f0=f0, yin=yin, centers=centers, position=position,
                shift=shift, delta=delta, rate=rate, offset=start / RATE, seconds=length / RATE)


@torch.inference_mode()
def run(args):
    os.umask(0o077)
    torch.set_num_threads(4)
    sys.path.insert(0, str(args.rmvpe))
    from rvc_rmvpe import RMVPE
    teacher = RMVPE(str(args.rmvpe / "rmvpe.pt"), False, False, "cpu")
    model = load_encoder(args.mert, args.device)
    source = args.root / "a10/voices"
    work = args.root / "a11"
    cache = work / "cache"
    cache.mkdir(parents=True, exist_ok=True)
    rows = json.loads((source / "index.json").read_text())
    splits = json.loads((args.root / "splits/a07_exploratory_splits.json").read_text())
    plan = splits["scenarios"]["S3_all_vocal_23_groups"]
    assert not any(plan["overlap_counts"].values())
    groups = sorted({row["group"] for row in rows})
    assert len(groups) == 23
    buckets = {"train": [], "dev": [], "exploratory_holdout": []}
    for index, row in enumerate(rows):
        assert row["group"] in plan["splits"][row["split"]]["recording_group_ids"]
        path = source / row["file"]
        digest = hashlib.sha256(path.read_bytes() + Path(__file__).read_bytes() + str(index).encode()).hexdigest()
        target = cache / f"{digest}.npz"
        if not target.exists():
            result = extract(np.load(path), model, teacher, args.device, index)
            temp = target.with_suffix(".tmp.npz")
            np.savez(temp, **result)
            temp.replace(target)
        with np.load(target) as sample:
            buckets[row["split"]].append(dict(sample, group=groups.index(row["group"]), index=index))
        if (index + 1) % 20 == 0:
            print("Processed", index + 1, flush=True)
    for split, items in buckets.items():
        arrays = {key: np.stack([item[key] for item in items]) for key in items[0]}
        np.savez(work / f"{split}.npz", **arrays)
        print(split, len(items), len(set(arrays["group"])))


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--root", type=Path, default=Path("datasets/ghm_vocal_v1_preview"))
    parser.add_argument("--rmvpe", type=Path, required=True)
    parser.add_argument("--mert", type=Path, required=True)
    parser.add_argument("--device", default="cpu")
    run(parser.parse_args())
