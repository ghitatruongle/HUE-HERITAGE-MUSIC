import numpy as np

from . import dtw_aligner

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


def describe(reference, take):
    centers = alignment(reference, take)
    aligned = reference[np.rint(centers).astype(int)]
    voiced = np.isfinite(aligned) & np.isfinite(take)
    direct = take - reference
    if not np.any(voiced) or not np.isfinite(direct).any():
        raise ValueError("Insufficient voiced frames")
    delta = take - aligned
    error = np.nan_to_num(delta - np.nanmedian(delta)) / 100
    raw = np.nan_to_num(direct - np.nanmedian(direct)) / 100
    slope = np.diff(error, prepend=error[0])
    frames = np.stack([abs(error), abs(raw), abs(slope), voiced, np.isfinite(direct)], axis=1)
    blocks = frames.reshape(4, 6, 5)
    return np.concatenate([blocks.mean(1), blocks.max(1), blocks.std(1)], axis=1)
