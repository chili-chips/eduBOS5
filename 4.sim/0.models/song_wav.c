// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// TetriSaraj's songs to .wav files, on the PC, without the board or a
// simulation. It includes the firmware's own music code
// (5.build/sw/examples/tetris_music.h: the tables and music_sample()), so a
// file holds the samples the firmware puts into the I2S FIFO: one loop of
// each song, music only (no effects), 16-bit mono at the I2S rate.
//
//   make songs          (in 4.sim): the files into 1.labs/08.TetriSaraj-Bare
//   cc -O2 -I5.build/sw/examples -o song_wav 4.sim/0.models/song_wav.c
//   ./song_wav [--check] [--rate HZ] [DIR]
//
// --check: the tables only, no files: every pitch in tone_hz[], every
// length above 0; a line a song (its tones, its length). The files:
// DIR/TetriSaraj-song-<n>-<name>.wav, <n> from 1 as in songs[], <name> the
// song's name up to a '(', in lower case, '-' for the rest. Exits 1 on an
// error.
//==========================================================================

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

// the I2S rate (2.rtl/1.lib/i2s_audio.sv: 108 MHz / (2 x 35 x 32) = 48214 Hz,
// csr.i2s.rate); the firmware reads it, here it is given
static uint32_t snd_rate = 48214;

#include "tetris_music.h"

#define TONES (sizeof(tone_hz) / sizeof(tone_hz[0]))

static void put16(FILE *f, uint32_t v) {
  fputc(v & 0xff, f);
  fputc((v >> 8) & 0xff, f);
}

static void put32(FILE *f, uint32_t v) {
  put16(f, v & 0xffff);
  put16(f, v >> 16);
}

// the song's samples in a loop: what music_sample() gives from the start
// until the first tone comes again
static uint32_t song_samples(const song_t *s) {
  uint32_t n = 0;
  for (uint32_t i = 0; i < s->n; i++) {
    n += snd_rate * (s->ms * s->tone[i].len) / 1000u;
  }
  return n;
}

static int check(int k, const song_t *s) {
  int      bad   = 0;
  uint32_t units = 0;
  for (uint32_t i = 0; i < s->n; i++) {
    const tone_t *t = &s->tone[i];
    if (t->pitch >= TONES || t->len == 0) {
      fprintf(stderr, "song_wav: song %d, tone %u: pitch %u, length %u\n", k, i, t->pitch,
              t->len);
      bad = 1;
    }
    units += t->len;
  }
  if (s->ms == 0) {
    fprintf(stderr, "song_wav: song %d: a unit of 0 ms\n", k);
    bad = 1;
  }
  printf("song %d, %s: %u tones, %u units of %u ms, %.1f s\n", k, s->name, s->n, units, s->ms,
         units * s->ms / 1000.0);
  return bad;
}

static int render(int k, const song_t *s, const char *dir) {
  char name[64], path[512];
  int  j = 0;
  for (const char *c = s->name; *c && *c != '(' && j < (int)sizeof(name) - 1; c++) {
    char ch = *c;
    if (ch >= 'A' && ch <= 'Z') {
      ch = (char)(ch - 'A' + 'a');
    }
    if ((ch >= 'a' && ch <= 'z') || (ch >= '0' && ch <= '9')) {
      name[j++] = ch;
    }
    else if (j > 0 && name[j - 1] != '-') {
      name[j++] = '-';
    }
  }
  while (j > 0 && name[j - 1] == '-') {
    j--;
  }
  name[j] = 0;
  snprintf(path, sizeof(path), "%s/TetriSaraj-song-%d-%s.wav", dir, k, name);
  FILE *f = fopen(path, "wb");
  if (!f) {
    perror(path);
    return 1;
  }
  uint32_t n = song_samples(s);
  fwrite("RIFF", 1, 4, f);
  put32(f, 36 + 2 * n);
  fwrite("WAVEfmt ", 1, 8, f);
  put32(f, 16);
  put16(f, 1);  // PCM
  put16(f, 1);  // mono
  put32(f, snd_rate);
  put32(f, 2 * snd_rate);
  put16(f, 2);
  put16(f, 16);
  fwrite("data", 1, 4, f);
  put32(f, 2 * n);
  music_start(s);
  for (uint32_t i = 0; i < n; i++) {
    put16(f, (uint16_t)(int16_t)music_sample());
  }
  fclose(f);
  printf("song_wav: %s, %u samples\n", path, n);
  return 0;
}

int main(int argc, char **argv) {
  int         only_check = 0;
  const char *dir        = ".";
  for (int i = 1; i < argc; i++) {
    if (strcmp(argv[i], "--check") == 0) {
      only_check = 1;
    }
    else if (strcmp(argv[i], "--rate") == 0 && i + 1 < argc) {
      snd_rate = (uint32_t)strtoul(argv[++i], 0, 10);
    }
    else if (argv[i][0] == '-') {
      fprintf(stderr, "usage: song_wav [--check] [--rate HZ] [DIR]\n");
      return 1;
    }
    else {
      dir = argv[i];
    }
  }
  int bad = 0;
  for (unsigned k = 0; k < SONGS; k++) {
    bad |= check((int)k + 1, &songs[k]);
  }
  if (bad || only_check) {
    return bad;
  }
  for (unsigned k = 0; k < SONGS; k++) {
    bad |= render((int)k + 1, &songs[k], dir);
  }
  return bad;
}
