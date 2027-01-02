// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 13, part 2, bench of eduSOC's sd_card (2.rtl/1.lib/sd) alone, in the
// mode SD_BUS picks, against the microSD model (5.sim/0.models/
// sd_card_model.sv), with no CPU: the bench drives sd_card's CSR ports as
// the firmware (4.sw/drivers/sd.c) would, step by step.
//
//   SD_BUS 0, SPI mode (sd_spi): 80 clocks with CS high at 360 kHz, CMD0,
//     CMD8, CMD55 + ACMD41 until ready, CMD58 (the OCR), then 18 MHz and
//     CMD17 for blocks 0 and 64: each 512 bytes and the CRC16 against the
//     model's, a byte a transfer
//   SD_BUS 1, the SD bus (sd_bus): 360 kHz; CMD0, CMD8 (its R7 echo and
//     CRC7 checked by sd_bus), ACMD41 (R3: no CRC7) until bit 31, CMD2
//     (R2, 136 bits), CMD3 (the RCA), CMD7 (R1b: D0 busy), CMD17 on D0;
//     ACMD6, then 18 MHz and CMD17 on D0-D3; blocks 0 and 64 against the
//     model's; two CMD17s with no block (out of range, no card), each
//     ended at once; and a CMD17 at 360 kHz in 4-bit mode
// Both: an SDHC card (block addresses) or, with SDHC 0, an SDSC card
// (byte addresses). The model's knobs: NCR_SPI, NAC_SPI, NCR_BUS (a
// response 2 to 64 clocks late), NAC_BUS (a block late). The model must
// see no bad command and no bus error (setup, hold, clock rates, fights).
//==========================================================================

module tb_sd_card
  import csr_pkg::*;
  import sd_pkg::*;
#(
    parameter bit SD_BUS  = 1'b0,
    parameter bit SDHC    = 1'b1,
    parameter int NCR_SPI = 1,
    parameter int NAC_SPI = 4,
    parameter int NCR_BUS = 2,
    parameter int NAC_BUS = 8,
    parameter bit WAVES   = 1'b0
);

  localparam logic [7:0] DIV_SLOW = 8'd149;  // 108 MHz / (2 x 150) = 360 kHz
  localparam logic [7:0] DIV_FAST = 8'd2;  // 18 MHz

  //--------------------------------------
  // sd_card, its pins with the board's pull-ups, the card
  //--------------------------------------
  logic         clk = 1'b0;
  logic         arst_n = 1'b0;
  csr__out_t    from_csr;
  csr__sd__in_t to_csr;
  logic         sd_clk;
  wire          sd_cmd;
  wire  [  3:0] sd_dat;

  always #4.63ns clk = ~clk;  // 108 MHz

  pullup (sd_cmd);
  pullup (sd_dat[0]);
  pullup (sd_dat[1]);
  pullup (sd_dat[2]);
  pullup (sd_dat[3]);

  sd_card #(
      .SD_BUS (SD_BUS)
  ) dut (
      .arst_n   (arst_n),
      .clk      (clk),
      .from_csr (from_csr),
      .to_csr   (to_csr),
      .sd_clk   (sd_clk),
      .sd_cmd   (sd_cmd),
      .sd_dat   (sd_dat)
  );

  sd_card_model #(
      .FAT32   (SD_BUS),
      .SDHC    (SDHC),
      .NCR_SPI (NCR_SPI),
      .NAC_SPI (NAC_SPI),
      .NCR_BUS (NCR_BUS),
      .NAC_BUS (NAC_BUS)
  ) u_card (
      .clk (sd_clk),
      .cmd (sd_cmd),
      .dat (sd_dat)
  );

  initial begin
    if (WAVES) begin
      $dumpfile("tb_sd_card.fst");
      $dumpvars(0, tb_sd_card);
    end
  end

  //--------------------------------------
  // Checks
  //--------------------------------------
  int errors = 0;
  int n_bytes = 0;  // bytes of blocks checked
  int n_checks = 0;  // CMD17s with no block checked

  task automatic check(input bit ok, input string what);
    if (!ok) begin
      errors++;
      $display("ERROR %t: %s", $realtime, what);
    end
  endtask

  //--------------------------------------
  // The firmware's register writes: a value, or a one-clock pulse
  //--------------------------------------
  task automatic set_div(input logic [7:0] d);
    @(posedge clk);
    from_csr.sd.ctrl.div.value <= d;
  endtask

  //==========================================================
  // SPI mode, as sd.c
  //==========================================================
  task automatic spi_xfer(input logic [7:0] b, output logic [7:0] r);
    @(posedge clk);
    from_csr.sd.tx.data.value        <= b;
    from_csr.sd.tx_trigger.write.value <= 1'b1;
    @(posedge clk);
    from_csr.sd.tx_trigger.write.value <= 1'b0;
    @(posedge clk);
    while (to_csr.rx.busy.next) begin
      @(posedge clk);
    end
    r = to_csr.rx.data.next;
  endtask

  task automatic spi_cs(input logic on);
    @(posedge clk);
    from_csr.sd.ctrl.cs.value <= on;
  endtask

  // a command with its CRC7; R1 back (ff: none), CS stays low
  task automatic spi_cmd(input logic [5:0] idx, input logic [31:0] arg, output logic [7:0] r1);
    logic [ 7:0] c  [6];
    logic [ 6:0] crc;
    logic [ 7:0] r;
    c   = '{{2'b01, idx}, arg[31:24], arg[23:16], arg[15:8], arg[7:0], 8'h00};
    crc = '0;
    for (int i = 0; i < 5; i++) begin
      crc = crc7_byte(crc, c[i]);
    end
    c[5] = {crc, 1'b1};
    spi_cs(1'b1);
    spi_xfer(8'hff, r);
    for (int i = 0; i < 6; i++) begin
      spi_xfer(c[i], r);
    end
    r1 = 8'hff;
    for (int i = 0; i < 10 && r1[7]; i++) begin  // NCR: 1 to 8 bytes of ff first
      spi_xfer(8'hff, r1);
    end
  endtask

  task automatic spi_end();
    logic [7:0] r;
    spi_cs(1'b0);
    spi_xfer(8'hff, r);
  endtask

  task automatic spi_init(output logic sdhc);
    logic [ 7:0] r1, r;
    logic [31:0] w;
    set_div(DIV_SLOW);
    spi_cs(1'b0);
    repeat (10) spi_xfer(8'hff, r);  // 80 clocks, CS high
    spi_cmd(6'd0, 32'h0, r1);
    spi_end();
    check(r1 == 8'h01, $sformatf("SPI CMD0: R1 %02h, want 01", r1));
    spi_cmd(6'd8, 32'h1aa, r1);
    w = '0;
    for (int i = 0; i < 4; i++) begin
      spi_xfer(8'hff, r);
      w = {w[23:0], r};
    end
    spi_end();
    check((r1 == 8'h01) && (w[11:0] == 12'h1aa), $sformatf("SPI CMD8: R1 %02h, R7 %08h", r1, w));
    r1 = 8'h01;
    for (int t = 0; t < 10 && r1 != 8'h00; t++) begin
      spi_cmd(6'd55, 32'h0, r1);
      spi_end();
      spi_cmd(6'd41, 32'h4000_0000, r1);
      spi_end();
    end
    check(r1 == 8'h00, $sformatf("SPI ACMD41: R1 %02h, never ready", r1));
    spi_cmd(6'd58, 32'h0, r1);
    w = '0;
    for (int i = 0; i < 4; i++) begin
      spi_xfer(8'hff, r);
      w = {w[23:0], r};
    end
    spi_end();
    check((r1 == 8'h00) && w[31], $sformatf("SPI CMD58: R1 %02h, OCR %08h", r1, w));
    check(w[30] == SDHC, $sformatf("SPI CMD58: CCS %0d, the card is %s", w[30], SDHC ? "SDHC" : "SDSC"));
    sdhc = w[30];
    set_div(DIV_FAST);
  endtask

  task automatic spi_read(input int lba, input logic sdhc);
    logic [ 7:0] r1, tok, b;
    logic [15:0] crc, crc_rx;
    spi_cmd(6'd17, sdhc ? lba : lba * 512, r1);
    check(r1 == 8'h00, $sformatf("SPI CMD17 %0d: R1 %02h", lba, r1));
    tok = 8'hff;
    for (int i = 0; i < 1000 && tok == 8'hff; i++) begin
      spi_xfer(8'hff, tok);
    end
    check(tok == 8'hfe, $sformatf("SPI CMD17 %0d: token %02h", lba, tok));
    crc = '0;
    for (int i = 0; i < 512; i++) begin
      spi_xfer(8'hff, b);
      crc = crc16_byte(crc, b);
      check(b == u_card.rd(lba * 512 + i), $sformatf("SPI block %0d byte %0d: %02h, want %02h",
                                                     lba, i, b, u_card.rd(lba * 512 + i)));
      n_bytes++;
    end
    spi_xfer(8'hff, crc_rx[15:8]);
    spi_xfer(8'hff, crc_rx[7:0]);
    check(crc_rx == crc, $sformatf("SPI block %0d: CRC16 %04h, computed %04h", lba, crc_rx, crc));
    spi_end();
  endtask

  //==========================================================
  // The SD bus, as sd.c: the hardware sends and checks
  //==========================================================
  localparam logic [1:0] R_NONE = 2'd0, R_48 = 2'd1, R_136 = 2'd2;

  task automatic bus_cmd(input logic [5:0] idx, input logic [31:0] arg, input logic [1:0] resp,
                         input logic crc, input logic data, output logic fail);
    @(posedge clk);
    from_csr.sd.arg.arg.value          <= arg;
    from_csr.sd.cmd.index.value        <= idx;
    from_csr.sd.cmd.resp.value         <= resp;
    from_csr.sd.cmd.crc.value          <= crc;
    from_csr.sd.cmd.data.value         <= data;
    from_csr.sd.cmd_trigger.write.value <= 1'b1;
    @(posedge clk);
    from_csr.sd.cmd_trigger.write.value <= 1'b0;
    @(posedge clk);
    while (to_csr.status.busy.next) begin
      @(posedge clk);
    end
    fail = to_csr.status.cmd_timeout.next | to_csr.status.cmd_crc_err.next;
  endtask

  task automatic bus_acmd(input logic [5:0] idx, input logic [31:0] arg, input logic [15:0] rca,
                          input logic [1:0] resp, input logic crc, output logic fail);
    bus_cmd(6'd55, {rca, 16'h0}, R_48, 1'b1, 1'b0, fail);
    check(!fail, $sformatf("bus CMD55 before ACMD%0d failed", idx));
    bus_cmd(idx, arg, resp, crc, 1'b0, fail);
  endtask

  task automatic bus_init(output logic sdhc, output logic [15:0] rca);
    logic        fail;
    logic [31:0] ocr;
    set_div(DIV_SLOW);
    #(1ms);  // over 74 clocks: the clock runs from reset
    bus_cmd(6'd0, 32'h0, R_NONE, 1'b0, 1'b0, fail);
    bus_cmd(6'd8, 32'h1aa, R_48, 1'b1, 1'b0, fail);
    check(!fail && (to_csr.resp0.bits.next[11:0] == 12'h1aa),
          $sformatf("bus CMD8: fail %0d, R7 %08h", fail, to_csr.resp0.bits.next));
    ocr = '0;
    for (int t = 0; t < 10 && !ocr[31]; t++) begin
      bus_acmd(6'd41, 32'h40ff_8000, 16'h0, R_48, 1'b0, fail);  // R3: no CRC7 to check
      check(!fail, "bus ACMD41 failed");
      ocr = to_csr.resp0.bits.next;
    end
    check(ocr[31] && (ocr[30] == SDHC), $sformatf("bus ACMD41: OCR %08h", ocr));
    sdhc = ocr[30];
    bus_cmd(6'd2, 32'h0, R_136, 1'b0, 1'b0, fail);
    check(!fail, "bus CMD2 (R2, the CID) failed");
    bus_cmd(6'd3, 32'h0, R_48, 1'b1, 1'b0, fail);
    rca = to_csr.resp0.bits.next[31:16];
    check(!fail && (rca == 16'h1234), $sformatf("bus CMD3: fail %0d, RCA %04h", fail, rca));
    bus_cmd(6'd7, {rca, 16'h0}, R_48, 1'b1, 1'b0, fail);
    check(!fail, "bus CMD7 failed");
    repeat (8) @(posedge clk);
    check(to_csr.status.dat0.next == 1'b0, "bus CMD7: D0 not busy (R1b)");
    while (!to_csr.status.dat0.next) begin
      @(posedge clk);
    end
  endtask

  task automatic bus_read(input int lba, input logic sdhc, input string how);
    logic        fail;
    logic [31:0] w;
    bus_cmd(6'd17, sdhc ? lba : lba * 512, R_48, 1'b1, 1'b1, fail);
    check(!fail, $sformatf("bus CMD17 %0d (%s) failed", lba, how));
    check(to_csr.status.data_ready.next && !to_csr.status.data_crc_err.next &&
          !to_csr.status.data_timeout.next,
          $sformatf("bus CMD17 %0d (%s): ready %0d, CRC16 error %0d, timeout %0d", lba, how,
                    to_csr.status.data_ready.next, to_csr.status.data_crc_err.next,
                    to_csr.status.data_timeout.next));
    for (int i = 0; i < 512; i += 4) begin
      @(posedge clk);
      w = to_csr.data.data.next;
      for (int k = 0; k < 4; k++) begin
        check(w[8*k+:8] == u_card.rd(lba * 512 + i + k),
              $sformatf("bus block %0d (%s) byte %0d: %02h, want %02h", lba, how, i + k,
                        w[8*k+:8], u_card.rd(lba * 512 + i + k)));
        n_bytes++;
      end
      from_csr.sd.data.data.swacc <= 1'b1;  // the read: the next word
      @(posedge clk);
      from_csr.sd.data.data.swacc <= 1'b0;
    end
  endtask

  // a CMD17 that gets no block: the wait must end at once, not after the
  // read timeout (100 ms)
  task automatic bus_no_block(input logic [31:0] arg, input logic want_fail, input string how);
    logic    fail;
    realtime t0;
    t0 = $realtime;
    bus_cmd(6'd17, arg, R_48, 1'b1, 1'b1, fail);
    check((fail == want_fail) && to_csr.status.data_timeout.next &&
          !to_csr.status.data_ready.next && ($realtime - t0 < 100us),
          $sformatf("bus CMD17 (%s): fail %0d, timeout %0d, ready %0d, busy %0t", how, fail,
                    to_csr.status.data_timeout.next, to_csr.status.data_ready.next,
                    $realtime - t0));
    n_checks++;
  endtask

  //--------------------------------------
  // The tests
  //--------------------------------------
  initial begin : tests
    logic        sdhc;
    logic [15:0] rca;
    logic        fail;
    from_csr = '0;
    from_csr.sd.ctrl.div.value = DIV_SLOW;  // csr.rdl's reset value
    #100ns;
    arst_n = 1'b1;
    if (SD_BUS == 1'b0) begin
      spi_init(sdhc);
      spi_read(0, sdhc);
      spi_read(64, sdhc);
    end
    else begin
      bus_init(sdhc, rca);
      bus_read(0, sdhc, "D0, 360 kHz");  // before ACMD6: 1 data line
      bus_acmd(6'd6, 32'h2, rca, R_48, 1'b1, fail);
      check(!fail, "bus ACMD6 failed");
      @(posedge clk);
      from_csr.sd.ctrl.width4.value <= 1'b1;
      set_div(DIV_FAST);
      bus_read(0, sdhc, "D0-D3, 18 MHz");
      bus_read(64, sdhc, "D0-D3, 18 MHz");
      // no block: a block past the card's end (R1: OUT_OF_RANGE), then no card
      bus_no_block(sdhc ? 32'd100_000 : 32'd51_200_000, 1'b0, "out of range");
      check(to_csr.resp0.bits.next[31], "bus CMD17 (out of range): no OUT_OF_RANGE in R1");
      u_card.mute = 1'b1;
      bus_no_block(32'd0, 1'b1, "no response");
      u_card.mute = 1'b0;
      bus_read(64, sdhc, "D0-D3, 18 MHz, after the errors");
      set_div(DIV_SLOW);
      bus_read(1, sdhc, "D0-D3, 360 kHz");
    end

    repeat (100) @(posedge clk);
    check((u_card.bad_cmds == 0) && (u_card.errors == 0),
          $sformatf("the card model: %0d bad commands, %0d bus errors", u_card.bad_cmds,
                    u_card.errors));
    $display("tb_sd_card: SD_BUS %0d, %s, NCR %0d, NAC %0d: %0d bytes checked, %0d errors", SD_BUS,
             SDHC ? "SDHC" : "SDSC", SD_BUS ? NCR_BUS : NCR_SPI, SD_BUS ? NAC_BUS : NAC_SPI,
             n_bytes, errors);
    $display("%s: tb_sd_card",
             (errors == 0) && (n_bytes > 0) && (n_checks == (SD_BUS ? 2 : 0)) ? "PASS" : "FAIL");
    $finish;
  end

  // a run that hangs is a fail too
  initial begin
    #(200ms);
    check(0, "timeout: 200 ms");
    $display("FAIL: tb_sd_card");
    $finish;
  end

endmodule : tb_sd_card

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 13: solid storage
// -----------------------------------------------------------------------------
