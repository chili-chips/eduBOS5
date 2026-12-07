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
//==========================================================================

#include <algorithm>
#include <cstdint>
#include <cstdio>
#include <string>
#include <vector>
#include <zlib.h>

#ifdef VIDEO_PNG_SDL2
#include <SDL2/SDL.h>
#endif

namespace {

// the blanking, with OVERSCAN
const uint32_t C_PORCH = 0x303030;  // dark grey
const uint32_t C_HSYNC = 0x2050c0;  // blue
const uint32_t C_VSYNC = 0xc03090;  // magenta

struct line_t {
  std::vector<uint32_t> px;
  int                   active  = 0;   // pixels of the picture
  int                   hs_at   = -1;  // where the horizontal sync starts
  int                   hs_len  = 0;
  bool                  vs      = false;
};

struct mon_t {
  std::string name, dir;
  int         max_frames = 0, written = 0, done = 0;
  bool        overscan = true, window = false;
  // the syncs' levels in the picture (their idle levels): learnt
  int         hs_idle = -1, vs_idle = -1;
  int         de_q = 0, vs_q = 0;
  bool        vs_seen = false;  // a vertical sync since the frame started
  bool        in_frame = false;
  int         htotal = 0;
  line_t      line;
  std::vector<line_t> lines;
  double      t_q = 0.0, t_sum = 0.0;
  long        t_n = 0;
  std::string timing;  // the last one printed
#ifdef VIDEO_PNG_SDL2
  SDL_Window   *win = nullptr;
  SDL_Renderer *ren = nullptr;
  SDL_Texture  *tex = nullptr;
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

// the timing of a frame, as a line of text
std::string timing_of(const mon_t &m, double mhz) {
  int ha = 0, hfp = 0, hs = 0, va = 0, vfp = -1, vsl = 0, last_act = -1, first_vs = -1;
  for (size_t y = 0; y < m.lines.size(); y++) {
    const line_t &l = m.lines[y];
    if (l.active > 0) {
      if (ha == 0) {
        ha  = l.active;
        hfp = l.hs_at - l.active;
        hs  = l.hs_len;
      }
      va++;
      last_act = (int)y;
    }
    if (l.vs) {
      if (first_vs < 0) {
        first_vs = (int)y;
      }
      vsl++;
    }
  }
  int vt = (int)m.lines.size();
  if (first_vs >= 0) {
    vfp = first_vs - last_act - 1;
  }
  char b[200];
  snprintf(b, sizeof(b),
           "%dx%d, line %d+%d+%d+%d=%d, frame %d+%d+%d+%d=%d (picture+front+sync+back), "
           "%.2f MHz",
           ha, va, ha, hfp, hs, m.htotal - ha - hfp - hs, m.htotal, va, vfp, vsl,
           vt - va - vfp - vsl, vt, mhz);
  return b;
}

// a frame is complete: print its timing when new, write it, show it
void frame_done(mon_t &m) {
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
  std::string t   = timing_of(m, mhz);
  if (t != m.timing) {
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
  if (m.written < m.max_frames) {
    char n[16];
    snprintf(n, sizeof(n), "_%04d.png", ++m.written);
    std::string path = m.dir + "/" + m.name + n;
    if (write_png(path, w, h, img)) {
      printf("video_png: frame %d, %dx%d: %s\n", m.done, w, h, path.c_str());
    } else {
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
                                int window) {
  mon_t *m      = new mon_t;
  m->name       = name;
  m->dir        = dir;
  m->max_frames = frames;
  m->overscan   = overscan != 0;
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
  } else if (!de && m.htotal > 0 && (int)m.line.px.size() >= m.htotal) {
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
  l.vs |= vs_on;
  if (de) {
    l.active++;
    l.px.push_back((uint32_t)rgb & 0xffffff);
  } else {
    l.px.push_back(vs_on ? C_VSYNC : hs_on ? C_HSYNC : C_PORCH);
  }
  return m.done;
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
