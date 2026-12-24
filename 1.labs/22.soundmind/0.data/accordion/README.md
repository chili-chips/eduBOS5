# Accordion recordings

What the voice of [lab 22](../../README.md) learns from: recordings by [PhonosUPF](https://freesound.org/people/PhonosUPF/) on Freesound, **CC0** (public domain), mono, 44.1 kHz. Single notes, chromatic runs from C4 to B5, low notes down to C#2, and two crescendos for loudness.

- **11 from WAV originals**, 16-bit: `<id>__phonosupf__<name>`, listed in [`_readme_and_license.txt`](_readme_and_license.txt).
- **7 from Ogg Vorbis previews**, about 90 kbps, where we have no original yet: `phonosupf-<id>-<name>`. Lossy, but they keep sound up to 15 kHz and more, and the voice uses only up to 12 kHz (24 kHz synth).

Each sound's page: `https://freesound.org/s/<id>/`.

| id | name | file |
|---|---|---|
| 485687 to 485696, 485827, 485828, 485830 | accordion pitches 1 to 9 | WAV |
| 485615 | accordion 4 | WAV |
| 484694 | accordion high pitch 2 | WAV |
| 484693, 484695, 484696, 484688, 485602 | accordion high pitch 1, 3, 4, 5, 9 | Ogg |
| 484692, 484691 | accordion crescendo 2, 3 | Ogg |

**In git:** each recording as `<name>.flac`, mono, 24 kHz (the synth's rate), 16 bits, made by [`../prep.sh`](../prep.sh). The originals (WAV, AIFF, MP3, Ogg) are not in git: download them from Freesound by id, then run `prep.sh`.

-----------
#### End-of-Document
