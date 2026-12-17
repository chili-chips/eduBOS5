// SPDX-FileCopyrightText: 2022-2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   CPU123 lab 9: a smaller CPU core, at full speed, running C. Lab 8's
//   system on chip, with the core made smaller (cpu123_core), a step every
//   clock (54 million steps a second), and I/O: the program, not a trace,
//   now drives the LEDs, and it can read the time.
//
//     27 MHz -> fpga_pll -> clk (54 MHz), srst_n; S1 -> synchronizer
//     cpu123_core <- instruction port -> cpu123_mem (prog_pkg: main.c)
//                 <- data port        -> cpu123_mem, or the I/O below
//
//   The memory map: address bit 31 picks memory (0) or I/O (1).
//     0x0000_0000  8 KB memory: the program and its data (it repeats up to
//                  0x7fff_ffff: the core sends only the word address bits)
//     0x8000_0000  LED register, read and write: bits 5..0, LED5..LED0, 1 lit
//     0x8000_0004  tick counter, read only: +1 every TICK_CLKS clocks
//   I/O takes aligned words (LW, SW; SB to the LED register works too).
//   Other I/O addresses read 0, and writes there are dropped.
//==========================================================================

module cpu123_lab9 #(
    parameter int TICK_CLKS = 54_000  // clocks per tick: 1 ms at 54 MHz (bench: a few)
) (
    input  logic       clk_27,   // 27 MHz oscillator
    input  logic       rst_btn,  // S1: 1 while pressed, resets the CPU
    output logic [5:0] led_n     // LED0..LED5: 0 lights
);

  localparam int TICK_W    = (TICK_CLKS > 1) ? $clog2(TICK_CLKS) : 1;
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
  // The CPU and its memory: a step every clock
  //-------------------------------------------------
  logic [MEM_AW-1:0] imem_addr, dmem_addr;
  logic [31:0] imem_rdat, dmem_rdat, dmem_wdat, mem_rdat;
  logic [3:0] dmem_we;
  logic       dmem_io;
  logic [3:0] mem_we;  // the memory's byte writes: I/O stores leave it alone

  cpu123_core #(
      .MEM_AW (MEM_AW)
  ) u_core (
      .clk       (clk),
      .srst      (srst),
      .step      (1'b1),
      .imem_addr (imem_addr),
      .imem_rdat (imem_rdat),
      .dmem_io   (dmem_io),
      .dmem_addr (dmem_addr),
      .dmem_we   (dmem_we),
      .dmem_wdat (dmem_wdat),
      .dmem_rdat (dmem_rdat)
  );

  assign mem_we = dmem_io ? 4'b0000 : dmem_we;

  cpu123_mem #(
      .WORDS (MEM_WORDS)
  ) u_mem (
      .clk    (clk),
      .i_addr (imem_addr),
      .i_rdat (imem_rdat),
      .d_addr (dmem_addr),
      .d_we   (mem_we),
      .d_wdat (dmem_wdat),
      .d_rdat (mem_rdat)
  );

  //-------------------------------------------------
  // I/O: the LED register and the tick counter
  //-------------------------------------------------
  logic [       5:0] led;  // 1: lit
  logic [TICK_W-1:0] tick_cnt;
  logic [      31:0] ticks;

  always_ff @(posedge clk) begin : _io_regs
    if (srst == 1'b1) begin
      led      <= '0;
      tick_cnt <= '0;
      ticks    <= '0;
    end
    else begin
      if ((dmem_io == 1'b1) && (dmem_addr[1:0] == 2'd0) && (dmem_we[0] == 1'b1)) begin
        led <= dmem_wdat[5:0];
      end

      if (tick_cnt == TICK_W'(TICK_CLKS - 1)) begin
        tick_cnt <= '0;
        ticks    <= ticks + 32'd1;
      end
      else begin
        tick_cnt <= tick_cnt + TICK_W'(1);
      end
    end
  end : _io_regs

  // the read: like the memory's, a clock after the address
  logic        io_q;  // the read was to I/O
  logic [31:0] io_rdat;

  always_ff @(posedge clk) begin : _io_read
    if (srst == 1'b1) begin
      io_q <= 1'b0;
    end
    else begin
      io_q <= dmem_io;
    end
  end : _io_read

  always_ff @(posedge clk) begin : _io_rdat
    unique case (dmem_addr[1:0])
      2'd0:    io_rdat <= {26'd0, led};
      2'd1:    io_rdat <= ticks;
      default: io_rdat <= '0;
    endcase
  end : _io_rdat

  assign dmem_rdat = io_q ? io_rdat : mem_rdat;

  //-------------------------------------------------
  // The LEDs: a flop at each pin
  //-------------------------------------------------
  always_ff @(posedge clk) begin : _led_pins
    if (srst == 1'b1) begin
      led_n <= '1;
    end
    else begin
      led_n <= ~led;
    end
  end : _led_pins

endmodule : cpu123_lab9

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: CPU123 lab 9: size and C
// -----------------------------------------------------------------------------
