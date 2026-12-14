// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Reads the monitor's EDID over I2C: it tells i2c_engine what to do, one
//   operation at a time, and looks at each byte as it comes in. The bus,
//   op by op:
//
//     S_START    START
//     S_ADDR_W   a0     0x50 + W: "monitor, listen"    <- ACK
//     S_OFFSET   00     "from byte 0"                  <- ACK
//     S_RESTART  START  (a repeated START: the bus stays ours)
//     S_ADDR_R   a1     0x50 + R: "monitor, talk"      <- ACK
//     S_READ     a byte comes in   } 128 times; we answer ACK, and
//     S_ANSWER   ACK or NACK       } NACK after the last: "enough"
//     S_STOP     STOP
//
//   No ACK to a0, 00 or a1: no monitor. Then straight to the STOP.
//
//   One op with i2c_engine: pulse go, wait for done. As lab 10's
//   flash_reader does with spi_master.
//
//   No byte is kept but what the printer needs: the sum of all 128, the
//   maker, and the name, when a descriptor says it has it.
//==========================================================================

module edid_reader
  import lab_11_pkg::*;
  import i2c_pkg::*;
(
    input  logic          clk,
    input  logic          srst_n,

    input  logic          go,        // one clock: read the EDID
    output logic          idle,      // 1: ready for go
    output logic          done,      // one clock: edid holds the news
    output edid_t         edid,

    // to i2c_engine
    output logic          i2c_go,
    output i2c_op_t       i2c_op,
    output logic    [7:0] i2c_tx,
    output logic          i2c_nack,
    input  logic          i2c_done,
    input  logic    [7:0] i2c_rx,
    input  logic          i2c_acked
);

  localparam int    N_W     = $clog2(N_EDID);
  localparam int    P_W     = $clog2(DESC_LEN);
  localparam int    J_W     = $clog2(NAME_LEN);

  // no name descriptor: the name says so
  localparam name_t NO_NAME = to_name({"(none)", {(NAME_LEN - 6) {8'h0a}}});

  typedef enum logic [3:0] {
    S_IDLE,     // wait for go
    S_START,    // START
    S_ADDR_W,   // 0x50 + W
    S_OFFSET,   // the offset, 0
    S_RESTART,  // a repeated START
    S_ADDR_R,   // 0x50 + R
    S_READ,     // byte n comes in
    S_ANSWER,   // ACK, or NACK after the last byte
    S_STOP      // STOP
  } state_t;

  state_t           state;
  logic             sent;  // the op of this state has gone to the engine
  logic   [N_W-1:0] n;  // which byte of the EDID
  logic             last;  // n is the last byte
  logic   [    7:0] sum;  // the bytes so far, added up
  logic   [P_W-1:0] p;  // the byte's place in its descriptor
  logic             zeros;  // the descriptor so far starts 00 00
  logic             is_name;  // the descriptor holds the name
  logic             acked;
  logic             sum_ok;
  logic   [   15:0] maker;
  name_t            name;

  assign edid     = {acked, sum_ok, maker, name};

  assign idle     = (state == S_IDLE);
  assign last     = (n == N_W'(N_EDID - 1));
  assign i2c_go   = ~idle & ~sent;
  assign i2c_nack = last;  // ACK all but the last byte

  //--------------------------------------
  // What each state asks the engine for
  //--------------------------------------
  always_comb begin : _op
    i2c_op = I2C_STOP;
    i2c_tx = 8'h00;
    unique0 case (state)
      S_START, S_RESTART: i2c_op = I2C_START;
      S_ADDR_W: begin
        i2c_op = I2C_WRITE;
        i2c_tx = {EDID_ADDR, 1'b0};  // W: a0
      end
      S_OFFSET: begin
        i2c_op = I2C_WRITE;
        i2c_tx = 8'h00;
      end
      S_ADDR_R: begin
        i2c_op = I2C_WRITE;
        i2c_tx = {EDID_ADDR, 1'b1};  // R: a1
      end
      S_READ:             i2c_op = I2C_READ;
      S_ANSWER:           i2c_op = I2C_ACK;
      default:            i2c_op = I2C_STOP;  // S_STOP; S_IDLE does not ask
    endcase
  end : _op

  //--------------------------------------
  // The state machine
  //--------------------------------------
  always_ff @(negedge srst_n or posedge clk) begin : _fsm
    if (srst_n == 1'b0) begin
      state <= S_IDLE;
      sent  <= 1'b0;
      n     <= '0;
      done  <= 1'b0;
      acked <= 1'b0;
    end
    else begin
      done <= 1'b0;
      if (i2c_go == 1'b1) begin
        sent <= 1'b1;
      end
      if (i2c_done == 1'b1) begin
        sent <= 1'b0;
      end

      unique case (state)
        S_IDLE: begin
          if (go == 1'b1) begin
            state <= S_START;
            n     <= '0;
            acked <= 1'b1;  // until a byte goes unanswered
          end
        end
        S_START: begin
          if (i2c_done == 1'b1) begin
            state <= S_ADDR_W;
          end
        end
        S_ADDR_W, S_OFFSET, S_ADDR_R: begin
          if (i2c_done == 1'b1) begin
            if (i2c_acked == 1'b0) begin  // nobody there
              acked <= 1'b0;
              state <= S_STOP;
            end
            else begin
              unique case (state)
                S_ADDR_W: state <= S_OFFSET;
                S_OFFSET: state <= S_RESTART;
                default:  state <= S_READ;
              endcase
            end
          end
        end
        S_RESTART: begin
          if (i2c_done == 1'b1) begin
            state <= S_ADDR_R;
          end
        end
        S_READ: begin
          if (i2c_done == 1'b1) begin
            state <= S_ANSWER;
          end
        end
        S_ANSWER: begin
          if (i2c_done == 1'b1) begin
            n     <= n + 1'b1;
            state <= last ? S_STOP : S_READ;
          end
        end
        S_STOP: begin
          if (i2c_done == 1'b1) begin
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

  //--------------------------------------
  // Each byte as it comes in: add it up; keep the maker; find the name
  //--------------------------------------
  logic       start;  // a new read begins
  logic       got;  // a byte came in: i2c_rx
  logic [7:0] b;
  logic       in_desc;  // byte n is in a descriptor

  assign start   = go & idle;
  assign got     = (state == S_READ) & i2c_done;
  assign b       = i2c_rx;
  assign in_desc = (n >= N_W'(DESC_0)) & (n < N_W'(DESC_0 + N_DESC * DESC_LEN));

  always_ff @(negedge srst_n or posedge clk) begin : _look
    if (srst_n == 1'b0) begin
      sum     <= '0;
      p       <= '0;
      zeros   <= 1'b0;
      is_name <= 1'b0;
      sum_ok  <= 1'b0;
    end
    else if (start) begin
      sum     <= '0;
      p       <= '0;
      is_name <= 1'b0;
      sum_ok  <= 1'b0;
    end
    else if (got) begin
      sum <= sum + b;
      if (last) begin
        sum_ok <= ((sum + b) == 8'h00);
      end
      if (in_desc) begin
        p <= (p == P_W'(DESC_LEN - 1)) ? '0 : p + 1'b1;
        unique0 case (p)
          P_W'(0): zeros <= (b == 8'h00);
          P_W'(1): zeros <= zeros & (b == 8'h00);
          P_W'(3): is_name <= zeros & (b == TAG_NAME);
        endcase
      end
    end
  end : _look

  // the data: no reset
  always_ff @(posedge clk) begin : _keep
    if (start) begin
      name <= NO_NAME;
    end
    else if (got) begin
      if (n == N_W'(8)) begin
        maker[15:8] <= b;
      end
      if (n == N_W'(9)) begin
        maker[7:0] <= b;
      end
      if (in_desc && is_name && (p >= P_W'(5))) begin
        name[J_W'(p-P_W'(5))] <= b;
      end
    end
  end : _keep

endmodule : edid_reader

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 11: I2C master
// -----------------------------------------------------------------------------
