#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
r"""The player's other playlists: every sound the board makes in labs 15 to
22, from the labs' own RTL, firmware code and models, to sounds/ and
sounds.json.

  python3 make_sounds.py              # all: about 2 minutes on 16 cores
  python3 make_sounds.py --benches    # and lab 19's benches first: 13 more
  python3 make_sounds.py lab15 lab22  # only these lists (the rest kept)
  python3 make_sounds.py arranged     # the arrangements (../arrangements/build/flac)
  python3 make_sounds.py --levels     # only the loudness of the MP3s here, again

Needs Verilator, a C compiler, ffmpeg (libmp3lame), Python 3 with NumPy
and PyTorch (lab 22's composers). The work goes to $WORK (default
~/.cache/edubos5-player), deleted with --clean.

How each list is made (the samples are the board's, then MP3):
  lab15-lab18  render/render_lab*.sv (part 4's in its 2.sim/): the chip's
               own player and synth, its Gowin project's files, the
               buttons as plusargs; no PLL, no I2S, so a loop takes
               seconds. Checked sample by sample against each lab's
               bench .wav: the same samples.
  lab18 MOD    mod_ref.py's orders (the firmware's twin) into a port of
               the bench's wavetable_model.sv; the firmware's orders may
               come up to 12 samples (0.5 ms) later.
  lab19        the parts' benches (run-sim.sh, Verilator, the whole test
               tune; --benches runs them, else their last output/*.wav);
               TetriSaraj's effects from make_fx.py.
  eduSOC       beeps, sid, organ: the eduSOC bench's speaker, one loop
               each, from $SOC_WORK (default $WORK/soc), made first by
                 APPS="beeps sid organ" WAV=1 MELODY_MS=13300 \
                 WORK=$SOC_WORK bash 5.sim/2.soc-rtl/run-soc.sh
               (Verilator; left out when missing). Their tune: the chips'
               tempo, a unit 163 ms.
  lab22        the models' tunes (rules.py, markov.py, quant.py,
               gumbel.py: the C's own notes) through render/tune_wav.c,
               the firmware's synth.h.
  arranged     not the board: arrange.py render's FLACs (../arrangements/build/flac, the
               sample bank of real instruments), mono, 32 kHz. The last track is
               the board's (step 9): bank2board.py's bank, arranger.py render
               (the firmware's twin and the voices of wavetable_model.sv).
MP3: mono, 64 kb/s, resampled (soxr) to the nearest MP3 rate: 24 107 Hz
to 24 000, 49 716 to 48 000. Every browser plays it.

Loudness: every track plays at -19 LUFS (EBU R128, integrated). Each MP3 is
measured (ffmpeg ebur128, true peak too) and its item in sounds.json gets
the gain in dB the page applies: linear, the samples' shape kept. Where the
gain would lift the true peak above -1 dBTP, the board's tracks take less
gain (they stay a little quieter); the arrangements keep the gain and the
page limits their peaks ("limit"). A clip under 1 s is measured played 10
times over; an "-error" track (a residual) takes its sound's gain, so it
stays as small as it is.
"""

import json
import os
import re
import shutil
import struct
import subprocess
import sys
import wave
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
LABS = os.path.join(REPO, "1.labs")
WORK = os.environ.get("WORK", os.path.expanduser("~/.cache/edubos5-player"))
SOC_WORK = os.environ.get("SOC_WORK", os.path.join(WORK, "soc"))
OUT = os.path.join(HERE, "sounds")
JOBS = os.cpu_count() or 4
RATE = 108e6 / (64 * 70)  # csr.i2s.rate: 24 107.14 Hz
MODELS = os.path.join(REPO, "5.sim", "0.models")
GH = "https://github.com/chili-chips/eduBOS5/tree/main/1.labs/"


def run(cmd, cwd=None, out=None):
    r = subprocess.run(cmd, cwd=cwd, capture_output=True, text=out is None)
    if r.returncode:
        sys.exit(f"make_sounds: {' '.join(cmd)}: exit {r.returncode}\n{r.stdout}{r.stderr}")
    return r.stdout


def write_wav(path, samples, rate, width=2):
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(width)
        w.setframerate(round(rate))
        w.writeframes(struct.pack(f"<{len(samples)}h", *samples))


def read_wav(path):
    """Mono samples (the left channel), the rate."""
    with wave.open(path) as w:
        ch, width, rate, n = w.getnchannels(), w.getsampwidth(), w.getframerate(), w.getnframes()
        raw = w.readframes(n)
    if width == 1:  # 8-bit unsigned
        s = [(b - 128) * 256 for b in raw]
    else:
        s = list(struct.unpack(f"<{n * ch}h", raw))
    return s[::ch], rate


TARGET = -19.0      # LUFS, integrated
CEILING = -1.0      # dBTP
SHAPED = {"arranged"}   # lists not made by the board: a limiter may hold their peaks


def loudness(mp3, sec):
    """Integrated loudness (LUFS) and true peak (dBTP) of an MP3."""
    loop = ["-stream_loop", "9"] if sec < 1 else []
    r = subprocess.run(["ffmpeg", "-hide_banner", "-nostats", *loop, "-i", mp3, "-af", "ebur128=peak=true",
                        "-f", "null", "-"], capture_output=True, text=True)
    i = re.findall(r"I:\s+(-?[\d.]+) LUFS", r.stderr)
    tp = re.findall(r"Peak:\s+(-?[\d.]+|-inf) dBFS", r.stderr)
    return float(i[-1]), float(tp[-1])


def levels(lst, items):
    """Each item's gain to TARGET (dB), its loudness before; see the header."""
    def one(it):
        it["lufs"], it["tp"] = loudness(os.path.join(HERE, it["file"]), it["sec"])
    with ThreadPoolExecutor(JOBS) as pool:
        list(pool.map(one, items))
    by_id = {it["id"]: it for it in items}
    for it in items:
        g = TARGET - it["lufs"]
        it.pop("limit", None)
        if it["tp"] + g > CEILING:
            if lst in SHAPED:
                it["limit"] = 1
            else:
                g = CEILING - it["tp"]
        it["gain"] = round(g, 1)
    for it in items:
        base = by_id.get(it["id"].removesuffix("-error"))
        if it["id"].endswith("-error") and base:
            it["gain"] = base["gain"]
            it.pop("limit", None)
    for it in items:
        it["lufs"] = round(it["lufs"], 1)
        del it["tp"]


def encode(wav, mp3):
    """MP3, mono 64 kb/s, at the nearest MP3 rate (resampled, the pitch kept)."""
    with wave.open(wav) as w:
        rate = w.getframerate()
    mp3_rate = min((8000, 11025, 12000, 16000, 22050, 24000, 32000, 44100, 48000),
                   key=lambda r: abs(r - rate))
    os.makedirs(os.path.dirname(mp3), exist_ok=True)
    run(["ffmpeg", "-y", "-v", "error", "-i", wav, "-ac", "1",
         "-af", f"aresample=resampler=soxr:osr={mp3_rate}",
         "-c:a", "libmp3lame", "-b:a", "64k", "-map_metadata", "-1", mp3])


#--------------------------------------
# Labs 15 to 18: the renderers in Verilator
#--------------------------------------

def gprj(path, top):
    """The Gowin project's .sv files, in its order, less its top."""
    text = open(path).read()
    d = os.path.dirname(path)
    files = [os.path.normpath(os.path.join(d, p)) for p in re.findall(r'path="([^"]*\.sv)"', text)]
    return [f for f in files if os.path.basename(f) != top + ".sv"]


def verilate(top, files):
    obj = os.path.join(WORK, top)
    exe = os.path.join(obj, "V" + top)
    run(["verilator", "--binary", "--timing", "--timescale", "1ns/1ps", "-O2", "-Wno-fatal",
         "-Wno-lint", "-Wno-style", "--top-module", top, "-Mdir", obj,
         os.path.join(MODELS, "gowin_prims.sv"), *files])
    return exe


def render(exe, args, wav, col=0):
    txt = wav[:-4] + ".txt"
    os.makedirs(os.path.dirname(wav), exist_ok=True)
    run([exe, *[f"+{k}={v}" for k, v in args.items()], f"+out={txt}"], cwd=os.path.dirname(exe))
    with open(txt) as f:
        s = [int(line.split()[col]) for line in f]
    os.remove(txt)
    write_wav(wav, s, RATE)


WAVES15 = [(4, "Sine (table)", "power-up", "a 256-entry quarter table"),
           (5, "Sine (CORDIC)", "S1 once", "cordic_rotate: the envelope in its start vector"),
           (0, "Square", "S1 twice", "the phase's top bit; hear the aliasing on high notes"),
           (1, "Saw", "S1 3 times", "the phase itself"),
           (2, "Triangle", "S1 4 times", "the phase folded"),
           (3, "Pulse", "S1 5 times", "a quarter of the period high")]
MODES16 = [(0, "Low-pass", "power-up"), (1, "Band-pass", "S1 once"), (2, "High-pass", "S1 twice"),
           (3, "Notch", "S1 3 times"), (4, "One-pole low-pass", "S1 4 times")]
PRESETS17 = [("Jazz organ", "drawbars 88 8000 000"), ("Full organ", "drawbars 88 8888 888"),
             ("Hollow", "drawbars 00 8080 800: odd harmonics, a clarinet"),
             ("Square, additive", "odd harmonics 1/3, 1/5 ... 1/15"),
             ("Square, lab 15's", "from the phase, to compare"),
             ("Saw, additive", "16 harmonics 1/2, 1/3 ... 1/16"),
             ("Saw, lab 15's", "from the phase, to compare"),
             ("Pluck", "8 harmonics, the high ones die first"),
             ("Bell", "Risset's bell: 11 partials, not whole multiples")]
SCENES18 = [("Tune with drum", "the string recording, a drum on each note"),
            ("Chords", "each note a major chord: 3 voices and the drum"),
            ("Two octaves up", "the step near 4: aliasing"),
            ("Two octaves down, stairs", "no line between samples")]
FX18 = [("Dry", "power-up"), ("Delay", "S1 once: the tune again, late"), ("Chorus", "S1 twice"), ("Reverb", "S1 3 times")]
SINES18 = [("Table, sin - x", "power-up"), ("Dithered table", "S1 once"),
           ("Coarse and fine tables", "S1 twice"), ("Table and a Taylor step", "S1 3 times")]


def presses(k):
    return "power-up" if k == 0 else "S1 once" if k == 1 else "S1 twice" if k == 2 else f"S1 {k} times"


def lab15_to_18(lists, jobs):
    """Builds the renderers, then every knob setting in parallel. Returns
    the list entries; the jobs fill their .wav files."""
    L = LABS
    tops = {
        "render_lab15": gprj(f"{L}/15.soundbeeps/1.gowin/lab_15.gprj", "lab_15"),
        "render_lab16": gprj(f"{L}/16.soundmath-minus/1.gowin/lab_16.gprj", "lab_16"),
        "render_lab17": gprj(f"{L}/17.soundmath-plus/1.gowin/lab_17.gprj", "lab_17"),
        "render_lab18": [os.path.join(MODELS, "sdram_model.sv")] +
                        gprj(f"{L}/18.soundsprites/1.gowin/lab_18.gprj", "lab_18"),
        "render_lab18_4": gprj(f"{L}/18.soundsprites/LAB_4---Effects/1.gowin/lab_18_4.gprj", "lab_18_4"),
        "render_lab18_5": gprj(f"{L}/18.soundsprites/LAB_5---TableTricks/1.gowin/lab_18_5.gprj",
                               "lab_18_5"),
    }
    for t in tops:  # the renderers: in render/; part 4's beside its own bench
        tops[t].append(os.path.join(HERE, "render", t + ".sv") if t != "render_lab18_4" else
                       f"{L}/18.soundsprites/LAB_4---Effects/2.sim/render_lab18_4.sv")
    need = {t for t in tops if t.split("_")[1][:5] in lists}
    with ThreadPoolExecutor(JOBS) as pool:
        exe = dict(zip(need, pool.map(lambda t: verilate(t, tops[t]), need)))
    items = {k: [] for k in ("lab15", "lab16", "lab17", "lab18")}

    def add(lst, sid, title, by, note, top, args, col=0):
        wav = os.path.join(WORK, "wav", lst, sid + ".wav")
        items[lst].append({"id": sid, "title": title, "by": by, "note": note})
        jobs.append(lambda: render(exe[top], args, wav, col))

    if "lab15" in lists:
        for k, (w, name, by, note) in enumerate(WAVES15):
            for organ in (0, 1):
                env = "organ" if organ else "pluck"
                add("lab15", f"wave{w}-{env}", f"{name}, {env}",
                    f"lab_15 chip: {by}" + (", S2" if organ else ""),
                    f"{note}; the tune, then 4 chords; the speaker's (left) channel",
                    "render_lab15", {"wave": w, "organ": organ})
    if "lab16" in lists:
        for m, name, by in MODES16:
            for peak in (0, 1):
                corner = "peak (Q 8)" if peak else "soft (Q 1.4)"
                add("lab16", f"mode{m}-{'peak' if peak else 'soft'}", f"{name}, {corner}",
                    f"lab_16 chip: {by}" + (", S2" if peak else ""),
                    "a swept saw lead, then pulse bass, hard sync, ring-mod bell, noise hi-hat",
                    "render_lab16", {"mode": m, "peak": peak})
    if "lab17" in lists:
        for p, (name, note) in enumerate(PRESETS17):
            for perc in (0, 1):
                add("lab17", f"preset{p}" + ("-perc" if perc else ""),
                    name + (", organ percussion" if perc else ""),
                    f"lab_17 chip: {presses(p)}" + (", S2" if perc else ""),
                    note + ("; a struck 2 2/3' on each note" if perc else ""),
                    "render_lab17", {"preset": p, "perc": perc})
    if "lab18" in lists:
        for s, (name, note) in enumerate(SCENES18):
            add("lab18", f"scene{s}", name, f"lab_18 chip (parts 1, 2): {presses(s)}",
                note + "; block RAM or SDRAM (S2) sound the same", "render_lab18", {"scene": s})
        for f, (name, by) in enumerate(FX18):
            for ch in (0, 1):
                add("lab18", f"fx{f}" + ("-chords" if ch else ""), name + (", chords" if ch else ""),
                    f"part 4 chip: {by}" + (", S2" if ch else ""),
                    "the effect from a delay line in block RAM", "render_lab18_4",
                    {"effect": f, "chords": ch})
        for s, (name, by) in enumerate(SINES18):
            for err in (0, 1):
                add("lab18", f"sine{s}" + ("-error" if err else ""),
                    name + (": its error x 64" if err else ""),
                    f"part 5 chip: {by}" + (", S2" if err else ""),
                    "a tone glides 110 to 440 Hz and back" +
                    ("; only the error against a true sine" if err else ""),
                    "render_lab18_5", {"sel": s, "err_on": err})
    return items


#--------------------------------------
# Lab 18: the recordings and the MOD
#--------------------------------------

def lab18_extra(jobs):
    w = os.path.join(WORK, "wav", "lab18")
    src = os.path.join(LABS, "18.soundsprites", "1.gowin", "src")
    mod = os.path.join(LABS, "18.soundsprites", "LAB_3---ModPlayer")

    def recordings():
        os.makedirs(w, exist_ok=True)
        # sounds.py also writes its sounds_pkg.sv, the same again: into a copy
        tmp = os.path.join(WORK, "sounds")
        shutil.rmtree(tmp, ignore_errors=True)
        shutil.copytree(src, tmp)
        run([sys.executable, "-B", "sounds.py", "--wav", w], cwd=tmp)
        # the drum is one hit of 42 ms: alone, too short to hear as a drum; so 8 hits, an
        # eighth (326 ms, the chips' tempo) apart
        hit, rate = read_wav(os.path.join(w, "drum.wav"))
        gap = round(2 * 3929)
        out = [0] * (8 * gap)
        for k in range(8):
            for i, v in enumerate(hit):
                out[k * gap + i] = v if k % 4 == 0 else v * 3 // 4
        write_wav(os.path.join(w, "drum.wav"), out, rate)

    def song():
        tmp = os.path.join(WORK, "mod")
        os.makedirs(tmp, exist_ok=True)
        run([sys.executable, "-B", os.path.join(mod, "make_tune.py"), "-o",
             os.path.join(tmp, "BANJALUK.MOD"), os.path.join(REPO, "4.sw", "music", "banjaluka.mid")])
        ref = os.path.join(tmp, "BANJALUK")
        run([sys.executable, "-B", os.path.join(mod, "2.sim", "mod_ref.py"), "--rate", "24107",
             "-o", ref, os.path.join(tmp, "BANJALUK.MOD")])
        os.makedirs(w, exist_ok=True)
        write_wav(os.path.join(w, "banjaluka-mod.wav"), mod_samples(ref), RATE)

    jobs += [recordings, song]
    return [
        {"id": "string", "title": "The string recording", "by": "sounds.py: the ROM's samples",
         "note": "its attack, then its loop 40 times: what every voice plays from"},
        {"id": "drum", "title": "The drum recording", "by": "sounds.py: the ROM's samples",
         "note": "a hit of 42 ms, made from numbers: a skin's three modes and noise; here 8 times, "
                 "an eighth apart"},
        {"id": "banjaluka-mod", "title": "Banjaluka, as a MOD", "by": "part 3: mod_player.c, BANJALUK.MOD",
         "note": "make_tune.py: the tune, a bass, a drum and a late, softer copy of the tune on 4 voices"},
    ]


PCM_AT = 0x200000  # mod_player.c's recordings: a sample address
REL_STEP = 256     # wave_fade(256): the gain's fall a sample after a stop


def mod_samples(ref):
    """mod_ref.py's orders into synth_wavetable, as wavetable_model.sv
    computes it (the benches' scoreboard: equal to the RTL's samples)."""
    orders = []
    with open(ref + ".orders") as f:
        for line in f:
            if line.strip() and not line.startswith("#"):
                orders.append([int(x) for x in line.split()])
    with open(ref + ".pcm") as f:
        ram = [int(x) for x in f.read().split()]

    def rom(a):
        return ram[a - PCM_AT] if PCM_AT <= a < PCM_AT + len(ram) else 0

    class V:
        on = key = False
        k = frac = gain = step = 0
        first = last = ls = le = 0
        loop = False

    vs = [V() for _ in range(8)]

    def addr(v, k):
        intro = v.le - v.first
        if not v.loop or k < intro:
            return v.first + k
        return v.ls + (k - intro) % (v.le - v.ls)

    out, i = [], 0
    end = orders[-1][0] + int(RATE)  # the last notes fade
    for n in range(end):
        while i < len(orders) and orders[i][0] <= n:
            _, what, voice, step, level, first, last, ls, le = orders[i][:9]
            v = vs[voice]
            if what == 0:
                v.on = v.key = True
                v.k = v.frac = 0
                v.step, v.gain = step, level * 257
                v.first, v.last, v.ls, v.le, v.loop = first, last, ls, le, le != 0
            elif what == 1:
                v.key = False
            else:
                v.step, v.gain = step, level * 257
            i += 1
        total = 0
        for v in vs:
            if not v.on:
                continue
            adv = v.frac + v.step
            m = adv // 1024
            rem = m + 2 if v.loop else v.last - v.first - v.k
            last = False
            if rem < m + 2:
                if rem < 2:
                    v.on = False
                    continue
                last = True
            s0, s1 = rom(addr(v, v.k)), rom(addr(v, v.k + 1))
            total += ((s0 + (((s1 - s0) * v.frac + 512) >> 10)) * v.gain) >> 16
            v.k += m
            v.frac = adv % 1024
            if not v.key:
                v.gain = max(v.gain - REL_STEP, 0)
            if last or (not v.key and v.gain == 0):
                v.on = False
        out.append(max(-32767, min(32767, total)))
    return out


#--------------------------------------
# Lab 19: the benches' sound, the effects
#--------------------------------------

L19 = os.path.join(LABS, "19.soundblaster")
PARTS19 = [(1, "LAB_1---PortAsIs", "the port as it is", "197 909 samples differ from Nuked-OPL3"),
           (2, "LAB_2---HostRegsTimers", "host bus, registers, timers",
            "the OPL2 section 6 dB quieter, as the chip"),
           (3, "LAB_3---PhaseGen", "the phase generator (part 4, the tables: the same samples)",
            "every note's phase a step late; part 5's envelope differs a step"),
           (6, "LAB_6---Operator", "the operator, rhythm", "the drums: the left side exact"),
           (7, "LAB_7---Mix", "the channels, the mix (part 11, the small chip: the same samples)",
            "bit-exact with Nuked-OPL3")]
FX19 = [("START", "a game starts: E5, then A5, two bells"),
        ("LOCK", "a piece lands: a thud, a falling low tone, a click"),
        ("LINE", "a column clears: a rising whoosh, three bells"),
        ("LEVEL", "a new level: A4 C#5 E5 A5, rising bells"),
        ("OVER", "a life is lost: A4 E4 A3, a reedy tone that falls")]


def lab19(jobs, benches):
    w = os.path.join(WORK, "wav", "lab19")
    items = []

    def bench(n, d):
        if benches:  # about 6 minutes each, in parallel
            subprocess.run(["bash", os.path.join(L19, d, "2.sim", "run-sim.sh")],
                           env=dict(os.environ, SIMS="verilator"), capture_output=True, check=True)
        src = os.path.join(L19, d, "2.sim", "output", f"lab19_{n}.wav")
        s, rate = read_wav(src)
        if len(s) < 9 * rate:
            sys.exit(f"make_sounds: {src}: {len(s) / rate:.1f} s, not the whole tune: "
                     "run with --benches")
        os.makedirs(w, exist_ok=True)
        write_wav(os.path.join(w, f"part{n}.wav"), s, rate)
        if n == 7:  # the sections, from the bench's baseline
            at = 0
            with open(os.path.join(L19, d, "2.sim", "baseline.txt")) as f:
                for line in f:
                    p = line.split()
                    if len(p) == 4 and not line.startswith("#"):
                        write_wav(os.path.join(w, f"part7-{p[0]}.wav"), s[at:at + int(p[1])], rate)
                        at += int(p[1])

    for n, d, what, note in PARTS19:
        items.append({"id": f"part{n}", "title": f"Test tune, part {n}",
                      "by": f"part {n} chip: {what}", "note": f"9.5 s, 11 sections; {note}"})
        jobs.append(lambda n=n, d=d: bench(n, d))
    with open(os.path.join(L19, "LAB_7---Mix", "2.sim", "baseline.txt")) as f:
        names = [line.split()[0] for line in f if len(line.split()) == 4 and not line.startswith("#")]
    for name in names:
        if name != "init":
            items.append({"id": f"part7-{name}", "title": f"Test tune: {name}",
                          "by": "part 7 chip (and 11)", "note": "one section of the test tune"})

    def fx():
        tmp = os.path.join(WORK, "fx")
        run([sys.executable, "-B", os.path.join(L19, "LAB_9---TetriSaraj", "4.sdcard", "make_fx.py"),
             tmp, "--wav"])
        os.makedirs(w, exist_ok=True)
        for name, _ in FX19:
            shutil.copy(os.path.join(tmp, name + ".wav"), os.path.join(w, "fx-" + name.lower() + ".wav"))

    jobs.append(fx)
    for name, note in FX19:
        items.append({"id": "fx-" + name.lower(), "title": f"TetriSaraj effect: {name.lower()}",
                      "by": f"part 9: {name}.RAW by DMA", "note": note + "; 8 bits, 22 050 Hz"})
    return items


#--------------------------------------
# eduSOC: beeps, sid, organ, from the eduSOC bench's speaker
#--------------------------------------

SOC = {"lab15": ("beeps", 6.52, "beeps.c: the tune, plucked sines, then saw chords under a pulse"),
       "lab16": ("sid", 6.52, "sid.c: the low-pass, swept by the CPU"),
       "lab17": ("organ", 12.78, "organ.c: jazz, hollow, bell, then a chord of 27 partials")}


def soc(lst, jobs):
    app, secs, note = SOC[lst]
    src = os.path.join(SOC_WORK, "wav", app + ".wav")
    if not os.path.exists(src):
        print(f"make_sounds: no {src}: {app} left out (run-soc.sh WAV=1, see the header)")
        return []

    def cut():
        s, rate = read_wav(src)
        start = next(i for i, v in enumerate(s) if v != 0)
        n = int(secs * rate)
        if len(s) < start + n:
            sys.exit(f"make_sounds: {src}: shorter than a loop ({secs} s)")
        os.makedirs(os.path.join(WORK, "wav", lst), exist_ok=True)
        write_wav(os.path.join(WORK, "wav", lst, "soc-" + app + ".wav"), s[start:start + n], rate)

    jobs.append(cut)
    return [{"id": "soc-" + app, "title": f"eduSOC: {app}", "by": f"eduSOC: make load APP={app}",
             "note": note + f"; one loop, {secs:g} s"}]


#--------------------------------------
# Lab 22: the models' tunes on the firmware's synth
#--------------------------------------

L22 = os.path.join(LABS, "22.soundmind")
MODELS22 = [("rules", "LAB_0a---Rules/rules.py", "part 0a: rules.c", range(1, 6),
             "rules that a person wrote; the seed picks the range (voice, accordion, saz, violin, clarinet)"),
            ("markov", "LAB_0b---MarkovChain/markov.py", "part 0b: markov.c", range(1, 5),
             "a Markov chain: the next note from counts of the songs"),
            ("composer", "LAB_1---Int8C/quant.py", "parts 1, 3, 4: composer.c, composer_mac.c, composer_cfu.c",
             range(1, 5), "the int8 network: the same notes on the CPU, the MAC array, the MAC instruction"),
            ("gumbel", "LAB_7---GumbelDraw/gumbel.py", "part 7: composer_gumbel.c", range(1, 5),
             "the network, its next note drawn with Gumbel noise")]


def lab22(jobs):
    exe = os.path.join(WORK, "tune_wav")
    run(["cc", "-O2", "-std=c11", "-Wall", "-Wextra", "-Werror",
         "-I" + os.path.join(REPO, "4.sw", "examples"), "-o", exe,
         os.path.join(HERE, "render", "tune_wav.c")])
    w = os.path.join(WORK, "wav", "lab22")
    items = []

    def one(model, seed, sid):
        tune = run([sys.executable, "-B", os.path.join(L22, model), "tune", str(seed)])
        raw = subprocess.run([exe], input=tune.encode(), capture_output=True, check=True).stdout
        os.makedirs(w, exist_ok=True)
        write_wav(os.path.join(w, sid + ".wav"), list(struct.unpack(f"<{len(raw) // 2}h", raw)), RATE)

    for name, model, by, seeds, note in MODELS22:
        for seed in seeds:
            sid = f"{name}-{seed}"
            items.append({"id": sid, "title": f"{name.capitalize()}, tune {seed}", "by": by,
                          "note": f"{note}; seed {seed}"})
            jobs.append(lambda model=model, seed=seed, sid=sid: one(model, seed, sid))
    return items


#--------------------------------------
# Arranged: the models' tunes on real instruments (not the board)
#--------------------------------------

ARR = os.path.join(L22, "arrangements", "build", "flac")   # arrange.py render's FLACs, not in git
ARR_TUNES = {"composer": ("The network", "parts 1 to 4's composer"), "markov": ("The Markov chain", "part 0b")}
ARR_VERSIONS = {"1-clarinet": ("clarinet", "clarinet lead, saz under it, cello drone, def"),
                "2-cello": ("cello", "cello lead, a second clarinet voice over it, cello drone, def"),
                "3-ensemble": ("ensemble", "clarinet, then cello lead; saz, ud bass, two def players, cello drone"),
                "4-saz": ("saz", "saz lead, ud bass, two def players, cello drone"),
                "5-saz-clarinet": ("saz and clarinet", "saz lead, the clarinet answering; then clarinet "
                                   "lead, saz under it; ud bass, def, cello drone"),
                "6-voices": ("two voices", "female voice on \"a\", then male voice on \"u\"; saz under the "
                             "female voice, the clarinet answering the male; ud bass, def, cello drone")}


def arranged(jobs):
    w = os.path.join(WORK, "wav", "arranged")
    items = []
    for flac in sorted(f for f in os.listdir(ARR) if f.endswith(".flac")):
        sid = flac[:-5]
        model, seed, ver = re.match(r"(composer|markov)-seed(\d+)-(.*)$", sid).groups()
        who, by = ARR_TUNES[model]
        name, desc = ARR_VERSIONS[ver]
        items.append({"id": sid, "title": f"{who}, seed {seed}: {name}",
                      "by": f"{by}'s tune, arranged by arrange.py", "note": desc + "; the lead plays the "
                      "tune note for note (the saz, the cello and the male voice an octave down; the "
                      "clarinet too where the tune stays at D3 or above)"})

        def to_wav(flac=flac, sid=sid):
            os.makedirs(w, exist_ok=True)
            run(["ffmpeg", "-y", "-v", "error", "-i", os.path.join(ARR, flac), "-ac", "1",
                 "-af", "aresample=resampler=soxr:osr=32000", "-c:a", "pcm_s16le",
                 os.path.join(w, sid + ".wav")])
        jobs.append(to_wav)

    def board():  # step 9: the board's own tune, arrangement and voices
        lab = os.path.join(L22, "LAB_9---Arranger")
        bank = os.path.join(WORK, "BANK.BIN")
        run([sys.executable, "-B", os.path.join(lab, "bank2board.py"), bank])
        os.makedirs(w, exist_ok=True)
        run([sys.executable, "-B", os.path.join(lab, "arranger.py"), "render", "1", "3",
             os.path.join(w, "board-seed1-3-ensemble.wav"), "--bank", bank])
    items.append({"id": "board-seed1-3-ensemble", "title": "The board itself, seed 1: ensemble",
                  "by": "step 9: the board composes (step 7), arranges (arrange.h) and plays",
                  "note": "the downbeat by the board's perceptron; clarinet, then cello lead; saz, "
                  "ud bass, two def players, cello drone; 16 voices on the bank at 24 107 Hz, one "
                  "velocity layer, no reverb"})
    jobs.append(board)
    return items


#--------------------------------------
# The lists
#--------------------------------------

LISTS = {
    "lab15": ("Soundbeeps (lab 15)", "15.soundbeeps",
              "4 voices: 6 waveforms (S1) and 2 envelopes (S2), at 24 107 Hz. Rendered from the "
              "chip's own tune_player and synth_voices (render_lab15.sv): the samples the bench "
              "checks at the pins. Parts 1, 2, 4 build smaller chips of the same tune, in mono.",
              ["Part 7's tremolo, vibrato and FM: described, not built."]),
    "lab16": ("Soundmath-minus (lab 16)", "16.soundmath-minus",
              "The filter: 5 modes (S1), 2 corners (S2). Rendered from sid_player, synth_voices "
              "and synth_filter (render_lab16.sv), bit-exact.", []),
    "lab17": ("Soundmath-plus (lab 17)", "17.soundmath-plus",
              "Additive synthesis: 9 presets (S1), percussion (S2). Rendered from drawbar_player "
              "and synth_additive (render_lab17.sv), bit-exact.", []),
    "lab18": ("Soundsprites (lab 18)", "18.soundsprites",
              "Recordings played back as voices. The chips' sounds rendered bit-exact "
              "(render_lab18*.sv); the MOD through the bench's wave-table model.", []),
    "lab19": ("Soundblaster (lab 19)", "19.soundblaster",
              "The OPL3, part by part, on its test tune: each part's bench, the I2S pins, at "
              "49 716 Hz (48 000 here). TetriSaraj's effects: make_fx.py's files.",
              ["Part 8's MIDI and VGM songs from the card: sb_player_ref.py lists the writes, "
               "nothing renders them yet.",
               "Part 9's FM music: tetris_sb_ref.py lists only the key-ons.",
               "Part 10 is part 8 at the exact clock; part 12 is planned."]),
    "lab22": ("Soundmind (lab 22)", "22.soundmind",
              "The composers' tunes, from the Python twins (the C's own notes, checked by the "
              "benches) through the firmware's synth.h (tune_wav.c), at 24 107 Hz. "
              "The seeds the board plays first.",
              ["voice.c's phrase on lab 17's partials: the gains follow the CPU's timing; only "
               "an eduSOC run gives it, and tb_soc stops recording at \"voice: done\"."]),
    "arranged": ("Soundmind arranged: the models' tunes on real instruments", "22.soundmind/arrangements",
                 "Not the board's sound. Six of the models' tunes (the network, seeds 1, 3, 5, 8; the "
                 "Markov chain, seeds 3, 7), each arranged six ways by arrange.py for a small sevdah "
                 "group and played on lab 22's bank of real-instrument samples (CC0 and CC BY 4.0, "
                 "CREDITS.txt). The lead plays the tune note for note; the others accompany. The "
                 "last track is the board's own (step 9): its tune, its arrangement, its 16 voices, "
                 "modelled sample by sample.", []),
}


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    benches = "--benches" in sys.argv
    if "--levels" in sys.argv:
        path = os.path.join(HERE, "sounds.json")
        data = json.load(open(path, encoding="utf-8"))
        for x in data["lists"]:
            levels(x["id"], x["items"])
        with open(path, "w", encoding="utf-8") as f:
            json.dump(data, f, ensure_ascii=False, indent=1)
        report(data)
        return
    if "--clean" in sys.argv:
        shutil.rmtree(WORK, ignore_errors=True)
    lists = args or list(LISTS)
    os.makedirs(WORK, exist_ok=True)
    jobs = []
    items = lab15_to_18(lists, jobs)
    if "lab18" in lists:
        items["lab18"] += lab18_extra(jobs)
    if "lab19" in lists:
        items["lab19"] = lab19(jobs, benches)
    if "lab22" in lists:
        items["lab22"] = lab22(jobs)
    if "arranged" in lists:
        items["arranged"] = arranged(jobs)
    for lst in SOC:
        if lst in lists:
            items[lst] += soc(lst, jobs)
    with ThreadPoolExecutor(JOBS) as pool:
        for f in [pool.submit(j) for j in jobs]:
            f.result()

    path = os.path.join(HERE, "sounds.json")
    old = json.load(open(path)) if os.path.exists(path) else {"lists": []}
    keep = {x["id"]: x for x in old["lists"]}
    for lst in lists:
        name, lab, how, missing = LISTS[lst]
        shutil.rmtree(os.path.join(OUT, lst), ignore_errors=True)
        for it in items[lst]:
            wav = os.path.join(WORK, "wav", lst, it["id"] + ".wav")
            it["file"] = f"sounds/{lst}/{it['id']}.mp3"
            encode(wav, os.path.join(HERE, it["file"]))
            s, rate = read_wav(wav)
            it["sec"] = round(len(s) / rate, 1)
        levels(lst, items[lst])
        keep[lst] = {"id": lst, "name": name, "lab": GH + lab, "how": how, "missing": missing,
                     "items": items[lst]}
    data = {"lists": [keep[k] for k in LISTS if k in keep]}
    with open(path, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=1)
    size = sum(os.path.getsize(os.path.join(dp, f)) for dp, _, fs in os.walk(OUT) for f in fs)
    for x in data["lists"]:
        print(f"{x['id']}: {len(x['items'])} sounds, {sum(i['sec'] for i in x['items']):.0f} s")
    print(f"sounds/: {size / 1e6:.1f} MB")
    report(data)


def report(data):
    """Loudness as played (the MP3's and the page's gain): its spread, and who stays under."""
    out = [(it["lufs"] + it["gain"], x["id"] + "/" + it["id"]) for x in data["lists"] for it in x["items"]
           if "lufs" in it and not it["id"].endswith("-error")]
    lim = [x["id"] + "/" + it["id"] for x in data["lists"] for it in x["items"] if it.get("limit")]
    low = [f"{n} {v:.1f}" for v, n in sorted(out) if v < TARGET - 0.5]
    print(f"loudness as played: {min(out)[0]:.1f} to {max(out)[0]:.1f} LUFS; limited: {', '.join(lim) or 'none'}; "
          f"under {TARGET - 0.5:g} (peak-bound): {', '.join(low) or 'none'}")


if __name__ == "__main__":
    main()
