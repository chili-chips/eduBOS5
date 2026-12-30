# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# eduBOS5 as a LiteX CPU: --cpu-type edubos5 --cpu-variant <variant>.
# LiteX finds it when it runs from 8.litex/litex (litex.soc.cores.cpu
# collects CPUs from the working directory too).

import os
import subprocess

from migen import *

from litex.gen import *

from litex.build.sim import SimPlatform
from litex.soc.interconnect import wishbone
from litex.soc.cores.cpu import CPU, CPU_GCC_TRIPLE_RISCV32

# Variants -----------------------------------------------------------------------------------------

# Each variant is a set of eduBOS5 parameters (2.rtl/2.eduBOS5/README.md).
CPU_VARIANTS = {
    # 3-state core, RV32IM, Zicntr: what eduSOC runs.
    "standard": dict(PLUS_3STG=1, PLUS_HW_MUL=1, PLUS_COUNTERS=1, RF_SYNC_READ=0),
    # 2-state core, RV32I: the fewest features.
    "minimal":  dict(PLUS_3STG=0, PLUS_HW_MUL=0, PLUS_COUNTERS=0, RF_SYNC_READ=0),
    # 3-state core, RV32I.
    "lite":     dict(PLUS_3STG=1, PLUS_HW_MUL=0, PLUS_COUNTERS=0, RF_SYNC_READ=0),
    # standard, the register file in block RAM: for an FPGA with no LUT RAM (GateMate).
    # The multiply in four 17-bit parts.
    "bram":     dict(PLUS_3STG=1, PLUS_HW_MUL=1, PLUS_COUNTERS=1, RF_SYNC_READ=1, USE_MUL17=1),
}

# GCC Flags ----------------------------------------------------------------------------------------

def gcc_march(params):
    march = "rv32i2p0"
    if params["PLUS_HW_MUL"]:
        march += "_m"
    if params["PLUS_COUNTERS"]:
        march += "_zicsr_zicntr"
    return f"-march={march} -mabi=ilp32"

# Sources ------------------------------------------------------------------------------------------

# This file is 8.litex/litex/edubos5/core.py; the repo is three folders up.
REPO_DIR = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))

# In compile order: packages, then the modules.
RTL_SOURCES = [
    "2.rtl/2.eduBOS5/edubos5_pkg.sv",
    "2.rtl/3.eduSOC/soc_pkg.sv",
    "2.rtl/3.eduSOC/soc_if.sv",
    "2.rtl/2.eduBOS5/edubos5_alu.sv",
    "2.rtl/2.eduBOS5/edubos5_rf.sv",
    "2.rtl/2.eduBOS5/edubos5.sv",
    "8.litex/rtl/soc_if2wb.sv",
    "8.litex/rtl/edubos5_litex.sv",
]

# eduBOS5 ------------------------------------------------------------------------------------------

class EduBOS5(CPU):
    category             = "softcore"
    family               = "riscv"
    name                 = "edubos5"
    human_name           = "eduBOS5"
    variants             = CPU_VARIANTS
    data_width           = 32
    endianness           = "little"
    gcc_triple           = CPU_GCC_TRIPLE_RISCV32
    linker_output_format = "elf32-littleriscv"
    nop                  = "nop"
    io_regions           = {0x8000_0000: 0x8000_0000} # Origin, Length.

    @property
    def gcc_flags(self):
        return gcc_march(CPU_VARIANTS[self.variant]) + " -D__edubos5__ "

    def __init__(self, platform, variant="standard"):
        self.platform     = platform
        self.variant      = variant
        self.human_name   = f"eduBOS5-{variant.upper()}"
        self.reset        = Signal()
        self.ibus         = ibus = wishbone.Interface(data_width=32, address_width=32, addressing="word")
        self.dbus         = dbus = wishbone.Interface(data_width=32, address_width=32, addressing="word")
        self.periph_buses = [ibus, dbus] # Peripheral buses (Connected to main SoC's bus).
        self.memory_buses = []           # Memory buses (Connected directly to LiteDRAM).

        # # #

        # Verilator (litex_sim) reads the SystemVerilog and takes the parameters. A
        # synthesis flow gets one Verilog file, the parameters set in it.
        self.sim = isinstance(platform, SimPlatform)
        params = {f"p_{k}": v for k, v in CPU_VARIANTS[variant].items()} if self.sim else {}
        self.cpu_params = dict(
            **params,

            # Clk / Rst.
            i_clk = ClockSignal("sys"),
            i_rst = ResetSignal("sys") | self.reset,
        )
        for prefix, bus in [("ibus", ibus), ("dbus", dbus)]:
            self.cpu_params.update({
                f"o_{prefix}_adr"   : bus.adr,
                f"o_{prefix}_dat_w" : bus.dat_w,
                f"i_{prefix}_dat_r" : bus.dat_r,
                f"o_{prefix}_sel"   : bus.sel,
                f"o_{prefix}_cyc"   : bus.cyc,
                f"o_{prefix}_stb"   : bus.stb,
                f"i_{prefix}_ack"   : bus.ack,
                f"o_{prefix}_we"    : bus.we,
                f"o_{prefix}_cti"   : bus.cti,
                f"o_{prefix}_bte"   : bus.bte,
                f"i_{prefix}_err"   : bus.err,
            })

        if self.sim:
            self.add_sources(platform, variant, sim=True)

    def set_reset_address(self, reset_address):
        # pc resets to 0 in eduBOS5.
        assert reset_address == 0, "eduBOS5 starts at address 0: put the ROM there."
        self.reset_address = reset_address

    @staticmethod
    def add_sources(platform, variant, sim):
        sources = [os.path.join(REPO_DIR, f) for f in RTL_SOURCES]
        if sim:
            for f in sources:
                platform.add_source(f)
            return

        # Yosys with yosys-slang, as 6.build's Apicula flow: one flat module,
        # edubos5_litex, in plain Verilog, for any LiteX toolchain. Into the
        # build's gateware folder (the Builder sets output_dir first).
        out_dir = os.path.join(platform.output_dir or "build", "gateware")
        os.makedirs(out_dir, exist_ok=True)
        out = os.path.join(out_dir, f"edubos5_litex.{variant}.v")
        gparams = " ".join(f"-G {k}={v}" for k, v in CPU_VARIANTS[variant].items())
        script = (f"read_slang --top edubos5_litex {gparams} {' '.join(sources)}; "
                  f"proc; opt_clean; write_verilog -noattr {out}")
        subprocess.run(["yosys", "-q", "-m", "slang", "-p", script], check=True)
        platform.add_source(out)

    def do_finalize(self):
        assert hasattr(self, "reset_address")
        if not self.sim:
            self.add_sources(self.platform, self.variant, sim=False)
        self.specials += Instance("edubos5_litex", **self.cpu_params)
