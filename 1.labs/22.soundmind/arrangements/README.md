# Arrangements: the models' tunes on real instruments

The listening test of [lab 22](../README.md), version 2. Six tunes from the models, each arranged six ways for a small sevdah group. They play on real-instrument samples from [`0.data`](../0.data), not on General MIDI. Hear them in the [player](../player/index.html), playlist "Soundmind arranged".

The lead plays the tune note for note. Only timing (a few ms), loudness, legato and vibrato are added (the male voice: a singer's pitch, below); the saz, the cello and the male voice play it an octave below the print, and the saz trembles on long notes, 12 strokes a second. The clarinet lead plays an octave down too where the whole tune then stays at D3 (its lowest note) or above: five tunes of six; `composer-seed5` reaches down to C4, so its clarinet plays as printed. The other parts accompany: no tune notes of their own. The ud only accompanies. An intro of 2 bars of def and drone comes first.

## Files

| File | What |
|---|---|
| `<tune>-1-clarinet.mid`, [`.mp3`](../player/sounds/arranged) | clarinet lead, saz with it (an octave down: in unison with a low clarinet), cello drone, def |
| `<tune>-2-cello.mid`, [`.mp3`](../player/sounds/arranged) | cello lead (an octave down), a second clarinet voice over it (a held chord tone a bar, D4 to D5), cello drone, def |
| `<tune>-3-ensemble.mid`, [`.mp3`](../player/sounds/arranged) | clarinet, then cello; saz, ud, cello drone, two def players |
| `<tune>-4-saz.mid`, [`.mp3`](../player/sounds/arranged) | saz lead, ud, cello drone, two def players |
| `<tune>-5-saz-clarinet.mid`, [`.mp3`](../player/sounds/arranged) | saz lead, the clarinet answering on its long notes; then clarinet lead, saz with it; ud, cello drone, def |
| `<tune>-6-voices.mid`, [`.mp3`](../player/sounds/arranged) | female voice on "a", then male voice on "u" (an octave down); saz under the female voice, the clarinet answering the male; ud, cello drone, def |
| [`tunes/`](tunes) | the six tunes: `composer-seed1`, `3`, `5`, `8` (the network), `markov-seed3`, `7` (the Markov chain) |
| `lab22-sevdah.sf2` | the sample bank: 164 samples, 25.6 MB |
| `lab22-sevdah.used.json` | each sample: source, root key, tuning, velocity layer, articulation, loop points |
| [`CREDITS.txt`](CREDITS.txt) | author, source and licence of every sample |
| `levels.txt` | per file: length, peak, RMS, clipping, each part's level and gain |
| `measure.txt` | each instrument against real recordings, and against General MIDI; loop clicks |
| `prep-log.txt` | per sample: pitch found, loop points, seam check |

Rendered at 24 bits, 48 kHz, peak at -1 dBFS, none clipped; RMS -14.1 to -18.3 dBFS. The player plays every track at the same loudness (`make_sounds.py`, -19 LUFS). Kept as MP3 only, in [`../player/sounds/arranged`](../player/sounds/arranged) (mono, 32 kHz, 64 kb/s, 15.4 MB); `run-render.sh render` makes the full-quality FLACs again, in `build/flac`.

**The bank's presets:**

| Preset | Instrument | Samples | From |
|---|---|---|---|
| 8:105 | saz (bağlama): G2 to E4; G3, C4 and D4 from a second player; G3 and Bb3 to Eb4 with a second take as the soft layer (velocity up to 60) | 24 | fcerim, ajaysm |
| 8:71 | clarinet: D3 to A5, 9 notes, 3 velocity layers, loops of 1 to 3 s | 27 | sgossner (VSCO 2 CE) |
| 8:42 | cello: short bow and held note, both on every key, E2 to B4, a note every 3 or 4 semitones, 2 velocity layers | 40 | sgossner (VSCO 2 CE, cello section) |
| 9:42 | cello, the held note alone: the drone | (the same) | |
| 10:42, 11:42 | 8:42 and 9:42 ringing on when the bow leaves the string | (the same) | |
| 8:52 | female voice (mezzo-soprano, "a"): C4 to G5, 14 keys, 2 velocity layers | 28 | VocalSet f5 |
| 8:53 | male voice (baritone, "u"): C3 to G4, 16 keys, 2 velocity layers; each note sung again to 1.3 s, loops of 0.8 to 1 s | 32 | VocalSet m5 |
| 8:32 | ud (the bass) | 4 | hammondman, hieronyme (C2) |
| 128:100 | def kit: 64 dum, 62 tek, 35 low dum, 54 jingle | 9 | ajneye, barisbozkurt, pjcohen |

**The voices.** VocalSet's singers sing slow scales in C and F (piano and forte) and three long tones, on five vowels. The female voice sings "a", the male "u" (below). `prep.py` finds each steady note (YIN, glides cut off), loops its middle (0.12 to 1 s; the male voice: below) and tunes it to the pitch a 1.5 s note holds: the part before the loop, then the loop. Every key from C4 to G5 (female) and B2 to G4 (male) has a sample within 2 semitones, so a note is stretched at most 1 semitone. Piano takes make the soft layer, forte the loud; a key one layer lacks borrows the other's take. All 183 songs lie in B3 to G5: the female voice sings them as printed, the male an octave down.

**The male voice.** Measured against 301 held notes of real men singing (nine CC0 and CC BY recordings, none in the bank: sazman's Turkish song, xserra's Sufi singing, RTB45's Byzantine chant, SignatureSoundsOrg's Scottish singer, TheEndOfACycle, afleetingspeck, Vrymaa's a cappella, adharca's chant, kevp888's monks). Each real note is played on the bank at its pitch and length and measured the same way:

| | "a" | "u" (in the bank) | real |
|---|---|---|---|
| formants F1, F2, F3 (Hz), soft / loud layer | 686, 1081, 2695 / 648, 1074, 2508 | 371, 1089, 2264 / 418, 1123, 2276 | 505, 1272, 2668 |
| spectral centroid (Hz), soft / loud | 715 / 870 | 338 / 492 | 481 |
| energy under 500 Hz, soft / loud | 17 % / 6 % | 91 % / 87 % | 62 % |
| fundamental over 2nd harmonic, soft / loud | +3.2 / -6.7 dB | +1.3 / +0.5 dB | -1.1 dB |
| harmonics within 30 dB, soft / loud | 12 / 12 | 7 / 9 | 7 |
| per-note distance (as `measure.py`), soft / loud | 1.49 / 1.72 | 1.50 / 1.40 | |
| spectrum off the real notes, third octaves, soft / loud | 10.6 / 12.2 dB | 9.9 / 9.7 dB | |
| recordings it is closest to (of 9, by spectrum, of "a", "o", "u"), soft / loud | 1 / 0 | 4 / 7 | |

The same baritone (m5) on "u": a darker, fuller voice, no pitch or formant shifting. Real songs mix vowels; "u" lies closest to that mix, a little darker (F1 lower). Tried and left out (same test):

- **A bass** (VocalSet m8, the dataset's bass): lower formants (F1 541, F3 2300 Hz on "a") but further from the real notes, on "a" (1.63 / 2.06, 12.3 / 13.6 dB) and on "o" (1.66 / 1.65, 12.5 / 12.7 dB).
- **"o"**: between "a" and "u" (1.51 / 1.54, 10.2 / 11.3 dB). Sung again as below, its parts keep 20 to 24 % of their energy under 500 Hz ("u": 78 to 83 %): not the deep voice.
- **A chest EQ** fitted on the other recordings, tested on each one held out (third octaves, ±6 dB): it brings "a" closer (loud 1.72 to 1.44, 12.2 to 10.1 dB) but not as close as "u" without one; on "u" it moves further (1.40 to 1.53).
- **A second singer** in unison (10 cents off, 20 ms late, 6 dB down; or 8 cents, 30 ms, 9 dB): within 0.04 of one voice, no gain; sevdah is sung solo.
- **An ison** (a held low tone, as in Byzantine chant): the Serbian, Turkish and Scottish solo singers hold none (their commonest low pitch sounds 9 to 15 % of the time: the melody's own notes; Byzantine chant, the zikr and an Orthodox choir 25 to 39 %). The cello drone already holds the final and its fifth.

**Sung, not played.** A VocalSet scale note lasts 0.2 to 0.5 s. Looped as it is, a held note replays 0.12 to 0.3 s of it: its colour and its own vibrato repeat 3 to 8 times a second, and the voice sounds like an instrument. So `prep.py` sings each male note again (`dsp.sung_sustain`, PSOLA):

- **The head:** its first 80 ms as sung.
- **Then 1.2 s at the note's pitch:** one grain a period, taken on a random walk through the note's steady part, so the colour wanders and nothing short repeats. The periods spread 0.3 %, their levels 0.6 dB.
- **Breath:** noise over 1.2 kHz, pulsed with the periods, 26 dB under the voice.
- **The loop:** 0.8 to 1 s of it. Longer notes would not fit the board's 6 MB bank.

`arrange.py`'s `human_pitch` gives it a singer's pitch: a few cents off the key, a scoop up into a note after a rest or a leap (35 to 60 cents, 70 to 110 ms), and a vibrato that wanders (14 to 19 cents, its rate ±8 %, its width ±30 %). Real men hold 12 cents (middle half 9 to 17) at 4.7 Hz (3.6 to 5.4) on notes of 0.8 s or more; the female voice keeps the plain vibrato (24 cents, 5.4 Hz), as the arranger on the board does. `voice_check.py` on the six male parts (dry), on two parts with short loops and the plain vibrato, and on ten of the real recordings below (rooms and MP3 included):

| | the male parts | short loops, plain vibrato | real men |
|---|---|---|---|
| colour repeat, 0.1 to 0.6 s apart (1: a loop) | 0.19 to 0.28 | 0.51, 0.66 | 0.08 to 0.43 |
| harmonics over noise | 18.9 to 20.0 dB | 24.9, 25.6 dB | 19.0, 19.6 dB close up (m5 singing songs: 16.3 to 19.6); 5.5 to 13.1 dB in a room |
| shimmer | 0.34 to 0.40 dB | 0.28, 0.30 dB | 0.30 to 1.15 dB |
| vibrato width, held notes | 8 to 12 cents | 23, 25 cents | 12 cents |
| spread of the vibrato's cycle lengths / widths | 7 to 17 % / 36 to 49 % | 8 % / 21, 22 % | 8 to 39 % / 22 to 78 % |
| energy under 500 Hz | 67 to 81 % | 77, 81 % | 22 to 95 % |
| centroid (to 8 kHz: higher than the note's above) | 1334 to 1430 Hz | 1181, 1188 Hz | 745 to 1888 Hz |

The breath lifts the centroid; the energy under 500 Hz, the deep voice, stays. Breath 30 dB down measured between (21.4 to 21.8 dB, centroid 1239 to 1254 Hz).

The real recordings, Freesound ids (measured only, not in the bank or in git): 28464, 162200, 157294, 738836, 582430, 650735, 872160 (Milinko Mile Vasiljević's Serbian song: too ornamented for held notes; its low pitches only) CC BY 4.0; 868619, 663189, 256994, 319253, 172368 CC0.

**The clarinet.** Its low register (D3 to F4) is the dark, full one, and the one the two clarinet solos in `0.data` play in (median D4, most notes Bb3 to G4). The six tunes rendered dry, an octave down against as printed:

| | as printed | an octave down | the solos |
|---|---|---|---|
| odd harmonics over even | 2.8 dB | 11.7 dB | |
| harmonics within 30 dB of the strongest | 3.7 | 7.3 | |
| energy under 400 Hz | 20 % | 56 % | 74 %, 86 % |
| spectrum off the solos' (third octaves) | 12.9 dB | 9.7 dB | |

Each loop lasts 1 to 3 s, from the first 5 s of the note: a held note keeps 90 % of its recording's slow change in harmonic levels (loops of 0.6 to 1.6 s kept 57 %). Tried and left out: a second, detuned layer (chorus) took each note further from its recording (distance 0.06 to 0.54 or more); a filter for soft notes (the three layers are real soft and loud playing); a bass clarinet (no free set of notes under CC0 or CC BY found).

**The cello.** Measured against real cellos, solo (CC0 and CC BY, Freesound, measured only): smoseson's G2, xserra's phrases, double stops and G2 on the C string, MTG's G4, flcellogrl's open A3 and double stops, TimoRozendal's and rmeluch's phrases, juskiddink's C string, basta.poland's A string, PhonosUPF's C2 vibrato, rogerallen's C string scale. When the bow leaves the string, a real cello note rings on: 20 dB down in 0.08 to 0.26 s on a stopped note (median 0.19 s, 5 notes), 0.7 to 2.4 s on an open string or a double stop (4). The bank's plain presets stop in 0.04 s. A note the bow leaves (a rest, a new bow, the end: every drone note, 82 of the 504 lead notes) plays on a ringing preset (10:42, 11:42: a 1.5 s release) and falls 20 dB in 0.21 s (median over G2 to G4); a note the next one takes over legato still stops at once, as on one string. The held notes do not change: the cello parts' spectrum (third octaves) moves by 0.01 dB at most.

Tried and left out, on the held notes of 13 of those recordings (C2 to A4), each played on the bank at its pitch and length (per-note distance 1.74, spectrum 9.4 dB off):

- **Open strings ringing along** (C2, G2, D3, A3, as the saz's, 30 to 12 dB under the note): further (1.78 to 1.82, 9.7 to 10.9 dB). The section already shows more of those partials than a solo cello (48.5 against 52.2 dB under the strongest).
- **A body EQ** fitted on the other recordings, each held out: 1.71, 9.4 dB, 7 of 13 recordings closer: no clear gain.
- **A second section**, 8 to 12 cents off, 15 to 25 ms late, 6 dB down: further (1.79 to 1.80, 9.6 dB).
- **Bow noise** (2 to 9 kHz, following the note, 40 dB down): 9.2 dB, 11 of 13 closer, but it only fills the bands over 4 kHz, where the recordings' room and MP3 noise lie too: not a clear result.
- **More samples:** no free set of solo cello notes found (flcellogrl's chromatic scale is C4 to C5 with rattles; PhonosUPF's are playing techniques). The section stays.

Freesound ids: 48028, 256480, 368377, 492981 CC0; 77944, 156664, 195152, 195689, 223370, 251824, 251828 CC BY 4.0; 164146, 247561, 380857 CC BY 3.0.

**The saz.** Measured on the bank's notes and on six players in `0.data`: Hybridkin's saz, lopopopooo's riff, Hamza Zeytinoğlu's bağlama (recorded by Xavier Serra), ajaysm's Hüseyni scale, Tomlija's šargija and tambura:

| | the arrangements | real |
|---|---|---|
| tremolo strokes a second | 11.8 | 14.3, 12.5, 10.0, 11.1 |
| level step from stroke to stroke | 1.2 dB | 1.4, 1.8, 3.1 dB |
| dip between strokes | -4.0 dB | -3.1, -3.4 dB |
| open strings' partials, 0.5 to 1.9 s, under the note's strongest | -49.7 dB held 2 s, -56.4 dB after a 0.4 s note | -50.7 dB |
| a drone on the final under the strongest partial: low final, final, fifth (median) | -25, -9, -12 dB | -11 to -20, 0 to -10, -3 to -16 dB |
| spectrum off the real playing, third octaves (the 6 saz leads) | 3.2 Zeytinoğlu, 4.1 šargija, 4.8 riff, 5.6 tambura, 5.8 Hybridkin dB | |
| energy under 160 Hz | 0.4 % | 0.1 % (tambura) to 9 % (riff) |

- **Tremolo:** 12 strokes a second, evenly spread over the note, each ringing until the next one starts.
- **Second player:** ajaysm's Hüseyni scale (CC BY 4.0, close up, like Zeytinoğlu's) gives G3, C4 and D4 (a koma flat, tuned up 42 cents). At those keys, notes cut from the real players measure closer to them than to fcerim's first takes (per-note distance, notes held out: G3 1.52, C4 1.24, D4 1.01 against 1.87, 1.80, 1.26), so they play the loud layer; fcerim's takes play the soft one. Over all 381 real notes: 1.47 against 1.53. Its F3, A3 (a koma flat) and Bb3 measured further (1.13 to 1.40, 1.03 to 1.21, 1.43 to 1.57) and are left out. G3 and D4 last 0.6 s, enough for the arrangements (no saz stroke is longer); the player rings those keys on fcerim's 2 s takes.
- **Open courses:** real players strike open courses with the melody: in the šargija, the riff and Zeytinoğlu's bağlama a drone on the final sounds through 92 to 99 % of the playing, often the loudest line. Every saz stroke strikes three too (`dsp.SAZ_COURSES`, the player the same): the low final (G2 to F#3), its octave and the fifth above that, 6, 18 and 27 dB under the stroke, each ringing until the next stroke. That level brings the spectrum closer to Zeytinoğlu's, the riff and Hybridkin's (3.4 to 3.2, 5.0 to 4.8, 6.1 to 5.8 dB), the šargija's stays (4.1) and the tambura's, which has no drone, moves off (5.5 to 5.6); it was chosen on these same recordings, so it is not a held-out result.
- **Open strings:** the notes show the courses of bağlama düzeni ringing along, A3, D4 and G3 with its low octave string G2. The render puts those seven strings on every saz part (`dsp.sympathetic`: tuned, decaying partials, 7.5 s under 300 Hz, 3 s at 3 kHz), quiet enough that a held note keeps its recording's level and measure.py's distance does not grow (1.35 against 1.36; louder, the open-string G3 rings too long).
- **Long notes:** each recording stops at 2 s, most 21 to 37 dB under their peak, falling 5 to 16 dB a second (T60 4 to 12 s). The player's saz notes ring on to 5 s (`dsp.extend_tail`: the last 0.5 s looped, each of 3 bands falling at its own rate): 1.9 % of the player's notes last 2 s or more. The bank stays as it is: no saz note in the arrangements lasts 2 s.
- **Left out:** a body response made in code (air and wood modes): further from the real notes (distance 1.44 to 1.99). A fixed EQ from the real notes' spectrum against the bank's (third octaves, ±6 dB): fitted on five recordings, it moved the sixth further away for 5 of 6 (Zeytinoğlu 1.27 to 1.39): the recordings' extra energy under 160 Hz comes from drones and low strings, not from the notes' colour. A second, detuned string a note (3 to 10 cents, 3 to 6 dB down): further (1.54 to 1.56 up to 1.60); fcerim's notes already beat like ajaysm's (2.3 against 2.0 dB of ripple on the partials). The low course's octave string under low notes: 1.544 to 1.532, too small, and the open courses carry that octave. More pick noise in the first 30 ms (+3 dB): 3 of 6 recordings further. Held strokes that overlap the next one: FluidSynth's note-off would stop the new stroke too.

## The mix

FluidSynth renders each part alone (gain 0.6, 48 kHz, its reverb and chorus); a cello note the bow leaves plays on the ringing preset; the saz parts then get their open courses and open strings. Each part is then set against the lead, by RMS:

| Part | Level |
|---|---|
| clarinet, cello, saz, a voice as the lead | 0 dB (the lead) |
| saz under a lead | -5 dB |
| second clarinet | -7 dB |
| def + second def | -7 dB together |
| ud | -10 dB |
| cello drone | -15 dB |

## Weakest instruments

- **Voices:** each sings one vowel, with no consonants: real songs change both. The female voice's loops are short (0.12 to 0.3 s), with the plain vibrato (24 cents, 5.4 Hz: twice the real men's); the male voice is sung again (above). The worst loop seams click a little (1.91 at most, male-61-p; the clarinet 1.4; `measure.txt`). Against their own held-out notes, the female voice measures further than General MIDI's choir does (2.46 against 1.66); the male voice as far as General MIDI's (2.98 against 3.06): those notes swell in 0.15 to 0.6 s, a neighbour played in their place in 0.05 s. Against real men singing (above) it is closer than "a".
- **Cello:** a section, not a solo cello: the only CC0 cello notes with held and short bows on every key found. Its held notes carry their own vibrato, so `arrange.py` bends half as deep on them.
- **Saz:** fcerim uploaded the notes as MP3, so most samples are lossy. Only six keys have a second take. There are none from Bb2 to D3 and none above E4: those keys stretch a neighbour up to 3 semitones (the saz lead plays C3 to G4). Eb3 is fcerim's koma note, tuned down 55 cents. Other free saz notes are few: ajaysm's scale (three keys used); spidervis's CC BY "Etnikbozuntu" keys are one 3 s tremolo transposed to each key (the same envelope on all seven), not notes; Wikimedia Commons' saz recording is CC BY-SA. It still measures closest of the three saz sounds.
- **Ud:** four notes, C2, G2, A2, C3; D2, F2 and D3 stretch a neighbour 2 semitones. The C2 comes from a tuning recording, Freesound's lossy preview.

## Rebuild

In WSL, with Python 3:

```
sudo apt install fluidsynth fluid-soundfont-gm
pip install numpy scipy soundfile mido
bash run-render.sh                  # sf2, midi, render: all of it
bash run-render.sh render           # only the FLACs (build/flac) from the MIDI here
bash run-render.sh check            # the MIDI again in build/, compared note for note
python3 notecheck.py --tunes tunes .  # each lead against its tune, note for note
python3 voice_check.py --part male lab22-sevdah.sf2 *-6-voices.mid   # the male parts: sung or played?
python3 ../player/make_sounds.py arranged   # the FLACs to the player's MP3s
```

`fluid-soundfont-gm` is only for `measure.py`'s comparison with General MIDI: nothing renders on it. The `sf2` step needs the original recordings in `../0.data` (WAV, MP3, Ogg). They are not in git: download them as the [`0.data`](../0.data) READMEs say (Freesound by id, VSCO 2 CE from GitHub, VocalSet from Zenodo). Work files go to `build/`, which git ignores.

| Script | Does |
|---|---|
| `prep.py` | cuts, tunes, trims and loops the samples (YIN pitch, from `dsp.py`) |
| `build.py` | writes the SF2 (`sf2.py`: a small SoundFont writer and reader) |
| `credits.py` | writes `CREDITS.txt` |
| `measure.py` | writes `measure.txt` |
| `arrange.py` | `midi`: tunes to arrangements; `render`: MIDI to FLAC and `levels.txt` |
| `notecheck.py` | two folders of arrangements, compared part by part; or each lead against its tune |
| `pwtest.py` | loads the bank and checks the cello's pitch bend |
| `voice_check.py` | does a voice sing or play: vibrato, jitter, shimmer, breath, colour repeat; per recording or per part |
| `player_samples.py` | the [player](../player/index.html)'s saz, cello, clarinet and two voices: one Ogg and one MP3 a note, cut from the bank (the saz's ringing on to 5 s); each voice's gain, so all play as loud |

The SF2 rebuilds bit for bit; a re-rendered FLAC matches sample for sample.

## Licence

The scripts, MIDI and reports: BSD-3-Clause. The SF2 and the renders hold the sample authors' recordings: most are CC0; pjcohen's tambourine, hieronyme's ud C2, ajaysm's three saz notes and the VocalSet voices are CC BY 4.0. So they are CC BY 4.0 as a whole; [`CREDITS.txt`](CREDITS.txt) has the full attribution.

-----------
#### End-of-Document
