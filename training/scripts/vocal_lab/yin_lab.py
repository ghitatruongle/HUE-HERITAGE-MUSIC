import json
import os
import sys
from pathlib import Path

import numpy as np
import torch
import uvicorn

from audio import Lab
from serve import create_app

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from evaluate_vocal_s3_yin import Predictor
from vocal_s3_variants import melody
from app.services.vocal_preview_service import extract_pitch
from prepare_vocal_s3_yin import describe


class YinLab(Lab):
    def __init__(self):
        raw = os.environ.get("HHM_A06_DIR", "").strip()
        if not raw:
            raise ValueError("HHM_A06_DIR is required")
        folder = Path(raw)
        self.source = folder / "lessons"
        items = json.loads((folder / "lessons.json").read_text())
        self.rows = {f"{item['lesson']}_{item['index']:02d}": item for item in items}
        self.predictor = Predictor(73)

    def pitch(self, samples):
        return extract_pitch(samples)

    def reference(self, key):
        return self.pitch(self.samples(key))

    def suggest(self, reference, take, duration):
        try:
            features = describe(melody(reference), melody(take))
        except ValueError:
            return "Chưa đủ giọng để AI gợi ý."
        part = int(np.argmax(self.predictor.predict(features)))
        return (f"AI 73 · Nghe lại giây {duration * part / 4:.1f}–{duration * (part + 1) / 4:.1f} "
                "trong bản thu. Đây là vùng nghi lệch nhất, kể cả khi hát đúng. Điểm do YIN + DTW tính.")


if __name__ == "__main__":
    os.umask(0o077)
    torch.set_num_threads(2)
    uvicorn.run(create_app(YinLab()), host="127.0.0.1", port=8100, access_log=False,
                proxy_headers=False, log_level="warning")
