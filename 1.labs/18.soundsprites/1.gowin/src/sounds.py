#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Writes lab 18's recordings, made here from numbers, so they are ours:
# sounds_pkg.sv, a ROM of 4096 samples, 16 bits, two to a 32-bit word.
#   the string  samples 0 to 3071: a bowed tone with 20 harmonics. The first
#               2192 are the attack: it swells, bright and scratchy, then
#               settles. From 2192 on it repeats every 55 samples exactly,
#               so the loop, 2192 to 3071 (16 periods), has no seam
#   the drum    samples 3072 to 4095: one hit, a skin's three modes, its
#               pitch falling from 330 to 180 Hz, noise at the start;
#               played once
# The sample rate is eduSOC's, 24 107.14 Hz: the string's root is
# 24 107.14 / 55 = 438.31 Hz, a little under A4.
#
#   usage: python3 sounds.py [--wav DIR]   (in this folder; then
#          run-format.sh). --wav: also string.wav and drum.wav, to listen

import math
import pathlib
import random
import struct
import sys
import wave

RATE = 108e6 / (64 * 70)
PERIOD = 55  # the string's period in samples
STRING_N = 3072
LOOP_START = STRING_N - 16 * PERIOD  # 2192
DRUM_N = 1024
HARMONICS = 20  # 20 x 438 Hz = 8.8 kHz: under half the rate

rnd = random.Random(18)
amp = [0.0] + [1.0 / k**1.1 * (1.6 if k in (3, 4, 5) else 1.0) for k in range(1, HARMONICS + 1)]
phase = [0.0] + [rnd.uniform(0, 2 * math.pi) for _ in range(HARMONICS)]


def steady(n):
    return sum(amp[k] * math.sin(2 * math.pi * k * n / PERIOD + phase[k]) for k in range(1, HARMONICS + 1))


peak = max(abs(steady(n)) for n in range(PERIOD))
scale = 12000 / peak  # the loop peaks at 12000: 8 voices mix with room


def string(n):
    if n >= LOOP_START:
        return steady(n) * scale
    left = 1 - n / LOOP_START  # 1 at the start, 0 at the loop
    swell = min(1.0, n / 120)  # 5 ms up
    bright = sum(
        amp[k] * (1 + 0.8 * k / HARMONICS * left**3) * math.sin(2 * math.pi * k * n / PERIOD + phase[k])
        for k in range(1, HARMONICS + 1)
    )
    scratch = rnd.uniform(-1, 1) * 3000 * left**6
    return swell * bright * scale + scratch


skin = [0.0]  # the noise, a little low-passed


def drum(n):
    t = n / RATE
    f0, f1, tau = 330.0, 180.0, 0.010
    # the phase: the integral of a pitch falling from f0 to f1
    ph = 2 * math.pi * (f1 * t + (f0 - f1) * tau * (1 - math.exp(-t / tau)))
    # a skin's first three modes (1, 1.59, 2.14 x f), the high ones die first;
    # mostly above 250 Hz, so a small speaker plays it
    body = (math.sin(ph) * math.exp(-n / 420) + 0.45 * math.sin(1.59 * ph + 1.0) * math.exp(-n / 220)
            + 0.25 * math.sin(2.14 * ph + 2.0) * math.exp(-n / 150))
    w = rnd.uniform(-1, 1)
    skin[0] = 0.6 * skin[0] + 0.4 * w
    fade = (1 - n / DRUM_N) ** 2  # down to 0 at the end
    return (16000 * body + 7000 * skin[0] * math.exp(-n / 90) + 5000 * w * math.exp(-n / 12)) * fade


def q16(x):
    return max(-32767, min(32767, round(x)))


samples = [q16(string(n)) for n in range(STRING_N)] + [q16(drum(n)) for n in range(DRUM_N)]
words = [(samples[2 * i] & 0xFFFF) | ((samples[2 * i + 1] & 0xFFFF) << 16) for i in range(len(samples) // 2)]
rows = ",\n".join(f"      32'h{w:08x}" for w in words)  # one a line, as run-format.sh has it

text = f"""// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 18's recordings, written by sounds.py: made from numbers, ours.
//   A literal array, not a function in an initial loop: read_slang fills
//   such a ROM with the case default (yosys#6700).
//   4096 samples, 16 bits, two to a word: the even sample in the low half.
//     the string  0 to 3071: the attack, then a loop of 16 periods of 55
//                 samples (2192 to 3071): 438.31 Hz as recorded
//     the drum    3072 to 4095: one hit, played once
//==========================================================================

package sounds_pkg;

  import wavetable_pkg::*;

  localparam int SOUND_WORDS = {len(words)};
  localparam int ROOT_PERIOD = {PERIOD};  // the string's period: step 1.0 plays 24 107.14 / {PERIOD} Hz

  localparam sound_t STRING = '{{
      start      : saddr_t'(0),
      loop_start : saddr_t'({LOOP_START}),
      loop_end   : saddr_t'({STRING_N}),
      stop       : saddr_t'({STRING_N}),
      loop       : 1'b1
  }};
  localparam sound_t DRUM = '{{
      start      : saddr_t'({STRING_N}),
      loop_start : saddr_t'({STRING_N}),
      loop_end   : saddr_t'({STRING_N + DRUM_N}),
      stop       : saddr_t'({STRING_N + DRUM_N}),
      loop       : 1'b0
  }};

  // word a: samples 2a (low half) and 2a + 1
  localparam logic [31:0] SOUND_ROM[SOUND_WORDS] = '{{
{rows}
  }};

endpackage : sounds_pkg

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 18: soundsprites
// -----------------------------------------------------------------------------
"""

here = pathlib.Path(__file__).resolve().parent
(here / "sounds_pkg.sv").write_text(text, encoding="utf-8")
print(f"sounds_pkg.sv: {len(samples)} samples, loop {LOOP_START} to {STRING_N - 1}, peak {max(map(abs, samples))}")

if "--wav" in sys.argv:
    out = pathlib.Path(sys.argv[sys.argv.index("--wav") + 1])
    # the string: its attack, then the loop 40 times
    string_wav = samples[:STRING_N] + samples[LOOP_START:STRING_N] * 40
    for name, part in (("string", string_wav), ("drum", samples[STRING_N:])):
        with wave.open(str(out / f"{name}.wav"), "wb") as w:
            w.setnchannels(1)
            w.setsampwidth(2)
            w.setframerate(round(RATE))
            w.writeframes(struct.pack(f"<{len(part)}h", *part))
