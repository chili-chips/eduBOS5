[< Prev: CPU123 lab 17: compressed instructions](../LAB_17---Compressed/README.md) · [Back to **eduBOS5**](../../../README.md) · [Next: 7. UART >](../../07.UART/README.md)<!-- nav -->

# CPU123 lab 18: an instruction cache (planned)

**Status:** ⚪ planned. This page is the plan; nothing is built yet.

The CPU fetches its code from block RAM: one clock a word, but only 32 KB of it. The board has 8 MB of SDRAM next to the FPGA, slow to start but huge. A cache puts the two together: the code lives in SDRAM, and the part the CPU uses right now sits in a small, fast copy on the chip.

**What you'll build:** a small instruction cache in front of eduBOS5's fetch, so programs larger than 32 KB run from SDRAM. TFLite Micro with its interpreter (52 KB, lab 22) is the first to need it.

💡 **Why every microcontroller has one:** its code sits in flash, which is slow too. A cache or a "flash accelerator" in front of it is what lets the CPU run at full speed most of the time.

## The steps

| # | Step | What it adds | How we check it |
|---|---|---|---|
| 1 | **The fetch waits.** FETCH holds until `imem_rdy`. Today the core ignores it: IMEM always answers in one clock | a few LUTs; no clock lost while `imem_rdy` stays 1 | riscv-formal and the multicycle proof still pass; every bench runs with an IMEM that adds random wait states |
| 2 | **A direct-mapped cache:** 4 KB, 16-byte lines (one 4-word SDRAM burst), tags in LUT RAM, data in block RAM | a hit in one clock, as IMEM; a miss fills its line from SDRAM ([lab 12](../../12.SDRAM/README.md)) | traces match the ISS of [lab 11](../LAB_11---ISS/README.md) with the cache in and out; a planted bug: a stale tag after a fill |
| 3 | **The memory map and the linker.** IMEM stays at 0: the boot code, the trap handler, the hot loops (`.text.hot`). The rest of `.text` goes to SDRAM, through the cache | the boot code copies the program into SDRAM, from the UART or the SPI flash ([lab 13](../../13.solid-storage/README.md)) | TetriSaraj runs from SDRAM with the same output |
| 4 | **`fence.i` (Zifencei):** clear every line | the rule for code that writes code: a loader, an upload | a bench writes new code, runs `fence.i`, then runs it |
| 5 | **Measure.** Hit rate and clocks per instruction against cache size (1 to 8 KB), line size (8 to 32 bytes), direct-mapped against 2-way | a sweep in simulation; one Gowin build at the chosen size | a table and a figure: where more cache stops paying |

## What to expect

These are estimates, to be measured:

| | Estimate |
|---|---|
| Cost | 150 to 300 LUT, 2 to 3 block RAMs |
| Fmax | 108 MHz held |
| A hit | 1 clock, as IMEM |
| A miss | about 15 to 20 clocks at 108 MHz: the SDRAM opens a row, then bursts the line |

## Where it goes

The fetch wait goes into eduBOS5. The cache goes into eduSOC under a parameter, `PLUS_ICACHE`, as the core's add-ons are (`PLUS_HW_MUL`, `PLUS_IRQ`):

- **`PLUS_ICACHE = 0` (the default):** no cache and no SDRAM fetch path; eduSOC builds exactly as today, the same size and the same clocks.
- **`PLUS_ICACHE = 1`:** the cache and its SDRAM port are built in; its size and line are parameters too (`ICACHE_KB`, `ICACHE_LINE`).

The benches run both settings. Both direct-mapped and 2-way (LRU) are measured; the better one ships.

## Go further

- [CPU cache](https://en.wikipedia.org/wiki/CPU_cache): lines, tags, sets and why they work.
- [Locality of reference](https://en.wikipedia.org/wiki/Locality_of_reference): why a few KB of cache serve megabytes of code.

[Next: 7. UART >](../../07.UART/README.md)<!-- nav -->

-----------
#### End-of-Document
