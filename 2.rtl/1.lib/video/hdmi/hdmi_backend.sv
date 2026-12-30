// SPDX-FileCopyrightText: 2022-2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   HDMI (DVI) video back end: the clocks, the screen time base, the TMDS
//   encoders, serializers and LVDS outputs, for the video mode MODE
//   (hdmi_pkg). The front end (each lab's top) only paints: for the
//   screen position x, y it returns the colour of that pixel, pix, in the
//   same clock (combinational logic).
//
//   Pipeline, in clk_pix clocks:
//     clock 0  x, y count; the front end paints pix for x, y
//     clock 1  pix, hsync, vsync, blank, all for that x, y, registered
//     clock 2  TMDS symbols, registered (hdmi_tmds_enc)
//     then     the serializers send each symbol in the next clocks
//   frame_done pulses one clock when the visible part of a frame is done
//   (x = 0 of the first line below the screen): the front end can move
//   things then, and the next frame shows them whole.
//==========================================================================

module hdmi_backend
  import hdmi_pkg::*;
#(
    parameter video_mode_e MODE = MODE_1280X720_RB2
) (
    input  logic       clk_27,      // the board's 27 MHz oscillator
    output logic       clk_pix,     // the pixel clock
    output logic       srst_n,      // reset, synchronized to clk_pix

    output pos_t       x,           // the screen position being painted
    output pos_t       y,
    input  pix_t       pix,         // its colour, from the front end
    output logic       frame_done,  // pulse: the visible part of a frame is done

    output logic       hdmi_clk_p,  // to the HDMI connector
    output logic       hdmi_clk_n,
    output logic [2:0] hdmi_dat_p,
    output logic [2:0] hdmi_dat_n
);

  localparam vmode_t T = vmode(MODE);

  //--------------------------------------
  // Clocks: the pixel clock and the 5x serial clock
  //--------------------------------------
  logic clk_ser;  // 5x clk_pix: the serializers send 2 bits per clock

  fpga_hdmi_pll #(
      .MODE (MODE)
  ) u_pll (
      .clk_27  (clk_27),
      .srst_n  (srst_n),
      .clk_ser (clk_ser),
      .clk_pix (clk_pix)
  );

  //--------------------------------------
  // Screen time base
  //--------------------------------------
  logic hsync;
  logic vsync;
  logic blank;
  pix_t pix_q;  // pix of the x, y that hsync, vsync and blank are for

  always_ff @(negedge srst_n or posedge clk_pix) begin
    if (srst_n == 1'b0) begin
      x          <= '0;
      y          <= '0;
      hsync      <= ~T.h.pol;
      vsync      <= ~T.v.pol;
      blank      <= 1'b1;
      frame_done <= 1'b0;
      pix_q      <= '0;
    end
    else begin
      if (x == T.h.total - 1'b1) begin
        x <= '0;
        if (y == T.v.total - 1'b1) begin
          y <= '0;
        end
        else begin
          y <= y + 1'b1;
        end
      end
      else begin
        x <= x + 1'b1;
      end

      if ((x >= T.h.active + T.h.front) && (x < T.h.active + T.h.front + T.h.sync)) begin
        hsync <= T.h.pol;
      end
      else begin
        hsync <= ~T.h.pol;
      end

      if ((y >= T.v.active + T.v.front) && (y < T.v.active + T.v.front + T.v.sync)) begin
        vsync <= T.v.pol;
      end
      else begin
        vsync <= ~T.v.pol;
      end

      blank      <= (x >= T.h.active) | (y >= T.v.active);
      frame_done <= (x == '0) & (y == T.v.active);
      pix_q      <= pix;
    end
  end

  //--------------------------------------
  // TMDS: encoders, serializers, LVDS outputs. Channel 0 carries blue and,
  // in the blanking, the syncs
  //--------------------------------------
  logic   [2:0][1:0] ctl;
  color_t [2:0]      dat;
  tmds_t  [2:0]      tmds;
  logic   [2:0]      ser;

  assign ctl[0] = {vsync, hsync};
  assign ctl[1] = 2'b00;
  assign ctl[2] = 2'b00;
  assign dat[0] = pix_q.b;
  assign dat[1] = pix_q.g;
  assign dat[2] = pix_q.r;

  for (genvar i = 0; i < 3; i++) begin : g_ch
    hdmi_tmds_enc u_enc (
        .clk    (clk_pix),
        .srst_n (srst_n),
        .blank  (blank),
        .ctl    (ctl[i]),
        .dat    (dat[i]),
        .tmds   (tmds[i])
    );

    fpga_oser10 u_ser (
        .srst_n  (srst_n),
        .clk_pix (clk_pix),
        .clk_ser (clk_ser),
        .d       (tmds[i]),
        .q       (ser[i])
    );

    fpga_olvds u_obuf (
        .i  (ser[i]),
        .o  (hdmi_dat_p[i]),
        .ob (hdmi_dat_n[i])
    );
  end : g_ch

  // the TMDS clock: one pixel clock period per symbol, 5 bits high, 5 low
  logic ser_clk;

  fpga_oser10 u_ser_clk (
      .srst_n  (srst_n),
      .clk_pix (clk_pix),
      .clk_ser (clk_ser),
      .d       (10'b00000_11111),
      .q       (ser_clk)
  );

  fpga_olvds u_obuf_clk (
      .i  (ser_clk),
      .o  (hdmi_clk_p),
      .ob (hdmi_clk_n)
  );

endmodule : hdmi_backend

// -----------------------------------------------------------------------------
// Project:     eduBOS5 HDMI labs
// Description: HDMI video on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
