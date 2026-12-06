[Back to **README**](../README.md)

# 5.build

eduSOC's builds: the CSR, the firmware, the Gowin bitstream. Also the lint, format and LEQ scripts ([`hw_build.lint`](hw_build.lint)) and LintCrux ([`lintcrux_build`](lintcrux_build)).

```sh
cd 5.build
make csr_all        # csr_build/csr.rdl -> generated-files/ (PeakRDL)
make sw_all         # sw/ -> sw_build/main.elf, .bin, .dump; sw_build/imem.INIT.vh
make hw_all         # Gowin EDA, batch: hw_build/impl/pnr/eduSOC.fs
make load           # sw_build/main.bin into a running board, over the UART
```

| File | What |
|---|---|
| [`csr_build/csr.rdl`](csr_build/csr.rdl) | the registers, SystemRDL. `make csr_all` writes `generated-files/`: `csr.sv`, `csr_pkg.sv` (RTL), `csr.h` (firmware), `html/` (the map; not tracked). Never edit them by hand |
| [`MakefileCSR`](MakefileCSR) | the PeakRDL steps; clock and memory sizes from [`soc_pkg.sv`](../2.rtl/3.eduSOC/soc_pkg.sv) |
| [`sw/`](sw) | the firmware: `boot.s` (start-up), `link.lds` (IMEM, DMEM), `edusoc.h` (register access, console), `main.c` |
| [`imem.INIT.py`](imem.INIT.py) | `main.bin` to `sw_build/imem.INIT.vh`, IMEM's initial value (tracked: lint, bench and bitstream use it) |
| [`imem.UART.py`](imem.UART.py) | loads a program over the UART, no new bitstream |
| [`run-hwbuild.tcl`](run-hwbuild.tcl) | the Gowin batch flow, GW2AR-LV18QN88C8/I7 |
| [`eduSOC.cst`](eduSOC.cst), [`eduSOC.sdc`](eduSOC.sdc) | pins of the Tang Nano 20K; clocks and the 3-stage multicycle paths |
| [`check-timing.tcl`](check-timing.tcl) | after place and route: the multicycle paths hit what they should, timing passes |

## CSR map

At `0x2000_0000`, a page of `0x100` bytes per peripheral:

| Offset | Block | Registers |
|---|---|---|
| `0x000` | sys | `id` (`0x6553_4F43`), `version`, `clk_mhz`, `scratch` |
| `0x100` | uart | `rx` (valid, oflow, data; a read takes the byte), `tx` (busy, data) |
| `0x200` | gpio | `led` (led0, led1), `btn` (s1, s2, debounced) |
| `0x300` | rtc | `nsec` (a read latches the seconds), `sec_lo`, `sec_hi`, `set_*`, `ctrl.load` |
| `0x400`-`0xB00` | planned | i2c, spi, sd, ws2812, i2s, gamepad, hspi, video |

## Firmware

RV32IM with Zicntr, the xPack `riscv-none-elf-gcc` (`CROSS=` for another). The program in `sw/main.c` says hello, checks the CSR and the SDRAM, then blinks LED0, shows S1 on LED1, reports button presses and echoes the console. Console: 115200 baud, 8N1, on the BL616's UART port (Linux: usually `/dev/ttyUSB1`).

Register access only through `CSR()` (`edusoc.h`): one 32-bit load or store. The generated structs are packed; a dereference through them becomes byte accesses on RV32.

eduBOS5 halts on `ecall`, `ebreak` and CSR instructions other than the counters: no interrupts, no traps.

## Bitstream

Gowin EDA 1.9.12 (Windows or Linux), `gw_sh` in batch mode. On Windows from WSL, run it from a Windows folder (a WSL home path does not work for `gw_sh.exe`):

```sh
make sw_all filelist
GW_SH=<Gowin>/IDE/bin/gw_sh.exe make hw_all
```

`check-timing.tcl` fails the build unless the 3-stage multicycle paths of `eduSOC.sdc` match the core's paths and every clock meets timing. Gowin EDA 1.9.12.04, 2026-12-05: Fmax 111.6 MHz (108 needed); 4120 LUT (20%), 1580 FF, 12 of 46 BSRAM, 1 MULT36X36.

Options: the MSPI and SSPI pins are user I/O (`-use_mspi_as_gpio`, `-use_sspi_as_gpio`), for the SPI flash and the HDMI DDC lines of the planned peripherals. Program `hw_build/impl/pnr/eduSOC.fs` with openFPGALoader (`-b tangnano20k`) or the Gowin Programmer.

**Bitstream compression: a poor man's one.** Gowin's `-bit_compress 1` only shrinks runs of zero bytes (8, 4 or 2), each into a one-byte code, and the three codes must be byte values that occur nowhere in the configuration frames. eduSOC's frames use all 256 byte values, so no code is free and Gowin silently writes the full bitstream (7.26 MB `.fs`, header `//Compress: OFF`, no warning in any log). Small designs such as the [HDMI labs](../1.labs/2.HDMI123) leave bytes free and compress to about 2/3 (lab 0: 4.62 MB to 3.33 MB). The option stays on: it costs nothing and takes effect whenever a build qualifies.

**Load rate: the real speed-up.** `-loading_rate 25.000` makes the FPGA read its bitstream from the flash at power-up at 25 MHz instead of Gowin's default 2.5 MHz: about 0.29 s instead of 2.9 s. That is the most the Tang Nano 20K allows: above 30 MHz the GW2AR needs the flash's Fast Read, which needs FASTRD_N (pin 57) low, and the board pulls it up (it is also the flash's WP#). The `.fs` header shows both (`//Compress`, `//LoadingRate`).

-----------
#### End-of-Document
