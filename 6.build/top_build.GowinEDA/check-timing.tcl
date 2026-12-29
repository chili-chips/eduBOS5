#==========================================================================
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# After Gowin place and route (run-hwbuild.tcl sources this file), from the
# timing report impl/pnr/eduSOC_tr_content.html:
#
#   check_mcp     the multicycle paths of eduSOC.sdc name Gowin cells: the
#                 IMEM fetch port (BSRAM DOB) and the register file LUT RAMs
#                 (DO). Mapped otherwise, they would match no path, or the
#                 wrong ones, and timing would pass on a false premise. So:
#                 each matches paths, all with the 2-cycle relation (2 x
#                 9.259 ns), all ending in the eduBOS5 core (u_cpu/u_cpu_0/),
#                 and the DOB paths reach its instruction decode
#                 (only where the project's .sdc has them: CPU=femtorv has
#                 none, make filelist). soc: where eduSOC sits, u_soc/ in
#                 its tops; the labs that copy it have its blocks at the top
#   check_slack   no clock has a failing setup or hold endpoint
#
# Either one failing stops gw_sh with a non-zero exit.
#==========================================================================

proc report_cells {rpt} {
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
   return $cells
}

proc check_mcp {rpt {soc ""}} {
   set cells    [report_cells $rpt]
   set core     "${soc}u_cpu/u_cpu_0/"
   set relation {18.518}
   set bad 0
   foreach {pin need_decode} [list \
      "${soc}u_cpu/u_imem/mem_mem_0_*_s/DOB*" 1 \
      "${soc}u_cpu/u_cpu_0/u_rf/*rf_*/DO*"    0 \
   ] {
      # the table of the sdc's report_timing -setup -through this pin
      set i -1
      for {set k 0} {$k < [llength $cells]} {incr k} {
         set c [lindex $cells $k]
         if {[string first "Report Command:report_timing -setup -through" $c] == 0 &&
             [string first $pin $c] >= 0} {
            set i $k
            break
         }
      }
      if {$i < 0} {
         puts "MCP CHECK FAILED: no report_timing -through {$pin} in $rpt"
         incr bad
         continue
      }
      # 9 header cells, then 9 cells a path: number, slack, from, to,
      # from clock, to clock, relation, skew, delay
      set n 0
      set decode 0
      set bad0 $bad
      for {set k [expr {$i + 10}]} {[regexp {^[0-9]+$} [lindex $cells $k]]} {incr k 9} {
         set to  [lindex $cells [expr {$k + 3}]]
         set rel [lindex $cells [expr {$k + 6}]]
         incr n
         if {$rel ne $relation} {
            puts "MCP CHECK FAILED: {$pin}: path to $to has relation $rel, not $relation"
            incr bad
         }
         if {[string first $core $to] != 0} {
            puts "MCP CHECK FAILED: {$pin}: path ends outside the eduBOS5 core: $to"
            incr bad
         }
         if {[string first "instr_decode" $to] >= 0} { incr decode }
      }
      if {$n == 0} {
         puts "MCP CHECK FAILED: {$pin} matches no path"
         incr bad
      } elseif {$need_decode && $decode == 0} {
         puts "MCP CHECK FAILED: {$pin}: no path to the instruction decode: not the fetch port"
         incr bad
      } elseif {$bad == $bad0} {
         puts "MCP check: {$pin}: $n paths, all $relation ns, all in the eduBOS5 core"
      }
   }
   if {$bad > 0} {
      exit 4
   }
}

proc check_slack {rpt} {
   set cells [report_cells $rpt]
   set i [lsearch -exact $cells "Total Negative Slack Summary:"]
   if {$i < 0} {
      puts "TIMING CHECK FAILED: no Total Negative Slack Summary in $rpt"
      exit 3
   }
   # rows: clock, Setup or Hold, TNS, number of endpoints
   set bad 0
   for {set k [expr {$i + 5}]} {$k + 3 < [llength $cells]} {incr k 4} {
      set clk [lindex $cells $k]
      set typ [lindex $cells [expr {$k + 1}]]
      if {$typ ne "Setup" && $typ ne "Hold"} { break }
      set tns [lindex $cells [expr {$k + 2}]]
      set n   [lindex $cells [expr {$k + 3}]]
      puts "Timing: $clk $typ: TNS $tns ns, $n failing endpoint(s)"
      if {$n != 0} { incr bad }
   }
   if {$bad > 0} {
      puts "TIMING CHECK FAILED: failing endpoints"
      exit 5
   }
}

#==========================================================================
# Project:     eduSOC
# Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
#==========================================================================
