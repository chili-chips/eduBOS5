// SPDX-FileCopyrightText: 2014-2026 Greg Taylor <gtaylor@sonic.net>
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: LGPL-3.0-or-later

//==========================================================================
// Description:
//   Lab 19, part 12: the smallest OPL3's sweep. Part 11's math, a byte a
//   clock, on one 8-bit adder:
//
//     A side: TMP or MIX, two 16-byte LUT RAMs; or 0; or the vibrato
//     B side: the byte bus: the block RAM, the DSP's product bytes, the
//             operator's fields, the table ROM; inverted to subtract
//     the sum: back to TMP or MIX, to the block RAM, to the DSP's A
//
//   The step table (opl3b_pkg's UCODE, in block RAM) runs each slot's 51
//   steps. Narrow sums of register fields stay where part 11 had them:
//   the rate, KSL's base, the timers. A small adder there costs less than
//   another input on the byte bus.
//
//   The DSP is the one shifter: x >> s is (x x 2^(k - s)) >> k. Its B side
//   is a power of two, or the multiple for the phase step:
//     the phase step  f x MULT x 2 << (block + 5), bytes 1..3: acc << 7
//     the feedback    (y1 + y2) x 2^(FB + 7), bytes 2, 3
//     the attack      level x 8 x 2^(shift + 1), bytes 1, 2
//     the exponent    exp x 2 x 2^(16 - att [11:8]), bytes 2, 3
//
//   Derived from opl3_fpga's operator.sv, phase_generator.sv,
//   envelope_generator.sv, calc_rhythm_phase.sv and channels.sv (Greg
//   Taylor), by way of part 11's opl3s_op and opl3s_mix.
//==========================================================================

module opl3b_core
  import opl3_regs_pkg::*;
  import opl3b_pkg::*;
(
    input  logic               clk,        //i
    input  logic               srst_n,     //i
    input  logic               start,      //i the log is in: the sweep starts
    input  logic               parity,     //i the frame's: which output word is this sample's
    input  rhythm_regs_t       bd,         //i BD: depths, rhythm, the drums' keys
    input  logic         [5:0] conn,       //i 104: 4-op pairs

    output logic               op_bank,    //o the operator at hand
    output logic         [3:0] op_ch,      //o its channel
    input  logic               kon_ch,     //i the channel's key
    input  logic               nts_ch,     //i the NTS it took

    output logic               mem_re,     //o the block RAM: registers and state
    output mem_addr_t          mem_raddr,  //o
    input  logic         [7:0] mem_rdata,  //i a clock later
    output logic               mem_we,     //o
    output mem_addr_t          mem_waddr,  //o
    output logic         [7:0] mem_wdata,  //o

    output opl3_out_t          out         //o A, B, C, D: after the tail
);

  localparam int B_W        = 17;    // B < 2^17: MULT x 2 << (block + 5) is 30 << 12 at most
  localparam int VIB_W      = 13;    // samples: 8 vibrato steps of 1024
  localparam int EG_TIMER_W = 13;
  localparam int TREM_STEPS = 210;   // the tremolo's triangle
  localparam int ROM_N      = 1024;
  localparam int NOISE_W    = 23;

  typedef logic [7:0] byte_t;

  //--------------------------------------
  // Tables and helpers: part 11's
  //--------------------------------------
  // MULT, times 2: 1/2, 1, 2, 3 .. 10, 10, 12, 12, 15, 15
  function automatic logic [4:0] mult_x2(input logic [3:0] mult);
    unique case (mult)
      4'h0:       return 5'd1;
      4'hb:       return 5'd20;
      4'hd:       return 5'd24;
      4'he, 4'hf: return 5'd30;
      default:    return {mult, 1'b0};
    endcase
  endfunction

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

  // Fast rates: an extra step on some samples. Nuked's eg_incstep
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

  // Where the modulation comes from (part 6's opl3_operator)
  function automatic mod_src_e mod_src(
      input logic [4:0] num,
      input logic       cnt,
      input logic       cnt2,
      input logic       is_pair4,
      input logic       is_drum
  );
    if ((is_drum == 1'b1) && ((num == OP_HH) || (num == OP_TOM) || (num == OP_SD) ||
                            (num == OP_TC))) begin
      return MOD_NONE;
    end
    if ((is_pair4 == 1'b1) && (num < 5'd9)) begin  // operator 3
      return ((~cnt & cnt2) == 1'b1) ? MOD_NONE : MOD_PREV;
    end
    if (is_pair4 == 1'b1) begin  // operator 4
      return ((cnt & cnt2) == 1'b1) ? MOD_NONE : MOD_PREV;
    end
    if (op_is_first(num) == 1'b1) begin
      return MOD_FB;
    end
    return (cnt == 1'b1) ? MOD_NONE : MOD_PREV;
  endfunction

  // The mix's weights (part 7's opl3_mix): how often, and where
  function automatic mix_wt_t weights(input op_id_t op, input logic c1,  // X's CNT
                                      input ch_out_t c0,  // Y's routing, CNT
                                      input logic ryt, input logic [5:0] pairs);
    logic [3:0] ch;
    logic       first;
    logic [2:0] pair;
    logic       once;
    logic       twice;

    ch    = op_channel(op.num);
    first = op_is_first(op.num);
    pair  = (op.bank == 1'b1) ? 3'd3 + 3'(ch % 4'd3) : 3'(ch % 4'd3);
    once  = 1'b0;
    twice = 1'b0;
    if ((ryt == 1'b1) && (op.bank == 1'b0) && (ch >= 4'd6)) begin
      twice = (op.num != OP_BD1);  // the drums
    end
    else if ((ch < 4'd6) && (pairs[pair] == 1'b1)) begin
      // four operators 1..4: 1, 2 in channel c; 3, 4 in c + 3
      unique case ({
        ch >= 4'd3, ~first
      })
        2'b00:   once = c1;  // 1
        2'b01:   once = ~c1 & c0.cnt;  // 2
        2'b10:   once = c1 & c0.cnt;  // 3
        default: once = 1'b1;  // 4
      endcase
    end
    else begin
      once = ~first | c0.cnt;  // 2-op
    end
    return '{on: {c0.chd, c0.chc, c0.chb, c0.cha} & {OUTS{once | twice}}, twice: twice};
  endfunction

  //--------------------------------------
  // The fetch: the step table's address, two clocks ahead of the step
  //--------------------------------------
  logic             f_act;
  logic [      5:0] f_slot;  // 0..35 the operators, 36 the tail
  logic [      5:0] f_step;
  logic             f_tail;
  logic             f_last;  // the slot's last step
  logic             f_own;  // a tail step of its own, past the mix
  logic [UC_AW-1:0] pc;

  assign f_tail = (f_slot == 6'(SLOTS));
  assign f_last = (f_step == ((f_tail == 1'b1) ? 6'(TAIL_STEPS - 1) : 6'(SLOT_STEPS - 1)));
  // the tail: the slot's mix (steps 0..11; its reads are harmless), then its own steps
  assign f_own = f_tail & (f_step >= 6'(UC_MIX));
  assign pc     = (f_act == 1'b0) ? UC_IDLE
                : (f_own == 1'b1) ? UC_AW'(f_step + 6'(UC_TAIL - UC_MIX))
                : UC_AW'(f_step);

  always_ff @(negedge srst_n or posedge clk) begin : _fetch
    if (srst_n == 1'b0) begin
      f_act  <= 1'b0;
      f_slot <= '0;
      f_step <= '0;
    end
    else if (start == 1'b1) begin
      f_act  <= 1'b1;
      f_slot <= '0;
      f_step <= '0;
    end
    else if (f_act == 1'b1) begin
      f_step <= (f_last == 1'b1) ? '0 : f_step + 1'b1;
      if (f_last == 1'b1) begin
        f_slot <= f_slot + 1'b1;
        f_act  <= ~f_tail;
      end
    end
  end : _fetch

  // The step table: 64 words, in LUTs (64 deep: not a block RAM's job);
  // then a register: the step's word. Both tools would take a block:
  // syn_romstyle for Gowin EDA (not on a struct array), rom_style for Yosys
  (* rom_style = "logic" *)
  logic [$bits(uc_t)-1:0] uc_rom[UC_N]  /* synthesis syn_romstyle = "distributed_rom" */;
  uc_t uc_r;  // the next step's
  uc_t uc;  // this step's

  initial begin
    for (int i = 0; i < UC_N; i++) begin
      uc_rom[i] = UCODE[i];
    end
  end

  always_ff @(posedge clk) begin : _uc_rom
    uc_r <= uc_t'(uc_rom[pc]);
  end : _uc_rom

  always_ff @(negedge srst_n or posedge clk) begin : _uc
    if (srst_n == 1'b0) begin
      uc <= UC_NOP;
    end
    else begin
      uc <= uc_r;
    end
  end : _uc

  //--------------------------------------
  // The operator of the slot: from the fetch's slot, two clocks later
  //--------------------------------------
  typedef struct packed {
    logic       en;     // [36]   slots 0..35; not the tail
    op_id_t     op;     // [35:30]
    slot_t      slot;   // [29:24]
    logic [4:0] off;    // [23:19] its register offset
    logic [4:0] m3;     // [18:14] the operator 3 slots before: FM
    logic [3:0] ch;     // [13:10] its channel
    logic [3:0] x;      // [9:6]  where its note comes from
    logic [3:0] y;      // [5:2]  whose C0 routes it
    logic       pair4;  // [1]    in a 4-op pair's second channel
    logic       drums;  // [0]    rhythm mode, bank 0
  } info_t;

  function automatic info_t info_of(input logic [5:0] s, input logic [5:0] pairs, input logic ryt);
    info_t       i;
    logic  [2:0] pair;
    logic        in_pair;

    i.en    = (s < 6'(SLOTS));
    i.op    = slot_op((i.en == 1'b1) ? slot_t'(s) : '0);  // the tail: slot 0's, a real one
    i.slot  = slot_t'(s);
    i.off   = op_offset(i.op.num);
    i.m3    = i.op.num - 5'd3;
    i.ch    = op_channel(i.op.num);
    pair    = (i.op.bank == 1'b1) ? 3'd3 + 3'(i.ch % 4'd3) : 3'(i.ch % 4'd3);
    in_pair = (i.ch < 4'd6) & pairs[pair];
    i.pair4 = in_pair & (i.ch >= 4'd3);
    i.x     = (in_pair == 1'b1) ? i.ch % 4'd3 : i.ch;
    i.y     = (in_pair == 1'b1) ? i.ch % 4'd3 + 4'd3 : i.ch;
    i.drums = ryt & (i.op.bank == 1'b0);
    return i;
  endfunction

  info_t info1;
  info_t info;

  always_ff @(negedge srst_n or posedge clk) begin : _info
    if (srst_n == 1'b0) begin
      info1 <= '0;
      info  <= '0;
    end
    else begin
      info1 <= info_of(f_slot, conn, bd.ryt);
      info  <= info1;
    end
  end : _info

  assign op_bank = info.op.bank;
  assign op_ch   = info.ch;

  //--------------------------------------
  // The block RAM: a byte a read, a byte a write
  //--------------------------------------
  // a register's address: its number, the operator's offset or a channel
  function automatic logic [7:0] reg_of(
      input rd_e        rd,
      input logic [3:0] x,
      input logic [3:0] y,
      input logic [4:0] off
  );
    unique case (rd)
      RD_A0X:  return {4'ha, x};
      RD_B0X:  return {4'hb, x};
      RD_C0X:  return {4'hc, x};
      RD_C0Y:  return {4'hc, y};
      RD_R20:  return 8'h20 | 8'(off);
      RD_R40:  return 8'h40 | 8'(off);
      RD_R60:  return 8'h60 | 8'(off);
      RD_R80:  return 8'h80 | 8'(off);
      RD_E0:   return 8'he0 | 8'(off);
      default: return 8'h00;
    endcase
  endfunction

  // the output words: this sample's at the frame's parity, the last at the other
  function automatic logic [3:0] y_byte(input logic q, input logic hi);
    return {SB_Y[3:2], q, hi};
  endfunction

  always_comb begin : _mem_read
    logic       st;  // a state byte
    logic [4:0] num;
    logic [3:0] sb;

    st  = 1'b1;
    num = info.op.num;
    sb  = SB_LVL0;
    unique case (uc.rd)
      RD_LVL0: sb = SB_LVL0;
      RD_LVL1: sb = SB_LVL1;
      RD_ACC0: sb = SB_ACC0;
      RD_ACC1: sb = SB_ACC1;
      RD_ACC2: sb = SB_ACC2;
      RD_ACC3: sb = SB_ACC3;
      RD_YO0:  sb = y_byte(~parity, 1'b0);
      RD_YO1:  sb = y_byte(~parity, 1'b1);
      RD_YC0:  sb = y_byte(parity, 1'b0);
      RD_YC1:  sb = y_byte(parity, 1'b1);
      RD_YP0: begin
        num = info.m3;
        sb  = y_byte(parity, 1'b0);
      end
      RD_YP1: begin
        num = info.m3;
        sb  = y_byte(parity, 1'b1);
      end
      default: st = 1'b0;
    endcase
    mem_re = (uc.rd != RD_NONE);
    mem_raddr = (st == 1'b1) ? {1'b1, info.op.bank, num, sb} :
        {2'b00, info.op.bank, reg_of(uc.rd, info.x, info.y, info.off)};
  end : _mem_read

  // a register's byte, or a state byte, into its flops
  rd_e         rd_q;  // the read a clock ago: its byte is here
  r20_t        r20;
  r40_t        r40;
  r60_t        r60;
  r80_t        r80;
  wave_e       ws;
  byte_t       a0;
  kon_reg_t    b0;
  ch_out_reg_t c0x;
  ch_out_reg_t c0y;
  level_t      lvl;
  eg_gen_e     gen;
  phase_t      ph;  // the phase, acc [18:9]

  always_ff @(negedge srst_n or posedge clk) begin : _loads
    if (srst_n == 1'b0) begin
      rd_q <= RD_NONE;
      r20  <= '0;
      r40  <= '0;
      r60  <= '0;
      r80  <= '0;
      ws   <= WS_SINE;
      a0   <= '0;
      b0   <= '0;
      c0x  <= '0;
      c0y  <= '0;
      lvl  <= '0;
      gen  <= EG_ATTACK;
      ph   <= '0;
    end
    else begin
      rd_q <= uc.rd;
      unique case (rd_q)
        RD_A0X:  a0 <= mem_rdata;
        RD_B0X:  b0 <= kon_reg_t'(mem_rdata);
        RD_C0X:  c0x <= ch_out_reg_t'(mem_rdata);
        RD_C0Y:  c0y <= ch_out_reg_t'(mem_rdata);
        RD_R20:  r20 <= r20_t'(mem_rdata);
        RD_R40:  r40 <= r40_t'(mem_rdata);
        RD_R60:  r60 <= r60_t'(mem_rdata);
        RD_R80:  r80 <= r80_t'(mem_rdata);
        RD_E0:   ws <= wave_e'(mem_rdata[2:0]);
        RD_LVL0: lvl[7:0] <= mem_rdata;
        RD_LVL1: begin
          gen    <= eg_gen_e'(mem_rdata[7:6]);
          lvl[8] <= mem_rdata[0];
        end
        RD_ACC2: ph[7:0] <= mem_rdata;
        RD_ACC3: ph[9:8] <= mem_rdata[1:0];
        default: begin
        end
      endcase
    end
  end : _loads

  //--------------------------------------
  // The chip's timers: the vibrato, the envelope's pace, the tremolo.
  // Each moves on once a sample, in the tail
  //--------------------------------------
  logic                  sweep_last;
  logic                  trem_load;  // a clock later: the tremolo's new value
  logic [     VIB_W-1:0] samples;
  logic [EG_TIMER_W-1:0] eg_timer;  // counts every other sample
  logic                  eg_state;  // odd samples: the slow rates step only now
  logic [           3:0] eg_add;  // the timer's lowest set bit, plus 1
  logic [           1:0] eg_lo;  // its low 2 bits, for fast rates
  logic [           7:0] trem_pos;  // 0..209
  logic [           6:0] trem_tri;  // 0..105
  logic [           4:0] trem;  // the tremolo's attenuation: 0..26

  assign sweep_last = (uc.sp == SP_TICK);
  assign trem_tri = (trem_pos < 8'(TREM_STEPS / 2)) ? 7'(trem_pos) : 7'(8'(TREM_STEPS) - trem_pos);

  always_ff @(negedge srst_n or posedge clk) begin : _timers
    if (srst_n == 1'b0) begin
      trem_load <= 1'b0;
      samples   <= '0;
      eg_timer  <= '0;
      eg_state  <= 1'b0;
      eg_add    <= '0;
      eg_lo     <= '0;
      trem_pos  <= '0;
      trem      <= '0;
    end
    else begin
      trem_load <= sweep_last;
      if (sweep_last == 1'b1) begin
        samples <= samples + 1'b1;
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
      end
      if (trem_load == 1'b1) begin  // DAM: 4.8 dB (>> 2) or 1 dB (>> 4)
        trem <= (bd.dam == 1'b1) ? 5'(trem_tri >> 2) : 5'(trem_tri >> 4);
      end
    end
  end : _timers

  //--------------------------------------
  // The operator's fields, in three stages of flops: they settle while
  // the mix runs, and hold for the slot
  //--------------------------------------
  note_t note;

  assign note = '{fnum: {b0.fnum_hi, a0}, block: b0.block};

  // Stage 1: the key, the rate, KSL's base, the vibrato, the routing
  logic          drum_key;
  logic          kon;
  logic          restart;  // a key-on while released: the attack starts again
  logic    [3:0] reg_rate;
  logic    [6:0] rate;
  logic    [5:0] ksl_base;
  logic    [2:0] vib;
  logic          vneg;  // the vibrato's sign: subtract
  ch_out_t       y_route;

  always_comb begin : _drum_key
    unique case (info.op.num)
      OP_BD1, OP_BD2: drum_key = bd.bd;
      OP_HH:          drum_key = bd.hh;
      OP_TOM:         drum_key = bd.tom;
      OP_SD:          drum_key = bd.sd;
      OP_TC:          drum_key = bd.tc;
      default:        drum_key = 1'b0;
    endcase
  end : _drum_key

  // the drums key on with the channel's own key, as on the chip. A flop:
  // the key file's multiplexer is a clock of its own
  always_ff @(negedge srst_n or posedge clk) begin : _kon
    if (srst_n == 1'b0) begin
      kon <= 1'b0;
    end
    else begin
      kon <= kon_ch | (info.drums & drum_key);
    end
  end : _kon

  always_comb begin : _s1_env
    logic [3:0] ksv;  // the note: block and one F-number bit
    logic [3:0] ks;  // its part of the rate: all of it with KSR, else / 4
    logic [7:0] ksl_sum;

    restart  = kon & (gen == EG_RELEASE);
    reg_rate = r80.rr;
    if (restart == 1'b1) begin
      reg_rate = r60.ar;
    end
    else begin
      unique case (gen)
        EG_ATTACK:  reg_rate = r60.ar;
        EG_DECAY:   reg_rate = r60.dr;
        EG_SUSTAIN: reg_rate = (r20.egt == 1'b1) ? '0 : r80.rr;  // EGT holds it
        EG_RELEASE: reg_rate = r80.rr;
        default:    reg_rate = r80.rr;
      endcase
    end

    // NTS picks the F-number bit that splits the octave
    ksv      = {note.block, (nts_ch == 1'b1) ? note.fnum[8] : note.fnum[9]};
    ks       = (r20.ksr == 1'b1) ? ksv : ksv >> 2;
    rate     = 7'(ks) + 7'({reg_rate, 2'b00});

    ksl_sum  = 8'(ksl_rom(note.fnum[FNUM_W-1-:4])) + 8'({note.block, 3'b000});
    ksl_base = (ksl_sum > 8'd64) ? 6'(ksl_sum - 8'd64) : '0;
  end : _s1_env

  // The vibrato: a triangle of 8 steps, one every 1024 samples
  always_comb begin : _s1_vib
    logic [2:0] vib_pos;  // 0, +1/2, +1, +1/2, 0, -1/2, -1, -1/2

    vib_pos = samples[VIB_W-1-:3];
    vib     = note.fnum[FNUM_W-1-:3];
    if (vib_pos[1:0] == 2'd0) begin
      vib = '0;
    end
    else if (vib_pos[0] == 1'b1) begin  // the slopes: half
      vib = vib >> 1;
    end
    if (bd.dvb == 1'b0) begin  // 7 cents, not 14
      vib = vib >> 1;
    end
    vneg = vib_pos[2];
    if (r20.vib == 1'b0) begin
      vib  = '0;
      vneg = 1'b0;
    end
  end : _s1_vib

  assign y_route = '{chd: c0y.chd, chc: c0y.chc, chb: c0y.chb, cha: c0y.cha, cnt: c0y.cnt};

  logic           kon_q;
  logic           restart_q;
  logic           rate_nz_q;  // the register's rate is not 0
  logic     [6:0] rate_q;
  logic     [5:0] ksl_base_q;
  logic     [2:0] vib_q;
  logic           vneg_q;
  mod_src_e       mod_q;
  mix_wt_t        wt_q;
  logic           sl_hit_q;  // the decay reached the sustain level

  always_ff @(negedge srst_n or posedge clk) begin : _s1
    if (srst_n == 1'b0) begin
      kon_q      <= 1'b0;
      restart_q  <= 1'b0;
      rate_nz_q  <= 1'b0;
      rate_q     <= '0;
      ksl_base_q <= '0;
      vib_q      <= '0;
      vneg_q     <= 1'b0;
      mod_q      <= MOD_NONE;
      wt_q       <= '0;
      sl_hit_q   <= 1'b0;
    end
    else begin
      kon_q      <= kon;
      restart_q  <= restart;
      rate_nz_q  <= (reg_rate != '0);
      rate_q     <= rate;
      ksl_base_q <= ksl_base;
      vib_q      <= vib;
      vneg_q     <= vneg;
      mod_q      <= mod_src(info.op.num, c0x.cnt, c0y.cnt, info.pair4, info.drums);
      wt_q       <= weights(info.op, c0x.cnt, y_route, bd.ryt, conn);
      // SL 15 is 93 dB, not 45
      sl_hit_q   <= (lvl[LEVEL_W-1-:5] == ((r80.sl == 4'hf) ? 5'h1f : 5'(r80.sl)));
    end
  end : _s1

  // Stage 2: the envelope's step this sample; KSL
  logic [1:0] shift;  // 0 none, else 2^(shift-1)
  logic [7:0] ksl_add;  // KSL, scaled: 0..224

  always_comb begin : _s2_env
    logic [3:0] rate_hi;  // how often: 0 never .. 15 every sample
    logic [1:0] rate_lo;
    logic [4:0] eg_shift;
    logic [2:0] fast;  // a fast rate's step: 0..4

    rate_hi  = (rate_q[6] == 1'b1) ? 4'hf : rate_q[5:2];
    rate_lo  = rate_q[1:0];
    eg_shift = 5'(rate_hi) + 5'(eg_add);
    fast     = 3'(rate_hi[1:0]) + 3'(inc_step(rate_lo, eg_lo));
    shift    = '0;
    if (rate_nz_q == 1'b1) begin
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

    // KSL 1, 2, 3: 1.5, 3, 6 dB an octave. Nuked: >> 1, >> 2, >> 0 of x 4
    unique case (r40.ksl)
      2'd0:    ksl_add = '0;
      2'd1:    ksl_add = 8'({ksl_base_q, 1'b0});
      2'd2:    ksl_add = 8'(ksl_base_q);
      2'd3:    ksl_add = {ksl_base_q, 2'b00};
      default: ksl_add = '0;
    endcase
  end : _s2_env

  logic [1:0] shift_q;
  logic       rate15_q;  // the fastest rate: an attack jumps to 0
  logic [7:0] ksl_add_q;

  always_ff @(negedge srst_n or posedge clk) begin : _s2
    if (srst_n == 1'b0) begin
      shift_q   <= '0;
      rate15_q  <= 1'b0;
      ksl_add_q <= '0;
    end
    else begin
      shift_q   <= shift;
      rate15_q  <= rate_q[6] | (rate_q[5:2] == 4'hf);
      ksl_add_q <= ksl_add;
    end
  end : _s2

  // Stage 3: the envelope's new level, as part 11's: base + inc. Base is
  // the level, 0 (an instant attack) or 511 (nearly silent is silent).
  // The adder takes base on A, inc on B
  typedef struct packed {
    logic    a_off;    // [6]   base is not the level: 0 or 511
    logic    max;      // [5]   base is 511
    logic    attack;   // [4]   inc = -(level >> (4 - shift)) - 1, from the DSP
    logic    decay;    // [3]   inc = 1 << (shift - 1)
    logic    unused;   // [2]
    eg_gen_e gen_new;  // [1:0]
  } env_ctl_t;

  env_ctl_t env;
  env_ctl_t env_q;
  byte_t    decay_q;  // the decay's step

  always_comb begin : _s3_env
    logic off;  // nearly silent: 0x1f8 and up
    logic zero;
    logic grow;  // a decay, sustain or release may grow

    off         = &lvl[LEVEL_W-1:3];
    zero        = restart_q & rate15_q;
    grow        = ~off & ~restart_q & (shift_q != '0);

    env         = '0;
    env.max     = (gen != EG_ATTACK) & ~restart_q & off;
    env.a_off   = zero | env.max;
    env.gen_new = gen;
    unique case (gen)
      EG_ATTACK: begin  // down by a part of the distance to 0: a curve
        if (lvl == '0) begin
          env.gen_new = EG_DECAY;
        end
        else begin
          env.attack = kon_q & (shift_q != '0) & ~rate15_q;
        end
      end
      EG_DECAY: begin
        if (sl_hit_q == 1'b1) begin
          env.gen_new = EG_SUSTAIN;
        end
        else begin
          env.decay = grow;  // up: a straight line in dB
        end
      end
      EG_SUSTAIN, EG_RELEASE: begin
        env.decay = grow;
      end
      default: begin
      end
    endcase
    if (restart_q == 1'b1) begin
      env.gen_new = EG_ATTACK;
    end
    if (kon_q == 1'b0) begin
      env.gen_new = EG_RELEASE;
    end
  end : _s3_env

  always_ff @(negedge srst_n or posedge clk) begin : _s3
    if (srst_n == 1'b0) begin
      env_q   <= '0;
      decay_q <= '0;
    end
    else begin
      env_q   <= env;
      decay_q <= byte_t'(1) << (shift_q - 1'b1);
    end
  end : _s3

  //--------------------------------------
  // The drums' phases (part 6's opl3_rhythm). The noise moves every slot
  //--------------------------------------
  typedef struct packed {
    logic b8;  // [3]   the snare's
    logic b7;  // [2]
    logic b3;  // [1]
    logic b2;  // [0]
  } hh_bits_t;

  typedef struct packed {
    logic b5;  // [1]
    logic b3;  // [0]
  } tc_bits_t;

  logic     [NOISE_W-1:0] noise;
  hh_bits_t               hh_kept;
  tc_bits_t               tc_kept;
  hh_bits_t               hh;
  tc_bits_t               tc;
  logic                   bank0;
  logic                   at_hh;
  logic                   at_tc;
  phase_t                 drum;  // the phase, or a drum's
  phase_t                 drum_q;

  assign bank0 = info.en & (info.op.bank == 1'b0);
  assign at_hh = bank0 & (info.op.num == OP_HH);
  assign at_tc = bank0 & (info.op.num == OP_TC);
  assign hh    = (at_hh == 1'b1)            ? hh_bits_t'({ph[8:7], ph[3:2]}) : hh_kept;
  assign tc    = ((at_tc & bd.ryt) == 1'b1) ? tc_bits_t'({ph[5], ph[3]})     : tc_kept;

  always_comb begin : _drum
    logic metal;  // the XOR of the two phases
    logic hiss;  // the noise's lowest bit

    metal = (hh.b2 ^ hh.b7) | (hh.b3 ^ tc.b5) | (tc.b3 ^ tc.b5);
    hiss  = noise[0];
    drum  = ph;
    if ((bank0 == 1'b1) && (bd.ryt == 1'b1)) begin
      unique case (info.op.num)
        OP_HH:   drum = {metal, ((metal ^ hiss) == 1'b1) ? 9'h0d0 : 9'h034};
        OP_SD:   drum = {hh.b8, hh.b8 ^ hiss, 8'h00};
        OP_TC:   drum = {metal, 9'h080};
        default: drum = ph;
      endcase
    end
  end : _drum

  //--------------------------------------
  // The decode: the next step's word, with the operator's choices, a
  // clock ahead. The byte bus's select comes from flops
  //--------------------------------------
  typedef struct packed {
    a_e         a;       // [18:17]
    b_e         b;       // [16:12]
    logic       inv;     // [11]
    logic       vib_hi;  // [10]   A_VIB: the high byte
    logic       tmp_we;  // [9]
    logic       mix_we;  // [8]
    logic [3:0] tmp_ra;  // [7:4]  TMP's read address
    logic [3:0] unused;  // [3:0]
  } ctl_t;

  // what the mix takes of the operator before: kept at its SP_OUT_LO
  mix_wt_t m_wt;
  logic    m_late_bd;  // after slot 14: B and D take the output a sample ago
  logic    m_late_ac;  // after slot 32: A and C
  logic    m_first;  // slot 0: the sums start from 0
  logic    m_valid;  // there is one
  logic    neg_q;  // the output's sign

  ctl_t    ctl_d;

  always_comb begin : _decode_d
    ctl_t c;
    out_e o;
    logic late;

    o        = OUT_A;
    late     = 1'b0;
    c        = '0;
    c.a      = uc_r.a;
    c.b      = uc_r.b;
    c.inv    = uc_r.inv;
    c.vib_hi = (uc_r.b == B_FN_HI);
    c.tmp_we = uc_r.we & (uc_r.a != A_MIX);
    c.mix_we = uc_r.we & (uc_r.a == A_MIX) & m_valid;
    c.tmp_ra = uc_r.ta;
    unique case (uc_r.sp)
      SP_ACC: begin  // a key-on: from 0
        if (restart_q == 1'b1) begin
          c.b = B_ZERO;
        end
      end
      SP_MOD: begin  // the table has the feedback's
        unique case (mod_q)
          MOD_FB:   c.b = uc_r.b;
          MOD_PREV: c.b = B_MEM;
          default:  c.b = B_ZERO;
        endcase
      end
      SP_LV: begin  // the table has the attack's
        if (env_q.a_off == 1'b1) begin
          c.a = A_ZERO;
        end
        if (env_q.attack == 1'b0) begin
          c.b   = ((env_q.decay & (uc_r.b == B_P1)) == 1'b1) ? B_DECAY : B_ZERO;
          c.inv = env_q.max;  // 511: 0 + 0xff, 0xff
        end
      end
      SP_OUT_LO, SP_OUT_HI: begin
        c.inv = neg_q;  // the negative half: all bits inverted, -1 at the quietest
      end
      SP_MIX: begin
        o        = out_e'(uc_r.ta[3:2]);
        late     = (o[0] == 1'b1) ? m_late_bd : m_late_ac;  // B, D: 1, 3
        c.tmp_ra = (late == 1'b1) ? T_LAST0 | 4'(uc_r.ta[0]) : T_OUT0 | 4'(uc_r.ta[0]);
        if (m_first == 1'b1) begin
          c.a = A_ZERO;
        end
        if (m_wt.on[o] == 1'b0) begin
          c.b = B_ZERO;
        end
        else if ((m_wt.twice == 1'b1) && (uc_r.b == B_TMP)) begin
          c.b = B_TMPX2;
        end
      end
      default: begin
      end
    endcase
    ctl_d = c;
  end : _decode_d

  ctl_t ctl;

  always_ff @(negedge srst_n or posedge clk) begin : _decode
    if (srst_n == 1'b0) begin
      ctl <= '0;
    end
    else begin
      ctl <= ctl_d;
    end
  end : _decode

  //--------------------------------------
  // TMP and MIX: 16 bytes each, LUT RAM. A read is a RAM address, not a
  // multiplexer
  //--------------------------------------
  byte_t tmp_rd;
  byte_t mix_rd;
  byte_t y;  // the adder's sum

  opl3b_lutram u_tmp (
      .clk   (clk),
      .we    (ctl.tmp_we),
      .waddr (uc.ta),
      .wdata (y),
      .raddr (ctl.tmp_ra),
      .rdata (tmp_rd)
  );

  opl3b_lutram u_mix (
      .clk   (clk),
      .we    (ctl.mix_we),
      .waddr (uc.ta),
      .wdata (y),
      .raddr (uc.ta),
      .rdata (mix_rd)
  );

  //--------------------------------------
  // The table ROM: the log-sine, the exponent, the log-saw (part 4's)
  //--------------------------------------
  typedef logic [$clog2(ROM_N)-1:0] rom_addr_t;

  localparam rom_addr_t AT_SINE = 10'd0;
  localparam rom_addr_t AT_EXP  = 10'd256;
  localparam rom_addr_t AT_SAW  = 10'd512;

  typedef struct packed {
    logic mute;  // [1]   this part of the turn is silent
    logic neg;   // [0]   this part is negative
  } shape_t;

  phase_t    phase_q;  // the phase with the modulation
  rom_addr_t wave_addr;
  shape_t    shape;

  // where the phase reads, by the waveform
  always_comb begin : _wave
    logic [7:0] quarter;  // the phase within its quarter wave
    logic [7:0] twice;  // at twice the pitch (WS_ALT, WS_CAMEL)
    logic [8:0] saw;  // within its half wave (WS_LOGSAW)

    quarter   = (phase_q[8] == 1'b1) ? ~phase_q[7:0] : phase_q[7:0];
    twice     = (phase_q[7] == 1'b1) ? {~phase_q[6:0], 1'b0} : {phase_q[6:0], 1'b0};
    saw       = (phase_q[9] == 1'b1) ? ~phase_q[8:0] : phase_q[8:0];
    shape     = '0;
    wave_addr = AT_SINE + rom_addr_t'(quarter);
    unique case (ws)
      WS_SINE: begin
        shape.neg = phase_q[9];
      end
      WS_HALF: begin
        shape.mute = phase_q[9];
      end
      WS_ABS: begin
      end
      WS_PULSE: begin  // each half: its first quarter only, never backwards
        shape.mute = phase_q[8];
        wave_addr  = AT_SINE + rom_addr_t'(phase_q[7:0]);
      end
      WS_ALT: begin  // a full sine in the first half
        shape.mute = phase_q[9];
        shape.neg  = (phase_q[9:8] == 2'b01);
        wave_addr  = AT_SINE + rom_addr_t'(twice);
      end
      WS_CAMEL: begin
        shape.mute = phase_q[9];
        wave_addr  = AT_SINE + rom_addr_t'(twice);
      end
      WS_SQUARE: begin  // full level: log-saw's first word, 0
        shape.neg = phase_q[9];
        wave_addr = AT_SAW;
      end
      WS_LOGSAW: begin  // the attenuation grows with the phase
        shape.neg = phase_q[9];
        wave_addr = AT_SAW + rom_addr_t'(saw);
      end
      default: begin
      end
    endcase
  end : _wave

  byte_t     att_lo_q;  // att [7:0]: the exponent's address
  rom_word_t rom_q;
  rom_word_t rom_q2;  // the BSRAM's output register: 2.3 ns of clock-to-out off the adder
  rom_word_t rom                                                                          [ROM_N];
  rom_addr_t rom_addr;

  initial begin
    `include "opl3-tables.INIT.vh"
  end

  assign rom_addr = (uc.rom == ROM_EXP) ? AT_EXP + rom_addr_t'(att_lo_q) : wave_addr;

  // rom_q holds its word until the next read: the exponent's is needed two steps
  always_ff @(posedge clk) begin : _rom
    if (uc.rom != ROM_NONE) begin
      rom_q <= rom[rom_addr];
    end
    rom_q2 <= rom_q;
  end : _rom

  //--------------------------------------
  // The DSP: A, a byte at a time; B, a power of two or the multiple
  //--------------------------------------
  logic signed [   17:0] a_q;
  logic        [B_W-1:0] b_q;
  logic signed [   35:0] prod_q;
  logic        [    3:0] sh_q;  // the exponent's shift: att [11:8]
  logic                  quiet_q;  // a mute, or a shift of 12 or more: 0

  // v << e: the multiple, or 1, at the shift each use needs
  function automatic logic [B_W-1:0] b_of(input ldb_e ldb);
    logic [4:0] v;
    logic [4:0] e;

    v = 5'd1;
    e = '0;
    unique case (ldb)
      LDB_STEP: begin  // f x MULT x 2 << block, and 2^5: acc << 7
        v = mult_x2(r20.mult);
        e = 5'(b0.block) + 5'd5;
      end
      LDB_FB: begin  // >>> (9 - FB): x 2^(FB + 7), then >> 16
        v = (c0x.fb == '0) ? 5'd0 : 5'd1;
        e = 5'(c0x.fb) + 5'd7;
      end
      LDB_ATTACK: begin  // >> (4 - shift): level x 8 x 2^(shift + 1), then >> 8
        e = 5'(shift_q) + 5'd1;
      end
      LDB_EXP: begin  // >> shift: x 2^(16 - shift), then >> 16
        v = (quiet_q == 1'b1) ? 5'd0 : 5'd1;
        e = 5'd16 - 5'(sh_q);
      end
      default: begin
      end
    endcase
    return B_W'(v) << e;
  endfunction

  always_ff @(negedge srst_n or posedge clk) begin : _dsp
    if (srst_n == 1'b0) begin
      a_q    <= '0;
      b_q    <= '0;
      prod_q <= '0;
    end
    else begin
      // block 0: part 6's (f << 0) >> 1 drops f's lowest bit
      if (uc.lda == LDA_LO) begin
        a_q[7:0] <= {y[7:1], y[0] & ~((uc.a == A_VIB) & (b0.block == '0))};
      end
      if (uc.lda == LDA_HI) begin
        a_q[17:8] <= {{2{y[7]}}, y};
      end
      if (uc.ldb != LDB_NONE) begin
        b_q <= b_of(uc.ldb);
      end
      prod_q <= a_q * $signed({1'b0, b_q});
    end
  end : _dsp

  //--------------------------------------
  // The adder: A + B + carry, a byte
  //--------------------------------------
  logic  prev7;  // the last TMP byte's top bit: a sign, or x 2's carry
  logic  carry_q;
  byte_t a_val;
  byte_t b_raw;
  logic  cin;
  byte_t y_q;

  always_comb begin : _a_side
    unique case (ctl.a)
      A_TMP:   a_val = tmp_rd;
      A_MIX:   a_val = mix_rd;
      A_VIB:   a_val = (ctl.vib_hi == 1'b1) ? {8{vneg_q}} : {5'd0, vib_q} ^ {8{vneg_q}};
      default: a_val = '0;
    endcase
  end : _a_side

  always_comb begin : _byte_bus
    unique case (ctl.b)
      B_MEM:     b_raw = mem_rdata;
      B_TMP:     b_raw = tmp_rd;
      B_TMPX2:   b_raw = {tmp_rd[6:0], prev7 & uc.ta[0]};
      B_SEXT:    b_raw = {8{prev7}};
      B_P0M:     b_raw = {prod_q[7], 7'd0};
      B_P1:      b_raw = prod_q[15:8];
      B_P2:      b_raw = prod_q[23:16];
      B_P3:      b_raw = prod_q[31:24];
      B_FN_LO:   b_raw = a0;
      B_FN_HI:   b_raw = {6'd0, b0.fnum_hi};
      B_PH_LO:   b_raw = drum_q[7:0];
      B_PH_HI:   b_raw = {6'd0, drum_q[9:8]};
      B_LVL8_LO: b_raw = {lvl[4:0], 3'd0};
      B_LVL8_HI: b_raw = {4'd0, lvl[8:5]};
      B_TL32_LO: b_raw = {r40.tl[2:0], 5'd0};
      B_TL32_HI: b_raw = {5'd0, r40.tl[5:3]};
      B_KSL8_LO: b_raw = {ksl_add_q[4:0], 3'd0};
      B_KSL8_HI: b_raw = {5'd0, ksl_add_q[7:5]};
      B_TREM8:   b_raw = (r20.am == 1'b1) ? {trem, 3'd0} : '0;
      B_ROM_LO:  b_raw = rom_q2[7:0];
      B_ROM_HI:  b_raw = {4'd0, rom_q2[11:8]};
      B_ROM2_LO: b_raw = {rom_q2[6:0], 1'b0};
      B_ROM2_HI: b_raw = {3'd0, rom_q2[11:7]};
      B_DECAY:   b_raw = decay_q;
      default:   b_raw = '0;
    endcase
  end : _byte_bus

  always_comb begin : _cin
    unique case (uc.cin)
      C_CARRY: cin = carry_q;
      C_VNEG:  cin = vneg_q;
      default: cin = 1'b0;
    endcase
  end : _cin

  logic cout;

  assign {cout, y} = 9'(a_val) + 9'(b_raw ^ {8{ctl.inv}}) + 9'(cin);

  always_ff @(negedge srst_n or posedge clk) begin : _adder
    if (srst_n == 1'b0) begin
      carry_q <= 1'b0;
      prev7   <= 1'b0;
      y_q     <= '0;
      drum_q  <= '0;
    end
    else begin
      carry_q <= cout;
      prev7   <= tmp_rd[7];
      y_q     <= y;
      drum_q  <= drum;
    end
  end : _adder

  //--------------------------------------
  // The state back to the block RAM: the step before's sum
  //--------------------------------------
  function automatic logic [3:0] wr_byte(input wr_e wr);
    unique case (wr)
      WR_LVL0: return SB_LVL0;
      WR_LVL1: return SB_LVL1;
      WR_ACC0: return SB_ACC0;
      WR_ACC1: return SB_ACC1;
      WR_ACC2: return SB_ACC2;
      WR_ACC3: return SB_ACC3;
      WR_Y0:   return y_byte(parity, 1'b0);
      WR_Y1:   return y_byte(parity, 1'b1);
      default: return SB_LVL0;
    endcase
  endfunction

  assign mem_we    = (uc.wr != WR_NONE);
  assign mem_waddr = {1'b1, info.op.bank, info.op.num, wr_byte(uc.wr)};
  assign mem_wdata = (uc.wr == WR_LVL1) ? {env_q.gen_new, y_q[5:0]} : y_q;

  //--------------------------------------
  // What a step keeps: the phase, att, the output's sign; the noise
  //--------------------------------------
  shape_t shape_q;

  always_ff @(negedge srst_n or posedge clk) begin : _keep
    if (srst_n == 1'b0) begin
      phase_q  <= '0;
      shape_q  <= '0;
      att_lo_q <= '0;
      sh_q     <= '0;
      quiet_q  <= 1'b0;
      neg_q    <= 1'b0;
      noise    <= NOISE_W'(1);
      hh_kept  <= '0;
      tc_kept  <= '0;
    end
    else begin
      if (uc.sp == SP_PH_LO) begin
        phase_q[7:0] <= y;
      end
      if (uc.sp == SP_PH_HI) begin  // a whole turn wraps: 10 bits
        phase_q[9:8] <= y[1:0];
        noise        <= {noise[14] ^ noise[0], noise[NOISE_W-1:1]};  // taps 14 and 0
        if (at_hh == 1'b1) begin
          hh_kept <= hh;
        end
        if ((at_tc & bd.ryt) == 1'b1) begin
          tc_kept <= tc;
        end
      end
      if (uc.rom == ROM_WAVE) begin
        shape_q <= shape;
      end
      if (uc.sp == SP_ATT_LO) begin
        att_lo_q <= y;
      end
      // Nuked adds 0x1000 for a mute, and clamps at 0x1fff: both a shift
      // of 12 or more, 0. att is 15 bits: y [6:0]
      if (uc.sp == SP_ATT_HI) begin
        sh_q    <= y[3:0];
        quiet_q <= shape_q.mute | (y[6:0] >= 7'd12);
        neg_q   <= shape_q.neg;
      end
    end
  end : _keep

  //--------------------------------------
  // The mix's view of this operator, kept for the next slot
  //--------------------------------------
  localparam slot_t SLOT_BD_LAST = slot_t'(14);
  localparam slot_t SLOT_AC_LAST = slot_t'(32);

  always_ff @(negedge srst_n or posedge clk) begin : _mix_keep
    if (srst_n == 1'b0) begin
      m_wt      <= '0;
      m_late_bd <= 1'b0;
      m_late_ac <= 1'b0;
      m_first   <= 1'b0;
      m_valid   <= 1'b0;
    end
    else if (start == 1'b1) begin
      m_valid <= 1'b0;
    end
    else if (uc.sp == SP_OUT_LO) begin
      m_wt      <= wt_q;
      m_late_bd <= (info.slot > SLOT_BD_LAST);
      m_late_ac <= (info.slot > SLOT_AC_LAST);
      m_first   <= (info.slot == '0);
      m_valid   <= info.en;
    end
  end : _mix_keep

  // the bench's tap: each operator's output, as part 7's out_p6
  logic  tap_en;
  slot_t tap_slot;
  wave_t tap_out;
  byte_t tap_lo;

  always_ff @(negedge srst_n or posedge clk) begin : _tap
    if (srst_n == 1'b0) begin
      tap_en   <= 1'b0;
      tap_slot <= '0;
      tap_out  <= '0;
      tap_lo   <= '0;
    end
    else begin
      tap_en <= (uc.sp == SP_OUT_HI);
      if (uc.sp == SP_OUT_LO) begin
        tap_lo <= y;
      end
      if (uc.sp == SP_OUT_HI) begin
        tap_slot <= info.slot;
        tap_out  <= wave_t'({y, tap_lo});
      end
    end
  end : _tap

  //--------------------------------------
  // The outputs: each sum, clamped to 16 bits. The top byte first: it
  // must be the sign of bit 15
  //--------------------------------------
  byte_t       t2_q;  // the sum's top byte
  logic        ovf_q;  // out of 16 bits
  logic        outs_q;  // the step before was SP_OUTS: its byte is y_q
  logic  [3:0] outs_at;  // its output and byte
  out_e        o_at;  // that step's output
  logic        over;  // the top byte is not bit 15's sign

  assign o_at = out_e'(outs_at[3:2]);
  assign over = (t2_q != {8{y_q[7]}});

  always_ff @(negedge srst_n or posedge clk) begin : _outs
    if (srst_n == 1'b0) begin
      outs_q  <= 1'b0;
      outs_at <= '0;
      t2_q    <= '0;
      ovf_q   <= 1'b0;
      out     <= '0;
    end
    else begin
      outs_q  <= (uc.sp == SP_OUTS);
      outs_at <= uc.ta;
      if (outs_q == 1'b1) begin
        unique case (outs_at[1:0])
          2'd2: t2_q <= y_q;
          2'd1: begin
            ovf_q           <= over;
            out[o_at][15:8] <= (over == 1'b0) ? y_q : (t2_q[7] == 1'b1) ? 8'h80 : 8'h7f;
          end
          default: begin
            out[o_at][7:0] <= (ovf_q == 1'b0) ? y_q : (t2_q[7] == 1'b1) ? 8'h00 : 8'hff;
          end
        endcase
      end
    end
  end : _outs

  // the bits no step takes
  logic unused_bits;

  assign unused_bits = ^{prod_q[35:32], prod_q[6:0], c0y.fb, c0x[7:4], b0.unused, b0.kon,
                         ctl.unused, env_q.unused, uc.b, uc.inv, uc.we, tap_en, tap_slot,
                         tap_out};

endmodule : opl3b_core
