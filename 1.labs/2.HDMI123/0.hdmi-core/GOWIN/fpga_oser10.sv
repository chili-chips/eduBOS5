// SPDX-FileCopyrightText: 2022-2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Gowin OSER10: a 10:1 serializer in the output pad. It takes d once per
//   clk_pix and sends its 10 bits, d[0] first, on both edges of clk_ser
//   (5x clk_pix).
//==========================================================================

module fpga_oser10 (
    input  logic       srst_n,   // reset, synchronized to clk_pix
    input  logic       clk_pix,  // parallel clock
    input  logic       clk_ser,  // serial clock: 5x clk_pix
    input  logic [9:0] d,

    output logic       q
);

  logic  srst;
  assign srst = ~srst_n;

  OSER10 #(
      .GSREN ("false"),
      .LSREN ("true")
  ) u_oser10 (
      .Q     (q),
      .D0    (d[0]),
      .D1    (d[1]),
      .D2    (d[2]),
      .D3    (d[3]),
      .D4    (d[4]),
      .D5    (d[5]),
      .D6    (d[6]),
      .D7    (d[7]),
      .D8    (d[8]),
      .D9    (d[9]),
      .PCLK  (clk_pix),
      .FCLK  (clk_ser),
      .RESET (srst)
  );

endmodule : fpga_oser10

// -----------------------------------------------------------------------------
// Project:     eduBOS5 HDMI labs
// Description: HDMI video on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
