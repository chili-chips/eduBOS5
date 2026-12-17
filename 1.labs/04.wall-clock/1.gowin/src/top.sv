// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 4, wall clock: the time of the RTC (the RTC lab, 01) in big seven-segment
//   digits on HDMI, through the fake frame buffer (lab 3). No CPU. Two
//   clocks:
//
//   system clock, 108 MHz (fpga_pll)        pixel clock, 60.48 MHz (hdmi_backend)
//     S1, S2 -> button_press                  hms_sync B -> clock_painter
//     rtc <-> clock_reader -> sec_to_hms        -> fake_frame_buffer
//       -> hms_sync A   ====== the time crosses ======>  -> hdmi_backend -> HDMI
//
//    - S1: + 1 hour; S2: + 1 minute (a minute past 59 moves the hour on)
//    - LED0..LED5: the seconds, in binary
//==========================================================================

module top
  import hdmi_pkg::*;
  import ffb_pkg::*;
  import csr_pkg::*;
  import clock_pkg::*;
#(
    parameter video_mode_e MODE = MODE_1280X720_RB2,  // 1280 pixels across: 40 x 32
    parameter int POLL_CLKS = 108_000,  // RTC reads: every 1 ms at 108 MHz
    parameter int TICK_CLKS = 540_000,  // button samples: every 5 ms
    parameter logic [63:0] START_SEC = '0,  // the time at power-up: 00:00:00
    parameter logic [29:0] START_NSEC = '0,
    parameter bit PIPE_CHECK = 1'b0  // 1: part 2 of the lab, a pipeline stage in clock_reader
) (
    input  logic       clk_27,      // 27 MHz oscillator
    input  logic [1:0] btn,         // S1 (btn[0]), S2 (btn[1]): 1 while pressed
    output logic [5:0] led_n,       // LED0..LED5: 0 lights

    output logic       hdmi_clk_p,  // HDMI connector
    output logic       hdmi_clk_n,
    output logic [2:0] hdmi_dat_p,
    output logic [2:0] hdmi_dat_n
);

  localparam int AW     = ffb_aw(FFB_COLS, FFB_ROWS, FFB_N_CHARS, FFB_TILE_W, FFB_TILE_H);
  localparam int DW     = 3 * FFB_COLOR_W;
  localparam int TICK_W = $clog2(TICK_CLKS);

  //======================================
  // The system clock: 27 MHz x 4, the RTC's 108 MHz
  //======================================
  logic clk;
  logic srst_n;

  fpga_pll u_pll (
      .clk_27    (clk_27),
      .force_rst (1'b0),
      .srst_n    (srst_n),
      .clk       (clk)
  );

  //--------------------------------------
  // The buttons: a tick every 5 ms for the debouncers, one pulse a press
  //--------------------------------------
  logic [TICK_W-1:0] tick_cnt;
  logic              tick;
  logic              add_hour;
  logic              add_min;

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      tick_cnt <= '0;
      tick     <= 1'b0;
    end
    else begin
      tick <= (tick_cnt == TICK_W'(TICK_CLKS - 1));
      if (tick_cnt == TICK_W'(TICK_CLKS - 1)) begin
        tick_cnt <= '0;
      end
      else begin
        tick_cnt <= tick_cnt + 1'b1;
      end
    end
  end

  button_press u_s1 (
      .clk    (clk),
      .srst_n (srst_n),
      .tick   (tick),
      .btn    (btn[0]),
      .press  (add_hour)
  );

  button_press u_s2 (
      .clk    (clk),
      .srst_n (srst_n),
      .tick   (tick),
      .btn    (btn[1]),
      .press  (add_min)
  );

  //--------------------------------------
  // The RTC and its reader; seconds to digits
  //--------------------------------------
  csr__out_t            to_rtc;
  csr__rtc__in_t        from_rtc;
  logic                 conv_start;
  logic          [63:0] conv_sec;
  logic                 conv_done;
  hms_t                 hms;
  logic          [ 5:0] ss;
  logic                 send;
  logic                 send_busy;

  rtc u_rtc (
      .arst_n   (srst_n),
      .clk      (clk),
      .from_csr (to_rtc),
      .to_csr   (from_rtc)
  );

  clock_reader #(
      .POLL_CLKS  (POLL_CLKS),
      .START_SEC  (START_SEC),
      .START_NSEC (START_NSEC),
      .PIPE_CHECK (PIPE_CHECK)
  ) u_reader (
      .clk        (clk),
      .srst_n     (srst_n),
      .add_hour   (add_hour),
      .add_min    (add_min),
      .to_rtc     (to_rtc),
      .from_rtc   (from_rtc),
      .conv_start (conv_start),
      .conv_sec   (conv_sec),
      .conv_done  (conv_done),
      .send       (send),
      .send_busy  (send_busy)
  );

  sec_to_hms u_conv (
      .clk    (clk),
      .srst_n (srst_n),
      .start  (conv_start),
      .sec    (conv_sec),
      .done   (conv_done),
      .hms    (hms),
      .ss     (ss)
  );

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      led_n <= '1;
    end
    else begin
      led_n <= ~ss;  // the seconds in binary
    end
  end

  //======================================
  // The pixel clock: HDMI, the frame buffer and its painter
  //======================================
  logic          clk_pix;
  logic          srst_pix_n;
  pos_t          x;
  pos_t          y;
  pix_t          pix;
  hms_t          hms_pix;
  logic          new_time;
  logic          vblank;
  logic          req;
  logic          we;
  logic [AW-1:0] addr;
  logic [DW-1:0] wdata;

  hdmi_backend #(
      .MODE (MODE)
  ) u_hdmi (
      .clk_27     (clk_27),
      .clk_pix    (clk_pix),
      .srst_n     (srst_pix_n),
      .x          (x),
      .y          (y),
      .pix        (pix),
      .frame_done (  /*LINT:OK*/),  // the frame buffer's vblank says when to write
      .hdmi_clk_p (hdmi_clk_p),
      .hdmi_clk_n (hdmi_clk_n),
      .hdmi_dat_p (hdmi_dat_p),
      .hdmi_dat_n (hdmi_dat_n)
  );

  //--------------------------------------
  // The time crosses from clk to clk_pix
  //--------------------------------------
  hms_sync u_sync (
      .clk_a    (clk),
      .srst_a_n (srst_n),
      .send     (send),
      .hms_a    (hms),
      .busy     (send_busy),
      .clk_b    (clk_pix),
      .srst_b_n (srst_pix_n),
      .hms_b    (hms_pix),
      .new_b    (new_time)
  );

  fake_frame_buffer #(
      .MODE (MODE)
  ) u_ffb (
      .clk    (clk_pix),
      .srst_n (srst_pix_n),
      .x      (x),
      .y      (y),
      .pix    (pix),
      .vblank (vblank),
      .req    (req),
      .we     (we),
      .addr   (addr),
      .wdata  (wdata),
      .rdata  (  /*LINT:OK*/)  // the painter only writes
  );

  clock_painter #(
      .MODE (MODE)
  ) u_painter (
      .clk      (clk_pix),
      .srst_n   (srst_pix_n),
      .vblank   (vblank),
      .hms      (hms_pix),
      .new_time (new_time),
      .req      (req),
      .we       (we),
      .addr     (addr),
      .wdata    (wdata)
  );

endmodule : top

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: wall clock: the RTC's time in big digits on HDMI
// -----------------------------------------------------------------------------
