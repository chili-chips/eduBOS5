// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// A microSD card (SDHC: block addresses), enough for the eduSOC bench:
//  - after power-up, 74 clocks with CMD high before the first command
//  - SPI mode (CMD0 with D3, CS, low): CMD0, 8, 55, 41, 58, 16, 17; R1
//    after a byte, a block as the token 0xfe, 512 bytes, 2 CRC bytes. CMD0
//    and CMD8 must carry a good CRC7 (as on a real card)
//  - the SD bus: the command's CRC7 checked; CMD0, 8, 55, 41 (busy once,
//    then ready), 2, 3 (RCA 0x1234), 7 (then D0 busy a while), ACMD6 (4
//    data lines), 16, 17. A response 2 clocks after the command, with its
//    CRC7; a block 8 clocks after CMD17's response, with a CRC16 on each
//    line. CMD, D0-D3 change on the falling clock edge
// The card holds a tiny volume (disk[], built below):
//  FAT32 = 0: an MBR, a FAT16 partition at block 64 (4 sectors a cluster)
//  FAT32 = 1: no MBR, a FAT32 volume at block 0 (1 sector a cluster)
// Root: a volume label, a long-name entry, HELLO.TXT, DATA.BIN (DATA_SIZE
// bytes, byte i = i x 7, its clusters out of order), DOCS (a directory).
// bad_cmds counts commands with a bad CRC or out of order.
//==========================================================================

module sd_card_model #(
    parameter bit FAT32     = 1'b0,
    parameter int DATA_SIZE = 5000
) (
    input logic       clk,
    inout wire        cmd,
    inout wire  [3:0] dat
);
  localparam string HELLO = "Hello from the SD card!\n";
  localparam logic [15:0] RCA = 16'h1234;

  logic [7:0] disk[int];  // byte address -> byte; absent: 0
  int         bad_cmds = 0, blocks_read = 0;
  logic       spi = 1'b0;  // in SPI mode
  logic       app = 1'b0;  // the last command was CMD55
  logic       ready = 1'b0;  // ACMD41 done
  int         acmd41s = 0;
  logic       width4 = 1'b0;

  logic       cmd_o = 1'b1, cmd_oe = 1'b0;
  logic [3:0] dat_o = '1, dat_oe = '0;

  assign cmd = cmd_oe ? cmd_o : 1'bz;
  for (genvar i = 0; i < 4; i++) begin : g_dat
    assign dat[i] = dat_oe[i] ? dat_o[i] : 1'bz;
  end

  //--------------------------------------------------------
  // the volume
  //--------------------------------------------------------
  function automatic void put8(int a, logic [7:0] v);
    disk[a] = v;
  endfunction

  function automatic void put16(int a, int v);
    put8(a, 8'(v));
    put8(a + 1, 8'(v >> 8));
  endfunction

  function automatic void put32(int a, int v);
    put16(a, v);
    put16(a + 2, v >> 16);
  endfunction

  function automatic void put_str(int a, string s);
    for (int i = 0; i < s.len(); i++) begin
      put8(a + i, s[i]);
    end
  endfunction

  // a directory entry: an 8.3 name of 11 characters, padded
  function automatic void dir_entry(int a, string name83, logic [7:0] attr, int clus, int size);
    put_str(a, name83);
    put8(a + 11, attr);
    put16(a + 20, clus >> 16);
    put16(a + 26, clus);
    put32(a + 28, size);
  endfunction

  int vol, spc, fat_lba, root_lba, data_lba, sum_data;
  int data_clus[$];

  function automatic int clus_addr(int c);
    return (data_lba + (c - 2) * spc) * 512;
  endfunction

  function automatic void set_fat(int c, int next);
    if (FAT32) begin
      put32(fat_lba * 512 + c * 4, next);
    end
    else begin
      put16(fat_lba * 512 + c * 2, next);
    end
  endfunction

  initial begin
    int fatsz, rsvd, nroot, total, clus_bytes, eoc, root_clus, hello_clus, docs_clus;
    if (FAT32) begin
      vol = 0; spc = 1; rsvd = 32; nroot = 0; total = 70000; fatsz = 547;
      eoc = 'h0fffffff; root_clus = 2; hello_clus = 3; docs_clus = 4;
      data_clus = '{9, 5, 6, 12, 7, 8, 10, 11, 13, 14};
    end
    else begin
      vol = 64; spc = 4; rsvd = 1; nroot = 512; total = 20000; fatsz = 20;
      eoc = 'hffff; root_clus = 0; hello_clus = 2; docs_clus = 3;
      data_clus = '{5, 9, 6};
    end
    fat_lba  = vol + rsvd;
    root_lba = fat_lba + 2 * fatsz;
    data_lba = root_lba + (nroot * 32 + 511) / 512;
    clus_bytes = spc * 512;
    if (data_clus.size() * clus_bytes < DATA_SIZE) begin
      $fatal(1, "sd_card_model: DATA.BIN needs more clusters");
    end

    if (!FAT32) begin  // the MBR: one partition, FAT16 (LBA)
      put8(446 + 4, 8'h0e);
      put32(446 + 8, vol);
      put32(446 + 12, total);
      put16(510, 'haa55);
    end
    // the boot sector and its BPB
    put8(vol * 512, 8'heb);
    put8(vol * 512 + 1, 8'h3c);
    put8(vol * 512 + 2, 8'h90);
    put_str(vol * 512 + 3, "eduSOC  ");
    put16(vol * 512 + 11, 512);
    put8(vol * 512 + 13, 8'(spc));
    put16(vol * 512 + 14, rsvd);
    put8(vol * 512 + 16, 8'd2);
    put16(vol * 512 + 17, nroot);
    put32(vol * 512 + 32, total);
    put8(vol * 512 + 21, 8'hf8);
    if (FAT32) begin
      put32(vol * 512 + 36, fatsz);
      put32(vol * 512 + 44, root_clus);
    end
    else begin
      put16(vol * 512 + 22, fatsz);
    end
    put16(vol * 512 + 510, 'haa55);

    // the FAT: the media byte, the chains
    set_fat(0, FAT32 ? 'h0ffffff8 : 'hfff8);
    set_fat(1, eoc);
    if (FAT32) begin
      set_fat(root_clus, eoc);
    end
    set_fat(hello_clus, eoc);
    set_fat(docs_clus, eoc);
    for (int i = 0; i < data_clus.size(); i++) begin
      set_fat(data_clus[i], (i == data_clus.size() - 1) ? eoc : data_clus[i+1]);
    end

    // the root directory
    begin
      int r;  // not initialized here: a static variable takes its initializer at time 0
      string hello;  // a variable: JanusHDL 0.36 calls no method of a string parameter
      r = FAT32 ? clus_addr(root_clus) : root_lba * 512;
      dir_entry(r, "EDUSOC CARD", 8'h08, 0, 0);  // the volume label
      put8(r + 32, 8'h41);  // a long-name entry: skipped
      put8(r + 32 + 11, 8'h0f);
      put8(r + 32 + 1, "x");
      hello = HELLO;
      dir_entry(r + 64, "HELLO   TXT", 8'h20, hello_clus, hello.len());
      dir_entry(r + 96, "DATA    BIN", 8'h20, data_clus[0], DATA_SIZE);
      dir_entry(r + 128, "DELETED TXT", 8'h20, 0, 0);
      put8(r + 128, 8'he5);  // deleted: skipped
      dir_entry(r + 160, "DOCS       ", 8'h10, docs_clus, 0);
    end

    put_str(clus_addr(hello_clus), HELLO);
    sum_data = 0;
    for (int i = 0; i < DATA_SIZE; i++) begin
      put8(clus_addr(data_clus[i / clus_bytes]) + i % clus_bytes, 8'(i * 7));
      sum_data += (i * 7) % 256;  // the bytes, unsigned
    end
  end

  function automatic logic [7:0] rd(int a);
    return disk.exists(a) ? disk[a] : 8'h00;
  endfunction

  function automatic logic [6:0] crc7(logic [39:0] d);
    logic [6:0] c = '0;
    for (int i = 39; i >= 0; i--) begin
      logic fb = c[6] ^ d[i];
      c = {c[5:0], 1'b0} ^ (fb ? 7'h09 : 7'h00);
    end
    return c;
  endfunction

  function automatic logic [15:0] crc16_step(logic [15:0] c, logic b);
    logic fb = c[15] ^ b;
    return {c[14:0], 1'b0} ^ (fb ? 16'h1021 : 16'h0000);
  endfunction

  //--------------------------------------------------------
  // a command, in either mode: the answer it gets
  //--------------------------------------------------------
  logic [47:0] rsp;  // a 48-bit response (start ... end)
  int          rsp_len;  // 48, 136, or 0: none
  logic        send_block;  // CMD17: a block follows
  int          block_addr;
  logic        r1b;  // CMD7: D0 busy after the response

  task automatic do_cmd(input logic [5:0] idx, input logic [31:0] arg);
    logic [39:0] r;
    rsp_len    = 48;
    send_block = 1'b0;
    r1b        = 1'b0;
    r          = {2'b00, idx, 32'h0000_0900};  // R1: tran state, ready
    if (app) begin
      unique case (idx)
        41: begin
          acmd41s++;
          ready = (acmd41s >= 2);
          r     = {2'b00, 6'h3f, ready, 1'b1, 6'd0, 24'hff8000};  // R3: the OCR, CCS = 1
        end
        6: width4 = (arg[1:0] == 2'b10);
        default: ;
      endcase
      app = 1'b0;
    end
    else begin
      unique case (idx)
        0: begin
          rsp_len = 0;
          ready   = 1'b0;
          acmd41s = 0;
          width4  = 1'b0;
        end
        8: r = {2'b00, idx, 20'd0, arg[11:0]};
        55: app = 1'b1;
        2: rsp_len = 136;
        3: r = {2'b00, idx, RCA, 16'h0500};
        7: r1b = 1'b1;
        16: ;
        17: begin
          send_block = 1'b1;
          block_addr = int'(arg) * 512;
        end
        default: begin
          bad_cmds++;
          $display("%t sd_card_model: ERROR, CMD%0d not expected", $realtime, idx);
        end
      endcase
    end
    rsp = {r, crc7(r), 1'b1};
  endtask

  // SPI mode: the byte in, the byte out, the command so far
  logic [7:0] spi_in = '0, spi_out = 8'hff;
  int         spi_bit = 0;
  logic [7:0] frame[6];
  int         nframe = 0;  // bytes of a command so far
  logic [7:0] outq[$];  // bytes to send

  //--------------------------------------------------------
  // the SD bus
  //--------------------------------------------------------
  logic [47:0] cin = '1;
  int          cbits = 0;  // bits of a command so far (0: waiting for its start)
  int          wake = 0;  // power-up: clocks with CMD high so far, 74 needed

  always @(posedge clk) begin
    if (wake < 74) begin
      // the card starts after 74 clocks with CMD high (physical layer
      // spec, 6.4.1); the clock pin's first edge (its start value) is none
      wake = (cmd === 1'b1) ? wake + 1 : 0;
    end
    else if (!spi && !cmd_oe) begin
      if (cbits > 0 || cmd === 1'b0) begin
        cin = {cin[46:0], cmd === 1'b1};
        cbits++;
      end
      if (cbits == 48) begin
        cbits = 0;
        if (dat[3] === 1'b0 && cin[45:40] == 6'd0) begin
          // CMD0 with CS low: SPI mode from now on; its R1 after a byte
          if (cin[7:1] != crc7(cin[47:8])) begin
            bad_cmds++;
            $display("%t sd_card_model: ERROR, SPI CMD0 with a bad CRC7", $realtime);
          end
          spi     = 1'b1;
          spi_bit = 0;
          spi_out = 8'hff;
          ready   = 1'b0;
          acmd41s = 0;
          outq.push_back(8'h01);
        end
        else if (cin[7:1] != crc7(cin[47:8]) || cin[0] != 1'b1 || cin[46] != 1'b1) begin
          bad_cmds++;
          $display("%t sd_card_model: ERROR, a command with a bad CRC7 or frame", $realtime);
        end
        else begin
          do_cmd(cin[45:40], cin[39:8]);
          fork
            bus_answer();
          join_none
        end
      end
    end
  end

  task automatic bus_answer();
    logic [135:0] r2;
    repeat (2) @(negedge clk);  // Ncr
    if (rsp_len == 136) begin
      logic [119:0] cid = {"EDU", "eduSOC", 8'h10, 32'h0000_0001, 16'h0010, 8'h00};
      r2 = {2'b00, 6'h3f, cid, 7'd0, 1'b1};
      r2[7:1] = crc7(r2[127:88]);  // only its shape matters: the host does not check it
    end
    if (rsp_len != 0) begin
      for (int i = rsp_len - 1; i >= 0; i--) begin
        cmd_oe = 1'b1;
        cmd_o  = (rsp_len == 136) ? r2[i] : rsp[i];
        @(negedge clk);
      end
      cmd_oe = 1'b0;
    end
    if (r1b) begin  // busy on D0 for a while
      dat_oe[0] = 1'b1;
      dat_o[0]  = 1'b0;
      repeat (20) @(negedge clk);
      dat_oe[0] = 1'b0;
    end
    if (send_block) begin
      bus_block();
    end
  endtask

  task automatic bus_block();
    logic [15:0] crc[4];
    int          nl = width4 ? 4 : 1;
    crc = '{default: '0};
    repeat (8) @(negedge clk);  // Nac
    dat_oe = width4 ? 4'b1111 : 4'b0001;
    dat_o  = 4'b0000;  // the start bit
    @(negedge clk);
    for (int i = 0; i < 512; i++) begin
      logic [7:0] b = rd(block_addr + i);
      for (int k = 8 - nl; k >= 0; k -= nl) begin  // 4 bits, or 1, MSB first
        logic [3:0] v;
        if (width4) begin
          v = (k == 4) ? b[7:4] : b[3:0];
        end
        else begin
          v = {3'b111, b[k]};
        end
        for (int l = 0; l < nl; l++) begin
          crc[l] = crc16_step(crc[l], v[l]);
        end
        dat_o = v;
        @(negedge clk);
      end
    end
    for (int j = 15; j >= 0; j--) begin
      for (int l = 0; l < 4; l++) begin
        dat_o[l] = crc[l][j];
      end
      @(negedge clk);
    end
    dat_o = 4'b1111;  // the end bit
    @(negedge clk);
    dat_oe = '0;
    blocks_read++;
  endtask

  //--------------------------------------------------------
  // SPI mode: CS = D3, MOSI = CMD, MISO = D0; mode 0
  //--------------------------------------------------------
  always @(negedge dat[3]) begin
    spi_bit = 0;
  end

  always @(posedge clk) begin
    if (spi && dat[3] === 1'b0) begin
      spi_in = {spi_in[6:0], cmd === 1'b1};
      if (++spi_bit == 8) begin
        spi_bit = 0;
        spi_byte(spi_in);
        spi_out = (outq.size() > 0) ? outq.pop_front() : 8'hff;
      end
    end
  end

  always @(negedge clk) begin
    if (spi) begin
      dat_oe[0] = (dat[3] === 1'b0);
      dat_o[0]  = spi_out[7-spi_bit];
    end
  end

  task automatic spi_byte(input logic [7:0] b);
    if (nframe == 0 && b[7:6] != 2'b01) begin
      return;  // between commands: 0xff
    end
    frame[nframe++] = b;
    if (nframe < 6) begin
      return;
    end
    nframe = 0;
    if ((frame[0][5:0] inside {6'd0, 6'd8}) &&
        ({frame[5][7:1]} != crc7({frame[0], frame[1], frame[2], frame[3], frame[4]}))) begin
      bad_cmds++;
      $display("%t sd_card_model: ERROR, SPI CMD%0d with a bad CRC7", $realtime, frame[0][5:0]);
      outq.push_back(8'hff);
      outq.push_back(8'h09);
      return;
    end
    begin
      logic [5:0] idx = frame[0][5:0];
      logic [31:0] arg = {frame[1], frame[2], frame[3], frame[4]};
      logic [7:0] r1 = ready ? 8'h00 : 8'h01;
      outq.push_back(8'hff);  // Ncr: a byte
      if (app && idx == 41) begin
        acmd41s++;
        ready = (acmd41s >= 2);
        outq.push_back(ready ? 8'h00 : 8'h01);
        app = 1'b0;
      end
      else begin
        app = 1'b0;
        unique case (idx)
          0: begin
            ready   = 1'b0;
            acmd41s = 0;
            outq.push_back(8'h01);
          end
          8: begin
            outq.push_back(r1);
            outq.push_back(8'h00);
            outq.push_back(8'h00);
            outq.push_back({4'h0, arg[11:8]});
            outq.push_back(arg[7:0]);
          end
          55: begin
            app = 1'b1;
            outq.push_back(r1);
          end
          58: begin
            outq.push_back(r1);
            outq.push_back(8'hc0);  // powered up, CCS: SDHC
            outq.push_back(8'hff);
            outq.push_back(8'h80);
            outq.push_back(8'h00);
          end
          16: outq.push_back(r1);
          17: begin
            outq.push_back(r1);
            repeat (4) outq.push_back(8'hff);
            outq.push_back(8'hfe);
            for (int i = 0; i < 512; i++) begin
              outq.push_back(rd(int'(arg) * 512 + i));
            end
            outq.push_back(8'h00);  // CRC16: not checked in SPI mode
            outq.push_back(8'h00);
            blocks_read++;
          end
          default: begin
            bad_cmds++;
            $display("%t sd_card_model: ERROR, SPI CMD%0d not expected", $realtime, idx);
            outq.push_back(8'h04);
          end
        endcase
      end
    end
  endtask
endmodule : sd_card_model

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
