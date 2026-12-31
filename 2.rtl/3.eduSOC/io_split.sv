// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 19, part 8: the CPU's bus in two. Page 5 (IO_PAGE), the PC's I/O
//   ports, goes to the Sound Blaster (sb_card); the rest to the fabric, as
//   in eduSOC. The CPU holds its request until rdy, so a request goes to
//   one side, by its page, and the answer comes from that side.
//==========================================================================

module io_split
  import soc_pkg::*;
#(
    parameter logic [3:0] IO_PAGE = 4'h5
) (
    soc_if.SLV cpu,     //  the CPU
    soc_if.MST fabric,  //  eduSOC's fabric
    soc_if.MST io       //  the I/O page
);

  logic is_io;

  assign is_io       = is_page(cpu.addr, IO_PAGE);

  assign io.vld      = cpu.vld & is_io;
  assign fabric.vld  = cpu.vld & ~is_io;
  assign io.addr     = cpu.addr;
  assign io.we       = cpu.we;
  assign io.wdat     = cpu.wdat;
  assign fabric.addr = cpu.addr;
  assign fabric.we   = cpu.we;
  assign fabric.wdat = cpu.wdat;
  assign cpu.rdy     = is_io ? io.rdy  : fabric.rdy;
  assign cpu.rdat    = is_io ? io.rdat : fabric.rdat;

endmodule : io_split

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 19: Soundblaster
// -----------------------------------------------------------------------------
