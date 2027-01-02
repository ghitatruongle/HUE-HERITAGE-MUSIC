import sys
from pathlib import Path

import librosa
import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "server"))
from app.audio_dsp.vocal_features import FRAMES, alignment, melody

RATE = 24000


def variants(x, pitch, rng, rate):
    coverage = np.isfinite(pitch).reshape(4, -1).sum(1)
    choices = np.flatnonzero(coverage >= 3)
    if not len(choices):
        raise ValueError("Too few voiced frames")
    position = int(rng.choice(choices))
    shift = int(rng.choice([-3, -2, 2, 3]))
    delta = int(rng.choice([-2, -1, 1, 2]))
    tempo = librosa.effects.time_stretch(x, rate=rate) if rate != 1 else x
    base = librosa.effects.pitch_shift(tempo, sr=RATE, n_steps=shift)
    padded = np.pad(tempo, (640, 640), mode="reflect")
    left = len(base) * position // 4
    right = len(base) * (position + 1) // 4
    fade = int(0.04 * RATE)
    mask = np.ones(right - left, dtype=np.float32)
    mask[:fade] = np.sin(np.linspace(0, np.pi / 2, fade)) ** 2
    mask[-fade:] = mask[:fade][::-1]
    takes = []
    for steps in (shift, shift + delta):
        patch = librosa.effects.pitch_shift(padded, sr=RATE, n_steps=steps)[640:640+len(base)]
        changed = base.copy()
        changed[left:right] += mask * (patch[left:right] - base[left:right])
        takes.append(changed)
    assert np.array_equal(takes[0][:left], takes[1][:left])
    assert np.array_equal(takes[0][right:], takes[1][right:])
    assert np.max(np.abs(takes[0] - takes[1])) > 1e-5
    return takes, position, shift, delta
