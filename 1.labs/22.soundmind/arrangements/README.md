# Arrangements: the models' tunes on real instruments

The listening test of [lab 22](../README.md), version 2. Six tunes from the models, each arranged three ways for a small sevdah ensemble. They play on real-instrument samples from [`0.data`](../0.data), not on General MIDI.

The lead plays the tune note for note. Only timing (a few ms), loudness, legato and vibrato are added. An intro of 2 bars of def and drone comes first.

## Files

| File | What |
|---|---|
| `<tune>-1-clarinet.flac`, `.mid` | clarinet lead, cello drone, def |
| `<tune>-2-violin.flac`, `.mid` | violin lead, cello drone, def |
| `<tune>-3-ensemble.flac`, `.mid` | clarinet, then violin; saz, ud, cello drone, two def players |
| [`tunes/`](tunes) | the six tunes: `composer-seed1`, `3`, `5`, `8` (the network), `markov-seed3`, `7` (the Markov chain) |
| `lab22-sevdah.sf2` | the sample bank: 67 samples, 12.4 MB |
| `lab22-sevdah.used.json` | each sample: source, root key, tuning, velocity layer, loop points |
| [`CREDITS.txt`](CREDITS.txt) | author, Freesound id and licence of every sample |
| `levels.txt` | per file: length, peak, RMS, clipping, each part's level and gain |
| `measure.txt` | each instrument against real recordings, and against General MIDI; loop clicks |
| `prep-log.txt` | per sample: pitch found, loop points, seam check |

FLAC: 24 bits, 48 kHz, peak at -1 dBFS.

**The bank's presets:**

| Preset | Instrument | Samples from |
|---|---|---|
| 8:105 | saz (bağlama) | fcerim |
| 8:71 | clarinet | sgossner (VSCO 2 CE) |
| 8:40 | violin | sgossner (VSCO 2 CE) |
| 8:32 | ud (the bass) | hammondman |
| 128:100 | def kit: 64 dum, 62 tek, 35 low dum, 54 jingle | ajneye, barisbozkurt, pjcohen |

The cello drone stays on FluidR3_GM.

## The mix

FluidSynth renders each part alone (gain 0.6, 48 kHz, its reverb and chorus). Each part is then set against the lead, by RMS:

| Part | Level |
|---|---|
| clarinet, violin | 0 dB (the lead) |
| saz | -5 dB |
| def + second def | -7 dB together |
| ud | -10 dB |
| cello drone | -15 dB |

## Weakest instruments

- **Violin:** its samples swell in slowly. A loud note takes about 0.9 s to speak; the real one takes 0.2 s. It measures no closer than the General MIDI violin. Its bend range is half of GM's (99 against 197 cents).
- **Saz:** fcerim uploaded the notes as MP3, so the samples are lossy. It still measures closest of the three saz sounds.

## Rebuild

In WSL, with Python 3:

```
sudo apt install fluidsynth fluid-soundfont-gm
pip install numpy scipy soundfile mido
bash run-render.sh                  # sf2, midi, render: all of it
bash run-render.sh render           # only the FLACs from the MIDI here
bash run-render.sh check            # the MIDI again in build/, compared note for note
```

The `sf2` step needs the original recordings in `../0.data` (WAV, MP3). They are not in git: download them from Freesound by id, as the [`0.data`](../0.data) READMEs say. Work files go to `build/`, which git ignores.

| Script | Does |
|---|---|
| `prep.py` | cuts, tunes, trims and loops the samples (YIN pitch, from `dsp.py`) |
| `build.py` | writes the SF2 (`sf2.py`: a small SoundFont writer and reader) |
| `credits.py` | writes `CREDITS.txt` |
| `measure.py` | writes `measure.txt` |
| `arrange.py` | `midi`: tunes to arrangements; `render`: MIDI to FLAC and `levels.txt` |
| `notecheck.py` | two folders of arrangements, compared part by part |
| `pwtest.py` | loads the bank and checks the violin's pitch bend |

The SF2 rebuilds bit for bit; a re-rendered FLAC matches sample for sample.

## Licence

The scripts, MIDI and reports: BSD-3-Clause. The SF2 and the FLACs hold the sample authors' recordings: most are CC0, pjcohen's tambourine is CC BY 4.0. So they are CC BY 4.0 as a whole; [`CREDITS.txt`](CREDITS.txt) has the full attribution. The cello is FluidR3_GM (MIT).

-----------
#### End-of-Document
