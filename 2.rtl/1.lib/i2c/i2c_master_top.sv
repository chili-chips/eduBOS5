// SPDX-FileCopyrightText: 2024 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   SoC-CSR wrapper for I2C Master controller
//==========================================================================

module i2c
   import csr_pkg::*;
   import soc_pkg::*;
# (
   parameter I2C_CHANNEL = 0,
   parameter PRESCALE = I2C_100_PRESCALE
) (
   input  logic               clk,
   input  logic               rst,

   input  csr_pkg::csr__out_t from_csr,
   output csr_pkg::csr__in_t  to_csr,

   input  logic               scl_in,
   output logic               scl_out,
   output logic               scl_oe,
   input  logic               sda_in,
   output logic               sda_out,
   output logic               sda_oe
);
   //import soc_pkg::*;

   logic scl_i;
   logic scl_o;
   logic scl_t;
   logic sda_i;
   logic sda_o;
   logic sda_t;

   assign scl_i = scl_in;
   assign scl_out = scl_o;
   assign scl_oe = ~scl_t;
   assign sda_i = sda_in;
   assign sda_out = sda_o;
   assign sda_oe = ~sda_t;

   i2c_master i2c_master_inst (
      .clk(clk),
      .rst(rst | from_csr.i2c[I2C_CHANNEL].cmd.trigger.reset.value),

      .s_axis_cmd_address        (from_csr.i2c[I2C_CHANNEL].cmd.data.address.value),
      .s_axis_cmd_start          (from_csr.i2c[I2C_CHANNEL].cmd.data.start.value),
      .s_axis_cmd_read           (from_csr.i2c[I2C_CHANNEL].cmd.data.read.value),
      .s_axis_cmd_write          (from_csr.i2c[I2C_CHANNEL].cmd.data.write.value),
      .s_axis_cmd_write_multiple (from_csr.i2c[I2C_CHANNEL].cmd.data.write_multiple.value),
      .s_axis_cmd_stop           (from_csr.i2c[I2C_CHANNEL].cmd.data.stop.value),
      .s_axis_cmd_valid          (from_csr.i2c[I2C_CHANNEL].cmd.trigger.valid.value),
      .s_axis_cmd_ready          (to_csr.i2c[I2C_CHANNEL].cmd.status.ready.next),

      .s_axis_data_tdata         (from_csr.i2c[I2C_CHANNEL].tx.data.tdata.value),
      .s_axis_data_tvalid        (from_csr.i2c[I2C_CHANNEL].tx.trigger.tvalid.value),
      .s_axis_data_tready        (to_csr.i2c[I2C_CHANNEL].tx.status.tready.next),
      .s_axis_data_tlast         (from_csr.i2c[I2C_CHANNEL].tx.control.tlast.value),

      .m_axis_data_tdata         (to_csr.i2c[I2C_CHANNEL].rx.data.tdata.next),
      .m_axis_data_tvalid        (to_csr.i2c[I2C_CHANNEL].rx.status.tvalid.next),
      .m_axis_data_tready        (from_csr.i2c[I2C_CHANNEL].rx.trigger.tready.value),
      .m_axis_data_tlast         (to_csr.i2c[I2C_CHANNEL].rx.control.tlast.next),

      .scl_i                     (scl_i),
      .scl_o                     (scl_o),
      .scl_t                     (scl_t),
      .sda_i                     (sda_i),
      .sda_o                     (sda_o),
      .sda_t                     (sda_t),

      .busy                      (),
      .bus_control               (),
      .bus_active                (),
      .missed_ack                (to_csr.i2c[I2C_CHANNEL].cmd.status.missed_ack.next),

      .prescale                  (PRESCALE),
      .stop_on_idle              (1'b0)
   );
endmodule: i2c

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
