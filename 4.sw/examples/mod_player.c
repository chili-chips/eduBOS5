// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Example: lab 18, part 3, a MOD player. MOD is the Amiga's song format:
// up to 31 short recordings, and a table that says when each of four
// channels plays which one, how high and how loud.
//
//   1. each .MOD file of the microSD card, whole, into the SDRAM
//   2. its recordings, 8 bits, once more as 16 bits, for the wave table
//   3. the song: a row every few ticks, 50 ticks a second as a rule. On
//      each tick every channel may slide, tremble or fade
//
// The hardware makes the sound (wave.h). The CPU works once a tick, not
// once a sample.
//
// Effects: 0 arpeggio, 1 2 slides, 3 slide to a note, 4 vibrato, 5 6 both
// with a volume slide, 9 offset, A volume slide, B jump, C volume, D next
// pattern, F speed and tempo; E1 E2 EA EB fine slides, EC cut. Others are
// ignored. One loudspeaker: no left and right.
//
// The bench's twin: 1.labs/18.soundsprites/LAB_3---ModPlayer/2.sim/
// mod_ref.py lists the same orders from the same file.
// make load APP=mod_player (in 6.build), with lab 18 part 3's bitstream.
//==========================================================================

#include "audio.h"
#include "edusoc.h"
#include "fat.h"
#include "sd.h"
#include "wave.h"

#define FILE_AT  0x100000u  // the file, as it is
#define FILE_MAX 0x200000u
#define PCM_AT   0x400000u  // its recordings in 16 bits: 4 MB

#define PAULA      3546895u  // the Amiga's sound clock, Hz (PAL): rate = PAULA / period
#define PERIOD_MIN 113
#define PERIOD_MAX 856
#define CHANNELS   4

// 65536 x 2^(-n/12): n semitones up is a shorter period
static const uint16_t SEMI[16] = {65535, 61858, 58386, 55109, 52016, 49097, 46341, 43740,
                                  41285, 38968, 36781, 34716, 32768, 30929, 29193, 27554};
// 65536 x 2^(-t/96) for finetune t = 0..7, -8..-1; the last eight halved
static const uint16_t FINE[16] = {65535, 65065, 64596, 64132, 63670, 63212, 62757, 62306,
                                  34716, 34467, 34219, 33973, 33728, 33486, 33245, 33005};
// a quarter of the Amiga's vibrato sine, and back
static const uint8_t SINE[32] = {0,   24,  49,  74,  97,  120, 141, 161, 180, 197, 212,
                                 224, 235, 244, 250, 253, 255, 253, 250, 244, 235, 224,
                                 212, 197, 180, 161, 141, 120, 97,  74,  49,  24};

typedef struct {
  wave_sound_t sound;
  uint8_t      volume, fine;
} sample_t;

typedef struct {
  uint8_t  sample, volume;
  uint8_t  fx, arg;         // this row's effect
  uint8_t  porta;           // effect 3's speed
  uint8_t  vib, vib_pos;    // effect 4's speed and depth, its place
  uint8_t  trig;            // play the recording anew
  uint16_t period, target;  // the pitch; effect 3's goal
  uint16_t offset;          // effect 9
  uint16_t step, level;     // as last sent to the hardware
} channel_t;

static sample_t  samples[32];
static channel_t ch[CHANNELS];
static uint32_t  step_k;  // step = step_k / period

static uint32_t rd8(uint32_t a) {
  return SDRAM8[a];
}

static uint32_t rd16(uint32_t a) {  // big-endian, as the Amiga
  return (rd8(a) << 8) | rd8(a + 1);
}

//--------------------------------------------------------
// The file
//--------------------------------------------------------
static uint32_t load_n;

static void load_part(const uint8_t *data, uint32_t n) {
  for (uint32_t i = 0; i < n && load_n < FILE_MAX; i++) {
    SDRAM8[FILE_AT + load_n++] = data[i];
  }
}

// the recordings: 8 bits to 16. Returns 0, or -1: not a MOD file
static int unpack(uint32_t size) {
  uint32_t tag = (rd16(FILE_AT + 1080) << 16) | rd16(FILE_AT + 1082);
  // M.K., M!K!, FLT4, 4CHN: four channels
  if (size < 1084 || (tag != 0x4d2e4b2e && tag != 0x4d214b21 && tag != 0x464c5434 && tag != 0x3443484e)) {
    return -1;
  }
  uint32_t patterns = 0;
  for (uint32_t i = 0; i < 128; i++) {
    uint32_t p = rd8(FILE_AT + 952 + i);
    if (p >= patterns) {
      patterns = p + 1;
    }
  }
  uint32_t from = FILE_AT + 1084 + 1024 * patterns;
  uint32_t to   = PCM_AT / 2;  // in samples
  for (uint32_t i = 1; i < 32; i++) {
    uint32_t  h    = FILE_AT + 20 + 30 * (i - 1);
    uint32_t  len  = 2 * rd16(h + 22);
    uint32_t  loop = 2 * rd16(h + 26), loop_len = 2 * rd16(h + 28);
    sample_t *s = &samples[i];
    s->fine     = rd8(h + 24) & 15;
    s->volume   = rd8(h + 25) > 64 ? 64 : rd8(h + 25);
    if (from + len > FILE_AT + size) {  // a file cut short
      len = from < FILE_AT + size ? FILE_AT + size - from : 0;
    }
    s->sound.first = to;
    s->sound.last  = to + len;
    if (loop_len > 2 && loop + 2 <= len) {
      if (loop + loop_len > len) {
        loop_len = len - loop;
      }
      s->sound.loop_start = to + loop;
      s->sound.loop_end   = to + loop + loop_len;
    } else {
      s->sound.loop_start = 0;
      s->sound.loop_end   = 0;
    }
    for (uint32_t k = 0; k < len; k += 2) {  // two samples a word, the first low
      SDRAM[(to + k) / 2] = (rd8(from + k) << 8) | (rd8(from + k + 1) << 24);
    }
    from += len;
    to += len;
  }
  return 0;
}

//--------------------------------------------------------
// The song, a tick at a time
//--------------------------------------------------------
static uint32_t pos, row, speed, bpm;
static int      next_pos, next_row;  // a jump at the row's end, or -1

static uint16_t clamp_period(int p) {
  return p < PERIOD_MIN ? PERIOD_MIN : p > PERIOD_MAX ? PERIOD_MAX : p;
}

static void volume_by(channel_t *c, int d) {
  int v     = c->volume + d;
  c->volume = v < 0 ? 0 : v > 64 ? 64 : v;
}

static void volume_slide(channel_t *c) {
  volume_by(c, (c->arg >> 4) ? (c->arg >> 4) : -(c->arg & 15));
}

// a channel's new row: a note, an effect
static void channel_row(channel_t *c, uint32_t a) {
  uint32_t b0 = rd8(a), b1 = rd8(a + 1), b2 = rd8(a + 2), arg = rd8(a + 3);
  uint32_t period = ((b0 & 15) << 8) | b1;
  uint32_t sample = (b0 & 0x10) | (b2 >> 4);
  c->fx  = b2 & 15;
  c->arg = arg;
  if (sample) {
    c->sample = sample;
    c->volume = samples[sample].volume;
  }
  if (c->fx == 9 && arg) {  // 0: the last offset again
    c->offset = arg << 8;
  }
  if (period) {
    uint32_t t = samples[c->sample].fine;
    if (t) {
      period = t < 8 ? (period * FINE[t] + 0x8000) >> 16 : (period * FINE[t] + 0x4000) >> 15;
    }
    if (c->fx == 3 || c->fx == 5) {
      c->target = clamp_period(period);
    } else {
      c->period  = clamp_period(period);
      c->vib_pos = 0;
      c->trig    = 1;
    }
  }
  switch (c->fx) {
    case 3:
      if (arg) {
        c->porta = arg;
      }
      break;
    case 4:
      if (arg >> 4) {
        c->vib = (c->vib & 15) | (arg & 0xf0);
      }
      if (arg & 15) {
        c->vib = (c->vib & 0xf0) | (arg & 15);
      }
      break;
    case 0xb:
      next_pos = arg;
      next_row = 0;
      break;
    case 0xc:
      c->volume = arg > 64 ? 64 : arg;
      break;
    case 0xd:
      if (next_pos < 0) {
        next_pos = pos + 1;
      }
      next_row = (arg >> 4) * 10 + (arg & 15);
      break;
    case 0xe:
      switch (arg >> 4) {
        case 0x1:
          c->period = clamp_period(c->period - (arg & 15));
          break;
        case 0x2:
          c->period = clamp_period(c->period + (arg & 15));
          break;
        case 0xa:
          volume_by(c, arg & 15);
          break;
        case 0xb:
          volume_by(c, -(int)(arg & 15));
          break;
      }
      break;
    case 0xf:
      if (arg >= 32) {
        bpm = arg;
      } else if (arg) {
        speed = arg;
      }
      break;
  }
}

// the ticks between two rows
static void channel_tick(channel_t *c, uint32_t tick) {
  switch (c->fx) {
    case 1:
      c->period = clamp_period(c->period - c->arg);
      break;
    case 2:
      c->period = clamp_period(c->period + c->arg);
      break;
    case 3:
    case 5:
      if (c->target > c->period) {
        c->period = c->target - c->period > c->porta ? c->period + c->porta : c->target;
      } else if (c->target) {
        c->period = c->period - c->target > c->porta ? c->period - c->porta : c->target;
      }
      break;
    case 4:
    case 6:
      c->vib_pos += c->vib >> 4;
      break;
    case 0xe:
      if ((c->arg >> 4) == 0xc && tick == (uint32_t)(c->arg & 15)) {
        c->volume = 0;
      }
      break;
  }
  if (c->fx == 5 || c->fx == 6 || c->fx == 0xa) {
    volume_slide(c);
  }
}

// a channel to the hardware: only what changed
static void channel_send(uint32_t v, uint32_t tick) {
  channel_t *c = &ch[v];
  int        p = c->period;
  if (p == 0) {
    return;  // no note yet
  }
  if (c->fx == 0 && c->arg) {
    uint32_t t = tick % 3;
    uint32_t n = t == 0 ? 0u : t == 1 ? (uint32_t)(c->arg >> 4) : (uint32_t)(c->arg & 15);
    if (n) {
      p = (p * SEMI[n] + 0x8000) >> 16;
    }
  }
  if (c->fx == 4 || c->fx == 6) {
    int d = (SINE[c->vib_pos & 31] * (c->vib & 15)) >> 7;
    p += (c->vib_pos & 32) ? -d : d;
  }
  uint32_t step = (step_k + p / 2) / p;
  uint32_t level = c->volume;  // four channels at 64 are full scale
  if (c->trig) {
    wave_sound_t s = samples[c->sample].sound;
    c->trig        = 0;
    if (c->fx == 9) {
      s.first += c->offset;
    }
    if (s.first + 2 > s.last) {
      s = samples[0].sound;  // nothing to play: silence
    }
    wave_play(v, &s, step, level);
  } else if (step != c->step || level != c->level) {
    wave_change(v, step, level);
  }
  c->step  = step;
  c->level = level;
}

static void play_song(void) {
  uint32_t length = rd8(FILE_AT + 950);
  uint32_t at = wave_ticks(), part = 0;  // the next tick: samples, 1 / (2 bpm) of one
  uint32_t rate = audio_rate();

  for (uint32_t v = 0; v < CHANNELS; v++) {
    ch[v] = (channel_t){0};
  }
  pos = row = 0;
  speed     = 6;
  bpm       = 125;
  at += 64;
  while (pos < length) {
    uint32_t a = FILE_AT + 1084 + 1024 * rd8(FILE_AT + 952 + pos) + 16 * row;
    next_pos = next_row = -1;
    for (uint32_t tick = 0; tick < speed; tick++) {
      for (uint32_t v = 0; v < CHANNELS; v++) {
        if (tick == 0) {
          channel_row(&ch[v], a + 4 * v);
        } else {
          channel_tick(&ch[v], tick);
        }
      }
      while ((int32_t)(wave_ticks() - at) < 0) {
      }
      for (uint32_t v = 0; v < CHANNELS; v++) {
        channel_send(v, tick);
      }
      part += 5 * rate;  // a tick is 2.5 / bpm seconds
      at += part / (2 * bpm);
      part %= 2 * bpm;
    }
    if (next_pos >= 0) {
      if ((uint32_t)next_pos <= pos) {
        break;  // back to the start: the song's end, for us
      }
      pos = next_pos;
      row = next_row < 64 ? next_row : 0;
    } else if (++row == 64) {
      row = 0;
      pos++;
    }
  }
  while ((int32_t)(wave_ticks() - at) < 0) {
  }
  for (uint32_t v = 0; v < CHANNELS; v++) {
    wave_stop(v);
  }
}

//--------------------------------------------------------
#define SONGS 12
static fat_entry_t songs[SONGS];
static int         n_songs;

static void add_song(const fat_entry_t *e) {
  const char *n = e->name;
  while (*n && *n != '.') {
    n++;
  }
  if (n[0] == '.' && n[1] == 'M' && n[2] == 'O' && n[3] == 'D' && n_songs < SONGS) {
    songs[n_songs++] = *e;
  }
}

int main(void) {
  uart_puts("\nmod_player: 8 voices from the SDRAM\n");
  step_k = PAULA * 1024u / audio_rate();
  // recording 0: silence
  samples[0].sound = (wave_sound_t){PCM_AT / 2 - 4, PCM_AT / 2, 0, 0};
  SDRAM[PCM_AT / 4 - 2] = 0;
  SDRAM[PCM_AT / 4 - 1] = 0;
  wave_fade(256);  // a song's last notes: 3 ms at a quarter of full scale
  audio_enable(1);
  if (sd_init() || fat_mount() < 0) {
    uart_puts("no card or no FAT volume\n");
    idle_forever();
  }
  fat_list(add_song);
  for (int i = 0; i < n_songs; i++) {
    uart_puts(songs[i].name);
    load_n = 0;
    if (fat_read(&songs[i], load_part) || unpack(load_n)) {
      uart_puts(": not a 4-channel MOD\n");
      continue;
    }
    uart_puts(": plays\n");
    play_song();
  }
  uart_puts("mod_player: done\n");
  idle_forever();
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
