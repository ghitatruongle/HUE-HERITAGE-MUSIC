import argparse
import hashlib
import json
import sys
from pathlib import Path

import numpy as np
import torch

from train_vocal_s3_m0 import SEEDS, make_head
from train_vocal_s3_m1 import MelodyMatcher, make_pairs

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "server"))
from app.services.freestyle_scorer import score_freestyle_anchors


def model_input(data):
    f0 = data["f0"]
    level = np.nanmedian(f0, axis=-1, keepdims=True)
    relative = np.nan_to_num((f0 - level) / 100).clip(-24, 24)
    return dict(features=data["features"].astype(np.float16),
                pitch=np.stack((relative, np.isfinite(f0)), axis=-1).astype(np.float32),
                centers=data["centers"], position=data["position"], group=data["group"])


def package(root):
    with np.load(root / "train.npz") as train, np.load(root / "dev.npz") as dev:
        assert set(train["group"]).isdisjoint(dev["group"])
        first, second = model_input(train), model_input(dev)
        data = {key: np.concatenate([first[key], second[key]]) for key in first}
        data["train"] = np.arange(len(data["group"])) < len(first["group"])
        make_pairs(data)
        np.savez_compressed(root / "s3_m1.npz", **data)


def compare_contours(series):
    scores = []
    for take in series[1:]:
        result = score_freestyle_anchors(series[0].tolist(), take.tolist())
        if result["score"] is None:
            return np.nan, np.nan
        scores.append(result["score"])
    errors = np.zeros(4)
    counts = np.zeros(4)
    for anchor in result["anchors"]:
        bin_id = anchor["ref_index"] // 6
        errors[bin_id] += abs(anchor["err_cents"])
        counts[bin_id] += 1
    return scores[0] - scores[1], np.argmax(errors / np.maximum(1, counts))


@torch.inference_mode()
def predict(model, state, inputs):
    model.load_state_dict(state["head"])
    model.eval()
    scores = model((inputs - state["mean"]) / state["std"]).squeeze(-1)
    assert torch.isfinite(scores).all()
    peak, location = scores.max(-1)
    return (peak[:, 1] - peak[:, 0]).numpy(), location[:, 1].numpy()


def results(gap, predicted, target, groups, mask):
    used = mask & np.isfinite(gap)
    if not used.any():
        return dict(n=0)
    correct = (gap > 0).astype(float) + 0.5 * (gap == 0)
    unique = np.unique(groups[used])
    return dict(n=int(used.sum()), ties=int((gap[used] == 0).sum()),
                rank=float(correct[used].mean()),
                localization=float((predicted[used] == target[used]).mean()),
                group_rank=float(np.mean([correct[used & (groups == g)].mean() for g in unique])))


def load_checkpoint(folder, seed, digest):
    state = torch.load(folder / f"best-{seed}.pt", weights_only=True, map_location="cpu")
    assert state["digest"] == digest and state["seed"] == seed
    assert all(torch.isfinite(t).all() for t in state["head"].values())
    return state


def summarize(data, args, index):
    features = torch.from_numpy(data["features"])
    bins = features.reshape(len(features), 3, 4, 6, 768).mean(3)
    diff = bins[:, 1:] - bins[:, :1]
    m0_inputs = (diff - diff.mean(2, keepdim=True)).abs()
    inputs, _ = make_pairs(model_input(data))
    predictions = {}
    for name, key in (("B1-YIN", "yin"), ("B2-RMVPE", "f0")):
        predictions[name] = np.asarray([compare_contours(sample) for sample in data[key]]).T
    for seed in SEEDS:
        for name, factory, folder, batch in [
            ("m0", make_head, args.baseline, m0_inputs),
            ("m1", MelodyMatcher, args.model, inputs),
        ]:
            prefix = "a10" if name == "m0" else "a11"
            path = args.root / prefix / f"s3_{name}.npz"
            state = load_checkpoint(folder, seed, hashlib.sha256(path.read_bytes()).hexdigest())
            predictions[f"{name}-{seed}"] = predict(factory(), state, batch)
    categories = np.array([index[i]["category"] for i in data["index"]])
    masks = dict(all=np.ones(len(features), dtype=bool), cahue=categories == "cahue_pure",
                 tempo=data["rate"] != 1, same_tempo=data["rate"] == 1,
                 semitone=np.abs(data["delta"]) == 1, tone=np.abs(data["delta"]) == 2)
    for group in np.unique(data["group"]):
        masks[f"group_{group}"] = data["group"] == group
    masks["common"] = np.logical_and.reduce([np.isfinite(pair[0]) for pair in predictions.values()])
    report = {}
    for subset, mask in masks.items():
        report[subset] = {name: results(gap, location, data["position"], data["group"], mask)
                          for name, (gap, location) in predictions.items()}
    return report


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--root", type=Path, default=Path("datasets/ghm_vocal_v1_preview"))
    parser.add_argument("--baseline", type=Path, default=Path("models/ghm_vocal_v1_preview/a10_t4_ddp"))
    parser.add_argument("--model", type=Path)
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    if args.model is None:
        package(args.root / "a11")
    else:
        torch.set_num_threads(2)
        index = json.loads((args.root / "a10/voices/index.json").read_text())
        report = {}
        seen = set()
        for split in ("train", "dev", "exploratory_holdout"):
            with np.load(args.root / "a11" / f"{split}.npz") as data:
                assert seen.isdisjoint(data["group"])
                seen.update(data["group"])
                if split != "train":
                    report[split] = summarize(data, args, index)
        assert len(seen) == 23
        args.output.write_text(json.dumps(report, indent=2, allow_nan=False))
