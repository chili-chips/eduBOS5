// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 22, bonus 2: a spectrogram on the MAC (mac_ring.h; lab 22's step 6
// bitstream). spectrum_table.h: from BONUS_2---Spectrogram/spectrogram.py.
//
// A note's samples, a frame of 64 every 32; each frame windowed (Hann),
// 32 bins of its spectrum, the level of each in 1/8 steps of log2. Two
// ways to the spectrum:
//   the MAC  a DFT as one layer of 64 rows, the window in the weights;
//            the samples pushed into X as a ring, as step 6's filter
//   the CPU  a radix-2 FFT: its own ring, read in bit-reversed order,
//            the window on the way in
// Then each note's mean levels go into bonus 1's two models, on the MAC.
// The console: both spectrograms and the picks (spectrogram.py expect
// prints the same), the clocks a frame. A DFT in C checks the MAC.
//==========================================================================

#include "edusoc.h"
#include "mac_ring.h"
#include "spectrum_table.h"

#define X_HIDDEN 32u  // the network's hidden layer in X

static mac_layer_t l_dft, l_idle, l_corr, l_net1, l_net2;
static uint8_t     f_mac[S_NOTES][S_BINS], f_fft[S_NOTES][S_BINS];
static uint32_t    lv[S_BINS];  // a note's levels, added up over its frames

//--------------------------------------
// The level: log2(re^2 + im^2) in 1/8 steps, from the leading one
//--------------------------------------
static uint32_t level(int32_t re, int32_t im) {
  uint32_t p = (uint32_t)(re * re) + (uint32_t)(im * im);  // under 2^31: S_SH sees to it
  if (p == 0) {
    return 0;
  }
  uint32_t e = 31u - (uint32_t)__builtin_clz(p);
  uint32_t f = e >= 3u ? (p >> (e - 3u)) & 7u : (p << (3u - e)) & 7u;  // the 3 bits after it
  return 8u * e + f;
}

static int32_t clamp16(int32_t v) {
  return v < -32767 ? -32767 : v > 32767 ? 32767 : v;
}

// the mean level of each bin, halved: 0 to 123
static void feature(uint8_t *f) {
  for (uint32_t k = 0; k < S_BINS; k++) {
    f[k]  = (uint8_t)((lv[k] + S_FRAMES / 2u) / S_FRAMES / 2u);  // rounded mean, halved (floor)
    lv[k] = 0;
  }
}

//--------------------------------------
// The MAC: a push a sample; a DFT every S_HOP
//--------------------------------------
static void mac_load_dft(void) {
  mac_init();
  uint32_t c = 0;
  for (uint32_t r = 0; r < 2u * S_BINS; r++) {
    c = mac_load_row(c, s_dft[r], S_FFT);
    mac_load_post(r, 0, 1);
  }
  l_dft        = mac_layer(0, 2u * S_BINS, S_FFT, 0, 0, 0, 0, S_SH, -32767, 32767);
  l_idle       = l_dft;  // between frames: one chunk, its output unread
  l_idle.shape = mac_layer(0, 1, 1, 0, 0, 0, 0, 0, 0, 0).shape;
  mac_ring_layer(&l_idle);
  mac_ring(S_LOG2);
}

static void spectrum_mac(const int8_t *x, uint8_t *f) {
  mac_ring(S_LOG2);  // the head to byte 0
  for (uint32_t i = 0; i < S_LEN; i++) {
    uint32_t frame = (i + 1u >= S_FFT) && ((i + 1u - S_FFT) % S_HOP == 0);
    MAC_CSR(shape) = frame ? l_dft.shape : l_idle.shape;
    mac_push(x[i]);
    if (frame) {
      for (uint32_t k = 0; k < S_BINS; k++) {
        lv[k] += level(mac_out(k), mac_out(S_BINS + k));  // the first waits for the layer
      }
    }
  }
  feature(f);
}

// the same DFT on the CPU, a frame: the MAC's test
static uint32_t dft_cpu(const int8_t *fr, uint32_t k) {
  int32_t re = 1 << (S_SH - 1u), im = 1 << (S_SH - 1u);  // half a step: rounded
  for (uint32_t n = 0; n < S_FFT; n++) {
    re += s_dft[k][n] * fr[n];
    im += s_dft[S_BINS + k][n] * fr[n];
  }
  return level(clamp16(re >> S_SH), clamp16(im >> S_SH));
}

//--------------------------------------
// The CPU: a radix-2 FFT on its own ring
//--------------------------------------
static int8_t   ring[S_FFT];
static uint32_t pos;  // the next sample's place: the oldest

static void fft_frame(void) {
  int32_t re[S_FFT], im[S_FFT];
  for (uint32_t i = 0; i < S_FFT; i++) {  // in bit-reversed order, windowed
    uint32_t n = s_rev[i];
    re[i]      = ring[(pos + n) & (S_FFT - 1u)] * s_hann[n];
    im[i]      = 0;
  }
  for (uint32_t half = 1; half < S_FFT; half *= 2u) {
    uint32_t step = S_FFT / (2u * half);
    for (uint32_t start = 0; start < S_FFT; start += 2u * half) {
      for (uint32_t j = 0; j < half; j++) {
        uint32_t a = start + j, b = a + half;
        int32_t  cr = s_cos[j * step], ci = s_sin[j * step];
        // Q14 twiddles: each product rounded half up
        int32_t tr = (int32_t)(((int64_t)re[b] * cr - (int64_t)im[b] * ci + 8192) >> 14);
        int32_t ti = (int32_t)(((int64_t)re[b] * ci + (int64_t)im[b] * cr + 8192) >> 14);
        re[b]      = re[a] - tr;
        im[b]      = im[a] - ti;
        re[a] += tr;
        im[a] += ti;
      }
    }
  }
  for (uint32_t k = 0; k < S_BINS; k++) {
    int32_t r = clamp16((re[k] + (1 << (S_SH - 1u))) >> S_SH);
    int32_t i = clamp16((im[k] + (1 << (S_SH - 1u))) >> S_SH);
    lv[k] += level(r, i);
  }
}

static void spectrum_fft(const int8_t *x, uint8_t *f) {
  for (uint32_t i = 0; i < S_LEN; i++) {
    ring[pos] = x[i];
    pos       = (pos + 1u) & (S_FFT - 1u);
    if ((i + 1u >= S_FFT) && ((i + 1u - S_FFT) % S_HOP == 0)) {
      fft_frame();
    }
  }
  feature(f);
}

//--------------------------------------
// Bonus 1's models on the features, on the MAC
//--------------------------------------
static void mac_load_models(void) {
  mac_ring(0);                                          // X as step 3's again
  uint32_t c = 2u * S_BINS * mac_chunks(S_FFT), p = 0;  // after the DFT's rows
  l_net1 = mac_layer(c, S_HIDDEN, S_BINS, 0, 1, X_HIDDEN, p, S_SH1, 0, 127);
  for (uint32_t j = 0; j < S_HIDDEN; j++) {
    c = mac_load_row(c, s_w1[j], S_BINS);
    mac_load_post(p++, s_b1[j], s_mul1[j]);
  }
  l_net2 = mac_layer(c, S_KINDS, S_HIDDEN, X_HIDDEN, 0, 0, p, S_SH2, INT32_MIN, INT32_MAX);
  for (uint32_t k = 0; k < S_KINDS; k++) {
    c = mac_load_row(c, s_w2[k], S_HIDDEN);
    mac_load_post(p++, s_b2[k], s_mul2[k]);
  }
  l_corr = mac_layer(c, S_KINDS, S_BINS, 0, 0, 0, p, 0, INT32_MIN, INT32_MAX);
  for (uint32_t k = 0; k < S_KINDS; k++) {
    c = mac_load_row(c, s_tmpl[k], S_BINS);
    mac_load_post(p++, 0, 1);
  }
}

static uint32_t pick(const mac_layer_t *l, const uint8_t *f, uint32_t two) {
  for (uint32_t k = 0; k < S_BINS; k++) {
    mac_x(k, (int8_t)f[k]);
  }
  mac_dense(two ? &l_net1 : l);
  if (two) {
    mac_dense(l);
  }
  uint32_t best = 0;
  int32_t  top  = mac_out(0);
  for (uint32_t k = 1; k < S_KINDS; k++) {
    int32_t s = mac_out(k);
    if (s > top) {
      top  = s;
      best = k;
    }
  }
  return best;
}

//--------------------------------------
// The console
//--------------------------------------
static void line(const char *tag, const uint8_t *f) {
  uart_puts(tag);
  for (uint32_t k = 0; k < S_BINS; k++) {
    uart_puts(k ? " " : "");
    uart_putdec(f[k]);
  }
  uart_puts("\n");
}

static void clocks(const char *what, uint32_t t, uint32_t frames) {
  uart_puts("spectrum: ");
  uart_puts(what);
  uart_putdec(t / frames);
  uart_puts(" clocks a frame\n");
}

int main(void) {
  mac_load_dft();
  uint32_t t_mac = cycles();
  for (uint32_t n = 0; n < S_NOTES; n++) {
    spectrum_mac(s_note[n], f_mac[n]);
  }
  t_mac        = cycles() - t_mac;
  uint32_t t_f = cycles();
  for (uint32_t n = 0; n < S_NOTES; n++) {
    spectrum_fft(s_note[n], f_fft[n]);
  }
  t_f = cycles() - t_f;

  // the MAC's DFT against the CPU's, on the first note
  uint8_t  f_dft[S_BINS];
  uint32_t t_d = cycles();
  for (uint32_t s = 0; s + S_FFT <= S_LEN; s += S_HOP) {
    for (uint32_t k = 0; k < S_BINS; k++) {
      lv[k] += dft_cpu(&s_note[0][s], k);
    }
  }
  feature(f_dft);
  t_d          = cycles() - t_d;
  uint32_t bad = 0;
  for (uint32_t k = 0; k < S_BINS; k++) {
    bad += (f_dft[k] != f_mac[0][k]);
  }

  mac_load_models();
  uint8_t pc[S_NOTES], pn[S_NOTES];
  for (uint32_t n = 0; n < S_NOTES; n++) {
    pc[n] = (uint8_t)pick(&l_corr, f_mac[n], 0);
    pn[n] = (uint8_t)pick(&l_net2, f_mac[n], 1);
  }

  for (uint32_t n = 0; n < S_NOTES; n++) {
    line("mac: ", f_mac[n]);
    line("fft: ", f_fft[n]);
  }
  uart_puts("picks: ");
  for (uint32_t n = 0; n < S_NOTES; n++) {
    uart_putc((char)('0' + pc[n]));
  }
  uart_puts(" ");
  for (uint32_t n = 0; n < S_NOTES; n++) {
    uart_putc((char)('0' + pn[n]));
  }
  uart_puts("\n");
  clocks("the DFT on the MAC, ", t_mac, S_NOTES * S_FRAMES);
  clocks("the FFT in C, ", t_f, S_NOTES * S_FRAMES);
  clocks("the DFT in C, ", t_d, S_FRAMES);
  uart_puts("spectrum: the MAC's DFT as the CPU's: ");
  uart_puts(bad == 0 ? "pass" : "FAIL");
  uart_puts("\nspectrum: done\n");
  for (;;) {
  }
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
