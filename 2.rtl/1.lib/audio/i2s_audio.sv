// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   I2S audio out, for the MAX98357A amplifier of the Tang Nano 20K
//   (csr.i2s). The firmware writes 16-bit stereo samples into a 256-sample
//   FIFO (a block RAM, one port: write, else read); the I2S side takes
//   one a frame:
//    - BCLK = clk / (2 x BCLK_HALF): 771 kHz at 108 MHz; 32 BCLKs a
//      frame, 16 bits a channel, so the sample rate is 24107 Hz
//      (csr.i2s.rate, derived from BCLK_HALF). Half of 48 kHz: twice the
//      CPU clocks for each sample a program computes (4480). The
//      MAX98357A takes 8 to 96 kHz; 24 kHz is still to be tried on the
//      board. BCLK_HALF = 35: 48214 Hz
//    - LRCLK low: the left channel, high: the right; each word starts a
//      BCLK after its LRCLK edge, most significant bit first (I2S). Data
//      change on BCLK falling edges, the amplifier samples on rising ones
//    - PA_EN (the amplifier's SD_MODE) = csr.i2s.ctrl.enable. Driven high,
//      SD_MODE selects the left channel: the speaker plays the left samples
//   While enabled and the FIFO is empty, a frame of silence goes out and
//   status.underrun is set (until a read of status). Disabled: PA_EN low
//   mutes the amplifier; the FIFO keeps its samples, and DIN carries only
//   the synth's sample.
//   The synthesizer (synth_audio, csr.synth): tick asks it for a sample at
//   each frame's start; the one it made for this frame is added, synth_l to
//   the left channel and synth_r to the right (eduSOC: the same sample to
//   both; lab 19, part 8: the Sound Blaster's stereo mix), clipped to
//   +-32767.
//==========================================================================

module i2s_audio
  import csr_pkg::*;
  import soc_pkg::*;
#(
    parameter int BCLK_HALF = 70  // clocks in half a BCLK period
) (
    input  logic                 arst_n,
    input  logic                 clk,

    input  csr__out_t            from_csr,
    output csr__i2s__in_t        to_csr,

    output logic                 bclk,      // pins
    output logic                 lrclk,
    output logic                 din,
    output logic                 pa_en,

    output logic                 tick,      // a frame starts: the synth's next sample
    input  logic signed   [15:0] synth_l,   // the synth's sample for this frame: left
    input  logic signed   [15:0] synth_r    // and right
);

  // rounded to the nearest Hz (the rate the CSR reports)
  localparam int RATE_HZ = (CLK_MHZ * 1_000_000 + BCLK_HALF * 32) / (2 * BCLK_HALF * 32);
  localparam int HW      = $clog2(BCLK_HALF);

  //--------------------------------------------------------
  // the sample FIFO: 256 x 32 bits, a block RAM
  //--------------------------------------------------------
  logic [31:0] mem[256];
  logic [7:0] wr_ptr, rd_ptr;
  logic [ 8:0] level;
  logic [31:0] rd_data;  // the sample read, a clock after re
  logic        wr_pend;  // a sample written to csr.i2s.data waits for the RAM
  logic we, re;

  // One port, write else read: the read of a frame's sample (re, once a
  // frame) goes first; a write waits a clock for it (wr_pend). The sample
  // stays in csr.i2s.data meanwhile, and the next write of it is 4 clocks
  // away at least (the fabric)
  assign we = wr_pend & ~re & ~level[8];

  always_ff @(posedge clk) begin : _ram
    if (we == 1'b1) begin
      mem[wr_ptr] <= {from_csr.i2s.data.left.value, from_csr.i2s.data.right.value};
    end
    else if (re == 1'b1) begin
      rd_data <= mem[rd_ptr];
    end
  end : _ram

  //--------------------------------------------------------
  // the I2S frame: 32 BCLK periods, pos 0 to 31
  //--------------------------------------------------------
  logic [HW-1:0] cnt;  // clocks to the next BCLK edge
  logic          bclk_int;  // the engine's BCLK: the pin's, a clock early
  logic [   4:0] pos;  // the BCLK period in the frame
  logic [  30:0] sh;  // the frame's bits after the first, the next one at the top
  logic          fall;  // a falling BCLK edge in this clock
  logic          have;  // re took a sample (else silence)
  logic          enable;
  logic          underrun;
  logic          dry;  // a frame goes out silent: the FIFO is empty
  logic          st_read;  // status was read a clock ago
  logic          dry_new;  // a frame went out silent then, after the read

  assign enable = from_csr.i2s.ctrl.enable.value;
  assign fall   = (cnt == '0) & ~bclk_int;  // bclk_int has just fallen
  // the next sample, at the frame's last falling edge: in rd_data by pos 0
  assign re     = fall & (pos == 5'd31) & enable & (level != '0);
  assign dry    = fall & (pos == 5'd31) & enable & (level == '0);

  // the frame's word: the FIFO's sample (or silence) plus the synth's, clipped
  logic [31:0] word;

  function automatic logic [15:0] add_clip(input logic [15:0] a, input logic signed [15:0] b);
    logic signed [16:0] s;
    s = $signed({a[15], a}) + 17'(b);
    if (s > 17'sd32767) begin
      return 16'h7FFF;
    end
    else if (s < -17'sd32767) begin
      return 16'h8001;
    end
    else begin
      return s[15:0];
    end
  endfunction

  assign word = {
    add_clip(have ? rd_data[31:16] : '0, synth_l), add_clip(have ? rd_data[15:0] : '0, synth_r)
  };

  always_ff @(negedge arst_n or posedge clk) begin : _i2s
    if (arst_n == 1'b0) begin
      cnt      <= '0;
      bclk_int <= 1'b0;
      pos      <= '0;
      sh       <= '0;
      have     <= 1'b0;
      wr_pend  <= 1'b0;
      wr_ptr   <= '0;
      rd_ptr   <= '0;
      level    <= '0;
      underrun <= 1'b0;
      st_read  <= 1'b0;
      dry_new  <= 1'b0;
      tick     <= 1'b1;  // the first frame starts at once
    end
    else begin
      if (cnt == HW'(BCLK_HALF - 1)) begin
        cnt <= '0;
      end
      else begin
        cnt <= cnt + HW'(1);
      end
      if (cnt == HW'(BCLK_HALF - 1)) begin
        bclk_int <= ~bclk_int;
      end
      // tick: a flop, set a clock before the falling edge at pos 0
      tick <= (cnt == HW'(BCLK_HALF - 1)) & bclk_int & (pos == 5'd0);

      // at a falling edge: the next period of the frame and its bit. The
      // left word starts at pos 1, a period after LRCLK falls (pos 0)
      if (fall == 1'b1) begin
        pos <= pos + 5'd1;
        if (pos == 5'd0) begin
          sh <= word[30:0];
        end
        else begin
          sh <= {sh[29:0], 1'b0};
        end
        if (pos == 5'd31) begin
          have <= re;
        end
      end

      if (from_csr.i2s.data_trigger.write.value == 1'b1) begin
        wr_pend <= 1'b1;
      end
      else if (we == 1'b1) begin
        wr_pend <= 1'b0;
      end
      // a write to a full FIFO is dropped
      if ((wr_pend == 1'b1) && (level[8] == 1'b1)) begin
        wr_pend <= 1'b0;
      end
      if (we == 1'b1) begin
        wr_ptr <= wr_ptr + 8'd1;
      end
      if (re == 1'b1) begin
        rd_ptr <= rd_ptr + 8'd1;
      end
      level   <= level + 9'(we) - 9'(re);

      // A read of status clears underrun a clock later, off the CSR decode
      // path (timing); a silent frame in the clock of the read stays
      st_read <= from_csr.i2s.status.count.swacc;
      dry_new <= dry;
      if (dry == 1'b1) begin
        underrun <= 1'b1;
      end
      else if ((st_read == 1'b1) && (dry_new == 1'b0)) begin
        underrun <= 1'b0;
      end
    end
  end : _i2s

  // the pins: their own flops. LRCLK and DIN change with BCLK's fall
  always_ff @(negedge arst_n or posedge clk) begin : _pins
    if (arst_n == 1'b0) begin
      bclk  <= 1'b0;
      lrclk <= 1'b0;
      din   <= 1'b0;
      pa_en <= 1'b0;
    end
    else begin
      bclk  <= bclk_int;
      pa_en <= enable;
      if (fall == 1'b1) begin
        lrclk <= (pos >= 5'd15) & (pos != 5'd31);  // high from pos 16 to 31
        din   <= (pos == 5'd0) ? word[31] : sh[30];
      end
    end
  end : _pins

  always_comb begin : _to_csr
    to_csr.status.count.next    = level;
    to_csr.status.full.next     = level[8];
    to_csr.status.underrun.next = underrun;
    to_csr.rate.hz.next         = RATE_HZ;
  end : _to_csr

endmodule : i2s_audio

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
