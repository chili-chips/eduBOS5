// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   IMEM: the program memory, a dual-port block RAM, loaded at build time
//   (imem.INIT.vh, from the firmware build: 6.build/Makefile) and at run
//   time over the UART (uart.sv, 6.build/imem.UART.py).
//    - port A: the instruction fetch. Reads while rvld; the word comes a
//      clock after its address, as eduBOS5 expects
//    - port B: a UART write (we), or else a CPU data load from IMEM space
//      (constants, the initial .data image): its word on wrdat a clock later
//   The UART writes only while the CPU is held in reset (soc_cpu), and port
//   A does not read in a clock of a write: the two ports never meet.
//
//   PLUS_RVC = 1: a memory of halfwords, for RV32C, where an instruction
//   may start at any 2-byte address. Port A reads the halfword h, port B
//   h + 1, so the 32 bits from h on come whole in one read, {B, A}, with
//   no mux on the data:
//    - the fetch: h is the word raddr and its half rhalf (1: the upper)
//    - a load (lvld, the word at waddr) or a UART write (we) takes both
//      ports, on the word's two halves. A load's word comes on rdat and
//      wrdat alike; the fetch of that clock is lost (the 3-state core
//      never uses it: it loads in WAIT_DATA and fetches in no clock
//      whose word it then needs)
//   The halfword array is the data array of a future instruction cache
//   (PLUS_ICACHE): a miss fill writes both halves, as the UART does, and
//   the fetch's answer would gain its ready (rrdy) beside rdat.
//
//   A plain always, not always_ff: the initial block that loads the
//   program writes mem too (IEEE 1800, 9.2.2.4); the vendor RAM templates
//   have the same form.
//==========================================================================

module imem
  import soc_pkg::*;
#(
    parameter int NUM_WORDS = IMEM_WORDS,

    // 1: halfwords, for compressed instructions (eduBOS5's PLUS_RVC).
    // 0: words
    parameter bit PLUS_RVC = 1'b0
) (
    input  logic      clk,
    // port A: the fetch
    input  logic      rvld,
    input  soc_addr_t raddr,
    input  logic      rhalf,  // PLUS_RVC: from raddr's upper half on
    output soc_data_t rdat,
    // port B: a UART write, else a CPU data load
    input  logic      we,
    input  logic      lvld,   // PLUS_RVC: a CPU data load
    input  soc_addr_t waddr,
    input  soc_data_t wdat,
    output soc_data_t wrdat
);

  localparam int AW        = $clog2(NUM_WORDS);

  // a word each, or with PLUS_RVC a halfword each
  localparam int MEM_BITS  = (PLUS_RVC == 1'b1) ? 16 : SOC_DATAW;

  localparam int MEM_DEPTH = (PLUS_RVC == 1'b1) ? 2 * NUM_WORDS : NUM_WORDS;

  logic [MEM_BITS-1:0] mem     [MEM_DEPTH];
  logic [      AW-1:0] raddr_w;
  logic [      AW-1:0] waddr_w;
  logic [SOC_ADDRW-1-AW-SOC_ADDRL:0] NC_raddr, NC_waddr;  // beyond IMEM

  assign {NC_raddr, raddr_w} = raddr;
  assign {NC_waddr, waddr_w} = waddr;

  generate
    if (PLUS_RVC == 1'b0) begin : g_words
      logic [1:0] NC_rvc;  // rhalf, lvld: no halfwords
      assign      NC_rvc = {rhalf, lvld};

      initial begin
        `include "imem.INIT.vh"
      end

      // no fetch in a clock of a UART write (the CPU is in reset then): the two
      // ports never meet, and the block RAM needs no logic for it
      always @(posedge clk) begin : _port_a
        if ((rvld == 1'b1) && (we == 1'b0)) begin
          rdat <= mem[raddr_w];
        end
      end : _port_a

      always @(posedge clk) begin : _port_b
        if (we == 1'b1) begin
          mem[waddr_w] <= wdat;
        end
        else begin
          wrdat <= mem[waddr_w];
        end
      end : _port_b
    end : g_words

    else begin : g_halfwords
      // a halfword's place: its word, and which half
      typedef struct packed {
        logic [AW-1:0] word;
        logic          upper;
      } half_addr_t;

      // a word as its two halves
      typedef struct packed {
        logic [15:0] hi;  // [31:16]
        logic [15:0] lo;  // [15:0]
      } halves_t;

      half_addr_t        addr_a;  // the halfword h
      half_addr_t        addr_b;  // h + 1
      halves_t           wr;  // the UART's word
      logic              en;  // a write, a load or the fetch
      logic       [15:0] dout_a;
      logic       [15:0] dout_b;

      // imem.INIT.vh: its halfword form
      `define IMEM_HALFWORDS
      initial begin
        `include "imem.INIT.vh"
      end
      `undef IMEM_HALFWORDS

      // a write or a load: both halves of its word; else the fetch
      always_comb begin : _addr
        if ((we == 1'b1) || (lvld == 1'b1)) begin
          addr_a = '{word: waddr_w, upper: 1'b0};
        end
        else begin
          addr_a = '{word: raddr_w, upper: rhalf};
        end
        addr_b = half_addr_t'(addr_a + 1'b1);
      end : _addr

      assign wr = wdat;
      assign en = rvld | lvld | we;

      always @(posedge clk) begin : _port_a
        if (en == 1'b1) begin
          if (we == 1'b1) begin
            mem[addr_a] <= wr.lo;
          end
          else begin
            dout_a <= mem[addr_a];
          end
        end
      end : _port_a

      always @(posedge clk) begin : _port_b
        if (en == 1'b1) begin
          if (we == 1'b1) begin
            mem[addr_b] <= wr.hi;
          end
          else begin
            dout_b <= mem[addr_b];
          end
        end
      end : _port_b

      assign rdat  = halves_t'{hi: dout_b, lo: dout_a};  // the 32 bits from h on
      assign wrdat = rdat;
    end : g_halfwords
  endgenerate

endmodule : imem

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
