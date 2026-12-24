# Voice: two trained singers

For the voice model in [lab 22](../../README.md): one woman and one man, sustained vowels and slow scales, to learn how pitch and loudness change the harmonics. From [VocalSet](https://zenodo.org/records/1203819) (Wilkins, Seetharaman, Wahl, Pardo, ISMIR 2018), CC-BY 4.0. Not Bosnian singers: none with a free licence was found.

| Singer | Voice | Files | What |
|---|---|---|---|
| `f5` | mezzo-soprano | 48 | long tones on a, e, i, o, u (straight, soft to loud, forte, pp); slow scales in C and F, forte and piano; scales with vibrato; three sung excerpts with vibrato |
| `m5` | baritone | 48 | the same |

Lower voices, as sevdah is sung. File names are VocalSet's: `<singer>_<exercise>_<style>_<vowel>`.

**In git:** each recording as `<name>.flac`, mono, 24 kHz (the synth's rate), 16 bits, made by [`../prep.sh`](../prep.sh). The originals (WAV, 44.1 kHz) are not in git: download VocalSet from Zenodo, copy `FULL/female5` and `FULL/male5`'s files listed here, then run `prep.sh`.

-----------
#### End-of-Document
