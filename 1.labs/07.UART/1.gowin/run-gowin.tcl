#==========================================================================
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Build lab 7, UART, with Gowin EDA in batch mode (gw_sh; SUG100:
# Tcl commands). Run it in this folder:
#
#   gw_sh run-gowin.tcl              115200 baud, lab_7_pkg's default
#   gw_sh run-gowin.tcl 2000000      the bonus: UART_BAUD = 2 Mbaud
#
# It builds lab_7.gprj for the Tang Nano 20K (GW2AR-LV18QN88C8/I7) and
# fails when a clock misses its timing. Output: impl/pnr/lab_7.fs (load it
# with the Gowin Programmer or openFPGALoader); reports:
# impl/pnr/lab_7.rpt.txt (resources), lab_7_tr_content.html (timing). The
# IDE does the same: open lab_7.gprj, Run All.
#
# Another rate: Gowin EDA has no option to set a parameter of the top. So,
# as another of our builds does for its UART_BAUD, the script makes the
# project impl/lab_7_<rate>/lab_7_<rate>.gprj with the files of lab_7.gprj,
# but lab_7_pkg.sv a copy, impl/lab_7_pkg_<rate>.sv, with UART_BAUD_DEFAULT
# = <rate>. Output:
# impl/lab_7_<rate>/impl/pnr/lab_7_<rate>.fs, .rpt.txt, _tr_content.html.
#==========================================================================

set baud [expr {[llength $argv] > 0 ? [lindex $argv 0] : 115200}]
set src  [file normalize src]

if {![string is integer -strict $baud] || $baud <= 0} {
   puts "usage: gw_sh run-gowin.tcl \[UART_BAUD\]"
   exit 2
}
# as lab_7.sv checks: 115200, or a whole number (>= 8) of 108 MHz clocks a bit
if {$baud != 115200 && (108000000 % $baud != 0 || 108000000 / $baud < 8)} {
   puts "UART_BAUD=$baud is not a whole number of 108 MHz clocks a bit: 1000000, 1500000, 2000000, 3000000 or 115200"
   exit 2
}

if {$baud == 115200} {
   open_project lab_7.gprj
   set base lab_7
   set pnr  [file join impl pnr]
} else {
   set base lab_7_$baud
   set dir  [file normalize impl]
   set pnr  [file join $dir $base impl pnr]
   file mkdir $dir
   set fh [open [file join $src lab_7_pkg.sv] r]
   set t  [read $fh]
   close $fh
   if {[regsub {(localparam\s+int\s+UART_BAUD_DEFAULT\s*=\s*)[0-9_]+} $t "\\1$baud" t] != 1} {
      puts "run-gowin.tcl: no UART_BAUD_DEFAULT in [file join $src lab_7_pkg.sv]"
      exit 2
   }
   set fh [open [file join $dir lab_7_pkg_$baud.sv] w]
   puts -nonewline $fh $t
   close $fh
   # the files of lab_7.gprj, in its order (create_project moves into $dir)
   set fh [open lab_7.gprj r]
   set g  [read $fh]
   close $fh
   set files {}
   foreach {all f} [regexp -all -inline {<File path="([^"]*)"} $g] {
      set f [file normalize $f]
      if {$f eq [file join $src lab_7_pkg.sv]} { set f [file join $dir lab_7_pkg_$baud.sv] }
      lappend files $f
   }
   create_project -name $base -dir $dir -pn GW2AR-LV18QN88C8/I7 -device_version C -force
   foreach f $files { add_file $f }
   puts "UART_BAUD=$baud: [file join $dir lab_7_pkg_$baud.sv] instead of lab_7_pkg.sv"
}

set_option -top_module            lab_7
set_option -output_base_name      $base
set_option -verilog_std           sysv2017
set_option -print_all_synthesis_warning 1
set_option -timing_driven         1
set_option -rpt_auto_place_io_info 1
set_option -bit_compress          1
set_option -loading_rate          25.000 ;# MHz, bitstream load from the flash at power-up (default 2.5); above 30 MHz needs FASTRD_N low, the TangNano20K pulls it up

run all

#--- timing: the Total Negative Slack Summary has a row per clock and
# Setup or Hold: clock, type, TNS, failing endpoints. Every row must have
# 0, and the system clock (clk_108: fpga_pll's u_pll*/CLKOUT, timing.sdc)
# must be among them
set rpt [file join $pnr ${base}_tr_content.html]
if {![file exists $rpt]} {
   puts "TIMING CHECK FAILED: no timing report $rpt"
   exit 3
}
set fh [open $rpt r]
set t  [read $fh]
close $fh
regsub -all {<[^>]*>} $t "\n" t
set cells {}
foreach l [split $t "\n"] {
   set l [string trim $l]
   if {$l ne ""} { lappend cells $l }
}

set i [lsearch -exact $cells "Total Negative Slack Summary:"]
if {$i < 0} {
   puts "TIMING CHECK FAILED: no Total Negative Slack Summary in $rpt"
   exit 3
}
set bad 0
foreach c {clk_108} { set seen($c) 0 }
for {set k [expr {$i + 5}]} {$k + 3 < [llength $cells]} {incr k 4} {
   set clk [lindex $cells $k]
   set typ [lindex $cells [expr {$k + 1}]]
   if {$typ ne "Setup" && $typ ne "Hold"} { break }
   set n [lindex $cells [expr {$k + 3}]]
   if {$n != 0} {
      puts "Timing: $clk $typ: $n failing endpoint(s)"
      incr bad
   }
   if {[info exists seen($clk)]} { set seen($clk) 1 }
}
foreach c {clk_108} {
   if {!$seen($c)} {
      puts "TIMING CHECK FAILED: the clock $c is not in the report"
      exit 4
   }
}
if {$bad > 0} {
   puts "TIMING CHECK FAILED: failing endpoints, see $rpt"
   exit 5
}

# Max Frequency Summary rows: number, clock, constraint, Fmax, logic levels
set f [lsearch -exact $cells "Max Frequency Summary:"]
if {$f >= 0} {
   foreach c {clk_108} {
      set j [lsearch -start $f -exact $cells $c]
      if {$j >= 0} {
         puts "Timing: $c, clock [lindex $cells [expr {$j + 1}]], Fmax [lindex $cells [expr {$j + 2}]]"
      }
   }
}
puts "run-gowin.tcl: $base built, timing met"
