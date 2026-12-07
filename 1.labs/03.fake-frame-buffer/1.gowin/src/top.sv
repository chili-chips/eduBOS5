// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 3, fake frame buffer: the screen comes from memory, not from a
//   formula. hdmi_backend scans the screen; fake_frame_buffer (0.ffb-core)
//   gives each pixel from its map and character set; line_fsm, a hardware
//   writer, paints the characters and moves a line of them down the
//   screen. 1280x720: 40x30 tiles of 32x24 pixels.
//    - S1: start again: clear the screen, the line back to the top
//    - S2 held: pause
//    - LED0..LED4: the line's tile row, in binary; LED5: on while paused
//==========================================================================

module top
  import hdmi_pkg::*;
  import ffb_pkg::*;
#(
    parameter video_mode_e MODE        = MODE_1280X720_RB2,  // 1280 pixels across: 40 x 32
    parameter int          STEP_FRAMES = 6                   // frames per step of the line
) (
    input  logic       clk_27,      // 27 MHz oscillator
    input  logic [1:0] btn,         // S1 (btn[0]), S2 (btn[1]): 1 while pressed
    output logic [5:0] led_n,       // LED0..LED5: 0 lights

    output logic       hdmi_clk_p,  // HDMI connector
    output logic       hdmi_clk_n,
    output logic [2:0] hdmi_dat_p,
    output logic [2:0] hdmi_dat_n
);

  localparam int AW    = ffb_aw(FFB_COLS, FFB_ROWS, FFB_N_CHARS, FFB_TILE_W, FFB_TILE_H);
  localparam int DW    = 3 * FFB_COLOR_W;
  localparam int ROW_W = ffb_bits(FFB_ROWS);

  logic clk_pix;
  logic srst_n;
  pos_t x;
  pos_t y;
  pix_t pix;

  hdmi_backend #(
      .MODE (MODE)
  ) u_hdmi (
      .clk_27     (clk_27),
      .clk_pix    (clk_pix),
      .srst_n     (srst_n),
      .x          (x),
      .y          (y),
      .pix        (pix),
      .frame_done (  /*LINT:OK*/),  // the frame buffer's vblank says when to write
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

  //--------------------------------------
  // The frame buffer and its writer
  //--------------------------------------
  logic             vblank;
  logic             req;
  logic             we;
  logic [   AW-1:0] addr;
  logic [   DW-1:0] wdata;
  logic [ROW_W-1:0] line_row;

  fake_frame_buffer #(
      .MODE (MODE)
  ) u_ffb (
      .clk    (clk_pix),
      .srst_n (srst_n),
      .x      (x),
      .y      (y),
      .pix    (pix),
      .vblank (vblank),
      .req    (req),
      .we     (we),
      .addr   (addr),
      .wdata  (wdata),
      .rdata  (  /*LINT:OK*/)  // the FSM only writes
  );

  line_fsm #(
      .STEP_FRAMES (STEP_FRAMES)
  ) u_fsm (
      .clk      (clk_pix),
      .srst_n   (srst_n),
      .vblank   (vblank),
      .pause    (btn_sync[1]),
      .restart  (btn_sync[0]),
      .req      (req),
      .we       (we),
      .addr     (addr),
      .wdata    (wdata),
      .line_row (line_row)
  );

  always_ff @(negedge srst_n or posedge clk_pix) begin
    if (srst_n == 1'b0) begin
      led_n <= '1;
    end
    else begin
      led_n <= ~{btn_sync[1], line_row};  // 30 rows: 5 bits
    end
  end

endmodule : top

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: fake frame buffer: a tile frame buffer for HDMI
// -----------------------------------------------------------------------------
