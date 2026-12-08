// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// A video source for the models' example: eight colour bars with their
// syncs and data enable, as an LCD or a VGA DAC takes them. Each line:
// the picture, front porch, sync, back porch; each frame the same in lines.
// The bars, left to right: white, yellow, cyan, green, magenta, red, blue,
// black. The syncs are active low; every output comes from a flop.
//==========================================================================

module pattern_gen #(
    parameter int H_PIC  = 64,  // pixels of the picture; 8 x a power of 2
    parameter int H_FP   = 4,
    parameter int H_SYNC = 8,
    parameter int H_BP   = 4,
    parameter int V_PIC  = 48,  // lines of the picture
    parameter int V_FP   = 2,
    parameter int V_SYNC = 2,
    parameter int V_BP   = 2
) (
    input  logic        clk,     // the pixel clock
    input  logic        arst_n,
    output logic        de,      // a pixel of the picture
    output logic        hs_n,
    output logic        vs_n,
    output logic [23:0] rgb      // red, green, blue
);

  localparam int H_TOTAL = H_PIC + H_FP + H_SYNC + H_BP;
  localparam int V_TOTAL = V_PIC + V_FP + V_SYNC + V_BP;
  localparam int BAR_W   = H_PIC / 8;
  localparam int XW      = $clog2(H_TOTAL);
  localparam int YW      = $clog2(V_TOTAL);

  //--------------------------------------------------------
  // the raster: x along a line, y down the frame
  //--------------------------------------------------------
  logic [XW-1:0] x;
  logic [YW-1:0] y;
  logic x_last, y_last;

  assign x_last = (x == XW'(H_TOTAL - 1));
  assign y_last = (y == YW'(V_TOTAL - 1));

  always_ff @(negedge arst_n or posedge clk) begin : _raster
    if (arst_n == 1'b0) begin
      x <= '0;
      y <= '0;
    end
    else if (x_last == 1'b1) begin
      x <= '0;
      y <= (y_last == 1'b1) ? '0 : y + YW'(1);
    end
    else begin
      x <= x + XW'(1);
    end
  end : _raster

  //--------------------------------------------------------
  // the pins, a clock after the raster
  //--------------------------------------------------------
  logic pic, hs_on, vs_on;
  logic [2:0] bar;

  assign pic   = (x < XW'(H_PIC)) & (y < YW'(V_PIC));
  assign hs_on = (x >= XW'(H_PIC + H_FP)) & (x < XW'(H_PIC + H_FP + H_SYNC));
  assign vs_on = (y >= YW'(V_PIC + V_FP)) & (y < YW'(V_PIC + V_FP + V_SYNC));
  assign bar   = 3'(x / XW'(BAR_W));

  always_ff @(negedge arst_n or posedge clk) begin : _pins
    if (arst_n == 1'b0) begin
      de   <= 1'b0;
      hs_n <= 1'b1;
      vs_n <= 1'b1;
    end
    else begin
      de   <= pic;
      hs_n <= ~hs_on;
      vs_n <= ~vs_on;
    end
  end : _pins

  // the colour: red on bars 0, 1, 4, 5; green on 0 to 3; blue on 0, 2, 4, 6
  always_ff @(posedge clk) begin : _rgb
    rgb <= {{8{~bar[1] & pic}}, {8{~bar[2] & pic}}, {8{~bar[0] & pic}}};
  end : _rgb

endmodule : pattern_gen

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
