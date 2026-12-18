// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 19, part 5: the OPL3 with our own host bus, registers, timers,
//   phase generator, tables and envelope (0.common/opl3), on the Tang Nano 20K. A
//   player in the CPU's place plays lab 19's test music into the OPL3;
//   its stereo, summed to mono, goes over lab 14's I2S master to the
//   MAX98357A amplifier.
//
//     27 MHz -> opl3_pll -> clk (35 MHz), srst_n
//     vgm_player -> host bus -> opl3 -> L + R, clipped -> FIFO -> i2s_master
//
//   One clock for all. The OPL3 makes a sample every 704 clocks:
//   49 715.909 Hz, the YMF262's rate. The I2S frame is 64 x 11 clocks,
//   the same 704, so the FIFO never runs dry.
//
//   - LED0..LED3: key on, channels 0 to 3
//   - LED4: the mono sum was clipped once
//   - LED5: the FIFO ran empty once (a click)
//==========================================================================

module lab_19_5
  import opl3_pkg::*;
#(
    parameter bit LOOP = 1'b1  // the music again and again
) (
    input  logic       clk_27,    // 27 MHz oscillator

    output logic       i2s_bclk,  // to the MAX98357A
    output logic       i2s_lrck,
    output logic       i2s_din,
    output logic       pa_en,

    output logic [5:0] led_n      // LED0..LED5: 0 lights
);

  localparam int I2S_HALF = CLK_DIV_COUNT / 64;  // 11: a frame a sample
  localparam int FIFO_AW  = 3;

  //--------------------------------------
  // Clock and reset
  //--------------------------------------
  logic clk;
  logic srst_n;

  // 27 / 9 x 35 = 105 MHz (VCO 840 MHz); CLKOUTD3: 105 / 3 = 35 MHz
  opl3_pll u_pll (
      .clk_27 (clk_27),
      .srst_n (srst_n),
      .clk_35 (clk)
  );

  //--------------------------------------
  // The player and the OPL3
  //--------------------------------------
  logic                               cs_n;
  logic                               wr_n;
  logic        [                 1:0] address;
  logic        [                 7:0] din;
  logic                               opl_valid;
  logic signed [DAC_OUTPUT_WIDTH-1:0] opl_l;
  logic signed [DAC_OUTPUT_WIDTH-1:0] opl_r;
  logic        [                 3:0] opl_led;

  vgm_player #(
      .LOOP (LOOP)
  ) u_player (
      .clk     (clk),
      .srst_n  (srst_n),
      .sample  (opl_valid),
      .cs_n    (cs_n),
      .wr_n    (wr_n),
      .address (address),
      .din     (din),
      .mark    (  /*LINT:OK*/),  // the bench's
      .section (  /*LINT:OK*/),
      .done    (  /*LINT:OK*/)
  );

  // the player writes only; the CPU reads the status in part 8
  opl3 u_opl3 (
      .clk          (clk),
      .ic_n         (srst_n),
      .cs_n         (cs_n),
      .wr_n         (wr_n),
      .address      (address),
      .din          (din),
      .dout         (  /*LINT:OK*/),
      .irq_n        (  /*LINT:OK*/),
      .sample_valid (opl_valid),
      .sample_l     (opl_l),
      .sample_r     (opl_r),
      .led          (opl_led)
  );

  //--------------------------------------
  // Mono: left + right, clipped to 16 bits. The OPL3's samples are 16
  // bits, shifted up DAC_LEFT_SHIFT for upstream's 24-bit DAC
  //--------------------------------------
  logic signed [15:0] left;
  logic signed [15:0] right;
  logic signed [16:0] sum;
  logic signed [15:0] mono;
  logic               clip;

  assign left  = 16'(opl_l >>> DAC_LEFT_SHIFT);
  assign right = 16'(opl_r >>> DAC_LEFT_SHIFT);
  assign sum   = 17'(left) + 17'(right);
  assign clip  = (sum[16] != sum[15]);
  assign mono  = (clip == 1'b0) ? sum[15:0] : (sum[16] ? 16'sh8000 : 16'sh7fff);

  logic underrun;

  i2s_master #(
      .BCLK_HALF (I2S_HALF),
      .AW        (FIFO_AW)
  ) u_i2s (
      .clk      (clk),
      .srst_n   (srst_n),
      .wr       (opl_valid),
      .wr_data  ({mono, mono}),
      .full     (  /*LINT:OK*/),  // one in, one out a sample
      .level    (  /*LINT:OK*/),
      .underrun (underrun),
      .bclk     (i2s_bclk),
      .lrck     (i2s_lrck),
      .sdata    (i2s_din)
  );

  //--------------------------------------
  // The amplifier on, and the LEDs, low lights
  //--------------------------------------
  logic clipped;
  logic clicked;

  always_ff @(negedge srst_n or posedge clk) begin : _leds
    if (srst_n == 1'b0) begin
      pa_en   <= 1'b0;
      clipped <= 1'b0;
      clicked <= 1'b0;
      led_n   <= '1;
    end
    else begin
      pa_en   <= 1'b1;
      clipped <= clipped | (opl_valid & clip);
      clicked <= clicked | underrun;
      led_n   <= ~{clicked, clipped, opl_led};
    end
  end : _leds

endmodule : lab_19_5

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 19: Soundblaster
// -----------------------------------------------------------------------------
