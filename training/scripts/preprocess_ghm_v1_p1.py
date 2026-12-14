import argparse
import gc
import json
import os
from pathlib import Path

os.environ["ACESTEP_INIT_LLM"] = "false"
os.environ["PYTORCH_MPS_HIGH_WATERMARK_RATIO"] = "0.0"

import torch
from acestep.handler import AceStepHandler
from acestep.training.dataset_builder import DatasetBuilder
from acestep.training.dataset_builder_modules.preprocess_text import build_text_prompt


DEFAULT_GROUPS = [
    "solo_rare",
    "solo_dan_nguyet",
    "nhanhac_dai_nhac",
    "nhanhac_tieu_nhac",
    "hoa_tau_ca_hue",
]
REPO_ROOT = Path(__file__).resolve().parents[2]


def has_leaked_context(target_latents, context_latents, atol=1e-3):
    if not isinstance(target_latents, torch.Tensor) or not isinstance(context_latents, torch.Tensor):
        return False
    if target_latents.dim() != 2 or context_latents.dim() != 2:
        return False
    w = target_latents.shape[-1]
    if context_latents.shape[0] != target_latents.shape[0] or context_latents.shape[-1] < w:
        return False
    if float(target_latents.float().abs().max()) <= atol:
        return False
    return bool(torch.allclose(context_latents[:, :w].float(), target_latents.float(), atol=atol))


def scrub_and_audit_group(tensor_dir: Path, expected_prefix: str, tokenizer, sample_prompt_lengths: dict) -> dict:
    pt_files = sorted(tensor_dir.glob("*.pt"))
    leaked = 0
    nonfinite = 0
    bad_paths = 0
    bad_tags = 0
    missing_metas = 0
    truncated = 0
    over_256 = 0
    max_latent_frames = 0
    max_prompt_tokens = 0
    clean_names = []

    req_tensors = (
        "target_latents",
        "attention_mask",
        "encoder_hidden_states",
        "encoder_attention_mask",
        "context_latents",
    )

    for pt in pt_files:
        data = torch.load(str(pt), map_location="cpu", weights_only=True)
        meta = data.get("metadata") or {}
        fname = Path(str(meta.get("filename") or f"{pt.stem}.wav")).name
        changed = False
        if meta.get("audio_path") != fname:
            meta["audio_path"] = fname
            data["metadata"] = meta
            changed = True
        if changed:
            torch.save(data, str(pt))

        clean_names.append(pt.name)

        for k in req_tensors:
            t = data.get(k)
            if t is None or not torch.isfinite(t).all():
                nonfinite += 1

        tl = data.get("target_latents")
        cl = data.get("context_latents")
        if tl is not None and tl.dim() >= 1:
            max_latent_frames = max(max_latent_frames, int(tl.shape[0]))
        if has_leaked_context(tl, cl) or meta.get("context_source") != "silence" or meta.get("refer_source") != "silence":
            leaked += 1

        ap = str(meta.get("audio_path") or "")
        if "/" in ap or "\\" in ap or not ap.endswith(".wav"):
            bad_paths += 1
        if bool(meta.get("truncated")):
            truncated += 1

        cap = str(meta.get("caption") or "")
        lyr = str(meta.get("lyrics") or "")
        if not cap.startswith(expected_prefix) or lyr.strip() != "[Instrumental]" or not bool(meta.get("is_instrumental")):
            bad_tags += 1

        bpm = meta.get("bpm")
        ks = str(meta.get("keyscale") or "").strip()
        ts = str(meta.get("timesignature") or "").strip()
        if not isinstance(bpm, int) or bpm <= 0 or not ks or ts not in ("2", "4"):
            missing_metas += 1

        plen = int(sample_prompt_lengths.get(pt.stem, 0))
        if plen > max_prompt_tokens:
            max_prompt_tokens = plen
        if plen > 256:
            over_256 += 1

    man_path = tensor_dir / "manifest.json"
    if man_path.is_file():
        man = json.loads(man_path.read_text(encoding="utf-8"))
        man["samples"] = clean_names
        man["num_samples"] = len(clean_names)
        man_path.write_text(json.dumps(man, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")

    return {
        "dir": tensor_dir.name,
        "count": len(pt_files),
        "leaked_context": leaked,
        "nonfinite": nonfinite,
        "bad_paths": bad_paths,
        "truncated": truncated,
        "bad_tags": bad_tags,
        "missing_metas": missing_metas,
        "prompt_over_256": over_256,
        "max_prompt_tokens": max_prompt_tokens,
        "max_latent_frames": max_latent_frames,
    }


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--p1-dir", default=str(REPO_ROOT / "training" / "GHM V1" / "P1"))
    ap.add_argument("--project-root", default=os.path.expanduser("~/ACE-Step-1.5"))
    ap.add_argument("--config-path", default="acestep-v15-base")
    ap.add_argument("--device", default="auto")
    ap.add_argument("--groups", nargs="*", default=DEFAULT_GROUPS)
    args = ap.parse_args()

    p1_root = Path(args.p1_dir).resolve()
    tensors_root = p1_root / "tensors"
    tensors_root.mkdir(parents=True, exist_ok=True)

    dev = args.device
    if dev == "auto":
        dev = "mps" if torch.backends.mps.is_available() else ("cuda" if torch.cuda.is_available() else "cpu")

    handler = AceStepHandler()
    status, ok = handler.initialize_service(
        project_root=os.path.abspath(args.project_root),
        config_path=args.config_path,
        device=dev,
        use_flash_attention=False,
        compile_model=False,
        offload_to_cpu=False,
        offload_dit_to_cpu=False,
        quantization=None,
        use_mlx_dit=False,
    )
    if not ok:
        raise RuntimeError(f"Failed to initialize AceStepHandler: {status}")
    if getattr(handler, "silence_latent", None) is not None:
        handler.silence_latent = handler.silence_latent.to(device=handler.device, dtype=handler.dtype)

    group_reports = []
    total_pts = 0

    for g in args.groups:
        src_dir = p1_root / g
        if not src_dir.is_dir():
            raise FileNotFoundError(f"Missing P1 group dir: {src_dir}")
        out_dir = tensors_root / g
        out_dir.mkdir(parents=True, exist_ok=True)

        builder = DatasetBuilder()
        builder.metadata.name = f"ghm_v1_p1_{g}"
        builder.metadata.custom_tag = ""
        builder.metadata.tag_position = "prepend"
        builder.metadata.all_instrumental = True
        builder.metadata.genre_ratio = 0

        samples, scan_msg = builder.scan_directory(str(src_dir))
        print(f"[{g}] {scan_msg}", flush=True)
        if not samples:
            raise RuntimeError(f"No samples scanned in {src_dir}")

        prompt_lengths = {}
        for s in samples:
            s.id = Path(s.filename).stem
            s.is_instrumental = True
            s.lyrics = "[Instrumental]"
            s.language = "unknown"
            s.custom_tag = ""
            s.labeled = True
            tp = build_text_prompt(s, "prepend", False)
            prompt_lengths[s.id] = len(handler.text_tokenizer(tp, truncation=False).input_ids)

        paths, msg = builder.preprocess_to_tensors(
            handler,
            output_dir=str(out_dir),
            max_duration=240.0,
            preprocess_mode="lokr",
            skip_existing=True,
        )
        print(f"[{g}] {msg}", flush=True)

        exp_prefix = "hue_heritage_solo_instrument," if g.startswith("solo_") else "hue_heritage_nha_nhac,"
        rep = scrub_and_audit_group(out_dir, exp_prefix, handler.text_tokenizer, prompt_lengths)
        group_reports.append(rep)
        total_pts += rep["count"]

        gc.collect()
        if hasattr(torch, "mps") and torch.backends.mps.is_available():
            torch.mps.empty_cache()

    gate_report = {
        "project": "GHM V1",
        "stage": "P1",
        "total": total_pts,
        "all_gates_passed": all(
            r["leaked_context"] == 0
            and r["nonfinite"] == 0
            and r["bad_paths"] == 0
            and r["truncated"] == 0
            and r["bad_tags"] == 0
            and r["missing_metas"] == 0
            and r["prompt_over_256"] == 0
            for r in group_reports
        ),
        "groups": group_reports,
    }
    (tensors_root / "preprocess_gate_report.json").write_text(
        json.dumps(gate_report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8"
    )
    print(json.dumps(gate_report, indent=2, ensure_ascii=False), flush=True)
    if not gate_report["all_gates_passed"]:
        raise RuntimeError("One or more preprocess quality gates failed")


if __name__ == "__main__":
    main()
