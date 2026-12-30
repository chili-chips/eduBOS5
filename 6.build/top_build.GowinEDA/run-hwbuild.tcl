#==========================================================================
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# eduSOC bitstream, Gowin EDA in batch mode (Gowin Software User Guide,
# SUG100: Tcl commands). Run in 6.build:
#
#   make hw_all               (writes hw_build/filelist.f, then runs gw_sh)
#   gw_sh run-hwbuild.tcl     (in this folder, after make filelist)
#
# Sources: hw_build/filelist.f, the RTL files of the top in compile order,
# from sources.sh (the same list as the lint and the bench). The firmware
# image sw_build/imem.INIT.vh is IMEM's initial value; the video glyphs' is
# sw_build/font_pkg.sv, in the file list. Pins and timing:
# hw_build/eduSOC.cst and .sdc,
# eduSOC.cst and .sdc with the video output's pins and clocks
# (eduSOC.video_<hdmi|lcd>.*, by make filelist VIDEO_OUT=...). The top:
# hw_build/top.txt, eduSOC_top, or with FCAPZ=1 eduSOC_fcapz_top, with
# fCAPZ's files and its JTAG clock (eduSOC.fcapz.sdc); timing
# checked by check-timing.tcl. Output: hw_build/impl/pnr/eduSOC.fs (and .bin); the
# timing report: hw_build/impl/pnr/eduSOC_tr_content.html.
#==========================================================================

set GW  [file normalize [pwd]]   ;# top_build.GowinEDA: the project hw_build/ goes here
set BLD [file dirname $GW]       ;# 6.build: the file list's paths, sw_build

set fl [file join $GW hw_build filelist.f]
if {![file exists $fl]} {
   puts "run-hwbuild.tcl: no $fl; run 'make filelist' first"
   exit 1
}

create_project -name hw_build -dir $GW -pn GW2AR-LV18QN88C8/I7 -device_version C -force

set fh [open $fl r]
foreach f [split [read $fh] "\n"] {
   set f [string trim $f]
   if {$f eq ""} { continue }
   add_file [file normalize [file join $BLD $f]]
}
close $fh
# the pins and the timing, each with the video output's (make filelist
# VIDEO_OUT=HDMI or LCD): one file each, as Gowin takes one .cst
add_file [file join $GW hw_build eduSOC.cst]
add_file [file join $GW hw_build eduSOC.sdc]

#--- synthesis
# the top: eduSOC_top, or eduSOC_fcapz_top (make filelist FCAPZ=1)
set fh [open [file join $GW hw_build top.txt] r]
set top [string trim [read $fh]]
close $fh
set_option -top_module            $top
set_option -output_base_name      eduSOC
# the firmware image; fCAPZ's version header (eduSOC_fcapz_top)
set_option -include_path          "[file join $BLD sw_build];[file normalize [file join $BLD .. 2.rtl 1.lib fpgacapZero]]"
set_option -verilog_std           sysv2017
set_option -looplimit             8192 ;# eduSOC_fcapz_top: fCAPZ's sample RAM clears its 2048 words in a loop (default 2000)
set_option -print_all_synthesis_warning 1
set_option -opt_goal              timing

#--- place and route
set_option -timing_driven         1
set_option -place_option          4
set_option -route_option          1
set_option -ireg_in_iob           1
set_option -oreg_in_iob           1
set_option -ioreg_in_iob          1
set_option -correct_hold_violation 1
set_option -rpt_auto_place_io_info 1

#--- dual-purpose pins: MSPI (the SPI flash: spi_master) and SSPI (pins 52,
# 53: the HDMI DDC lines, i2c_master) are user I/O
set_option -use_mspi_as_gpio      1
set_option -use_sspi_as_gpio      1

#--- bitstream
set_option -bit_format            bin
set_option -bit_compress          1
set_option -loading_rate          25.000 ;# MHz, bitstream load from the flash at power-up (default 2.5); above 30 MHz needs FASTRD_N low, the TangNano20K pulls it up
set_option -bit_incl_bsram_init   1

run all

# the multicycle paths matched what they are meant for, and timing passes
source [file join $GW check-timing.tcl]
set rpt [file join $GW hw_build impl pnr eduSOC_tr_content.html]
# the multicycle paths: eduBOS5's, in eduSOC (u_soc); none with
# CPU=femtorv (make filelist)
set fh  [open [file join $GW hw_build eduSOC.sdc] r]
set sdc [read $fh]
close $fh
if {[regexp -line {^set_multicycle_path} $sdc]} {
   check_mcp $rpt u_soc/
} else {
   puts "MCP check: none, the .sdc has no multicycle paths"
}
check_slack $rpt

#==========================================================================
# Project:     eduSOC
# Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
#==========================================================================
