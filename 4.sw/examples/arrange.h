// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 22, step 9: the arranger's rules, in C. A one-line tune becomes a
// small sevdah group: a lead plays it note for note, the others accompany.
// The same rules as LAB_9's arranger.py, in integers, note for note:
//
//   the tune    its mode (the notes above the final), its meter and
//               pickup, a chord a bar
//   the parts   lead, saz, second clarinet, ud, cello drone, two def
//               players; each with its own random stream (xorshift32)
//   the notes   made bar by bar: arr_make() adds every note that starts
//               before a bar to the caller's list (arr_emit)
//
// Swells and vibrato are not events here: each note carries their kind,
// and the player runs them on the note's voice. Each saz stroke also
// strikes the open courses: three more notes, their level a swell kind.
// The player's voice choice is here too (arr_take), so the PC checks it.
//
// Plain C with stdint only: the same file runs on the PC (arrange_native.c,
// the check against arranger.py) and on eduBOS5 (arranger.c).
//==========================================================================

#ifndef ARRANGE_H
#define ARRANGE_H

#include <stdint.h>

#include "arrange_table.h"  // arr_sin: sin(2 pi k / 256), Q14 (arranger.py table)

#define ARR_MAX_NOTES 96u  // the composer's longest tune
#define ARR_MAX_BARS  64u  // a tune's bars
#define ARR_SIX       120  // ticks a sixteenth (MIDI, 480 a quarter)
#define ARR_CLAR_LOW  50   // D3: the clarinet's lowest note
#define ARR_INTRO     2    // bars of def and drone before the tune
#define ARR_TREM      12   // saz tremolo strokes a second
#define ARR_COURSES   3    // the saz's open courses, struck with every stroke

#define ARR_RING    (16 * ARR_SIX - 1)  // the part's last course rings 4 beats
#define ARR_HUM_MAX 6                   // the most a saz stroke comes after its sixteenth

// the parts: their random streams, the bank's instruments, the mix
enum {
  P_CLARINET = 0,
  P_CELLO    = 1,
  P_FEMALE   = 2,
  P_MALE     = 3,
  P_SAZLEAD  = 4,
  P_SAZ      = 5,
  P_CLAR2    = 6,
  P_DRONE    = 7,
  P_BASS     = 8,
  P_DRUMS    = 9,
  P_DEF2     = 10,
  P_COUNT    = 11
};

// a note's swell: its loudness over its length
enum {
  SW_FLAT    = 0,  // as struck
  SW_STEADY  = 1,  // a short lead note
  SW_LEAD    = 2,  // a long lead note: up and down
  SW_FADE    = 3,  // the held last note: dying away
  SW_COUNTER = 4,  // the second clarinet's bar
  SW_ANSWER  = 5,  // the clarinet's answer
  SW_COURSE  = 6   // 6 to 8: an open course, steady, under its stroke
};

// the open courses: semitones above the low final (G2 to F#3)
static const uint8_t arr_course_iv[ARR_COURSES] = {0, 12, 19};

// a note's vibrato
enum { VIB_NONE = 0, VIB_CELLO = 1, VIB_VOICE = 2, VIB_CLARINET = 3 };

// def keys in the bank's kit
enum { KEY_DUM_LOW = 35, KEY_JINGLE = 54, KEY_TEK = 62, KEY_DUM = 64 };

// the meters
enum { M_2_4 = 0, M_3_4 = 1, M_4_4 = 2, M_7_8 = 3 };

typedef struct {
  uint16_t s;  // start, in sixteenths
  uint8_t  d;  // length, in sixteenths
  uint8_t  p;  // MIDI pitch
} arr_tnote_t;

// a note to play: times in ticks
typedef struct {
  uint32_t t;
  uint16_t dur;
  uint8_t  part;
  uint8_t  pitch;
  uint8_t  vel;
  uint8_t  swell;
  uint8_t  vib;
  uint16_t vib_stop;  // ticks after t: the vibrato ends
} arr_note_t;

typedef void (*arr_emit_t)(const arr_note_t *n);

// the tune and what the rules read from it
typedef struct {
  arr_tnote_t n[ARR_MAX_NOTES];
  uint32_t    count;
  uint8_t     meter;  // M_*
  uint8_t     bar;    // sixteenths a bar
  uint8_t     off;    // sixteenths before the first note: the bar's start
  uint8_t     bars;
  uint8_t     final;  // its pitch class
  uint8_t     scale[7];
  uint8_t     med;                    // the middle pitch
  uint8_t     lo;                     // the lowest pitch
  uint8_t     phrase[ARR_MAX_NOTES];  // a line's number, each note
  uint8_t     plen[ARR_MAX_NOTES];    // notes in each line
  uint8_t     harm[ARR_MAX_BARS];     // a chord a bar: root, third, cadence
} arr_tune_t;

// a bar's chord, packed in one byte
#define H_ROOT(h)             ((h) & 15u)
#define H_THIRD(h)            ((((h) >> 4) & 1u) ? 4 : 3)
#define H_CAD(h)              (((h) >> 5) & 1u)
#define H_PACK(r, third, cad) ((uint8_t)((r) | ((third) == 4 ? 16u : 0u) | ((cad) ? 32u : 0u)))

//--------------------------------------
// Small integer tools
//--------------------------------------
static inline int32_t arr_floordiv(int32_t a, int32_t b) {  // Python's //, b > 0
  int32_t q = a / b;
  return (a % b != 0 && a < 0) ? q - 1 : q;
}

static inline int32_t arr_mod(int32_t a, int32_t b) {  // Python's %, b > 0
  int32_t r = a % b;
  return r < 0 ? r + b : r;
}

static inline int32_t arr_clamp(int32_t x, int32_t lo, int32_t hi) {
  return x < lo ? lo : x > hi ? hi : x;
}

// sin(pi x), x = num / den in 0..1: the table at x to 1/128, rounded
static inline int32_t arr_sin_half(int32_t num, int32_t den) {
  return arr_sin[(num * 128 + den / 2) / den];
}

// xorshift32 (Marsaglia), one stream a part
static inline uint32_t arr_next(uint32_t *s) {
  uint32_t x = *s;
  x ^= x << 13;
  x ^= x >> 17;
  x ^= x << 5;
  *s = x;
  return x;
}

// timing play, about normal: three bytes of one draw, 2 x sum - 765 (a
// spread of about 256), times sd in 1/16 ticks; rounded, clamped
static inline int32_t arr_hum(uint32_t *s, int32_t sd16, int32_t lim) {
  uint32_t r = arr_next(s);
  int32_t  b = (int32_t)((r & 255u) + ((r >> 8) & 255u) + ((r >> 16) & 255u));
  int32_t  h = ((2 * b - 765) * sd16 + 2048) >> 12;  // arithmetic shift: floor
  return arr_clamp(h, -lim, lim);
}

// -a to a, all equally likely: multiply and shift, no divide
static inline int32_t arr_spread(uint32_t *s, int32_t a) {
  return (int32_t)(((arr_next(s) >> 16) * (uint32_t)(2 * a + 1)) >> 16) - a;
}

static inline uint32_t arr_part_seed(uint32_t seed, uint32_t version, uint32_t part) {
  uint32_t x = seed * 0x9E3779B9u + version * 0x85EBCA6Bu + (part + 1u) * 0xC2B2AE35u;
  x ^= x >> 16;
  x *= 0x7FEB352Du;
  x ^= x >> 15;
  return x ? x : 1u;
}

//--------------------------------------
// The tune: mode, meter, phrases, chords
//--------------------------------------
static const uint8_t arr_bar_len[4] = {8, 12, 16, 14};

// the accent of a place in a bar, in 1/100
static inline int32_t arr_accent(uint32_t meter, int32_t pos) {
  switch (meter) {
    case M_2_4:
      if (pos == 0) return 100;
      if (pos == 4) return 50;
      break;
    case M_4_4:
      if (pos == 0) return 100;
      if (pos == 8) return 70;
      if (pos == 4 || pos == 12) return 45;
      break;
    default:  // 3/4, 7/8: three beats
      if (pos == 0) return 100;
      if (pos == 4 || pos == 8) return 50;
      break;
  }
  return pos % 2 == 0 ? 15 : 0;
}

static inline void arr_find_mode(arr_tune_t *tu) {
  uint32_t h[12] = {0};
  tu->final      = tu->n[tu->count - 1u].p % 12u;
  for (uint32_t i = 0; i < tu->count; i++) {
    h[(tu->n[i].p + 12u - tu->final) % 12u] += tu->n[i].d;
  }
  uint8_t sec  = h[1] > h[2] ? 1 : 2;
  uint8_t thi  = h[3] > h[4] ? 3 : 4;
  uint8_t six  = h[8] + h[9] ? (h[9] > h[8] ? 9 : 8) : (thi == 4 && sec == 2 ? 9 : 8);
  tu->scale[0] = 0;
  tu->scale[1] = sec;
  tu->scale[2] = thi;
  tu->scale[3] = h[5] >= h[6] ? 5 : 6;
  tu->scale[4] = 7;
  tu->scale[5] = six;
  tu->scale[6] = h[10] + h[11] ? (h[11] > h[10] ? 11 : 10) : 10;
}

// arrange.py's find_meter, in integers: its scores x 100 x the tune's length
static inline void arr_meter_rule(arr_tune_t *tu) {
  static const int8_t prior[4] = {12, 0, 3, -5};
  const arr_tnote_t  *last     = &tu->n[tu->count - 1u];
  int32_t             end      = last->s + last->d;
  int32_t             tot      = 0;
  int32_t             best     = 0;
  for (uint32_t i = 0; i < tu->count; i++) {
    tot += tu->n[i].d;
  }
  for (uint32_t m = 0; m < 4u; m++) {
    int32_t bar = arr_bar_len[m];
    for (int32_t off = 0; off < bar; off++) {
      int32_t sc = 0;
      for (uint32_t i = 0; i < tu->count; i++) {
        sc += tu->n[i].d * arr_accent(m, (tu->n[i].s + off) % bar);
      }
      int32_t fs    = (last->s + off) % bar;
      int32_t bonus = fs == 0 ? 25 : arr_accent(m, fs) >= 50 ? 10 : 0;
      bonus += (end + off) % bar == 0 ? 10 : 0;
      sc += (bonus + prior[m]) * tot;
      if ((m == 0 && off == 0) || sc > best) {
        best      = sc;
        tu->meter = (uint8_t)m;
        tu->off   = (uint8_t)off;
      }
    }
  }
}

// a line ends on a long note: 6 sixteenths or more
static inline void arr_phrases(arr_tune_t *tu) {
  uint8_t k = 0;
  for (uint32_t i = 0; i < tu->count; i++) {
    tu->plen[i] = 0;
  }
  for (uint32_t i = 0; i < tu->count; i++) {
    tu->phrase[i] = k;
    tu->plen[k]++;
    if (tu->n[i].d >= 6u && i + 1u < tu->count) {
      k++;
    }
  }
}

// a chord a bar from the melody notes in it, scores x 10; the tonic at the end
static inline void arr_harmony(arr_tune_t *tu) {
  uint8_t              roots[6], thirds[6], nch = 0;
  int32_t              bar      = tu->bar;
  int32_t              off      = tu->off;
  uint8_t              tonic    = H_PACK(0, tu->scale[2], 0);
  uint8_t              prev     = tonic;
  int32_t              fin_bar  = (tu->n[tu->count - 1u].s + off) / bar;
  uint64_t             long_end = 0;  // the bars where a line ends
  static const uint8_t degs[6]  = {0, 3, 6, 4, 1, 5};
  for (uint32_t k = 0; k < 6u; k++) {  // triads of the mode's own notes, perfect fifth only
    uint8_t r = tu->scale[degs[k]];
    uint8_t t = (uint8_t)((tu->scale[(degs[k] + 2u) % 7u] + 12u - r) % 12u);
    uint8_t f = (uint8_t)((tu->scale[(degs[k] + 4u) % 7u] + 12u - r) % 12u);
    if (f == 7u && (t == 3u || t == 4u)) {
      roots[nch]  = r;
      thirds[nch] = t;
      nch++;
    }
  }
  for (uint32_t i = 0; i + 1u < tu->count; i++) {
    if (tu->n[i].d >= 6u) {
      long_end |= 1ull << ((tu->n[i].s + off) / bar);
    }
  }
  for (int32_t b = 0; b < tu->bars; b++) {
    int32_t lo = b * bar, hi = lo + bar;
    if (b == fin_bar) {
      tu->harm[b] = tonic;
      continue;
    }
    int32_t best = 0;
    uint8_t pick = tonic;
    for (uint32_t c = 0; c < nch; c++) {
      uint8_t ch = H_PACK(roots[c], thirds[c], 0);
      int32_t sc = 0;
      for (uint32_t i = 0; i < tu->count; i++) {
        int32_t a  = tu->n[i].s + off;
        int32_t e  = a + tu->n[i].d;
        int32_t ov = (e < hi ? e : hi) - (a > lo ? a : lo);
        if (ov <= 0) {
          continue;
        }
        int32_t strong = a % bar == 0 || a < lo;
        int32_t rel    = (tu->n[i].p + 12 - tu->final) % 12;
        int32_t in     = rel == roots[c] || rel == (roots[c] + thirds[c]) % 12 ||
                     rel == (roots[c] + 7) % 12;
        sc += in ? ov * (strong ? 15 : 10) : -ov * (strong ? 9 : 6);  // -0.6 x the weight
      }
      sc += roots[c] == 0 ? 15 : 0;
      sc += ch == (prev & 31u) ? 4 : 0;
      if (c == 0 || sc > best) {
        best = sc;
        pick = ch;
      }
    }
    prev        = pick;
    int32_t cad = ((long_end >> b) & 1u) || b == fin_bar - 1;
    tu->harm[b] = (uint8_t)(pick | (cad ? 32u : 0u));
  }
}

// the tune ready: notes in n[], count set; meter rule or model set later
static inline void arr_analyse(arr_tune_t *tu, int use_rule) {
  arr_find_mode(tu);
  if (use_rule) {
    arr_meter_rule(tu);
  }
  tu->bar                 = arr_bar_len[tu->meter];
  const arr_tnote_t *last = &tu->n[tu->count - 1u];
  tu->bars                = (uint8_t)((last->s + last->d + tu->off + tu->bar - 1u) / tu->bar);
  tu->lo                  = 255u;
  uint32_t k              = tu->count / 2u;  // the middle pitch: k notes lie below it, k + 1 not
  for (uint32_t i = 0; i < tu->count; i++) {
    uint32_t below = 0, upto = 0;
    for (uint32_t j = 0; j < tu->count; j++) {
      below += tu->n[j].p < tu->n[i].p;
      upto += tu->n[j].p <= tu->n[i].p;
    }
    if (below <= k && k < upto) {
      tu->med = tu->n[i].p;
    }
    if (tu->n[i].p < tu->lo) {
      tu->lo = tu->n[i].p;
    }
  }
  arr_phrases(tu);
  arr_harmony(tu);
}

//--------------------------------------
// The arrangement: each part a cursor over its units (a tune note or a
// bar), made when the unit starts before the bar asked for
//--------------------------------------
typedef struct {
  const arr_tune_t *tu;
  arr_emit_t        emit;
  uint32_t          version;
  uint32_t          tempo;  // us a quarter
  uint32_t          rng[P_COUNT];
  int32_t           bt;  // ticks a bar
  int32_t           nb;  // the tune's bars
  int32_t           passes;
  int32_t           total;  // bars in all: intro, passes, the ending bar
  int32_t           end_t;
  // the cursors: pass, note or bar
  int32_t lead_k, lead_i, lead_on, lead_j;
  int32_t saz_k, saz_i;
  int32_t clar2_k, clar2_u;
  int32_t bass_k, bass_b;
  int32_t drone_b;
  int32_t drums_b;
  int32_t def2_b, def2_roll;
} arr_t;

// each version's leads, in turn (arranger.py's PASSES)
static const uint8_t arr_passes[7][2] = {{0, 0},
                                         {P_CLARINET, 0xff},
                                         {P_CELLO, 0xff},
                                         {P_CLARINET, P_CELLO},
                                         {P_SAZLEAD, 0xff},
                                         {P_SAZLEAD, P_CLARINET},
                                         {P_FEMALE, P_MALE}};

static inline void arr_note(const arr_t *a, int32_t t, int32_t dur, uint32_t part, int32_t pitch,
                            int32_t vel, uint32_t swell, uint32_t vib, int32_t vib_stop) {
  arr_note_t n;
  n.t        = (uint32_t)(t < 0 ? 0 : t);
  n.dur      = (uint16_t)(dur < 20 ? 20 : dur);
  n.part     = (uint8_t)part;
  n.pitch    = (uint8_t)pitch;
  n.vel      = (uint8_t)arr_clamp(vel, 1, 127);
  n.swell    = (uint8_t)swell;
  n.vib      = (uint8_t)vib;
  n.vib_stop = (uint16_t)vib_stop;
  a->emit(&n);
}

static inline int32_t arr_low_pitch(int32_t rel, int32_t final, int32_t lo, int32_t hi) {
  int32_t pc = (final + rel) % 12;
  int32_t p  = lo + arr_mod(pc - lo, 12);
  return p <= hi ? p : p - 12;
}

static inline uint32_t arr_lead_of(const arr_t *a, int32_t k) {
  return arr_passes[a->version][k];
}

static inline int32_t arr_t0(const arr_t *a, int32_t k) {
  return (ARR_INTRO + k * a->nb) * a->bt;
}

static inline int32_t arr_hold(const arr_t *a, int32_t k) {  // the last pass holds to the end
  return k == a->passes - 1 ? a->end_t : 0;
}

// the saz under this pass's lead? and how soft
static inline int32_t arr_saz_soft(const arr_t *a, int32_t k) {
  uint32_t lead = arr_lead_of(a, k);
  if (a->version == 3u) {
    return lead == P_CELLO ? 6 : 0;
  }
  if ((lead == P_CLARINET && (a->version == 1u || a->version == 5u)) || lead == P_FEMALE) {
    return 10;
  }
  return -1;  // no saz
}

// the clarinet answering in this pass? (the second clarinet's units: notes)
static inline int32_t arr_answers(const arr_t *a, int32_t k) {
  uint32_t lead = arr_lead_of(a, k);
  return (a->version == 5u && lead == P_SAZLEAD) || lead == P_MALE;
}

// a lead's octave against the print: the cello and the male voice an octave
// down; the clarinet too, in its low register, when the tune then stays at
// D3 or above
static inline int32_t arr_lead_shift(uint32_t role, const arr_tune_t *tu) {
  if (role == P_CLARINET) {
    return tu->lo - 12 >= ARR_CLAR_LOW ? -12 : 0;
  }
  return role == P_CELLO || role == P_MALE ? -12 : 0;
}

//--------------------------------------
// The lead: the tune as given, loudness by line and beat, legato, swells,
// vibrato. Note i of pass k
//--------------------------------------
static inline void arr_lead_note(arr_t *a, int32_t k, int32_t i) {
  const arr_tune_t  *tu    = a->tu;
  uint32_t           role  = arr_lead_of(a, k);
  uint32_t          *rng   = &a->rng[role];
  const arr_tnote_t *n     = &tu->n[i];
  int32_t            t0    = arr_t0(a, k);
  int32_t            hold  = arr_hold(a, k);
  int32_t            last  = i == (int32_t)tu->count - 1;
  int32_t            bowed = role == P_CELLO;
  int32_t            sung  = role == P_FEMALE || role == P_MALE;
  int32_t            sh    = arr_lead_shift(role, tu);
  if (i == 0) {
    a->lead_on = t0 + (n->s + tu->off) * ARR_SIX;  // the first note: no play
    a->lead_j  = 0;
  }
  int32_t start = a->lead_on;
  if (!last) {  // the next onset, for legato
    a->lead_on = t0 + (n[1].s + tu->off) * ARR_SIX + arr_hum(rng, 38, 5);
  }
  if (i > 0 && tu->phrase[i] != tu->phrase[i - 1]) {
    a->lead_j = 0;
  }
  int32_t j   = a->lead_j++;
  int32_t pos = (n->s + tu->off) % tu->bar;
  int32_t acc = arr_accent(tu->meter, pos);
  int32_t v16 = (bowed ? 78 : 80) * 16 +
                ((12 * 16 * arr_sin_half(2 * j + 1, 2 * tu->plen[tu->phrase[i]]) + 8192) >> 14);
  v16 += 16 * (pos == 0 ? 7 : acc >= 50 ? 3 : pos % 2 ? -4 : 0);
  v16 += arr_floordiv(16 * 6 * ((int32_t)n->p - tu->med), 10) + (n->d >= 4u ? 48 : 0);
  v16 += 16 * arr_spread(rng, 3) - (last ? 48 : 0);
  int32_t nominal = t0 + (n->s + tu->off + n->d) * ARR_SIX;
  int32_t end;
  if (last && hold) {
    end = hold;
  }
  else if (!last && n[1].s == n->s + n->d) {
    end = a->lead_on + (n[1].p != n->p ? 16 : -24);  // legato, or re-tongued
  }
  else {
    end = nominal - 12;
  }
  uint32_t swell = last && hold ? SW_FADE : n->d >= 4u ? SW_LEAD : SW_STEADY;
  uint32_t vib   = VIB_NONE;
  int32_t  stop  = 0;
  if (n->d >= (bowed || sung ? 4u : 6u) || (last && hold)) {
    vib  = bowed ? VIB_CELLO : sung ? VIB_VOICE : VIB_CLARINET;
    stop = (last ? end : a->lead_on) - 6 - start;
  }
  arr_note(a, start, end - start, role, n->p + sh, v16 >> 4, swell, vib, stop);
}

//--------------------------------------
// The saz's tremolo: ARR_TREM strokes a second, spread evenly over a note;
// each rings until the next one starts, the last until the note's end
//--------------------------------------

// arrange.py's tremolo(): round(ticks x tempo x TREM / (480 x 10^6)), at
// least 1; a tie to the even count, as Python's round()
static inline int32_t arr_tremolo(const arr_t *a, int32_t ticks) {
  uint64_t den = 480ull * 1000000u;
  uint64_t num = (uint64_t)(uint32_t)ticks * a->tempo * ARR_TREM;
  uint32_t q   = (uint32_t)(num / den);
  uint64_t r2  = 2u * (num - q * den);
  if (r2 > den || (r2 == den && (q & 1u))) {
    q++;
  }
  return q ? (int32_t)q : 1;
}

// the stroke before this one, once this one's onset is known
typedef struct {
  int32_t t, vel;  // onset (ticks), velocity; t < 0: none yet
} arr_stroke_t;

static inline void arr_stroke(const arr_t *a, arr_stroke_t *prev, uint32_t part, int32_t pitch,
                              int32_t t, int32_t vel) {
  if (prev->t >= 0) {
    arr_note(a, prev->t, t - prev->t, part, pitch, prev->vel, SW_FLAT, VIB_NONE, 0);
  }
  prev->t   = t;
  prev->vel = vel;
}

// the open courses a stroke strikes: the low final, its octave, the fifth
// above, as loud. until: by when the next stroke comes, 0: the part's last
// note. The player cuts a course where it is struck again
static inline void arr_courses(const arr_t *a, uint32_t part, int32_t t, int32_t vel,
                               int32_t until) {
  int32_t low = 43 + arr_mod(a->tu->final - 43, 12);
  for (uint32_t k = 0; k < ARR_COURSES; k++) {
    arr_note(a, t, until ? until - t : ARR_RING, part, low + arr_course_iv[k], vel, SW_COURSE + k,
             VIB_NONE, 0);
  }
}

// a saz part in pass k?
static inline int32_t arr_saz_in(const arr_t *a, uint32_t part, int32_t k) {
  return part == P_SAZ ? arr_saz_soft(a, k) >= 0 : arr_lead_of(a, k) == P_SAZLEAD;
}

// note i of pass k: by when the part's next note has its first stroke; 0: none
static inline int32_t arr_saz_until(const arr_t *a, uint32_t part, int32_t k, int32_t i) {
  const arr_tune_t *tu = a->tu;
  if (i + 1 < (int32_t)tu->count) {
    return arr_t0(a, k) + (tu->n[i + 1].s + tu->off) * ARR_SIX + ARR_HUM_MAX;
  }
  if (k + 1 < a->passes && arr_saz_in(a, part, k + 1)) {
    return arr_t0(a, k + 1) + (tu->n[0].s + tu->off) * ARR_SIX + ARR_HUM_MAX;
  }
  return 0;
}

//--------------------------------------
// The saz as the lead: an octave down, a long note trembles
//--------------------------------------
static inline void arr_saz_lead_note(arr_t *a, int32_t k, int32_t i) {
  const arr_tune_t  *tu   = a->tu;
  uint32_t          *rng  = &a->rng[P_SAZLEAD];
  const arr_tnote_t *n    = &tu->n[i];
  int32_t            hold = arr_hold(a, k);
  int32_t            held = i == (int32_t)tu->count - 1 && hold;
  if (i == 0 || tu->phrase[i] != tu->phrase[i - 1]) {
    a->lead_j = 0;
  }
  int32_t j   = a->lead_j++;
  int32_t at  = arr_t0(a, k) + (n->s + tu->off) * ARR_SIX + (i ? arr_hum(rng, 38, 5) : 0);
  int32_t pos = (n->s + tu->off) % tu->bar;
  int32_t v16 = 78 * 16 +
                ((8 * 16 * arr_sin_half(2 * j + 1, 2 * tu->plen[tu->phrase[i]]) + 8192) >> 14);
  v16 += 16 * (pos == 0 ? 7 : arr_accent(tu->meter, pos) >= 50 ? 3 : 0);
  int32_t len = n->d * ARR_SIX;
  if (held && hold - at > len) {  // the last note trembles to the end
    len = hold - at;
  }
  int32_t      strokes = n->d >= 4u || held ? arr_tremolo(a, len) : 1;
  int32_t      until   = arr_saz_until(a, P_SAZLEAD, k, i);
  arr_stroke_t prev    = {-1, 0};
  for (int32_t q = 0; q < strokes; q++) {
    int32_t vq = q == 0 ? v16 : v16 - 16 * (q % 2 ? 14 : 8);
    if (held) {
      vq -= 16 * 30 * q / strokes;  // dying away; positive: floor
    }
    int32_t t   = at + q * len / strokes + (q ? arr_hum(rng, 48, 6) : 0);
    int32_t vel = (vq >> 4) + arr_spread(rng, 3);
    arr_stroke(a, &prev, P_SAZLEAD, n->p - 12, t, vel);
    arr_courses(a, P_SAZLEAD, t, vel, until);
  }
  arr_stroke(a, &prev, P_SAZLEAD, n->p - 12, at + len - 14, 0);  // the last ends here
}

//--------------------------------------
// The saz under a lead: the tune an octave down, a tremolo on long notes
//--------------------------------------
static inline void arr_saz_note(arr_t *a, int32_t k, int32_t i) {
  const arr_tune_t  *tu    = a->tu;
  uint32_t          *rng   = &a->rng[P_SAZ];
  const arr_tnote_t *n     = &tu->n[i];
  int32_t            soft  = arr_saz_soft(a, k);
  int32_t            hold  = arr_hold(a, k);
  int32_t            last  = i == (int32_t)tu->count - 1;
  int32_t            at    = arr_t0(a, k) + (n->s + tu->off) * ARR_SIX;
  int32_t            until = arr_saz_until(a, P_SAZ, k, i);
  if (n->d >= 4u && !(last && hold)) {
    int32_t      len     = n->d * ARR_SIX;
    int32_t      strokes = arr_tremolo(a, len);
    arr_stroke_t prev    = {-1, 0};
    for (int32_t q = 0; q < strokes; q++) {
      int32_t six  = q * len / (strokes * ARR_SIX);  // the sixteenth it falls in
      int32_t down = (n->s + tu->off + six) % tu->bar == 0 &&
                     (q == 0 || (q - 1) * len / (strokes * ARR_SIX) < six);
      int32_t v   = (q == 0 ? 60 : q % 2 == 0 ? 50 : 43) + (down ? 5 : 0);
      int32_t t   = at + q * len / strokes + arr_hum(rng, 48, 6);
      int32_t vel = v - soft + arr_spread(rng, 3);
      arr_stroke(a, &prev, P_SAZ, n->p - 12, t, vel);
      arr_courses(a, P_SAZ, t, vel, until);
    }
    arr_stroke(a, &prev, P_SAZ, n->p - 12, at + len - 14, 0);  // the last ends here
    return;
  }
  int32_t pos = (n->s + tu->off) % tu->bar;
  int32_t v   = 54 + (pos == 0 ? 6 : arr_accent(tu->meter, pos) >= 50 ? 2 : 0);
  int32_t dur = last && hold ? hold - at : n->d * ARR_SIX - 14;
  int32_t t   = at + arr_hum(rng, 48, 6);
  int32_t vel = v - soft + arr_spread(rng, 3);
  arr_note(a, t, dur, P_SAZ, n->p - 12, vel, SW_FLAT, VIB_NONE, 0);
  arr_courses(a, P_SAZ, t, vel, until);
}

//--------------------------------------
// The second clarinet: a held chord tone a bar (counter), or an answer a
// sixth below the lead's long note
//--------------------------------------
static inline int32_t arr_chord_tone(const arr_tune_t *tu, uint8_t h, int32_t lo, int32_t hi,
                                     int32_t prefer) {
  int32_t iv = prefer == 0 ? 0 : prefer == 1 ? H_THIRD(h) : 7;
  return arr_low_pitch((H_ROOT(h) + iv) % 12, tu->final, lo, hi);
}

static int32_t arr_counter_prev;

static inline void arr_counter_bar(arr_t *a, int32_t k, int32_t b) {
  const arr_tune_t *tu = a->tu;
  uint8_t           h  = tu->harm[b];
  int32_t           p  = arr_chord_tone(tu, h, 62, 74, H_CAD(h) ? 0 : 1);
  if (b > 0 && (p - arr_counter_prev > 7 || arr_counter_prev - p > 7)) {  // stay near the last tone
    p += p > arr_counter_prev ? -12 : 12;
    if (p < 62 || p > 74) {
      p = arr_chord_tone(tu, h, 62, 74, 2);
    }
  }
  arr_counter_prev = p;
  int32_t at       = arr_t0(a, k) + b * a->bt + arr_hum(&a->rng[P_CLAR2], 38, 5);
  arr_note(a, at, a->bt - 24, P_CLAR2, p, 56 + arr_spread(&a->rng[P_CLAR2], 3), SW_COUNTER,
           VIB_NONE, 0);
}

static inline void arr_answer_note(arr_t *a, int32_t k, int32_t i) {
  const arr_tune_t  *tu = a->tu;
  const arr_tnote_t *n  = &tu->n[i];
  int32_t            q  = n->p - 8;
  for (;;) {  // down to a tone of the mode
    int32_t rel = arr_mod(q - tu->final, 12), in = 0;
    for (uint32_t d = 0; d < 7u; d++) {
      in |= rel == tu->scale[d];
    }
    if (in) {
      break;
    }
    q--;
  }
  while (q < 62) {
    q += 12;
  }
  while (q > 74) {
    q -= 12;
  }
  int32_t at = arr_t0(a, k) + (n->s + tu->off + 1) * ARR_SIX + arr_hum(&a->rng[P_CLAR2], 38, 5);
  arr_note(a, at, (n->d - 1) * ARR_SIX - 30, P_CLAR2, q, 62 + arr_spread(&a->rng[P_CLAR2], 3),
           SW_ANSWER, VIB_NONE, 0);
}

//--------------------------------------
// The ud: root and fifth on the beats, a bar of the tune at a time
//--------------------------------------
static inline void arr_bass_bar(arr_t *a, int32_t k, int32_t b) {
  static const uint8_t pos2[4][3] = {{0, 4, 0xff}, {0, 4, 8}, {0, 8, 0xff}, {0, 4, 8}};
  static const uint8_t iv2[4][3]  = {{0, 7, 0}, {0, 7, 7}, {0, 7, 0}, {0, 7, 0}};
  const arr_tune_t    *tu         = a->tu;
  int32_t              root       = arr_low_pitch(H_ROOT(tu->harm[b]), tu->final, 36, 47);
  for (uint32_t h = 0; h < 3u && pos2[tu->meter][h] != 0xff; h++) {
    int32_t pos = pos2[tu->meter][h];
    int32_t iv  = iv2[tu->meter][h];
    int32_t p   = root + iv <= 50 ? root + iv : root + iv - 12;
    int32_t t   = arr_t0(a, k) + b * a->bt + pos * ARR_SIX + arr_hum(&a->rng[P_BASS], 38, 5);
    arr_note(a, t, 3 * ARR_SIX + ARR_SIX / 2, P_BASS, p,
             (pos == 0 ? 72 : 58) + arr_spread(&a->rng[P_BASS], 3), SW_FLAT, VIB_NONE, 0);
  }
}

//--------------------------------------
// The cello drone: root and fifth, bowed again every 2 bars; the chord's
// root at a cadence. harm_all: the intro, each pass, the ending bar
//--------------------------------------
static inline uint32_t arr_drone_root(const arr_t *a, int32_t b) {
  int32_t tb = b - ARR_INTRO;
  if (tb < 0 || tb >= a->nb * a->passes) {
    return 0;
  }
  uint8_t h = a->tu->harm[tb % a->nb];
  return H_CAD(h) ? H_ROOT(h) : 0;
}

static inline void arr_drone_seg(arr_t *a, int32_t b) {
  uint32_t r   = arr_drone_root(a, b);
  int32_t  len = 1;
  while (b + len < a->total && arr_drone_root(a, b + len) == r && len < 2) {
    len++;
  }
  int32_t root = arr_low_pitch((int32_t)r, a->tu->final, 41, 52);
  int32_t vel  = a->version >= 3u ? 46 : 52;
  for (int32_t f = 0; f < 2; f++) {
    int32_t t = b * a->bt + arr_hum(&a->rng[P_DRONE], 38, 5);
    arr_note(a, t, len * a->bt - 30, P_DRONE, root + 7 * f, vel + arr_spread(&a->rng[P_DRONE], 3),
             SW_FLAT, VIB_NONE, 0);
  }
  a->drone_b = b + len;
}

//--------------------------------------
// The def: a beat each bar, a fill before the end, a last stroke
//--------------------------------------
static inline void arr_hit(arr_t *a, uint32_t part, int32_t b0, int32_t pos, int32_t key,
                           int32_t v16) {
  uint32_t *rng = &a->rng[part];
  int32_t   t   = b0 + pos * ARR_SIX + arr_hum(rng, 32, 4);
  arr_note(a, t, ARR_SIX, part, key, (v16 >> 4) + arr_spread(rng, 4), SW_FLAT, VIB_NONE, 0);
}

static inline void arr_dum(arr_t *a, int32_t b0, int32_t pos, int32_t v) {
  arr_hit(a, P_DRUMS, b0, pos, KEY_DUM, 16 * v);
  arr_hit(a, P_DRUMS, b0, pos, KEY_DUM_LOW, 16 * 35 * v / 100);
}

static inline void arr_tek(arr_t *a, int32_t b0, int32_t pos, int32_t v16) {
  arr_hit(a, P_DRUMS, b0, pos, KEY_TEK, v16);
  arr_hit(a, P_DRUMS, b0, pos, KEY_JINGLE, 38 * v16 / 100);
}

static inline void arr_drums_bar(arr_t *a, int32_t b) {
  // the beats: place, dum (1) or tek (0), velocity
  static const uint8_t beat[4][5][3] = {
      {{0, 1, 74}, {4, 0, 56}, {6, 0, 42}, {0xff, 0, 0}, {0xff, 0, 0}},
      {{0, 1, 74}, {4, 0, 54}, {8, 0, 50}, {10, 0, 34}, {0xff, 0, 0}},
      {{0, 1, 74}, {4, 0, 54}, {8, 0, 48}, {12, 0, 54}, {14, 0, 36}},
      {{0, 1, 74}, {4, 0, 54}, {8, 0, 52}, {11, 0, 36}, {0xff, 0, 0}}};
  int32_t b0  = b * a->bt;
  int32_t bar = a->tu->bar;
  if (b == a->total - 1) {  // the end
    arr_dum(a, b0, 0, 80);
    arr_hit(a, P_DRUMS, b0, 0, KEY_JINGLE, 16 * 34);
    return;
  }
  if (b == a->total - 2) {  // the fill
    arr_dum(a, b0, 0, 74);
    int32_t start = bar / 2, span = bar - start - 1 > 1 ? bar - start - 1 : 1;
    for (int32_t k = start; k < bar; k++) {
      arr_tek(a, b0, k, 16 * 40 + 16 * 30 * (k - start) / span);
    }
    return;
  }
  for (uint32_t h = 0; h < 5u && beat[a->tu->meter][h][0] != 0xff; h++) {
    const uint8_t *e = beat[a->tu->meter][h];
    if (e[1]) {
      arr_dum(a, b0, e[0], e[2]);
    }
    else {
      arr_tek(a, b0, e[0], 16 * e[2]);
    }
  }
}

// the second def player: a soft dum, jingles off the beat, a roll into some line ends
static inline void arr_def2_bar(arr_t *a, int32_t b) {
  int32_t b0   = b * a->bt;
  int32_t bar  = a->tu->bar;
  int32_t half = bar / 2, span = half - 1 > 1 ? half - 1 : 1;
  int32_t tb  = b - ARR_INTRO;
  int32_t cad = tb >= 0 && tb < a->nb * a->passes && H_CAD(a->tu->harm[tb % a->nb]);
  arr_hit(a, P_DEF2, b0, 0, KEY_DUM, 16 * 50);
  for (int32_t pos = 2; pos < bar; pos += 4) {
    arr_hit(a, P_DEF2, b0, pos, KEY_JINGLE, 16 * (pos == 2 ? 46 : 40));
  }
  if (cad && b - a->def2_roll >= 4 && b < a->total - 3) {
    a->def2_roll = b;
    for (int32_t k = 0; k < bar - half; k++) {
      arr_hit(a, P_DEF2, b0, half + k, KEY_TEK, 16 * 34 + 16 * 30 * k / span);
      arr_hit(a, P_DEF2, b0, half + k, KEY_JINGLE, 16 * 26 + 16 * 14 * k / span);
    }
  }
}

//--------------------------------------
// The arranger: start, then bar by bar
//--------------------------------------
static inline int32_t arr_passes_of(uint32_t version) {
  return arr_passes[version][1] == 0xff ? 1 : 2;
}

// bars in all, for this tune and version
static inline void arr_start(arr_t *a, const arr_tune_t *tu, uint32_t version, uint32_t seed,
                             uint32_t tempo, arr_emit_t emit) {
  a->tu      = tu;
  a->emit    = emit;
  a->version = version;
  a->tempo   = tempo;
  for (uint32_t p = 0; p < P_COUNT; p++) {
    a->rng[p] = arr_part_seed(seed, version, p);
  }
  a->bt     = tu->bar * ARR_SIX;
  a->nb     = tu->bars;
  a->passes = arr_passes_of(version);
  a->total  = ARR_INTRO + a->nb * a->passes + 1;  // and the held ending bar
  a->end_t  = a->total * a->bt - 30;
  a->lead_k = a->lead_i = 0;
  a->saz_k = a->saz_i = 0;
  a->clar2_k = a->clar2_u = 0;
  a->bass_k = a->bass_b = 0;
  a->drone_b = a->drums_b = 0;
  a->def2_b               = ARR_INTRO;
  a->def2_roll            = -9;
}

// a note's bar, from its place in the tune (sixteenths) in pass k
static inline int32_t arr_bar_of(const arr_t *a, int32_t k, int32_t s) {
  return ARR_INTRO + k * a->nb + (s + a->tu->off) / a->tu->bar;
}

// every note whose unit starts before bar 'upto' (0 to total)
static inline void arr_make(arr_t *a, int32_t upto) {
  const arr_tune_t *tu = a->tu;
  int32_t           n  = (int32_t)tu->count;
  // the lead
  while (a->lead_k < a->passes && arr_bar_of(a, a->lead_k, tu->n[a->lead_i].s) < upto) {
    if (arr_lead_of(a, a->lead_k) == P_SAZLEAD) {
      arr_saz_lead_note(a, a->lead_k, a->lead_i);
    }
    else {
      arr_lead_note(a, a->lead_k, a->lead_i);
    }
    if (++a->lead_i == n) {
      a->lead_i = 0;
      a->lead_k++;
    }
  }
  // the saz under the lead
  while (a->saz_k < a->passes) {
    if (arr_saz_soft(a, a->saz_k) < 0) {
      a->saz_k++;
      continue;
    }
    if (arr_bar_of(a, a->saz_k, tu->n[a->saz_i].s) >= upto) {
      break;
    }
    arr_saz_note(a, a->saz_k, a->saz_i);
    if (++a->saz_i == n) {
      a->saz_i = 0;
      a->saz_k++;
    }
  }
  // the second clarinet: a bar a unit (version 2), or a long note (answers)
  while (a->clar2_k < a->passes) {
    if (a->version == 2u) {
      if (ARR_INTRO + a->clar2_k * a->nb + a->clar2_u >= upto) {
        break;
      }
      arr_counter_bar(a, a->clar2_k, a->clar2_u);
      if (++a->clar2_u == a->nb) {
        a->clar2_u = 0;
        a->clar2_k++;
      }
      continue;
    }
    if (!arr_answers(a, a->clar2_k) || a->clar2_u >= n - 1) {
      a->clar2_u = 0;
      a->clar2_k++;
      continue;
    }
    const arr_tnote_t *t = &tu->n[a->clar2_u];
    if (t->d < 6u) {
      a->clar2_u++;
      continue;
    }
    if (arr_bar_of(a, a->clar2_k, t->s + 1) >= upto) {
      break;
    }
    arr_answer_note(a, a->clar2_k, a->clar2_u++);
  }
  // the ud, from version 3 on: each pass, then the ending bar's root
  while (a->version >= 3u && a->bass_k <= a->passes) {
    int32_t b = ARR_INTRO + a->bass_k * a->nb + a->bass_b;
    if (b >= upto) {
      break;
    }
    if (a->bass_k == a->passes) {
      arr_note(a, (a->total - 1) * a->bt, a->bt - 30, P_BASS, arr_low_pitch(0, tu->final, 36, 47),
               70, SW_FLAT, VIB_NONE, 0);
      a->bass_k++;
      break;
    }
    arr_bass_bar(a, a->bass_k, a->bass_b);
    if (++a->bass_b == a->nb) {
      a->bass_b = 0;
      a->bass_k++;
    }
  }
  while (a->drone_b < a->total && a->drone_b < upto) {
    arr_drone_seg(a, a->drone_b);
  }
  while (a->drums_b < a->total && a->drums_b < upto) {
    arr_drums_bar(a, a->drums_b++);
  }
  while ((a->version == 3u || a->version == 4u) && a->def2_b < a->total - 2 && a->def2_b < upto) {
    arr_def2_bar(a, a->def2_b++);
  }
}

//--------------------------------------
// The player's voice choice (arranger.c), here so the PC checks it too
//--------------------------------------
#define ARR_VOICES 32u
#define ARR_FIFTH  (SW_COURSE + 2)  // the open fifth: the faintest course, 27 dB down

// a voice, as the player keeps it
typedef struct {
  uint32_t on, off, vib_to;  // samples: start, key up, the vibrato's end
  uint16_t step, level;      // as played: the pitch, the loudness before the swell
  uint8_t  key, swell, vib, part;
} arr_voice_t;

// how a note got its voice; from ARR_TAKE_FIFTH on, a sounding note is cut
typedef enum {
  ARR_TAKE_OWN    = 0,  // an open course struck again: its own (a string rings once)
  ARR_TAKE_FREE   = 1,  // a silent voice
  ARR_TAKE_FIFTH  = 2,  // a sounding open fifth: the quietest, then the oldest
  ARR_TAKE_KEY_UP = 3,  // the oldest key up, still ringing
  ARR_TAKE_OLDEST = 4   // the oldest note
} arr_take_t;

// the voice an open course rings on, else ARR_VOICES
static inline uint32_t arr_own_course(const arr_voice_t *vo, const arr_note_t *n) {
  for (uint32_t v = 0; v < ARR_VOICES && n->swell >= SW_COURSE; v++) {
    if (vo[v].part == n->part && vo[v].swell == n->swell) {
      return v;
    }
  }
  return ARR_VOICES;
}

// the open fifth to give up when all voices sound: the quietest, of those
// the oldest; else ARR_VOICES
static inline uint32_t arr_quiet_fifth(const arr_voice_t *vo) {
  uint32_t best = ARR_VOICES;
  for (uint32_t v = 0; v < ARR_VOICES; v++) {
    if (vo[v].swell != ARR_FIFTH) {
      continue;
    }
    if (best == ARR_VOICES || vo[v].level < vo[best].level ||
        (vo[v].level == vo[best].level && vo[v].on < vo[best].on)) {
      best = v;
    }
  }
  return best;
}

// a voice for note n. sounding: a bit a voice still heard (the chip's status)
static inline uint32_t arr_take(const arr_voice_t *vo, uint32_t sounding, const arr_note_t *n,
                                arr_take_t *how) {
  uint32_t v = arr_own_course(vo, n);
  if (v < ARR_VOICES) {
    *how = ARR_TAKE_OWN;
    return v;
  }
  uint32_t oldest = ARR_VOICES, up = ARR_VOICES;
  for (v = 0; v < ARR_VOICES; v++) {
    if (!vo[v].key && !(sounding & (1u << v))) {
      *how = ARR_TAKE_FREE;
      return v;
    }
    if (!vo[v].key && (up == ARR_VOICES || vo[v].off < vo[up].off)) {
      up = v;
    }
    if (oldest == ARR_VOICES || vo[v].on < vo[oldest].on) {
      oldest = v;
    }
  }
  v = arr_quiet_fifth(vo);  // all sound: the fifth goes first
  if (v < ARR_VOICES) {
    *how = ARR_TAKE_FIFTH;
    return v;
  }
  *how = up < ARR_VOICES ? ARR_TAKE_KEY_UP : ARR_TAKE_OLDEST;
  return up < ARR_VOICES ? up : oldest;
}

#endif  // ARRANGE_H

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
