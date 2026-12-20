from __future__ import annotations

import json
from pathlib import Path
from typing import Optional
import re

from ..config import settings

WEIGHT_FILES = ("lokr_weights.safetensors", "lokr_weights_ema.safetensors", "adapter_model.safetensors")
GHM_V1_PREVIEW_NAME = "ghm_v1_preview"
GHM_V1_NAME = "ghm_v1"
SAFE_META_KEYS = (
    "display_name",
    "version",
    "architecture",
    "base_model",
    "sha256",
    "recommended_strength",
    "triggers",
)


def lora_root() -> Path:
    d = settings.models_dir / "lora"
    return d if d.exists() else settings.models_dir


def _find_weight(directory: Path) -> Optional[Path]:
    if not directory.exists():
        return None
    if directory.is_file() and directory.name in WEIGHT_FILES:
        return directory
    for wf in WEIGHT_FILES:
        cand = directory / wf
        if cand.is_file():
            return cand
    for sub in ("final", "winner"):
        for wf in WEIGHT_FILES:
            cand = directory / sub / wf
            if cand.is_file():
                return cand
    epoch_dirs = []
    try:
        for child in directory.iterdir():
            if child.is_dir() and child.name.startswith("epoch"):
                m = re.search(r"epoch[_-]?(\d+)", child.name)
                num = int(m.group(1)) if m else 0
                epoch_dirs.append((num, child))
    except OSError:
        pass
    for _, ed in sorted(epoch_dirs, key=lambda x: x[0], reverse=True):
        for wf in WEIGHT_FILES:
            cand = ed / wf
            if cand.is_file():
                return cand
    for cand in sorted(directory.glob("**/*.safetensors")):
        if cand.is_file():
            return cand
    return None


def _resolve_in_base(base: Path, candidates: tuple[Path, ...]) -> Optional[Path]:
    for cand in candidates:
        try:
            resolved_cand = cand.resolve()
            if not resolved_cand.is_relative_to(base):
                continue
            w = _find_weight(resolved_cand)
            if w is not None:
                resolved_w = w.resolve()
                if resolved_w.is_file() and resolved_w.is_relative_to(base):
                    return resolved_w
        except (ValueError, OSError):
            continue
    return None


def _ghm_v1_preview_weight() -> Optional[Path]:
    base = settings.models_dir.resolve()
    if not base.exists():
        return None
    return _resolve_in_base(
        base,
        (
            base / GHM_V1_PREVIEW_NAME / "hf_export",
            base / GHM_V1_PREVIEW_NAME / "p3_total" / "p3_total" / "epoch_30",
            base / GHM_V1_PREVIEW_NAME,
        ),
    )


def _ghm_v1_weight() -> Optional[Path]:
    base = settings.models_dir.resolve()
    if not base.exists():
        return None
    return _resolve_in_base(
        base,
        (
            base / GHM_V1_NAME / "hf_export",
            base / GHM_V1_NAME / "winner",
            base / GHM_V1_NAME / "p3_total",
            base / GHM_V1_NAME / "p2_vocal",
            base / GHM_V1_NAME / "p1_instrumental",
            base / GHM_V1_NAME,
        ),
    )


def _read_model_meta(weight_path: Optional[Path]) -> dict:
    if weight_path is None:
        return {}
    base = settings.models_dir.resolve()
    for folder in (weight_path.parent, weight_path.parent.parent):
        meta_path = folder / "model_info.json"
        try:
            resolved_meta = meta_path.resolve()
            if not resolved_meta.is_relative_to(base) or not resolved_meta.is_file():
                continue
            raw = json.loads(resolved_meta.read_text(encoding="utf-8"))
            if not isinstance(raw, dict):
                continue
            return {k: raw[k] for k in SAFE_META_KEYS if k in raw and raw[k] not in (None, "")}
        except (OSError, ValueError, TypeError):
            continue
    return {}


def _adapter_entry(name: str, weight: Optional[Path]) -> dict:
    entry = {"name": name, "ready": weight is not None}
    meta = _read_model_meta(weight)
    if meta:
        entry.update(meta)
    return entry


def list_adapters():
    out = []
    seen = set()
    root = lora_root()
    if root.exists():
        for sub in sorted(root.iterdir()):
            if not sub.is_dir():
                continue
            w = _find_weight(sub)
            out.append(_adapter_entry(sub.name, w))
            seen.add(sub.name)
    if GHM_V1_NAME not in seen:
        w_v1 = _ghm_v1_weight()
        if w_v1 is not None:
            out.append(_adapter_entry(GHM_V1_NAME, w_v1))
            seen.add(GHM_V1_NAME)
    if GHM_V1_PREVIEW_NAME not in seen:
        w_preview = _ghm_v1_preview_weight()
        if w_preview is not None:
            out.append(_adapter_entry(GHM_V1_PREVIEW_NAME, w_preview))
            seen.add(GHM_V1_PREVIEW_NAME)
    return out


def resolve(name: str):
    if not name:
        return None
    cleaned = name.strip()
    if not cleaned or cleaned in (".", "..") or "\0" in cleaned or ".." in cleaned:
        return None
    root = lora_root().resolve()
    try:
        target = (root / cleaned).resolve()
        if target == root or not target.is_relative_to(root):
            return None
    except (ValueError, OSError):
        return None
    if cleaned == GHM_V1_NAME and root == settings.models_dir.resolve():
        w_v1 = _ghm_v1_weight()
        if w_v1 is not None:
            return str(w_v1)
    if cleaned == GHM_V1_PREVIEW_NAME and root == settings.models_dir.resolve():
        w_preview = _ghm_v1_preview_weight()
        if w_preview is not None:
            return str(w_preview)
    if target.is_file() and target.suffix == ".safetensors" and target.exists():
        return str(target)
    if target.is_dir():
        w = _find_weight(target)
        if w and w.is_file():
            return str(w)
    if cleaned == GHM_V1_NAME:
        w_v1 = _ghm_v1_weight()
        if w_v1 is not None:
            return str(w_v1)
    if cleaned == GHM_V1_PREVIEW_NAME:
        w_preview = _ghm_v1_preview_weight()
        if w_preview is not None:
            return str(w_preview)
    return None
