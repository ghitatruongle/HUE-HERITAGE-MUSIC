from __future__ import annotations

import ipaddress
from typing import Callable, Optional

from .config import settings

_cached_raw: Optional[str] = None
_cached_nets: tuple = ()


def _trusted_networks() -> tuple:
    global _cached_raw, _cached_nets
    raw = (getattr(settings, "trusted_proxy_ips", "") or "").strip()
    if raw == _cached_raw:
        return _cached_nets
    nets = []
    for part in raw.split(","):
        token = part.strip()
        if not token:
            continue
        try:
            if "/" in token:
                nets.append(ipaddress.ip_network(token, strict=False))
            else:
                addr = ipaddress.ip_address(token)
                prefix = 32 if addr.version == 4 else 128
                nets.append(ipaddress.ip_network(f"{addr}/{prefix}", strict=False))
        except ValueError:
            continue
    _cached_raw = raw
    _cached_nets = tuple(nets)
    return _cached_nets


def _parse_ip(value: str):
    try:
        return ipaddress.ip_address((value or "").strip())
    except ValueError:
        return None


def _is_trusted(ip_obj, nets: tuple) -> bool:
    if ip_obj is None or not nets:
        return False
    return any(ip_obj in net for net in nets)


def extract_client_ip(peer_host: str, get_header: Callable[[str], str]) -> str:
    peer = (peer_host or "").strip() or "unknown"
    nets = _trusted_networks()
    if not nets:
        return peer
    peer_ip = _parse_ip(peer)
    if not _is_trusted(peer_ip, nets):
        return peer
    header_name = (getattr(settings, "client_ip_header", "CF-Connecting-IP") or "").strip()
    if header_name:
        direct = _parse_ip(get_header(header_name))
        if direct is not None:
            return str(direct)
    xff = get_header("X-Forwarded-For") or ""
    if xff:
        for raw in reversed(xff.split(",")):
            cand = _parse_ip(raw)
            if cand is not None and not _is_trusted(cand, nets):
                return str(cand)
    return peer


def request_client_ip(request) -> str:
    peer = request.client.host if getattr(request, "client", None) else "unknown"
    headers = getattr(request, "headers", None)
    return extract_client_ip(peer, lambda name: (headers.get(name) if headers is not None else "") or "")


def scope_client_ip(scope) -> str:
    client = scope.get("client") or ("unknown", 0)
    peer = client[0] if client else "unknown"
    raw_headers = scope.get("headers") or ()

    def _lookup(name: str) -> str:
        target = name.lower().encode("latin-1")
        for k, v in raw_headers:
            if k.lower() == target:
                try:
                    return v.decode("latin-1")
                except Exception:
                    return ""
        return ""

    return extract_client_ip(peer, _lookup)
