// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 20, part 3: stretch, mirror, animation, over or under the tiles.
//   Lab 3's fake frame buffer and its line_fsm paint the tiles;
//   sprite_engine pastes the sprites over them, stretched and mirrored,
//   or under them; show_fsm sets up the show and moves it. No CPU.
//   1280x720.
//    - S1 held: every sprite behind the tiles
//    - S2 held: pause, the sprites and the line of tiles
//    - LED0: overflow; LED1: time over; LED4: S1; LED5: S2
//==========================================================================

module top
  import hdmi_pkg::*;
  import ffb_pkg::*;
  import spr_pkg::*;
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

  localparam int AW = ffb_aw(FFB_COLS, FFB_ROWS, FFB_N_CHARS, FFB_TILE_W, FFB_TILE_H);
  localparam int DW = 3 * FFB_COLOR_W;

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
      .frame_done (  /*LINT:OK*/),  // the vblanks say when to write
      .hdmi_clk_p (hdmi_clk_p),
      .hdmi_clk_n (hdmi_clk_n),
      .hdmi_dat_p (hdmi_dat_p),
      .hdmi_dat_n (hdmi_dat_n)
  );

  // the buttons, synchronized to clk_pix
  logic [1:0] btn_meta;
  logic [1:0] btn_sync;
  logic       behind_all;
  logic       pause;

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

  assign behind_all = btn_sync[0];
  assign pause      = btn_sync[1];

  //--------------------------------------
  // The tiles: lab 3's frame buffer and its writer
  //--------------------------------------
  pix_t          tile_pix;
  logic          ffb_vblank;
  logic          ffb_req;
  logic          ffb_we;
  logic [AW-1:0] ffb_addr;
  logic [DW-1:0] ffb_wdata;

  fake_frame_buffer #(
      .MODE (MODE)
  ) u_ffb (
      .clk    (clk_pix),
      .srst_n (srst_n),
      .x      (x),
      .y      (y),
      .pix    (tile_pix),
      .vblank (ffb_vblank),
      .req    (ffb_req),
      .we     (ffb_we),
      .addr   (ffb_addr),
      .wdata  (ffb_wdata),
      .rdata  (  /*LINT:OK*/)  // the FSM only writes
  );

  line_fsm #(
      .STEP_FRAMES (STEP_FRAMES)
  ) u_line (
      .clk      (clk_pix),
      .srst_n   (srst_n),
      .vblank   (ffb_vblank),
      .pause    (pause),
      .restart  (1'b0),
      .req      (ffb_req),
      .we       (ffb_we),
      .addr     (ffb_addr),
      .wdata    (ffb_wdata),
      .line_row (  /*LINT:OK*/)  // the LEDs show the sprites
  );

  //--------------------------------------
  // The sprites and their writer
  //--------------------------------------
  logic      spr_vblank;
  logic      overflow;
  logic      time_over;
  logic      spr_req;
  logic      spr_we;
  spr_addr_t spr_addr;
  spr_data_t spr_wdata;

  sprite_engine #(
      .MODE (MODE)
  ) u_spr (
      .clk       (clk_pix),
      .srst_n    (srst_n),
      .x         (x),
      .y         (y),
      .tile_pix  (tile_pix),
      .pix       (pix),
      .vblank    (spr_vblank),
      .overflow  (overflow),
      .time_over (time_over),
      .req       (spr_req),
      .we        (spr_we),
      .addr      (spr_addr),
      .wdata     (spr_wdata),
      .rdata     (  /*LINT:OK*/)  // the FSM only writes
  );

  show_fsm #(
      .MODE (MODE)
  ) u_show (
      .clk        (clk_pix),
      .srst_n     (srst_n),
      .vblank     (spr_vblank),
      .pause      (pause),
      .behind_all (behind_all),
      .req        (spr_req),
      .we         (spr_we),
      .addr       (spr_addr),
      .wdata      (spr_wdata)
  );

  always_ff @(negedge srst_n or posedge clk_pix) begin
    if (srst_n == 1'b0) begin
      led_n <= '1;
    end
    else begin
      led_n <= ~{pause, behind_all, 2'b00, time_over, overflow};
    end
  end

endmodule : top

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: videosprites: hardware sprites over the fake frame buffer
// -----------------------------------------------------------------------------
