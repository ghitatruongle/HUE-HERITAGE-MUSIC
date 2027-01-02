import argparse
import hashlib
import os
from pathlib import Path

import numpy as np
import torch

from train_vocal_s3_yin import detector


def export(folder):
    checkpoint = Path("models/ghm_vocal_v1_preview/a21/kaggle-v1/best-73.pt")
    state = torch.load(checkpoint, map_location="cpu", weights_only=True)
    assert state["seed"] == 73 and state["best"]["epoch"] == 14
    network = detector()
    network.load_state_dict(state["head"])
    arrays = {name: value.numpy() for name, value in network.state_dict().items()}
    arrays.update(mean=state["mean"].numpy(), std=state["std"].numpy())
    assert all(np.isfinite(v).all() for v in arrays.values()) and (arrays["std"] > 0).all()
    folder.mkdir(parents=True, exist_ok=True)
    path = folder / "vocal-yin-73-e14.npz"
    with path.open("xb") as output:
        np.savez(output, **arrays)
    print(hashlib.sha256(path.read_bytes()).hexdigest())


if __name__ == "__main__":
    os.umask(0o077)
    parser = argparse.ArgumentParser()
    parser.add_argument("folder", type=Path)
    export(parser.parse_args().folder)
