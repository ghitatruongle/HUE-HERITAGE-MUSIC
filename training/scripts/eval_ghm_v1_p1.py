import argparse
import gc
import json
import os
import shutil
import tempfile

os.environ["PYTORCH_MPS_HIGH_WATERMARK_RATIO"] = "0.0"
os.environ["ACESTEP_INIT_LLM"] = "false"
os.environ["ACESTEP_MLX_VAE_FP16"] = "1"

import soundfile as sf
import torch

from acestep.handler import AceStepHandler
from acestep.inference import GenerationConfig, GenerationParams, generate_music
from acestep.llm_inference import LLMHandler


BASE_DIR = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
DEFAULT_HOLDOUT_DIR = os.path.join(BASE_DIR, "training", "GHM V1", "holdout", "holdout")
DEFAULT_OUT_DIR = os.path.join(BASE_DIR, "storage", "test_outputs", "ghm_v1", "p1_instrumental")
DEFAULT_P1_DIR = os.path.join(BASE_DIR, "models", "ghm_v1", "p1_instrumental", "ghm_v1_p1_instrumental")
DEFAULT_PREVIEW_CKPT = os.path.join(
    BASE_DIR,
    "models",
    "ghm_v1_preview",
    "p3_total",
    "p3_total",
    "epoch_30",
    "lokr_weights_ema.safetensors",
)


def default_model_specs():
    return [
        "none=none",
        f"preview_p3={DEFAULT_PREVIEW_CKPT}",
        f"p1_ep30_ema={os.path.join(DEFAULT_P1_DIR, 'epoch_30', 'lokr_weights_ema.safetensors')}",
        f"p1_ep35_ema={os.path.join(DEFAULT_P1_DIR, 'epoch_35', 'lokr_weights_ema.safetensors')}",
        f"p1_ep40_ema={os.path.join(DEFAULT_P1_DIR, 'epoch_40', 'lokr_weights_ema.safetensors')}",
        f"p1_ep45_ema={os.path.join(DEFAULT_P1_DIR, 'epoch_45', 'lokr_weights_ema.safetensors')}",
    ]


def cleanup_memory(dit=None, unload=False):
    if dit is not None and unload and hasattr(dit, "unload_lora"):
        if getattr(dit, "lora_loaded", False):
            res = dit.unload_lora()
            if isinstance(res, str) and res.strip().startswith("❌"):
                raise RuntimeError(f"Failed to unload LoRA: {res}")
    gc.collect()
    if hasattr(torch, "mps") and torch.backends.mps.is_available():
        torch.mps.empty_cache()
    try:
        import mlx.core as mx
        mx.clear_cache()
    except Exception:
        pass


def parse_model_specs(specs):
    parsed = []
    seen = set()
    for raw in specs:
        if "=" in raw:
            label, path = raw.split("=", 1)
        else:
            label, path = os.path.basename(os.path.normpath(raw)), raw
        label = label.strip()
        path = path.strip()
        if not label:
            raise ValueError(f"Empty model label in spec: {raw!r}")
        if label in seen:
            raise ValueError(f"Duplicate model label: {label}")
        seen.add(label)
        if path.lower() == "none":
            parsed.append((label, None))
        else:
            abs_path = os.path.abspath(os.path.expanduser(path))
            if not os.path.exists(abs_path):
                raise FileNotFoundError(f"Checkpoint path not found for {label}: {abs_path}")
            parsed.append((label, abs_path))
    return parsed


def prepare_lora_dir(label, target_path, tmp_root):
    if target_path is None:
        return None
    if os.path.isdir(target_path):
        src_file = os.path.join(target_path, "lokr_weights.safetensors")
        if not os.path.isfile(src_file):
            raise FileNotFoundError(f"Missing lokr_weights.safetensors inside {target_path}")
        return target_path
    link_dir = os.path.join(tmp_root, label)
    os.makedirs(link_dir, exist_ok=True)
    link_file = os.path.join(link_dir, "lokr_weights.safetensors")
    if os.path.lexists(link_file):
        os.remove(link_file)
    os.symlink(os.path.abspath(target_path), link_file)
    return link_dir


def load_holdout_metadata(holdout_dir, track_ids):
    tracks = {}
    for tid in track_ids:
        json_path = os.path.join(holdout_dir, f"{tid}.json")
        wav_path = os.path.join(holdout_dir, f"{tid}.wav")
        if not os.path.isfile(json_path):
            raise FileNotFoundError(f"Missing holdout json: {json_path}")
        if not os.path.isfile(wav_path):
            raise FileNotFoundError(f"Missing holdout wav: {wav_path}")
        with open(json_path, "r", encoding="utf-8") as f:
            meta = json.load(f)
        tracks[tid] = {"meta": meta, "wav_path": wav_path}
    return tracks


def prepare_refs_60s(tracks, refs_dir, ref_start, duration):
    os.makedirs(refs_dir, exist_ok=True)
    ref_paths = {}
    for tid, info in tracks.items():
        dst = os.path.join(refs_dir, f"{tid}_{int(duration)}s.wav")
        if os.path.isfile(dst) and os.path.getsize(dst) > 50000:
            print(f"  -> [SKIP REF - EXISTS] {dst}", flush=True)
            ref_paths[tid] = dst
            continue
        meta_info = sf.info(info["wav_path"])
        sr = int(meta_info.samplerate)
        start_idx = max(0, int(round(ref_start * sr)))
        frames_needed = int(round(duration * sr))
        if start_idx + frames_needed > meta_info.frames:
            start_idx = max(0, meta_info.frames - frames_needed)
        audio, read_sr = sf.read(
            info["wav_path"],
            start=start_idx,
            frames=frames_needed,
            dtype="float32",
            always_2d=True,
        )
        sf.write(dst, audio, read_sr, subtype="PCM_16", format="WAV")
        print(f"  -> [REF READY] {dst} ({audio.shape[0] / read_sr:.2f}s @ {read_sr}Hz)", flush=True)
        ref_paths[tid] = dst
    return ref_paths


def build_tasks_for_model(idx, label, modes, cover_tracks, t2m_tracks, seeds, out_dir, tracks, ref_paths):
    tasks = []
    if modes in ("cover", "both"):
        for tid in cover_tracks:
            meta = tracks[tid]["meta"]
            sub_dir = os.path.join(out_dir, "cover", tid, label)
            for s_idx, seed in enumerate(seeds, 1):
                dst_wav = os.path.join(sub_dir, f"{idx:02d}_{label}_{tid}_cover_ban{s_idx}.wav")
                tasks.append({
                    "mode": "cover",
                    "track_id": tid,
                    "meta": meta,
                    "ref_audio": ref_paths[tid],
                    "seed_idx": s_idx,
                    "seed": seed,
                    "dst_file": dst_wav,
                })
    if modes in ("text2music", "both"):
        for tid in t2m_tracks:
            meta = tracks[tid]["meta"]
            sub_dir = os.path.join(out_dir, "text2music", tid, label)
            for s_idx, seed in enumerate(seeds, 1):
                dst_wav = os.path.join(sub_dir, f"{idx:02d}_{label}_{tid}_t2m_ban{s_idx}.wav")
                tasks.append({
                    "mode": "text2music",
                    "track_id": tid,
                    "meta": meta,
                    "ref_audio": None,
                    "seed_idx": s_idx,
                    "seed": seed,
                    "dst_file": dst_wav,
                })
    return tasks


def existing_done_file(dst_wav):
    if os.path.isfile(dst_wav) and os.path.getsize(dst_wav) > 50000:
        return dst_wav
    alt_mp3 = os.path.splitext(dst_wav)[0] + ".mp3"
    if os.path.isfile(alt_mp3) and os.path.getsize(alt_mp3) > 10000:
        return alt_mp3
    return None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--models", nargs="+", default=default_model_specs())
    ap.add_argument("--modes", choices=["cover", "text2music", "both"], default="both")
    ap.add_argument("--seeds", nargs="+", type=int, default=[42, 43])
    ap.add_argument("--duration", type=int, default=60)
    ap.add_argument("--ref_start", type=float, default=5.0)
    ap.add_argument("--out", default=DEFAULT_OUT_DIR)
    ap.add_argument("--holdout_dir", default=DEFAULT_HOLDOUT_DIR)
    ap.add_argument("--root", default=os.path.expanduser("~/ACE-Step-1.5"))
    ap.add_argument("--cover_tracks", nargs="+", default=["ho_p1_001", "ho_p1_002", "ho_p1_003", "ho_p1_004"])
    ap.add_argument("--t2m_tracks", nargs="+", default=["ho_p1_001", "ho_p1_004"])
    ap.add_argument("--inference_steps", type=int, default=32)
    ap.add_argument("--sampler_mode", choices=["euler", "heun"], default="euler")
    ap.add_argument("--guidance_scale", type=float, default=4.0)
    ap.add_argument("--cover_strength", type=float, default=0.75)
    ap.add_argument("--cover_noise_strength", type=float, default=0.5)
    ap.add_argument("--dry_run", action="store_true", default=False)
    args = ap.parse_args()

    parsed_models = parse_model_specs(args.models)
    needed_tracks = []
    for tid in (args.cover_tracks if args.modes in ("cover", "both") else []) + (
        args.t2m_tracks if args.modes in ("text2music", "both") else []
    ):
        if tid not in needed_tracks:
            needed_tracks.append(tid)

    tracks = load_holdout_metadata(args.holdout_dir, needed_tracks)
    refs_dir = os.path.join(args.out, f"refs_{args.duration}s")
    ref_paths = {}
    if args.modes in ("cover", "both"):
        ref_paths = prepare_refs_60s(tracks, refs_dir, args.ref_start, args.duration)
    else:
        for tid in needed_tracks:
            ref_paths[tid] = None

    tmp_root = tempfile.mkdtemp(prefix="ghm_v1_eval_")
    dit = None
    try:
        prepared_models = [
            (label, prepare_lora_dir(label, target_path, tmp_root))
            for label, target_path in parsed_models
        ]
        if args.dry_run:
            for idx, (label, lora_dir) in enumerate(prepared_models, 1):
                tasks = build_tasks_for_model(
                    idx,
                    label,
                    args.modes,
                    args.cover_tracks,
                    args.t2m_tracks,
                    args.seeds,
                    args.out,
                    tracks,
                    ref_paths,
                )
                print(f"[DRY RUN MODEL {idx:02d}] {label} -> {lora_dir} ({len(tasks)} tasks)", flush=True)
                for t in tasks:
                    print(f"  {t['mode']} | {t['track_id']} | seed={t['seed']} -> {t['dst_file']}", flush=True)
            return

        os.makedirs(args.out, exist_ok=True)
        cleanup_memory()

        dit = AceStepHandler()
        llm = LLMHandler()
        status, ok = dit.initialize_service(
            project_root=args.root,
            config_path="acestep-v15-base",
            device="mps",
            use_mlx_dit=False,
        )
        print(f"[INIT SERVICE] ok={ok} status={status}", flush=True)
        if not ok:
            raise RuntimeError(f"Failed to initialize AceStepHandler: {status}")
        dit.use_mlx_vae = True
        if getattr(dit, "mlx_vae", None) is not None:
            dit._mlx_compiled_encode_sample = dit.mlx_vae.encode_and_sample
            dit._mlx_compiled_decode = dit.mlx_vae.decode

        total_models = len(prepared_models)
        for idx, (label, lora_dir) in enumerate(prepared_models, 1):
            tasks = build_tasks_for_model(
                idx,
                label,
                args.modes,
                args.cover_tracks,
                args.t2m_tracks,
                args.seeds,
                args.out,
                tracks,
                ref_paths,
            )
            pending = []
            for t in tasks:
                done = existing_done_file(t["dst_file"])
                if done:
                    print(f"  -> [SKIP - EXISTS] {done}", flush=True)
                else:
                    pending.append(t)

            if not pending:
                print(f"[{idx:02d}/{total_models:02d}] ALL EXISTS FOR MODEL: {label}", flush=True)
                continue

            print(f"\n=======================================================", flush=True)
            print(f"[{idx:02d}/{total_models:02d}] MODEL: {label} ({len(pending)} pending)", flush=True)
            print(f"=======================================================", flush=True)

            cleanup_memory(dit, unload=True)
            if lora_dir is not None:
                load_res = dit.load_lora(lora_dir)
                print(f"[MODEL LOAD] {label} -> {load_res}", flush=True)
                if not isinstance(load_res, str) or not load_res.strip().startswith("✅") or not getattr(dit, "lora_loaded", False):
                    raise RuntimeError(f"LoKr adapter failed to load for {label}: {load_res}")
            else:
                print(f"[MODEL LOAD] {label} -> Clean Base Model (none)", flush=True)

            for t in pending:
                meta = t["meta"]
                mode = t["mode"]
                dst_wav = t["dst_file"]
                os.makedirs(os.path.dirname(dst_wav), exist_ok=True)
                dit.mlx_vae_chunk_size = 512 if mode == "cover" else 768
                bpm_val = meta.get("bpm")
                bpm = int(bpm_val) if isinstance(bpm_val, (int, float)) and bpm_val > 0 else None
                print(
                    f"  -> [GENERATE] {label} | {t['track_id']} | {mode} | "
                    f"Ban {t['seed_idx']}/{len(args.seeds)} (seed={t['seed']}) | chunk={dit.mlx_vae_chunk_size}",
                    flush=True,
                )
                params = GenerationParams(
                    caption=meta["caption"],
                    lyrics="[Instrumental]",
                    instrumental=True,
                    vocal_language=str(meta.get("language") or "unknown"),
                    bpm=bpm,
                    keyscale=str(meta.get("keyscale") or ""),
                    timesignature=str(meta.get("timesignature") or ""),
                    duration=args.duration,
                    inference_steps=args.inference_steps,
                    guidance_scale=args.guidance_scale,
                    cfg_interval_start=0.0,
                    cfg_interval_end=1.0,
                    shift=3.0,
                    seed=t["seed"],
                    task_type=mode,
                    src_audio=t["ref_audio"],
                    audio_cover_strength=args.cover_strength,
                    cover_noise_strength=args.cover_noise_strength,
                    sampler_mode=args.sampler_mode,
                    thinking=False,
                )
                saved = False
                for fmt in ("wav", "mp3"):
                    gen_cfg = GenerationConfig(batch_size=1, use_random_seed=False, audio_format=fmt)
                    res = generate_music(dit, llm, params, gen_cfg, save_dir=args.out)
                    audios = getattr(res, "audios", []) or []
                    if audios:
                        src = audios[0].get("path") or audios[0].get("audio_path") or audios[0].get("file")
                        if src and os.path.isfile(src):
                            final_dst = dst_wav if fmt == "wav" else (os.path.splitext(dst_wav)[0] + ".mp3")
                            shutil.move(src, final_dst)
                            print(f"  -> [SUCCESS] {final_dst}", flush=True)
                            saved = True
                            break
                        tensor = audios[0].get("tensor")
                        sample_rate = int(audios[0].get("sample_rate") or 48000)
                        if tensor is not None and fmt == "wav":
                            audio_np = tensor.detach().cpu().float().transpose(0, 1).numpy()
                            sf.write(dst_wav, audio_np, sample_rate, subtype="PCM_16", format="WAV")
                            print(f"  -> [SUCCESS DIRECT WAV] {dst_wav}", flush=True)
                            saved = True
                            break
                    if not saved:
                        print(f"  -> [WARN] audio_format={fmt} failed for {dst_wav}, retrying fallback", flush=True)
                if not saved:
                    raise RuntimeError(f"Generation failed for {dst_wav}")
                cleanup_memory()

            cleanup_memory(dit, unload=True)
    finally:
        cleanup_memory(dit, unload=True)
        shutil.rmtree(tmp_root, ignore_errors=True)

    print("\n[ALL COMPLETED] Finished Holdout evaluation generation.", flush=True)


if __name__ == "__main__":
    main()
