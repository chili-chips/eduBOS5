[< Prev: 22. Soundmind: music by machine learning](../README.md) · [Back to **Soundmind**](../README.md) · [Next: Soundmind bonus 1: which instrument? A correlator first >](../BONUS_1---Correlator/README.md)<!-- nav -->

# Soundmind step 9: the arranger, on one chip

Step 7's network writes a tune. Here the board also **arranges** it for a small sevdah group, and **plays** it on recordings of real instruments: saz, cello, clarinet, ud, two voices and a frame drum (def). One chip, no PC: the songs and the recordings come from the microSD card.

Three ways of knowing work side by side, each where it fits best:

| Job | Way | Why this way |
|---|---|---|
| the tune | 🧠 a network (step 7), on the MAC array | a style is too rich to write down as rules |
| the parts: who plays what, chords, drone, drums | 📜 rules, [`arrange.h`](../../../4.sw/examples/arrange.h) | a musician knows them; no data says "the ud plays the root" |
| the meter, and where bar 1 starts | 🧠 a perceptron, learned on the board | rules miss a third of the songs; the songs' bar lines can teach it |

<div align="center">
  <img alt="The arranger: one chip, from songs to sound. The microSD card holds SONGS.BIN, 165 songs, and BANK.BIN, 7 instruments in 72 recordings, 5.2 MB. 1. Learn, once at start: the downbeat perceptron, 20 facts times 36 guesses a song, 40 rounds over the songs, nudging the weights on each miss. 2. Compose: step 7's network on the MAC array, its draw in the MAC, a tune note by note. 3. Arrange, by rules, a bar ahead: the meter and the first bar line are the perceptron's guess, the parts are lead, saz, clarinet, ud, cello drone and two def; the notes go into a queue in the SDRAM in time order. 4. Play: the firmware gives each note a voice, a free one, else an open fifth, else the oldest key up, else the oldest note (an open course its own), and moves each note's loudness and pitch every millisecond (swell and vibrato). The chip, lab_22_9: 32 wave-table voices from lab 18, each a recording, its loop, a step for the pitch and a gain for the loudness, at most 2,502 clocks a sample; the recordings in the SDRAM, out on I2S at 24,107 samples a second" width="100%" src="../0.doc/lab22-arranger.png">
</div>

## Perceptron (one neuron network) for the downbeat

**The question.** A tune from the composer is a row of notes with no bar lines. To arrange it, the board must know the **meter** (2/4, 3/4 or 4/4) and the **downbeat**: the first beat of a bar, where the def hits hardest and the chords change. Many sevdalinkas start before it, with a short lead-in (a pickup, or *anacrusis*). So: which of the tune's notes falls on the first downbeat?

**A perceptron** is the smallest neural network: one neuron. It multiplies each input by a weight, adds them up, and decides by the sum. Here each **guess** (a meter, and where bar 1 starts: 36 guesses a tune) gets a score, and the highest score wins.

<div align="center">
  <img alt="Perceptron: one neuron finds the downbeat. Inputs, 20 facts of one guess: the share of time on the first beats, on the middle beats, on the other beats, on eighths between, on sixteenths; the same five for the long notes; the first note on a first beat; the last note on a first beat; the tune ends on a bar line; the guess is 2/4, 3/4 or 4/4; first-beat notes longer than the one before, after two short notes, a leap up; a pickup that leads in. Each times its weight, w1 to w20, then summed: the guess's score. Decision: the best of 36 guesses, for example 2/4 with bar 1 at the second note. Learning: when the best guess is wrong, add the facts of the right guess to the weights and subtract those of the wrong one; 40 rounds over the songs, then the average of all the weights it had, steadier than the last ones" width="100%" src="../0.doc/lab22-perceptron.png">
</div>

**The inputs: 20 facts** about a tune, under one guess ([`downbeat.py`](downbeat.py)):
- how much of the music starts on a downbeat, on the bar's middle beat, on another beat, on an eighth between the beats, on a sixteenth (5);
- the same for the long notes, a quarter or longer (5);
- the first note is on a downbeat; the last note is; the tune ends on a bar line (3);
- the guess is 2/4, 3/4 or 4/4 (3);
- of the downbeat notes: longer than the note before, after two short notes, a leap up (3);
- a pickup, and the note on the first bar line is longer than every note before it (1).

**The weights: 20 integers.** That is the whole model: 80 bytes.

**How it learns.** Show it a song from the library, whose bar lines are known. If its best guess is wrong, nudge the weights: add the right guess's facts, subtract the wrong guess's. Facts that point to the right answer gain weight; facts that fooled it lose. 40 rounds over the songs; the weights it keeps are the average of all it had on the way (an *averaged* perceptron: steadier than the last ones).

**Results**, 165 songs (those on the sixteenth grid that start in 2/4, 3/4 or 4/4; 36 of them with a pickup). The perceptron is tested **held out**: 5 folds, each song guessed by weights learned without it.

| Way | First bar line right | Songs wrong | What it misses |
|---|---|---|---|
| 📜 [`arrange.py`](../arrangements/arrange.py)'s rule: the meter whose accents fit best | 70.3 % | 49 | 18 with a pickup, 31 without, where it moves bar 1 off the first note |
| 📜 rule: bar 1 starts on the first note | 78.2 % | 36 | every song with a pickup, and only those |
| 🧠 **perceptron, held out** | **87.3 %** | **21** | 16 with a pickup, 5 without: it has to learn pickups from 36 examples |
| 🧠 perceptron, on the songs it learned | 86.1 % | 23 | (all songs; the board's weights) |

The meter itself is right in 67 % of the songs by every way: 2/4 and 4/4 differ mostly in how the songs were printed. Where bar 1 starts matters more for the sound, and that is where the perceptron wins.

**Why it fits the board.** 20 weights, 20 multiplies and adds a guess. The board learns them itself at start, from the songs on the card, in integers: the same weights as `downbeat.py` on the PC, bit for bit. From all 165 songs it takes 1.8 s at 108 MHz: 0.44 s for the facts of 36 guesses a song, 1.36 s for 40 rounds (4.75 million multiply-adds, the facts read from the SDRAM 4 at a time). The model then answers a new tune in a blink: 36 guesses, 720 multiply-adds.

💡 **How to choose:** the first-note rule is free and right four times in five. The perceptron needs labelled data (the bar lines) and a training loop, and buys half the remaining misses. A bigger network would need more songs than we have: 165 songs, 20 weights is about right.

## The arranger

[`arrange.h`](../../../4.sw/examples/arrange.h) is [`arrange.py`](../arrangements/arrange.py)'s rules in C, in integers: the same six versions (clarinet, cello, ensemble, saz, saz and clarinet, two voices), the same parts. The board has no floats to spare and no Python random numbers, so [`arranger.py`](arranger.py), its twin in Python, uses the same:

| arrange.py | arrange.h | |
|---|---|---|
| Python's random numbers | xorshift32, one stream a part | each part draws in its own time order, so the board makes the parts bar by bar |
| a normal curve for timing | the sum of three random bytes | about the same bell |
| `math.sin` | a 256-entry table, Q14 | |
| swells and vibrato as MIDI events | a kind and three numbers a note | the firmware runs them on the note's voice |
| the saz's tremolo, `round()` of a float | the stroke count in integers, a tie to the even count | 12 strokes a second, each ringing until the next |
| the saz's open courses, rendered alone and mixed in 6, 18 and 27 dB down | three more notes a stroke, their level a swell kind | the low final (G2 to F#3), its octave, the fifth above; each rings until struck again |

On the PC the two voices [sing](../arrangements/README.md#the-singing): breaths between phrases, a phrase-long swell, slides, grace notes and turns. The board's voices keep the other leads' rules: velocity, swell and vibrato a note. `arranger.py check` pairs them by onset and pitch, so it still passes; their lengths differ by up to the breaths (0.44 s).

The saz's tremolo count is the same as arrange.py's for every length at 72 a minute: no length there falls on a tie (an exact half). At some other tempos one does, and arrange.py's float then rounds by its own rounding error (22 of 1,487 ties up to 20,000 ticks, at the songs' 20 tempos); the twin and the board always go to the even count.

The arranger makes **one bar ahead** of the music: the notes go into a queue in the SDRAM, in time order. A tune of 40 bars never sits in memory as a whole. At most 380 notes wait at once (the 165 songs and the six tunes, each in all six versions, the busiest the saz lead's tremolo with its open courses); the queue holds 1,024.

## The voices

The chip is step 7's (`lab_22_7`) with [lab 18](../../18.soundsprites/README.md)'s wave-table synth in place of the oscillators: **32 voices** ([`wave_synth.sv`](../../../2.rtl/1.lib/audio/wave_synth.sv) with `VOICES = 32`, registers in [`wave.rdl`](../../../2.rtl/1.lib/audio/wave.rdl)). Each voice reads a recording from the SDRAM, loops it while the key is down, steps through it faster or slower for the pitch, and scales it by its gain. The engine serves one voice at a time, so each voice's numbers sit in LUT RAM, a word a voice, not in flip-flops: 32 voices take fewer cells than 16 did. The firmware ([`arranger.c`](../../../4.sw/examples/arranger.c)):
- **gives each note a voice:** a silent one; else a sounding open fifth, the faintest course (27 dB down; the quietest, then the oldest); else the one whose key went up first; else the oldest note (*voice stealing*);
- **gives an open course its own voice back** when a stroke strikes it again: a string rings once, so the three courses take three voices, not three a stroke;
- **every millisecond**, changes each held note's step (vibrato) and gain (swell): what MIDI does with controller messages;
- **plays one velocity layer** a note: the bank holds one recording a key range, so it fits the 8 MB SDRAM.

32 voices leave room for more parts: in the 165 songs and the six tunes, all six versions (1,026 runs), at most 16 notes sound at once (tune 1, version 3), so no note takes a sounding voice. When all 32 sound, an open fifth gives up its voice first.

[`bank2board.py`](bank2board.py) makes `BANK.BIN` from the arrangements' sample bank (`lab22-sevdah.sf2`): one layer each, resampled to the board's 24,107 Hz, loops found again, each part's level from the mix. 5.2 MB of 6. The cello fades out in 0.3 s; the ringing preset (1.5 s) stays on the PC. The saz plays the loud layer: ajaysm's G3, C4 and D4, fcerim's other keys. The render's faint ringing of the other open strings (gain 0.015) stays on the PC.

## Run it

```sh
python3 LAB_9---Arranger/arranger.py check       # the twin against arrange.py's MIDI
python3 LAB_9---Arranger/arranger.py native      # arrange.h on the PC, note for note with the twin
python3 LAB_9---Arranger/downbeat.py study       # the table above
python3 LAB_9---Arranger/downbeat.py native      # downbeat.h on the PC: the same weights
bash LAB_9---Arranger/2.sim/run-sim.sh           # the chip, a short tune: its notes against the PC's
bash LAB_9---Arranger/1.gowin/run-gowin.sh       # the bitstream (Gowin EDA; prep in WSL, then gw_sh)
```

**The card** (FAT): `BANK.BIN` (`bank2board.py BANK.BIN`), `SONGS.BIN` (`downbeat.py data SONGS.BIN`) and `ARRANGE.TXT`, for example:

```
songs 165
seed 1
version 0
tempo 832000
tunes 0
```

`songs`: how many to learn from; `seed`: the first tune; `version`: 1 to 6, or 0 for each in turn; `tempo`: µs a quarter; `tunes`: how many, 0 for ever; `bars`: stop after that many.

## Results

[`run-sim.sh`](2.sim/run-sim.sh) runs the whole chip ([`tb_lab_22_9.sv`](2.sim/tb_lab_22_9.sv), Verilator) on a short card: one tune (seed 2, the two voices), its first 4 bars at 8 times the speed, a bank of 50 ms recordings. [`arranger.py bench`](arranger.py) then checks the board against the PC:

| Check | Result |
|---|---|
| the weights the board learned | as `downbeat.py`'s, from 8 songs (the default) and from all 165 (`SONGS=165`) |
| the tune | as step 7's (`gumbel.py tune 2`) |
| the meter and bar 1 | as the model on the PC: 2/4, the first note |
| the notes played | 57 of 57, each with the PC's recording, step and loudness, at most 0.75 ms late (that fast, a saz tremolo is one or two strokes) |
| the voices | a sample ready 99 clocks at most after its tick, of 4,480 |

`arranger.py render` plays a whole tune the same way on the PC, with the full bank: the firmware's twin, then the voices sample by sample. Hear seed 1, the ensemble, in the [player](../player/index.html) (playlist "Soundmind arranged", the last track).

The chip, from Gowin EDA:

| | Logic (LUT, ALU) | Block RAM | DSP |
|---|---|---|---|
| step 7, `lab_22_7` | 13,468 | 30 | 11 |
| **step 9, `lab_22_9`** | **11,952** of 20,736 | **35** of 46 | **8** of 24 |

The oscillators, their sine and the CORDIC leave; the 32 voices, their FIFOs and the SDRAM arbiter come in. 4,606 registers; 108 MHz met (Fmax 108.1 MHz). The voices take at most 2,502 of a sample's 4,480 clocks; the SDRAM serves them 128 words a sample, 26 % of its time. Firmware ([`arranger.c`](../../../4.sw/examples/arranger.c)): 28,920 of 32,768 bytes of IMEM; 2,300 of 4,096 bytes of DMEM, the rest the stack.

## Try it yourself

- Teach the perceptron one more fact (the highest note on a downbeat?) and see if the held-out score moves.
- Swap the stealing rule: the quietest voice instead of the oldest. Listen in a busy ensemble bar.
- A future idea: the def's patterns as a table learned from recordings, in place of the rules.

## Read more

- [Perceptron](https://en.wikipedia.org/wiki/Perceptron) (Wikipedia): Rosenblatt's neuron, 1958, and its learning rule.
- [Anacrusis](https://en.wikipedia.org/wiki/Anacrusis): the pickup, the notes before the first downbeat.
- [Wavetable synthesis](https://en.wikipedia.org/wiki/Wavetable_synthesis) and [sample-based synthesis](https://en.wikipedia.org/wiki/Sample-based_synthesis).

[Next: Soundmind bonus 1: which instrument? A correlator first >](../BONUS_1---Correlator/README.md)<!-- nav -->

-----------
#### End-of-Document
