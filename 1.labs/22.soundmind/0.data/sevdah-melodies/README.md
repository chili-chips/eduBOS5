# Sevdalinka songs

Bosnian sevdalinkas as MIDI files, transcribed from public-domain prints: the training set of [lab 22](../../README.md). Each model trains on the songs its [list](../../README.md#0b-markov-chain) names, so a new song here changes no model until a list takes it. The four songs that labs 19 and 21 play are in [`4.sw/music/library`](../../../../4.sw/music/library), not here, and not used for training.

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

Names: `<collector>-<volume>-<number>-<first words>`; Kuba's numbers run through all parts, so his have no volume.

## Which melody, from which source

Every song is checked against these rules before it goes in:

1. **Traditional songs only.** Many sevdalinke are 20th-century compositions with a known author. A song with a known composer still under copyright is out.
2. **The core melody only:** the sung line, no ornaments (grace notes, trills, a singer's own runs), no introductions, interludes, harmony or accompaniment.
3. **The source is named in each file:** a public-domain print (collector, volume, number, page), or the modern collection or recording it was taken from (author, title, year; singer, label or archive).
4. **Written down by us,** from the source, as the core tune: no notation copied with its layout, arrangement or editorial additions.
5. **Older is better:** the oldest print or recording of a song comes first.

## Licence

The melodies are public domain. A work is free in Bosnia and Herzegovina and the EU 70 years after its author's death (from 1 January of the next year), in the US when published before 1931. Kuhač died in 1911: free everywhere. Kuba died in 1956: his notations are free in the US now (published 1906-1910) and in Bosnia and Herzegovina and the EU from 1 January 2027; the melodies themselves are traditional. The transcriptions (note files, `.mid`) are BSD-3-Clause, 2026 Chili.CHIPS ([REUSE.toml](../../../../REUSE.toml)).

## Sources

- Franjo Kuhač, *Južno-slovjenske narodne popievke*, vols. I-IV, Zagreb 1878-1881: [vol. I](https://archive.org/details/juzno_slovjenske_narodne_popievke_1_knjiga_1878-fr_s_kuhac), [vol. II](https://archive.org/details/juzno_slovjenske_narodne_popievke_2_knjiga_1879-fr_s_kuhac), [vols. I-III bound](https://archive.org/details/junoslovjenskena00kuha), [vol. IV](https://archive.org/details/juzno_slovjenske_narodne_popievke_4_knjiga_1881-fr_s_kuhac). About 90 of his songs come from Bosnia and Herzegovina ([Ries, HAZU](https://www.info.hazu.hr/wp-content/uploads/2021/03/Ries_Kuhac-i-BiH.pdf)).

- Ludvík Kuba, *Pjesme i napjevi iz Bosne i Hercegovine*, Glasnik Zemaljskog muzeja, Sarajevo 1906-1910 ([scans](https://archive.org/details/gzm-1889-1918); the songs here: [1906, part 3](https://archive.org/download/gzm-1889-1918/GZM-1906-3.pdf), [1906, part 4](https://archive.org/download/gzm-1889-1918/GZM-1906-4.pdf), [1907, part 1](https://archive.org/download/gzm-1889-1918/GZM-1907-1.pdf), [1907, part 2](https://archive.org/download/gzm-1889-1918/GZM-1907-2.pdf), [1907, part 3](https://archive.org/download/gzm-1889-1918/GZM-1907-3.pdf), [1907, part 4](https://archive.org/download/gzm-1889-1918/GZM-1907-4.pdf), [1908, part 1](https://archive.org/download/gzm-1889-1918/GZM-1908-1.pdf), [1908, part 2](https://archive.org/download/gzm-1889-1918/GZM-1908-2.pdf), [1908, part 3](https://archive.org/download/gzm-1889-1918/GZM-1908-3.pdf), [1908, part 4](https://archive.org/download/gzm-1889-1918/GZM-1908-4.pdf), [1909, part 1](https://archive.org/download/gzm-1889-1918/GZM-1909-1.pdf), [1909, part 3](https://archive.org/download/gzm-1889-1918/GZM-1909-3.pdf), [1910, part 2](https://archive.org/download/gzm-1889-1918/GZM-1910-2.pdf)). He printed no metronome marks: each tempo here is assumed from the marking (`*`).

**With thanks.** Omer Pobrić (Tešanj 1945 - 2010), accordionist, composer and founder of the Sevdah Institute in Mulići near Visoko, recorded nearly a thousand sevdalinke in his books. They are a main reference of this library: the traditional melodies taken from them are their core lines only, without ornaments, and his own compositions are left out. Our thanks and respect.

**Later:**

| Collector | Died | Free in BiH/EU | Work |
|---|---|---|---|
| Cvjetko Rihtman | 1989 | 2060-01-01 | Bosnian collections from 1950 on; editor of Kuba's 1984 edition |
| Béla Bartók, Albert Lord | 1945, 1991 | melodies 2016; book 2062 | *Serbo-Croatian Folk Songs*, New York 1951: US copyright not checked |

Not found online yet, but free: Bogomir Kačerovský (died 1945), *Bosanske sevdalinke* (Sarajevo, about 1907); Aleksandar Bosiljevac (died 1918), *Album bosansko-hercegovačkih pjesama* (Zagreb, about 1896).

## Songs

The source column is volume/number/page.

| File | First line (title) | Collector | Source | Place | Tempo | Time | Character | PD basis |
|---|---|---|---|---|---|---|---|---|
| [kuhac-1-0017-nit-ja-drijemam.mid](kuhac-1-0017-nit-ja-drijemam.mid) | *Nit ja drijemam, nit ja spavam* (Iznenada) | Kuhač | I/17/p. 14 | Travnik | Larghissimo, quarter = 88 | 2/4 | Very slow lament, 32nd-note runs, ends on G with one flat | PD: Kuhač died 1911 |
| [kuhac-1-0019-cija-je-ono-djevojka.mid](kuhac-1-0019-cija-je-ono-djevojka.mid) | *Čija je ono djevojka* (Ono je moja djevojka) | Kuhač | I/19/p. 16 | Herzegovina | Andante con moto, quarter = 84 | 4/4 | Plain, plaintive E minor; Kuhač's minor signature | PD: Kuhač died 1911 |
| [kuhac-1-0108-alkacmere-begovo-cvijece.mid](kuhac-1-0108-alkacmere-begovo-cvijece.mid) | *Alkaćmere, begovo cvijeće* | Kuhač | I/108/p. 84-85 | Mostar | Larghissimo, quarter = 42 | 4/4 | Larghissimo, a few tones, ends on B; Mostar flower song | PD: Kuhač died 1911 |
| [kuhac-1-0146-karamfilu-cvijece-moje.mid](kuhac-1-0146-karamfilu-cvijece-moje.mid) | *Karamfilu, cvieće moje, još da mi je sjeme tvoje* | Kuhač | I/146/p. 114 | Bosnia | Larghetto, quarter = 60 | 2/4 | Larghetto, C sharp against C natural, ends open on A | PD: Kuhač died 1911 |
| [kuhac-1-0174-zelen-potok-potopila-sava.mid](kuhac-1-0174-zelen-potok-potopila-sava.mid) | *Zelen potok potopila Sava, Mehmede, Mehmede!* | Kuhač | I/174/p. 137 | Herzegovina | Moderato, quarter = 100 | 2/4 | "Mehmede" refrain, G minor with F sharp | PD: Kuhač died 1911 |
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
| [kuhac-2-0637-aj-kolika-je-jahorina-planina.mid](kuhac-2-0637-aj-kolika-je-jahorina-planina.mid) | *Aj, kolika je Jahorina planina* (Sila ljubavi) | Kuhač | II/637/p. 185 | Sarajevo | Andante con affetto, quarter = 69 | 4/4 | Classic slow sevdah, wide arching lines | PD: Kuhač died 1911 |
| [kuhac-2-0715-emina-rane-boluje.mid](kuhac-2-0715-emina-rane-boluje.mid) | *Emina rane boluje, aman ja* | Kuhač | II/715/p. 244 | Herzegovina | Allegretto, quarter = 92 | 2/4 | "Aman ja" refrain woven into each line | PD: Kuhač died 1911 |
| [kuhac-2-0729-dva-su-cvijeta-u-sred-bosne-rasla.mid](kuhac-2-0729-dva-su-cvijeta-u-sred-bosne-rasla.mid) | *Dva su cvijeta u sred Bosne rasla* (Dva cvijeta) | Kuhač | II/729/p. 253-254 | Travnik | Andante agitato, quarter = 80 | 3/4 | Dotted 3/4, falling phrases | PD: Kuhač died 1911 |
| [kuhac-3-0811-kisa-ide-i-pomalo-snijega.mid](kuhac-3-0811-kisa-ide-i-pomalo-snijega.mid) | *Kiša ide (neno, neno) i pomalo snijega (zlato moje)* (Draga dragome san tumači) | Kuhač | III/811/p. 21 | Kozarac in Bosnia | Largo assai, quarter = 42 | 3/4, 2/4 | Largo assai dream-love song, "zlato moje" refrain | PD: Kuhač died 1911 |
| [kuhac-3-0844-djevojcica-ruzu-brala.mid](kuhac-3-0844-djevojcica-ruzu-brala.mid) | *Djevojčica ružu brala, te je zaspala* (Sa mnom ćeš se ponositi) | Kuhač | III/844/p. 47 | Herzegovina | Adagio molto, quarter = 52 | 2/4 | Tender Adagio: a girl asleep among roses | PD: Kuhač died 1911 |
| [kuhac-3-0861-nema-takve-lule.mid](kuhac-3-0861-nema-takve-lule.mid) | *Nema takve lule, nema takve bule u cara* (Selim beg) | Kuhač | III/861/p. 60-61 | Banja Luka | Larghetto, quarter = 60, con molto sentimento | 4/4 | Ornate Banja Luka sevdah, con molto sentimento | PD: Kuhač died 1911 |
| [kuhac-3-0864-bolan-mi-lezi-kara-mustafa.mid](kuhac-3-0864-bolan-mi-lezi-kara-mustafa.mid) | *Bolan mi leži Kara Mustafa, brej djidi brej* (Ista pjesma) | Kuhač | III/864/p. 63 | Bihać in Bosnia | Adagio, quarter = 52 | 2/4 | Adagio lament, "brej djidi brej", two fermatas | PD: Kuhač died 1911 |
| [kuhac-3-0909-ja-se-popeh-na-najvise-visine.mid](kuhac-3-0909-ja-se-popeh-na-najvise-visine.mid) | *Ja se popeh na najviše visine (Aman, neman ej!)* (Osobiti bolestnik) | Kuhač | III/909/p. 103 | Travnik in Bosnia | Adagio molto, quarter = 50 | 2/4, 4/4 | "Aman, neman" refrain, written-out ornaments | PD: Kuhač died 1911 |
| [kuba-0006-ide-momce-da-obade-djevojce.mid](kuba-0006-ide-momce-da-obade-djevojce.mid) | *Iđe momče da obađe djevojče* | Kuba | GZM 1906/6/p. 2 | Jajce | Allegro, quarter = 120 * | 4/4 | tune only, Kuba's section "Dur-shema"; bar 2 in 5/4 | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0049-uzeh-dugum-i-mastrafu.mid](kuba-0049-uzeh-dugum-i-mastrafu.mid) | *Uzeh đugum i maštrafu* | Kuba | GZM 1906/49/p. 12-13 | Foča | Allegro, quarter = 120 * | 3/8 | tune only; one flat, the final G (Dorian); Kuba's duplets as dotted eighths | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0064-o-djevojko-moja-razbludnice.mid](kuba-0064-o-djevojko-moja-razbludnice.mid) | *O djevojko, moja razbludnice* | Kuba | GZM 1906/64/p. 17 | Stolac | Allegro, quarter = 120 * | 2/4 | tune only; no key signature, the final D (Dorian) | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0065-je-li-ti-tuga-i-nevolja-draga.mid](kuba-0065-je-li-ti-tuga-i-nevolja-draga.mid) | *Je li ti tuga i nevolja, draga* | Kuba | GZM 1906/65/p. 17 | Trebinje | Allegro, quarter = 120 * | 2/4 | tune only; one flat, the final G (Dorian) | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0066-jel-ti-tuga-i-nevolja-dragi.mid](kuba-0066-jel-ti-tuga-i-nevolja-dragi.mid) | *Jel' ti tuga i nevolja, dragi* | Kuba | GZM 1906/66/p. 17 | Stolac | Allegro, quarter = 120 * | 2/4 | tune only; one flat, the final G (Dorian); bar 7 a dotted quarter alone (3/8), as printed | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0071-polecela-kumra.mid](kuba-0071-polecela-kumra.mid) | *Polećela kumra, aman, polećela* | Kuba | GZM 1906/71/p. 19 | Stolac | Allegretto, quarter = 96 * | 2/4 | tune only; no key signature, the final D (Dorian) | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0075-rosna-livada-dzanum.mid](kuba-0075-rosna-livada-dzanum.mid) | *Rosna livada, džanum, aman, brdom njihala* | Kuba | GZM 1906/75/p. 20 | Čajniče | Moderato, quarter = 80 * | 2/4 | tune only; one sharp, the final A; 2/4 and 3/4 as printed | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0079-aj-djevojko-o-ti-slatka-sladijo.mid](kuba-0079-aj-djevojko-o-ti-slatka-sladijo.mid) | *Aj djevojko, o ti slatka, o ti slatka sladijo* | Kuba | GZM 1906/79/p. 21 | Koševo | Andante, quarter = 72 * | 3/4 | tune only; no sharps or flats, the final D | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0080-bjelo-lice-vidis-li.mid](kuba-0080-bjelo-lice-vidis-li.mid) | *B'jelo lice, vidiš li, kad ga ljubim, žališ li?* | Kuba | GZM 1906/80/p. 21-22 | Stolac | Allegretto, quarter = 96 * | 2/4 | tune only; one sharp, the final A | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0084-i-mal-igdi-ista-bolje.mid](kuba-0084-i-mal-igdi-ista-bolje.mid) | *I mal' igdi išta bolje, Bože ti rasudi, neg' ko dvoje, kad se vole* | Kuba | GZM 1906/84/p. 23 | Čajniče | Sostenuto, quarter = 60 * | 2/4 | tune only; one sharp, the final A | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0086-tri-put-ti-dojdem-arifice-mala.mid](kuba-0086-tri-put-ti-dojdem-arifice-mala.mid) | *Tri put ti dojdem, Arifice mala, tri put ti dojdem da ti za me pođeš* | Kuba | GZM 1906/86/p. 24 | Banja Luka | Allegro, quarter = 120 * | 2/4 | tune only; one flat, the final G; 2/4 and 3/4 as printed | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0087-sunce-zadje-za-dvije-planine.mid](kuba-0087-sunce-zadje-za-dvije-planine.mid) | *Sunce zađe, sunce zađe za dvije planine, među dv'je planine* | Kuba | GZM 1906/87/p. 24 | Mostar | Moderato, quarter = 80 * | 4/4 | tune only; two flats, the final B flat; 4/4 and 2/4 as printed | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0089-zora-zori-dan-se-bjeli.mid](kuba-0089-zora-zori-dan-se-bjeli.mid) | *Zora zori, dan se b'jeli, pusti me, draga, da idem* | Kuba | GZM 1906/89/p. 25 | Tešanj | Moderato, quarter = 80 * | 4/4 | tune only; three flats, the final G | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0094-o-djevojko-mlada-moma.mid](kuba-0094-o-djevojko-mlada-moma.mid) | *O djevojko, mlada moma, hoćeš biti ljuba moja* | Kuba | GZM 1906/94/p. 26 | Foča | Andante, quarter = 72 * | 5/8 | tune only; no sharps or flats, the final E; 5/8 and 3/4 as printed | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0095-sjajna-zvijezdo.mid](kuba-0095-sjajna-zvijezdo.mid) | *Sjajna zvijezdo, sjajna zvijezdo, gdje si sinoj sjala* | Kuba | GZM 1906/95/p. 26 | Jeleč | Moderato, quarter = 80 * | 2/4 | tune only; no sharps or flats, the final E; 2/4 and 3/4 as printed | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0101-kad-ja-podjem-na-bendbasu.mid](kuba-0101-kad-ja-podjem-na-bendbasu.mid) | *Kad ja pođem, aman, na Bendbašu na vodu* | Kuba | GZM 1906/101/p. 27 | Livno | Sostenuto, quarter = 60 * | 3/4 | tune only; no sharps or flats, the final E; both repeats written out | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0102-polecela-dva-goluba.mid](kuba-0102-polecela-dva-goluba.mid) | *Polećela dva goluba iznad moga dvora* | Kuba | GZM 1906/102/p. 27 | Višegrad | Allegro moderato, quarter = 108 * | 4/4 | tune only; one sharp, the final B | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0103-djevojka-je-ruzu-brala.mid](kuba-0103-djevojka-je-ruzu-brala.mid) | *Djevojka je ružu brala, pa je zaspala, budilo ju mlado momče* | Kuba | GZM 1906/103/p. 28 | Mostar | Allegretto, quarter = 96 * | 2/4 | tune only; no sharps or flats, the final E | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0104-sinoc-mi-dragi-dolazi.mid](kuba-0104-sinoc-mi-dragi-dolazi.mid) | *Sinoć mi, sinoć mi dragi dolazi, aman* | Kuba | GZM 1906/104/p. 28 | Stolac | Allegro moderato, quarter = 108 * | 4/4 | tune only; no sharps or flats, the final E; 4/4 and 2/4 as printed | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0107-djevojcice-sitna-ljubicice.mid](kuba-0107-djevojcice-sitna-ljubicice.mid) | *Djevojčice, sitna ljubičice* | Kuba | GZM 1906/107/p. 29 | Čapljina | Allegro, quarter = 120 * | 2/4 | tune only; two sharps, the final F# | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0108-da-sam-znala-da-cu-ovdje-proci.mid](kuba-0108-da-sam-znala-da-cu-ovdje-proci.mid) | *Da sam znala, da ću ovdje proći* | Kuba | GZM 1906/108/p. 29 | Žepče | Allegretto sostenuto, quarter = 88 * | 4/4 | tune only; no sharps or flats, the final E | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0109-posetalo-materino-zlato.mid](kuba-0109-posetalo-materino-zlato.mid) | *Pošetalo materino zlato* | Kuba | GZM 1906/109/p. 29 | Zenica | Andante, quarter = 72 * | 2/4 | tune only; no sharps or flats, the final E | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0112-jel-ti-zao.mid](kuba-0112-jel-ti-zao.mid) | *Jel' ti žao, jel' ti žao, žalostna ti majka* | Kuba | GZM 1906/112/p. 30 | Mostar | Moderato, quarter = 80 * | 2/4 | tune only; one sharp, the final B; no time signature printed; bar 11: rest added (misprint), user OK 2026-12-28 | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0138-sto-mi-jelo-zivot-uze.mid](kuba-0138-sto-mi-jelo-zivot-uze.mid) | *Što mi Jelo život uze* | Kuba | GZM 1907/138/p. 37 | Ključ | Andante moderato, quarter = 72 * | 4/4 | tune only; no sharps or flats, the final E | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0145-djevojcica-ruzu-brala.mid](kuba-0145-djevojcica-ruzu-brala.mid) | *Djevojčica ružu brala, s ružom zaspala* | Kuba | GZM 1907/145/p. 39 | Stolac | Allegretto grazioso, quarter = 96 * | 2/4 | tune only; one flat, the final A (Phrygian) | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0147-seto-sam-se-gore-dole.mid](kuba-0147-seto-sam-se-gore-dole.mid) | *Šeto sam se gore dole* | Kuba | GZM 1907/147/p. 39 | Mostar | Allegretto, quarter = 96 * | 4/4 | tune only; no accidentals | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0148-ta-se-livada.mid](kuba-0148-ta-se-livada.mid) | *Ta se livada* | Kuba | GZM 1907/148/p. 39 | Kreševo | Lento, quarter = 52 * | 4/4 | tune only; F#4 as accidentals, final E | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0149-sadi-visnju.mid](kuba-0149-sadi-visnju.mid) | *Sadi višnju, sadi višnju nasred Atmejdana* | Kuba | GZM 1907/149/pp. 39-40 | Čapljina | Allegro moderato, quarter = 108 * | 4/4 | tune only; two flats, the final D; B natural inside three bars | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0151-lijepo-ti-je-rano-uraniti.mid](kuba-0151-lijepo-ti-je-rano-uraniti.mid) | *Lijepo ti je rano uraniti* | Kuba | GZM 1907/151/p. 40 | Trebinje | Allegretto, quarter = 96 * | 2/4 | tune only; one flat, the final A | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0155-sadio-sam-bosiok.mid](kuba-0155-sadio-sam-bosiok.mid) | *Sadio sam bosiok* | Kuba | GZM 1907/155/p. 41 | Ljubuški | Allegretto, quarter = 96 * | 2/4, 3/4 | tune only; no key signature, the final A | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0156-rosna-livada-brdom.mid](kuba-0156-rosna-livada-brdom.mid) | *Rosna livada brdom* | Kuba | GZM 1907/156/p. 41 | Čajniče | Moderato, quarter = 80 * | 2/4 | tune only; one sharp, the final B | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0159-u-omera-vise-sarajeva.mid](kuba-0159-u-omera-vise-sarajeva.mid) | *U Omera više Sarajeva* | Kuba | GZM 1907/159/p. 42 | Bileća | Allegro, quarter = 120 * | 2/4 | tune only; one flat, the final A | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0162-izvor-voda-izvirala.mid](kuba-0162-izvor-voda-izvirala.mid) | *Izvor voda izvirala* | Kuba | GZM 1907/162/p. 43 | Goražde | Alla marcia, quarter = 112 * | 4/4 | tune only; one sharp, the final B; repeat written out | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0171-koli-ko-se-ja-zaklinjah-mlada.mid](kuba-0171-koli-ko-se-ja-zaklinjah-mlada.mid) | *Koli ko se ja zaklinjah mlada* | Kuba | GZM 1907/171/p. 46 | Mostar | Moderato, quarter = 80 * | 2/4 | tune only; no key signature, the final G | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0172-umjela-bi.mid](kuba-0172-umjela-bi.mid) | *Umjela bi* | Kuba | GZM 1907/172/p. 46 | Višegrad | Moderato, quarter = 80 * | 2/4 | tune only; no key signature, the final G | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0184-sirota-sam.mid](kuba-0184-sirota-sam.mid) | *Sirota sam i sve mi se žaluje* | Kuba | GZM 1907/184/p. 49 | Krupa | Andante, quarter = 72 * | 2/4 | tune only; one sharp, the final E | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0191-muhameda-svoja-majka.mid](kuba-0191-muhameda-svoja-majka.mid) | *Muhameda svoja majka karala* | Kuba | GZM 1907/191/p. 51 | Jeleč | Allegretto, quarter = 96 * | 3/4, 4/4 | tune only; one sharp, the final E; a triplet in bar 4 | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0195-i-sinoc-sam-dolazio.mid](kuba-0195-i-sinoc-sam-dolazio.mid) | *I sinoć sam dolazio, pod tvoj pendžer postajao* | Kuba | GZM 1907/195/p. 52 | Tešanj | Moderato, quarter = 80 * | 2/4 | tune only; one sharp, the final E; a two-eighth pickup | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0204-kraj-sarajeva-jedna-basca.mid](kuba-0204-kraj-sarajeva-jedna-basca.mid) | *Kraj Sarajeva jedna bašča zelena* | Kuba | GZM 1907/204/p. 54 | Trnovo | Allegro moderato, quarter = 108 * | 2/4 | tune only; no key signature, the final A with a fermata | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0209-oj-golube-moj-golube.mid](kuba-0209-oj-golube-moj-golube.mid) | *Oj golube, moj golube, ne padaj mi na maline* | Kuba | GZM 1907/209/p. 56 | Rogatica | Andante, quarter = 72 * | 4/4 | tune only; one sharp, the final E | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0210-crna-zemljo-i-zelena-travo.mid](kuba-0210-crna-zemljo-i-zelena-travo.mid) | *Crna zemljo i zelena travo* | Kuba | GZM 1907/210/p. 56 | Mostar | Andante, quarter = 72 * | 4/4, 2/4 | tune only; two flats, the final G; a fermata inside bar 6 | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0216-kaharli-sam.mid](kuba-0216-kaharli-sam.mid) | *Kaharli sam, večerala nisam* | Kuba | GZM 1907/216/p. 57 | Foča | Allegretto, quarter = 96 * | 2/4 | tune only; no key signature, the final A | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0219-karanfil-se-na-put-sprema.mid](kuba-0219-karanfil-se-na-put-sprema.mid) | *Karanfil se na put sprema* | Kuba | GZM 1907/219/p. 58 | Ljubuški | Andante, quarter = 72 * | 2/4 | tune only; no key signature, the final A | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0230-a-moj-dragi-prodji-me-se-dvora.mid](kuba-0230-a-moj-dragi-prodji-me-se-dvora.mid) | *A moj dragi, prođi me se dvora* | Kuba | GZM 1907/230/p. 61 | Žepče | Allegro moderato, quarter = 108 * | 4/4, 2/4 | tune only; no key signature, the final A | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0233-sinoc-sam-ti-dolazio.mid](kuba-0233-sinoc-sam-ti-dolazio.mid) | *Sinoć sam ti dolazio* | Kuba | GZM 1907/233/p. 62 | Stolac | Allegretto grazioso, quarter = 96 * | 2/4 | tune only; one sharp, the final E | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0240-vitar-ruzu-niz-polje.mid](kuba-0240-vitar-ruzu-niz-polje.mid) | *Vitar ružu niz polje njihaše* | Kuba | GZM 1907/240/p. 64 | Zenica | Andante moderato, quarter = 72 * | 4/4 | tune only; no key signature, the final A | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0245-jal-kakva-je-u-alage-ljuba.mid](kuba-0245-jal-kakva-je-u-alage-ljuba.mid) | *Jal' kakva je u Alage ljuba* | Kuba | GZM 1907/245/p. 66 | Glamoč | Allegro moderato, quarter = 108 * | 2/4 | tune only; one sharp, the final E | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0258-u-trebinju-gradu.mid](kuba-0258-u-trebinju-gradu.mid) | *U Trebinju gradu velku žalost kažu* | Kuba | GZM 1907/258/p. 69 | Stolac | Moderato, quarter = 80 * | 4/4 | tune only; one sharp, ends on F# | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0260-tamna-noci-puna-si-ti-mraka.mid](kuba-0260-tamna-noci-puna-si-ti-mraka.mid) | *Tamna noći, puna si ti mraka* | Kuba | GZM 1907/260/p. 70 | Mostar | Largo, quarter = 50 * | 4/4 | tune only; no key signature, ends on B | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0263-kraj-potoka-bistra-voda.mid](kuba-0263-kraj-potoka-bistra-voda.mid) | *Kraj potoka bistra voda, šuma zelena* | Kuba | GZM 1907/263/p. 71 | Višegrad | quarter = 80 * (no tempo word) | 3/4 | tune only; one sharp, ends on F# | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0279-polecela-dva-goluba.mid](kuba-0279-polecela-dva-goluba.mid) | *Polećela dva goluba iznad dvora moga* | Kuba | GZM 1907/279/p. 76 | Stolac | Andante, quarter = 72 * | 4/4 | tune only; one flat, C sharp, the final A | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0285-vihar-ruzu-uz-polje-nosase.mid](kuba-0285-vihar-ruzu-uz-polje-nosase.mid) | *Vihar ružu, ludo li mlado, uz polje nosaše* | Kuba | GZM 1907/285/p. 77 | Višegrad | Moderato, quarter = 80 * | 2/4 | tune only; two flats, B natural, the final G; a two-eighth pickup | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0252-ja-posetah-sefteli-sokakom.mid](kuba-0252-ja-posetah-sefteli-sokakom.mid) | *Ja pošetah šefteli-sokakom* | Kuba | GZM 1907/252/p. 68 | Jeleč | Allegretto, quarter = 96 * | 2/4, 3/4 | tune only; no key signature, the final A; the "doj, doj na vodu" refrain | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0253-alaj-imam-lice.mid](kuba-0253-alaj-imam-lice.mid) | *Alaj, imam lice, dva đula rumena* | Kuba | GZM 1907/253/p. 68 | Višegrad | Allegro, quarter = 120 * | 2/4 | tune only; no key signature, the final A; one fermata | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0274-o-djevojko-moja-razbludnice.mid](kuba-0274-o-djevojko-moja-razbludnice.mid) | *O djevojko, moja razbludnice* | Kuba | GZM 1907/274/p. 74 | Stolac | Allegretto, quarter = 96 * | 2/4 | tune only; no key signature, G sharp, ends on B; the text of Kuba 64, another tune | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0284-procmiljela-lastavica.mid](kuba-0284-procmiljela-lastavica.mid) | *Procmiljela lastavica, u kafezu zatvorena* | Kuba | GZM 1907/284/p. 77 | Stolac | Andante grave, quarter = 72 * | 5/4 | tune only; no key signature, G sharp, the final E | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0288-nema-takve-lule.mid](kuba-0288-nema-takve-lule.mid) | *Nema takve lule, nema takve bule u cara* | Kuba | GZM 1907/288/p. 78 | Mostar | Allegro moderato, quarter = 108 * | 2/4, 3/4 | tune only; one sharp, D sharp, ends on B; the text of Kuhač III/861, another tune | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0293-kako-mores-jadan-dragi.mid](kuba-0293-kako-mores-jadan-dragi.mid) | *Kako moreš jadan dragi jedan čas bit bez mene?* | Kuba | GZM 1907/293/p. 79 | Čajniče | Grave, quarter = 44 * | 2/4 | tune only, Kuba's section "mol-dominanta" | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0296-o-travnice-mali-carigrade.mid](kuba-0296-o-travnice-mali-carigrade.mid) | *O Travniče, mali Carigrade* | Kuba | GZM 1907/296/p. 80 | Banja Luka (Banjaluka) | Allegro, quarter = 120 * | 2/4 | tune only, Kuba's section "mol-dominanta" | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0302-telal-vice.mid](kuba-0302-telal-vice.mid) | *Telal viče od jutra do podne* | Kuba | GZM 1907/302/p. 82 | Čajniče | Sostenuto, quarter = 60 * | 2/4 | tune only, Kuba's section "mol-dominanta" | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0304-bolan-mi-lezi-kara-mustafa.mid](kuba-0304-bolan-mi-lezi-kara-mustafa.mid) | *Bolan mi leži Kara-Mustafa* | Kuba | GZM 1907/304/p. 82 | Stolac | Grave, quarter = 44 * | 3/4 | tune only, Kuba's section "mol-dominanta" | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0305-mileno-mileno-cvijece.mid](kuba-0305-mileno-mileno-cvijece.mid) | *Mileno, mileno cv'jeće šareno* | Kuba | GZM 1907/305/p. 82 | Čapljina | Allegretto, quarter = 96 * | 2/4 | tune only, Kuba's section "dur-mol"; two flats, E natural, B natural, A flat; the text of Kuba 331, another tune | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0311-imam-dragu-al-je-na-daleku.mid](kuba-0311-imam-dragu-al-je-na-daleku.mid) | *Imam dragu, al' je na daleku* | Kuba | GZM 1907/311/p. 84 | Žepče | Moderato, quarter = 80 * | 3/8 | tune only, Kuba's section "dur-mol"; D sharp, G sharp, ends on B | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0315-lijep-meho-pokraj-vode.mid](kuba-0315-lijep-meho-pokraj-vode.mid) | *Lijep Meho pokraj vode sjeđaše* | Kuba | GZM 1907/315/p. 85 | Rogatica | Andante, quarter = 72 * | 2/4 | tune only, Kuba's section "mol-dur"; G sharp, ends on G sharp; one 32nd run | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0321-dvoje-su-se-zavoljeli-mladi.mid](kuba-0321-dvoje-su-se-zavoljeli-mladi.mid) | *Dvoje su se zavoljeli mladi, Omer momče, Mejra djevojče* | Kuba | GZM 1907/321/p. 86 | Mostar | quarter = 80 * (no tempo word) | 3/4, 2/4 | tune only, Kuba's section "mol-dur"; E flat, ends on B | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0325-ja-izgubih-zlatan-prsten.mid](kuba-0325-ja-izgubih-zlatan-prsten.mid) | *Ja izgubih zlatan prsten* | Kuba | GZM 1907/325/p. 87 | Žepče | Moderato, quarter = 80 * | 4/4, 2/4 | tune only, Kuba's section "mol-dur"; E flat, ends on B; a three-beat pickup | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0327-nit-ja-spavam-nit-ja-drjemam.mid](kuba-0327-nit-ja-spavam-nit-ja-drjemam.mid) | *Nit' ja spavam, nit' ja drjemam* | Kuba | GZM 1907/327/p. 88 | Jeleč | quarter = 80 * (no tempo word) | 4/4 | tune only, Kuba's section "mol-dur"; E flat, ends on B | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0328-lijepo-ti-je-aman.mid](kuba-0328-lijepo-ti-je-aman.mid) | *Lijepo ti je, aman aman, lijepo ti je pod noć pogledati* | Kuba | GZM 1907/328/p. 88 | Banja Luka (Banjaluka) | Allegretto, quarter = 96 * | 2/4 | tune only, Kuba's section "mol-dur" | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0331-mileno-mileno-cvijece.mid](kuba-0331-mileno-mileno-cvijece.mid) | *Mileno, mileno cvijeće šareno* | Kuba | GZM 1907/331/p. 89 | Mostar | Moderato, quarter = 80 * | 2/4 | tune only, Kuba's section "mol-dur" | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0335-sta-se-sjaji-na-sred-sarajeva.mid](kuba-0335-sta-se-sjaji-na-sred-sarajeva.mid) | *Šta se sjaji, šta se sjaji nasred Sarajeva?* | Kuba | GZM 1907/335/p. 89-90 | Foča | Moderato, quarter = 80 * | 2/4 | tune only, Kuba's section "mol-dur" | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0341-o-draga-sjedi-na-stolicicu.mid](kuba-0341-o-draga-sjedi-na-stolicicu.mid) | *O draga sjedi na stoličiću, na svilenu jastučiću* | Kuba | GZM 1907/341/p. 91 | Čajniče | Largo, quarter = 50 * | 2/4 | tune only, Kuba's section "mol-dur" | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0344-ja-se-popeh.mid](kuba-0344-ja-se-popeh.mid) | *Ja se popeh na najviše visine* | Kuba | GZM 1907/344/p. 92 | Visoko | Andante, quarter = 72 * | 2/4 | tune only, Kuba's section "orijentalna ljestvica" (oriental scale: E flat, F sharp, B flat, C sharp) | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0347-od-kako-je-sarajevo.mid](kuba-0347-od-kako-je-sarajevo.mid) | *Od kako je Sarajbosna postala, nije ljepša udovica ostala* | Kuba | GZM 1907/347/p. 93 | Stolac | Grave, quarter = 44 * | 2/4 | tune only, Kuba's section "orijentalna ljestvica" | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0362-tri-put-mene.mid](kuba-0362-tri-put-mene.mid) | *Tri put mene prevarila draga* | Kuba | GZM 1908/362/p. 97 | Ključ | Allegro, quarter = 120 * | 2/4 | tune only, Kuba's section "Lidijska (dur-) ili hipofrigijska ljestvica" | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0373-progji-dragi-sitnijem-sokakom.mid](kuba-0373-progji-dragi-sitnijem-sokakom.mid) | *Prođi, dragi, sitnijem sokakom* | Kuba | GZM 1908/373/p. 99 | Foča | Allegro, quarter = 120 * | 2/4 | tune only, Kuba's section "Lidijska (dur-) ili hipofrigijska ljestvica" | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0374-vino-piju.mid](kuba-0374-vino-piju.mid) | *Vino piju dva mila jarana* | Kuba | GZM 1908/374/p. 99 | Sarajevo | Allegretto, quarter = 96 * | 2/4 | tune only, Kuba's section "Lidijska (dur-) ili hipofrigijska ljestvica" | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0375-golubice-bijela.mid](kuba-0375-golubice-bijela.mid) | *Golubice b'jela, što mi ne gugučeš?* | Kuba | GZM 1908/375/p. 99-100 | Jeleč | Allegretto, quarter = 96 * | 4/4 | tune only, Kuba's section "Lidijska (dur-) ili hipofrigijska ljestvica" | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0376-o-djevojko-ime-slatko.mid](kuba-0376-o-djevojko-ime-slatko.mid) | *O djevojko, ime slatko* | Kuba | GZM 1908/376/p. 100 | Višegrad | Allegretto, quarter = 96 * | 3/8, 4/8 | tune only, Kuba's section "Lidijska (dur-) ili hipofrigijska ljestvica" | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0385-o-djevojko-crno-oko.mid](kuba-0385-o-djevojko-crno-oko.mid) | *O djevojko, crno oko* | Kuba | GZM 1908/385/p. 101 | Nevesinje | Allegro moderato, quarter = 108 * | 6/8 | tune only, Kuba's section "Frigička ili hipodorička ili mol-ljestvica"; a two-bar tune | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0395-zapjevaj-sivi-sokole.mid](kuba-0395-zapjevaj-sivi-sokole.mid) | *Zapjevaj, zapjevaj, sivi sokole* | Kuba | GZM 1908/395/p. 103 | Trnovo | Allegretto, quarter = 96 * | 2/4 | tune only, Kuba's section "Frigička ili hipodorička ili mol-ljestvica" | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0400-oj-moja-ruzo-rumena.mid](kuba-0400-oj-moja-ruzo-rumena.mid) | *Oj moja ružo rumena* | Kuba | GZM 1908/400/p. 104 | Rogatica | Allegro moderato, quarter = 108 * | 4/4 | tune only, Kuba's section "Frigička ili hipodorička ili mol-ljestvica" | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0414-djevojka-je-sinju-maglu-klela.mid](kuba-0414-djevojka-je-sinju-maglu-klela.mid) | *Djevojka je sinju maglu klela* | Kuba | GZM 1908/414/p. 107 | Žepče | Allegro moderato, quarter = 108 * | 2/4, 3/4 | tune only, Kuba's section "Frigička ili hipodorička ili mol-ljestvica" | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0415-setalo-se-zlato.mid](kuba-0415-setalo-se-zlato.mid) | *Šetalo se zlato materino* | Kuba | GZM 1908/415/p. 108 | G. Vakuf | Moderato, quarter = 80 * | 4/4, 6/4 | tune only, Kuba's section "Frigička ili hipodorička ili mol-ljestvica" | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0418-icindija.mid](kuba-0418-icindija.mid) | *Ićindija a za dragom da pođem* | Kuba | GZM 1908/418/p. 108-109 | Jeleč | Adagio, quarter = 56 * | 2/4 | tune only, Kuba's section "Frigička ili hipodorička ili mol-ljestvica" | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0420-sinoc-sam-se-s-dragim-zavadila.mid](kuba-0420-sinoc-sam-se-s-dragim-zavadila.mid) | *Sinoć sam se s dragim zavadila* | Kuba | GZM 1908/420/p. 109 | Doboj | Andante, quarter = 72 * | 2/4 | tune only, Kuba's section "Frigička ili hipodorička ili mol-ljestvica" | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0421-uz-polje-ruza-procvala.mid](kuba-0421-uz-polje-ruza-procvala.mid) | *Uz polje ruža procvala* | Kuba | GZM 1908/421/p. 109 | Doboj | Andante, quarter = 72 * | 2/4 | tune only, Kuba's section "Frigička ili hipodorička ili mol-ljestvica"; ends on D | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0430-gine-vehne-srce-u-menika.mid](kuba-0430-gine-vehne-srce-u-menika.mid) | *Gine, vehne srce u menika* | Kuba | GZM 1908/430/p. 112 | Doboj | Andante con moto, quarter = 80 * | 2/4 | tune only, Kuba's section "Frigička ili hipodorička ili mol-ljestvica" | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0431-vidis-diko-tu-zelenu-travu.mid](kuba-0431-vidis-diko-tu-zelenu-travu.mid) | *Vidiš, vidiš, diko, tu zelenu travu* | Kuba | GZM 1908/431/p. 112 | Zenica | Allegro, quarter = 120 * | 4/4 | tune only, Kuba's section "Frigička ili hipodorička ili mol-ljestvica" | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0432-sto-no-nejma-od-drine-vedrine.mid](kuba-0432-sto-no-nejma-od-drine-vedrine.mid) | *Što no nejma od Drine vedrine* | Kuba | GZM 1908/432/p. 112 | Goražde | Andante, quarter = 72 * | 4/4 | tune only, Kuba's section "Frigička ili hipodorička ili mol-ljestvica" | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0435-zelen-orah.mid](kuba-0435-zelen-orah.mid) | *Zelen orah, list je žut* | Kuba | GZM 1908/435/p. 113 | Krupa | Allegro moderato, quarter = 108 * | 2/4 | tune only, Kuba's section "Frigička ili hipodorička ili mol-ljestvica" | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0441-ne-asikuj-mujo.mid](kuba-0441-ne-asikuj-mujo.mid) | *Ne ašikuj, Mujo* | Kuba | GZM 1908/441/p. 114 | Višegrad | Moderato, quarter = 80 * | 4/4 | tune only, Kuba's section "Frigička ili hipodorička ili mol-ljestvica" | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0443-da-znas-diko.mid](kuba-0443-da-znas-diko.mid) | *Da znaš, diko, kako srce boli* | Kuba | GZM 1908/443/p. 115 | Žepče | Allegro moderato, quarter = 108 * | 2/4, 3/4 | tune only, Kuba's section "Frigička ili hipodorička ili mol-ljestvica"; the first four bars repeated | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0465-sitan-kamen-do-kamena.mid](kuba-0465-sitan-kamen-do-kamena.mid) | *Sitan kamen do kamena* | Kuba | GZM 1908/465/p. 119 | Kalinovik | Andante, quarter = 72 * | 2/4, 3/4 | tune only, Kuba's section "Frigička ili hipodorička ljestvica" | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0470-o-ti-goro-biberova.mid](kuba-0470-o-ti-goro-biberova.mid) | *O ti goro biberova* | Kuba | GZM 1908/470/p. 120 | Banjaluka | Moderato, quarter = 80 * | 3/8, 3/4 | tune only, Kuba's section "Frigička ili hipodorička ljestvica" | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0471-dragi-dragu-umiljato-zvase.mid](kuba-0471-dragi-dragu-umiljato-zvase.mid) | *A dragi dragu umiljato zvaše* | Kuba | GZM 1908/471/p. 121 | G. Vakuf | Moderato, quarter = 80 * | 4/4 | tune only, Kuba's section "Frigička ili hipodorička ljestvica" | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0476-u-sarajevu-na-babica-basci.mid](kuba-0476-u-sarajevu-na-babica-basci.mid) | *U Saraj'vu, hej, sad je zora (U Sarajevu na Babića bašči)* | Kuba | GZM 1908/476/p. 122 | Zenica | Andante, quarter = 72 * | 2/4, 3/4 | tune only, Kuba's section "Frigička ili hipodorička ljestvica" | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0479-djevojko-moje-ljepote.mid](kuba-0479-djevojko-moje-ljepote.mid) | *Djevojko, moje ljepote* | Kuba | GZM 1908/479/p. 123 | Trnovo | Moderato, quarter = 80 * | 2/4 | tune only, Kuba's section "Frigička ili hipodorička ljestvica"; sung by girls | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0486-ja-imadoh-djevojku.mid](kuba-0486-ja-imadoh-djevojku.mid) | *Ja imadok djevojku jarana* | Kuba | GZM 1908/486/p. 124 | Nevesinje | Andante, quarter = 72 * | 2/4 | tune only, Kuba's section "Frigička ili hipodorička ljestvica" | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0494-oj-narance.mid](kuba-0494-oj-narance.mid) | *Oj naranče, narančice moja* | Kuba | GZM 1908/494/p. 126 | Krupa | Allegro moderato, quarter = 108 * | 2/4 | tune only; the bars alternate 2/4 and 3/4, as printed | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0496-dva-goluba.mid](kuba-0496-dva-goluba.mid) | *Dva goluba svu noć prepjevala* | Kuba | GZM 1908/496/p. 126 | Višegrad | Moderato, quarter = 80 * | 4/4 | tune only, Kuba's section "Frigička ili hipodorička ljestvica" | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0500-ah-moja-ruzo-rumena.mid](kuba-0500-ah-moja-ruzo-rumena.mid) | *Ah, moja ružo rumena* | Kuba | GZM 1908/500/p. 127 | Foča | Andante, quarter = 72 * | 2/4 | tune only, Kuba's section "Frigička ili hipodorička ljestvica"; a hand-drawn plate | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0508-dvoje-mladih-zaspalo.mid](kuba-0508-dvoje-mladih-zaspalo.mid) | *Dvoje mladih zaspalo* | Kuba | GZM 1908/508/p. 129 | Žepče | Allegretto, quarter = 96 * | 4/4 | tune only, Kuba's section "Frigička ili hipodorička ljestvica" | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0509-sageh-se-sageh-do-zemlje.mid](kuba-0509-sageh-se-sageh-do-zemlje.mid) | *Sageh se, sageh do zemlje* | Kuba | GZM 1908/509/p. 129-130 | Žepče | Moderato, quarter = 80 * | 2/4 | tune only, Kuba's section "Frigička ili hipodorička ljestvica"; a love dialogue | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0517-ja-sam-dragog-imala.mid](kuba-0517-ja-sam-dragog-imala.mid) | *I ja sam dragog imala* | Kuba | GZM 1908/517/p. 132 | Goražde | Adagio, quarter = 56 * | 2/4 | tune only, Kuba's section "Frigička ili hipodorička ljestvica"; one flat, C sharps as printed | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0518-o-moje-malo-gledanje.mid](kuba-0518-o-moje-malo-gledanje.mid) | *O moje malo gledanje* | Kuba | GZM 1908/518/p. 132 | Čajniče | Andante, quarter = 72 * | 2/4, 3/4 | tune only, Kuba's section "Frigička ili hipodorička ljestvica"; no key signature | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0519-kako-sam-se-od-majke-rodio.mid](kuba-0519-kako-sam-se-od-majke-rodio.mid) | *Kako sam se od majke rodio* | Kuba | GZM 1908/519/p. 132 | Mostar | Moderato, quarter = 80 * | 2/4 | tune only, Kuba's section "Frigička ili hipodorička ljestvica" | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0521-kako-cura-fesic-nosi.mid](kuba-0521-kako-cura-fesic-nosi.mid) | *Kako cura fesić nosi* | Kuba | GZM 1908/521/p. 132 | Glamoč | quarter = 80 * (no tempo word) | 2/4 | tune only, Kuba's section "Frigička ili hipodorička ljestvica"; ends on D | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0523-sitna-trava-zelena.mid](kuba-0523-sitna-trava-zelena.mid) | *Sitna trava zelena* | Kuba | GZM 1908/523/p. 133 | Nevesinje | Andante, quarter = 72 * | 2/4 | tune only, Kuba's section "Frigička ili hipodorička ljestvica"; one flat, ends on G | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now; **leaves the library at the next retrain**: its text names Marija and Jevto (Christian names); kept until then, as the current models were trained on it |
| [kuba-0527-jesu-rasle-do-tri-jele.mid](kuba-0527-jesu-rasle-do-tri-jele.mid) | *Jesu rasle do tri jele* | Kuba | GZM 1908/527/p. 134 | Stolac | Allegro moderato, quarter = 108 * | 2/4 | tune only, Kuba's section "Frigička ili hipodorička ljestvica"; a refrain in words that are not Bosnian | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0531-ja-posetah-preko-basce.mid](kuba-0531-ja-posetah-preko-basce.mid) | *Ja pošetah preko bašče* | Kuba | GZM 1908/531/p. 135 | Jeleč | Moderato, quarter = 80 * | 4/4 | tune only, Kuba's section "Frigička ili hipodorička ljestvica" | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0533-tiha-noci-sjajna-mjesecina.mid](kuba-0533-tiha-noci-sjajna-mjesecina.mid) | *Tiha noći, sjajna mjesečina* | Kuba | GZM 1908/533/p. 135 | Mostar | Andante, quarter = 72 * | 2/4 | tune only, Kuba's section "Frigička ili hipodorička ljestvica" | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0536-momak-mami-djevojku.mid](kuba-0536-momak-mami-djevojku.mid) | *Momak mami djevojku* | Kuba | GZM 1908/536/p. 136 | Stolac | Moderato, quarter = 80 * | 2/4 | tune only, Kuba's section "Frigička ili hipodorička ljestvica" | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0538-da-ja-znadem-boze-moj.mid](kuba-0538-da-ja-znadem-boze-moj.mid) | *Da ja znadem, bože moj* | Kuba | GZM 1908/538/p. 137 | Ljubinje | Andante, quarter = 72 * | 2/4 | tune only, Kuba's section "Frigička ili hipodorička ljestvica"; one grace note left out | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0539-kisa-ide-trava-raste.mid](kuba-0539-kisa-ide-trava-raste.mid) | *Kiša ide, trava raste* | Kuba | GZM 1908/539/p. 137 | Višegrad | Andante, quarter = 72 * | 4/4 | tune only, Kuba's section "Frigička ili hipodorička ljestvica"; three fermatas | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0541-hasan-aga-jesam-li-ti-draga.mid](kuba-0541-hasan-aga-jesam-li-ti-draga.mid) | *Hasan aga, jesam li ti draga?* | Kuba | GZM 1908/541/p. 137 | Ljubuški | Moderato, quarter = 80 * | 2/4 | tune only, Kuba's section "Frigička ili hipodorička ljestvica"; bar 5 in 3/8 with a fermata, as printed | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0542-sinoc-meni-bijela-knjiga-dode.mid](kuba-0542-sinoc-meni-bijela-knjiga-dode.mid) | *Sinoć meni bijela knjiga dođe* | Kuba | GZM 1908/542/p. 138 | Petrovac | quarter = 80 * (no tempo word) | 2/4 | tune only, Kuba's section "Frigička ili hipodorička ljestvica" | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0543-setalo-se-zlato-materino.mid](kuba-0543-setalo-se-zlato-materino.mid) | *Šetalo se zlato materino* | Kuba | GZM 1908/543/p. 138 | Ključ | Andante, quarter = 72 * | 2/4 | tune only, Kuba's section "Frigička ili hipodorička ljestvica"; a wedding song | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0548-tri-su-seke-zbor-zborile.mid](kuba-0548-tri-su-seke-zbor-zborile.mid) | *Tri su seke zbor zborile* | Kuba | GZM 1908/548/p. 139-140 | Jajce | Allegro moderato, quarter = 108 * | 4/4 | tune only, Kuba's section "Frigička ili hipodorička ljestvica"; the plate sings "Kamen Mostar" in its third line | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0549-tri-su-druge-drugovale.mid](kuba-0549-tri-su-druge-drugovale.mid) | *Tri su druge drugovale* | Kuba | GZM 1908/549/p. 140 | Nevesinje | Allegro moderato, quarter = 108 * | 2/4 | tune only, Kuba's section "Frigička ili hipodorička ljestvica" | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0550-tri-su-seke-govorile.mid](kuba-0550-tri-su-seke-govorile.mid) | *Tri su seke govorile* | Kuba | GZM 1908/550/p. 140 | Foča | Allegro moderato, quarter = 108 * | 3/4 | tune only, Kuba's section "Frigička ili hipodorička ljestvica"; the time signature faint, every bar holds 3/4 | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0552-procvala-ruza-niz-polje.mid](kuba-0552-procvala-ruza-niz-polje.mid) | *Procvala ruža niz polje* | Kuba | GZM 1908/552/p. 140 | Brod | Allegro moderato, quarter = 108 * | 2/4 | tune only, Kuba's section "Frigička ili hipodorička ljestvica"; two mordents left out | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0560-tamna-noci-puna-si-ti-mraka.mid](kuba-0560-tamna-noci-puna-si-ti-mraka.mid) | *Tamna noći, puna si ti mraka* | Kuba | GZM 1908/560/p. 142 | Doboj | Moderato, quarter = 80 * | 2/4 | tune only, Kuba's section "Frigička ili hipodorička ljestvica" | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0563-krajem-drine.mid](kuba-0563-krajem-drine.mid) | *Krajem Drine* | Kuba | GZM 1908/563/p. 143 | Foča | Moderato, quarter = 80 * | 2/4, 3/4 | tune only, Kuba's section "Frigička ili hipodorička ljestvica"; the wavy phrase ends as rests | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0564-sarajevo-dugo-i-siroko.mid](kuba-0564-sarajevo-dugo-i-siroko.mid) | *Sarajevo dugo i široko* | Kuba | GZM 1908/564/p. 143 | Foča | Andante, quarter = 72 * | 2/2 | tune only, Kuba's section "Frigička ili hipodorička ljestvica"; alla breve | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0568-sva-se-gora-s-jednim-listom.mid](kuba-0568-sva-se-gora-s-jednim-listom.mid) | *Sva se gora s jednim listom miluje* | Kuba | GZM 1908/568/p. 144 | Banjaluka | Moderato, quarter = 80 * | 2/4 | tune only, Kuba's section "Frigička ili hipodorička ljestvica"; two fermatas | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0569-ladna-zemljo-i-zelena-travo.mid](kuba-0569-ladna-zemljo-i-zelena-travo.mid) | *Ladna zemljo i zelena travo* | Kuba | GZM 1908/569/p. 144 | Foča | Moderato, quarter = 80 * | 2/4 | tune only, Kuba's section "Frigička ili hipodorička ljestvica"; one flat, ends on G | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0571-drina-vodo-sto-si-se-ponijela.mid](kuba-0571-drina-vodo-sto-si-se-ponijela.mid) | *Drina vodo, što si se ponijela* | Kuba | GZM 1908/571/p. 145 | Jajce | Andante, quarter = 72 * | 4/4 | tune only, Kuba's section "Frigička ili hipodorička ljestvica"; no key signature, ends on C | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0591-sitan-kamen-do-kamena.mid](kuba-0591-sitan-kamen-do-kamena.mid) | *Sitan kamen do kamena* | Kuba | GZM 1908/591/p. 150 | Ljubinje | Allegro moderato, quarter = 108 * | 2/4 | tune only, Kuba's section "Frigička ili hipodorička ljestvica"; two mordents left out | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0592-o-djevojko-u-dukata-zlato.mid](kuba-0592-o-djevojko-u-dukata-zlato.mid) | *O djevojko, u dukata zlato* | Kuba | GZM 1908/592/p. 150 | Mostar | Allegro moderato, quarter = 108 * | 2/4 | tune only, Kuba's section "Frigička ili hipodorička ljestvica"; three fermatas | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0601-ne-cudim-se-mraku-ni-oblaku.mid](kuba-0601-ne-cudim-se-mraku-ni-oblaku.mid) | *Ne čudim se mraku ni oblaku* | Kuba | GZM 1908/601/p. 152-153 | Zenica | Andante, quarter = 72 * | 2/4 | tune only, Kuba's section "Frigička ili hipodorička ljestvica"; the fermata on the last note | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0605-eto-doli-jezerce-vodica.mid](kuba-0605-eto-doli-jezerce-vodica.mid) | *Eto doli jezerce vodica* | Kuba | GZM 1908/605/p. 153 | Jezero | Andante, quarter = 72 * | 2/4 | tune only, Kuba's section "Frigička ili hipodorička ljestvica"; no key signature | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0612-puhni-mi-puhni-ladane.mid](kuba-0612-puhni-mi-puhni-ladane.mid) | *Puhni mi, puhni, ladane* | Kuba | GZM 1908/612/p. 155-156 | Foča | Allegro, quarter = 120 * | 4/4 | tune only, Kuba's section "Frigička ili hipodorička ljestvica"; the wavy phrase end as a rest | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0642-djevojka-sam-na-sve-mi-se-zaluje.mid](kuba-0642-djevojka-sam-na-sve-mi-se-zaluje.mid) | *Djevojka sam, na sve mi se žaluje* | Kuba | GZM 1909/642/p. 165 | Prozor | Allegro, quarter = 120 * | 2/4 | tune only, Kuba's section "Frigička ili hipodorička ljestvica"; the wavy phrase end as a rest | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0654-o-javore-zelen-bore.mid](kuba-0654-o-javore-zelen-bore.mid) | *O javore, zelen bore* | Kuba | GZM 1909/654/p. 168 | Žepče | Moderato, quarter = 80 * | 2/4 | tune only, Kuba's section "Dur-ljestvica sa kadencom na sekundi"; ends on the second degree | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0658-tatine-su-tarabe.mid](kuba-0658-tatine-su-tarabe.mid) | *Tatine su tarabe* | Kuba | GZM 1909/658/p. 169 | Doboj | Allegretto, quarter = 96 * | 4/4 | tune only, Kuba's section "Dur-ljestvica sa kadencom na sekundi"; the end repeat not played | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0669-razumi-me-mila-majko.mid](kuba-0669-razumi-me-mila-majko.mid) | *Razumi me, mila majko* | Kuba | GZM 1909/669/p. 171-172 | Foča | Allegretto, quarter = 96 * | 2/4 | tune only, Kuba's section "Dur-ljestvica sa kadencom na sekundi"; ends on the second degree | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0676-zaim-se-majci-moljase.mid](kuba-0676-zaim-se-majci-moljase.mid) | *Zaim se majci moljaše* | Kuba | GZM 1909/676/p. 173 | Stolac | Andante, quarter = 72 * | 4/4 | tune only, Kuba's section "Dur-ljestvica sa kadencom na sekundi"; three fermatas | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0677-ljub-vidile-crne-oci.mid](kuba-0677-ljub-vidile-crne-oci.mid) | *Ljub vidile crne oči* | Kuba | GZM 1909/677/p. 173 | Čapljina | Moderato, quarter = 80 * | 2/4 | tune only, Kuba's section "Dur-ljestvica sa kadencom na sekundi"; a whole-bar rest in bar 9 | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0679-sinoc-mi-dragi-dolazi.mid](kuba-0679-sinoc-mi-dragi-dolazi.mid) | *Sinoć mi dragi dolazi* | Kuba | GZM 1909/679/p. 174 | Blagaj | Allegro, quarter = 120 * | 4/4 | tune only, Kuba's section "Dur-ljestvica sa kadencom na sekundi"; a triplet; the end repeat not played | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0681-nevjesta-surguc-od-zlata.mid](kuba-0681-nevjesta-surguc-od-zlata.mid) | *Nevjesta, surguč od zlata* | Kuba | GZM 1909/681/p. 174 | Rogatica | Moderato, quarter = 80 * | 2/4, 6/8 | tune only, Kuba's section "Dur-ljestvica sa kadencom na sekundi"; 2/4 and 6/8 as printed; the wavy phrase end as a rest | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0685-crna-zemljo-i-zelena-travo.mid](kuba-0685-crna-zemljo-i-zelena-travo.mid) | *Crna zemljo i zelena travo* | Kuba | GZM 1909/685/p. 175 | Foča | Grave, quarter = 44 * | 2/4 | tune only, Kuba's section "Dur-ljestvica sa kadencom na sekundi"; 16th runs kept | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0691-moj-seceru-dojdi-na-veceru.mid](kuba-0691-moj-seceru-dojdi-na-veceru.mid) | *Moj šećeru, dojdi na večeru* | Kuba | GZM 1909/691/p. 177 | Dolac | Allegretto, quarter = 96 * | 2/4 | tune only, Kuba's section "Dur-ljestvica sa kadencom na sekundi"; the wavy phrase end as a rest | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0703-o-moje-malo-gledanje.mid](kuba-0703-o-moje-malo-gledanje.mid) | *O moje malo gledanje* | Kuba | GZM 1909/703/p. 180 | Čajniče | Moderato, quarter = 80 * | 2/4 | tune only, Kuba's section "Dur-ljestvica sa kadencom na sekundi"; fermatas as printed | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0722-ravno-polje-zao-mi-je-na-te.mid](kuba-0722-ravno-polje-zao-mi-je-na-te.mid) | *Ravno polje, žao mi je na te* | Kuba | GZM 1909/722/p. 184 | Višegrad | Lento, quarter = 52 * | 3/4 | tune only, Kuba's section "Dur-ljestvica sa kadencom na sekundi"; the end repeat not played | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0726-raslo-drvo-bademovo.mid](kuba-0726-raslo-drvo-bademovo.mid) | *Raslo drvo bademovo* | Kuba | GZM 1909/726/p. 185-186 | Trnovo | Allegretto, quarter = 96 * | 2/4 | tune only, Kuba's section "Dur-ljestvica sa kadencom na sekundi"; marked Djevojačka (a girls' song) | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0728-o-djevojko-brigo-materina.mid](kuba-0728-o-djevojko-brigo-materina.mid) | *O djevojko, brigo materina* | Kuba | GZM 1909/728/p. 186 | Blagaj | Allegro, quarter = 120 * | 2/4 | tune only, Kuba's section "Dur-ljestvica sa kadencom na sekundi"; A flat and B natural as printed | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0730-soko-leti-iznad-sarajeva.mid](kuba-0730-soko-leti-iznad-sarajeva.mid) | *Soko leti iznad Sarajeva* | Kuba | GZM 1909/730/p. 186 | Žepče | Andante, quarter = 72 * | 3/4 | tune only, Kuba's section "Dur-ljestvica sa kadencom na sekundi"; the end repeat not played | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0732-djever-mi-pita-nevjestu.mid](kuba-0732-djever-mi-pita-nevjestu.mid) | *Djever mi pita nevjestu* | Kuba | GZM 1909/732/p. 187 | Čajniče | Allegro moderato, quarter = 108 * | 4/4 | tune only, Kuba's section "Dur-ljestvica sa kadencom na sekundi"; a fermata on the rest in bar 5 | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0747-da-znas-diko-kako-srce-boli.mid](kuba-0747-da-znas-diko-kako-srce-boli.mid) | *Da znaš, diko, kako srce boli* | Kuba | GZM 1909/747/p. 191 | Čajniče | Moderato, quarter = 80 * | 2/4, 3/4 | tune only, Kuba's section "Dur-ljestvica sa kadencom na sekundi"; 2/4 and 3/4 as printed | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0755-kisa-pada-s-vecer-do-sabaha.mid](kuba-0755-kisa-pada-s-vecer-do-sabaha.mid) | *Kiša pada s večer do sabaha* | Kuba | GZM 1909/755/p. 193 | Kreševo | Andante moderato, quarter = 72 * | 2/4 | tune only, Kuba's section "Dur-ljestvica sa kadencom na sekundi"; fermatas as printed | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0788-spavala-drjemala-mlada-gospoja.mid](kuba-0788-spavala-drjemala-mlada-gospoja.mid) | *Spavala, drjemala mlada gospoja* | Kuba | GZM 1909/788/p. 199 | Rogatica | Allegretto, quarter = 96 * | 2/4 | tune only, Kuba's section "Dorička ili miksolidička ljestvica"; a whole-bar rest as printed | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0813-polecela-dva-bijela-goluba.mid](kuba-0813-polecela-dva-bijela-goluba.mid) | *Polećela dva bijela goluba* | Kuba | GZM 1909/813/p. 205 | Jeleč | Andante, quarter = 72 * | 5/4 | tune only, Kuba's section "Dorička ili miksolidička ljestvica"; the scan cuts off the right edge after the last note | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0815-ja-zagledah-mlado-momce.mid](kuba-0815-ja-zagledah-mlado-momce.mid) | *Ja zagledah mlado momče* | Kuba | GZM 1909/815/p. 205-206 | Stolac | Allegretto, quarter = 96 * | 4/4 | tune only, Kuba's section "Dorička ili miksolidička ljestvica"; a tie over bars 4-5 | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0816-ja-zagledah-mlado-momce.mid](kuba-0816-ja-zagledah-mlado-momce.mid) | *Ja zagledah mlado momče* | Kuba | GZM 1909/816/p. 206 | Mostar | Moderato, quarter = 80 * | 4/4 | tune only, Kuba's section "Dorička ili miksolidička ljestvica"; the wavy phrase end as a rest; the plate says Mostar, the text page Maglaj | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0905-o-momcicu-gjavolicu.mid](kuba-0905-o-momcicu-gjavolicu.mid) | *O momčiću gjavoliću* | Kuba | GZM 1910/905/p. 226 | Foča | Allegretto, quarter = 96 * | 2/4 | tune only, Kuba's section "Mol-dominanta ili dur-mol"; C sharp and B natural, ends on A | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0912-sada-zora-a-ja-jos-kod-dvora.mid](kuba-0912-sada-zora-a-ja-jos-kod-dvora.mid) | *Sada zora, a ja još kod dvora* | Kuba | GZM 1910/912/p. 228 | Nevesinje | Andante, quarter = 72 * | 2/4 | tune only, Kuba's section "Mol-dominanta ili dur-mol"; B natural, ends on G; the words from the plate (the text page: "Saba zoru") | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0917-mili-boze-draga-ti-sam-dragom.mid](kuba-0917-mili-boze-draga-ti-sam-dragom.mid) | *Mili bože, draga ti sam dragom* | Kuba | GZM 1910/917/p. 229 | Bugojno | Sostenuto, quarter = 60 * | 2/4 | tune only, Kuba's section "Mol-dominanta ili dur-mol"; C sharp, ends on A; staves 2-3 sing the refrain "Dušek mu sterem" | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0930-alaj-moja-koso-brenovana.mid](kuba-0930-alaj-moja-koso-brenovana.mid) | *Alaj moja koso brenovana* | Kuba | GZM 1910/930/p. 232 | Ključ | Allegro moderato, quarter = 108 * | 2/4 | tune only, Kuba's section "Mol-dominanta ili dur-mol"; C sharp, ends on A | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0958-majka-muju-na-sabahu-budi.mid](kuba-0958-majka-muju-na-sabahu-budi.mid) | *Majka Muju na sabahu budi* | Kuba | GZM 1910/958/p. 239 | Kreševo | Allegro, quarter = 120 * | 2/4 | tune only, Kuba's section "Mol-dominanta ili orijentalna ljestvica"; B natural, ends on G; fermatas in bars 2 and 5 | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0959-da-mi-je-znati-boze-moj.mid](kuba-0959-da-mi-je-znati-boze-moj.mid) | *Da mi je znati, bože moj* | Kuba | GZM 1910/959/p. 239 | Stari Majdan | Andantino, quarter = 63 * | 2/4 | tune only, Kuba's section "Mol-dominanta ili orijentalna ljestvica"; G sharp, ends on E; bar 3's plain G keeps the printed sharp | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |
| [kuba-0960-eto-doli-jezerce-vodica.mid](kuba-0960-eto-doli-jezerce-vodica.mid) | *Eto doli jezerce vodica* | Kuba | GZM 1910/960/p. 239 | Prozor | Andante, quarter = 72 * | 2/4 | tune only, Kuba's section "Mol-dominanta ili orijentalna ljestvica"; B natural, ends on G | Kuba died 1956: free in BiH/EU 2027-01-01, in the US now |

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
| II/678 *U popove šćerce* | not Bosnian words (popove); the collector and transcribers were not Bosnian |
| II/724 *S one strane Morave* (Trebinje) | the Morava is not Bosnian |
| II/781 *Razbolje se vjerena djevojka* | epic decasyllable ballad |
| II/619, II/659, II/758, II/771 | dance tune; arrangements by K. Stanković; a Bulgarian tune |
| III/801, III/817, III/860, III/881 | Kosovo epic; kolo; Sava village song; Christian name |
| IV (all Bosnian entries, e.g. 1508, 1458, 1230) | epic, wedding, march, comic songs |
| Kuba 291 *Knjigu piše Salih-paša* (Stolac) | a letter, epic narrative |
| Kuba 150, 157, 163, 164, 166 (Pljevlja) | Pljevlja is outside BiH |
| Kuba 167 *Pošetao Mujo mlad* (Stolac) | Budim (Buda) is not Bosnian |
| Kuba 153 *Izginula vojska pod Derventom* (Jajce) | a war song |
| Kuba 292 *A koliko je polje pod Ipekom* (Tešanj) | Ipek (Peć) is outside BiH; an army song |
| Kuba 326 *Ićindija, ja drijemam* (Foča) | a song of hunger, not love |
| Kuba 332 *Dunave, Dunave* (Mostar) | the Danube is not a Bosnian river |
| Kuba 345 *Na prestolu sultan sjedi Harun* (Nevesinje) | Harun al-Rashid, not a Bosnian motif |
| Kuba 110, 115, 116, 117, 134, 136, 137, 152, 169, 170, 173, 177, 180, 182, 312, 346, 348, 413, 474, 487 | sevdah, but the scan or the ornate rhythm not clear enough |
| Kuba 118 *Ljubi se bijeli golub* (Nevesinje) | two voices in bar 3; postponed |
| Kuba 165 *Momak mami djevojku* (Čajniče) | two voices (1/2) in bar 1, grace notes |
| Kuba 160 *Vezak vezla Rosa* (Žepče) | two voices in bar 6, rhythm unclear |
| Kuba 135 *U livadi pod javorom* (Žepče) | one sharp on the second staff, two on the first: C or C# unclear |
| Kuba 168 *A djevojko Nimuško* (Petrovac) | comic song |
| Kuba 113, 119, 120, 146 | religious; village song; comic song; Montenegrin |
| Kuba 121, 122 (Trnovo) | not sevdalinke |
| Kuba 123, 124 (Bihać), 142 (Zenica) | the bars do not add up as printed |
| Kuba 129, 131, 132, 133, 143, 144, 154 | sevdah in doubt (133: a doe and her fawn; 144: a long ballad) |
| Kuba 141 | no place printed |
| Kuba 130 *Vrio nujan sultan Selim* (Banja Luka), 175 *Iz Stambula ferman* (Zenica) | a sultan and his firman, not love |
| Kuba 176 *Osman mi se sprema* (Trebinje) | a war campaign |
| Kuba 158 (Blagaj), 161 (Mostar) *Zvoni zvonce* | a shepherd's song, not sevdah |
| Kuba 174 *Kladila se vila i djevojka* (Kalinovik), 179 *Dumitra* (Blagaj) | a fairy tale; not sevdah |
| Kuba 111 *Aj žarko sunce* (Prozor) | a traveller's song; ornate (fermatas, 16th runs) |
| Kuba 114 *Bosa Rosa* (G. Vakuf) | a pasha's violence, a ballad |
| Kuba 125 *Alibeg se s ljubom zavadio* (Čapljina) | a marital quarrel; in doubt |
| Kuba 126 *Sinoć Lale iz bircuza* (Prozor), 181 *Alaj me je žena dočekala* (Stolac) | comic songs |
| Kuba 127 *S one strane Morave* (Čajniče) | the Morava is not Bosnian |
| Kuba 128 *Bolan leži Đerzelez* (Jezero) | epic hero |
| Kuba 139 *Sjelo momče pokraj vode Save* (Kreševo) | a soldier's song |
| Kuba 140 *Sarhoš pije* (Jajce) | the refrain calls Ivo; in doubt |
| Kuba 178 *Djevojka pitala slavića* (Dolac) | ornate (16th turns, grace notes); pitches not clear enough |
| Kuba 183 *Rasla tunja i turundža* (Tešanj) | bar 1 holds a quarter, the last bar 3/8: the bars do not add up |
| Kuba 185 *Djevojka viče z brda golema* (Jeleč), 202 *Spored rasle do tri jele* (Fojnica) | the refrain calls Maro; Ivo |
| Kuba 186 *Sinoć nam se voda mutijaše* (Jeleč), 197 *Tebe, vraže, u soldate traže* (Goražde), 192 (Jeleč) | soldiers and an army, not love |
| Kuba 187 *Vihar ružu niz polje nosaše* (Travnik) | bars 8 and 9 do not add up in the printed 3/4 (7/8, 4/4) |
| Kuba 188 *Rosa pade na livade* (Gacko), 189 *Majka Mara sjetovala* (Trebinje), 207 *Alaj sam se narumenisala* (Zenica) | Christian names (Mara, Sava; Mara, a kolo; Jovo) |
| Kuba 190 *Star nam dido* (Plevlje) | Pljevlja is outside BiH; a comic song |
| Kuba 193 *Gorom jašu kićeni svatovi* (Jeleč), 201 *Izvedi, brate, seku za ruku* (Mostar) | wedding songs |
| Kuba 194 *Vjetar piri, ružicu pronosi* (Rogatica) | a "1/2" sign over bar 1 and 16th runs: pitch in doubt |
| Kuba 196 *O gjogate, dobro moje* (Banjaluka) | a song to a horse, not love |
| Kuba 198 *Soko leti visoko* (Višegrad) | bar 3: two notes above the staff not clear (A5, G5?) |
| Kuba 199 *Istom legoh* (Konjica), 205 *Fatima lozu sadila* (Rogatica) | a murder ballad; a ballad of a raven and a falcon, in doubt |
| Kuba 200 *Pod onom gorom zelenom*, 206 *Draga mi je draga* (Prozor) | a comic song; names Maruša, in doubt |
| Kuba 203 *Pravo kaži, b'jela lalo* (Konjica) | the text lost after two lines; in doubt |
| Kuba 211 *O čardače, ognjem izgorio* (Mostar) | bars 1 and 5 hold 3/8 in 2/4 |
| Kuba 212 *Na srjed Srjema* (Bugojno) | Srijem, a priest's confession: not Bosnian sevdah |
| Kuba 208 *Alaj mene, sad prolazi vrjeme* (Bihać) | ornate (slurred 16th runs); the last bar holds 4/4 in 3/4 |
| Kuba 213 *Hajde, Kato* (Prozor), 220 *Milka moja* (Kreševo), 227 *Pošetala šumareva Mara* (Jajce), 236 *Kad puhnuše sabazorski vjetri* (Travnik) | Christian names (Kato; Milka, a comic verse; Mara; Mara) |
| Kuba 214 *U Omera više Sarajeva* (Doboj) | bars 1 and 2 hold 6 and 5 quarters in common time |
| Kuba 215 *Čera ovce djevojka* (Zenica) | a shepherd's song, not sevdah |
| Kuba 217 *A moj đogo* (Rogatica) | a song to a horse, Kosovo: not love |
| Kuba 218 *Karanfil se na put sprema* (Gacko), 228 *Polećela dva bijela goluba* (Višegrad) | ornate (32nd runs; triplet turns, fermatas, metre changes) |
| Kuba 221 *Zakucala biogradska banda* (Stolac) | a Belgrade band: not a Bosnian motif |
| Kuba 222 *Kući, lolo* (Pljevlja) | Pljevlja is outside BiH |
| Kuba 223 *Jel ikoga ostavila dika* (Jajce), 224 *Ranjen Lazo* (Glamoč) | Christian names (Milče; Lazo, priests and a cross) |
| Kuba 225 *Kaži pravo, golubice b'jela* (Travnik) | a comic song |
| Kuba 226 *Sastali se čapljinski Tatari* (Čapljina) | a tavern brawl and hajduks, not love |
| Kuba 229 *Na sred Srema* (Zenica) | Srijem is not Bosnian |
| Kuba 231 *Gondže Meho* (Tešanj) | dotted 16th figures under faint beams: rhythm in doubt |
| Kuba 232 *Pružila se sinja magla* (Nevesinje) | the Danube, Sultan Murat at Kosovo: epic, not Bosnian sevdah |
| Kuba 234 *Lijepa ti je u Alage ljuba* (Ljubuški) | bar 5 holds 2/4 in 3/4 |
| Kuba 235 *Dockan pođoh, draga, iz Morića hana* (Čajniče) | bar 3 holds 9/16 in 2/4 |
| Kuba 237 *Kad ja pođem na Bendbašu* (Blagaj) | printed as a Gypsy version with a Turkish verse; ornate |
| Kuba 238 *Košutice, rosna ti si* (Čajniče) | a doe song, as 133: in doubt |
| Kuba 239 *U popove Stojke b'jelo lice* (Dolac) | a priest's daughter, Christian name (as II/678) |
| Kuba 241 *Mlado pastirče* (Krupa) | a shepherd's song, not sevdah |
| Kuba 242 *Oj mladosti luda* (Banjaluka) | a literary text (as I/256): in doubt |
| Kuba 243 *Majka Maru u koštele dala* (Foča), 247 *Razbolje se Jelka* (Bileća), 257 *Pošetala Mara* (Travnik), 259 *Tužna Jelko* (Nevesinje), 261 *San zaspala Mara* (Travnik), 280 *Beg Ivan beg* (Travnik), 289 *Sjaj mjeseče* (Zenica) | Christian names (Mara; Jelka; Mara; Jelka, Janko; Mara, Ivo; Ivan; Stjepo, Jovo) |
| Kuba 267 *O Ilija, bolajlija* (Kalinovik) | Ilija, a Christian name: in doubt (Kuhač II/550, the same text, is in) |
| Kuba 244 *Oganj gori* (Plevlje), 262 *Sjaj mjeseče do zore* (Plevlje) | Pljevlja is outside BiH |
| Kuba 246 *Eto dolje jedno polje* (Jajce) | a doe ballad (as 133), 16th and 32nd runs: in doubt |
| Kuba 248 *Propio se mlad Mehemed* (Stolac), 270 *Hitar pajtun* (Blagaj), 287 *Zapio se Aslan aga* (Travnik) | drinking and tavern songs |
| Kuba 249 (Rogatica), 250 (Čajniče) *Kad Moriće pofataše* | the Morić brothers' arrest: a historical ballad |
| Kuba 254 *Obasjala mjesečina* (Čajniče), 256 *Ja se najmih u daidže* (Blagaj), 275 *Jabuka se sva zeleni* (Višegrad), 278 *Zatekoh se* (Ljubinje), 281 *Meni moja žena* (Žepče) | comic songs |
| Kuba 255 *Ja sam cura šabačka* (Čajniče) | Šabac and the army: not Bosnian sevdah |
| Kuba 264 *Mislila sam, o zlu ne mislila* (Nevesinje) | a Christmas (Božić) gift: in doubt |
| Kuba 265 *Tamna noći, tamna ti si* (Čajniče), 283 *Kad se jangin iz mehane* (Livno) | ornate (grace notes, 32nd runs, fermatas) |
| Kuba 266 *Aman dermandži* (Banjaluka) | a Turkish verse |
| Kuba 271 *Što se sjaje kroz prozorje* (Čajniče) | two voices in bar 5; Rosa, David: in doubt |
| Kuba 272 *Poletio vran gavran* (Gacko), 273 *Kud se spremaš* (Mostar) | car Stjepan; Kojo, Belgrade, two voices: not Bosnian sevdah |
| Kuba 276 *Da naložim suho drvo* (Čajniče), 277 *Što m' se ona sinja magla* (Banjaluka) | no love motif in the printed lines: in doubt |
| Kuba 282 *Oj djevojko moja* (Prozor) | a traveller's song (putnička) |
| Kuba 286 *Više grada Šibenika* (Foča) | Šibenik is not Bosnian |
| Kuba 251 *U polju ruža procvala* (Čajniče) | two lines, no love motif; the key signature (a sharp and a natural) unclear: in doubt |
| Kuba 268 *O jabuko crveniko* (Petrovac) | a girl holds Alibeg's horse: no love motif in the printed lines, in doubt |
| Kuba 269 *Crna zemljo i zelena travo* (Mostar) | smudged scan; bar 3 opens with a whole note or a C sign: the bar does not add up as a note |
| Kuba 290 *Oganj gori uz Neretvu* (Ljubinje) | bar 2 holds 7/8 in 2/4; pashas, viziers and cannons: in doubt |
| Kuba 294 *Dolinom se šetala* (Doboj) | a shepherd lad, a literary text: in doubt |
| Kuba 295 *Ja poznadem, kad se dragi srdi* (Bugojno) | an ikavian village text (diko, vira): sevdah in doubt |
| Kuba 297 *Rosa pade na livade* (Gacko) | the text of 188 (Mara, Sava) |
| Kuba 298 *Djevo, što mi ljubav kratiš* (Ljubuški), 299 *Sitna knjiga* (Čajniče) | literary texts (from the "Lira"; a poem by Prince Nikola of Montenegro) |
| Kuba 300 *Mehemeda mila majka* (Goražde) | two voices (1/2) in bar 2, fermatas |
| Kuba 301 (Nevesinje), 314 (Foča), 316 (Ključ), 318 (Višegrad), 324 (Kiseljak), 340 (G. Vakuf), 359 (Zenica) | Christian names (Jovo, Ana; car Stefan, Stevo; Sima Popović; Damjan, Nikola; Ilko, Milinko, Simo; Ivo; Mandalina, Kalina) |
| Kuba 303 *O djevojko milena* (Žepče) | a crowded run in bar 6, rhythm unclear; a literary text |
| Kuba 306 (Gučja Gora), 339 (Žepče), 349 (Trnovo) | wedding songs and ballads |
| Kuba 307 *Lugom legla trava djetelina* (Kiseljak), 351 *Ječam žele tuzlanske djevojke* (Čapljina), 360 *Sunce hiti* (Banjaluka) | no love motif (mowers; reapers; a bride and her mother-in-law) |
| Kuba 308 (Kalinovik), 320 (Trnovo), 333 (Jeleč), 343 (Stolac), 353 (Trnovo), 357 (Bihać) | kolo songs |
| Kuba 309 *Svi su dani srebrom okovani* (Nevesinje), 329 *Svu noć sam se premolila majci* (Petrovac) | ornate (16th runs, fermatas) |
| Kuba 310 *O moj dragi, u dukatu zlato* (Petrovac) | bar 4 holds 5/8 in 2/4 |
| Kuba 313 *Niti jedem, niti pijem* (Stolac) | an orphan's lament, the sung verse another (Svaka tica lastavica): in doubt |
| Kuba 317 *Doklen ćemo, pobratime* (Glamoč) | a tavern song |
| Kuba 319 *Sinoć meni karahaber dođe* (Foča) | bar 7 holds 9/8 in the printed 5/4 |
| Kuba 322 *Poletila dva bijela goluba* (Čajniče) | no love motif in the printed lines: in doubt |
| Kuba 323 *Trebeviću* (Jajce) | a view of Sarajevo, no love motif; first and second endings: in doubt |
| Kuba 330 *Moj dilbere, pogledaj i mene* (Petrovac) | a grace note and dotted 16th figures: rhythm in doubt |
| Kuba 334 *Po potoku sitna riba* (Jeleč) | bar 2 holds 7/8 in 3/4 |
| Kuba 336 *Ali beg se s ljubom zavadio* | a marital quarrel (as 125): in doubt |
| Kuba 337, 338 (Lipa), 352 (Maglaj) | village two-voice songs (Ive, Mara, Ivan; Ana) |
| Kuba 342 *Sindžirići zveče* (Mostar), 361 *Mila mati, ženi mene mlada* (Trnovo) | comic songs |
| Kuba 350 *Konju kuje Primorac Nikola* (Prozor) | Nikola, Anđe: a ballad |
| Kuba 354 *Kad puhnuše sabazorski vjetri* (Plevlje) | Pljevlja is outside BiH |
| Kuba 355 *Perje, perje* (Zenica) | a game song, ban Štjepan |
| Kuba 356 *Kad ja pođem na Mezalin na vodu* (Višegrad) | a Turkish refrain (sen gel aman, ja ruf aman) |
| Kuba 358 *Raslo jelenče maleno* (Banjaluka) | a deer ballad |
| Kuba 363 (Trnovo), 364 (Travnik), 370 (Bihać), 384 (Konjic), 388, 389 (Goražde), 394 (Trnovo), 399 (Ljubinje), 404 (Doboj), 406 (Krupa), 426 (Visoko) | kolo songs (364: Ivo; 370: a wedding kolo; 384: Jovo; 404: a barracks) |
| Kuba 371 (Kiseljak), 372 (Zenica), 386 (Ljubinje), 401 (Prozor), 402 (Nevesinje), 403, 417, 427 (Jajce), 407 (Ključ), 409 (Livno), 419 (Doboj) | Christian names (Stojka; Jovan beg, Marija; Jozo, Marica; Mara, Jovo; Ivo; Jovančić; Maro) |
| Kuba 365 (Žepče), 396 (Jeleč), 410 (Livno) | one line of text, no love motif |
| Kuba 366 (Žepče), 392 (Kalinovik) | a death and a church; religious |
| Kuba 393 (Ljubuški), 398 (Goražde) | lullabies |
| Kuba 369 (Goražde), 428 (Foča) | the Danube; the Morava: not Bosnian rivers |
| Kuba 378, 416 (Plevlje) | Pljevlja is outside BiH |
| Kuba 379 (Zenica), 383 (Krupa), 387 (Prozor) | Tsar Lazar; hajduk songs |
| Kuba 380 (Jezero), 408 (Mostar) | a murder ballad; a ballad of a wife's marriages |
| Kuba 381 (Gacko), 411 (Nevesinje), 412 (Jeleč) | a shepherd's song; a song of a fawn |
| Kuba 390 (Jeleč), 405 (Bugojno) | two voices |
| Kuba 391 (Lijeska near Višegrad) | rain and a night's lodging, Drago and Mila: in doubt |
| Kuba 397 (Jeleč) | a firman and clothes; the text partly lost, not love |
| Kuba 422 (Višegrad), 425 (Žepče) | wedding songs |
| Kuba 424 (Zenica), 429 (Foča) | travellers meeting a girl; a fairy (vila) |
| Kuba 423 *S Bogom draga ljubezna* (Foča) | two lines; "ljubezna" is not a Bosnian word: in doubt |
| Kuba 367 *Visok igbal imaš* (Čajniče) | bar 4 holds 4/8 in 3/8 |
| Kuba 377 *Evo noćas treća večer* (Foča) | bar 2 holds 7/8 in 6/8 |
| Kuba 382 *Oj vesela veselice* (G. Vakuf; the text pages: Banjaluka) | 5/8: bars 1 and 5 unclear (dotted or not) |
| Kuba 368 *Medet Allah, duge noći* (Rogatica) | a "1/2" sign over bar 1, fermata, metre changes: pitch in doubt |
| Kuba 433 *Vihar ružu* (Foča) | the second line is back in 2/4 with no time signature: bars 5 and 6 hold 2/4 in 3/4 |
| Kuba 434, 440, 502 (St. Majdan), 447 (Kalinovik), 448 (Jajce), 449 (Maglaj), 457 (Trnovo), 459 (Ljubinje), 498 (G. Vakuf), 505 (Sarajevo) | Christian names (Simo, Jovo, Ivo; Ristan, the text of 318; Nikola and a battle; Jovo, Jefimija; beg Ivo, Ante, Stipo; Jovan; Jovanče; Jovan beg; Ilija; Jovan beg, Gjuro) |
| Kuba 454 (Ljubinje), 458, 460 (Čapljina), 461 (Mostar), 462, 467 (Kalinovik), 477 (Zenica), 478 (Goražde), 481 (Foča), 482 (Žepče), 484, 503 (Jeleč), 490 (G. Vakuf), 492 (Višegrad), 493 (Mostar), 504 (Kiseljak) | kolo songs (454: the Danube; 458: Mara; 460: shepherdesses; 461, 481: wedding kolos; 462: Jovan; 490: Ivan beg; 492: Bojana, Radoje; 493: Anuša) |
| Kuba 450 (Rogatica), 455 (Gacko), 480 (Stolac), 485 (Prozor) | wedding songs |
| Kuba 456 (Lipa), 483 (Livno), 495 (Višegrad), 497, 501 (Petrovac), 499 (Zenica) | epic songs and ballads (Kosovo, two voices; Kara Đorđe; Dojčin Petar; a dead son's lament; a sworn brother in Rumelia; a dragon) |
| Kuba 468 (Ljubinje) | Anica builds a church: religious |
| Kuba 437, 466 (Kalinovik) | a comic dialogue of mother and daughter, a village |
| Kuba 445 (Livno) | a nonsense refrain (šandudje, opa opa) |
| Kuba 446 (Kalinovik), 491 (Kalinovik) | a bride and her in-laws; two teasing lines |
| Kuba 442 (Čajniče) | a song of a doe |
| Kuba 472 (Doboj) | a lullaby |
| Kuba 436 (Banjaluka) | a fairy (vila) |
| Kuba 438 (Jajce) | Budim (Buda) is not Bosnian |
| Kuba 444 (Zenica), 453 (Gacko) | "kraj mora", "s mora": the sea, in doubt |
| Kuba 439 (Višegrad) | "ljubezni" is not a Bosnian word, rifles: in doubt |
| Kuba 463 (Zenica), 488 (Bilek), 489 (Čajniče) | one line of text, no love motif |
| Kuba 469 (Zenica), 475 (Visoko) | Turkish refrains, no love motif; a Turkish text |
| Kuba 452 (Gacko), 464 (Trnovo) | two voices in the last bar |
| Kuba 451 *Oj nevene* (Gacko) | bar 1 holds 5/4 in 4/4 |
| Kuba 473 *Ne čudim se mraku ni oblaku* (Stolac) | bars 11, 13 and 14: pitches unclear |
| Kuba 506 *Izvir voda izvirala* (Nevesinje) | bar 1: the second note (below the staff) and the key signature smudged; first and second endings |
| Kuba 507 (Stolac), 515 (Stolac), 516 (Nevesinje), 537 (Nevesinje), 544 (Petrovac), 556 (Doboj), 557 (Trnovo) | war and soldier songs, epic (a ferman calls Alibeg to the army; Hajduk Veljko; Jovan's death; a killing in war; soldiers) |
| Kuba 510 (Fojnica), 511 (Maglaj), 520 (Mostar), 529 (Jeleč), 546 (Konjic), 551 (Foča) | Christian names (Mara Vlahinja and a fairy; Mare, Pero, Bulgaria; Mare, Ivo, Jovo; Jana; Jelena; Jovo, Mara) |
| Kuba 565 *Žalosno mi na prozorju cv'jeće* (Foča) | priests and golden crosses: religious, Christian |
| Kuba 512 (Visoko), 513 (Zenica) | Turkish refrains (bir nanume, aman; benum, sen'a man); 512: hunters, a doe, a kolo |
| Kuba 514 (Zenica), 545 (Žepče) | Budim (Buda) is not Bosnian; shepherd children; Ivanbeg |
| Kuba 522 *Jutros ustah iz dušeka* (Banjaluka) | a literary text (Olgica) |
| Kuba 524 *Soko leti visoko* (Nevesinje) | small notes in bars 3 and 6, grace or sung: rhythm in doubt |
| Kuba 525 (Nevesinje), 561 (G. Vakuf) | the sea and Christian names (Todora and a vojvoda; Mara "preko mora") |
| Kuba 526 *Spored rasle do tri jele* (Fojnica), 547 *Tri su seke govorile* (Jeleč) | one line of text, game refrains (seke, seke stoj; jasiko, rizma, čizma); first and second endings |
| Kuba 528 (Trnovo), 534 (Nevesinje) | two voices (bar 1; bar 3) |
| Kuba 530 (Ključ), 535 (Nevesinje) | wedding songs (svatovska) |
| Kuba 532, 540 (Lipa), 566 (Trnovo) | kolo songs (532: Jovan; 540: Mara, Ivan) |
| Kuba 553 *Uz polje ruža procvala* (Brod) | printed as a Gypsy version (as 237); first and second endings |
| Kuba 554 (Gacko), 555 (Stolac), 558 (Mostar), 559 (Ljubuški) *Karanfile, kara li te majka* | the Danube, the Morava: not Bosnian rivers |
| Kuba 562 *Puhni mi, puhni, ladane* (Čajniče) | dotted 16th figures, several heads between line and space: pitches in doubt |
| Kuba 567 *Dr'ješ li, ščeri* (Trebinje) | first and second endings over the last bar, grace notes in both: which ending to play without the repeat is in doubt |
| Kuba 570 (Višegrad), 593 (Travnik), 620 (Bihać), 622 (Visoko) | Christian names (Lazar, Milka and a wedding; Ivo; Jovo; Manojlo and a wedding) |
| Kuba 572 (Jeleč), 598 (Mostar), 602 (Doboj), 609 (Zenica), 611 (Žepče) | wedding songs (svatovska) |
| Kuba 573 (Jeleč), 574 (Banjaluka), 594 (Jeleč), 624 (Jeleč) | ornate (dotted 32nd and 16th runs, grace notes) |
| Kuba 575 *Sarajlije, zlatne pamazlije* (Jeleč), 599 (Trebinje) | comic songs (the towns' nicknames; selling the old mother) |
| Kuba 576 *Koliko se ja zaklinjah* (Trebinje) | one stanza on wine; triplets |
| Kuba 577 (Doboj) | a shepherd song (Maro, Jovo) |
| Kuba 578 (Doboj), 581 (Nevesinje), 585 (Krupa), 613 (Konjica) | kolo songs |
| Kuba 579 *U Agana* (Trnovo) | bar 1 adds up to 7/16 in 2/4: the first note has no dot (bar 5 has it) |
| Kuba 580 *Poletila dva goluba* (Prozor) | a Turkish refrain (gjuzel karagjuzel); its text is 279's |
| Kuba 582 (St. Majdan) | the sea, Mara, wedding guests |
| Kuba 583, 584 (Mostar), 604 (Sarajevo), 626 (Visoko) | one line of text on the text pages |
| Kuba 586 *Tri divojke smilje posipale* (Prozor) | a village mowing riddle, ikavian, no love motif: in doubt |
| Kuba 587 (Kalinovik), 600 (Žepče) | lullabies |
| Kuba 588 (Kalinovik) | religious, Christian (Mare, church, priest) |
| Kuba 589 *Sanak zaspala Ajka gospoja* (Banjaluka) | a ballad: the slave Kumra casts spells to bring the bey: in doubt |
| Kuba 590 (Krupa), 623 (Travnik) | epic and war songs (Jovo, Đorđe, executioners; an army at Loznica) |
| Kuba 595 *Kolika je Jahorina planina* (Višegrad) | bar 17 holds 3/8 in 2/4; a Grave in the middle |
| Kuba 596 (Maglaj) | a riding song (ravna, kroz šumu): Ali beg brings a girl home past a stepmother; text partly lost |
| Kuba 597 (Čapljina), 619 (Nevesinje) | the sea (a lemon "kraj mora"; a doe, "preko mora") |
| Kuba 603 (G. Vakuf), 608 (Nevesinje) | two voices (bars 1-2; the last two bars) |
| Kuba 606 *Kad se jangin iz mejhane* (Glamoč) | a tavern (mejhana), a "haj demka" refrain, grace notes |
| Kuba 607, 616, 621 (Plevlje) | Pljevlja is outside BiH |
| Kuba 610 *Drag me gleda* (Trnovo) | 5/4 and 4/4 printed together, a grace note, a doubled last head; a slanted scan |
| Kuba 614 *Kolika je Miler bašča* (Trebinje) | Turkish refrain words (of jangina man), 32nd runs, 5/4 and 4/4 |
| Kuba 615 *Neznaš diko, kako srce gori* (Stolac) | bar 2 holds a dotted half in 2/4; bar 5 a head without a stem |
| Kuba 617 *A moj dragi jedan lafedžija* (Kalinovik) | the last bar holds 2/8 in 2/4, with no pickup |
| Kuba 618 *Bosioče moj zeleni* (Čajniče) | bar 15 ends with four 32nds (a written turn): 1/8 short in 2/4 |
| Kuba 625 *Istrgoh stručak sa zemlje* (Jajce) | 4/4, 3/4 and 2/4 printed once at the start: the bar lengths can't be checked |
| Kuba 627 *Kad ja pođem na Bendbašu* (Ljubuški) | bars 2 and 7 hold 5/8 in 2/4 |
| Kuba 628 *Soko bira, gdje će naći mira* (Bihać) | its text is 62's: an epic (Miloš and Marko, twelve heads cut off) |
| Kuba 629 (Visoko), 631 (Fojnica, the text of 629), 636 (Bihać), 641 (Trnovo), 646 (Bileća), 647 (Čapljina), 648 (Trebinje), 672 (Goražde), 675 (Kreševo) | Christian names (Mara; Jovo, Mara; Djepa Mara, Jovo; Jovo, Ana; Mujo and Mara; Djepa Mara; Ana, Ivo, Ante) |
| Kuba 630 (Stolac), 671 (Krupa) | wedding songs (svatovi) |
| Kuba 632 *Oprema se na Doljane Salko* (Prozor) | a ballad: the girl is given to another, he draws two pistols |
| Kuba 633 (Konjica), 686 (Foča) | shepherd songs (pastirče) |
| Kuba 634 *Lipa je ono za boga djevojka* (Jezero), 649 *Polećela dva bijela goluba* (Višegrad), 653 (Čajniče), 655 *Ja se zakleh* (Žepče), 659 *Razboljeh se* (Stolac) | ornate (16th and 32nd runs, dotted 32nds); 659's text page is a pasha's wife's death |
| Kuba 635 *Curo moja* (Nevesinje) | a nonsense refrain (bringa, bringa, tiririri, ta-ta bron) fills half the tune |
| Kuba 637 *Rukavice pletene* (Trnovo), 638 (Blagaj, the text of 637), 650 *Pila bi rakiju* (Blagaj), 678 *Propio se sarhoš aga* (Banjaluka) | comic songs (a list of what to do with each thing, Lenka; kissing Haki, Jusuf, the kadija; a drunkard sells his mother, Budim) |
| Kuba 639 (Mostar, the text of 640), 640 (Prozor), 645 (Nevesinje), 660 (Stolac), 688 (Stolac) | epic and war songs (vile wound Ivo; a hero and his horse; Sulejman at Belgrade; a ferman calls Ali-beg to the army) |
| Kuba 643 (Trebinje), 644 (Zenica) | a ballad of a young wife and her cruel mother-in-law, no love motif |
| Kuba 651 (Čajniče), 661, 662 (Stolac), 663 (Stolac, Igračica), 666 (Doboj) | kolo and dance songs |
| Kuba 652 (Bihać), 673 (Žepče), 689 *Karanfile* (Stolac) | one line of text on the text pages (689's text is 558's: the Danube, the Morava) |
| Kuba 656 *Palo inje na voće* (Konjica) | the plate sings "Milko, Milčice": a Christian name, in doubt |
| Kuba 657 *Kod rodila viš-višnjica* (Zenica) | the plate sings a harvest call ("žetvan je … ustaj ne spavaj"): a work song; only the text page is a love dialogue |
| Kuba 664 (Čapljina) | Christian names (Janja, Nike) and a refrain the text page marks unclear |
| Kuba 665 *Evo ima devet godin dana* (Ljubuški) | a wife's curse on her in-laws, no love motif |
| Kuba 667 *Anka šeta kroz sred Sarajeva* (Fojnica) | Anka: a Christian name, in doubt |
| Kuba 668 *Pošetale stambulske hanume* (Ljubuški) | Turkish refrain words on the plate; Istanbul |
| Kuba 670 *Oj Savice* (St. Majdan) | the Sava, soldiers, Milče |
| Kuba 674 *Pjevaj mi, sivi sokole* (Zenica) | bar 6's pitches could not be settled |
| Kuba 680 *Majka Fatu na daleko dala* (Stolac) | a wedding journey ballad (two deveri killed) |
| Kuba 682 *Dok se spremi i sunce ogrija* (Čajniče) | a ballad: Zalim falls asleep and loses horse, falcon and girl; dotted figures throughout: in doubt |
| Kuba 683 *Posla majka Rajka* (Čajniče) | a tavern (a young krčmarica), Rajko |
| Kuba 684 *Raslo jelenče* (Nevesinje) | an animal song (a fawn) |
| Kuba 687 (Plevlje) | Pljevlja is outside BiH |
| Kuba 690 (Trebinje), 745, 746 (Foča), 756 (Stolac), 776 (Kiseljak), 777 (Maglaj), 778 (Ljubuški), 782 (Nevesinje), 790 (Krupa), 795 (Zenica), 801 (Ključ), 808 (Kiseljak), 809 (Doboj), 810 (Trebinje), 820 (Maglaj) | wedding songs (svatovske, uz tepsiju; 756: a dead bride) |
| Kuba 692 (Žepče) | Budim, Pešta, Ivo, a soldier |
| Kuba 693 (Travnik), 709 (Zenica), 797 (Bilek), 803 (Fojnica) | religious (a priest's confession; Stojan made a Turk; Bogorodica; a church) |
| Kuba 694 (Bugojno), 702 (Čajniče), 710 (Foča), 796 (Bugojno) | no love motif (an orphan and a swallow; a girl challenges the sun; Džulihana embroiders; an unfinished text) |
| Kuba 695 (Trnovo) | a peahen and the Sava |
| Kuba 696 (Kreševo) | one line of text; the plate sings the Sava; 16th runs |
| Kuba 697 (Čajniče), 699 (Bugojno, the plate sings Jelo), 704 (Foča), 717 (Čajniče), 721 (Bihać), 738 (Stolac, the plate sings Lenka), 743 (Blagaj), 750 (Bihać), 751 (Jajce), 757 (Ljeska), 758 (Rogatica, also Budim), 760 (Ljeska), 775, 779 (Parežević), 791 (Jezero, the plate sings Anka), 802 (G. Vakuf), 804 (Nevesinje), 819 (Maglaj) | Christian names |
| Kuba 698 (Stolac) | triplets and metre changes; bar 1's mark unclear: pitches not settled |
| Kuba 700 (G. Vakuf), 714 (Stolac), 731 (Žepče), 739-742 (Čapljina, Trnovo, Čajniče), 753 (Žepče), 767 (Prozor), 771 (Gučja gora), 784 (Bileća), 811 (Čapljina), 825 (Višegrad), 826 (Trebinje) | ballads and epic songs (a brother kills the tsar's nephew; Hasan aga and a vila; an elopement; a sister kills her brother; a tied girl; Muharem beg and a vila; Ivo; a dragon; incest; 826: beg Ljubović woos a widow in riddles, in doubt) |
| Kuba 701 (Ključ), 705 (Stolac), 711 (Goražde), 744 (Nevesinje), 752 (Stolac), 781 (Stolac) | ornate: 16th and dotted figures throughout (705, 744 and 781 in doubt) |
| Kuba 706 (Doboj), 715 (Zenica), 754 (Blagaj), 765 (Čapljina), 827 (Travnik) | soldier and war songs (the tsar's army; graničari; Karađorđe) |
| Kuba 707 (Jeleč) | bars 1-2 hold 3/4 under C: the bars do not add up |
| Kuba 708 (Foča), 768 (Kalinovik), 786 (Brod), 792 (Jajce) | the sea (786: a riddle) |
| Kuba 712 (Gacko), 718 (Zenica), 724 (Goražde), 725 (Trnovo), 727 (Krupa), 735 (Rogatica), 736 (Čapljina), 737 (Mostar), 748 (Čajniče), 764 (Glamoč), 773 (Rogatica), 814 (Maglaj) | one line of text on the text pages (735 and 736 point to 219, 737 to 738, 748 to 728) |
| Kuba 713 (Čapljina) | a nonsense refrain ("džido dži do more džidijo") |
| Kuba 716 (Plevlje) | Pljevlja is outside BiH |
| Kuba 719 (Trebinje), 720 (Foča), 769 (Nevesinje) | comic songs (769: a tavern) |
| Kuba 723 (Jeleč) | two voices |
| Kuba 729 (Blagaj) | two lines of text |
| Kuba 733 (Trnovo), 734 (Jeleč) | Kosovo and blood; Hranjen, Jelenka |
| Kuba 749 (Mostar) | 3/2 and C: the opening bar's metre and pitches could not be settled |
| Kuba 759, 761 (Ljeska) | village songs without sevdah motifs (761: gendarmes); in doubt |
| Kuba 762 (Ljeska), 772 (Gučja gora), 774 (Jeleč), 785 (Krupa), 787, 789 (Ključ), 799, 800 (Zenica), 805 (Doboj), 807 (Bugojno), 828 (Doboj) | kolo and dance songs |
| Kuba 763 (Ljeska) | Marko and the Morava |
| Kuba 766 (Petrovac) | the plate sings "aj Dunavo": the Danube |
| Kuba 770 (Doboj), 798 (Maglaj), 806 (Sarajevo), 812 (Nevesinje), 821 (Prozor), 822 (Maglaj), 823 (Ključ) | lullabies |
| Kuba 780 (Nevesinje) | a hajduk song |
| Kuba 783 (Mostar) | eighth-note pitches in bars 4 and 9 could not be settled |
| Kuba 793 (Ključ) | staff 2 opens with a sign that adds up only as a rest; in doubt |
| Kuba 794 (Nevesinje) | the plate sings Salka Sarajevka, the text page Savka, Joka and Jovin dućan: Christian names, in doubt |
| Kuba 817 (Gacko), 818 (Višegrad) | a prisoner's death song |
| Kuba 824 (Jeleč) | Turkish-like refrain words |
| Kuba 829 (Lipa) | Zemun, soldiers; sung by two girls' voices |
| Kuba 830 (Prozor) | bar 4 is blotted in the scan: pitches not settled |
| Kuba 831, 860 (Žepče), 844, 858 (Jeleč), 879 (Doboj), 887 (Mostar), 893 (Trebinje) | wedding songs (svatovske, svadbeni, a wedding kolo) |
| Kuba 834 (Žepče), 839 (St. Majdan), 843 (Bugojno), 852 (Čapljina), 854 (Nevesinje), 859 (Kreševo), 861 (Fojnica), 862 (Sarajevo), 864 (Konjica), 868 (Trebinje), 869, 872 (Stolac), 870 (Blagaj), 875 (Mostar), 878 (Fojnica), 891 (Trebinje, also Budim), 896 (Nevesinje), 904 (Ključ), 906 (Kreševo), 910 (St. Majdan), 915 (Nevesinje), 923 (Zenica), 929 (Ključ), 934 (Trebinje), 945, 947 (Foča), 963 (Višegrad), 964, 965 (Čajniče) | Christian names |
| Kuba 836 (Rogatica), 881 (Glamoč), 890 (Višegrad), 899 (Bihać), 943 (Čajniče) | comic and tavern songs |
| Kuba 837 (Ribnik), 846 (Gacko), 857 (Nevesinje), 880 (Bugojno), 898 (Prozor), 900 (Ljubuški), 901, 954, 956 (Bilek), 908 (Jezero), 922 (Stolac) | ballads and epic songs (Marko; the Morići; a vila's town; Hasanaga's sister; a killing; incest; a prisoner freed by his sister; a drowning) |
| Kuba 842 (Prozor), 845 (Bugojno), 865 (Jeleč), 877 (Gučja Gora), 925 (Ljubuški), 926 (Žepče), 940 (Žepče), 942 (Krupa) | places outside BiH or the sea (Srijem; the sea; Biograd; the Morava; Carigrad) |
| Kuba 847 (Čajniče) | an art poem (Zmaj Jovan) |
| Kuba 848 (Trnovo), 884 (Nevesinje), 916 (Čapljina) | religious (an altar, saints, Bogorodica) |
| Kuba 850, 851, 867, 892 (Foča), 853 (Mostar), 863 (Sarajevo), 874 (Žepče), 876 (Stolac), 889, 921 (Jeleč), 894 (Doboj), 897 (Glamoč), 907, 957 (Trebinje), 914a (Čapljina), 919 (Ljubuški), 935 (Goražda), 938 (Gacko), 944, 946 (Nevesinje), 950 (Blagaj) | one to three lines of text on the text pages (863: the rest "in Lira") |
| Kuba 856 (St. Majdan), 882 (Žepče), 911 (Zenica), 913 (Bilek), 918 (Bihać), 920 (Jeleč), 951 (Blagaj) | kolo, dance and game songs |
| Kuba 866 (Jeleč), 886 (Travnik), 927 (Ljubinje), 928 (Žepče), 948 (Jeleč) | no love motif (a raven and the sultan; a falcon; a killing, the text lost; an orphan and a swallow; a girl's dress) |
| Kuba 871 (Trebinje), 955 (Doboj) | prisoner songs |
| Kuba 885 (Visoko) | Turkish words |
| Kuba 909, 936 (Ključ), 949 (Foča) | lullabies |
| Kuba 832 (Jajce) | bar 1: a 3/4 and a C sign, dotted-16th groups; rhythm not settled (also a variant of 605) |
| Kuba 833 (Jeleč) | bar 2 holds 8/8 under 2/4 (no bar line) |
| Kuba 835 (Čajniče) | bar 14: the second eighth sits between D and E |
| Kuba 838 (Višegrad) | pickup: both eighths sit between lines (B or A, C or D) |
| Kuba 840 (Nevesinje), 873 (Gacko), 931 (Čajniče), 932, 933 (Čapljina), 939 (Banjaluka), 952 (Stolac), 961 (Banjaluka), 962 (Višegrad) | ornate: 16th or 32nd runs |
| Kuba 841 (G. Vakuf) | bar 1: the two quarters sit between C and B |
| Kuba 849 (Foča) | bar 1: the eighth after the dotted quarter sits between E and F sharp |
| Kuba 855 (Krupa) | bar 8: the beamed eighths sit between A and G under a blotted beam |
| Kuba 883 (Žepče), 888 (Višegrad), 937 (Foča) | two voices (883: a two-note chord at the end; 888: staff 3; 937: bars 1 and 10) |
| Kuba 895 (Petrovac) | bar 1: the first eighth sits between D and E |
| Kuba 902 (G. Vakuf) | staves 2-3 print no key signature: the half-note B in bar 5, flat or natural, not settled |
| Kuba 903 (Jajce) | bar 4: the second eighth prints a sharp and a flag but no head |
| Kuba 914b (Čapljina) | the plate's 914 sings 914a's words; no tune of its own (and 16th runs) |
| Kuba 924 (Žepče) | bars 3-4: the eighths add up to neither the printed C nor 5/4 |
| Kuba 941 (Čajniče) | last bar: the final note is a blot after an eighth rest; the bar reads 7/8 under C |
| Kuba 953 (Čapljina) | bar 2: the first 16th is blotted into a second head-like mark |
