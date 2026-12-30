// SPDX-FileCopyrightText: 2014-2026 Greg Taylor <gtaylor@sonic.net>
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: LGPL-3.0-or-later

//==========================================================================
// Description:
//   Lab 19, part 2: timers 1 and 2, the status register and the IRQ.
//   Derived from opl3_fpga's timers.sv and timer.sv (Greg Taylor).
//
//   Each timer counts up from its preset, one step every few samples:
//     timer 1   4 samples   80.5 us
//     timer 2  16 samples  321.8 us
//   Past ff it loads the preset again and sets its flag, unless masked.
//   So it overflows every (256 - preset) steps. A start bit going high
//   loads the preset and begins a full step.
//
//   The status register: bit 7 IRQ (either flag), 6 timer 1, 5 timer 2.
//   04 with bit 7 clears both flags. irq_n is low while a flag is set.
//
//   The real chip's steps come from its sample clock, so these do too.
//   Upstream counted 2800 and 11200 clocks of 35 MHz, in two 12- and
//   14-bit counters, and had the timers off to save area.
//==========================================================================

module opl3_timers
  import opl3_regs_pkg::*;
(
    input  logic        clk,        //i
    input  logic        srst_n,     //i
    input  logic        ce,         //i clock enable
    input  logic        sample_en,  //i one clock a sample
    input  timer_regs_t regs,       //i 02, 03, 04
    input  logic        irq_rst,    //i clear the flags
    output status_t     status,     //o
    output logic        irq_n       //o
);

  localparam int PRE_W = $clog2(T2_SAMPLES);

  // One timer's state
  typedef struct packed {
    logic               run;   // [13]   its start bit, a clock ago
    logic [PRE_W-1:0]   pre;   // [12:9] samples into the step
    logic [TIMER_W-1:0] cnt;   // [8:1]
    logic               flag;  // [0]
  } timer_t;

  // One timer's settings
  typedef struct packed {
    logic               start;   // [13]
    logic               mask;    // [12]
    logic [TIMER_W-1:0] preset;  // [11:4]
    logic [PRE_W-1:0]   last;    // [3:0]  a step's last sample
  } timer_cfg_t;

  timer_t     [1:0] t;  // [0] timer 1, [1] timer 2
  timer_cfg_t [1:0] cfg;

  assign cfg[0] = '{
          start: regs.st1,
          mask: regs.mt1,
          preset: regs.t1,
          last: PRE_W'(T1_SAMPLES - 1)
      };
  assign cfg[1] = '{
          start: regs.st2,
          mask: regs.mt2,
          preset: regs.t2,
          last: PRE_W'(T2_SAMPLES - 1)
      };

  always_ff @(negedge srst_n or posedge clk) begin : _timers
    if (srst_n == 1'b0) begin
      t <= '0;
    end
    else if (ce == 1'b1) begin
      for (int i = 0; i < 2; i++) begin
        t[i].run <= cfg[i].start;
        if ((cfg[i].start == 1'b1) && (t[i].run == 1'b0)) begin
          // started: the preset, a full step ahead
          t[i].pre <= '0;
          t[i].cnt <= cfg[i].preset;
        end
        else if ((cfg[i].start == 1'b1) && (sample_en == 1'b1)) begin
          if (t[i].pre == cfg[i].last) begin
            t[i].pre <= '0;
            t[i].cnt <= t[i].cnt + 1'b1;
            if (t[i].cnt == '1) begin  // overflow
              t[i].cnt <= cfg[i].preset;
              if (cfg[i].mask == 1'b0) begin
                t[i].flag <= 1'b1;
              end
            end
          end
          else begin
            t[i].pre <= t[i].pre + 1'b1;
          end
        end
        if (irq_rst == 1'b1) begin
          t[i].flag <= 1'b0;
        end
      end
    end
  end : _timers

  logic irq;

  assign irq    = t[0].flag | t[1].flag;
  assign status = '{irq: irq, ft1: t[0].flag, ft2: t[1].flag, unused: '0};

  always_ff @(negedge srst_n or posedge clk) begin : _irq
    if (srst_n == 1'b0) begin
      irq_n <= 1'b1;
    end
    else if (ce == 1'b1) begin
      irq_n <= ~irq;
    end
  end : _irq

endmodule : opl3_timers
