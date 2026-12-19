// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Example: lab 19, part 8, the Sound Blaster Pro 2 in eduSOC. A DOS
// game's sound code, on our card: the OPL3, the DSP, the mixer, the DMA,
// all through the PC's I/O ports (page 5: port p at 0x5000_0000 + 4 p).
//
//   1. the card: the DSP's reset (aa), its version (3.02), the mixer
//   2. from the microSD card: the patch bank GENMIDI.OP2 (Freedoom's), the
//      sound effect FX.RAW, every .MID and .VGM file of the root
//   3. FX.RAW through the DMA (auto-init, two blocks, the IRQ after each)
//      while the first song plays
//   4. each .MID: a Standard MIDI File, type 0 or 1, on the OPL3
//   5. each .VGM (bonus): its OPL3 writes, played back, once and its loop
//      once more
//
// The MIDI player, as DOS games' OPL3 drivers did it: 6 four-operator
// voices (the pairs of channels 0-5 and 9-14) and 6 two-operator ones
// (channels 6-8, 15-17). A patch of the bank with two voices (flag 4)
// plays on a 4-op pair, FM-AM (its two FM voices added; their second
// voice's detune is lost), the others on a 2-op channel. The first free
// voice of its kind, else the oldest note's. Programs, note on and off,
// volume (7), pan (10), all notes off (123), tempo; no pitch bend.
//
// The OPL3's F-numbers come from its real sample rate, csr.i2s.rate: one
// OPL3 sample an I2S frame in this build (49632 Hz, not the YMF262's
// 49716). The marks for the bench go to port 80, the POST code.
//
// The bench's twin: 1.labs/19.soundblaster/LAB_8---eduSOC/2.sim/
// sb_player_ref.py makes the same OPL3 writes from a .MID or .VGM file.
// make load APP=sb_player (in 6.build), with lab 19 part 8's bitstream.
//==========================================================================

#include "audio.h"
#include "edusoc.h"
#include "fat.h"
#include "sd.h"

//--------------------------------------------------------
// The PC's I/O ports, the card at 220
//--------------------------------------------------------
#define IO(p) (*(volatile uint32_t *)(uintptr_t)(0x50000000u + ((uint32_t)(p) << 2)))
#define SB    0x220u

static inline void outb(uint32_t p, uint32_t v) {
  IO(p) = v & 0xffu;
}

static inline uint32_t inb(uint32_t p) {
  return IO(p) & 0xffu;
}

// the marks for the bench
enum {
  POST_CARD = 0x01,
  POST_MIDI = 0x10,
  POST_MIDI_END = 0x11,
  POST_VGM = 0x20,
  POST_VGM_END = 0x21,
  POST_FX = 0x30,
  POST_FX_END = 0x31,
  POST_DONE = 0xff,
  POST_ERROR = 0xe0
};

// where the files go in the SDRAM: each in a 64 KB page of the DMA, or more
#define BANK_AT 0x100000u  // GENMIDI.OP2
#define FX_AT   0x200000u  // FX.RAW: at most 64 KB, the DMA's page
#define FILE_AT 0x300000u  // the song
#define FILE_MAX 0x100000u

//--------------------------------------------------------
// Time: microseconds from the cycle counter, without its wrap
//--------------------------------------------------------
static uint32_t t_last, t_rem, t_us;

static uint32_t now_us(void) {
  uint32_t c = cycles();
  t_rem += c - t_last;
  t_last = c;
  t_us += t_rem / CLK_MHZ;
  t_rem %= CLK_MHZ;
  return t_us;
}

//--------------------------------------------------------
// The card: OPL3, mixer, DSP, DMA
//--------------------------------------------------------
// an OPL3 register: 0x000-0x0ff bank 0, 0x100-0x1ff bank 1. The card holds
// the CPU until the chip has it: no delay loops
static void opl(uint32_t reg, uint32_t v) {
  uint32_t p = SB + ((reg & 0x100u) ? 2u : 0u);
  outb(p, reg);
  outb(p + 1u, v);
}

static void mix_w(uint32_t i, uint32_t v) {
  outb(SB + 4u, i);
  outb(SB + 5u, v);
}

static uint32_t mix_r(uint32_t i) {
  outb(SB + 4u, i);
  return inb(SB + 5u);
}

static void dsp_w(uint32_t v) {
  while (inb(SB + 0xcu) & 0x80u) {
  }
  outb(SB + 0xcu, v);
}

static uint32_t dsp_r(void) {
  while (!(inb(SB + 0xeu) & 0x80u)) {
  }
  return inb(SB + 0xau);
}

// 1, 3 us, 0, then aa within 100 us
static int dsp_reset(void) {
  outb(SB + 6u, 1);
  delay_us(3);
  outb(SB + 6u, 0);
  for (int i = 0; i < 100; i++) {
    if (inb(SB + 0xeu) & 0x80u) {
      return inb(SB + 0xau) == 0xaau ? 0 : -1;
    }
    delay_us(1);
  }
  return -1;
}

// DMA channel 1: memory to the card, single mode, from addr (24 bits),
// len bytes; auto: auto-init
static void dma1(uint32_t addr, uint32_t len, int autoinit) {
  outb(0x0a, 0x05);                         // mask channel 1
  outb(0x0c, 0x00);                         // the flip-flop: low byte next
  outb(0x0b, 0x49u | (autoinit ? 0x10u : 0u));  // single, read, channel 1
  outb(0x02, addr);
  outb(0x02, addr >> 8);
  outb(0x83, addr >> 16);                   // the page
  outb(0x03, len - 1u);
  outb(0x03, (len - 1u) >> 8);
  outb(0x0a, 0x01);                         // unmask
}

// IRQ 5: the 8259's IRR bit 5 (port 20); answered by a read of 22E
static int sb_irq(void) {
  if (inb(0x20) & 0x20u) {
    (void)inb(SB + 0xeu);
    return 1;
  }
  return 0;
}

//--------------------------------------------------------
// The sound effect: auto-init DMA, two blocks, exit after the first IRQ
//--------------------------------------------------------
static uint32_t fx_len;   // FX.RAW's bytes, 0: none
static int      fx_irqs;  // IRQs still to come; 0: done

static void fx_start(void) {
  if (fx_len < 2) {
    return;
  }
  uint32_t blk = fx_len / 2u;
  outb(0x80, POST_FX);
  dsp_w(0xd1);                      // the speaker on
  dsp_w(0x40);                      // 22050 Hz: 256 - 1e6 / 22050
  dsp_w(256u - 1000000u / 22050u);
  dma1(FX_AT, 2u * blk, 1);         // the 8237 auto-inits over both blocks
  dsp_w(0x48);                      // the DSP's block: half of it
  dsp_w(blk - 1u);
  dsp_w((blk - 1u) >> 8);
  dsp_w(0x1c);                      // 8-bit auto-init
  fx_irqs = 2;
}

static void fx_poll(void) {
  if (fx_irqs && sb_irq()) {
    fx_irqs--;
    if (fx_irqs == 1) {
      dsp_w(0xda);                  // the next block is the last
    }
    else {
      dsp_w(0xd3);                  // the speaker off
      outb(0x0a, 0x05);
      outb(0x80, POST_FX_END);
    }
  }
}

// wait until the song's time t (us from start), the effect served meanwhile
static uint32_t t_start;

static void wait_until(uint32_t t) {
  while (now_us() - t_start < t) {
    fx_poll();
  }
}

//--------------------------------------------------------
// The OPL3's channels and notes
//--------------------------------------------------------
static const uint8_t op_off[9] = {0, 1, 2, 8, 9, 10, 16, 17, 18};

// a channel 0..17: its register offset (bank in bit 8) and its two operators
static uint32_t ch_reg(uint32_t c) {
  return (c >= 9u ? 0x100u : 0u) + c % 9u;
}

static uint32_t op_reg(uint32_t c, int car) {
  return (c >= 9u ? 0x100u : 0u) + op_off[c % 9u] + (car ? 3u : 0u);
}

// the MIDI notes 0..11 (C-1 to B-1) in mHz; each octave up doubles them
static const uint32_t note_mhz[12] = {8176,  8662,  9177,  9723,  10301, 10913,
                                      11562, 12250, 12978, 13750, 14568, 15434};

static uint32_t opl_rate;  // the OPL3's sample rate: csr.i2s.rate

// A0, B0 (without the key) for a note: fnum = f x 2^(20 - block) / rate
static uint32_t note_freq(int n) {
  if (n < 0) {
    n = 0;
  }
  if (n > 127) {
    n = 127;
  }
  uint64_t f = (uint64_t)note_mhz[n % 12] << (n / 12);
  uint32_t b, fnum = 1023;
  for (b = 0; b < 8u; b++) {
    uint64_t x = (f << (20u - b)) / ((uint64_t)opl_rate * 1000u);
    if (x < 1024u) {
      fnum = (uint32_t)x;
      break;
    }
  }
  if (b == 8u) {
    b = 7;
  }
  return (b << 10) | fnum;  // B0's block and fnum's high bits, then A0
}

// the patch bank: GENMIDI.OP2, 175 instruments of 36 bytes after an 8-byte
// header: flags (2), fine tune, fixed note, then two voices of 16 bytes:
// the modulator (20, 60, 80, E0, KSL, level), the feedback (C0), the
// carrier (the same 6), a byte, the note offset (2, signed)
#define INSTR(i) ((uint32_t)BANK_AT + 8u + 36u * (uint32_t)(i))

static uint32_t bank_byte(uint32_t at) {
  return SDRAM8[at];
}

//--------------------------------------------------------
// The voices: 6 four-op pairs, 6 two-op channels
//--------------------------------------------------------
#define VOICES 12

typedef struct {
  uint8_t  busy;
  uint8_t  midi_ch, key;
  uint8_t  chan;  // its OPL3 channel; a pair's first
  uint16_t b0;    // its B0 and A0, key off
  uint32_t age;   // the note-on's number
} voice_t;

static voice_t  voice[VOICES];
static uint32_t notes;  // note-ons so far

// voices 0..5: the 4-op pairs (channels 0-2, 9-11, with 3-5, 12-14);
// 6..11: the 2-op channels 6-8, 15-17
static const uint8_t voice_chan[VOICES] = {0, 1, 2, 9, 10, 11, 6, 7, 8, 15, 16, 17};

typedef struct {
  uint8_t program, volume, pan;
} midi_ch_t;

static midi_ch_t midi[16];

static void voice_off(voice_t *v) {
  opl(0xb0u + ch_reg(v->chan), v->b0 >> 8);
  v->busy = 0;
}

static voice_t *voice_get(int four) {
  int lo = four ? 0 : 6, hi = lo + 6;
  voice_t *old = &voice[lo];
  for (int i = lo; i < hi; i++) {
    if (!voice[i].busy) {
      return &voice[i];
    }
    if (voice[i].age < old->age) {
      old = &voice[i];
    }
  }
  return old;
}

// a level: the patch's, plus the note's loudness (127 - v)^2 / 256
static uint32_t level(uint32_t ksl_tl, uint32_t loud) {
  uint32_t a  = ((127u - loud) * (127u - loud)) >> 8;
  uint32_t tl = (ksl_tl & 0x3fu) + a;
  return (ksl_tl & 0xc0u) | (tl > 63u ? 63u : tl);
}

// an operator from the bank (6 bytes at at); scaled: an output's
static void op_set(uint32_t r, uint32_t at, int scaled, uint32_t loud) {
  opl(0x20u + r, bank_byte(at));
  opl(0x60u + r, bank_byte(at + 1u));
  opl(0x80u + r, bank_byte(at + 2u));
  opl(0xe0u + r, bank_byte(at + 3u));
  uint32_t kl = (bank_byte(at + 4u) & 0xc0u) | (bank_byte(at + 5u) & 0x3fu);
  opl(0x40u + r, scaled ? level(kl, loud) : kl);
}

static void note_on(uint32_t ch, uint32_t key, uint32_t vel) {
  uint32_t ins;
  int      n;
  if (ch == 9u) {  // the drums: instruments 128.., keys 35 to 81
    if (key < 35u || key > 81u) {
      return;
    }
    ins = 128u + key - 35u;
  }
  else {
    ins = midi[ch].program;
  }
  uint32_t at    = INSTR(ins);
  uint32_t flags = bank_byte(at) | (bank_byte(at + 1u) << 8);
  int      four  = (flags & 4u) != 0;
  int16_t  off   = (int16_t)(bank_byte(at + 18u) | (bank_byte(at + 19u) << 8));
  n = (flags & 1u) ? (int)bank_byte(at + 3u) : (int)key;  // a fixed note
  n += off;
  uint32_t loud = vel * midi[ch].volume / 127u;
  uint32_t pan  = midi[ch].pan < 48u ? 0x10u : (midi[ch].pan > 80u ? 0x20u : 0x30u);

  voice_t *v = voice_get(four);
  if (v->busy) {
    voice_off(v);
  }
  uint32_t c  = v->chan;
  uint32_t v1 = at + 4u, v2 = at + 20u;
  uint32_t fb1 = bank_byte(v1 + 6u), fb2 = bank_byte(v2 + 6u);
  if (four) {
    // FM-AM: (op1 -> op2) + (op3 -> op4); both added: AM-AM, op1 + (op2
    // -> op3) + op4
    int am = (fb1 & 1u) && (fb2 & 1u);
    op_set(op_reg(c, 0), v1, am, loud);
    op_set(op_reg(c, 1), v1 + 7u, 1, loud);
    op_set(op_reg(c + 3u, 0), v2, am, loud);
    op_set(op_reg(c + 3u, 1), v2 + 7u, 1, loud);
    opl(0xc0u + ch_reg(c), (fb1 & 0x0eu) | (am ? 1u : 0u) | pan);
    opl(0xc0u + ch_reg(c + 3u), (fb2 & 0x0eu) | 1u | pan);
  }
  else {
    op_set(op_reg(c, 0), v1, (int)(fb1 & 1u), loud);
    op_set(op_reg(c, 1), v1 + 7u, 1, loud);
    opl(0xc0u + ch_reg(c), (fb1 & 0x0fu) | pan);
  }
  uint32_t f = note_freq(n);
  v->b0 = (uint16_t)(((f >> 8) & 0x1fu) << 8 | (f & 0xffu));
  opl(0xa0u + ch_reg(c), f & 0xffu);
  opl(0xb0u + ch_reg(c), 0x20u | ((f >> 8) & 0x1fu));
  v->busy    = 1;
  v->midi_ch = (uint8_t)ch;
  v->key     = (uint8_t)key;
  v->age     = ++notes;
}

static void note_off(uint32_t ch, uint32_t key) {
  for (int i = 0; i < VOICES; i++) {
    if (voice[i].busy && voice[i].midi_ch == ch && voice[i].key == key) {
      voice_off(&voice[i]);
    }
  }
}

static void all_off(uint32_t ch) {
  for (int i = 0; i < VOICES; i++) {
    if (voice[i].busy && voice[i].midi_ch == ch) {
      voice_off(&voice[i]);
    }
  }
}

// the OPL3 for a song: OPL3 mode, the six 4-op pairs, all voices quiet
static void opl_init(void) {
  opl(0x105, 0x01);
  opl(0x104, 0x3f);
  opl(0x001, 0x20);
  opl(0x008, 0x00);
  opl(0x0bd, 0x00);
  for (uint32_t c = 0; c < 18u; c++) {
    opl(0xb0u + ch_reg(c), 0x00);
    opl(0x40u + op_reg(c, 0), 0x3f);
    opl(0x40u + op_reg(c, 1), 0x3f);
  }
  for (int i = 0; i < VOICES; i++) {
    voice[i] = (voice_t){.chan = voice_chan[i]};
  }
  for (int i = 0; i < 16; i++) {
    midi[i] = (midi_ch_t){.program = 0, .volume = 100, .pan = 64};
  }
  notes = 0;
}

//--------------------------------------------------------
// The files: into the SDRAM
//--------------------------------------------------------
static uint32_t load_at, load_n;

static void load_part(const uint8_t *d, uint32_t n) {
  for (uint32_t i = 0; i < n && load_n < FILE_MAX; i++) {
    SDRAM8[load_at + load_n++] = d[i];
  }
}

static int load(const fat_entry_t *e, uint32_t at) {
  load_at = at;
  load_n  = 0;
  return fat_read(e, load_part) == 0 ? (int)load_n : -1;
}

static uint32_t rd8(uint32_t a) {
  return SDRAM8[a];
}

static uint32_t rd_be(uint32_t a, int n) {
  uint32_t v = 0;
  while (n--) {
    v = (v << 8) | rd8(a++);
  }
  return v;
}

static uint32_t rd_le32(uint32_t a) {
  return rd8(a) | rd8(a + 1u) << 8 | rd8(a + 2u) << 16 | rd8(a + 3u) << 24;
}

//--------------------------------------------------------
// The MIDI player: type 0 and 1, the tracks merged by their next event
//--------------------------------------------------------
#define TRACKS 16

typedef struct {
  uint32_t pos, end;  // in the SDRAM
  uint32_t tick;      // the next event's
  uint8_t  status;    // running status
  uint8_t  done;
} track_t;

static track_t trk[TRACKS];

static uint32_t varlen(track_t *t) {
  uint32_t v = 0, b;
  do {
    b = rd8(t->pos++);
    v = (v << 7) | (b & 0x7fu);
  } while ((b & 0x80u) && t->pos < t->end);
  return v;
}

static void next_tick(track_t *t) {
  if (t->pos >= t->end) {
    t->done = 1;
  }
  else {
    t->tick += varlen(t);
  }
}

static int play_midi(uint32_t a, uint32_t size) {
  if (rd_be(a, 4) != 0x4d546864u) {  // "MThd"
    return -1;
  }
  uint32_t hlen = rd_be(a + 4u, 4), ntrk = rd_be(a + 10u, 2), div = rd_be(a + 12u, 2);
  if (rd_be(a + 8u, 2) > 1u || (div & 0x8000u) || div == 0u) {
    return -1;
  }
  uint32_t p = a + 8u + hlen, n = 0;
  while (n < ntrk && n < TRACKS && p + 8u <= a + size) {
    uint32_t len = rd_be(p + 4u, 4);
    if (rd_be(p, 4) == 0x4d54726bu) {  // "MTrk"
      trk[n] = (track_t){.pos = p + 8u, .end = p + 8u + len};
      next_tick(&trk[n]);
      n++;
    }
    p += 8u + len;
  }

  outb(0x80, POST_MIDI);  // the song's writes start here, its init first
  opl_init();
  uint32_t tempo = 500000, base_tick = 0, base_us = 0;
  t_start = now_us();
  fx_start();
  for (;;) {
    track_t *t = 0;
    for (uint32_t i = 0; i < n; i++) {
      if (!trk[i].done && (!t || trk[i].tick < t->tick)) {
        t = &trk[i];
      }
    }
    if (!t) {
      break;
    }
    uint32_t at = base_us + (uint32_t)((uint64_t)(t->tick - base_tick) * tempo / div);
    wait_until(at);
    uint32_t b = rd8(t->pos);
    if (b & 0x80u) {
      t->pos++;
    }
    else {
      b = t->status;  // running status
    }
    if (b == 0xffu) {  // meta
      uint32_t type = rd8(t->pos++), len = varlen(t);
      if (type == 0x51u && len == 3u) {
        base_us   = at;
        base_tick = t->tick;
        tempo     = rd_be(t->pos, 3);
      }
      t->pos += len;
      if (type == 0x2fu) {
        t->done = 1;
        continue;
      }
    }
    else if (b == 0xf0u || b == 0xf7u) {  // sysex
      t->pos += varlen(t);
    }
    else {
      uint32_t ch = b & 0x0fu, hi = b & 0xf0u, d1 = rd8(t->pos++), d2 = 0;
      t->status = (uint8_t)b;
      if (hi != 0xc0u && hi != 0xd0u) {
        d2 = rd8(t->pos++);
      }
      if (hi == 0x90u && d2) {
        note_on(ch, d1, d2);
      }
      else if (hi == 0x80u || hi == 0x90u) {
        note_off(ch, d1);
      }
      else if (hi == 0xc0u) {
        midi[ch].program = (uint8_t)d1;
      }
      else if (hi == 0xb0u) {
        if (d1 == 7u) {
          midi[ch].volume = (uint8_t)d2;
        }
        else if (d1 == 10u) {
          midi[ch].pan = (uint8_t)d2;
        }
        else if (d1 == 121u) {
          midi[ch].volume = 100;
          midi[ch].pan    = 64;
        }
        else if (d1 == 123u) {
          all_off(ch);
        }
      }
    }
    next_tick(t);
  }
  for (int i = 0; i < VOICES; i++) {
    if (voice[i].busy) {
      voice_off(&voice[i]);
    }
  }
  outb(0x80, POST_MIDI_END);
  return 0;
}

//--------------------------------------------------------
// The VGM player (bonus): 5A (YM3812), 5E, 5F (YMF262 ports 0, 1), the
// waits at 44100 Hz, 66 the end; the loop once more. GD3 is not read
//--------------------------------------------------------
static int play_vgm(uint32_t a, uint32_t size) {
  if (rd_le32(a) != 0x206d6756u) {  // "Vgm "
    return -1;
  }
  uint32_t ver = rd_le32(a + 8u), loop = rd_le32(a + 0x1cu), data = 0x40u;
  if (ver >= 0x150u && rd_le32(a + 0x34u)) {
    data = 0x34u + rd_le32(a + 0x34u);
  }
  uint32_t p = a + data, end = a + size, samples = 0;
  int      loops = loop ? 1 : 0;
  t_start = now_us();
  outb(0x80, POST_VGM);
  while (p < end) {
    uint32_t c = rd8(p++);
    if (c == 0x5au || c == 0x5eu || c == 0x5fu) {
      wait_until((uint32_t)((uint64_t)samples * 1000000u / 44100u));
      opl((c == 0x5fu ? 0x100u : 0u) | rd8(p), rd8(p + 1u));
      p += 2u;
    }
    else if (c == 0x61u) {
      samples += rd8(p) | rd8(p + 1u) << 8;
      p += 2u;
    }
    else if (c == 0x62u) {
      samples += 735u;
    }
    else if (c == 0x63u) {
      samples += 882u;
    }
    else if ((c & 0xf0u) == 0x70u) {
      samples += (c & 0x0fu) + 1u;
    }
    else if (c == 0x66u) {
      if (!loops--) {
        break;
      }
      p = a + 0x1cu + loop;
    }
    else if (c == 0x67u) {  // a data block: 67 66 tt, its size (4)
      p += 6u + rd_le32(p + 2u);
    }
    else if (c >= 0x30u && c <= 0x3fu) {  // the other chips: skipped
      p += 1u;
    }
    else if ((c >= 0x40u && c <= 0x5fu) || (c >= 0xa0u && c <= 0xbfu)) {
      p += 2u;
    }
    else if (c >= 0xc0u && c <= 0xdfu) {
      p += 3u;
    }
    else if (c >= 0xe0u) {
      p += 4u;
    }
    else {
      break;  // not in the VGM 1.71 list
    }
  }
  wait_until((uint32_t)((uint64_t)samples * 1000000u / 44100u));
  outb(0x80, POST_VGM_END);
  return 0;
}

//--------------------------------------------------------
// The root's songs
//--------------------------------------------------------
#define SONGS 8

static fat_entry_t songs[SONGS];
static int         n_songs;

static int has_ext(const char *name, const char *ext) {
  const char *d = name;
  while (*d && *d != '.') {
    d++;
  }
  if (*d++ != '.') {
    return 0;
  }
  for (int i = 0; i < 3; i++) {
    if (d[i] != ext[i]) {
      return 0;
    }
  }
  return d[3] == 0;
}

static void add_song(const fat_entry_t *e) {
  if (!(e->attr & 0x10u) && n_songs < SONGS && (has_ext(e->name, "MID") || has_ext(e->name, "VGM"))) {
    songs[n_songs++] = *e;
  }
}

static void fail(const char *what) {
  uart_puts("sb_player: ");
  uart_puts(what);
  uart_puts("\n");
  outb(0x80, POST_ERROR);
  idle_forever();
}

int main(void) {
  fat_entry_t e;

  uart_puts("\nsb_player: Sound Blaster Pro 2 at 220\n");
  t_last = cycles();
  if (dsp_reset()) {
    fail("no DSP at 220");
  }
  dsp_w(0xe1);
  uint32_t major = dsp_r(), minor = dsp_r();
  uart_puts("DSP ");
  uart_putdec(major);
  uart_puts(".");
  uart_putdec(minor);
  mix_w(0x00, 0x00);  // the mixer's reset
  uart_puts(", mixer master ");
  uart_puthex8(mix_r(0x22));
  mix_w(0x22, 0xff);  // master, FM: 0 dB; voice -4 dB
  mix_w(0x26, 0xff);
  mix_w(0x04, 0xdd);
  opl_rate = audio_rate();
  uart_puts(", OPL3 ");
  uart_putdec(opl_rate);
  uart_puts(" Hz\n");
  audio_enable(1);
  outb(0x80, POST_CARD);

  if (sd_init() || fat_mount() < 0) {
    fail("no card or no FAT volume");
  }
  if (fat_find("GENMIDI.OP2", &e) || load(&e, BANK_AT) != 11908) {
    fail("no GENMIDI.OP2");
  }
  if (fat_find("FX.RAW", &e) == 0 && e.size <= 65536u) {
    fx_len = (uint32_t)load(&e, FX_AT);
  }
  fat_list(add_song);

  for (int i = 0; i < n_songs; i++) {
    uart_puts(songs[i].name);
    int n = load(&songs[i], FILE_AT);
    int rc = n < 0 ? -1
             : has_ext(songs[i].name, "MID") ? play_midi(FILE_AT, (uint32_t)n)
                                              : play_vgm(FILE_AT, (uint32_t)n);
    uart_puts(rc ? ": not played\n" : ": played\n");
    while (fx_irqs) {  // the effect to its end
      fx_poll();
    }
    fx_len = 0;  // once, with the first song
  }
  outb(0x80, POST_DONE);
  uart_puts("sb_player: done\n");
  idle_forever();
}
