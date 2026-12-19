// SPDX-FileCopyrightText: 2014-2026 Greg Taylor <gtaylor@sonic.net>
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: LGPL-3.0-or-later

//==========================================================================
// Description:
//   Lab 19, part 2: the OPL3's time base. One counter makes the sample
//   strobe and the 36 operator slots inside each sample. Replaces
//   opl3_fpga's clk_div.sv (Greg Taylor).
//
//     clocks a sample   704 at 35 MHz, 2112 at 105 MHz: 49 715.909 Hz
//     clocks a slot     19 at 35 MHz, 58 at 105 MHz
//     slot              0..35, then SLOT_IDLE until the sample ends
//
//   sample_en and the first slot_en come in the same clock.
//
//   Part 7 sets SLOT_CLKS to 2: the 36 slots run back to back, in the
//   first 72 clocks of the sample, as the operator's pipeline wants.
//==========================================================================

module opl3_strobes
  import opl3_regs_pkg::*;
#(
    parameter int SAMPLE_CLKS = 704,
    parameter int SLOT_CLKS   = SAMPLE_CLKS / SLOTS
) (
    input  logic  clk,        //i
    input  logic  srst_n,     //i
    input  logic  ce,         //i clock enable
    output logic  sample_en,  //o one clock a sample
    output logic  slot_en,    //o one clock as a slot starts
    output slot_t slot        //o the slot, SLOT_IDLE when idle
);

  localparam int CW = $clog2(SAMPLE_CLKS);
  localparam int SW = $clog2(SLOT_CLKS);

  logic [CW-1:0] cnt;  // clocks into the sample
  logic [SW-1:0] sub;  // clocks into the slot
  logic          wrap;  // the sample's last clock
  logic          slot_end;  // a slot's last clock

  assign wrap     = (cnt == CW'(SAMPLE_CLKS - 1));
  assign slot_end = (sub == SW'(SLOT_CLKS - 1));

  always_ff @(negedge srst_n or posedge clk) begin : _count
    if (srst_n == 1'b0) begin
      cnt       <= '0;
      sub       <= '0;
      slot      <= SLOT_IDLE;
      sample_en <= 1'b0;
      slot_en   <= 1'b0;
    end
    else if (ce == 1'b1) begin
      sample_en <= wrap;
      slot_en   <= 1'b0;
      if (wrap == 1'b1) begin  // a new sample: slot 0
        cnt     <= '0;
        sub     <= '0;
        slot    <= '0;
        slot_en <= 1'b1;
      end
      else begin
        cnt <= cnt + 1'b1;
        sub <= (slot_end == 1'b1) ? '0 : sub + 1'b1;
        if ((slot_end == 1'b1) && (slot != SLOT_IDLE)) begin  // the next slot, or idle
          slot    <= slot + 1'b1;
          slot_en <= (slot != SLOT_IDLE - 1'b1);
        end
      end
    end
  end : _count

endmodule : opl3_strobes
