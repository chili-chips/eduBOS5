[Back to **README**](../README.md)

# 6.build

eduSOC's builds: the CSR, the firmware, the bitstream. The bitstream flows: [`top_build.GowinEDA`](top_build.GowinEDA/README.md) (Gowin EDA) and [`top_build.Apicula`](top_build.Apicula/README.md) (Yosys + nextpnr + Apicula, in progress); both use the pins and timing here. The lint, CDC, format, LEQ and LintCrux scripts: [`hw_build.lint`](hw_build.lint).

```sh
cd 6.build
make csr_all        # csr_build/csr.rdl -> generated-files/ (PeakRDL)
make sw_all         # ../4.sw/main.c -> sw_build/main.elf, .bin, .dump; sw_build/imem.INIT.vh
make apps           # ../4.sw/examples/*.c -> sw_build/<name>/: .elf, .bin, .dump; imem.hex (the bench); not BIG_APPS, too big for IMEM
make hw_all         # Gowin EDA, batch: top_build.GowinEDA/hw_build/impl/pnr/eduSOC.fs (HDMI; VIDEO_OUT=LCD: the LCD)
make hw_all FCAPZ=1 # eduSOC_fcapz_top: the same, with on-chip debug (fCAPZ on JTAG)
make hw_all CPU=femtorv  # FemtoRV in eduBOS5's place: lab 8's bonus (it misses 108 MHz)
make hw_all ICACHE=1    # with the instruction cache (PLUS_ICACHE, CPU123 lab 18; programs get 28 KB of IMEM)
make app APP=tetris SDRAM_CODE=1 SW_BLD=sw_sdram  # its code in the SDRAM, through the cache
make load           # sw_build/main.bin into a running board, over the UART
make load APP=edid  # an example instead
```

| File | What |
|---|---|
| [`csr_build/csr.rdl`](csr_build/csr.rdl) | the registers, SystemRDL. `make csr_all` writes `generated-files/`: `csr.sv`, `csr_pkg.sv` (RTL), `csr.h` (firmware), `html/` (the map; not tracked). Never edit them by hand |
| [`MakefileCSR`](MakefileCSR) | the PeakRDL steps; clock and memory sizes from [`soc_pkg.sv`](../2.rtl/3.eduSOC/soc_pkg.sv) |
| [`../4.sw/`](../4.sw) | the firmware: `boot.s` (start-up), `link.lds` (IMEM, DMEM; with `SDRAM_CODE=1` the SDRAM too), `edusoc.h` (register access, console, delays), `main.c`; `drivers/` (one per peripheral, FAT), `examples/` (one program per peripheral) |
| [`imem.INIT.py`](imem.INIT.py) | `main.bin` to `sw_build/imem.INIT.vh`, IMEM's initial value, in words and in halfwords (`PLUS_RVC`) (tracked: lint, bench and bitstream use it); an example's `.bin` to `sw_build/<name>/imem.hex` (tracked: the bench loads it) |
| [`font.INIT.py`](font.INIT.py) | `sw_build/font_pkg.sv`, the video glyphs (a package, `FONT`): ASCII from the console font Lat15-VGA16 (its notice: `LICENSES/LicenseRef-u-vga16.txt`), our tiles (tracked) |
| [`imem.UART.py`](imem.UART.py) | loads a program over the UART, no new bitstream |
| [`top_build.GowinEDA/run-hwbuild.tcl`](top_build.GowinEDA/run-hwbuild.tcl) | the Gowin batch flow, GW2AR-LV18QN88C8/I7; its project and output go to `top_build.GowinEDA/hw_build/` |
| [`eduSOC.cst`](eduSOC.cst), [`eduSOC.sdc`](eduSOC.sdc) | pins of the Tang Nano 20K; clocks |
| `eduSOC.video_hdmi.*`, `eduSOC.video_lcd.*` | pins 33-40 and the pixel clocks of each video output; `make filelist VIDEO_OUT=...` appends one pair to `eduSOC.cst` and `.sdc`, into `top_build.GowinEDA/hw_build/eduSOC.*` |
| [`eduSOC.fcapz.sdc`](eduSOC.fcapz.sdc), [`eduSOC.fcapz.prob`](eduSOC.fcapz.prob) | `eduSOC_fcapz_top` (`FCAPZ=1`): the debug clocks (fCAPZ's 27 MHz side, TCK) as asynchronous groups; the ELA's probe map, for fCAPZ's host ([lab 5](../1.labs/05.debug-bringup/README.md)) |
| [`top_build.GowinEDA/check-timing.tcl`](top_build.GowinEDA/check-timing.tcl) | after place and route: timing passes |
| [`sw_build/run-clang-format.sh`](sw_build/run-clang-format.sh) | formats our C and C++ in the style of [`.clang-format`](../.clang-format), skipping the files in [`.clang-format-ignore`](../.clang-format-ignore); `--check` only reports |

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
| `0x900` | gamepad | `ctrl` (div, cs, ds2), `tx`, `rx`: the DS2, SPI mode 3, LSB first; `rocker`: the 5-way rocker's 7 keys, debounced. `ds2` = 0 (reset): pins 17-20 are inputs, the rocker's |
| `0xA00` | hspi | `tx`, `rx` (valid, data), `status` (tx_full, tx_empty, rx_oflow, tx_uflow, active) |
| `0xB00` | video | `info` (cols, rows, hdmi), `ctrl` (enable, backlight), `frame.count`, `status.hpd` |
| `0xC00` | mtimer | `mtime_lo`, `mtime_hi` (microseconds, read only), `mtimecmp_lo`, `mtimecmp_hi` (reset all ones): the RISC-V machine timer ([below](#interrupts-plus_rtos)) |

### Interrupts (`PLUS_RTOS`)

eduSOC builds eduBOS5 with [`PLUS_RTOS`](../2.rtl/2.eduBOS5/README.md#plus_rtos-what-freertos-needs) (`soc_pkg.sv` `PLUS_RTOS_BUILD`, on; `eduSOC_top` `PLUS_RTOS=0` builds without it). Examples: [`4.sw/examples/irq.c`](../4.sw/examples/irq.c), and FreeRTOS on it, [`freertos.c`](../4.sw/examples/freertos.c) ([lab 9](../1.labs/09.TetriSaraj-RTOS/README.md)).

| Interrupt | `mcause` | Source | Cleared by |
|---|---|---|---|
| timer | `0x8000_0007` | [`mtimer.sv`](../2.rtl/3.eduSOC/mtimer.sv): `mtime >= mtimecmp` | a write of `mtimecmp` past `mtime` |
| external | `0x8000_000B` | the UART holds a byte (`uart.rx.valid`) | reading the bytes |

- **mtime** counts at 1 MHz (`tick_1us`), whatever the clock. Read `mtime_hi`, `mtime_lo`, then `mtime_hi` again until both agree.
- **mtimecmp:** write `hi = 0xFFFF_FFFF`, then `lo`, then `hi`, as FreeRTOS does. In between it is never below the old value.
- **Light and off the critical path:** no 64-bit carry chain or compare in a clock. The two 32-bit halves count side by side. The compare takes 2 clocks: the halves first, then the 64-bit answer.

| eduSOC (LCD), Gowin EDA 1.9.12 | LUT | ALU | FF | `clk_108` Fmax |
|---|---|---|---|---|
| `PLUS_RTOS=0` | 5056 | 485 | 2585 | 115.4 MHz |
| `PLUS_RTOS=1` | 5599 (+543) | 650 (+165) | 2728 (+143) | 115.8 MHz |

The cost is 3.4% of the GW2AR-18's logic, with 108 MHz met. `mtimecmp`'s 64 flops are in the register file either way.

The video frame buffer is on its own page: `0x3000_0000` the cells (a word each, row by row: glyph `[7:0]`, colour `[11:8]`, background `[15:12]`), `0x3001_0000` the glyphs (a word a pixel row, 16 a glyph). The register triggers (`*_trigger`) are internal: the write of their register, a clock later. A CSR read answers two clocks after its request, a write at once: the readback mux is retimed (`MakefileCSR`), or it would not meet 108 MHz.

## Firmware

RV32IM with Zicntr, the xPack `riscv-none-elf-gcc` (`CROSS=` for another). The program in `../4.sw/main.c` says hello, checks the CSR and the SDRAM, then blinks LED0, shows S1 on LED1, reports button presses and echoes the console. Console: 115200 baud, 8N1, in Tera Term ([Console](#console)).

The examples load into a running board with `make load APP=<name>`. The firmware itself, its drivers, the examples and the rules for register access: [`4.sw`](../4.sw/README.md).

## Bitstream

Gowin EDA 1.9.12 (Windows or Linux), `gw_sh` in batch mode. On Windows from WSL, run it from a Windows folder (a WSL home path does not work for `gw_sh.exe`):

```sh
make sw_all filelist
GW_SH=<Gowin>/IDE/bin/gw_sh.exe make hw_all                 # HDMI
GW_SH=<Gowin>/IDE/bin/gw_sh.exe make hw_all VIDEO_OUT=LCD   # the RGB LCD
```

`make filelist` writes `top_build.GowinEDA/hw_build/eduSOC.cst` and `.sdc`: `eduSOC.cst`, `.sdc` and those of the video output in one file each (Gowin takes one `.cst` a project). `check-timing.tcl` fails the build unless every clock meets timing. Gowin EDA 1.9.12.04:

| Build | clk_108 Fmax (108 needed) | Pixel clock Fmax | LUT | FF | BSRAM (of 46) | DSP |
|---|---|---|---|---|---|---|
| HDMI 1280x720 | 111.4 MHz | 156.3 MHz (74.25 needed) | 8851 (43%) | 6040 | 31 | 4 MULT18X18, 1 MULT36X36, 2 MULTALU36X18 |
| LCD 800x480 | 120.8 MHz | 155.0 MHz (33.75 needed) | 8639 (42%) | 5915 | 31 | 4 MULT18X18, 1 MULT36X36, 2 MULTALU36X18 |
| HDMI, `FCAPZ=1` | ❌ 107.0 MHz | 157.3 MHz | 10148 (49%) | 7131 | 38 | 4 MULT18X18, 1 MULT36X36, 2 MULTALU36X18 |
| LCD, `FCAPZ=1` | 113.8 MHz | 181.4 MHz | 9917 (48%) | 7099 | 38 | 4 MULT18X18, 1 MULT36X36, 2 MULTALU36X18 |

Block RAM: IMEM 16 (32 KB), DMEM 2 (4 KB: a 16-bit DPB takes a write enable per byte), the video 10, the I2S FIFO 1, the sine tables 2.

`FCAPZ=1` (`eduSOC_fcapz_top`; fCAPZ: a 64-bit x 2048-sample ELA, an EIO, the TAP): about 1300 LUT, 1184 FF and 7 BSRAM more (the rows above, the builds' reports). The sample RAM alone is 128 Kbit, more than 7 BSRAM of 18 Kbit hold: Gowin must put part of it elsewhere; the next build's report is to show where. Its JTAG side runs on `clk_dbg` (108 / 4 = 27 MHz; Fmax 83.3 MHz HDMI, 77.8 MHz LCD). Place and route moves `clk_108` by a few MHz from one build to the next: the HDMI build with fCAPZ now misses 108 MHz by 0.1 ns (3 endpoints in the fabric and DMEM read path, none in fCAPZ).

`FCAPZ=1` builds also need `-looplimit 8192`: fCAPZ's sample RAM clears its 2048 words in a loop, over Gowin's default limit of 2000. The JTAG pins (5 to 8) need no `IO_LOC`: `GW_JTAG` takes them. `eduSOC_top` has no `jtag_*` ports.

Options: the MSPI and SSPI pins are user I/O (`-use_mspi_as_gpio`, `-use_sspi_as_gpio`), for the SPI flash (`spi_master`) and the HDMI DDC lines (`i2c_master`). Program `top_build.GowinEDA/hw_build/impl/pnr/eduSOC.fs` with openFPGALoader (`-b tangnano20k`) or the Gowin Programmer.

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
