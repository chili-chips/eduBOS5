// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 19: a VGM-style player in the CPU's place. It plays the register
//   writes of a ROM (opl3-test.INIT.vh, from make_vgm.py) into the OPL3's
//   host bus, each at its sample.
//
//     ROM --> word --> FSM --> cs_n, wr_n, address, din (the YMF262's bus)
//                       ^
//                       sample: the chip's sample strobe, the time base
//
//   A ROM word, kind in [17:16]:
//     0, 1  write: bank, register [15:8], data [7:0]
//     2     wait: [15:0] samples
//     3     mark: a section starts, its number in [15:0]; ffff: the end
//
//   - the writes start right after a sample, so the chip takes them all
//     before its next one. make_vgm.py puts at most 32 writes there
//   - a write is two bus cycles, as on the YMF262: the register's number
//     to address {bank, 0}, then the data to address {bank, 1}. Each cycle:
//     wr_n low for 2 clocks, then high for 2
//   - the end: back to the start (LOOP), or stop
//==========================================================================

module vgm_player #(
    parameter int AW   = 10,   // the ROM holds 2**AW words
    parameter bit LOOP = 1'b1  // 1: play again from the start
) (
    input  logic        clk,
    input  logic        srst_n,
    input  logic        sample,   // one clock: the chip made a sample

    // the YMF262's host bus
    output logic        cs_n,
    output logic        wr_n,
    output logic [1:0]  address,
    output logic [7:0]  din,

    output logic        mark,     // one clock: a section starts
    output logic [15:0] section,
    output logic        done      // one clock: the end of the music
);

  localparam logic [15:0] END = 16'hffff;

  //--------------------------------------
  // The ROM: read with a clock
  //--------------------------------------
  logic [  17:0] rom  [2**AW];
  logic [AW-1:0] pc;
  logic [  17:0] word;

  initial begin
    `include "opl3-test.INIT.vh"
  end

  always_ff @(posedge clk) begin : _rom
    word <= rom[pc];
  end : _rom

  //--------------------------------------
  // The FSM
  //--------------------------------------
  typedef enum logic [2:0] {
    S_SAMPLE = 3'd0,  // wait for a sample, then the writes
    S_READ   = 3'd1,  // the ROM reads pc
    S_DECODE = 3'd2,
    S_BUS    = 3'd3,  // a write's two bus cycles
    S_WAIT   = 3'd4,  // samples to wait
    S_STOP   = 3'd5
  } state_e;

  state_e        state;
  logic   [ 2:0] phase;  // the bus cycles: 0-1 low, 2-3 high, 4-5 low, 6-7 high
  logic   [15:0] count;  // samples still to wait
  logic          bank;
  logic   [ 7:0] reg_n;
  logic   [ 7:0] data;

  always_ff @(negedge srst_n or posedge clk) begin : _fsm
    if (srst_n == 1'b0) begin
      state   <= S_SAMPLE;
      pc      <= '0;
      phase   <= '0;
      count   <= '0;
      cs_n    <= 1'b1;
      wr_n    <= 1'b1;
      mark    <= 1'b0;
      done    <= 1'b0;
      section <= '0;
    end
    else begin
      mark <= 1'b0;
      done <= 1'b0;
      unique case (state)
        S_SAMPLE: begin
          if (sample == 1'b1) begin
            state <= S_READ;
          end
        end

        S_READ: begin
          state <= S_DECODE;
        end

        S_DECODE: begin
          unique case (word[17:16])
            2'd0, 2'd1: begin
              state <= S_BUS;
              phase <= '0;
            end
            2'd2: begin
              state <= S_WAIT;
              count <= word[15:0];
              pc    <= pc + 1'b1;
            end
            default: begin
              mark    <= 1'b1;
              section <= word[15:0];
              if (word[15:0] == END) begin
                done  <= 1'b1;
                pc    <= '0;
                state <= LOOP ? S_READ : S_STOP;
              end
              else begin
                pc    <= pc + 1'b1;
                state <= S_READ;
              end
            end
          endcase
        end

        S_BUS: begin
          phase <= phase + 1'b1;
          cs_n  <= phase[1];
          wr_n  <= phase[1];
          if (phase == 3'd7) begin
            pc    <= pc + 1'b1;
            state <= S_READ;
          end
        end

        S_WAIT: begin
          if (sample == 1'b1) begin
            count <= count - 1'b1;
            if (count == 16'd1) begin
              state <= S_READ;
            end
          end
        end

        default: begin  // S_STOP
          state <= S_STOP;
        end
      endcase
    end
  end : _fsm

  // the bus's address and data: the register's number, then the data
  always_ff @(posedge clk) begin : _bus
    if (state == S_DECODE) begin
      bank  <= word[16];
      reg_n <= word[15:8];
      data  <= word[7:0];
    end
  end : _bus

  assign address = {bank, phase[2]};
  assign din     = phase[2] ? data : reg_n;

endmodule : vgm_player

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 19: Soundblaster
// -----------------------------------------------------------------------------
