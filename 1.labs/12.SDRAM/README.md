[< Prev: 11. I2C master](../11.I2C_master/README.md) · [Back to **eduBOS5**](../../README.md) · [Next: 13. Solid storage >](../13.solid-storage/README.md)<!-- nav -->

# SDRAM

This memory forgets. Each bit is a tiny charge in a capacitor that leaks away, so every row must be read and written back about every 64 ms, forever, or your data fades.

**What you'll build:** a controller for the 64 Mbit SDRAM in the chip package, 80 times more than the 828 Kbit of block RAM on the GW2AR-18. More room, but it needs a controller, and it makes you wait. The wave tables of [18.soundsprites](../18.soundsprites), the sound samples of [19.soundblaster](../19.soundblaster), the sprite images of [20.videosprites](../20.videosprites) and the RTOS's task stacks all want it.

**Where it lives:** the RAM in your PC, phone and game console is DRAM too, built on the one-transistor cell Robert Dennard invented at IBM in 1966. Its descendants (DDR, LPDDR, GDDR) still open rows, wait and refresh.

The chip of this lab has no CPU. It writes a pattern into all 8 MB, reads it back, counts the wrong words and prints one line on your PC. S1 tests again, with the next pattern.

```
SDRAM: 8 MB, pattern 1: written, read back, 0 errors, 350 ms
```

Two parts:

| Part | What | 8 MB test |
|---|---|---|
| [**1. The bare essentials**](#part-1-the-bare-essentials) | closed page: open a row, one word, close it; every access the same | 350 ms |
| [**2. Smarter and faster**](#part-2-smarter-and-faster) | four switches: open page, lazy refresh, bank interleave, bank XOR | 235 ms |

## Part 1: the bare essentials

### Block RAM or SDRAM

<table>
<tr><th></th><th>🧱 Block RAM (eduSOC's DMEM)</th><th>🗄️ SDRAM (this lab)</th></tr>
<tr><td>📦 <b>Size</b></td><td>828 Kbit, in the FPGA</td><td>64 Mbit (8 MB), a second chip in the package</td></tr>
<tr><td>⏱️ <b>A read</b></td><td>the next clock</td><td>open the row, wait, ask, wait 2 clocks: 74 ns here</td></tr>
<tr><td>🧭 <b>Address</b></td><td>one number</td><td>bank, row, column, sent in two steps</td></tr>
<tr><td>🔌 <b>Wires</b></td><td>none: inside the fabric</td><td>clock, 3 command pins, 13 address pins, 4 byte masks, 32 data pins</td></tr>
<tr><td>🫗 <b>Keeps its data</b></td><td>while powered</td><td>while powered <b>and</b> refreshed, every row in 64 ms</td></tr>
<tr><td>🧑‍🔧 <b>Needs</b></td><td>nothing</td><td>a controller: a power-up sequence, timing, refresh</td></tr>
</table>

> 💡 **The deal:** block RAM is fast and small; SDRAM is big and slow to start. Once a row is open, its words come fast. Caches, bursts and "open page" controllers (part 2) all live on that.

### Inside: banks, rows, columns

<div align="center">
  <img alt="Four banks, each 2048 rows. Bank 1 has row 5 open: an arrow takes it into the bank's row buffer of 256 words. Steps: 1 ACTIVATE a bank and row, the row into the row buffer; 2 READ or WRITE a column in the row buffer, fast; 3 PRECHARGE, the row back and the bank closed. Below, a word's 21-bit address: bank 2 bits, row 11 bits, column 8 bits" width="100%" src="0.doc/lab12-inside.png">
</div>

Every access is three commands. The controller sends them on 3 pins (RAS_n, CAS_n, WE_n), with the address on 13 more:

| Command | Pins RAS_n CAS_n WE_n | Address pins | Then wait (datasheet, -6 grade) |
|---|---|---|---|
| **ACTIVATE** | 0 1 1 | bank, row | tRCD 18 ns before a READ or WRITE |
| **READ** | 1 0 1 | bank, column | CL 2 clocks for the word; tRAS 42 ns from ACTIVATE |
| **WRITE** | 1 0 0 | bank, column; the word on DQ | tWR 2 clocks before PRECHARGE |
| **PRECHARGE** | 0 1 0 | A10 = 1: all banks | tRP 18 ns |
| **REFRESH** | 0 0 1 | none | tRFC 60 ns |
| NOP | 1 1 1 | | |

### A write and a read, on the pins

<div align="center">
  <img alt="From the bench, 54 MHz. The SDRAM clock; the commands ACTIVATE, WRITE (with cafef00d on DQ, driven by the FPGA), PRECHARGE, ACTIVATE, READ, PRECHARGE; DQ: the SDRAM drives cafef00d two clocks after the READ, and the FPGA takes it at the rising edge; vld and rdy of the bus. tRCD between ACTIVATE and WRITE or READ; CL 2 between READ and the data" width="100%" src="0.doc/lab12-access.png">
</div>

The FPGA changes the pins when the SDRAM clock falls. The SDRAM reads them half a clock later, when it rises: 9 ns of margin both ways. At 54 MHz one clock is 18.5 ns, so most waits are one clock: ACTIVATE at clock 0, READ or WRITE at 1, PRECHARGE at 3, the next ACTIVATE at 4.

A read answers late: the word comes CL = 2 clocks after the READ, the SDRAM drives DQ then, and lets go. A write drives DQ from the FPGA, in the same clock as the WRITE. Nobody else drives DQ: the bench checks it.

### The controller: one command a state

<div align="center">
  <img alt="sdram_ctrl's states. Once after power-up: S_POWER_UP (NOP, 200 µs), S_PRECHARGE_ALL, S_INIT_REFRESH_1, S_INIT_REFRESH_2, S_LOAD_MODE (CL 2, one word), then S_IDLE. From S_IDLE: vld goes to S_ACTIVATE, then S_READ or S_WRITE, then S_PRECHARGE, back to S_IDLE; refresh due goes first, to S_REFRESH and back. A refresh timer counts 843 SDRAM clocks, 15.6 µs, then refresh due" width="100%" src="0.doc/lab12-fsm.png">
</div>

[`sdram_ctrl`](../../2.rtl/1.lib/sdram/sdram_ctrl.sv) is eduSOC's controller, written for this lab from the two datasheets of the chip in the package (ESMT M12L64322A and Micron MT48LC2M32B2). Its parts:

| Part | What it does |
|---|---|
| [`sdram_pkg`](../../2.rtl/1.lib/sdram/sdram_pkg.sv) | the address split, the commands, the mode register; the datasheet's times in ns (`T_RCD_NS`, `T_RAS_NS`, `T_RP_NS`, `T_RC_NS`, `T_RFC_NS`) and clocks (`T_WR_CLKS`, `T_MRD_CLKS`), and `ns_to_clks()`, which rounds up |
| state machine | each state is the command it sent; it waits its time in SDRAM clocks (`wait_cnt`), then sends the next |
| refresh timer | every 15.6 µs: refresh due; a REFRESH goes before the next access |
| pin flops | one flop per pin, loaded every SDRAM clock; each sits in its pin's I/O block |
| answer | `rdy` one clock pulse: a write done, or a read's word in `rdat` |

One clock runs it all, 108 MHz, with `ce` high every second clock: the controller steps at 54 MHz, the SDRAM's clock. The SDRAM clock pin is a flop's output too, `~ce` one clock late, so it rises in the middle of each command.

### It forgets: refresh

<div align="center">
  <img alt="One bit: a capacitor written full, leaking, refreshed full again. A bar of 15.6 µs between two REFRESH commands, to scale: 210 word accesses, then one REFRESH of 74 ns, 0.5 % of the time. 64 ms / 4096 = 15.6 µs" width="100%" src="0.doc/lab12-refresh.png">
</div>

The datasheet asks for 4096 REFRESH commands in 64 ms; the SDRAM keeps the row count itself. So one REFRESH every 15.6 µs, 4 SDRAM clocks each: 0.5 % of the time. Skip them, and rows fade: the bench's SDRAM model turns a row that waited too long into x.

### Every pin flop in its pin

An I/O block (IOB) has its own flops, next to the pad: the same short delay on every pin, whatever the place and route does inside. Gowin puts a flop there only if it drives its pin and nothing else (UG289, 4.1). So:

- every pin flop loads a fresh value each SDRAM clock; none holds its own value through a loop from its output;
- each pin has its own flop, kept: synthesis would merge flops that always hold the same value, like the 32 DQ enables, and one flop cannot sit in 32 pins. `syn_preserve` on the variable stops Gowin; `keep` on each pin's `always_ff` (a cell attribute) stops Yosys;
- a DQ pin's in, out and enable flops share one I/O block, so nextpnr wants them on the same clock, clock enable and reset. The in flop must take DQ at every clock (the read timing), so the out and enable flops load at every clock too, the same value twice per SDRAM clock.

| I/O-block flops | eduSOC | lab_12 |
|---|---|---|
| Gowin | 149: all 117 SDRAM pin flops, and the other pins' | 122: all 117 SDRAM pin flops (21 out, 32 data out, 32 enables, 32 data in), 3 LEDs, the UART, S1 |
| Apicula | | IOLOGICI 33, IOLOGICO 56: all 117 SDRAM pin flops (DQ: in, out and enable in one block) |

### The chip: lab_12

<div align="center">
  <img alt="Block diagram. S1 on pin 88 starts sdram_tester. sdram_tester sends vld, addr and we to sdram_ctrl (eduSOC) and gets rdy and rdat back; sdram_ctrl drives the SDRAM's clock, command, address and DQM, and DQ both ways, to the SDRAM in the FPGA's package. sdram_tester passes errors and ms to sdram_printer, which sends text to uart_tx (lab 7), pin 69, to the PC. LED0 pass, LED1 fail" width="100%" src="0.doc/lab12-blocks.png">
</div>

| Block | Its job |
|---|---|
| [`sdram_ctrl`](../../2.rtl/1.lib/sdram/sdram_ctrl.sv) | eduSOC's controller: one word an access, 4 SDRAM clocks (74 ns) |
| [`sdram_tester`](1.gowin/src/sdram_tester.sv) | writes a pattern into every word, reads every word back, counts the wrong ones and the ms |
| [`sdram_printer`](1.gowin/src/sdram_printer.sv) | the line of text, the numbers in decimal |
| [`uart_tx`](../07.UART/1.gowin/src/uart_tx.sv) | lab 7's transmitter, 115200 baud 8N1 |
| [`lab_12`](1.gowin/src/lab_12.sv), [`lab_12_pkg`](1.gowin/src/lab_12_pkg.sv) | the chip: PLL, `ce`, S1, the LEDs; the 4 patterns |

Each word gets its address and its inverse, `{~a[10:0], a}`, XOR a pattern: `00000000`, `ffffffff`, `aaaaaaaa`, `55555555`. A word written to the wrong address, a stuck bit or a bit that fades shows up as an error.

| On the board | What it does |
|---|---|
| power-up | test with pattern 1, print the line |
| **S1** | test again, the next pattern |
| LED0 | on: 0 errors |
| LED1 | on: errors |
| LED5 | on: testing |

**Connect it:** nothing to wire; the SDRAM is inside the FPGA's package. The USB-C cable to the PC, a terminal at 115200 8N1 ([Console](../../6.build/README.md#console)), then press S1.

### The software side

In eduSOC, the SDRAM is plain memory at `0x4000_0000`: a load or store to it waits for `rdy`. [`soc_sdram`](../../2.rtl/1.lib/sdram/soc_sdram.sv) puts `sdram_ctrl` on the bus. The first program, [`4.sw/main.c`](../../4.sw/main.c), checks it:

```c
for (uint32_t i = 0; i < n; i++) {
  SDRAM[(i * step) & 0x1fffff] = 0xa5a5a5a5u ^ (i * 0x01010101u);  // every bank, many rows
}
```

## Part 2: smarter and faster

Part 1 treats every access the same. Real traffic is not random: the next word is often in the same row, a bus has quiet moments, and programs touch a few areas at a time. Four parameters of `sdram_ctrl` use that. Each is a switch of its own, so each saving can be measured alone; all 0 is part 1.

| Parameter | The idea | Pays off for |
|---|---|---|
| `OPEN_PAGE` | keep each bank's row open for the next access | runs of words in one row: arrays, frame buffers, copies |
| `LAZY_REFRESH` | refresh while the bus is idle; owe it while busy | bursts of accesses with pauses between, as a CPU makes |
| `BANK_INTERLEAVE` | the next 1 KB row in the next bank | with `OPEN_PAGE`: two or more areas used in turn |
| `BANK_XOR` | with `BANK_INTERLEAVE`: the row's bits XORed into the bank | areas a power of two apart: copies, vector maths |

**Set them** in lab_12's parameters ([`lab_12.sv`](1.gowin/src/lab_12.sv)), or for eduSOC in [`soc_sdram`](../../2.rtl/1.lib/sdram/soc_sdram.sv). eduSOC runs with all four on; lab_12 keeps all four at 0.

### Open page: the row buffer is a cache

<div align="center">
  <img alt="Three reads on a time line, one box an SDRAM clock. Closed page: ACT, READ, a clock, PRE, a clock, three times: 15 clocks. Open page, a hit: READ and three clocks, three times: 12 clocks. Open page, a miss: PRE, ACT, READ and three clocks, three times: 18 clocks. The word comes 2 clocks after each READ" width="100%" src="0.doc/lab12-open-page.png">
</div>

Each bank has a row buffer of 256 words: the open row. Leave it open, and the next access to that row needs no ACTIVATE and no PRECHARGE. The controller remembers which row is open in each bank:

| The request's bank | Commands | Read | Write |
|---|---|---|---|
| closed page (part 1) | ACTIVATE, READ/WRITE, PRECHARGE | 5 clocks | 4 clocks |
| ✅ **hit**: its row is open | READ/WRITE | **4** | **2** |
| empty: no row open | ACTIVATE, READ/WRITE | 5 | 3 |
| ❌ **miss**: another row open | PRECHARGE that bank, ACTIVATE, READ/WRITE | **6** | 4 |

SDRAM clocks (18.5 ns) from one request to the next, on this bus. A hit read is READ and CL: the bus waits for the word anyway, so 4, not 1. A miss costs more than closed page: the PRECHARGE that closed page did after the last access now comes before this one.

The rules stay the datasheet's: tRAS and tWR before any PRECHARGE (a counter, `pre_cnt`), tRP, tRC; every row closed before a REFRESH; and a row open no longer than tRAS max, 100 µs: the refresh, every 15.6 µs, closes them all.

### The free clock: decide early, act on time

Open page makes the decision longer: which bank, is its row the one asked for, may it close yet. All of it sits between the bus and the pin flops, and the last hop into a pin's I/O block alone takes 3 ns of the 9.3 ns clock. Gowin missed 108 MHz.

The controller acts in every second clock only (`ce`). The clock between is free, and most of the decision does not need the request:

| Work | When | Into |
|---|---|---|
| the request from the bus: its row compared with the open row of all 4 banks at once, then its bank's answer picked | every clock | flops: `req`, `hit`, `row_open` |
| the plan: the next state and pins if no request comes, if one comes but must wait (a REFRESH first, a command under way), and whether one is taken | the free clock, from the state, the wait, the refresh, `rdy` | flops: `plan` |
| the choice: `req_vld` picks a plan, `hit` and `row_open` the request's command | the `ce` clock: a few LUTs | the pin flops |

No pipeline stage: a request that comes right after `rdy` (a free clock) is taken in the next `ce` clock. The cost, with `OPEN_PAGE` only: a request that comes in a `ce` clock waits one more clock (on average half a 108 MHz clock). The clocks a word in the table below are the same with or without the plan. Part 1 plans too, but takes the request straight from the bus.

Gowin, clk_108 (108 MHz), lab_12 with all three part 2 parameters:

| The decision | Fmax | The worst path |
|---|---|---|
| all of it in the `ce` clock, from the bus | ❌ 86.5 MHz | the bus, the row compare, the decision, a pin flop |
| the plan in the free clock | ✅ **126.4 MHz** | time to spare; in eduSOC (109.1 MHz) no SDRAM path is among the 25 worst |

### Lazy refresh: refresh when nobody waits

Part 1 sends a REFRESH as soon as it falls due, even in the middle of a run of accesses: a request then waits 4 clocks more, and with open page all its rows are closed. `LAZY_REFRESH` keeps a count of the REFRESH commands owed. The bus idle (`vld` low): pay one. The count at its limit: pay at once, busy or not.

| The limit | Why |
|---|---|
| 7 owed | ESMT: at most 8 x 15.6 µs from one REFRESH to the next |
| 6 owed with `OPEN_PAGE` | the REFRESH also closes the rows, open at most 100 µs (tRAS max) |
| 841 clocks a tick, not 843 | a row late by 7 must still come round within 64 ms: 4096 + 7 ticks in 64 ms, 0.2 % more REFRESH |

Without a limit, a steady stream of requests would never let a REFRESH through: the model flags "no REFRESH for 125 µs". The limit is what makes lazy safe. The limit is the chip's own: the M12L64322A sheet, note 6 of its AC parameters, allows 8 REFRESH posted, at most 8 x 15.6 µs apart. Micron's sheet sets no limit.

What it buys is the worst case, not the mean. A CPU's traffic comes in bursts, with gaps: a REFRESH that falls due in a burst waits for the next gap. The bench's CPU-like pattern (4096 accesses in bursts of 1 to 8, instruction fetches in a row and data in 4 KB, random gaps), at the chip's refresh rate, clocks (108 MHz) from `vld` to `rdy`:

| `OPEN_PAGE` `BANK_INTERLEAVE` | `LAZY_REFRESH` | min | mean | 99 % | max |
|---|---|---|---|---|---|
| 0 0 (part 1) | 0 | 5 | 9.44 | 12 | 20 |
| 0 0 | 1 | 5 | 9.41 | 12 | **15** |
| 1 0 | 0 | 4 | 9.87 | 13 | 21 |
| 1 0 | 1 | 4 | 9.83 | 13 | **17** |
| 1 1 | 0 | 4 | 8.35 | 13 | 22 |
| 1 1 (eduSOC) | 1 | 4 | 8.31 | 13 | **17** |

Lazy refresh cuts the worst case by a quarter, from 20 to 15 closed page, from 22 to 17 with open page and interleave; the mean and the 99th percentile hardly move: a REFRESH meets under 1 % of the accesses. Where REFRESH comes more often, the 99th percentile drops too: with the bench's 16 times faster refresh, from 20 to 15 closed page, from 20 to 16 with all three.

### Bank interleave: two areas, two banks

<div align="center">
  <img alt="The 21-bit word address: bank, row, column by default; row, bank, column with BANK_INTERLEAVE. Two areas in turn, code at 0 and data 65 KB on: by default both in bank 0, rows 0 and 65, so each access closes the other's row; interleaved, code in bank 0 and data in bank 1, both rows stay open" width="100%" src="0.doc/lab12-interleave.png">
</div>

By default the bank is on top of the address: each bank is 2 MB in one piece, and anything within 2 MB shares bank 0. With `BANK_INTERLEAVE`, the address is row, bank, column: neighbour 1 KB rows go round the 4 banks. Two areas used in turn, like code and data or a stack and an array, then often sit in different banks, and each bank keeps its own row open.

It only helps with `OPEN_PAGE`: closed page closes every row anyway. The software sees the same flat 8 MB; only where a word sits inside the chip changes.

Not every pair of areas wins. Buffers are often a power of two apart: 4 KB, 64 KB, 1 MB. Such two have the same bank bits and differ in one row bit, so interleave puts them in one bank, and each access closes the other's row. `BANK_XOR` XORs the row into the bank, 2 bits at a time (bank = `addr[9:8]` ^ `row[1:0]` ^ `row[3:2]` ^ ... ^ `row[10]`): that one row bit now flips the bank too, and each buffer keeps its own row open. The row and column stay as they are, and the XOR goes into the request's flops (with `OPEN_PAGE`), off the path to the pins.

`tb_sdram_ctrl` test 8 (`TRAFFIC=1`), 2048 accesses a pattern, back to back but for the CPU's, at the chip's refresh rate; `OPEN_PAGE` and `LAZY_REFRESH` on; the mean clocks (108 MHz) from `vld` to `rdy`:

| Pattern | bank on top | interleave | interleave + XOR |
|---|---|---|---|
| sequential read; write | 8.06; 4.04 | 8.05; 4.04 | 8.05; 4.04 |
| memcpy, 4 KB, 64 KB or 1 MB apart | 10.04 | 10.04 | ✅ **6.06** |
| memcpy, 1 KB more: 5 KB, 65 KB, 1025 KB | 10.04 | ✅ **6.06** | 8.05 |
| two streams read (a dot product), 4 KB to 1 MB apart | 12.05 | 12.05 | ✅ **8.07** |
| three streams (c = a + b), 4 KB to 1 MB apart | 9.39 to 10.72 | 10.71 | ✅ **6.74** |
| strides of 1, 4, 16 KB; random | 12.0; 10.69 | 12.0; 10.69 | 12.0; 10.69 |
| a CPU's data: stack, globals, heap, random gaps | 8.28 | 7.79 | **7.71** |
| a frame buffer read, a CPU write after every 3 | **8.02** | 8.25 | 8.26 |
| CPU-like (test 6: code and data) | 9.77 | 8.26 | **8.25** |

XOR wins every power-of-two distance and is as good as interleave on the CPU patterns. The price: areas that interleave alone happened to split, 1 KB past a power of two, now meet in one bank half the time. XORing only the two row bits next to the bank fixes 4 KB, not 64 KB or 1 MB (10.04). Closed page: the map changes nothing (memcpy 9.04, random 9.38 in all three). Strides miss every time in any map; random almost every time. The model saw 0 violations in all 8 runs.

### Measured

`tb_sdram_ctrl` at the chip's refresh rate (`-GREFI_NS=15625`), back to back, SDRAM clocks a word; bursts: 32 reads after each pause, the mean from `vld` to `rdy` in 108 MHz clocks. Lab: the 8 MB test, 3 runs, in Verilator. 0 1 1 is the same as 0 1 0.

| `OPEN_PAGE` `LAZY_REFRESH` `BANK_INTERLEAVE` | sequential write, read | random write, read | two streams | bursts | lab_12, 8 MB |
|---|---|---|---|---|---|
| 0 0 0 (part 1) | 4.02, 5.02 | 4.02, 5.02 | 4.52 | 10.03 | 350 ms |
| 1 0 0 | **2.02, 4.03** | 4.00, ❌ 6.00 | ❌ 5.02 | 8.07 | **235 ms** |
| 0 1 0 | 4.00, 5.02 | 4.02, 5.02 | 4.52 | 10.00 | 351 ms |
| 0 0 1 | 4.02, 5.02 | 4.02, 5.02 | 4.52 | 10.03 | |
| 1 1 0 | 2.01, 4.02 | 4.00, 6.00 | 5.02 | **8.03** | 235 ms |
| 1 0 1 | 2.02, 4.03 | 4.00, 6.00 | **3.03** | 8.07 | |
| 1 1 1 | **2.00, 4.01** | 4.00, 6.00 | **3.03** | **8.02** | **234 ms** |

- **Open page:** sequential writes twice as fast, reads 20 % faster, the 8 MB test a third faster; random reads 20 % slower (nearly all misses). From `vld` to `rdy` (108 MHz clocks): a write 4, a read 8 on a hit; 5 and 9 closed page. On the CPU-like pattern alone it loses (mean 9.87 vs 9.44): code and data share bank 0 and close each other's rows. With bank interleave it wins (8.35).
- **Lazy refresh:** at the chip's rate a REFRESH is 0.5 % of the time, so it saves at most that: bursts 10.03 to 10.00, 8.07 to 8.03. With the bench's 16 times faster refresh the effect shows: 10.65 to 10.00 closed page, 8.91 to 8.07 open page. It pays where refresh costs more: a hotter chip (refresh twice as often), a slower clock.
- **Bank interleave:** alone, no change. With open page, the two streams (a read at 0, a write 65 KB on, in turn) go from 5.02 to 3.03 clocks a word: every access was a miss in bank 0, now every one a hit. At 64 KB apart they would share a bank: that takes `BANK_XOR` (above).

### Auto precharge

READ or WRITE with auto precharge closes the row by itself, after the access. The chip holds that precharge back until tRAS is met, even when the READ comes earlier (ESMT, "Auto precharge": "internally generates the timing to satisfy tRAS (min)"; Micron: "as if an explicit PRECHARGE ... at the earliest possible time").

Auto precharge saves no time at 54 MHz: ACTIVATE to ACTIVATE in a bank needs tRC, 60 ns, 4 clocks, with or without it, and a read waits for its word anyway. Open page does not mix with it at all: it keeps the row open on purpose.

## The real-life concept

- **The memory hierarchy:** small and fast (registers, block RAM) vs big and slow (DRAM); caches exist because of the gap.
- **Latency vs bandwidth:** the first word takes 74 ns; with an open row the next could come every clock.
- **The row buffer as a cache:** a hit is cheap, a miss dearer than no cache at all; the address map decides how often you hit. DDR controllers juggle the same three ideas: open page, refresh postponing, bank interleaving.
- **A datasheet as the spec:** every wait in the controller is a number from the datasheet, in ns, turned into clocks.
- **Refresh:** a memory that forgets needs a keeper, and it steals a little time.
- **IOB flops:** the pin timing set by the silicon, not by the place and route.

## Run it

Simulation (WSL or Linux; [JanusHDL](https://que.no/janushdl/), and [Verilator](https://verilator.org) 5 for the lint and the backup):

```sh
bash 2.sim/run-sim.sh                 # lint, then both benches; output in 2.sim/output
SIMS=verilator bash 2.sim/run-sim.sh  # the backup: the same in Verilator
CONFIGS="000 110" bash 2.sim/run-sim.sh  # part 2: OPEN_PAGE, LAZY_REFRESH, BANK_INTERLEAVE (BANK_XOR) as digits
TRACE=1 bash 2.sim/run-sim.sh         # also the pins of a write and a read (access.csv)
TRAFFIC=1 SIMS=verilator CONFIGS="110 111 1111" bash 2.sim/run-sim.sh  # test 8: the address maps
WAVES=1 bash 2.sim/run-sim.sh         # also tb_lab_12.fst, for WaveCrux
python3 0.doc/draw-lab12.py           # the drawings of 0.doc, from the TRACE=1 file
```

| Bench | What it checks |
|---|---|
| [`tb_sdram_ctrl`](2.sim/tb_sdram_ctrl.sv) | `sdram_ctrl` alone against the SDRAM model, which checks the datasheets: the power-up (200 µs, PRECHARGE, 2 REFRESH, LOAD MODE), tRCD, tRAS, tRP, tRC, tRRD, tRFC, tWR, tMRD, setup and hold of every pin, a REFRESH at least every 8 x 15.6 µs, 4096 in every tREF, every row within tREF, no row open past tRAS max, no WRITE while the chip still drives a read word, DQM's read latency of 2 clocks, auto precharge held back to tRAS as the chip does; each rule from the ESMT M12L64322A and Micron MT48LC2M32B2 sheets, the stricter where they differ. 4 banks, first and last rows and columns, all 16 byte masks, row changes, 4000 random reads and writes against a reference memory, the speed of four patterns, the latency of CPU-like traffic, then a wait longer than tREF (shortened to 4 ms) and all read back. No bus fight on DQ. Each word written is where the address map puts it in the chip. By default for part 1, each part 2 parameter alone, all three, and all four (`CONFIGS`); `TRAFFIC=1`: test 8, standard traffic for the address maps |
| [`tb_lab_12`](2.sim/tb_lab_12.sv) | the chip, over 32 KB, against the same model: the line at power-up, 0 errors, LED0; S1 with a bit flipped in the SDRAM: 1 error, LED1; S1: 0 errors; the ms as the bench counts them; no timing error in the model; part 1 and all three part 2 parameters (`LAB_CONFIGS`) |

The model, [`sdram_model.sv`](../../5.sim/0.models/sdram_model.sv), is eduSOC's too: the SoC bench runs it under `main`.

Board (Gowin EDA 1.9.12, on a Windows path), or open tools only (Apicula):

```sh
cd 1.gowin
gw_sh run-gowin.tcl                                 # -> impl/pnr/lab_12.fs; fails if timing is missed
openFPGALoader -b tangnano20k impl/pnr/lab_12.fs    # or the Gowin Programmer

bash 3.apicula/run-apicula.sh                       # -> 3.apicula/build/lab_12.fs (Yosys, nextpnr, Apicula)
```

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.38.0, Gowin EDA 1.9.12.04, OSS CAD Suite 2026-12-09, 2026-12-15:

<img src="../../0.doc/images/caught.svg" height="16" alt="caught"> caught: a known bug (planted, or an older version) made the bench fail, as it must.

| Check | Result |
|---|---|
| Verilator lint of `lab_12` | clean |
| `tb_sdram_ctrl`, Verilator and JanusHDL `--strict --xprop merge`, part 1 and each part 2 setting (`000 100 010 001 111 1111`, and `0011`): 10 ms of the controller, 5464 writes, about 12950 reads, about 10600 REFRESH each | ✅ 0 timing errors, 0 bus fights, every word where the map puts it |
| `tb_sdram_ctrl` test 8 (`TRAFFIC=1`), Verilator: 21 patterns, open and closed page, bank on top, interleave, interleave + XOR (and XOR of 2 row bits only) | ✅ 0 timing errors in all 8 runs; the table in [Bank interleave](#bank-interleave-two-areas-two-banks) |
| `tb_sdram_ctrl` with a planted bug (PRECHARGE one clock early) | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> tRAS: PRECHARGE 37 ns after ACTIVATE, 3009 times |
| `tb_sdram_ctrl` with a planted bug (no refresh) | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> no REFRESH for 7.8 µs; rows not refreshed for 4 ms; their words read back wrong |
| `tb_sdram_ctrl` with a planted bug (the read word taken a clock late) | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> every read wrong |
| `OPEN_PAGE`, planted: no PRECHARGE before a REFRESH | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> REFRESH with a row open, 9855 times |
| `OPEN_PAGE`, planted: a hit without checking that the bank has a row open | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> WRITE bank 0: no row open; 2967 reads wrong |
| `OPEN_PAGE`, planted: a miss without the PRECHARGE | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> ACTIVATE bank 0: a row is open there, 6264 times |
| `LAZY_REFRESH`, planted: no limit on the debt | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> no REFRESH for 7.8 µs; rows not refreshed for 4064 µs; 320 reads wrong |
| `LAZY_REFRESH`, planted: 8 owed, not 7 | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> the bench: 7.6 µs without REFRESH, more than 7 ticks (the model's 7.8 µs not reached) |
| `OPEN_PAGE` and `LAZY_REFRESH`, planted: 7 owed, not 6, at the chip's refresh rate | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> tRAS max: a row open in bank 0 for 100 µs |
| `BANK_INTERLEAVE`, planted: the ACTIVATE row taken as if the bank were on top | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> 538 reads wrong |
| `BANK_XOR`, planted: the XOR left out (a map still, so every word reads back right) | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> 4803 words not where the map puts them |
| `BANK_XOR`, planted: the open-row lookup with the bank before the XOR | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> ACTIVATE bank 0: a row is open there, 10030 violations; 365 reads wrong |
| planted: the next command 1 clock after LOAD MODE | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> tMRD: a command 1 clock after LOAD MODE |
| planted: READ with DQM high (read DQM latency 2: the READ edge at CL 2) | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> 1987 reads wrong |
| `OPEN_PAGE`, planted: rdy right after the READ, the next command a clock later | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> WRITE while the SDRAM still drives a READ's word, 11 times; 11 bus fights |
| `tb_lab_12`, Verilator and JanusHDL: 20 ms of the chip, 3 lines; part 1, all three part 2 parameters, and all four | ✅ |
| `tb_lab_12` over all 8 MB, Verilator: 3 tests, 6.3 million writes and reads | ✅ 350 ms a test (part 1), 235 ms (`OPEN_PAGE`), 234 ms (all three); the flipped bit found |
| eduSOC `main` (`5.sim/2.soc-rtl`), Verilator, with all three part 2 parameters | ✅ SDRAM pass, 0 timing errors |
| eduBOS5 `run-lint.sh`, all phases incl. IOB and CDC (`checkrtl`); `run-format.sh`; LintCrux; `reuse lint` | 0 findings (IOB: no waiver for the SDRAM); clean; 0 findings; compliant |
| Gowin, timing | met: 108 MHz, Fmax 142.4 MHz (126.4 MHz with all three part 2 parameters, 137.4 MHz with all four); eduSOC (all four): met, Fmax 109.1 MHz, its worst paths outside the SDRAM |
| Gowin, resources | 642 LUT (608 + 34 ALU), 375 registers (122 in the I/O blocks), 1 PLL; with all three part 2 parameters 794 LUT, 460 registers (all four: 793 LUT, 460); eduSOC (all four): 6467 LUT (5742 + 725 ALU), 3047 registers (150 in the I/O blocks) |
| Apicula, timing; resources | met at seeds 1, 2 (the script's default), 3: Fmax 114.0, 115.3, 119.5 MHz; with open page and interleave 113.8 MHz; with all three part 2 parameters (eduSOC's setting) only seed 3 meets it (111.5 MHz; seeds 1, 2: 107.6, 104.4). 839 LUT4, 228 ALU, 263 DFF; IOLOGICI 33, IOLOGICO 56: all 117 SDRAM pin flops in the I/O blocks |

**Status:** simulated; board test pending.

## Try it yourself

1. Time it: work out the ms for 8 MB from 74 ns a word, then compare with the line (350 ms in the bench). Where do the other 40 ms go?
2. Change `T_RCD_NS` to 10 in `sdram_pkg`. Does the bench catch it? On the board, would it fail at once, or only on some chips?
3. Make a pattern that writes each word's address only, and one that writes the same word everywhere. Which faults would each one miss?
4. Light LED2 while a REFRESH goes out. Count them in the bench over 1 ms.
5. **Bold:** bursts. Set the mode register for bursts of 8 and fetch a cache line of 8 words with one READ, one word a clock. Measure the ms of the 8 MB test, and think about what the bus must change to take 8 words at once.
6. **Bold:** stop the refresh and see how long your data lasts. (On a real chip it often survives longer than 64 ms: why must a design never count on that?)

## Go further

- [SDRAM](https://en.wikipedia.org/wiki/Synchronous_dynamic_random-access_memory) and [DRAM](https://en.wikipedia.org/wiki/Dynamic_random-access_memory).
- [fpga4fun: SDRAM](https://www.fpga4fun.com/SDRAM.html): how an SDRAM works, short and with pictures.
- [What every programmer should know about memory](https://lwn.net/Articles/250967/) (Ulrich Drepper, LWN, 2007): the classic, from the cell to the cache.

[Next: 13. Solid storage >](../13.solid-storage/README.md): memory that keeps its data with the power off.<!-- nav -->

-----------
#### End-of-Document
