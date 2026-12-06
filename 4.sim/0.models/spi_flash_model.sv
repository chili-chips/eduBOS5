// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// An SPI NOR flash (the XT25F64F of the Tang Nano 20K), mode 0: 9f (JEDEC
// ID 0b 40 17), 03 (read), 06 (write enable), 05 (status: WIP, WEL), 20
// (erase 4 KB), 02 (program a page). An erase or a program is busy (WIP) for
// a while, then done. Erased bytes read 0xff; bytes 0-15 hold a pattern, as
// a bitstream's header would. An erase or program below PROTECT_END counts
// in bad_writes: the bench fails on it.
//==========================================================================

module spi_flash_model #(
    parameter int PROTECT_END = 'h100000,
    parameter int BUSY_US     = 20  // erase, program
) (
    input  logic sck,
    input  logic cs_n,
    input  logic mosi,
    output logic miso
);
  logic [7:0] mem[int];  // address -> byte; absent: 0xff
  int         nbit = 0, nbyte = 0;
  logic [7:0] sh = '0, cmd = '0, out = 8'hff;
  logic [23:0] addr = '0;
  logic       wel = 1'b0, wip = 1'b0;
  logic [7:0] page[$];
  int         bad_writes = 0, erases = 0, programs = 0;

  initial begin
    miso = 1'b1;
    for (int i = 0; i < 16; i++) begin
      mem[i] = 8'(8'ha5 ^ (i * 8'h11));
    end
  end

  function automatic logic [7:0] rd(input int a);
    return mem.exists(a) ? mem[a] : 8'hff;
  endfunction

  // the byte to send next, once a byte has come in
  function automatic logic [7:0] next_out();
    unique case (cmd)
      8'h9f: return (nbyte == 1) ? 8'h0b : (nbyte == 2) ? 8'h40 : (nbyte == 3) ? 8'h17 : 8'h00;
      8'h05: return {6'd0, wel, wip};
      8'h03: return (nbyte >= 4) ? rd(int'(addr) + nbyte - 4) : 8'hff;
      default: return 8'hff;
    endcase
  endfunction

  always @(negedge cs_n) begin
    nbit  = 0;
    nbyte = 0;
    out   = 8'hff;
    page.delete();
  end

  always @(posedge sck) begin
    if (cs_n == 1'b0) begin
      sh = {sh[6:0], mosi};
      if (++nbit == 8) begin
        nbit = 0;
        if (nbyte == 0) begin
          cmd = sh;
        end
        else if (nbyte <= 3 && cmd inside {8'h03, 8'h20, 8'h02}) begin
          addr = {addr[15:0], sh};
        end
        else if (cmd == 8'h02) begin
          page.push_back(sh);
        end
        nbyte++;
        out = next_out();
      end
    end
  end

  // MISO changes on the falling edge: the next bit
  always @(negedge sck) begin
    if (cs_n == 1'b0) begin
      miso = out[7-nbit];
    end
  end

  always @(posedge cs_n) begin
    miso = 1'b1;
    if (cmd == 8'h06 && nbyte == 1) begin
      wel = 1'b1;
    end
    else if (wel && !wip && cmd inside {8'h20, 8'h02}) begin
      if (int'(addr) < PROTECT_END) begin
        bad_writes++;
        $display("%t spi_flash_model: ERROR, %s at %06h, below %06h", $realtime,
                 cmd == 8'h20 ? "erase" : "program", addr, PROTECT_END);
      end
      if (cmd == 8'h20) begin
        for (int a = int'(addr) & ~'hfff; a < (int'(addr) | 'hfff) + 1; a++) begin
          mem.delete(a);
        end
        erases++;
      end
      else begin
        foreach (page[i]) begin
          mem[int'({addr[23:8], 8'(addr[7:0] + i)})] = rd(int'({addr[23:8], 8'(addr[7:0] + i)})) & page[i];
        end
        programs++;
      end
      wel = 1'b0;
      wip = 1'b1;
      fork
        #(BUSY_US * 1us) wip = 1'b0;
      join_none
    end
  end
endmodule : spi_flash_model

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
