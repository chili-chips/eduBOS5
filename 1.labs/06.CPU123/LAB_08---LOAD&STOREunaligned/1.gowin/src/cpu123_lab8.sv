// SPDX-FileCopyrightText: 2022-2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   CPU123 lab 8: loads and stores. Lab 7's system on chip: the CPU core
//   (cpu123_core, now with loads and stores, aligned or not), the memory
//   (cpu123_mem, 8 KB of block RAM, two ports: one for the instructions,
//   one for the data) and this top, which gives them the clock, the reset
//   and the step, and shows the core's trace on the LEDs.
//
//     27 MHz -> fpga_pll -> clk (54 MHz), srst_n; S1 -> synchronizer
//     step counter -> step (one CPU step every STEP_CLKS clocks)
//     cpu123_core <- instruction port -> cpu123_mem (prog_pkg: prog.S)
//                 <- data port        ->
//
//   LEDs, at the end of each instruction: LED5 LOAD, LED4 STORE, LED3 two
//   accesses (it crossed a word), LED2..LED0 bits 2..0 of what the
//   instruction writes to rd (0 if none). A SYSTEM instruction turns them
//   all off.
//==========================================================================

module cpu123_lab8 #(
    parameter int STEP_CLKS = 16_777_216  // clocks per CPU step: 0.31 s at 54 MHz (bench: 1)
) (
    input  logic       clk_27,   // 27 MHz oscillator
    input  logic       rst_btn,  // S1: 1 while pressed, resets the CPU
    output logic [5:0] led_n     // LED0..LED5: 0 lights
);

  localparam int STEP_W    = (STEP_CLKS > 1) ? $clog2(STEP_CLKS) : 1;
  localparam int MEM_WORDS = 2048;                                     // 8 KB
  localparam int MEM_AW    = $clog2(MEM_WORDS);

  //-------------------------------------------------
  // Clock and reset: 27 MHz x 2 = 54 MHz. The reset holds until the PLL
  // locks, and while S1 is pressed
  //-------------------------------------------------
  logic clk;
  logic srst_n;  // from the PLL
  logic srst;  // the CPU's reset

  fpga_pll #(
      .MULT (2)
  ) u_pll (
      .clk_27    (clk_27),
      .force_rst (1'b0),
      .srst_n    (srst_n),
      .clk       (clk)
  );

  // S1 through two flops, a synchronizer: the button changes when it
  // likes, not on our clock. The second flop gives the first a whole clock
  // to settle
  logic [1:0] s1_sync;

  always_ff @(posedge clk) begin : _s1_sync
    if (srst_n == 1'b0) begin
      s1_sync <= '1;  // as if pressed: the reset holds until S1 is seen let go
    end
    else begin
      s1_sync <= {s1_sync[0], rst_btn};
    end
  end : _s1_sync

  assign srst = ~srst_n | s1_sync[1];

  //-------------------------------------------------
  // CPU step: slow enough to follow on the LEDs
  //-------------------------------------------------
  logic [STEP_W-1:0] step_cnt;
  logic              step;

  always_ff @(posedge clk) begin : _step
    if (srst == 1'b1) begin
      step_cnt <= '0;
      step     <= 1'b0;
    end
    else if (step_cnt == STEP_W'(STEP_CLKS - 1)) begin
      step_cnt <= '0;
      step     <= 1'b1;
    end
    else begin
      step_cnt <= step_cnt + STEP_W'(1);
      step     <= 1'b0;
    end
  end : _step

  //-------------------------------------------------
  // The core and its memory
  //-------------------------------------------------
  logic [MEM_AW-1:0] imem_addr, dmem_addr;
  logic [31:0] imem_rdat, dmem_rdat, dmem_wdat;
  logic [3:0] dmem_we;
  logic       retire;
  logic [5:0] led;  // 1: lit

  cpu123_core #(
      .MEM_AW (MEM_AW)
  ) u_core (
      .clk       (clk),
      .srst      (srst),
      .step      (step),
      .imem_addr (imem_addr),
      .imem_rdat (imem_rdat),
      .dmem_addr (dmem_addr),
      .dmem_we   (dmem_we),
      .dmem_wdat (dmem_wdat),
      .dmem_rdat (dmem_rdat),
      .retire    (retire),
      .led       (led)
  );

  cpu123_mem #(
      .WORDS (MEM_WORDS)
  ) u_mem (
      .clk    (clk),
      .i_addr (imem_addr),
      .i_rdat (imem_rdat),
      .d_addr (dmem_addr),
      .d_we   (dmem_we),
      .d_wdat (dmem_wdat),
      .d_rdat (dmem_rdat)
  );

  //-------------------------------------------------
  // The trace on the LEDs, taken when an instruction ends (a load's data
  // come in its last step): a flop at each pin
  //-------------------------------------------------
  always_ff @(posedge clk) begin : _led_pins
    if (srst == 1'b1) begin
      led_n <= '1;
    end
    else if (retire == 1'b1) begin
      led_n <= ~led;
    end
  end : _led_pins

endmodule : cpu123_lab8

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: CPU123 lab 8: loads and stores
// -----------------------------------------------------------------------------
