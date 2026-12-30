<!--
SPDX-FileCopyrightText: 2026 Chili.CHIPS

SPDX-License-Identifier: BSD-3-Clause
-->

[Back to **RTL**](../../README.md)

# Audio blocks

The final versions of the sound labs' hardware (labs 15 to 18). The labs build each block step by step and keep their benches; the library keeps the block. All are BSD-3-Clause.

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
| [`synth_wavetable`](synth_wavetable.sv) | VOICES voices that play recordings from memory | [lab 18](../../../1.labs/18.soundsprites/README.md) `tb_wavetable` |
| [`wave_synth`](wave_synth.sv) | the wave table on eduSOC: its registers on the bus, its recordings from the SDRAM. `VOICES` 8 ([lab 18 part 3](../../../1.labs/18.soundsprites/LAB_3---ModPlayer/README.md)) or 16 ([lab 22 step 9](../../../1.labs/22.soundmind/LAB_9---Arranger/README.md)) | `tb_lab_18_3`, `tb_lab_22_9` |
| [`wave.rdl`](wave.rdl) | its registers in SystemRDL. Each lab makes its own `wave_csr` from it with its `make-csr.sh`: `-D VOICES=16 -D VOICE_BITS=4` for 16 voices | the same |

### Effects (lab 18, part 4): [`fx/`](fx)

| Block | What | Bench |
|---|---|---|
| [`fx_pkg`](fx/fx_pkg.sv) | the sample type, the delays, gains and the clip | all below |
| [`delay_line`](fx/delay_line.sv) | the last 2^AW samples in block RAM, by age | [lab 18 part 4](../../../1.labs/18.soundsprites/LAB_4---Effects/README.md) `tb_effects` |
| [`fx_echo`](fx/fx_echo.sv) | an echo with feedback, 300 ms | `tb_effects` |
| [`fx_chorus`](fx/fx_chorus.sv) | a chorus: a copy 16 to 24 ms late, its delay moved by a slow triangle | `tb_effects` |
| [`fx_reverb`](fx/fx_reverb.sv) | a room by Schroeder: four combs, two all-passes, one memory | `tb_effects` |

The file lists are in [`sources.sh`](../../../6.build/hw_build.lint/sources.sh) and in each lab's Gowin project.

-----------
#### End-of-Document
