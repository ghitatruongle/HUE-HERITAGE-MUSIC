import argparse
import hashlib
import io
import json
import math
import re
import urllib.error
import urllib.request
import wave


def read(host, path):
    request = urllib.request.Request(host.rstrip("/") + path, headers={"User-Agent": "HueHeritageMusic-Audit/0.0.10-alpha"})
    with urllib.request.urlopen(request, timeout=15) as response:
        return response.read(32 * 1024 * 1024)


def audit(host, verify):
    rows = json.loads(read(host, "/api/lessons?include_practice_clips=true"))
    for i, row in enumerate(rows):
        key = row["id"]
        summary = {"lesson": i + 1, "lyrics_only": bool(row.get("lyrics_only"))}
        if not re.fullmatch(r"[A-Za-z0-9_-]{1,64}", key):
            continue
        if summary["lyrics_only"]:
            yield summary
            continue
        try:
            detail = json.loads(read(host, f"/api/lessons/{key}"))
        except urllib.error.HTTPError as exc:
            yield {**summary, "http": exc.code}
            continue
        sections = detail.get("sections", [])
        contour = detail.get("contour", {})
        points = list(zip(contour.get("times", []), contour.get("f0", [])))
        count = {"public": 0, "verified": 0, "sample": 0, "usable_pitch": 0, "lyrics": 0, "bad_timing": 0}
        for section in sections:
            start, end = section["start"], section["end"]
            count["lyrics"] += int(bool(section.get("lyrics", "").strip()))
            count["sample"] += int(bool(section.get("has_sample")))
            count["bad_timing"] += int(not 0 <= start < end)
            count["usable_pitch"] += int(sum(start <= t < end and math.isfinite(f) and f > 0 for t, f in points) >= 4)
            path = f"/api/lessons/{key}/sections/{section['index']}/practice.wav"
            if section.get("practice_url") != path:
                continue
            count["public"] += 1
            if verify:
                try:
                    data = read(host, path)
                    expected = section.get("practice_sha256")
                    if expected and hashlib.sha256(data).hexdigest() != expected:
                        continue
                    with wave.open(io.BytesIO(data)) as wav:
                        size = wav.getnframes() * wav.getnchannels() * wav.getsampwidth()
                        if size and len(wav.readframes(wav.getnframes())) == size:
                            count["verified"] += 1
                except (OSError, EOFError, wave.Error):
                    continue
        yield {**summary, "sections": len(sections), **count,
               "ornaments": bool(detail.get("lyrics_with_ornaments")),
               "manual": bool(detail.get("manual_aligned"))}


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("host")
    parser.add_argument("--check-audio", action="store_true")
    args = parser.parse_args()
    try:
        print(json.dumps(list(audit(args.host, args.check_audio)), indent=2))
    except (OSError, ValueError, KeyError):
        raise SystemExit("Unable to read lesson catalog") from None
