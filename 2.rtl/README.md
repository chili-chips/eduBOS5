[Back to **README**](../README.md)

# RTL

| Path | What |
|---|---|
| [`2.eduBOS5/`](2.eduBOS5) | the eduBOS5 CPU: core, ALU, register file, package, and eduSOC's IMEM (`imem.sv`). Its options, timing, proofs and lessons: [eduBOS5 README](2.eduBOS5/README.md) |
| [`3.eduSOC/`](3.eduSOC) | eduSOC on the Sipeed Tang Nano 20K: `eduSOC` (the SoC), its tops `eduSOC_top` (the pins) and `eduSOC_fcapz_top` (with on-chip debug), clock and reset, CPU with IMEM (`soc_cpu.EDUBOS5`; `soc_cpu.FEMTORV` for lab 8's bonus) and the instruction cache (`icache`), DMEM, bus fabric, CSR, GPIO, machine timer; for the labs that add a block: `io_split` (a page of the CPU's bus to it) and `sdram_arb` (a second master on the SDRAM) |
| [`1.lib/`](1.lib) | eduSOC's building blocks: UART, FIFOs (one clock, two clocks), SDRAM controller, RTC, debounce, the peripherals (I2C, SPI, microSD, WS2812, I2S, HSPI, video), the sound labs' blocks ([`audio`](1.lib/audio/README.md): the I2S master, the synthesizer, the wave tables, the effects, the Sound Blaster and its OPL3), lab 22's int8 neural-network blocks ([`nn`](1.lib/nn/README.md)), Gowin wrappers, a dual-port RAM; FemtoRV, the CPU swap-in of lab 8's bonus ([`femtorv`](1.lib/femtorv/README.md), vendored); fCAPZ, the on-chip debug ([`fpgacapZero`](1.lib/fpgacapZero/README.md), vendored) |

The lint, format and LEQ scripts are in [`6.build/hw_build.lint`](../6.build/hw_build.lint): eduBOS5 and both eduSOC tops with the `1.lib` blocks they use (`LINT_TOPS`, `CHIP_TOPS` and `own_rtl` in [`sources.sh`](../6.build/hw_build.lint/sources.sh)).

### eduSOC

| Block | What |
|---|---|
| `clk_rst_gen` | 27 MHz x 4 = 108 MHz (Gowin rPLL), the reset, `strobe_54` (SDRAM), `tick_1us` |
| `soc_cpu` | eduBOS5 (RV32IM, Zicntr, 3-state, `PLUS_RTOS`: traps and interrupts; RV32C by `PLUS_RVC_BUILD` in `soc_pkg`, off) and IMEM, 32 KB; loads and stores by address: IMEM, DMEM direct, the rest to the fabric |
| `icache` | `PLUS_ICACHE` only (`soc_pkg`, off): in `soc_cpu`, the instruction cache for code in the SDRAM: direct-mapped, 4 KB, 8-byte lines (`ICACHE_KB`, `ICACHE_LINE`), the tags in block RAM, the lines in IMEM's top 4 KB, a hit in one clock as IMEM; a miss fills its line over the CPU's fabric port, through IMEM's write port; `fence.i` clears it ([CPU123 lab 18](../1.labs/06.CPU123/LAB_18---ICache/README.md)) |
| `soc_ram` | DMEM, 4 KB, dual port: A the CPU, B the fabric |
| `soc_fabric` | masters: the UART (first), the CPU; slaves: DMEM, CSR, the video frame buffer, SDRAM; one request at a time, registered; any other address answers `0xDEAD_BEEF` |
| `soc_csr` | the PeakRDL register file ([`csr.rdl`](../6.build/csr_build/csr.rdl)) |
| `uart` | 115200 8N1 console; the IMEM loader and a bus master for a PC ([`7.test`](../7.test/README.md)) |
| `gpio` | LED0, LED1; buttons S1, S2, synchronized and debounced on their own tick |
| `rtc` | seconds and nanoseconds |
| `mtimer` | `PLUS_RTOS` only: the RISC-V machine timer, `mtime` in microseconds and `mtimecmp` (CSR), the timer interrupt; FreeRTOS's tick ([lab 9](../1.labs/09.TetriSaraj-RTOS/README.md)) |
| `soc_sdram` | the 8 MB SDRAM in the package, 54 MHz: `sdram_ctrl`, one word an access, 74 ns ([lab 12](../1.labs/12.SDRAM/README.md)) |
| `i2c_master` | I2C on the HDMI DDC lines (EDID), 100 or 400 kHz by parameter (`I2C_KHZ`), timing from the spec ([`i2c_pkg`](1.lib/i2c/i2c_pkg.sv)), clock stretching; [`i2c_engine`](1.lib/i2c/i2c_engine.sv) (START, a byte, ACK, STOP; also [lab 11](../1.labs/11.I2C_master/README.md)) behind the CSR |
| `spi_master` | generic SPI master, a byte each way; CPOL, CPHA, LSB first by parameter. Two of them: the SPI flash (mode 0, MSPI pins as user I/O), the DS2 gamepad (mode 3, LSB first, in `gamepad_port`) |
| `gamepad_port` | the DS2 gamepad or the 5-way rocker module, one at a time (`csr.gamepad.ctrl.ds2`): pins 17-20 are the DS2's or the rocker's MID, SET, RST; its directions on 73, 74, 72, 71. Reset: every pin an input, so a plugged-in rocker is never driven. The 7 keys synchronized and debounced on their own tick |
| `sd_card` | microSD: SPI mode (`SD_BUS = 0`, default; [`sd_spi`](1.lib/sd/sd_spi.sv), alone also in [lab 13](../1.labs/13.solid-storage/README.md)) or the native SD bus (`SD_BUS = 1`; [`sd_bus`](1.lib/sd/sd_bus.sv)): CMD with CRC7, 1 or 4 data lines with CRC16, a 512-byte block buffer; read only |
| `ws2812` | the RGB LED (pin 79): a colour FIFO, 0.35/0.8 us bits, the 300 us latch |
| `synth_audio` | the synthesizer behind the CSR: lab 15's voices, lab 16's noise, ring, sync and filter, lab 17's partials; a sample each I2S frame ([lab 15](../1.labs/15.soundbeeps/README.md)) |
| `i2s_audio` | the MAX98357A amplifier: 256-sample FIFO (block RAM), 16-bit stereo at 24107 Hz (`BCLK_HALF`), PA_EN |
| `hspi` | the FPGA end of the BL616 link (SCLK, CSN, DIR, DAT): a slave, mode 0, rx and tx FIFOs |
| `soc_fcapz` | `eduSOC_fcapz_top` only (eduSOC's `FCAPZ = 1`): fCAPZ's logic analyzer (64 bits x 2048 samples on `clk`) and virtual I/O (the CPU's `halt`, buttons S1, S2) on the FPGA's JTAG (`GW_JTAG`); its JTAG side on `clk_dbg`, `clk` / 4 ([lab 5](../1.labs/05.debug-bringup/README.md)) |
| `video` | HDMI 1280x720p60 or the 5" RGB LCD 800x480 (`VIDEO_OUT`, one per build): 8x16 text and tile cells from a frame buffer on the fabric; its own pixel clock domain (`fpga_hdmi_pll`, or `fpga_pll` for the LCD), dual-clock RAMs and synchronizers as the CDC points; HDMI through the HDMI core of the HDMI labs ([`1.lib/video/hdmi`](1.lib/video/hdmi): PLL, TMDS encoder, OSER10, emulated LVDS), the LCD through [`lcd_800x480_rgb565`](1.lib/video/lcd/lcd_800x480_rgb565.sv) (PLL, RGB565 pins, backlight) |

Address map: `0x0000_0000` IMEM, `0x1000_0000` DMEM, `0x2000_0000` CSR, `0x3000_0000` video cells (`0x3001_0000` glyphs), `0x4000_0000` SDRAM. The CSR map: [`6.build`](../6.build/README.md#csr-map).

## RTL coding rules

They are in [CONTRIBUTING.md](../CONTRIBUTING.md#rtl-coding-rules).

-----------
#### End-of-Document
