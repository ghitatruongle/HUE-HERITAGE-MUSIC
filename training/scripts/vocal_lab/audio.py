import argparse
import hashlib
import json
import os
import sys
from pathlib import Path

import numpy as np
import soundfile as sf
import torch

RATE = 16000
MODEL_SHA = "6d62215f4306e3ca278246188607209f09af3dc77ed4232efdd069798c4ec193"


def arguments():
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", type=Path, required=True)
    parser.add_argument("--rmvpe", type=Path, required=True)
    parser.add_argument("--cache", type=Path, required=True)
    return parser.parse_args()


class Lab:
    def __init__(self, args):
        weights = args.rmvpe / "rmvpe.pt"
        if hashlib.sha256(weights.read_bytes()).hexdigest() != MODEL_SHA:
            raise ValueError("Unexpected RMVPE weights")
        sys.path.insert(0, str(args.rmvpe))
        from rvc_rmvpe import RMVPE
        torch.set_num_threads(4)
        self.model = RMVPE(str(weights), False, False, "cpu")
        self.source = args.source / "lessons"
        self.cache = args.cache
        self.cache.mkdir(exist_ok=True, parents=True)
        items = json.loads((args.source / "lessons.json").read_text())
        self.rows = {f"{item['lesson']}_{item['index']:02d}": item for item in items}
        if len(self.rows) != len(items):
            raise ValueError("Duplicate phrase id")

    def path(self, key, vocal):
        item = self.rows[key]
        suffix = "_vocal" if vocal else ""
        path = self.source / item["lesson"] / f"{item['index']:02d}{suffix}.wav"
        if hashlib.sha256(path.read_bytes()).hexdigest() != item["sha256" + suffix]:
            raise ValueError("Reference checksum mismatch")
        return path

    def samples(self, key, vocal=True):
        samples, rate = sf.read(self.path(key, vocal), dtype="float32")
        if rate != RATE or samples.ndim != 1:
            raise ValueError("Expected mono 16 kHz")
        return samples

    @torch.inference_mode()
    def pitch(self, samples):
        signal = np.ascontiguousarray(samples, dtype=np.float32)
        result = self.model.infer_from_audio(signal, thred=0.03)
        if not np.isfinite(result).all():
            raise ValueError("Invalid pitch")
        return np.asarray(result, dtype=np.float32)

    def reference(self, key):
        digest = self.rows[key]["sha256_vocal"]
        path = self.cache / f"{digest}-rmvpe-v1.npy"
        if not path.exists():
            samples = self.samples(key)
            temporary = path.with_suffix(f".{os.getpid()}.npy")
            np.save(temporary, self.pitch(samples))
            temporary.replace(path)
        return np.load(path, allow_pickle=False)
