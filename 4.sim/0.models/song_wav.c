// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// TetriSaraj's songs to .wav files, on the PC, without the board or a
// simulation. It includes the firmware's own music code
// (5.build/sw/examples/tetris_music.h: the songs, from the .mid files of
// 5.build/sw/music; synth.h: the synth), so a file holds the samples the
// firmware puts into the I2S FIFO: one loop of each song, music only (no
// effects), 16-bit mono at the I2S rate.
//
//   make songs          (in 4.sim): the files into 1.labs/08.TetriSaraj-Bare
//   cc -O2 -I5.build/sw/examples -o song_wav 4.sim/0.models/song_wav.c
//   ./song_wav [--check] [--rate HZ] [DIR]
//
// --check: the scores only, no files: every note a MIDI note, a rest or a
// tie, every length above 0; a line a song (its notes, its length). The
// files: DIR/TetriSaraj-song-<n>-<name>.wav, <n> from 1 as in songs[],
// <name> the song's name up to a '(', in lower case, '-' for the rest.
// Exits 1 on an error.
//==========================================================================

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "tetris_music.h"

// the I2S rate (2.rtl/1.lib/i2s_audio.sv: 108 MHz / (2 x 70 x 32) = 24107 Hz,
// csr.i2s.rate); the firmware reads it, here it is given
#define RATE 24107

static void put16(FILE *f, uint32_t v) {
  fputc(v & 0xff, f);
  fputc((v >> 8) & 0xff, f);
}

static void put32(FILE *f, uint32_t v) {
  put16(f, v & 0xffff);
  put16(f, v >> 16);
}

// the song's samples in a loop: what music_sample() gives from the start
// until the first note comes again
static uint32_t song_samples(const score_t *s) {
  uint32_t n = 0;
  for (uint32_t i = 0; i < s->n; i++) {
    n += note_samples(s->notes[i].len, s->unit_us);
  }
  return n;
}

static int check(int k, const score_t *s) {
  int      bad   = 0;
  uint32_t units = 0;
  for (uint32_t i = 0; i < s->n; i++) {
    const note_t *t = &s->notes[i];
    if ((t->note > 127 && t->note != TIE) || t->len == 0 || (i == 0 && t->note == TIE)) {
      fprintf(stderr, "song_wav: song %d, note %u: number %u, length %u\n", k, i, t->note,
              t->len);
      bad = 1;
    }
    units += t->len;
  }
  if (s->unit_us == 0) {
    fprintf(stderr, "song_wav: song %d: a unit of 0 us\n", k);
    bad = 1;
  }
  printf("song %d, %s: %u notes, %u units of %u us, %.1f s\n", k, s->name, s->n, units,
         s->unit_us, units * (s->unit_us / 1e6));
  return bad;
}

static int render(int k, const score_t *s, const char *dir) {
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
  put32(f, synth_rate);
  put32(f, 2 * synth_rate);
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
  synth_rate             = RATE;
  for (int i = 1; i < argc; i++) {
    if (strcmp(argv[i], "--check") == 0) {
      only_check = 1;
    }
    else if (strcmp(argv[i], "--rate") == 0 && i + 1 < argc) {
      synth_rate = (uint32_t)strtoul(argv[++i], 0, 10);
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
    bad |= check((int)k + 1, songs[k]);
  }
  if (bad || only_check) {
    return bad;
  }
  for (unsigned k = 0; k < SONGS; k++) {
    bad |= render((int)k + 1, songs[k], dir);
  }
  return bad;
}
