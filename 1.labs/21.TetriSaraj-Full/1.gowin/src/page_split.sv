// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 21: the CPU's bus in four, by its page (address bits 31:28):
//     5  the Sound Blaster (sb_card): the PC's I/O ports
//     6  the sprites (sprite_engine)
//     7  the song sequencer (song_seq)
//     the rest: the fabric, as in eduSOC
//   The CPU holds its request until rdy, so a request goes to one side and
//   the answer comes from that side.
//==========================================================================

module page_split
  import soc_pkg::*;
(
    soc_if.SLV cpu,     //  the CPU
    soc_if.MST fabric,  //  eduSOC's fabric
    soc_if.MST card,    //  page 5
    soc_if.MST spr,     //  page 6
    soc_if.MST seq      //  page 7
);

  localparam logic [3:0] CARD_PAGE = 4'h5;
  localparam logic [3:0] SPR_PAGE  = 4'h6;
  localparam logic [3:0] SEQ_PAGE  = 4'h7;

  logic is_card, is_spr, is_seq;

  assign is_card     = is_page(cpu.addr, CARD_PAGE);
  assign is_spr      = is_page(cpu.addr, SPR_PAGE);
  assign is_seq      = is_page(cpu.addr, SEQ_PAGE);

  assign card.vld    = cpu.vld & is_card;
  assign spr.vld     = cpu.vld & is_spr;
  assign seq.vld     = cpu.vld & is_seq;
  assign fabric.vld  = cpu.vld & ~(is_card | is_spr | is_seq);

  assign card.addr   = cpu.addr;
  assign spr.addr    = cpu.addr;
  assign seq.addr    = cpu.addr;
  assign fabric.addr = cpu.addr;
  assign card.we     = cpu.we;
  assign spr.we      = cpu.we;
  assign seq.we      = cpu.we;
  assign fabric.we   = cpu.we;
  assign card.wdat   = cpu.wdat;
  assign spr.wdat    = cpu.wdat;
  assign seq.wdat    = cpu.wdat;
  assign fabric.wdat = cpu.wdat;

  always_comb begin
    if (is_card == 1'b1) begin
      cpu.rdy  = card.rdy;
      cpu.rdat = card.rdat;
    end
    else if (is_spr == 1'b1) begin
      cpu.rdy  = spr.rdy;
      cpu.rdat = spr.rdat;
    end
    else if (is_seq == 1'b1) begin
      cpu.rdy  = seq.rdy;
      cpu.rdat = seq.rdat;
    end
    else begin
      cpu.rdy  = fabric.rdy;
      cpu.rdat = fabric.rdat;
    end
  end

endmodule : page_split

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 21: TetriSaraj, the full game
// -----------------------------------------------------------------------------
