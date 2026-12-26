#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
"""The song list for the player: every notes/*.txt to melodies.json.

  python3 make_list.py          # writes melodies.json, prints the mode table

It reads the songs with the library's own parser (tools/notes2mid.py), so
the bars and notes are the ones the .mid files hold. Repeats are played out.
Each song also gets its mode, worked out from its notes against the final.
"""

import json
import os
import sys
from collections import Counter

HERE = os.path.dirname(os.path.abspath(__file__))
LIB = os.path.join(HERE, "..", "0.data", "sevdah-melodies")
sys.path.insert(0, os.path.join(LIB, "tools"))
import notes2mid as n2m  # noqa: E402  (the library's parser)

# Modes: makam families, as close as 12 steps get. Checked in this order.
MODES = {
    "hijaz": ("Hijaz-like",
              "a half step above the final, then a wide step (an augmented 2nd): "
              "the sound most people call oriental"),
    "kurdi": ("Phrygian-like (Kürdi)",
              "a half step above the final, then a minor 3rd: dark and close"),
    "minor": ("minor-like (Bayati, Nihavend)",
              "a whole step, then a minor 3rd above the final: the sad, warm colour"),
    "major": ("major-like (Rast, Çargah)",
              "a whole step, then a major 3rd above the final: bright and open"),
    "narrow": ("few tones",
               "no 3rd above the final: too few notes to tell"),
}

LETTERS = "CDEFGAB"
ACC_TEXT = {-2: "bb", -1: "b", 0: "", 1: "#", 2: "x"}


def spellings(body):
    """The letter and octave of each note token, in order (the parser keeps
    only MIDI numbers; the letters make the names readable: C# or Db)."""
    out = []
    for tok in n2m.tokenize(body):
        p = tok.split(":", 1)[0]
        if ":" in tok and p and p[0] in "abcdefg":
            out.append((p[0], int(p[-1])))
    return out


def name_of(letter, octv, midi):
    alt = midi - (12 * (octv + 1) + n2m.STEP[letter])
    return letter.upper() + ACC_TEXT.get(alt, "?") + str(octv)


def play_events(head, bars):
    """Bars in play order, each a list of events for the player:
    n: name or "r" (rest) or "~" (tied on), p: MIDI or null,
    d: length in quarters (a fermata doubles it),
    s: how long the note sounds, ties added (only on a new note)."""
    out = []
    for b in n2m.unroll(bars):
        evs = []
        for kind, p, ln, ferm, name in b["events"]:
            d = float(ln * 4) * (2 if ferm else 1)
            e = {"n": {"note": name, "rest": "r", "tie": "~"}[kind],
                 "p": p if kind != "rest" else None, "d": round(d, 6)}
            if ferm:
                e["f"] = 1
            evs.append(e)
        out.append({"time": "%d/%d" % b["time"], "ev": evs})
    # Sounding lengths: a note lasts until the next note or rest (ties added)
    flat = [e for bar in out for e in bar["ev"]]
    for i, e in enumerate(flat):
        if e["n"] in ("r", "~"):
            continue
        s, j = e["d"], i + 1
        while j < len(flat) and flat[j]["n"] == "~":
            s += flat[j]["d"]
            j += 1
        e["s"] = round(s, 6)
    return out


def find_mode(bars):
    """The mode from the steps above the final (the last note), duration
    weighted. As rules.py counts: a b2 and a 3 make hijaz."""
    notes = [(e["p"], e["d"]) for bar in bars for e in bar["ev"] if e["p"] is not None]
    final = notes[-1][0]
    weight = Counter()
    for p, d in notes:
        weight[(p - final) % 12] += d
    if weight[1] and weight[4]:
        key = "hijaz"
    elif weight[1]:
        key = "kurdi"
    elif weight[3] == weight[4] == 0:
        key = "narrow"
    else:
        key = "major" if weight[4] > weight[3] else "minor"
    return key, final, sorted(weight)


def scale_names(bars, final, steps):
    """The scale as names, from the final up: the spelling used most."""
    seen = {}
    for bar in bars:
        for e in bar["ev"]:
            if e["p"] is not None and e["n"] != "~":
                step = (e["p"] - final) % 12
                seen.setdefault(step, Counter())[e["n"][:-1]] += 1
    return [seen[s].most_common(1)[0][0] if s in seen else "?" for s in steps]


def town(place):
    """A short place for the picker: 'Travnik (Bosanska iz Travnika)' to
    'Travnik'; the two spellings of Banja Luka and the Krajina made one."""
    t = place.split(" (")[0].replace(" in Bosnia", "").strip()
    if t.startswith("Turkish Croatia"):
        return "Bosnian Krajina"
    return {"Banjaluka": "Banja Luka", "Bosnia": "Bosnia (no town)",
            "Herzegovina": "Herzegovina (no town)"}.get(t, t)


def song(path):
    head, body = n2m.read_song(path)
    name = os.path.splitext(os.path.basename(path))[0]
    bars = n2m.compile_song(head, body, name)
    errs, _ = n2m.check_bars(bars, head, name)
    if errs:
        raise n2m.SongError("; ".join(errs))
    # The check against notes2mid: its own note count, ties merged
    _, _, mid_notes = n2m.to_events(head, bars)
    # Give every event its written name (the parser's events are lists)
    names = iter(spellings(body))
    for b in bars:
        for e in b["events"]:
            e.append(name_of(*next(names), e[1]) if e[0] == "note" else None)
    play = play_events(head, bars)
    attacks = sum(1 for bar in play for e in bar["ev"] if "s" in e)
    if attacks != len(mid_notes):
        raise n2m.SongError(f"{attacks} notes here, {len(mid_notes)} in the .mid")
    key, final, steps = find_mode(play)
    # Tempo in quarters a minute: bpm counts beats, a beat may be an eighth
    qpm = float(head["bpm"]) * float(n2m.beat_value(head) * 4)
    return {
        "file": name,
        "title": head["title"],
        "first_line": head.get("first_line", head["title"]),
        "collector": head["collector"],
        "volume": head.get("volume", ""),
        "number": head.get("number", ""),
        "page": head.get("page", ""),
        "place": head.get("place", ""),
        "town": town(head.get("place", "")),
        "singer": head.get("singer", ""),
        "source": head.get("source", ""),
        "tempo_text": head.get("tempo_text", ""),
        "bpm": float(head["bpm"]),
        "beat": head["beat"],
        "qpm": round(qpm, 3),
        "time": head["time"],
        "key": head["key"],
        "final": head.get("final", ""),
        "mode": key,
        "scale": scale_names(play, final, steps),
        "steps": steps,
        "printed_bars": len(bars),
        "notes": attacks,
        "bars": play,
    }, len(bars), len(mid_notes)


def main():
    notes_dir = os.path.join(LIB, "notes")
    songs, bad = [], 0
    for fn in sorted(os.listdir(notes_dir)):
        if not fn.endswith(".txt"):
            continue
        try:
            s, nbars, nnotes = song(os.path.join(notes_dir, fn))
        except (n2m.SongError, KeyError, ValueError, StopIteration) as e:
            print(f"error: {fn}: {e}")
            bad += 1
            continue
        # The same line notes2mid.py --check prints, to compare
        print(f"{s['file']}: {nbars} bars, {nnotes} notes, {s['mode']}")
        songs.append(s)
    data = {"modes": {k: {"name": v[0], "says": v[1]} for k, v in MODES.items()},
            "songs": songs}
    with open(os.path.join(HERE, "melodies.json"), "w", encoding="utf-8") as fh:
        json.dump(data, fh, ensure_ascii=False, separators=(",", ":"))
    # The table for the README
    count = Counter(s["mode"] for s in songs)
    print(f"\n{len(songs)} songs, {sum(s['notes'] for s in songs)} notes\n")
    print("| Mode | Songs |\n|---|---|")
    for k in MODES:
        if count[k]:
            print(f"| {MODES[k][0]} | {count[k]} |")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
