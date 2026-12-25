// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 22, part 0a: a composer that follows rules, as a musician writes
// them, and throws dice where a rule leaves a choice. No learning: the
// numbers below were read from the sevdalinka library by hand (rules.py
// stats). A tune is two lines of a verse:
//   - line 1 climbs to an early top, then sinks to a resting note;
//   - line 2 does the same, and ends on the final (G4).
// Down mostly by step, up now and then by a leap, as in the songs.
//
// First four tunes on the console, for the bench (rules.py composes the
// same). Then a new tune after each other on the speaker, without end; a
// key on the console: the next one.
//==========================================================================

#include "edusoc.h"
#include "audio.h"
#include "synth.h"

#define MAX_NOTES 48u
#define BASE      67u  // G4, the final
#define BARS      4u   // a line: 3 cells and a cadence
#define NONE      (-1)

typedef struct {
  int8_t  value;
  uint8_t weight;
} odds_t;

typedef struct {
  int8_t  low;  // the range, semitones from the final
  int8_t  high;
  uint8_t melisma;  // the singer's turn on a line's long last note
} instrument_t;

typedef struct {
  uint8_t len[4];  // sixteenths; 0: no more notes
  uint8_t weight;
} cell_t;

#define N_OF(a) (sizeof(a) / sizeof((a)[0]))

// Modes: steps above the final; how many songs (minor, major, hijaz)
static const int8_t modes[3][7] = {
    {0, 2, 3, 5, 7, 8, 10}, {0, 2, 4, 5, 7, 9, 11}, {0, 1, 4, 5, 7, 8, 10}};
static const odds_t mode_odds[] = {{0, 44}, {1, 13}, {2, 10}};

// voice, accordion, saz, violin, clarinet: one after the other, by seed
static const instrument_t instruments[] = {
    {-5, 8, 1}, {-7, 12, 0}, {-2, 12, 0}, {-5, 12, 0}, {-7, 10, 0}};

// Rhythm cells, a 2/4 bar each; a line's last bar has a long note
static const cell_t cells[]    = {{{2, 2, 2, 2}, 8}, {{4, 2, 2}, 5},    {{2, 2, 4}, 5}, {{4, 4}, 4},
                                  {{1, 1, 2, 4}, 3}, {{3, 1, 2, 2}, 2}, {{6, 2}, 2}};
static const cell_t cadences[] = {{{8}, 6}, {{2, 2, 4}, 2}, {{4, 4}, 2}};

static const odds_t first[]        = {{-2, 22}, {0, 15}, {2, 10}, {5, 10}, {3, 3}, {10, 3}};
static const odds_t peak_odds[]    = {{7, 23}, {5, 18}, {10, 10}, {12, 4}, {3, 4}};
static const odds_t peak_at[]      = {{10, 1}, {15, 2}, {20, 3}, {25, 2}, {30, 1}};  // % of a line
static const odds_t rest_tone[]    = {{7, 3}, {5, 2}, {2, 2}};
static const odds_t before_final[] = {{0, 25}, {-1, 16}, {1, 23}};
static const odds_t up[]           = {{1, 1}, {2, 1}, {3, 1}};  // scale steps
static const odds_t down[]         = {{-1, 66}, {0, 16}, {-2, 6}, {1, 12}};

static uint32_t rnd;  // never 0

static uint32_t random32(void) {  // xorshift32 (Marsaglia)
  rnd ^= rnd << 13;
  rnd ^= rnd >> 17;
  rnd ^= rnd << 5;
  return rnd;
}

// one value, drawn by weight, in list order
static int32_t pick(const odds_t *o, uint32_t n) {
  uint32_t total = 0;
  for (uint32_t i = 0; i < n; i++) {
    total += o[i].weight;
  }
  uint32_t r = (uint32_t)(((uint64_t)random32() * total) >> 32);
  while (r >= o->weight) {
    r -= o->weight;
    o++;
  }
  return o->value;
}

static int8_t   tones[24];  // the mode's notes in the instrument's range
static uint32_t n_tones;

static void scale(const int8_t *mode, const instrument_t *in) {
  n_tones = 0;
  for (int32_t o = -12; o <= 12; o += 12) {
    for (uint32_t s = 0; s < 7; s++) {
      int32_t t = o + mode[s];
      if (t >= in->low && t <= in->high) {
        tones[n_tones++] = (int8_t)t;
      }
    }
  }
}

// the scale note nearest to a pitch; the lower one on a tie
static int32_t nearest(int32_t semis) {
  int32_t best = 0;
  for (int32_t i = 0; i < (int32_t)n_tones; i++) {
    int32_t d = tones[i] - semis, b = tones[best] - semis;
    if ((d < 0 ? -d : d) < (b < 0 ? -b : b)) {
      best = i;
    }
  }
  return best;
}

static uint32_t cell(const cell_t *c, uint32_t n, uint8_t *len) {
  odds_t o[8];
  for (uint32_t i = 0; i < n; i++) {
    o[i] = (odds_t){(int8_t)i, c[i].weight};
  }
  const uint8_t *l = c[pick(o, n)].len;
  uint32_t       k = 0;
  while (k < 4 && l[k]) {
    len[k] = l[k];
    k++;
  }
  return k;
}

// up toward the peak: mostly by step, now and then a leap
static int32_t rise(int32_t cur, int32_t peak) {
  odds_t   o[N_OF(up)];
  uint32_t n = 0;
  for (uint32_t i = 0; i < N_OF(up); i++) {
    if (up[i].value <= peak - cur) {
      o[n++] = up[i];
    }
  }
  return cur + pick(o, n);
}

// down toward the goal, mostly by step, never below it; only moves that
// still get there in time
static int32_t sink(int32_t cur, int32_t goal, int32_t left) {
  odds_t   o[N_OF(down)];
  uint32_t n = 0;
  for (uint32_t i = 0; i < N_OF(down); i++) {
    int32_t c = cur + down[i].value;
    if (c >= goal && c < (int32_t)n_tones && c - goal <= 2 * left && goal - c <= left) {
      o[n++] = down[i];
    }
  }
  if (n == 0) {  // cannot happen with these ranges: a step toward the goal
    int32_t m = goal - cur;
    return cur + (m < -2 ? -2 : m > 1 ? 1 : m);
  }
  return cur + pick(o, n);
}

// an arch: start, climb to an early peak, sink to the goal; before: the
// note before the goal, or NONE. Scale indexes into idx, lengths into len
static uint32_t line(int32_t goal, int32_t before, uint8_t *idx, uint8_t *len) {
  uint32_t n = 0;
  for (uint32_t b = 0; b < BARS - 1; b++) {
    n += cell(cells, N_OF(cells), &len[n]);
  }
  n += cell(cadences, N_OF(cadences), &len[n]);

  int32_t last  = before != NONE ? (int32_t)n - 2 : (int32_t)n - 1;  // where the sinking aims
  int32_t aim   = before != NONE ? before : goal;
  int32_t start = nearest(pick(first, N_OF(first)));
  int32_t peak  = nearest(pick(peak_odds, N_OF(peak_odds)));
  peak          = peak > start ? peak : start;
  int32_t top   = aim + 2 < (int32_t)n_tones ? aim + 2 : (int32_t)n_tones - 1;  // an arch, not flat
  peak          = peak > top ? peak : top;
  int32_t at    = 1 + (int32_t)n * pick(peak_at, N_OF(peak_at)) / 100;
  at            = at < (int32_t)n - 3 ? at : (int32_t)n - 3;

  int32_t climbing = start < peak;
  int32_t cur      = start;
  idx[0]           = (uint8_t)start;
  for (int32_t i = 1; i < (int32_t)n; i++) {
    if (climbing) {
      cur      = i == at ? peak : rise(cur, peak);  // at the latest, leap to the top
      climbing = cur < peak;
    }
    else if (i <= last) {
      cur = sink(cur, aim, last - i);
    }
    else {
      cur = goal;
    }
    idx[i] = (uint8_t)cur;
  }
  return n;
}

// the singer's turn on a line's long last note: above, on, below, on
static uint32_t melisma(uint8_t *idx, uint8_t *len, uint32_t n) {
  uint8_t i = idx[n - 1];
  if (len[n - 1] < 8 || i == 0 || i == n_tones - 1) {
    return n;
  }
  static const int8_t  step[4] = {1, 0, -1, 0};
  static const uint8_t lens[4] = {1, 1, 2, 4};
  for (uint32_t k = 0; k < 4; k++) {
    idx[n - 1 + k] = (uint8_t)(i + step[k]);
    len[n - 1 + k] = lens[k];
  }
  return n + 3;
}

static const char *const instrument_names[] = {"voice", "accordion", "saz", "violin", "clarinet"};
static const char *const mode_names[]       = {"minor", "major", "hijaz"};
static uint32_t          inst, mode;  // the last tune's

// a new tune; its notes
static uint32_t compose(note_t *tune, uint32_t seed) {
  static uint8_t idx[MAX_NOTES], len[MAX_NOTES];
  rnd  = seed * 0x9E3779B9u;  // small seeds, far apart
  inst = (seed - 1) % N_OF(instruments);
  mode = (uint32_t)pick(mode_odds, N_OF(mode_odds));
  scale(modes[mode], &instruments[inst]);

  int32_t  final  = nearest(0);
  int32_t  rest   = nearest(pick(rest_tone, N_OF(rest_tone)));
  uint32_t n1     = line(rest, NONE, idx, len);  // line 1 rests
  int32_t  before = final + pick(before_final, N_OF(before_final));
  before          = before < 0 ? 0 : before >= (int32_t)n_tones ? (int32_t)n_tones - 1 : before;
  if (instruments[inst].melisma) {
    n1 = melisma(idx, len, n1);
  }
  uint32_t n = n1 + line(final, before, &idx[n1], &len[n1]);  // line 2 ends on the final
  if (instruments[inst].melisma) {
    n = n1 + melisma(&idx[n1], &len[n1], n - n1);
  }
  for (uint32_t i = 0; i < n; i++) {
    tune[i].note = (uint8_t)(BASE + tones[idx[i]]);
    tune[i].len  = len[i];
  }
  return n;
}

static note_t  tune[MAX_NOTES];
static score_t score = {"a tune", tune, 0, 208333};  // a sixteenth at 72 quarters a minute

int main(void) {
  for (uint32_t seed = 1; seed <= 4; seed++) {
    uint32_t t0 = cycles();
    uint32_t n  = compose(tune, seed);
    uint32_t t  = cycles() - t0;
    uart_puts("\nrules: seed ");
    uart_putdec(seed);
    uart_puts(": ");
    uart_puts(instrument_names[inst]);
    uart_puts(", ");
    uart_puts(mode_names[mode]);
    uart_puts(", ");
    uart_putdec(n);
    uart_puts(" notes, ");
    uart_putdec(t / n);
    uart_puts(" clocks each\ntune:");
    for (uint32_t i = 0; i < n; i++) {
      uart_putc(' ');
      uart_putdec(tune[i].note);
      uart_putc('.');
      uart_putdec(tune[i].len);
    }
  }
  uart_puts("\nrules: done; a key: the next tune\n");

  voice_t v;
  synth_rate = audio_rate();
  audio_enable(1);
  for (uint32_t seed = 1;; seed++) {
    score.n = compose(tune, seed);
    uart_puts("rules: plays ");
    uart_putdec(seed);
    uart_putc('\n');
    voice_init(&v, 4000, synth_rate / 375u);
    voice_play(&v, &score, 0);
    while (voice_busy(&v) && uart_getc() < 0) {
      audio_put((int16_t)voice_sample(&v), 0);
    }
  }
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
