// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   A generic SPI master: one byte out on MOSI and one in from MISO per
//   transfer, on SCK = clk / (2 x (div + 1)). CS_n follows the cs input:
//   the user frames a command of several bytes with it.
//
//   The mode by parameter: CPOL (SCK idle level), CPHA (0: sample on the
//   first SCK edge of a bit, 1: on the second), LSB_FIRST. The default is
//   mode 0, MSB first (SPI flash, SD card); the DS2 gamepad is mode 3, LSB
//   first.
//
//   Every pin has its flop at the pin (an IOB flop): SCK, MOSI and CS_n
//   come from flops that drive nothing else, a clock after the engine's own
//   SCK; MISO goes into a flop first. So the engine takes a MISO bit two
//   clocks after its own sampling edge: the pin's SCK edge was a clock
//   before, and MISO still holds the bit the slave set up for it. This
//   works for div >= 1 (half an SCK period >= 2 clocks) and a slave whose
//   MISO is valid within half an SCK period less a clock.
//==========================================================================

module spi_master #(
    parameter bit CPOL      = 1'b0,  // SCK while idle
    parameter bit CPHA      = 1'b0,  // 0: MISO sampled on the first edge of a bit
    parameter bit LSB_FIRST = 1'b0,  // 0: the most significant bit first
    parameter int DIV_W     = 8      // width of div
) (
    input  logic             arst_n,
    input  logic             clk,

    input  logic [DIV_W-1:0] div,      // half an SCK period: div + 1 clocks
    input  logic             cs,       // 1: CS_n low
    input  logic             start,    // one clock: send tx_data (ignored while busy)
    input  logic [      7:0] tx_data,
    output logic [      7:0] rx_data,  // the byte from MISO, valid when busy falls
    output logic             busy,

    output logic             sck,      // pins
    output logic             mosi,
    output logic             cs_n,
    input  logic             miso
);

  logic [DIV_W-1:0] cnt;  // clocks to the next SCK edge
  logic [      4:0] edges;  // SCK edges still to come in this byte, 16 to 0
  logic             xfer;  // a byte is on
  logic             sck_int;  // the engine's SCK: the pin's, a clock early
  logic             mosi_int;
  logic [      7:0] tx_sh;  // the bits still to send, next one at the out end
  logic [      1:0] smp;  // a sampling edge, 1 and 2 clocks ago
  logic             miso_pin;  // MISO, in its pin flop

  logic             edge_now;  // an SCK edge in this clock
  logic             leading;  // it is the first edge of a bit (edges even)
  logic             shift_out;  // the next bit goes to MOSI at this edge
  logic             sample;  // MISO is sampled at this edge

  assign edge_now  = xfer & (cnt == '0);
  assign leading   = ~edges[0];
  assign shift_out = edge_now & (CPHA ? leading : (~leading & (edges != 5'd1)));
  assign sample    = edge_now & (CPHA ? ~leading : leading);
  assign busy      = xfer | (|smp);

  function automatic logic [7:0] shifted(input logic [7:0] b, input logic in);
    return LSB_FIRST ? {in, b[7:1]} : {b[6:0], in};
  endfunction

  always_ff @(negedge arst_n or posedge clk) begin : _engine
    if (arst_n == 1'b0) begin
      cnt      <= '0;
      edges    <= '0;
      xfer     <= 1'b0;
      sck_int  <= CPOL;
      mosi_int <= 1'b0;
      tx_sh    <= '0;
      smp      <= '0;
      rx_data  <= '0;
    end
    else begin
      smp <= {smp[0], sample};
      if (smp[1] == 1'b1) begin
        rx_data <= shifted(rx_data, miso_pin);
      end

      if (xfer == 1'b0) begin
        sck_int <= CPOL;
        if ((start == 1'b1) && (busy == 1'b0)) begin
          xfer  <= 1'b1;
          cnt   <= div;
          edges <= 5'd16;
          tx_sh <= tx_data;
          if (CPHA == 1'b0) begin  // mode 0, 2: the first bit before the first edge
            mosi_int <= LSB_FIRST ? tx_data[0] : tx_data[7];
            tx_sh    <= shifted(tx_data, 1'b0);
          end
        end
      end
      else if (cnt != '0) begin
        cnt <= cnt - DIV_W'(1);
      end
      else begin  // an SCK edge
        cnt     <= div;
        sck_int <= ~sck_int;
        edges   <= edges - 5'd1;
        if (shift_out == 1'b1) begin
          mosi_int <= LSB_FIRST ? tx_sh[0] : tx_sh[7];
          tx_sh    <= shifted(tx_sh, 1'b0);
        end
        if (edges == 5'd1) begin
          xfer <= 1'b0;
        end
      end
    end
  end : _engine

  // the pins: a flop each, at the pin
  always_ff @(negedge arst_n or posedge clk) begin : _pins
    if (arst_n == 1'b0) begin
      sck      <= CPOL;
      mosi     <= 1'b0;
      cs_n     <= 1'b1;
      miso_pin <= 1'b0;
    end
    else begin
      sck      <= sck_int;
      mosi     <= mosi_int;
      cs_n     <= ~cs;
      miso_pin <= miso;
    end
  end : _pins

endmodule : spi_master

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
