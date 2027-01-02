// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 19, part 8: the Sound Blaster Pro 2's FM part, our OPL3 (parts 2
//   to 7) behind the card's ports.
//
//     CPU write --> held --> the YMF262's bus cycle --> opl3 --> A, B
//                    ^
//                    the window: after a sweep, before the next one
//
//   - The OPL3 steps on ce, every 4th clock of 108 MHz (27 MHz): 544 steps
//     a sample, 2176 clocks, one I2S frame at BCLK_HALF 34 (49632 Hz)
//   - A write of a register's number goes to the chip at once. A write of
//     its data waits until the chip is between two sweeps, so it lands
//     between two samples, as Nuked-OPL3 takes it in the bench
//   - busy: a write not in the chip yet. The card holds the bus meanwhile
//     (rdy low), as an ISA card holds IOCHRDY: the CPU's store waits, up
//     to 7 us (the 164 steps the window is shut, then the cycle)
//   - Each bus cycle: wr_n low for 2 steps, then high for 2, as
//     vgm_player does in part 7
//   - status: the YMF262's status register (the timers), as the CPU reads
//     it at the card's port 0
//==========================================================================

module sb_fm
  import opl3_pkg::*;
  import opl3_regs_pkg::*;
#(
    parameter int SAMPLE_CLKS = 544,  // steps a sample
    parameter int WINDOW      = 380,  // steps after valid: a data write may start (checked)
    parameter int CE_DIV      = 4     // clocks a step: 4 at 108 MHz (part 10: 2)
) (
    input  logic               arst_n,   //i
    input  logic               clk,      //i
    input  logic               wr,       //i one clock: a CPU write
    input  logic        [ 1:0] port,     //i A1: the bank, A0: the data
    input  logic        [ 7:0] wr_data,  //i
    output logic               busy,     //o the write is not in the chip yet
    output logic        [ 7:0] status,   //o the YMF262's status
    output logic signed [15:0] a,        //o the left output
    output logic signed [15:0] b,        //o the right output
    output logic               fresh     //o one clock: a, b are new (part 10)
);

  localparam int SW    = $clog2(SAMPLE_CLKS);
  localparam int DW    = $clog2(CE_DIV);

  // The window must close in time: a data write that starts in it ends
  // before the next sweep. The sweep: 38 slots of 4 steps, valid 2 steps on
  // (opl3.sv). A bus cycle: wr_n low 2 steps, high 2
  localparam int SWEEP = (SLOTS + 2) * STEPS + 2;
  localparam int CYCLE = 4;

  if (WINDOW + CYCLE > SAMPLE_CLKS - SWEEP) begin : g_bad_window
    $error("sb_fm: WINDOW = %0d; at most %0d", WINDOW, SAMPLE_CLKS - SWEEP - CYCLE);
  end

  //--------------------------------------
  // The clock enable: every CE_DIV-th clock
  //--------------------------------------
  logic [DW-1:0] div;
  logic          ce;

  always_ff @(negedge arst_n or posedge clk) begin : _ce
    if (arst_n == 1'b0) begin
      div <= '0;
      ce  <= 1'b0;
    end
    else begin
      div <= div + DW'(1);
      ce  <= (div == DW'(CE_DIV - 2));
    end
  end : _ce

  //--------------------------------------
  // The chip
  //--------------------------------------
  logic cs_n, wr_n;
  host_addr_t       address;
  logic       [7:0] din;
  logic             opl_valid;
  sample_t opl_a, opl_b;
  logic [31:0] NC_opl_cd;  // C, D: the SB Pro's DAC takes A and B

  opl3 #(
      .SAMPLE_CLKS (SAMPLE_CLKS)
  ) u_opl3 (
      .clk          (clk),
      .ic_n         (arst_n),
      .ce           (ce),
      .cs_n         (cs_n),
      .wr_n         (wr_n),
      .address      (address),
      .din          (din),
      .dout         (status),
      .irq_n        (  /*LINT:OK*/),              // the SB Pro wires no FM IRQ
      .sample_valid (opl_valid),
      .sample       ({NC_opl_cd, opl_b, opl_a}),
      .led          (  /*LINT:OK*/)
  );

  //--------------------------------------
  // The window: steps since the sweep's end
  //--------------------------------------
  logic [SW-1:0] steps;
  logic          open;

  // valid is a flop of ce: high for a step. With ce it is seen once
  always_ff @(negedge arst_n or posedge clk) begin : _steps
    if (arst_n == 1'b0) begin
      steps <= SW'(SAMPLE_CLKS - 1);
    end
    else if (ce == 1'b1) begin
      if (opl_valid == 1'b1) begin
        steps <= '0;
      end
      else if (steps != SW'(SAMPLE_CLKS - 1)) begin
        steps <= steps + SW'(1);
      end
    end
  end : _steps

  assign open = (steps < SW'(WINDOW));

  //--------------------------------------
  // The write: held, then one bus cycle
  //--------------------------------------
  typedef enum logic [1:0] {
    IDLE = 2'd0,  // nothing held
    HOLD = 2'd1,  // a write waits for its window
    LOW  = 2'd2,  // wr_n low
    HIGH = 2'd3   // wr_n high again
  } fm_state_t;

  fm_state_t       state;
  logic      [1:0] n;  // steps in LOW, HIGH
  logic      [1:0] w_port;
  logic      [7:0] w_data;

  always_ff @(negedge arst_n or posedge clk) begin : _write
    if (arst_n == 1'b0) begin
      state   <= IDLE;
      n       <= '0;
      w_port  <= '0;
      w_data  <= '0;
      cs_n    <= 1'b1;
      wr_n    <= 1'b1;
      address <= '0;
      din     <= '0;
    end
    else begin
      if ((state == IDLE) && (wr == 1'b1)) begin
        w_port <= port;
        w_data <= wr_data;
        state  <= HOLD;
      end
      // the bus cycle moves on the chip's steps
      if (ce == 1'b1) begin
        unique case (state)
          HOLD: begin
            // the register's number: any time; the data: in the window
            if ((w_port[0] == 1'b0) || (open == 1'b1)) begin
              cs_n    <= 1'b0;
              wr_n    <= 1'b0;
              address <= host_addr_t'(w_port);
              din     <= w_data;
              n       <= '0;
              state   <= LOW;
            end
          end
          LOW: begin
            n <= n + 2'd1;
            if (n == 2'd1) begin
              cs_n  <= 1'b1;
              wr_n  <= 1'b1;
              n     <= '0;
              state <= HIGH;
            end
          end
          HIGH: begin
            n <= n + 2'd1;
            if (n == 2'd1) begin
              address <= '0;  // port 0 again: the status
              state   <= IDLE;
            end
          end
          default: begin
          end
        endcase
      end
    end
  end : _write

  assign busy = (state != IDLE);

  //--------------------------------------
  // The outputs: A left, B right, taken at valid (a step long: once, with
  // ce)
  //--------------------------------------
  always_ff @(negedge arst_n or posedge clk) begin : _out
    if (arst_n == 1'b0) begin
      a     <= '0;
      b     <= '0;
      fresh <= 1'b0;
    end
    else begin
      fresh <= opl_valid & ce;
      if ((opl_valid == 1'b1) && (ce == 1'b1)) begin
        a <= $signed(opl_a);
        b <= $signed(opl_b);
      end
    end
  end : _out

endmodule : sb_fm

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 19: Soundblaster
// -----------------------------------------------------------------------------
