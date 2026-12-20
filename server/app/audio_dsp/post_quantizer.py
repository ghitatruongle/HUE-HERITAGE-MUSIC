def quantize(notes, bpm):
    beat = 60.0 / bpm if bpm > 0 else 1.0
    grid = beat / 4.0
    out = []
    for nt in notes:
        s = round(nt["start"] / grid) * grid
        e = round(nt["end"] / grid) * grid
        if e - s < grid / 2:
            e = s + grid
        out.append({
            "midi": nt["midi"],
            "freq": nt.get("freq", 0.0),
            "start": round(s, 3),
            "end": round(e, 3),
            "velocity": nt.get("velocity", 80),
        })
    out.sort(key=lambda x: (x["start"], x["midi"]))
    merged = []
    last_by_midi = {}
    for nt in out:
        prev = last_by_midi.get(nt["midi"])
        if prev is not None and nt["start"] <= prev["end"] + 0.001:
            if nt["end"] > prev["end"]:
                prev["end"] = nt["end"]
        else:
            merged.append(nt)
            last_by_midi[nt["midi"]] = nt
    return merged
