# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# The initial glyphs of the video frame buffer (2.rtl/1.lib/video/video.sv):
# sw_build/font_pkg.sv, a package with one constant, FONT: 256 glyphs of
# 8x16 pixels, a byte a pixel row, bit 7 the leftmost pixel.
#   0x00        blank
#   0x01-0x0F   tiles (ours): blocks, shades, halves, a frame, a bevelled
#               block, a ball, a heart, a diamond
#   0x20-0x7E   ASCII, from the Linux console font Lat15-VGA16 (console-setup,
#               from u_vga16.bdf: its notice goes into the output, as its
#               licence asks)
#   the rest    blank: the firmware may draw its own
#
# usage: python3 font.INIT.py <Lat15-VGA16.psf[.gz]> <font_pkg.sv>
#   Debian/Ubuntu: /usr/share/consolefonts/Lat15-VGA16.psf.gz (console-setup)
# The output is tracked: the lint, the bench and the bitstream read it.

import gzip
import sys

NOTICE = '''Copyright (c) 2000, 2001 by Dmitry Bolkhovityanov.  All Rights Reserved.

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is fur-
nished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in
all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FIT-
NESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.  IN NO EVENT SHALL THE
XFREE86 PROJECT BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CON-
NECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

Except as contained in this notice, the name of Dmitry Bolkhovityanov
shall not be used in advertising or otherwise to promote the sale, use
or other dealings in this Software without prior written authorization
from the Dmitry Bolkhovityanov.'''


def read_psf(path):
    """{code point: 16 bytes} of a PSF1 or PSF2 font with a Unicode table"""
    raw = open(path, 'rb').read()
    if raw[:2] == b'\x1f\x8b':
        raw = gzip.decompress(raw)
    if raw[:2] == b'\x36\x04':  # PSF1
        mode, size = raw[2], raw[3]
        n = 512 if mode & 1 else 256
        glyphs = [raw[4 + i * size:4 + (i + 1) * size] for i in range(n)]
        table, uni = raw[4 + n * size:], {}
        i = pos = 0
        while i < n and pos + 1 < len(table):
            u = int.from_bytes(table[pos:pos + 2], 'little')
            pos += 2
            if u == 0xFFFF:
                i += 1
            elif u != 0xFFFE:
                uni.setdefault(u, glyphs[i])
        return uni, size
    if raw[:4] == b'\x72\xb5\x4a\x86':  # PSF2
        hdr = [int.from_bytes(raw[4 * k:4 * k + 4], 'little') for k in range(8)]
        hsize, flags, n, size, height, width = hdr[2], hdr[3], hdr[4], hdr[5], hdr[6], hdr[7]
        if width != 8:
            sys.exit('font.INIT.py: the font is not 8 pixels wide')
        glyphs = [raw[hsize + i * size:hsize + (i + 1) * size] for i in range(n)]
        uni, pos, i = {}, hsize + n * size, 0
        while flags & 1 and i < n and pos < len(raw):
            b = raw[pos]
            if b == 0xFF:
                i += 1
                pos += 1
                continue
            if b == 0xFE:
                pos += 1
                continue
            ln = 1 if b < 0x80 else 2 if b < 0xE0 else 3 if b < 0xF0 else 4
            uni.setdefault(ord(raw[pos:pos + ln].decode('utf-8')), glyphs[i])
            pos += ln
        return uni, height
    sys.exit('font.INIT.py: not a PSF font')


def tiles():
    """our tiles, 0x01-0x0F: 16 rows of 8 bits each"""
    t = {}
    t[0x01] = [0xFF] * 16                                   # solid block
    t[0x02] = [0x88, 0x22] * 8                              # light shade
    t[0x03] = [0xAA, 0x55] * 8                              # medium shade
    t[0x04] = [0x77, 0xDD] * 8                              # dark shade
    t[0x05] = [0xFF] * 8 + [0x00] * 8                       # upper half
    t[0x06] = [0x00] * 8 + [0xFF] * 8                       # lower half
    t[0x07] = [0xF0] * 16                                   # left half
    t[0x08] = [0x0F] * 16                                   # right half
    t[0x09] = [0xFF] + [0x81] * 14 + [0xFF]                 # frame
    t[0x0A] = [0x00] + [0x7E] * 14 + [0x00]                 # block with a gap round it
    t[0x0B] = [0xFF, 0xFF] + [0xC3] * 12 + [0xFF, 0xFF]     # bevelled block: a thick edge
    t[0x0C] = [0x00, 0x00, 0x00, 0x00, 0x3C, 0x7E, 0xFF, 0xFF,
               0xFF, 0xFF, 0x7E, 0x3C, 0x00, 0x00, 0x00, 0x00]  # ball
    t[0x0D] = [0x00, 0x00, 0x00, 0x66, 0xFF, 0xFF, 0xFF, 0xFF,
               0x7E, 0x3C, 0x18, 0x00, 0x00, 0x00, 0x00, 0x00]  # heart
    t[0x0E] = [0x00, 0x00, 0x18, 0x3C, 0x7E, 0xFF, 0xFF, 0x7E,
               0x3C, 0x18, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]  # diamond
    t[0x0F] = [0x00, 0x00, 0x00, 0x00, 0x00, 0x18, 0x3C, 0x3C,
               0x18, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]  # dot
    return t


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__ or 'usage: python3 font.INIT.py <font.psf[.gz]> <font_pkg.sv>')
    uni, height = read_psf(sys.argv[1])
    if height != 16:
        sys.exit('font.INIT.py: the font is %d rows high, not 16' % height)
    glyph = {c: [0] * 16 for c in range(256)}
    glyph.update(tiles())
    for c in range(0x20, 0x7F):
        if c not in uni:
            sys.exit('font.INIT.py: no glyph for %r' % chr(c))
        glyph[c] = list(uni[c])
    with open(sys.argv[2], 'w', newline='\n') as f:
        # the output's header, not this script's
        # REUSE-IgnoreStart
        f.write('// SPDX-FileCopyrightText: 2000, 2001 Dmitry Bolkhovityanov\n')
        f.write('// SPDX-FileCopyrightText: 2026 Chili.CHIPS\n//\n')
        f.write('// SPDX-License-Identifier: LicenseRef-u-vga16 AND BSD-3-Clause\n\n')
        # REUSE-IgnoreEnd
        f.write('//' + '=' * 74 + '\n')
        f.write('// Generated by 6.build/font.INIT.py: the initial glyphs of the video\n')
        f.write('// frame buffer (video.sv). Glyphs 0x20-0x7E: the console font\n')
        f.write('// Lat15-VGA16 (console-setup, u_vga16.bdf), under this notice:\n//\n')
        for ln in NOTICE.split('\n'):
            f.write(('// ' + ln).rstrip() + '\n')
        f.write('//\n// Glyphs 0x01-0x0F, tiles: Chili.CHIPS, BSD-3-Clause.\n')
        f.write('//' + '=' * 74 + '\n\n')
        f.write('package font_pkg;\n\n')
        f.write('  // 256 glyphs of 16 rows, a byte a row, bit 7 the leftmost pixel\n')
        f.write("  localparam logic [7:0] FONT[256*16] = '{\n")
        for c in range(256):
            name = ' %r' % chr(c) if 0x20 <= c < 0x7F else ''
            f.write('      // 0x%02X%s\n' % (c, name))
            for h in (0, 8):
                row = ', '.join("8'h%02x" % b for b in glyph[c][h:h + 8])
                last = (c == 255) and (h == 8)
                f.write('      %s%s\n' % (row, '' if last else ','))
        f.write('  };\n\nendpackage : font_pkg\n')
    print('font.INIT.py: %s, 256 glyphs' % sys.argv[2])


if __name__ == '__main__':
    main()

# -----------------------------------------------------------------------------
# Project:     eduSOC
# Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
# -----------------------------------------------------------------------------
