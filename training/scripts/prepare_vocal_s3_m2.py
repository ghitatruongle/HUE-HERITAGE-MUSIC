import argparse
import hashlib
import json
import os
from pathlib import Path

import numpy as np
import torch

from evaluate_vocal_s3_m1 import model_input
from prepare_vocal_s3_m1 import RATE, load_encoder, variants


def encode(model, audio, device):
    batch = torch.tensor(np.stack(audio), device=device)
    normalized = (batch - batch.mean(1, keepdim=True)) / torch.sqrt(batch.var(1, unbiased=False, keepdim=True) + 1e-7)
    hidden = model(normalized, output_hidden_states=True).hidden_states
    reference = np.stack([p.mean(1) for p in np.array_split(hidden[6].cpu().numpy(), 24, axis=1)], axis=1)
    return hidden[5].cpu().numpy().astype(np.float16), reference


def regenerate(frame, index, source, inputs, model, device):
    offset = round(inputs["offset"][frame] * RATE)
    duration = round(inputs["seconds"][frame] * RATE)
    ref = np.load(source)[offset:offset + duration]
    takes, position, shift, delta = variants(ref, inputs["f0"][frame, 0],
                                            np.random.default_rng(11000 + index), inputs["rate"][frame])
    assert (position, shift, delta) == tuple(inputs[key][frame] for key in ("position", "shift", "delta"))
    left, ref_check = encode(model, [ref], device)
    right, take_check = encode(model, takes, device)
    error = np.max(np.abs(np.concatenate([ref_check, take_check]) - inputs["features"][frame]))
    if not np.isfinite(error) or error > 0.001:
        raise ValueError(f"Mismatch at input {index}: {error}")
    return dict(frames=np.concatenate([left[0], right[0], right[1]]),
                lengths=[left.shape[1], right.shape[1], right.shape[1]], error=error)


@torch.inference_mode()
def prepare(args):
    os.umask(0o077)
    torch.set_num_threads(4)
    model = load_encoder(args.mert, args.device)
    root = args.root
    work = root / "a115"
    cache = work / "cache"
    cache.mkdir(parents=True, exist_ok=True)
    voices = root / "a10/voices"
    index = json.loads((voices / "index.json").read_text())
    seen = set()
    for split in ("train", "dev", "exploratory_holdout"):
        with np.load(root / "a11" / f"{split}.npz") as file:
            data = dict(file)
        assert seen.isdisjoint(data["group"])
        seen.update(data["group"])
        pairs = model_input(data)
        del pairs["features"]
        samples = []
        for n, uid in enumerate(data["index"]):
            assert index[uid]["split"] == split
            source = voices / index[uid]["file"]
            key = hashlib.sha256(source.read_bytes() + data["features"][n].tobytes() +
                                 Path(__file__).read_bytes()).hexdigest()
            target = cache / f"{uid}-{key}.npz"
            if not target.exists():
                item = regenerate(n, uid, source, data, model, args.device)
                tmp = target.with_suffix(".tmp.npz")
                np.savez(tmp, **item)
                tmp.replace(target)
            with np.load(target) as item:
                samples.append(dict(item))
            if n % 25 == 24:
                print(split, n + 1, flush=True)
        pairs["frames"] = np.concatenate([item["frames"] for item in samples])
        pairs["lengths"] = np.stack([item["lengths"] for item in samples])
        assert np.isfinite(pairs["frames"]).all()
        np.savez(work / f"{split}.npz", **pairs)
        print(split, len(samples), "max error", max(float(item["error"]) for item in samples), flush=True)
    assert len(seen) == 23
    with np.load(work / "train.npz") as train, np.load(work / "dev.npz") as dev:
        combined = {key: np.concatenate([train[key], dev[key]]) for key in train.files}
        combined["train"] = np.arange(len(combined["group"])) < len(train["group"])
    np.savez(work / "s3_m2.npz", **combined)
    weights = torch.load(args.mert / "pytorch_model.bin", map_location="cpu", weights_only=True)
    prefix = "encoder.layers.5."
    layer = {k.removeprefix(prefix): v for k, v in weights.items() if k.startswith(prefix)}
    assert len(layer) == 16
    for projection in ("q_proj", "v_proj"):
        assert layer[f"attention.{projection}.weight"].shape == (768, 768)
    initial = {}
    for seed in (73, 149):
        state = torch.load(args.heads / f"best-{seed}.pt", map_location="cpu", weights_only=True)
        assert state["digest"] == hashlib.sha256((root / "a11/s3_m1.npz").read_bytes()).hexdigest()
        initial[seed] = {key: state[key] for key in ("head", "mean", "std")}
    torch.save(dict(layer=layer, initial=initial), work / "m2_init.pt")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--mert", type=Path, required=True)
    parser.add_argument("--root", type=Path, default=Path("datasets/ghm_vocal_v1_preview"))
    parser.add_argument("--heads", type=Path, default=Path("models/ghm_vocal_v1_preview/a11_t4_ddp"))
    parser.add_argument("--device", default="cpu")
    prepare(parser.parse_args())
