[Back to **6.build**](../README.md)

# top_build.Apicula

Bitstreams with open-source tools only: [Yosys](https://github.com/YosysHQ/yosys) (`read_slang`, `synth_gowin`), [nextpnr](https://github.com/YosysHQ/nextpnr) (`nextpnr-himbaechel`, the Gowin arch) and [Apicula](https://github.com/YosysHQ/apicula) (`gowin_pack`), from the OSS CAD Suite. Work in progress. It is also where we find the open tools' gaps and report them.

## run-apicula.sh

```
bash run-apicula.sh <project.gprj> <top> [out_dir]
```

It reads the sources and pins from a Gowin project, so both flows build the same files, and fails if a clock misses its frequency. Each lab that builds has a `3.apicula/run-apicula.sh` that calls it; the bitstream lands in `3.apicula/build/`.

| How it gets around a tool gap | Why |
|---|---|
| Yosys's Gowin cell library, read as library files, each cell a black box | `read_slang` does not know `rPLL` and the other primitives |
| a Verilog file with `defparam` goes to `read_verilog` | sv-elab turns a `defparam` string into bits ([apicula#710](https://github.com/YosysHQ/apicula/issues/710)) |
| a pin pair `IO_LOC "x_p[n]" P,N` split into a P and an N line | nextpnr leaves the N side of a bus bit unconstrained ([nextpnr#1988](https://github.com/YosysHQ/nextpnr/issues/1988)) |
| [`pll-clocks.py`](pll-clocks.py): a `create_clock` for each rPLL and CLKDIV output, from their settings in the netlist | nextpnr does not derive them, and times them at 27 MHz ([nextpnr#1863](https://github.com/YosysHQ/nextpnr/issues/1863)) |
| `--freq` from the first `create_clock` | nextpnr puts the SDC clock on the pad, but times the net after the input buffer |

Two more things it does:

- **Pin flops in the I/O blocks**, as Gowin EDA's `-ioreg_in_iob`: `--vopt ireg_in_iob` (input pins), `oreg_in_iob` (output pins), `ioreg_in_iob` (both ways). A flop goes in only if it alone drives the pin, or the pin alone feeds it. `IOB=0` leaves them in the fabric.
- **Timing after routing:** the script prints and checks nextpnr's routed Fmax; the one after placement is only an estimate.

## The labs

All 31 lab projects build; 30 meet timing. The HDMI labs use `TLVDS_OBUF`: `gowin_pack` refuses `ELVDS_OBUF` on the Tang Nano 20K's true-LVDS pins.

| Lab | Builds, meets timing |
|---|---|
| 0, LAB_0 to LAB_3 | yes |
| 2, HDMI123 LAB_0 to LAB_7; 3, the fake frame buffer | yes (LAB_1 at seed 3: 74.3 MHz at 74.25; seeds 1 and 2 miss, with the pin flops in the I/O blocks or not) |
| 4, the wall clock | builds; `clk` 73 to 80 MHz by seed, needs 108 (Gowin EDA: 108.7) |
| 6, CPU123 LAB_01 to LAB_09, LAB_13 to LAB_16 | yes |
| 7, UART; 10, SPI; 11, I2C; 12, SDRAM | yes |

The pin flops in the I/O blocks move Fmax by a few MHz either way (seed 1, all 31 labs): it gives each pin the same delay, but the flop sits at the edge, away from its logic.

`SYNTH_OPTS=-nowidelut` is no default: it takes the wall clock to 88.5 MHz but HDMI LAB_1 down to 69.6. nextpnr's own options (`--tmg-ripup`, router1, the criticality exponent, the timing weight) do not help the wall clock; `--placer sa` crashes on Gowin ([nextpnr#1989](https://github.com/YosysHQ/nextpnr/issues/1989)).

To come: eduSOC itself (the same file list, pins and timing as [`top_build.GowinEDA`](../top_build.GowinEDA/README.md)) and a `make` target next to `hw_all`.

-----------
#### End-of-Document
