[< Prev: Soundsprites lab 2: fetch ahead](../LAB_2---FetchAhead/README.md) · [Back to **Soundsprites**](../README.md) · [Next: Soundsprites lab 4: effects from memory >](../LAB_4---Effects/README.md)<!-- nav -->

# Soundsprites lab 3: a MOD player

In 1987 the Amiga got a new kind of song file. A MOD holds its own instruments, up to 31 short recordings, and a table that says when to play which one. A few kilobytes of table play minutes of music. This lab plays such files from the microSD card, on eduSOC with this lab's voices.

**The split:** the CPU decides, the hardware plays. The program works once a tick, about 50 times a second. The voices work once a sample, 24 107 times a second, with no help.

<div align="center">
  <img alt="The MOD player. The microSD card holds BANJALUK.MOD, 8 KB. It goes into the SDRAM as it is, then its 8-bit recordings once more in 16 bits. synth_wavetable plays 8 voices from there, of which MOD uses 4, into the i2s_master and the speaker. The CPU, mod_player.c, reads the notes and, each tick, sends orders: play, change, stop. It takes the time from the engine's tick counter. Below, the song as a table: 16 rows of four channels, the tune, the bass, the drum and the echo, each cell a note, a recording and an effect. Beside it, what the voices play over the song's 22.8 seconds: bars at their pitch, the echo right behind the tune, the drum along the bottom" width="100%" src="../0.doc/lab18-mod.png">
</div>

## The file

| Part | Bytes | What it holds |
|---|---|---|
| title | 20 | the song's name |
| 31 recordings | 30 each | name, length, loop, loudness, fine tuning |
| the order | 130 | which pattern comes when, up to 128 |
| `M.K.` | 4 | the mark: four channels |
| patterns | 1024 each | 64 rows × 4 channels × 4 bytes |
| the recordings | the rest | 8 bits a sample |

**A row** lasts 6 ticks as a rule, a tick 2.5 / BPM seconds: 20 ms at 125 BPM. On its first tick the notes start. On the others the effects work: a slide moves the pitch a little further, a vibrato swings it.

**A pitch is a period**, a count of the Amiga's sound clock, 3 546 895 Hz (PAL): a recording plays at 3 546 895 / period samples a second. C-2 is 428: 8287 a second. For our voices that is a step:

step = 3 546 895 × 1024 / (period × 24 107)

The step has 10 bits of fraction. At the lowest note it is 176, so it can be 0.3 % off: 5 cents, a twentieth of a semitone.

## The orders

The lab adds one page of registers at `0x5000_0000`, from [`wave.rdl`](../../../2.rtl/1.lib/audio/wave.rdl). The program fills in the note, then writes the order:

| Order | What the voice does |
|---|---|
| play | starts a recording: its place in the SDRAM, its loop, the step, the level |
| change | a new step and level; it plays on from where it is |
| stop | the key is up: it fades out |

`change` is what the effects need. Without it, each step of a slide would start the note anew. The driver is [`wave.h`](../../../4.sw/drivers/wave.h).

**On time:** the program counts in samples, with the engine's `ticks` register. At 125 BPM a tick is 482.14 samples. It keeps the remainder, so the song does not drift.

## The effects

| Effect | Does |
|---|---|
| 0, 1, 2, 3, 4 | arpeggio, slide up, slide down, slide to a note, vibrato |
| 5, 6, A | a volume slide: with 3, with 4, alone |
| 9, C | start inside the recording; set the loudness |
| B, D, F | jump, next pattern, speed and tempo |
| E1, E2, EA, EB, EC | one small slide of pitch or loudness; cut the note |

Others are ignored. There is one speaker, so all four channels are mixed. A song that jumps back ends there, and the next file plays.

## Songs to play

MOD files on the net are often someone's work: check the licence. [`make_tune.py`](make_tune.py) makes our own, from any one-voice `.mid`:

```sh
python3 make_tune.py ../../../4.sw/music/banjaluka.mid   # -> BANJALUK.MOD
```

It takes the tune, step 1's string and drum, and adds a bass and an echo. Copy the file to a FAT32 card. Any MOD player on a PC plays it too.

## The bench

The program and the bench's reference are two separate players of the same format: [`mod_player.c`](../../../4.sw/examples/mod_player.c) and [`mod_ref.py`](2.sim/mod_ref.py). The song, [`make_mod.py`](2.sim/make_mod.py), is 0.56 s that uses every effect above. [`tb_lab_18_3`](2.sim/tb_lab_18_3.sv) runs the whole chip with it and checks:

- **every order**, against `mod_ref.py`'s list: what, which voice, step, level, recording, and the sample it is due
- **every sample**, against [`wavetable_model`](../2.sim/wavetable_model.sv), fed with the same orders and with the recordings from the file
- **the pins**: the amplifier must get the same samples

<img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> caught: a known bug (planted) made the check fail.

<table>
<tr><th><sub>Bug</sub></th><th><sub>Result</sub></th></tr>
<tr><td><sub><code>change</code> starts the note anew: <code>synth_wavetable.sv</code></sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> sample 1214 differs</sub></td></tr>
<tr><td><sub>an order does not wait for the voices: <code>wave_synth.sv</code></sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> sample 13 989 differs</sub></td></tr>
<tr><td><sub>a loop one sample too long: <code>wave_synth.sv</code></sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> order 0: the recording</sub></td></tr>
<tr><td><sub>a slide passes its note, up or down: <code>mod_player.c</code></sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> orders 12 and 17: the step</sub></td></tr>
<tr><td><sub>the tick's remainder is dropped</sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> order 43 is 2 samples early</sub></td></tr>
<tr><td><sub>the recording's own loudness is ignored</sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> order 0: level 64, not 48</sub></td></tr>
<tr><td><sub>effect 9 starts at the wrong place</sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> order 7: the recording</sub></td></tr>
</table>

## Results

<table>
<tr><th><sub>Check</sub></th><th><sub>Verilator 5.055</sub></th><th><sub>JanusHDL 0.41.0</sub></th></tr>
<tr><td><sub><code>tb_lab_18_3</code>: the chip and its program</sub></td><td><sub>✅ 59 orders, each on its sample; 14 388 samples as the model's</sub></td><td><sub>✅ the first 15 ms: 4 orders, 850 samples</sub></td></tr>
<tr><td><sub>our tunes against <a href="https://lib.openmpt.org/libopenmpt/">libopenmpt</a>, a player of others</sub></td><td colspan="2"><sub>✅ same notes, same times</sub></td></tr>
<tr><td><sub>a sample ready, at most, of 4480 clocks</sub></td><td colspan="2"><sub>41 clocks; the FIFOs never ran short</sub></td></tr>
<tr><td><sub>lint; Gowin: timing at 108 MHz</sub></td><td colspan="2"><sub>✅ 0 findings; ✅ met, 114.5 MHz</sub></td></tr>
<tr><td><sub>Gowin: size</sub></td><td colspan="2"><sub>8662 logic (42 %), 3910 registers, 30 block RAMs, 3 DSP blocks; the program 6.8 KB of 32</sub></td></tr>
</table>

**Status:** simulated and built; board test pending.

## Build and run

```sh
bash 2.sim/run-sim.sh                                # Verilator, about 3 minutes; 2.sim/output/lab18_3.wav to hear
SIMS=janushdl bash 2.sim/run-sim.sh                  # the first 15 ms of the song

bash 1.gowin/run-gowin.sh prep                       # WSL: the program, the constraints
cd 1.gowin && gw_sh run-gowin.tcl                    # Windows: -> build/lab_18_3/impl/pnr/lab_18_3.fs
openFPGALoader -b tangnano20k build/lab_18_3/impl/pnr/lab_18_3.fs
```

Put a card with `.MOD` files in, then load. The console (115 200 baud) names each song.

## Try it yourself

1. Change the echo in `make_tune.py`: 6 rows late, or louder. When does it stop sounding like an echo?
2. MOD uses 4 of the 8 voices. Give the drum a second voice, so a new hit does not cut the last one off.
3. Add effect E9: start the note again every x ticks. Both players need it, and a row in `make_mod.py`.

## Go further

- [MOD (file format)](https://en.wikipedia.org/wiki/MOD_(file_format)) and [music trackers](https://en.wikipedia.org/wiki/Music_tracker).
- [OpenMPT](https://openmpt.org): a tracker of today, to write your own songs.

[Next: Soundsprites lab 4: effects from memory >](../LAB_4---Effects/README.md)<!-- nav -->

-----------
#### End-of-Document
