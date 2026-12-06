// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   microSD card (csr.sd), in one of two modes, by the parameter SD_BUS:
//
//   SD_BUS = 0: SPI mode (the default, the simplest). An spi_master: CLK
//     is SCK, CMD is MOSI, D0 is MISO, D3 is CS (csr.sd.ctrl.cs). The
//     firmware sends the commands and reads the blocks a byte at a time
//     (csr.sd.tx, rx), with the SD card's SPI-mode protocol.
//
//   SD_BUS = 1: the native SD bus, 1 or 4 data bits, for block reads:
//     - a command (csr.sd.arg, then csr.sd.cmd) goes out on CMD as 48 bits
//       with its CRC7, made here; its response (48 or 136 bits) comes back
//       into csr.sd.resp0-3, its CRC7 and end bit checked (status)
//     - with cmd.data (CMD17) a 512-byte block follows on D0 (width4 = 0)
//       or D0-D3 (width4 = 1, after ACMD6), its CRC16 checked on each line;
//       the firmware reads it from csr.sd.data, 4 bytes a read
//     - the card clock runs all the time (csr.sd.ctrl.div); CMD changes on
//       its falling edges, CMD and D0-D3 are taken on its rising edges.
//       The host never drives D0-D3: no block writes (the FAT code is read
//       only)
//
//   Pins: CLK (83), CMD (82), D0-D3 (84, 85, 80, 81), with 10k pull-ups on
//   the board. Each output from its own flop; each input into a flop first,
//   so a bit is taken two clocks after the internal rising edge (as in
//   spi_master): the card clock needs div >= 2 here (18 MHz at most).
//==========================================================================

module sd_card
  import csr_pkg::*;
#(
    parameter bit SD_BUS    = 1'b0,  // 0: SPI mode; 1: the native SD bus
    parameter int TIMEOUT_W = 22     // SD bus: a block may start 2**TIMEOUT_W card clocks late
) (
    input  logic               arst_n,
    input  logic               clk,

    input  csr__out_t          from_csr,
    output csr__sd__in_t       to_csr,

    output logic               sd_clk,    // pins
    inout  wire                sd_cmd,
    inout  wire          [3:0] sd_dat
);

  logic dat_pad [4];  // D0-D3, from their IOBUFs
  logic cmd_pad;
  logic cmd_i, cmd_hiz;  // CMD to its IOBUF
  logic [3:0] dat_i, dat_hiz;  // D0-D3 to their IOBUFs

  fpga_iobuf u_cmd (
      .i   (cmd_i),
      .o   (cmd_pad),
      .hiz (cmd_hiz),
      .pad (sd_cmd)
  );

  for (genvar i = 0; i < 4; i++) begin : g_dat
    fpga_iobuf u_dat (
        .i   (dat_i[i]),
        .o   (dat_pad[i]),
        .hiz (dat_hiz[i]),
        .pad (sd_dat[i])
    );
  end : g_dat

  // the level of D0, for the firmware (busy after R1b): two flops
  logic [1:0] dat0_s;

  always_ff @(negedge arst_n or posedge clk) begin : _dat0
    if (arst_n == 1'b0) begin
      dat0_s <= '1;
    end
    else begin
      dat0_s <= {dat0_s[0], dat_pad[0]};
    end
  end : _dat0


  //==========================================================
  // SPI mode
  //==========================================================
  if (SD_BUS == 1'b0) begin : g_spi
    logic mosi, cs_n;
    logic [7:0] rx_data;
    logic       busy;
    logic       NC_cmd_in;  // CMD as an input: not used (it is MOSI here)

    assign NC_cmd_in = cmd_pad;

    spi_master u_spi (
        .arst_n  (arst_n),
        .clk     (clk),
        .div     (from_csr.sd.ctrl.div.value),
        .cs      (from_csr.sd.ctrl.cs.value),
        .start   (from_csr.sd.tx_trigger.write.value),
        .tx_data (from_csr.sd.tx.data.value),
        .rx_data (rx_data),
        .busy    (busy),
        .sck     (sd_clk),
        .mosi    (mosi),
        .cs_n    (cs_n),
        .miso    (dat_pad[0])
    );

    assign cmd_i   = mosi;
    assign cmd_hiz = 1'b0;
    assign dat_i   = {cs_n, 3'b000};
    assign dat_hiz = 4'b0111;  // D3 is CS; D0 (MISO), D1, D2 inputs

    always_comb begin : _status
      to_csr.status.sd_bus.next       = SD_BUS;
      to_csr.status.dat0.next         = dat0_s[1];
      to_csr.rx.data.next             = rx_data;
      to_csr.rx.busy.next             = busy;
      to_csr.status.busy.next         = 1'b0;
      to_csr.status.cmd_timeout.next  = 1'b0;
      to_csr.status.cmd_crc_err.next  = 1'b0;
      to_csr.status.data_timeout.next = 1'b0;
      to_csr.status.data_crc_err.next = 1'b0;
      to_csr.status.data_ready.next   = 1'b0;
      to_csr.resp0.bits.next          = '0;
      to_csr.resp1.bits.next          = '0;
      to_csr.resp2.bits.next          = '0;
      to_csr.resp3.bits.next          = '0;
      to_csr.data.data.next           = '0;
    end : _status
  end : g_spi

  //==========================================================
  // the native SD bus
  //==========================================================
  else begin : g_bus

    function automatic logic [6:0] crc7_bit(input logic [6:0] crc, input logic b);
      return {crc[5:0], 1'b0} ^ ((crc[6] ^ b) ? 7'h09 : 7'h00);
    endfunction

    function automatic logic [15:0] crc16_bit(input logic [15:0] crc, input logic b);
      return {crc[14:0], 1'b0} ^ ((crc[15] ^ b) ? 16'h1021 : 16'h0000);
    endfunction

    // the CRC7 of a command's first 40 bits
    function automatic logic [6:0] crc7_40(input logic [39:0] d);
      logic [6:0] c = '0;
      for (int i = 39; i >= 0; i--) begin
        c = crc7_bit(c, d[i]);
      end
      return c;
    endfunction

    //--------------------------------------------------------
    // the card clock, and the moments to change and to take a bit
    //--------------------------------------------------------
    logic [7:0] cnt;
    logic       sclk_int;  // the card clock, a clock before its pin
    logic       fall;  // the card clock falls in this clock
    logic [1:0] rise_d;  // it rose 1, 2 clocks ago
    logic       smp;  // take CMD and D0-D3 (their pin flops) now
    logic       cmd_q;  // CMD and D0-D3, in their pin flops
    logic [3:0] dat_q;

    assign fall = (cnt == '0) & sclk_int;
    assign smp  = rise_d[1];

    always_ff @(negedge arst_n or posedge clk) begin : _clk
      if (arst_n == 1'b0) begin
        cnt      <= '0;
        sclk_int <= 1'b0;
        rise_d   <= '0;
        sd_clk   <= 1'b0;
        cmd_q    <= 1'b1;
        dat_q    <= '1;
      end
      else begin
        if (cnt == '0) begin
          cnt      <= from_csr.sd.ctrl.div.value;
          sclk_int <= ~sclk_int;
        end
        else begin
          cnt <= cnt - 8'd1;
        end
        rise_d <= {rise_d[0], (cnt == '0) & ~sclk_int};
        sd_clk <= sclk_int;
        cmd_q  <= cmd_pad;
        dat_q  <= {dat_pad[3], dat_pad[2], dat_pad[1], dat_pad[0]};
      end
    end : _clk

    //--------------------------------------------------------
    // the command and its response
    //--------------------------------------------------------
    typedef enum logic [2:0] {
      C_IDLE = 3'd0,
      C_SEND = 3'd1,  // 48 bits out
      C_WAIT = 3'd2,  // for the response's start bit
      C_RESP = 3'd3,  // the response
      C_GAP  = 3'd4   // 8 card clocks before the next command
    } cmd_state_t;

    cmd_state_t         cstate;
    logic       [ 47:0] csh;  // the command out, next bit at the top
    logic       [  7:0] ccnt;  // bits to go, or clocks waited
    logic       [127:0] rsp;  // the response: its last 128 bits
    logic       [  6:0] rcrc;  // CRC7 of the response so far
    logic       [  1:0] rtype;  // 1: 48 bits, 2: 136 bits
    logic               rcheck;  // check its CRC7
    logic cmd_timeout, cmd_crc_err;
    logic [ 5:0] index;
    logic [39:0] cmd40;
    logic        go;  // a command starts
    logic        dgo;  // a block follows it: the data side waits for it

    assign index = from_csr.sd.cmd.index.value;
    assign cmd40 = {2'b01, index, from_csr.sd.arg.arg.value};
    assign go    = from_csr.sd.cmd_trigger.write.value;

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
        cmd_i       <= 1'b1;
        cmd_hiz     <= 1'b1;
        dgo         <= 1'b0;
      end
      else begin
        dgo <= 1'b0;
        unique case (cstate)
          C_IDLE: begin
            if (go == 1'b1) begin
              csh         <= {cmd40, crc7_40(cmd40), 1'b1};
              ccnt        <= 8'd48;
              rtype       <= from_csr.sd.cmd.resp.value;
              rcheck      <= from_csr.sd.cmd.crc.value;
              cmd_timeout <= 1'b0;
              cmd_crc_err <= 1'b0;
              cstate      <= C_SEND;
            end
          end

          C_SEND: begin  // a bit at each falling edge, then let go of CMD
            if (fall == 1'b1) begin
              if (ccnt == '0) begin
                cmd_hiz <= 1'b1;
                cmd_i   <= 1'b1;
                dgo     <= from_csr.sd.cmd.data.value;
                ccnt    <= '0;
                rcrc    <= '0;
                cstate  <= (rtype == 2'd0) ? C_GAP : C_WAIT;
              end
              else begin
                cmd_hiz <= 1'b0;
                cmd_i   <= csh[47];
                csh     <= {csh[46:0], 1'b1};
                ccnt    <= ccnt - 8'd1;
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
              if (ccnt == 8'd1) begin  // the end bit
                if ((cmd_q == 1'b0) ||
                    ((rcheck == 1'b1) && (rtype == 2'd1) && (rsp[6:0] != rcrc))) begin
                  cmd_crc_err <= 1'b1;
                end
                ccnt   <= '0;
                cstate <= C_GAP;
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

    //--------------------------------------------------------
    // the data block: 512 bytes and a CRC16 on each line used
    //--------------------------------------------------------
    typedef enum logic [1:0] {
      D_IDLE  = 2'd0,
      D_WAIT  = 2'd1,  // for the start bit on D0
      D_BLOCK = 2'd2,  // the data
      D_CRC   = 2'd3   // the CRC16s, then the end bit
    } dat_state_t;

    dat_state_t                 dstate;
    logic       [TIMEOUT_W-1:0] dwait;  // card clocks waited
    logic       [         12:0] dcnt;  // data bits on D0 so far, or CRC bits
    logic       [         15:0] crc_calc                                     [4];  // per line
    logic       [         15:0] crc_rx                                       [4];
    logic       [         31:0] word;  // the bytes of the word so far
    logic       [          6:0] waddr;  // its place in the buffer
    logic                       wen;
    logic                       width4;
    logic data_timeout, data_crc_err, data_ready;
    logic [3:0] lines;  // the data lines in use: 0001 or 1111
    logic [6:0] byte_sh;  // the bits of the byte so far
    logic       last_bits;  // the last bits of a byte come in this sample
    logic [1:0] byte_idx;  // the byte's place in its word
    logic [7:0] byte_now;  // the byte with this sample's bits

    assign width4    = from_csr.sd.ctrl.width4.value;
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

          D_WAIT: begin
            if (smp == 1'b1) begin
              dwait <= dwait + TIMEOUT_W'(1);
              if (dat_q[0] == 1'b0) begin
                dcnt     <= '0;
                waddr    <= '0;
                word     <= '0;
                crc_calc <= '{default: '0};
                dstate   <= D_BLOCK;
              end
              else if (dwait == '1) begin
                data_timeout <= 1'b1;
                dstate       <= D_IDLE;
              end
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
                  if ((lines[i] == 1'b1) &&
                      ((crc_rx[i] != crc_calc[i]) || (dat_q[i] == 1'b0))) begin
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
    // the block buffer: 128 words, a block RAM, one port: write, else
    // read. The firmware reads it word by word (csr.sd.data), from word 0
    // after each command, once the block is in (status.busy 0)
    //--------------------------------------------------------
    logic [31:0] buf_mem[128];
    logic [6:0] rd_ptr, rd_addr;
    logic [31:0] rd_word;

    assign rd_addr = from_csr.sd.data.data.swacc ? rd_ptr + 7'd1 : rd_ptr;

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

    assign dat_i   = '1;
    assign dat_hiz = '1;  // the host only reads D0-D3

    always_comb begin : _status
      to_csr.status.sd_bus.next       = SD_BUS;
      to_csr.status.dat0.next         = dat0_s[1];
      to_csr.rx.data.next             = '0;
      to_csr.rx.busy.next             = 1'b0;
      to_csr.status.busy.next         = (cstate != C_IDLE) | (dstate != D_IDLE) | dgo;
      to_csr.status.cmd_timeout.next  = cmd_timeout;
      to_csr.status.cmd_crc_err.next  = cmd_crc_err;
      to_csr.status.data_timeout.next = data_timeout;
      to_csr.status.data_crc_err.next = data_crc_err;
      to_csr.status.data_ready.next   = data_ready;
      to_csr.resp0.bits.next          = (rtype == 2'd2) ? rsp[31:0] : rsp[39:8];
      to_csr.resp1.bits.next          = rsp[63:32];
      to_csr.resp2.bits.next          = rsp[95:64];
      to_csr.resp3.bits.next          = rsp[127:96];
      to_csr.data.data.next           = rd_word;
    end : _status
  end : g_bus

endmodule : sd_card

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
