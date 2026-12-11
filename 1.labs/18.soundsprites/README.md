[< Prev: 17. Sound math, plus: additive synthesis](../17.soundmath-plus/README.md) · [Back to **eduBOS5**](../../README.md)<!-- nav -->

# Soundsprites: wave tables (planned)

A sprite is a small picture the hardware places anywhere on the screen ([20.videosprites](../20.videosprites)). A soundsprite is a small recording the hardware plays at any pitch, any time, any volume: a wave table. The recordings live in the SDRAM ([12.SDRAM](../12.SDRAM)): 64 Mbit is minutes of sound.

**Hardware:**
- **a voice:** an address counter into the recording, with a fractional step: step 1.0 plays it as recorded, 2.0 an octave higher, 0.5 an octave lower;
- **interpolation:** between two samples, a straight line (linear), so a slow step doesn't sound like stairs;
- **loops:** a start and an end point: the attack plays once, the middle repeats for as long as the note is held;
- **fetch ahead:** each voice reads its samples from the SDRAM into a small FIFO before they are due; the SDRAM's bandwidth sets how many voices can play;
- **mixer:** the voices added, with volume and clipping, as in [16.soundmath-minus](../16.soundmath-minus).

**Software:** instruments loaded from the microSD card ([13.solid-storage](../13.solid-storage)) into the SDRAM; a tracker player: MOD files, the song format of the Amiga, whose Paula chip played four such voices in 1985.

**History:** the Amiga (Paula, 1985), the Gravis UltraSound (1992) and the Sound Blaster AWE32 (EMU8000, 1994) all played sound this way, and so do most sound chips and software synthesizers since.

**Hear it in simulation:** the `.wav` file of each run; a short recording played at three pitches, checked by the bench's FFT note check.

**The real-life concept:** resampling and interpolation; aliasing when a sample is played too high; memory bandwidth as a budget shared by many voices.

[Next: 19. Soundblaster >](../19.soundblaster/README.md)<!-- nav -->

-----------
#### End-of-Document
