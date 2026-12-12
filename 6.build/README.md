[Back to **README**](../README.md)

# 6.build

eduSOC's builds: the CSR, the firmware, the Gowin bitstream. Also the lint, format and LEQ scripts ([`hw_build.lint`](hw_build.lint)) and LintCrux ([`lintcrux_build`](lintcrux_build)).

```sh
cd 6.build
make csr_all        # csr_build/csr.rdl -> generated-files/ (PeakRDL)
make sw_all         # ../4.sw/main.c -> sw_build/main.elf, .bin, .dump; sw_build/imem.INIT.vh
make apps           # ../4.sw/examples/*.c -> sw_build/<name>/: .elf, .bin, .dump; imem.hex (the bench)
make hw_all         # Gowin EDA, batch: hw_build/impl/pnr/eduSOC.fs (HDMI; VIDEO_OUT=LCD: the LCD)
make hw_all FCAPZ=1 # the same, with on-chip debug: fCAPZ's logic analyzer and virtual I/O on JTAG
make load           # sw_build/main.bin into a running board, over the UART
make load APP=edid  # an example instead
```

| File | What |
|---|---|
| [`csr_build/csr.rdl`](csr_build/csr.rdl) | the registers, SystemRDL. `make csr_all` writes `generated-files/`: `csr.sv`, `csr_pkg.sv` (RTL), `csr.h` (firmware), `html/` (the map; not tracked). Never edit them by hand |
| [`MakefileCSR`](MakefileCSR) | the PeakRDL steps; clock and memory sizes from [`soc_pkg.sv`](../2.rtl/3.eduSOC/soc_pkg.sv) |
| [`../4.sw/`](../4.sw) | the firmware: `boot.s` (start-up), `link.lds` (IMEM, DMEM), `edusoc.h` (register access, console, delays), `main.c`; `drivers/` (one per peripheral, FAT), `examples/` (one program per peripheral) |
| [`imem.INIT.py`](imem.INIT.py) | `main.bin` to `sw_build/imem.INIT.vh`, IMEM's initial value (tracked: lint, bench and bitstream use it); an example's `.bin` to `sw_build/<name>/imem.hex` (tracked: the bench loads it) |
| [`font.INIT.py`](font.INIT.py) | `sw_build/font.INIT.vh`, the video glyphs: ASCII from the console font Lat15-VGA16 (its notice: `LICENSES/LicenseRef-u-vga16.txt`), our tiles (tracked) |
| [`imem.UART.py`](imem.UART.py) | loads a program over the UART, no new bitstream |
| [`run-hwbuild.tcl`](run-hwbuild.tcl) | the Gowin batch flow, GW2AR-LV18QN88C8/I7 |
| [`eduSOC.cst`](eduSOC.cst), [`eduSOC.sdc`](eduSOC.sdc) | pins of the Tang Nano 20K; clocks and the 3-stage multicycle paths |
| `eduSOC.video_hdmi.*`, `eduSOC.video_lcd.*` | pins 33-40 and the pixel clocks of each video output; `make filelist VIDEO_OUT=...` appends one pair to `eduSOC.cst` and `.sdc`, into `hw_build/eduSOC.*` |
| [`eduSOC.fcapz.sdc`](eduSOC.fcapz.sdc), [`eduSOC.fcapz.prob`](eduSOC.fcapz.prob) | `FCAPZ=1`: the debug clocks (fCAPZ's 27 MHz side, TCK) as asynchronous groups; the ELA's probe map, for fCAPZ's host ([lab 5](../1.labs/05.debug-bringup/README.md)) |
| [`check-timing.tcl`](check-timing.tcl) | after place and route: the multicycle paths hit what they should, timing passes |

## CSR map

At `0x2000_0000`, a page of `0x100` bytes per peripheral:

| Offset | Block | Registers |
|---|---|---|
| `0x000` | sys | `id` (`0x6553_4F43`), `version`, `clk_mhz`, `scratch` |
| `0x100` | uart | `rx` (valid, oflow, data; a read takes the byte), `tx` (busy, data) |
| `0x200` | gpio | `led` (led0, led1), `btn` (s1, s2, debounced) |
| `0x300` | rtc | `nsec` (a read latches the seconds), `sec_lo`, `sec_hi`, `set_*`, `ctrl.load` |
| `0x400` | i2c | `cmd` (addr, start, read, write, write_multiple, stop), `status` (cmd_ready, tx_ready, rx_valid, busy, bus_active, missed_ack), `tx` (data, last), `rx` (valid, last, data; a read takes it), `info.khz` |
| `0x500` | spi | `ctrl` (div, cs), `tx` (a write sends a byte), `rx` (busy, data) |
| `0x600` | sd | SPI mode: `ctrl` (div, cs), `tx`, `rx`. SD bus: `ctrl` (div, width4), `arg`, `cmd` (index, resp, crc, data), `resp0`-`resp3`, `status` (sd_bus, dat0, busy, timeouts, CRC errors, data_ready), `data` (the block, a word a read) |
| `0x700` | ws2812 | `rgb` (red, green, blue; a write sends a colour), `status` (busy, full) |
| `0x800` | i2s | `data` (left, right; a write queues a sample), `status` (count, full, underrun), `ctrl.enable`, `rate.hz` |
| `0x900` | gamepad | `ctrl` (div, cs), `tx`, `rx`: SPI mode 3, LSB first |
| `0xA00` | hspi | `tx`, `rx` (valid, data), `status` (tx_full, tx_empty, rx_oflow, tx_uflow, active) |
| `0xB00` | video | `info` (cols, rows, hdmi), `ctrl` (enable, backlight), `frame.count`, `status.hpd` |

The video frame buffer is on its own page: `0x3000_0000` the cells (a word each, row by row: glyph `[7:0]`, colour `[11:8]`, background `[15:12]`), `0x3001_0000` the glyphs (a word a pixel row, 16 a glyph). The register triggers (`*_trigger`) are internal: the write of their register, a clock later. A CSR read answers two clocks after its request, a write at once: the readback mux is retimed (`MakefileCSR`), or it would not meet 108 MHz.

## Firmware

RV32IM with Zicntr, the xPack `riscv-none-elf-gcc` (`CROSS=` for another). The program in `../4.sw/main.c` says hello, checks the CSR and the SDRAM, then blinks LED0, shows S1 on LED1, reports button presses and echoes the console. Console: 115200 baud, 8N1, in Tera Term ([Console](#console)).

The examples (`../4.sw/examples`, `make load APP=<name>` into a running board), each on a driver of `../4.sw/drivers`:

| APP | Driver | What it does |
|---|---|---|
| `rtc` | `rtc` | sets the clock just before `sec_lo` carries into `sec_hi`, checks it against the cycle counter, prints the time once a second ([lab 1](../1.labs/01.poor-student-RTC/README.md)) |
| `edid` | `i2c` | reads the monitor's EDID over the HDMI DDC lines: maker, name, preferred mode, standard and established modes |
| `flash` | `flash` | the SPI flash: JEDEC ID, the first bytes; erase and program are refused below `FLASH_USER_START` (the end of the bitstream, `flash.h`); erases, programs and reads back a sector above it |
| `rainbow` | `ws2812` | the RGB LED walks the colour wheel |
| `gamepad` | `gamepad` | a DS2 pad in analog mode: buttons and sticks, printed when they change |
| `melody` | `audio` | a square-wave melody on the speaker |
| `synth_clocks` | `audio` | the synth of `synth.h` block by block, in CPU clocks a sample ([lab 8](../1.labs/08.TetriSaraj-Bare/README.md#the-sound-in-clocks)) |
| `sdcard` | `sd`, `fat` | starts the card (SPI mode or the SD bus, the same calls), mounts FAT16 or FAT32, lists the root, prints `HELLO.TXT`, adds up `DATA.BIN` |
| `hspi` | `hspi` | echoes each byte from the BL616, plus one (needs BL616 firmware: below) |
| `video` | `video` | a title, the 16 colours, the tiles, a bouncing ball |
| `tetris` | `video`, `gamepad`, `audio` | the TetriSaraj game ([lab 8](../1.labs/08.TetriSaraj-Bare/README.md)) |

The BL616 link (`hspi`): the FPGA side is done and simulated against a model of the BL616 as master. The BL616's stock firmware (the board's USB debugger and UART) does not drive these lines; the link needs BL616 firmware of its own (Bouffalo SDK, SPI master on GPIO0-3: CSN, SCLK, DIR, DAT), not in this repo. GPIO2 (DIR) is the BL616's boot strap: the FPGA never drives it.

Register access only through `CSR()` (`edusoc.h`): one 32-bit load or store. The generated structs are packed; a dereference through them becomes byte accesses on RV32.

eduBOS5 halts on `ecall`, `ebreak` and CSR instructions other than the counters: no interrupts, no traps.

## Bitstream

Gowin EDA 1.9.12 (Windows or Linux), `gw_sh` in batch mode. On Windows from WSL, run it from a Windows folder (a WSL home path does not work for `gw_sh.exe`):

```sh
make sw_all filelist
GW_SH=<Gowin>/IDE/bin/gw_sh.exe make hw_all                 # HDMI
GW_SH=<Gowin>/IDE/bin/gw_sh.exe make hw_all VIDEO_OUT=LCD   # the RGB LCD
```

`make filelist` writes `hw_build/eduSOC.cst` and `.sdc`: `eduSOC.cst`, `.sdc` and those of the video output in one file each (Gowin takes one `.cst` a project). `check-timing.tcl` fails the build unless the 3-stage multicycle paths of `eduSOC.sdc` match the core's paths and every clock meets timing. Gowin EDA 1.9.12.04, 2026-12-06:

| Build | clk_108 Fmax (108 needed) | Pixel clock Fmax | LUT | FF | BSRAM (of 46) | DSP |
|---|---|---|---|---|---|---|
| HDMI 1280x720 | 109.5 MHz | 169.9 MHz (74.25 needed) | 5954 (29%) | 2626 | 23 | 1 MULT36X36 |
| LCD 800x480 | 112.9 MHz | 169.4 MHz (33.75 needed) | 5803 (28%) | 2606 | 23 | 1 MULT36X36 |
| HDMI, `FCAPZ=1` | 116.2 MHz | 158.8 MHz | 7510 (37%) | 3864 | 30 | 1 MULT36X36 |
| LCD, `FCAPZ=1` | 111.1 MHz | 180.3 MHz | 7148 (35%) | 3844 | 30 | 1 MULT36X36 |

`FCAPZ=1` (fCAPZ: a 64-bit x 2048-sample ELA, an EIO, the TAP): 1345 to 1556 LUT, 1238 FF and 7 BSRAM more (the rows above, the builds' reports). The sample RAM alone is 128 Kbit, more than 7 BSRAM of 18 Kbit hold: Gowin must put part of it elsewhere; the next build's report is to show where. Its JTAG side runs on `clk_dbg` (108 / 4 = 27 MHz; Fmax 72.6 MHz HDMI, 83.7 MHz LCD). The `FCAPZ=0` builds are as before, to the LUT (2026-12-06). Place and route moves `clk_108` by a few MHz from one build to the next: the `FCAPZ=1` HDMI build is not faster because of fCAPZ.

Phase A (the base, no peripherals): Fmax 111.6 MHz, 4120 LUT, 1580 FF, 12 BSRAM.

`FCAPZ=1` builds also need `-looplimit 8192`: fCAPZ's sample RAM clears its 2048 words in a loop, over Gowin's default limit of 2000. The JTAG pins (5 to 8) need no `IO_LOC`: `GW_JTAG` takes them; without `FCAPZ`, Gowin drops the `jtag_*` ports.

Options: the MSPI and SSPI pins are user I/O (`-use_mspi_as_gpio`, `-use_sspi_as_gpio`), for the SPI flash (`spi_master`) and the HDMI DDC lines (`i2c_master`). Program `hw_build/impl/pnr/eduSOC.fs` with openFPGALoader (`-b tangnano20k`) or the Gowin Programmer.

**Bitstream compression: a poor man's one.** Gowin's `-bit_compress 1` only shrinks runs of zero bytes (8, 4 or 2), each into a one-byte code, and the three codes must be byte values that occur nowhere in the configuration frames. eduSOC's frames use all 256 byte values, so no code is free and Gowin silently writes the full bitstream (7.26 MB `.fs`, header `//Compress: OFF`, no warning in any log). Small designs such as the [HDMI labs](../1.labs/02.HDMI123) leave bytes free and compress to about 2/3 (lab 0: 4.62 MB to 3.33 MB). The option stays on: it costs nothing and takes effect whenever a build qualifies.

**Load rate: the real speed-up.** `-loading_rate 25.000` makes the FPGA read its bitstream from the flash at power-up at 25 MHz instead of Gowin's default 2.5 MHz: about 0.29 s instead of 2.9 s. That is the most the Tang Nano 20K allows: above 30 MHz the GW2AR needs the flash's Fast Read, which needs FASTRD_N (pin 57) low, and the board pulls it up (it is also the flash's WP#). The `.fs` header shows both (`//Compress`, `//LoadingRate`).

## Console

The board talks over the BL616: one USB-C cable gives the FPGA its bitstream (JTAG) and its console (a UART, 115200 baud, 8N1). The same terminal in every lab: **[Tera Term](https://teratermproject.github.io/index-en.html)**, on Windows.

1. Plug in the board. Windows shows two new serial ports; the BL616's UART is usually the second one.
2. Tera Term: *File > New connection > Serial*, pick that port. *Setup > Serial port*: 115200, 8 bits, no parity, 1 stop bit.
3. Program the board again, or unplug it and plug it in: the firmware says hello.

The Gowin Programmer and Tera Term share the cable, both on Windows. The scripts that talk to the board from WSL (`make load`, `7.test`) need the port in WSL: close Tera Term, pass the board to WSL with [usbipd-win](https://github.com/dorssel/usbipd-win) (`usbipd attach --wsl --busid <id>`), and the port is `/dev/ttyUSB1` there (`PORT=` for another). `usbipd detach` gives it back to Windows.

-----------
#### End-of-Document
