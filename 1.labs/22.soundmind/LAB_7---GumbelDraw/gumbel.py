#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 22, step 7: the draw as the Gumbel-max trick. To draw code k with
# odds 2^(logit_k / 16), add to each logit its own random noise and take
# the largest: no sum of weights, no search. The noise is Gumbel's,
# -ln(-ln u) for a uniform u, here in 1/256 bits, from a table.
#
#   python3 gumbel.py table      the noise table: 4.sw/examples/gumbel_table.h
#                                and the RTL's, 2.rtl/1.lib/nn/gumbel_pkg.sv
#   python3 gumbel.py check      are both what gumbel.py table would write?
#   python3 gumbel.py tune <seed>   what the chip composes from that seed,
#                                as quant.py tune, with this draw
#   python3 gumbel.py prove      does it draw with the odds 2^(logit / 16)?
#                                chi-square tests on the composer's logits
#
# The noise of a 32-bit random number u (xorshift32, never 0), one table
# of 832 entries:
#   u < 2^31   entry u >> 23: the low half, 256 steps of u
#   else       the top end of u, where the large noise is, in steps that
#              halve. v = ~u, z = its leading zeros (1 to 32):
#     z <= 4   m = the 5 bits below its leading one: entry 256 + 32 (z - 1) + m
#     z > 4    m = the 4 bits below it: entry 384 + 16 (z - 5) + m
# Most winners' noise lies in the first 4 octaves. 32 steps there, not
# 16, halve the table's bias.
# Each entry: the noise's mean over its u, rounded.
#
# NumPy and quant.py (step 1) only.

import math
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.join(HERE, "..", "LAB_1---Int8C"))
import quant  # noqa: E402

c, markov = quant.c, quant.markov
P, L = quant.P, quant.L
SW = markov.SW
H_OUT = os.path.join(SW, "examples", "gumbel_table.h")
SV_OUT = os.path.join(HERE, "..", "..", "..", "2.rtl", "1.lib", "nn", "gumbel_pkg.sv")
SCALE = 256 / math.log(2)  # nats to 1/256 bits
ENTRIES = 832


def g_nats(u):
    """Gumbel noise of uniform u in (0, 1)"""
    return -np.log(-np.log(u))


def bucket(i):
    """the u of entry i: (first, last), integers"""
    if i < 256:
        return max(i << 23, 1), ((i + 1) << 23) - 1
    if i < 384:
        z, b, m = 1 + ((i - 256) >> 5), 5, (i - 256) & 31
    else:
        z, b, m = 5 + ((i - 384) >> 4), 4, (i - 384) & 15
    if z == 32:  # v = 0
        return (0xFFFFFFFF, 0xFFFFFFFF) if m == 0 else None
    t = 31 - z  # the leading one of v
    if t >= b:
        lo_v, hi_v = (2**b + m) << (t - b), ((2**b + m + 1) << (t - b)) - 1
    elif m & ((1 << (b - t)) - 1):  # no such v: unused
        return None
    else:
        lo_v = hi_v = (2**b + m) >> (b - t)
    return 0xFFFFFFFF - hi_v, 0xFFFFFFFF - lo_v


def table():
    t = []
    for i in range(ENTRIES):
        b = bucket(i)
        if b is None:
            t.append(0)
            continue
        a, e = b
        n = e - a + 1
        u = np.linspace(a, e, 4097) if n > 4097 else np.arange(a, e + 1, dtype=np.float64)
        t.append(int(round(float(SCALE * g_nats((u + 0.5) / 2**32).mean()))))
    return t


def index(u):
    """the entry of u, as the C and the RTL find it"""
    if u < 1 << 31:
        return u >> 23
    v = ~u & 0xFFFFFFFF
    z = 32 - v.bit_length()
    if z <= 4:
        return 256 + ((z - 1) << 5) + (((v << z) >> 26) & 31)
    m = ((v << z) >> 27) & 15 if v else 0
    return 384 + ((z - 5) << 4) + m


T = table()


def noise(u):
    return T[index(u)]


def pick(chip, lq, codes):
    """the Gumbel-max draw: the first of the largest 16 logit + noise"""
    best, k = None, None
    for code in codes:
        s = 16 * int(lq[code]) + noise(chip.random())
        if best is None or s > best:
            best, k = s, code
    return k


def tune(q, seed):
    """[(MIDI note or 0, sixteenths)], as composer_gumbel.c makes them"""
    chip = markov.Chip(seed)
    win = q["window"]
    hp, hl = [c.EDGE] * win, [c.EDGE] * win
    out = []
    while len(out) < markov.MAX_NOTES:
        x = np.array([j * (P + L) + hp[-1 - j] for j in range(win)] +
                     [j * (P + L) + P + hl[-1 - j] for j in range(win)])
        lq = quant.logits(q, x)
        p = pick(chip, lq[:P], range(P))
        if p == c.EDGE:
            break
        n = pick(chip, lq[P:], range(1, L))  # a length is never the edge
        hp, hl = hp[1:] + [p], hl[1:] + [n]
        out.append((0 if p == markov.REST else markov.BASE + p - 2 + markov.LOW, markov.LENS[n - 1]))
    return out


# ---- the proof ---------------------------------------------------------

def q_gamma(a, x):
    """the upper regularized gamma function Q(a, x): a chi-square's p-value"""
    if x <= 0:
        return 1.0
    if x < a + 1:  # series for P
        s = term = 1.0 / a
        for n in range(1, 500):
            term *= x / (a + n)
            s += term
        return 1.0 - s * math.exp(-x + a * math.log(x) - math.lgamma(a))
    b, cc, d = x + 1 - a, 1e300, 1 / (x + 1 - a)  # continued fraction for Q
    h = d
    for n in range(1, 500):
        an = -n * (n - a)
        b += 2
        d = an * d + b
        d = 1 / d if d else 1e300
        cc = b + an / cc if cc else 1e300
        h *= d * cc
    return math.exp(-x + a * math.log(x) - math.lgamma(a)) * h


def chi2(counts, p):
    """chi-square of counts against odds p, codes merged until 5 expected"""
    n = counts.sum()
    order = np.argsort(p)
    e_acc = c_acc = 0.0
    stat, dof = 0.0, -1
    for k in order:
        e_acc += n * p[k]
        c_acc += counts[k]
        if e_acc >= 5:
            stat += (c_acc - e_acc) ** 2 / e_acc
            dof += 1
            e_acc = c_acc = 0.0
    if e_acc > 0:  # the rest joins the last group
        stat += (c_acc - e_acc) ** 2 / max(e_acc, 1e-12)
    return stat, max(dof, 1)


def prove(q, windows=200, draws=100000, gain=1.0, say=True):
    """For windows of the songs: the counts of pitch draws by noise
    against the model's odds, 2^(logit / 16). gain: the noise scaled, for
    a wrong draw the test must catch"""
    rng = np.random.default_rng(1)
    x = c.examples(c.songs(), q["window"])[0].numpy()
    noise_all = np.round(np.array(T, dtype=np.float64) * gain).astype(np.int64)
    pv = []
    total, dofs = 0.0, 0  # all windows in one chi-square
    total1, dofs1 = 0.0, 0  # the same counts against step 1's rounded odds
    for w in range(windows):
        lq = quant.logits(q, x[w * 37 % len(x)][None])[0]
        odds = 2.0 ** (lq[:P] / 16.0)
        odds /= odds.sum()
        wp, _ = quant.weights(lq)
        p1 = np.array(wp, dtype=np.float64) / sum(wp)
        u = rng.integers(1, 1 << 32, size=(draws, P), dtype=np.int64)
        v = (~u) & 0xFFFFFFFF
        z = np.where(v > 0, 31 - np.floor(np.log2(np.maximum(v, 1))).astype(np.int64), 32)
        top = np.where(z <= 4, 256 + ((z - 1) << 5) + (((v << z) >> 26) & 31),
                       384 + ((z - 5) << 4) + np.where(v > 0, ((v << z) >> 27) & 15, 0))
        idx = np.where(u < (1 << 31), u >> 23, top)
        k = np.argmax(16 * lq[:P].astype(np.int64)[None, :] + noise_all[idx], axis=1)
        counts = np.bincount(k, minlength=P).astype(np.float64)
        stat, dof = chi2(counts, odds)
        pv.append(q_gamma(dof / 2, stat / 2))
        total, dofs = total + stat, dofs + dof
        stat, dof = chi2(counts, np.where(p1 > 0, p1, odds))
        total1, dofs1 = total1 + stat, dofs1 + dof
    pv = np.sort(np.array(pv))
    # the p-values of a fair draw are uniform: Kolmogorov-Smirnov
    ks = max(np.max(np.arange(1, len(pv) + 1) / len(pv) - pv), np.max(pv - np.arange(len(pv)) / len(pv)))
    p_all = q_gamma(dofs / 2, total / 2)
    ks_lim = 1.95 / math.sqrt(len(pv))  # its 0.1% limit
    ok = p_all > 0.001 and ks < ks_lim  # a fair draw fails 1 run in 500
    if not say:
        return ok, ks
    print(f"gumbel.py prove: {windows} windows of the songs, {draws} pitch draws each")
    print(f"  chi-square against the odds 2^(logit/16), all windows: {total:.0f} for {dofs} "
          f"degrees of freedom, p = {p_all:.2f}")
    print(f"  window by window: p-values {pv[0]:.3f} (lowest), {np.median(pv):.2f} (median); "
          f"{int((pv < 0.01).sum())} below 0.01 (a fair draw: about {len(pv) / 100:.0f})")
    print(f"  are the p-values uniform, as for a fair draw? Kolmogorov-Smirnov D = {ks:.3f} "
          f"(0.1% limit {ks_lim:.3f})")
    z1 = (total1 - dofs1) / math.sqrt(2 * dofs1)
    print(f"  against step 1's odds (rounded in its 16-entry table): {total1:.0f} for {dofs1}, "
          f"{z1:.1f} sigma off: 20 million draws see step 1's rounding")
    return ok, ks


# ---- the files -----------------------------------------------------------

def nums(vals, per=12, indent="    "):
    lines = [", ".join(f"{v}" for v in vals[i:i + per]) for i in range(0, len(vals), per)]
    return ",\n".join(indent + s for s in lines)


def header():
    return f"""// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

// Generated by 1.labs/22.soundmind/LAB_7---GumbelDraw/gumbel.py: do not edit.
// Gumbel noise, -ln(-ln u), in 1/256 bits, for a 32-bit random u:
//   u < 2^31: entry u >> 23
//   else: v = ~u, z = its leading zeros, and the bits below its
//   leading one: z <= 4, m = 5 bits: entry 256 + 32 (z - 1) + m;
//   z > 4, m = 4 bits: entry 384 + 16 (z - 5) + m

#ifndef GUMBEL_TABLE_H
#define GUMBEL_TABLE_H

static const int16_t gumbel_noise[{ENTRIES}] = {{
{nums(T)}}};

#endif  // GUMBEL_TABLE_H

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
"""


def sv():
    rows = "\n".join(f"      {f"10'd{i}:":<9}return {'' if v >= 0 else '-'}16'sd{abs(v)};"
                     for i, v in enumerate(T))  # aligned as run-format.sh does
    return f"""// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Generated by gumbel.py: do not edit. Lab 22, step 7: Gumbel noise,
// -ln(-ln u), in 1/256 bits, for a 32-bit random u: its entry of the
// table, and the table ({ENTRIES} entries: a ROM, one block RAM).
//==========================================================================

package gumbel_pkg;

  typedef logic [9:0] entry_t;

  typedef logic signed [15:0] noise_t;

  // u < 2^31: u >> 23. Else, of v = ~u: the zeros before its leading
  // one (z - 1, 0 to 31) and the bits after it.
  // z <= 4: 5 bits (m5), entry 256 + 32 (z - 1) + m5
  // z > 4: 4 bits (m4), entry 384 + 16 (z - 5) + m4
  function automatic entry_t entry(logic [31:0] u);
    logic [30:0] v;
    logic [ 4:0] lead;  // z - 1
    logic [ 4:0] m5;  // the 5 bits after its leading one
    logic [ 3:0] m4;  // the 4 bits after it
    v    = ~u[30:0];
    lead = 5'd31;
    for (int b = 0; b < 31; b++) begin
      if (v[b] == 1'b1) begin
        lead = 5'(30 - b);
      end
    end
    m5 = 5'((v << lead) >> 25);
    m4 = m5[4:1];
    if (u[31] == 1'b0) begin
      return entry_t'(u[30:23]);
    end
    if (lead < 5'd4) begin
      return entry_t'(256) + entry_t'({{lead[1:0], m5}});
    end
    return entry_t'(384) + entry_t'({{lead - 5'd4, m4}});
  endfunction

  function automatic noise_t noise(entry_t e);
    case (e)
{rows}
      default: return '0;
    endcase
  endfunction

endpackage : gumbel_pkg

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: soundmind: music by machine learning
// -----------------------------------------------------------------------------
"""


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    if cmd == "table":
        for path, text in ((H_OUT, header()), (SV_OUT, sv())):
            with open(path, "w", encoding="utf-8", newline="\n") as f:
                f.write(text)
        print(f"gumbel.py: {ENTRIES} entries, {min(T)} to {max(T)}")
    elif cmd == "check":
        for path, text in ((H_OUT, header()), (SV_OUT, sv())):
            with open(path, encoding="utf-8") as f:
                if f.read() != text:
                    sys.exit(f"gumbel.py: {os.path.basename(path)} is stale: gumbel.py table")
        print("gumbel.py: the tables are up to date")
    elif cmd in ("tune", "prove"):
        import torch
        ck = torch.load(os.path.join(HERE, "..", "LAB_1---Int8C", "composer.pt"))
        m = c.EmbedComposer(ck["hidden"], ck["window"], e=ck["e"])
        m.load_state_dict(ck["state"])
        m.eval()
        data = c.songs()
        q = quant.build(m, c.examples(data, ck["window"])[0].numpy())
        if cmd == "tune":
            notes = tune(q, int(sys.argv[2]))
            print(" ".join(f"{k}.{n}" for k, n in notes))
        else:
            ok, _ = prove(q)
            bad, ks = prove(q, windows=50, gain=0.95, say=False)  # 5% too greedy
            print(f"  a wrong draw, the noise 5% too small: D = {ks:.3f}, "
                  f"{'caught' if not bad else 'NOT caught'}")
            if not ok or bad:
                sys.exit("gumbel.py prove: FAIL")
            print("gumbel.py prove: PASS")
    else:
        sys.exit("usage: gumbel.py table | check | tune <seed> | prove")


if __name__ == "__main__":
    main()
