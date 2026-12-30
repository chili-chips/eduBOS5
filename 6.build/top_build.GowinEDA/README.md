[Back to **6.build**](../README.md)

# top_build.GowinEDA

eduSOC's bitstream with Gowin EDA 1.9.12, in batch mode (`gw_sh`). Run it from `6.build`, which writes the file list, pins and timing first:

```sh
cd 6.build
make sw_all filelist
GW_SH=<Gowin>/IDE/bin/gw_sh.exe make hw_all                 # HDMI
GW_SH=<Gowin>/IDE/bin/gw_sh.exe make hw_all VIDEO_OUT=LCD   # the RGB LCD
```

| File | What |
|---|---|
| [`run-hwbuild.tcl`](run-hwbuild.tcl) | the batch flow, GW2AR-LV18QN88C8/I7: synthesis, place and route, the bitstream |
| [`check-timing.tcl`](check-timing.tcl) | after place and route: the multicycle paths hit what they should, timing passes |
| [`check-gowin-ram.py`](../hw_build.lint/check-gowin-ram.py) | after the build (`make hw_all`, or `make gowin_ram`): each memory in block RAM, LUT RAM or flops as Yosys maps it, and in no more block RAMs than Yosys or its size needs (a RAM split per byte lane); block RAM and RAM16 totals, Gowin vs Yosys |
| `hw_build/` | the project and its output (not tracked): `impl/pnr/eduSOC.fs`, the reports |

The pins and timing (`eduSOC.cst`, `.sdc`), shared with [`top_build.Apicula`](../top_build.Apicula/README.md), are in [`6.build`](..). Results, options and loading the board: [6.build, Bitstream](../README.md#bitstream).

-----------
#### End-of-Document
