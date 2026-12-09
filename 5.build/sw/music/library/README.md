# Sevdalinka library

Bosnian sevdalinkas as MIDI files, transcribed from public-domain prints. For the sound labs, and as the training set of a later ML lab.

## What is in it

**The rule.** Only Bosnian sevdah: the print gives an origin in Bosnia and Herzegovina (a place or a singer), AND the text is a sevdalinka (urban, love, Bosnian words and motifs: sokak, dilber, đul, ašik, pendžer, aman; Bosnian towns and rivers). Village and dance songs (kolo), epic and hajduk songs, other regions' places and dialects are out, even when a collector printed them as Bosnian. In doubt, leave it out, and add it to [Excluded](#excluded).

**A file** is the tune alone: one track, channel 1, GM program 0, as printed:

- the printed metronome mark (a `*` in the table: not printed, a typical tempo for the marking);
- the printed key signature and time signatures as MIDI meta events. Kuhač prints minor keys with their leading note in the signature (E minor: F sharp, D sharp); the note file keeps it, the MIDI key event gives the key;
- no accompaniment, no grace notes or mordents; printed repeats and endings played out;
- a fermata held twice as long (the tempo halves for that note, so the bar grid stays);
- text events: title, first line, collector, volume, number, page, place, singer (when printed), the last note (`final`: many tunes end on the second degree, a sevdah trait), source URL, what was left out.

**Note files.** Each `.mid` is built from `notes/<name>.txt`, the tune as printed, bar by bar. [`tools/notes2mid.py`](tools/notes2mid.py) (Python 3, no packages) checks every bar against its time signature, writes the `.mid`, and reads it back to compare:

```sh
python3 tools/notes2mid.py notes/*.txt -o .
```

Names: `<collector>-<volume>-<number>-<first words>`.

## Licence

The melodies are public domain. A work is free in Bosnia and Herzegovina and the EU 70 years after its author's death (from 1 January of the next year), in the US when published before 1931. Kuhač died in 1911: free everywhere. The transcriptions (note files, `.mid`) are BSD-3-Clause, 2026 Chili.CHIPS ([REUSE.toml](../../../../REUSE.toml)).

## Sources

- Franjo Kuhač, *Južno-slovjenske narodne popievke*, vols. I-IV, Zagreb 1878-1881: [vol. I](https://archive.org/details/juzno_slovjenske_narodne_popievke_1_knjiga_1878-fr_s_kuhac), [vol. II](https://archive.org/details/juzno_slovjenske_narodne_popievke_2_knjiga_1879-fr_s_kuhac), [vols. I-III bound](https://archive.org/details/junoslovjenskena00kuha), [vol. IV](https://archive.org/details/juzno_slovjenske_narodne_popievke_4_knjiga_1881-fr_s_kuhac). About 90 of his songs come from Bosnia and Herzegovina ([Ries, HAZU](https://www.info.hazu.hr/wp-content/uploads/2021/03/Ries_Kuhac-i-BiH.pdf)).

**Later:**

| Collector | Died | Free in BiH/EU | Work |
|---|---|---|---|
| Ludvík Kuba | 1956 | 2027-01-01 | *Pjesme i napjevi iz Bosne i Hercegovine*, Glasnik Zemaljskog muzeja, Sarajevo 1906-1910 ([scans](https://archive.org/details/gzm-1889-1918)) |
| Cvjetko Rihtman | 1989 | 2060-01-01 | Bosnian collections from 1950 on; editor of Kuba's 1984 edition |
| Béla Bartók, Albert Lord | 1945, 1991 | melodies 2016; book 2062 | *Serbo-Croatian Folk Songs*, New York 1951: US copyright not checked |

Not found online yet, but free: Bogomir Kačerovský (died 1945), *Bosanske sevdalinke* (Sarajevo, about 1907); Aleksandar Bosiljevac (died 1918), *Album bosansko-hercegovačkih pjesama* (Zagreb, about 1896).

## Songs

The source column is volume/number/page.

| File | First line (title) | Collector | Source | Place | Tempo | Time | Character | PD basis |
|---|---|---|---|---|---|---|---|---|
| [kuhac-1-0017-nit-ja-driemam.mid](kuhac-1-0017-nit-ja-driemam.mid) | *Nit ja driemam, nit ja spavam* (Iznenada) | Kuhač | I/17/p. 14 | Travnik | Larghissimo, quarter = 88 | 2/4 | Very slow lament, 32nd-note runs, ends on G with one flat | PD: Kuhač died 1911 |
| [kuhac-1-0019-cija-je-ono-djevojka.mid](kuhac-1-0019-cija-je-ono-djevojka.mid) | *Čija je ono djevojka* (Ono je moja djevojka) | Kuhač | I/19/p. 16 | Herzegovina | Andante con moto, quarter = 84 | 4/4 | Plain, plaintive E minor; Kuhač's minor signature | PD: Kuhač died 1911 |
| [kuhac-1-0075-ali-djepjen-srma-jelek.mid](kuhac-1-0075-ali-djepjen-srma-jelek.mid) | *Ali djepjen, srma jelek, nema koj da t' nosi* (Ljubit ću te dva dana) | Kuhač | I/75/p. 59 | Sarajevo | Moderato, quarter = 108 | 2/4 | Sarajevo love song, long and lyrical, falls to E (Phrygian) | PD: Kuhač died 1911 |
| [kuhac-1-0108-alkacmere-begovo-cvijece.mid](kuhac-1-0108-alkacmere-begovo-cvijece.mid) | *Alkaćmere, begovo cvijeće* | Kuhač | I/108/p. 84-85 | Mostar | Larghissimo, quarter = 42 | 4/4 | Larghissimo, a few tones, ends on B; Mostar flower song | PD: Kuhač died 1911 |
| [kuhac-1-0146-karamfilu-cvijece-moje.mid](kuhac-1-0146-karamfilu-cvijece-moje.mid) | *Karamfilu, cvieće moje, još da mi je sjeme tvoje* | Kuhač | I/146/p. 114 | Bosnia | Larghetto, quarter = 60 | 2/4 | Larghetto, C sharp against C natural, ends open on A | PD: Kuhač died 1911 |
| [kuhac-1-0174-zelen-potok-potopila-sava.mid](kuhac-1-0174-zelen-potok-potopila-sava.mid) | *Zelen potok potopila Sava, Mehmede, Mehmede!* | Kuhač | I/174/p. 137 | Herzegovina | Moderato, quarter = 100 | 2/4 | "Mehmede" refrain, G minor with F sharp | PD: Kuhač died 1911 |
| [kuhac-1-0178-sinoc-se-je-al-efendi.mid](kuhac-1-0178-sinoc-se-je-al-efendi.mid) | *Sinoć se je (Al-Efendi) beg Omer-beg oženio* (Beg i begovica) | Kuhač | I/178/p. 141 | Turkish Croatia, now Bosnian Krajina | Andante moderato, quarter = 72 | 2/4 | Even narrative tune in F; a bey goes to war | PD: Kuhač died 1911 |
| [kuhac-1-0306-sivi-soko-doletio.mid](kuhac-1-0306-sivi-soko-doletio.mid) | *Sivi soko doletio, vajam, aman naman, vaj dušice!* (Ah da mi ga je imati!) | Kuhač | I/306/p. 248 | Bihać | Andante moderato, quarter = 72 | 4/4 | Four bars with the "vajam, aman" refrain | PD: Kuhač died 1911 |
| [kuhac-1-0318-sunce-zadje-a-mjesec-izadje.mid](kuhac-1-0318-sunce-zadje-a-mjesec-izadje.mid) | *Sunce zadje, a mjesec izadje* (Draga kune dragoga) | Kuhač | I/318/p. 258 | Herzegovina | Andante con moto, quarter = 80 | 2/4 | Gentle arching lines, ends open on A | PD: Kuhač died 1911 |
| [kuhac-1-0346-sinoc-podjoh-maco.mid](kuhac-1-0346-sinoc-podjoh-maco.mid) | *Sinoć podjoh, Maco, sinoć podjoh, Marice* (Neda ni pol šeftelije) | Kuhač | I/346/p. 280 | Turkish Croatia, now Bosnian Krajina | Allegro moderato, quarter = 108 | 4/4 | Simple quarter-note song of the šeftelija (peach) gift | PD: Kuhač died 1911 |
| [kuhac-1-0350-majka-zulfu-sitno-pletijase.mid](kuhac-1-0350-majka-zulfu-sitno-pletijase.mid) | *(Aj!) Majka Zulfu sitno pletijaše* (Niema kaduna Zulfa) | Kuhač | I/350/p. 283 | Sarajevo | Lento, quarter = 58 | 2/4 | Sarajevo ballad tune, two endings, ends on A | PD: Kuhač died 1911 |
| [kuhac-1-0354-dodji-dilber-dodji.mid](kuhac-1-0354-dodji-dilber-dodji.mid) | *Dodji, dilber, dodji, do večer, pod pendžer* (Plahi dilber) | Kuhač | I/354/p. 286 | Carina | Andantino, quarter = 63 | 2/4 | Short serenade under the window (pendžer) | PD: Kuhač died 1911 |
| [kuhac-1-0361-svi-dilberi-mog-dilbera-nema.mid](kuhac-1-0361-svi-dilberi-mog-dilbera-nema.mid) | *Svi dilberi, mog dilbera nema* (Najveća žalost) | Kuhač | I/361/p. 291 | Sarajevo | Allegretto, quarter = 92 | 2/4, 3/4 | Sarajevo lament, 3/4 bar inside 2/4, falls to D | PD: Kuhač died 1911 |
| [kuhac-1-0388-podranila-kumbra.mid](kuhac-1-0388-podranila-kumbra.mid) | *Podranila Kumbra, podranila Kumbra, aman* | Kuhač | I/388/p. 312 | Herzegovina | Andantino, quarter = 63 | 3/4, 2/4, 11/16 | "Aman" refrain, 3/4 + 2/4 metre, F natural to E | PD: Kuhač died 1911 |
| [kuhac-2-0478-djeledjek-ti-svaku-vecer.mid](kuhac-2-0478-djeledjek-ti-svaku-vecer.mid) | *Djeledjek ti svaku večer, vaj amam aman* (Hoću li reći? Reci!) | Kuhač | II/478/p. 61 | Trebinje | Allegretto, quarter = 88 | 2/4 | "Vaj aman aman" refrain, G sharp turn | PD: Kuhač died 1911 |
| [kuhac-2-0540-djul-djevojka-pod-djulom-zaspala.mid](kuhac-2-0540-djul-djevojka-pod-djulom-zaspala.mid) | *Djul-djevojka pod djulom zaspala* (Djevojka se djulu tuži) | Kuhač | II/540/p. 110 | Turkish Croatia, the Bosnian Krajina | Andante moderato, quarter = 72 | 4/4 | Rose-garden sevdah, lyrical, ends on F sharp | PD: Kuhač died 1911 |
| [kuhac-2-0550-o-ilija-vilajlija.mid](kuhac-2-0550-o-ilija-vilajlija.mid) | *O Ilija, vilajlija* (Nevjeruje mi žena nikako) | Kuhač | II/550/p. 116 | Sarajevo | Larghetto, quarter = 60 | 3/4 | Slow 3/4, ends with a falling triplet | PD: Kuhač died 1911 |
| [kuhac-2-0637-aj-kolika-je-javorina-planina.mid](kuhac-2-0637-aj-kolika-je-javorina-planina.mid) | *Aj, kolika je Javorina planina* (Sila ljubavi) | Kuhač | II/637/p. 185 | Sarajevo | Andante con affetto, quarter = 69 | 4/4 | Classic slow sevdah, wide arching lines | PD: Kuhač died 1911 |
| [kuhac-2-0678-u-popove-scerce.mid](kuhac-2-0678-u-popove-scerce.mid) | *U popove šćerce crne mi oke kažu* (Popova šćerca) | Kuhač | II/678/p. 215-216 | Sarajevo | Allegretto, quarter = 92 | 2/4 | Lively 16th-note town tune, solo then chorus | PD: Kuhač died 1911 |
| [kuhac-2-0715-emina-rane-boluje.mid](kuhac-2-0715-emina-rane-boluje.mid) | *Emina rane boluje, aman ja* | Kuhač | II/715/p. 244 | Herzegovina | Allegretto, quarter = 92 | 2/4 | "Aman ja" refrain woven into each line | PD: Kuhač died 1911 |
| [kuhac-2-0729-dva-su-cvieta-u-sried-bosne-rasla.mid](kuhac-2-0729-dva-su-cvieta-u-sried-bosne-rasla.mid) | *Dva su cvieta u sried Bosne rasla* (Dva cvieta) | Kuhač | II/729/p. 253-254 | Travnik | Andante agitato, quarter = 80 | 3/4 | Dotted 3/4, falling phrases | PD: Kuhač died 1911 |
| [kuhac-2-0764-sarajevo-rano-zatvoreno.mid](kuhac-2-0764-sarajevo-rano-zatvoreno.mid) | *Sarajevo rano zatvoreno* (Znaci dobrih djevojaka) | Kuhač | II/764/p. 277 | Bosnia | Lento con molto sentimento, quarter = 58 | 2/4 | Lento con molto sentimento, four fermatas, ends on E | PD: Kuhač died 1911 |
| [kuhac-3-0811-kisa-ide-i-pomalo-sniega.mid](kuhac-3-0811-kisa-ide-i-pomalo-sniega.mid) | *Kiša ide (neno, neno) i pomalo sniega (zlato moje)* (Draga dragome san tumači) | Kuhač | III/811/p. 21 | Kozarac in Bosnia | Largo assai, quarter = 42 | 3/4, 2/4 | Largo assai dream-love song, "zlato moje" refrain | PD: Kuhač died 1911 |
| [kuhac-3-0820-kolika-je-jahorina-planina.mid](kuhac-3-0820-kolika-je-jahorina-planina.mid) | *Kolika je Jahorina planina* (Sila ljubavi) | Kuhač | III/820/p. 27 | Sarajevo | Larghissimo, quarter = 40 | 2/4 | Larghissimo Sarajevo sevdah, "zlato l' moje" refrain | PD: Kuhač died 1911 |
| [kuhac-3-0844-djevojcica-ruzu-brala.mid](kuhac-3-0844-djevojcica-ruzu-brala.mid) | *Djevojčica ružu brala, te je zaspala* (Sa mnom ćeš se ponositi) | Kuhač | III/844/p. 47 | Herzegovina | Adagio molto, quarter = 52 | 2/4 | Tender Adagio: a girl asleep among roses | PD: Kuhač died 1911 |
| [kuhac-3-0861-nema-takve-lule.mid](kuhac-3-0861-nema-takve-lule.mid) | *Nema takve lule, nema takve bule u cara* (Selim beg) | Kuhač | III/861/p. 60-61 | Banja Luka | Larghetto, quarter = 60, con molto sentimento | 4/4 | Ornate Banja Luka sevdah, con molto sentimento | PD: Kuhač died 1911 |
| [kuhac-3-0864-bolan-mi-lezi-kara-mustafa.mid](kuhac-3-0864-bolan-mi-lezi-kara-mustafa.mid) | *Bolan mi leži Kara Mustafa, brej djidi brej* (Ista pjesma) | Kuhač | III/864/p. 63 | Bihać in Bosnia | Adagio, quarter = 52 | 2/4 | Adagio lament, "brej djidi brej", two fermatas | PD: Kuhač died 1911 |
| [kuhac-3-0909-ja-se-popeh-na-najvise-visine.mid](kuhac-3-0909-ja-se-popeh-na-najvise-visine.mid) | *Ja se popeh na najviše visine (Aman, neman ej!)* (Osobiti bolestnik) | Kuhač | III/909/p. 103 | Travnik in Bosnia | Adagio molto, quarter = 50 | 2/4, 4/4 | "Aman, neman" refrain, written-out ornaments | PD: Kuhač died 1911 |

`*` tempo not printed. Volume III is in the [bound copy](https://archive.org/details/junoslovjenskena00kuha) (vols. II-IV). The game's three songs (vol. I nos. 141, 159, 241) are not repeated here.

## Excluded

Bosnian in the print, but not sevdah (Kuhač vol./no.):

| Song | Why |
|---|---|
| I/46 *Tužan ti je danak* (Bosanska Dubica) | village song, names Joko, Jovo |
| I/52 *Crna goro crna* (Mostar) | shared South-Slavic text, also printed from Pécs and Osijek |
| I/99 *Sve se mučim* | kolo song |
| I/255 *Rosna livada* (Trebinje) | singer from Hvar; meadow song |
| I/256 *Sakri blede tvoje zrake* | literary text, ekavian, also printed from Slavonia |
| I/298 *Teško čekam subotu* (Kostajnica) | names Jovan, Ristan; Šokci |
| I/344 *Hoćeš Luco* (Foča) | outlaw (hajduk) song |
| I/231, I/282, I/283 | comic songs |
| II/402 *O jabuko zeleniko*, II/492 *Bumbul poje* | dialogue and comic songs, pastoral |
| II/638 *Fendon beg Jovan beg*, III/885 *Jovan bega stara majka* | Christian names; in doubt |
| II/724 *S one strane Morave* (Trebinje) | the Morava is not Bosnian |
| II/781 *Razbolje se vjerena djevojka* | epic decasyllable ballad |
| II/619, II/659, II/758, II/771 | dance tune; arrangements by K. Stanković; a Bulgarian tune |
| III/801, III/817, III/860, III/881 | Kosovo epic; kolo; Sava village song; Christian name |
| IV (all Bosnian entries, e.g. 1508, 1458, 1230) | epic, wedding, march, comic songs |
