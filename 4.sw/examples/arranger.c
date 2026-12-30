// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 22, step 9: the arranger. Lab 22's step 9 bitstream (lab_22_9: the
// MAC array with the draw, 16 wave-table voices; wave.h, mac_draw.h).
//
//   1. learn: the downbeat model (downbeat.h), a perceptron trained here
//      on the songs of SONGS.BIN
//   2. compose: a tune by step 7's network and the MAC's draw
//   3. arrange: its meter by the model, then the parts by rules
//      (arrange.h), a bar ahead of the music
//   4. play: 16 voices from the samples of BANK.BIN (bank2board.py) in
//      the SDRAM; a voice taken from the oldest note when all sound; an
//      open course struck again on its own voice; swells and vibrato a
//      millisecond at a time
//
// The microSD card: BANK.BIN, SONGS.BIN (downbeat.py data), and
// ARRANGE.TXT if wanted: "songs N", "seed N", "version N", "tempo N"
// (us a quarter), "bars N" (stop there), "tunes N" (then done).
//==========================================================================

#include "audio.h"
#include "composer_table.h"
#include "downbeat.h"
#include "edusoc.h"
#include "fat.h"
#include "mac_draw.h"
#include "sd.h"

#define WAVE_VOICES 16  // step 9's chip: 16 voices (wave.h)
#include "wave.h"

// the SDRAM, in bytes
#define BANK_AT  0x100000u  // the samples: up to 6 MB
#define SONGS_AT 0x700000u  // SONGS.BIN
#define FACTS_AT 0x720000u  // the songs' facts: 720 bytes a song
#define RIGHT_AT 0x760000u  // each song's right guess
#define QUEUE_AT 0x780000u  // the notes still to play
#define QUEUE_N  1024u      // a power of 2

#define VOICES    16u
#define MAX_NOTES 96u
#define NOTE_REST 1u       // a pitch code: a rest
#define MOD_EVERY 24u      // samples between two swell and vibrato steps: 1 ms
#define LEAD      240u     // samples from the first make to the first note
#define RATE_NUM  168750u  // the sample rate: 108 MHz / 4480 = 168750 / 7
#define RATE_DEN  7u

//--------------------------------------
// The card
//--------------------------------------
static uint32_t load_at, load_n, load_max;

static void load_part(const uint8_t *data, uint32_t n) {
  for (uint32_t i = 0; i < n && load_n < load_max; i++) {
    SDRAM8[load_at + load_n++] = data[i];
  }
}

// a file into the SDRAM at 'at'; its length, or 0: none
static uint32_t load(const char *name, uint32_t at, uint32_t max) {
  fat_entry_t e;
  load_at  = at;
  load_n   = 0;
  load_max = max;
  if (fat_find(name, &e) < 0 || fat_read(&e, load_part)) {
    return 0;
  }
  return load_n;
}

static uint32_t rd32(uint32_t a) {  // a byte address, a multiple of 4
  return SDRAM[a / 4u];
}

//--------------------------------------
// The settings: ARRANGE.TXT
//--------------------------------------
static uint32_t n_songs = 0xffffu, seed0 = 1, version0, tempo = 832000, bars_max, tunes;

static void settings(uint32_t at, uint32_t n) {
  char     word[8];
  uint32_t w = 0, v = 0, in_num = 0;
  for (uint32_t i = 0; i <= n; i++) {
    char c = i < n ? (char)SDRAM8[at + i] : '\n';
    if (c >= '0' && c <= '9' && w > 0) {
      v      = v * 10u + (uint32_t)(c - '0');
      in_num = 1;
    }
    else if (c >= 'a' && c <= 'z' && !in_num) {
      word[w < 7u ? w++ : w] = c;
    }
    else if (c == '\n') {
      word[w] = 0;
      if (in_num && word[0] == 's') {
        *(word[1] == 'o' ? &n_songs : &seed0) = v;
      }
      else if (in_num && word[0] == 'v') {
        version0 = v;
      }
      else if (in_num && word[0] == 't') {
        *(word[1] == 'e' ? &tempo : &tunes) = v;
      }
      else if (in_num && word[0] == 'b') {
        bars_max = v;
      }
      w = v = in_num = 0;
    }
  }
}

//--------------------------------------
// 1. The downbeat model, learned from the songs
//--------------------------------------
static int32_t w_db[DB_FACTS];

static void learn(void) {
  uint32_t n = load("SONGS.BIN", SONGS_AT, FACTS_AT - SONGS_AT);
  if (n < 8u || rd32(SONGS_AT) != 0x474e4f53u) {  // "SONG"
    uart_puts("arranger: no SONGS.BIN\n");
    idle_forever();
  }
  uint32_t count = rd32(SONGS_AT + 4u);
  count          = count < n_songs ? count : n_songs;
  uint8_t *facts = (uint8_t *)(uintptr_t)&SDRAM8[FACTS_AT];
  uint8_t *right = (uint8_t *)(uintptr_t)&SDRAM8[RIGHT_AT];
  uint32_t at    = SONGS_AT + 8u;
  uint32_t t0    = cycles();
  for (uint32_t s = 0; s < count; s++) {
    const db_song_t *h = (const db_song_t *)(uintptr_t)&SDRAM8[at];
    right[s]           = (uint8_t)db_guess(h->meter, h->off);
    db_guesses((const arr_tnote_t *)(h + 1), h->count, facts + s * DB_GUESSES * DB_FACTS);
    at += sizeof *h + h->count * sizeof(arr_tnote_t);
  }
  uint32_t t1 = cycles();
  db_train(facts, right, count, w_db);
  uint32_t t2 = cycles();
  uart_puts("arranger: learned from ");
  uart_putdec(count);
  uart_puts(" songs: their facts ");
  uart_putdec(t1 - t0);
  uart_puts(" clocks, the training ");
  uart_putdec(t2 - t1);
  uart_puts(" clocks\narranger: weights");
  for (uint32_t k = 0; k < DB_FACTS; k++) {
    uart_putc(' ');
    if (w_db[k] < 0) {
      uart_putc('-');
    }
    uart_putdec((uint32_t)(w_db[k] < 0 ? -w_db[k] : w_db[k]));
  }
  uart_putc('\n');
}

//--------------------------------------
// 2. The composer: step 7's network, the MAC's draw (composer_gumbel.c)
//--------------------------------------
#define IN_COLS  (WINDOW * CODES)
#define X_HIDDEN 128u

static mac_layer_t hidden, out_p, out_l;
static uint8_t     hot[2u * WINDOW];

static void mac_load(void) {
  int8_t   row[IN_COLS];
  uint32_t c = 0;
  mac_init();
  for (uint32_t i = 0; i < HIDDEN; i++) {
    for (uint32_t j = 0; j < WINDOW; j++) {
      for (uint32_t k = 0; k < CODES; k++) {
        row[j * CODES + k] = first_rows[j][k][i];
      }
    }
    c = mac_load_row(c, row, IN_COLS);
    mac_load_post(i, first_bias[i], 1);
  }
  hidden = mac_layer(0, HIDDEN, IN_COLS, 0, 1, X_HIDDEN, 0, HID_SHIFT, 0, 127);
  out_p  = mac_layer(c, PITCHES, HIDDEN, X_HIDDEN, 0, 0, HIDDEN, OUT_SHIFT, INT32_MIN, INT32_MAX);
  uint32_t c_l = c + (PITCHES + 1u) * mac_chunks(HIDDEN);  // the lengths but the edge
  out_l = mac_layer(c_l, LENGTHS - 1u, HIDDEN, X_HIDDEN, 0, 0, HIDDEN + PITCHES + 1u, OUT_SHIFT,
                    INT32_MIN, INT32_MAX);
  for (uint32_t k = 0; k < CODES; k++) {
    c = mac_load_row(c, out_rows[k], HIDDEN);
    mac_load_post(HIDDEN + k, out_bias[k], OUT_MUL);
  }
  mac_draw_on(1);
}

static uint32_t draw_pitch(const uint8_t *pitch, const uint8_t *length) {
  for (uint32_t j = 0; j < 2u * WINDOW; j++) {  // the last window's 1s out first:
    mac_x(hot[j], 0);                           // a 1 just set may share a place with an old one
  }
  for (uint32_t j = 0; j < WINDOW; j++) {  // the window, as 1s in X
    hot[2u * j]      = (uint8_t)(j * CODES + pitch[j]);
    hot[2u * j + 1u] = (uint8_t)(j * CODES + PITCHES + length[j]);
    mac_x(hot[2u * j], 1);
    mac_x(hot[2u * j + 1u], 1);
  }
  mac_dense(&hidden);
  mac_dense(&out_p);
  return mac_pick();
}

static uint32_t draw_length(void) {
  mac_dense(&out_l);
  return mac_pick() + 1u;  // its rows start after the edge
}

static arr_tune_t tune;

// the tune of a seed, as the arranger takes it: rests leave gaps
static void compose(uint32_t seed) {
  uint8_t  pitch[WINDOW], length[WINDOW];  // the last notes, 0: the latest
  uint32_t s = 0;
  for (uint32_t j = 0; j < WINDOW; j++) {
    pitch[j] = length[j] = 0;
  }
  mac_seed(seed * 0x9E3779B9u);  // small seeds, far apart
  tune.count = 0;
  uart_puts("arranger: tune");
  for (uint32_t n = 0; n < MAX_NOTES; n++) {
    uint32_t p = draw_pitch(pitch, length);
    if (p == 0) {  // the edge: the end
      break;
    }
    uint32_t l = draw_length();
    for (uint32_t j = WINDOW - 1u; j > 0; j--) {
      pitch[j]  = pitch[j - 1u];
      length[j] = length[j - 1u];
    }
    pitch[0]  = (uint8_t)p;
    length[0] = (uint8_t)l;
    uart_putc(' ');
    uart_putdec(p == NOTE_REST ? NOTE_REST : PITCH_0 + p);
    uart_putc('.');
    uart_putdec(lens[l]);
    if (p != NOTE_REST) {
      tune.n[tune.count++] = (arr_tnote_t){(uint16_t)s, lens[l], (uint8_t)(PITCH_0 + p)};
    }
    s += lens[l];
  }
  uart_putc('\n');
}

//--------------------------------------
// The bank: BANK.BIN (bank2board.py)
//--------------------------------------
typedef struct {
  uint8_t inst, level;  // a part's instrument, its level x 1/256
} part_t;

typedef struct {
  uint16_t zone, zones, fall;
} inst_t;

static part_t   parts[P_COUNT];
static inst_t   insts[8];
static uint32_t zones_at, base;  // the zones' table, bytes; the samples' first address

static void bank(void) {
  uint32_t n = load("BANK.BIN", BANK_AT, SONGS_AT - BANK_AT);
  if (n < 20u || rd32(BANK_AT) != 0x4b4e4142u) {  // "BANK"
    uart_puts("arranger: no BANK.BIN\n");
    idle_forever();
  }
  uint32_t ni = rd32(BANK_AT + 4u) & 0xffffu;
  uint32_t np = rd32(BANK_AT + 8u) & 0xffffu;
  uint32_t at = BANK_AT + 20u;
  for (uint32_t p = 0; p < np && p < P_COUNT; p++, at += 4u) {
    uint32_t v = rd32(at);
    parts[p]   = (part_t){(uint8_t)v, (uint8_t)(v >> 8)};
  }
  for (uint32_t i = 0; i < ni && i < 8u; i++, at += 8u) {
    uint32_t a = rd32(at), b = rd32(at + 4u);
    insts[i] = (inst_t){(uint16_t)a, (uint16_t)(a >> 16), (uint16_t)b};
  }
  zones_at = at;
  base     = BANK_AT / 2u;  // the file's offsets are in samples
  uart_puts("arranger: BANK.BIN, ");
  uart_putdec(n);
  uart_puts(" bytes\n");
}

// 65536 x 2^(k/12)
static const uint32_t SEMI[12] = {65536, 69433, 73562,  77936,  82570,  87480,
                                  92682, 98193, 104032, 110218, 116772, 123715};

// a note's recording and its step (x 1024)
static uint32_t sound_of(uint32_t inst, int32_t key, wave_sound_t *s) {
  const inst_t *in = &insts[inst];
  uint32_t      z = in->zone, last = in->zone + in->zones - 1u;
  while (z < last && key > (int32_t)((rd32(zones_at + z * 24u) >> 8) & 0xffu)) {
    z++;  // the first zone up to its highest key
  }
  uint32_t a    = zones_at + z * 24u;
  int32_t  d    = key - (int32_t)((rd32(a) >> 16) & 0xffu);  // from the root
  int32_t  oct  = arr_floordiv(d, 12);
  uint64_t r    = SEMI[d - 12 * oct];
  r             = oct >= 0 ? r << oct : r >> -oct;
  s->first      = base + rd32(a + 8u);
  s->last       = base + rd32(a + 12u);
  s->loop_start = rd32(a + 20u) ? base + rd32(a + 16u) : 0;
  s->loop_end   = rd32(a + 20u) ? base + rd32(a + 20u) : 0;
  uint32_t step = (uint32_t)((rd32(a + 4u) * r + (1ull << 21)) >> 22);  // rounded
  return step < 1u ? 1u : step > 8191u ? 8191u : step;
}

//--------------------------------------
// 3. The arranger's notes, in time order, in the SDRAM
//--------------------------------------
static arr_t    arr;
static uint32_t q_head, q_tail;

static arr_note_t *queue(uint32_t i) {
  return (arr_note_t *)(uintptr_t)&SDRAM8[QUEUE_AT + (i & (QUEUE_N - 1u)) * sizeof(arr_note_t)];
}

static void emit(const arr_note_t *n) {
  uint32_t i = q_tail++;
  while (i != q_head && queue(i - 1u)->t > n->t) {  // the later ones up by one
    *queue(i) = *queue(i - 1u);
    i--;
  }
  *queue(i) = *n;
}

// ticks (480 a quarter) to samples
static uint32_t samples_of(uint32_t t) {
  return (uint32_t)((uint64_t)t * tempo * RATE_NUM / (480ull * 1000000u * RATE_DEN));
}

//--------------------------------------
// 4. The voices
//--------------------------------------
typedef struct {
  uint32_t on, off, vib_to;  // samples: start, key up, the vibrato's end
  uint16_t step, level;      // as played: the pitch, the loudness before the swell
  uint8_t  key, swell, vib, part;
} voice_t;

static voice_t  voice[VOICES];
static uint32_t n_played, n_stolen, late_max;

// a voice for note n: an open course struck again, its own (a string rings
// once); else a silent one, else the oldest key up, else the oldest note
static uint32_t take(const arr_note_t *n) {
  uint32_t sounding = WAVE(status) & WAVE_CSR__STATUS__SOUNDING_bm;
  uint32_t best = VOICES, best_up = VOICES;
  for (uint32_t v = 0; v < VOICES && n->swell >= SW_COURSE; v++) {
    if (voice[v].part == n->part && voice[v].swell == n->swell) {
      return v;
    }
  }
  for (uint32_t v = 0; v < VOICES; v++) {
    if (!voice[v].key && !(sounding & (1u << v))) {
      return v;
    }
    if (!voice[v].key && (best_up == VOICES || voice[v].off < voice[best_up].off)) {
      best_up = v;
    }
    if (best == VOICES || voice[v].on < voice[best].on) {
      best = v;
    }
  }
  n_stolen++;
  return best_up < VOICES ? best_up : best;
}

// an open course: 100 x 10^(dB / 40), 6, 18 and 27 dB under its stroke (100)
static const uint8_t COURSE_SWELL[ARR_COURSES] = {71, 35, 21};

// a swell's value at x (0 to 256 over the note), of 127 (arrange.py's CC11)
static uint32_t swell(uint32_t kind, uint32_t x) {
  uint32_t s;
  if (kind >= SW_COURSE) {
    return COURSE_SWELL[kind - SW_COURSE];
  }
  switch (kind) {
    case SW_STEADY: return 104;
    case SW_LEAD:
      s = x * 256u / 230u;  // up by 0.9 of the note
      return 92u + (20u * (uint32_t)arr_sin[(s > 256u ? 256u : s) / 2u]) / 16384u;
    case SW_FADE:    return 104u - 34u * x / 256u;
    case SW_COUNTER: return 70u + (30u * (uint32_t)arr_sin[x / 2u]) / 16384u;
    case SW_ANSWER:  return 60u + (50u * (uint32_t)arr_sin[x / 2u]) / 16384u;
    default:         return 100;
  }
}

// loudness: the part's level, the velocity and the swell, each squared
static uint32_t loudness(uint32_t level, uint32_t sw) {
  return (level * sw * sw + 8064u) / 16129u;  // 127^2, rounded
}

// vibrato: width in cents, rate in 1/10 Hz, delay in ms (arrange.h's kinds)
static const uint16_t VIB[4][3] = {{0, 0, 0}, {14, 56, 220}, {24, 54, 250}, {10, 50, 350}};

static void start(const arr_note_t *n, uint32_t at, uint32_t now) {
  const part_t *p = &parts[n->part];
  wave_sound_t  s;
  uint32_t      step = sound_of(p->inst, n->pitch, &s);
  uint32_t      v    = take(n);
  voice_t      *vo   = &voice[v];
  vo->part           = n->part;
  vo->on             = at;
  vo->off            = at + samples_of(n->dur);
  vo->vib_to         = at + samples_of(n->vib_stop);
  vo->step           = (uint16_t)step;
  vo->level          = (uint16_t)((p->level * n->vel * n->vel + 8064u) / 16129u);
  vo->key            = 1;
  vo->swell          = n->swell;
  vo->vib            = n->vib;
  wave_fade(insts[p->inst].fall);
  wave_play(v, &s, step, loudness(vo->level, swell(n->swell, 0)));
  n_played++;
  uint32_t late = now - at;
  late_max      = late > late_max ? late : late_max;
}

// a millisecond on: each held note's swell and vibrato
static void modulate(uint32_t now) {
  for (uint32_t v = 0; v < VOICES; v++) {
    voice_t *vo     = &voice[v];
    int32_t  steady = vo->swell <= SW_STEADY || vo->swell >= SW_COURSE;
    if (!vo->key || (steady && vo->vib == VIB_NONE)) {
      continue;
    }
    uint32_t len  = vo->off - vo->on;
    uint32_t x    = len ? (now - vo->on) * 256u / len : 0;
    uint32_t step = vo->step;
    if (vo->vib != VIB_NONE) {
      uint32_t from = vo->on + VIB[vo->vib][2] * RATE_NUM / (1000u * RATE_DEN);
      if (now >= from && now < vo->vib_to) {
        uint32_t ms   = (now - from) * 1000u * RATE_DEN / RATE_NUM;
        int32_t  amp  = (int32_t)(VIB[vo->vib][0] * (ms < 350u ? ms : 350u));  // x 350
        int32_t  sine = arr_sin[(VIB[vo->vib][1] * ms * 256u / 10000u) & 255u];
        int32_t  c16  = amp * sine / (350 * 1024);  // cents x 16
        step          = (uint32_t)((int32_t)step + (int32_t)(((int64_t)step * c16 * 606) >> 24));
      }
    }
    wave_change(v, step, loudness(vo->level, swell(vo->swell, x > 256u ? 256u : x)));
  }
}

static void play(void) {
  uint32_t total = (uint32_t)arr.total;
  uint32_t last  = bars_max && bars_max < total ? bars_max : total;
  uint32_t bar   = samples_of((uint32_t)arr.bt);
  uint32_t made = 0, next_mod = 0;
  q_head = q_tail = 0;
  n_played = n_stolen = late_max = 0;
  arr_make(&arr, (int32_t)++made);
  uint32_t t0 = wave_ticks() + LEAD;
  uart_puts("arranger: starts at sample ");
  uart_putdec(t0);
  uart_putc('\n');
  for (;;) {
    uint32_t now = wave_ticks() - t0;
    if ((int32_t)now < 0) {
      continue;
    }
    while (made < last && made * bar < now + bar) {  // a bar ahead
      arr_make(&arr, (int32_t)++made);
    }
    uint32_t held = 0;
    for (uint32_t v = 0; v < VOICES; v++) {
      if (voice[v].key && (int32_t)(now - voice[v].off) >= 0) {
        voice[v].key = 0;
        wave_stop(v);
      }
      held += voice[v].key;
    }
    while (q_head != q_tail && samples_of(queue(q_head)->t) <= now) {
      arr_note_t n = *queue(q_head++);
      start(&n, samples_of(n.t), now);
    }
    if ((int32_t)(now - next_mod) >= 0) {
      modulate(now);
      next_mod = now + MOD_EVERY;
    }
    if (made == last && q_head == q_tail && held == 0) {
      break;
    }
  }
  while (WAVE(status) & WAVE_CSR__STATUS__SOUNDING_bm) {  // the last notes fade
  }
}

int main(void) {
  uart_puts("\narranger: 16 voices; the downbeat model, the composer, the arranger\n");
  audio_enable(1);
  if (sd_init() || fat_mount() < 0) {
    uart_puts("arranger: no card or no FAT volume\n");
    idle_forever();
  }
  uint32_t n = load("ARRANGE.TXT", QUEUE_AT, 1024u);
  settings(QUEUE_AT, n);
  learn();
  bank();
  mac_load();
  for (uint32_t k = 0; tunes == 0 || k < tunes; k++) {
    uint32_t seed    = seed0 + k;
    uint32_t version = version0 ? version0 : k % 6u + 1u;
    compose(seed);
    db_predict(&tune, w_db);
    arr_analyse(&tune, 0);
    arr_start(&arr, &tune, version, seed, tempo, emit);
    uart_puts("arranger: seed ");
    uart_putdec(seed);
    uart_puts(" version ");
    uart_putdec(version);
    uart_puts(" tempo ");
    uart_putdec(tempo);
    uart_puts(" meter ");
    uart_putdec(tune.meter);
    uart_puts(" off ");
    uart_putdec(tune.off);
    uart_puts(", ");
    uart_putdec((uint32_t)arr.total);
    uart_puts(" bars\n");
    play();
    uart_puts("arranger: played ");
    uart_putdec(n_played);
    uart_puts(" notes, ");
    uart_putdec(n_stolen);
    uart_puts(" voices taken, at most ");
    uart_putdec(late_max);
    uart_puts(" samples late\n");
  }
  uart_puts("arranger: done\n");
  idle_forever();
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
