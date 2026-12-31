// SPDX-FileCopyrightText: 2014-2026 Greg Taylor <gtaylor@sonic.net>
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: LGPL-3.0-or-later

//==========================================================================
// Description:
//   Lab 19, part 11: the small OPL3's operator. One datapath for all 36,
//   as part 6's, but folded: a slot is 4 steps, and each unit takes a
//   turn in each step. The math is part 6's, step for step.
//
//   An operator takes 3 slots, R, C and M, one slot apart from the next:
//     R  its reads: registers and state, a word a step; the first sums
//     C  the last sums, the tables, its output; the state written back
//     M  in the mix (opl3s_mix); its output kept for the feedback and
//        the mix's late side
//
//   Shared in time:
//   - one 15-bit adder: att = level x 8 + TL x 32 + KSL x 8 + tremolo x 8
//     + the log-sine, one term a step. Part 6 used four adders
//   - one table port: the log-sine, then the exponent
//   - the register RAM's port: 4 words a slot; the state RAM's: 3 reads,
//     3 writes
//   - a DSP block for the phase step: f x (MULT x 2 << block) / 4 is part
//     6's step, (f << block >> 1) x MULT x 2 >> 1, with no barrel shifter
//     for f. A block of 0 drops f's lowest bit first, as part 6's >> 1
//   - a second one shifts the feedback: x >>> s is (x * 2^(k - s)) >>> k
//
//   The step of each, by slot (R0..R3, then C0..C3):
//     R0  read: the operator's word (20..80), its state. Decode it
//     R1  read: channel X, the feedback outputs. Take the word, the state
//     R2  read: channel Y. Env rate, KSL; F-number, vibrato, MULT; the
//         feedback; att = level x 8 + TL x 32
//     R3  read: E0. Env step; f, the product; the modulation, the drums:
//         the phase; att + KSL; the mix's weights
//     C0  env level, new phase; att + tremolo; read the log-sine
//     C1  write the state; att + the log-sine
//     C2  read the exponent; read the output a sample ago
//     C3  the output: 2^-att, its sign
//   X is the channel the operator's note comes from, Y the one whose C0
//   routes it: both its own, but in a 4-op pair.
//
//   FM: an operator's R3 takes the output of the one 3 slots before it,
//   out two C3s ago (y_prev).
//
//   At 108 MHz with a step a clock, every path fits one step: no
//   multicycle constraint. The decode, the vibrato and the mix's term
//   wait in flops for that.
//
//   Derived from opl3_fpga's operator.sv, phase_generator.sv,
//   envelope_generator.sv and calc_rhythm_phase.sv (Greg Taylor), by way
//   of part 6's opl3_phase, opl3_env, opl3_rhythm, opl3_wave and
//   opl3_operator.
//==========================================================================

module opl3s_op
  import opl3_regs_pkg::*;
  import opl3_pkg::*;
(
    input  logic               clk,        //i
    input  logic               srst_n,     //i
    input  logic               ce,         //i clock enable
    input  step_t              ph,         //i the slot's step
    input  stage_t             st_r,       //i the operator at R
    input  stage_t             st_c,       //i at C
    input  stage_t             st_m,       //i at M
    input  op_off_t            r_off,      //i the R operator's register offset
    input  ch_num_t            r_ch,       //i its channel
    input  logic               fresh,      //i the first sweep after a reset
    input  rhythm_regs_t       bd,         //i BD: depths, rhythm, the drums' keys
    input  logic         [5:0] conn,       //i 104: 4-op pairs

    output logic               reg_re,     //o the register RAM's read
    output ram_addr_t          reg_raddr,  //o
    input  ram_word_t          reg_rdata,  //i
    input  logic               kon_ch,     //i the R operator's channel key
    input  logic               nts_ch,     //i its channel's NTS

    output wave_t              out,        //o the M operator's output
    output wave_t              last,       //o its output a sample ago
    output mix_wt_t            wt          //o how it counts in the mix
);

  //--------------------------------------
  // R0: the R operator, decoded into flops from its channel: X and Y, its
  // pair, its drum, its side in the mix. Every step after reads flops
  //--------------------------------------
  op_dec_t dec;

  always_ff @(negedge srst_n or posedge clk) begin : _dec
    if (srst_n == 1'b0) begin
      dec <= '0;
    end
    else if ((ce & ph[STEP_0]) == 1'b1) begin
      dec <= op_decode(st_r.op, r_ch, conn);
    end
  end : _dec

  //--------------------------------------
  // The register RAM's reads: R0 the operator, R1 X, R2 Y, R3 E0. Every
  // address from flops
  //--------------------------------------
  always_comb begin : _reg_read
    reg_re    = st_r.en;
    reg_raddr = {PG_OP, st_r.op.bank, r_off};
    if (ph[STEP_1] == 1'b1) begin
      reg_raddr = {PG_CH, st_r.op.bank, 1'b0, dec.x};
    end
    else if (ph[STEP_2] == 1'b1) begin
      reg_raddr = {PG_CH, st_r.op.bank, 1'b0, dec.y};
    end
    else if (ph[STEP_3] == 1'b1) begin
      reg_raddr = {PG_WS, st_r.op.bank, r_off};
    end
  end : _reg_read

  //--------------------------------------
  // The state RAM, whole words. Reads: R0 the state, R1 the outputs (the
  // feedback), C2 the outputs (the late side). Writes: C1 the state, M2
  // the outputs: this one, and the last
  //--------------------------------------
  ram_word_t  st_rdata;
  logic       st_re;
  ram_addr_t  st_raddr;
  ram_be_t    st_we;  // all four bytes, or none
  ram_addr_t  st_waddr;
  ram_word_t  st_wdata;
  eg_slot_t   nxt_q;  // the new level, from C0
  phase_acc_t acc_new_q;  // the new phase, from C0

  always_comb begin : _state_port
    st_re    = 1'b0;
    st_raddr = {PG_EG, st_r.op};
    if (ph[STEP_0] == 1'b1) begin
      st_re = st_r.en;
    end
    else if (ph[STEP_1] == 1'b1) begin
      st_re    = st_r.en;
      st_raddr = {PG_OUT, st_r.op};
    end
    else if (ph[STEP_2] == 1'b1) begin
      st_re    = st_c.en;
      st_raddr = {PG_OUT, st_c.op};
    end

    st_we    = '0;
    st_waddr = {PG_EG, st_c.op};
    st_wdata = ram_word_t'(eg_word_t'{pad: '0, eg: nxt_q, acc: acc_new_q});
    if (ph[STEP_1] == 1'b1) begin
      st_we = {LANES{st_c.en}};
    end
    else if (ph[STEP_2] == 1'b1) begin
      st_we    = {LANES{st_m.en}};
      st_waddr = {PG_OUT, st_m.op};
      st_wdata = ram_word_t'(out_word_t'{pad1: '0, y1: out, pad0: '0, y2: last});
    end
  end : _state_port

  opl3s_sdp u_state (
      .clk   (clk),
      .ce    (ce),
      .we    (st_we),
      .waddr (st_waddr),
      .wdata (st_wdata),
      .re    (st_re),
      .raddr (st_raddr),
      .rdata (st_rdata)
  );

  //--------------------------------------
  // The chip's timers: the vibrato, the envelope's pace, the tremolo.
  // Each moves on once a sample, at C3 of slot 35
  //--------------------------------------
  logic                  sweep_last;  // C3 of slot 35
  logic                  trem_load;  // a step later: the tremolo's new value
  logic [     VIB_W-1:0] samples;
  logic [EG_TIMER_W-1:0] eg_timer;  // counts every other sample
  logic                  eg_state;  // odd samples: the slow rates step only now
  logic [           3:0] eg_add;  // the timer's lowest set bit, plus 1
  logic [           1:0] eg_lo;  // its low 2 bits, for fast rates
  logic [           7:0] trem_pos;  // 0..209
  logic [           6:0] trem_tri;  // 0..105
  logic [           4:0] trem;  // the tremolo's attenuation: 0..26

  assign sweep_last = ph[STEP_3] & st_c.en & (st_c.op == OP_LAST);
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
    else if (ce == 1'b1) begin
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
  // R1: the operator's word and its state
  //--------------------------------------
  op_word_t   rop_q;
  eg_slot_t   cur_q;
  phase_acc_t acc_q;
  eg_word_t   eg_rd;

  assign eg_rd = eg_word_t'(st_rdata);

  always_ff @(negedge srst_n or posedge clk) begin : _r1
    if (srst_n == 1'b0) begin
      rop_q <= '0;
      cur_q <= '0;
      acc_q <= '0;
    end
    else if ((ce & ph[STEP_1]) == 1'b1) begin
      rop_q <= op_word_t'(reg_rdata);
      cur_q <= (fresh == 1'b1) ? EG_SILENT : eg_rd.eg;  // as Nuked's after its reset
      acc_q <= (fresh == 1'b1) ? '0 : eg_rd.acc;
    end
  end : _r1

  //--------------------------------------
  // R2: channel X on the port. The env's rate and KSL; f and its
  // multiple; the feedback's sum
  //--------------------------------------
  ch_word_t        x;
  note_t           note;
  out_word_t       out_rd;
  logic            drum_key;
  logic            kon;
  logic            restart;  // a key-on while released: the attack starts again
  logic      [3:0] reg_rate;
  logic      [6:0] rate;
  logic      [5:0] ksl_base;
  vib_t            vib_s;
  mul_t            mul;
  phase_t          fb_mod;

  assign x      = ch_word_t'(reg_rdata);
  assign note   = '{fnum: {x.fnum_hi, x.a0}, block: x.block};
  assign out_rd = out_word_t'(st_rdata);

  always_comb begin : _drum_key
    unique case (dec.role.drum)
      DR_BD1, DR_BD2: drum_key = bd.bd;
      DR_HH:          drum_key = bd.hh;
      DR_TOM:         drum_key = bd.tom;
      DR_SD:          drum_key = bd.sd;
      DR_TC:          drum_key = bd.tc;
      default:        drum_key = 1'b0;
    endcase
  end : _drum_key

  // the drums key on with the channel's own key, as on the chip
  assign kon = kon_ch | (bd.ryt & drum_key);

  always_comb begin : _r2_env
    logic [3:0] ksv;  // the note: block and one F-number bit
    logic [3:0] ks;  // its part of the rate: all of it with KSR, else / 4
    logic [7:0] ksl_sum;

    restart  = kon & (cur_q.gen == EG_RELEASE);
    reg_rate = rop_q.r80.rr;
    if (restart == 1'b1) begin
      reg_rate = rop_q.r60.ar;
    end
    else begin
      unique case (cur_q.gen)
        EG_ATTACK:  reg_rate = rop_q.r60.ar;
        EG_DECAY:   reg_rate = rop_q.r60.dr;
        EG_SUSTAIN: reg_rate = (rop_q.r20.egt == 1'b1) ? '0 : rop_q.r80.rr;  // EGT holds it
        EG_RELEASE: reg_rate = rop_q.r80.rr;
        default:    reg_rate = rop_q.r80.rr;
      endcase
    end

    // NTS picks the F-number bit that splits the octave
    ksv      = {note.block, (nts_ch == 1'b1) ? note.fnum[8] : note.fnum[9]};
    ks       = (rop_q.r20.ksr == 1'b1) ? ksv : ksv >> 2;
    rate     = 7'(ks) + 7'({reg_rate, 2'b00});

    ksl_sum  = 8'(ksl_rom(note.fnum[FNUM_W-1-:4])) + 8'({note.block, 3'b000});
    ksl_base = (ksl_sum > 8'd64) ? 6'(ksl_sum - 8'd64) : '0;
  end : _r2_env

  // The vibrato: a triangle of 8 steps, one every 1024 samples
  always_comb begin : _r2_phase
    logic [2:0] vib_pos;  // 0, +1/2, +1, +1/2, 0, -1/2, -1, -1/2
    logic [2:0] vib;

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

    vib_s = '0;
    if (rop_q.r20.vib == 1'b1) begin
      vib_s = (vib_pos[2] == 1'b1) ? -$signed({1'b0, vib}) : $signed({1'b0, vib});
    end
    mul = M_W'(mult_x2(rop_q.r20.mult)) << note.block;
  end : _r2_phase

  // The feedback: the operator's last two outputs, >>> (9 - FB), floor as
  // Nuked's. The DSP shifts: x >>> (9 - FB) is (x * 2^(FB - 1)) >>> 8; FB 0
  // is no feedback. After a reset both outputs read 0, as Nuked's
  logic signed [FB_PROD_W-1:0] fb_x;

  always_comb begin : _r2_fb
    logic signed [FB_SUM_W-1:0] sum;
    wave_t                      a;
    wave_t                      b;
    logic        [FB_POW_W-1:0] pw;

    a      = (fresh == 1'b1) ? '0 : out_rd.y1;
    b      = (fresh == 1'b1) ? '0 : out_rd.y2;
    sum    = FB_SUM_W'(a) + FB_SUM_W'(b);
    pw     = (x.c0.fb == '0) ? '0 : FB_POW_W'(1) << (x.c0.fb - 1'b1);
    fb_x   = sum * $signed({1'b0, pw});
    fb_mod = fb_x[8+:PHASE_W];
  end : _r2_fb

  logic                rate_nz_q;  // the register's rate is not 0
  logic                restart_q;
  logic                kon_q;
  logic   [       6:0] rate_q;
  logic   [       5:0] ksl_base_q;
  logic                cnt_x_q;  // X's CNT
  phase_t              fb_mod_q;
  logic   [FNUM_W-1:0] fnum_q;
  vib_t                vib_q;
  logic                blk0_q;  // block 0
  mul_t                mul_q;

  always_ff @(negedge srst_n or posedge clk) begin : _r2
    if (srst_n == 1'b0) begin
      rate_nz_q  <= 1'b0;
      restart_q  <= 1'b0;
      kon_q      <= 1'b0;
      rate_q     <= '0;
      ksl_base_q <= '0;
      cnt_x_q    <= 1'b0;
      fb_mod_q   <= '0;
      fnum_q     <= '0;
      vib_q      <= '0;
      blk0_q     <= 1'b0;
      mul_q      <= '0;
    end
    else if ((ce & ph[STEP_2]) == 1'b1) begin
      rate_nz_q  <= (reg_rate != '0);
      restart_q  <= restart;
      kon_q      <= kon;
      rate_q     <= rate;
      ksl_base_q <= ksl_base;
      cnt_x_q    <= x.c0.cnt;
      fb_mod_q   <= fb_mod;
      fnum_q     <= note.fnum;
      vib_q      <= vib_s;
      blk0_q     <= (note.block == '0);
      mul_q      <= mul;
    end
  end : _r2

  //--------------------------------------
  // R3: channel Y on the port. The env's step; the product; the
  // modulation and the drums: the phase; the mix's weights
  //--------------------------------------
  ch_word_t       y;
  logic     [1:0] shift;  // the env's step: 0 none, else 2^(shift-1)
  logic     [4:0] sl;  // the sustain level, in the level's top 5 bits
  logic     [7:0] ksl_add;  // KSL, scaled: 0..224

  assign y = ch_word_t'(reg_rdata);

  // Y's routing and CNT, for the mix
  ch_out_t y_route;

  assign y_route = '{
          chd: y.c0.chd,
          chc: y.c0.chc,
          chb: y.c0.chb,
          cha: y.c0.cha,
          cnt: y.c0.cnt
      };

  // f = F-number + vibrato; f x (MULT x 2 << block): the step is its bits
  // 20..2. Block 0: part 6's (f << 0) >> 1 drops f's lowest bit
  f_t                f;
  logic [PROD_W-1:0] prod;

  always_comb begin : _r3_f
    f = F_W'(fnum_q) + F_W'(vib_q);
    if (blk0_q == 1'b1) begin
      f[0] = 1'b0;
    end
  end : _r3_f

  assign prod = f * mul_q;

  always_comb begin : _r3_env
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

    sl = (rop_q.r80.sl == 4'hf) ? 5'h1f : 5'(rop_q.r80.sl);  // SL 15 is 93 dB, not 45

    // KSL 1, 2, 3: 1.5, 3, 6 dB an octave. Nuked: >> 1, >> 2, >> 0 of x 4
    unique case (rop_q.r40.ksl)
      2'd0:    ksl_add = '0;
      2'd1:    ksl_add = 8'({ksl_base_q, 1'b0});
      2'd2:    ksl_add = 8'(ksl_base_q);
      2'd3:    ksl_add = {ksl_base_q, 2'b00};
      default: ksl_add = '0;
    endcase
  end : _r3_env

  // The drums' phases (part 6's opl3_rhythm). The noise moves every slot
  logic     [NOISE_W-1:0] noise;
  hh_bits_t               hh_kept;
  tc_bits_t               tc_kept;
  hh_bits_t               hh;
  tc_bits_t               tc;
  logic                   at_hh;
  logic                   at_tc;
  phase_t                 phase;  // the phase, from the state read
  phase_t                 drum;  // the phase, or a drum's
  phase_t                 mod;

  assign phase = acc_q[ACC_W-1-:PHASE_W];
  assign at_hh = st_r.en & (dec.role.drum == DR_HH);
  assign at_tc = st_r.en & (dec.role.drum == DR_TC);
  assign hh = (at_hh == 1'b1)
            ? '{b8: phase[8], b7: phase[7], b3: phase[3], b2: phase[2]}
            : hh_kept;
  assign tc = ((at_tc & bd.ryt) == 1'b1)
            ? '{b5: phase[5], b3: phase[3]}
            : tc_kept;

  always_comb begin : _r3_drum
    logic metal;  // the XOR of the two phases
    logic hiss;  // the noise's lowest bit

    metal = (hh.b2 ^ hh.b7) | (hh.b3 ^ tc.b5) | (tc.b3 ^ tc.b5);
    hiss  = noise[0];
    drum  = phase;
    if (bd.ryt == 1'b1) begin
      unique case (dec.role.drum)
        DR_HH:   drum = {metal, ((metal ^ hiss) == 1'b1) ? 9'h0d0 : 9'h034};
        DR_SD:   drum = {hh.b8, hh.b8 ^ hiss, 8'h00};
        DR_TC:   drum = {metal, 9'h080};
        default: drum = phase;
      endcase
    end
  end : _r3_drum

  always_ff @(negedge srst_n or posedge clk) begin : _r3_noise
    if (srst_n == 1'b0) begin
      noise   <= NOISE_W'(1);
      hh_kept <= '0;
      tc_kept <= '0;
    end
    else if ((ce & ph[STEP_3] & st_r.en) == 1'b1) begin
      noise <= {noise[14] ^ noise[0], noise[NOISE_W-1:1]};  // taps 14 and 0
      if (at_hh == 1'b1) begin
        hh_kept <= hh;
      end
      if ((at_tc & bd.ryt) == 1'b1) begin
        tc_kept <= tc;
      end
    end
  end : _r3_noise

  // FM: the output of the operator 3 slots before, out two C3s ago
  phase_t y_prev;

  always_comb begin : _r3_mod
    unique case (mod_src(
        dec.role.first, dec.role.pair4, dec.role.drum, cnt_x_q, y.c0.cnt, bd.ryt
    ))
      MOD_FB:   mod = fb_mod_q;
      MOD_PREV: mod = y_prev;
      default:  mod = '0;
    endcase
  end : _r3_mod

  logic       [1:0] shift_q;
  logic             rate15_q;  // the fastest rate: an attack jumps to 0
  logic             sl_hit_q;  // the decay reached the sustain level
  phase_acc_t       step_q;  // the product / 4: the phase's step
  phase_t           phase_q;  // the phase, with the modulation
  mix_wt_t          wt_c;

  always_ff @(negedge srst_n or posedge clk) begin : _r3
    if (srst_n == 1'b0) begin
      shift_q  <= '0;
      rate15_q <= 1'b0;
      sl_hit_q <= 1'b0;
      step_q   <= '0;
      phase_q  <= '0;
      wt_c     <= '0;
    end
    else if ((ce & ph[STEP_3]) == 1'b1) begin
      shift_q  <= shift;
      rate15_q <= rate_q[6] | (rate_q[5:2] == 4'hf);
      sl_hit_q <= (cur_q.level[LEVEL_W-1-:5] == sl);
      step_q   <= prod[ACC_W+1:2];  // the DSP block
      phase_q  <= drum + mod;  // a whole turn wraps: 10 bits
      wt_c     <= weights(dec.role, cnt_x_q, y_route, bd.ryt);
    end
  end : _r3

  //--------------------------------------
  // C0: the env's new level; the new phase; E0 on the port: read the
  // log-sine
  //--------------------------------------
  eg_slot_t   nxt_c0;
  phase_acc_t acc_c0;

  // acc + step, mod 2^19. A key-on starts from 0; Nuked-OPL3 adds the
  // step to it too
  assign acc_c0 = step_q + ((restart_q == 1'b1) ? '0 : acc_q);

  always_comb begin : _c0_level
    logic                    off;  // nearly silent: 0x1f8 and up
    logic signed [LEVEL_W:0] neg;  // -(level + 1)
    level_t                  base;
    level_t                  inc;

    off  = &cur_q.level[LEVEL_W-1:3];
    neg  = ~$signed({1'b0, cur_q.level});
    base = cur_q.level;
    if ((restart_q == 1'b1) && (rate15_q == 1'b1)) begin  // an instant attack
      base = '0;
    end
    if ((cur_q.gen != EG_ATTACK) && (restart_q == 1'b0) && (off == 1'b1)) begin
      base = '1;  // nearly silent is silent
    end

    nxt_c0.gen = cur_q.gen;
    inc        = '0;
    if (cur_q.gen == EG_ATTACK) begin  // down by a part of the distance to 0: a curve
      if (cur_q.level == '0) begin
        nxt_c0.gen = EG_DECAY;
      end
      else if ((kon_q == 1'b1) && (shift_q != '0) && (rate15_q == 1'b0)) begin
        inc = level_t'(neg >>> (3'd4 - 3'(shift_q)));
      end
    end
    else if ((cur_q.gen == EG_DECAY) && (sl_hit_q == 1'b1)) begin
      nxt_c0.gen = EG_SUSTAIN;
    end
    else if ((off == 1'b0) && (restart_q == 1'b0) && (shift_q != '0)) begin
      inc = level_t'(1 << (shift_q - 1'b1));  // up: a straight line in dB
    end
    if (restart_q == 1'b1) begin
      nxt_c0.gen = EG_ATTACK;
    end
    if (kon_q == 1'b0) begin
      nxt_c0.gen = EG_RELEASE;
    end
    nxt_c0.level = base + inc;
  end : _c0_level

  //--------------------------------------
  // The ROM: the log-sine, the exponent, the log-saw (part 4's)
  //--------------------------------------
  wave_e     ws;
  rom_addr_t wave_addr;
  shape_t    shape;

  assign ws = wave_e'(reg_rdata[2:0]);

  // where the phase reads, by the waveform
  always_comb begin : _c0_wave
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
  end : _c0_wave

  att_t      att;  // the adder's sum
  rom_word_t rom_q;  // the log-sine at C1, the exponent at C3
  rom_word_t rom                                              [ROM_N];
  rom_addr_t rom_addr;

  initial begin
    `include "opl3-tables.INIT.vh"
  end

  // the exponent's address: the attenuation's fraction
  assign rom_addr = (ph[STEP_2] == 1'b1) ? AT_EXP + rom_addr_t'(att[7:0]) : wave_addr;

  always_ff @(posedge clk) begin : _rom
    if ((ce & st_c.en & (ph[STEP_0] | ph[STEP_2])) == 1'b1) begin
      rom_q <= rom[rom_addr];
    end
  end : _rom

  //--------------------------------------
  // The adder: att, one term a step, R2 to C1
  //--------------------------------------
  always_ff @(negedge srst_n or posedge clk) begin : _att
    if (srst_n == 1'b0) begin
      att <= '0;
    end
    else if (ce == 1'b1) begin
      unique case (1'b1)
        ph[STEP_2]: att <= ATT_W'({cur_q.level, 3'b000}) + ATT_W'({rop_q.r40.tl, 5'b00000});
        ph[STEP_3]: att <= att + ATT_W'({ksl_add, 3'b000});
        ph[STEP_0]: att <= att + ((rop_q.r20.am == 1'b1) ? ATT_W'({trem, 3'b000}) : '0);
        default:    att <= att + ATT_W'(rom_q);  // ph[STEP_1]: the log-sine
      endcase
    end
  end : _att

  //--------------------------------------
  // C0 and C2: what C1 writes and C3 takes
  //--------------------------------------
  shape_t               shape_q;
  logic                 neg_q;
  logic                 quiet_q;
  logic   [SHIFT_W-1:0] sh_q;

  always_ff @(negedge srst_n or posedge clk) begin : _c0
    if (srst_n == 1'b0) begin
      nxt_q     <= '0;
      acc_new_q <= '0;
      shape_q   <= '0;
      neg_q     <= 1'b0;
      quiet_q   <= 1'b0;
      sh_q      <= '0;
    end
    else begin
      if ((ce & ph[STEP_0]) == 1'b1) begin
        nxt_q     <= nxt_c0;
        acc_new_q <= acc_c0;
        shape_q   <= shape;
      end
      if ((ce & ph[STEP_2]) == 1'b1) begin
        // Nuked adds 0x1000 for a mute, and clamps at 0x1fff: both a shift
        // of 12 or more, 0
        neg_q   <= shape_q.neg;
        quiet_q <= shape_q.mute | (att[ATT_W-1:8] >= (ATT_W - 8)'(QUIET));
        sh_q    <= att[8+:SHIFT_W];
      end
    end
  end : _c0

  //--------------------------------------
  // C3: the output, 2^-att and its sign. The late word read at C2
  //--------------------------------------
  logic [ROM_W-1:0] mag;  // the exponent x 2, shifted: 0..4084

  assign mag = (quiet_q == 1'b1) ? '0 : ROM_W'({rom_q, 1'b0} >> sh_q);

  always_ff @(negedge srst_n or posedge clk) begin : _c3
    if (srst_n == 1'b0) begin
      out    <= '0;
      y_prev <= '0;
      last   <= '0;
      wt     <= '0;
    end
    else if ((ce & ph[STEP_3] & st_c.en) == 1'b1) begin
      // the negative half: all bits inverted, so -1 at the quietest, as Nuked
      out    <= wave_t'({1'b0, mag}) ^ {WAVE_W{neg_q}};
      y_prev <= phase_t'(out);
      // the late side: 0 until a sweep is in
      last   <= (fresh == 1'b1) ? '0 : out_rd.y1;
      wt     <= wt_c;
    end
  end : _c3

  // the bits no step takes
  logic unused_bits;

  assign unused_bits = ^{eg_rd.pad, x.unused, x.pad, out_rd.pad1, out_rd.pad0, y.unused, y.c0.fb,
                         y.pad, y.block, y.fnum_hi, y.a0, prod[PROD_W-1:ACC_W+2], prod[1:0],
                         fb_x[FB_PROD_W-1:8+PHASE_W], fb_x[7:0]};

endmodule : opl3s_op
