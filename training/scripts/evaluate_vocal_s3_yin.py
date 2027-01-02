import json
from pathlib import Path

import numpy as np
import torch

from prepare_vocal_s3_yin import describe, pitch
from train_vocal_s3_yin import detector
from vocal_s3_variants import RATE, variants


class Predictor:
    def __init__(self, seed=73):
        folder = Path("models/ghm_vocal_v1_preview/a21/kaggle-v1")
        state = torch.load(folder / f"best-{seed}.pt", map_location="cpu", weights_only=True)
        self.model = detector().eval()
        self.model.load_state_dict(state["head"])
        self.mean = state["mean"]
        self.std = state["std"]

    @torch.inference_mode()
    def predict(self, features):
        x = torch.as_tensor(features, dtype=torch.float32)
        return self.model((x - self.mean) / self.std).squeeze(-1).numpy()


def evaluate():
    root = Path("datasets/ghm_vocal_v1_preview")
    source = root / "a10/voices"
    rows = json.loads((source / "index.json").read_text())
    groups = {r["group"] for r in rows if r["split"] != "exploratory_holdout"}
    predictors = {str(seed): Predictor(seed) for seed in (73, 149)}
    results = []
    for index, row in enumerate(rows):
        if row["split"] != "exploratory_holdout":
            continue
        assert row["group"] not in groups
        voice = np.load(source / row["file"])
        length = min(len(voice), 6 * RATE)
        starts = range(0, len(voice) - length + 1, RATE // 4)
        start = max(starts, key=lambda i: np.mean(voice[i:i+length] ** 2))
        audio = voice[start:start+length]
        ref = pitch(audio)
        rng = np.random.default_rng(11000 + index)
        takes, position, _, _ = variants(audio, ref, rng, (0.85, 1.0, 1.15)[index % 3])
        features = np.stack([describe(ref, pitch(t)) for t in takes])
        scores = {key: model.predict(features) for key, model in predictors.items()}
        scores["yin_mean_direct_error"] = features[:, :, 1]
        results.append({key: [int(s[1].max() > s[0].max()), int(s[1].argmax() == position)]
                        for key, s in scores.items()})
    assert len(results) == 34
    for key in results[0]:
        print(key, np.sum([r[key] for r in results], axis=0))
    (root / "a21/holdout.json").write_text(json.dumps(results))


if __name__ == "__main__":
    evaluate()
