import hashlib
import io
import math
import wave
from array import array

import pytest

from app.services import compare_service


def synthetic_wav(melody, case):
    seq = (220, 247, 277, 330, 294, 247) if melody == 0 else (262, 294, 330, 392, 349, 294)
    length = (16000 if case == 5 else 6000 if case == 6 else 8000)
    buffer = array("h")
    seed = 3
    for k, hz in enumerate(seq):
        phase = 0
        for i in range(length):
            f = hz
            if case == 1 and k % 2:
                f = hz + 32
            if case == 2:
                f = hz * 2
            if case == 3:
                f = seq[(k + 1) % len(seq)]
            if case == 4 and k % 2:
                f += 12
            if case == 10:
                f += int(5 * math.sin(i * math.pi / 1600))
            seed = (seed * 16807) % 2147483647
            phase = (phase + f) % 16000
            angle = phase if case == 10 else i * f % 16000
            sample = int(9000 * math.sin(angle * math.pi / 8000))
            if case == 7 or (case == 9 and k in (1, 3, 4)):
                sample = 0
            if case == 8:
                sample = seed % 18000 - 9000
            if i < (length // 2 if case == 11 and k % 2 else length // 10):
                sample = 0
            buffer.append(sample)
    output = io.BytesIO()
    with wave.open(output, "wb") as wav:
        wav.setparams((1, 2, 16000, 0, "NONE", ""))
        wav.writeframes(buffer.tobytes())
    return output.getvalue()


@pytest.mark.parametrize("melody", [0, 1])
def test_synthetic_phrases(melody):
    ref = synthetic_wav(melody, 0)
    results = []
    for case in range(12):
        data = synthetic_wav(melody, case)
        speed = {5: 0.5, 6: 4 / 3}.get(case, 1)
        try:
            result = compare_service.compare(ref, data, speed=speed)
            score = result["metrics"]["score"]
            assert math.isfinite(score) and 0 <= score <= 100
        except compare_service.CompareEmptyError:
            assert case in (7, 8)
            score = 0
        results.append(score)
        print("tech", melody * 12 + case, hashlib.sha256(data).hexdigest()[:16], score)
    assert results[7] == 0
    assert results[0] > results[1] and results[0] > results[8]
