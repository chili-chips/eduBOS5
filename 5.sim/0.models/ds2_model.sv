// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// A DS2 (PlayStation 2) gamepad: SPI mode 3, LSB first; CMD sampled on the
// rising CLK edge, DAT set on the falling one, while ATT is low. A frame:
//   in  01 42 00 ...  out ff ID 5a buttons(2) [rx ry lx ly]
// ID 0x41 digital, 0x73 analog, 0xf3 in config mode. 0x43 (byte 3: 1 in,
// 0 out) enters and leaves the config mode; 0x44 (byte 3: 1 analog) sets the
// mode there. The bench sets buttons (active low) and the sticks.
//==========================================================================

module ds2_model (
    input  logic clk,
    input  logic att_n,
    input  logic cmd,
    output logic dat
);
  logic [15:0] buttons = '1;  // active low
  logic [ 7:0] rx = 8'h80, ry = 8'h80, lx = 8'h80, ly = 8'h80;
  logic        analog = 1'b0, config_mode = 1'b0;
  int          polls = 0;

  logic [7:0] in_b[16];  // the frame's command bytes
  logic [7:0] sh = '0, out = 8'hff;
  int nbit = 0, nbyte = 0;

  function automatic logic [7:0] id();
    return config_mode ? 8'hf3 : analog ? 8'h73 : 8'h41;
  endfunction

  // the byte to send as byte n of the frame
  function automatic logic [7:0] resp(input int n);
    if (n == 1) begin
      return id();
    end
    if (n == 2) begin
      return 8'h5a;
    end
    if (config_mode || in_b[1] != 8'h42) begin
      return 8'h00;
    end
    unique case (n)
      3: return buttons[7:0];
      4: return buttons[15:8];
      5: return rx;
      6: return ry;
      7: return lx;
      8: return ly;
      default: return 8'h00;
    endcase
  endfunction

  initial dat = 1'b1;

  always @(negedge att_n) begin
    nbit  = 0;
    nbyte = 0;
    out   = 8'hff;  // byte 0
  end

  always @(negedge clk) begin
    if (att_n == 1'b0) begin
      dat = out[nbit];
    end
  end

  always @(posedge clk) begin
    if (att_n == 1'b0) begin
      sh = {cmd, sh[7:1]};
      if (++nbit == 8) begin
        if (nbyte < 16) begin
          in_b[nbyte] = sh;
        end
        nbit = 0;
        nbyte++;
        out = resp(nbyte);
      end
    end
  end

  always @(posedge att_n) begin
    dat = 1'b1;
    if (nbyte >= 4) begin
      if (in_b[1] == 8'h42) begin
        polls++;
      end
      else if (in_b[1] == 8'h43) begin
        config_mode = in_b[3][0];
      end
      else if (in_b[1] == 8'h44 && config_mode) begin
        analog = in_b[3][0];
      end
    end
  end
endmodule : ds2_model

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
