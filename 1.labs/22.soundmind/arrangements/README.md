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
| `lab22-sevdah.sf2` | the sample bank: 132 samples, 16.6 MB |
| `lab22-sevdah.used.json` | each sample: source, root key, tuning, velocity layer, articulation, loop points |
| [`CREDITS.txt`](CREDITS.txt) | author, Freesound id and licence of every sample |
| `levels.txt` | per file: length, peak, RMS, clipping, each part's level and gain |
| `measure.txt` | each instrument against real recordings, and against General MIDI; loop clicks |
| `prep-log.txt` | per sample: pitch found, loop points, seam check |

FLAC: 24 bits, 48 kHz, peak at -1 dBFS. RMS -14 to -16 dBFS with the clarinet lead, -17 to -18 with the violin: its short-bow attacks set the peak.

**The bank's presets:**

| Preset | Instrument | Samples from |
|---|---|---|
| 8:105 | saz (bağlama) | fcerim |
| 8:71 | clarinet | sgossner (VSCO 2 CE) |
| 8:40 | violin: short bow and held note, both on every key | sgossner (VSCO 2 CE) |
| 8:32 | ud (the bass) | hammondman, hieronyme (C2) |
| 8:21 | accordion: one note a key, F2 to A5 | Miles_Thompson |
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

- **Violin:** every note sounds two samples. A short bow (spiccato) speaks at once, as loud as the held note; the held note, its slow bow swell cut off, carries on. It still measures no closer than the General MIDI violin (3.07 against 2.82): two held references swell in over 1.1 and 2.4 s, and the bank's notes speak in under 0.1 s. The samples carry their own vibrato, so `arrange.py` bends half as deep on them.
- **Saz:** fcerim uploaded the notes as MP3, so the samples are lossy, one velocity layer. There are none from Bb2 to D3 and none above E4: those keys stretch a neighbour up to 3 semitones. Eb3 is fcerim's koma note, tuned down 55 cents. It still measures closest of the three saz sounds.
- **Accordion:** one velocity layer, from Freesound's Ogg previews (lossy). The notes last 0.75 to 1.8 s, so each loops a short steady stretch, 0.25 to 0.65 s. Against PhonosUPF's accordion it measures closer than the General MIDI one (2.78 against 2.98); one reference swells in over 1.5 s, which no sample does. Not in the 18 arrangements yet: two trials wait for a listen.
- **Ud:** four notes, C2, G2, A2, C3; D2, F2 and D3 stretch a neighbour 2 semitones. The C2 comes from a tuning recording, Freesound's lossy preview.

## Rebuild

In WSL, with Python 3:

```
sudo apt install fluidsynth fluid-soundfont-gm
pip install numpy scipy soundfile mido
bash run-render.sh                  # sf2, midi, render: all of it
bash run-render.sh render           # only the FLACs from the MIDI here
bash run-render.sh check            # the MIDI again in build/, compared note for note
python3 arrange.py midi tunes build/trial --sb clarinet,violin,accordion,saz,bass,drums,def2,pad --versions 4,5
                                    # trials: 4 accordion lead, 5 the ensemble with an accordion pad
```

The `sf2` step needs the original recordings in `../0.data` (WAV, MP3, Ogg). They are not in git: download them from Freesound by id, as the [`0.data`](../0.data) READMEs say. Work files go to `build/`, which git ignores.

| Script | Does |
|---|---|
| `prep.py` | cuts, tunes, trims and loops the samples (YIN pitch, from `dsp.py`) |
| `build.py` | writes the SF2 (`sf2.py`: a small SoundFont writer and reader) |
| `credits.py` | writes `CREDITS.txt` |
| `measure.py` | writes `measure.txt` |
| `arrange.py` | `midi`: tunes to arrangements; `render`: MIDI to FLAC and `levels.txt` |
| `notecheck.py` | two folders of arrangements, compared part by part |
| `pwtest.py` | loads the bank and checks the violin's pitch bend |
| `player_samples.py` | the [player](../player/index.html)'s accordion, clarinet, saz and violin: one Ogg and one MP3 a note, cut from the bank |

The SF2 rebuilds bit for bit; a re-rendered FLAC matches sample for sample.

## Licence

The scripts, MIDI and reports: BSD-3-Clause. The SF2 and the FLACs hold the sample authors' recordings: most are CC0, pjcohen's tambourine and hieronyme's ud C2 are CC BY 4.0. So they are CC BY 4.0 as a whole; [`CREDITS.txt`](CREDITS.txt) has the full attribution. The cello is FluidR3_GM (MIT).

-----------
#### End-of-Document
