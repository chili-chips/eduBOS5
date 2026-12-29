# Accordion recordings

What the voice of [lab 22](../../README.md) learns from, and the sample bank's accordion. Two players, both on Freesound, **CC0** (public domain), each licence checked on the sound's page: `<id>__<author>__<name>`.

| Author | Files | What |
|---|---|---|
| [PhonosUPF](https://freesound.org/people/PhonosUPF/) | 18 | WAV, mono, 16-bit, 44.1 kHz. Single notes, chromatic runs from C4 to B5, low notes down to C#2, and two crescendos for loudness: the voice's training data, and the bank's three accordion references |
| [Miles_Thompson](https://freesound.org/people/Miles_Thompson/), pack [Cellini Accordion](https://freesound.org/people/Miles_Thompson/packs/31477/) | 53 | Ogg, stereo, 48 kHz. 41 treble notes, one a key from F2 to A5, 0.75 to 1.8 s each: the bank's accordion. 12 long bass notes, one per pitch class, 3 to 3.8 s |

PhonosUPF's files:

| id | name |
|---|---|
| 485687, 485688, 485693 to 485696, 485827, 485828, 485830 | accordion pitches 1 to 9 |
| 485615 | accordion 4 |
| 484693, 484694, 484695, 484696, 484688, 485602 | accordion high pitch 1 to 5, 9 |
| 484692, 484691 | accordion crescendo 2, 3 |

Miles_Thompson's files: 560804 to 560861 `accordion-keyboard-octave-<note>` (`g2b` is Gb2), 560785 to 560794, 560836, 560837 `accordion-bass-long-<pitch>`. The pack's 23 short chords are not here.

Each sound's page: `https://freesound.org/s/<id>/`.

**In git:** each recording as `<name>.flac`, mono, 24 kHz (the synth's rate), 16 bits, made by [`../prep.sh`](../prep.sh). The originals are not in git: download them from Freesound by id, then run `prep.sh`. Miles_Thompson's are Freesound's Ogg previews (the M4A originals need a login): save each as `<id>__miles-thompson__<name>.ogg`.

-----------
#### End-of-Document
