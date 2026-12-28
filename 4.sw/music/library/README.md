# Song library

The sevdalinkas that labs [19](../../../1.labs/19.soundblaster) (`0.common/make_vgm.py`, the OPL3 test) and [21](../../../1.labs/21.TetriSaraj-Full) (`4.sdcard/make_card.py`, the SD card) play. Public-domain prints, transcribed by us; the game's own three songs are in [`4.sw/music`](..).

The rest of the library, its rules, sources and the note-file tool, is lab 22's training set: [`1.labs/22.soundmind/0.data/sevdah-melodies`](../../../1.labs/22.soundmind/0.data/sevdah-melodies). These four are not in it. Rebuild one from its note file:

```sh
python3 ../../../1.labs/22.soundmind/0.data/sevdah-melodies/tools/notes2mid.py notes/*.txt -o .
```

| File | First line (title) | Collector | Source | Place | Tempo | Time | Character | PD basis |
|---|---|---|---|---|---|---|---|---|
| [kuhac-1-0075-ali-djepjen-srma-jelek.mid](kuhac-1-0075-ali-djepjen-srma-jelek.mid) | *Ali djepjen, srma jelek, nema koj da t' nosi* (Ljubit ću te dva dana) | Kuhač | I/75/p. 59 | Sarajevo | Moderato, quarter = 108 | 2/4 | Sarajevo love song, long and lyrical, falls to E (Phrygian) | PD: Kuhač died 1911 |
| [kuhac-1-0178-sinoc-se-je-al-efendi.mid](kuhac-1-0178-sinoc-se-je-al-efendi.mid) | *Sinoć se je (Al-Efendi) beg Omer-beg oženio* (Beg i begovica) | Kuhač | I/178/p. 141 | Turkish Croatia, now Bosnian Krajina | Andante moderato, quarter = 72 | 2/4 | Even narrative tune in F; a bey goes to war | PD: Kuhač died 1911 |
| [kuhac-2-0764-sarajevo-rano-zatvoreno.mid](kuhac-2-0764-sarajevo-rano-zatvoreno.mid) | *Sarajevo rano zatvoreno* (Znaci dobrih djevojaka) | Kuhač | II/764/p. 277 | Bosnia | Lento con molto sentimento, quarter = 58 | 2/4 | Lento con molto sentimento, four fermatas, ends on E | PD: Kuhač died 1911 |
| [kuhac-3-0820-kolika-je-jahorina-planina.mid](kuhac-3-0820-kolika-je-jahorina-planina.mid) | *Kolika je Jahorina planina* (Sila ljubavi) | Kuhač | III/820/p. 27 | Sarajevo | Larghissimo, quarter = 40 | 2/4 | Larghissimo Sarajevo sevdah, "zlato l' moje" refrain | PD: Kuhač died 1911 |
