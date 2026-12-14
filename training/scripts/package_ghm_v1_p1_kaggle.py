import argparse
import json
import shutil
import zipfile
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]

GROUPS = [
    ("solo_rare", "p1_sr_001.pt"),
    ("solo_dan_nguyet", "p1_dn_001.pt"),
    ("nhanhac_dai_nhac", "p1_dai_001_p01.pt"),
    ("nhanhac_tieu_nhac", "p1_tieu_001_p01.pt"),
    ("hoa_tau_ca_hue", "p1_ht_001.pt"),
]

RUNNER_CODE = '''import os
import subprocess
import sys
import zipfile
from pathlib import Path

os.environ["NCCL_P2P_DISABLE"] = "1"
os.environ["NCCL_IB_DISABLE"] = "1"
os.environ["ACESTEP_INIT_LLM"] = "false"

GROUP_ANCHORS = {
    "solo_rare": "p1_sr_001.pt",
    "solo_dan_nguyet": "p1_dn_001.pt",
    "nhanhac_dai_nhac": "p1_dai_001_p01.pt",
    "nhanhac_tieu_nhac": "p1_tieu_001_p01.pt",
    "hoa_tau_ca_hue": "p1_ht_001.pt",
}


def _extract_group_zip(zip_path: str, extract_dir: str, anchor_file: str) -> str:
    os.makedirs(extract_dir, exist_ok=True)
    with zipfile.ZipFile(zip_path, "r") as zf:
        zf.extractall(extract_dir)
    for sr, _, sfiles in os.walk(extract_dir):
        if anchor_file in sfiles:
            return sr
    raise FileNotFoundError(f"Anchor {anchor_file} not found inside {zip_path}")


def find_input_paths():
    runner_path = None
    group_dirs = {}
    for root, _, files in os.walk("/kaggle/input"):
        if "train_kaggle_ddp.py" in files and runner_path is None:
            runner_path = os.path.join(root, "train_kaggle_ddp.py")
        for gname, anchor in GROUP_ANCHORS.items():
            if gname in group_dirs:
                continue
            if anchor in files:
                group_dirs[gname] = root
            elif f"{gname}.zip" in files:
                group_dirs[gname] = _extract_group_zip(
                    os.path.join(root, f"{gname}.zip"),
                    f"/tmp/ghm_v1_p1_data/{gname}",
                    anchor,
                )
    missing = [g for g in GROUP_ANCHORS if g not in group_dirs]
    if not runner_path or missing:
        raise FileNotFoundError(f"Missing inputs: runner={runner_path}, missing_groups={missing}")
    return runner_path, group_dirs


def main():
    subprocess.run(
        [
            sys.executable,
            "-m",
            "pip",
            "install",
            "-q",
            "lycoris-lora",
            "lightning",
            "safetensors",
            "einops",
            "vector-quantize-pytorch",
            "huggingface_hub",
            "transformers>=4.51.0,<5.0",
        ],
        check=True,
    )

    import torch
    from huggingface_hub import snapshot_download

    n_gpus = torch.cuda.device_count()
    gpu_names = [torch.cuda.get_device_name(i) for i in range(n_gpus)]
    print("CUDA devices:", n_gpus, gpu_names, flush=True)

    runner_path, group_dirs = find_input_paths()
    print("Runner:", runner_path, flush=True)
    print("Group dirs:", group_dirs, flush=True)

    ckpt_dir = "/tmp/acestep_workspace/checkpoints/acestep-v15-base"
    os.makedirs(ckpt_dir, exist_ok=True)
    snapshot_download(repo_id="ACE-Step/acestep-v15-base", local_dir=ckpt_dir)

    out_dir = "/kaggle/working/ghm_v1_p1_instrumental"
    tensor_dirs = [group_dirs[g] for g in GROUP_ANCHORS]
    cmd = [
        sys.executable,
        runner_path,
        "--tensor-dir",
        *tensor_dirs,
        "--repeat-dir",
        f"{group_dirs['solo_rare']}:2",
        "--project-root",
        "/tmp/acestep_workspace",
        "--config-path",
        "acestep-v15-base",
        "--output-dir",
        out_dir,
        "--devices",
        str(max(1, n_gpus)),
        "--precision",
        "16-mixed",
        "--target-modules",
        "q_proj,k_proj,v_proj,o_proj,gate_proj,up_proj,down_proj",
        "--linear-dim",
        "64",
        "--linear-alpha",
        "128",
        "--factor",
        "-1",
        "--lr",
        "0.008",
        "--max-epochs",
        "45",
        "--save-every",
        "5",
        "--batch-size",
        "1",
        "--grad-accum",
        "1",
        "--warmup-steps",
        "45",
        "--weight-decay",
        "0.01",
        "--ema-decay",
        "0.99",
        "--cfg-ratio",
        "0.15",
        "--gradient-checkpointing",
        "--seed",
        "42",
    ]
    subprocess.run(cmd, check=True)

    for sf_path in sorted(Path(out_dir).rglob("*.safetensors")):
        print(f"SAVED: {sf_path} ({sf_path.stat().st_size / (1024 * 1024):.2f} MB)", flush=True)

    summary_path = Path(out_dir) / "training_summary.json"
    if summary_path.is_file():
        print(summary_path.read_text(encoding="utf-8"), flush=True)


if __name__ == "__main__":
    main()
'''


def build_notebook(script_text: str) -> dict:
    lines = [line + "\n" for line in script_text.splitlines()]
    return {
        "cells": [
            {
                "cell_type": "code",
                "execution_count": None,
                "metadata": {},
                "outputs": [],
                "source": lines,
            }
        ],
        "metadata": {
            "kernelspec": {
                "display_name": "Python 3",
                "language": "python",
                "name": "python3",
            },
            "language_info": {
                "name": "python",
                "version": "3.10.0",
            },
        },
        "nbformat": 4,
        "nbformat_minor": 5,
    }


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--p1-dir", default=str(REPO_ROOT / "training" / "GHM V1" / "P1"))
    ap.add_argument("--trainer-script", default=str(REPO_ROOT / "training" / "scripts" / "train_kaggle_ddp.py"))
    ap.add_argument("--dataset-slug", default="ghitatruongle/ghm-v1-official-p1-tensors")
    ap.add_argument("--kernel-slug", default="ghitatruongle/ghm-v1-official-p1-instrumental-2xt4-ddp")
    args = ap.parse_args()

    p1_dir = Path(args.p1_dir).resolve()
    tensors_dir = p1_dir / "tensors"
    upload_dir = p1_dir / "kaggle_dataset_upload"
    kernel_dir = p1_dir / "kaggle_kernels" / "p1_instrumental"
    upload_dir.mkdir(parents=True, exist_ok=True)
    kernel_dir.mkdir(parents=True, exist_ok=True)

    gate_file = tensors_dir / "preprocess_gate_report.json"
    if not gate_file.is_file():
        raise FileNotFoundError(f"Missing gate report: {gate_file}")
    gate = json.loads(gate_file.read_text(encoding="utf-8"))
    if not gate.get("all_gates_passed"):
        raise RuntimeError("Preprocess quality gates did not pass")

    shutil.copy2(args.trainer_script, tensors_dir / "train_kaggle_ddp.py")
    shutil.copy2(args.trainer_script, upload_dir / "train_kaggle_ddp.py")
    shutil.copy2(gate_file, upload_dir / "preprocess_gate_report.json")

    zip_stats = {}
    for gname, anchor in GROUPS:
        gdir = tensors_dir / gname
        if not (gdir / anchor).is_file():
            raise FileNotFoundError(f"Missing anchor tensor {anchor} in {gdir}")
        zpath = upload_dir / f"{gname}.zip"
        with zipfile.ZipFile(zpath, "w", compression=zipfile.ZIP_STORED) as zf:
            for f in sorted(gdir.iterdir()):
                if f.is_file() and f.suffix in (".pt", ".json"):
                    zf.write(f, arcname=f"{gname}/{f.name}")
        zip_stats[gname] = {
            "zip_mb": round(zpath.stat().st_size / (1024 * 1024), 2),
            "pt_count": len(list(gdir.glob("*.pt"))),
        }

    ds_meta = {
        "title": "GHM V1 Official P1 Tensors",
        "id": args.dataset_slug,
        "licenses": [{"name": "unknown"}],
        "isPrivate": True,
    }
    (tensors_dir / "dataset-metadata.json").write_text(json.dumps(ds_meta, indent=2) + "\n", encoding="utf-8")
    (upload_dir / "dataset-metadata.json").write_text(json.dumps(ds_meta, indent=2) + "\n", encoding="utf-8")

    (kernel_dir / "run_p1_instrumental.py").write_text(RUNNER_CODE, encoding="utf-8")
    nb = build_notebook(RUNNER_CODE)
    (kernel_dir / "run_p1_instrumental.ipynb").write_text(json.dumps(nb, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")

    kmeta = {
        "id": args.kernel_slug,
        "title": "GHM V1 Official P1 Instrumental (2xT4 DDP)",
        "code_file": "run_p1_instrumental.ipynb",
        "language": "python",
        "kernel_type": "notebook",
        "docker_image_pinning_type": "latest",
        "docker_image": "gcr.io/kaggle-private-byod/python@sha256:fc720c15545eb096a510e1f085b17fc118387a007599424d953a4f327b71cacf",
        "is_private": True,
        "enable_gpu": True,
        "enable_tpu": False,
        "enable_internet": True,
        "keywords": ["gpu"],
        "dataset_sources": [args.dataset_slug],
        "kernel_sources": [],
        "competition_sources": [],
        "model_sources": [],
        "machine_shape": "NvidiaTeslaT4",
    }
    (kernel_dir / "kernel-metadata.json").write_text(json.dumps(kmeta, indent=2) + "\n", encoding="utf-8")

    print(json.dumps({"upload_dir": str(upload_dir), "kernel_dir": str(kernel_dir), "zips": zip_stats}, indent=2))


if __name__ == "__main__":
    main()
