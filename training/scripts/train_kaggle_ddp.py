import argparse
import gc
import json
import math
import os
import random
import time
from contextlib import contextmanager, nullcontext
from dataclasses import dataclass, field
from pathlib import Path
from typing import List

import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F
from lightning.fabric import Fabric
from lycoris import LycorisNetwork, create_lycoris
from safetensors import safe_open
from safetensors.torch import load_file
from torch.optim import AdamW
from torch.optim.lr_scheduler import CosineAnnealingLR, LinearLR, SequentialLR
from torch.utils.data import DataLoader, Dataset
from transformers import AutoModel


PARENT_LOKR_KEYS = (
    "linear_dim",
    "linear_alpha",
    "factor",
    "decompose_both",
    "use_tucker",
    "use_scalar",
    "weight_decompose",
    "target_modules",
)


@dataclass
class LoKRConfig:
    linear_dim: int = 64
    linear_alpha: int = 128
    factor: int = -1
    decompose_both: bool = False
    use_tucker: bool = False
    use_scalar: bool = False
    weight_decompose: bool = True
    target_modules: List[str] = field(default_factory=lambda: ["q_proj", "k_proj", "v_proj", "o_proj"])
    full_matrix: bool = False
    bypass_mode: bool = False
    rs_lora: bool = False
    unbalanced_factorization: bool = False

    def to_dict(self):
        return {
            "linear_dim": self.linear_dim,
            "linear_alpha": self.linear_alpha,
            "factor": self.factor,
            "decompose_both": self.decompose_both,
            "use_tucker": self.use_tucker,
            "use_scalar": self.use_scalar,
            "weight_decompose": self.weight_decompose,
            "target_modules": self.target_modules,
            "full_matrix": self.full_matrix,
            "bypass_mode": self.bypass_mode,
            "rs_lora": self.rs_lora,
            "unbalanced_factorization": self.unbalanced_factorization,
        }


def collate_preprocessed_batch(batch):
    max_latent_len = max(s["target_latents"].shape[0] for s in batch)
    max_encoder_len = max(s["encoder_hidden_states"].shape[0] for s in batch)
    target_latents = []
    attention_masks = []
    encoder_hidden_states = []
    encoder_attention_masks = []
    context_latents = []

    for sample in batch:
        tl = sample["target_latents"]
        if tl.shape[0] < max_latent_len:
            tl = torch.cat([tl, tl.new_zeros(max_latent_len - tl.shape[0], tl.shape[1])], dim=0)
        target_latents.append(tl)

        am = sample["attention_mask"]
        if am.shape[0] < max_latent_len:
            am = torch.cat([am, am.new_zeros(max_latent_len - am.shape[0])], dim=0)
        attention_masks.append(am)

        cl = sample["context_latents"]
        if cl.shape[0] < max_latent_len:
            cl = torch.cat([cl, cl.new_zeros(max_latent_len - cl.shape[0], cl.shape[1])], dim=0)
        context_latents.append(cl)

        ehs = sample["encoder_hidden_states"]
        if ehs.shape[0] < max_encoder_len:
            ehs = torch.cat([ehs, ehs.new_zeros(max_encoder_len - ehs.shape[0], ehs.shape[1])], dim=0)
        encoder_hidden_states.append(ehs)

        eam = sample["encoder_attention_mask"]
        if eam.shape[0] < max_encoder_len:
            eam = torch.cat([eam, eam.new_zeros(max_encoder_len - eam.shape[0])], dim=0)
        encoder_attention_masks.append(eam)

    return {
        "target_latents": torch.stack(target_latents),
        "attention_mask": torch.stack(attention_masks),
        "encoder_hidden_states": torch.stack(encoder_hidden_states),
        "encoder_attention_mask": torch.stack(encoder_attention_masks),
        "context_latents": torch.stack(context_latents),
        "metadata": [s["metadata"] for s in batch],
    }


def sample_timesteps(batch_size, device, dtype, data_proportion=0.0, timestep_mu=-0.4, timestep_sigma=1.0, use_meanflow=False):
    t = torch.sigmoid(torch.randn((batch_size,), device=device, dtype=dtype) * timestep_sigma + timestep_mu)
    r = torch.sigmoid(torch.randn((batch_size,), device=device, dtype=dtype) * timestep_sigma + timestep_mu)
    t, r = torch.maximum(t, r), torch.minimum(t, r)
    if not use_meanflow:
        data_proportion = 1.0
    data_size = int(batch_size * data_proportion)
    zero_mask = torch.arange(batch_size, device=device) < data_size
    r = torch.where(zero_mask, t, r)
    return t, r


def apply_cfg_dropout(encoder_hidden_states, null_condition_emb, cfg_ratio=0.15):
    bsz = encoder_hidden_states.shape[0]
    device = encoder_hidden_states.device
    dtype = encoder_hidden_states.dtype
    mask = torch.where(
        torch.rand(size=(bsz,), device=device, dtype=dtype) < cfg_ratio,
        torch.zeros(size=(bsz,), device=device, dtype=dtype),
        torch.ones(size=(bsz,), device=device, dtype=dtype),
    ).view(-1, 1, 1)
    return torch.where(mask > 0, encoder_hidden_states, null_condition_emb.expand_as(encoder_hidden_states))


def _matches_target(module_name, targets):
    if not module_name:
        return False
    low = module_name.lower()
    for t in targets or []:
        s = str(t).strip().lower()
        if s and (low.endswith(s) or f"_{s}" in low or f".{s}" in low):
            return True
    return False


def inject_lokr(model, cfg):
    decoder = model.decoder
    for _, p in model.named_parameters():
        p.requires_grad = False
    LycorisNetwork.apply_preset({"unet_target_name": cfg.target_modules, "target_name": cfg.target_modules})
    kw = dict(
        linear_dim=cfg.linear_dim,
        linear_alpha=cfg.linear_alpha,
        algo="lokr",
        factor=cfg.factor,
        decompose_both=cfg.decompose_both,
        use_tucker=cfg.use_tucker,
        use_scalar=cfg.use_scalar,
        full_matrix=cfg.full_matrix,
        bypass_mode=cfg.bypass_mode,
        rs_lora=cfg.rs_lora,
        unbalanced_factorization=cfg.unbalanced_factorization,
    )
    if cfg.weight_decompose:
        try:
            lyc = create_lycoris(decoder, 1.0, dora_wd=True, **kw)
        except Exception:
            lyc = create_lycoris(decoder, 1.0, **kw)
    else:
        lyc = create_lycoris(decoder, 1.0, **kw)
    lyc.apply_to()
    decoder._lycoris_net = lyc
    params = []
    for m in getattr(lyc, "loras", []) or []:
        nm = getattr(m, "lora_name", None) or getattr(m, "name", None) or ""
        ok = _matches_target(nm, cfg.target_modules)
        for p in m.parameters():
            p.requires_grad = ok
            if ok:
                params.append(p)
    if not params:
        for p in lyc.parameters():
            p.requires_grad = True
            params.append(p)
    return model, lyc


def load_parent_lokr(lyc, path, cfg):
    resolved = os.path.realpath(os.path.expanduser(path))
    if os.path.isdir(resolved):
        resolved = os.path.join(resolved, "lokr_weights.safetensors")
    if not os.path.isfile(resolved):
        raise FileNotFoundError(f"Parent LoKr weights not found: {path}")
    with safe_open(resolved, "pt") as h:
        meta = h.metadata() or {}
    if "lokr_config" in meta:
        parent_cfg = json.loads(meta["lokr_config"])
        cur_cfg = cfg.to_dict()
        for k in PARENT_LOKR_KEYS:
            if k in parent_cfg and k in cur_cfg:
                pv = sorted(str(x) for x in parent_cfg[k]) if k == "target_modules" else parent_cfg[k]
                cv = sorted(str(x) for x in cur_cfg[k]) if k == "target_modules" else cur_cfg[k]
                if pv != cv:
                    raise ValueError(f"Parent LoKr config mismatch on {k}: {pv!r} != {cv!r}")
    state = load_file(resolved)
    expected = set(lyc.state_dict().keys())
    loaded = set(state.keys())
    if expected != loaded:
        raise RuntimeError(f"Parent LoKr key mismatch: missing={len(expected - loaded)} unexpected={len(loaded - expected)}")
    lyc.load_state_dict(state, strict=True)
    return len(loaded), len(expected), resolved


def save_lokr(lyc, out_dir, filename, metadata=None):
    os.makedirs(out_dir, exist_ok=True)
    out_path = os.path.join(out_dir, filename)
    meta = {"algo": "lokr", "format": "lycoris"}
    if metadata:
        for k, v in metadata.items():
            if v is not None:
                meta[k] = v if isinstance(v, str) else json.dumps(v, ensure_ascii=True)
    lyc.save_weights(out_path, dtype=None, metadata=meta)
    return out_path


def collect_trainable_params(model, lyc):
    params = [p for p in model.parameters() if p.requires_grad]
    if params:
        return list({id(p): p for p in params}.values())
    fb = [p for p in lyc.parameters() if p.requires_grad] if lyc is not None else []
    return list({id(p): p for p in fb}.values())


def ensure_fp32_params(mod):
    for p in mod.parameters():
        if p.requires_grad and p.is_floating_point() and p.dtype != torch.float32:
            with torch.no_grad():
                p.data = p.data.float()


def ensure_fp32_optim(opt):
    for grp in opt.param_groups:
        for p in grp.get("params", []):
            if p is not None and p.is_floating_point() and p.dtype != torch.float32:
                with torch.no_grad():
                    p.data = p.data.float()


class AdapterEMA:
    def __init__(self, params, decay=0.99):
        self.params = list(params)
        self.decay = float(decay)
        self.shadow = [p.detach().clone() for p in self.params]
        with torch.no_grad():
            for s in self.shadow:
                s[~torch.isfinite(s)] = 0.0
        self.updated = False

    @torch.no_grad()
    def update(self):
        for s, p in zip(self.shadow, self.params):
            cur = p.detach()
            if torch.isfinite(cur).all():
                s.mul_(self.decay).add_(cur, alpha=1.0 - self.decay)
                self.updated = True

    @contextmanager
    def swapped(self):
        backups = [p.detach().clone() for p in self.params]
        try:
            for p, s in zip(self.params, self.shadow):
                p.data.copy_(s)
            yield self
        finally:
            for p, b in zip(self.params, backups):
                p.data.copy_(b)


class CombinedTensorDataset(Dataset):
    def __init__(self, paths):
        self.valid_paths = list(paths)

    def __len__(self):
        return len(self.valid_paths)

    def __getitem__(self, idx):
        data = torch.load(self.valid_paths[idx], map_location="cpu", weights_only=True)
        return {
            "target_latents": data["target_latents"],
            "attention_mask": data["attention_mask"],
            "encoder_hidden_states": data["encoder_hidden_states"],
            "encoder_attention_mask": data["encoder_attention_mask"],
            "context_latents": data["context_latents"],
            "metadata": data.get("metadata", {}),
        }


def tensor_has_leaked_context(target_latents, context_latents, atol=1e-3):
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


def collect_tensor_paths(tensor_dirs, replay_dir, replay_list, max_samples, repeat_dirs=None):
    paths = []
    seen = set()
    for d in tensor_dirs:
        root = Path(d).resolve()
        if not root.is_dir():
            raise FileNotFoundError(f"Tensor directory not found: {root}")
        man = root / "manifest.json"
        if man.is_file():
            meta = json.loads(man.read_text(encoding="utf-8"))
            for item in meta.get("samples", []):
                rel = item if isinstance(item, str) else item.get("tensor_path", "")
                cand = (root / Path(rel).name) if not (root / rel).is_file() else (root / rel)
                if cand.is_file():
                    rc = str(cand.resolve())
                    if rc not in seen:
                        seen.add(rc)
                        paths.append(rc)
        for p in sorted(root.glob("*.pt")):
            rc = str(p.resolve())
            if rc not in seen:
                seen.add(rc)
                paths.append(rc)

    if replay_dir and replay_list:
        rdir = Path(replay_dir).resolve()
        rlist = Path(replay_list).resolve()
        if not rdir.is_dir():
            raise FileNotFoundError(f"Replay directory not found: {rdir}")
        if not rlist.is_file():
            raise FileNotFoundError(f"Replay list not found: {rlist}")
        for line in rlist.read_text(encoding="utf-8").splitlines():
            fn = line.strip()
            if not fn:
                continue
            cand = rdir / fn
            if not cand.is_file():
                raise FileNotFoundError(f"Missing replay tensor: {cand}")
            rc = str(cand.resolve())
            if rc not in seen:
                seen.add(rc)
                paths.append(rc)

    unique_paths = list(paths)
    for spec in repeat_dirs or []:
        text = str(spec).strip()
        if not text:
            continue
        if ":" in text and text.rsplit(":", 1)[1].isdigit():
            raw_dir, mult_str = text.rsplit(":", 1)
            mult = max(1, int(mult_str))
        else:
            raw_dir, mult = text, 2
        rroot = Path(raw_dir).resolve()
        if not rroot.is_dir():
            raise FileNotFoundError(f"Repeat directory not found: {rroot}")
        rfiles = sorted(str(p.resolve()) for p in rroot.glob("*.pt"))
        for rc in rfiles:
            if rc not in seen:
                seen.add(rc)
                unique_paths.append(rc)
                paths.extend([rc] * mult)
            elif mult > 1:
                paths.extend([rc] * (mult - 1))

    if max_samples is not None and max_samples > 0:
        paths = paths[:max_samples]
        unique_paths = list(dict.fromkeys(paths))
    return paths, unique_paths


def verify_tensors_clean(paths):
    leaked = []
    nonfinite = []
    required = (
        "target_latents",
        "attention_mask",
        "encoder_hidden_states",
        "encoder_attention_mask",
        "context_latents",
    )
    for p in paths:
        data = torch.load(p, map_location="cpu", weights_only=True)
        for k in required:
            t = data.get(k)
            if t is None or not torch.isfinite(t).all():
                nonfinite.append(f"{os.path.basename(p)}:{k}")
        if tensor_has_leaked_context(data.get("target_latents"), data.get("context_latents")):
            leaked.append(os.path.basename(p))
    if nonfinite:
        raise RuntimeError(f"Non-finite tensors detected: {nonfinite[:5]}")
    if leaked:
        raise RuntimeError(f"Leaked context tensors detected: {leaked[:5]}")


class FlowLoKRModule(nn.Module):
    def __init__(self, model, lokr_cfg, device, dtype, cfg_ratio=0.15, parent_ckpt=None, force_input_grads=False):
        super().__init__()
        self.device = device
        self.device_type = device.type
        self.dtype = dtype
        self.transfer_non_blocking = self.device_type in ("cuda", "xpu")
        self.model, self.lycoris_net = inject_lokr(model, lokr_cfg)
        self.parent_loaded = False
        self.parent_keys = (0, 0)
        if parent_ckpt:
            loaded_n, expected_n, _ = load_parent_lokr(self.lycoris_net, parent_ckpt, lokr_cfg)
            self.parent_loaded = True
            self.parent_keys = (loaded_n, expected_n)

        cfg = getattr(self.model, "config", None)
        self.timestep_mu = float(getattr(cfg, "timestep_mu", -0.4))
        self.timestep_sigma = float(getattr(cfg, "timestep_sigma", 1.0))
        self.data_proportion = float(getattr(cfg, "data_proportion", 0.0))
        null_emb = getattr(self.model, "null_condition_emb", None)
        object.__setattr__(self, "null_condition_emb", null_emb if isinstance(null_emb, torch.Tensor) else None)
        self.cfg_ratio = float(cfg_ratio) if self.null_condition_emb is not None else 0.0
        self.force_input_grads = force_input_grads

    def training_step(self, batch):
        ctx = torch.autocast(device_type=self.device_type, dtype=self.dtype) if self.device_type in ("cuda", "xpu", "mps") else nullcontext()
        with ctx:
            target_latents = batch["target_latents"].to(self.device, dtype=self.dtype, non_blocking=self.transfer_non_blocking)
            attention_mask = batch["attention_mask"].to(self.device, dtype=self.dtype, non_blocking=self.transfer_non_blocking)
            encoder_hidden_states = batch["encoder_hidden_states"].to(self.device, dtype=self.dtype, non_blocking=self.transfer_non_blocking)
            encoder_attention_mask = batch["encoder_attention_mask"].to(self.device, dtype=self.dtype, non_blocking=self.transfer_non_blocking)
            context_latents = batch["context_latents"].to(self.device, dtype=self.dtype, non_blocking=self.transfer_non_blocking)

            bsz = target_latents.shape[0]
            if self.cfg_ratio > 0.0 and self.null_condition_emb is not None:
                null_emb = self.null_condition_emb.detach().to(device=encoder_hidden_states.device, dtype=encoder_hidden_states.dtype)
                encoder_hidden_states = apply_cfg_dropout(encoder_hidden_states, null_emb, cfg_ratio=self.cfg_ratio)

            x1 = torch.randn_like(target_latents)
            x0 = target_latents
            t_fp32, _ = sample_timesteps(
                batch_size=bsz,
                device=self.device,
                dtype=torch.float32,
                data_proportion=self.data_proportion,
                timestep_mu=self.timestep_mu,
                timestep_sigma=self.timestep_sigma,
                use_meanflow=False,
            )
            t = t_fp32.to(dtype=self.dtype)
            t_ = t.unsqueeze(-1).unsqueeze(-1)
            xt = t_ * x1 + (1.0 - t_) * x0
            if self.force_input_grads:
                xt = xt.requires_grad_(True)

            out = self.model.decoder(
                hidden_states=xt,
                timestep=t,
                timestep_r=t,
                attention_mask=attention_mask,
                encoder_hidden_states=encoder_hidden_states,
                encoder_attention_mask=encoder_attention_mask,
                context_latents=context_latents,
            )
            loss = F.mse_loss(out[0], x1 - x0)
        return loss.float()


def configure_decoder_memory(decoder):
    stack = [decoder]
    visited = set()
    while stack:
        cur = stack.pop()
        if not isinstance(cur, nn.Module) or id(cur) in visited:
            continue
        visited.add(id(cur))
        if hasattr(cur, "gradient_checkpointing_enable"):
            try:
                cur.gradient_checkpointing_enable()
            except Exception:
                pass
        if hasattr(cur, "gradient_checkpointing"):
            try:
                cur.gradient_checkpointing = True
            except Exception:
                pass
        if hasattr(cur, "enable_input_require_grads"):
            try:
                cur.enable_input_require_grads()
            except Exception:
                pass
        cfg = getattr(cur, "config", None)
        if cfg is not None and hasattr(cfg, "use_cache"):
            try:
                cfg.use_cache = False
            except Exception:
                pass
        for attr in ("_forward_module", "_orig_mod", "base_model", "model", "module"):
            ch = getattr(cur, attr, None)
            if isinstance(ch, nn.Module):
                stack.append(ch)


def parse_args():
    ap = argparse.ArgumentParser()
    ap.add_argument("--tensor-dir", nargs="+", required=True)
    ap.add_argument("--repeat-dir", nargs="*", default=[])
    ap.add_argument("--replay-dir", default="")
    ap.add_argument("--replay-list", default="")
    ap.add_argument("--project-root", required=True)
    ap.add_argument("--config-path", default="acestep-v15-base")
    ap.add_argument("--output-dir", required=True)
    ap.add_argument("--parent-checkpoint", default="")
    ap.add_argument("--devices", type=int, default=2)
    ap.add_argument("--precision", default="auto")
    ap.add_argument("--lr", type=float, default=0.008)
    ap.add_argument("--max-epochs", type=int, default=40)
    ap.add_argument("--save-every", type=int, default=5)
    ap.add_argument("--batch-size", type=int, default=1)
    ap.add_argument("--grad-accum", type=int, default=2)
    ap.add_argument("--warmup-steps", type=int, default=20)
    ap.add_argument("--weight-decay", type=float, default=0.01)
    ap.add_argument("--max-grad-norm", type=float, default=1.0)
    ap.add_argument("--cfg-ratio", type=float, default=0.15)
    ap.add_argument("--ema-decay", type=float, default=0.99)
    ap.add_argument("--linear-dim", type=int, default=64)
    ap.add_argument("--linear-alpha", type=int, default=128)
    ap.add_argument("--factor", type=int, default=-1)
    ap.add_argument("--target-modules", default="q_proj,k_proj,v_proj,o_proj")
    ap.add_argument("--no-weight-decompose", action="store_true")
    ap.add_argument("--gradient-checkpointing", action="store_true", default=True)
    ap.add_argument("--no-gradient-checkpointing", dest="gradient_checkpointing", action="store_false")
    ap.add_argument("--num-workers", type=int, default=0)
    ap.add_argument("--seed", type=int, default=42)
    ap.add_argument("--max-samples", type=int, default=0)
    return ap.parse_args()


def main():
    args = parse_args()
    os.environ.setdefault("ACESTEP_INIT_LLM", "false")
    if args.devices > 1 and torch.cuda.is_available():
        os.environ.setdefault("NCCL_P2P_DISABLE", "1")
        os.environ.setdefault("NCCL_IB_DISABLE", "1")

    out_dir = os.path.abspath(args.output_dir)
    os.makedirs(out_dir, exist_ok=True)

    paths, unique_paths = collect_tensor_paths(
        args.tensor_dir,
        args.replay_dir,
        args.replay_list,
        args.max_samples if args.max_samples > 0 else None,
        repeat_dirs=args.repeat_dir,
    )
    if not paths:
        raise RuntimeError("No .pt tensor files found")
    verify_tensors_clean(unique_paths)

    if torch.cuda.is_available():
        accel = "cuda"
        default_prec = "16-mixed"
    elif torch.backends.mps.is_available():
        accel = "mps"
        default_prec = "bf16-mixed"
    else:
        accel = "cpu"
        default_prec = "32-true"

    precision = default_prec if args.precision == "auto" else args.precision
    strategy = "ddp" if (accel == "cuda" and args.devices > 1) else "auto"

    fabric = Fabric(
        accelerator=accel,
        devices=args.devices if accel == "cuda" else 1,
        strategy=strategy,
        precision=precision,
    )
    fabric.launch()

    seed = args.seed + fabric.global_rank
    torch.manual_seed(seed)
    random.seed(seed)
    np.random.seed(seed)
    if torch.cuda.is_available():
        torch.cuda.manual_seed_all(seed)

    ckpt_dir = os.path.join(os.path.abspath(args.project_root), "checkpoints", args.config_path)
    if not os.path.isdir(ckpt_dir):
        raise FileNotFoundError(f"Model checkpoint directory not found: {ckpt_dir}")

    if accel == "cuda" and precision == "16-mixed":
        load_dtype = torch.float16
    elif "bf16" in precision or accel == "mps":
        load_dtype = torch.bfloat16
    else:
        load_dtype = torch.float32

    model = AutoModel.from_pretrained(
        ckpt_dir,
        trust_remote_code=True,
        attn_implementation="sdpa",
        dtype=load_dtype,
    )
    for unused_attr in ("encoder", "music_encoder", "lyric_encoder", "timbre_encoder", "condition_projection", "vae", "text_encoder", "attention_pooler"):
        if hasattr(model, unused_attr):
            setattr(model, unused_attr, None)
    gc.collect()

    if args.gradient_checkpointing and hasattr(model, "decoder"):
        configure_decoder_memory(model.decoder)

    target_modules = [x.strip() for x in str(args.target_modules).split(",") if x.strip()]
    if not target_modules:
        target_modules = ["q_proj", "k_proj", "v_proj", "o_proj"]
    lokr_cfg = LoKRConfig(
        linear_dim=args.linear_dim,
        linear_alpha=args.linear_alpha,
        factor=args.factor,
        weight_decompose=not args.no_weight_decompose,
        target_modules=target_modules,
    )
    parent_ckpt = args.parent_checkpoint.strip() if args.parent_checkpoint else None
    module = FlowLoKRModule(
        model=model,
        lokr_cfg=lokr_cfg,
        device=fabric.device,
        dtype=load_dtype,
        cfg_ratio=args.cfg_ratio,
        parent_ckpt=parent_ckpt,
        force_input_grads=args.gradient_checkpointing,
    )

    module.model.decoder = module.model.decoder.to(dtype=load_dtype)
    ensure_fp32_params(module.model.decoder)

    trainable_params = collect_trainable_params(module.model, module.lycoris_net)
    if not trainable_params:
        raise RuntimeError("No trainable LoKr parameters found")

    if fabric.is_global_zero:
        print(
            json.dumps(
                {
                    "accelerator": accel,
                    "devices": fabric.world_size,
                    "precision": precision,
                    "samples": len(paths),
                    "unique_samples": len(unique_paths),
                    "target_modules": lokr_cfg.target_modules,
                    "trainable_params": sum(p.numel() for p in trainable_params),
                    "parent_loaded": module.parent_loaded,
                    "parent_keys": f"{module.parent_keys[0]}/{module.parent_keys[1]}",
                },
                ensure_ascii=False,
            ),
            flush=True,
        )

    optimizer = AdamW(trainable_params, lr=args.lr, weight_decay=args.weight_decay)
    dataset = CombinedTensorDataset(paths)
    loader = DataLoader(
        dataset,
        batch_size=args.batch_size,
        shuffle=True,
        num_workers=args.num_workers,
        pin_memory=(accel == "cuda"),
        collate_fn=collate_preprocessed_batch,
    )
    loader = fabric.setup_dataloaders(loader)

    steps_per_epoch = max(1, math.ceil(len(loader) / args.grad_accum))
    total_steps = steps_per_epoch * args.max_epochs
    warmup_steps = min(args.warmup_steps, max(1, total_steps // 10))
    warmup_sched = LinearLR(optimizer, start_factor=0.1, end_factor=1.0, total_iters=warmup_steps)
    main_sched = CosineAnnealingLR(
        optimizer,
        T_max=max(1, total_steps - warmup_steps),
        eta_min=args.lr * 0.01,
    )
    scheduler = SequentialLR(optimizer, schedulers=[warmup_sched, main_sched], milestones=[warmup_steps])

    module.model.decoder, optimizer = fabric.setup(module.model.decoder, optimizer)
    ensure_fp32_optim(optimizer)
    module.device = fabric.device

    ema = AdapterEMA(collect_trainable_params(module.model, module.lycoris_net), decay=args.ema_decay)

    history = []
    global_step = 0
    optimizer.zero_grad(set_to_none=True)
    module.model.decoder.train()

    for epoch in range(1, args.max_epochs + 1):
        ep_t0 = time.time()
        accum_step = 0
        accum_loss = 0.0
        ep_loss = 0.0
        num_updates = 0

        for batch in loader:
            loss = module.training_step(batch)
            scaled = loss / args.grad_accum
            fabric.backward(scaled)
            accum_loss += float(loss.item())
            accum_step += 1

            if accum_step >= args.grad_accum:
                fabric.clip_gradients(module.model.decoder, optimizer, max_norm=args.max_grad_norm, error_if_nonfinite=False)
                optimizer.step()
                scheduler.step()
                optimizer.zero_grad(set_to_none=True)
                ema.update()
                global_step += 1
                ep_loss += accum_loss / accum_step
                num_updates += 1
                accum_loss = 0.0
                accum_step = 0

        if accum_step > 0:
            fabric.clip_gradients(module.model.decoder, optimizer, max_norm=args.max_grad_norm, error_if_nonfinite=False)
            optimizer.step()
            scheduler.step()
            optimizer.zero_grad(set_to_none=True)
            ema.update()
            global_step += 1
            ep_loss += accum_loss / accum_step
            num_updates += 1

        if accel == "mps":
            torch.mps.empty_cache()
        elif accel == "cuda":
            torch.cuda.empty_cache()

        avg_ep_loss = ep_loss / max(1, num_updates)
        ep_sec = time.time() - ep_t0
        history.append({"epoch": epoch, "loss": round(avg_ep_loss, 6), "lr": scheduler.get_last_lr()[0], "sec": round(ep_sec, 1)})

        if fabric.is_global_zero:
            print(f"Epoch {epoch:03d}/{args.max_epochs:03d} | step={global_step} | loss={avg_ep_loss:.5f} | lr={scheduler.get_last_lr()[0]:.6f} | {ep_sec:.1f}s", flush=True)

        if epoch % args.save_every == 0 or epoch == args.max_epochs:
            fabric.barrier()
            if fabric.is_global_zero:
                ep_dir = os.path.join(out_dir, f"epoch_{epoch}")
                meta = {
                    "lokr_config": lokr_cfg.to_dict(),
                    "epoch": epoch,
                    "global_step": global_step,
                    "loss": round(avg_ep_loss, 6),
                }
                save_lokr(module.lycoris_net, ep_dir, "lokr_weights.safetensors", metadata=meta)
                if ema.updated:
                    ema_meta = dict(meta)
                    ema_meta["weights_variant"] = "ema"
                    ema_meta["ema_decay"] = str(ema.decay)
                    with ema.swapped():
                        save_lokr(module.lycoris_net, ep_dir, "lokr_weights_ema.safetensors", metadata=ema_meta)
            fabric.barrier()

    if fabric.is_global_zero:
        summary = {
            "config": {
                "config_path": args.config_path,
                "devices": fabric.world_size,
                "precision": precision,
                "lr": args.lr,
                "max_epochs": args.max_epochs,
                "batch_size": args.batch_size,
                "grad_accum": args.grad_accum,
                "cfg_ratio": args.cfg_ratio,
                "ema_decay": args.ema_decay,
                "linear_dim": lokr_cfg.linear_dim,
                "linear_alpha": lokr_cfg.linear_alpha,
                "factor": lokr_cfg.factor,
                "weight_decompose": lokr_cfg.weight_decompose,
                "target_modules": lokr_cfg.target_modules,
                "trainable_params": sum(p.numel() for p in trainable_params),
                "samples": len(paths),
                "unique_samples": len(unique_paths),
                "parent_checkpoint": parent_ckpt or "",
            },
            "history": history,
        }
        Path(out_dir, "training_summary.json").write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
