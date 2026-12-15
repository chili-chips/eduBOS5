// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The counter in the flash: read it, add 1, erase its sector, program
//   the new value, read it back. Eight commands, each framed by CS_n low,
//   with CS_n high for a moment between them (S_GAP):
//
//     step       out on MOSI                    back on MISO
//     ST_READ    03 a2 a1 a0  00 00 00 00       the count, 4 bytes
//     ST_WREN_E  06                             write enable
//     ST_ERASE   20 a2 a1 a0                    erase starts at CS_n high
//     ST_WAIT_E  05 00 00 ...                   status: until WIP is 0
//     ST_WREN_P  06
//     ST_PROG    02 a2 a1 a0  c3 c2 c1 c0       program starts at CS_n high
//     ST_WAIT_P  05 00 00 ...                   status: until WIP is 0
//     ST_VERIFY  03 a2 a1 a0  00 00 00 00       the count again
//
//   Why erase first: a program can only turn 1s into 0s. 3 (0011) over 2
//   (0010) would stay 2. The erase sets all 4096 bytes back to ff; then the
//   program writes the new count in. The flash erases and programs by
//   itself after CS_n goes high, and says so in its status: WIP is 1 until
//   it is done (50 ms an erase, 0.4 ms a program, typically). We ask, again
//   and again: busy polling. A clock counts the microseconds it took.
//
//   The guard: an address below USER_START is the FPGA's bitstream. go
//   with such an address does nothing but say refused: no erase, no
//   program, ever.
//
//   One byte with spi_master: pulse start, then wait until busy falls.
//   n counts the bytes of a command; the last one ends the step.
//==========================================================================

module flash_store
  import lab_13_1_pkg::*;
#(
    parameter int GAP_CLKS = 8,   // CS_n high between commands: 74 ns (tSHSL: 20 ns)
    parameter int US_CLKS  = 108  // clocks a microsecond
) (
    input  logic           clk,
    input  logic           srst_n,

    input  logic           go,         // one clock: count once more
    input  logic    [23:0] addr,       // the counter's sector
    output logic           idle,       // 1: ready for go
    output logic           done,       // one clock: report, refused and ok are new
    output report_t        report,
    output logic           refused,    // 1: addr is the bitstream's, or beyond the flash
    output logic           ok,         // 1: the count read back right

    // to spi_master
    output logic           spi_cs,     // 1: CS_n low
    output logic           spi_start,  // one clock: send spi_tx
    output logic    [7:0]  spi_tx,
    input  logic    [7:0]  spi_rx,     // the byte that came in
    input  logic           spi_busy
);

  localparam int GAP_W = $clog2(GAP_CLKS);
  localparam int US_W  = $clog2(US_CLKS);

  typedef enum logic [1:0] {
    S_IDLE,  // wait for go
    S_CMD,   // a command: CS_n low, byte after byte
    S_GAP    // CS_n high, then the next step
  } state_t;

  typedef enum logic [2:0] {
    ST_READ,
    ST_WREN_E,
    ST_ERASE,
    ST_WAIT_E,
    ST_WREN_P,
    ST_PROG,
    ST_WAIT_P,
    ST_VERIFY
  } step_t;

  state_t             state;
  step_t              step;
  logic   [      2:0] n;  // which byte of the command is on the wire
  logic   [GAP_W-1:0] gap;  // clocks of S_GAP
  logic               sent;  // the byte n has been started
  logic               busy_q;  // spi_busy, a clock ago
  logic               byte_done;  // the byte n is over: spi_rx holds its answer
  logic               last;  // n is the last byte of this command
  logic   [     23:0] sector;  // addr, at the start of its sector
  logic   [     31:0] rx_word;  // the 4 data bytes of a read
  logic               rx_valid;  // rx_word is a number (not erased)
  bcd_t               count;  // the new count
  logic               waiting;  // a status poll: the microseconds count
  logic   [ US_W-1:0] us_div;
  bcd_t               us;  // microseconds of this poll

  assign byte_done = busy_q & ~spi_busy;  // busy falls
  assign idle      = (state == S_IDLE);
  assign spi_cs    = (state == S_CMD);
  assign spi_start = spi_cs & ~sent;
  assign sector    = {addr[23:12], 12'h000};
  assign waiting   = (state == S_CMD) & ((step == ST_WAIT_E) | (step == ST_WAIT_P));

  //--------------------------------------
  // What byte n sends, per step: the table of the commands
  //--------------------------------------
  function automatic logic [7:0] cmd_addr(input logic [7:0] cmd, input logic [2:0] i);
    unique case (i)
      3'd0:    return cmd;
      3'd1:    return sector[23:16];
      3'd2:    return sector[15:8];
      default: return sector[7:0];
    endcase
  endfunction

  always_comb begin : _what_to_send
    spi_tx = 8'h00;  // a dummy byte: it only clocks the answer in
    last   = 1'b0;
    unique case (step)
      ST_READ, ST_VERIFY: begin
        spi_tx = (n < 3'd4) ? cmd_addr(CMD_READ, n) : 8'h00;
        last   = (n == 3'd7);
      end
      ST_WREN_E, ST_WREN_P: begin
        spi_tx = CMD_WREN;
        last   = 1'b1;
      end
      ST_ERASE: begin
        spi_tx = cmd_addr(CMD_SE, n);
        last   = (n == 3'd3);
      end
      ST_WAIT_E, ST_WAIT_P: begin
        spi_tx = (n == '0) ? CMD_RDSR : 8'h00;
        last   = (n != '0) & (spi_rx[0] == 1'b0);  // WIP 0: done
      end
      ST_PROG: begin  // the new count, its most significant byte first
        unique case (n)
          3'd4:    spi_tx = count[7:6];
          3'd5:    spi_tx = count[5:4];
          3'd6:    spi_tx = count[3:2];
          3'd7:    spi_tx = count[1:0];
          default: spi_tx = cmd_addr(CMD_PP, n);
        endcase
        last = (n == 3'd7);
      end
      default: begin
      end
    endcase
  end : _what_to_send

  //--------------------------------------
  // The state machine
  //--------------------------------------
  always_ff @(negedge srst_n or posedge clk) begin : _fsm
    if (srst_n == 1'b0) begin
      state   <= S_IDLE;
      step    <= ST_READ;
      n       <= '0;
      gap     <= '0;
      sent    <= 1'b0;
      busy_q  <= 1'b0;
      done    <= 1'b0;
      refused <= 1'b0;
    end
    else begin
      busy_q <= spi_busy;
      done   <= 1'b0;
      if (spi_start) begin
        sent <= 1'b1;
      end

      unique case (state)
        S_IDLE: begin
          if (go) begin
            refused <= (addr < USER_START) | (addr >= FLASH_SIZE);
            if ((addr < USER_START) | (addr >= FLASH_SIZE)) begin
              done <= 1'b1;  // the bitstream's: nothing to do
            end
            else begin
              state <= S_CMD;
              step  <= ST_READ;
              n     <= '0;
            end
          end
        end
        S_CMD: begin
          if (byte_done) begin
            sent <= 1'b0;
            if (n != 3'd7) begin
              n <= n + 1'b1;
            end
            if (last) begin
              if (step == ST_VERIFY) begin
                state <= S_IDLE;
                done  <= 1'b1;
              end
              else begin
                state <= S_GAP;
                gap   <= '0;
              end
            end
          end
        end
        S_GAP: begin
          gap <= gap + 1'b1;
          if (gap == GAP_W'(GAP_CLKS - 1)) begin
            state <= S_CMD;
            step  <= step_t'(step + 1'b1);
            n     <= '0;
          end
        end
        default: begin
          state <= S_IDLE;
        end
      endcase
    end
  end : _fsm

  //--------------------------------------
  // The data: the 4 bytes of a read come after the command and the
  // address (bytes 4 to 7). The first read gives the count, + 1; the last
  // one the count as the flash has it now
  //--------------------------------------
  always_ff @(negedge srst_n or posedge clk) begin : _data
    if (srst_n == 1'b0) begin
      rx_word  <= '0;
      rx_valid <= 1'b0;
      count    <= '0;
    end
    else begin
      if (byte_done & (state == S_CMD) & ((step == ST_READ) | (step == ST_VERIFY))
        & (n >= 3'd4)) begin
        rx_word <= {rx_word[23:0], spi_rx};
      end
      // two gap clocks: is it a number, then + 1 (an erased sector: 0 + 1)
      if ((state == S_GAP) & (step == ST_READ) & (gap == '0)) begin
        rx_valid <= bcd_valid(rx_word);
      end
      if ((state == S_GAP) & (step == ST_READ) & (gap == GAP_W'(1))) begin
        count <= bcd_inc(rx_valid ? bcd_t'(rx_word) : '0);
      end
    end
  end : _data

  //--------------------------------------
  // The microseconds of a status poll: a tick every US_CLKS clocks
  //--------------------------------------
  always_ff @(negedge srst_n or posedge clk) begin : _timer
    if (srst_n == 1'b0) begin
      us_div <= '0;
      us     <= '0;
    end
    else if (waiting == 1'b0) begin
      us_div <= '0;
      us     <= '0;
    end
    else if (us_div == US_W'(US_CLKS - 1)) begin
      us_div <= '0;
      us     <= bcd_inc(us);
    end
    else begin
      us_div <= us_div + 1'b1;
    end
  end : _timer

  //--------------------------------------
  // The report: what the printer shows
  //--------------------------------------
  always_ff @(posedge clk) begin : _report
    if ((state == S_IDLE) & go) begin
      report.addr <= addr;
    end
    if (waiting & byte_done & last) begin
      if (step == ST_WAIT_E) begin
        report.erase_us <= us;
      end
      else begin
        report.prog_us <= us;
      end
    end
    if ((state == S_CMD) & (step == ST_VERIFY) & byte_done & last) begin
      report.count    <= count;
      report.readback <= {rx_word[23:0], spi_rx};  // with its last byte, now
    end
  end : _report

  assign ok = ~refused & (report.readback == report.count);

endmodule : flash_store

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 13: solid storage
// -----------------------------------------------------------------------------
