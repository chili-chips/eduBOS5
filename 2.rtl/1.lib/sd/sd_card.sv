// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   microSD card (csr.sd), in one of two modes, by the parameter SD_BUS:
//
//   SD_BUS = 0: SPI mode (the default, the simplest), sd_spi.sv. CLK is
//     SCK, CMD is MOSI, D0 is MISO, D3 is CS (csr.sd.ctrl.cs). The firmware
//     sends the commands and reads the blocks a byte at a time (csr.sd.tx,
//     rx), with the SD card's SPI-mode protocol.
//
//   SD_BUS = 1: the native SD bus, 1 or 4 data bits, for block reads,
//     sd_bus.sv:
//     - a command (csr.sd.arg, then csr.sd.cmd) goes out on CMD as 48 bits
//       with its CRC7, made here; its response (48 or 136 bits) comes back
//       into csr.sd.resp0-3, its CRC7, transmission and end bits checked
//       (status)
//     - with cmd.data (CMD17) a 512-byte block follows on D0 (width4 = 0)
//       or D0-D3 (width4 = 1, after ACMD6), its CRC16 checked on each line;
//       the firmware reads it from csr.sd.data, 4 bytes a read
//     - the card clock runs all the time (csr.sd.ctrl.div). The host never
//       drives D0-D3: no block writes (the FAT code is read only)
//
//   This file only joins the chosen mode to the CSR and to the pins' I/O
//   buffers: the two modes share no logic, so SPI mode alone (sd_spi.sv,
//   spi_master.sv) can go to a design without the SD bus.
//
//   Pins: CLK (83), CMD (82), D0-D3 (84, 85, 80, 81), with 10k pull-ups on
//   the board. Each pin has its flop at the pin, in sd_spi (spi_master) or
//   sd_bus.
//==========================================================================

module sd_card
  import csr_pkg::*;
#(
    parameter bit SD_BUS       = 1'b0,       // 0: SPI mode; 1: the native SD bus
    parameter int TIMEOUT_CLKS = 10_800_000  // SD bus: the longest wait for a block, 100 ms
) (
    input  logic               arst_n,
    input  logic               clk,

    input  csr__out_t          from_csr,
    output csr__sd__in_t       to_csr,

    output logic               sd_clk,    // pins
    inout  wire                sd_cmd,
    inout  wire          [3:0] sd_dat
);

  logic       cmd_pad;  // CMD and D0-D3, from their IOBUFs
  logic [3:0] dat_pad;
  logic       cmd_i;  // CMD to its IOBUF
  logic       cmd_hiz;
  logic [3:0] dat_i;  // D0-D3 to their IOBUFs
  logic [3:0] dat_hiz;

  fpga_iobuf u_cmd (
      .i   (cmd_i),
      .o   (cmd_pad),
      .hiz (cmd_hiz),
      .pad (sd_cmd)
  );

  for (genvar i = 0; i < 4; i++) begin : g_dat
    fpga_iobuf u_dat (
        .i   (dat_i[i]),
        .o   (dat_pad[i]),
        .hiz (dat_hiz[i]),
        .pad (sd_dat[i])
    );
  end : g_dat

  //==========================================================
  // SPI mode
  //==========================================================
  if (SD_BUS == 1'b0) begin : g_spi
    logic [7:0] rx_data;
    logic       busy;
    logic       mosi;
    logic       cs_n;
    logic       NC_cmd_in;  // CMD as an input: not used (it is MOSI here)
    logic [2:0] NC_dat_in;  // D1-D3 as inputs: not used

    assign NC_cmd_in = cmd_pad;
    assign NC_dat_in = dat_pad[3:1];

    sd_spi u_spi (
        .arst_n  (arst_n),
        .clk     (clk),
        .div     (from_csr.sd.ctrl.div.value),
        .cs      (from_csr.sd.ctrl.cs.value),
        .start   (from_csr.sd.tx_trigger.write.value),
        .tx_data (from_csr.sd.tx.data.value),
        .rx_data (rx_data),
        .busy    (busy),
        .sd_clk  (sd_clk),
        .sd_cmd  (mosi),
        .sd_dat3 (cs_n),
        .sd_dat0 (dat_pad[0])
    );

    assign cmd_i   = mosi;
    assign cmd_hiz = 1'b0;
    assign dat_i   = {cs_n, 3'b111};
    assign dat_hiz = 4'b0111;  // D3 is CS; D0 (MISO), D1, D2 inputs

    always_comb begin : _status
      to_csr.status.sd_bus.next       = SD_BUS;
      to_csr.status.dat0.next         = 1'b1;  // SPI mode: the card's busy comes as bytes
      to_csr.rx.data.next             = rx_data;
      to_csr.rx.busy.next             = busy;
      to_csr.status.busy.next         = 1'b0;
      to_csr.status.cmd_timeout.next  = 1'b0;
      to_csr.status.cmd_crc_err.next  = 1'b0;
      to_csr.status.data_timeout.next = 1'b0;
      to_csr.status.data_crc_err.next = 1'b0;
      to_csr.status.data_ready.next   = 1'b0;
      to_csr.resp0.bits.next          = '0;
      to_csr.resp1.bits.next          = '0;
      to_csr.resp2.bits.next          = '0;
      to_csr.resp3.bits.next          = '0;
      to_csr.data.data.next           = '0;
    end : _status
  end : g_spi

  //==========================================================
  // the native SD bus
  //==========================================================
  else begin : g_bus
    logic              busy;
    logic              cmd_timeout;
    logic              cmd_crc_err;
    logic              data_timeout;
    logic              data_crc_err;
    logic              data_ready;
    logic [ 3:0][31:0] resp;
    logic [31:0]       rd_word;
    logic              dat0;

    sd_bus #(
        .TIMEOUT_CLKS (TIMEOUT_CLKS)
    ) u_bus (
        .arst_n       (arst_n),
        .clk          (clk),
        .div          (from_csr.sd.ctrl.div.value),
        .width4       (from_csr.sd.ctrl.width4.value),
        .go           (from_csr.sd.cmd_trigger.write.value),
        .index        (from_csr.sd.cmd.index.value),
        .arg          (from_csr.sd.arg.arg.value),
        .resp_type    (from_csr.sd.cmd.resp.value),
        .crc_check    (from_csr.sd.cmd.crc.value),
        .with_data    (from_csr.sd.cmd.data.value),
        .busy         (busy),
        .cmd_timeout  (cmd_timeout),
        .cmd_crc_err  (cmd_crc_err),
        .data_timeout (data_timeout),
        .data_crc_err (data_crc_err),
        .data_ready   (data_ready),
        .resp         (resp),
        .rd_next      (from_csr.sd.data.data.swacc),
        .rd_word      (rd_word),
        .dat0         (dat0),
        .sd_clk       (sd_clk),
        .cmd_out      (cmd_i),
        .cmd_hiz      (cmd_hiz),
        .cmd_in       (cmd_pad),
        .dat_in       (dat_pad)
    );

    assign dat_i   = '1;
    assign dat_hiz = '1;  // the host only reads D0-D3

    always_comb begin : _status
      to_csr.status.sd_bus.next       = SD_BUS;
      to_csr.status.dat0.next         = dat0;
      to_csr.rx.data.next             = '0;
      to_csr.rx.busy.next             = 1'b0;
      to_csr.status.busy.next         = busy;
      to_csr.status.cmd_timeout.next  = cmd_timeout;
      to_csr.status.cmd_crc_err.next  = cmd_crc_err;
      to_csr.status.data_timeout.next = data_timeout;
      to_csr.status.data_crc_err.next = data_crc_err;
      to_csr.status.data_ready.next   = data_ready;
      to_csr.resp0.bits.next          = resp[0];
      to_csr.resp1.bits.next          = resp[1];
      to_csr.resp2.bits.next          = resp[2];
      to_csr.resp3.bits.next          = resp[3];
      to_csr.data.data.next           = rd_word;
    end : _status
  end : g_bus

endmodule : sd_card

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
