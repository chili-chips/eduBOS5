// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The microSD card on its native SD bus, for block reads (SD Physical
//   Layer Simplified Specification, chapter 4; default speed):
//
//   - a command goes out on CMD as 48 bits, its CRC7 made here:
//       0 1 index[5:0] arg[31:0] CRC7 1
//     start, transmission (1: from the host), ..., end
//   - its response comes back on CMD, 48 or 136 bits (R2), after 2 to 64
//     card clocks (NCR; we wait 255). Checked: the transmission bit (0:
//     from the card), the end bit, and, when asked (crc_check), the CRC7
//     of a 48-bit response. R3 (ACMD41) has no CRC7: ask for none
//   - with with_data (CMD17) a 512-byte block follows on D0 (width4 0) or
//     D0-D3 (width4 1, after ACMD6), its CRC16 checked on each line used,
//     into a buffer of 128 words; rd_next steps through it. The block may
//     start before the response ends. No block comes when the response
//     does not, is bad, or has an error bit (card status 31:19): the wait
//     ends there. Else it ends after 100 ms, the read timeout (4.6.2.1)
//   - 8 card clocks after each response (NRC) before the next command
//
//   The card clock CLK runs all the time: clk / (2 x (div + 1)), at most
//   400 kHz until the card has its address (CMD3), then up to 25 MHz. The
//   host changes CMD on the falling edge of CLK and takes CMD and D0-D3 on
//   the rising edge; the card does the same (its output is valid at most
//   14 ns after a falling edge, tODLY).
//
//   The pins: every one has its flop at the pin (an IOB flop). CLK, CMD
//   and CMD's enable come from flops that load a fresh value every clock
//   and drive nothing else, a clock after the engine decides: so the CMD
//   pin and the CLK pin change on the same clock. CMD and D0-D3 go into a
//   flop first: the engine takes a bit two clocks after it raised its own
//   CLK, from the flop that caught the pin as the CLK pin rose. That needs
//   div >= 2 here (18 MHz at most at 108 MHz).
//
//   The host never drives D0-D3: no block writes.
//==========================================================================

module sd_bus
  import sd_pkg::*;
#(
    parameter int TIMEOUT_CLKS = 10_800_000  // the longest wait for a block: 100 ms at 108 MHz
) (
    input  logic              arst_n,
    input  logic              clk,

    input  logic [7:0]        div,           // half a CLK period: div + 1 clocks
    input  logic              width4,        // 1: data on D0-D3; 0: on D0

    input  logic              go,            // one clock: send a command
    input  logic [ 5:0]       index,
    input  logic [31:0]       arg,
    input  logic [ 1:0]       resp_type,     // 0: none, 1: 48 bits, 2: 136 bits
    input  logic              crc_check,     // check the CRC7 of a 48-bit response
    input  logic              with_data,     // a block follows (CMD17)

    output logic              busy,          // a command or a block is on
    output logic              cmd_timeout,   // no response
    output logic              cmd_crc_err,   // a bad CRC7, end bit or transmission bit
    output logic              data_timeout,  // no block
    output logic              data_crc_err,  // a bad CRC16 or end bit
    output logic              data_ready,    // a block is in the buffer
    output logic [ 3:0][31:0] resp,          // the response: [0] the argument of a 48-bit one
    input  logic              rd_next,       // one clock: rd_word was read, the next word
    output logic [31:0]       rd_word,       // the buffer, from word 0 after each go
    output logic              dat0,          // the level of D0 (0: busy, after R1b)

    output logic              sd_clk,        // pins
    output logic              cmd_out,       // CMD, to its IOBUF
    output logic              cmd_hiz,       // 1: CMD not driven
    input  logic              cmd_in,        // CMD, from its IOBUF
    input  logic [3:0]        dat_in         // D0-D3, from their IOBUFs
);

  // the CRC7 of a command's first 40 bits
  function automatic logic [6:0] crc7_40(input logic [39:0] d);
    logic [6:0] c = '0;
    for (int i = 39; i >= 0; i--) begin
      c = crc7_bit(c, d[i]);
    end
    return c;
  endfunction

  //--------------------------------------------------------
  // The card clock, and the moments to change and to take a bit
  //--------------------------------------------------------
  logic [7:0] cnt;
  logic       sclk_int;  // the card clock, a clock before its pin
  logic       fall;  // CLK falls: the pins change with the next clock
  logic [1:0] rise_d;  // CLK rose at the pin 0, 1 clocks ago
  logic       smp;  // take CMD and D0-D3 (their pin flops) now
  logic       cmd_q;  // CMD and D0-D3, in their pin flops
  logic [3:0] dat_q;
  logic       cmd_int;  // what the CMD pin and its enable get next clock
  logic       cmd_hiz_int;

  assign fall = (cnt == '0) & sclk_int;
  assign smp  = rise_d[1];

  always_ff @(negedge arst_n or posedge clk) begin : _clk
    if (arst_n == 1'b0) begin
      cnt      <= '0;
      sclk_int <= 1'b0;
      rise_d   <= '0;
    end
    else begin
      if (cnt == '0) begin
        cnt      <= div;
        sclk_int <= ~sclk_int;
      end
      else begin
        cnt <= cnt - 8'd1;
      end
      rise_d <= {rise_d[0], (cnt == '0) & ~sclk_int};
    end
  end : _clk

  // the pins: a flop each, at the pin, a fresh value every clock
  always_ff @(negedge arst_n or posedge clk) begin : _pins
    if (arst_n == 1'b0) begin
      sd_clk  <= 1'b0;
      cmd_out <= 1'b1;
      cmd_hiz <= 1'b1;
      cmd_q   <= 1'b1;
      dat_q   <= '1;
    end
    else begin
      sd_clk  <= sclk_int;
      cmd_out <= cmd_int;
      cmd_hiz <= cmd_hiz_int;
      cmd_q   <= cmd_in;
      dat_q   <= dat_in;
    end
  end : _pins

  // the level of D0, for the firmware: one more flop after the pin's
  always_ff @(negedge arst_n or posedge clk) begin : _dat0
    if (arst_n == 1'b0) begin
      dat0 <= 1'b1;
    end
    else begin
      dat0 <= dat_q[0];
    end
  end : _dat0

  //--------------------------------------------------------
  // The command and its response
  //--------------------------------------------------------
  typedef enum logic [2:0] {
    C_IDLE = 3'd0,
    C_SEND = 3'd1,  // 48 bits out
    C_WAIT = 3'd2,  // for the response's start bit
    C_RESP = 3'd3,  // the response
    C_GAP  = 3'd4   // 8 card clocks before the next command (NRC)
  } cmd_state_t;

  cmd_state_t         cstate;
  logic       [ 47:0] csh;  // the command out, next bit at the top
  logic       [  7:0] ccnt;  // bits to go, or clocks waited
  logic       [127:0] rsp;  // the response: its last 128 bits
  logic       [  6:0] rcrc;  // CRC7 of the response so far
  logic       [  1:0] rtype;
  logic               rcheck;  // check its CRC7
  logic       [ 39:0] cmd40;
  logic               dgo;  // a block follows: the data side waits for it
  logic               rsp_end;  // the response ended, or none came, a clock ago
  logic               no_block;  // so no block comes

  assign cmd40 = {2'b01, index, arg};

  // a card sends no block after a bad response or an error in its status
  assign no_block = rsp_end
                  & (cmd_timeout | cmd_crc_err | ((rtype == 2'd1) & (resp[0][31:19] != '0)));

  always_ff @(negedge arst_n or posedge clk) begin : _cmd
    if (arst_n == 1'b0) begin
      cstate      <= C_IDLE;
      csh         <= '1;
      ccnt        <= '0;
      rsp         <= '0;
      rcrc        <= '0;
      rtype       <= '0;
      rcheck      <= 1'b0;
      cmd_timeout <= 1'b0;
      cmd_crc_err <= 1'b0;
      cmd_int     <= 1'b1;
      cmd_hiz_int <= 1'b1;
      dgo         <= 1'b0;
      rsp_end     <= 1'b0;
    end
    else begin
      dgo     <= 1'b0;
      rsp_end <= 1'b0;
      unique case (cstate)
        C_IDLE: begin
          if (go == 1'b1) begin
            csh         <= {cmd40, crc7_40(cmd40), 1'b1};
            ccnt        <= 8'd48;
            rtype       <= resp_type;
            rcheck      <= crc_check;
            cmd_timeout <= 1'b0;
            cmd_crc_err <= 1'b0;
            cstate      <= C_SEND;
          end
        end

        C_SEND: begin  // a bit at each falling edge, then let go of CMD
          if (fall == 1'b1) begin
            if (ccnt == '0) begin
              cmd_hiz_int <= 1'b1;
              cmd_int     <= 1'b1;
              dgo         <= with_data;
              rcrc        <= '0;
              cstate      <= (rtype == 2'd0) ? C_GAP : C_WAIT;
            end
            else begin
              cmd_hiz_int <= 1'b0;
              cmd_int     <= csh[47];
              csh         <= {csh[46:0], 1'b1};
              ccnt        <= ccnt - 8'd1;
            end
          end
        end

        C_WAIT: begin  // the start bit, within 255 card clocks
          if (smp == 1'b1) begin
            ccnt <= ccnt + 8'd1;
            if (cmd_q == 1'b0) begin
              rsp    <= '0;
              rcrc   <= crc7_bit(7'd0, 1'b0);
              ccnt   <= (rtype == 2'd2) ? 8'd135 : 8'd47;
              cstate <= C_RESP;
            end
            else if (ccnt == 8'd255) begin
              cmd_timeout <= 1'b1;
              rsp_end     <= 1'b1;
              ccnt        <= '0;
              cstate      <= C_GAP;
            end
          end
        end

        C_RESP: begin  // the bits after the start bit
          if (smp == 1'b1) begin
            rsp  <= {rsp[126:0], cmd_q};
            ccnt <= ccnt - 8'd1;
            if (ccnt > 8'd8) begin  // a 48-bit response: CRC7 over its first 40 bits
              rcrc <= crc7_bit(rcrc, cmd_q);
            end
            // the transmission bit, 0 from a card: the first bit after the
            // start bit, so its place depends on the response's length
            if ((ccnt == ((rtype == 2'd2) ? 8'd135 : 8'd47)) && (cmd_q == 1'b1)) begin
              cmd_crc_err <= 1'b1;
            end
            if (ccnt == 8'd1) begin  // the end bit
              if ((cmd_q == 1'b0) ||
                  ((rcheck == 1'b1) && (rtype == 2'd1) && (rsp[6:0] != rcrc))) begin
                cmd_crc_err <= 1'b1;
              end
              rsp_end <= 1'b1;
              ccnt    <= '0;
              cstate  <= C_GAP;
            end
          end
        end

        C_GAP: begin
          if (smp == 1'b1) begin
            ccnt <= ccnt + 8'd1;
            if (ccnt == 8'd7) begin
              cstate <= C_IDLE;
            end
          end
        end

        default: begin
          cstate <= C_IDLE;
        end
      endcase
    end
  end : _cmd

  // the argument of a 48-bit response sits under its CRC7 and end bit
  assign resp[0] = (rtype == 2'd2) ? rsp[31:0] : rsp[39:8];
  assign resp[1] = rsp[63:32];
  assign resp[2] = rsp[95:64];
  assign resp[3] = rsp[127:96];

  //--------------------------------------------------------
  // The data block: 512 bytes and a CRC16 on each line used
  //--------------------------------------------------------
  typedef enum logic [1:0] {
    D_IDLE  = 2'd0,
    D_WAIT  = 2'd1,  // for the start bit on D0
    D_BLOCK = 2'd2,  // the data
    D_CRC   = 2'd3   // the CRC16s, then the end bit
  } dat_state_t;

  localparam int DWAIT_W = $clog2(TIMEOUT_CLKS);

  dat_state_t dstate;
  logic [DWAIT_W-1:0] dwait;  // clocks waited for the block
  logic [12:0] dcnt;  // samples so far: data, or CRC bits
  logic [15:0] crc_calc[4];  // per line
  logic [15:0] crc_rx[4];
  logic [31:0] word;  // the bytes of the word so far
  logic [6:0] waddr;  // its place in the buffer
  logic wen;
  logic [3:0] lines;  // the data lines in use: 0001 or 1111
  logic [6:0] byte_sh;  // the bits of the byte so far
  logic last_bits;  // the last bits of a byte come in this sample
  logic [1:0] byte_idx;  // the byte's place in its word
  logic [7:0] byte_now;  // the byte with this sample's bits

  assign lines     = width4 ? 4'b1111 : 4'b0001;

  // dcnt counts samples: a byte is 2 of them (D0-D3) or 8 (D0 only)
  assign last_bits = width4 ? dcnt[0]               : (dcnt[2:0] == 3'd7);
  assign byte_idx  = width4 ? dcnt[2:1]             : dcnt[4:3];
  assign byte_now  = width4 ? {byte_sh[3:0], dat_q} : {byte_sh[6:0], dat_q[0]};

  always_ff @(negedge arst_n or posedge clk) begin : _data
    if (arst_n == 1'b0) begin
      dstate       <= D_IDLE;
      dwait        <= '0;
      dcnt         <= '0;
      crc_calc     <= '{default: '0};
      crc_rx       <= '{default: '0};
      word         <= '0;
      byte_sh      <= '0;
      waddr        <= '0;
      wen          <= 1'b0;
      data_timeout <= 1'b0;
      data_crc_err <= 1'b0;
      data_ready   <= 1'b0;
    end
    else begin
      wen <= 1'b0;
      if (go == 1'b1) begin
        data_timeout <= 1'b0;
        data_crc_err <= 1'b0;
        data_ready   <= 1'b0;
      end

      unique case (dstate)
        D_IDLE: begin
          if (dgo == 1'b1) begin
            dwait  <= '0;
            dstate <= D_WAIT;
          end
        end

        D_WAIT: begin  // the start bit on D0, or an end to the wait
          dwait <= dwait + DWAIT_W'(1);
          if (no_block == 1'b1) begin
            data_timeout <= 1'b1;
            dstate       <= D_IDLE;
          end
          else if ((smp == 1'b1) && (dat_q[0] == 1'b0)) begin
            dcnt     <= '0;
            waddr    <= '0;
            word     <= '0;
            crc_calc <= '{default: '0};
            dstate   <= D_BLOCK;
          end
          else if (dwait == DWAIT_W'(TIMEOUT_CLKS - 1)) begin
            data_timeout <= 1'b1;
            dstate       <= D_IDLE;
          end
        end

        D_BLOCK: begin
          if (smp == 1'b1) begin
            dcnt <= dcnt + 13'd1;
            for (int i = 0; i < 4; i++) begin
              crc_calc[i] <= crc16_bit(crc_calc[i], dat_q[i]);
            end
            // the bits of a byte, most significant first; the bytes into
            // the word from the top, so the first ends at [7:0]
            byte_sh <= byte_now[6:0];
            if (last_bits == 1'b1) begin
              word <= {byte_now, word[31:8]};
              if (byte_idx == 2'd3) begin
                wen <= 1'b1;  // four bytes: the word to the buffer
              end
            end
            if (dcnt == (width4 ? 13'd1023 : 13'd4095)) begin
              dcnt   <= '0;
              dstate <= D_CRC;
            end
          end
        end

        D_CRC: begin  // 16 CRC bits a line, then the end bit
          if (smp == 1'b1) begin
            dcnt <= dcnt + 13'd1;
            if (dcnt[4] == 1'b0) begin
              for (int i = 0; i < 4; i++) begin
                crc_rx[i] <= {crc_rx[i][14:0], dat_q[i]};
              end
            end
            else begin
              for (int i = 0; i < 4; i++) begin
                if ((lines[i] == 1'b1) && ((crc_rx[i] != crc_calc[i]) || (dat_q[i] == 1'b0))) begin
                  data_crc_err <= 1'b1;
                end
              end
              data_ready <= 1'b1;
              dstate     <= D_IDLE;
            end
          end
        end

        default: begin
          dstate <= D_IDLE;
        end
      endcase

      if (wen == 1'b1) begin
        waddr <= waddr + 7'd1;
      end
    end
  end : _data

  //--------------------------------------------------------
  // The block buffer: 128 words, a block RAM, one port: write, else read.
  // Read word by word (rd_next), from word 0 after each command, once the
  // block is in (busy 0)
  //--------------------------------------------------------
  logic [31:0] buf_mem[128];
  logic [6:0] rd_ptr, rd_addr;

  assign rd_addr = rd_next ? rd_ptr + 7'd1 : rd_ptr;

  always_ff @(posedge clk) begin : _buf
    if (wen == 1'b1) begin
      buf_mem[waddr] <= word;
    end
    else begin
      rd_word <= buf_mem[rd_addr];
    end
  end : _buf

  always_ff @(negedge arst_n or posedge clk) begin : _rd_ptr
    if (arst_n == 1'b0) begin
      rd_ptr <= '0;
    end
    else if (go == 1'b1) begin
      rd_ptr <= '0;
    end
    else begin
      rd_ptr <= rd_addr;
    end
  end : _rd_ptr

  assign busy = (cstate != C_IDLE) | (dstate != D_IDLE) | dgo;

endmodule : sd_bus

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
