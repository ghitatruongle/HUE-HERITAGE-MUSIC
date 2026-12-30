import argparse
import hashlib
import json
import os
from pathlib import Path

import numpy as np
import soundfile as sf
import torch
import yaml
from demucs.apply import apply_model
from demucs.hf import DEFAULT_NAMESPACE, hf_repo_name, load_safetensors_model
from huggingface_hub import hf_hub_download
from scipy.signal import resample_poly


def checked(path, digest):
    if hashlib.sha256(path.read_bytes()).hexdigest() != digest:
        raise ValueError(f"Invalid audio checksum: {path.name}")


def load_separator():
    repo = DEFAULT_NAMESPACE + "/" + hf_repo_name("htdemucs")
    config = hf_hub_download(repo, "htdemucs.yaml", local_files_only=True)
    signature, = yaml.safe_load(Path(config).read_text())["models"]
    weights = hf_hub_download(repo, f"{signature}.safetensors", local_files_only=True)
    return load_safetensors_model(weights).eval()


def windows(audio, rate, separator):
    length = rate * 6
    for part, section in enumerate(np.array_split(audio, 3)):
        starts = np.arange(0, len(section) - length + 1, rate)
        start = max(starts, key=lambda t: np.mean(section[t:t+length] ** 2))
        source = torch.from_numpy(section[start:start+length].T.copy())
        mean = source.mean()
        scale = source.mean(0).std().clamp_min(1e-6)
        estimates = apply_model(separator, ((source - mean) / scale)[None], shifts=0, split=False)
        voice = estimates[0, separator.sources.index("vocals")].mean(0) * scale + mean
        offset = part * (len(audio) // 3) + min(part, len(audio) % 3)
        yield (offset + start) / rate, voice.numpy()


@torch.inference_mode()
def prepare(source, dataset):
    os.umask(0o077)
    torch.set_num_threads(4)
    work = dataset / "a10" / "voices"
    work.mkdir(parents=True, exist_ok=True)
    inventory = json.loads((dataset / "manifests/source_inventory_a07.json").read_text())
    splits = json.loads((dataset / "splits/a07_exploratory_splits.json").read_text())
    scenario = splits["scenarios"]["S3_all_vocal_23_groups"]
    assert not any(scenario["overlap_counts"].values())
    groups = {}
    for name, partition in scenario["splits"].items():
        for group in partition["recording_group_ids"]:
            assert group not in groups
            groups[group] = name
    assert len(groups) == 23
    separator = load_separator()
    rows = []
    for item in inventory["items"]:
        assert item["rights"]["private_kaggle_training"] and item["decision"] == "keep"
        clip = item["item_id"]
        group = item["recording_group_id"]
        if clip.startswith("L"):
            lesson, number = clip.split("_")
            path = source / "lessons" / lesson / (number + "_vocal.wav")
            checked(path, item["sha256_vocal"])
            audio, rate = sf.read(path, dtype="float32")
            segments = [(0, audio)]
        else:
            path = source / "preview" / (clip + ".wav")
            checked(path, item["sha256"])
            audio, rate = sf.read(path, dtype="float32")
            assert rate == separator.samplerate
            segments = windows(audio, rate, separator)
        for index, (start, voice) in enumerate(segments):
            y = resample_poly(voice, 24000, rate)
            assert y.ndim == 1 and np.isfinite(y).all()
            filename = f"{clip}-{index}.npy"
            np.save(work / filename, y)
            rows.append(dict(file=filename, group=group, split=groups[group], start=start,
                             seconds=len(y) / 24000, category=item["genre_category"]))
        if len(rows) % 15 == 0:
            print("Extracted", len(rows), flush=True)
    (work / "index.json").write_text(json.dumps(rows, indent=2))
    print("Windows:", len(rows), "groups:", len({row["group"] for row in rows}))


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("source", type=Path)
    parser.add_argument("--dataset", type=Path, default=Path("datasets/ghm_vocal_v1_preview"))
    args = parser.parse_args()
    prepare(args.source, args.dataset)
