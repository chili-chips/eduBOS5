[Back to **README**](../../README.md)

# 4.sim/2.soc-rtl

The eduSOC bench, [`tb_soc.sv`](tb_soc.sv): the whole SoC (`eduSOC_top`) in Verilator, running the firmware of [`5.build/sw`](../../5.build/sw) from its image `5.build/sw_build/imem.INIT.vh`. Models: the Gowin PLL and I/O buffers, and the SDRAM ([`0.models`](../0.models)).

```sh
bash run-soc.sh          # or: make soc (in 4.sim); SEED=<n>|off as for the core benches
```

It checks the console (hello, id and version, `CSR: pass`, `SDRAM: pass`), the echo, button S1, and the UART bus master: CSR and SDRAM reads and writes, the reserved video page, a free CSR page, an IMEM write and the CPU's restart. About 30 s. After a change to the firmware: `make -C 5.build sw_all`.

-----------
#### End-of-Document
