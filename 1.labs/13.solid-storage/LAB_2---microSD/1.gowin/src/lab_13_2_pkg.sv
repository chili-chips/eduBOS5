// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 13, part 2, the microSD card in SPI mode: the numbers of the lab.
//
//   The card's start-up, as the SD Physical Layer Simplified Specification
//   has it (7.2.1, figure 7-2), then one block:
//
//     power-up  74 clocks or more with CS high (we send 80), at 360 kHz
//     CMD0      go idle; with CS low the card goes into SPI mode: R1 01
//     CMD8      2.7-3.6 V, check pattern aa: a version 2 card echoes 1aa
//     CMD55     "the next one is an application command"
//     ACMD41    start up, HCS (bit 30: we know SDHC). R1 01 while busy:
//               CMD55 and ACMD41 again, for up to 1 s, until R1 00
//     CMD58     the OCR: bit 30, CCS, 1 for SDHC/SDXC (block addresses)
//     CMD17     read block 0: R1 00, then the token fe, 512 bytes, CRC16
//
//   A command is 6 bytes: 01 and the index, 4 bytes of argument, the CRC7
//   and an end bit 1. Block 0 is the card's MBR (master boot record): the
//   partition table at byte 446, 4 entries of 16 bytes, and the boot
//   signature 55 aa at bytes 510 and 511.
//==========================================================================

package lab_13_2_pkg;

  localparam int         CLK_HZ   = 108_000_000;  // the system clock, fpga_pll's
  localparam int         BAUD     = 115_200;      // the PC's terminal setting, as in lab 7

  // the card clock: 108 MHz / (2 x (div + 1))
  localparam logic [7:0] DIV_SLOW = 8'd149;       // 360 kHz (400 at most): until the card is ready
  localparam logic [7:0] DIV_FAST = 8'd2;         // 18 MHz (25 MHz at most)

  // the commands, in the order of the start-up
  typedef enum logic [2:0] {
    CMD0,
    CMD8,
    CMD55,
    ACMD41,
    CMD58,
    CMD17
  } cmd_t;

  localparam int         N_WAKE     = 10;         // bytes of ff with CS high: 80 clocks
  localparam int         NCR_MAX    = 10;         // R1 after 1 to 8 bytes of ff; sd.c reads 10
  localparam int         INIT_MS    = 1000;       // ACMD41: the card is ready within 1 s
  localparam int         READ_MS    = 100;        // a block starts within 100 ms
  localparam logic [7:0] TOKEN      = 8'hfe;      // the data token: a block follows

  // R1, the answer to every command: 00 ready, 01 idle (still starting),
  // 04 illegal command; bit 7 is 0 in every R1, so ff is no answer yet
  localparam logic [7:0] R1_READY   = 8'h00;
  localparam logic [7:0] R1_IDLE    = 8'h01;
  localparam logic [7:0] R1_ILLEGAL = 8'h05;      // idle and illegal: a version 1 card's CMD8

  // the MBR: where the bytes we print are
  localparam int         PART1      = 446;        // the first partition's entry
  localparam int         PART_TYPE  = PART1 + 4;  // its type: 0b, 0c FAT32; 0e FAT16; 07 exFAT
  localparam int         PART_LBA   = PART1 + 8;  // its first block, 4 bytes, little-endian
  localparam int         SIG        = 510;        // 55, aa

  // what the lab prints, byte 0 first
  typedef struct packed {
    logic [7:0]  fail_cmd;  // [135:128] the command that got no good answer, in decimal digits
    logic [7:0]  fail_r1;   // [127:120] and its R1 (ff: none)
    logic [31:0] ocr;       // [119:88]
    logic [15:0] sig;       // [87:72] bytes 510, 511
    logic [7:0]  ptype;     // [71:64]
    logic [31:0] lba;       // [63:32] most significant byte first
    logic [15:0] crc_rx;    // [31:16] the block's CRC16, as it came
    logic [15:0] crc_calc;  // [15:0]  and as we computed it
  } report_t;

  localparam int N_BYTES = $bits(report_t) / 8;  // 17

  //--------------------------------------
  // The text: two messages. '#' is a hex digit of the next byte of
  // report_t (text_printer); the good one starts at ocr, byte 2
  //--------------------------------------
  localparam logic [15:0] CRLF = 16'h0d0a;

  localparam int LEN_OK = 103;
  localparam int LEN_FAIL = 36;
  localparam int LEN = LEN_OK + LEN_FAIL;

  localparam logic [8*LEN-1:0] TEMPLATE = {
    "sd: OCR ########, block 0 signature ####",
    CRLF,
    "partition 1: type ##, start LBA ########, CRC16 #### = ####",
    CRLF,
    "sd: no good answer to CMD##, R1 ##",
    CRLF
  };

  // clocks per UART bit, rounded to the nearest whole clock (lab 7: 938)
  function automatic int bit_clks(int clk_hz, int baud);
    return (clk_hz + baud / 2) / baud;
  endfunction

endpackage : lab_13_2_pkg

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 13: solid storage
// -----------------------------------------------------------------------------
