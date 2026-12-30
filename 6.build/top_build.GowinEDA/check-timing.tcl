#==========================================================================
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# After Gowin place and route (run-hwbuild.tcl sources this file), from the
# timing report impl/pnr/eduSOC_tr_content.html:
#
#   check_slack   no clock has a failing setup or hold endpoint
#
# A failure stops gw_sh with a non-zero exit.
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
