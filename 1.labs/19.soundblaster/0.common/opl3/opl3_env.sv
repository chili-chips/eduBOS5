// SPDX-FileCopyrightText: 2014-2026 Greg Taylor <gtaylor@sonic.net>
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: LGPL-3.0-or-later

//==========================================================================
// Description:
//   Lab 19, part 5: the envelope. It shapes each note's loudness in four
//   phases, ADSR: attack, decay, sustain, release. All in the log domain,
//   so a level is an attenuation: 0 is loud, 511 silent, 0.1875 dB a step.
//
//   The attenuation opl3_wave gets is a sum of four:
//     env = level + TL x 4 + KSL + tremolo
//
//   Rates: a register's rate x 4, plus KSR's note bits, gives a rate of
//   0..63. Its top 4 bits pick how often the level steps; the low 2 bits
//   fill in between. One timer for the chip, eg_timer, paces them all.
//
//   KSL: higher notes play quieter. A 16-word table of F-number's top 4
//   bits, plus the block, gives 0..56; KSL scales it by 0, 1/2, 1, 2.
//
//   Tremolo: a triangle of 210 steps, one step every 64 samples (3.7 Hz).
//   Its depth: 4.8 dB with DAM, 1 dB without.
//
//   As Nuked-OPL3's OPL3_EnvelopeCalc, OPL3_EnvelopeUpdateKSL and the
//   timers of OPL3_Generate4Ch. Derived from opl3_fpga's
//   envelope_generator.sv, calc_envelope_shift.sv, ksl_add_rom.sv and
//   tremolo.sv (Greg Taylor), which this one block replaces.
//
//   Timing: the sweep starts an operator every 2 clocks. op_en marks its
//   p0. As upstream's, the key-on goes out at p2, the attenuation at p3.
//     p0  read the operator's phase and level; pick the rate; KSL's table
//     p1  how far to step; level + TL, KSL + tremolo
//     p2  the new level written back; the sum
//     p3  env out
//==========================================================================

module opl3_env
  import opl3_regs_pkg::*;
(
    input  logic      clk,          //i
    input  logic      srst_n,       //i
    input  logic      ce,           //i clock enable
    input  logic      op_en,        //i an operator's first clock: p0
    input  op_id_t    op,           //i which one, at p0
    input  env_regs_t regs,         //i its envelope registers, at p0
    input  note_t     note,         //i its channel's F-number and block, at p0
    input  logic      kon,          //i its key, at p0
    input  logic      nts,          //i 08 bit 6: keyboard split
    input  logic      dam,          //i BD bit 7: tremolo depth
    output logic      pg_reset_p2,  //o a key-on: the phase starts again
    output env_t      env_p3        //o the attenuation, to opl3_wave
);

  localparam int EG_TIMER_W = 13;  // eg_timer: its lowest set bit sets the pace
  localparam int TREM_STEPS = 210;  // the tremolo's triangle: up 105, down 105

  // after a reset every operator is released and silent, as Nuked's
  localparam eg_slot_t EG_SILENT = '{gen: EG_RELEASE, level: '1};

  // KSL's table: F-number's top 4 bits, read off the chip's die
  function automatic logic [6:0] ksl_rom(input logic [3:0] f);
    unique case (f)
      4'd0:    return 7'd0;
      4'd1:    return 7'd32;
      4'd2:    return 7'd40;
      4'd3:    return 7'd45;
      4'd4:    return 7'd48;
      4'd5:    return 7'd51;
      4'd6:    return 7'd53;
      4'd7:    return 7'd55;
      4'd8:    return 7'd56;
      4'd9:    return 7'd58;
      4'd10:   return 7'd59;
      4'd11:   return 7'd60;
      4'd12:   return 7'd61;
      4'd13:   return 7'd62;
      4'd14:   return 7'd63;
      4'd15:   return 7'd64;
      default: return 7'd0;
    endcase
  endfunction

  // Fast rates: an extra step on some samples, by the rate's low 2 bits.
  // Nuked's eg_incstep
  function automatic logic inc_step(input logic [1:0] fine, input logic [1:0] t);
    unique case (fine)
      2'd0:    return 1'b0;
      2'd1:    return (t == 2'd0);
      2'd2:    return ~t[0];
      2'd3:    return (t != 2'd3);
      default: return 1'b0;
    endcase
  endfunction

  // The timer's lowest set bit, plus 1; 0 when none is set
  function automatic logic [3:0] lowest_one(input logic [EG_TIMER_W-1:0] t);
    logic [3:0] n;
    n = '0;
    for (int i = EG_TIMER_W - 1; i >= 0; i--) begin
      if (t[i] == 1'b1) begin
        n = 4'(i + 1);
      end
    end
    return n;
  endfunction

  //--------------------------------------
  // The pipeline: which operator is at p1, p2
  //--------------------------------------
  typedef struct packed {
    logic   en;  // [6]
    op_id_t op;  // [5:0]
  } stage_t;

  stage_t [2:1] st;
  logic         sample_end;  // the last operator's p1: the chip's timers move on
  logic         trem_load;  // a clock later: the tremolo's new value

  always_ff @(negedge srst_n or posedge clk) begin : _stages
    if (srst_n == 1'b0) begin
      st <= '0;
    end
    else if (ce == 1'b1) begin
      st[1] <= '{en: op_en, op: op};
      st[2] <= st[1];
    end
  end : _stages

  assign sample_end = st[1].en & (st[1].op == OP_LAST);
  assign trem_load  = st[2].en & (st[2].op == OP_LAST);

  //--------------------------------------
  // The chip's timers: the envelope's pace and the tremolo. Each moves on
  // once a sample, after the last operator has used it
  //--------------------------------------
  logic [EG_TIMER_W-1:0] eg_timer;  // counts every other sample
  logic                  eg_state;  // odd samples: the slow rates step only now
  logic [           3:0] eg_add;  // the timer's lowest set bit, plus 1
  logic [           1:0] eg_lo;  // the timer's low 2 bits, for fast rates
  logic [           7:0] trem_pos;  // 0..209
  logic [           6:0] trem_tri;  // 0..105
  logic [           4:0] trem;  // the tremolo's attenuation: 0..26
  logic                  fresh;  // the first sample after a reset

  assign trem_tri = (trem_pos < 8'(TREM_STEPS / 2)) ? 7'(trem_pos) : 7'(8'(TREM_STEPS) - trem_pos);

  always_ff @(negedge srst_n or posedge clk) begin : _timers
    if (srst_n == 1'b0) begin
      eg_timer <= '0;
      eg_state <= 1'b0;
      eg_add   <= '0;
      eg_lo    <= '0;
      trem_pos <= '0;
      trem     <= '0;
      fresh    <= 1'b1;
    end
    else if ((ce == 1'b1) && (sample_end == 1'b1)) begin
      if (eg_state == 1'b1) begin
        eg_add   <= lowest_one(eg_timer);
        eg_lo    <= eg_timer[1:0];
        eg_timer <= eg_timer + 1'b1;
      end
      eg_state <= ~eg_state;
      // a tremolo step every 64 samples: odd ones, the timer's low 5 bits all 1
      if ((eg_state == 1'b1) && (&eg_timer[4:0] == 1'b1)) begin
        trem_pos <= (trem_pos == 8'(TREM_STEPS - 1)) ? '0 : trem_pos + 1'b1;
      end
      fresh <= 1'b0;
    end
    else if ((ce == 1'b1) && (trem_load == 1'b1)) begin  // DAM: 4.8 dB (>> 2) or 1 dB (>> 4)
      trem <= (dam == 1'b1) ? 5'(trem_tri >> 2) : 5'(trem_tri >> 4);
    end
  end : _timers

  //--------------------------------------
  // The phases and levels: a RAM of 64 words, one per {bank, op}. Read
  // at p0 without a clock, written at p2
  //--------------------------------------
  // up to 64 words: LUT RAM in both tools. Gowin alone would take a block
  // RAM. A plain vector, not eg_slot_t: Gowin makes 704 flops of a struct array
  localparam int SLOT_W = $bits(eg_slot_t);
  localparam int OPS    = 2 ** $bits(op_id_t);

  (* ram_style = "distributed" *)
  logic [SLOT_W-1:0] eg_ram[OPS]  /* synthesis syn_ramstyle = "distributed_ram" */;
  eg_slot_t cur;  // this operator's, at p0
  eg_slot_t nxt;  // its new one, at p2

  assign cur = (fresh == 1'b1) ? EG_SILENT : eg_slot_t'(eg_ram[op]);

  //--------------------------------------
  // p0: the rate, and KSL's table
  //--------------------------------------
  logic       restart;  // a key-on while released: the attack starts again
  logic [3:0] reg_rate;  // AR, DR or RR, as the phase says
  logic [3:0] ksv;  // the note: block and one F-number bit
  logic [3:0] ks;  // its part of the rate: all of it with KSR, else / 4
  logic [6:0] rate;  // 0..75
  logic [7:0] ksl_sum;  // the table + block x 8
  logic [5:0] ksl_base;  // that - 64, at least 0: 0..56

  always_comb begin : _p0
    restart  = kon & (cur.gen == EG_RELEASE);
    reg_rate = regs.rr;
    if (restart == 1'b1) begin
      reg_rate = regs.ar;
    end
    else begin
      unique case (cur.gen)
        EG_ATTACK:  reg_rate = regs.ar;
        EG_DECAY:   reg_rate = regs.dr;
        EG_SUSTAIN: reg_rate = (regs.egt == 1'b1) ? '0 : regs.rr;  // EGT holds it
        EG_RELEASE: reg_rate = regs.rr;
        default:    reg_rate = regs.rr;
      endcase
    end

    // NTS picks the F-number bit that splits the octave
    ksv      = {note.block, (nts == 1'b1) ? note.fnum[8] : note.fnum[9]};
    ks       = (regs.ksr == 1'b1) ? ksv : ksv >> 2;
    rate     = 7'(ks) + 7'({reg_rate, 2'b00});

    ksl_sum  = 8'(ksl_rom(note.fnum[FNUM_W-1-:4])) + 8'({note.block, 3'b000});
    ksl_base = (ksl_sum > 8'd64) ? 6'(ksl_sum - 8'd64) : '0;
  end : _p0

  //--------------------------------------
  // p1: how far the level steps; the first two sums
  //--------------------------------------
  logic     [6:0] rate_p1;
  logic           nonzero_p1;  // the register's rate is not 0
  eg_slot_t       cur_p1;
  logic           restart_p1;
  logic           kon_p1;
  logic     [3:0] sl_p1;
  logic     [5:0] ksl_base_p1;
  logic     [1:0] ksl_p1;
  logic     [5:0] tl_p1;
  logic           am_p1;

  always_ff @(posedge clk) begin : _p1
    if (ce == 1'b1) begin
      rate_p1     <= rate;
      nonzero_p1  <= (reg_rate != '0);
      cur_p1      <= cur;
      restart_p1  <= restart;
      kon_p1      <= kon;
      sl_p1       <= regs.sl;
      ksl_base_p1 <= ksl_base;
      ksl_p1      <= regs.ksl;
      tl_p1       <= regs.tl;
      am_p1       <= regs.am;
    end
  end : _p1

  logic [3:0] rate_hi;  // how often: 0 never .. 15 every sample, 8 steps
  logic [1:0] rate_lo;  // the fine part
  logic [4:0] eg_shift;
  logic [2:0] fast;  // a fast rate's step: 0..4
  logic [1:0] shift;  // the step: 0 none, else 2^(shift-1)
  logic [4:0] sl;  // the sustain level, in the level's top 5 bits
  logic [7:0] ksl_add;  // KSL, scaled: 0..224
  logic [9:0] att_a;  // level + TL x 4
  logic [7:0] att_b;  // KSL + tremolo: 0..250

  always_comb begin : _p1_shift
    rate_hi  = (rate_p1[6] == 1'b1) ? 4'hf : rate_p1[5:2];
    rate_lo  = rate_p1[1:0];
    eg_shift = 5'(rate_hi) + 5'(eg_add);
    fast     = 3'(rate_hi[1:0]) + 3'(inc_step(rate_lo, eg_lo));
    shift    = '0;
    if (nonzero_p1 == 1'b1) begin
      if (rate_hi < 4'd12) begin  // slow: a step on some odd samples
        if (eg_state == 1'b1) begin
          unique case (eg_shift)
            5'd12:   shift = 2'd1;
            5'd13:   shift = {1'b0, rate_lo[1]};
            5'd14:   shift = {1'b0, rate_lo[0]};
            default: shift = '0;
          endcase
        end
      end
      else if (fast[2] == 1'b1) begin  // 4 and up: 3
        shift = 2'd3;
      end
      else if (fast == '0) begin
        shift = {1'b0, eg_state};
      end
      else begin
        shift = fast[1:0];
      end
    end

    sl = (sl_p1 == 4'hf) ? 5'h1f : 5'(sl_p1);  // SL 15 is 93 dB, not 45

    // KSL 1, 2, 3: 1.5, 3, 6 dB an octave. Nuked: >> 1, >> 2, >> 0 of x 4
    unique case (ksl_p1)
      2'd0:    ksl_add = '0;
      2'd1:    ksl_add = 8'({ksl_base_p1, 1'b0});
      2'd2:    ksl_add = 8'(ksl_base_p1);
      2'd3:    ksl_add = {ksl_base_p1, 2'b00};
      default: ksl_add = '0;
    endcase
    att_a = 10'(cur_p1.level) + 10'({tl_p1, 2'b00});
    att_b = ksl_add + ((am_p1 == 1'b1) ? 8'(trem) : '0);
  end : _p1_shift

  //--------------------------------------
  // p2: the new phase and level; the sum
  //--------------------------------------
  logic     [1:0] shift_p2;
  logic           rate15_p2;  // the fastest rate: an attack jumps to 0
  eg_slot_t       cur_p2;
  logic           restart_p2;
  logic           kon_p2;
  logic           sl_hit_p2;  // the decay reached the sustain level
  logic     [9:0] att_a_p2;
  logic     [7:0] att_b_p2;

  always_ff @(posedge clk) begin : _p2
    if (ce == 1'b1) begin
      shift_p2   <= shift;
      rate15_p2  <= (rate_hi == 4'hf);
      cur_p2     <= cur_p1;
      restart_p2 <= restart_p1;
      kon_p2     <= kon_p1;
      sl_hit_p2  <= (cur_p1.level[LEVEL_W-1-:5] == sl);
      att_a_p2   <= att_a;
      att_b_p2   <= att_b;
    end
  end : _p2

  logic                    off;  // nearly silent: 0x1f8 and up
  logic signed [LEVEL_W:0] neg;  // -(level + 1)
  level_t                  base;
  level_t                  inc;

  always_comb begin : _p2_level
    off  = &cur_p2.level[LEVEL_W-1:3];
    neg  = ~$signed({1'b0, cur_p2.level});
    base = cur_p2.level;
    if ((restart_p2 == 1'b1) && (rate15_p2 == 1'b1)) begin  // an instant attack
      base = '0;
    end
    if ((cur_p2.gen != EG_ATTACK) && (restart_p2 == 1'b0) && (off == 1'b1)) begin
      base = '1;  // nearly silent is silent
    end

    nxt.gen = cur_p2.gen;
    inc     = '0;
    unique case (cur_p2.gen)
      EG_ATTACK: begin  // down by a part of the distance to 0: a curve
        if (cur_p2.level == '0) begin
          nxt.gen = EG_DECAY;
        end
        else if ((kon_p2 == 1'b1) && (shift_p2 != '0) && (rate15_p2 == 1'b0)) begin
          inc = level_t'(neg >>> (3'd4 - 3'(shift_p2)));
        end
      end
      EG_DECAY: begin
        if (sl_hit_p2 == 1'b1) begin
          nxt.gen = EG_SUSTAIN;
        end
        else if ((off == 1'b0) && (restart_p2 == 1'b0) && (shift_p2 != '0)) begin
          inc = level_t'(1 << (shift_p2 - 1'b1));  // up: a straight line in dB
        end
      end
      EG_SUSTAIN, EG_RELEASE: begin
        if ((off == 1'b0) && (restart_p2 == 1'b0) && (shift_p2 != '0)) begin
          inc = level_t'(1 << (shift_p2 - 1'b1));
        end
      end
      default: begin
      end
    endcase
    if (restart_p2 == 1'b1) begin
      nxt.gen = EG_ATTACK;
    end
    if (kon_p2 == 1'b0) begin
      nxt.gen = EG_RELEASE;
    end
    nxt.level = base + inc;
  end : _p2_level

  always_ff @(posedge clk) begin : _ram_write
    if (ce == 1'b1) begin
      if (st[2].en == 1'b1) begin
        eg_ram[st[2].op] <= nxt;
      end
    end
  end : _ram_write

  assign pg_reset_p2 = restart_p2;

  //--------------------------------------
  // p3: the attenuation
  //--------------------------------------
  always_ff @(posedge clk) begin : _p3
    if (ce == 1'b1) begin
      env_p3 <= env_t'(att_a_p2) + env_t'(att_b_p2);
    end
  end : _p3

endmodule : opl3_env
