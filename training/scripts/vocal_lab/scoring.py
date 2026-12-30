import sys
from pathlib import Path

import librosa
import numpy as np
from scipy.ndimage import median_filter, uniform_filter1d

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "server"))
from app.services import compare_service, freestyle_scorer


def retry(status):
    return {"score": None, "status": status, "anchors": []}


def contour(frequencies):
    hz = np.asarray(frequencies, dtype=float)
    valid = np.flatnonzero((hz >= 55) & (hz <= 1250))
    if len(valid) < 55 or len(valid) < 0.08 * len(hz):
        return None
    pitch = 1200 * np.log2(hz[valid] / 440)
    return valid / 100, median_filter(pitch, size=9, mode="nearest")


def principal_notes(time, pitch):
    spread = np.abs(pitch - median_filter(pitch, 17, mode="nearest"))
    velocity = np.abs(np.gradient(pitch))
    instability = uniform_filter1d(spread + velocity, 13, mode="nearest")
    boundary = np.flatnonzero((np.diff(time) > 0.12) | (np.abs(np.diff(pitch)) > 80)) + 1
    notes = []
    for part in np.split(np.arange(len(pitch)), boundary):
        if len(part) < 12:
            continue
        start = 0
        smooth = median_filter(pitch[part], 11, mode="nearest")
        for end in range(1, len(part) + 1):
            if end < len(part) and abs(smooth[end] - smooth[start]) < 100:
                continue
            segment = part[start:end]
            start = end
            if len(segment) < 12:
                continue
            interior = segment[4:-4]
            cost = instability[interior] + 0.2 * np.abs(interior - np.mean(segment))
            point = int(interior[np.argmin(cost)])
            if instability[point] > 55:
                continue
            if notes and time[point] - time[notes[-1]] < 0.55 and abs(pitch[point] - pitch[notes[-1]]) < 65:
                if instability[point] < instability[notes[-1]]:
                    notes[-1] = point
            else:
                notes.append(point)
    supplementary = []
    for left, right in zip([-1] + notes, notes + [len(time)]):
        if right - left < 72:
            continue
        for window in np.array_split(np.arange(left + 1, right), (right - left) // 60):
            interior = window[12:-12]
            costs = instability[interior] + 0.35 * np.abs(interior - window.mean())
            point = int(interior[np.argmin(costs)])
            if instability[point] < 45 and time[point+5] - time[point-5] < 0.16:
                supplementary.append(point)
    return np.asarray(sorted(notes + supplementary), dtype=int)


def warp(reference, take, speed):
    rt, rc = reference
    ut, uc = take
    count = max(12, min(420, round((len(rc) + speed * len(uc)) / 6)))
    ri = np.linspace(0, len(rt) - 1, count).round().astype(int)
    ui = np.linspace(0, len(ut) - 1, count).round().astype(int)
    left, right = rc[ri], uc[ui]
    residual = right[None, :] - left[:, None]
    shift = np.median(right - left)
    progress = np.linspace(0, 1, count)
    distance = np.abs(progress[:, None] - progress[None, :])
    expected = rt[ri] - rt[ri[0]]
    recorded = (ut[ui] - ut[ui[0]]) * speed
    temporal = np.abs(expected[:, None] - recorded[None, :]) / max(expected[-1], recorded[-1], 0.1)
    prior = 100 * distance + 35 * temporal
    steps = np.asarray([[1, 1], [1, 2], [2, 1]], dtype=np.int32)
    for _ in range(2):
        cost = np.minimum(np.abs(residual - shift), 220) + prior
        cost[distance > 0.25] = np.inf
        _, path = librosa.sequence.dtw(C=cost, step_sizes_sigma=steps,
                                      weights_add=np.array([0., 36., 36.]))
        a, b = path[::-1].T
        shift = np.median(right[b] - left[a])
    return np.interp(np.arange(len(rt)), ri[a], ui[b]).round().astype(int)


def compare(ref_hz, take_hz, speed=1.0):
    if not np.isfinite(speed) or not 0.5 <= speed <= 1.5:
        raise ValueError("Invalid speed")
    reference = contour(ref_hz)
    take = contour(take_hz)
    if reference is None:
        return retry("reference")
    if take is None:
        return retry("weak")
    rt, rc = reference
    ut, uc = take
    points = principal_notes(rt, rc)
    if len(points) < 3:
        return retry("anchors")
    ratio = speed * len(uc) / len(rc)
    if ratio < 0.4 or ratio > 2.6:
        return retry("incomplete")
    if np.std(rc) > 85 and np.std(uc) < 24:
        return retry("flat")
    if compare_service._is_reversed_melody(ref_hz, take_hz):
        return retry("reversed")
    match = warp(reference, take, speed)
    target = match[points]
    ref_values = [float(np.median(rc[max(0, i-5):i+6])) for i in points]
    user_values = []
    last = -1
    for i in target:
        if i <= last:
            user_values.append(None)
        else:
            user_values.append(float(np.median(uc[max(0, i-5):i+6])))
            last = i
    scored = freestyle_scorer.score_freestyle_anchors(ref_values, user_values)
    if scored["score"] is None:
        return retry("anchors")
    anchors = []
    for entry in scored["anchors"]:
        i = entry["ref_index"]
        anchors.append(dict(ref=float(rt[points[i]]), take=float(ut[target[i]]),
                            error=round(entry["err_cents"]), verdict=entry["verdict_code"]))
    return dict(score=scored["score"], status="ok", shift=scored["key_shift_cents"],
                coverage=scored["C"], anchors=anchors)
