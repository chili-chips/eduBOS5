[< Prev: Videosprites lab 2: a line buffer, 32 sprites](../20.videosprites/LAB_2---LineBuffer/README.md) · [Back to **eduBOS5**](../../README.md) · [Next: 22. Soundmind: music by machine learning >](../22.soundmind/README.md)<!-- nav -->

# TetriSaraj, the full game (planned)

Everything together: [TetriSaraj](../08.TetriSaraj-Bare) with the look and sound of a real console game.

| Part | From lab |
|---|---|
| the board, the walls, the score | tiles: [03.fake-frame-buffer](../03.fake-frame-buffer) |
| the falling piece that glides pixel by pixel, effects when rows clear | [20.videosprites](../20.videosprites) |
| music and sound effects, FM-synthesized | [19.soundblaster](../19.soundblaster) |
| the sequencer in hardware: it reads the MIDI score from memory and starts each note; the CPU only picks the song | new here: lab 8's `seq_next()`, the last block of its [software synth](../08.TetriSaraj-Bare/README.md#the-sound-in-clocks) |
| high scores in the flash, music files on the card | [13.solid-storage](../13.solid-storage) |
| the game program: superloop or tasks | [08.TetriSaraj-Bare](../08.TetriSaraj-Bare), [09.TetriSaraj-RTOS](../09.TetriSaraj-RTOS) |

**The real-life concept:** system integration: many blocks, one clock budget, one memory map, one program that keeps picture and sound in step.

[Next: 22. Soundmind: music by machine learning >](../22.soundmind/README.md)<!-- nav -->

-----------
#### End-of-Document
