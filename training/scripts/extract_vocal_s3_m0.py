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
from transformers import HubertConfig, HubertModel

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "server"))
from app.services import freestyle_scorer, pitch_service


def load_encoder(folder, device):
    weights = folder / "pytorch_model.bin"
    digest = hashlib.sha256(weights.read_bytes()).hexdigest()
    if digest != "a2b8b747f72c06e0595aeae41ae5473f4364938c6b39b2c58be38c48e6bd3fcd":
        raise ValueError("Unexpected MERT checkpoint")
    config = HubertConfig.from_json_file(folder / "config.json")
    assert not config.deepnorm and not config.feature_extractor_cqt
    model = HubertModel(config)
    model.load_state_dict(torch.load(weights, map_location="cpu", weights_only=True))
    return model.eval().requires_grad_(False).to(device)


def pitch_bins(frequencies):
    values = []
    for part in np.array_split(np.asarray(frequencies), 6):
        voiced = part[part > 0]
        if len(voiced) < len(part) * 0.25:
            values.append(np.nan)
        else:
            values.append(1200 * np.log2(np.median(voiced) / 440))
    return np.array(values)


def ranking(pitch, bins, altered):
    reference, even, other = pitch[:, bins]
    changed = even.copy()
    changed[altered] = other[altered]
    scores = [freestyle_scorer.score_freestyle_anchors(reference.tolist(), take.tolist())["score"]
              for take in (even, changed)]
    if None in scores:
        return np.nan
    return float(scores[0] > scores[1]) + 0.5 * (scores[0] == scores[1])


def process(voice, model, rmvpe, seed, device):
    rng = np.random.default_rng(seed)
    length = min(len(voice), 6 * 24000)
    starts = range(0, len(voice) - length + 1, 6000)
    start = max(starts, key=lambda i: np.mean(voice[i:i+length] ** 2))
    x = voice[start:start+length]
    if np.std(x) < 1e-5:
        return None
    steps = int(rng.choice([-2, -1, 1, 2]))
    audio = [x] + [librosa.effects.pitch_shift(x, sr=24000, n_steps=k) for k in (steps, -steps)]
    yin = []
    neural = []
    for clip in audio:
        samples = resample_poly(clip, 2, 3)
        neural.append(pitch_bins(rmvpe.infer_from_audio(samples)))
        yin.append(pitch_bins(pitch_service.estimate_f0(samples, 16000)[1]))
    neural = np.stack(neural)
    valid = np.flatnonzero(np.isfinite(neural).all(axis=0))
    if len(valid) < 4:
        return None
    bins = np.sort(rng.choice(valid, 4, replace=False))
    altered = int(rng.integers(4))
    batch = torch.tensor(np.stack(audio), device=device)
    batch = (batch - batch.mean(1, keepdim=True)) / torch.sqrt(batch.var(1, unbiased=False, keepdim=True) + 1e-7)
    output = model(batch, output_hidden_states=True).hidden_states[6].cpu().numpy()
    features = np.stack([v.mean(1) for v in np.array_split(output, 6, axis=1)], axis=1)
    features = features[:, bins]
    if not np.isfinite(features).all():
        raise ValueError("Non-finite feature")
    return dict(features=features, altered=altered, steps=steps, bins=bins, start=start / 24000,
                b1=ranking(np.stack(yin), bins, altered), b2=ranking(neural, bins, altered))


@torch.inference_mode()
def run(args):
    os.umask(0o077)
    torch.set_num_threads(4)
    sys.path.insert(0, str(args.rmvpe))
    from rvc_rmvpe import RMVPE
    rmvpe = RMVPE(str(args.rmvpe / "rmvpe.pt"), False, False, "cpu")
    model = load_encoder(args.mert, args.device)
    cache = args.work / "m0_cache"
    cache.mkdir(exist_ok=True)
    rows = json.loads((args.work / "voices/index.json").read_text())
    report = []
    vectors = []
    for i, row in enumerate(rows):
        if row["split"] == "exploratory_holdout":
            continue
        path = args.work / "voices" / row["file"]
        key = hashlib.sha256(path.read_bytes() + Path(__file__).read_bytes() + str(i).encode()).hexdigest()
        file = cache / (key + ".npz")
        if not file.exists():
            sample = process(np.load(path), model, rmvpe, 1000 + i, args.device)
            if sample is None:
                continue
            temp = file.with_suffix(".partial.npz")
            np.savez(temp, **sample)
            temp.replace(file)
        with np.load(file) as values:
            vectors.append(values["features"])
            report.append({**row, **{name: values[name].tolist() for name in values.files if name != "features"}})
        if len(report) % 10 == 0:
            print("Usable windows", len(report), flush=True)
    groups = sorted({r["group"] for r in report})
    for split in ("train", "dev"):
        selected = [r for r in report if r["split"] == split]
        print(split, len(selected), len({r["group"] for r in selected}))
    assert len(groups) == 19
    details = args.work / "pilot_samples.json"
    for row in report:
        if not np.isfinite(row["b1"]):
            row["b1"] = None
    details.write_text(json.dumps(report, indent=2, allow_nan=False))
    np.savez_compressed(args.work / "s3_m0.npz", x=np.stack(vectors).astype(np.float32),
                        group=[groups.index(r["group"]) for r in report],
                        train=[r["split"] == "train" for r in report],
                        altered=[r["altered"] for r in report])


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--mert", type=Path, required=True)
    parser.add_argument("--rmvpe", type=Path, required=True)
    parser.add_argument("--work", type=Path, default=Path("datasets/ghm_vocal_v1_preview/a10"))
    parser.add_argument("--device", default="cpu")
    run(parser.parse_args())
