[< Prev: 13. Solid storage](../13.solid-storage/README.md) · [Back to **eduBOS5**](../../README.md) · [Next: 15. Soundbeeps: oscillators and a first synth >](../15.soundbeeps/README.md)<!-- nav -->

# I2S master

A video frame late is a stutter you might miss. A sound sample late is a click you hear. Audio is the strictest stream on your board: 48 214 samples a second, each on time.

**What you'll build:** a chip with no CPU that plays a note on the Tang Nano 20K's speaker. A tone source writes samples into a FIFO; an I2S master sends them, bit by bit, to the board's MAX98357A amplifier. S1 steps through a scale, C4 to C5; S2 makes it louder.

```
power-up: C4, loudness 1: 10 half periods of 92 or 93 samples, 261.75 Hz (1.0 cents)
S1 x6: C5, loudness 2: 12 half periods of 46 or 47 samples, 523.12 Hz (-0.6 cents)
```

**Where it lives:** Philips defined I2S (Inter-IC Sound) in 1986, for the chips inside CD players. Today it carries the sound between the chips of every phone, TV, sound bar and car radio, and to the DAC of a Raspberry Pi hat.

<div align="center">
  <img alt="Block diagram of lab_14. The 27 MHz oscillator on pin 4 feeds fpga_pll, 108 MHz. S1 on pin 88 and S2 on pin 87 go through button_press to note (0 C4 to 7 C5) and vol (0 to 3). tone_source makes a square wave in tune (acc += 2f, flip at R) and refills the FIFO at 16, to full. i2s_master holds the FIFO (32 samples, 0.66 ms), the frame (32 bits, MSB first) and the BCLK divider (flip every 35 clocks, slot 0 to 31, LRCK = slot 16 or more); it drives pins 56 BCLK, 55 LRCK, 54 DIN and 51 PA_EN to the MAX98357A, a 3 W class D amplifier, and the speaker. The LEDs on pins 15 to 20 show the note, vol and a click (underrun)" width="100%" src="0.doc/lab14-blocks.png">
</div>

**Final version:** `i2s_master` and its `i2s_pkg` in [`2.rtl/1.lib/audio`](../../2.rtl/1.lib/audio/README.md).

## How it works

### Three wires

The FPGA is the **master**: it drives all three wires. The amplifier only listens.

| Wire | Pin | What it does |
|---|---|---|
| **BCLK**, bit clock | 56 | one bit a period: 1.543 MHz |
| **LRCK**, left/right clock | 55 | low: the left word, high: the right word. One period a sample: 48 214 Hz |
| **DIN**, data | 54 | the samples, 16 bits a word, MSB first, two's complement |
| **PA_EN** | 51 | the amplifier on (its SD_MODE); high plays the left channel |

No master clock (MCLK): the MAX98357A makes its own from BCLK. Many DACs need one, often 256 × the sample rate.

### One frame on the wire

<div align="center">
  <img alt="One frame from the bench: BCLK runs 32 periods at 1.543 MHz, 20.74 µs a frame. LRCK is low for 16 BCLKs, then high for 16. DIN carries R0, the last bit of the previous right word, in the first BCLK after LRCK falls; then L15 to L0, the left word 0800 = +2048, with L0 already after LRCK rises; then R15 to R0, the right word 0800 = +2048. Marker 1: LRCK falls, the MSB comes one BCLK later. Marker 2: LRCK rises, the right word one BCLK later again. The bits change when BCLK falls; the amplifier takes them when it rises" width="100%" src="0.doc/lab14-frame.png">
</div>

A frame is 32 BCLK periods, slots 0 to 31: one sample, left then right. Three rules make it I2S:

- **One BCLK late:** each word starts one BCLK after its LRCK edge. So slot 0 still carries the last bit of the right word before, and the left word's last bit (L0) goes out after LRCK has risen. (Left-justified, a cousin of I2S, has no delay.)
- **MSB first:** the receiver need not know the word length. A 24-bit DAC fed 16 bits pads with zeros; a 16-bit DAC fed 24 drops the rest.
- **Change on the fall, sample on the rise:** DIN and LRCK change when BCLK falls; the amplifier takes them when it rises, half a BCLK (324 ns) later.

[`i2s_master`](../../2.rtl/1.lib/audio/i2s_master.sv) does it with a 32-bit shift register. At slot 1 it loads a sample, `{left, right}`, and sends bit 31; at every other falling edge, the next bit.

### The sample rate from counting

<div align="center">
  <img alt="The sample rate from counting. 108 MHz, divided by 70 (BCLK flips every 35 clocks), gives BCLK at 1.543 MHz; divided by 32 bits a frame, LRCK at 48 214 Hz. sample rate = 108 MHz / (64 x BCLK_HALF); for 48 000 Hz, BCLK_HALF = 35.156: not a whole number. A table: BCLK_HALF 34 gives 49 632.35 Hz, +3.40 %, +57.9 cents, too fast; 35 gives 48 214.29 Hz, +0.45 %, +7.7 cents, lab 14, the nearest; 36 gives 46 875 Hz, -2.34 %, -41.1 cents, too slow; 70 gives 24 107.14 Hz, eduSOC, half the rate. Live with it: a source that knows the true rate is in tune; a sound made for 48 000 Hz plays 0.45 % fast, an hour of music ends 16 s early. Or make it exact: an audio clock of 12.288 MHz, or a divider that counts 35 and 36 in turn" width="100%" src="0.doc/lab14-divider.png">
</div>

BCLK is not a clock of the FPGA. As SCK in [lab 10](../10.SPI_master/README.md#sck-from-counting), it is a pin that a flop drives from a counter: `cnt` counts the 70 clocks of a BCLK period, and BCLK is high for the second 35. One clock, no second clock domain.

108 MHz is not a multiple of 48 kHz: 35.156 clocks would be right, 35 is what a counter can do. The rate comes out 0.45 % high. The lab keeps it, and makes the tone source count with the true rate, so the notes are in tune. A recording made for 48 000 Hz would play 7.7 cents sharp.

> 💡 Audio gear avoids the problem at the source: its clocks are 12.288 MHz (256 × 48 kHz) or 11.2896 MHz (256 × 44.1 kHz), made by a PLL of their own.

### A FIFO and a deadline

<div align="center">
  <img alt="The FIFO level over 2 ms, from the bench: a staircase that falls by one every 20.7 µs, from 32 to 16, then jumps back to 32 at once, six times. Marker 1: at 16 the source writes a sample a clock, 16 samples in 0.15 µs, a burst. The margin: 16 samples, 332 µs before a click. Below 0: empty, a click" width="100%" src="0.doc/lab14-fifo.png">
</div>

The I2S side takes a sample every 20.7 µs, no sooner, no later. The source writes whenever it likes. Between them sits a FIFO of 32 samples: a RAM, a write pointer, a read pointer and a count (`level`).

[`tone_source`](1.gowin/src/tone_source.sv) acts as a CPU would: it waits until the FIFO is down to 16, then fills it in one burst. That leaves it 332 µs to come back. If it is late, the FIFO runs empty: `i2s_master` sends a silent frame, pulses `underrun`, and LED5 lights. On the speaker: a click.

**The first frame waits for the first sample.** After reset, BCLK and LRCK stay low until the FIFO holds a sample; the first frame carries it. The writer sets when the stream starts. From then on the frames run on their own, a sample every 2240 clocks, and only a FIFO that runs empty is an underrun. (Lab 15's serial CORDIC needs this: its first sample takes 1550 clocks.)

| FIFO | Latency | Margin at half full |
|---|---|---|
| 32 samples (lab 14) | 0.66 ms | 332 µs |
| 256 samples (eduSOC) | 10.6 ms at 24 107 Hz | 5.3 ms |

A deeper FIFO gives the writer more slack, and makes every change late by its depth: press S1, and the new note starts 0.66 ms later.

### Our first tunable square-wave generator

<div align="center">
  <img alt="C4, 261.63 Hz, from the bench: a square wave of +2048 and -2048 over 1000 samples, 20.74 ms. Each half period is a run of 92 samples, and every few runs one of 93 (purple). Each sample, acc += 2f (5232, in tenths of a Hz); when acc reaches the rate R (482 143), the wave flips and R comes off acc: the rest stays. On average 92.15: the note is in tune. A plain counter to 92 would play 262.0 Hz, 2.7 cents sharp" width="100%" src="0.doc/lab14-tone.png">
</div>

This is our basic **DDS** (direct digital synthesis): a number that steps along each sample and makes a tone of any pitch. It is here only to give the I2S master something to play; [lab 15](../15.soundbeeps/LAB_1---DDS/README.md) builds the real one, with a phase, many waveforms and sines.

A square wave of f Hz flips every R / 2f samples: for C4, 92.15. A sample is whole, so a half period is 92 or 93. `tone_source` keeps the remainder: each sample adds 2f to `acc`; when `acc` reaches R, the wave flips and R comes off. The 0.15 left over piles up until a run of 93 pays it back. No error accumulates. It is [Bresenham's line algorithm](https://en.wikipedia.org/wiki/Bresenham%27s_line_algorithm), drawn in time instead of pixels.

```systemverilog
assign sum  = {1'b0, acc} + {1'b0, step};        // acc + 2f
assign over = {1'b0, sum} - (ACC_W + 2)'(RATE_DHZ);  // ... - R
...
if (over[ACC_W+1] == 1'b0) begin  // not negative: R reached
  acc  <= ACC_W'(over);           // flip, keep the rest
  high <= ~high;
end
```

f and R are in tenths of a Hz, so 261.6 Hz is a whole number (2616) too. eduSOC's `melody.c` (below) uses a phase accumulator instead, the heart of every synthesizer.

### The chip: lab_14

| Block | Its job |
|---|---|
| [`i2s_master`](../../2.rtl/1.lib/audio/i2s_master.sv) | the FIFO, the BCLK counter, the frame: 32 slots, a shift register, LRCK |
| [`tone_source`](1.gowin/src/tone_source.sv) | the square wave, in tune; fills the FIFO in bursts |
| [`lab_14`](1.gowin/src/lab_14.sv) | the chip: PLL, S1 and S2, the note and the loudness, PA_EN, the LEDs |
| [`lab_14_pkg`](1.gowin/src/lab_14_pkg.sv) | the rate, the note table, the loudness steps |
| [`i2s_pkg`](../../2.rtl/1.lib/audio/i2s_pkg.sv) | `sample_t`: left, right |

One clock runs it all: 108 MHz from [`fpga_pll`](../../2.rtl/1.lib/0.vendor/GOWIN/fpga_pll.sv). The buttons use `button_press` of [GPIO lab 3](../00.GPIO-LED-PushButton/LAB_3---PatternsAndButtons/README.md).

| On the board | What it does |
|---|---|
| power-up | C4, quiet (loudness 1) |
| **S1** | the next note: C4 D4 E4 F4 G4 A4 B4 C5, then C4 again |
| **S2** | 6 dB louder: a swing of ±1024, 2048, 4096, 8192, then the quietest again |
| LED0-LED2 | the note, 0 to 7, a lit LED is a 1 |
| LED3-LED4 | the loudness, 0 to 3 |
| LED5 | the FIFO ran empty once: a click |

Both channels carry the same sample; the amplifier plays the left one.

### Connect it

1. **A speaker** on J4, the two speaker pads P and N ("SPK" on the back): one wire to each, neither to GND. No amplifier to add: the board's MAX98357A is one.
2. **The USB-C cable** for power and to load the bitstream.
3. Load the bitstream (below). A C4 plays at once. Start quiet: S2 doubles the swing at each press.

<div align="center">
  <img alt="A speaker on the Tang Nano 20K: two wires, no amplifier to add. On the board, the GW2AR-18 FPGA drives the MAX98357A (I2S DAC and class D amp; VDD and GAIN_SLOT on 5 V from USB, gain 6 dB) over BCLK pin 56, LRCK pin 55, DIN pin 54 and PA_EN pin 51. The amp drives the pads P and N of J4 (SPK); a red wire from P and a black one from N go to the speaker, 4 to 8 ohm, rated at least the power it gets. A dashed line from a wire to GND is crossed out: neither wire to GND, the amp drives both ends. A table: what the amp gives lab 14's square wave, S2 step 0 (±1024) 1.6 mW into 8 ohm and 3.2 mW into 4 ohm; step 1 (±2048) 6.3 and 13 mW; step 2 (±4096) 25 and 50 mW; step 3 (±8192) 101 and 202 mW; full scale (±32767) 1.6 W and 3.2 W, too much for a 0.5 W speaker. Four rules: 4 to 8 ohm, never below 4; rated power at least what the amp gives at your loudest level; one wire to P, one to N, neither to GND; no headphones on the pads" width="100%" src="0.doc/lab14-speaker.png">
</div>

| The speaker | |
|---|---|
| **Impedance** | 4 to 8 Ω; never below 4 Ω |
| **Power rating** | at least what the amp gives at your loudest level (below) |
| **Connector** | J4: two bare pads, P and N (no connector fitted); solder the wires or a 2-pin header |
| **Not** | a wire to GND; headphones (up to 3.6 V on the pads: far too loud) |

| S2 step | Swing | Into 8 Ω | Into 4 Ω |
|---|---|---|---|
| 0 | ±1024 | 1.6 mW | 3.2 mW |
| 1 (power-up) | ±2048 | 6.3 mW | 13 mW |
| 2 | ±4096 | 25 mW | 50 mW |
| 3 | ±8192 | 0.10 W | 0.20 W |
| full scale | ±32767 | 1.6 W | 3.2 W (the amp's limit) |

💡 **A 0.5 W, 8 Ω speaker is safe at every S2 step: 0.1 W at most.** Your own code: keep a square wave within ±16384, 0.4 W into 8 Ω. Lab 8's game peaks at ±4200 (27 mW) at its start volume, ±12944 at full: 250 mW into 8 Ω, 500 mW into 4 Ω.

How we got the numbers: the board feeds the amp 5 V from USB and ties GAIN_SLOT to 5 V, a gain of 6 dB ([schematic v3923](https://dl.sipeed.com/fileList/TANG/Nano_20K/2_Schematic/v3923/Tang_Nano_20K_3923_Schematics.pdf), AUDIO sheet). The DAC's full scale is 2.1 dBV; with 6 dB, a full-scale sine is 2.54 V rms, 3.6 V peak ([MAX98357A data sheet](https://www.analog.com/media/en/technical-documentation/data-sheets/MAX98357A-MAX98357B.pdf), gain table). A square wave's power is peak² / R. At 5 V the amp gives at most 1.8 W into 8 Ω, 3.2 W into 4 Ω (10 % THD), and it survives a shorted output.

The I2S pins 54 to 56 are also the SSPI pins, which can load the FPGA from a host. `-use_sspi_as_gpio` hands them to `lab_14` after the load.

### The software side

eduSOC has the same I2S side behind registers, [`i2s_audio`](../../2.rtl/1.lib/audio/i2s_audio.sv): a FIFO of 256 samples, `BCLK_HALF` = 70 (24 107 Hz), and `csr.i2s.rate` to tell the program the true rate. The C side is [`audio.h`](../../4.sw/drivers/audio.h): `audio_put(left, right)` waits while the FIFO is full, then writes one sample. [`melody.c`](../../4.sw/examples/melody.c) plays a tune with it, a square wave from a phase accumulator:

```sh
cd 6.build && make load APP=melody   # on the board
cd 5.sim && make soc-sound           # in simulation: soc.wav, its notes checked
```

The CPU has 4480 clocks for each sample at 24 107 Hz. [Lab 8](../08.TetriSaraj-Bare/README.md#the-sound-in-clocks) measures how many of them its music takes.

## The real-life concept

- **A stream with a hard deadline:** audio, video, a motor's PWM: late is wrong, not slow. A FIFO buys the writer time; its depth is the price in latency.
- **Clocks from counting, and their error:** every divider leaves a remainder. Either live with it and tell the software (`csr.i2s.rate`), or carry the remainder (the tone source), or pick a clock that divides evenly (audio PLLs).
- **A serial bus with a frame:** the word clock says where a word starts, the bit clock when a bit is valid. TDM, PCM and S/PDIF are its relatives.
- **One clock and strobes:** BCLK, LRCK and the sample strobe all come from the 108 MHz clock; nothing crosses a clock domain.

## Run it

Simulation (WSL or Linux; [JanusHDL](https://que.no/janushdl/), and [Verilator](https://verilator.org) 5 for the lint and the backup; `g++` for the speaker model's C++ side):

```sh
bash 2.sim/run-sim.sh                 # lint, then the benches; output in 2.sim/output
SIMS=verilator bash 2.sim/run-sim.sh  # the backup: the same in Verilator
WAVES=1 bash 2.sim/run-sim.sh         # also tb_lab_14.fst, for WaveCrux
TRACE=1 bash 2.sim/run-sim.sh         # also the pins, the FIFO level, the samples (*.csv)
python3 0.doc/draw-lab14.py           # the drawings of 0.doc, from the TRACE=1 files
aplay 2.sim/output/lab14.wav          # listen: the five notes the bench played
```

| Bench | What it checks |
|---|---|
| [`tb_i2s_master`](2.sim/tb_i2s_master.sv) | `i2s_master` alone, at `BCLK_HALF` 2, 3 and 35, with random samples (left and right differ). A burst to full and a write to the full FIFO (dropped); a sample now and then; no writes until it runs empty (silent frames, one `underrun` each); bursts again. Every frame against the samples written, in order |
| [`tb_lab_14`](2.sim/tb_lab_14.sv) | the chip, from its pins, 77 ms of it: power-up, S1, S2, S1 six times, both wrapping. In each window every sample is ±A of the loudness; each half period is 92 or 93 samples for C4 (82 or 83 for D4, 46 or 47 for C5); the half periods add up to the note's pitch within one sample; the LEDs; no underrun. The speaker model ([`i2s_wav`](../../5.sim/0.models/i2s_wav.sv)) writes `lab14.wav`; the amplifier model ([`i2s_rx`](../../5.sim/0.models/i2s_rx.sv)) decodes the left samples |

Both benches watch the pins with [`i2s_check`](2.sim/i2s_check.sv), which knows only the I2S rules, counted in clocks: each BCLK half period exactly `BCLK_HALF` clocks; DIN and LRCK change only with a falling BCLK; LRCK 16 BCLKs low, 16 high; a frame exactly 64 × `BCLK_HALF` clocks; 16-bit words, one BCLK after their LRCK edge.

Board (Gowin EDA 1.9.12, on a Windows path), or open tools only (Apicula):

```sh
cd 1.gowin
gw_sh run-gowin.tcl                                 # -> impl/pnr/lab_14.fs; fails if timing is missed
openFPGALoader -b tangnano20k impl/pnr/lab_14.fs    # or the Gowin Programmer

cd ..
bash 3.apicula/run-apicula.sh                       # -> 3.apicula/build/lab_14.fs (Yosys, nextpnr, Apicula)
```

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.42.0, Gowin EDA 1.9.12.04, OSS CAD Suite 2026-12-09:

| Check | Result |
|---|---|
| Verilator lint of the chip | clean |
| `tb_i2s_master`, `BCLK_HALF` 2, 3, 35: Verilator, JanusHDL `--strict --xprop merge` | ✅ 48 to 49 samples in and out, 5 silent frames, each run |
| `tb_lab_14`: Verilator, JanusHDL | ✅ 3697 frames at the pins, 0 errors; C4 261.75 Hz (+1.0 cents), D4 293.99 (+1.7), C5 523.12 (−0.6); `lab14.wav` 48 210 Hz (the clock model's 4.630 ns) |
| eduBOS5 `run-lint.sh`, all phases incl. IOB and CDC; `run-format.sh --check`; LintCrux; `reuse lint` | 0 findings; clean; clean; compliant |
| Gowin, timing | met: 108 MHz, Fmax 167.1 MHz |
| Gowin, resources | 220 LUT (45 of them ALU), 140 registers (11 in the I/O blocks), the FIFO in LUT RAM (8 RAM16), 1 PLL |
| Apicula (OSS CAD Suite 2026-12-17), timing; resources | met at seed 2 (the script's default): Fmax 119.5 MHz; 456 LUT4, 130 ALU, 235 DFF; 11 pin flops in the I/O blocks |

Planted bugs, one at a time, each must fail:

<img src="../../0.doc/images/caught.svg" height="16" alt="caught"> caught: a known bug (planted, or an older version) made the bench fail, as it must.

| Planted bug | Caught by | Result |
|---|---|---|
| no one-BCLK delay: the word starts at slot 0 | both benches | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> `tb_i2s_master`: "frame 00000000, want 24810459"; `tb_lab_14`: samples not ±2048 |
| DIN and LRCK change when BCLK rises (BCLK inverted) | `i2s_check` | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> "DATA changed, but BCLK did not fall" |
| the BCLK counter one clock long (a period of 71) | `i2s_check` | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> "a BCLK half period of 36 clocks, want 35" |
| LRCK high for the left word | `i2s_check`, the scoreboard | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> "LRCK steady for 15 BCLKs, want 16"; left and right swapped |
| `tone_source` counts with 48 000 Hz, not the true rate | `tb_lab_14` (`tb_i2s_master` passes) | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> C4 at 262.61 Hz, +6.6 cents: "10 half periods in 918 samples, want 921.53" |

**Status:** simulated; board test pending.

## Try it yourself

1. Play `2.sim/output/lab14.wav`. Then set `VOL_START` to 3 and hear why the lab starts quiet.
2. Change `RATE_HZ` to 44 100. What `BCLK_HALF` do you get, and how far off is the rate? Does the bench still pass?
3. Replace `tone_source`'s remainder with a plain counter to `R / 2f`, rounded. How many cents off is each note of the scale? Which one is worst?
4. Make the rate exact on average: let the BCLK counter count 70 and 71 clocks in turn, by the same remainder trick as the tone. What does `i2s_check` say, and why might a DAC mind (look up jitter)?
5. **Bold:** play a real melody: a table of notes and lengths in a ROM, S1 to start it. Then compare your hardware with eduSOC's `melody.c`: who is closer in pitch?

## Go further

- [I²S](https://en.wikipedia.org/wiki/I%C2%B2S): the bus, its cousins left- and right-justified, TDM.
- [Adafruit's MAX98357 guide](https://learn.adafruit.com/adafruit-max98357-i2s-class-d-mono-amp): the same amplifier on a breakout, its pins and gain.
- [Class-D amplifier](https://en.wikipedia.org/wiki/Class-D_amplifier): how 3 W come out of a chip that small, by switching.
- [Sampling](https://en.wikipedia.org/wiki/Sampling_(signal_processing)) and [cents](https://en.wikipedia.org/wiki/Cent_(music)): how often, and how far off is too far.
- [FIFO](https://en.wikipedia.org/wiki/FIFO_(computing_and_electronics)) and [jitter](https://en.wikipedia.org/wiki/Jitter): why audio needs both a buffer and a steady clock.
- [openCologne, Bonus 6: I2S DAC](https://github.com/chili-chips/openCologne/tree/main/10.Bonus--6--I2S-DAC): I2S to a PCM5102 DAC board, with a master clock from a PLL.

[Next: 15. Soundbeeps: oscillators and a first synth >](../15.soundbeeps/README.md)<!-- nav -->

-----------
#### End-of-Document
