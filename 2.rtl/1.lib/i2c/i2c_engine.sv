// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   An I2C bus master, one operation at a time: a START, a byte out, a
//   byte in, our ACK or NACK, a STOP (i2c_pkg's i2c_op_t). Pulse go with
//   op; done pulses when it is over. A read of a monitor's EDID:
//
//     START, WRITE a0 (0x50 + W), WRITE 00 (the offset),
//     START (a repeated START), WRITE a1 (0x50 + R),
//     READ, ACK, READ, ACK, ... READ, NACK, STOP
//
//   Two wires, both open drain: a device pulls a line low or lets it go,
//   and a pull-up resistor lifts it. Nobody drives a line high, so two
//   devices never fight: the line is low when anyone pulls it (wired-AND).
//   scl_o and sda_o are what we do to the lines: 0 pulls low, 1 lets go.
//   Both are flops that drive the pins' output enables and nothing else,
//   so the tools can put them in the pins' I/O blocks (IOB flops). SCL's
//   is a copy of the state machine's scl_q, a clock later: a flop that
//   fed its own logic would have to stay outside the I/O block.
//
//   The rules on the wire:
//     - SDA changes only while SCL is low; a device reads it while SCL is
//       high. Two exceptions, both while SCL is high: SDA falling is a
//       START, SDA rising a STOP.
//     - every byte is 9 SCL clocks: 8 bits, most significant first, then
//       the receiver's ACK bit (0: ACK, 1: NACK).
//
//   One bit, in clocks of clk (LOW, HIGH: i2c_pkg's timing):
//
//     SCL  ____________________/'''''''''''''''''''''\____
//          |<------ LOW ------>|<------- HIGH ------>|
//     SDA  ===X================X======================X====
//             HOLD: SDA takes        HIGH / 2: we read SDA
//             the next bit
//
//   No second clock: SCL is a flop that this state machine sets and
//   clears, after counting clocks of clk, as lab 7's UART counts its bits.
//
//   Clock stretching: a slow device may hold SCL low after we let it go.
//   We count SCL high from when we see the line high, not from when we let
//   it go (S_RISE). The lines come in through two flops each (a
//   synchronizer): they change when they like, not on clk.
//
//   Without a START first, the other operations do nothing (done at once).
//
//   Another master on the bus: a START waits for a free bus (S_WAIT): no
//   START seen without its STOP, and both lines high for tBUF. That is the
//   first step to many masters, not all of it: two masters that start at
//   the same moment both go on, as there is no arbitration (a master that
//   lets SDA go high, but reads it low, has lost the bus and must stop).
//   The HDMI DDC lines have one master, us.
//
//   A stuck bus: no SCL edge for 25 ms (SMBus tTIMEOUT) while a START
//   waits, or while SCL is held low in a bit. A START then clears the bus
//   once (UM10204 3.1.16): 9 SCL clocks with SDA let go, so a device
//   stuck mid-byte lets go, then a STOP. If the bus is still stuck, or SCL
//   is held low, the START gives up: done, the bus not ours, so the ops
//   that follow do nothing and get no ACK. A bit with SCL held low ends
//   the same way.
//==========================================================================

module i2c_engine
  import i2c_pkg::*;
#(
    parameter int CLK_MHZ = 108,  // clk
    parameter int I2C_KHZ = 100   // the bus clock: 100 (standard mode) or 400 (fast mode)
) (
    input  logic          arst_n,
    input  logic          clk,

    input  logic          go,          // one clock: do op (ignored while busy)
    input  i2c_op_t       op,
    input  logic    [7:0] tx_data,     // I2C_WRITE: the byte
    input  logic          nack,        // I2C_ACK: 1 answers NACK, 0 ACK
    output logic          busy,
    output logic          done,        // one clock: op is over, rx_data and acked hold its result
    output logic    [7:0] rx_data,     // I2C_READ: the byte
    output logic          acked,       // I2C_WRITE: 1 when the device pulled SDA low in the ACK bit
    output logic          bus_active,  // a START seen on the bus, no STOP yet (any master)

    inout  wire           scl,         // pins, open drain
    inout  wire           sda
);

  if ((I2C_KHZ != 100) && (I2C_KHZ != 400)) begin : g_bad_khz
    $error("i2c_engine: I2C_KHZ = %0d; 100 or 400", I2C_KHZ);
  end

  localparam int LOW = ns_to_clks(t_low_ns(I2C_KHZ), CLK_MHZ);  // SCL low: 540 / 162 clocks
  localparam int HIGH = ns_to_clks(t_high_ns(I2C_KHZ), CLK_MHZ);  // SCL high: 540 / 108 clocks
  localparam int HOLD = LOW / 4;  // SDA changes this long after SCL falls
  localparam int CNT_W = $clog2((LOW > HIGH) ? LOW : HIGH);

  localparam int STUCK = 25_000 * CLK_MHZ;  // 25 ms with no SCL edge: the bus is stuck
  localparam int STUCK_W = $clog2(STUCK + 1);

  typedef enum logic [2:0] {
    S_IDLE,   // wait for go; SCL stays as the last op left it: low while the bus is ours
    S_WAIT,   // a START: wait for a free bus (another master may hold it)
    S_LOW,    // SCL low: SDA takes the next bit at HOLD; at LOW, let SCL go
    S_RISE,   // SCL let go: wait until the line is high (a device may hold it low)
    S_HIGH,   // SCL high: SDA steady, read in the middle
    S_START,  // SDA fell while SCL high: hold the START, then SCL low
    S_FREE    // SDA rose while SCL high (a STOP): the bus free time
  } state_t;

  // the bus clear of a START on a stuck bus
  typedef enum logic [1:0] {
    CLR_NONE,   // none
    CLR_CLOCK,  // 9 SCL clocks, SDA let go
    CLR_STOP,   // then a STOP
    CLR_DONE    // done once: a START that still finds the bus stuck gives up
  } clear_t;

  state_t              state;
  i2c_op_t             op_q;  // the op on the wire
  logic    [CNT_W-1:0] cnt;  // clocks in this state
  logic    [      3:0] bits;  // bits of op still to go
  logic    [      8:0] sh;  // out at the top (sh[8]: what SDA gets), the line in at the bottom
  logic                scl_q;  // the state machine's SCL: 0 pull low, 1 let go
  logic                scl_o;  // scl_q a clock later, at the pin
  logic                sda_o;  // 0: pull SDA low, 1: let it go
  logic                ours;  // the bus is ours: from our START to our STOP
  clear_t              clr;

  // the bus is free: no START without its STOP, both lines high for tBUF
  localparam int BUF   = LOW;              // tBUF: i2c_pkg
  localparam int BUF_W = $clog2(BUF + 1);
  logic [  BUF_W-1:0] free_cnt;
  logic               bus_free;

  // the lines, through two flops each
  logic               scl_pad;
  logic               sda_pad;
  logic [        1:0] scl_sync;
  logic [        1:0] sda_sync;
  logic               scl_line;  // SCL, synchronized
  logic               sda_line;  // SDA, synchronized
  logic               sda_was;  // sda_line a clock ago
  logic               scl_was;  // scl_line a clock ago
  logic [STUCK_W-1:0] stuck_cnt;  // clocks with no SCL edge, while a START waits or SCL is low
  logic               stuck;

  assign scl_line = scl_sync[1];
  assign sda_line = sda_sync[1];
  assign busy     = (state != S_IDLE);
  assign bus_free = (free_cnt == BUF_W'(BUF));
  assign stuck    = (stuck_cnt == STUCK_W'(STUCK));

  //--------------------------------------
  // The pins: an output enable each, and the line back in. The output
  // itself is always 0: we pull low or we let go
  //--------------------------------------
  fpga_iobuf u_scl (
      .i   (1'b0),
      .o   (scl_pad),
      .hiz (scl_o),
      .pad (scl)
  );

  fpga_iobuf u_sda (
      .i   (1'b0),
      .o   (sda_pad),
      .hiz (sda_o),
      .pad (sda)
  );

  always_ff @(negedge arst_n or posedge clk) begin : _pin
    if (arst_n == 1'b0) begin
      scl_o <= 1'b1;
    end
    else begin
      scl_o <= scl_q;
    end
  end : _pin

  always_ff @(negedge arst_n or posedge clk) begin : _sync
    if (arst_n == 1'b0) begin
      scl_sync <= '1;  // the lines idle: high
      sda_sync <= '1;
      sda_was  <= 1'b1;
      scl_was  <= 1'b1;
    end
    else begin
      scl_sync <= {scl_sync[0], scl_pad};
      sda_sync <= {sda_sync[0], sda_pad};
      sda_was  <= sda_line;
      scl_was  <= scl_line;
    end
  end : _sync

  //--------------------------------------
  // Any START or STOP on the bus, ours or another master's
  //--------------------------------------
  always_ff @(negedge arst_n or posedge clk) begin : _bus_watch
    if (arst_n == 1'b0) begin
      bus_active <= 1'b0;
    end
    else if (scl_line == 1'b1) begin
      if ((sda_was == 1'b1) && (sda_line == 1'b0)) begin
        bus_active <= 1'b1;  // a START
      end
      else if ((sda_was == 1'b0) && (sda_line == 1'b1)) begin
        bus_active <= 1'b0;  // a STOP
      end
    end
  end : _bus_watch

  always_ff @(negedge arst_n or posedge clk) begin : _bus_free
    if (arst_n == 1'b0) begin
      free_cnt <= '0;  // out of reset: the bus may be busy
    end
    else if ((bus_active == 1'b1) || (scl_line == 1'b0) || (sda_line == 1'b0)) begin
      free_cnt <= '0;
    end
    else if (bus_free == 1'b0) begin
      free_cnt <= free_cnt + 1'b1;
    end
  end : _bus_free

  // a stuck bus: no SCL edge while a START waits or while SCL is let go
  always_ff @(negedge arst_n or posedge clk) begin : _stuck
    if (arst_n == 1'b0) begin
      stuck_cnt <= '0;
    end
    else if (((state != S_WAIT) && (state != S_RISE)) || (scl_line != scl_was)) begin
      stuck_cnt <= '0;
    end
    else if (stuck == 1'b0) begin
      stuck_cnt <= stuck_cnt + 1'b1;
    end
  end : _stuck

  //--------------------------------------
  // The state machine: one op, bit by bit
  //--------------------------------------
  always_ff @(negedge arst_n or posedge clk) begin : _fsm
    if (arst_n == 1'b0) begin
      state   <= S_IDLE;
      op_q    <= I2C_STOP;
      cnt     <= '0;
      bits    <= '0;
      sh      <= '1;
      scl_q   <= 1'b1;
      sda_o   <= 1'b1;
      ours    <= 1'b0;
      clr     <= CLR_NONE;
      done    <= 1'b0;
      rx_data <= '0;
      acked   <= 1'b0;
    end
    else begin
      done <= 1'b0;
      cnt  <= cnt + 1'b1;

      unique case (state)
        S_IDLE: begin
          if (go == 1'b1) begin
            op_q <= op;
            cnt  <= '0;
            bits <= 4'd1;
            unique case (op)
              I2C_START: sh <= '1;  // in the low phase, let SDA go: it must be high
              I2C_WRITE: begin
                sh   <= {tx_data, 1'b1};  // the byte, then let go: the device's ACK
                bits <= 4'd9;
              end
              I2C_READ: begin
                sh   <= '1;  // let go 8 times: the device drives SDA
                bits <= 4'd8;
              end
              I2C_ACK:   sh <= {nack, 8'hff};  // 0 is ACK
              I2C_STOP:  sh <= '0;  // in the low phase, pull SDA low: it must rise
              default:   sh <= '1;
            endcase
            // a START on a bus not ours: wait until it is free; a repeated
            // START, and anything else, needs the bus ours
            if ((op == I2C_START) && (ours == 1'b0)) begin
              state <= S_WAIT;
            end
            else if (ours == 1'b1) begin
              state <= S_LOW;
            end
            else begin
              done  <= 1'b1;
              acked <= 1'b0;
            end
          end
        end

        S_WAIT: begin
          cnt <= '0;
          if (bus_free == 1'b1) begin
            state <= S_LOW;
          end
          else if ((stuck == 1'b1) && ((clr == CLR_DONE) || (scl_line == 1'b0))) begin
            clr   <= CLR_NONE;  // still stuck, or SCL held low: give up
            state <= S_IDLE;
            done  <= 1'b1;
            acked <= 1'b0;
          end
          else if (stuck == 1'b1) begin
            op_q  <= I2C_READ;  // the bus clear: 9 clocks, SDA let go
            sh    <= '1;
            bits  <= 4'd9;
            scl_q <= 1'b0;
            clr   <= CLR_CLOCK;
            state <= S_LOW;
          end
        end

        S_LOW: begin
          if (cnt == CNT_W'(HOLD)) begin
            sda_o <= sh[8];  // SCL is low: SDA may change
          end
          if (cnt == CNT_W'(LOW - 1)) begin
            scl_q <= 1'b1;
            state <= S_RISE;
          end
        end

        S_RISE: begin
          cnt <= '0;
          if (scl_line == 1'b1) begin  // nobody holds SCL low any more
            state <= S_HIGH;
          end
          else if (stuck == 1'b1) begin  // held low too long: give up the op and the bus
            sda_o <= 1'b1;
            ours  <= 1'b0;
            clr   <= CLR_NONE;
            state <= S_IDLE;
            done  <= 1'b1;
            acked <= 1'b0;
          end
        end

        S_HIGH: begin
          if (cnt == CNT_W'(HIGH / 2)) begin
            sh <= {sh[7:0], sda_line};  // read the bit
          end
          if (cnt == CNT_W'(HIGH - 1)) begin
            cnt <= '0;
            unique case (op_q)
              I2C_START: begin
                sda_o <= 1'b0;  // SDA falls while SCL is high: START
                state <= S_START;
              end
              I2C_STOP: begin
                sda_o <= 1'b1;  // SDA rises while SCL is high: STOP
                ours  <= 1'b0;
                state <= S_FREE;
              end
              default: begin  // the end of a bit
                scl_q <= 1'b0;
                bits  <= bits - 1'b1;
                if ((bits == 4'd1) && (clr == CLR_CLOCK)) begin
                  op_q  <= I2C_STOP;  // the bus clear's clocks are out: its STOP
                  sh    <= '0;
                  clr   <= CLR_STOP;
                  state <= S_LOW;
                end
                else if (bits == 4'd1) begin
                  state <= S_IDLE;
                  done  <= 1'b1;
                  if (op_q == I2C_READ) begin
                    rx_data <= sh[7:0];  // the 8 bits read
                  end
                  if (op_q == I2C_WRITE) begin
                    acked <= ~sh[0];  // the last bit read: the device's ACK
                  end
                end
                else begin
                  state <= S_LOW;
                end
              end
            endcase
          end
        end

        S_START: begin
          if (cnt == CNT_W'(HIGH - 1)) begin
            scl_q <= 1'b0;  // the bus is ours
            ours  <= 1'b1;
            clr   <= CLR_NONE;
            state <= S_IDLE;
            done  <= 1'b1;
          end
        end

        S_FREE: begin
          if ((cnt == CNT_W'(LOW - 1)) && (clr == CLR_STOP)) begin
            op_q  <= I2C_START;  // the bus clear is over: the START waits again
            sh    <= '1;
            clr   <= CLR_DONE;
            state <= S_WAIT;
          end
          else if (cnt == CNT_W'(LOW - 1)) begin
            state <= S_IDLE;
            done  <= 1'b1;
          end
        end

        default: begin
          state <= S_IDLE;
        end
      endcase
    end
  end : _fsm

endmodule : i2c_engine

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
