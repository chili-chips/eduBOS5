# Arrangements: the models' tunes on real instruments

The listening test of [lab 22](../README.md), version 2. Six tunes from the models, each arranged five ways for a small sevdah group. They play on real-instrument samples from [`0.data`](../0.data), not on General MIDI. Hear them in the [player](../player/index.html), playlist "Soundmind arranged".

The lead plays the tune note for note. Only timing (a few ms), loudness, legato and vibrato are added; the saz plays it an octave below the print, and trembles on long notes. The other parts accompany: no tune notes of their own. An intro of 2 bars of def and drone comes first.

## Files

| File | What |
|---|---|
| `<tune>-1-clarinet.mid`, [`.mp3`](../player/sounds/arranged) | clarinet lead, saz under it (an octave down), cello drone, def |
| `<tune>-2-violin.mid`, [`.mp3`](../player/sounds/arranged) | violin lead, a second clarinet voice (a held chord tone a bar, D3 to D4), cello drone, def |
| `<tune>-3-ensemble.mid`, [`.mp3`](../player/sounds/arranged) | clarinet, then violin; saz, ud, cello drone, two def players |
| `<tune>-4-saz.mid`, [`.mp3`](../player/sounds/arranged) | saz lead, ud, cello drone, two def players |
| `<tune>-5-saz-clarinet.mid`, [`.mp3`](../player/sounds/arranged) | saz lead, the clarinet answering on its long notes; then clarinet lead, saz under it; ud, cello drone, def |
| [`tunes/`](tunes) | the six tunes: `composer-seed1`, `3`, `5`, `8` (the network), `markov-seed3`, `7` (the Markov chain) |
| `lab22-sevdah.sf2` | the sample bank: 103 samples, 16.4 MB |
| `lab22-sevdah.used.json` | each sample: source, root key, tuning, velocity layer, articulation, loop points |
| [`CREDITS.txt`](CREDITS.txt) | author, Freesound id and licence of every sample |
| `levels.txt` | per file: length, peak, RMS, clipping, each part's level and gain |
| `measure.txt` | each instrument against real recordings, and against General MIDI; loop clicks |
| `prep-log.txt` | per sample: pitch found, loop points, seam check |

Rendered at 24 bits, 48 kHz, peak at -1 dBFS, none clipped; RMS -15 to -18 dBFS, lowest with the violin lead, whose short-bow attacks set the peak. Kept as MP3 in [`../player/sounds/arranged`](../player/sounds/arranged) (mono, 32 kHz, 64 kb/s); `build.py` renders the full-quality files again.

**The bank's presets:**

| Preset | Instrument | Samples | From |
|---|---|---|---|
| 8:105 | saz (bağlama): G2 to E4; Bb3 to Eb4 with a second take as the soft layer (velocity up to 60) | 23 | fcerim |
| 8:71 | clarinet: D3 to A5, 9 notes, 3 velocity layers | 27 | sgossner (VSCO 2 CE) |
| 8:40 | violin: short bow and held note, both on every key, G3 to C6 | 40 | sgossner (VSCO 2 CE) |
| 8:32 | ud (the bass) | 4 | hammondman, hieronyme (C2) |
| 128:100 | def kit: 64 dum, 62 tek, 35 low dum, 54 jingle | 9 | ajneye, barisbozkurt, pjcohen |

The cello drone stays on FluidR3_GM.

## The mix

FluidSynth renders each part alone (gain 0.6, 48 kHz, its reverb and chorus). Each part is then set against the lead, by RMS:

| Part | Level |
|---|---|
| clarinet, violin, saz as the lead | 0 dB (the lead) |
| saz under a lead | -5 dB |
| second clarinet | -7 dB |
| def + second def | -7 dB together |
| ud | -10 dB |
| cello drone | -15 dB |

## Weakest instruments

- **Violin:** every note sounds two samples. A short bow (spiccato) speaks at once, as loud as the held note; the held note, its slow bow swell cut off, carries on. It still measures no closer than the General MIDI violin (3.07 against 2.82): two held references swell in over 1.1 and 2.4 s, and the bank's notes speak in under 0.1 s. The samples carry their own vibrato, so `arrange.py` bends half as deep on them.
- **Saz:** fcerim uploaded the notes as MP3, so the samples are lossy. Only six keys have a second take. There are none from Bb2 to D3 and none above E4: those keys stretch a neighbour up to 3 semitones (the saz lead plays C3 to G4). Eb3 is fcerim's koma note, tuned down 55 cents. Freesound has no other CC0 or CC BY saz notes. It still measures closest of the three saz sounds.
- **Ud:** four notes, C2, G2, A2, C3; D2, F2 and D3 stretch a neighbour 2 semitones. The C2 comes from a tuning recording, Freesound's lossy preview.

## Rebuild

In WSL, with Python 3:

```
sudo apt install fluidsynth fluid-soundfont-gm
pip install numpy scipy soundfile mido
bash run-render.sh                  # sf2, midi, render: all of it
bash run-render.sh render           # only the FLACs from the MIDI here
bash run-render.sh check            # the MIDI again in build/, compared note for note
python3 notecheck.py --tunes tunes .  # each lead against its tune, note for note
```

The `sf2` step needs the original recordings in `../0.data` (WAV, MP3, Ogg). They are not in git: download them from Freesound by id, as the [`0.data`](../0.data) READMEs say. Work files go to `build/`, which git ignores.

| Script | Does |
|---|---|
| `prep.py` | cuts, tunes, trims and loops the samples (YIN pitch, from `dsp.py`) |
| `build.py` | writes the SF2 (`sf2.py`: a small SoundFont writer and reader) |
| `credits.py` | writes `CREDITS.txt` |
| `measure.py` | writes `measure.txt` |
| `arrange.py` | `midi`: tunes to arrangements; `render`: MIDI to FLAC and `levels.txt` |
| `notecheck.py` | two folders of arrangements, compared part by part; or each lead against its tune |
| `pwtest.py` | loads the bank and checks the violin's pitch bend |
| `player_samples.py` | the [player](../player/index.html)'s clarinet, saz and violin: one Ogg and one MP3 a note, cut from the bank |

The SF2 rebuilds bit for bit; a re-rendered FLAC matches sample for sample.

## Licence

The scripts, MIDI and reports: BSD-3-Clause. The SF2 and the FLACs hold the sample authors' recordings: most are CC0, pjcohen's tambourine and hieronyme's ud C2 are CC BY 4.0. So they are CC BY 4.0 as a whole; [`CREDITS.txt`](CREDITS.txt) has the full attribution. The cello is FluidR3_GM (MIT).

-----------
#### End-of-Document
