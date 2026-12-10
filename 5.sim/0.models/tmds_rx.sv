// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// A model of a DVI/HDMI receiver: the TMDS pairs at the board's pins back
// to pixels, as a monitor gets them (DVI 1.0, 3.3.3).
//   1. the pixel clock: the TMDS clock pair (five ones, five zeros a pixel)
//      gives the period; each data pair is sampled ten times a pixel, at
//      the middle of each bit
//   2. word alignment, as a real receiver does it: the ten bits of a symbol
//      may start at any of ten bits; the receiver tries the next one until
//      the control symbols of the blanking show up on blue
//   3. decoding: a control symbol on blue is the blanking (its two bits
//      are the syncs); any other symbol is a pixel, 8 bits a colour
// Out: one decoded pixel a rising edge of pix_clk. Feed video_png.sv to see
// the picture.
// DVI only: an HDMI data island (TERC4) would show as pixels in the
// blanking.
//==========================================================================

module tmds_rx #(
    parameter int LOCK_SYMBOLS = 8192  // no control symbol in this many: try the next alignment
) (
    input  logic        clk_p,   // the TMDS clock pair, its + side
    input  logic [ 2:0] dat_p,   // the data pairs, + side: blue, green, red
    output logic        pix_clk, // a rising edge a decoded pixel
    output logic        de,      // a pixel of the picture; 0: the blanking
    output logic        hs,      // the syncs, as sent (control bits c0, c1 on blue)
    output logic        vs,
    output logic [23:0] rgb,     // red, green, blue
    output logic        locked   // the word alignment found the blanking
);

  // the four control symbols: c1 c0 = 00, 01, 10, 11
  function automatic int ctl_of(logic [9:0] s);
    unique case (s)
      10'b11_0101_0100: return 0;
      10'b00_1010_1011: return 1;
      10'b01_0101_0100: return 2;
      10'b10_1010_1011: return 3;
      default:          return -1;
    endcase
  endfunction

  // a data symbol back to its byte
  function automatic logic [7:0] data_of(logic [9:0] s);
    logic [7:0] q, d;
    q    = s[9] ? ~s[7:0] : s[7:0];
    d[0] = q[0];
    for (int i = 1; i < 8; i++) begin
      d[i] = s[8] ? (q[i] ^ q[i-1]) : ~(q[i] ^ q[i-1]);
    end
    return d;
  endfunction

  realtime         t_last = 0.0ns, tpix = 0.0ns;
  logic [2:0][9:0] bits;  // this pixel's ten bits, each pair
  logic [2:0][9:0] prev;  // the last pixel's
  int              align = 0;  // where a symbol starts in the 20 bits
  int              no_ctl = 0;  // symbols since the last control symbol on blue

  initial begin
    pix_clk = 1'b0;
    de      = 1'b0;
    hs      = 1'b0;
    vs      = 1'b0;
    rgb     = '0;
    locked  = 1'b0;
    prev    = '0;
  end

  always @(posedge clk_p) begin : _sample
    realtime now, tbit;
    now = $realtime;
    if (t_last > 0.0ns) begin
      tpix = now - t_last;
    end
    t_last  = now;
    pix_clk = 1'b0;
    if (tpix > 0.0ns) begin
      tbit = tpix / 10.0;
      #(tbit / 2.0);
      for (int k = 0; k < 10; k++) begin
        for (int c = 0; c < 3; c++) begin
          bits[c][k] = dat_p[c];
        end
        if (k < 9) begin
          #(tbit);
        end
      end
      take();
    end
  end : _sample

  // one symbol a pair, from the bits of the last two pixels
  task automatic take();
    logic [2:0][9:0] sym;
    int              ctl;
    for (int c = 0; c < 3; c++) begin
      logic [19:0] w = {bits[c], prev[c]};  // bit 0 the oldest
      sym[c] = w[align+:10];
    end
    prev = bits;
    ctl  = ctl_of(sym[0]);
    if (ctl >= 0) begin
      no_ctl = 0;
      locked = 1'b1;
      de     = 1'b0;
      hs     = ctl[0];
      vs     = ctl[1];
    end
    else begin
      de  = 1'b1;
      rgb = {data_of(sym[2]), data_of(sym[1]), data_of(sym[0])};
      if (++no_ctl >= LOCK_SYMBOLS) begin  // no blanking: the next alignment
        no_ctl = 0;
        locked = 1'b0;
        align  = (align + 1) % 10;
      end
    end
    pix_clk = 1'b1;
  endtask

endmodule : tmds_rx

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
