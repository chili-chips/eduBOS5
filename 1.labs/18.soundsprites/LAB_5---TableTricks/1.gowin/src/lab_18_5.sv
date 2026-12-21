// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 18, part 5: tricks for sine tables, to hear. A tone glides from 110
// to 440 Hz and back. S1 picks how its sine is made:
//   0  the table: 256 entries a quarter, stored as sin - x
//   1  the same table, its phase dithered
//   2  coarse and fine tables
//   3  the table and a Taylor step
// S2: hear only the error, x 64: the sine less lab 15's sine_interp, which
// is within 1 of the true one. The table's error whistles, the dither's
// hisses, the other two are almost silent.
//==========================================================================

module lab_18_5 #(
    parameter int GLIDE_RATE = 1,       // the glide's speed; a bench plays it faster
    parameter int FIFO_AW    = 5,       // a FIFO of 32 samples, 1.3 ms
    parameter int TICK_CLKS  = 540_000  // button samples: every 5 ms
) (
    input  logic       clk_27,    // 27 MHz oscillator
    input  logic       btn_s1,    // S1, S2: 1 while pressed
    input  logic       btn_s2,

    output logic       i2s_bclk,  // to the MAX98357A
    output logic       i2s_lrck,
    output logic       i2s_din,
    output logic       pa_en,

    output logic [5:0] led_n      // LED0..LED5: 0 lights
);

  localparam int TICK_W    = $clog2(TICK_CLKS);
  localparam int BCLK_HALF = 70;                 // 24 107 Hz, as eduSOC

  //--------------------------------------
  // Clock and reset: 27 MHz x 4. The reset holds until the PLL locks
  //--------------------------------------
  logic clk;
  logic srst_n;

  fpga_pll u_pll (
      .clk_27    (clk_27),
      .force_rst (1'b0),
      .srst_n    (srst_n),
      .clk       (clk)
  );

  //--------------------------------------
  // S1 and S2: a tick every 5 ms for the debouncers, one pulse a press
  //--------------------------------------
  logic [TICK_W-1:0] tick_cnt;
  logic              btn_tick;
  logic              s1_press;
  logic              s2_press;

  always_ff @(negedge srst_n or posedge clk) begin : _tick
    if (srst_n == 1'b0) begin
      tick_cnt <= '0;
      btn_tick <= 1'b0;
    end
    else begin
      btn_tick <= (tick_cnt == TICK_W'(TICK_CLKS - 1));
      if (tick_cnt == TICK_W'(TICK_CLKS - 1)) begin
        tick_cnt <= '0;
      end
      else begin
        tick_cnt <= tick_cnt + 1'b1;
      end
    end
  end : _tick

  button_press u_s1 (
      .clk    (clk),
      .srst_n (srst_n),
      .tick   (btn_tick),
      .btn    (btn_s1),
      .press  (s1_press)
  );

  button_press u_s2 (
      .clk    (clk),
      .srst_n (srst_n),
      .tick   (btn_tick),
      .btn    (btn_s2),
      .press  (s2_press)
  );

  //--------------------------------------
  // The knobs: the sine (S1) and its error (S2)
  //--------------------------------------
  logic [1:0] sel;
  logic       err_on;

  always_ff @(negedge srst_n or posedge clk) begin : _knobs
    if (srst_n == 1'b0) begin
      sel    <= '0;
      err_on <= 1'b0;
    end
    else begin
      if (s1_press == 1'b1) begin
        sel <= sel + 1'b1;
      end
      if (s2_press == 1'b1) begin
        err_on <= ~err_on;
      end
    end
  end : _knobs

  //--------------------------------------
  // The tone: its step glides up for 8 s, then down
  //--------------------------------------
  localparam logic [31:0] STEP_LOW  = 32'd19_598_000;    // 110 Hz x 2^32 / 24 107
  localparam logic [31:0] STEP_HIGH = 32'd78_392_000;    // 440 Hz
  localparam logic [31:0] GLIDE     = 305 * GLIDE_RATE;  // a sample

  logic        tick;
  logic [31:0] phase;
  logic [31:0] step;
  logic        down;

  always_ff @(negedge srst_n or posedge clk) begin : _tone
    if (srst_n == 1'b0) begin
      phase <= '0;
      step  <= STEP_LOW;
      down  <= 1'b0;
    end
    else if (tick == 1'b1) begin
      phase <= phase + step;
      step  <= down ? step - GLIDE : step + GLIDE;
      if (step >= STEP_HIGH) begin
        down <= 1'b1;
      end
      else if (step <= STEP_LOW) begin
        down <= 1'b0;
      end
    end
  end : _tone

  //--------------------------------------
  // The four sines, and lab 15's best to compare with
  //--------------------------------------
  logic        [15:0] age;  // a one, a clock further each clock after tick
  logic signed [15:0] s_table;
  logic signed [15:0] s_dither;
  logic signed [15:0] s_sunder;
  logic signed [15:0] s_taylor;
  logic signed [15:0] s_ref;
  logic signed [15:0] sine;
  logic signed [16:0] err;
  logic signed [22:0] err64;
  logic signed [15:0] loud;  // the error x 64, clipped
  logic signed [15:0] y;
  logic               done;

  sine_less_x u_table (
      .clk    (clk),
      .srst_n (srst_n),
      .phase  (phase[31:22]),
      .sine   (s_table)
  );

  sine_dither u_dither (
      .clk    (clk),
      .srst_n (srst_n),
      .vld    (age[0]),
      .phase  (phase),
      .sine   (s_dither)
  );

  sine_sunder u_sunder (
      .clk    (clk),
      .srst_n (srst_n),
      .phase  (phase[31:18]),
      .sine   (s_sunder)
  );

  sine_taylor u_taylor (
      .clk    (clk),
      .srst_n (srst_n),
      .vld    (age[0]),
      .phase  (phase[31:12]),
      .sine   (s_taylor)
  );

  sine_interp u_ref (
      .clk    (clk),
      .srst_n (srst_n),
      .phase  (phase[31:12]),
      .sine   (s_ref)
  );

  always_comb begin : _pick
    unique case (sel)
      2'd1:    sine = s_dither;
      2'd2:    sine = s_sunder;
      2'd3:    sine = s_taylor;
      default: sine = s_table;
    endcase
  end : _pick

  assign err64 = 23'(err) <<< 6;
  assign loud  = (err64 > 23'sd32767) ? 16'sd32767 :
                 (err64 < -23'sd32767) ? -16'sd32767 : 16'(err64);

  // the sines are all there 8 clocks after the phase
  always_ff @(negedge srst_n or posedge clk) begin : _sample
    if (srst_n == 1'b0) begin
      age  <= '0;
      err  <= '0;
      y    <= '0;
      done <= 1'b0;
    end
    else begin
      age  <= {age[14:0], tick};
      done <= age[15];
      if (age[14] == 1'b1) begin
        err <= 17'(sine) - 17'(s_ref);
      end
      if (age[15] == 1'b1) begin  // the tone at half its size: 16383
        y <= err_on ? loud : sine >>> 1;
      end
    end
  end : _sample

  //--------------------------------------
  // Keep the FIFO full: a sample at a time, while there is room for it
  //--------------------------------------
  logic             inflight;  // a sample is being made
  logic [FIFO_AW:0] level;
  logic             underrun;

  always_ff @(negedge srst_n or posedge clk) begin : _feed
    if (srst_n == 1'b0) begin
      tick     <= 1'b0;
      inflight <= 1'b0;
    end
    else begin
      tick <= 1'b0;
      if ((inflight == 1'b0) && (level < (FIFO_AW + 1)'(2 ** FIFO_AW - 1))) begin
        tick     <= 1'b1;
        inflight <= 1'b1;
      end
      if (done == 1'b1) begin
        inflight <= 1'b0;
      end
    end
  end : _feed

  i2s_master #(
      .BCLK_HALF (BCLK_HALF),
      .AW        (FIFO_AW)
  ) u_i2s (
      .clk      (clk),
      .srst_n   (srst_n),
      .wr       (done),
      .wr_data  ({y, y}),
      .full     (  /*LINT:OK*/),  // the feed watches the level
      .level    (level),
      .underrun (underrun),
      .bclk     (i2s_bclk),
      .lrck     (i2s_lrck),
      .sdata    (i2s_din)
  );

  //--------------------------------------
  // The amplifier on, and the LEDs, low lights
  //--------------------------------------
  logic clicked;

  always_ff @(negedge srst_n or posedge clk) begin : _leds
    if (srst_n == 1'b0) begin
      pa_en   <= 1'b0;
      clicked <= 1'b0;
      led_n   <= '1;
    end
    else begin
      pa_en   <= 1'b1;
      clicked <= clicked | underrun;
      led_n   <= ~{clicked, 2'b00, err_on, sel};
    end
  end : _leds

endmodule : lab_18_5

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 18: soundsprites
// -----------------------------------------------------------------------------
