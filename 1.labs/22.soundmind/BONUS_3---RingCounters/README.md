[< Prev: Soundmind bonus 2: a spectrogram on the MAC](../BONUS_2---Spectrogram/README.md) · [Back to **Soundmind**](../README.md) · [Next: 23. USB >](../../23.usb/README.md)<!-- nav -->

# Soundmind bonus 3: ring counters in hardware

Step 6 put the MAC's inputs in a ring. Its outputs still land in R, and the CPU must read each one before the next push writes over it. Here the outputs also go into a **queue**: 16 slots that the MAC array fills and the CPU empties. The hardware keeps two counters, **entries** (results that wait) and **free** (room left), so the firmware never keeps a pointer. What happens when the queue is full, and how the CPU finds out, is **flow control**.

<div align="center">
  <img alt="Ring counters in hardware. 1. The queue: 16 slots in a ring, a write pointer where the array writes the next result, a read pointer at the oldest, which the CPU pops; and two counters, entries and free, which the CPU reads in one register. Pointers alone cannot tell empty from full: both are wp = rp. 2. Flow control: the firmware pushes as many samples as there is room, less one for the push still on its way, then pops as many as entries says: 512 samples in 37 bursts. A result with no room is dropped, since the array has no stall, and the drop sets a sticky overflow flag, which stays up until the CPU writes 1 to it. 3. The planted bug: the pointers wrap one slot early, 15 slots while the counters count 16, so the 16th result writes over the oldest. Only a full and wrapped queue shows it; the bench finds 325 errors in 19,675 checks, and 443 in 22,265 for the second bug, a valid bit one result early. 4. Two helpers for the CPU: push-and-pop, one read whose address carries the sample, lw at 0x6004_0400 + 4 x sample; and popv's word, bit 31 valid over the result's 31 bits, so the CPU pops until bit 31 is 0. Clocks a sample: step 6 42, by the counters 60, by the valid bit 59, by push-and-pop 34, by both 40" width="100%" src="../0.doc/lab22-bonus-counters.png">
</div>

## The queue

[`mac_queue.sv`](../../../2.rtl/1.lib/nn/mac_queue.sv) sits on step 3's array output: each result goes into R, as before, and into the next free slot. A read of the **pop** register returns the oldest result and takes it out. Five registers more than step 6, and a window ([`macq.rdl`](1.gowin/src/macq.rdl), PeakRDL):

| Register | Fields | What it does |
|---|---|---|
| `outq` | `en`, `size`, `pushpop`, `pop_valid` | the queue on; its size, 16; which [helpers](#two-helpers-for-the-cpu) the chip has |
| `counts` | `entries`, `free` | results that wait, room left: kept by the hardware |
| `flags` | `overflow` | sticky: a result was lost; write 1 to clear |
| `pop` | `data` | the oldest result, out of the queue; 0 when empty |
| `popv` | `data`, `valid` | as `pop`, with a valid bit in bit 31 (`PLUS_POP_VALID`) |
| `pushpop` | 256 words, 1 KB above R | a read of word x pushes sample x and pops: `popv`'s word, or `pop`'s without it (`PLUS_PUSHPOP`) |

**Why counters, not just pointers.** With a write pointer `wp` and a read pointer `rp`, the queue is empty when `wp = rp`, and full when `wp = rp` too. Software usually spends a slot, or an extra bit, to tell them apart, and subtracts round the end. Here `entries` and `free` are flops: on a write `entries` goes up and `free` down, on a pop the other way, and neither moves when both happen in one clock. The CPU reads both in one access.

**Back-pressure, or a drop.** A queue between two parties has three choices when it is full: hold the writer back (back-pressure), drop the new item, or write over the oldest. The MAC array has no stall: its pipeline runs to the end once a layer starts. So the queue drops, and says so: a drop sets **`flags.overflow`**. The flag is **sticky**: it stays up until the CPU writes 1 to it (a written 0 leaves it). The CPU can look late and still see every loss; it can never clear a loss it did not see by accident. The back-pressure lives in the firmware: it reads `free` before it pushes.

## The firmware

[`fir_queue.c`](../../../4.sw/examples/fir_queue.c) runs step 6's FIR filter on the same clarinet, with the queue:

```c
while (out < FIR_SAMPLES) {
  uint32_t room = mac_free();
  room = room > 1 ? room - 1 : 0;  // the last push may still be on its way
  for (; room > 0 && in < FIR_SAMPLES; room--) mac_push(fir_x[in++]);
  for (uint32_t n = mac_entries(); n > 0; n--) y_mac[out++] = (int8_t)mac_pop();
}
```

It runs the same stream three more ways, with the [helpers](#two-helpers-for-the-cpu), each against the CPU's own filter. Then it overflows on purpose: 19 pushes into 16 slots, no pops. The flag must be up, `entries` 16 and `free` 0; the flag must fall on a write of 1; the 16 kept results must be the first 16, in order; an empty pop must read 0, and an empty `popv` too. The driver is [`mac_queue.h`](../../../4.sw/drivers/mac_queue.h), on top of step 6's.

## Two helpers for the CPU

The queue's 18 extra clocks are bus accesses and loops, not MAC work. Two small helpers in hardware win them back. Each is a parameter of `macq_soc`, and `outq` tells the firmware which ones the chip has. The lab's chip has both.

**Push-and-pop** (`PLUS_PUSHPOP`): one access pushes a sample and pops the oldest result. On eduSOC's bus ([`soc_if`](../../../2.rtl/3.eduSOC/soc_if.sv)) an access is a write or a read, never both, and a store brings no data back. So it is a read, and its address carries the sample: word x of a 1 KB window above R, `0x6004_0400 + 4 × x`. Latching the sample in a register first would take a write and a read again, like step 6. The read waits for the last layer, as a push does, so it always finds the result of the sample before.

**A valid bit** (`PLUS_POP_VALID`): `popv` pops like `pop` does, but sets bit 31 when the word is a result. The result sits in the 31 bits below. Push-and-pop returns the same word. The CPU pops until bit 31 is 0: one `bgez`, and no counter read.

```c
for (uint32_t in = 0; in < FIR_SAMPLES; in++) {  // both: one loop, one read a sample
  uint32_t w = mac_pushpop(fir_x[in]);
  if (mac_valid(w)) y_mac[out++] = (int8_t)w;
}
while (out < FIR_SAMPLES) { ... }                 // then popv until the last ones are in
```

The four ways, on the same 512 clarinet samples:

- **By the counters, 60:** as above.
- **By the valid bit, 59:** pop until a word is not valid. Then at most one result is still on its way, so the room is known with no read. Each burst trades its counter read for one empty pop, and both loops stay.
- **By push-and-pop, 34: faster than step 6.** One read and one loop a sample. And the layer's 13 clocks are hidden: step 6's read of R waits for the layer, while push-and-pop finds the result ready, because the layer ran as the CPU stored the last result and looped. The firmware must know the lag, though: one result a sample, one sample late.
- **By both, 40:** the valid test costs 6 clocks a sample (a branch and the output's index). In return the loop doesn't depend on the lag. It keeps what is valid, whatever the layer's rows are, and after any pause.

So both together come in under step 6 (40, not 42), and keep the queue's 15 results of slack.

## The planted bug

`mac_queue #(.BUG(1))` wraps both pointers after slot 14, not 15: one off by one at the wrap. The queue then has 15 slots, but its counters count to 16. Below 15 results both pointers wrap alike and nothing shows. The 16th result lands on slot 0, over the oldest, and the next pop returns the wrong number. A test that never fills the queue passes this bug. So [`tb_queue.sv`](2.sim/tb_queue.sv) pushes random bursts, 0 to 3 past the room, and pops random counts, some past empty; after each burst it checks both counters, the flag and each pop against a model. With the helpers on, some pushes are push-and-pop reads and some pops read `popv`, each checked word for word.

`BUG = 2` plants a bug in the valid bit: it looks at the queue *after* this pop (`entries > 1`), not at the word it rides with. A plausible slip, since "not empty" often means the next state. The last result then reads as not valid. A firmware that pops until valid = 0 stops one short, and that pop's result is gone. Only a pop from a queue of one shows it; the bench drains the queue often enough to hit it.

## Run it

```sh
bash BONUS_3---RingCounters/2.sim/run-sim.sh          # the queue (4 widths, the helpers), the bugs, the chip
bash BONUS_3---RingCounters/1.gowin/run-gowin.sh prep # then, in PowerShell: gw_sh run-gowin.tcl
```

[`run-sim.sh`](2.sim/run-sim.sh) runs `tb_queue` with both helpers, with JanusHDL (N = 8) and Verilator (N = 4, 8, 16, 32); then N = 8 with neither and with each alone; then `BUG = 1` and `BUG = 2`, which must fail; then the chip, [`lab_22_b3.sv`](1.gowin/src/lab_22_b3.sv), with `fir_queue.c`, every output against step 6's `fir.py expect`.

## Results

<table>
  <tr><th>Bench</th><th>Result</th></tr>
  <tr><td>✅ tb_queue, both helpers, N = 4, 8, 16, 32; JanusHDL and Verilator</td><td>PASS: 0 errors, about 22,000 checks, 300 overflows, 3,600 push-and-pops and 4,900 popv reads each</td></tr>
  <tr><td>✅ tb_queue, N = 8: neither helper, push-and-pop alone, the valid bit alone</td><td>PASS: 0 errors in 19,675, 22,160 and 20,167 checks</td></tr>
  <tr><td>✅ tb_queue, BUG = 1, no helpers</td><td>FAIL, as it must: 325 errors in 19,675 checks; the first at the first full queue</td></tr>
  <tr><td>✅ tb_queue, BUG = 2, both helpers</td><td>FAIL, as it must: 443 errors in 22,265 checks; the first in the second burst, a popv on the last result</td></tr>
  <tr><td>✅ the chip, fir_queue.c</td><td>PASS: 512 samples as NumPy's, all four ways; the overflow test ok</td></tr>
</table>

<table>
  <tr><th></th><th>⏱️ Clocks a sample</th><th>💾 Its loop</th></tr>
  <tr><td>step 6: push, then read R</td><td>42</td><td>60 B</td></tr>
  <tr><td>bonus 3: bursts, by the counters</td><td>60, 37 bursts</td><td>172 B</td></tr>
  <tr><td>by the valid bit</td><td>59, 35 bursts</td><td>136 B</td></tr>
  <tr><td>by push-and-pop</td><td>34</td><td>100 B</td></tr>
  <tr><td>by both</td><td>40</td><td>124 B</td></tr>
</table>

Its loop: the stream function; for step 6, the code between its two `rdcycle` reads. The whole `fir_queue.c`, with all four ways and the tests, is 3,284 B; step 6's `fir_ring.c` is 1,896 B.

**The queue is not faster.** Its 18 extra clocks a sample:

- **Two loops, not one:** one pushes `free − 1` samples, the next pops `entries` results, so each sample pays a loop's increment, compare and branch twice.
- **A counter read a burst:** one more bus read every 14 samples or so, and the sum for the room.
- **A pop is still a bus read:** the same price as step 6's read of R, once a result.

What the queue buys is slack: the CPU may be away for 15 results and lose none, and if it is away longer, it knows. On a real stream that is the point: an interrupt or a busy task no longer costs a sample.

**What it costs** (Gowin, [`run-gowin.tcl`](1.gowin/run-gowin.tcl), N = 8): the queue is 22 flops, 69 to 83 LUTs and 8 LUT RAMs (RAM16: 16 words of 32 bits), and its registers. Each helper setting, built once with the lab top's two parameters:

<table>
  <tr><th></th><th>🔲 MAC + queue: flops, LUTs</th><th>⏱️ chip Fmax</th></tr>
  <tr><td>neither helper</td><td>619, 1,727</td><td>108.3 MHz</td></tr>
  <tr><td>push-and-pop</td><td>618, 1,690</td><td>109.8 MHz</td></tr>
  <tr><td>the valid bit</td><td>619, 1,637</td><td>109.2 MHz</td></tr>
  <tr><td>both (the lab's chip)</td><td>619, 1,705</td><td>110.3 MHz</td></tr>
</table>

The helpers cost nothing you can measure: the spread, about 90 LUTs, is Gowin's synthesis moving logic around, not the helpers. Gowin reports no more flops either. Every build meets 108 MHz.

💡 **How to choose:** count in hardware what both sides must agree on. A counter in the queue is always right; a copy in the firmware drifts the first time an interrupt or a lost result gets between them. When the writer cannot wait, make the loss loud: a sticky flag, cleared only by the reader. Then the helpers, by what the CPU knows:

- **Push-and-pop** pays on a steady stream with one result a sample: it halves the bus accesses and hides the layer behind the loop.
- **The valid bit** pays when the CPU can't know how many results wait: several rows a sample, a drain after an interrupt. It costs a branch a word, and the result's top bit.
- **Both**, when you want the stream fast and the drain safe: 6 clocks over push-and-pop alone.
- **The counters** stay for whoever needs the fill level itself, for an interrupt threshold or a log.

## Try it yourself

- Raise an interrupt when `entries` reaches a level the CPU sets, and drain the queue from the handler (step 8, planned, goes there).
- Give the array a stall: hold the next push while `free` is less than the layer's rows. Then nothing drops. What does it cost in the pipeline?
- Count the drops, not just flag them: a saturating counter, cleared on read.

## Read more

- [Circular buffer](https://en.wikipedia.org/wiki/Circular_buffer) (Wikipedia): the full-or-empty question and its usual answers.
- [Back pressure](https://en.wikipedia.org/wiki/Back_pressure#Backpressure_in_information_technology) in data flows.
- [FIFO](https://en.wikipedia.org/wiki/FIFO_(computing_and_electronics)) in hardware, with its full and empty flags.

[Next: 23. USB >](../../23.usb/README.md)<!-- nav -->

-----------
#### End-of-Document
