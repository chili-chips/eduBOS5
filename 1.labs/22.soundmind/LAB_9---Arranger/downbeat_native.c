// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 22, step 9: the downbeat perceptron's C (4.sw/examples/downbeat.h) on
// the PC, for the check against downbeat.py: learns from SONGS.BIN as the
// board does, prints the weights, then each song's guess.
//
//   downbeat_native SONGS.BIN
//==========================================================================

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "downbeat.h"

int main(int argc, char **argv) {
  static uint8_t buf[1 << 20];
  if (argc != 2) {
    fprintf(stderr, "usage: downbeat_native SONGS.BIN\n");
    return 2;
  }
  FILE *f = fopen(argv[1], "rb");
  if (!f) {
    perror(argv[1]);
    return 1;
  }
  size_t len = fread(buf, 1, sizeof buf, f);
  fclose(f);
  uint32_t n_songs;
  if (len < 8 || memcmp(buf, "SONG", 4)) {
    fprintf(stderr, "%s: not SONGS.BIN\n", argv[1]);
    return 1;
  }
  memcpy(&n_songs, buf + 4, 4);
  uint8_t            *facts = malloc((size_t)n_songs * DB_GUESSES * DB_FACTS);
  uint8_t            *right = malloc(n_songs);
  const arr_tnote_t **notes = malloc(n_songs * sizeof *notes);
  uint16_t           *count = malloc(n_songs * sizeof *count);
  const uint8_t      *p     = buf + 8;
  for (uint32_t s = 0; s < n_songs; s++) {
    db_song_t h;
    memcpy(&h, p, sizeof h);
    notes[s] = (const arr_tnote_t *)(p + sizeof h);
    count[s] = h.count;
    right[s] = (uint8_t)db_guess(h.meter, h.off);
    db_guesses(notes[s], h.count, facts + (size_t)s * DB_GUESSES * DB_FACTS);
    p += sizeof h + h.count * sizeof(arr_tnote_t);
  }
  int32_t w[DB_FACTS];
  db_train(facts, right, n_songs, w);
  printf("weights");
  for (uint32_t k = 0; k < DB_FACTS; k++) {
    printf(" %d", w[k]);
  }
  printf("\n");
  for (uint32_t s = 0; s < n_songs; s++) {  // each song: the best guess; db_predict too, if it fits
    uint8_t m, off;
    db_guess_of(db_best(facts + (size_t)s * DB_GUESSES * DB_FACTS, w), &m, &off);
    if (count[s] <= ARR_MAX_NOTES) {
      static arr_tune_t tu;
      tu.count = count[s];
      memcpy(tu.n, notes[s], count[s] * sizeof(arr_tnote_t));
      db_predict(&tu, w);
      if (tu.meter != m || tu.off != off) {
        printf("db_predict differs: song %u\n", s);
      }
    }
    printf("guess %u %u %u\n", s, m, off);
  }
  return 0;
}
