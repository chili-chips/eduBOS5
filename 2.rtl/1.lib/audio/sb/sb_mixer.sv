// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 19, part 8: the Sound Blaster Pro's mixer, the CT1345, and our mix.
//
//     +4 index, +5 data --> the registers --> gains
//     FM (A, B) x fm  +  DSP x voice  +  PC speaker --> x master --> I2S
//
//   The registers (Creative's Hardware Programming Guide, chapter 4):
//     00  reset: any write; the others back to their defaults
//     04  voice (the DSP)  L in 7:5, R in 3:1     default 4, 4
//     0A  mic              2:1                    default 0
//     0C  input: filter 5, low-pass 3, source 2:1 default 0
//     0E  output: filter 5, stereo 1              default 0
//     22  master  L 7:5, R 3:1                    default 4, 4
//     26  MIDI, our FM                            default 4, 4
//     28  CD, 2E line                             default 0, 0
//   Read back as DOSBox-X reads the SB Pro 2's: the volumes with bits 4
//   and 0 set, 0E with them too, 0A its two bits, 0C as written, 00 as 00;
//   any other index 0a. The card has no mic, CD or line in, nor the
//   filters: those registers only hold their bits.
//
//   A level, 0 to 7: -46 dB to 0 dB, about 4 dB a step (4 is -11 dB); its
//   gain in 256ths (GAIN). The mix, each side, at each I2S frame
//   for the next one, one multiplier for all six products:
//     s = (fm x g_fm + pcm x g_voice) >>> 8,  s += pc speaker,
//     out = (s x g_master) >>> 8, saturated to +-32767
//==========================================================================

module sb_mixer (
    input  logic               arst_n,    //i
    input  logic               clk,       //i
    input  logic               index_wr,  //i one clock: a write of +4
    input  logic               data_wr,   //i a write of +5
    input  logic        [ 7:0] wr_data,   //i
    output logic        [ 7:0] rd_data,   //o +5
    output logic               stereo,    //o 0E bit 1: the DSP's bytes left, right
    output logic               lr_reset,  //o one clock: 0E written
    // the sources
    input  logic signed [15:0] fm_l,      //i the OPL3's A
    input  logic signed [15:0] fm_r,      //i B
    input  logic signed [15:0] pcm_l,     //i the DSP
    input  logic signed [15:0] pcm_r,     //i
    input  logic signed [15:0] spk,       //i the PC speaker: eduSOC's synth
    // the I2S frame
    input  logic               tick,      //i a frame starts
    output logic signed [15:0] out_l,     //o the next frame's
    output logic signed [15:0] out_r      //o
);

  // a level's gain, x 256: -46, -23, -19, -15, -11, -8, -4, 0 dB
  localparam logic [8:0] GAIN     [8] = '{9'd1, 9'd18, 9'd29, 9'd45, 9'd72, 9'd102, 9'd161, 9'd256};

  // the defaults: level 4 (-11 dB) both sides, or 0
  localparam logic [7:0] VOL_RESET    = 8'h88;

  //--------------------------------------
  // The registers
  //--------------------------------------
  typedef struct packed {
    logic [7:0] voice;     // [63:56] 04
    logic [7:0] mic;       // [55:48] 0A
    logic [7:0] input_c;   // [47:40] 0C
    logic [7:0] output_c;  // [39:32] 0E
    logic [7:0] master;    // [31:24] 22
    logic [7:0] fm;        // [23:16] 26
    logic [7:0] cd;        // [15:8] 28
    logic [7:0] line;      // [7:0]  2E
  } mixer_regs_t;

  mixer_regs_t       r;
  logic        [7:0] index;

  always_ff @(negedge arst_n or posedge clk) begin : _regs
    if (arst_n == 1'b0) begin
      index    <= '0;
      r        <= '0;
      r.voice  <= VOL_RESET;
      r.master <= VOL_RESET;
      r.fm     <= VOL_RESET;
      lr_reset <= 1'b0;
    end
    else begin
      lr_reset <= 1'b0;
      if (index_wr == 1'b1) begin
        index <= wr_data;
      end
      if (data_wr == 1'b1) begin
        unique case (index)
          8'h00: begin
            r        <= '0;
            r.voice  <= VOL_RESET;
            r.master <= VOL_RESET;
            r.fm     <= VOL_RESET;
          end
          8'h04: r.voice <= wr_data & 8'hEE;
          8'h0A: r.mic <= wr_data & 8'h06;
          8'h0C: r.input_c <= wr_data;
          8'h0E: begin
            r.output_c <= wr_data & 8'h22;
            lr_reset   <= 1'b1;
          end
          8'h22: r.master <= wr_data & 8'hEE;
          8'h26: r.fm <= wr_data & 8'hEE;
          8'h28: r.cd <= wr_data & 8'hEE;
          8'h2E: r.line <= wr_data & 8'hEE;
          default: begin
          end
        endcase
      end
    end
  end : _regs

  always_comb begin : _read
    unique case (index)
      8'h00:   rd_data = 8'h00;
      8'h04:   rd_data = r.voice | 8'h11;
      8'h0A:   rd_data = r.mic;
      8'h0C:   rd_data = r.input_c;
      8'h0E:   rd_data = r.output_c | 8'h11;
      8'h22:   rd_data = r.master | 8'h11;
      8'h26:   rd_data = r.fm | 8'h11;
      8'h28:   rd_data = r.cd | 8'h11;
      8'h2E:   rd_data = r.line | 8'h11;
      default: rd_data = 8'h0A;
    endcase
  end : _read

  assign stereo = r.output_c[1];

  //--------------------------------------
  // The mix: the operands a clock, their product the next; left then right
  //--------------------------------------
  logic        [ 2:0] step;  // 0: idle; 1 to 6, the steps of a side
  logic               right;  // the side being mixed
  logic signed [17:0] m_a;  // the multiplier's sample
  logic        [ 8:0] m_b;  // its gain
  logic signed [27:0] acc;
  logic signed [15:0] fm_s, pcm_s;  // the side's sources

  // the sources, all taken at the tick
  typedef struct packed {
    logic signed [15:0] fm_l;   // [79:64]
    logic signed [15:0] fm_r;   // [63:48]
    logic signed [15:0] pcm_l;  // [47:32]
    logic signed [15:0] pcm_r;  // [31:16]
    logic signed [15:0] spk;    // [15:0]
  } src_t;

  src_t src;

  assign fm_s  = right ? src.fm_r  : src.fm_l;
  assign pcm_s = right ? src.pcm_r : src.pcm_l;

  // a register's level, the side's: L in 7:5, R in 3:1
  function automatic logic [8:0] gain(
      input logic [2:0] l,
      input logic [2:0] r_lvl,
      input logic       is_right
  );
    return is_right ? GAIN[r_lvl] : GAIN[l];
  endfunction

  // one multiplier: the sample in 18 bits signed, the gain in 9 unsigned;
  // both from flops, so the multiply has a clock to itself
  logic signed [27:0] product;

  assign product = 28'(m_a) * $signed({1'b0, m_b});

  function automatic logic signed [15:0] sat(input logic signed [27:0] v);
    if (v > 28'sd32767) begin
      return 16'sd32767;
    end
    else if (v < -28'sd32767) begin
      return -16'sd32767;
    end
    else begin
      return v[15:0];
    end
  endfunction

  always_ff @(negedge arst_n or posedge clk) begin : _mix
    if (arst_n == 1'b0) begin
      step  <= '0;
      right <= 1'b0;
      acc   <= '0;
      m_a   <= '0;
      m_b   <= '0;
      src   <= '0;
      out_l <= '0;
      out_r <= '0;
    end
    else begin
      unique case (step)
        3'd0: begin
          if (tick == 1'b1) begin
            src   <= {fm_l, fm_r, pcm_l, pcm_r, spk};
            right <= 1'b0;
            step  <= 3'd1;
          end
        end
        3'd1: begin
          m_a  <= 18'(fm_s);
          m_b  <= gain(r.fm[7:5], r.fm[3:1], right);
          step <= 3'd2;
        end
        3'd2: begin
          acc  <= product;
          m_a  <= 18'(pcm_s);
          m_b  <= gain(r.voice[7:5], r.voice[3:1], right);
          step <= 3'd3;
        end
        3'd3: begin
          acc  <= acc + product;
          step <= 3'd4;
        end
        3'd4: begin
          // acc / 256, floor here and below: under 1 LSB low, nothing fed back
          m_a  <= 18'((acc >>> 8) + 28'(src.spk));
          m_b  <= gain(r.master[7:5], r.master[3:1], right);
          step <= 3'd5;
        end
        3'd5: begin
          acc  <= product;
          step <= 3'd6;
        end
        3'd6: begin
          // the side done; then the right one, or idle
          if (right == 1'b0) begin
            out_l <= sat(acc >>> 8);
            right <= 1'b1;
            step  <= 3'd1;
          end
          else begin
            out_r <= sat(acc >>> 8);
            step  <= 3'd0;
          end
        end
        default: begin
          step <= 3'd0;
        end
      endcase
    end
  end : _mix

endmodule : sb_mixer

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 19: Soundblaster
// -----------------------------------------------------------------------------
