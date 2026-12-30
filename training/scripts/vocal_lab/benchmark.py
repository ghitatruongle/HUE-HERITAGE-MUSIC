import json
import os
from pathlib import Path

import librosa
import numpy as np

from audio import Lab, RATE, arguments


def probes(lab, key):
    item = lab.rows[key]
    path = lab.cache / f"{item['sha256_vocal']}-{item['sha256']}-probes-v1.npz"
    if not path.exists():
        reference = lab.reference(key)
        samples = lab.samples(key)
        transposed = librosa.effects.pitch_shift(samples, sr=RATE, n_steps=3.5)
        slower = librosa.effects.time_stretch(samples, rate=0.75)
        offset = librosa.effects.pitch_shift(samples, sr=RATE, n_steps=2)
        middle = np.array_split(reference, 4)
        part = max((1, 2), key=lambda i: np.count_nonzero(middle[i]))
        begin = len(samples) * part // 4
        end = len(samples) * (part + 1) // 4
        ramp = np.sin(np.linspace(0, np.pi / 2, RATE // 25)) ** 2
        mask = np.ones(end - begin)
        mask[:len(ramp)] = ramp
        mask[-len(ramp):] = ramp[::-1]
        changed = samples.copy()
        changed[begin:end] += (offset[begin:end] - samples[begin:end]) * mask
        temp = path.with_suffix(".tmp.npz")
        np.savez(temp, reference=reference, mix=lab.pitch(lab.samples(key, False)),
                 up350=lab.pitch(transposed), tempo075=lab.pitch(slower),
                 local200=lab.pitch(changed), begin=begin / RATE, end=end / RATE)
        temp.replace(path)
    with np.load(path) as data:
        return dict(data)


def main():
    os.umask(0o077)
    lab = Lab(arguments())
    entries = {}
    for i, key in enumerate(lab.rows, 1):
        entries[key] = probes(lab, key)
        if i % 12 == 0:
            print("Prepared", i, flush=True)
    from scoring import compare
    results = {}
    for key, data in entries.items():
        reference = data["reference"]
        row = {}
        t = np.arange(len(reference)) / 100
        bend = 45 * np.sin(2 * np.pi * 5 * t)
        bend += 110 * np.exp(-((t % 1.3 - 0.65) / 0.06) ** 2)
        data["ornament_f0"] = reference * 2 ** (bend / 1200)
        data["flat_f0"] = np.where(reference > 0, 220.0, 0.0)
        for name in ("reference", "mix", "up350", "tempo075", "local200", "ornament_f0", "flat_f0"):
            result = compare(reference, data[name], 0.75 if name == "tempo075" else 1)
            row[name] = {k: result.get(k) for k in ("score", "status", "shift", "coverage")}
            if name == "local200" and result["score"] is not None:
                worst = max(result["anchors"], key=lambda a: abs(a["error"]))
                row[name]["located"] = bool(abs(worst["error"]) > 65 and
                                            data["begin"] <= worst["ref"] <= data["end"])
        results[key] = row
    out = Path("training/reports/ghm_vocal_v1_preview/a12")
    out.mkdir(parents=True, exist_ok=True)
    (out / "benchmark.json").write_text(json.dumps(results, indent=2, allow_nan=False))


if __name__ == "__main__":
    main()
