[< Prev: 21. TetriSaraj, the full game](../21.TetriSaraj-Full/README.md) · [Back to **eduBOS5**](../../README.md) · [Next: Soundmind step 9: the arranger, on one chip >](LAB_9---Arranger/README.md)<!-- nav -->

# Soundmind: music by machine learning

The sound labs so far made the sound; the notes came from MIDI files people wrote. Here small neural networks do two jobs on eduSOC: one **composes**, the other **voices**. Each runs first as C on eduBOS5, measured in CPU clocks, then on a multiply-accumulate (MAC) array in RTL, measured again: the same before and after as in the other sound labs ([lab 08](../08.TetriSaraj-Bare/README.md#the-sound-in-clocks)).

<div align="center">
  <img alt="No score: the tune is made on the spot. On the PC, once: the sevdalinka MIDI library trains a small network in Python, and its weights, thousands of 8-bit integers, go into block RAM. On eduSOC, live: from the notes so far, the composer, C on eduBOS5 then a MAC array in RTL, computes the odds of each next pitch; one is drawn by chance, appended to the notes, and played on the earlier synths, voiced by a second network with a real instrument's timbre" width="100%" src="0.doc/lab22-no-score.png">
</div>

**ML composes.** A small sequence model learns the style of the sevdalinka MIDI library ([`0.data/sevdah-melodies`](0.data/sevdah-melodies)) and writes new tunes in it, note by note: from the notes so far, the odds of each next pitch and length, then one drawn by chance. Trained on the PC (Python); its weights, as 8-bit integers, go into eduSOC. Each tune it writes plays on the earlier synths: the square wave (8), oscillators and envelopes (15), filters (16), sines (17), FM (19).

**ML voices.** A small network in the style of DDSP (differentiable digital signal processing, Google Magenta, 2020) maps a note's pitch and loudness to the levels of the harmonics of [lab 17](../17.soundmath-plus)'s additive synth. Trained on a recording of a real instrument (a saz, an ud, an accordion, a violin, a clarinet, a singer; under free licences), it gives the synth that instrument's timbre. The network computes only a few dozen numbers every few milliseconds; the synth makes the samples.

**Training data** ([`0.data`](0.data)), all under free licences, as 24 kHz FLAC ([`prep.sh`](0.data/prep.sh)):

| Folder | What | For |
|---|---|---|
| [`sevdah-melodies`](0.data/sevdah-melodies) | Bosnian sevdalinkas as MIDI, from the Kuhač and Kuba prints | the composer |
| [`accordion`](0.data/accordion) | single notes, held, soft to loud | the voice |
| [`saz`](0.data/saz) | saz, bağlama, šargija: single notes and playing | the voice |
| [`ud`](0.data/ud) | ud (short-neck lute): single notes and a solo | the voice |
| [`violin`](0.data/violin) | held notes F#3 to C7, soft to forte, and two solos | the voice |
| [`clarinet`](0.data/clarinet) | held notes D3 to F6, and two solos | the voice |
| [`cello`](0.data/cello) | a cello section: held notes and short bows, E2 to B4 | the arrangements' cello |
| [`voice`](0.data/voice) | a mezzo-soprano and a baritone: long vowels, slow scales | the voice |
| [`def`](0.data/def) | frame drum hits and rhythms | later: noise, not harmonics |

**Hear them first.** Before a model learns the songs, listen to them. The [sevdah player](player/index.html) plays all 183 in the browser, bar by bar, on real samples: saz, cello, clarinet, or two voices, a baritone singing on "u" and a mezzo-soprano on "a". The saz, the cello and the male voice play a tune an octave below the print; the clarinet too, in its dark low register, wherever the tune then stays at D3 or above (177 of 183). A small, warm room (a convolution, 14 dB below the dry sound, -30 dB in 0.17 s) is on every voice. The saz strikes its open courses with every note, as real players do: a drone on the song's final (low and an octave up) and its fifth; its open strings ring along (A3, D4, G3, G2), and a long saz note rings on to 5 s, past the 2 s its recording lasts. Pick by place or title, shuffle, or "Same mode" for another song of the same colour. Click a bar to play from there.

- **Online:** https://chili-chips.github.io/eduBOS5/1.labs/22.soundmind/player/
- **Locally:** `python3 -m http.server` in the repo root, then open http://localhost:8000/1.labs/22.soundmind/player/ (opened as a file, the page can't load its song list).
- **The song list:** `python3 player/make_list.py` rebuilds `melodies.json` from the note files, with the library's own parser.
- **The sampled voices:** `python3 arrangements/player_samples.py` cuts `player/samples/` from the sample bank: one Ogg and one MP3 a note, 3.0 MB in all, and each voice's gain, so all five play as loud.
- **The board's sounds:** the Playlist menu also holds every sound the board makes in labs 15 to 19 and here: each chip at each button setting, the eduSOC programs, the OPL3 parts, TetriSaraj's effects, the composers' tunes. `python3 player/make_sounds.py` makes them from the labs' own code, then MP3 (`player/sounds/`, `sounds.json`):

  | Lab | From | Exact? |
  |---|---|---|
  | 15 to 18, the chips | the chip's player and synth, its Gowin files ([`player/render`](player/render)), in Verilator | the samples, as the lab's bench |
  | 18, the MOD | `mod_ref.py`'s orders into the bench's wave-table model | the firmware's orders may come 0.5 ms later |
  | 19 | each part's bench: the I2S pins | the samples |
  | 15 to 17, eduSOC | the eduSOC bench's speaker (`run-soc.sh WAV=1`) | the samples |
  | 22 | the models' notes (the C's own) through the firmware's `synth.h` ([`tune_wav.c`](player/render/tune_wav.c)) | the samples |

  Not here yet: `voice.c`'s phrase (its partials follow the CPU's timing), lab 19's MIDI songs and TetriSaraj's FM music (no renderer of their writes yet).
- **The models' tunes, arranged:** [`arrangements`](arrangements/README.md): six tunes, six versions each (clarinet, cello, ensemble, saz, saz and clarinet, two voices), 36 on lab 22's own instrument samples, the listening test. In the player as the playlist "Soundmind arranged", MP3 (`make_sounds.py arranged`, 14.4 MB): not the board's sound, so apart from the board's lists. Every track of every list plays at the same loudness, -19 LUFS: `make_sounds.py` measures each MP3 and the page applies the gain.

Each song's mode comes from its notes above the final. These are makam families squeezed onto 12 steps, so each is only "-like"; step 0a's rules count Kürdi as minor.

| Mode | Above the final | Songs |
|---|---|---|
| Hijaz-like | ♭2, then 3: the wide step (augmented 2nd) | 28 |
| Phrygian-like (Kürdi) | ♭2, ♭3 | 32 |
| minor-like (Bayati, Nihavend) | 2, ♭3 | 106 |
| major-like (Rast, Çargah) | 2, 3 | 16 |
| few tones | no 3rd | 1 |

**Between the 12 steps.** Sevdah grew from Ottoman makam music, whose pitches can fall between our 12 semitones. Makam theory splits a whole tone into 9 komas, about 23 cents each (a semitone is 100), so some notes sit about a quarter tone from any piano key. Kuhač and Kuba printed on 12 steps. So our note files, the MIDI and every model in this lab round those pitches off. A model can't learn what its data can't hold: a data-format tradeoff. 12 steps fit MIDI, small tables and the chip; finer steps would keep the sound, but need more data. The player's demo lets you hear it: a third of 300, 350 and 400 cents.

<div align="center">
  <img alt="Between the 12 steps. Two rulers for the same notes, D up to F sharp. On 12 steps, the piano, the prints and our note files: D, E flat, E, F, F sharp at 0, 100, 200, 300 and 400 cents. In makam theory, 9 komas a whole tone, about 22.6 cents each. A third between minor and major, about 350 cents, a quarter tone off, is rounded by the print to F or F sharp. A model learns only what its data holds: the singer sings a third at about 350 cents; the print and our files write F or F sharp, 300 or 400; the model knows 12 pitches an octave, and 350 is not one of them. A data-format tradeoff: 12 steps fit MIDI, the tables and the chip; finer steps would keep the sound, but need more data to learn" width="100%" src="0.doc/lab22-quarter-tones.png">
</div>

**Hardware:**
- **a MAC array:** multipliers and adders that run the networks' layers, many products a clock; weights in block RAM, the activations in registers;
- **its budget:** the GW2AR-18 has 48 multipliers of 18 x 18 bits (eduBOS5's RV32M takes some); the models are sized to fit: thousands of weights, not millions;
- **8-bit integers** instead of floating point: what the networks lose by it, measured against the PC's float version.

**Software:** the two models in C, the same code on the PC (to check against Python) and on eduBOS5; the MAC array's driver. Planned: a "compose" key in TetriSaraj.

**Measured:** per note for the composer (a note lasts 75 ms or more: 8 million clocks), per frame for the voice (4 ms: 432,000 clocks): in software, then with the MAC array.

**The real-life concept:** inference on a small chip (TinyML): quantized weights, multiply-accumulate as the one operation that matters, and an accelerator sized to its budget of multipliers, memory and clocks.

**Final versions:** the MAC blocks in [`2.rtl/1.lib/nn`](../../2.rtl/1.lib/nn/README.md), the 32 voices' `wave_synth` in [`2.rtl/1.lib/audio`](../../2.rtl/1.lib/audio/README.md).

## Plan

Our own C first, then hardware, with libraries only to compare against. The models are small enough that the code stays readable: a dense layer is about 30 lines of C, and that inner loop is what the hardware replaces.

| Step | What | Answers | State |
|---|---|---|---|
| 0a | a composer that follows rules, written by hand | what a musician's knowledge already does, with no data | ✅ |
| 0b | a Markov chain composer | what plain note statistics already do | ✅ |
| 1 | the two networks in our own int8 C | clocks a note and a frame on eduBOS5, in software | ✅ composer; voice for clarinet and accordion |
| 2 | the same models in [emlearn](https://github.com/emlearn/emlearn) and [TFLite Micro](https://github.com/tensorflow/tflite-micro) | how our C compares with a small library and with the industry's runtime; what TFLite Micro was built for | ✅ on the ISS: emlearn fits 32 KB, TFLite Micro does not; compiled ahead, with no interpreter, it fits and runs on eduSOC |
| 3 | a MAC array, through the CSR | the speed-up of a coprocessor | ✅ N = 8: composer 9.2x, voice 21x |
| 4 | the same MAC as a RISC-V `custom-0` instruction | coprocessor or instruction: which wins, and why | ✅ output layer 4.4x, 168 LUTs; the array 44x |
| 5 | TFLite Micro on our MAC: its dense-layer kernel swapped for ours | how a chip vendor accelerates the industry's runtime | ✅ TFLite Micro 2.5x faster, bit for bit |
| 6 | the MAC's inputs X as a ring: one sample in, one dot product over a sliding window out; demo: an FIR on a clarinet recording | a sliding dot product is a convolution: one block for a filter, a 1D convolution layer or a correlator | ✅ an FIR 32x faster than the CPU, bit for bit |
| 7 | the draw, 59 % of a note after step 3: profile it, the Gumbel-max trick in C, then its argmax in the MAC's output stage | the part we did not speed up sets the floor (Amdahl's law), and how to move it | ✅ the draw in the MAC: a note 3.6x faster, the same odds |
| 8 | the MAC's outputs Y as a ring with a read pointer: the MAC writes, the CPU reads at the read pointer plus an offset, pops, or frees N; the add, the wrap and the level interrupt in RTL; demo: step 6's FIR drained by interrupt | four ways for a CPU to take a stream (read each output, ping-pong, FIFO, ring with a read pointer): capacity, random access, handshake, clocks a sample | ⬜ planned |
| 9 | [the arranger](LAB_9---Arranger/README.md): the board composes (step 7), arranges for a sevdah group by rules, plays on 32 wave-table voices; a perceptron (one neuron), learned on the board, finds the downbeat | rules, a network and a one-neuron learner side by side, each for the job it fits; what voice stealing and a bar-ahead queue cost | ✅ downbeat 87.3 % held out (rules 70.3 % and 78.2 %); the chip plays the PC's notes within 1 ms |

**Tools** (December 2026): Python 3.14, PyTorch 2.16 (CPU), NumPy, mido 1.3.3 (MIDI), soundfile 0.14 (FLAC), ffmpeg (for [`prep.sh`](0.data/prep.sh)), emlearn 0.23.2, TFLite Micro `main` at `0afb6241`, LiteRT Torch 0.12.0 (with the ai-edge-litert 2.5.0 interpreter). [suni](https://senolgulgonul.github.io/suni) (Şenol Gülgönül) is the model for step 0a: rules and dice, not ML; a Turkish makam taksim on a guitar. [CFU Playground](https://github.com/google/CFU-Playground) (Google) is the reference for steps 4 and 5.

### 0a. Rules, by hand

Before any learning: rules a musician could write down. [`rules.py`](LAB_0a---Rules/rules.py) (Python, stdlib only) holds them, a short function each. Their numbers were read by hand from the first 68 songs (`rules.py stats` prints them). The library has grown since, and the rules don't follow by themselves; the table of step 0b does, by counting again. Dice choose only where a rule leaves a choice. The C twin, [`rules.c`](../../4.sw/examples/rules.c), composes the same tunes, note for note.

The idea comes from [suni](https://senolgulgonul.github.io/suni) (Şenol Gülgönül): it improvises a Turkish makam on a guitar from rules and dice, with no ML. Here the rules are sevdah's: its melodic line, and our five instruments.

| Rule | What it says | In the songs |
|---|---|---|
| **mode** | minor, major, or hijaz (the augmented second: ♭2 to 3, sevdah's sound) | 44, 13 and 10 songs |
| **form** | two lines, like a sung verse: line 1 rests on the 5th, 4th or 2nd; line 2 ends on the final | every song ends on its final |
| **arch** | each line climbs to an early top, then sinks | the top note at 16 % of a song |
| **steps** | down mostly by step; up more often by a leap | 81 % and 67 % of moves are steps |
| **ending** | the final repeated, or reached from above or below | 25, 23 and 16 songs |
| **rhythm** | 2/4 bars from the songs' rhythm cells; a line ends on a long note | eighths most, then sixteenths and quarters |
| **instrument** | voice, accordion, saz, violin, clarinet: a range each; the voice turns around the long note (melisma) | |

<p align="center">
  <img alt="A musician's rule: each line is an arch. Seed 16, minor, for the voice: line 1 leaps up to an early top at +8, then sinks to a resting note at +5; line 2 climbs to +7 and sinks by steps to the final. Before each line's long last note, the singer's turn: above, on, below. The rules with the library's numbers: start near the final (-2 in 22 songs, on it in 15); the top early, at 16 % of a song; up, 1 rise in 3 a leap; down, 81 % of falls are steps; line 1 rests on the 5th, 4th or 2nd; the end: the final repeated (25), from above (23), from below (16); modes minor 44, major 13, hijaz 10" width="100%" src="0.doc/lab22-rules.png">
</p>

```sh
python3 LAB_0a---Rules/rules.py stats            # the numbers behind the rules
python3 LAB_0a---Rules/rules.py tune 16 t.mid    # what the chip composes from seed 16; play t.mid
python3 LAB_0a---Rules/rules.py check            # the same six checks on every composer
bash LAB_0a---Rules/2.sim/run-sim.sh             # firmware on eduSOC (Verilator) = rules.py, note for note
```

**One yardstick for every composer.** Rules give no odds for a real song's next note, so bits a note (step 0b) cannot score them. So `check` looks at the tunes instead: 100 from each composer, against the 183 songs themselves (medians).

| | falls by step | rises by step | top note at | ends on the final | range, semitones | longest run copied from a song |
|---|---|---|---|---|---|---|
| the songs | 81 % | 67 % | 15 % | 100 % | 9 | — |
| rules | 81 % | 65 % | 10 % | 100 % | 10 | 6 notes |
| Markov chain | 82 % | 67 % | 38 % | 90 % | 10 | 8 notes |

The rules keep the form: every tune ends home, and the top comes early. The Markov chain has the notes' taste, but not the form: its top comes late, and some tunes stop away from home. Both copy runs of 6 to 8 notes from a song, the rules without ever seeing one: short runs of steps are in every song, so a short copy proves little.

💡 **Three ways to judge a composer:** by its guesses (bits a note: steps 0b and 1), by checking what it makes (this table), and by ear. Each one catches what the others miss.

**Result:** 1814 bytes of code and tables, about 900 clocks a note on eduBOS5.

### 0b. Markov chain

[`markov.py`](LAB_0b---MarkovChain/markov.py) (Python, stdlib only) reads the melodies its list names (from [`0.data/sevdah-melodies`](0.data/sevdah-melodies)) with our MIDI reader, [`mid2c.py`](../../4.sw/music/mid2c.py), and counts how often each pitch and length follows the last two. The table goes into C ([`markov_table.h`](../../4.sw/examples/markov_table.h)); the composer, [`markov.c`](../../4.sw/examples/markov.c), draws from it. Every network below must sound better than this, or it is not worth its clocks.

```sh
python3 LAB_0b---MarkovChain/markov.py table      # the C table from the melodies
python3 LAB_0b---MarkovChain/markov.py tune 3     # what the chip composes from seed 3
python3 LAB_0b---MarkovChain/markov.py eval       # bits a note, on songs it has not seen
python3 LAB_0b---MarkovChain/markov.py songs      # each model's song list; library songs in none
bash LAB_0b---MarkovChain/2.sim/run-sim.sh        # firmware on eduSOC (Verilator) = markov.py, note for note
```

**Each model has its song list.** [`markov-songs.txt`](LAB_0b---MarkovChain/markov-songs.txt) names the songs the chain counts, [`composer-songs.txt`](LAB_1---Int8C/composer-songs.txt) those the composer learns, [`libs-songs.txt`](LAB_2---Libraries/libs-songs.txt) those step 2 calibrates and scores on. A new song in the library changes no table. It joins a model when you add it to that list and remake the model's tables.

**Result:** 183 melodies, 7231 notes; the table is 4616 bytes. About 700 clocks a note on eduBOS5. On a song it has not seen, it needs 2.54 bits a pitch and 1.58 a length (a blind guess: 4.39 and 2.81). Two notes of memory is the best the songs can fill: one note back needs 2.63 bits a pitch, three 2.65. The networks' target is the long memory a table can't fill.

### 1. Our int8 C

Two small networks, trained on the PC and run as plain C on eduBOS5. Four ideas carry the whole step, a drawing each.

**A neuron is a multiply-add.** It multiplies each input by a weight, adds them up with a bias, and keeps the sum only if it is above 0 (ReLU). A layer is many neurons at once: a grid of weights, and two loops in C. Training only picks the numbers; the chip only multiplies and adds.

<div align="center">
  <img alt="A neuron is a multiply-add. One neuron: inputs 0.8, -0.3 and 0.5, times weights 1.2, 0.5 and -2.0, added up with a bias of 0.30 give 0.11; ReLU keeps it, as it is above 0. A layer: many neurons, one grid of numbers, a row a neuron and a column an input; in C, two loops with one multiply-add inside. The composer needs about 1000 multiply-adds a note, and steps 3 to 5 build hardware for this loop" width="100%" src="0.doc/lab22-neuron.png">
</div>

**The composer** looks at the last 4 notes and gives the odds of the next pitch and length; one is drawn by chance, and the window moves on. Each pitch and each length first becomes 8 numbers from a learned table (an *embedding*), the same at every place in the window, so every note teaches all four places. A window, not a memory that loops back (a recurrent network): a dense layer is all the hardware has to do.

<div align="center">
  <img alt="The composer: the last 4 notes, E4 quarter, F4 eighth, G4 eighth, A4 half, each pitch and length become 8 numbers, 64 in all; 32 neurons; 30 scores, 22 pitches and 8 lengths; the odds of the next pitch, for example D4 40 percent; drawn by chance, this time D4, appended, and the composer runs again. 3310 weights to learn, 4800 int8 weights on the chip, about 46,500 clocks a note, where a note lasts 8 million" width="100%" src="0.doc/lab22-composer.png">
</div>

**Bits a note** score a composer: its surprise at the note that really came, counted in yes/no questions. Odds of 1/2 cost 1 bit, 1/8 cost 3. Fewer bits, better guesses. On the pitch, a blind guess needs 4.39 bits, the Markov chain of step 0b 2.54.

**It learns by guess, check, nudge.** PyTorch shows it a note of a real song, scores its guess in bits, and moves every weight a little, the way that makes the true note likelier; then the next note, and a few hundred passes over all songs. Songs it never saw keep it honest: the songs are split in 5, it learns from 4 and is scored on the 5th, and training stops when that score stops getting better (*early stopping*).

<div align="center">
  <img alt="How it learns: 1. guess the odds of the next note of a real song; 2. check the note that really came, its surprise in bits; 3. nudge every weight a little; 4. again, for every note, a few hundred passes. Songs it never saw keep it honest: the songs in 5 parts, learn from 4, score the 5th; stop when the unseen score stops getting better; bigger is not better, as 183 songs are too few. Bits a pitch on unseen songs: the Markov chain 2.54, the network 2.50" width="100%" src="0.doc/lab22-training.png">
</div>

**8-bit integers.** The trained weights are floats. Each set gets a ruler: its largest weight becomes 127, the rest scale with it. On the chip, int8 times int8 adds up in int32, and an integer multiply and a shift turn each sum back into int8 for the next layer: no floats, no division. TFLite, ONNX and most NPUs do the same. A NumPy copy of the int8 model is the reference, equal to the C bit for bit.

<div align="center">
  <img alt="From float to 8-bit integers. A ruler for each set of weights: -0.61 becomes -127, 0 stays 0, 0.61 becomes 127, and 0.25 becomes 52. One ruler a layer leaves a quiet output only a few steps; a ruler each output gives it all of them: the voice is 2.3 dB off with one a layer, 0.62 dB with one an output. On the chip: int8 times int8, added up in int32, times M and shifted right, int8 again for the next layer. What int8 cost: the composer nothing, the voice 0.62 dB" width="100%" src="0.doc/lab22-int8.png">
</div>

**The voice** is the same kind of network: a note's pitch and loudness in, the levels of lab 17's 32 harmonics out. Like DDSP, it runs once a frame (4 ms, 96 samples: 432,000 clocks), not once a sample; the synth makes the samples between.

**Sizes and memories:**
- each network's size comes from a sweep, 1 to 3 hidden layers of 16 to 128 units, scored on songs or recordings it has not seen;
- a Python script writes the weights as C arrays, as [`mid2c.py`](../../4.sw/music/mid2c.py) writes the songs;
- IMEM is 32 KB, DMEM 4 KB: the composer's weights fit in IMEM with the code; the voice's, if larger, go in SDRAM, loaded from the SD card; the activations, a few hundred bytes, in DMEM.

#### Run it

The composer, [`composer.py`](LAB_1---Int8C/composer.py) (PyTorch) and [`quant.py`](LAB_1---Int8C/quant.py) (its int8 twin, NumPy), to [`composer_table.h`](../../4.sw/examples/composer_table.h) and [`composer.c`](../../4.sw/examples/composer.c):

```sh
python3 LAB_1---Int8C/composer.py sweep-embed  # window and layer sizes, bits a note on songs never seen
python3 LAB_1---Int8C/composer.py train        # the chosen size on its songs: composer.pt
python3 LAB_1---Int8C/quant.py eval            # bits a note, float and int8
python3 LAB_1---Int8C/quant.py table           # the C tables
python3 LAB_1---Int8C/quant.py tune 3          # what the chip composes from seed 3
bash LAB_1---Int8C/2.sim/run-sim.sh            # firmware on eduSOC (Verilator) = quant.py, note for note
```

The voice, [`harmonics.py`](LAB_1---Int8C/harmonics.py) (each recording's frames: the pitch by YIN, the loudness, the 32 harmonics), [`voice.py`](LAB_1---Int8C/voice.py) (PyTorch) and [`vquant.py`](LAB_1---Int8C/vquant.py) (its int8 twin), to [`voice_table.h`](../../4.sw/examples/voice_table.h) and [`voice.c`](../../4.sw/examples/voice.c):

```sh
python3 LAB_1---Int8C/voice.py sweep clarinet   # baselines and sizes, dB off on recordings never seen
python3 LAB_1---Int8C/voice.py train clarinet   # the chosen size: voice.pt
python3 LAB_1---Int8C/vquant.py eval            # what int8 costs
python3 LAB_1---Int8C/vquant.py table           # the C tables
bash LAB_1---Int8C/2.sim/run-voice.sh           # firmware on eduSOC = vquant.py, gain for gain
```

#### Results

**The composer:** the last 4 notes, each code a vector of 8 numbers, 32 ReLU units: 3310 weights to train; on the chip 4800 int8 weights (the vectors folded into the first layer, so it only adds 8 rows) and 62 int32 biases. On songs it has not seen: 2.50 bits a pitch and 1.56 a length; the Markov chain, on the same 183 songs, needs 2.54 and 1.58. A longer window or more layers guess worse: 183 songs are still too few. int8 costs nothing: 2.114 bits a pitch, as in float, on the songs it learned. On eduBOS5: about 46,500 clocks a note, where the Markov chain needs 700. Most of it is the output layer's 960 multiplies on RV32M; a note lasts 75 ms or more (8 million clocks), so the CPU still has time to spare. These clocks are the "before" of the MAC array (steps 3 and 4).

**The voice:** a note and its loudness in, the gains of lab 17's 32 partials out, every 4 ms. Off by, in dB, on the harmonics heard, on recordings it has not seen:

| Model | Clarinet (35 recordings) | Accordion (18) |
|---|---|---|
| one average spectrum, 32 numbers | 12.2 | 21.5 |
| a spectrum a semitone, a table | 8.6 (960 numbers) | 19.4 (1824) |
| network, 2 hidden layers of 16 | **6.0** (1024 weights) | 18.6 (752, one layer) |

The network is the clarinet's: 1664 int8 weights on the chip (the note's sines and cosines folded into a row a note) and one 129-byte table that turns each output into a gain. int8 costs 0.62 dB, with a scale for each output (per channel, as TFLite); one scale for a whole layer cost 2.3 dB. On eduBOS5: 30,627 clocks a frame, 0.28 ms of the 4 ms at 108 MHz.

### Where the bits go: rounding

Every shift, divide and narrowing throws bits away, and the model and the chip must throw away the same ones. A floor where the model rounds pulls each output down by half a step. The next layer adds those up, a logit moves, one draw goes the other way, and from that note on it is another tune. So each cut rounds to nearest, unless a bound needs a floor or a ceiling, and the twins check every cut bit for bit.

| Cut | Where | Bits | How | Why |
|---|---|---|---|---|
| hidden sums to int8 | [`quant.py`](LAB_1---Int8C/quant.py):77, [`composer.c`](../../4.sw/examples/composer.c):62; [`vquant.py`](LAB_1---Int8C/vquant.py):100, [`voice.c`](../../4.sw/examples/voice.c):41 | int32 >> 2, >> 5 | half up, then 0..127 | nearest; after ReLU, half up is half away from 0 |
| a sum to its output | `quant.py`:79, `composer.c`:70; `vquant.py`:101-102, `voice.c`:49, 57 | int32 x mul >> 16 | half up, clamped | nearest |
| the MAC's output stage | [`mac_array.sv`](../../2.rtl/1.lib/nn/mac_array.sv):373-376, [`mac_pkg.sv`](../../2.rtl/1.lib/nn/mac_pkg.sv):140 | 49 bits >>> shift | half up, `lo`..`hi` | the C's, wider: equal while the C's int32 holds (asserted) |
| `mul` into P | `mac_array.sv`:362 | 32 to 16 bits | cut | every scale is under 2^15 (asserted) |
| an output into X | `mac_array.sv`:170 | 32 to 8 bits | cut | `lo`..`hi` keep it in int8 |
| the FIR | [`fir_ring.c`](../../4.sw/examples/fir_ring.c):61-65, [`fir.py`](LAB_6---MacRing/fir.py):61 | int32 >> 8 | half up, int8 | as the MAC |
| a code's odds | `composer.c`:84, `quant.py`:87 | Q15 >> bits under the top | floor | under 1 of 32,768; step 7's proof sees it |
| the draw | `composer.c`:87 | 64 bits >> 32 | floor | a bound: below the total, so the walk ends |
| the Gumbel noise's entry | [`composer_gumbel.c`](../../4.sw/examples/composer_gumbel.c):185-198, [`gumbel.py`](LAB_7---GumbelDraw/gumbel.py):93-100 | u's top bits | cut | a bin; its entry is the bin's mean, rounded |
| 16 x logit + noise | `composer_gumbel.c`:205, [`mac_draw.sv`](../../2.rtl/1.lib/nn/mac_draw.sv):95 | 1/16 to 1/256 bits | exact | a shift left |
| TFLite Micro's requantize | [`fully_connected.cc`](LAB_5---TfliteOnMac/tflm/mac4/fully_connected.cc):113 | int32 x Q31 | half away from 0 | TFLite's own; LiteRT's twin runs the same |
| emlearn's float to a logit | [`composer_eml.c`](../../4.sw/examples/composer_eml.c):46, [`libs.py`](LAB_2---Libraries/libs.py):161 | float to int32 | half away from 0 | the ±0.5f |
| weights, on the PC | `quant.py`:45, `vquant.py`:46, 52 | float to int8 | half to even | nearest, once: the tables carry it |
| a layer's shift, on the PC | `quant.py`:61, `vquant.py`:74 | log2 | ceiling | a bound: the largest sum fits 127 |

C, RTL and Python agree on every row. What the rule costs, every cut of the network done three ways (Python, on all songs and every note and loudness):

| Every cut | Composer, bits a pitch | Voice, dB off the float |
|---|---|---|
| **half up** (ours) | **2.114** | **0.62** |
| half to even | 2.114 | 0.61 |
| floor | 2.119 | 0.98 |

Half to even, the tie rule without bias, gains 0.01 dB: not worth its logic in the MAC. A floor costs the voice 0.36 dB.

🐞 **A planted bug:** `BUGS=1 bash LAB_3---MacArray/2.sim/run-sim.sh` also builds the MAC with `ROUND_BUG=1`, an output stage that floors. The block bench catches it: 4,896 of 10,841 checks off, the first a 10 where the model wants 11.

### Rules, table or network?

Three ways to know a style: a musician writes rules (step 0a), a counter counts (0b), a learner trains (1). Steps 0b and 1 also solve the same two jobs both ways, so that choice can be measured, not guessed.

<p align="center">
  <img alt="Three ways to know a style. A musician writes rules (step 0a): knows that a phrase is an arch, the endings, the mode; on the chip 1814 bytes, 900 clocks a note; good at form and endings; fails at surprise, and each new style needs an expert; judged by its tunes and the ear. A counter counts (step 0b, the Markov chain): knows which note follows which two; 4616 bytes of counts, about 700 clocks a note; good at the songs' local taste; fails at the long form. A learner trains (step 1, the network): knows patterns over the last 4 notes; 4800 int8 weights, about 46,500 clocks a note; good at the smoothest guess; needs data, training and many clocks. Mix them: rules for the form, a table or a network for the notes in between" width="100%" src="0.doc/lab22-three-ways.png">
</p>

<table>
  <tr><th></th><th>📜 Rules</th><th>📋 Table</th><th>🧠 Network</th></tr>
  <tr><td>🧑‍🏫 <b>Knowledge from</b></td><td>a musician</td><td>counting the songs</td><td>training on the songs</td></tr>
  <tr><td>🎯 <b>What it is</b></td><td>a musician's knowledge, as code</td><td>a cell for each case seen, read back</td><td>weights that compute an answer for any input</td></tr>
  <tr><td>🎲 <b>Inputs</b></td><td>none: the rules decide, dice fill in</td><td>few, each from a short list (a pitch, a length)</td><td>many, or numbers on a scale (pitch, loudness)</td></tr>
  <tr><td>📈 <b>The answer changes</b></td><td>as the rules say</td><td>in jumps: the accordion's reed a note</td><td>smoothly: the clarinet over pitch and loudness</td></tr>
  <tr><td>🧩 <b>A case never seen</b></td><td>no cases: a rule covers every tune</td><td>an empty cell: no answer</td><td>filled in from its neighbours</td></tr>
  <tr><td>📚 <b>Data</b></td><td>none; an expert instead</td><td>works with little</td><td>needs enough to fill its weights, or it learns the examples by heart</td></tr>
  <tr><td>💾 <b>Size</b></td><td>a few rules: 1814 bytes</td><td>grows with every input: 4 notes back would be (22 × 8)<sup>4</sup>, 960 million cases</td><td>grows with its layers: 4 notes back in 4800 weights</td></tr>
  <tr><td>⏱️ <b>Clocks</b></td><td>a few decisions: 900 a note</td><td>a lookup: 700 a note</td><td>multiply-adds: 46,500 a note, until hardware helps (steps 3 to 5)</td></tr>
  <tr><td>💪 <b>Strong at</b></td><td>form: two lines, an arch, the final</td><td>the songs' local taste</td><td>the smoothest guess</td></tr>
  <tr><td>🕳️ <b>Weak at</b></td><td>surprise; each new style needs a new expert</td><td>the long form: 10 tunes in 100 end away from home</td><td>needs data, training and clocks</td></tr>
  <tr><td>⚖️ <b>Judged by</b></td><td>its tunes, and the ear: it gives no odds</td><td>bits a note, its tunes, the ear</td><td>bits a note, its tunes, the ear</td></tr>
</table>

💡 **Start with the table.** Take the network when the inputs are many or on a scale, the answer changes smoothly, or the table would be too big, and only when there is data enough to fill it. Keep the table anyway: it is the baseline the network must beat.

🔀 **Mix them.** Rules for the form (two lines, an arch, home at the end), a table or a network for the notes in between. Industry does the same: a song's plan from rules or templates, its notes from a model.

Measured here:

| Job | Table | Network | So |
|---|---|---|---|
| the composer, bits a pitch (183 songs) | 2.54, 700 clocks | 2.50, 46,500 clocks | the network, barely: 1.6 % fewer bits for 66 times the clocks |
| the clarinet's voice, dB off | 8.6 | **6.0** | the network: the timbre changes smoothly, and it fills in what the recordings leave out |
| the accordion's voice, dB off | 19.4 | 18.6 | a near tie: a reed a note, so the timbre jumps, and the table follows it as well; the network wins only with its pitch given as sines and cosines at several scales (Fourier features) |

### 2. emlearn and TFLite Micro

Why write our own C when libraries exist? Here the same two trained models run through a small library and through the industry's runtime, and we count what each one buys and what it costs.

- **[emlearn](https://github.com/emlearn/emlearn)** (MIT): one Python call writes the C for the layers, from the weights. It runs them in float: its fixed-point network code (`eml_net_fixedpoint.h`) is still an empty stub in 0.23.2. eduBOS5 has no FPU, so each float multiply and add is a call into libgcc, hundreds of clocks.
- **[TFLite Micro](https://github.com/tensorflow/tflite-micro)** (Apache-2.0, Google; now LiteRT for Microcontrollers): the int8 runtime industry ships, in C++. [LiteRT Torch](https://github.com/google-ai-edge/litert-torch) turns the PyTorch model into a `.tflite` file: int8, a scale for each output, calibrated on every input the chip can give. On the chip, an interpreter reads the file, plans the memory, then runs a kernel for each layer.

The libraries run the layers only. The rest is the same in all three: the note vectors in; the draw, or the gain table, out. So any difference comes from the library.

<div align="center">
  <img alt="Our C, a small library, the industry's runtime: the same trained composer, three ways onto eduBOS5, the bytes of IMEM to scale. Our int8 C (step 1): composer.pt through quant.py, our int8 recipe by hand, to tables and 30 lines of C: 7.0 KB, 5.0 of them weights; 43,423 clocks a note on the ISS, 46,473 on the RTL; 2.114 bits a pitch. emlearn, float: emlearn writes the C, float on a CPU without an FPU: 27.5 KB, 13.0 KB of weights, 7.2 KB of float maths, 4.7 KB of libm and libc; 1,537,790 clocks a note, 35 times ours; 2.115 bits a pitch. TFLite Micro, int8: LiteRT Torch makes composer.tflite, an interpreter reads it: 51.9 KB, 6.8 KB of weights, 25.9 KB of library, 16.6 KB of float maths; 131,579 clocks a note, 3 times ours; 2.115 bits a pitch. A line marks eduSOC's IMEM, 32 KB, the most the chip's block RAM can give: our C and emlearn fit, TFLite Micro does not" width="100%" src="0.doc/lab22-libraries.png">
</div>

#### Run it

[`libs.py`](LAB_2---Libraries/libs.py) makes the C headers and each library's twin in Python: emlearn's float sums in its order, and LiteRT's own interpreter with the reference kernels TFLite Micro also runs. The firmware: [`composer_eml.c`](../../4.sw/examples/composer_eml.c), [`voice_eml.c`](../../4.sw/examples/voice_eml.c), [`composer_tflm.c`](../../4.sw/examples/composer_tflm.c), [`voice_tflm.c`](../../4.sw/examples/voice_tflm.c); TFLite Micro behind four C functions in [`tflm_run.cc`](LAB_2---Libraries/tflm/tflm_run.cc).

```sh
python3 LAB_2---Libraries/libs.py c             # composer.pt, voice.pt: emlearn's C and the .tflite files, as C headers
python3 LAB_2---Libraries/libs.py eval          # bits a note and dB off: ours and both libraries
python3 LAB_2---Libraries/libs.py tune tflm 1   # what TFLite Micro composes from seed 1
bash LAB_2---Libraries/tflm/build.sh            # TFLite Micro at its pinned commit, fetched and built for RV32IM
bash LAB_2---Libraries/2.sim/run-libs.sh        # all eight programs: do they fit? on the ISS = their twins; clocks, bytes
python3 LAB_2---Libraries/aot/aot.py c          # the .tflite files compiled ahead: composer_aot_net.cc, voice_aot_net.cc
python3 LAB_2---Libraries/aot/aot.py check      # the compiled maths in NumPy = LiteRT's interpreter, 20,000 inputs a model
bash LAB_2---Libraries/2.sim/run-aot.sh         # both compiled programs on eduSOC = TFLite Micro's twin (Verilator: 2 minutes)
```

Both emlearn builds fit eduSOC's 32 KB of IMEM, but no eduSOC bench runs them: they fit, not run. TFLite Micro's do not fit; compiled ahead, they fit and run. [`iss-clocks.cpp`](LAB_2---Libraries/iss/iss-clocks.cpp) counts the clocks of all eight: the rv32 ISS of [CPU123 lab 11](../06.CPU123/LAB_11---ISS/README.md) with eduBOS5's timing, and as much memory as a program needs. On our own C it reads 7 to 8 % under the bench. [`sizes.py`](LAB_2---Libraries/sizes.py) sorts each program's bytes from its linker map.

#### Results

Every program gives the same notes and gains as its twin in Python, bit for bit. Bits a pitch on the 183 songs of [`libs-songs.txt`](LAB_2---Libraries/libs-songs.txt); dB off the float model over every note and loudness the voice knows.

<table>
  <tr><th></th><th>🛠️ Ours, int8 C</th><th>📦 emlearn, float</th><th>🏭 TFLite Micro, int8</th><th>⚙️ TFLite Micro, compiled ahead</th></tr>
  <tr><td>⏱️ <b>Clocks a note</b>, composer</td><td>43,423 (bench: 46,473)</td><td>1,537,790</td><td>131,579</td><td>127,453 (bench: 136,833)</td></tr>
  <tr><td>⏱️ <b>Clocks a frame</b>, voice</td><td>28,131 (bench: 30,627)</td><td>504,710: over the 432,000 of a 4 ms frame</td><td>61,241</td><td>55,721 (bench: 58,971)</td></tr>
  <tr><td>💾 <b>IMEM</b>, composer</td><td>7.0 KB ✅</td><td>27.5 KB ✅ fits, not run</td><td>51.9 KB: 20,336 too many ❌</td><td>6.2 KB ✅ runs on eduSOC</td></tr>
  <tr><td>💾 <b>IMEM</b>, voice</td><td>3.9 KB ✅</td><td>20.8 KB ✅ fits, not run</td><td>50.7 KB: 19,128 too many ❌</td><td>4.5 KB ✅ runs on eduSOC</td></tr>
  <tr><td>🗃️ <b>DMEM</b>, without the stack</td><td>216 B</td><td>1,172 B</td><td>2,228 B: a 2 KB arena, 1,180 B of it used</td><td>100 B: a 96-byte arena, planned by <code>aot.py</code></td></tr>
  <tr><td>🎯 <b>Bits a pitch</b>, composer</td><td>2.114</td><td>2.115</td><td>2.115</td><td>2.115: the same notes</td></tr>
  <tr><td>🎯 <b>dB off the float</b>, voice</td><td>0.62</td><td>0.30</td><td>1.83</td><td>1.83: the same gains</td></tr>
  <tr><td>✍️ <b>You write</b></td><td>the int8 recipe, 490 lines of Python; 30 lines of C a network</td><td>15 lines of Python; 15 of C a network</td><td>20 lines of Python, 40 of C++, a build script; 15 of C a network</td><td>nothing more: <code>aot.py</code> reads the same <code>.tflite</code> file; 15 of C a network</td></tr>
</table>

**Where the bytes go:**
- **Weights:** a float takes 4 bytes, so emlearn's composer carries 13.0 KB of weights where ours needs 5.0. The `.tflite` file holds 3 KB of int8 weights in 6.5 KB: names, shapes and scales come with them.
- **The library:** emlearn's is 1.3 KB of C. TFLite Micro's interpreter is 25.9 KB before the first weight.
- **Float maths:** without an FPU, libgcc does it in software: 7.2 KB for emlearn. TFLite Micro needs 16.6 KB: at start-up it works out its integer multipliers from the float scales, in double.
- **libm and libc:** emlearn's layer code links `expf`, `logf` and `tanhf` for activations these networks never use: 4.7 KB.

**Where the clocks go:**
- **emlearn:** each float multiply and add is a libgcc call. The voice takes 4.7 ms a frame, over its 4 ms: it could not keep up.
- **TFLite Micro:** int8 as ours, but 3 times the clocks. It sees a plain 64 x 32 layer; ours knows the inputs are note vectors and adds 8 rows instead (step 1). Each layer also goes through the interpreter.

**What int8 costs:** nothing for the composer, in any of the three. The voice: float is best, 0.30 dB, only from rounding its output to 1/8 steps. Ours costs 0.62 dB. TFLite's 1.83 dB come from its generic recipe: 8-bit inputs and one scale for each layer's activations. Ours keeps each note's sines and cosines folded into a row, and sizes its scales on every input the chip can give.

**What it takes to run them on eduSOC:** eduSOC's IMEM is 32 KB, 16 of the GW2AR-18's 46 block RAMs (eduSOC uses 31). That fits both emlearn programs, though the float voice could not keep its 4 ms frame. TFLite Micro needs 64 KB: 47 block RAMs of 46, so it does not fit at all. It needs code in the SDRAM, which means an instruction cache in front of it, or a microcontroller with flash for the code. Or no interpreter at all: the model compiled ahead, below.

#### What TFLite Micro was built for

TinyML's home is a microcontroller, not a CPU in an FPGA. Its code sits in flash, so a 45 KB interpreter is small change. eduSOC keeps all its code in block RAM, 32 KB of it, and there the interpreter alone does not fit.

<div align="center">
  <img alt="What TFLite Micro was built for. 1. A TinyML microcontroller, the nRF52840 of the Arduino Nano 33 BLE Sense: a Cortex-M4F at 64 MHz with an FPU and DSP instructions; 1 MB of flash, the code runs from it behind a small cache; 256 KB of SRAM; Arm's CMSIS-NN kernels. TFLite Micro's composer, 51.9 KB, is about 5 percent of its flash. 2. eduSOC: eduBOS5, RV32IM at 108 MHz, a multiplier, no FPU, no SIMD; IMEM 32 KB of block RAM, 16 of the chip's 46 blocks; DMEM 4 KB, the 8 MB SDRAM holds data, not code; our own kernels on our MAC. The same composer is 20 KB too many for its IMEM. 3. Compiled ahead with aot.py: the same model, TFLite Micro's own kernel, no interpreter. Of TFLite Micro's 51.9 KB, the interpreter is 45 KB and the net the small part; compiled ahead, 6.2 KB, the weights as const arrays and a 96-byte arena: it fits and runs on eduSOC. The interpreter is what costs the bytes; the maths itself is small" width="100%" src="0.doc/lab22-tinyml.png">
</div>

| | 🔌 A TinyML microcontroller | 🧱 eduSOC |
|---|---|---|
| 💾 **Code** | in flash, 256 KB to 2 MB, run in place | in block RAM, 32 KB: 16 of the chip's 46 blocks |
| ⚡ **In front of the code** | a cache or a flash accelerator (ST's ART), as flash is slow | nothing: block RAM answers every clock |
| 🗃️ **RAM** | SRAM, 64 to 512 KB | DMEM, 4 KB; SDRAM for data only |
| 🧮 **Maths help** | an FPU; DSP or SIMD instructions: Arm's DSP and Helium, RISC-V's P and V | RV32IM: a multiplier, no FPU, no SIMD; our MAC (steps 3 to 5) |
| ⏱️ **Clock** | 64 to 480 MHz | 108 MHz |
| 🏎️ **Fast kernels** | the vendor's: Arm's CMSIS-NN, Espressif's ESP-NN | ours (step 5) |
| 🏭 **A 45 KB interpreter** | fine: 4 % of 1 MB, and models can change without a new build | does not fit: more than all of IMEM |

Two boards TFLite Micro runs on:
- **[Arduino Nano 33 BLE Sense](https://docs.arduino.cc/hardware/nano-33-ble-sense/)**: Nordic's [nRF52840](https://www.nordicsemi.com/Products/nRF52840), a Cortex-M4F at 64 MHz, 1 MB of flash, 256 KB of RAM: one of the boards of TFLite Micro's own examples.
- **[ESP32-S3](https://www.espressif.com/en/products/socs/esp32-s3)** (Espressif): two Xtensa LX7 cores at 240 MHz, 512 KB of SRAM, code in external flash through a cache, vector instructions for neural networks (ESP-NN).

#### Compiled ahead, with no interpreter

On the chip, TFLite Micro's interpreter reads the `.tflite` file, finds the layers, works out each output's integer multiplier from the float scales (in double, hence its 16.6 KB of float maths), plans the arena, then runs a kernel for each layer. All but the last is the same every time. So [`aot.py`](LAB_2---Libraries/aot/aot.py) does it once, on the PC:
- **reads** the `.tflite` flatbuffer, with LiteRT's own schema (`ai_edge_litert.schema_py_generated`): no new package;
- **works out** each output's multiplier and shift as TFLite Micro's `QuantizeMultiplier()` does, the ReLU as a clamp, and a fixed offset for each tensor in a 96-byte arena (76 for the voice);
- **writes** C++ ([`composer_aot_net.cc`](../../4.sw/examples/composer_aot_net.cc), [`voice_aot_net.cc`](../../4.sw/examples/voice_aot_net.cc)): the weights as const arrays, and one call a layer to TFLite Micro's own reference kernel, `FullyConnectedPerChannel()`;
- **checks** its maths in NumPy against LiteRT's interpreter, 20,000 random inputs a model: no output differs.

The firmware, [`composer_aot.c`](../../4.sw/examples/composer_aot.c) and [`voice_aot.c`](../../4.sw/examples/voice_aot.c), is step 2's with four calls swapped. `AOT_KERNEL=mac4` puts the dot products on step 4's `mac4`, with step 5's kernel sums worked out by `aot.py` too.

**Why our own generator.** The tools that exist:
- **microTVM** (Apache TVM's AOT executor and C runtime): it needs TVM's old Relay flow, last in 0.18; pip offers Python 3.14 only TVM 0.25 and up, without it.
- **tflite2c-style generators, TinyEngine** (MIT, a research compiler for Arm): not on PyPI, not maintained, Arm only.
- **LiteRT's own `aot`** (in `ai_edge_litert`): compiles for phone NPUs, not microcontrollers.

Our models have one layer type, so a generator is about 370 lines of Python, and each line is a lesson. It calls TFLite Micro's own kernel, so its outputs are TFLite Micro's, bit for bit.

**Results**, on the ISS and on eduSOC ([`run-aot.sh`](LAB_2---Libraries/2.sim/run-aot.sh): the tune and all 21 frames as `libs.py`'s TFLite twin, note for note and gain for gain):

| | ⏱️ A note, composer | ⏱️ A frame, voice | 💾 IMEM, composer and voice | 🗃️ DMEM |
|---|---|---|---|---|
| 🏭 TFLite Micro, with its interpreter | 131,579 | 61,241 | 51.9 and 50.7 KB ❌ | 2,228 B |
| ⚙️ **compiled ahead**, its reference kernel | **127,453** (bench: 136,833) | **55,721** (bench: 58,971: 14 % of a 4 ms frame) | **6.2 and 4.5 KB ✅** | **100 and 76 B** |
| ⚙️⚡ compiled ahead, on `mac4` (step 4's chip, on the ISS) | 39,748 | 24,148 | 5.8 and 4.1 KB | 100 and 76 B |
| 🛠️ ours, int8 C (step 1) | 43,423 | 28,131 | 7.0 and 3.9 KB | 216 and 48 B |

**The interpreter is what costs the bytes; the maths itself is small.** Compiled ahead, the composer is 45.7 KB smaller and needs no float maths at all. The clocks barely change: they were in the kernel all along, and the kernel is the same. The rest of the gap to our C is the model, not the runtime: TFLite sees a plain 64 x 32 first layer, 2,048 MACs, where ours adds 8 rows (step 1).

<table>
  <tr><th></th><th>🛠️ Your own C</th><th>📦 A small library</th><th>🏭 The industry's runtime</th><th>⚙️ The runtime's model, compiled ahead</th></tr>
  <tr><td>✅ <b>Take it when</b></td><td>the model is small and fixed, and memory and clocks are tight</td><td>you want a model running today, on a chip with an FPU and room</td><td>models change, grow or come from others; the chip vendor ships fast kernels (step 5)</td><td>the model comes as a <code>.tflite</code> file, but the chip has no room for the interpreter</td></tr>
  <tr><td>🎁 <b>It buys you</b></td><td>every byte and clock: you know the model, so you can fold, skip and size</td><td>the C written for you, in seconds</td><td>one file format, many layer types, a team that maintains it</td><td>the runtime's file and kernels, bit for bit, without its 45 KB</td></tr>
  <tr><td>💸 <b>It costs you</b></td><td>a recipe to write (scales, shifts), and a twin to check it</td><td>float everywhere: slow without an FPU, 4 bytes a weight</td><td>45 KB before your model, and generic code</td><td>a new build for each new model; a generator that knows each layer type you use</td></tr>
</table>

💡 **How to choose:** start with a library, to learn what the model needs. Write your own when the chip says no. Here it said no twice: TFLite Micro does not fit 32 KB, and emlearn fits but is too slow for the voice. Between the two: keep the runtime's model and kernels, and compile away the interpreter. It fits in 6.2 KB; its clocks are the kernel's, so a faster kernel (step 5) is what speeds it up.

### 3. MAC array, through the CSR

Step 1 spends almost all of a note's clocks in one line of C: a weight times an input, added to a sum. That is a **MAC**, multiply and accumulate. Here the line moves into hardware: N MACs side by side, next to eduBOS5 on its bus, at page 6.

**Why the dot product takes the clocks.** The composer's output layer alone is 960 multiply-adds a note. On eduBOS5 each one is two loads, a multiply and an add: about 33 clocks, as the CPU does one thing at a time. On the ISS, 89 % of step 1's clocks go to the two layers' sums. The MAC array does N of them a clock.

<div align="center">
  <img alt="The MAC array: the dot product in hardware. 1. One layer, a chunk a clock, N = 8: eduBOS5 loads W, the weights in block RAM, once, and puts each note's 16 inputs into X, 8 byte lanes of LUT RAM; 8 multipliers, an adder tree, the row's sum in int32, times mul plus bias, shifted right and rounded, clamped (ReLU, or plus or minus 64 for the voice); out to R, int32, which the CPU reads, or back into X as int8 for the next layer. A layer takes rows times chunks plus 9 clocks. 2. Where a note's clocks go: step 1, 46,473, most of them dot products; step 3, 5,060, of which the MAC is busy 630: 9.2 times faster; the rest is the CPU, the draw and the bytes in and out, the floor now. The voice: 30,627 a frame, now 1,446, 21 times. 3. How many lanes: 4, 8, 16, 32 lanes; clocks a note 5,672, 5,060, 4,770, 4,609; DSP blocks, block RAMs and LUTs grow with N" width="100%" src="0.doc/lab22-mac-array.png">
</div>

**The design** ([`mac_array.sv`](../../2.rtl/1.lib/nn/mac_array.sv), its types in [`mac_pkg.sv`](../../2.rtl/1.lib/nn/mac_pkg.sv)):
- **W**, the weights: 8 KB of block RAM, N/4 blocks side by side, so it gives N bytes a clock. The CPU writes them once, at start-up.
- **X**, the inputs: 160 bytes in N lanes of LUT RAM, N bytes a clock. A layer can write its outputs back into X, as int8: the next layer's inputs, with no trip through the CPU.
- **N multipliers and an adder tree** ([`mac_dot.sv`](../../2.rtl/1.lib/nn/mac_dot.sv)): one chunk, N weights times N inputs, a clock. Gowin puts two 8-bit products and their sum in each DSP block.
- **The output stage**: the row's int32 sum, times `mul`, plus `bias` (from P, 64 entries), shifted right and rounded, then clamped to `lo`..`hi`. This is step 1's C, rounding included: half rounds up, as in the C, so the bits match. ReLU is a clamp at 0.
- **R**: 64 int32 outputs for the CPU: the composer's logits, the voice's steps.

A layer of `rows` outputs and `cols` inputs takes rows x ceil(cols/N) clocks, and 9 more to fill and empty the pipeline. The bus waits while a layer runs: the CPU's next access stalls until it is done, so the driver has no loop that polls a busy bit.

**The registers** ([`mac.rdl`](LAB_3---MacArray/1.gowin/src/mac.rdl), PeakRDL), at 0x6000_0000; W, P, X and R are windows above them:

| Register | Fields |
|---|---|
| `ctrl` | `start`, `clear` (the clock counter) |
| `status` | `busy`, `lanes_log2`: N, so one firmware runs on any N |
| `w_base`, `shape` | the layer's first chunk in W; `rows`, `chunks` |
| `x_io`, `post` | `x_in`, `x_out`, `to_x`; `p_base`, `shift` |
| `lo`, `hi`, `clocks` | the clamp; the clocks busy since `clear` |

The driver, [`mac.h`](../../4.sw/drivers/mac.h), is a few lines a function: `mac_load_row()` and `mac_load_post()` once, then `mac_dense()` for each layer, `mac_out()` for each output.

**One source for RTL and firmware.** PeakRDL makes the register file and the firmware's header from the same `mac.rdl`, so a field cannot move in one and not the other. The header also maps the whole page: W, P, X and R, their sizes and places read from `mac_pkg.sv` by [`mac-map.sh`](LAB_3---MacArray/1.gowin/mac-map.sh), as eduSOC's map takes its own from `soc_pkg.sv`. So the driver has no address written by hand. Step 6's registers come the same way ([`mac6.rdl`](LAB_6---MacRing/1.gowin/src/mac6.rdl)); step 7's page adds the drawn row ([`mac7.rdl`](LAB_7---GumbelDraw/1.gowin/src/mac7.rdl)).

**What the CPU still does:**
- **The composer** ([`composer_mac.c`](../../4.sw/examples/composer_mac.c)): writes the window into X (a 1 at each of the 8 codes, as a one-hot dense layer of 120 inputs), starts the two layers, reads 30 logits, and draws the next note. The MAC multiplies 112 zeros of 120 in the first layer: still faster than the CPU's 8 lookups.
- **The voice** ([`voice_mac.c`](../../4.sw/examples/voice_mac.c)): 3 bytes into X, three layers, 32 steps out, each turned into a gain by step 1's table.

#### Run it

```sh
bash LAB_3---MacArray/1.gowin/make-csr.sh    # mac.rdl to the registers' RTL, the page's C header
bash LAB_3---MacArray/2.sim/run-sim.sh       # the block bench, then the chip with both programs, for N = 4, 8, 16, 32
bash LAB_3---MacArray/1.gowin/run-gowin.sh   # the bitstream, N = 8 (Gowin EDA; prep in WSL, then gw_sh)
```

[`run-sim.sh`](LAB_3---MacArray/2.sim/run-sim.sh) runs two benches:
1. [`tb_mac.sv`](LAB_3---MacArray/2.sim/tb_mac.sv): the array on its bus, against a model in the bench: about 370 random layers, a quarter of them chained through X, every output and its clocks; in JanusHDL (`--strict --xprop merge`, and portable in 5 process orders) and in Verilator for each N.
2. [`tb_lab_22_3.sv`](LAB_3---MacArray/2.sim/tb_lab_22_3.sv): the chip ([`lab_22_3.sv`](LAB_3---MacArray/1.gowin/src/lab_22_3.sv), eduSOC with the array) in Verilator, with both programs. Each first checks every MAC output against step 1's C, on the CPU; then the bench checks their tunes and gains against `quant.py` and `vquant.py`.

#### Results

Bit for bit as step 1: the same 4 tunes, note for note, and the same gains, at every N. Clocks from the chip bench; resources from Gowin EDA, the array only.

<table>
  <tr><th>Lanes N</th><th>⏱️ Clocks a note, composer</th><th>⏱️ Clocks a frame, voice</th><th>🧮 DSP blocks (of 24)</th><th>🗃️ Block RAMs (of 46)</th><th>🔲 LUTs and ALUs</th><th>⚡ Fmax, 108 MHz needed</th></tr>
  <tr><td>step 1, the CPU</td><td>46,473</td><td>30,627</td><td>0</td><td>0</td><td>0</td><td></td></tr>
  <tr><td>4</td><td>5,672: 8.2x (the MAC 1,243)</td><td>1,654: 18.5x</td><td>3</td><td>4</td><td>1,186</td><td>113.8 MHz</td></tr>
  <tr><td><b>8</b></td><td><b>5,060: 9.2x</b> (the MAC 630)</td><td><b>1,446: 21x</b></td><td><b>5</b></td><td><b>4</b></td><td><b>1,268</b></td><td>108.9 MHz</td></tr>
  <tr><td>16</td><td>4,770: 9.7x (the MAC 340)</td><td>1,360: 22.5x</td><td>9</td><td>4</td><td>1,330</td><td>109.4 MHz</td></tr>
  <tr><td>32</td><td>4,609: 10.1x (the MAC 179)</td><td>1,328: 23.1x</td><td>17: all but the last</td><td>8</td><td>1,656</td><td>108.1 MHz</td></tr>
</table>

The MAC's own resources, from Gowin's synthesis report; besides these, 104 to 144 LUT RAMs hold X, P and R. The DSP blocks grow as N/2 + 1: two products and their sum a block, one more for `mul`. The fmax is eduSOC's: at N = 8 none of the 25 slowest paths is in the MAC. The output stage is two clocks, the add and the shift, for that reason: in one clock it set the chip's fmax and missed 108 MHz at N = 16.

**Where the clocks go now.** At N = 8 the MAC is busy 630 clocks of a note's 5,060. The other 4,430 are the CPU's: the draw alone is about 3,100, and the bytes in and out the rest. Twice the lanes save only half of 630, so N = 32 is 10 % faster than N = 8 and takes 3 times the DSP blocks. This is *Amdahl's law*: speeding up one part never makes the whole faster than the parts you left alone.

**What it costs:** at N = 8, 5 of the chip's 24 DSP blocks, 4 of its 46 block RAMs (eduSOC already uses 31) and about 1,270 LUTs and ALUs. The weights load once, in 2.5 ms at start-up (273,667 clocks). The programs grow, as each carries step 1's C for its test: 8.6 KB and 5.3 KB of IMEM.

💡 **How to choose N:** count the clocks the CPU keeps for itself first. Here that is 4,430 a note: past N = 8 the MAC is a small part of the note, and each doubling buys less than it costs. N = 8 is the knee. N = 32 would also take all but one of the chip's DSP blocks, and step 4 needs some. A note lasts 8 million clocks, so even N = 4 leaves the CPU 99.9 % free; more lanes pay when the network grows, not here.

### 4. The same MAC as an instruction

eduBOS5 gets an option, a `custom-0` instruction: 4 int8 products added to a register, inside the core, no bus. [CFU Playground](https://github.com/google/CFU-Playground) does this for VexRiscv; here it is eduBOS5's own. Without the option the core halts on `custom-0`, as on any unknown opcode. So this step also shows how a CPU is extended: the decoder, the stall, and what riscv-formal must be told about an opcode the ISA does not define.

<div align="center">
  <img alt="The MAC as an instruction: mac4. 1. One mac4, clock by clock, in eduBOS5's 3-state core: FETCH, WAIT4REGS reads rs1 and rs2, EXECUTE 1 loads them, EXECUTE 2 to 4 hold the request while the unit works: 6 clocks, where an add takes 3. eduBOS5 loads 4 weights and 4 inputs with two lw, then mac4 rd, rs1, rs2: 4 multipliers, one sum, acc plus the sum (mac4z: acc equals the sum), acc into rd. The unit keeps acc itself; no bus, no memory of its own. 2. The output layer, 960 MACs: step 1's C 34,010 clocks, mac4 7,784, 4.4 times faster, the MAC array 775, 44 times. A note: step 1 46,473, step 4 19,899, step 3 5,060; the voice: 30,627, 10,233, 1,446. 3. Why the array wins here: mac4 does 4 MACs a step from 2 registers, with 2 loads and a loop around it, about 30 clocks; the array 8 a clock from its own memories. mac4 costs 2 DSP blocks, no block RAM, 168 LUTs; the array 5, 4 and 1,268" width="100%" src="0.doc/lab22-mac-instruction.png">
</div>

**The instructions** (R-type, opcode `custom-0`, `funct7` = 0):

| `funct3` | Name | Does |
|---|---|---|
| 0 | `mac4 rd, rs1, rs2` | acc += the 4 int8 products of `rs1` and `rs2`; `rd` = acc |
| 1 | `mac4z rd, rs1, rs2` | acc = the 4 products: the first word of a row |
| any other | | `rd` = acc, unchanged |

GCC needs no patch: `.insn r CUSTOM_0, 0, 0, rd, rs1, rs2` writes any R-type word. The driver, [`mac_cfu.h`](../../4.sw/drivers/mac_cfu.h), wraps it in `mac4()`, `mac4z()` and `mac_row()`, a dot product of word-aligned int8 rows.

**The core** ([`edubos5.sv`](../../2.rtl/2.eduBOS5/edubos5.sv), `PLUS_CFU=1`; [the core's README](../../2.rtl/2.eduBOS5/README.md#plus_cfu-custom-instructions)):
- **Decode:** `custom-0` sets a decode bit, `CFU`, where it set `SYSTEM` (the halt) before.
- **The port:** `cfu_req` carries `funct7`, `funct3`, `rs1` and `rs2`, from flops only, from the 2nd clock of `EXECUTE`. The core holds it, and stays in `EXECUTE`, until `cfu_rsp.rdy`. So any unit fits, however many clocks it takes.
- **The answer** goes to `rd` the way a load's word does. The write-back mux gets no new input.
- **Hazards:** none. The core runs one instruction at a time, so `rd` is written before the next one reads it.

**The unit** ([`mac_cfu.sv`](../../2.rtl/1.lib/nn/mac_cfu.sv)) is step 3's `mac_dot` with N = 4, and an accumulator. The accumulator lives in the unit: a third read port on the register file would cost more. It answers 2 clocks after the request: the products, then their sum.

**What the CPU still does.** The C is step 1's ([`composer_cfu.c`](../../4.sw/examples/composer_cfu.c), [`voice_cfu.c`](../../4.sw/examples/voice_cfu.c)), with the dot products on `mac_row()`. The composer's first layer stays C: it adds 8 rows of weights, one per code, and has no products to speed up.

#### Run it

```sh
bash LAB_4---MacInstruction/2.sim/run-sim.sh       # the unit's bench, then the chip with both programs
bash LAB_4---MacInstruction/1.gowin/run-gowin.sh   # the bitstream (Gowin EDA; prep in WSL, then gw_sh)
```

[`run-sim.sh`](LAB_4---MacInstruction/2.sim/run-sim.sh) runs two benches:
1. [`tb_mac_cfu.sv`](LAB_4---MacInstruction/2.sim/tb_mac_cfu.sv): the unit alone, 2,000 random requests against a model, every answer and its clocks; in JanusHDL (`--strict --xprop merge`) and Verilator.
2. [`tb_lab_22_4.sv`](LAB_4---MacInstruction/2.sim/tb_lab_22_4.sv): the chip ([`lab_22_4.sv`](LAB_4---MacInstruction/1.gowin/src/lab_22_4.sv), eduSOC with the unit) in Verilator. Each program first checks every `mac4` against step 1's C; then the bench checks the tunes and gains against `quant.py` and `vquant.py`.

#### Results

Bit for bit as step 1: the same 4 tunes, note for note, and the same gains. Clocks from the chip bench; resources from Gowin EDA, for what each step adds to eduSOC.

<table>
  <tr><th></th><th>⏱️ The output layer, 960 MACs</th><th>⏱️ A note, composer</th><th>⏱️ A frame, voice</th><th>🧮 DSP blocks</th><th>🗃️ Block RAMs</th><th>🔲 LUTs and ALUs</th></tr>
  <tr><td>🛠️ step 1, the CPU</td><td>34,010</td><td>46,473</td><td>30,627</td><td>0</td><td>0</td><td>0</td></tr>
  <tr><td>⚡ <b>step 4, <code>mac4</code></b></td><td><b>7,784: 4.4x</b></td><td><b>19,899: 2.3x</b></td><td><b>10,233: 3.0x</b></td><td><b>2</b></td><td><b>0</b></td><td><b>168</b></td></tr>
  <tr><td>🔌 step 3, the MAC array, N = 8</td><td>775: 44x</td><td>5,060: 9.2x</td><td>1,446: 21x</td><td>5</td><td>4</td><td>1,268</td></tr>
</table>

The 168 LUTs and ALUs: 105 in the unit, 63 more in the core (decode, the stall, the request). No LUT RAM, where the array takes 112. The array's output layer is measured from its start to the last logit read back. eduSOC still meets 108 MHz: 116.7 MHz.

**Where the clocks go.** A `mac4` takes 6 clocks. The two loads that feed it, and the loop around it, take about 24 more. So the instruction makes 4 MACs cost 30 clocks, where the CPU spent about 140. The array has its own memories: it reads 8 weights and 8 inputs a clock, with no instruction at all.

<table>
  <tr><th></th><th>⚡ An instruction</th><th>🔌 A coprocessor</th></tr>
  <tr><td>✅ <b>Take it when</b></td><td>the data is already in the CPU's memory, the loops vary, and the chip is small</td><td>the same big layers run again and again, and the data can stay in the block</td></tr>
  <tr><td>🎁 <b>It buys you</b></td><td>any C loop on any data, no copies; 2 DSP blocks and 168 LUTs</td><td>the memories' speed: 8 MACs a clock, the CPU free meanwhile</td></tr>
  <tr><td>💸 <b>It costs you</b></td><td>the loads around every step: the CPU still moves each byte</td><td>a copy in and out, a driver, registers; 7 times the LUTs</td></tr>
</table>

💡 **How to choose:** count the bytes, not the multiplies. An instruction gets 8 bytes a step, from two registers, and each costs a load. Here that caps it at 4.4x. A coprocessor with its own memories is not capped that way. Industry has both: Arm's dot-product instructions in the CPU, an NPU beside it for the big layers.

### 5. TFLite Micro on our MAC

Chip vendors do not rewrite TFLite Micro; they replace a few of its kernels with their own, in a folder of optimized kernels the build picks: Arm's CMSIS-NN and Cadence's Xtensa work this way. Here the kernel is `FullyConnected`, and ours runs on step 4's `mac4`. The model, the interpreter and the outputs stay the same, bit for bit; only the clocks change.

<div align="center">
  <img alt="TFLite Micro on our MAC. 1. One file swapped, as chip vendors do: the model, composer.tflite, int8, goes through TFLite Micro's interpreter, as it comes, to the op resolver's FULLY_CONNECTED; the reference kernel, C loops for any type, is replaced by ours on mac4, int8 only, with build.sh KERNELS=mac4, as CMSIS-NN and Xtensa do. 2. The same sum, regrouped: TFLite's input has a zero point, so acc is bias plus the sum of w times x plus in_off; bias plus in_off times the sum of w is worked out once, in Prepare, as the weights are constants; the sum of w times x runs on mac4, 4 at a time; then the scale, the zero point and the clamp, as the reference does. 3. Clocks on the ISS: a note, TFLite Micro 131,579, with our kernel 53,613, our C 43,423, our C on mac4 19,789; a frame, 61,241, 32,534, 28,131, 10,041" width="100%" src="0.doc/lab22-tflm-mac.png">
</div>

**The kernel** ([`fully_connected.cc`](LAB_5---TfliteOnMac/tflm/mac4/fully_connected.cc), 130 lines, ours) does what the reference does, regrouped. TFLite's int8 inputs carry a zero point, so each sum is `bias + Σ w · (x + in_off)`. That is `(bias + in_off · Σ w) + Σ w · x`. The bracket holds only constants: `Prepare` works it out once per row, as CMSIS-NN does (its "kernel sums"). What is left for each input is a plain int8 dot product, which `mac_row()` runs 4 at a time. Then the scale, the zero point and the clamp, with TFLite's own `MultiplyByQuantizedMultiplier()`.

**The build** ([`tflm/build.sh`](LAB_2---Libraries/tflm/build.sh) of step 2): `KERNELS=<folder>` compiles that folder's `.cc` files in place of the reference kernels of the same name, into `build/libtflm_<folder>.a`. `make TFLM_LIB=libtflm_mac4` links step 2's programs with it. No line of TFLite Micro is edited.

**On the ISS.** The programs still need 45 KB of IMEM, so they run on step 2's ISS, which now also runs `mac4` in 6 clocks, as eduSOC does ([`iss-clocks.cpp`](LAB_2---Libraries/iss/iss-clocks.cpp)). On step 4's programs it reads 0.6 to 1.9 % under the chip bench.

#### Run it

```sh
bash LAB_5---TfliteOnMac/2.sim/run-tflm.sh   # TFLite Micro twice, both programs with each, on the ISS
```

[`run-tflm.sh`](LAB_5---TfliteOnMac/2.sim/run-tflm.sh) builds TFLite Micro as it comes and with our kernel, links step 2's [`composer_tflm.c`](../../4.sw/examples/composer_tflm.c) and [`voice_tflm.c`](../../4.sw/examples/voice_tflm.c) with each, and builds step 2's compiled-ahead programs with `AOT_KERNEL=mac4`; it runs all six on the ISS. Each tune and each frame of gains must match `libs.py`'s twin of the model.

#### Results

Bit for bit as TFLite Micro's reference kernel: the same tune, note for note, and the same gains. Clocks from the ISS. No new hardware: step 4's unit, 2 DSP blocks and 168 LUTs.

<table>
  <tr><th></th><th>⏱️ A note, composer</th><th>⏱️ A frame, voice</th><th>💾 Code</th></tr>
  <tr><td>🏭 TFLite Micro, reference kernel</td><td>131,579</td><td>61,241</td><td>51.9 KB</td></tr>
  <tr><td>🏭⚡ <b>TFLite Micro, our kernel</b></td><td><b>53,613: 2.5x</b></td><td><b>32,534: 1.9x</b></td><td><b>45.0 KB</b></td></tr>
  <tr><td>⚙️⚡ TFLite Micro's model compiled ahead (step 2), on <code>mac4</code></td><td>39,748: 3.3x</td><td>24,148: 2.5x</td><td>5.8 KB</td></tr>
  <tr><td>🛠️⚡ our C on <code>mac4</code> (step 4)</td><td>19,789</td><td>10,041</td><td>7.8 KB</td></tr>
</table>

**Where the clocks go.** The kernel is 7 KB smaller than the reference: int8 only, where the reference carries every type. It is still 2.7 times our own C on the same instruction. TFLite sees the composer's first layer as a plain 64 x 32 layer, 2,048 MACs; our C knows its inputs are note vectors and adds 8 rows of 32 instead (step 1). And each layer goes through the interpreter: compiled ahead, with the same sums on `mac4`, a note takes 13,865 clocks less.

💡 **How to choose:** a runtime buys you any model, from anyone, with no C to write. Its speed comes from its kernels, so that is where a chip vendor works: one file per layer type, and the rest stays the industry's. Write your own network code only when, as here, the chip has no room for the runtime.

### One circuit, three names

Slide a window over a stream and take a dot product at each step: y[n] = Σ h[k] · x[n − k]. That is all the MAC array does. What the circuit *is* depends only on where the coefficients h come from:

| It is called | h comes from | It is for | Where in eduBOS5 |
|---|---|---|---|
| 🎚️ an FIR filter | a design: low-pass, band-pass, an echo | shaping a signal | the filters of [lab 16](../16.soundmath-minus/README.md) |
| 🔍 a correlator, or matched filter | the pulse we look for, reversed (and conjugated, if complex) | finding a known pulse in noise: the best detector there is when the noise is white | radar: finding the echo of a pulse |
| 🧠 a 1D convolution layer | training: many filters, learned from data, then a bias and ReLU | finding patterns no one designed | ML on sound, as here |

One trap and one surprise:
- The math books flip h for a convolution and do not for a correlation. PyTorch's `Conv1d` does not flip: it computes a correlation. So a matched filter and a trained convolution layer are literally the same operation.
- A convolution layer trained to find a pulse can learn the pulse itself as its filter: a network can rediscover the matched filter.

So one block, built once, serves all three. Step 6 makes the MAC array that block: its inputs X become a ring, with one new sample a step.

### 6. The MAC's inputs as a ring

Step 3's MAC array runs a layer on inputs the CPU wrote into X. A filter needs the same dot product again for every new sample, on a window that slides by one. Copying the window each time would cost more than the MACs. So X becomes a ring: one sample in, one dot product out. This is the block of "One circuit, three names" above.

<div align="center">
  <img alt="X as a ring: one sample in, one dot product out. 1. The ring: X's first 64 bytes, a push a sample. The head points at the next sample's byte; the window is the newest chunks times N samples, oldest first, and wraps past byte 63. The taps go into W backwards, c[31] first, so the first weight meets the oldest sample. A push is one register write, then one read of R. 2. Any start, every lane busy: X is N memories, a lane each. A window from byte 3: lanes 0 to 2 read the next row (bytes 8 to 10), lanes 3 to 7 bytes 3 to 7; a rotation by 3 puts bytes 3 to 10 in order, into step 3's products and adder tree, as is. 3. Clocks a sample, 32 taps on a clarinet's A4: the CPU 1,337, the MAC 42, 32 times fewer, bit for bit as NumPy's filter; the MAC is busy 13 of them" width="100%" src="0.doc/lab22-mac-ring.png">
</div>

**The design** (step 3's [`mac_array.sv`](../../2.rtl/1.lib/nn/mac_array.sv), its new parameter `RING`; `RING=0` keeps step 3's circuit):
- **The ring** is X's first 2^`log2` bytes. `head` is the next sample's byte.
- **A push** writes the sample at `head`, moves `head` on, and starts the layer on the newest `chunks` x N samples. The CPU writes one register; the sample goes in a clock later, as the registers hold it.
- **Any start:** the window starts at any byte, not only on a chunk. X is N memories, a lane each. A lane before the first byte's lane reads the next row. Then a rotation puts the N bytes back in order, and step 3's products and adder tree run as they are.
- **Timing:** each lane's first row is worked out a clock ahead, as the push comes. So the read path of the memories stays step 3's: a row plus the chunk. Without that, eduSOC missed 108 MHz (103 MHz).
- **Several filters** on one window: `rows` > 1, each its own weights. A filter bank, or the real and imaginary parts of a correlator, costs no more pushes.
- **Widths:** [`mac_dot.sv`](../../2.rtl/1.lib/nn/mac_dot.sv) takes the weight and input widths as parameters, 8 here. 16-bit samples, or the I and Q halves of a complex sample, are the same circuit, wider. A complex dot product is 4 real ones: (a + jb)(c + jd) = (ac - bd) + j(ad + bc).

**The registers** ([`mac6.rdl`](LAB_6---MacRing/1.gowin/src/mac6.rdl)): step 3's, and `ring.log2` (0: off) and `push`. [`mac_ring.h`](../../4.sw/drivers/mac_ring.h) adds `mac_ring()` and `mac_push()` to step 3's driver.

**The demo** ([`fir_ring.c`](../../4.sw/examples/fir_ring.c)): a 32-tap low-pass at 1.5 kHz on 512 samples of a clarinet's A4, from the lab's training data. [`fir.py`](LAB_6---MacRing/fir.py) makes the samples and taps, int8, and NumPy's twin: `np.convolve`, rounded and clamped as the MAC does. The CPU runs the same filter, with a ring of its own, for the test and the clocks.

#### Run it

```sh
python3 LAB_6---MacRing/fir.py c                # the samples and taps: fir_table.h
bash LAB_6---MacRing/2.sim/run-sim.sh           # the block bench, then the chip with the filter
bash LAB_6---MacRing/1.gowin/run-gowin.sh       # the bitstream (Gowin EDA; prep in WSL, then gw_sh)
```

[`run-sim.sh`](LAB_6---MacRing/2.sim/run-sim.sh) runs two benches:
1. [`tb_ring.sv`](LAB_6---MacRing/2.sim/tb_ring.sv): the array on its bus, against a model: 60 random rings (N to 128 bytes, filled with random bytes first), windows that start on any lane and wrap, 1 to 4 filters, about 20,000 outputs and the clocks of each push; in JanusHDL (`--strict --xprop merge`) and in Verilator for N = 4, 8, 16, 32.
2. [`tb_lab_22_6.sv`](LAB_6---MacRing/2.sim/tb_lab_22_6.sv): the chip ([`lab_22_6.sv`](LAB_6---MacRing/1.gowin/src/lab_22_6.sv)) in Verilator. The firmware checks every output against its own C; the bench checks all 512 against `fir.py`.

#### Results

Bit for bit as NumPy: all 512 outputs. Clocks from the chip bench; resources from Gowin EDA.

<table>
  <tr><th></th><th>⏱️ A sample, 32 taps</th><th>🧮 DSP blocks</th><th>🗃️ Block RAMs</th><th>🔲 LUTs and ALUs</th></tr>
  <tr><td>🛠️ the CPU, RV32IM, a ring in C</td><td>1,337</td><td>0</td><td>0</td><td>0</td></tr>
  <tr><td>⚡ <b>the MAC array, X as a ring</b></td><td><b>42: 32x</b></td><td><b>5</b></td><td><b>4</b></td><td><b>1,574</b></td></tr>
  <tr><td>🔌 step 3's array, for comparison</td><td></td><td>5</td><td>4</td><td>1,260</td></tr>
</table>

The ring adds 314 LUTs and ALUs and 130 flip-flops to step 3's array: the row of each lane, the rotation, the head. No DSP block, no block RAM. eduSOC still meets 108 MHz: 109.6 MHz.

**Where the clocks go.** The MAC is busy 13 clocks a sample: 4 chunks, and its pipeline's 9. The other 29 are the push, the read of R that waits for the output, and the loop. The CPU's 1,337: 32 loads of a tap, 32 of a sample with the ring's mask, 32 multiplies, about 42 clocks a tap.

**Why a ring costs the CPU more.** The CPU keeps its ring in instructions, the MAC in wires. Each of the CPU's 32 taps:

| Per tap | The CPU's instructions |
|---|---|
| the sample's index, `(head + k) & 63` | an add and an AND: the wrap |
| its address | an add onto the buffer's base |
| the sample and the tap | 2 loads, 6 clocks each (an add takes 3) |
| the product and the sum | a multiply and an add |
| the loop | an increment, a compare, a taken branch |

A buffer without the wrap would save the AND, but then each new sample shifts the whole window along. The MAC wraps by rotating its 8 lanes: no instruction, and 8 products a clock.

💡 **How to choose:** a ring pays when the data streams, one sample at a time, and each sample is used in many dot products: a filter, a correlator, a convolution over time. For data that arrives as a block, as a layer's inputs do, step 3's copy is as good and simpler.

### 7. The draw: Amdahl's law

Step 3 made the network fast. Now profile a note again: most of its clocks are in the draw, the part still in C. Speeding up only the network can never beat that floor. This is Amdahl's law: the part you did not speed up sets the limit.

<div align="center">
  <img alt="The draw: the part we did not speed up. 1. Where step 3's note goes: 5,228 clocks, the network 1,990, the draw 3,102 (59%), the rest 136. Step 3 made the network 22 times faster; the draw stayed C. Make the network free and a note still takes 3,238: Amdahl's law. Step 1's draw adds up 2^(logit/16) for all codes, takes a random number below the sum, then walks the sum. 2. The Gumbel-max trick: each logit times 16, plus noise -ln(-ln u) from one random u per code; the largest wins. Each code wins with odds 2^(logit/16), as step 1's draw: no sum, no walk, one pass. The noise is an 832-entry table; proven with 20 million draws, chi-square p = 0.03. 3. In the MAC's output stage: each output as it leaves the array, plus noise from xorshift32 and the noise ROM (1 block RAM); if 16 y + noise beats the best, keep its row; the CPU reads one number, the pick. Clocks a note: step 3 5,228, Gumbel-max in C 6,360, Gumbel-max in the MAC 1,530: 3.4 times step 3" width="100%" src="0.doc/lab22-gumbel-draw.png">
</div>

**1. Profile first.** [`composer_gumbel.c`](../../4.sw/examples/composer_gumbel.c) times step 3's composer with `cycles()`, part by part:

| A note, step 3 | Clocks | Share |
|---|---|---|
| ⚡ the network, on the MAC array | 1,990 | 38% |
| 🛠️ the draw, step 1's C | 3,102 | 59% |
| the rest | 136 | 3% |

Step 1's draw makes three passes over the codes: the weight of each, 2^(logit/16) from a table; a random number below their sum; then a walk until the sum passes it. The build is RV32IM, so the 64-bit scale is one `mulhu`: the clocks are in the loops.

**2. The Gumbel-max trick, in C.** Add random noise to each logit, −ln(−ln u) for a random u, and take the largest. Each code then wins with odds e^logit: the same draw, with no sum and no walk. Our logits count in 1/16 bits (odds 2^(logit/16)), so the noise is divided by ln 2, into bits ([`gumbel.py`](LAB_7---GumbelDraw/gumbel.py)):
- **The noise table:** 832 int16 entries, in 1/256 bits. Half of all u are below 2^31; those take entry u >> 23. The other half, the large noise, is the tail: its entry comes from the leading zeros of ~u and the bits after them, 5 bits in the first 4 octaves, 4 bits deeper. So a 32-bit u needs no logarithm.
- **Where the steps matter:** a code wins on large noise, so most winners' noise lies in the tail's first octaves. With 16 steps an octave there, the table's bias lifts the proof's chi-square by 37, about half its spread; with 32, by 17. Exact noise, rounded to 1/256 bits, still adds 11. More entries in the low half change nothing.
- **The proof** (`gumbel.py prove`): the composer's own logits, 200 windows, 100,000 draws each. Chi-square against 2^(logit/16): p = 0.03 over all 20 million draws, above the test's limit of 0.001; the 200 p-values are uniform (Kolmogorov-Smirnov D = 0.084, limit 0.138). A wrong draw, noise 5% too small, fails (D = 1.0). Step 1's own rounding, its 16-entry table, shows as 4.3 sigma off the exact odds: 20 million draws see it.
- **p is random too:** for a fair draw it is uniform between 0 and 1, so one low p is no failure. With 10 seeds for the test's random numbers, p runs from 0.03 to 0.92 (median 0.64), and step 1's rounding from 0.3 to 4.3 sigma (1.8 expected).

On the CPU the trick is *slower*: 6,360 clocks a note, a random number and a table read per code. Its win is elsewhere: a draw that is one pass, one compare per code, is a draw hardware can do in passing.

**3. The argmax in the MAC's output stage** ([`mac_draw.sv`](../../2.rtl/1.lib/nn/mac_draw.sv)):
- **The outputs** leave the array one by one, row 0 first, on their way into R. The draw watches them.
- **Clock 1:** an xorshift32, the C's `random32()`, steps once per output. Its u picks the noise, from a ROM in one block RAM ([`gumbel_pkg.sv`](../../2.rtl/1.lib/nn/gumbel_pkg.sv), made by `gumbel.py`).
- **Clock 2:** 16 × output + noise. Row 0, or a larger score, takes `best` and `pick`. The first of equal scores wins, as in the C.
- **The CPU** reads one number, the pick, after the layer. The composer runs its output layer as two, pitches then lengths, each with its own draw.

**The registers** ([`mac7.rdl`](LAB_7---GumbelDraw/1.gowin/src/mac7.rdl)): step 3's, and `draw.en` and `seed`. [`mac_draw.h`](../../4.sw/drivers/mac_draw.h): `mac_draw_on()`, `mac_seed()`, `mac_pick()`.

#### Run it

```sh
python3 LAB_7---GumbelDraw/gumbel.py table      # the noise table: gumbel_table.h, gumbel_pkg.sv
python3 LAB_7---GumbelDraw/gumbel.py prove      # the proof: the same odds as step 1 (20 million draws)
bash LAB_7---GumbelDraw/2.sim/run-sim.sh        # the proof, the block bench, then the chip
bash LAB_7---GumbelDraw/1.gowin/run-gowin.sh    # the bitstream (Gowin EDA; prep in WSL, then gw_sh)
```

[`run-sim.sh`](LAB_7---GumbelDraw/2.sim/run-sim.sh) runs three checks:
1. `gumbel.py prove`, as above.
2. [`tb_draw.sv`](LAB_7---GumbelDraw/2.sim/tb_draw.sv): the array and its draw on the bus, 300 random layers against a model. The logits are small, so the noise often picks a row that is not the largest (about 150 of 230 draws): a draw without noise fails. In JanusHDL (`--strict --xprop merge`) and in Verilator for N = 4, 8, 16, 32.
3. [`tb_lab_22_7.sv`](LAB_7---GumbelDraw/2.sim/tb_lab_22_7.sv): the chip ([`lab_22_7.sv`](LAB_7---GumbelDraw/1.gowin/src/lab_22_7.sv)). The firmware composes 4 tunes both ways, C and MAC, and checks they match note for note; the bench checks them against `gumbel.py tune`.

#### Results

The same 4 tunes from the C and from the MAC, note for note, and as `gumbel.py`'s. Clocks from the chip bench, seed 2 (26 notes); resources from Gowin EDA.

<table>
  <tr><th></th><th>⏱️ A note</th><th>🧮 DSP blocks</th><th>🗃️ Block RAMs</th><th>🔲 LUTs and ALUs</th></tr>
  <tr><td>🔌 step 3: the network on the MAC, step 1's draw in C</td><td>5,228</td><td>5</td><td>4</td><td>1,260</td></tr>
  <tr><td>🛠️ step 3's network, Gumbel-max in C</td><td>6,360</td><td>5</td><td>4</td><td>1,260</td></tr>
  <tr><td>⚡ <b>Gumbel-max in the MAC</b></td><td><b>1,530: 3.4x</b></td><td><b>5</b></td><td><b>5</b></td><td><b>1,628</b></td></tr>
</table>

The draw adds 368 LUTs and ALUs, 149 flip-flops and one block RAM, the noise ROM, to step 3's array. No DSP block: 16 × y is a shift. eduSOC still meets 108 MHz: 109.3 MHz.

**Where the clocks went.** The draw in the MAC costs no clocks: it runs while the outputs go into R. The CPU no longer reads the 30 logits back either, only the two picks. So a note takes less than the network did alone in step 3 (1,990). What is left is the hidden layer, the window's inputs, and the bus.

💡 **How to choose:** profile before you build. A faster block only helps the part it runs; the rest is the floor. Then ask which form of the work suits the hardware. Here a sum-and-walk became an argmax: worse on a CPU, free in a pipeline. The same move is why NPUs fuse ReLU, pooling and top-K into their output stage.

### 8. The MAC's outputs as a ring (planned)

Step 6 streams samples in; each output still comes back by the CPU reading R and waiting for it. Step 8 streams the outputs too: the MAC writes each Y into a ring, and the CPU takes them when it is ready. All four ways stay in the lab, so they can be measured against each other.

<table>
  <tr><th></th><th>Room for CPU delays</th><th>Read a neighbour</th><th>Handshake</th><th>CPU a sample</th><th>Hardware</th></tr>
  <tr><td>📞 <b>Read each output</b> (step 6)</td><td>none: the CPU waits for each</td><td>no</td><td>poll R</td><td>a push, a wait, a read</td><td>none more</td></tr>
  <tr><td>🏓 <b>Ping-pong</b></td><td>half the memory</td><td>yes, inside the half</td><td>an interrupt swaps the halves</td><td>1 load, and its address</td><td>a half bit, a flag</td></tr>
  <tr><td>🚰 <b>FIFO</b></td><td>all of it</td><td>no: only the oldest</td><td>an interrupt at a level; each read pops</td><td>1 load, one fixed address</td><td>two pointers, a count</td></tr>
  <tr><td>🔄 <b>Ring with a read pointer</b></td><td>all of it</td><td>yes: read pointer + offset</td><td>an interrupt at a level; pop, or free N at once</td><td>1 load: offset 0 to pop, an immediate for a neighbour</td><td>two pointers, an adder, a compare</td></tr>
</table>

💡 **How to choose:** read each output when outputs are rare and the CPU has nothing else to do; a ping-pong when the work is a whole block at a time; a FIFO when each sample is used once, in order; a ring with a read pointer when each output also needs its neighbours (a filter on the outputs, a threshold that looks around a cell, a peak fit) and the CPU must not lose time to address maths. The ring costs one adder more than the FIFO.

**Free N:** reading by offset does not move the read pointer, so a window can be read many times. When the oldest N outputs are no longer needed, one write of N to the `free` register moves the read pointer by N (with the wrap, in RTL), and the MAC may write over them. One store frees a block; N pops would take N loads.

### 9. The arranger

The board does it all: composes a tune (step 7), arranges it for saz, cello, clarinet, ud, two voices and def by rules, and plays it on recordings of the real instruments, 32 voices at once. A perceptron, one neuron with 20 weights, learns on the board where the bar lines go: 87.3 % of the songs right, held out, against 78.2 % for the best simple rule. See [step 9](LAB_9---Arranger/README.md).

### Verification, at every step

1. **Bit for bit:** NumPy's int8 model, the C on the PC (`CPU=native`) and the C in the bench give the same outputs for the same inputs.
2. **Clocks** from the eduSOC bench, [`run-soc.sh`](../../5.sim/2.soc-rtl/run-soc.sh): `CPU=rtl` (exact) and `CPU=iss` (eduBOS5's timing model, faster); `CPU=native` runs on the PC, so it has no clocks of eduBOS5.
3. **Hear it:** `tune <seed> <file.mid>` of `rules.py`, `markov.py` and `quant.py` writes a tune as MIDI; the composers on eduSOC print their notes on the console.
4. **The board:** the same clocks, measured with `cycles()` (not done yet: board tests pending).

## Bonus labs

Side trips on the same MAC, each on a page of its own.

| Bonus | What | Answers | State |
|---|---|---|---|
| [1](BONUS_1---Correlator/README.md) | which instrument plays a note: a correlator (one template each) against a trained network, in C and on step 3's MAC | what a template does before you train: 45.5 % against 59.0 %, from one pass instead of 400 | ✅ bit for bit; MAC 10x and 34x |
| [2](BONUS_2---Spectrogram/README.md) | a spectrogram made on the chip: a Hann-windowed DFT as one MAC layer, against a radix-2 FFT in C that reads its ring in bit-reversed order | what features buy: raw samples 38.8 %, the spectrum without a window 52.4 %, with Hann 77.0 % | ✅ bit for bit; the MAC 5.9x the FFT |
| [3](BONUS_3---RingCounters/README.md) | the MAC's results in a queue with hardware counters (entries, free) and a sticky overflow flag; the FIR filter drained in bursts | flow control between the CPU and an accelerator: back-pressure, a drop, write 1 to clear; a planted off-by-one at the wrap; push-and-pop in one read, a valid bit in the popped word | ✅ the bench catches both planted bugs; 15 results of slack; push-and-pop and a valid bit: 40 clocks a sample, under step 6's 42 |

[Next: Soundmind step 9: the arranger, on one chip >](LAB_9---Arranger/README.md)<!-- nav -->

-----------
#### End-of-Document
