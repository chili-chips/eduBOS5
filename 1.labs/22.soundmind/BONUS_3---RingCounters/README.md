[< Prev: Soundmind bonus 2: a spectrogram on the MAC](../BONUS_2---Spectrogram/README.md) · [Back to **Soundmind**](../README.md)<!-- nav -->

# Soundmind bonus 3: ring counters in hardware

Step 6 put the MAC's inputs in a ring. Its outputs still land in R, and the CPU must read each one before the next push writes over it. Here the outputs also go into a **queue**: 16 slots that the MAC array fills and the CPU empties. The hardware keeps two counters, **entries** (results that wait) and **free** (room left), so the firmware never keeps a pointer. What happens when the queue is full, and how the CPU finds out, is **flow control**.

<div align="center">
  <img alt="Ring counters in hardware. 1. The queue: 16 slots in a ring, a write pointer where the array writes the next result, a read pointer at the oldest, which the CPU pops; and two counters, entries and free, which the CPU reads in one register. Pointers alone cannot tell empty from full: both are wp = rp. 2. Flow control: the firmware pushes as many samples as there is room, less one for the push still on its way, then pops as many as entries says: 512 samples in 37 bursts. A result with no room is dropped, since the array has no stall, and the drop sets a sticky overflow flag, which stays up until the CPU writes 1 to it. 3. The planted bug: the pointers wrap one slot early, 15 slots while the counters count 16, so the 16th result writes over the oldest. Only a full and wrapped queue shows it; the bench finds 325 errors in 19,670 checks" width="100%" src="../0.doc/lab22-bonus-counters.png">
</div>

## The queue

[`mac_queue.sv`](1.gowin/src/mac_queue.sv) sits on step 3's array output: each result goes into R, as before, and into the next free slot. A read of the **pop** register returns the oldest result and takes it out. Four registers more than step 6 ([`macq.rdl`](1.gowin/src/macq.rdl), PeakRDL):

| Register | Fields | What it does |
|---|---|---|
| `outq` | `en`, `size` | the queue on; its size, 16 |
| `counts` | `entries`, `free` | results that wait, room left: kept by the hardware |
| `flags` | `overflow` | sticky: a result was lost; write 1 to clear |
| `pop` | `data` | the oldest result, out of the queue; 0 when empty |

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

Then it overflows on purpose: 19 pushes into 16 slots, no pops. The flag must be up, `entries` 16 and `free` 0; the flag must fall on a write of 1; the 16 kept results must be the first 16, in order; an empty pop must read 0. The driver is [`mac_queue.h`](../../../4.sw/drivers/mac_queue.h), on top of step 6's.

## The planted bug

`mac_queue #(.BUG(1))` wraps both pointers after slot 14, not 15: one off by one at the wrap. The queue then has 15 slots, but its counters count to 16. Below 15 results both pointers wrap alike and nothing shows. The 16th result lands on slot 0, over the oldest, and the next pop returns the wrong number. A test that never fills the queue passes this bug. So [`tb_queue.sv`](2.sim/tb_queue.sv) pushes random bursts, 0 to 3 past the room, and pops random counts, some past empty; after each burst it checks both counters, the flag and each pop against a model.

## Run it

```sh
bash BONUS_3---RingCounters/2.sim/run-sim.sh          # the queue (4 widths), the bug, the chip
bash BONUS_3---RingCounters/1.gowin/run-gowin.sh prep # then, in PowerShell: gw_sh run-gowin.tcl
```

[`run-sim.sh`](2.sim/run-sim.sh) runs `tb_queue` with JanusHDL (N = 8) and Verilator (N = 4, 8, 16, 32); then with `BUG = 1`, which must fail; then the chip, [`lab_22_b3.sv`](1.gowin/src/lab_22_b3.sv), with `fir_queue.c`, every output against step 6's `fir.py expect`.

## Results

<table>
  <tr><th>Bench</th><th>Result</th></tr>
  <tr><td>✅ tb_queue, N = 4, 8, 16, 32; JanusHDL and Verilator</td><td>PASS: 0 errors, about 19,700 checks and 500 overflows each</td></tr>
  <tr><td>✅ tb_queue, BUG = 1</td><td>FAIL, as it must: 325 errors in 19,670 checks; the first at the first full queue</td></tr>
  <tr><td>✅ the chip, fir_queue.c</td><td>PASS: 512 samples as NumPy's, in 37 bursts; the overflow test ok</td></tr>
</table>

<table>
  <tr><th></th><th>⏱️ Clocks a sample</th><th>💾 Firmware</th></tr>
  <tr><td>step 6: push, then read R</td><td>42</td><td>1,896 B</td></tr>
  <tr><td>bonus 3: bursts, by the counters</td><td>60</td><td>2,408 B</td></tr>
</table>

**The queue is not faster.** Its 18 extra clocks a sample:

- **Two loops, not one:** one pushes `free − 1` samples, the next pops `entries` results, so each sample pays a loop's increment, compare and branch twice.
- **A counter read a burst:** one more bus read every 14 samples or so, and the sum for the room.
- **A pop is still a bus read:** the same price as step 6's read of R, once a result.

What the queue buys is slack: the CPU may be away for 15 results and lose none, and if it is away longer, it knows. On a real stream that is the point: an interrupt or a busy task no longer costs a sample.

**What it costs** (Gowin, [`run-gowin.tcl`](1.gowin/run-gowin.tcl), N = 8): the queue is 22 flops, 63 LUTs and 8 LUT RAMs (RAM16: 16 words of 32 bits), and its four registers. The whole chip meets 108 MHz (Fmax 108.1 MHz).

💡 **How to choose:** count in hardware what both sides must agree on. A counter in the queue is always right; a copy in the firmware drifts the first time an interrupt or a lost result gets between them. When the writer cannot wait, make the loss loud: a sticky flag, cleared only by the reader.

## Try it yourself

- Raise an interrupt when `entries` reaches a level the CPU sets, and drain the queue from the handler (step 8, planned, goes there).
- Give the array a stall: hold the next push while `free` is less than the layer's rows. Then nothing drops. What does it cost in the pipeline?
- Count the drops, not just flag them: a saturating counter, cleared on read.

## Read more

- [Circular buffer](https://en.wikipedia.org/wiki/Circular_buffer) (Wikipedia): the full-or-empty question and its usual answers.
- [Back pressure](https://en.wikipedia.org/wiki/Back_pressure#Backpressure_in_information_technology) in data flows.
- [FIFO](https://en.wikipedia.org/wiki/FIFO_(computing_and_electronics)) in hardware, with its full and empty flags.

-----------
#### End-of-Document
