[< Prev: 11. I2C master](../11.I2C_master/README.md) · [Back to **eduBOS5**](../../README.md)<!-- nav -->

# SDRAM

This memory forgets. Each bit is a tiny charge in a capacitor that leaks away, so every row must be read and written back about every 64 ms, forever, or your data fades.

**What you'll build:** a controller for the 64 Mbit SDRAM in the chip package, 80 times more than the 828 Kbit of block RAM on the GW2AR-18. More room, but it needs a controller, and it makes you wait. The wave tables of [18.soundsprites](../18.soundsprites), the sound samples of [19.soundblaster](../19.soundblaster), the sprite images of [20.videosprites](../20.videosprites) and the RTOS's task stacks all want it.

**Where it lives:** the RAM in your PC, phone and game console is DRAM too, built on the one-transistor cell Robert Dennard invented at IBM in 1966. Its descendants (DDR, LPDDR, GDDR) still open rows, wait and refresh.

The chip of this lab has no CPU. It writes a pattern into all 8 MB, reads it back, counts the wrong words and prints one line on your PC. S1 tests again, with the next pattern.

```
SDRAM: 8 MB, pattern 1: written, read back, 0 errors, 350 ms
```

## Block RAM or SDRAM

<table>
<tr><th></th><th>🧱 Block RAM (eduSOC's DMEM)</th><th>🗄️ SDRAM (this lab)</th></tr>
<tr><td>📦 <b>Size</b></td><td>828 Kbit, in the FPGA</td><td>64 Mbit (8 MB), a second chip in the package</td></tr>
<tr><td>⏱️ <b>A read</b></td><td>the next clock</td><td>open the row, wait, ask, wait 2 clocks: 74 ns here</td></tr>
<tr><td>🧭 <b>Address</b></td><td>one number</td><td>bank, row, column, sent in two steps</td></tr>
<tr><td>🔌 <b>Wires</b></td><td>none: inside the fabric</td><td>clock, 3 command pins, 13 address pins, 4 byte masks, 32 data pins</td></tr>
<tr><td>🫗 <b>Keeps its data</b></td><td>while powered</td><td>while powered <b>and</b> refreshed, every row in 64 ms</td></tr>
<tr><td>🧑‍🔧 <b>Needs</b></td><td>nothing</td><td>a controller: a power-up sequence, timing, refresh</td></tr>
</table>

> 💡 **The deal:** block RAM is fast and small; SDRAM is big and slow to start. Once a row is open, its words come fast. Caches, bursts and "open page" controllers all live on that.

## How it works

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
- each pin has its own flop, kept (`syn_preserve`, `keep`): synthesis would merge flops that always hold the same value, like the 32 DQ enables, and one flop cannot sit in 32 pins.

| Gowin, `I/O Register as FF` | eduSOC | lab_12 |
|---|---|---|
| the old controller | 115: the 32 DQ enables stayed in the fabric, each fed its own logic | |
| this one | 149: all 117 SDRAM pin flops, and the rest as before | 122: all 117 SDRAM pin flops (21 out, 32 data out, 32 enables, 32 data in), 3 LEDs, the UART, S1 |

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

## The real-life concept

- **The memory hierarchy:** small and fast (registers, block RAM) vs big and slow (DRAM); caches exist because of the gap.
- **Latency vs bandwidth:** the first word takes 74 ns; with an open row the next could come every clock.
- **A datasheet as the spec:** every wait in the controller is a number from the datasheet, in ns, turned into clocks.
- **Refresh:** a memory that forgets needs a keeper, and it steals a little time.
- **IOB flops:** the pin timing set by the silicon, not by the place and route.

## Run it

Simulation (WSL or Linux; [JanusHDL](https://que.no/janushdl/), and [Verilator](https://verilator.org) 5 for the lint and the backup):

```sh
bash 2.sim/run-sim.sh                 # lint, then both benches; output in 2.sim/output
SIMS=verilator bash 2.sim/run-sim.sh  # the backup: the same in Verilator
TRACE=1 bash 2.sim/run-sim.sh         # also the pins of a write and a read (access.csv)
WAVES=1 bash 2.sim/run-sim.sh         # also tb_lab_12.fst, for WaveCrux
python3 0.doc/draw-lab12.py           # the drawings of 0.doc, from the TRACE=1 file
```

| Bench | What it checks |
|---|---|
| [`tb_sdram_ctrl`](2.sim/tb_sdram_ctrl.sv) | `sdram_ctrl` alone against the SDRAM model, which checks the datasheets: the power-up (200 µs, PRECHARGE, 2 REFRESH, LOAD MODE), tRCD, tRAS, tRP, tRC, tRRD, tRFC, tWR, tMRD, setup and hold of every pin, a REFRESH at least every 8 x 15.6 µs, every row within tREF. 4 banks, first and last rows and columns, all 16 byte masks, row changes, 4000 random reads and writes against a reference memory, then a wait longer than tREF (shortened to 4 ms) and all read back. No bus fight on DQ |
| [`tb_lab_12`](2.sim/tb_lab_12.sv) | the chip, over 32 KB, against the same model: the line at power-up, 0 errors, LED0; S1 with a bit flipped in the SDRAM: 1 error, LED1; S1: 0 errors; the ms as the bench counts them; no timing error in the model |

The model, [`sdram_model.sv`](../../5.sim/0.models/sdram_model.sv), is eduSOC's too: the SoC bench runs it under `main`.

Board (Gowin EDA 1.9.12, on a Windows path), or open tools only (Apicula):

```sh
cd 1.gowin
gw_sh run-gowin.tcl                                 # -> impl/pnr/lab_12.fs; fails if timing is missed
openFPGALoader -b tangnano20k impl/pnr/lab_12.fs    # or the Gowin Programmer

bash 3.apicula/run-apicula.sh                       # -> 3.apicula/build/lab_12.fs (Yosys, nextpnr, Apicula)
```

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.37.0, Gowin EDA 1.9.12.04, OSS CAD Suite 2026-12-09, 2026-12-14:

| Check | Result |
|---|---|
| Verilator lint of `lab_12` | clean |
| `tb_sdram_ctrl`, Verilator and JanusHDL `--strict --xprop merge`: 9 ms of the controller, 2099 writes, 2977 reads, 8959 REFRESH | ✅ 0 timing errors, 0 bus fights |
| `tb_sdram_ctrl` with a planted bug (PRECHARGE one clock early) | ❌ tRAS: PRECHARGE 37 ns after ACTIVATE, 3009 times |
| `tb_sdram_ctrl` with a planted bug (no refresh) | ❌ no REFRESH for 7.8 µs; rows not refreshed for 4 ms; their words read back wrong |
| `tb_sdram_ctrl` with a planted bug (the read word taken a clock late) | ❌ every read wrong |
| `tb_lab_12`, Verilator (3 s) and JanusHDL (101 s): 20 ms of the chip, 3 lines | ✅ |
| `tb_lab_12` over all 8 MB, Verilator: 3 tests, 6.3 million writes and reads, 1.07 s of the chip in 184 s | ✅ 350 or 351 ms a test, as the bench counts it; the flipped bit found |
| eduSOC `main` (`5.sim/2.soc-rtl`), Verilator | ✅ SDRAM pass, 0 timing errors |
| eduBOS5 `run-lint.sh`, all phases incl. IOB and CDC (`checkrtl`); `run-format.sh`; LintCrux; `reuse lint` | 0 findings (IOB: no waiver for the SDRAM); clean; 0 findings; compliant |
| Gowin, timing | met: 108 MHz, Fmax 124.7 MHz; eduSOC: met, Fmax 117.3 MHz, no hold violation (4 before) |
| Gowin, resources | 632 LUT (598 + 34 ALU), 354 registers (122 in the I/O blocks), 1 PLL; eduSOC: 6266 LUT (5589 + 677 ALU), 2941 registers (149 in the I/O blocks) |
| Apicula, timing; resources | met: Fmax 111.5 MHz; 803 LUT4, 228 ALU, 334 DFF; the pin flops stay in the fabric (IOLOGIC 0: the flow does not ask nextpnr for `--vopt ioreg_in_iob`) |

**Status:** simulated; board test pending.

## Try it yourself

1. Time it: work out the ms for 8 MB from 74 ns a word, then compare with the line (350 ms in the bench). Where do the other 40 ms go?
2. Change `T_RCD_NS` to 10 in `sdram_pkg`. Does the bench catch it? On the board, would it fail at once, or only on some chips?
3. Make a pattern that writes each word's address only, and one that writes the same word everywhere. Which faults would each one miss?
4. Light LED2 while a REFRESH goes out. Count them in the bench over 1 ms.
5. **Bold:** keep the row open ("open page"): after a READ or WRITE, stay in the row; when the next word is in the same row, skip ACTIVATE and PRECHARGE. Measure the new ms. Mind tRAS, the refresh (close the row first) and a row change in another bank.
6. **Bold:** stop the refresh and see how long your data lasts. (On a real chip it often survives longer than 64 ms: why must a design never count on that?)

## Go further

- [SDRAM](https://en.wikipedia.org/wiki/Synchronous_dynamic_random-access_memory) and [DRAM](https://en.wikipedia.org/wiki/Dynamic_random-access_memory).
- [fpga4fun: SDRAM](https://www.fpga4fun.com/SDRAM.html): how an SDRAM works, short and with pictures.
- [What every programmer should know about memory](https://lwn.net/Articles/250967/) (Ulrich Drepper, LWN, 2007): the classic, from the cell to the cache.

[Next: 13. Solid storage >](../13.solid-storage/README.md): memory that keeps its data with the power off.<!-- nav -->

-----------
#### End-of-Document
