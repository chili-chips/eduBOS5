// SPDX-FileCopyrightText: 2015-2017 Alex Forencich
// SPDX-FileCopyrightText: 2024-2026 Chili.CHIPS
//
// SPDX-License-Identifier: MIT

/*

Copyright (c) 2015-2017 Alex Forencich

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in
all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
THE SOFTWARE.

*/

//==========================================================================
// Description:
//   I2C master on the eduSOC CSR (csr.i2c), with its two pins. One file:
//   Alex Forencich's I2C master (verilog-i2c, i2c_master.v) in our RTL style,
//   and the CSR glue that was our i2c_master_top.sv. The bus clock is a
//   parameter: I2C_KHZ, 100 (standard mode, the HDMI DDC lines) or 400
//   (fast mode).
//
//   Commands (csr.i2c.cmd, while status.cmd_ready):
//     read            read a byte (csr.i2c.rx); start is implied when the
//                     bus is idle, or active with a write or another address
//     write           write a byte (csr.i2c.tx)
//     write_multiple  write bytes until one with tx.last
//     start           force a (repeated) start
//     stop            a stop after this command; with read, rx.last marks
//                     the last byte. stop alone ends an active bus
//   A read with stop answers NACK to its byte, a read without ACK, so a
//   block read is read commands, the last one with stop.
//   status.missed_ack: a device did not acknowledge (sticky, until the next
//   command). The SCL and SDA inputs go through two flops each; clock
//   stretching by a device is honoured.
//
//   The pins are open drain: the IOBUF drives 0, or lets the pull-ups lift
//   the line.
//==========================================================================

module i2c_master
  import csr_pkg::*;
  import soc_pkg::*;
#(
    parameter int I2C_KHZ = 100  // the bus clock: 100 (standard) or 400 (fast mode)
) (
    input  logic          arst_n,
    input  logic          clk,

    input  csr__out_t     from_csr,
    output csr__i2c__in_t to_csr,

    inout  wire           scl,       // pins, open drain
    inout  wire           sda
);

  if ((I2C_KHZ != 100) && (I2C_KHZ != 400)) begin : g_bad_khz
    $error("i2c_master: I2C_KHZ = %0d; 100 or 400", I2C_KHZ);
  end

  // a quarter of the bus clock period, in clocks, rounded up, and at least
  // half the spec's SCL low time (tLOW 4.7 us standard, 1.3 us fast mode):
  // SCL is low for two quarters and a few clocks. 270 for 100 kHz, 71 for
  // 400 kHz (380 kHz) at 108 MHz
  localparam int          TLOW_NS  = (I2C_KHZ == 400) ? 1300 : 4700;
  localparam int          Q_RATE   = (CLK_MHZ * 1000 + 4 * I2C_KHZ - 1) / (4 * I2C_KHZ);
  localparam int          Q_LOW    = (TLOW_NS * CLK_MHZ + 1999) / 2000;
  localparam int          PRESCALE = (Q_RATE > Q_LOW) ? Q_RATE : Q_LOW;
  localparam logic [16:0] QUARTER  = 17'(PRESCALE);
  // a start and a stop: their setup and hold times (tSU;STA 4.7 us, tHD;STA
  // and tSU;STO 4.0 us in standard mode) and the bus free time after a stop
  // (tBUF 4.7 us, 1.3 us in fast mode) take two quarters each
  localparam logic [16:0] HALF     = 17'(2 * PRESCALE);

  /*

  I2C, the start of a read and of a write: start (ST), the address (6..0), R or W,
  the device's ACK (A), then the data bytes (7..0), each with its ACK; a stop (SP)

  Read
      __    ___ ___ ___ ___ ___ ___ ___         ___ ___ ___ ___ ___ ___ ___ ___
  sda   \__/_6_X_5_X_4_X_3_X_2_X_1_X_0_\_R___A_/_7_X_6_X_5_X_4_X_3_X_2_X_1_X_0_\_A_ ...
      ____   _   _   _   _   _   _   _   _   _   _   _   _   _   _   _   _   _   _
  scl  ST \_/ \_/ \_/ \_/ \_/ \_/ \_/ \_/ \_/ \_/ \_/ \_/ \_/ \_/ \_/ \_/ \_/ \_/ \_ ...

  Write
      __    ___ ___ ___ ___ ___ ___ ___ ___     ___ ___ ___ ___ ___ ___ ___ ___
  sda   \__/_6_X_5_X_4_X_3_X_2_X_1_X_0_/ W \_A_/_7_X_6_X_5_X_4_X_3_X_2_X_1_X_0_\_A_ ...
      ____   _   _   _   _   _   _   _   _   _   _   _   _   _   _   _   _   _   _
  scl  ST \_/ \_/ \_/ \_/ \_/ \_/ \_/ \_/ \_/ \_/ \_/ \_/ \_/ \_/ \_/ \_/ \_/ \_/ \_ ...

  */

  //--------------------------------------------------------
  // the CSR side: a command and a byte to write wait in flops for the
  // core's ready; a received byte waits in the core for the read of rx
  //--------------------------------------------------------
  logic cmd_valid, cmd_ready;
  logic tx_valid, tx_ready;
  logic rx_valid, rx_last;
  logic [7:0] rx_data;
  logic missed_ack_pulse, missed_ack;
  logic busy, bus_active;

  always_ff @(negedge arst_n or posedge clk) begin : _csr
    if (arst_n == 1'b0) begin
      cmd_valid  <= 1'b0;
      tx_valid   <= 1'b0;
      missed_ack <= 1'b0;
    end
    else begin
      if (from_csr.i2c.cmd_trigger.write.value == 1'b1) begin
        cmd_valid <= 1'b1;
      end
      else if (cmd_ready == 1'b1) begin
        cmd_valid <= 1'b0;
      end

      if (from_csr.i2c.tx_trigger.write.value == 1'b1) begin
        tx_valid <= 1'b1;
      end
      else if (tx_ready == 1'b1) begin
        tx_valid <= 1'b0;
      end

      if (missed_ack_pulse == 1'b1) begin
        missed_ack <= 1'b1;
      end
      else if (from_csr.i2c.cmd_trigger.write.value == 1'b1) begin
        missed_ack <= 1'b0;
      end
    end
  end : _csr

  always_comb begin : _to_csr
    to_csr.status.cmd_ready.next  = cmd_ready & ~cmd_valid;
    to_csr.status.tx_ready.next   = ~tx_valid;
    to_csr.status.rx_valid.next   = rx_valid;
    to_csr.status.busy.next       = busy | cmd_valid;
    to_csr.status.bus_active.next = bus_active;
    to_csr.status.missed_ack.next = missed_ack;
    to_csr.rx.valid.next          = rx_valid;
    to_csr.rx.last.next           = rx_last;
    to_csr.rx.data.next           = rx_data;
    to_csr.info.khz.next          = 16'(I2C_KHZ);
  end : _to_csr

  // the command and the byte, as the core takes them
  logic [6:0] cmd_address;
  logic cmd_start, cmd_read, cmd_write, cmd_write_multiple, cmd_stop;
  logic [7:0] tx_data;
  logic       tx_last;
  logic       rx_ready;

  assign cmd_address        = from_csr.i2c.cmd.addr.value;
  assign cmd_start          = from_csr.i2c.cmd.start.value;
  assign cmd_read           = from_csr.i2c.cmd.read.value;
  assign cmd_write          = from_csr.i2c.cmd.write.value;
  assign cmd_write_multiple = from_csr.i2c.cmd.write_multiple.value;
  assign cmd_stop           = from_csr.i2c.cmd.stop.value;
  assign tx_data            = from_csr.i2c.tx.data.value;
  assign tx_last            = from_csr.i2c.tx.last.value;
  assign rx_ready           = from_csr.i2c.rx.data.swacc;

  //--------------------------------------------------------
  // the pins: two flops on each input, the IOBUF drives 0 or lets go
  //--------------------------------------------------------
  logic scl_o_reg, sda_o_reg;  // 1: release the line
  logic scl_pad, sda_pad;  // the line, from the IOBUF
  logic [1:0] scl_sync, sda_sync;
  logic scl_i_reg, sda_i_reg;  // the line, synchronized
  logic last_sda_i_reg;

  fpga_iobuf u_scl (
      .i   (1'b0),
      .o   (scl_pad),
      .hiz (scl_o_reg),
      .pad (scl)
  );

  fpga_iobuf u_sda (
      .i   (1'b0),
      .o   (sda_pad),
      .hiz (sda_o_reg),
      .pad (sda)
  );

  assign scl_i_reg = scl_sync[1];
  assign sda_i_reg = sda_sync[1];

  //--------------------------------------------------------
  // the core: the byte level (state) over the bit level (phy_state)
  //--------------------------------------------------------
  typedef enum logic [3:0] {
    STATE_IDLE         = 4'd0,
    STATE_ACTIVE_WRITE = 4'd1,
    STATE_ACTIVE_READ  = 4'd2,
    STATE_START_WAIT   = 4'd3,
    STATE_START        = 4'd4,
    STATE_ADDRESS_1    = 4'd5,
    STATE_ADDRESS_2    = 4'd6,
    STATE_WRITE_1      = 4'd7,
    STATE_WRITE_2      = 4'd8,
    STATE_WRITE_3      = 4'd9,
    STATE_READ         = 4'd10,
    STATE_STOP         = 4'd11
  } state_t;

  typedef enum logic [3:0] {
    PHY_STATE_IDLE             = 4'd0,
    PHY_STATE_ACTIVE           = 4'd1,
    PHY_STATE_REPEATED_START_1 = 4'd2,
    PHY_STATE_REPEATED_START_2 = 4'd3,
    PHY_STATE_START_1          = 4'd4,
    PHY_STATE_START_2          = 4'd5,
    PHY_STATE_WRITE_BIT_1      = 4'd6,
    PHY_STATE_WRITE_BIT_2      = 4'd7,
    PHY_STATE_WRITE_BIT_3      = 4'd8,
    PHY_STATE_READ_BIT_1       = 4'd9,
    PHY_STATE_READ_BIT_2       = 4'd10,
    PHY_STATE_READ_BIT_3       = 4'd11,
    PHY_STATE_READ_BIT_4       = 4'd12,
    PHY_STATE_STOP_1           = 4'd13,
    PHY_STATE_STOP_2           = 4'd14,
    PHY_STATE_STOP_3           = 4'd15
  } phy_state_t;

  state_t state_reg, state_next;
  phy_state_t phy_state_reg, phy_state_next;

  logic phy_start_bit, phy_stop_bit, phy_write_bit, phy_read_bit, phy_tx_data;
  logic phy_rx_data_reg, phy_rx_data_next;

  logic [6:0] addr_reg, addr_next;
  logic [7:0] data_reg, data_next;
  logic last_reg, last_next;
  logic mode_read_reg, mode_read_next;
  logic mode_write_multiple_reg, mode_write_multiple_next;
  logic mode_stop_reg, mode_stop_next;
  logic [16:0] delay_reg, delay_next;
  logic delay_scl_reg, delay_scl_next;
  logic [3:0] bit_count_reg, bit_count_next;
  logic cmd_ready_reg, cmd_ready_next;
  logic tx_ready_reg, tx_ready_next;
  logic [7:0] rx_data_reg, rx_data_next;
  logic rx_valid_reg, rx_valid_next;
  logic rx_last_reg, rx_last_next;
  logic scl_o_next, sda_o_next;
  logic bus_active_reg;
  logic missed_ack_next;

  logic sda_posedge, sda_negedge, start_bit, stop_bit;
  logic cmd_go, rw_cmd, stop_only;

  assign cmd_ready = cmd_ready_reg;
  assign tx_ready = tx_ready_reg;
  assign rx_data = rx_data_reg;
  assign rx_valid = rx_valid_reg;
  assign rx_last = rx_last_reg;
  assign bus_active = bus_active_reg;

  assign sda_posedge = sda_i_reg & ~last_sda_i_reg;
  assign sda_negedge = ~sda_i_reg & last_sda_i_reg;
  assign start_bit = sda_negedge & scl_i_reg;
  assign stop_bit = sda_posedge & scl_i_reg;

  // a command is taken (valid and ready); a read or write, or stop alone
  assign cmd_go = cmd_ready_reg & cmd_valid;
  assign rw_cmd = cmd_read | cmd_write | cmd_write_multiple;
  assign stop_only = cmd_stop & ~rw_cmd;

  // busy: a command or a bit is under way (not waiting for the next command)
  assign busy = ~(((state_reg == STATE_IDLE) | (state_reg == STATE_ACTIVE_WRITE) |
                   (state_reg == STATE_ACTIVE_READ)) &
                  ((phy_state_reg == PHY_STATE_IDLE) | (phy_state_reg == PHY_STATE_ACTIVE)));

  always_comb begin : _byte_level
    state_next               = STATE_IDLE;
    phy_start_bit            = 1'b0;
    phy_stop_bit             = 1'b0;
    phy_write_bit            = 1'b0;
    phy_read_bit             = 1'b0;
    phy_tx_data              = 1'b0;
    addr_next                = addr_reg;
    data_next                = data_reg;
    last_next                = last_reg;
    mode_read_next           = mode_read_reg;
    mode_write_multiple_next = mode_write_multiple_reg;
    mode_stop_next           = mode_stop_reg;
    bit_count_next           = bit_count_reg;
    cmd_ready_next           = 1'b0;
    tx_ready_next            = 1'b0;
    rx_data_next             = rx_data_reg;
    rx_valid_next            = rx_valid_reg & ~rx_ready;
    rx_last_next             = rx_last_reg;
    missed_ack_next          = 1'b0;

    if ((phy_state_reg != PHY_STATE_IDLE) && (phy_state_reg != PHY_STATE_ACTIVE)) begin
      // wait for the bit level
      state_next = state_reg;
    end
    else begin
      unique case (state_reg)
        STATE_IDLE: begin  // the bus is idle
          cmd_ready_next = 1'b1;
          state_next     = STATE_IDLE;
          if ((cmd_go == 1'b1) && (rw_cmd == 1'b1)) begin
            addr_next                = cmd_address;
            mode_read_next           = cmd_read;
            mode_write_multiple_next = cmd_write_multiple;
            mode_stop_next           = cmd_stop;
            cmd_ready_next           = 1'b0;
            if (bus_active_reg == 1'b1) begin  // another master has the bus
              state_next = STATE_START_WAIT;
            end
            else begin
              phy_start_bit  = 1'b1;
              bit_count_next = 4'd8;
              state_next     = STATE_ADDRESS_1;
            end
          end
        end

        STATE_ACTIVE_WRITE: begin  // the bus is ours, writing to addr_reg
          cmd_ready_next = 1'b1;
          state_next     = STATE_ACTIVE_WRITE;
          if ((cmd_go == 1'b1) && (rw_cmd == 1'b1)) begin
            addr_next                = cmd_address;
            mode_read_next           = cmd_read;
            mode_write_multiple_next = cmd_write_multiple;
            mode_stop_next           = cmd_stop;
            cmd_ready_next           = 1'b0;
            if ((cmd_start == 1'b1) || (cmd_address != addr_reg) || (cmd_read == 1'b1)) begin
              // another address or mode, or a forced start: repeated start
              phy_start_bit  = 1'b1;
              bit_count_next = 4'd8;
              state_next     = STATE_ADDRESS_1;
            end
            else begin  // the same address and mode: write on
              tx_ready_next = 1'b1;
              state_next    = STATE_WRITE_1;
            end
          end
          else if ((cmd_go == 1'b1) && (stop_only == 1'b1)) begin
            phy_stop_bit = 1'b1;
            state_next   = STATE_IDLE;
          end
        end

        STATE_ACTIVE_READ: begin  // the bus is ours, reading from addr_reg
          cmd_ready_next = ~rx_valid_reg;
          state_next     = STATE_ACTIVE_READ;
          if ((cmd_go == 1'b1) && (rw_cmd == 1'b1)) begin
            addr_next                = cmd_address;
            mode_read_next           = cmd_read;
            mode_write_multiple_next = cmd_write_multiple;
            mode_stop_next           = cmd_stop;
            cmd_ready_next           = 1'b0;
            if ((cmd_start == 1'b1) || (cmd_address != addr_reg) || (cmd_write == 1'b1)) begin
              // NACK the last byte read, then a repeated start
              phy_write_bit = 1'b1;
              phy_tx_data   = 1'b1;
              state_next    = STATE_START;
            end
            else begin  // ACK the last byte read, then read the next
              phy_write_bit  = 1'b1;
              phy_tx_data    = 1'b0;
              bit_count_next = 4'd8;
              data_next      = 8'd0;
              state_next     = STATE_READ;
            end
          end
          else if ((cmd_go == 1'b1) && (stop_only == 1'b1)) begin
            phy_write_bit = 1'b1;  // NACK the last byte read, then stop
            phy_tx_data   = 1'b1;
            state_next    = STATE_STOP;
          end
        end

        STATE_START_WAIT: begin  // wait for the bus to be idle
          state_next = STATE_START_WAIT;
          if (bus_active_reg == 1'b0) begin
            phy_start_bit  = 1'b1;
            bit_count_next = 4'd8;
            state_next     = STATE_ADDRESS_1;
          end
        end

        STATE_START: begin
          phy_start_bit  = 1'b1;
          bit_count_next = 4'd8;
          state_next     = STATE_ADDRESS_1;
        end

        STATE_ADDRESS_1: begin  // the address, then R/W, then read its ACK
          bit_count_next = bit_count_reg - 4'd1;
          state_next     = STATE_ADDRESS_1;
          if (bit_count_reg > 4'd1) begin
            phy_write_bit = 1'b1;
            phy_tx_data   = addr_reg[3'(bit_count_reg-4'd2)];
          end
          else if (bit_count_reg > 4'd0) begin
            phy_write_bit = 1'b1;
            phy_tx_data   = mode_read_reg;
          end
          else begin
            phy_read_bit = 1'b1;
            state_next   = STATE_ADDRESS_2;
          end
        end

        STATE_ADDRESS_2: begin
          missed_ack_next = phy_rx_data_reg;
          if ((mode_read_reg == 1'b1) && (mode_write_multiple_reg == 1'b0)) begin
            bit_count_next = 4'd8;
            data_next      = 8'd0;
            state_next     = STATE_READ;
          end
          else begin
            tx_ready_next = 1'b1;
            state_next    = STATE_WRITE_1;
          end
        end

        STATE_WRITE_1: begin  // wait for the byte to write
          tx_ready_next = 1'b1;
          state_next    = STATE_WRITE_1;
          if ((tx_ready_reg == 1'b1) && (tx_valid == 1'b1)) begin
            data_next      = tx_data;
            last_next      = tx_last;
            bit_count_next = 4'd8;
            tx_ready_next  = 1'b0;
            state_next     = STATE_WRITE_2;
          end
        end

        STATE_WRITE_2: begin  // its bits, then read the ACK
          bit_count_next = bit_count_reg - 4'd1;
          state_next     = STATE_WRITE_2;
          if (bit_count_reg > 4'd0) begin
            phy_write_bit = 1'b1;
            phy_tx_data   = data_reg[3'(bit_count_reg-4'd1)];
          end
          else begin
            phy_read_bit = 1'b1;
            state_next   = STATE_WRITE_3;
          end
        end

        STATE_WRITE_3: begin
          missed_ack_next = phy_rx_data_reg;
          if ((mode_write_multiple_reg == 1'b1) && (last_reg == 1'b0)) begin
            state_next = STATE_WRITE_1;
          end
          else if (mode_read_reg == 1'b1) begin
            bit_count_next = 4'd8;
            data_next      = 8'd0;
            state_next     = STATE_READ;
          end
          else if (mode_stop_reg == 1'b1) begin
            phy_stop_bit = 1'b1;
            state_next   = STATE_IDLE;
          end
          else begin
            state_next = STATE_ACTIVE_WRITE;
          end
        end

        STATE_READ: begin  // the bits of a byte
          bit_count_next = bit_count_reg - 4'd1;
          data_next      = {data_reg[6:0], phy_rx_data_reg};
          state_next     = STATE_READ;
          if (bit_count_reg > 4'd0) begin
            phy_read_bit = 1'b1;
          end
          else begin
            rx_data_next  = data_next;
            rx_valid_next = 1'b1;
            rx_last_next  = 1'b0;
            if (mode_stop_reg == 1'b1) begin  // NACK, then stop
              rx_last_next  = 1'b1;
              phy_write_bit = 1'b1;
              phy_tx_data   = 1'b1;
              state_next    = STATE_STOP;
            end
            else begin
              state_next = STATE_ACTIVE_READ;
            end
          end
        end

        STATE_STOP: begin
          phy_stop_bit = 1'b1;
          state_next   = STATE_IDLE;
        end

        default: begin
          state_next = STATE_IDLE;
        end
      endcase
    end
  end : _byte_level

  always_comb begin : _bit_level
    phy_state_next   = PHY_STATE_IDLE;
    phy_rx_data_next = phy_rx_data_reg;
    delay_next       = delay_reg;
    delay_scl_next   = delay_scl_reg;
    scl_o_next       = scl_o_reg;
    sda_o_next       = sda_o_reg;

    if (delay_scl_reg == 1'b1) begin
      // wait for SCL to follow: a device may hold it low (clock stretching)
      delay_scl_next = scl_o_reg & ~scl_i_reg;
      phy_state_next = phy_state_reg;
    end
    else if (delay_reg != '0) begin
      delay_next     = delay_reg - 17'd1;
      phy_state_next = phy_state_reg;
    end
    else begin
      unique case (phy_state_reg)
        PHY_STATE_IDLE: begin  // wait for a start
          sda_o_next     = 1'b1;
          scl_o_next     = 1'b1;
          phy_state_next = PHY_STATE_IDLE;
          if (phy_start_bit == 1'b1) begin
            sda_o_next     = 1'b0;
            delay_next     = HALF;
            phy_state_next = PHY_STATE_START_1;
          end
        end

        PHY_STATE_ACTIVE: begin  // the bus is ours
          phy_state_next = PHY_STATE_ACTIVE;
          if (phy_start_bit == 1'b1) begin
            sda_o_next     = 1'b1;
            delay_next     = QUARTER;
            phy_state_next = PHY_STATE_REPEATED_START_1;
          end
          else if (phy_write_bit == 1'b1) begin
            sda_o_next     = phy_tx_data;
            delay_next     = QUARTER;
            phy_state_next = PHY_STATE_WRITE_BIT_1;
          end
          else if (phy_read_bit == 1'b1) begin
            sda_o_next     = 1'b1;
            delay_next     = QUARTER;
            phy_state_next = PHY_STATE_READ_BIT_1;
          end
          else if (phy_stop_bit == 1'b1) begin
            sda_o_next     = 1'b0;
            delay_next     = QUARTER;
            phy_state_next = PHY_STATE_STOP_1;
          end
        end

        //         ______
        // sda XXX/      \_______
        //            _______
        // scl ______/       \___
        PHY_STATE_REPEATED_START_1: begin
          scl_o_next     = 1'b1;
          delay_scl_next = 1'b1;
          delay_next     = HALF;
          phy_state_next = PHY_STATE_REPEATED_START_2;
        end

        PHY_STATE_REPEATED_START_2: begin
          sda_o_next     = 1'b0;
          delay_next     = HALF;
          phy_state_next = PHY_STATE_START_1;
        end

        //     ___
        // sda    \_______
        //     _______
        // scl        \___
        PHY_STATE_START_1: begin
          scl_o_next     = 1'b0;
          delay_next     = QUARTER;
          phy_state_next = PHY_STATE_START_2;
        end

        PHY_STATE_START_2: begin
          phy_state_next = PHY_STATE_ACTIVE;
        end

        //      ________
        // sda X________X
        //        ____
        // scl __/    \__
        PHY_STATE_WRITE_BIT_1: begin
          scl_o_next     = 1'b1;
          delay_scl_next = 1'b1;
          delay_next     = QUARTER << 1;
          phy_state_next = PHY_STATE_WRITE_BIT_2;
        end

        PHY_STATE_WRITE_BIT_2: begin
          scl_o_next     = 1'b0;
          delay_next     = QUARTER;
          phy_state_next = PHY_STATE_WRITE_BIT_3;
        end

        PHY_STATE_WRITE_BIT_3: begin
          phy_state_next = PHY_STATE_ACTIVE;
        end

        PHY_STATE_READ_BIT_1: begin
          scl_o_next     = 1'b1;
          delay_scl_next = 1'b1;
          delay_next     = QUARTER;
          phy_state_next = PHY_STATE_READ_BIT_2;
        end

        PHY_STATE_READ_BIT_2: begin
          phy_rx_data_next = sda_i_reg;
          delay_next       = QUARTER;
          phy_state_next   = PHY_STATE_READ_BIT_3;
        end

        PHY_STATE_READ_BIT_3: begin
          scl_o_next     = 1'b0;
          delay_next     = QUARTER;
          phy_state_next = PHY_STATE_READ_BIT_4;
        end

        PHY_STATE_READ_BIT_4: begin
          phy_state_next = PHY_STATE_ACTIVE;
        end

        //                 ___
        // sda XXX\_______/
        //             _______
        // scl _______/
        PHY_STATE_STOP_1: begin
          scl_o_next     = 1'b1;
          delay_scl_next = 1'b1;
          delay_next     = HALF;
          phy_state_next = PHY_STATE_STOP_2;
        end

        PHY_STATE_STOP_2: begin
          sda_o_next     = 1'b1;
          delay_next     = HALF;
          phy_state_next = PHY_STATE_STOP_3;
        end

        PHY_STATE_STOP_3: begin
          phy_state_next = PHY_STATE_IDLE;
        end

        default: begin
          phy_state_next = PHY_STATE_IDLE;
        end
      endcase
    end
  end : _bit_level

  always_ff @(negedge arst_n or posedge clk) begin : _regs
    if (arst_n == 1'b0) begin
      state_reg               <= STATE_IDLE;
      phy_state_reg           <= PHY_STATE_IDLE;
      phy_rx_data_reg         <= 1'b0;
      addr_reg                <= '0;
      data_reg                <= '0;
      last_reg                <= 1'b0;
      mode_read_reg           <= 1'b0;
      mode_write_multiple_reg <= 1'b0;
      mode_stop_reg           <= 1'b0;
      delay_reg               <= '0;
      delay_scl_reg           <= 1'b0;
      bit_count_reg           <= '0;
      cmd_ready_reg           <= 1'b0;
      tx_ready_reg            <= 1'b0;
      rx_data_reg             <= '0;
      rx_valid_reg            <= 1'b0;
      rx_last_reg             <= 1'b0;
      scl_o_reg               <= 1'b1;
      sda_o_reg               <= 1'b1;
      scl_sync                <= '1;
      sda_sync                <= '1;
      last_sda_i_reg          <= 1'b1;
      bus_active_reg          <= 1'b0;
      missed_ack_pulse        <= 1'b0;
    end
    else begin
      state_reg               <= state_next;
      phy_state_reg           <= phy_state_next;
      phy_rx_data_reg         <= phy_rx_data_next;
      addr_reg                <= addr_next;
      data_reg                <= data_next;
      last_reg                <= last_next;
      mode_read_reg           <= mode_read_next;
      mode_write_multiple_reg <= mode_write_multiple_next;
      mode_stop_reg           <= mode_stop_next;
      delay_reg               <= delay_next;
      delay_scl_reg           <= delay_scl_next;
      bit_count_reg           <= bit_count_next;
      cmd_ready_reg           <= cmd_ready_next;
      tx_ready_reg            <= tx_ready_next;
      rx_data_reg             <= rx_data_next;
      rx_valid_reg            <= rx_valid_next;
      rx_last_reg             <= rx_last_next;
      scl_o_reg               <= scl_o_next;
      sda_o_reg               <= sda_o_next;
      scl_sync                <= {scl_sync[0], scl_pad};
      sda_sync                <= {sda_sync[0], sda_pad};
      last_sda_i_reg          <= sda_i_reg;
      if (start_bit == 1'b1) begin
        bus_active_reg <= 1'b1;
      end
      else if (stop_bit == 1'b1) begin
        bus_active_reg <= 1'b0;
      end
      missed_ack_pulse <= missed_ack_next;
    end
  end : _regs

endmodule : i2c_master

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// Based on:    verilog-i2c (i2c_master.v), Alex Forencich, MIT
// -----------------------------------------------------------------------------
