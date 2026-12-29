[Back to **6.build**](../README.md)

# top_build.Apicula

Bitstreams with open-source tools only: [Yosys](https://github.com/YosysHQ/yosys) (`read_slang`, `synth_gowin`), [nextpnr](https://github.com/YosysHQ/nextpnr) (`nextpnr-himbaechel`, the Gowin arch) and [Apicula](https://github.com/YosysHQ/apicula) (`gowin_pack`), from the OSS CAD Suite. Work in progress. It is also where we find the open tools' gaps and report them.

## run-apicula.sh

```
bash run-apicula.sh <project.gprj> <top> [out_dir]
```

It reads the sources and pins from a Gowin project, so both flows build the same files, and fails if a clock misses its frequency. `INC`, `DEFS` and `PARAMS` add include directories, defines and top parameters (`PARAMS="PIPE_CHECK=1"`: the wall clock's part 2). Each lab that builds has a `3.apicula/run-apicula.sh` that calls it; the bitstream lands in `3.apicula/build/`.

| How it gets around a tool gap | Why |
|---|---|
| Yosys's Gowin cell library, read as library files, each cell a black box | `read_slang` does not know `rPLL` and the other primitives |
| a Verilog file with `defparam` goes to `read_verilog` | sv-elab turns a `defparam` string into bits ([apicula#710](https://github.com/YosysHQ/apicula/issues/710)) |
| [`pll-clocks.py`](pll-clocks.py): a `create_clock` for each rPLL and CLKDIV output, from their settings in the netlist | nextpnr does not derive them, and times them at 27 MHz ([nextpnr#1863](https://github.com/YosysHQ/nextpnr/issues/1863)) |
| `--freq` from the first `create_clock` | nextpnr puts the SDC clock on the pad, but times the net after the input buffer |

Two more things it does:

- **Pin flops in the I/O blocks**, as Gowin EDA's `-ioreg_in_iob`: `--vopt ireg_in_iob` (input pins), `oreg_in_iob` (output pins), `ioreg_in_iob` (both ways). A flop goes in only if it alone drives the pin, or the pin alone feeds it. `IOB=0` leaves them in the fabric.
- **Timing after routing:** the script prints and checks nextpnr's routed Fmax; the one after placement is only an estimate.

## The labs

The 33 lab projects of labs 0 to 13 build (the wall clock in both its parts); 32 meet timing. Labs 14 to 20 have their `run-apicula.sh` too (18 more projects); their results are not in this table yet. The HDMI labs use `TLVDS_OBUF`: `gowin_pack` refuses `ELVDS_OBUF` on the Tang Nano 20K's true-LVDS pins.

| Lab | Builds, meets timing |
|---|---|
| 0, LAB_0 to LAB_3 | yes |
| 2, HDMI123 LAB_0 to LAB_7; 3, the fake frame buffer | yes (LAB_1 at seed 3: 74.3 MHz at 74.25; seeds 1 and 2 miss, with the pin flops in the I/O blocks or not) |
| 4, the wall clock | builds; `clk` 71 to 82 MHz by seed (part 2: 79 to 82), needs 108 (Gowin EDA: 108.7, part 2: 110.0). The worst path: the reset, then the RTC's `nsec` step (below) |
| 6, CPU123 LAB_01 to LAB_09, LAB_13 to LAB_16 | yes |
| 7, UART; 10, SPI; 11, I2C; 12, SDRAM | yes |
| 13, solid storage, LAB_1 and LAB_2 | yes, at seed 3 (seed 1: 101.6 and 107.8 MHz at 108; the reset as data, below) |

The pin flops in the I/O blocks move Fmax by a few MHz either way (seed 1, every lab above): it gives each pin the same delay, but the flop sits at the edge, away from its logic.

**The reset as data:** nextpnr times a flop's asynchronous clear to its output (`CLEAR` to `Q`, 1.15 ns) as a data path. So a path can start at the reset flop, go through the clear of a flop, and on through its logic: about 3.4 ns more than from a clock edge. Gowin EDA checks the clear apart (recovery, removal). The wall clock's worst path is one: 12.3 ns, of which 9 ns is the RTC's. With the reset tied to 1 (an experiment, seeds 1 to 3, both parts) it reaches 99 to 110 MHz. nextpnr reads `set_false_path` but does nothing with it yet.

`SYNTH_OPTS=-nowidelut` is no default: it takes the wall clock to 88.5 MHz but HDMI LAB_1 down to 69.6. nextpnr's own options (`--tmg-ripup`, router1, the criticality exponent, the timing weight) do not help the wall clock; `--placer sa` runs on Gowin ([nextpnr#1989](https://github.com/YosysHQ/nextpnr/issues/1989)).

## eduSOC

`eduSOC_top` (HDMI) builds with lab 8's [`3.apicula/run-apicula.sh`](../../1.labs/08.TetriSaraj-Bare/3.apicula/run-apicula.sh): the same file list, pins and timing as [`top_build.GowinEDA`](../top_build.GowinEDA/README.md) (`make filelist`). Seed 1:

| CPU | Places and routes | `clk` (108 needed) | Pixel clock (74.25 needed) | LUT4, ALU, DFF, BSRAM |
|---|---|---|---|---|
| eduBOS5 | yes | ❌ 67.6 MHz | 109.6 MHz | 12322, 2868, 7044, 31 |
| FemtoRV (`CPU=femtorv`) | yes | ❌ 72.1 MHz | 112.1 MHz | 11542, 2732, 6404, 31 |

eduBOS5's worst path runs from IMEM to the load data: a two-clock path of the 3-state core, which `eduSOC.sdc` declares with `set_multicycle_path`, but nextpnr times it in one clock. FemtoRV's is the reset as data (above), from `pll_lock`. To come: a `make` target next to `hw_all`.

-----------
#### End-of-Document
