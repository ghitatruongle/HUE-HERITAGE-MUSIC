import hashlib
import json
from pathlib import Path

import numpy as np
import torch

from train_vocal_s3_m0 import SEEDS, evaluate
from train_vocal_s3_yin import detector, pairs


def verify(dataset, folder):
    report = json.loads((folder / "yin_report.json").read_text())
    digest = hashlib.sha256(dataset.read_bytes()).hexdigest()
    assert report["digest"] == digest
    assert report["workers"] == 2 and "T4" in report["gpu"]
    assert min(report["worker_peak_bytes"]) > 0
    with np.load(dataset) as data:
        features, labels = pairs(data)
        dev = torch.from_numpy(~data["train"])
        groups = torch.from_numpy(data["group"])
    assert dev.sum() == report["dev"] == 25
    assert (~dev).sum() == report["train"] == 139
    network = detector()
    for file in folder.glob("*.pt"):
        state = torch.load(file, map_location="cpu", weights_only=True)
        assert state["digest"] == digest
        for key in ("head", "ema"):
            network.load_state_dict(state[key])
            assert all(torch.isfinite(p).all() for p in network.parameters())
    for seed in SEEDS:
        best = torch.load(folder / f"best-{seed}.pt", map_location="cpu", weights_only=True)
        network.load_state_dict(best["head"])
        inputs = (features[dev] - best["mean"]) / best["std"]
        result = evaluate(network, inputs, labels[dev], groups[dev])
        for key in ("rank", "localization", "group_rank"):
            assert abs(result[key] - report["results"][str(seed)][key]) < 1e-5
        print(seed, best["best"]["epoch"], result)


if __name__ == "__main__":
    verify(Path("datasets/ghm_vocal_v1_preview/a21/s3_yin.npz"),
           Path("models/ghm_vocal_v1_preview/a21/kaggle-v1"))
