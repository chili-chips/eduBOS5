[< Prev: Soundmind step 9: the arranger, on one chip](../LAB_9---Arranger/README.md) · [Back to **Soundmind**](../README.md) · [Next: Soundmind bonus 2: a spectrogram on the MAC >](../BONUS_2---Spectrogram/README.md)<!-- nav -->

# Soundmind bonus 1: which instrument? A correlator first

Before you train a network, ask what a simpler tool can do. Here the job is to name the instrument that plays a note: accordion, clarinet, saz, violin or voice. The simple tool is a **correlator**: one template a instrument, and the note goes to the template it matches best. The network is lab 22's kind: int8 dense layers, trained in PyTorch. Both run on the same notes, in C on eduBOS5 and on step 3's MAC array.

<div align="center">
  <img alt="Which instrument? A correlator first. 1. Five fingerprints: the mean levels of the first 32 harmonics of each instrument, accordion, clarinet, saz, violin, voice. 2. The correlator is one layer: a violin note never seen, times each template, added up: 5 dot products on the MAC, one layer; violin wins with 35,951, the others 33,663 to 35,088. It needs no division: each template has its mean taken off, so the note's mean drops out; all have the same length, so none wins by size; so q times t ranks as the normalised cross-correlation. 3. How many examples: test notes right against training notes a instrument, 1 to all: the correlator and the network climb together from 27 % to 40 % up to 16 examples; with all of them the correlator reaches 45.5 %, the network 58 %. On the 769 test notes: the correlator 45.5 %, 160 bytes, no training; the network 59.0 %, 760 bytes, 400 passes of training; clocks a note, CPU and MAC: the correlator 5,763 and 562, the network 23,285 and 683" width="100%" src="../0.doc/lab22-bonus-correlator.png">
</div>

## A note's fingerprint

A note here is 100 ms of a recording at one pitch. Its fingerprint is the level of each of its first 32 harmonics, in dB under the strongest, averaged over the note: step 1's [`harmonics.py`](../LAB_1---Int8C/harmonics.py) measures them. 0 dB becomes 127, -48 dB or less becomes 0: 32 bytes a note.

**Fair data.** [`correlator.py`](correlator.py) cuts up to 6 notes from each recording in [`0.data`](../0.data) (CC0 and CC BY). The split is by recording, not by note: every third recording is for the test. So no test note comes from a recording a model learned from. The ud has 5 recordings, too few to split, so it stays out.

| | Accordion | Clarinet | Saz | Violin | Voice |
|---|---|---|---|---|---|
| to learn from | 284 | 144 | 396 | 378 | 371 |
| to test | 132 | 66 | 192 | 190 | 189 |

The instruments have different counts, so the scores weigh each one the same (*balanced accuracy*). A blind guess gets 20 %.

## The correlator

Slide nothing, just compare: the note's 32 numbers times a template's 32, added up. That is the matched filter of [One circuit, three names](../README.md#one-circuit-three-names), with the template as the coefficients.

- **The template** is the mean fingerprint of an instrument's training notes. No training: one pass of adding up.
- **Its mean is taken off**, so the sum of each template is 0. Then the note's own mean drops out of the dot product, as a correlation needs.
- **All templates have the same length**, so none wins by being large. The note's length scales all five scores alike.
- So the plain dot product ranks the instruments just as the **normalised cross-correlation** does. No square root, no division on the chip.

On the MAC it is one dense layer: 5 rows of 32, no bias. The CPU reads 5 sums and keeps the largest.

## The network

32 inputs, 16 ReLU units, 5 outputs: 592 int8 weights, trained on all the training notes in PyTorch, then quantized as in step 1 (a scale a row). On the MAC: two layers, the hidden one written back into X.

## Run it

```sh
python3 BONUS_1---Correlator/correlator.py eval     # accuracy on the test notes, bytes
python3 BONUS_1---Correlator/correlator.py curve    # accuracy against examples a instrument
python3 BONUS_1---Correlator/correlator.py train    # the network: classify.pt
python3 BONUS_1---Correlator/correlator.py table    # the C tables: instrument_table.h
bash BONUS_1---Correlator/2.sim/run-sim.sh          # the firmware on step 3's chip (Verilator)
```

The firmware, [`instrument.c`](../../../4.sw/examples/instrument.c), names 160 test notes (32 a instrument: they fit IMEM) four ways: the correlator and the network, each in C and on the MAC. It checks the MAC against the C; [`run-sim.sh`](2.sim/run-sim.sh) checks every pick against `correlator.py expect`, its twin in Python. It runs on step 3's chip, [`lab_22_3.sv`](../LAB_3---MacArray/1.gowin/src/lab_22_3.sv), and its bench: no new RTL, so step 3's bitstream runs it.

## Results

Bit for bit: all 160 picks of each model, C, MAC and Python alike. Accuracy from `correlator.py eval` on all 769 test notes; clocks from the chip bench, N = 8.

<table>
  <tr><th></th><th>📐 Correlator</th><th>🧠 Network</th></tr>
  <tr><td>🎯 <b>Test notes right</b>, balanced</td><td>45.5 %; from one example each, 29 %</td><td><b>59.0 %</b> (float 58.9 %)</td></tr>
  <tr><td>🎯 <b>The 160 on the chip</b></td><td>69 right</td><td>86 right</td></tr>
  <tr><td>📚 <b>What it learns from</b></td><td>a mean: one pass, no training</td><td>400 passes of training, all 1,573 notes</td></tr>
  <tr><td>💾 <b>Bytes</b></td><td>160: 5 templates of 32</td><td>760: 592 weights, 21 scales and biases</td></tr>
  <tr><td>⏱️ <b>Clocks a note</b>, CPU</td><td>5,763</td><td>23,285</td></tr>
  <tr><td>⚡ <b>Clocks a note</b>, MAC</td><td>562: 10x</td><td>683: 34x</td></tr>
  <tr><td>🔍 <b>You can read it</b></td><td>yes: each template is a spectrum</td><td>hardly: 592 numbers</td></tr>
</table>

**How many examples does each need?** Test notes right, against training notes a instrument (`correlator.py curve`, 10 draws each):

| Examples a instrument | 1 | 2 | 4 | 8 | 16 | 32 | all |
|---|---|---|---|---|---|---|---|
| 📐 correlator | 26.7 % | 32.2 % | 36.4 % | 39.2 % | 39.5 % | 43.5 % | 45.5 % |
| 🧠 network | 27.9 % | 32.7 % | 36.9 % | 38.9 % | 39.8 % | 46.8 % | **57.8 %** |

Up to 16 examples, they tie: with so few, a network can only learn the mean, and the mean is the template. Past 32, the network pulls away: it learns that a violin's high notes look different from its low ones, which one template can't hold. Per instrument the correlator is worst on the voice (17 %): a sung "a" and "o" have different fingerprints, and their mean is neither.

💡 **How to choose:** start with the correlator. It needs one example, no training, 160 bytes, and you can read its templates. Take the network when you have hundreds of examples and the classes vary inside (vowels, registers). The correlator stays as the baseline it must beat.

**Room to grow.** Neither is good yet: the fingerprint ignores the pitch, and a note's harmonics change with it. [Bonus 2](../BONUS_2---Spectrogram/README.md) gives both models features made on the chip, from the samples.

## Try it yourself

- One template is a mean. Try two a instrument, low and high notes (*k-means*), and keep the best match: does the gap to the network close?
- Add the pitch as a 33rd input to the network.
- Make the template from one example only (`one_example()`): which instrument suffers most?

## Read more

- [Matched filter](https://en.wikipedia.org/wiki/Matched_filter) and [cross-correlation](https://en.wikipedia.org/wiki/Cross-correlation) (Wikipedia).
- [Nearest centroid classifier](https://en.wikipedia.org/wiki/Nearest_centroid_classifier): the correlator's other name in ML.
- [Timbre](https://en.wikipedia.org/wiki/Timbre): what tells two instruments apart on the same note.

[Next: Soundmind bonus 2: a spectrogram on the MAC >](../BONUS_2---Spectrogram/README.md)<!-- nav -->

-----------
#### End-of-Document
