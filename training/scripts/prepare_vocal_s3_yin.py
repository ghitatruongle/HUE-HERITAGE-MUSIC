import json
import os
from pathlib import Path

import numpy as np
from scipy.signal import resample_poly

from vocal_s3_variants import RATE, melody, variants
from app.audio_dsp.vocal_features import describe
from app.services import pitch_service


def pitch(signal):
    samples = resample_poly(signal, 2, 3)
    return melody(pitch_service.estimate_f0(np.pad(samples, 512), 16000, hop=160)[1])


def prepare(root):
    source = root / "a10/voices"
    rows = json.loads((source / "index.json").read_text())
    splits = json.loads((root / "splits/a07_exploratory_splits.json").read_text())
    plan = splits["scenarios"]["S3_all_vocal_23_groups"]
    assert not any(plan["overlap_counts"].values())
    groups = sorted({row["group"] for row in rows})
    pairs = []
    for index, row in enumerate(rows):
        split = row["split"]
        if split not in ("train", "dev"):
            continue
        assert row["group"] in plan["splits"][split]["recording_group_ids"]
        voice = np.load(source / row["file"], allow_pickle=False)
        length = min(len(voice), 6 * RATE)
        starts = range(0, len(voice) - length + 1, RATE // 4)
        start = max(starts, key=lambda i: np.mean(voice[i:i+length] ** 2))
        audio = voice[start:start+length]
        reference = pitch(audio)
        rng = np.random.default_rng(11000 + index)
        takes, position, _, _ = variants(audio, reference, rng, (0.85, 1.0, 1.15)[index % 3])
        features = np.stack([describe(reference, pitch(take)) for take in takes])
        pairs.append((features, position, groups.index(row["group"]), split == "train"))
    x, position, group, train = map(np.asarray, zip(*pairs))
    assert x.shape == (164, 2, 4, 15) and np.isfinite(x).all()
    assert not set(group[train]) & set(group[~train])
    out = root / "a21"
    out.mkdir(exist_ok=True)
    np.savez(out / "tmp.npz", x=x.astype(np.float32), position=position, group=group, train=train)
    (out / "tmp.npz").replace(out / "s3_yin.npz")


if __name__ == "__main__":
    os.umask(0o077)
    prepare(Path("datasets/ghm_vocal_v1_preview"))
