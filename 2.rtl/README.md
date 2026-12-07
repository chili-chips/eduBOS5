[Back to **README**](../README.md)

# RTL

| Path | What |
|---|---|
| [`2.eduBOS5/`](2.eduBOS5) | the eduBOS5 CPU: core, ALU, register file, package. Its options, timing, proofs and lessons: [eduBOS5 README](2.eduBOS5/README.md) |
| [`3.eduSOC/`](3.eduSOC) | eduSOC on the Sipeed Tang Nano 20K: `eduSOC_top`, clock and reset, CPU with IMEM, DMEM, bus fabric, CSR, GPIO |
| [`1.lib/`](1.lib) | eduSOC's building blocks: UART, FIFO, SDRAM controller, RTC, debounce, the peripherals (I2C, SPI, microSD, WS2812, I2S, HSPI, video), Gowin wrappers, a dual-port RAM; fCAPZ, the on-chip debug ([`fpgacapZero`](1.lib/fpgacapZero/README.md), vendored) |

The lint, format and LEQ scripts are in [`5.build/hw_build.lint`](../5.build/hw_build.lint): eduBOS5 and `eduSOC_top` with the `1.lib` blocks it uses (`LINT_TOPS`, `CHIP_TOPS` and `own_rtl` in [`sources.sh`](../5.build/hw_build.lint/sources.sh)).

### eduSOC

| Block | What |
|---|---|
| `clk_rst_gen` | 27 MHz x 4 = 108 MHz (Gowin rPLL), the reset, `strobe_54` (SDRAM), `tick_1us` |
| `soc_cpu` | eduBOS5 (RV32IM, Zicntr, 3-stage) and IMEM, 16 KB; loads and stores by address: IMEM, DMEM direct, the rest to the fabric |
| `soc_ram` | DMEM, 4 KB, dual port: A the CPU, B the fabric |
| `soc_fabric` | masters: the UART (first), the CPU; slaves: DMEM, CSR, the video frame buffer, SDRAM; one request at a time, registered; any other address answers `0xDEAD_BEEF` |
| `soc_csr` | the PeakRDL register file ([`csr.rdl`](../5.build/csr_build/csr.rdl)) |
| `uart` | 115200 8N1 console; the IMEM loader and a bus master for a PC ([`6.test`](../6.test/README.md)) |
| `gpio` | LED0, LED1; buttons S1, S2, synchronized and debounced on their own tick |
| `rtc` | seconds and nanoseconds |
| `soc_sdram` | the 8 MB SDRAM in the package, 54 MHz |
| `i2c_master` | I2C on the HDMI DDC lines (EDID), 100 or 400 kHz by parameter (`I2C_KHZ`; 400 runs at 380 kHz, so SCL low meets 1.3 us), start, stop and bus free times to the spec; Alex Forencich's core and our CSR glue in one file (MIT) |
| `spi_master` | generic SPI master, a byte each way; CPOL, CPHA, LSB first by parameter. Two of them: the SPI flash (mode 0, MSPI pins as user I/O), the DS2 gamepad (mode 3, LSB first, pins 17-20) |
| `sd_card` | microSD: SPI mode (`SD_BUS = 0`, default) or the native SD bus (`SD_BUS = 1`): CMD with CRC7, 1 or 4 data lines with CRC16, a 512-byte block buffer; read only |
| `ws2812` | the RGB LED (pin 79): a colour FIFO, 0.35/0.8 us bits, the 300 us latch |
| `i2s_audio` | the MAX98357A amplifier: 256-sample FIFO (block RAM), 16-bit stereo at 48214 Hz, PA_EN |
| `hspi` | the FPGA end of the BL616 link (SCLK, CSN, DIR, DAT): a slave, mode 0, rx and tx FIFOs |
| fCAPZ | `FCAPZ=1` only: the logic analyzer (64 bits x 2048 samples on `clk`) and virtual I/O (the CPU's `halt`, buttons S1, S2) on the FPGA's JTAG (`GW_JTAG`); its JTAG side on `clk_dbg`, `clk` / 4 ([lab 5](../1.labs/5.debug-bringup/README.md)) |
| `video` | HDMI 1280x720p60 or the 5" RGB LCD 800x480 (`VIDEO_OUT`, one per build): 8x16 text and tile cells from a frame buffer on the fabric; its own pixel clock domain (`fpga_hdmi_pll` or `fpga_lcd_pll`), dual-clock RAMs and synchronizers as the CDC points; HDMI through the HDMI labs' core (`1.labs/2.HDMI123/0.hdmi-core`: PLL, TMDS encoder, OSER10, emulated LVDS) |

Address map: `0x0000_0000` IMEM, `0x1000_0000` DMEM, `0x2000_0000` CSR, `0x3000_0000` video cells (`0x3001_0000` glyphs), `0x4000_0000` SDRAM. The CSR map: [`5.build`](../5.build/README.md#csr-map).

## RTL coding rules

IEEE 1800-2009 SystemVerilog, the same rules as [openPCIE](https://github.com/chili-chips/openPCIE/blob/main/2.rtl/README.md#rtl-coding-rules) and [wireguard-fpga](https://github.com/chili-chips/wireguard-fpga/blob/main/1.hw/README.md#rtl-coding-rules). The lint and format scripts check most of them.

- **No `` `timescale ``, `timeunit` or `timeprecision`:** the simulator command line gives the timescale (`run-lint.sh`, tags phase). RTL has no `#` delays.
- **Declare and size once:** widths, constants and types live in a `_pkg` (`edubos5_pkg.sv`, `soc_pkg.sv`). Every parameter has a type (`int`, `bit`, `logic [N:0]`).
- **Packages:** `import p::*;` in the module header, right after its name; wildcard only; no `p::` prefix on a use; no import at file level (`run-format.sh --check`).
- **Bitwise, not logical, outside conditions:** `&`, `|`, `~` on 1-bit operands in `assign` and assignments; `&&`, `||`, `!` only in `if`/`while`/`case` conditions and assertions. A vector under `!` is `~|v` (`run-format.sh --check`).
- **No macros for code:** a `` `define`` with arguments or a body over several lines is code: write a function, loop or struct. Flags, include guards and value macros are fine. eduBOS5 keeps its proof macros (`EDUBOS5_MCP_*`).
- **Parameters, not macros:** a feature or a test knob is a parameter with the hardware default, set by the bench (`-G`). Only a few macros select a view: `SYNTHESIS`, `RISCV_FORMAL` (RVFI outputs), `EDUBOS5_MCP_CHECK` and `EDUBOS5_MCP_FORMAL` (assertions).
- **No synthesis directives:** no `(* ... *)` attributes or tool pragmas to steer mapping. Write RTL the tools infer from (the RAM templates, the DSP register stages); a vendor primitive only where inference cannot reach it (`DSP48E1` under `USE_DSP48E1`).
- **Case:** signals and ports lower case; parameters, localparams, enum values and macros UPPER case. Vendor primitive pins keep vendor names.
- **Procedural blocks:** `always_ff` for flops, `always_comb` for logic, never plain `always`, except in a RAM: one plain `always` per port when two processes write the memory (two ports, or an `initial` with the contents), as IEEE 1800 allows only one `always_ff` to write a variable (`soc_ram.sv`, `imem.sv`, `edubos5_rf.sv`). Every `case` is `unique`, `unique0` or `priority`; a `unique` or `priority` case keeps a `default`, also when its items cover every value. No latches: every variable an `always_comb` assigns gets a default at its top.
- **`logic`, not `wire`:** every signal and port is `logic`, every port typed; a tri-state pin (`inout`) is a `wire`. Declare a signal before its first use.
- **Resets:** every control flop and flag has a reset; data and address flops need none (`run-lint.sh`, reset phase). No initial values on registers.
- **`initial` blocks:** not in RTL, except a RAM's contents (the program, or the register file cleared so that x0 reads 0).
- **Variants in one file:** a parameter selects the variant, in named `generate` branches (`if (P) begin : g_x`). Never a copy of the module.
- **Open outputs:** `.PIN (  /*LINT:OK*/),  // why`. Never on an input; tie unused inputs off. Unused bits of a bus output go to `NC_` signals.
- **Assertions:** only under an `` `ifdef``; the RTL is never changed for them.
- **Lint:** fix findings at the root; waive only a false positive, with its reason, in [`run-lint-waivers.txt`](../5.build/hw_build.lint/run-lint-waivers.txt).
- **Formatting:** only through [`run-format.sh`](../5.build/hw_build.lint/run-format.sh), never Verible directly: `begin`/`end` on every body, Verible with all alignments, LF, at most 100 columns. Run it last, before a commit.
- **Clean diffs:** prove a cleanup with [`run-leq.sh`](../5.build/hw_build.lint/run-leq.sh).

Verible's rules, one by one: [`rules.md`](../5.build/hw_build.lint/rules.md).

-----------
#### End-of-Document
