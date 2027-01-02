[< Prev: 12. SDRAM](../12.SDRAM/README.md) · [Back to **eduBOS5**](../../README.md) · [Next: 14. I2S master >](../14.I2S_master/README.md)<!-- nav -->

# Solid storage

Flash memory got its name because erasing it reminded a colleague of its inventor of a camera flash: a whole block wiped at once. Learn to live with that, and your high scores survive the power going off.

**What you'll build:** storage that keeps its data with the power off, in two chips with no CPU. First the on-board SPI flash: a counter that counts your power-ups. Then the microSD card: wake it up and read its table of contents.

```
sector 0x7ff000: count 00000003
erased in 00049871 us, programmed in 00000412 us, read back 00000003

sd: OCR c0ff8000, block 0 signature 55aa
partition 1: type 0c, start LBA 00002000, CRC16 1a2b = 1a2b
```

**Where it lives:** Fujio Masuoka invented flash at Toshiba in 1980. It is in every phone, USB stick, SSD and camera card now, and the FAT file system on your card is the one the SD standard picks for cards up to 32 GB.

| Part | What | The lesson |
|---|---|---|
| [**1. The on-board SPI flash**](#1-the-on-board-spi-flash) | a power-up counter in the flash's last sector | erase to 1s, program to 0s, wait, wear |
| [**2. The microSD card**](#2-the-microsd-card) | start the card in SPI mode, read block 0 | a start-up handshake, CRCs, blocks under a file system |

<div align="center">
  <img alt="Two chips, no CPU. Part 1, lab_13_1: S1 or power-up starts flash_store (read, erase, program, read back), which sends bytes through spi_master at 13.5 MHz to the 8 MB SPI flash on the board; the bytes it got go to text_printer and uart_tx to the PC, and the count to the LEDs. Part 2, lab_13_2: the same with sd_reader (start the card, read block 0), sd_spi at 360 kHz then 18 MHz, and the microSD card in the slot; LEDs show pass or fail" width="100%" src="0.doc/lab13-blocks.png">
</div>

Both chips are built as labs 10 to 12: a state machine talks to the storage through eduSOC's SPI engine, and a text printer ([`text_printer`](0.common/text_printer.sv), lab 10's line printer made general) turns the bytes it got into hex text for [lab 7](../07.UART/README.md)'s UART.

## 1. The on-board SPI flash

The 8 MB flash that holds the FPGA's bitstream has 7 MB to spare. [Lab 10](../10.SPI_master/README.md) read it; this part writes it.

### Erase, then program

<div align="center">
  <img alt="Flash: erase to 1s, program only to 0s. 1, erased: ff ff ff ff, all bits 1. 2, program 1: 00 00 00 01, 1s become 0s, OK. 3, program 2 over it: 00 00 00 02 asks bit 1 to go from 0 to 1, the chip cannot. 4, erase the sector (4 KB, 50 ms), then program 2: OK. Below, the 8 MB: the FPGA's bitstream at the start (eduSOC: 907 KB), refused below 0x100000; free from 0x100000, 7 MB; the count in the last sector, 0x7ff000. Each erase wears the sector: 100 000 erases, then it may fail" width="100%" src="0.doc/lab13-flash-rules.png">
</div>

<table>
<tr><th></th><th>🧠 RAM</th><th>💾 Flash</th></tr>
<tr><td>✏️ <b>Write</b></td><td>any byte, any value</td><td>a <b>program</b> turns 1s to 0s, 256 bytes (a page) at most</td></tr>
<tr><td>🧽 <b>Back to 1</b></td><td>just write it</td><td>an <b>erase</b>: a whole 4 KB sector at once</td></tr>
<tr><td>⏱️ <b>Time</b></td><td>a clock</td><td>program 0.4 ms, erase 50 ms (typical; 2 ms and 2 s at most)</td></tr>
<tr><td>🔁 <b>Lifetime</b></td><td>no limit</td><td>about 100 000 erases a sector</td></tr>
<tr><td>🔌 <b>Power off</b></td><td>gone</td><td>kept, for 20 years</td></tr>
</table>

> 💡 Flash is not slow RAM: it is a block device. Plan every write as "erase a sector, program it again".

### One count, 8 commands

<div align="center">
  <img alt="One count: 8 commands. 1, 03 read: 4 bytes, the count. 2, 06 write enable, before every erase. 3, 20 erase the sector, 4 KB to ff. 4, 05 status again and again until WIP is 0, 50 ms typical, 2 s max. 5, 06 write enable, before every program. 6, 02 program, 4 bytes, count + 1. 7, 05 status until WIP is 0, 0.4 ms typical, 2 ms max. 8, 03 read back: the same as written? The status register: bit 0 WIP, write in progress; bit 1 WEL, write enabled; the erase and the program clear WEL, so a new 06 each time. A page is 256 bytes; a program past its end wraps to the page's start" width="100%" src="0.doc/lab13-flash-steps.png">
</div>

The count is 8 decimal digits, 4 bytes ([BCD](https://en.wikipedia.org/wiki/Binary-coded_decimal)): `00000003` in the flash reads as `00000003` in a hex dump. An erased sector reads `ffffffff`, not a number: the count starts at 1.

`flash_store` walks the 8 steps. Each step is one command; between two, CS_n goes high for 8 clocks. The two status steps send `05` once and then keep clocking: the flash sends its status again with every byte, until WIP is 0. While it waits, a microsecond counter runs, so the text shows how long the erase and the program took.

**The guard:** the bitstream lives at the start of the flash; erase a sector there and the board does not start until you load it again. `flash_store` refuses any address below `USER_START` (`0x100000`) and prints `refused, the bitstream is there` without sending a command. eduSOC's flash example ([`flash.c`](../../4.sw/examples/flash.c)) uses the same line.

### The chip: lab_13_1

| Block | Its job |
|---|---|
| [`flash_store`](LAB_1---SPI-flash/1.gowin/src/flash_store.sv) | the 8 steps; the guard; the µs timer; the report |
| [`spi_master`](../../2.rtl/1.lib/spi/spi_master.sv) | one byte out and one in, 13.5 MHz, mode 0 (lab 10's) |
| [`text_printer`](0.common/text_printer.sv) | the report as hex text |
| [`uart_tx`](../07.UART/1.gowin/src/uart_tx.sv) | lab 7's transmitter, 115200 baud 8N1 |
| [`lab_13_1`](LAB_1---SPI-flash/1.gowin/src/lab_13_1.sv), [`lab_13_1_pkg`](LAB_1---SPI-flash/1.gowin/src/lab_13_1_pkg.sv) | the chip: PLL, S1, the LEDs; the commands, the addresses, the text |

| On the board | What it does |
|---|---|
| power-up, **S1** | count one more, print it |
| LED0, LED1 | read back right; wrong (or refused) |
| LED2-LED5 | the count's last digit, a lit LED is a 1 |

Nothing to wire: the flash is on the board, on the pins lab 10 uses. The first count goes out at power-up, before your terminal is open: press S1.

### The software side

eduSOC's flash driver does the same from C: `flash_erase_sector(addr)` (`06`, `20`, wait with a 3 s limit), `flash_program(addr, buf, n)` (`06`, `02`, wait, 10 ms limit; one page at most). Both return -1 on a time-out, and both refuse the bitstream. Try it with `make app APP=flash` in `6.build`.

### The real-life concept

- **Erase blocks:** a NOR flash, a NAND flash in an SSD, an SD card: all erase in big blocks and program in pages.
- **Wear leveling:** each erase wears the cells. SSDs and cards spread the writes over all blocks, behind your back.
- **Busy polling:** start, then ask "done?" until it is; with a time limit, because a dead chip says "busy" forever.

## 2. The microSD card

Thousands of times more space, removable, and readable on a PC. But first, a handshake.

### Wake it up

<div align="center">
  <img alt="Waking a microSD card in SPI mode. 1, 80 clocks with CS high: the card powers up. 2, CMD0, go idle; CS low selects SPI mode; R1 01. 3, CMD8, 2.7-3.6 V? pattern aa; R1 01 and 1aa. 4, CMD55 + ACMD41, start up, HCS: we know SDHC; R1 01 busy, again, 1 s at most; 00 ready. 5, CMD58, the OCR, CCS = SDHC; R1 00, c0ff8000. 6, CMD17, read block 0 at 18 MHz; R1 00, the token fe, 512 bytes, CRC16. Below: every command is 6 bytes, 01 + index, a 4-byte argument, CRC7 + 1; the answer R1 comes 1 to 8 bytes later, the host sends ff to clock it in. CMD17 for block 0: 51 00 00 00 00 55" width="100%" src="0.doc/lab13-sd-init.png">
</div>

<table>
<tr><th>Step</th><th>Why</th></tr>
<tr><td>🔌 <b>80 clocks, CS high, 360 kHz</b></td><td>the card powers up; until it is ready, 400 kHz at most</td></tr>
<tr><td>🔄 <b>CMD0</b> with CS low</td><td>reset; the card picks SPI mode because CS is low</td></tr>
<tr><td>🔋 <b>CMD8</b></td><td>"do you take 3.3 V?"; a card from 2006 on echoes <code>1aa</code>, an older one says "illegal command"</td></tr>
<tr><td>⏳ <b>ACMD41</b>, again and again</td><td>starts the card, which takes up to a second; HCS says we understand big cards</td></tr>
<tr><td>📏 <b>CMD58</b></td><td>CCS: 1 for SDHC/SDXC, which count in blocks; 0 for SDSC, which counts in bytes</td></tr>
<tr><td>📖 <b>CMD17</b>, 18 MHz</td><td>one block of 512 bytes, then its CRC16</td></tr>
</table>

> 💡 Every answer is checked. A missing card answers nothing (`ff`): the chip prints `sd: no good answer to CMD00, R1 ff` and lights LED1.

### Block 0

<div align="center">
  <img alt="Block 0, the MBR: boot code from byte 0 (a card does not use it), the 4 partition entries from byte 446, the signature 55 aa at bytes 510 and 511. Partition 1's 16 bytes: status, 3 CHS bytes, the type, 3 CHS bytes, the start LBA, 4 bytes least significant first, and the size, 4 bytes. Types: 0b, 0c FAT32, 0e FAT16, 07 exFAT. The layers: blocks of 512 bytes, block 0 the MBR, the partition with FAT, the files" width="100%" src="0.doc/lab13-sd-mbr.png">
</div>

A card is a row of 512-byte blocks. Block 0 holds the MBR (master boot record): where the partitions are. `sd_reader` keeps 7 bytes of it: the type and the start of partition 1, and the signature `55 aa` that says "this is an MBR". A card formatted on a PC: type `0c` (FAT32), start at block 8192 (`00002000`). A card over 32 GB comes as exFAT (type `07`): format it FAT32 first. Windows' own dialog offers no FAT32 there; `mkfs.fat -F 32` in Linux does it.

**The CRC16:** the card sends the block's CRC16 after it. SPI mode does not ask the host to check it; `sd_reader` computes its own as the bytes come in (the same `sd_pkg` functions as eduSOC's SD-bus engine) and prints both. They must match.

### The chip: lab_13_2

| Block | Its job |
|---|---|
| [`sd_reader`](LAB_2---microSD/1.gowin/src/sd_reader.sv) | the start-up and the block: commands with their CRC7, R1 within 10 bytes, the 1 s and 100 ms limits, the CRC16 |
| [`sd_spi`](../../2.rtl/1.lib/sd/sd_spi.sv) | eduSOC's SPI-mode engine: `spi_master`, mode 0, CS on D3 |
| [`sd_pkg`](../../2.rtl/1.lib/sd/sd_pkg.sv) | CRC7 and CRC16, a bit or a byte at a time |
| [`text_printer`](0.common/text_printer.sv), [`uart_tx`](../07.UART/1.gowin/src/uart_tx.sv) | the text, as in part 1 |
| [`lab_13_2`](LAB_2---microSD/1.gowin/src/lab_13_2.sv), [`lab_13_2_pkg`](LAB_2---microSD/1.gowin/src/lab_13_2_pkg.sv) | the chip: PLL, S1, the LEDs; the commands, the clock dividers, the text |

| On the board | What it does |
|---|---|
| power-up, **S1** | start the card, read block 0, print it (change the card, press S1) |
| LED0, LED1 | block 0 read; a command failed |
| LED2-LED4 | the command it got to: 0 CMD0 ... 5 CMD17, a lit LED is a 1 |
| LED5 | lit while it talks to the card (a blink) |

The slot is on the board, on the pins of eduSOC: 83 CLK, 82 CMD (MOSI), 81 D3 (CS), 84 D0 (MISO).

### The software side

eduSOC's [`sd_card`](../../2.rtl/1.lib/sd/sd_card.sv) has both of the card's modes, picked by `SD_BUS` when you build:

| | SPI mode (`SD_BUS=0`) | SD bus (`SD_BUS=1`) |
|---|---|---|
| Engine | [`sd_spi`](../../2.rtl/1.lib/sd/sd_spi.sv), this lab's | [`sd_bus`](../../2.rtl/1.lib/sd/sd_bus.sv) |
| Data lines | 1 | 4 (after ACMD6) |
| Commands | the driver sends 6 bytes, polls R1 | the engine sends, checks the CRC7 and the end bits |
| Data | the driver reads 512 bytes | the engine checks the CRC16 of each line |

The C side: [`sd.c`](../../4.sw/drivers/sd.c) starts the card and reads blocks, in either mode; [`fat.c`](../../4.sw/drivers/fat.c) finds a file in the root directory. `make app APP=sdcard` prints `HELLO.TXT` from your card.

### The real-life concept

- **A handshake before the data:** USB, PCIe, Ethernet, SD: each link agrees on voltage, speed and features first.
- **Layers:** blocks, then a partition table, then a file system, then files. Your PC reads the same card the same way.
- **CRC:** a check value that catches a flipped bit; CRC7 for 6-byte commands, CRC16 for blocks.

## Run it

Simulation (WSL or Linux; [JanusHDL](https://que.no/janushdl/), and [Verilator](https://verilator.org) 5 for the lint and the backup), in each part's folder:

```sh
bash 2.sim/run-sim.sh                 # lint, then the benches; output in 2.sim/output
SIMS=verilator bash 2.sim/run-sim.sh  # the backup: the same in Verilator
WAVES=1 bash 2.sim/run-sim.sh         # also the chip's .fst, for WaveCrux
python3 ../0.doc/draw-lab13.py        # the drawings of 0.doc
```

| Bench | What it checks |
|---|---|
| [`tb_lab_13_1`](LAB_1---SPI-flash/2.sim/tb_lab_13_1.sv) | the chip against eduSOC's flash model ([`spi_flash_model.sv`](../../5.sim/0.models/spi_flash_model.sv)): counts 1 and 2; `00000999` to `00001000`; S1 twice while printing; the text, the times, the LEDs, the flash's bytes. The model fails a program without `06`, a 0 that must become 1, a command while busy, CS_n high too short (20 ns) or mid-byte. Again with the counter at `0x0ff000`: refused, no command |
| [`tb_lab_13_2`](LAB_2---microSD/2.sim/tb_lab_13_2.sv) | the chip against eduSOC's card model ([`sd_card_model.sv`](../../5.sim/0.models/sd_card_model.sv)), SPI mode: the text and the LEDs at power-up and after S1. Three cards: SDHC; a slow SDSC (R1 after 8 bytes, the block after 200); none |
| [`tb_sd_card`](LAB_2---microSD/2.sim/tb_sd_card.sv) | eduSOC's `sd_card` alone, as `sd.c` drives it, in both modes: start-up, blocks 0 and 64 against the model, in SPI mode and on the SD bus (1 and 4 lines, 18 MHz and 400 kHz); an SDHC card, and a slow SDSC one (SD bus: the response 64 clocks late); on the SD bus also two CMD17s that get no block (out of range, no card): the wait ends at once |

The card model checks the SD specification as a card sees it: 74 clocks with CS high (CMD high) first; 400 kHz at most until the card is ready; the CRC7 of CMD0 and CMD8; CMD8 before an ACMD41 with HCS for SDHC; block-aligned SDSC addresses; 25 MHz at most; 5 ns setup and hold at each rising CLK; nobody driving CMD or D0 while the card does.

Board (Gowin EDA 1.9.12, on a Windows path), or open tools only (Apicula), in each part's folder:

```sh
cd 1.gowin
gw_sh run-gowin.tcl                                   # -> impl/pnr/lab_13_<n>.fs; fails if timing is missed
openFPGALoader -b tangnano20k impl/pnr/lab_13_<n>.fs  # or the Gowin Programmer

cd ..
bash 3.apicula/run-apicula.sh                         # -> 3.apicula/build/lab_13_<n>.fs
```

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.42.0, Gowin EDA 1.9.12.04, OSS CAD Suite 2026-12-09:

| Check | Part 1, flash | Part 2, microSD |
|---|---|---|
| Verilator lint of the chip | clean | clean |
| `tb_lab_13_1`, `tb_lab_13_2`: Verilator, JanusHDL `--strict --xprop merge` | ✅ 2 runs, 6 counts, 40 commands | ✅ 3 cards, 484 characters |
| `tb_sd_card`: Verilator, JanusHDL | | ✅ 4 runs, both modes, 7168 bytes |
| eduBOS5 `run-lint.sh`, all phases incl. IOB and CDC; `run-format.sh --check`; LintCrux; `reuse lint` | 0 findings; clean; clean; compliant | the same |
| Gowin, timing | met: 108 MHz, Fmax 156.3 MHz | met: 108 MHz, Fmax 117.1 MHz |
| Gowin, resources | 724 LUT (34 of them ALU), 380 registers (12 in the I/O blocks), 1 PLL | 720 LUT, 387 registers (12 in the I/O blocks), 1 PLL |
| Apicula, timing; resources | met at seed 3: Fmax 112.4 MHz (seed 1: 101.6); 821 LUT4, 106 ALU, 374 DFF; 12 pin flops in the I/O blocks | met at seeds 2 and 3: Fmax 111.4 MHz (seed 1: 107.8); 923 LUT4, 160 ALU, 380 DFF; 12 pin flops in the I/O blocks |

Planted bugs, one at a time, each must fail:

<img src="../../0.doc/images/caught.svg" height="16" alt="caught"> caught: a known bug (planted, or an older version) made the bench fail, as it must.

| Planted bug | Caught by | Result |
|---|---|---|
| no write enable (`06`) before the program | the flash model | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> "program without write enable", count not stored |
| no erase before the program | the flash model: a 0 that must become 1 | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> "02 over 01 asks a 0 to become 1" |
| no wait for WIP after the erase | the flash model: a command while busy | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> "command 06 while busy" |
| the guard removed, the counter at `0x0ff000` | the flash model: an erase in the bitstream | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> "erase at 0ff000, below 100000", 8 commands, want 0 |
| a wrong CRC7 polynomial | the card model: CMD0 with a bad CRC7 | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> "SPI CMD0 with a bad CRC7": no good answer to CMD00 |
| ACMD41 without HCS | the card stays busy: no block | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> no text in 50 ms, no block read |
| 40 clocks at power-up, not 74 | the card model | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> "CMD or CS low after 40 power-up clocks, 74 needed" |
| the start-up at 18 MHz, not 400 kHz | the card model | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> "CLK at 17999 kHz before the card is ready" |
| R1 polled 8 bytes, not 10 (a card with NCR 8) | the bench: no R1 | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> "no good answer to CMD00, R1 ff" |
| a wrong CRC16 polynomial, SD bus | `sd_bus`: data CRC error | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> CRC16 error on both block reads |

**Status:** simulated; board test pending.

## Try it yourself

1. Power the board off and on a few times. Does the count go up by one each time?
2. At 100 000 erases, how long would the counter's sector last at one S1 a second? Now let each count take the next 4 bytes still `ff`, and erase only when the sector is full: how long now?
3. Format a card on your PC as FAT32, then as exFAT. What type does part 2 print?
4. Read block `start LBA` instead of block 0: the partition's boot sector. Print its bytes 3 to 10, the name of the program that formatted it.
5. **Bold:** save TetriSaraj's high score in the flash, so it survives a power cycle.

## Go further

- [Flash memory](https://en.wikipedia.org/wiki/Flash_memory) and [wear leveling](https://en.wikipedia.org/wiki/Wear_leveling).
- [SD card](https://en.wikipedia.org/wiki/SD_card), [Master boot record](https://en.wikipedia.org/wiki/Master_boot_record) and [FAT](https://en.wikipedia.org/wiki/File_Allocation_Table).
- [How to use MMC/SDC](http://elm-chan.org/docs/mmc/mmc_e.html) (ChaN, the author of FatFs): SPI mode in one page.
- [CRC](https://en.wikipedia.org/wiki/Cyclic_redundancy_check): why a few check bits catch so much.

[Next: 14. I2S master >](../14.I2S_master/README.md)<!-- nav -->

-----------
#### End-of-Document
