[< Prev: Soundblaster lab 11: the small OPL3](../LAB_11---SmallChip/README.md) · [Back to **Soundblaster**](../README.md) · [Next: 20. Videosprites >](../../20.videosprites/README.md)<!-- nav -->

# Soundblaster lab 12: the smallest OPL3 (planned)

⚪ **Planned.** No RTL yet: this page is the plan.

Part 11 does a slot in 4 steps, every unit as wide as its operand. This part goes serial: one narrow adder, many clocks a slot. The question is how narrow.

## The work in one slot

What part 11's datapath adds, in bits through an adder:

<table>
<tr><th><sub>Sum</sub></th><th><sub>Bits</sub></th><th><sub>Times a slot</sub></th></tr>
<tr><td><sub>the attenuation: level, TL, KSL, tremolo, log-sine</sub></td><td><sub>15</sub></td><td><sub>4</sub></td></tr>
<tr><td><sub>the mix: A, B, C, D</sub></td><td><sub>20</sub></td><td><sub>4</sub></td></tr>
<tr><td><sub>the phase: acc + step</sub></td><td><sub>19</sub></td><td><sub>1</sub></td></tr>
<tr><td><sub>feedback 14, FM 10, f ± vibrato 11, the exponent's shift 12</sub></td><td><sub>10..14</sub></td><td><sub>1 each</sub></td></tr>
<tr><td><sub>the envelope: level 9, rate 7, KSL 8</sub></td><td><sub>7..9</sub></td><td><sub>1 each</sub></td></tr>
<tr><td><sub>the phase step, f × MULT × 2: shift and add</sub></td><td><sub>16</sub></td><td><sub>5 (MULT × 2 has 5 bits)</sub></td></tr>
</table>

**Does the OPL3 need a multiplier?** No. The gains are sums in the log domain, then one exponent table (part 4). The one product is the phase step, f × MULT, and MULT × 2 is a 5-bit constant with at most 4 bits set: five shift-and-adds. A multiplier only saves those clocks.

## Clocks a slot, by width

Each sum takes ⌈bits / width⌉ clocks:

<table>
<tr><th><sub>Width</sub></th><th><sub>Clocks a slot, product on the DSP</sub></th><th><sub>Shift-and-add product</sub></th><th><sub>Fits 60 (108 MHz, whole sample)?</sub></th><th><sub>Fits 16 (part 11's window)?</sub></th></tr>
<tr><td><sub>1 bit</sub></td><td><sub>about 230</sub></td><td><sub>about 310</sub></td><td><sub>❌</sub></td><td><sub>❌</sub></td></tr>
<tr><td><sub>4 bits (nibble)</sub></td><td><sub>61</sub></td><td><sub>81</sub></td><td><sub>❌ no room for the RAM's turns</sub></td><td><sub>❌</sub></td></tr>
<tr><td><sub>8 bits (byte)</sub></td><td><sub>35</sub></td><td><sub>45</sub></td><td><sub>✅</sub></td><td><sub>❌</sub></td></tr>
<tr><td><sub>9 bits</sub></td><td><sub>34</sub></td><td><sub>44</sub></td><td><sub>✅</sub></td><td><sub>❌</sub></td></tr>
<tr><td><sub>part 11 (full width)</sub></td><td><sub>4 steps</sub></td><td><sub>-</sub></td><td><sub>✅</sub></td><td><sub>✅</sub></td></tr>
</table>

The budget: at 108 MHz a sample is 2176 clocks, 60 a slot, if the sweep may take the whole sample. In part 11's window it gets 608 clocks, 16 a slot. At 35 MHz (part 7's board) a sample is 704 clocks: 19 a slot even for the whole sample.

## The GW2AR-18's DSP

24 macros; each has two pre-adders, two 18 × 18 multipliers (each splits into two MULT9X9) and one ALU54D. f is 11 bits, MULT × 2 << block 12: one MULT18X18, as part 11 uses. MULT9X9 needs two passes. The ALU54D could hold two 20-bit mix sums side by side, but four sums need two of them: no gain over a byte adder.

## Recommendation: byte-serial

- **8 bits:** 35 clocks a slot with the product on the MULT18X18, 45 without. Both fit 60.
- **Why not 4:** 61 clocks, over the budget before the RAMs get their turns.
- **Why not 9:** one clock fewer a slot. The widths (15, 19, 20) need two or three passes either way, and bytes match the register map and the RAMs' byte lanes.
- **The price:** the sweep takes the whole sample. Host writes arrive during it, so they go into a log, applied at the next sample's start, and the outputs come a sample later. A new contract: the benches must learn the extra sample of delay. 108 MHz only: at 35 MHz part 11 stays.
- **Expected size:** about half of part 11's logic, to be measured: one 8-bit adder, operand multiplexers, a small sequencer.

[Next: 20. Videosprites >](../../20.videosprites/README.md)<!-- nav -->

-----------
#### End-of-Document
