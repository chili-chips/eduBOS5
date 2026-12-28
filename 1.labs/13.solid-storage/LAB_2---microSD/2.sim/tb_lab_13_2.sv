// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 13, part 2, bench: the whole chip, lab_13_2, from its pins, against
// eduSOC's microSD model (5.sim/0.models/sd_card_model.sv) in SPI mode: a
// FAT16 card with an MBR, its first partition of type 0e at block 64. The
// model checks the SD specification as the card sees it: 74 clocks with
// CS high first, 400 kHz at most until the card is ready, the CRC7 of
// CMD0 and CMD8, CMD8 before ACMD41 with HCS for an SDHC card, setup and
// hold around each rising CLK. The bench plays the PC: a UART receiver on
// uart_tx at the chip's own bit.
//
//   1. power-up: the chip starts the card and prints block 0: the OCR, the
//      signature 55aa, the partition's type and start, the CRC16 as it came
//      and as the chip computed it (both the bench's own). LED0 lit
//   2. S1: the same again, a full start-up
// The model's knobs, from run-sim.sh: SDHC 0 (an SDSC card: CCS 0, OCR
// 80ff8000), NCR_SPI (R1 after up to 8 bytes), NAC_SPI (a slow block).
// NO_CARD 1: no card, D0 pulled up: "no good answer to CMD00, R1 ff",
// LED1.
//
// WAVES=1: tb_lab_13_2.fst. TRACE=1: sd.csv, the 4 card pins from the
// power-up to the end of the block (for the README's drawings).
//==========================================================================

module tb_lab_13_2
  import lab_13_2_pkg::*;
  import sd_pkg::*;
#(
    parameter int TICK_CLKS = 20,    // button samples (the board: 540 000)
    parameter bit SDHC      = 1'b1,
    parameter int NCR_SPI   = 1,
    parameter int NAC_SPI   = 4,
    parameter bit NO_CARD   = 1'b0,
    parameter bit TRACE     = 1'b0,
    parameter bit WAVES     = 1'b0
);

  localparam int BIT_CLKS = bit_clks(CLK_HZ, BAUD);  // as the chip has it

  //--------------------------------------
  // The chip and the card: CMD, D0-D3 with the board's pull-ups
  //--------------------------------------
  logic       clk_27 = 1'b0;
  logic       btn_s1 = 1'b0;
  logic       uart_tx;
  logic       sd_clk;
  logic       sd_mosi;
  logic       sd_cs_n;
  wire        sd_cmd;
  wire  [3:0] sd_dat;
  logic [5:0] led_n;

  pullup (sd_cmd);
  pullup (sd_dat[0]);
  pullup (sd_dat[1]);
  pullup (sd_dat[2]);
  pullup (sd_dat[3]);
  assign sd_cmd    = sd_mosi;
  assign sd_dat[3] = sd_cs_n;

  initial begin
    forever begin
      #18.519ns clk_27 = ~clk_27;
    end
  end

  lab_13_2 #(
      .TICK_CLKS (TICK_CLKS)
  ) dut (
      .clk_27  (clk_27),
      .btn_s1  (btn_s1),
      .uart_tx (uart_tx),
      .sd_clk  (sd_clk),
      .sd_cmd  (sd_mosi),
      .sd_dat3 (sd_cs_n),
      .sd_dat0 (sd_dat[0]),
      .led_n   (led_n)
  );

  // NO_CARD: the model gets no clock, so it never answers
  sd_card_model #(
      .SDHC    (SDHC),
      .NCR_SPI (NCR_SPI),
      .NAC_SPI (NAC_SPI)
  ) u_card (
      .clk (sd_clk & ~NO_CARD),
      .cmd (sd_cmd),
      .dat (sd_dat)
  );

  initial begin
    if (WAVES) begin
      $dumpfile("tb_lab_13_2.fst");
      $dumpvars(0, tb_lab_13_2);
    end
  end

  //--------------------------------------
  // Checks
  //--------------------------------------
  int errors = 0;

  task automatic check(input bit ok, input string what);
    if (!ok) begin
      errors++;
      $display("ERROR %t: %s", $realtime, what);
    end
  endtask

  //--------------------------------------
  // The PC: a UART receiver on uart_tx, on the chip's clock
  //--------------------------------------
  string text = "";  // all that came in
  int n_chars = 0;

  initial begin : pc_uart
    logic [7:0] b;
    @(posedge dut.srst_n);  // the reset ends: the PLL is locked
    forever begin
      @(negedge uart_tx);  // a start bit
      repeat (BIT_CLKS / 2) @(posedge dut.clk);
      check(uart_tx === 1'b0, "UART: the start bit is not 0 in its middle");
      if (uart_tx !== 1'b0) continue;  // a false start: no byte, as a real UART
      for (int i = 0; i < 8; i++) begin
        repeat (BIT_CLKS) @(posedge dut.clk);
        b[i] = uart_tx;
      end
      repeat (BIT_CLKS) @(posedge dut.clk);
      check(uart_tx === 1'b1, "UART: the stop bit is not 1");
      text = {text, $sformatf("%c", b)};
      n_chars++;
    end
  end

  //--------------------------------------
  // The card's pins, for the drawings
  //--------------------------------------
  int fd = 0;

  always @(sd_cs_n or sd_clk or sd_mosi or sd_dat[0]) begin
    if (fd != 0) begin
      $fwrite(fd, "%0.3f,%b,%b,%b,%b\n", $realtime / 1ns, sd_cs_n, sd_clk, sd_mosi, sd_dat[0]);
    end
  end

  //--------------------------------------
  // What the PC must see
  //--------------------------------------
  function automatic string want_text();
    if (NO_CARD) begin
      return "sd: no good answer to CMD00, R1 ff\015\n";
    end
    else begin
      logic [15:0] crc;
      logic [ 7:0] b    [512];
      logic [31:0] lba;
      for (int i = 0; i < 512; i++) begin
        b[i] = u_card.rd(i);
      end
      crc = '0;
      for (int i = 0; i < 512; i++) begin
        crc = crc16_byte(crc, b[i]);
      end
      lba = {b[PART_LBA+3], b[PART_LBA+2], b[PART_LBA+1], b[PART_LBA]};
      return $sformatf({"sd: OCR %08x, block 0 signature %02x%02x\015\n",
                        "partition 1: type %02x, start LBA %08x, CRC16 %04x = %04x\015\n"},
                       {1'b1, SDHC, 30'h00ff_8000}, b[SIG], b[SIG+1], b[PART_TYPE], lba, crc,
                       crc);
    end
  endfunction

  task automatic wait_chars(input int n, input int timeout_us);
    fork
      begin
        wait (n_chars >= n);
      end
      begin
        #(timeout_us * 1us);
        check(0, $sformatf("timeout: %0d characters, want %0d", n_chars, n));
      end
    join_any
    disable fork;
  endtask

  // S1 held for a while: the debouncer needs 3 ticks in a row
  task automatic press_s1();
    btn_s1 <= 1'b1;
    repeat (10 * TICK_CLKS) @(posedge dut.clk);
    btn_s1 <= 1'b0;
  endtask

  initial begin : tests
    string w;
    int    len;
    if (TRACE) begin
      fd = $fopen("sd.csv", "w");
      $fwrite(fd, "t_ns,cs_n,clk,mosi,miso\n");
    end

    // 1. power-up
    @(posedge dut.srst_n);  // the reset ends: the PLL is locked
    w   = want_text();  // now: the model fills its blocks at time 0
    len = w.len();
    wait_chars(len, 50_000);
    if (fd != 0) begin
      $fclose(fd);
      fd = 0;
    end
    check(text == w, $sformatf("power-up: the text is\n%s\nwant\n%s", text, w));
    check(led_n === (NO_CARD ? ~6'b000010 : ~6'b010101),
          $sformatf("power-up: LEDs %b, want %b", ~led_n, NO_CARD ? 6'b000010 : 6'b010101));
    $display("%t power-up: %0d characters:\n%s", $realtime, len, text.substr(0, len - 3));

    // 2. S1: the whole start-up again
    repeat (1000) @(posedge dut.clk);
    press_s1();
    wait_chars(2 * len, 50_000);
    check(text == {w, w}, "S1: the text is not the same again");

    repeat (2000) @(posedge dut.clk);
    if (!NO_CARD) begin
      check((u_card.bad_cmds == 0) && (u_card.errors == 0) &&
            (u_card.blocks_read == 2),
            $sformatf("the card model: %0d bad commands, %0d bus errors, %0d blocks read (want 2)",
                      u_card.bad_cmds, u_card.errors, u_card.blocks_read));
    end
    $display("tb_lab_13_2: SDHC %0d, NCR %0d, NAC %0d, NO_CARD %0d: %0d characters, %0d errors",
             SDHC, NCR_SPI, NAC_SPI, NO_CARD, n_chars, errors);
    $display("%s: tb_lab_13_2", errors == 0 ? "PASS" : "FAIL");
    $finish;
  end

endmodule : tb_lab_13_2

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 13: solid storage
// -----------------------------------------------------------------------------
