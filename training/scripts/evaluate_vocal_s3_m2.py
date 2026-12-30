import argparse
import json
from pathlib import Path

import numpy as np
import torch

from evaluate_vocal_s3_m1 import results
from train_vocal_s3_m2 import SEEDS, VocalM2, checksum, prepare_inputs


def validate(args, initial):
    run = json.loads((args.model / "m2_report.json").read_text())
    assert run["gpu"] == "Tesla T4" and run["workers"] == 2 and min(run["worker_peak_bytes"]) > 0
    assert run["digest"] == checksum(args.data / "s3_m2.npz")
    assert run["init_hash"] == checksum(args.data / "m2_init.pt")
    assert sum(run["parameters"].values()) == 24576
    expected = run["digest"] + ":" + run["init_hash"]
    selected = {}
    for path in sorted(args.model.glob("*.pt")):
        state = torch.load(path, map_location="cpu", weights_only=True)
        assert state["digest"] == expected
        seed = int(path.stem.split("-")[-1])
        for label in ("head", "ema"):
            weights = state[label]
            assert all(torch.isfinite(t).all() for t in weights.values())
            assert all(torch.equal(weights["matcher." + key], value)
                       for key, value in initial["initial"][seed]["head"].items())
            for name in ("query", "value"):
                assert weights[name + ".up.weight"].norm() > 0
        if path.stem.startswith("best-"):
            assert state["best"] == run["results"][str(seed)]
            selected[seed] = state["head"]
    assert set(selected) == set(SEEDS)
    assert all((args.model / f"last-{seed}.pt").exists() for seed in SEEDS)
    return run, selected


def scores(model, labels, groups, subsets):
    predicted = model(torch.arange(len(labels))).squeeze(-1)
    assert torch.isfinite(predicted).all()
    peaks, locations = predicted.max(-1)
    gap = (peaks[:, 1] - peaks[:, 0]).numpy()
    return {key: results(gap, locations[:, 1].numpy(), labels, groups, mask)
            for key, mask in subsets.items()}


@torch.inference_mode()
def evaluate(args):
    torch.set_num_threads(4)
    initial = torch.load(args.data / "m2_init.pt", map_location="cpu", weights_only=True)
    run, selected = validate(args, initial)
    print("GPU", run["worker_peak_bytes"], "seconds", run["seconds"], flush=True)
    previous = json.loads((args.reports / "a11/comparison.json").read_text())
    rows = json.loads((args.data.parent / "a10/voices/index.json").read_text())
    train_groups = set(np.load(args.data / "train.npz")["group"])
    seen = set(train_groups)
    for split in ("dev", "exploratory_holdout"):
        with np.load(args.data / f"{split}.npz") as source:
            data = dict(source)
        with np.load(args.data.parent / "a11" / f"{split}.npz") as metadata:
            for key in ("group", "position", "centers"):
                assert np.array_equal(data[key], metadata[key])
            for key in ("index", "rate", "delta"):
                data[key] = metadata[key]
        groups = data["group"]
        assert seen.isdisjoint(groups)
        seen.update(groups)
        fetch = prepare_inputs(data, "cpu")
        labels = data["position"]
        category = np.array([rows[i]["category"] for i in data["index"]])
        subsets = dict(all=np.ones(len(labels), dtype=bool), cahue=category == "cahue_pure",
                       tempo=data["rate"] != 1, same_tempo=data["rate"] == 1,
                       semitone=np.abs(data["delta"]) == 1, tone=np.abs(data["delta"]) == 2)
        for group in np.unique(groups):
            subsets[f"group_{group}"] = groups == group
        subsets["common"] = subsets["all"]
        assert all(entry["n"] == len(labels) for entry in previous[split]["all"].values())
        for seed in SEEDS:
            model = VocalM2(initial, seed, fetch).eval()
            zero = scores(model, labels, groups, subsets)
            for metric in ("rank", "localization"):
                baseline = previous[split]["all"][f"m1-{seed}"][metric]
                assert abs(zero["all"][metric] - baseline) < 1e-5
            model.load_state_dict(selected[seed])
            measured = scores(model, labels, groups, subsets)
            if split == "dev":
                for metric in ("rank", "localization", "group_rank"):
                    assert abs(measured["all"][metric] - run["results"][str(seed)][metric]) < 1e-5
            for key, value in measured.items():
                previous[split][key][f"m2-{seed}"] = value
            print(split, seed, measured["all"], flush=True)
    assert len(seen) == 23
    output = args.reports / "a115"
    output.mkdir(parents=True, exist_ok=True)
    (output / "comparison.json").write_text(json.dumps(previous, indent=2, allow_nan=False))
    (output / "m2_t4_ddp_report.json").write_text(json.dumps(run, indent=2))


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--data", type=Path, default=Path("datasets/ghm_vocal_v1_preview/a115"))
    parser.add_argument("--model", type=Path, default=Path("models/ghm_vocal_v1_preview/a115_t4_ddp"))
    parser.add_argument("--reports", type=Path, default=Path("training/reports/ghm_vocal_v1_preview"))
    evaluate(parser.parse_args())
