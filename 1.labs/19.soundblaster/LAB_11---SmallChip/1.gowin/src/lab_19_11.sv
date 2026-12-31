// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 19, part 11: the small OPL3 (2.rtl/1.lib/audio/opl3.CHILI), on the
//   Tang Nano 20K. A player in the CPU's place plays lab 19's test music
//   into the OPL3. Its outputs A and B, left and right as on a Sound
//   Blaster, are summed to mono and go over lab 14's I2S master to the
//   MAX98357A amplifier. C and D are not wired, as on the card.
//
//     27 MHz -> fpga_pll -> clk (108 MHz), srst_n
//     vgm_player -> host bus -> opl3 -> A + B, clipped -> FIFO -> i2s_master
//
//   One clock for all, the eduSOC's. The OPL3 makes a sample every 2176
//   clocks: 49 632 Hz, part 8's rate. The I2S frame is 64 x 34 clocks,
//   the same 2176, so the FIFO never runs dry.
//
//   - LED0..LED3: key on, channels 0 to 3
//   - LED4: the mono sum was clipped once
//   - LED5: the FIFO ran empty once (a click)
//==========================================================================

module lab_19_11
  import opl3_pkg::*;
  import opl3_regs_pkg::*;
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

  localparam int SAMPLE_CLKS = 2176;              // 108 MHz / 49 632 Hz
  localparam int I2S_HALF    = SAMPLE_CLKS / 64;  // 34: a frame a sample
  localparam int FIFO_AW     = 3;

  //--------------------------------------
  // Clock and reset
  //--------------------------------------
  logic clk;
  logic srst_n;

  // 27 x 4 = 108 MHz, fpga_pll's default
  fpga_pll u_pll (
      .clk_27    (clk_27),
      .force_rst (1'b0),
      .srst_n    (srst_n),
      .clk       (clk)
  );

  //--------------------------------------
  // The player and the OPL3
  //--------------------------------------
  logic            cs_n;
  logic            wr_n;
  logic      [1:0] address;
  logic      [7:0] din;
  logic            opl_valid;
  opl3_out_t       opl_out;
  logic      [3:0] opl_led;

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
  opl3 #(
      .SAMPLE_CLKS (SAMPLE_CLKS)
  ) u_opl3 (
      .clk          (clk),
      .ic_n         (srst_n),
      .ce           (1'b1),
      .cs_n         (cs_n),
      .wr_n         (wr_n),
      .address      (address),
      .din          (din),
      .dout         (  /*LINT:OK*/),
      .irq_n        (  /*LINT:OK*/),
      .sample_valid (opl_valid),
      .sample       (opl_out),
      .led          (opl_led)
  );

  //--------------------------------------
  // Mono: A + B, clipped to 16 bits
  //--------------------------------------
  sample_t            left;
  sample_t            right;
  logic signed [16:0] sum;
  sample_t            mono;
  logic               clip;

  assign left  = opl_out[OUT_A];
  assign right = opl_out[OUT_B];
  assign sum   = 17'(left) + 17'(right);
  assign clip  = (sum[16] != sum[15]);
  assign mono  = (clip == 1'b0) ? sum[15:0] : (sum[16] ? 16'sh8000 : 16'sh7fff);

  // C and D: not wired, as on a Sound Blaster
  logic unused_cd;

  assign unused_cd = ^{opl_out[OUT_C], opl_out[OUT_D]};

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

endmodule : lab_19_11

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 19: Soundblaster
// -----------------------------------------------------------------------------
