[Back to **README**](../README.md)

# 8.litex: eduBOS5 in LiteX (WIP)

<div align="center">
  <a href="https://github.com/enjoy-digital/litex"><img width="30%" alt="LiteX logo: Build your hardware, easily!" src="../0.doc/artwork/LiteX.logo.png"></a>
</div>

eduBOS5 as a CPU option of [LiteX](https://github.com/enjoy-digital/litex), Enjoy-Digital's SoC builder: a LiteX SoC, with its cores for SDRAM, Ethernet or PCIe, then runs on eduBOS5. Work in progress: [#11](https://github.com/chili-chips/eduBOS5/issues/11).

## What works

The LiteX BIOS boots on eduBOS5 in `litex_sim` (Verilator), in all four variants, to its `litex>` prompt:

```
 BIOS CRC passed (09072d81)

 LiteX git sha1: 06029811c

--================ SoC =================--
CPU:		eduBOS5-STANDARD @ 1MHz
BUS:		wishbone 32-bit data/32-bit addr
CSR:		32-bit data big ordering
ROM:		128.0KiB
SRAM:		8.0KiB

--================ Boot ================--
Booting from serial...
Press Q or ESC to abort boot completely.
sL5DdSMmkekro
Timeout
No boot medium found

--============== Console ===============--

litex> mem_write 0x01000400 0x12345678 4
litex> mem_read 0x01000400 16
Memory dump:
0x01000400  78 56 34 12 78 56 34 12 78 56 34 12 78 56 34 12  xV4.xV4.xV4.xV4.
litex> crc 0 0x1000
CRC32: 5cfd7909
litex> mem_test 0x01000400 0x400
Memtest at 0x1000400 (1.0KiB)...
Memtest OK
```

The prompt comes a second after the model starts, and the BIOS commands answer (here the `standard` variant). Keep `mem_test` off the BIOS's own data and stack: the first `0x2b0` bytes of SRAM and its top.

No change to LiteX: it finds the CPU in its working directory.

## Run it

One command, from the repo root (WSL, with LiteX master and the RISC-V GCC on PATH):

```
bash 8.litex/run-sim.sh            # the standard variant
bash 8.litex/run-sim.sh minimal    # or another one
```

It builds the BIOS and the Verilator model, then runs it; type at the `litex>` prompt, Ctrl-C ends it. Output goes to `8.litex/build/<variant>`. `litex_sim` links libevent and json-c: `sudo apt install libevent-dev libjson-c-dev` once.

## The variants

Each variant is a set of eduBOS5 parameters ([2.rtl/2.eduBOS5](../2.rtl/2.eduBOS5/README.md)):

<table>
<tr><th>Variant</th><th>Core</th><th>ISA</th><th>Register file</th><th>GCC</th><th>BIOS in litex_sim</th></tr>
<tr><td><code>standard</code></td><td>3-state</td><td>RV32IM, Zicntr</td><td>LUT RAM</td><td><code>rv32i2p0_m_zicsr_zicntr</code></td><td>✅</td></tr>
<tr><td><code>minimal</code></td><td>2-state</td><td>RV32I</td><td>LUT RAM</td><td><code>rv32i2p0</code></td><td>✅</td></tr>
<tr><td><code>lite</code></td><td>3-state</td><td>RV32I</td><td>LUT RAM</td><td><code>rv32i2p0</code></td><td>✅</td></tr>
<tr><td><code>bram</code></td><td>3-state</td><td>RV32IM, Zicntr</td><td>block RAM, for GateMate</td><td><code>rv32i2p0_m_zicsr_zicntr</code></td><td>✅</td></tr>
</table>

All of them: no traps or interrupts (the BIOS polls the UART), stores that wait for their answer, the multiplier in plain RTL.

The CPU alone, with its fetch buffer and gaskets (Yosys `synth_gowin`, no place and route):

<table>
<tr><th>Variant</th><th>LUT4</th><th>MUX2</th><th>ALU</th><th>DFF</th><th>RAM16SDP4</th><th>MULT18X18</th></tr>
<tr><td><code>standard</code></td><td>1,954</td><td>427</td><td>564</td><td>1,046</td><td>32</td><td>1</td></tr>
<tr><td><code>minimal</code></td><td>2,434</td><td>1,490</td><td>177</td><td>633</td><td>32</td><td>0</td></tr>
<tr><td><code>lite</code></td><td>1,343</td><td>370</td><td>177</td><td>630</td><td>32</td><td>0</td></tr>
<tr><td><code>bram</code></td><td>1,925</td><td>419</td><td>564</td><td>1,100</td><td>32</td><td>1</td></tr>
</table>

`lite` is the smallest; the 2-state core of `minimal` saves flops but takes more logic. On Gowin, `bram`'s register file still lands in LUT RAM: the variant is for GateMate, which has none.

## A board build

Synthesis and place and route go through: litex-boards' Tang Nano 20K target with the open tools (Yosys, nextpnr-himbaechel, Apicula), the SDRAM included. Not tried on a board yet.

<table>
<tr><th>Tang Nano 20K, <code>standard</code></th><th>LUT4</th><th>ALU</th><th>DFF</th><th>RAM16SDP4</th><th>BSRAM</th><th>Fmax (48 MHz asked)</th></tr>
<tr><td>the whole LiteX SoC</td><td>6,203</td><td>974</td><td>3,588</td><td>192</td><td>15</td><td>60.7 MHz</td></tr>
</table>

```
bash 8.litex/run-board.sh sipeed_tang_nano_20k standard --toolchain apicula --build
```

## How it fits

<table>
<tr><th>File</th><th>What it is</th></tr>
<tr><td><a href="litex/edubos5/core.py"><code>litex/edubos5/core.py</code></a></td><td>The LiteX CPU class: variants, GCC flags, memory map, two Wishbone masters, the sources</td></tr>
<tr><td><a href="litex/edubos5/crt0.S"><code>litex/edubos5/crt0.S</code></a></td><td>The start-up: stack, <code>.data</code>, <code>.bss</code>, then <code>main</code>; no CSR instruction</td></tr>
<tr><td><a href="rtl/edubos5_litex.sv"><code>rtl/edubos5_litex.sv</code></a></td><td>The CPU top: eduBOS5, its fetch buffer, the two buses</td></tr>
<tr><td><a href="rtl/soc_if2wb.sv"><code>rtl/soc_if2wb.sv</code></a></td><td>The gasket: our <code>soc_if</code> to Wishbone, wires only</td></tr>
</table>

**The fetch buffer.** eduBOS5 wants its program memory to answer in one clock; a LiteX bus takes several. A one-word buffer stalls the core with its `halt` input until the word it reads is in. So each instruction costs a bus read: no cache yet.

**The reset address** is 0, as in eduSOC: LiteX puts its ROM there.

**The sources:** Verilator reads our SystemVerilog as it is. For a board, `core.py` turns it into one Verilog file with Yosys and [yosys-slang](https://github.com/povik/yosys-slang), as the [Apicula flow](../6.build/top_build.Apicula/README.md) does, so any LiteX toolchain takes it.

## What's next

- **A board:** load the Tang Nano 20K bitstream and see the BIOS on its UART; then a GateMate board with its SDRAM (`bram` variant).
- **Speed:** an instruction cache, under a parameter, so a fetch from SDRAM does not cost a bus read each time.
- **Interrupts:** a variant with `EN_PLUS_RTOS`, its trap entry in `crt0.S`.
- **Upstream:** this folder as `litex/soc/cores/cpu/edubos5/` in a LiteX pull request, the RTL from a `pythondata-cpu-edubos5` package.

-----------
#### End-of-Document
