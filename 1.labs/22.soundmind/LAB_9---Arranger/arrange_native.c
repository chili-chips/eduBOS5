// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 22, step 9: the arranger's C (4.sw/examples/arrange.h) on the PC, for
// the check against arranger.py. Reads a tune as arranger.py tune writes
// it, arranges it bar by bar, prints the notes as arranger.py events does.
//
//   arrange_native TUNE.txt VERSION SEED
//   arrange_native take CASES.txt     the voice choice (arr_take): a voice
//                                     and how, a case a line
//
// TUNE.txt: "tempo T"; "meter rule", "meter M OFF" or "weights W0 .. W19"
// (the downbeat model, downbeat.h); "bars B" if only the first B bars;
// then "s d p" a note. CASES.txt: a case is 16 voices, "on off level key
// sounding part swell" each, then "note part swell".
//==========================================================================

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "arrange.h"
#include "downbeat.h"

static const char *const part_names[P_COUNT] = {"clarinet", "cello", "female", "male",
                                                "sazlead",  "saz",   "clar2",  "drone",
                                                "bass",     "drums", "def2"};
static const char *const meter_names[4]      = {"2/4", "3/4", "4/4", "7/8"};

static arr_note_t got[32768];
static uint32_t   n_got;

static void keep(const arr_note_t *n) {
  if (n_got < sizeof got / sizeof got[0]) {
    got[n_got++] = *n;
  }
}

static int by_time(const void *x, const void *y) {
  const arr_note_t *a = x, *b = y;
  if (a->t != b->t) return a->t < b->t ? -1 : 1;
  if (a->part != b->part) return a->part - b->part;
  return a->pitch - b->pitch;
}

// the voice choice: each case's voice and how (arr_take_t)
static int take_cases(const char *path) {
  FILE *f = fopen(path, "r");
  if (!f) {
    perror(path);
    return 1;
  }
  arr_voice_t vo[ARR_VOICES];
  uint32_t    sounding = 0, k = 0;
  unsigned    on, off, level, key, heard, part, swell;
  char        line[128];
  while (fgets(line, sizeof line, f)) {
    if (sscanf(line, "note %u %u", &part, &swell) == 2) {
      arr_note_t n = {.part = (uint8_t)part, .swell = (uint8_t)swell};
      arr_take_t how;
      uint32_t   v = arr_take(vo, sounding, &n, &how);
      printf("%u %u\n", v, how);
      sounding = k = 0;
    }
    else if (k < ARR_VOICES && sscanf(line, "%u %u %u %u %u %u %u", &on, &off, &level, &key, &heard,
                                      &part, &swell) == 7) {
      vo[k] = (arr_voice_t){.on    = on,
                            .off   = off,
                            .level = (uint16_t)level,
                            .key   = (uint8_t)key,
                            .part  = (uint8_t)part,
                            .swell = (uint8_t)swell};
      sounding |= (uint32_t)(heard != 0) << k++;
    }
  }
  fclose(f);
  return 0;
}

int main(int argc, char **argv) {
  static arr_tune_t tu;
  static arr_t      arr;
  char              line[128], word[16];
  int               rule = 1, model = 0, bars = 0, m, off, s, d, p;
  unsigned          tempo = 832000;  // us a quarter
  int32_t           w[DB_FACTS];
  if (argc == 3 && !strcmp(argv[1], "take")) {
    return take_cases(argv[2]);
  }
  if (argc != 4) {
    fprintf(stderr, "usage: arrange_native TUNE.txt VERSION SEED | take CASES.txt\n");
    return 2;
  }
  FILE *f = fopen(argv[1], "r");
  if (!f) {
    perror(argv[1]);
    return 1;
  }
  while (fgets(line, sizeof line, f)) {
    if (!strncmp(line, "weights", 7)) {  // the downbeat model picks the meter
      char *q = line + 7;
      for (uint32_t k = 0; k < DB_FACTS; k++) {
        w[k] = (int32_t)strtol(q, &q, 10);
      }
      model = 1;
      rule  = 0;
    }
    else if (sscanf(line, "meter %d %d", &m, &off) == 2) {
      rule     = 0;
      tu.meter = (uint8_t)m;
      tu.off   = (uint8_t)off;
    }
    else if (sscanf(line, "tempo %u", &tempo) == 1) {
      continue;
    }
    else if (sscanf(line, "bars %d", &bars) == 1) {
      continue;  // stop there, as the board can
    }
    else if (sscanf(line, "%15s", word) == 1 && strcmp(word, "tempo") && strcmp(word, "meter") &&
             sscanf(line, "%d %d %d", &s, &d, &p) == 3 && tu.count < ARR_MAX_NOTES) {
      tu.n[tu.count++] = (arr_tnote_t){(uint16_t)s, (uint8_t)d, (uint8_t)p};
    }
  }
  fclose(f);
  uint32_t version = (uint32_t)atoi(argv[2]);
  uint32_t seed    = (uint32_t)strtoul(argv[3], 0, 0);
  if (model) {
    db_predict(&tu, w);
  }
  arr_analyse(&tu, rule);
  arr_start(&arr, &tu, version, seed, tempo, keep);
  int32_t last = bars > 0 && bars < arr.total ? bars : arr.total;
  for (int32_t b = 1; b <= last; b++) {  // bar by bar, as the board
    arr_make(&arr, b);
  }
  qsort(got, n_got, sizeof got[0], by_time);
  printf("# version %u seed %u: %s pickup-off %u, %d bars, %u notes\n", version, seed,
         meter_names[tu.meter], tu.off, arr.total, n_got);
  for (uint32_t i = 0; i < n_got; i++) {
    const arr_note_t *n = &got[i];
    printf("%u %s %u %u %u %u %u %u\n", n->t, part_names[n->part], n->pitch, n->vel, n->dur,
           n->swell, n->vib, n->vib_stop);
  }
  return 0;
}
