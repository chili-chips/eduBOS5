// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   CPU123 lab 15: the timer. Lab 14's system on chip, with the RISC-V
//   machine timer: mtime counts microseconds, and interrupts the CPU when
//   it reaches mtimecmp.
//
//     27 MHz -> fpga_pll -> clk (54 MHz), srst_n; S1 -> synchronizer
//     S2 -> synchronizer -> debounce -> press: pending = 1 -> irq_ext
//     mtime (+1 every MTIME_CLKS clocks) >= mtimecmp -> irq_timer
//     cpu123_core <- instruction port -> cpu123_mem (prog_pkg: main.c)
//                 <- data port        -> cpu123_mem, or the I/O below
//
//   The button: a press (the debounced level going 1) sets the pending
//   flop; it stays 1, and interrupts the CPU (irq_ext, mip.MEIP), until
//   the handler clears it. Bounces: the level counts as changed only when
//   the pin has held its new value for DEBOUNCE_CLKS clocks.
//
//   The timer: mtime, 64 bits, +1 every MTIME_CLKS clocks (54: 1 MHz, a
//   microsecond); mtimecmp, 64 bits, set by the program, all 1s after the
//   reset (never reached). irq_timer = mtime >= mtimecmp, through a flop
//   (a 64-bit compare is slow): 1 clock late, and it stays 1 until the
//   program moves mtimecmp on. The CPU sees 32 bits at a time: to change
//   mtimecmp without a false interrupt in between, write its low word
//   all 1s first, then the high word, then the low word.
//
//   The memory map: address bit 31 picks memory (0) or I/O (1).
//     0x0000_0000  8 KB memory: the program and its data
//     0x8000_0000  LED register, read and write: bits 5..0, LED5..LED0, 1 lit
//     0x8000_0004  tick counter, read only: +1 every TICK_CLKS clocks
//     0x8000_0008  TOHOST: reads 0, writes dropped (the benches watch it)
//     0x8000_000C  UART: a write sends bits 7..0; a read gives busy in bit 0
//     0x8000_0010  BUTTON: read: bit 0 pending, bit 1 S2 now (debounced);
//                  write: a 1 in bit 0 clears pending
//     0x8000_0020  MTIME, low word, read only (high word: 0x8000_0024)
//     0x8000_0028  MTIMECMP, low word, read and write (high: 0x8000_002C)
//   I/O takes aligned words. The registers repeat through the I/O region.
//==========================================================================

module cpu123_lab15 #(
    parameter int TICK_CLKS = 54_000,  // clocks per tick: 1 ms at 54 MHz (bench: a few)
    parameter int UART_CLKS = 469,  // clocks per UART bit: 115200 baud (bench: a few)
    parameter int DEBOUNCE_CLKS = 270_000,  // S2 must hold 5 ms to count (bench: a few)
    parameter int MTIME_CLKS = 54,  // clocks per mtime count: 1 us at 54 MHz (bench: 1)
    parameter logic [63:0] MTIME_INIT = 64'd0  // mtime after the reset (bench: near 2**32)
) (
    input  logic       clk_27,   // 27 MHz oscillator
    input  logic       rst_btn,  // S1: 1 while pressed, resets the CPU
    input  logic       irq_btn,  // S2: 1 while pressed, interrupts the CPU
    output logic [5:0] led_n,    // LED0..LED5: 0 lights
    output logic       uart_tx   // to the BL616: the USB serial port
);

  localparam int TICK_W    = (TICK_CLKS > 1) ? $clog2(TICK_CLKS) : 1;
  localparam int DEB_W     = (DEBOUNCE_CLKS > 1) ? $clog2(DEBOUNCE_CLKS) : 1;
  localparam int MT_W      = (MTIME_CLKS > 1) ? $clog2(MTIME_CLKS) : 1;
  localparam int MEM_WORDS = 2048;                                             // 8 KB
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
  // likes, not on our clock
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
  // S2: synchronizer, debounce, the pending flop
  //-------------------------------------------------
  logic [      1:0] s2_sync;
  logic             s2_level;  // debounced: 1 pressed
  logic [DEB_W-1:0] s2_cnt;  // how long the pin has differed from s2_level
  logic             btn_pend;  // a press not yet handled: the interrupt
  logic             btn_clear;  // the handler writes 1 to bit 0

  always_ff @(posedge clk) begin : _s2
    if (srst == 1'b1) begin
      s2_sync  <= '0;
      s2_level <= 1'b0;
      s2_cnt   <= '0;
      btn_pend <= 1'b0;
    end
    else begin
      s2_sync <= {s2_sync[0], irq_btn};
      if (s2_sync[1] == s2_level) begin
        s2_cnt <= '0;  // no change: start again
      end
      else if (s2_cnt == DEB_W'(DEBOUNCE_CLKS - 1)) begin
        s2_cnt   <= '0;
        s2_level <= s2_sync[1];  // held long enough: it changed
      end
      else begin
        s2_cnt <= s2_cnt + DEB_W'(1);
      end

      // a press sets it, the handler clears it; both at once: the press
      if ((s2_sync[1] == 1'b1) && (s2_level == 1'b0) && (s2_cnt == DEB_W'(DEBOUNCE_CLKS - 1))) begin
        btn_pend <= 1'b1;
      end
      else if (btn_clear == 1'b1) begin
        btn_pend <= 1'b0;
      end
    end
  end : _s2

  //-------------------------------------------------
  // The CPU and its memory: a step every clock
  //-------------------------------------------------
  logic [MEM_AW-1:0] imem_addr, dmem_addr;
  logic [31:0] imem_rdat, dmem_rdat, dmem_wdat, mem_rdat;
  logic [3:0] dmem_we;
  logic       dmem_io;
  logic [3:0] mem_we;  // the memory's byte writes: I/O stores leave it alone
  logic       mtip;  // mtime >= mtimecmp: the timer interrupt (the timer: below)

  cpu123_core #(
      .MEM_AW (MEM_AW)
  ) u_core (
      .clk       (clk),
      .srst      (srst),
      .step      (1'b1),
      .irq_ext   (btn_pend),
      .irq_timer (mtip),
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
  // The machine timer: mtime, mtimecmp, and the interrupt
  //-------------------------------------------------
  logic [MT_W-1:0] mt_cnt;  // clocks to the next count
  logic [63:0] mtime, mtimecmp;
  logic [1:0] cmp_we;  // a store to mtimecmp: its low (0), high (1) word

  always_ff @(posedge clk) begin : _mtime
    if (srst == 1'b1) begin
      mt_cnt   <= '0;
      mtime    <= MTIME_INIT;
      mtimecmp <= '1;  // never reached: no interrupt until the program sets it
      mtip     <= 1'b0;
    end
    else begin
      if (mt_cnt == MT_W'(MTIME_CLKS - 1)) begin
        mt_cnt <= '0;
        mtime  <= mtime + 64'd1;
      end
      else begin
        mt_cnt <= mt_cnt + MT_W'(1);
      end
      if (cmp_we[0] == 1'b1) begin
        mtimecmp[31:0] <= dmem_wdat;
      end
      if (cmp_we[1] == 1'b1) begin
        mtimecmp[63:32] <= dmem_wdat;
      end
      mtip <= (mtime >= mtimecmp);
    end
  end : _mtime

  //-------------------------------------------------
  // I/O: the LED register, the tick counter, the UART, the button (the
  // timer: above)
  //-------------------------------------------------
  logic [       5:0] led;  // 1: lit
  logic [TICK_W-1:0] tick_cnt;
  logic [      31:0] ticks;
  logic              uart_we;  // a store to the UART
  logic              uart_busy;

  always_ff @(posedge clk) begin : _io_regs
    if (srst == 1'b1) begin
      led      <= '0;
      tick_cnt <= '0;
      ticks    <= '0;
    end
    else begin
      if ((dmem_io == 1'b1) && (dmem_addr[3:0] == 4'd0) && (dmem_we[0] == 1'b1)) begin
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

  assign uart_we   = dmem_io & (dmem_addr[3:0] == 4'd3) & dmem_we[0];
  assign btn_clear = dmem_io & (dmem_addr[3:0] == 4'd4) & dmem_we[0] & dmem_wdat[0];
  assign cmp_we[0] = dmem_io & (dmem_addr[3:0] == 4'd10) & (dmem_we == 4'b1111);
  assign cmp_we[1] = dmem_io & (dmem_addr[3:0] == 4'd11) & (dmem_we == 4'b1111);

  cpu123_uart_tx #(
      .CLKS_PER_BIT (UART_CLKS)
  ) u_uart (
      .clk  (clk),
      .srst (srst),
      .we   (uart_we),
      .data (dmem_wdat[7:0]),
      .busy (uart_busy),
      .tx   (uart_tx)
  );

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
    unique case (dmem_addr[3:0])
      4'd0:    io_rdat <= {26'd0, led};
      4'd1:    io_rdat <= ticks;
      4'd3:    io_rdat <= {31'd0, uart_busy};
      4'd4:    io_rdat <= {30'd0, s2_level, btn_pend};
      4'd8:    io_rdat <= mtime[31:0];
      4'd9:    io_rdat <= mtime[63:32];
      4'd10:   io_rdat <= mtimecmp[31:0];
      4'd11:   io_rdat <= mtimecmp[63:32];
      default: io_rdat <= '0;  // TOHOST, and the empty ones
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

endmodule : cpu123_lab15

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: CPU123 lab 15: the timer
// -----------------------------------------------------------------------------
