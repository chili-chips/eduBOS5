<!--
SPDX-FileCopyrightText: 2026 Chili.CHIPS

SPDX-License-Identifier: BSD-3-Clause
-->

[Back to **RTL**](../../README.md)

# Audio blocks

The final versions of the sound labs' hardware (labs 14 to 19). The labs build each block step by step and keep their benches; the library keeps the block. All are BSD-3-Clause, but the OPL3: LGPL-3.0-or-later ([`opl3.CHILI`](opl3.CHILI/README.md)).

### I2S (lab 14)

| Block | What | Bench |
|---|---|---|
| [`i2s_pkg`](i2s_pkg.sv) | the sample: 16 bits left, 16 right | all below |
| [`i2s_master`](i2s_master.sv) | 16-bit stereo out on BCLK, LRCK, SDATA, from a FIFO of 2^AW samples | [lab 14](../../../1.labs/14.I2S_master/README.md) `tb_i2s_master` |

### Synthesizer (labs 15 to 17)

| Block | What | Bench |
|---|---|---|
| [`synth_pkg`](synth_pkg.sv) | the synthesizer's numbers and types | all below |
| [`synth_voices`](synth_voices.sv) | VOICES voices with envelopes, mixed into one sample | [lab 15](../../../1.labs/15.soundbeeps/README.md) |
| [`sine_rom`](sine_rom.sv), [`sine_interp`](sine_interp.sv) | the sine from a table, and with a straight line between its points; written by [`sine_rom.py`](sine_rom.py) | lab 15 |
| [`cordic_sine`](cordic_sine.sv), [`cordic_sine_rolled`](cordic_sine_rolled.sv), [`cordic_sine_serial`](cordic_sine_serial.sv), [`cordic_rotate`](cordic_rotate.sv) | the sine by CORDIC: unrolled, a step a clock, a bit a clock; the whole rotation | lab 15 |
| [`synth_filter`](synth_filter.sv) | the filter, a sample in, a sample out | [lab 16](../../../1.labs/16.soundmath-minus/README.md) |
| [`synth_additive`](synth_additive.sv) | additive synthesis: PARTIALS sines in one datapath | [lab 17](../../../1.labs/17.soundmath-plus/README.md) |
| [`synth_audio`](synth_audio.sv) | eduSOC's synthesizer behind `csr.synth` | eduSOC's `soc` bench |
| [`i2s_audio`](i2s_audio.sv) | eduSOC's I2S out to the MAX98357A, a 256-sample FIFO | eduSOC's `soc` bench |

### Wave tables (lab 18)

| Block | What | Bench |
|---|---|---|
| [`wavetable_pkg`](wavetable_pkg.sv) | where a recording sits, what a note tells a voice | all below |
| [`synth_wavetable`](synth_wavetable.sv) | VOICES voices that play recordings from memory, one at a time: each voice's numbers a word of LUT RAM, its FIFO a slice of one block RAM | [lab 18](../../../1.labs/18.soundsprites/README.md) `tb_wavetable` |
| [`wave_synth`](wave_synth.sv) | the wave table on eduSOC: its registers on the bus, its recordings from the SDRAM. `VOICES` 8 ([lab 18 part 3](../../../1.labs/18.soundsprites/LAB_3---ModPlayer/README.md)) or 32 ([lab 22 step 9](../../../1.labs/22.soundmind/LAB_9---Arranger/README.md)) | `tb_lab_18_3`, `tb_lab_22_9` |
| [`wave.rdl`](wave.rdl) | its registers in SystemRDL. Each lab makes its own `wave_csr` from it with its `make-csr.sh`: `-D VOICES=32 -D VOICE_BITS=5` for 32 voices, the most `voices.sounding` holds | the same |

### Effects (lab 18, part 4): [`effects/`](effects)

| Block | What | Bench |
|---|---|---|
| [`effects_pkg`](effects/effects_pkg.sv) | the sample type, the delays, gains and the clip | all below |
| [`delay_line`](effects/delay_line.sv) | the last 2^AW samples in block RAM, by age | [lab 18 part 4](../../../1.labs/18.soundsprites/LAB_4---Effects/README.md) `tb_effects` |
| [`effect_echo`](effects/effect_echo.sv) | an echo with feedback, 300 ms | `tb_effects` |
| [`effect_chorus`](effects/effect_chorus.sv) | a chorus: a copy 16 to 24 ms late, its delay moved by a slow triangle | `tb_effects` |
| [`effect_reverb`](effects/effect_reverb.sv) | a room by Schroeder: four combs, two all-passes, one memory | `tb_effects` |

### Sound Blaster (lab 19)

| Block | What | Bench |
|---|---|---|
| [`opl3.CHILI/`](opl3.CHILI/README.md) | the OPL3 (YMF262), small: 36 operators on one datapath, bit-exact with Nuked-OPL3 | [lab 19 part 11](../../../1.labs/19.soundblaster/LAB_11---SmallChip/README.md) `tb_opl3_chip` |
| [`sb/`](sb): [`sb_card`](sb/sb_card.sv) | the Sound Blaster Pro 2 on eduSOC's bus: the PC's ports at 220 | [lab 19 part 8](../../../1.labs/19.soundblaster/LAB_8---eduSOC/README.md) `tb_sb_card`, `tb_lab_19_8` |
| [`sb_fm`](sb/sb_fm.sv) | the OPL3 behind the card's ports; a data write waits for the chip's window | the same |
| [`sb_dsp`](sb/sb_dsp.sv), [`isa_dma`](sb/isa_dma.sv) | DSP 3.02: 8-bit samples to the DAC; the 8237's channel 1 brings them from the SDRAM | the same |
| [`sb_mixer`](sb/sb_mixer.sv) | the CT1345: master, voice, FM; the mix, clipped | the same |

Part 10 keeps its own `sb_card` and `sb_fm_cdc`: the OPL3 on its own clock, through [`async_fifo`](../fifo/async_fifo.sv).

The file lists are in [`sources.sh`](../../../6.build/hw_build.lint/sources.sh) and in each lab's Gowin project.

-----------
#### End-of-Document
