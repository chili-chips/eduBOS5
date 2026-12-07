// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// i2s_wav.sv's DPI-C side: the I2S words into a .wav file, 16-bit PCM, the
// sample rate measured from LRCLK; one channel when the right always
// equals the left. With PLAY, the file is then played by aplay, when the
// PC has it (never needed: a bench runs without sound).
//==========================================================================

#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <string>
#include <vector>

namespace {

struct wav_t {
  std::string          file;
  bool                 play = false, played = false;
  std::vector<int16_t> l, r;
  int16_t              left = 0;
  bool                 have_left = false;
  double               t_first = -1.0, t_last = 0.0;  // the first and last left words
  long                 n_left = 0;
};

void put(FILE *f, uint32_t v, int bytes) {
  for (int i = 0; i < bytes; i++) {
    fputc((int)((v >> (8 * i)) & 0xff), f);
  }
}

}  // namespace

extern "C" void *i2s_wav_open(const char *file, int play) {
  wav_t *w = new wav_t;
  w->file  = file;
  w->play  = play != 0;
  return w;
}

// a word: the slot's bits, the last at bit 0; its first 16 are the sample
extern "C" int i2s_wav_word(void *h, int right, int word, int bits, int en, double t_ns) {
  wav_t   &w = *static_cast<wav_t *>(h);
  uint32_t u = (uint32_t)word;
  if (bits > 32) {
    bits = 32;
  }
  int16_t s = (int16_t)(bits >= 16 ? (u >> (bits - 16)) : (u << (16 - bits)));
  if (!right) {
    if (w.t_first < 0) {
      w.t_first = t_ns;
    }
    w.t_last = t_ns;
    w.n_left++;
    w.left      = s;
    w.have_left = true;
  } else if (w.have_left) {
    if (en) {
      w.l.push_back(w.left);
      w.r.push_back(s);
    }
    w.have_left = false;
  }
  return (int)w.l.size();
}

extern "C" void i2s_wav_close(void *h) {
  wav_t &w = *static_cast<wav_t *>(h);
  if (w.l.empty() || w.n_left < 2) {
    printf("i2s_wav: no sound, no %s\n", w.file.c_str());
    return;
  }
  uint32_t rate = (uint32_t)(1e9 * (w.n_left - 1) / (w.t_last - w.t_first) + 0.5);
  bool     mono = true;
  for (size_t i = 0; i < w.l.size() && mono; i++) {
    mono = w.l[i] == w.r[i];
  }
  int      ch    = mono ? 1 : 2;
  uint32_t bytes = (uint32_t)(w.l.size() * ch * 2);
  FILE    *f     = fopen(w.file.c_str(), "wb");
  if (f == nullptr) {
    printf("i2s_wav: cannot write %s\n", w.file.c_str());
    return;
  }
  fwrite("RIFF", 1, 4, f);
  put(f, 36 + bytes, 4);
  fwrite("WAVEfmt ", 1, 8, f);
  put(f, 16, 4);              // the fmt chunk's size
  put(f, 1, 2);               // PCM
  put(f, ch, 2);
  put(f, rate, 4);
  put(f, rate * ch * 2, 4);   // bytes a second
  put(f, ch * 2, 2);          // bytes a frame
  put(f, 16, 2);              // bits a sample
  fwrite("data", 1, 4, f);
  put(f, bytes, 4);
  for (size_t i = 0; i < w.l.size(); i++) {
    put(f, (uint16_t)w.l[i], 2);
    if (!mono) {
      put(f, (uint16_t)w.r[i], 2);
    }
  }
  fclose(f);
  printf("i2s_wav: %s: %zu samples, %u Hz, %s, %.3f s\n", w.file.c_str(), w.l.size(), rate,
         mono ? "mono" : "stereo", (double)w.l.size() / rate);
  fflush(stdout);
  if (w.play && !w.played) {
    w.played = true;
    std::string cmd = "command -v aplay > /dev/null && aplay -q '" + w.file + "'";
    if (system(cmd.c_str()) != 0) {
      printf("i2s_wav: not played (no aplay, or no sound device)\n");
    }
  }
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
