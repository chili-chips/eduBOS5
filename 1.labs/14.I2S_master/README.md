[< Prev: 13. Solid storage](../13.solid-storage/README.md) · [Back to **eduBOS5**](../../README.md)<!-- nav -->

# I2S master (planned)

Sound out of the board: the Tang Nano 20K's MAX98357A amplifier takes digital audio over I2S and drives a small speaker.

**Hardware:** eduSOC's `i2s_audio.sv`.
- three wires: bit clock (BCLK), left/right select (LRCLK, one period per sample) and data, MSB first;
- the sample rate from the system clock: dividers, and the rounding error they leave;
- a FIFO of samples, so the CPU can fill it in bursts.

**Software:** the audio driver (`audio.h`) and the melody example: tones as square or sine waves, a note table, the FIFO kept full.

**The real-life concept:** a stream with a hard deadline: a sample late is a click you hear.

**Hear it in simulation:** the bench writes the I2S samples to a `.wav` file: play your RTL before building a bitstream. The speaker model: [`i2s_wav.sv`](../../5.sim/0.models/i2s_wav.sv); eduSOC already uses it (`make soc-sound` in `5.sim`).

**Reference:** [openCologne, Bonus 6: I2S DAC](https://github.com/chili-chips/openCologne/tree/main/10.Bonus--6--I2S-DAC): I2S to a PCM5102 DAC add-on board (3-wire, its PLL makes the master clock), with the board's schematic and notes. Here the DAC is on the Tang Nano 20K itself: the MAX98357A, no add-on.

[Next: 15. Soundbeeps: oscillators and a first synth >](../15.soundbeeps/README.md)<!-- nav -->

-----------
#### End-of-Document
