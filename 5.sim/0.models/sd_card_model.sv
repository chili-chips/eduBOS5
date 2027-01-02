// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// A microSD card, after the SD Physical Layer Simplified Specification,
// enough for the eduSOC bench and lab 13:
//  - SDHC (block addresses; SDHC = 1) or SDSC (byte addresses, SDHC = 0)
//  - after power-up, 74 clocks with CMD high (and CS, D3, high) before the
//    first command (6.4.1)
//  - SPI mode (CMD0 with D3, CS, low; 7.2.1): CMD0, 8, 55, 41, 58, 16, 17;
//    R1 after NCR_SPI bytes (1 to 8), a block as the token 0xfe after
//    NAC_SPI bytes, 512 bytes, its CRC16. CMD0 and CMD8 must carry a good
//    CRC7 (as on a real card; the others need none)
//  - the SD bus: the command's CRC7 checked; CMD0, 8, 55, 41 (busy once,
//    then ready), 2, 3 (RCA 0x1234), 7 (then D0 busy a while), ACMD6 (4
//    data lines), 16, 17. A response NCR_BUS clocks after the command (2 to
//    64), with its CRC7; a block NAC_BUS clocks after CMD17's response,
//    with a CRC16 on each line. CMD, D0-D3 change on the falling clock edge
//  - a CMD17 past BLOCKS: R1 with OUT_OF_RANGE and no block. mute (set by
//    the bench): no response at all, as a card pulled out
//  - CMD8 answers only for 2.7-3.6 V (VHS 0001), echoing the check
//    pattern. An SDHC card becomes ready (ACMD41) only for a host that sent
//    a good CMD8 first and sets HCS (ACMD41 bit 30); it stays busy for any
//    other (4.2.3)
// The card holds a tiny volume (disk[], built below):
//  FAT32 = 0: an MBR, a FAT16 partition at block 64 (4 sectors a cluster)
//  FAT32 = 1: no MBR, a FAT32 volume at block 0 (1 sector a cluster)
// Root: a volume label, a long-name entry, HELLO.TXT, DATA.BIN (DATA_SIZE
// bytes, byte i = i x 7, its clusters out of order), DOCS (a directory).
// FILES: more files, from a list, one a line: "NAME.EXT <hex file> <bytes>"
// (the hex file: a byte a line, $readmemh), each in clusters of its own
// from cluster 16 on, after the others in the root. Up to MAX_FILE bytes.
//
// Two counters for the bench, both must stay 0:
//   bad_cmds  commands with a bad CRC or frame, out of order, or before the
//             74 power-up clocks
//   errors    the bus broken: CLK above 400 kHz before the card is ready
//             (ACMD41; on the SD bus until CMD3) or above 25 MHz; CMD or
//             CS changing less than 5 ns before or after a rising CLK edge
//             (tISU, tIH); the host driving CMD or D0 while the card does
//             (a fight)
//==========================================================================

module sd_card_model #(
    parameter bit FAT32     = 1'b0,
    parameter int DATA_SIZE = 5000,
    parameter bit SDHC      = 1'b1,  // 0: SDSC, byte addresses
    parameter int NCR_SPI   = 1,     // SPI mode: bytes before R1, 1 to 8
    parameter int NAC_SPI   = 4,     // SPI mode: bytes of ff before the data token
    parameter int NCR_BUS   = 2,     // SD bus: clocks before a response, 2 to 64
    parameter int NAC_BUS   = 8,     // SD bus: clocks before a block
    parameter string FILES  = "",    // more files: a list (above)
    parameter int MAX_FILE  = 262144
) (
    input logic       clk,
    inout wire        cmd,
    inout wire  [3:0] dat
);
  localparam string HELLO = "Hello from the SD card!\n";
  localparam logic [15:0] RCA = 16'h1234;
  localparam int BLOCKS = 65536;  // 32 MB: a CMD17 past the end gets OUT_OF_RANGE, no block

  logic [7:0] disk[int];  // byte address -> byte; absent: 0
  int         bad_cmds = 0, errors = 0, blocks_read = 0;
  logic       spi = 1'b0;  // in SPI mode
  logic       app = 1'b0;  // the last command was CMD55
  logic       ready = 1'b0;  // ACMD41 done
  logic       if_cond = 1'b0;  // a good CMD8 came
  logic       has_rca = 1'b0;  // SD bus: CMD3 done, the fast clock is allowed
  int         acmd41s = 0;
  logic       width4 = 1'b0;
  logic       mute = 1'b0;  // set by the bench: no response to any command

  function automatic void fail(input string what);
    errors++;
    $display("%t sd_card_model: ERROR, %s", $realtime, what);
  endfunction

  function automatic void bad_cmd(input string what);
    bad_cmds++;
    $display("%t sd_card_model: ERROR, %s", $realtime, what);
  endfunction

  // ACMD41: the card is ready on the second one, if it may be (4.2.3)
  function automatic void acmd41(input logic hcs);
    acmd41s++;
    ready = (acmd41s >= 2) && (!SDHC || (if_cond && hcs));
  endfunction

  // CMD17's argument: a block number (SDHC) or a byte address (SDSC)
  function automatic int block_byte(input logic [31:0] arg);
    if (!SDHC && arg[8:0] != 0) begin
      bad_cmd($sformatf("CMD17 at byte %0d: not a block start (SDSC)", arg));
    end
    return SDHC ? int'(arg) * 512 : int'(arg);
  endfunction

  // the OCR: powered up (bit 31) once ready, CCS (bit 30) for SDHC, 2.7-3.6 V
  function automatic logic [31:0] ocr();
    return {ready, ready & SDHC, 6'd0, 24'hff8000};
  endfunction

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
      r = FAT32 ? clus_addr(root_clus) : root_lba * 512;
      dir_entry(r, "EDUSOC CARD", 8'h08, 0, 0);  // the volume label
      put8(r + 32, 8'h41);  // a long-name entry: skipped
      put8(r + 32 + 11, 8'h0f);
      put8(r + 32 + 1, "x");
      dir_entry(r + 64, "HELLO   TXT", 8'h20, hello_clus, HELLO.len());
      dir_entry(r + 96, "DATA    BIN", 8'h20, data_clus[0], DATA_SIZE);
      dir_entry(r + 128, "DELETED TXT", 8'h20, 0, 0);
      put8(r + 128, 8'he5);  // deleted: skipped
      dir_entry(r + 160, "DOCS       ", 8'h10, docs_clus, 0);
    end

    if (FILES != "") begin
      add_files();
    end
    put_str(clus_addr(hello_clus), HELLO);
    sum_data = 0;
    for (int i = 0; i < DATA_SIZE; i++) begin
      put8(clus_addr(data_clus[i / clus_bytes]) + i % clus_bytes, 8'(i * 7));
      sum_data += (i * 7) % 256;  // the bytes, unsigned
    end
  end

  // FILES: each file's bytes into clusters of its own, a chain in the
  // FAT, an entry in the root after the others
  logic [7:0] file_buf[MAX_FILE];

  task automatic add_files();
    int    fd, size, clus, n, r, dot;
    string name, hex, n83;
    fd = $fopen(FILES, "r");
    if (fd == 0) begin
      $fatal(1, "sd_card_model: cannot read %s", FILES);
    end
    clus = 16;
    r    = FAT32 ? clus_addr(2) : root_lba * 512;
    n    = 0;
    while ($fscanf(fd, "%s %s %d", name, hex, size) == 3) begin
      if (size > MAX_FILE) begin
        $fatal(1, "sd_card_model: %s: %0d bytes, more than MAX_FILE", name, size);
      end
      $readmemh(hex, file_buf, 0, size - 1);
      dot = name.len();
      for (int i = 0; i < name.len(); i++) begin
        if (name[i] == "." && dot == name.len()) dot = i;
      end
      n83 = "           ";  // 8.3: the name and its extension, padded
      for (int i = 0; i < dot && i < 8; i++) n83[i] = name[i];
      for (int i = dot + 1; i < name.len() && i < dot + 4; i++) n83[8+i-dot-1] = name[i];
      dir_entry(r + 192 + 32 * n, n83, 8'h20, clus, size);
      for (int i = 0; i < size; i++) begin
        put8(clus_addr(clus + i / (spc * 512)) + i % (spc * 512), file_buf[i]);
      end
      for (int i = 0; i < (size + spc * 512 - 1) / (spc * 512); i++) begin
        set_fat(clus + i, (i == (size - 1) / (spc * 512)) ? (FAT32 ? 'h0fffffff : 'hffff)
                                                          : clus + i + 1);
      end
      clus += (size + spc * 512 - 1) / (spc * 512);
      n++;
    end
    $fclose(fd);
  endtask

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
          acmd41(arg[30]);
          r = {2'b00, 6'h3f, ocr()};  // R3: the OCR, no CRC7 (a real card sends 1s)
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
          if_cond = 1'b0;
          has_rca = 1'b0;
          acmd41s = 0;
          width4  = 1'b0;
        end
        8: begin  // 2.7-3.6 V only: else no response (4.3.13)
          if_cond = (arg[11:8] == 4'b0001);
          r       = {2'b00, idx, 20'd0, arg[11:0]};
          rsp_len = if_cond ? 48 : 0;
        end
        55: app = 1'b1;
        2: rsp_len = 136;
        3: begin
          r       = {2'b00, idx, RCA, 16'h0500};
          has_rca = 1'b1;
        end
        7: r1b = 1'b1;
        16: ;
        17: begin
          block_addr = block_byte(arg);
          if ((SDHC ? arg : arg >> 9) >= BLOCKS) begin
            r = {2'b00, idx, 32'h8000_0900};  // OUT_OF_RANGE (card status bit 31): no block
          end
          else begin
            send_block = 1'b1;
          end
        end
        default: begin
          bad_cmd($sformatf("CMD%0d not expected", idx));
        end
      endcase
    end
    rsp = {r, (r[37:32] == 6'h3f) ? 7'h7f : crc7(r), 1'b1};  // R3: 1s, no CRC7
    if (mute) begin  // a card gone: no answer at all
      rsp_len    = 0;
      send_block = 1'b0;
      r1b        = 1'b0;
    end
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
  logic        early = 1'b0;  // a command came before them (reported once)

  always @(posedge clk) begin
    if (wake < 74) begin
      // the card starts after 74 clocks with CMD high, and in SPI mode CS
      // high too (6.4.1); the clock pin's first edge (its start value) is none
      if (cmd === 1'b1 && dat[3] !== 1'b0) begin
        wake++;
      end
      else if (!early) begin
        early = 1'b1;
        bad_cmd($sformatf("CMD or CS low after %0d power-up clocks, 74 needed", wake));
      end
    end
    else if (!spi && !cmd_oe) begin
      if (cbits > 0 || cmd === 1'b0) begin
        cin = {cin[46:0], cmd === 1'b1};
        cbits++;
      end
      if (cbits == 48) begin
        cbits = 0;
        if (dat[3] === 1'b0 && cin[45:40] == 6'd0) begin
          // CMD0 with CS low: SPI mode from now on; its R1 after NCR_SPI bytes
          if (cin[7:1] != crc7(cin[47:8])) begin
            bad_cmd("SPI CMD0 with a bad CRC7");
          end
          spi     <= 1'b1;  // from the next edge: the SPI block must not see this one
          spi_bit = 0;
          spi_out = 8'hff;
          ready   = 1'b0;
          if_cond = 1'b0;
          acmd41s = 0;
          repeat (NCR_SPI - 1) outq.push_back(8'hff);
          outq.push_back(8'h01);
        end
        else if (cin[7:1] != crc7(cin[47:8]) || cin[0] != 1'b1 || cin[46] != 1'b1) begin
          bad_cmd("a command with a bad CRC7 or frame");
        end
        else begin
          do_cmd(cin[45:40], cin[39:8]);
          if (rsp_len != 0 || r1b || send_block) begin
            fork
              // the answer as do_cmd left it: the next command may come first
              bus_answer(rsp_len, rsp, r1b, send_block);
            join_none
          end
        end
      end
    end
  end

  task automatic bus_answer(input int len, input logic [47:0] r48, input logic busy,
                           input logic block);
    logic [135:0] r2;
    repeat (NCR_BUS) @(negedge clk);  // NCR
    if (len == 136) begin
      // the CID: maker, OEM "ED", name "eduSO", revision, serial, date.
      // Serial bit 22 is the R2's bit 46: a data bit, not a transmission bit
      logic [119:0] cid = {8'h45, "ED", "eduSO", 8'h10, 32'h0040_0001, 4'h0, 12'h010};
      r2 = {2'b00, 6'h3f, cid, 7'd0, 1'b1};
      r2[7:1] = crc7(r2[127:88]);  // only its shape matters: the host does not check it
    end
    if (len != 0) begin
      for (int i = len - 1; i >= 0; i--) begin
        cmd_oe = 1'b1;
        cmd_o  = (len == 136) ? r2[i] : r48[i];
        @(negedge clk);
      end
      cmd_oe = 1'b0;
    end
    if (busy) begin  // busy on D0 for a while
      dat_oe[0] = 1'b1;
      dat_o[0]  = 1'b0;
      repeat (20) @(negedge clk);
      dat_oe[0] = 1'b0;
    end
    if (block) begin
      bus_block();
    end
  endtask

  task automatic bus_block();
    logic [15:0] crc[4];
    int          nl = width4 ? 4 : 1;
    crc = '{default: '0};
    repeat (NAC_BUS) @(negedge clk);  // NAC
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
      bad_cmd($sformatf("SPI CMD%0d with a bad CRC7", frame[0][5:0]));
      repeat (NCR_SPI) outq.push_back(8'hff);
      outq.push_back(8'h09);  // R1: idle, CRC error
      return;
    end
    begin
      logic [ 5:0] idx = frame[0][5:0];
      logic [31:0] arg = {frame[1], frame[2], frame[3], frame[4]};
      logic [ 7:0] r1 = ready ? 8'h00 : 8'h01;
      logic [31:0] o;
      logic [15:0] crc;
      repeat (NCR_SPI) outq.push_back(8'hff);  // NCR: 1 to 8 bytes
      if (app && idx == 41) begin
        acmd41(arg[30]);
        outq.push_back(ready ? 8'h00 : 8'h01);
        app = 1'b0;
      end
      else begin
        app = 1'b0;
        unique case (idx)
          0: begin
            ready   = 1'b0;
            if_cond = 1'b0;
            acmd41s = 0;
            outq.push_back(8'h01);
          end
          8: begin  // R7; a voltage other than 2.7-3.6 V: illegal
            if_cond = (arg[11:8] == 4'b0001);
            outq.push_back(if_cond ? r1 : (r1 | 8'h04));
            if (if_cond) begin
              outq.push_back(8'h00);
              outq.push_back(8'h00);
              outq.push_back({4'h0, arg[11:8]});
              outq.push_back(arg[7:0]);
            end
          end
          55: begin
            app = 1'b1;
            outq.push_back(r1);
          end
          58: begin  // R3: R1, then the OCR
            o = ocr();
            outq.push_back(r1);
            outq.push_back(o[31:24]);
            outq.push_back(o[23:16]);
            outq.push_back(o[15:8]);
            outq.push_back(o[7:0]);
          end
          16: outq.push_back(r1);
          17: begin
            int a = block_byte(arg);
            outq.push_back(r1);
            repeat (NAC_SPI) outq.push_back(8'hff);
            outq.push_back(8'hfe);
            crc = '0;
            for (int i = 0; i < 512; i++) begin
              logic [7:0] b;
              b = rd(a + i);
              outq.push_back(b);
              for (int k = 7; k >= 0; k--) begin
                crc = crc16_step(crc, b[k]);
              end
            end
            outq.push_back(crc[15:8]);  // its CRC16, as on the SD bus
            outq.push_back(crc[7:0]);
            blocks_read++;
          end
          default: begin
            bad_cmd($sformatf("SPI CMD%0d not expected", idx));
            outq.push_back(8'h04);
          end
        endcase
      end
    end
  endtask

  //--------------------------------------------------------
  // The bus: the clock's speed, the host's setup and hold, fights
  //--------------------------------------------------------
  realtime t_rise = 0;  // the last rising CLK edge
  realtime t_cmd = 0;  // the last change of CMD, CS (D3) from the host
  logic    seen_rise = 1'b0;
  logic    slow_said = 1'b0, fast_said = 1'b0;
  // 400 kHz at most until ready: the state taken at the falling edge, as
  // the commands change it at the rising one
  logic    slow_only = 1'b1;

  always @(negedge clk) begin
    slow_only = !(spi ? ready : has_rca);
  end

  always @(posedge clk) begin
    if (seen_rise) begin
      if (slow_only && ($realtime - t_rise < 2.5us - 1ns) && !slow_said) begin
        slow_said = 1'b1;
        fail($sformatf("CLK at %0.0f kHz before the card is ready: 400 kHz at most",
                       1ms / ($realtime - t_rise)));
      end
      if (($realtime - t_rise < 40ns - 0.1ns) && !fast_said) begin
        fast_said = 1'b1;
        fail($sformatf("CLK at %0.1f MHz: 25 MHz at most", 1us / ($realtime - t_rise)));
      end
    end
    if (!cmd_oe && ($realtime - t_cmd < 5ns) && seen_rise) begin
      fail($sformatf("CMD or CS changed %0.1f ns before the rising CLK: tISU 5 ns",
                     ($realtime - t_cmd) / 1ns));
    end
    if (cmd_oe && cmd !== cmd_o) begin
      fail("the host drives CMD while the card does");
    end
    if (dat_oe[0] && dat[0] !== dat_o[0]) begin
      fail("the host drives D0 while the card does");
    end
    t_rise    = $realtime;
    seen_rise = 1'b1;
  end

  always @(cmd or dat[3]) begin
    if (!cmd_oe) begin
      if (seen_rise && ($realtime - t_rise < 5ns)) begin
        fail($sformatf("CMD or CS changed %0.1f ns after the rising CLK: tIH 5 ns",
                       ($realtime - t_rise) / 1ns));
      end
      t_cmd = $realtime;
    end
  end
endmodule : sd_card_model

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
