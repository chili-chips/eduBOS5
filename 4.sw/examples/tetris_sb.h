// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// TetriSaraj's sound on the Sound Blaster Pro 2 of lab 19 (part 8's card,
// drivers/sb.h): tetris_sb.c names it as tetris_game.h's TETRIS_SOUND.
//
//   music    lab 8's song (scores.h, from its .mid file) on the OPL3, a
//            note at a time. Each song has a GENMIDI.OP2 instrument; its
//            one or two voices play on channels 0 and 1
//   effects  8-bit PCM from the microSD card (make_fx.py, 22050 Hz). The
//            DSP plays one by DMA, single-cycle; a new one cuts it short
//   mixer    the CT1345: the music (FM) under the effects (voice). FM goes
//            down while an effect plays, back up at its IRQ
//
// The CPU makes no samples. A note costs a few OPL3 writes, an effect a
// few port writes; each OPL3 write waits up to 7 us for the chip's window.
// sound_feed() in the superloop does both.
//
// The microSD card: GENMIDI.OP2 and the effects, START.RAW, LOCK.RAW,
// LINE.RAW, OVER.RAW, LEVEL.RAW. A file not there: its sound stays silent.
// What the game calls: tetris_sound.h's list.
//==========================================================================

#ifndef TETRIS_SB_H
#define TETRIS_SB_H

#include "fat.h"
#include "sb.h"
#include "sd.h"
#include "synth.h"            // score_t; the note table, top_octave_hz16
#include "../music/scores.h"  // the .mid files of 4.sw/music, as C tables

// the songs, each with its instrument, a General MIDI program of the bank
static const struct {
  const score_t *score;
  uint8_t        program;
} songs[] = {
    {&sto_cu_majko, 21},  // Accordion
    {&banjaluka, 71},     // Clarinet
    {&ja_posetah, 40},    // Violin
};
#define SONGS (sizeof(songs) / sizeof(songs[0]))

// the effects: their files, in this order
enum { FX_START, FX_LOCK, FX_LINE, FX_OVER, FX_LEVEL, FX_N };

static const char *const fx_file[FX_N] = {"START.RAW", "LOCK.RAW", "LINE.RAW", "OVER.RAW",
                                          "LEVEL.RAW"};

// where the files go in the SDRAM: the bank, then an effect a 64 KB DMA page
#define BANK_AT 0x100000u
#define FX_AT   0x200000u

// the CT1345's levels, both sides: master, voice (the effects), FM
#define MIX_MASTER 0xffu  // 0 dB
#define MIX_VOICE  0xffu  // 0 dB
#define MIX_FM     0xddu  // -4 dB
#define MIX_DUCK   0x99u  // -11 dB: FM while an effect plays

// The volume: the CT1345's master, 8 levels of about 4 dB: volume 1 is its
// least (-46 dB, near silence; 0 the same), VOL_MAX 0 dB, the start
#define VOL_START VOL_MAX

#define KEY_GAP_US 5000u  // a note's key off this long before its end

// the POST code (port 80) at each frame's end, for the bench
#define POST_FRAME 0x40u

static int      mus_off;      // the m key: the music muted
static int      bank_ok;      // GENMIDI.OP2 is in the SDRAM
static uint32_t fx_len[FX_N];  // bytes, 0: no file
static int      fx_on;        // an effect plays: FM is down

//--------------------------------------------------------
// time: microseconds from the cycle counter, without its wrap
//--------------------------------------------------------
static uint32_t clk_last, clk_rem, clk_us;

static uint32_t clock_us(void) {
  uint32_t c = cycles();
  clk_rem += c - clk_last;
  clk_last = c;
  clk_us += clk_rem / CLK_MHZ;
  clk_rem %= CLK_MHZ;
  return clk_us;
}

//--------------------------------------------------------
// the files: into the SDRAM
//--------------------------------------------------------
static uint32_t load_at, load_n;

static void load_part(const uint8_t *d, uint32_t n) {
  for (uint32_t i = 0; i < n; i++) {
    SDRAM8[load_at + load_n++] = d[i];
  }
}

// name into the SDRAM at at, at most max bytes; its length, 0: none
static uint32_t load(const char *name, uint32_t at, uint32_t max) {
  fat_entry_t e;
  if (fat_find(name, &e) || e.size > max) {
    return 0;
  }
  load_at = at;
  load_n  = 0;
  return fat_read(&e, load_part) == 0 ? load_n : 0;
}

//--------------------------------------------------------
// the music: a voice of the bank (16 bytes) on a channel 0..8
//--------------------------------------------------------
// a voice: the modulator (20, 60, 80, E0, KSL, level), the feedback and
// connection (C0), the carrier (the same six), a byte, the note offset
#define INSTR(p) (BANK_AT + 8u + 36u * (uint32_t)(p))

static int      voices;     // the song's: 1 or 2 (channels 0, 1)
static int      offset[2];  // each voice's note offset, from the bank
static uint32_t keyed;      // the B0 of the notes keyed on; 0: none

// an operator: 6 bytes of the bank at at, to operator r
static void op_set(uint32_t r, uint32_t at) {
  opl(0x20u + r, SDRAM8[at]);
  opl(0x60u + r, SDRAM8[at + 1u]);
  opl(0x80u + r, SDRAM8[at + 2u]);
  opl(0xe0u + r, SDRAM8[at + 3u]);
  opl(0x40u + r, (SDRAM8[at + 4u] & 0xc0u) | (SDRAM8[at + 5u] & 0x3fu));
}

// the instrument of program p on channels 0 and 1 (operators 0, 3; 1, 4)
static void patch_set(uint32_t p) {
  uint32_t at = INSTR(p);
  voices      = (SDRAM8[at] & 4u) ? 2 : 1;  // flag 4: two voices
  for (int v = 0; v < voices; v++) {
    uint32_t c = (uint32_t)v, vat = at + 4u + 16u * c;
    op_set(c, vat);
    op_set(c + 3u, vat + 7u);
    opl(0xc0u + c, (SDRAM8[vat + 6u] & 0x0fu) | 0x30u);  // both sides
    offset[v] = (int16_t)(SDRAM8[vat + 14u] | (SDRAM8[vat + 15u] << 8));
  }
}

// a note's block and F-number: f = fnum x rate / 2^(20 - block). The note
// table of synth.h gives f x 16 in the top octave, so fnum = that x
// 2^(6 + octave - block) / rate. The block from octave - 2 up, until fnum
// fits its 10 bits
static uint32_t fm_freq(int n) {
  n          = n < 0 ? 0 : (n > 127 ? 127 : n);
  uint32_t o = (uint32_t)n / 12u, b = o > 2u ? o - 2u : 0u, f;
  while ((f = (top_octave_hz16[n % 12] << (6u + o - b)) / synth_rate) > 1023u && b < 7u) {
    b++;
  }
  return b << 10 | (f > 1023u ? 1023u : f);
}

static void keys_off(void) {
  for (uint32_t v = 0; v < 2u; v++) {
    opl(0xb0u + v, (keyed >> (8u * v)) & 0x1fu);
  }
  keyed = 0;
}

// note n on each voice: A0, then B0 with the key
static void keys_on(int n) {
  for (int v = 0; v < voices; v++) {
    uint32_t f = fm_freq(n + offset[v]);
    opl(0xa0u + (uint32_t)v, f & 0xffu);
    opl(0xb0u + (uint32_t)v, 0x20u | (f >> 8));
    keyed |= (0x20u | (f >> 8)) << (8 * v);
  }
}

// the song: its next note, its time, and when the key goes off; in music
// time, which stands still while the game does not play
static const score_t *song;
static uint32_t       mus_i, mus_t, mus_next, mus_off_t, mus_last;

static inline void song_start(uint32_t i) {
  song     = songs[i].score;
  mus_i    = 0;
  mus_t    = 0;
  mus_next = 0;
  if (bank_ok) {
    patch_set(songs[i].program);
  }
}

static inline const char *song_name(void) {
  return song->name;
}

// the notes due by now: a key off before a note's end, the next note on.
// A TIE lengthens the note before it; a REST is a note with no key
static void music_poll(uint32_t now) {
  uint32_t dt = now - mus_last;
  mus_last    = now;
  if (!song || !bank_ok || mus_off || (game.state != S_PLAY && game.state != S_FLASH)) {
    if (keyed) {
      keys_off();
    }
    return;
  }
  mus_t += dt;
  if (keyed && mus_t >= mus_off_t) {
    keys_off();
  }
  if (mus_t < mus_next) {
    return;
  }
  if (mus_i == song->n) {
    mus_i = 0;  // the loop
  }
  const note_t *nt  = &song->notes[mus_i++];
  uint32_t      len = nt->len;
  while (mus_i < song->n && song->notes[mus_i].note == TIE) {
    len += song->notes[mus_i++].len;
  }
  uint32_t us = len * song->unit_us;
  mus_off_t   = mus_next + (us > 2u * KEY_GAP_US ? us - KEY_GAP_US : us / 2u);
  mus_next += us;
  if (keyed) {
    keys_off();
  }
  if (nt->note != REST) {
    keys_on(nt->note);
  }
}

//--------------------------------------------------------
// the effects: single-cycle DMA, an IRQ at the end
//--------------------------------------------------------
static void sound_play(int i) {
  uint32_t n = fx_len[i];
  if (n == 0) {
    return;
  }
  outb(0x0a, 0x05);   // the DMA masked: the effect playing stops
  (void)sb_irq();     // its IRQ, if it has just ended
  dsp_w(0x14);        // a block of n bytes; the DSP waits for the DMA
  dsp_w(n - 1u);
  dsp_w((n - 1u) >> 8);
  dma1(FX_AT + ((uint32_t)i << 16), n, 0);
  mix_w(0x26, MIX_DUCK);
  fx_on = 1;
}

// the effect's end: the music back up
static void fx_poll(void) {
  if (fx_on && sb_irq()) {
    fx_on = 0;
    mix_w(0x26, MIX_FM);
  }
}

static void sound_feed(void) {
  static int vol_set = VOL_START;
  if (volume != vol_set) {
    vol_set      = volume;
    uint32_t lvl = (uint32_t)(volume > 0 ? volume - 1 : 0);  // 0 to 7
    mix_w(0x22, (lvl << 5) | (lvl << 1));
  }
  music_poll(clock_us());
  fx_poll();
}

//--------------------------------------------------------
// the start: the card, its mixer, the files
//--------------------------------------------------------
static void sound_init(void) {
  volume   = VOL_START;
  clk_last = cycles();
  if (dsp_reset()) {
    uart_puts("tetris: no Sound Blaster at 220: no sound\n");
    return;
  }
  mix_w(0x00, 0x00);  // the mixer's reset
  mix_w(0x22, MIX_MASTER);
  mix_w(0x04, MIX_VOICE);
  mix_w(0x26, MIX_FM);
  dsp_w(0xd1);        // the speaker on
  dsp_w(0x40);        // 22050 Hz: 256 - 1e6 / 22050
  dsp_w(256u - 1000000u / 22050u);
  synth_rate = audio_rate();  // the OPL3's rate: one sample an I2S frame
  opl(0x105, 0x01);   // OPL3 mode, no 4-op pairs
  opl(0x104, 0x00);
  opl(0x001, 0x20);   // the waveforms
  audio_enable(1);

  uart_puts("tetris: Sound Blaster at 220, OPL3 ");
  uart_putdec(synth_rate);
  uart_puts(" Hz; microSD:");
  if (sd_init() || fat_mount() < 0) {
    uart_puts(" none\n");
    return;
  }
  bank_ok = load("GENMIDI.OP2", BANK_AT, 11908u) == 11908u;
  uart_puts(bank_ok ? " GENMIDI.OP2" : "");
  for (int i = 0; i < FX_N; i++) {
    fx_len[i] = load(fx_file[i], FX_AT + ((uint32_t)i << 16), 65536u);
    if (fx_len[i]) {
      uart_puts(" ");
      uart_puts(fx_file[i]);
    }
  }
  uart_puts("\n");
}

#endif  // TETRIS_SB_H

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
