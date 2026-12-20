import xml.etree.ElementTree as ET

NAMES = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
DIVISIONS = 480
BEATS_PER_BAR = 4
TYPES = {
    4.0: "whole",
    2.0: "half",
    1.0: "quarter",
    0.5: "eighth",
    0.25: "16th",
    6.0: "whole",
    3.0: "half",
    1.5: "quarter",
    0.75: "eighth",
    0.375: "16th",
}
DOTTED = {6.0, 3.0, 1.5, 0.75, 0.375}
DECOMP_DIVS = [
    (int(round(4.0 * DIVISIONS)), "whole", False),
    (int(round(3.0 * DIVISIONS)), "half", True),
    (int(round(2.0 * DIVISIONS)), "half", False),
    (int(round(1.5 * DIVISIONS)), "quarter", True),
    (int(round(1.0 * DIVISIONS)), "quarter", False),
    (int(round(0.75 * DIVISIONS)), "eighth", True),
    (int(round(0.5 * DIVISIONS)), "eighth", False),
    (int(round(0.375 * DIVISIONS)), "16th", True),
    (int(round(0.25 * DIVISIONS)), "16th", False),
]


def midi_to_step(midi):
    name = NAMES[midi % 12]
    step = name[0]
    alter = 1 if len(name) > 1 else 0
    octave = midi // 12 - 1
    return step, alter, octave


def seconds_to_beats(notes, bpm):
    b = bpm if bpm > 0 else 60.0
    out = []
    for nt in notes:
        s = max(0.0, float(nt.get("start", 0.0)))
        e = max(s + 0.01, float(nt.get("end", s + 0.01)))
        m = max(0, min(127, int(nt.get("midi", 60))))
        out.append({
            "midi": m,
            "start": s * b / 60.0,
            "end": e * b / 60.0,
        })
    return out


def duration_type(beats):
    for key in sorted(TYPES.keys(), reverse=True):
        if abs(beats - key) < 0.0001:
            return TYPES[key], key in DOTTED
    return None, False


def _decompose_divs(dur_div):
    remain = max(0, int(dur_div))
    parts = []
    while remain > 0:
        matched = False
        for chunk, tname, dotted in DECOMP_DIVS:
            if chunk <= remain:
                parts.append((chunk, tname, dotted))
                remain -= chunk
                matched = True
                break
        if not matched:
            parts.append((remain, "16th", False))
            remain = 0
    return parts


def append_rest(m, dur_div, voice="1"):
    if dur_div <= 0:
        return
    for chunk, tname, dotted in _decompose_divs(dur_div):
        n = ET.SubElement(m, "note")
        ET.SubElement(n, "rest")
        ET.SubElement(n, "duration").text = str(chunk)
        ET.SubElement(n, "voice").text = voice
        ET.SubElement(n, "type").text = tname
        if dotted:
            ET.SubElement(n, "dot")


def split_bars(notes):
    by_bar = {}
    max_bar = 0
    for nt in notes:
        s = max(0.0, float(nt["start"]))
        e = float(nt["end"])
        if e <= s + 0.000001:
            continue
        b_idx = int((s + 0.000001) // BEATS_PER_BAR)
        first = True
        while s < e - 0.000001:
            edge = (b_idx + 1) * BEATS_PER_BAR
            cut = e if e <= edge else edge
            more = cut < e - 0.000001
            by_bar.setdefault(b_idx, []).append({
                "midi": nt["midi"],
                "pos": max(0.0, s - b_idx * BEATS_PER_BAR),
                "dur": cut - s,
                "tie_start": more,
                "tie_stop": not first,
            })
            if b_idx > max_bar:
                max_bar = b_idx
            s = cut
            b_idx += 1
            first = False
    if not by_bar:
        return [[]]
    return [by_bar.get(bi, []) for bi in range(max_bar + 1)]


def _assign_voices(bar):
    bar_len = DIVISIONS * BEATS_PER_BAR
    grouped = {}
    for nt in bar:
        pos_div = max(0, min(bar_len - 1, int(round(nt["pos"] * DIVISIONS))))
        dur_div = max(1, int(round(nt["dur"] * DIVISIONS)))
        if pos_div + dur_div > bar_len:
            dur_div = bar_len - pos_div
        grouped.setdefault(pos_div, []).append((nt, dur_div))
    voices = []
    voice_end = []
    for pos_div in sorted(grouped):
        chord = grouped[pos_div]
        by_dur = {}
        for nt, dur_div in chord:
            by_dur.setdefault(dur_div, []).append(nt)
        for dur_div in sorted(by_dur.keys(), reverse=True):
            sub_chord = by_dur[dur_div]
            placed = -1
            for vi, end_pos in enumerate(voice_end):
                if pos_div >= end_pos:
                    placed = vi
                    break
            if placed < 0:
                placed = len(voices)
                voices.append([])
                voice_end.append(0)
            voices[placed].append((pos_div, dur_div, sub_chord))
            voice_end[placed] = pos_div + dur_div
    return voices


def _emit_note_element(m, midi, chunk, tname, dotted, voice, is_chord, tie_start, tie_stop):
    step, alter, octave = midi_to_step(midi)
    n = ET.SubElement(m, "note")
    if is_chord:
        ET.SubElement(n, "chord")
    p = ET.SubElement(n, "pitch")
    ET.SubElement(p, "step").text = step
    if alter:
        ET.SubElement(p, "alter").text = "1"
    ET.SubElement(p, "octave").text = str(octave)
    ET.SubElement(n, "duration").text = str(chunk)
    if tie_stop:
        ET.SubElement(n, "tie", type="stop")
    if tie_start:
        ET.SubElement(n, "tie", type="start")
    ET.SubElement(n, "voice").text = voice
    ET.SubElement(n, "type").text = tname
    if dotted:
        ET.SubElement(n, "dot")
    if tie_start or tie_stop:
        notations = ET.SubElement(n, "notations")
        if tie_stop:
            ET.SubElement(notations, "tied", type="stop")
        if tie_start:
            ET.SubElement(notations, "tied", type="start")


def build_musicxml(notes, bpm, title):
    eff_bpm = bpm if bpm > 0 else 60.0
    bnotes = seconds_to_beats(notes, eff_bpm)
    bars = split_bars(bnotes)
    midis = sorted(nt["midi"] for nt in bnotes)
    use_bass = bool(midis) and midis[len(midis) // 2] < 57
    score = ET.Element("score-partwise", version="3.1")
    work = ET.SubElement(score, "work")
    ET.SubElement(work, "work-title").text = title or "Hue"
    plist = ET.SubElement(score, "part-list")
    sp = ET.SubElement(plist, "score-part", id="P1")
    ET.SubElement(sp, "part-name").text = "Hue"
    part = ET.SubElement(score, "part", id="P1")
    bar_len = DIVISIONS * BEATS_PER_BAR
    for bi, bar in enumerate(bars):
        m = ET.SubElement(part, "measure", number=str(bi + 1))
        if bi == 0:
            attr = ET.SubElement(m, "attributes")
            ET.SubElement(attr, "divisions").text = str(DIVISIONS)
            key = ET.SubElement(attr, "key")
            ET.SubElement(key, "fifths").text = "0"
            tm = ET.SubElement(attr, "time")
            ET.SubElement(tm, "beats").text = str(BEATS_PER_BAR)
            ET.SubElement(tm, "beat-type").text = "4"
            clef = ET.SubElement(attr, "clef")
            ET.SubElement(clef, "sign").text = "F" if use_bass else "G"
            ET.SubElement(clef, "line").text = "4" if use_bass else "2"
            direction = ET.SubElement(m, "direction", placement="above")
            dtype = ET.SubElement(direction, "direction-type")
            metro = ET.SubElement(dtype, "metronome")
            ET.SubElement(metro, "beat-unit").text = "quarter"
            ET.SubElement(metro, "per-minute").text = f"{eff_bpm:g}"
            ET.SubElement(direction, "sound", tempo=f"{eff_bpm:g}")
        if not bar:
            append_rest(m, bar_len, voice="1")
            continue
        voices = _assign_voices(bar)
        for vi, events in enumerate(voices):
            voice_id = str(vi + 1)
            if vi > 0:
                backup = ET.SubElement(m, "backup")
                ET.SubElement(backup, "duration").text = str(bar_len)
            used = 0
            for pos_div, dur_div, chord in events:
                if pos_div > used:
                    append_rest(m, min(pos_div, bar_len) - used, voice=voice_id)
                    used = pos_div
                if used >= bar_len:
                    break
                parts = _decompose_divs(min(dur_div, bar_len - used))
                for pi, (chunk, tname, dotted) in enumerate(parts):
                    for ci, nt in enumerate(chord):
                        t_stop = bool(nt.get("tie_stop")) if pi == 0 else True
                        t_start = bool(nt.get("tie_start")) if pi == len(parts) - 1 else True
                        _emit_note_element(
                            m,
                            nt["midi"],
                            chunk,
                            tname,
                            dotted,
                            voice_id,
                            ci > 0,
                            t_start,
                            t_stop,
                        )
                used += sum(p[0] for p in parts)
            remain = bar_len - used
            if remain > 0:
                append_rest(m, remain, voice=voice_id)
    return '<?xml version="1.0" encoding="UTF-8"?>\n' + ET.tostring(score, encoding="unicode")
