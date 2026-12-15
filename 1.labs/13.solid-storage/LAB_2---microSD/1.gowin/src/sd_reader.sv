// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Starts the microSD card in SPI mode and reads its block 0, a byte at a
//   time through sd_spi. Each command goes through the same states:
//
//     S_SEND   CS low: ff, then the 6 bytes {01 index} a3 a2 a1 a0 {CRC7 1}
//     S_R1     ff until a byte with bit 7 at 0 comes: R1 (10 bytes at most)
//     S_TAIL   CMD8, CMD58: 4 more bytes (R7: the echo; R3: the OCR)
//     S_TOKEN  CMD17: ff until the token fe comes (100 ms at most)
//     S_DATA   CMD17: 512 bytes and the CRC16, 2 bytes
//     S_END    CS high, one more byte: the card lets go of MISO
//
//   and S_END picks the next command by the answer (cmd_t):
//
//     CMD0 -> CMD8 -> CMD55 -> ACMD41 -> CMD58 -> CMD17 -> done
//                       ^        | R1 01, busy: again (1 s at most)
//                       +--------+
//
//   Before all: S_WAKE, 10 bytes of ff with CS high (80 clocks; the card
//   needs 74). Until CMD58 the card clock is 360 kHz (fast 0), then 18 MHz.
//
//   The CRC7 goes along with the bytes: each byte of the command that goes
//   out goes into crc7 too (sd_pkg::crc7_byte), so the 6th byte is ready.
//   The CRC16 of the block does the same with the bytes that come in.
//
//   Any answer that is not what the specification says stops it: done with
//   ok 0, and report says which command and its R1.
//==========================================================================

module sd_reader
  import lab_13_2_pkg::*;
  import sd_pkg::*;
#(
    parameter int MS_CLKS = 108_000  // clocks a millisecond
) (
    input  logic          clk,
    input  logic          srst_n,

    input  logic          go,         // one clock: start the card, read block 0
    output logic          idle,       // 1: ready for go
    output logic          done,       // one clock: report and ok are new
    output report_t       report,
    output logic          ok,         // 1: block 0 is in report; 0: a command failed
    output cmd_t          cmd,        // the command on its way (the LEDs)
    output logic          fast,       // 1: the card clock may be fast

    // to sd_spi
    output logic          spi_cs,     // 1: CS low
    output logic          spi_start,  // one clock: send spi_tx
    output logic    [7:0] spi_tx,
    input  logic    [7:0] spi_rx,     // the byte that came in
    input  logic          spi_busy
);

  localparam int MS_W = $clog2(MS_CLKS);

  typedef enum logic [2:0] {
    S_IDLE,
    S_WAKE,
    S_SEND,
    S_R1,
    S_TAIL,
    S_TOKEN,
    S_DATA,
    S_END
  } state_t;

  state_t            state;
  logic   [     9:0] n;  // which byte of the state is on the wire
  logic              sent;  // the byte n has been started
  logic              busy_q;  // spi_busy, a clock ago
  logic              byte_done;  // the byte n is over, a clock after busy fell: spi_rx holds it
  logic   [     5:0] index;  // the command's index and argument
  logic   [    31:0] arg;
  logic   [     6:0] crc7;  // of the command's bytes so far
  logic   [    15:0] crc16;  // of the block's bytes so far
  logic   [     7:0] r1;
  logic   [    31:0] tail;  // R7 or R3's 4 bytes
  logic              v2;  // the card echoed CMD8: version 2 or later
  logic   [MS_W-1:0] ms_div;
  logic   [     9:0] ms;  // milliseconds since ms_clear
  logic              ms_clear;
  logic              init_over;  // ms has reached INIT_MS (a clock late: no deep compare)
  logic              read_over;  // ms has reached READ_MS

  assign idle      = (state == S_IDLE);
  assign spi_cs    = (state != S_IDLE) & (state != S_WAKE) & (state != S_END);
  assign spi_start = (state != S_IDLE) & ~sent;

  //--------------------------------------
  // The commands: index and argument
  //--------------------------------------
  always_comb begin : _command
    unique case (cmd)
      CMD0:    {index, arg} = {6'd0, 32'h0000_0000};
      CMD8:    {index, arg} = {6'd8, 32'h0000_01aa};  // 2.7-3.6 V, check pattern aa
      CMD55:   {index, arg} = {6'd55, 32'h0000_0000};
      ACMD41:  {index, arg} = {6'd41, v2 ? 32'h4000_0000 : 32'h0};  // HCS: we know SDHC
      CMD58:   {index, arg} = {6'd58, 32'h0000_0000};
      default: {index, arg} = {6'd17, 32'h0000_0000};  // CMD17: block 0
    endcase
  end : _command

  // the command's name in decimal digits, for the text: ACMD41 is 41
  function automatic logic [7:0] name(input cmd_t c);
    unique case (c)
      CMD0:    return 8'h00;
      CMD8:    return 8'h08;
      CMD55:   return 8'h55;
      ACMD41:  return 8'h41;
      CMD58:   return 8'h58;
      default: return 8'h17;
    endcase
  endfunction

  //--------------------------------------
  // What byte n sends: in S_SEND the command, else ff
  //--------------------------------------
  always_comb begin : _what_to_send
    spi_tx = 8'hff;
    if (state == S_SEND) begin
      unique case (n[2:0])
        3'd0:    spi_tx = 8'hff;  // one byte first: the card is listening
        3'd1:    spi_tx = {2'b01, index};
        3'd2:    spi_tx = arg[31:24];
        3'd3:    spi_tx = arg[23:16];
        3'd4:    spi_tx = arg[15:8];
        3'd5:    spi_tx = arg[7:0];
        default: spi_tx = {crc7, 1'b1};
      endcase
    end
  end : _what_to_send

  //--------------------------------------
  // The state machine
  //--------------------------------------
  logic stop;  // S_END: the answer was wrong, report it

  task automatic next_cmd(input cmd_t c);
    cmd   <= c;
    state <= S_SEND;
    n     <= '0;
  endtask

  always_ff @(negedge srst_n or posedge clk) begin : _fsm
    if (srst_n == 1'b0) begin
      state     <= S_IDLE;
      cmd       <= CMD0;
      n         <= '0;
      sent      <= 1'b0;
      busy_q    <= 1'b0;
      byte_done <= 1'b0;
      done      <= 1'b0;
      ok        <= 1'b0;
      fast      <= 1'b0;
      v2        <= 1'b0;
      r1        <= '1;
      stop      <= 1'b0;
      ms_clear  <= 1'b0;
    end
    else begin
      busy_q    <= spi_busy;
      byte_done <= busy_q & ~spi_busy;  // busy fell
      done      <= 1'b0;
      ms_clear  <= 1'b0;
      if (spi_start) begin
        sent <= 1'b1;
      end
      if (byte_done) begin
        sent <= 1'b0;
        n    <= n + 1'b1;
      end

      unique case (state)
        S_IDLE: begin
          if (go) begin
            state <= S_WAKE;
            cmd   <= CMD0;
            n     <= '0;
            fast  <= 1'b0;
            stop  <= 1'b0;
          end
        end
        S_WAKE: begin
          if (byte_done && (n == 10'(N_WAKE - 1))) begin
            next_cmd(CMD0);
          end
        end
        S_SEND: begin
          if (byte_done && (n == 10'd6)) begin
            state <= S_R1;
            n     <= '0;
            r1    <= '1;
          end
        end
        S_R1: begin
          if (byte_done) begin
            if (spi_rx[7] == 1'b0) begin  // R1
              r1 <= spi_rx;
              n  <= '0;
              if (((cmd == CMD8) && (spi_rx == R1_IDLE))
                  || ((cmd == CMD58) && (spi_rx == R1_READY))) begin
                state <= S_TAIL;
              end
              else if ((cmd == CMD17) && (spi_rx == R1_READY)) begin
                state    <= S_TOKEN;
                ms_clear <= 1'b1;
              end
              else begin
                state <= S_END;
              end
            end
            else if (n == 10'(NCR_MAX - 1)) begin  // no answer
              state <= S_END;
              n     <= '0;
              stop  <= 1'b1;
            end
          end
        end
        S_TAIL: begin
          if (byte_done && (n == 10'd3)) begin
            state <= S_END;
            n     <= '0;
          end
        end
        S_TOKEN: begin
          if (byte_done) begin
            n <= '0;
            if (spi_rx == TOKEN) begin
              state <= S_DATA;
            end
            else if ((spi_rx != 8'hff) || read_over) begin
              state <= S_END;  // an error token, or none in time
              stop  <= 1'b1;
            end
          end
        end
        S_DATA: begin
          if (byte_done && (n == 10'd513)) begin
            state <= S_END;
            n     <= '0;
          end
        end
        S_END: begin  // CS high, a byte, then the next command by the answer
          if (byte_done) begin
            if (stop) begin
              state <= S_IDLE;
              done  <= 1'b1;
              ok    <= 1'b0;
            end
            else begin
              unique case (cmd)
                CMD0: begin
                  if (r1 == R1_IDLE) begin
                    next_cmd(CMD8);
                  end
                  else begin
                    stop <= 1'b1;
                  end
                end
                CMD8: begin  // a version 2 card echoes the pattern; version 1: illegal
                  v2 <= (r1 == R1_IDLE);
                  if (((r1 == R1_IDLE) && (tail[11:0] == 12'h1aa)) || (r1 == R1_ILLEGAL)) begin
                    next_cmd(CMD55);
                    ms_clear <= 1'b1;  // ACMD41: 1 s from now
                  end
                  else begin
                    stop <= 1'b1;
                  end
                end
                CMD55: begin
                  if ((r1 == R1_IDLE) || (r1 == R1_READY)) begin
                    next_cmd(ACMD41);
                  end
                  else begin
                    stop <= 1'b1;
                  end
                end
                ACMD41: begin
                  if (r1 == R1_READY) begin
                    next_cmd(CMD58);
                  end
                  else if ((r1 == R1_IDLE) && ~init_over) begin
                    next_cmd(CMD55);  // still starting: ask again
                  end
                  else begin
                    stop <= 1'b1;
                  end
                end
                CMD58: begin
                  if (r1 == R1_READY) begin
                    fast <= 1'b1;  // the card is ready: 18 MHz from now on
                    next_cmd(CMD17);
                  end
                  else begin
                    stop <= 1'b1;
                  end
                end
                default: begin  // CMD17: the block is in
                  state <= S_IDLE;
                  done  <= 1'b1;
                  ok    <= 1'b1;
                end
              endcase
            end
          end
        end
        default: begin
          state <= S_IDLE;
        end
      endcase
    end
  end : _fsm

  //--------------------------------------
  // The checksums: CRC7 of the command's bytes 1 to 5 as they go out,
  // CRC16 of the block's 512 bytes as they come in
  //--------------------------------------
  always_ff @(negedge srst_n or posedge clk) begin : _crc
    if (srst_n == 1'b0) begin
      crc7  <= '0;
      crc16 <= '0;
    end
    else begin
      if (spi_start & (state == S_SEND)) begin
        if (n == '0) begin
          crc7 <= 7'd0;  // the ff before the command
        end
        else if (n <= 10'd5) begin
          crc7 <= crc7_byte(crc7, spi_tx);  // bytes 1 to 5
        end
      end
      if (state == S_TOKEN) begin
        crc16 <= '0;
      end
      else if (byte_done & (state == S_DATA) & (n < 10'd512)) begin
        crc16 <= crc16_byte(crc16, spi_rx);
      end
    end
  end : _crc

  //--------------------------------------
  // Milliseconds, for the two time limits
  //--------------------------------------
  always_ff @(negedge srst_n or posedge clk) begin : _ms
    if (srst_n == 1'b0) begin
      ms_div <= '0;
      ms     <= '0;
    end
    else if (ms_clear) begin
      ms_div <= '0;
      ms     <= '0;
    end
    else if (ms_div == MS_W'(MS_CLKS - 1)) begin
      ms_div <= '0;
      if (ms != '1) begin
        ms <= ms + 1'b1;
      end
    end
    else begin
      ms_div <= ms_div + 1'b1;
    end
  end : _ms

  always_ff @(negedge srst_n or posedge clk) begin : _limits
    if (srst_n == 1'b0) begin
      init_over <= 1'b0;
      read_over <= 1'b0;
    end
    else begin
      init_over <= (ms >= 10'(INIT_MS));
      read_over <= (ms >= 10'(READ_MS));
    end
  end : _limits

  //--------------------------------------
  // Keep what the text shows: R1, the 4 bytes after it, and the bytes of
  // the block at their places (the start LBA is little-endian: its first
  // byte is the least significant)
  //--------------------------------------
  always_ff @(negedge srst_n or posedge clk) begin : _tail
    if (srst_n == 1'b0) begin
      tail <= '0;
    end
    else if (byte_done & (state == S_TAIL)) begin
      tail <= {tail[23:0], spi_rx};
    end
  end : _tail

  always_ff @(posedge clk) begin : _keep
    if ((state == S_END) & (cmd == CMD58)) begin
      report.ocr <= tail;
    end
    if ((state == S_END) & byte_done & stop) begin
      report.fail_cmd <= name(cmd);
      report.fail_r1  <= r1;
    end
    if (byte_done & (state == S_DATA)) begin
      unique0 case (n)
        10'(PART_TYPE):    report.ptype <= spi_rx;
        10'(PART_LBA):     report.lba[7:0] <= spi_rx;
        10'(PART_LBA + 1): report.lba[15:8] <= spi_rx;
        10'(PART_LBA + 2): report.lba[23:16] <= spi_rx;
        10'(PART_LBA + 3): report.lba[31:24] <= spi_rx;
        10'(SIG):          report.sig[15:8] <= spi_rx;
        10'(SIG + 1):      report.sig[7:0] <= spi_rx;
        10'd512:           report.crc_rx[15:8] <= spi_rx;
        10'd513:           report.crc_rx[7:0] <= spi_rx;
        default: begin
        end
      endcase
    end
    if ((state == S_DATA) & (n == 10'd512)) begin
      report.crc_calc <= crc16;
    end
  end : _keep

endmodule : sd_reader

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 13: solid storage
// -----------------------------------------------------------------------------
