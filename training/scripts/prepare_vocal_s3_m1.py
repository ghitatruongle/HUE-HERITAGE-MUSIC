import argparse
import hashlib
import json
import os
import sys
from pathlib import Path

import librosa
import numpy as np
import torch
from scipy.signal import resample_poly

from extract_vocal_s3_m0 import load_encoder, pitch_service
from app.audio_dsp import dtw_aligner

RATE = 24000
FRAMES = 24


def melody(f0):
    result = []
    for chunk in np.array_split(np.asarray(f0), FRAMES):
        voiced = chunk[chunk > 0]
        if len(voiced) and len(voiced) >= len(chunk) / 4:
            result.append(1200 * np.log2(np.median(voiced) / 440))
        else:
            result.append(np.nan)
    return np.asarray(result, dtype=np.float32)


def alignment(reference, take):
    def relative_hz(cents):
        return np.nan_to_num(220 * 2 ** ((cents - np.nanmedian(cents)) / 1200))

    path, _ = dtw_aligner.dtw(relative_hz(reference), relative_hz(take))
    centers = np.arange(FRAMES, dtype=np.float32)
    for j in range(FRAMES):
        matches = [i for i, k in path if k == j]
        if matches:
            centers[j] = np.mean(matches)
    return centers


def variants(x, pitch, rng, rate):
    coverage = np.isfinite(pitch).reshape(4, -1).sum(1)
    choices = np.flatnonzero(coverage >= 3)
    if not len(choices):
        raise ValueError("Too few voiced frames")
    position = int(rng.choice(choices))
    shift = int(rng.choice([-3, -2, 2, 3]))
    delta = int(rng.choice([-2, -1, 1, 2]))
    tempo = librosa.effects.time_stretch(x, rate=rate) if rate != 1 else x
    base = librosa.effects.pitch_shift(tempo, sr=RATE, n_steps=shift)
    padded = np.pad(tempo, (640, 640), mode="reflect")
    left = len(base) * position // 4
    right = len(base) * (position + 1) // 4
    fade = int(0.04 * RATE)
    mask = np.ones(right - left, dtype=np.float32)
    mask[:fade] = np.sin(np.linspace(0, np.pi / 2, fade)) ** 2
    mask[-fade:] = mask[:fade][::-1]
    takes = []
    for steps in (shift, shift + delta):
        patch = librosa.effects.pitch_shift(padded, sr=RATE, n_steps=steps)[640:640+len(base)]
        changed = base.copy()
        changed[left:right] += mask * (patch[left:right] - base[left:right])
        takes.append(changed)
    assert np.array_equal(takes[0][:left], takes[1][:left])
    assert np.array_equal(takes[0][right:], takes[1][right:])
    assert np.max(np.abs(takes[0] - takes[1])) > 1e-5
    return takes, position, shift, delta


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
