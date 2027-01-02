// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   eduSOC's I2C master: i2c_engine behind the CSR (csr.i2c), with its two
//   pins. The bus clock is a parameter: I2C_KHZ, 100 (standard mode, the
//   HDMI DDC lines) or 400 (fast mode).
//
//   The firmware gives a command (csr.i2c.cmd: an address and what to do),
//   then the bytes one by one (tx, rx). This module turns it into the
//   engine's operations, and makes the START, the repeated START and the
//   STOP by itself:
//
//     read            read a byte (rx); a START first when the bus is free,
//                     or ours with a write or another address
//     write           write a byte (tx)
//     write_multiple  write bytes until one with tx.last
//     start           force a (repeated) START, also on the same address
//     stop            a STOP after this command; stop alone ends a
//                     transfer
//   One of read, write, write_multiple per command; read wins.
//
//   A byte read waits for its answer until the next command says it: the
//   same address and read again: ACK, and read on; anything else: NACK,
//   then a repeated START or the STOP. A read with stop answers NACK at
//   once (rx.last). So a block read is read commands, the last with stop
//   (4.sw/drivers/i2c.c).
//
//   status.missed_ack: a device did not ACK its address or a byte written
//   (it stays until the next command). The transfer goes on all the same.
//   A bus that stays stuck ends the same way: the engine's START gives
//   up (i2c_engine.sv), and the address gets no ACK.
//   status.busy: a command is under way, or waits for its tx byte.
//==========================================================================

module i2c_master
  import csr_pkg::*;
  import soc_pkg::*;
  import i2c_pkg::*;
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

  // a command, as the firmware wrote it
  typedef struct packed {
    logic [6:0] addr;            // [11:5]
    logic       start;           // [4]
    logic       read;            // [3]
    logic       write;           // [2]
    logic       write_multiple;  // [1]
    logic       stop;            // [0]
  } cmd_t;

  // the command under way: what its steps still need
  typedef struct packed {
    logic [6:0] addr;            // [9:3]
    logic       read;            // [2]
    logic       write_multiple;  // [1]
    logic       stop;            // [0]
  } job_t;

  typedef enum logic [3:0] {
    // waiting for the next command
    M_FREE,        // the bus is free
    M_WROTE,       // the bus is ours, after a write
    M_READ_WAIT,   // the bus is ours, a byte read and not answered yet
    // an engine op each
    M_START,       // a START, or a repeated START
    M_ADDR,        // the address byte: addr, then R (1) or W (0)
    M_WRITE,       // a byte from tx
    M_READ,        // a byte into rx
    M_ACK,         // ACK the byte read, then read the next one
    M_NACK_START,  // NACK the byte read, then a repeated START
    M_NACK_STOP,   // NACK the byte read, then the STOP
    M_STOP,        // the STOP
    // no op
    M_TX_WAIT      // wait for a byte in tx
  } mstate_t;

  mstate_t       state;
  cmd_t          cmd_in;  // the command register
  job_t          cmd;  // the command under way
  logic          cmd_valid;  // the firmware wrote a command, not taken yet
  logic          tx_valid;  // the firmware wrote a byte, not taken yet
  logic    [7:0] wbyte;  // the byte to write, taken from tx
  logic          wlast;  // its tx.last
  logic          rx_valid;  // rx holds a byte the firmware has not read
  logic          rx_last;
  logic    [7:0] rx_byte;
  logic          missed_ack;

  logic          between;  // between commands: no op under way
  logic          waiting;  // ready for the next command (rx read, after a read)
  logic          take_cmd;  // a command is taken now
  logic          rw_cmd;  // it reads or writes
  logic          new_target;  // it needs a START: another address, or start set

  assign cmd_in.addr           = from_csr.i2c.cmd.addr.value;
  assign cmd_in.start          = from_csr.i2c.cmd.start.value;
  assign cmd_in.read           = from_csr.i2c.cmd.read.value;
  assign cmd_in.write          = from_csr.i2c.cmd.write.value;
  assign cmd_in.write_multiple = from_csr.i2c.cmd.write_multiple.value;
  assign cmd_in.stop           = from_csr.i2c.cmd.stop.value;

  assign between               = (state == M_FREE) | (state == M_WROTE) | (state == M_READ_WAIT);
  assign waiting               = between & ~((state == M_READ_WAIT) & rx_valid);
  assign take_cmd              = waiting & cmd_valid;
  assign rw_cmd                = cmd_in.read | cmd_in.write | cmd_in.write_multiple;
  assign new_target            = cmd_in.start | (cmd_in.addr != cmd.addr);

  //--------------------------------------
  // The engine, and what it does in each state
  //--------------------------------------
  logic          eng_go;
  i2c_op_t       eng_op;
  logic    [7:0] eng_tx;
  logic          eng_nack;
  logic          eng_done;
  logic    [7:0] eng_rx;
  logic          eng_acked;
  logic          bus_active;
  logic          sent;  // the op of this state has gone to the engine

  always_comb begin : _op
    eng_op   = I2C_STOP;
    eng_tx   = wbyte;
    eng_nack = 1'b1;
    unique0 case (state)
      M_START:                                 eng_op = I2C_START;
      M_ADDR: begin
        eng_op = I2C_WRITE;
        eng_tx = {cmd.addr, cmd.read};
      end
      M_WRITE:                                 eng_op = I2C_WRITE;
      M_READ:                                  eng_op = I2C_READ;
      M_ACK: begin
        eng_op   = I2C_ACK;
        eng_nack = 1'b0;
      end
      M_NACK_START, M_NACK_STOP:               eng_op = I2C_ACK;
      M_STOP:                                  eng_op = I2C_STOP;
      M_FREE, M_WROTE, M_READ_WAIT, M_TX_WAIT: ;  // no op: no command, or waiting
    endcase
  end : _op

  assign eng_go = ~between & (state != M_TX_WAIT) & ~sent;

  i2c_engine #(
      .CLK_MHZ (CLK_MHZ),
      .I2C_KHZ (I2C_KHZ)
  ) u_engine (
      .arst_n     (arst_n),
      .clk        (clk),
      .go         (eng_go),
      .op         (eng_op),
      .tx_data    (eng_tx),
      .nack       (eng_nack),
      .busy       (  /*LINT:OK*/),  // done tells when an op ends
      .done       (eng_done),
      .rx_data    (eng_rx),
      .acked      (eng_acked),
      .bus_active (bus_active),
      .scl        (scl),
      .sda        (sda)
  );

  //--------------------------------------
  // The state machine: commands in, engine ops out
  //--------------------------------------
  always_ff @(negedge arst_n or posedge clk) begin : _fsm
    if (arst_n == 1'b0) begin
      state <= M_FREE;
      cmd   <= '0;
      sent  <= 1'b0;
      wbyte <= '0;
      wlast <= 1'b0;
    end
    else begin
      if (eng_go == 1'b1) begin
        sent <= 1'b1;
      end
      if (eng_done == 1'b1) begin
        sent <= 1'b0;
      end

      unique case (state)
        M_FREE, M_WROTE, M_READ_WAIT: begin
          if ((take_cmd == 1'b1) && (rw_cmd == 1'b1)) begin
            cmd.addr           <= cmd_in.addr;
            cmd.read           <= cmd_in.read;
            cmd.write_multiple <= cmd_in.write_multiple;
            cmd.stop           <= cmd_in.stop;
            unique case (state)
              M_FREE: state <= M_START;
              M_WROTE: begin
                if ((new_target == 1'b1) || (cmd_in.read == 1'b1)) begin
                  state <= M_START;
                end
                else begin
                  state <= M_TX_WAIT;  // write on, no new address byte
                end
              end
              default: begin  // M_READ_WAIT
                if ((new_target == 1'b1) || (cmd_in.read == 1'b0)) begin
                  state <= M_NACK_START;
                end
                else begin
                  state <= M_ACK;  // read on
                end
              end
            endcase
          end
          else if ((take_cmd == 1'b1) && (cmd_in.stop == 1'b1)) begin  // stop alone
            unique case (state)
              M_WROTE:     state <= M_STOP;
              M_READ_WAIT: state <= M_NACK_STOP;
              default:     state <= M_FREE;  // nothing to stop
            endcase
          end
        end

        M_TX_WAIT: begin
          if (tx_valid == 1'b1) begin
            wbyte <= from_csr.i2c.tx.data.value;
            wlast <= from_csr.i2c.tx.last.value;
            state <= M_WRITE;
          end
        end

        M_START: begin
          if (eng_done == 1'b1) begin
            state <= M_ADDR;
          end
        end

        M_ADDR: begin
          if (eng_done == 1'b1) begin
            state <= cmd.read ? M_READ : M_TX_WAIT;
          end
        end

        M_WRITE: begin
          if (eng_done == 1'b1) begin
            if ((cmd.write_multiple == 1'b1) && (wlast == 1'b0)) begin
              state <= M_TX_WAIT;
            end
            else begin
              state <= cmd.stop ? M_STOP : M_WROTE;
            end
          end
        end

        M_READ: begin
          if (eng_done == 1'b1) begin
            state <= cmd.stop ? M_NACK_STOP : M_READ_WAIT;
          end
        end

        M_ACK: begin
          if (eng_done == 1'b1) begin
            state <= M_READ;
          end
        end

        M_NACK_START: begin
          if (eng_done == 1'b1) begin
            state <= M_START;
          end
        end

        M_NACK_STOP: begin
          if (eng_done == 1'b1) begin
            state <= M_STOP;
          end
        end

        M_STOP: begin
          if (eng_done == 1'b1) begin
            state <= M_FREE;
          end
        end

        default: begin
          state <= M_FREE;
        end
      endcase
    end
  end : _fsm

  logic nacked;  // the address or a byte written got no ACK

  assign nacked = eng_done & ((state == M_ADDR) | (state == M_WRITE)) & ~eng_acked;

  //--------------------------------------
  // The CSR side: a command and a tx byte wait here until taken; a byte
  // read waits in rx until the firmware reads it (rx.data.swacc).
  // The read clears rx_valid a clock later, off the CSR decode path
  // (timing); a byte that came in the clock of the read stays.
  //--------------------------------------
  logic rx_read;  // rx was read a clock ago
  logic rx_new;  // a byte came in then, after the read

  always_ff @(negedge arst_n or posedge clk) begin : _csr
    if (arst_n == 1'b0) begin
      cmd_valid  <= 1'b0;
      tx_valid   <= 1'b0;
      rx_valid   <= 1'b0;
      rx_last    <= 1'b0;
      rx_byte    <= '0;
      missed_ack <= 1'b0;
      rx_read    <= 1'b0;
      rx_new     <= 1'b0;
    end
    else begin
      rx_read <= from_csr.i2c.rx.data.swacc;
      rx_new  <= (state == M_READ) & eng_done;

      if (from_csr.i2c.cmd_trigger.write.value == 1'b1) begin
        cmd_valid <= 1'b1;
      end
      else if (take_cmd == 1'b1) begin
        cmd_valid <= 1'b0;
      end

      if (from_csr.i2c.tx_trigger.write.value == 1'b1) begin
        tx_valid <= 1'b1;
      end
      else if ((state == M_TX_WAIT) && (tx_valid == 1'b1)) begin
        tx_valid <= 1'b0;
      end

      // a new byte wins over the firmware's read of the old one
      if ((state == M_READ) && (eng_done == 1'b1)) begin
        rx_valid <= 1'b1;
        rx_last  <= cmd.stop;
        rx_byte  <= eng_rx;
      end
      else if ((rx_read == 1'b1) && (rx_new == 1'b0)) begin
        rx_valid <= 1'b0;
      end

      // a NACK wins over the clear by a new command
      if (nacked == 1'b1) begin
        missed_ack <= 1'b1;
      end
      else if (from_csr.i2c.cmd_trigger.write.value == 1'b1) begin
        missed_ack <= 1'b0;
      end
    end
  end : _csr

  always_comb begin : _to_csr
    to_csr.status.cmd_ready.next  = waiting & ~cmd_valid;
    to_csr.status.tx_ready.next   = ~tx_valid;
    to_csr.status.rx_valid.next   = rx_valid;
    to_csr.status.busy.next       = cmd_valid | ~between;
    to_csr.status.bus_active.next = bus_active;
    to_csr.status.missed_ack.next = missed_ack;
    to_csr.rx.valid.next          = rx_valid;
    to_csr.rx.last.next           = rx_last;
    to_csr.rx.data.next           = rx_byte;
    to_csr.info.khz.next          = 16'(I2C_KHZ);
  end : _to_csr

endmodule : i2c_master

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
