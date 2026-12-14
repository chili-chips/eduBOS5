[Back to **6.build**](../README.md)

# top_build.Apicula

eduSOC's bitstream with open-source tools only: [Yosys](https://github.com/YosysHQ/yosys) (`synth_gowin`), [nextpnr](https://github.com/YosysHQ/nextpnr) (`nextpnr-himbaechel`, the Gowin arch) and [Apicula](https://github.com/YosysHQ/apicula) (`gowin_pack`). Work in progress: this folder holds the flow once it builds.

To come:

- the same file list, pins and timing as [`top_build.GowinEDA`](../top_build.GowinEDA/README.md) (`make filelist` in [`6.build`](..));
- a `make` target next to `hw_all`, and the results beside Gowin EDA's;
- the Gowin primitives eduSOC uses (PLL, OSER10, ELVDS, BSRAM, SDRAM) checked one by one in Apicula.

-----------
#### End-of-Document
