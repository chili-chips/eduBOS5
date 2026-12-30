// SPDX-FileCopyrightText: 2014-2026 Greg Taylor <gtaylor@sonic.net>
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: LGPL-3.0-or-later

//==========================================================================
// Description:
//   Lab 19, part 12: the smallest OPL3. Part 11's chip, byte-serial: one
//   8-bit adder does the sums, its operands in LUT RAM, a step table in
//   block RAM says which. The same module name, the same host bus and
//   register map, the same samples, a sample later.
//
//     host bus -> opl3_host_if -> opl3b_log  (this frame's writes)
//     opl3b_log -> opl3_regs -> glb; opl3b_regs -> the block RAM, the keys
//     sample_en -> opl3_timers -> status, irq_n (part 2's)
//     opl3b_core: the sweep, from the block RAM -> A, B, C, D
//
//   A frame: SAMPLE_CLKS clocks, 2176 at 108 MHz.
//     sample_en, sample_valid: the outputs of the last frame's sweep
//     1..66        the log of the last frame goes into the registers
//     70..1930     the sweep: 36 slots of 51 clocks, the tail
//   A write during a frame is heard in the next frame's sweep, and comes
//   out at the frame after: a sample later than part 11.
//
//   One clock: no clock enable. At 35 MHz part 11 stays.
//==========================================================================

module opl3
  import opl3_pkg::*;
  import opl3_regs_pkg::*;
  import opl3b_pkg::*;
#(
    parameter int SAMPLE_CLKS = 2176  // clocks a sample: 108 MHz / 49 632 Hz
) (
    input  logic             clk,           //i
    input  logic             ic_n,          //i reset, synchronous to clk

    // the YMF262's host bus
    input  logic             cs_n,          //i
    input  logic             wr_n,          //i
    input  host_addr_t       address,       //i A1, A0
    input  logic       [7:0] din,           //i
    output logic       [7:0] dout,          //o
    output logic             irq_n,         //o

    output logic             sample_valid,  //o one clock a sample
    output opl3_out_t        sample,        //o A, B, C, D
    output logic       [3:0] led            //o key-on, channels 0 to 3
);

  localparam int CW    = $clog2(SAMPLE_CLKS);
  localparam int START = DRAIN + 1;            // the log's last write is in

  // the frame must hold the drain and the sweep
  if (SAMPLE_CLKS < SWEEP_CLKS + 8) begin : g_too_short
    $error("opl3: SAMPLE_CLKS %0d is shorter than the sweep, %0d", SAMPLE_CLKS, SWEEP_CLKS);
  end

  //--------------------------------------
  // The frame: a sample strobe, then the log, then the sweep
  //--------------------------------------
  logic [CW-1:0] cnt;  // clocks into the frame
  logic          wrap;  // its last clock
  logic          sample_en;
  logic          parity;  // the frame's: which output word is this sample's
  logic          start;  // the sweep starts
  logic          ready;  // the block RAM is cleared

  assign wrap = (cnt == CW'(SAMPLE_CLKS - 1));

  always_ff @(negedge ic_n or posedge clk) begin : _frame
    if (ic_n == 1'b0) begin
      cnt       <= '0;
      sample_en <= 1'b0;
      parity    <= 1'b0;
      start     <= 1'b0;
    end
    else begin
      sample_en <= wrap;
      start     <= (cnt == CW'(START - 1)) & ready;  // the first frame: the clear
      cnt       <= (wrap == 1'b1) ? '0 : cnt + 1'b1;
      if (wrap == 1'b1) begin
        parity <= ~parity;
      end
    end
  end : _frame

  assign sample_valid = sample_en;

  //--------------------------------------
  // The host bus, the log, the chip-wide registers, the timers
  //--------------------------------------
  opl3_reg_wr_t host_wr;
  opl3_reg_wr_t reg_wr;  // from the log
  glb_regs_t    glb;
  logic         irq_rst;
  status_t      status;

  opl3_host_if u_host (
      .clk     (clk),
      .srst_n  (ic_n),
      .ce      (1'b1),
      .cs_n    (cs_n),
      .wr_n    (wr_n),
      .address (address),
      .din     (din),
      .dout    (dout),
      .status  (status),
      .reg_wr  (host_wr)
  );

  opl3b_log u_log (
      .clk    (clk),
      .srst_n (ic_n),
      .wr_in  (host_wr),
      .frame  (sample_en),
      .wr_out (reg_wr)
  );

  opl3_regs u_regs (
      .clk     (clk),
      .srst_n  (ic_n),
      .ce      (1'b1),
      .reg_wr  (reg_wr),
      .glb     (glb),
      .irq_rst (irq_rst),
      .ch_out  (  /*LINT:OK*/),  // C0 is in the block RAM here
      .kon_led (led)
  );

  opl3_timers u_timers (
      .clk       (clk),
      .srst_n    (ic_n),
      .ce        (1'b1),
      .sample_en (sample_en),
      .regs      (glb.timer),
      .irq_rst   (irq_rst),
      .status    (status),
      .irq_n     (irq_n)
  );

  //--------------------------------------
  // The block RAM: registers and state. Its write: the clear and the
  // log's (opl3b_regs), or the sweep's state (opl3b_core); never both
  //--------------------------------------
  logic            op_bank;
  logic      [3:0] op_ch;
  logic            kon_ch;
  logic            nts_ch;
  logic            reg_we;
  mem_addr_t       reg_waddr;
  logic      [7:0] reg_wdata;
  logic            core_we;
  mem_addr_t       core_waddr;
  logic      [7:0] core_wdata;
  logic            mem_we;
  mem_addr_t       mem_waddr;
  logic      [7:0] mem_wdata;
  logic            mem_re;
  mem_addr_t       mem_raddr;
  logic      [7:0] mem_rdata;

  opl3b_regs u_op_regs (
      .clk     (clk),
      .srst_n  (ic_n),
      .reg_wr  (reg_wr),
      .newm    (glb.newm),
      .nts     (glb.nts),
      .conn    (glb.conn),
      .we      (reg_we),
      .waddr   (reg_waddr),
      .wdata   (reg_wdata),
      .ready   (ready),
      .op_bank (op_bank),
      .op_ch   (op_ch),
      .kon     (kon_ch),
      .op_nts  (nts_ch)
  );

  assign mem_we    = core_we | reg_we;
  assign mem_waddr = (core_we == 1'b1) ? core_waddr : reg_waddr;
  assign mem_wdata = (core_we == 1'b1) ? core_wdata : reg_wdata;

  opl3b_ram #(
      .AW (MEM_AW),
      .DW (8)
  ) u_mem (
      .clk   (clk),
      .we    (mem_we),
      .waddr (mem_waddr),
      .wdata (mem_wdata),
      .re    (mem_re),
      .raddr (mem_raddr),
      .rdata (mem_rdata)
  );

  //--------------------------------------
  // The sweep
  //--------------------------------------
  opl3b_core u_core (
      .clk       (clk),
      .srst_n    (ic_n),
      .start     (start),
      .parity    (parity),
      .bd        (glb.bd),
      .conn      (glb.conn),
      .op_bank   (op_bank),
      .op_ch     (op_ch),
      .kon_ch    (kon_ch),
      .nts_ch    (nts_ch),
      .mem_re    (mem_re),
      .mem_raddr (mem_raddr),
      .mem_rdata (mem_rdata),
      .mem_we    (core_we),
      .mem_waddr (core_waddr),
      .mem_wdata (core_wdata),
      .out       (sample)
  );

endmodule : opl3
