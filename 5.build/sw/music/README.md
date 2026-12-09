[Back to **5.build**](../../README.md)

# Music: MIDI files for the firmware

The songs and sound effects of the firmware, as Standard MIDI Files (`.mid`). MIDI is the one music format of the labs: the same file plays on each lab's synth ([README](../../../README.md#labs)).

| File | What |
|---|---|
| `*.mid` | TetriSaraj's three songs and four effects (below) |
| [`mid2c.py`](mid2c.py) | a `.mid` to a C table for the firmware's sequencer (Python 3, no packages) |
| [`scores.h`](scores.h) | the `.mid` files here as C tables: generated, tracked |
| [`library/`](library) | more tunes, to play on your own eduSOC |

## From a MIDI file to the firmware

```sh
make -C 5.build music      # the .mid files here -> scores.h
python3 5.build/sw/music/mid2c.py -o my.h my-tune.mid   # any other file
```

A note in the table is two bytes: the MIDI note number (60 = C4; 0 a rest) and its length in units. A unit is the greatest common divisor of all lengths, so most notes are 1 to 16 units; a longer one than 255 goes on with `TIE` entries. The score keeps the unit in microseconds, from the file's tempo. The sequencer, `seq_next()` in [`synth.h`](../examples/synth.h), turns them into note on, note off and a phase step, one sample at a time.

`mid2c.py` takes the first track with notes, outside channel 10 (the drums), and of it one channel: a melody. A note that starts before the last one ends cuts it off, as on a one-voice synth. Velocity, program, controllers and pitch bend are ignored. It rejects a type 2 file, SMPTE time, a file without melody notes, two notes that start together (a chord) and note number 0. With tempo changes in the tune, the lengths are rounded to 1 ms.

`scores.h` is tracked: every build of the firmware (`make app`, `make sw_all`) runs `mid2c.py --check` and stops if it is not up to date with the `.mid` files. So a build needs no step of its own, the PC renderer and the VProc build see the same tables, and a changed `.mid` cannot be forgotten.

## The songs

Three sevdalinkas, traditional love songs of Bosnia and Herzegovina, from Franjo Kuhač, *Južno-slovjenske narodne popievke*, vol. I, Zagreb, 1878 ([scan](https://archive.org/details/juzno_slovjenske_narodne_popievke_1_knjiga_1878-fr_s_kuhac)). The tunes alone, without the accompaniment and the ornaments, at Kuhač's metronome marks; a bar of the print is a bar of the file.

| File | Song | Kuhač | Page | Town | Tempo |
|---|---|---|---|---|---|
| `sto-cu-majko.mid` | *Što ću, majko?* | vol. I, no. 141 | 111 | Sarajevo | a quarter at 92; bars of 5/4, 7/8, 4/4 |
| `banjaluka.mid` | *Toga još nije bilo* (*Od kako je Banjaluka postala*) | vol. I, no. 159 | 125 | Banja Luka | a quarter at 100; 4/4, D minor |
| `ja-posetah.mid` | *Moja je šeftelija bolja* (*Ja pošetah šefteli sokakom*) | vol. I, no. 241 | 196 | Travnik (the singer, Marija Čurić) | an eighth at 92; bars of 2/4 and 3/4, one flat |

**Licence:** the tunes are traditional, and Kuhač's print (1878; he died in 1911) is in the public domain. The `.mid` files, our transcriptions, are BSD-3-Clause ([REUSE.toml](../../../REUSE.toml)). A quarter at 92 is kept as 652 ms (92.02), so a sixteenth is 163 ms exactly, as in the firmware before the MIDI files.

## The effects

| File | When | Notes |
|---|---|---|
| `fx-start.mid` | a game starts | E5, A5 |
| `fx-lock.mid` | a piece lands | G3 |
| `fx-line.mid` | a column clears | A5, D6, A6 |
| `fx-over.mid` | a life is lost | A4, E4, A3 |

Our own, BSD-3-Clause. One tick is 1 ms (500 ticks a quarter, a quarter 500 ms), so the lengths read as milliseconds.

-----------
#### End-of-Document
