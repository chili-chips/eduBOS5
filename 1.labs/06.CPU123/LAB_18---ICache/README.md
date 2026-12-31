[< Prev: CPU123 lab 17: compressed instructions](../LAB_17---Compressed/README.md) · [Back to **eduBOS5**](../../../README.md) · [Next: 7. UART >](../../07.UART/README.md)<!-- nav -->

# CPU123 lab 18: an instruction cache

**Status:** 🔵 simulated, timing met (Gowin, 112.6 MHz); not yet on a board. eduSOC has it as `PLUS_ICACHE` (off by default).

The CPU fetches its code from block RAM: one clock a word, but only 32 KB of it. The board has 8 MB of SDRAM next to the FPGA, slow but huge. A cache puts the two together: the code lives in SDRAM, and the part the CPU uses right now sits in a small, fast copy on the chip.

**What you'll build:** a small instruction cache in front of eduBOS5's fetch, so code runs from SDRAM. TetriSaraj runs from SDRAM through it, with the same output as from IMEM.

💡 **Why every microcontroller has one:** its code sits in flash, which is slow too. A cache or a "flash accelerator" in front of it lets the CPU run at full speed most of the time.

<div align="center">
  <img alt="The cache in eduSOC. eduBOS5 sends the fetch address every clock to IMEM (32 KB, page 0: start-up code, trap handlers, .text.hot, constants) and to the icache (4 KB, direct-mapped: tags and data in block RAM). The address of the clock before picks the word, and imem_rdy is 1 from IMEM or a hit, 0 on a miss. A miss reads the line from the SDRAM, word by word, over the CPU's own fabric port: the core waits, so it has no request of its own. Each fetch: IMEM, the word a clock later; a hit, the same; a miss, the core waits while the cache reads the line (2 words, 23 clocks), writes its tag and reads again" width="100%" src="0.doc/lab18-icache.png">
</div>

## How it works

**Lines, sets, tags.** The SDRAM is cut into lines of 8 bytes. A line can sit in one place of the cache only, its *set*: the address bits just above the line. The bits above those are the *tag*, kept with the line, so the cache knows which of the many lines with that set it holds. A valid bit says the place holds anything at all.

| Fetch address bits (4 KB, 8-byte lines) | Use |
|---|---|
| `[22:12]` | the tag: which line of those with this set |
| `[11:3]` | the set: one of 512 places |
| `[2:1]` | the halfword in the line |

**A hit in one clock, as IMEM.** The fetch sends its address every clock. The cache reads the tag and the data at once, two block RAMs, and compares the tag the next clock. A hit gives the word in the same clock IMEM would: the core sees no difference.

**A miss makes the core wait.** Step 1 of this lab teaches eduBOS5 to wait: `imem_rdy` low holds `WAIT4REGS` with the same address. The cache reads the line from SDRAM, a word at a time, writes it and its tag, and reads again: now a hit.

**A 32-bit instruction across two lines** (with `PLUS_RVC`, lab 17). It may start at a line's last halfword. The data RAM reads halfwords `h` and `h + 1`, as lab 17's IMEM does; the tag RAM's second port reads the next line's tag. Both must hit; if the next line is missing, it fills first. A 16-bit instruction there needs only its own line.

**`fence.i`: code that writes code.** A loader writes new code to SDRAM with stores; the cache does not see them. `fence.i` (the Zifencei extension) says "from here, fetch the new code". eduSOC watches the fetched word: on `fence.i` the cache clears every tag, one set a clock, as at reset.

## The steps

| # | Step | What it adds | How we check it |
|---|---|---|---|
| 1 | **The fetch waits.** `WAIT4REGS` holds until `imem_rdy` ([`edubos5.sv`](../../../2.rtl/2.eduBOS5/edubos5.sv)) | a few LUTs; no clock lost while `imem_rdy` stays 1 | riscv-formal with `imem_rdy` free, every 3-state CI configuration; the core benches with an IMEM that waits at random; LEQ of `soc_cpu` without the cache against the core before; a planted bug: a fetch that ignores `imem_rdy` |
| 2 | **A direct-mapped cache** ([`icache.sv`](../../../2.rtl/3.eduSOC/icache.sv)): tags and data in block RAM, the data in halfwords | a hit in one clock, as IMEM; a miss fills its line from SDRAM | [`tb_icache`](../../../5.sim/3.blocks/tb_icache.sv): lab 10's tests, traced, against [lab 11](../LAB_11---ISS/README.md)'s ISS with the cache in and out, stores answered late; the bench's own checks: no line filled twice in a row, no next line for a 16-bit instruction, no valid tag after a sweep; a planted bug: a stale tag after a fill |
| 3 | **The memory map and the linker.** IMEM keeps the start-up code, the trap handlers, `.text.hot` and the constants; the rest of `.text` goes to SDRAM ([`link.lds`](../../../4.sw/link.lds)) | `make app SDRAM_CODE=1`: [`boot.s`](../../../4.sw/boot.s) copies the code from the image to SDRAM, then runs `fence.i` | TetriSaraj from SDRAM on the eduSOC bench: the same checks pass, the same console |
| 4 | **`fence.i`** clears every line | the rule for code that writes code | [`fence_i.S`](../../../5.sim/3.blocks/fence_i.S): call a function, write new code over it, `fence.i`, call it again; then a new word right after a `fence.i`, in its line; one sweep per `fence.i`; `boot.s` does the same from SDRAM, through the fabric; a planted bug: the cache ignores `fence.i` |
| 5 | **Measure.** Hit rate and clocks per instruction against size, line and ways | a sweep in simulation; one Gowin build at the chosen size | the table and the figure below |

## What a miss costs

eduSOC's SDRAM controller reads one word an access ([lab 12](../../12.SDRAM/README.md)). The eduSOC bench measured a fill, running TetriSaraj from SDRAM:

| | Clocks |
|---|---|
| a word of the line, through the fabric and the SDRAM | 10.4 |
| the miss seen, the line written, the read again | 2.2 |
| a miss, 8-byte line (2 words): 4309 misses, 99,204 clocks | 23.0 |
| a miss, 16-byte line (4 words): 2407 misses, 104,458 clocks | 43.4 |

So short lines win: with no burst, each word costs the same, and a long line reads words that may never run.

## The sweep

[`run-sweep.sh`](2.sim/run-sweep.sh) sends every fetch of four programs through 24 caches at once ([`icache-sweep.cpp`](2.sim/icache-sweep.cpp)): 1, 2, 4 and 8 KB; 8-, 16- and 32-byte lines; direct-mapped and 2-way (the line used least lately goes). TetriSaraj's fetches come from the eduSOC bench; the others run on the ISS, all their code through the cache. The added clocks: the misses times their measured cost, for each instruction.

<div align="center">
  <img alt="Where more cache stops paying: voice_tflm, the clocks a miss adds to each instruction, on top of about 3.7, against the cache size, 1 to 8 KB. Direct-mapped with 8-byte lines: 2.8, 1.6, 0.86, 0.41. 16-byte lines: 3.2, 1.8, 0.99, 0.47. 32-byte lines: 4.0, 2.3, 1.2, 0.59. 2-way with 8-byte lines: 2.1, 1.5, 0.61, 0.28. TetriSaraj fits 4 KB of cache: 99.97 % hits, 0.007 clocks more an instruction; voice_tflm at 4 KB: 96.3 %, 0.86 more. A miss costs 2.2 clocks plus 10.4 a word, so short lines win; 2-way saves a quarter of the misses but costs a second tag and a mux in the hit's one clock" width="100%" src="0.doc/lab18-sweep.png">
</div>

Hits, and the clocks a miss adds to each instruction (direct-mapped, 8-byte lines; the ISS programs' clocks per instruction without a cache in brackets):

| Program | `.text` | 1 KB | 2 KB | 4 KB | 8 KB |
|---|---|---|---|---|---|
| TetriSaraj (lab 8) | 9.8 KB | 96.4 %, +0.82 | 96.7 %, +0.77 | **99.97 %, +0.007** | 99.99 %, +0.001 |
| composer (lab 22, our int8 C; 3.79) | 7.0 KB | 99.98 %, +0.005 | 99.99 %, +0.002 | 99.99 %, +0.002 | 99.99 %, +0.002 |
| composer_tflm (TFLite Micro; 3.72) | 51.9 KB | 93.1 %, +1.58 | 96.1 %, +0.91 | **98.0 %, +0.46** | 99.0 %, +0.24 |
| voice_tflm (TFLite Micro; 3.70) | 50.7 KB | 87.9 %, +2.79 | 93.0 %, +1.60 | **96.3 %, +0.86** | 98.2 %, +0.41 |

2-way, 8-byte lines, at 4 KB: TetriSaraj 99.98 %, composer_tflm 98.5 % (+0.34), voice_tflm 97.4 % (+0.61). Every program, every size: 8-byte lines beat 16 and 32, or tie.

**The choice: 4 KB, direct-mapped, 8-byte lines.** TetriSaraj and our own C barely notice the cache. TFLite Micro's 52 KB loses 12 to 23 %: its interpreter jumps between many functions. 8 KB would halve that; 2-way would cut it by about a quarter. A burst read in the SDRAM controller would cut a fill most: one access for the whole line.

## The price

eduSOC on the Tang Nano 20K, Gowin EDA, HDMI, the default build (`PLUS_RTOS`), with the cache at 4 KB, 8-byte lines, and without; then the same with `PLUS_RVC` ([lab 17](../LAB_17---Compressed/README.md)):

| | LUT | ALU | FF | RAM16 | BSRAM | Fmax at 108 MHz |
|---|---|---|---|---|---|---|
| `PLUS_ICACHE = 0` | 8851 | 1446 | 5885 | 134 | 31 | 111.4 MHz |
| `PLUS_ICACHE = 1` | 9091 | 1495 | 5940 | 134 | 34 | 112.6 MHz |
| the cache | **+240** | **+49** | **+55** | 0 | **+3** | holds |
| `PLUS_RVC`, `PLUS_ICACHE = 0` | 8998 | 1478 | 5890 | 134 | 31 | 111.0 MHz |
| `PLUS_RVC`, `PLUS_ICACHE = 1` | 9474 | 1540 | 5967 | 134 | 34 | 99.6 MHz |
| the cache, with `PLUS_RVC` | **+476** | **+62** | **+77** | 0 | **+3** | fails |

The 3 block RAMs: 2 for the data (2048 halfwords), 1 for the 512 tags. Without `PLUS_RVC` no instruction crosses a line, so the tags' second port goes unused. [`check-gowin-ram.py`](../../../6.build/hw_build.lint/check-gowin-ram.py): Gowin and Yosys map every memory alike (34 block RAMs, 134 RAM16).

💡 **A lesson from the build: Gowin wants plain words.** The tags first were an array of `tag_t`, a packed struct. Gowin built no RAM from it: 512 tags in flops, and 87.7 MHz. Declared as plain words (`logic [TAG_BITS-1:0] tags [SETS]`) and cast to `tag_t` on the read, they fit one block RAM.

## Limits

- **The 3-state core only.** The 2-state core takes the fetched word in `EXECUTE`, straight from the RAM: it cannot wait on `imem_rdy`. eduSOC always builds the 3-state core.
- **The code must fit IMEM first.** `boot.s` copies the code from the 32 KB IMEM image to SDRAM. TFLite Micro's 52 KB does not fit: it would need a loader that writes straight to SDRAM. So the sweep runs those programs on the ISS.
- **No burst read yet.** A fill asks the SDRAM for one word at a time, 10.4 clocks each.
- **Not with `PLUS_RVC` at 108 MHz.** Both together make 99.6 MHz on Gowin, 99.6 to 103.7 over its place options. The fetch's mux between IMEM and the cache is a LUT level of its own on lab 17's halfword path, which had 3 % to spare. The hit's tag compare also reaches the load enables of the instruction and register flops.

## Where it goes

The fetch wait is in eduBOS5 ([the core's README](../../../2.rtl/2.eduBOS5/README.md#imem_rdy-a-fetch-that-waits)). The cache is in eduSOC's [`soc_cpu`](../../../2.rtl/3.eduSOC/soc_cpu.EDUBOS5.sv), under `PLUS_ICACHE_BUILD` in [`soc_pkg.sv`](../../../2.rtl/3.eduSOC/soc_pkg.sv), with `ICACHE_KB_BUILD` and `ICACHE_LINE_BUILD`:

- **`PLUS_ICACHE = 0` (the default):** no cache; `soc_cpu` is the same logic as before (LEQ).
- **`PLUS_ICACHE = 1`:** the cache is built in. `make hw_all ICACHE=1` builds it; `make app APP=<name> SDRAM_CODE=1 SW_BLD=<dir>` links a program's code into SDRAM.

| Bench | What it shows |
|---|---|
| [`run-icache.sh`](../../../5.sim/3.blocks/run-icache.sh) | lab 10's 39 tests and `fence_i.S`, traced line by line: straight from memory against the ISS; through 1 KB (8-, 16-, 32-byte lines) and 4 KB caches against straight; with C, 32-bit instructions across lines. Stores answered late; the bench's own checks of each fill and sweep. `BUG=1`: a stale tag; `BUG=2`: no `fence.i` |
| [`run-soc.sh`](../../../5.sim/2.soc-rtl/run-soc.sh) with `SW=<dir> TB_PARAMS=-GPLUS_ICACHE=1 APPS=tetris` | TetriSaraj from SDRAM: every check of the eduSOC bench, and the cache's counts |
| the same with `APPS=irq` (CI) | interrupts with the code in SDRAM, and `boot.s`'s `fence.i` check |
| [`2.sim/run-sweep.sh`](2.sim/run-sweep.sh) | the sweep above (`output/sweep.txt`) |

Run it (WSL, from the repo):

```bash
bash 5.sim/3.blocks/run-icache.sh                     # BUG=1 or BUG=2 must fail
make -C 6.build app APP=tetris SDRAM_CODE=1 SW_BLD=sw_sdram
SW=6.build/sw_sdram TB_PARAMS=-GPLUS_ICACHE=1 APPS=tetris bash 5.sim/2.soc-rtl/run-soc.sh
bash 1.labs/06.CPU123/LAB_18---ICache/2.sim/run-sweep.sh
```

## Questions

1. A loop of 20 instructions runs 1000 times from SDRAM. How many misses with 8-byte lines? With 32-byte lines?
2. Why does the 2-way cache help TFLite Micro but not TetriSaraj?
3. The cache fills its line over the CPU's own bus port. Why can that never get in the way of a load or a store?
4. A stale tag after a fill: what would TetriSaraj do? Try `BUG=1` and read the trace that differs first.
5. **Bold:** a burst read in `sdram_ctrl` (lab 12): 4 words for one row open. Redo the "What a miss costs" table: which line size wins now?

## Go further

- **A burst read** in `sdram_ctrl` ([lab 12](../../12.SDRAM/README.md)): one row open, a word a clock. Then longer lines may win.
- **2-way:** a second tag RAM and a bit per set for the line used least lately. Does the hit still make one clock at 108 MHz?
- **One fetch source:** IMEM itself as the cache's data array, as [`imem.sv`](../../../2.rtl/2.eduBOS5/imem.sv) plans. No mux in front of the core: does `PLUS_RVC` then make 108 MHz? What does IMEM give up?
- [CPU cache](https://en.wikipedia.org/wiki/CPU_cache): lines, tags, sets and why they work.
- [Locality of reference](https://en.wikipedia.org/wiki/Locality_of_reference): why a few KB of cache serve megabytes of code.
- [The RISC-V "Zifencei" extension](https://github.com/riscv/riscv-isa-manual): the Unprivileged spec, chapter "Zifencei".

[Next: 7. UART >](../../07.UART/README.md)<!-- nav -->

-----------
#### End-of-Document
