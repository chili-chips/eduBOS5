// SPDX-FileCopyrightText: 2014-2026 Greg Taylor <gtaylor@sonic.net>
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: LGPL-3.0-or-later

//==========================================================================
// Description:
//   Lab 19, part 7: the mix. Each operator's output goes into the four
//   outputs A, B, C, D as it leaves the pipeline:
//
//     how often   0, 1 or 2 times, by the connection (below)
//     where       its channel's C0 bits: A, B, C, D on or off
//     the sum     36 operators a sample, then clamped to 16 bits
//
//   How often:
//     2-op        the second operator; the first too when CNT is 1
//     4-op        by the pair's two CNTs; the second channel's C0 routes
//     drums       twice each; the bass drum's first operator not at all
//
//   The chip's timing. The YMF262 takes B and D after slot 14, and A and C
//   after slot 32. The slots after those are a sample late on that side:
//   slots 15 to 35 on B and D, slots 33 to 35 on A and C. Here every slot
//   keeps its output of the sample before, and those sides take that one.
//   As Nuked-OPL3's OPL_QUIRK_CHANNELSAMPLEDELAY.
//
//   As Nuked-OPL3's OPL3_Generate4Ch and the channel outputs of
//   OPL3_ChannelSetupAlg and OPL3_ChannelUpdateRhythm. Derived from
//   opl3_fpga's channels.sv (Greg Taylor). Fixed against it: four outputs,
//   each clamped on its own (upstream: A + C, B + D); the chip's delay.
//
//   Timing: an operator's output comes 6 clocks after its p0 (op_en).
//   valid comes the clock after slot 35's output.
//==========================================================================

module opl3_mix
  import opl3_regs_pkg::*;
(
    input  logic                                clk,     //i
    input  logic                                srst_n,  //i
    input  logic                                ce,      //i clock enable

    input  logic                                op_en,   //i an operator's p0
    input  op_id_t                              op,      //i which one
    input  wave_t                               out_p6,  //i its output, 6 clocks later

    input  ch_out_t   [BANKS-1:0][CHANNELS-1:0] ch_out,  //i C0..C8: outputs, CNT
    input  logic      [      5:0]               conn,    //i 104: 4-op pairs
    input  logic                                ryt,     //i BD bit 5: rhythm mode

    output logic                                valid,   //o a new sample
    output opl3_out_t                           out      //o A, B, C, D
);

  localparam int    DELAY        = 6;             // p0 to p6
  localparam int    SUM_W        = SAMPLE_W + 4;  // 36 outputs, each at most 2 x 4095
  localparam int    LATE         = 32;            // slots 15..35 keep their last output

  // The chip reads B and D after slot 14, A and C after slot 32. The slots
  // after those count with their output of the sample before
  localparam slot_t SLOT_BD_LAST = slot_t'(14);
  localparam slot_t SLOT_AC_LAST = slot_t'(32);

  typedef logic signed [SUM_W-1:0] acc_t;

  //--------------------------------------
  // Which operator is at p6
  //--------------------------------------
  typedef struct packed {
    logic   en;  // [6]
    op_id_t op;  // [5:0]
  } stage_t;

  stage_t [DELAY:1] st;

  always_ff @(negedge srst_n or posedge clk) begin : _stages
    if (srst_n == 1'b0) begin
      st <= '0;
    end
    else if (ce == 1'b1) begin
      st <= {st[DELAY-1:1], stage_t'({op_en, op})};
    end
  end : _stages

  op_id_t op6;
  slot_t  slot6;
  logic   en6;

  assign op6   = st[DELAY].op;
  assign en6   = st[DELAY].en;
  assign slot6 = op_slot(op6);

  //--------------------------------------
  // How often it counts, and where it goes
  //--------------------------------------
  logic    [3:0] ch;
  logic    [2:0] pair;  // 104's bit for channels c, c + 3
  logic          in_pair;
  logic          first;
  ch_out_t       route;  // the C0 whose bits route it
  logic          once;
  logic          twice;

  assign ch      = op_channel(op6.num);
  assign first   = op_is_first(op6.num);
  assign pair    = (op6.bank == 1'b1) ? 3'd3 + 3'(ch % 4'd3) : 3'(ch % 4'd3);
  assign in_pair = (ch < 4'd6) & conn[pair];

  always_comb begin : _weight
    logic c1;  // the pair's first channel's CNT
    logic c2;  // its second's

    c1    = ch_out[op6.bank][ch%4'd3].cnt;
    c2    = ch_out[op6.bank][ch%4'd3+4'd3].cnt;
    route = ch_out[op6.bank][ch];
    once  = 1'b0;
    twice = 1'b0;
    if ((ryt == 1'b1) && (op6.bank == 1'b0) && (ch >= 4'd6)) begin
      twice = (op6.num != OP_BD1);  // the drums
    end
    else if (in_pair == 1'b1) begin
      // four operators 1..4: 1, 2 in channel c; 3, 4 in c + 3
      route = ch_out[op6.bank][ch%4'd3+4'd3];
      unique case ({
        ch >= 4'd3, ~first
      })
        2'b00:   once = c1;  // 1
        2'b01:   once = ~c1 & c2;  // 2
        2'b10:   once = c1 & c2;  // 3
        default: once = 1'b1;  // 4
      endcase
    end
    else begin
      once = ~first | route.cnt;  // 2-op
    end
  end : _weight

  //--------------------------------------
  // The late slots: each keeps its output for the next sample. 21 words,
  // slot - 15: LUT RAM. Before the first sweep ends they read 0
  //--------------------------------------
  (* ram_style = "distributed" *)
  wave_t last_ram[LATE]  /* synthesis syn_ramstyle = "distributed_ram" */;
  logic [4:0] late_addr;
  logic late_bd;  // slot 15 or later: late on B and D
  logic late_ac;  // slot 33 or later: late on A and C too
  logic primed;  // a whole sweep is in last_ram
  wave_t last;

  assign late_bd   = (slot6 > SLOT_BD_LAST);
  assign late_ac   = (slot6 > SLOT_AC_LAST);
  assign late_addr = 5'(slot6 - SLOT_BD_LAST - 1'b1);
  assign last      = (primed == 1'b1) ? last_ram[late_addr] : '0;

  always_ff @(posedge clk) begin : _last
    if (ce == 1'b1) begin
      if ((en6 & late_bd) == 1'b1) begin
        last_ram[late_addr] <= out_p6;
      end
    end
  end : _last

  //--------------------------------------
  // The sums: the output, or the last, by side; once or twice
  //--------------------------------------
  acc_t [OUTS-1:0] acc;
  acc_t [OUTS-1:0] add;
  logic            done;  // slot 35 is in

  assign done = en6 & (op6 == OP_LAST);

  always_comb begin : _add
    for (int i = 0; i < OUTS; i++) begin
      logic  right;  // B, D
      logic  on;
      wave_t v;

      right  = (i % 2 == 1);
      on     = (route[i+1] == 1'b1) & (once | twice);  // route[4:1]: D, C, B, A
      v      = ((right ? late_bd : late_ac) == 1'b1) ? last : out_p6;
      add[i] = '0;
      if (on == 1'b1) begin
        add[i] = (twice == 1'b1) ? acc_t'(v) <<< 1 : acc_t'(v);
      end
    end
  end : _add

  function automatic sample_t clamp(input acc_t v);
    if (v > acc_t'(32767)) begin
      return 16'sh7fff;
    end
    if (v < -acc_t'(32768)) begin
      return 16'sh8000;
    end
    return sample_t'(v);
  endfunction

  always_ff @(negedge srst_n or posedge clk) begin : _sum
    if (srst_n == 1'b0) begin
      acc    <= '0;
      out    <= '0;
      valid  <= 1'b0;
      primed <= 1'b0;
    end
    else if (ce == 1'b1) begin
      valid <= done;
      if (en6 == 1'b1) begin
        for (int i = 0; i < OUTS; i++) begin
          acc[i] <= (done == 1'b1) ? '0 : acc[i] + add[i];
          if (done == 1'b1) begin
            out[i] <= clamp(acc[i] + add[i]);
          end
        end
      end
      if (done == 1'b1) begin
        primed <= 1'b1;
      end
    end
  end : _sum

endmodule : opl3_mix
