// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// video_png.sv's DPI-C side: the pixels into frames, the frames into PNG
// files (zlib, which Verilator's FST traces use too), and, built with
// -DVIDEO_PNG_SDL2 and SDL2, into a live window.
//
// A line starts at the picture's first pixel (data enable rising); a line
// with no picture (the vertical blanking) ends after as many pixels as the
// last line with one. A frame starts at the first line of the picture after
// a vertical sync. So the picture is at the top left of the raster, the
// porches and syncs right of it and below it.
//
// MARKERS (implies OVERSCAN): the raster for teaching, in a light margin:
// the porches black, the syncs blue (H) and magenta (V), and on both axes
// thin lines at the four edges of the timing, labelled with their place
// (clocks along a line, lines down the frame), as measured at the pins in
// that frame:
//   X  the picture ends, the front porch starts
//   Y  the sync starts
//   Z  the sync ends, the back porch starts
//   W  the back porch ends: the line's (frame's) total
// and a legend below it: the timing, the pixel clock, the colours.
//==========================================================================

#include <algorithm>
#include <cstdlib>
#include <cstdint>
#include <cstdio>
#include <string>
#include <vector>
#include <zlib.h>

#include "video_png_font.h"

#ifdef VIDEO_PNG_SDL2
#include <SDL2/SDL.h>
#endif

namespace {

// the blanking, with OVERSCAN
const uint32_t C_PORCH = 0x303030;  // dark grey
const uint32_t C_HSYNC = 0x2050c0;  // blue
const uint32_t C_VSYNC = 0xc03090;  // magenta
// MARKERS
const uint32_t C_BLACK = 0x000000;  // the porches
const uint32_t C_MARK  = 0xff4020;  // the marker lines and letters
const uint32_t C_PAPER = 0xf0f0f0;  // the margins
const uint32_t C_INK   = 0x202020;  // the text

// a frame's timing, as measured: the picture, front porch, sync and total
// along a line in pixels (h), down the frame in lines (v)
struct timing_t {
  int    ha = 0, hfp = 0, hs = 0, ht = 0;
  int    va = 0, vfp = -1, vs = 0, vt = 0;
  double mhz = 0.0;
};

struct line_t {
  std::vector<uint32_t> px;
  int                   active = 0;   // pixels of the picture
  int                   hs_at  = -1;  // where the horizontal sync starts
  int                   hs_len = 0;
  bool                  vs     = false;
};

struct mon_t {
  std::string name, dir;
  int         max_frames = 0, written = 0, done = 0;
  bool        overscan = true, window = false, markers = false;
  // the syncs' levels in the picture (their idle levels): learnt
  int                 hs_idle = -1, vs_idle = -1;
  int                 de_q = 0, vs_q = 0;
  bool                vs_seen  = false;  // a vertical sync since the frame started
  bool                in_frame = false;
  int                 htotal   = 0;
  line_t              line;
  std::vector<line_t> lines;
  double              t_q = 0.0, t_sum = 0.0;
  long                t_n = 0;
  std::string         timing;  // the last one printed
#ifdef VIDEO_PNG_SDL2
  SDL_Window   *win   = nullptr;
  SDL_Renderer *ren   = nullptr;
  SDL_Texture  *tex   = nullptr;
  int           tex_w = 0, tex_h = 0;
#endif
};

void put32(std::vector<uint8_t> &b, uint32_t v) {
  for (int i = 3; i >= 0; i--) {
    b.push_back((uint8_t)(v >> (8 * i)));
  }
}

void chunk(FILE *f, const char *type, const std::vector<uint8_t> &data) {
  std::vector<uint8_t> b;
  put32(b, (uint32_t)data.size());
  b.insert(b.end(), type, type + 4);
  b.insert(b.end(), data.begin(), data.end());
  uLong crc = crc32(0L, b.data() + 4, (uInt)(b.size() - 4));
  put32(b, (uint32_t)crc);
  fwrite(b.data(), 1, b.size(), f);
}

// an RGB image, 8 bits a colour, rows top down
bool write_png(const std::string &path, int w, int h, const std::vector<uint32_t> &img) {
  std::vector<uint8_t> raw;
  raw.reserve((size_t)h * (3 * w + 1));
  for (int y = 0; y < h; y++) {
    raw.push_back(0);  // no filter
    for (int x = 0; x < w; x++) {
      uint32_t c = img[(size_t)y * w + x];
      raw.push_back((uint8_t)(c >> 16));
      raw.push_back((uint8_t)(c >> 8));
      raw.push_back((uint8_t)c);
    }
  }
  uLongf               zlen = compressBound(raw.size());
  std::vector<uint8_t> z(zlen);
  if (compress2(z.data(), &zlen, raw.data(), raw.size(), 6) != Z_OK) {
    return false;
  }
  z.resize(zlen);
  FILE *f = fopen(path.c_str(), "wb");
  if (f == nullptr) {
    return false;
  }
  static const uint8_t sig[8] = {0x89, 'P', 'N', 'G', '\r', '\n', 0x1a, '\n'};
  fwrite(sig, 1, 8, f);
  std::vector<uint8_t> ihdr;
  put32(ihdr, (uint32_t)w);
  put32(ihdr, (uint32_t)h);
  ihdr.insert(ihdr.end(), {8, 2, 0, 0, 0});  // 8 bits, RGB, deflate, no filter, no interlace
  chunk(f, "IHDR", ihdr);
  chunk(f, "IDAT", z);
  chunk(f, "IEND", {});
  return fclose(f) == 0;
}

#ifdef VIDEO_PNG_SDL2
void show(mon_t &m, int w, int h, const std::vector<uint32_t> &img) {
  if (m.win == nullptr) {
    if (SDL_Init(SDL_INIT_VIDEO) != 0) {
      printf("video_png: no window (%s)\n", SDL_GetError());
      m.window = false;
      return;
    }
    m.win = SDL_CreateWindow(m.name.c_str(), SDL_WINDOWPOS_UNDEFINED, SDL_WINDOWPOS_UNDEFINED, w, h,
                             SDL_WINDOW_RESIZABLE);
    m.ren = SDL_CreateRenderer(m.win, -1, 0);
  }
  if (m.tex == nullptr || m.tex_w != w || m.tex_h != h) {
    if (m.tex != nullptr) {
      SDL_DestroyTexture(m.tex);
    }
    m.tex   = SDL_CreateTexture(m.ren, SDL_PIXELFORMAT_RGB888, SDL_TEXTUREACCESS_STREAMING, w, h);
    m.tex_w = w;
    m.tex_h = h;
  }
  SDL_UpdateTexture(m.tex, nullptr, img.data(), w * 4);
  SDL_RenderClear(m.ren);
  SDL_RenderCopy(m.ren, m.tex, nullptr, nullptr);
  SDL_RenderPresent(m.ren);
  SDL_Event e;
  while (SDL_PollEvent(&e)) {
  }
}
#endif

// the timing of a frame, from its lines
timing_t measure(const mon_t &m, double mhz) {
  timing_t t;
  int      last_act = -1, first_vs = -1;
  for (size_t y = 0; y < m.lines.size(); y++) {
    const line_t &l = m.lines[y];
    if (l.active > 0) {
      if (t.ha == 0) {
        t.ha  = l.active;
        t.hfp = l.hs_at - l.active;
        t.hs  = l.hs_len;
      }
      t.va++;
      last_act = (int)y;
    }
    if (l.vs) {
      if (first_vs < 0) {
        first_vs = (int)y;
      }
      t.vs++;
    }
  }
  t.ht  = m.htotal;
  t.vt  = (int)m.lines.size();
  t.mhz = mhz;
  if (first_vs >= 0) {
    t.vfp = first_vs - last_act - 1;
  }
  return t;
}

// the timing, as a line of text
std::string timing_of(const timing_t &t) {
  char b[200];
  snprintf(b, sizeof(b),
           "%dx%d, line %d+%d+%d+%d=%d, frame %d+%d+%d+%d=%d (picture+front+sync+back), "
           "%.2f MHz",
           t.ha, t.va, t.ha, t.hfp, t.hs, t.ht - t.ha - t.hfp - t.hs, t.ht, t.va, t.vfp, t.vs,
           t.vt - t.va - t.vfp - t.vs, t.vt, t.mhz);
  return b;
}

// MARKERS: an image to draw on; text in the video's 8x16 font, s times as
// large
struct canvas_t {
  int                   w, h;
  std::vector<uint32_t> px;

  canvas_t(int w_, int h_, uint32_t c) : w(w_), h(h_), px((size_t)w_ * h_, c) {}

  void put(int x, int y, uint32_t c) {
    if (x >= 0 && y >= 0 && x < w && y < h) {
      px[(size_t)y * w + x] = c;
    }
  }

  // a line t pixels thick: a square brush, right of and below the path
  void line(int x0, int y0, int x1, int y1, int t, uint32_t c) {
    int dx = std::abs(x1 - x0), dy = -std::abs(y1 - y0);
    int sx = x0 < x1 ? 1 : -1, sy = y0 < y1 ? 1 : -1, e = dx + dy;
    for (;;) {
      for (int j = 0; j < t; j++) {
        for (int i = 0; i < t; i++) {
          put(x0 + i, y0 + j, c);
        }
      }
      if (x0 == x1 && y0 == y1) {
        break;
      }
      int e2 = 2 * e;
      if (e2 >= dy) {
        e += dy;
        x0 += sx;
      }
      if (e2 <= dx) {
        e += dx;
        y0 += sy;
      }
    }
  }

  // the glyphs' pixels only: the background shows through
  void text(int x, int y, const std::string &str, int s, uint32_t c) {
    for (size_t k = 0; k < str.size(); k++) {
      int ch = (unsigned char)str[k];
      if (ch < 0x20 || ch > 0x7e) {
        continue;
      }
      for (int r = 0; r < 16; r++) {
        for (int b = 0; b < 8; b++) {
          if (((video_png_font[ch - 0x20][r] >> (7 - b)) & 1) == 0) {
            continue;
          }
          for (int j = 0; j < s; j++) {
            for (int i = 0; i < s; i++) {
              put(x + ((int)k * 8 + b) * s + i, y + r * s + j, c);
            }
          }
        }
      }
    }
  }
};

// MARKERS: the raster (w x h, the picture at its top left) into a canvas
// with the markers and the legend. Every place comes from the timing
// measured in this frame; no markers when it is incomplete (no sync seen)
canvas_t mark(const std::vector<uint32_t> &img, int w, int h, const timing_t &t, bool cut) {
  const int  hm[4]     = {t.ha, t.ha + t.hfp, t.ha + t.hfp + t.hs, t.ht};
  const int  vm[4]     = {t.va, t.va + t.vfp, t.va + t.vfp + t.vs, t.vt};
  const char letter[4] = {'X', 'Y', 'Z', 'W'};
  const bool ok = !cut && t.hfp >= 0 && t.hs > 0 && t.vfp >= 0 && t.vs > 0 && hm[2] <= t.ht &&
                  vm[2] <= t.vt && w == t.ht && h == t.vt;
  // the text scale: a step for about 450 pixels of a line (720p: 4)
  const int ts = std::max(1, (t.ht + 225) / 450);
  const int gw = 8 * ts, gh = 16 * ts, gap = std::max(2, gh / 4), lw = std::max(1, ts / 2);

  // H labels ("1280 X") above the raster, the letter on its line, the
  // number left of it: each in the lowest row where it clears the labels
  // before it and the lines that pass that row (of labels in higher rows)
  std::string      hl[4], vl[4];
  int              hrow[4] = {0, 0, 0, 0};
  std::vector<int> row_end;
  for (int i = 0; ok && i < 4; i++) {
    hl[i]     = std::to_string(hm[i]) + " " + std::string(1, letter[i]);
    vl[i]     = std::string(1, letter[i]) + " " + std::to_string(vm[i]);
    int right = hm[i] + gw / 2, left = right - (int)hl[i].size() * gw, r = 0;
    for (;; r++) {
      bool clear = r >= (int)row_end.size() || left >= row_end[r] + gw;
      for (int j = 0; clear && j < i; j++) {
        clear = hrow[j] <= r || hm[j] < left - gw / 2 || hm[j] > right + gw / 2;
      }
      if (clear) {
        break;
      }
    }
    if (r >= (int)row_end.size()) {
      row_end.resize(r + 1, -(1 << 20));
    }
    row_end[r] = right;
    hrow[i]    = r;
  }
  int ml = gw;  // the left margin: also for the numbers left of their lines
  for (int i = 0; ok && i < 4; i++) {
    ml = std::max(ml, (int)hl[i].size() * gw - gw / 2 - hm[i] + gw);
  }
  const int mt = gap + (int)row_end.size() * (gh + gap) + gh / 2;
  // V labels right of the raster: as near their lines as they can be, a
  // text line apart, the group centred on the lines
  int vc[4] = {0, 0, 0, 0}, vx = ml + w + 3 * gw, vlw = 0;
  if (ok) {
    int sum = 0;
    for (int i = 0; i < 4; i++) {
      vc[i] = mt + vm[i];
      if (i > 0) {
        vc[i] = std::max(vc[i], vc[i - 1] + gh + gap);
      }
      sum += vc[i] - (mt + vm[i]);
      vlw = std::max(vlw, (int)vl[i].size() * gw);
    }
    int up = std::min(sum / 4, vc[0] - gh / 2 - gap);
    for (int &c : vc) {
      c -= up;
    }
  }
  // the legend
  char        b[160];
  std::string leg[3];
  snprintf(b, sizeof(b), "%dx%d, line %d clk, frame %d lines, %.2f MHz", t.ha, t.va, t.ht, t.vt,
           t.mhz);
  leg[0] = b;
  leg[1] = ok    ? "X picture end, Y sync, Z sync end, W total"
           : cut ? "no markers: the frame cut short (en paused)"
                 : "no markers: a sync not seen, or an uneven frame";
  leg[2] = "porches black, H sync blue, V sync magenta";
  int lx = ml, ly = mt + h + gh, cw = ml + w + gw;
  if (ok) {
    for (int i = 0; i < 4; i++) {
      cw = std::max(cw, ml + hm[i] + gw / 2 + gw);
    }
    cw = std::max(cw, vx + vlw + gw);
    ly = std::max(ly, vc[3] + gh / 2 + gh);
  }
  for (const auto &l : leg) {
    cw = std::max(cw, lx + (int)l.size() * gw + gw);
  }
  canvas_t c(cw, ly + 3 * (gh + gap) + gap, C_PAPER);
  for (int y = 0; y < h; y++) {
    std::copy(img.begin() + (size_t)y * w, img.begin() + (size_t)(y + 1) * w,
              c.px.begin() + (size_t)(mt + y) * cw + ml);
  }

  // the lines first, the labels over them: H down the raster's height from
  // under its label, V across its width and out to its label
  for (int i = 0; ok && i < 4; i++) {
    int x = ml + hm[i], top = mt - gh / 2 - hrow[i] * (gh + gap), y = mt + vm[i];
    c.line(x, top, x, mt + h - 1, lw, C_MARK);
    c.line(ml, y, ml + w + gw, y, lw, C_MARK);
    c.line(ml + w + gw, y, vx - gw, vc[i], lw, C_MARK);
  }
  for (int i = 0; ok && i < 4; i++) {
    int x = ml + hm[i], top = mt - gh / 2 - hrow[i] * (gh + gap);
    c.text(x - gw / 2, top - gh, std::string(1, letter[i]), ts, C_MARK);
    c.text(x + gw / 2 - (int)hl[i].size() * gw, top - gh, std::to_string(hm[i]), ts, C_INK);
    c.text(vx - gw / 2, vc[i] - gh / 2, std::string(1, letter[i]), ts, C_MARK);
    c.text(vx - gw / 2 + 2 * gw, vc[i] - gh / 2, std::to_string(vm[i]), ts, C_INK);
  }
  int y = ly;
  for (int k = 0; k < 3; k++, y += gh + gap) {
    c.text(lx, y, leg[k], ts, C_INK);
  }
  // the legend's colours: the letters, the syncs
  y = ly + gh + gap;
  for (size_t k = 0; k < leg[1].size(); k++) {
    if (leg[1][k] >= 'W' && leg[1][k] <= 'Z' && (k == 0 || leg[1][k - 1] == ' ')) {
      c.text(lx + (int)k * gw, y, std::string(1, leg[1][k]), ts, C_MARK);
    }
  }
  y += gh + gap;
  c.text(lx + (int)leg[2].find("H sync") * gw, y, "H sync blue", ts, C_HSYNC);
  c.text(lx + (int)leg[2].find("V sync") * gw, y, "V sync magenta", ts, C_VSYNC);
  return c;
}

// a frame is complete: print its timing when new, write it, show it
// cut: it ended at a pause of en, without the rest of its raster
void frame_done(mon_t &m, bool cut = false) {
  m.done++;
  int w = m.htotal, h = (int)m.lines.size(), aw = 0, ah = 0;
  for (const auto &l : m.lines) {
    if (l.active > 0) {
      aw = std::max(aw, l.active);
      ah++;
    }
  }
  if (w <= 0 || h <= 0 || aw <= 0) {
    return;
  }
  double      mhz = (m.t_n > 0 && m.t_sum > 0) ? 1000.0 * m.t_n / m.t_sum : 0.0;
  timing_t    tm  = measure(m, mhz);
  std::string t   = timing_of(tm);
  if (t != m.timing && !cut) {
    printf("video_png: %s: %s\n", m.name.c_str(), t.c_str());
    m.timing = t;
  }
  if (!m.overscan) {
    w = aw;
    h = ah;
  }
  std::vector<uint32_t> img((size_t)w * h, 0);
  int                   y = 0;
  for (const auto &l : m.lines) {
    if (!m.overscan && l.active == 0) {
      continue;
    }
    for (int x = 0; x < w && x < (int)l.px.size(); x++) {
      img[(size_t)y * w + x] = l.px[x];
    }
    if (++y == h) {
      break;
    }
  }
  if (m.markers) {
    canvas_t c = mark(img, w, h, tm, cut);
    w          = c.w;
    h          = c.h;
    img.swap(c.px);
  }
  if (m.written < m.max_frames) {
    char n[16];
    snprintf(n, sizeof(n), "_%04d.png", ++m.written);
    std::string path = m.dir + "/" + m.name + n;
    if (write_png(path, w, h, img)) {
      printf("video_png: frame %d, %dx%d: %s\n", m.done, w, h, path.c_str());
    }
    else {
      printf("video_png: cannot write %s\n", path.c_str());
    }
    fflush(stdout);
  }
#ifdef VIDEO_PNG_SDL2
  if (m.window) {
    show(m, w, h, img);
  }
#endif
}

void end_line(mon_t &m) {
  if (m.line.px.empty()) {
    return;
  }
  if (m.line.active > 0) {
    m.htotal = (int)m.line.px.size();
  }
  if (m.in_frame) {
    m.lines.push_back(std::move(m.line));
  }
  m.line = line_t();
}

}  // namespace

extern "C" void *video_png_open(const char *name, const char *dir, int frames, int overscan,
                                int window, int markers) {
  mon_t *m      = new mon_t;
  m->name       = name;
  m->dir        = dir;
  m->max_frames = frames;
  m->markers    = markers != 0;
  m->overscan   = overscan != 0 || m->markers;
  m->window     = window != 0;
#ifndef VIDEO_PNG_SDL2
  if (m->window) {
    printf("video_png: %s: built without SDL2, no window (PNG files only)\n", name);
    m->window = false;
  }
#endif
  return m;
}

extern "C" int video_png_pixel(void *h, int de, int hs, int vs, int rgb, double t_ns) {
  mon_t &m = *static_cast<mon_t *>(h);

  // a pause (en low for 4096 pixels or more): the frame begun ends there
  // (written when it has its picture, without the blanking still to come),
  // and the next one is waited for: no line spans the pause
  if (m.t_n > 0 && t_ns - m.t_q > 4096.0 * m.t_sum / m.t_n) {
    if (m.in_frame) {
      if (!m.line.px.empty()) {  // the line begun, not taken as a whole line
        m.lines.push_back(std::move(m.line));
      }
      frame_done(m, true);
    }
    m.line = line_t();
    m.lines.clear();
    m.in_frame = false;
    m.vs_seen  = false;
    m.de_q     = 0;
    m.vs_q     = 0;
    m.htotal   = 0;
  }

  // the pixel clock, over the picture
  if (de && m.de_q && t_ns > m.t_q) {
    m.t_sum += t_ns - m.t_q;
    m.t_n++;
  }
  m.t_q = t_ns;

  if (de) {
    m.hs_idle = hs;
    m.vs_idle = vs;
  }
  bool hs_on = m.hs_idle >= 0 && hs != m.hs_idle;
  bool vs_on = m.vs_idle >= 0 && vs != m.vs_idle;
  if (vs_on && !m.vs_q) {
    m.vs_seen = true;
  }
  m.vs_q = vs_on;

  // the lines: from the picture's first pixel; in the vertical blanking, of
  // the last picture line's length
  if (de && !m.de_q) {
    end_line(m);
    if (m.vs_seen) {  // the first line of a frame
      if (m.in_frame) {
        frame_done(m);
      }
      m.lines.clear();
      m.in_frame = true;
      m.vs_seen  = false;
    }
  }
  else if (!de && m.htotal > 0 && (int)m.line.px.size() >= m.htotal) {
    end_line(m);
  }
  m.de_q = de;

  line_t &l = m.line;
  if (hs_on) {
    if (l.hs_at < 0) {
      l.hs_at = (int)l.px.size();
    }
    l.hs_len++;
  }
  if (l.px.empty()) {  // the line's first pixel: VS may move mid-line (CEA-861)
    l.vs = vs_on;
  }
  if (de) {
    l.active++;
    l.px.push_back((uint32_t)rgb & 0xffffff);
  }
  else {
    l.px.push_back(vs_on ? C_VSYNC : hs_on ? C_HSYNC : m.markers ? C_BLACK : C_PORCH);
  }
  return m.done;
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
