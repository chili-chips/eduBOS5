// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 11, I2C master, on the Tang Nano 20K. No CPU. It reads the EDID of
//   the monitor on the HDMI port, over the cable's DDC lines (I2C, 100
//   kHz), checks its checksum and prints one line over the UART, at 115200
//   baud, 8N1:
//
//     EDID: maker DEL, name DELL U2415, checksum OK
//
//     27 MHz -> fpga_pll -> clk (108 MHz), srst_n
//     edid_reader -> i2c_engine -> SCL, SDA (the HDMI connector's DDC pins)
//     edid_reader -> edid_printer -> uart_tx (lab 7) -> BL616 -> PC
//
//   - at power-up, and at each press of S1: read and print again
//   - LED0: the monitor answered (ACK at 0x50)
//   - LED1: the checksum is right
//   - LED5: the bus is busy (a short flash: 128 bytes take 12 ms)
//
//   One clock runs it all. SCL is no clock of the FPGA: i2c_engine makes it
//   from a counter, as lab 7 makes its UART bits.
//==========================================================================

module lab_11
  import lab_11_pkg::*;
  import i2c_pkg::*;
#(
    parameter int BIT_CLKS  = bit_clks(CLK_HZ, BAUD),  // 938 clocks a UART bit
    parameter int I2C_KHZ   = 100,                     // the DDC lines: 100 kHz
    parameter int TICK_CLKS = 540_000                  // button samples: every 5 ms
) (
    input  logic       clk_27,    // 27 MHz oscillator
    input  logic       btn_s1,    // S1: 1 while pressed
    output logic       uart_tx,   // to the BL616: what the PC gets

    inout  wire        edid_scl,  // the HDMI DDC lines: I2C, open drain
    inout  wire        edid_sda,

    output logic [5:0] led_n      // LED0..LED5: 0 lights
);

  localparam int TICK_W = $clog2(TICK_CLKS);

  //--------------------------------------
  // Clock and reset: 27 MHz x 4. The reset holds until the PLL locks
  //--------------------------------------
  logic clk;
  logic srst_n;

  fpga_pll u_pll (
      .clk_27    (clk_27),
      .force_rst (1'b0),
      .srst_n    (srst_n),
      .clk       (clk)
  );

  //--------------------------------------
  // S1: a tick every 5 ms for the debouncer, one pulse a press
  //--------------------------------------
  logic [TICK_W-1:0] tick_cnt;
  logic              tick;
  logic              again;  // S1 was pressed

  always_ff @(negedge srst_n or posedge clk) begin : _tick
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
  end : _tick

  button_press u_s1 (
      .clk    (clk),
      .srst_n (srst_n),
      .tick   (tick),
      .btn    (btn_s1),
      .press  (again)
  );

  //--------------------------------------
  // When to read: once after reset, then at each S1. A press while the
  // line is still going out waits for it
  //--------------------------------------
  logic want;  // a read is due
  logic go;
  logic reader_idle;
  logic reader_done;
  logic printing;

  assign go = want & reader_idle & ~printing;

  always_ff @(negedge srst_n or posedge clk) begin : _want
    if (srst_n == 1'b0) begin
      want <= 1'b1;  // the first read: right after reset
    end
    else begin
      want <= (want & ~go) | again;
    end
  end : _want

  //--------------------------------------
  // The monitor: edid_reader says what to do, i2c_engine does it
  //--------------------------------------
  edid_t         edid;
  logic          i2c_go;
  i2c_op_t       i2c_op;
  logic    [7:0] i2c_tx;
  logic          i2c_nack;
  logic          i2c_done;
  logic    [7:0] i2c_rx;
  logic          i2c_acked;
  logic          i2c_busy;

  edid_reader u_reader (
      .clk       (clk),
      .srst_n    (srst_n),
      .go        (go),
      .idle      (reader_idle),
      .done      (reader_done),
      .edid      (edid),
      .i2c_go    (i2c_go),
      .i2c_op    (i2c_op),
      .i2c_tx    (i2c_tx),
      .i2c_nack  (i2c_nack),
      .i2c_done  (i2c_done),
      .i2c_rx    (i2c_rx),
      .i2c_acked (i2c_acked)
  );

  i2c_engine #(
      .CLK_MHZ (CLK_MHZ),
      .I2C_KHZ (I2C_KHZ)
  ) u_i2c (
      .arst_n     (srst_n),
      .clk        (clk),
      .go         (i2c_go),
      .op         (i2c_op),
      .tx_data    (i2c_tx),
      .nack       (i2c_nack),
      .busy       (i2c_busy),
      .done       (i2c_done),
      .rx_data    (i2c_rx),
      .acked      (i2c_acked),
      .bus_active (  /*LINT:OK*/),  // one master on the bus: us
      .scl        (edid_scl),
      .sda        (edid_sda)
  );

  //--------------------------------------
  // The text: edid_printer -> uart_tx (lab 7's) -> the PC
  //--------------------------------------
  logic       tx_valid;
  logic [7:0] tx_data;
  logic       tx_take;

  edid_printer u_printer (
      .clk    (clk),
      .srst_n (srst_n),
      .go     (reader_done),
      .edid   (edid),
      .busy   (printing),
      .valid  (tx_valid),
      .data   (tx_data),
      .take   (tx_take)
  );

  uart_tx #(
      .BIT_CLKS (BIT_CLKS)
  ) u_tx (
      .clk    (clk),
      .srst_n (srst_n),
      .valid  (tx_valid),
      .data   (tx_data),
      .take   (tx_take),
      .tx     (uart_tx)
  );

  //--------------------------------------
  // The LED pins, low lights: the answer, the checksum, the bus busy
  //--------------------------------------
  always_ff @(negedge srst_n or posedge clk) begin : _leds
    if (srst_n == 1'b0) begin
      led_n <= '1;
    end
    else begin
      led_n[5] <= ~i2c_busy;
      if (reader_done) begin
        led_n[0] <= ~edid.acked;
        led_n[1] <= ~edid.sum_ok;
      end
    end
  end : _leds

endmodule : lab_11

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 11: I2C master
// -----------------------------------------------------------------------------
