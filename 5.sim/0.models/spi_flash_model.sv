// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// An SPI NOR flash: the XT25F64F (8 MB) of the Tang Nano 20K, x1, mode 0,
// after its datasheet: 9f (JEDEC ID), 03 (read), 06 (write enable), 05
// (status: WIP, WEL), 02 (page program: in one 256-byte page, bits only go
// 1 -> 0), 20 (erase 4 KB). A program or an erase starts when CS# goes high
// after it, and keeps WIP set for T_PP_US or T_SE_US (shorter than the real
// 0.4 ms and 65 ms: the firmware polls WIP, so only the order matters). It
// needs WEL, and clears WEL when done. Other commands are ignored, as by
// the real part.
//
// MISO takes the next bit on the falling SCK edge (non-blocking): the
// master samples it on the rising edge. Bytes 0 to PRELOAD-1 hold a pattern,
// as a bitstream's header would (byte i = a5 ^ (i * 11)); the rest reads ff,
// erased.
//
// The bench reads two counters (both must stay 0):
//   bad_writes  a program or an erase below PROTECT_END (the bitstream: the
//               driver must refuse it)
//   errors      the bus broken: a command other than 05 while busy, SCK
//               high when CS# falls (not mode 0), CS# high in the middle of
//               a byte
// and erases, programs (done) for its report.
//==========================================================================

module spi_flash_model #(
    parameter logic [23:0] JEDEC_ID    = 24'h0b_4017,
    parameter int          SIZE        = 8 * 1024 * 1024,
    parameter int          PROTECT_END = 'h10_0000,
    parameter int          PRELOAD     = 16,
    parameter int          T_PP_US     = 20,
    parameter int          T_SE_US     = 200
) (
    input  logic sck,
    input  logic cs_n,
    input  logic mosi,
    output logic miso
);
  localparam logic [7:0] CMD_READ = 8'h03;
  localparam logic [7:0] CMD_WREN = 8'h06;
  localparam logic [7:0] CMD_RDSR = 8'h05;
  localparam logic [7:0] CMD_PP = 8'h02;
  localparam logic [7:0] CMD_SE = 8'h20;
  localparam logic [7:0] CMD_RDID = 8'h9f;

  logic [7:0] mem[int];  // address -> byte; absent: erased (ff)

  int bad_writes = 0, errors = 0;
  int erases = 0, programs = 0;

  logic wel = 1'b0, wip = 1'b0;
  logic [7:0] cmd = '0;
  int nbyte = 0;  // bytes in since CS# fell
  int nbit = 0;  // bits in of the current byte
  logic [7:0] sh = '0;
  int addr = 0;
  logic out_en = 1'b0;
  logic [7:0] out = 8'hff;  // the byte going out
  int nout = 0;  // its bits still to send
  logic so_bit = 1'b1;  // the bit on MISO while selected
  int id_idx = 0;
  logic [7:0] page[$];  // page program data
  int page_addr = 0;

  // MISO is not driven while CS# is high: the board's pull-up reads 1
  assign miso = cs_n ? 1'b1 : so_bit;

  initial begin
    for (int i = 0; i < PRELOAD; i++) begin
      mem[i] = 8'(8'ha5 ^ (i * 8'h11));
    end
  end

  final begin
    $display("spi_flash_model: %0d programs, %0d sector erases, %0d below %06h, %0d errors",
             programs, erases, bad_writes, PROTECT_END, errors);
  end

  function automatic logic [7:0] rd(input int a);
    return mem.exists(a) ? mem[a] : 8'hff;
  endfunction

  task automatic fail(input string what);
    errors++;
    $display("%t spi_flash_model: ERROR, %s", $realtime, what);
  endtask

  // the byte the next 8 falling SCK edges send
  task automatic start_out();
    unique case (cmd)
      CMD_RDSR: out = {6'd0, wel, wip};
      CMD_RDID: begin
        out = (id_idx == 0) ? JEDEC_ID[23:16] : (id_idx == 1) ? JEDEC_ID[15:8] :
            (id_idx == 2) ? JEDEC_ID[7:0] : 8'h00;
        id_idx++;
      end
      CMD_READ: begin
        out  = rd(addr);
        addr = (addr + 1) % SIZE;
      end
      default: out = 8'hff;
    endcase
    nout   = 8;
    out_en = 1'b1;
  endtask

  task automatic busy_for(input int us);
    wip = 1'b1;
    fork
      begin
        #(us * 1us);
        wip = 1'b0;
        wel = 1'b0;
      end
    join_none
  endtask

  // a byte in, on the 8th rising SCK edge
  task automatic byte_in(input logic [7:0] b);
    if (nbyte == 0) begin
      cmd = b;
      if (wip && b != CMD_RDSR) begin
        fail($sformatf("command %02h while busy", b));
        cmd = 8'h00;
      end
      if (cmd == CMD_RDID) begin
        id_idx = 0;
      end
      if (cmd inside {CMD_RDSR, CMD_RDID}) begin
        start_out();
      end
    end
    else if (nbyte <= 3) begin
      addr = {8'd0, addr[15:0], b} % SIZE;
      if (nbyte == 3 && cmd == CMD_READ) begin
        start_out();
      end
      if (nbyte == 3 && cmd == CMD_PP) begin
        page_addr = addr;
        page.delete();
      end
    end
    else if (cmd == CMD_PP) begin
      page.push_back(b);
    end
    nbyte++;
  endtask

  // the command ends with CS# high: write enable, program, erase start here
  task automatic cmd_end();
    int base;
    if (cmd == CMD_WREN && nbyte == 1) begin
      wel = 1'b1;
    end
    if (cmd == CMD_PP && nbyte > 4 && wel) begin
      base = page_addr & ~'hff;
      if (page_addr < PROTECT_END) begin
        bad_writes++;
        $display("%t spi_flash_model: ERROR, program at %06h, below %06h", $realtime, page_addr,
                 PROTECT_END);
      end
      // more than 256 bytes: the last 256 count, wrapping in the page
      foreach (page[i]) begin
        mem[base|((page_addr+i)&'hff)] = rd(base | ((page_addr + i) & 'hff)) & page[i];
      end
      programs++;
      busy_for(T_PP_US);
    end
    if (cmd == CMD_SE && nbyte == 4 && wel) begin
      base = addr & ~'hfff;
      if (base < PROTECT_END) begin
        bad_writes++;
        $display("%t spi_flash_model: ERROR, erase at %06h, below %06h", $realtime, base,
                 PROTECT_END);
      end
      for (int a = base; a < base + 'h1000; a++) begin
        mem.delete(a);
      end
      erases++;
      busy_for(T_SE_US);
    end
  endtask

  always @(negedge cs_n) begin
    if (sck !== 1'b0) begin
      fail("SCK not low when CS# falls (mode 0)");
    end
    nbyte  = 0;
    nbit   = 0;
    out_en = 1'b0;
  end

  always @(posedge cs_n) begin
    if (nbit != 0) begin
      fail($sformatf("CS# high after %0d bits of a byte", nbit));
    end
    cmd_end();
    out_en = 1'b0;
  end

  always @(posedge sck) begin
    if (cs_n == 1'b0) begin
      sh = {sh[6:0], mosi};
      if (++nbit == 8) begin
        nbit = 0;
        byte_in(sh);
      end
    end
  end

  // MISO changes on the falling edge: the next bit
  always @(negedge sck) begin
    if (cs_n == 1'b0 && out_en) begin
      so_bit <= out[7];
      out = {out[6:0], 1'b0};
      if (--nout == 0) begin
        start_out();
      end
    end
  end
endmodule : spi_flash_model

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
