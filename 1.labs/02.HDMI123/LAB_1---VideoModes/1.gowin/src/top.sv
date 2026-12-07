// SPDX-FileCopyrightText: 2022-2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   HDMI lab 1: video modes. The test pattern of lab 0, in the TV mode:
//   1280x720 CEA-861 (MODE_1280X720_CEA, 74.25 MHz). Change MODE to try the
//   others (hdmi_pkg); hdmi_backend and fpga_hdmi_pll follow it. The
//   white frame shows whether the monitor shows every pixel.
//    - S2 held: the square stands still
//    - S1: the square goes back to the top left corner
//    - LED0..LED5: a frame counter (LED0 toggles every 32 frames)
//==========================================================================

module top
  import hdmi_pkg::*;
#(
    parameter video_mode_e MODE = MODE_1280X720_CEA  // hdmi_pkg: the video modes
) (
    input  logic       clk_27,      // 27 MHz oscillator
    input  logic [1:0] btn,         // S1 (btn[0]), S2 (btn[1]): 1 while pressed
    output logic [5:0] led_n,       // LED0..LED5: 0 lights

    output logic       hdmi_clk_p,  // HDMI connector
    output logic       hdmi_clk_n,
    output logic [2:0] hdmi_dat_p,
    output logic [2:0] hdmi_dat_n
);

  logic clk_pix;
  logic srst_n;
  pos_t x;
  pos_t y;
  pix_t pix;
  logic frame_done;

  hdmi_backend #(
      .MODE (MODE)
  ) u_hdmi (
      .clk_27     (clk_27),
      .clk_pix    (clk_pix),
      .srst_n     (srst_n),
      .x          (x),
      .y          (y),
      .pix        (pix),
      .frame_done (frame_done),
      .hdmi_clk_p (hdmi_clk_p),
      .hdmi_clk_n (hdmi_clk_n),
      .hdmi_dat_p (hdmi_dat_p),
      .hdmi_dat_n (hdmi_dat_n)
  );

  // the buttons, synchronized to clk_pix
  logic [1:0] btn_meta;
  logic [1:0] btn_sync;

  always_ff @(negedge srst_n or posedge clk_pix) begin
    if (srst_n == 1'b0) begin
      btn_meta <= '0;
      btn_sync <= '0;
    end
    else begin
      btn_meta <= btn;
      btn_sync <= btn_meta;
    end
  end

  hdmi_test_pattern #(
      .MODE (MODE)
  ) u_pattern (
      .clk        (clk_pix),
      .srst_n     (srst_n),
      .x          (x),
      .y          (y),
      .frame_done (frame_done),
      .freeze     (btn_sync[1]),
      .home       (btn_sync[0]),
      .pix        (pix)
  );

  // the frame counter on the LEDs
  logic [10:0] frames;

  always_ff @(negedge srst_n or posedge clk_pix) begin
    if (srst_n == 1'b0) begin
      frames <= '0;
      led_n  <= '1;
    end
    else begin
      if (frame_done == 1'b1) begin
        frames <= frames + 1'b1;
      end
      led_n <= ~frames[10:5];
    end
  end

endmodule : top

// -----------------------------------------------------------------------------
// Project:     eduBOS5 HDMI labs
// Description: HDMI video on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
