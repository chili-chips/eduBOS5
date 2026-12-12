#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# The HDMI labs' pictures of the screen, from the frame bench (tb_frames.sv):
# what each lab's top really sends, decoded from its TMDS symbols. PICS=1
# bash <lab>/2.sim/run-sim.sh runs the bench and calls this script.
#
#   draw-frames.py args <lab>               the bench's -G options for the lab
#   draw-frames.py draw <lab> <run> <doc>   the lab's pictures from the frames
#                                           in <run>, into <doc> (its 0.doc)
#   draw-frames.py mosaic <HDMI123> <png>   one frame of every lab, side by side
#
# <lab> is the lab's number, 0 to 7. Lab 1 runs the bench once per video
# mode: args prints one line per mode ("<mode> <options>"). The pictures:
#   lab 0     frame.png    the test pattern, frame 60
#   lab 1     modes.png    the pattern in the five modes, to scale, with
#                          their blanking
#   lab 2..7  <name>.gif   the game, every few frames, as a player sees it:
#                          the screen, S1, S2 and the six LEDs
#             trace.png    frame by frame: the ball's height, the pipe, S2,
#                          the LEDs, game over
# Every picture also goes to <run>/still.png (a frame of the lab), for the
# mosaic.
#
# Needs Python 3 with Pillow, numpy and matplotlib.

import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFont

# the screen colours of the game labs (their tops)
BALL = (0xFF, 0xD1, 0x28)
PIPE = (0x00, 0xA4, 0x00)
OVER = (0xC0, 0x00, 0x00)
# the video modes of hdmi_pkg: name, active, total (H, V)
MODES = [("1280x720 CEA", 1280, 720, 1650, 750), ("1280x720 RB2", 1280, 720, 1360, 741),
         ("1024x768 RB2", 1024, 768, 1104, 790), ("800x600 RB2", 800, 600, 880, 618),
         ("1280x960 RB2", 1280, 960, 1360, 988)]


def held(*spans):
    """a button mask, bit f set for f in each [a, b)"""
    m = 0
    for a, b in spans:
        for f in range(a, b):
            m |= 1 << f
    return m


# What each lab's frame bench runs: frames, which to write (first, step),
# the buttons (bit f: held in frame f), and the GIF's name. A pipe pass
# takes 220 frames; holding S2 in frames 52 to 71 takes the ball through
# its gap (lab 5's rules, worked out frame by frame), and doing nothing on
# the second pass runs it into the pipe. Lab 7 stops before the pipe
# reaches the ball (frame 99): four presses, the second during a beat.
DODGE = held((52, 72))
SCENES = {
    0: dict(frames=61, first=60, step=60),
    2: dict(frames=402, first=0, step=6, gif="bounce"),
    3: dict(frames=270, first=0, step=3, gif="jump", s2=held((20, 21), (90, 140))),
    4: dict(frames=340, first=0, step=3, gif="pipe", s2=DODGE),
    5: dict(frames=340, first=0, step=3, gif="crash", s2=DODGE),
    6: dict(frames=340, first=0, step=3, gif="wings", s2=DODGE),
    7: dict(frames=98, first=0, step=2, gif="clicks",
            s2=held((8, 11), (22, 25), (46, 49), (80, 83))),
}
STILL = {0: 60, 2: 102, 3: 150, 4: 117, 5: 333, 6: 117, 7: 30}  # the mosaic's frames
TITLE = {0: "0 test pattern", 1: "1 video modes", 2: "2 animation", 3: "3 jumping",
         4: "4 obstacles", 5: "5 hitbox", 6: "6 constant flight", 7: "7 flight on click"}


def font(size, bold=False):
    import matplotlib.font_manager as fm
    name = "DejaVu Sans:bold" if bold else "DejaVu Sans"
    return ImageFont.truetype(fm.findfont(name), size)


def args(lab):
    if lab == 1:  # each mode, frame 30 (the square away from the corner)
        for m in range(len(MODES)):
            print(m, "-GFRAMES=31 -GFIRST=30 -GSTEP=1")
        return
    s = SCENES[lab]
    print(1, f"-GFRAMES={s['frames']} -GFIRST={s['first']} -GSTEP={s['step']} "
          f"-GS1=512'h{s.get('s1', 0):x} -GS2=512'h{s.get('s2', 0):x}")


def read_log(run, out="frame"):
    """frame -> (led_n, btn) from the bench's <out>.txt"""
    log = {}
    with open(os.path.join(run, out + ".txt")) as f:
        for line in f:
            n, led, btn = line.split()
            log[int(n)] = (int(led, 2), int(btn, 2))
    return log


def load(run, f, out="frame"):
    return np.asarray(Image.open(os.path.join(run, f"{out}_{f}.ppm")).convert("RGB"))


def mask(a, col):
    return (a[:, :, 0] == col[0]) & (a[:, :, 1] == col[1]) & (a[:, :, 2] == col[2])


def measure(a):
    """the ball's centre row, the pipe's left edge (None: not seen), game over"""
    over = mask(a, OVER).mean() > 0.9
    b = mask(a, BALL)
    ys = np.nonzero(b.any(axis=1))[0]
    ball = (ys[0] + ys[-1]) / 2 if len(ys) else None
    p = mask(a, PIPE)
    xs = np.nonzero(p.any(axis=0))[0]
    pipe = None
    if len(xs):
        pipe = xs[0] if xs[0] > 0 else xs[-1] + 1 - 40  # PIPE_W: cut at the left edge
    return ball, pipe, over


def status(img, f, led_n, btn):
    """the screen, then a strip: the frame, S1, S2, LED0..LED5"""
    w = img.width
    h = 44
    out = Image.new("RGB", (w, img.height + h), (16, 16, 16))
    out.paste(img, (0, 0))
    d = ImageDraw.Draw(out)
    y0 = img.height
    fn = font(15)
    d.text((10, y0 + 13), f"frame {f}", font=fn, fill=(200, 200, 200))
    for i, name in enumerate(("S1", "S2")):
        x = 96 + i * 58
        on = (btn >> i) & 1
        d.rounded_rectangle((x, y0 + 9, x + 52, y0 + 35), 6,
                            fill=(255, 140, 0) if on else (60, 60, 60),
                            outline=(200, 200, 200))
        d.text((x + 15, y0 + 13), name, font=fn, fill=(0, 0, 0) if on else (200, 200, 200))
    d.text((w - 6 * 30 - 52, y0 + 13), "LEDs", font=fn, fill=(200, 200, 200))
    for i in range(6):  # LED0 at the left
        cx, cy = w - 6 * 30 + i * 30 + 8, y0 + 22
        lit = ((led_n >> i) & 1) == 0
        if lit:
            d.ellipse((cx - 14, cy - 14, cx + 14, cy + 14), fill=(120, 60, 0))
        d.ellipse((cx - 9, cy - 9, cx + 9, cy + 9), fill=(255, 170, 40) if lit else (55, 55, 55),
                  outline=(200, 200, 200))
    return out


def gif(lab, run, doc, name, s):
    log = read_log(run)
    frames = list(range(s["first"], s["frames"], s["step"]))
    pics = []
    for f in frames:
        a = Image.fromarray(load(run, f)).resize((480, 270), Image.Resampling.BOX)
        led_n, btn = log[f]
        pics.append(status(a, f, led_n, btn).convert(
            "P", palette=Image.Palette.ADAPTIVE, colors=64))
    dt = round(1000 * s["step"] / 60)  # real time: 60 frames a second
    path = os.path.join(doc, name + ".gif")
    pics[0].save(path, save_all=True, append_images=pics[1:], duration=dt, loop=0,
                 optimize=True)
    print(f"draw-frames.py: {path}, {len(pics)} frames, {os.path.getsize(path) // 1024} KB")


def trace(lab, run, doc, s):
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    log = read_log(run)
    frames = list(range(s["first"], s["frames"], s["step"]))
    ball, pipe, over = [], [], []
    for f in frames:
        b, p, o = measure(load(run, f))
        ball.append(b)
        pipe.append(p)
        over.append(o)
    n = s["frames"]
    rows = ["ball"]
    if lab >= 4:
        rows.append("pipe")
    if lab >= 3:
        rows.append("S2")
    rows.append("LEDs")
    hr = {"ball": 3.2, "pipe": 1.6, "S2": 0.45, "LEDs": 1.3 if lab >= 6 else 0.5}
    bg, ink = "#FFFEF2", "#222222"
    fig, axs = plt.subplots(len(rows), 1, sharex=True, facecolor=bg,
                            figsize=(14, 1.1 + sum(hr[r] for r in rows)),
                            gridspec_kw={"height_ratios": [hr[r] for r in rows]})
    first_over = next((f for f, o in zip(frames, over) if o), None)
    for ax, r in zip(axs, rows):
        ax.set_facecolor(bg)
        for sp in ("top", "right"):
            ax.spines[sp].set_visible(False)
        if first_over is not None:
            ax.axvspan(first_over, n, color="#C00000", alpha=0.15, lw=0)
        if r == "ball":
            fx = [f for f, b in zip(frames, ball) if b is not None]
            ax.plot(fx, [b for b in ball if b is not None], ".-", color="#E0A800", ms=5, lw=1.2)
            ax.set_ylim(720, 0)
            ax.axhline(60, color="#888888", lw=0.8, ls=":")
            ax.axhline(660, color="#888888", lw=0.8, ls=":")
            ax.text(n + 2, 60, "TOP 60", va="center", fontsize=9, color="#666666")
            ax.text(n + 2, 660, "GROUND 660", va="center", fontsize=9, color="#666666")
            if lab >= 4:
                ax.axhspan(450, 620, color="#00A400", alpha=0.12, lw=0)
                ax.text(n + 2, 535, "the gap\n450..620", va="center", fontsize=9,
                        color="#00A400")
            ax.set_ylabel("ball_y\n(the ball's\ncentre)", fontsize=10)
        elif r == "pipe":
            fx = [f for f, p in zip(frames, pipe) if p is not None]
            ax.plot(fx, [p for p in pipe if p is not None], ".", color="#00A400", ms=4)
            ax.axhspan(590, 690, color="#E0A800", alpha=0.18, lw=0)
            ax.text(n + 2, 640, "the ball\n590..690", va="center", fontsize=9, color="#B08000")
            ax.set_ylim(-60, 1300)
            ax.set_ylabel("pipe_x", fontsize=10)
        elif r == "S2":
            v = [(log[f][1] >> 1) & 1 for f in range(n)]
            ax.fill_between(range(n), v, step="post", color="#FF8C00", lw=0)
            ax.set_ylim(0, 1.2)
            ax.set_yticks([])
            ax.set_ylabel("S2", fontsize=10, rotation=0, ha="right", va="center")
        else:
            if lab >= 6:
                img = np.array([[1 - ((log[f][0] >> i) & 1) for f in range(n)]
                                for i in range(6)])
                ax.imshow(img, aspect="auto", cmap="Oranges", vmin=0, vmax=1.3,
                          extent=(-0.5, n - 0.5, 5.5, -0.5), interpolation="nearest")
                ax.set_yticks(range(6), [f"LED{i}" for i in range(6)], fontsize=9)
                ax.set_ylabel("lit", fontsize=10)
            else:
                v = [1 - (log[f][0] & 1) for f in range(n)]
                ax.fill_between(range(n), v, step="post", color="#E07000", lw=0)
                ax.set_ylim(0, 1.2)
                ax.set_yticks([])
                ax.set_ylabel("LED0", fontsize=10, rotation=0, ha="right", va="center")
        ax.tick_params(labelsize=9, colors="#555555")
    axs[-1].set_xlim(0, n)
    axs[-1].set_xlabel("frames (60 a second); the bench's screen, measured once every "
                       f"{s['step']} frames", fontsize=11)
    if first_over is not None:
        axs[0].text(first_over - 2, 330, "game over", color="#C00000", fontsize=11,
                    fontweight="bold", va="top", ha="right")
    fig.suptitle(f"HDMI lab {lab}, frame by frame, from the frame bench", fontsize=14,
                 x=0.01, ha="left", color=ink)
    fig.tight_layout(rect=(0, 0, 0.94, 0.96))
    path = os.path.join(doc, "trace.png")
    fig.savefig(path, dpi=100, facecolor=bg)
    plt.close(fig)
    print(f"draw-frames.py: {path}")


def modes(run, doc):
    """the pattern in each mode, to one scale, inside its blanking"""
    sc = 0.4
    pad, lab_h = 24, 64
    tiles = []
    for m, (name, ha, va, ht, vt) in enumerate(MODES):
        a = Image.open(os.path.join(run, f"frame.m{m}_30.ppm")).convert("RGB")
        assert a.size == (ha, va), (m, a.size)
        w, h = round(ht * sc), round(vt * sc)
        t = Image.new("RGB", (w, h + lab_h), (255, 254, 242))
        d = ImageDraw.Draw(t)
        d.rectangle((0, 0, w - 1, h - 1), fill=(90, 90, 90))
        t.paste(a.resize((round(ha * sc), round(va * sc)), Image.Resampling.BOX), (0, 0))
        d.text((4, h + 6), f"{m}: {name}", font=font(17, True), fill=(34, 34, 34))
        d.text((4, h + 32), f"total {ht} x {vt}", font=font(15), fill=(85, 85, 85))
        tiles.append(t)
    rows = [tiles[:2], tiles[2:]]
    W = max(sum(t.width for t in r) + pad * (len(r) + 1) for r in rows)
    H = sum(max(t.height for t in r) for r in rows) + pad * 3 + 70
    out = Image.new("RGB", (W, H), (255, 254, 242))
    d = ImageDraw.Draw(out)
    d.text((pad, 14), "The test pattern in the five modes, to one scale; grey: the blanking "
           "(front porch, sync, back porch)", font=font(20, True), fill=(34, 34, 34))
    d.text((pad, 44), "From the frame bench: the pixels as the TMDS symbols carry them, "
           "frame 30 of each mode", font=font(15), fill=(85, 85, 85))
    y = 70 + pad
    for r in rows:
        x = pad
        for t in r:
            out.paste(t, (x, y))
            x += t.width + pad
        y += max(t.height for t in r) + pad
    path = os.path.join(doc, "modes.png")
    out.save(path, optimize=True)
    Image.open(os.path.join(run, "frame.m3_30.ppm")).save(os.path.join(run, "still.png"))
    print(f"draw-frames.py: {path}")


def draw(lab, run, doc):
    os.makedirs(doc, exist_ok=True)
    if lab == 1:
        modes(run, doc)
        return
    s = SCENES[lab]
    if lab == 0:
        path = os.path.join(doc, "frame.png")
        Image.fromarray(load(run, 60)).save(path, optimize=True)
        print(f"draw-frames.py: {path}")
    else:
        gif(lab, run, doc, s["gif"], s)
        trace(lab, run, doc, s)
    still = Image.fromarray(load(run, STILL[lab]))
    if lab >= 6:  # the wings are on the LEDs: show them too
        log = read_log(run)
        still = status(still, STILL[lab], *log[STILL[lab]])
    still.save(os.path.join(run, "still.png"))


def mosaic(hdmi, path):
    tw, th, pad = 400, 225, 16
    out = Image.new("RGB", (4 * tw + 5 * pad, 2 * (th + 34) + 3 * pad + 50), (255, 254, 242))
    d = ImageDraw.Draw(out)
    d.text((pad, 14), "One frame of each lab, from the simulation", font=font(20, True),
           fill=(34, 34, 34))
    for lab in range(8):
        name = [n for n in os.listdir(hdmi) if n.startswith(f"LAB_{lab}---")][0]
        a = Image.open(os.path.join(hdmi, name, "2.sim", "output", "pics", "still.png"))
        a = a.convert("RGB")
        a.thumbnail((tw, th), Image.Resampling.BOX)
        x = pad + (lab % 4) * (tw + pad)
        y = 50 + pad + (lab // 4) * (th + 34 + pad)
        out.paste(a, (x + (tw - a.width) // 2, y))
        d.text((x, y + th + 6), "lab " + TITLE[lab], font=font(17, True), fill=(34, 34, 34))
    out.save(path, optimize=True)
    print(f"draw-frames.py: {path}")


def main():
    a = sys.argv[1:]
    if len(a) == 2 and a[0] == "args":
        args(int(a[1]))
    elif len(a) == 4 and a[0] == "draw":
        draw(int(a[1]), a[2], a[3])
    elif len(a) == 3 and a[0] == "mosaic":
        mosaic(a[1], a[2])
    else:
        sys.exit(__doc__ if __doc__ else "usage: see the head of draw-frames.py")


if __name__ == "__main__":
    main()
