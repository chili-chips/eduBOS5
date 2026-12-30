// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 22, step 9: where does the bar start? A perceptron, one neuron,
// learned on the board. LAB_9's downbeat.py, bit for bit.
//
// A guess: a meter (2/4, 3/4, 4/4) and the place of the first bar line.
// Its 20 facts (db_facts): where the music falls in the bar, the first and
// last notes, the meter, the downbeat notes. The neuron's score: the facts
// times the weights, summed. The best guess wins (db_best).
//
// Learning (db_train): each song in turn; when the neuron picks a wrong
// guess, add the right guess's facts to the weights and take the picked
// one's away. The weights are summed after every song; their mean is the
// answer (the averaged perceptron). The songs: SONGS.BIN from the card.
//==========================================================================

#ifndef DOWNBEAT_H
#define DOWNBEAT_H

#include <stdint.h>

#include "arrange.h"  // arr_tnote_t, the notes; M_2_4 ...

#define DB_FACTS   20u
#define DB_GUESSES 36u  // 8 + 12 + 16: each meter, each place
#define DB_EPOCHS  40u
#define DB_ONE     64  // a share of 1.0

static const uint8_t db_bar[3] = {8, 12, 16};

// a song in SONGS.BIN: its right guess, then its notes
typedef struct {
  uint8_t  meter;
  uint8_t  off;
  uint16_t count;
} db_song_t;

// a place in the bar: 0 the downbeat, 1 the middle beat, 2 another beat,
// 3 an eighth between beats, 4 a sixteenth
static inline uint32_t db_place(uint32_t meter, uint32_t pos) {
  if (pos == 0) {
    return 0;
  }
  if (meter == M_3_4) {
    if (pos % 4u == 0) {
      return 1;
    }
  }
  else if (pos == db_bar[meter] / 2u) {
    return 1;
  }
  else if (pos % 4u == 0) {
    return 2;
  }
  return pos % 2u == 0 ? 3 : 4;
}

// where a guess puts the first bar line, in sixteenths
static inline uint32_t db_first_line(const arr_tnote_t *n, uint32_t meter, uint32_t off) {
  uint32_t bar = db_bar[meter];
  return n[0].s + (bar - (n[0].s + off) % bar) % bar;
}

// the 20 facts of a guess; shares out of 64, floored (all positive)
static inline void db_facts(const arr_tnote_t *n, uint32_t count, uint32_t meter, uint32_t off,
                            uint8_t *x) {
  uint32_t bar   = db_bar[meter];
  uint32_t end   = n[count - 1u].s + n[count - 1u].d;
  uint32_t total = 0, longs = 0;
  uint32_t dur[5] = {0}, lng[5] = {0};
  uint32_t down = 0, longer = 0, shorts = 0, leap = 0;
  for (uint32_t i = 0; i < count; i++) {
    uint32_t c = db_place(meter, (n[i].s + off) % bar);
    total += n[i].d;
    longs += n[i].d >= 4u;
    dur[c] += n[i].d;
    lng[c] += n[i].d >= 4u;
    if (c == 0) {
      down++;
      if (i > 0) {
        longer += n[i].d > n[i - 1u].d;
        leap += (int32_t)n[i].p - (int32_t)n[i - 1u].p >= 3;
      }
      if (i > 1) {
        shorts += n[i - 1u].d <= 2u && n[i - 2u].d <= 2u;
      }
    }
  }
  longs = longs ? longs : 1u;
  down  = down ? down : 1u;
  // a pickup, and the note on the first bar line longer than every note before
  uint32_t first = db_first_line(n, meter, off);
  uint32_t lead  = 0;
  if (first > n[0].s) {
    uint32_t i = 0;
    while (i < count && n[i].s < first) {
      i++;
    }
    lead = i < count && n[i].s == first;
    for (uint32_t j = 0; lead && j < i; j++) {
      lead = n[j].d < n[i].d;
    }
  }
  for (uint32_t c = 0; c < 5u; c++) {
    x[c]      = (uint8_t)(DB_ONE * dur[c] / total);
    x[5u + c] = (uint8_t)(DB_ONE * lng[c] / longs);
  }
  x[10] = first == n[0].s;
  x[11] = (n[count - 1u].s + off) % bar == 0;
  x[12] = (end + off) % bar == 0;
  x[13] = meter == M_2_4;
  x[14] = meter == M_3_4;
  x[15] = meter == M_4_4;
  x[16] = (uint8_t)(DB_ONE * longer / down);
  x[17] = (uint8_t)(DB_ONE * shorts / down);
  x[18] = (uint8_t)(DB_ONE * leap / down);
  x[19] = (uint8_t)lead;
}

// every guess's facts, 2/4 first, then by the place: DB_GUESSES x DB_FACTS
static inline void db_guesses(const arr_tnote_t *n, uint32_t count, uint8_t *x) {
  for (uint32_t m = 0; m < 3u; m++) {
    for (uint32_t off = 0; off < db_bar[m]; off++) {
      db_facts(n, count, m, off, x);
      x += DB_FACTS;
    }
  }
}

// the guess number of meter m, place off
static inline uint32_t db_guess(uint32_t m, uint32_t off) {
  return (m > 0 ? 8u : 0u) + (m > 1 ? 12u : 0u) + off;
}

// the neuron: the best guess's number; ties to the first. x: 4-byte aligned
static inline uint32_t db_best(const uint8_t *x, const int32_t *w) {
  int32_t         top  = 0;
  uint32_t        pick = 0;
  const uint32_t *x4   = (const uint32_t *)x;  // 4 facts a load: the SDRAM is slow
  for (uint32_t g = 0; g < DB_GUESSES; g++) {
    int32_t sc = 0;
    for (uint32_t k = 0; k < DB_FACTS; k += 4u) {
      uint32_t f = *x4++;  // little-endian: fact k in the low byte
      sc += w[k] * (int32_t)(f & 0xffu) + w[k + 1u] * (int32_t)((f >> 8) & 0xffu) +
            w[k + 2u] * (int32_t)((f >> 16) & 0xffu) + w[k + 3u] * (int32_t)(f >> 24);
    }
    if (g == 0 || sc > top) {
      top  = sc;
      pick = g;
    }
  }
  return pick;
}

static inline void db_guess_of(uint32_t g, uint8_t *meter, uint8_t *off) {
  uint32_t m = g < 8u ? 0u : g < 20u ? 1u : 2u;
  *meter     = (uint8_t)m;
  *off       = (uint8_t)(g - db_guess(m, 0));
}

// Python's //, for the mean of the sums
static inline int32_t db_floordiv64(int64_t a, int64_t b) {
  int64_t q = a / b;
  return (int32_t)((a % b != 0 && a < 0) ? q - 1 : q);
}

// learn: songs' facts (n_songs x DB_GUESSES x DB_FACTS, db_guesses), their
// right guesses; the averaged weights into w
static inline void db_train(const uint8_t *facts, const uint8_t *right, uint32_t n_songs,
                            int32_t *w) {
  int32_t cur[DB_FACTS];
  int64_t sum[DB_FACTS];
  for (uint32_t k = 0; k < DB_FACTS; k++) {
    cur[k] = 0;
    sum[k] = 0;
  }
  for (uint32_t e = 0; e < DB_EPOCHS; e++) {
    for (uint32_t s = 0; s < n_songs; s++) {
      const uint8_t *x    = facts + s * DB_GUESSES * DB_FACTS;
      uint32_t       pick = db_best(x, cur);
      if (pick != right[s]) {  // a mistake: towards the right guess
        const uint8_t *r = x + right[s] * DB_FACTS;
        const uint8_t *p = x + pick * DB_FACTS;
        for (uint32_t k = 0; k < DB_FACTS; k++) {
          cur[k] += (int32_t)r[k] - (int32_t)p[k];
        }
      }
      for (uint32_t k = 0; k < DB_FACTS; k++) {
        sum[k] += cur[k];
      }
    }
  }
  for (uint32_t k = 0; k < DB_FACTS; k++) {
    w[k] = db_floordiv64(sum[k], (int64_t)DB_EPOCHS * n_songs);
  }
}

// a tune's meter and first bar line, by the weights
static inline void db_predict(arr_tune_t *tu, const int32_t *w) {
  uint8_t  x[DB_FACTS];
  int32_t  top  = 0;
  uint32_t pick = 0, g = 0;
  for (uint32_t m = 0; m < 3u; m++) {
    for (uint32_t off = 0; off < db_bar[m]; off++, g++) {
      int32_t sc = 0;
      db_facts(tu->n, tu->count, m, off, x);
      for (uint32_t k = 0; k < DB_FACTS; k++) {
        sc += w[k] * x[k];
      }
      if (g == 0 || sc > top) {  // ties to the first, as db_best
        top  = sc;
        pick = g;
      }
    }
  }
  db_guess_of(pick, &tu->meter, &tu->off);
}

#endif  // DOWNBEAT_H

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
