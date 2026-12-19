// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The gamepad port: a DS2 gamepad or the 5-way rocker module, one at a
//   time (csr.gamepad.ctrl.ds2). They share pins 17 to 20:
//
//     pin   ds2 = 1: the DS2   ds2 = 0: the rocker (the reset)
//     17    CLK, out           MID, in
//     18    ATT, out           SET, in
//     19    DAT, in            RST, in
//     20    CMD, out           in, unused
//
//   The rocker's directions have pins of their own: UP 73, DWN 74, LET 72,
//   RHT 71. A key shorts its pin to COM, on GND. The FPGA's pull-ups hold a
//   released pin high (PULL_MODE=UP, eduSOC.cst).
//
//   Safety: ds2 is 0 at the reset, so the outputs start off. A plugged-in
//   rocker is never driven. With ds2 = 1, a pressed MID or SET would short
//   a driven pin: the firmware sets it only when the user asks.
//
//   The keys: two flops (the first at the pin), then a debouncer that
//   samples every SAMPLE_US microseconds, as in gpio. csr.gamepad.rocker:
//   1 while pressed. MID, SET, RST read 0 while the DS2 has the pins.
//==========================================================================

module gamepad_port
  import csr_pkg::*;
#(
    parameter int SAMPLE_US = 5000  // between two debounce samples
) (
    input  logic                    arst_n,
    input  logic                    clk,
    input  logic                    tick_1us,

    input  csr__out_t               from_csr,
    output csr__gamepad__in_t       to_csr,

    inout  wire                     pad_clk,    // 17: DS2 CLK, or MID
    inout  wire                     pad_att_n,  // 18: DS2 ATT, or SET
    inout  wire                     pad_cmd,    // 20: DS2 CMD
    input  logic                    pad_dat,    // 19: DS2 DAT, or RST
    input  logic              [3:0] rocker_n    // RHT, LET, DWN, UP: low pressed
);

  // the rocker's keys, one bit each
  typedef struct packed {
    logic rst;    // [6]
    logic set;    // [5]
    logic mid;    // [4]
    logic right;  // [3]
    logic left;   // [2]
    logic down;   // [1]
    logic up;     // [0]
  } keys_t;

  localparam int SW = $clog2(SAMPLE_US + 1);

  //--------------------------------------------------------
  // the DS2: SPI mode 3, LSB first
  //--------------------------------------------------------
  logic ds2_sck, ds2_mosi, ds2_cs_n;  // flops in spi_master

  spi_master #(
      .CPOL      (1'b1),
      .CPHA      (1'b1),
      .LSB_FIRST (1'b1)
  ) u_ds2 (
      .arst_n  (arst_n),
      .clk     (clk),
      .div     (from_csr.gamepad.ctrl.div.value),
      .cs      (from_csr.gamepad.ctrl.cs.value),
      .start   (from_csr.gamepad.tx_trigger.write.value),
      .tx_data (from_csr.gamepad.tx.data.value),
      .rx_data (to_csr.rx.data.next),
      .busy    (to_csr.rx.busy.next),
      .sck     (ds2_sck),
      .mosi    (ds2_mosi),
      .cs_n    (ds2_cs_n),
      .miso    (pad_dat)
  );

  //--------------------------------------------------------
  // who has the pins: a tri-state flop for each output, so each can sit
  // at its pin; ds2_on masks MID, SET, RST
  //--------------------------------------------------------
  logic       ds2_on;
  logic [2:0] hiz;  // CMD, ATT, CLK: 1 off

  always_ff @(negedge arst_n or posedge clk) begin : _owner
    if (arst_n == 1'b0) begin
      ds2_on <= 1'b0;
      hiz    <= '1;
    end
    else begin
      ds2_on <= from_csr.gamepad.ctrl.ds2.value;
      hiz    <= {3{~from_csr.gamepad.ctrl.ds2.value}};
    end
  end : _owner

  logic mid_pad, set_pad;  // pins 17, 18 as inputs

  fpga_iobuf u_clk (
      .i   (ds2_sck),
      .o   (mid_pad),
      .hiz (hiz[0]),
      .pad (pad_clk)
  );

  fpga_iobuf u_att (
      .i   (ds2_cs_n),
      .o   (set_pad),
      .hiz (hiz[1]),
      .pad (pad_att_n)
  );

  fpga_iobuf u_cmd (
      .i   (ds2_mosi),
      .o   (  /*LINT:OK*/),  // not a key
      .hiz (hiz[2]),
      .pad (pad_cmd)
  );

  //--------------------------------------------------------
  // the rocker: the pins, low pressed, into two flops
  //--------------------------------------------------------
  keys_t key_pin, key_sync, key_in, key_deb;

  always_ff @(negedge arst_n or posedge clk) begin : _pins
    if (arst_n == 1'b0) begin
      key_pin  <= '1;
      key_sync <= '1;
    end
    else begin
      key_pin  <= {pad_dat, set_pad, mid_pad, rocker_n};
      key_sync <= key_pin;
    end
  end : _pins

  // 1 pressed; the DS2's lines are no keys
  always_comb begin : _keys
    key_in = ~key_sync;
    if (ds2_on == 1'b1) begin
      key_in.mid = 1'b0;
      key_in.set = 1'b0;
      key_in.rst = 1'b0;
    end
  end : _keys

  // the debounce sample tick: every SAMPLE_US ticks of tick_1us
  logic [SW-1:0] cnt_us;
  logic          tick_sample;

  always_ff @(negedge arst_n or posedge clk) begin : _sample
    if (arst_n == 1'b0) begin
      cnt_us      <= '0;
      tick_sample <= 1'b0;
    end
    else begin
      tick_sample <= 1'b0;
      if (tick_1us == 1'b1) begin
        if (cnt_us == SW'(SAMPLE_US - 1)) begin
          cnt_us      <= '0;
          tick_sample <= 1'b1;
        end
        else begin
          cnt_us <= cnt_us + SW'(1);
        end
      end
    end
  end : _sample

  for (genvar i = 0; i < $bits(keys_t); i++) begin : g_key
    debounce #(
        .ACTIVE (1'b1)
    ) u_debounce (
        .arst_n (arst_n),
        .clk    (clk),
        .tick   (tick_sample),
        .inp    (key_in[i]),
        .out    (key_deb[i])
    );
  end : g_key

  assign to_csr.rocker.up.next    = key_deb.up;
  assign to_csr.rocker.down.next  = key_deb.down;
  assign to_csr.rocker.left.next  = key_deb.left;
  assign to_csr.rocker.right.next = key_deb.right;
  assign to_csr.rocker.mid.next   = key_deb.mid;
  assign to_csr.rocker.set.next   = key_deb.set;
  assign to_csr.rocker.rst.next   = key_deb.rst;

endmodule : gamepad_port

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
