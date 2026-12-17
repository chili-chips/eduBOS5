// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 7, UART, on the Tang Nano 20K: an echo. No CPU. Every byte the PC
//   sends comes back. The UART pins go to the BL616, the board's USB-serial
//   chip: the PC sees a serial port at 115200 baud, 8N1.
//
//     27 MHz -> fpga_pll -> clk (108 MHz), srst_n
//     PC -> BL616 -> uart_rx -> uart_fifo -> uart_tx -> BL616 -> PC
//
//   - S2: pause the echo, or let it go on. Paused, the bytes pile up in
//     the FIFO: type more than FIFO_DEPTH, and the rest is lost.
//   - S1: clear the two error LEDs
//   - LED0: a byte came in; LED1: a byte went out (each a short flash)
//   - LED2: paused; LED3: the FIFO is full
//   - LED4: a framing error was seen; LED5: a byte was lost (FIFO full)
//
//   The bonus: UART_BAUD 2_000_000 (2 Mbaud), and the stream test. Ctrl-B
//   and two bytes, burst and gap, start a stream of packets to the PC
//   (uart_stream); Ctrl-C stops it. The echo rests meanwhile.
//==========================================================================

module lab_7
  import lab_7_pkg::*;
#(
    parameter int UART_BAUD  = UART_BAUD_DEFAULT,  // 115200; the bonus: 2_000_000
    parameter int FIFO_DEPTH = 16,                 // bytes
    parameter int TICK_CLKS  = 540_000,            // button samples: every 5 ms
    parameter int FLASH_CLKS = 5_400_000,          // an LED flash: 50 ms
    parameter int STREAM_BUG = 0                   // the bench: a bug planted in uart_stream
) (
    input  logic       clk_27,   // 27 MHz oscillator
    input  logic [1:0] btn,      // S1 (btn[0]), S2 (btn[1]): 1 while pressed
    input  logic       uart_rx,  // from the BL616: what the PC sends
    output logic       uart_tx,  // to the BL616: what the PC gets
    output logic [5:0] led_n     // LED0..LED5: 0 lights
);

  localparam int BIT_CLKS = bit_clks(CLK_HZ, UART_BAUD);  // 938; 54 at 2 Mbaud
  localparam int TICK_W   = $clog2(TICK_CLKS);
  localparam int FLASH_W  = $clog2(FLASH_CLKS + 1);

  // 115200 is rounded (937.5 clocks); a faster rate must be a whole number
  // of clocks a bit, or its error adds up bit by bit
  if (((UART_BAUD != 115_200) && ((CLK_HZ % UART_BAUD) != 0)) || (BIT_CLKS < 8)) begin : g_bad_baud
    $error(
        "lab_7: UART_BAUD = %0d is not a whole number (>= 8) of clocks a bit at %0d Hz",
        UART_BAUD,
        CLK_HZ
    );
  end

  //--------------------------------------
  // Clock and reset: 27 MHz x 4. The reset holds until the PLL locks
  //--------------------------------------
  logic clk;
  logic srst_n;

  fpga_pll u_pll (
      .clk_27    (clk_27),
      .force_rst (1'b0),
      .srst_n    (srst_n),
      .clk       (clk)
  );

  //--------------------------------------
  // The buttons: a tick every 5 ms for the debouncers, one pulse a press
  //--------------------------------------
  logic [TICK_W-1:0] tick_cnt;
  logic              tick;
  logic              clear;  // S1
  logic              pause_press;  // S2

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      tick_cnt <= '0;
      tick     <= 1'b0;
    end
    else begin
      tick <= (tick_cnt == TICK_W'(TICK_CLKS - 1));
      if (tick_cnt == TICK_W'(TICK_CLKS - 1)) begin
        tick_cnt <= '0;
      end
      else begin
        tick_cnt <= tick_cnt + 1'b1;
      end
    end
  end

  button_press u_s1 (
      .clk    (clk),
      .srst_n (srst_n),
      .tick   (tick),
      .btn    (btn[0]),
      .press  (clear)
  );

  button_press u_s2 (
      .clk    (clk),
      .srst_n (srst_n),
      .tick   (tick),
      .btn    (btn[1]),
      .press  (pause_press)
  );

  //--------------------------------------
  // The echo: receiver -> FIFO -> transmitter
  //--------------------------------------
  logic [7:0] rx_data;
  logic       rx_valid;
  logic       rx_ferr;
  logic [7:0] tx_data;
  logic       tx_take;
  logic       fifo_empty;
  logic       fifo_full;
  logic       fifo_oflow;
  logic       paused;
  logic       tx_valid;  // a byte for the transmitter, not paused
  logic       fifo_wr;  // a typed byte for the echo
  logic [7:0] fifo_data;
  logic       fifo_rd;  // the echo's byte goes out
  logic       st_take;  // the stream's byte goes out
  logic       st_start;  // the stream test (the bonus)
  logic       st_stop;
  logic       st_valid;
  logic [7:0] st_data;
  logic       st_active;

  uart_rx #(
      .BIT_CLKS (BIT_CLKS)
  ) u_rx (
      .clk    (clk),
      .srst_n (srst_n),
      .rx     (uart_rx),
      .data   (rx_data),
      .valid  (rx_valid),
      .ferr   (rx_ferr),
      .sample (  /*LINT:OK*/)  // for the bench and the waves
  );

  // challenge 1 changes the byte here, on its way into the FIFO
  uart_fifo #(
      .DEPTH (FIFO_DEPTH)
  ) u_fifo (
      .clk    (clk),
      .srst_n (srst_n),
      .wr     (fifo_wr),
      .wdata  (rx_data),
      .rd     (fifo_rd),
      .rdata  (fifo_data),
      .empty  (fifo_empty),
      .full   (fifo_full),
      .oflow  (fifo_oflow)
  );

  // the transmitter sends the echo, or the stream while it runs
  always_comb begin
    tx_valid = ~paused & (st_active ? st_valid : ~fifo_empty);
    tx_data  = st_active ? st_data : fifo_data;
    fifo_rd  = tx_take & ~st_active;
    st_take  = tx_take & st_active;
  end

  uart_tx #(
      .BIT_CLKS (BIT_CLKS)
  ) u_tx (
      .clk    (clk),
      .srst_n (srst_n),
      .valid  (tx_valid),
      .data   (tx_data),
      .take   (tx_take),
      .tx     (uart_tx)
  );

  //--------------------------------------
  // The stream test: Ctrl-B, burst, gap starts it; Ctrl-C stops it. Every
  // other byte goes to the echo, but not while the stream runs
  //--------------------------------------
  typedef enum logic [1:0] {
    C_ECHO,   // the next byte is typed, or a command
    C_BURST,  // the next byte is the burst
    C_GAP     // the next byte is the gap
  } cmd_t;

  cmd_t       cmd;
  logic [7:0] st_burst;

  always_comb begin
    fifo_wr  = rx_valid
             & (cmd == C_ECHO)
             & ~st_active
             & (rx_data != CMD_STREAM)
             & (rx_data != CMD_STOP);
    st_start = rx_valid & (cmd == C_GAP);
    st_stop = rx_valid & (cmd == C_ECHO) & (rx_data == CMD_STOP);
  end

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      cmd      <= C_ECHO;
      st_burst <= '0;
    end
    else if (rx_valid) begin
      unique case (cmd)
        C_ECHO: begin
          if (rx_data == CMD_STREAM) begin
            cmd <= C_BURST;
          end
        end
        C_BURST: begin
          cmd      <= C_GAP;
          st_burst <= rx_data;
        end
        default: begin  // C_GAP: rx_data is the gap; st_start goes
          cmd <= C_ECHO;
        end
      endcase
    end
  end

  uart_stream #(
      .BIT_CLKS   (BIT_CLKS),
      .STREAM_BUG (STREAM_BUG)
  ) u_stream (
      .clk    (clk),
      .srst_n (srst_n),
      .start  (st_start),
      .stop   (st_stop),
      .burst  (st_burst),
      .gap    (rx_data),
      .valid  (st_valid),
      .data   (st_data),
      .take   (st_take),
      .active (st_active)
  );

  //--------------------------------------
  // S2 pauses; the error flags stay until S1
  //--------------------------------------
  logic seen_ferr;
  logic seen_oflow;

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      paused     <= 1'b0;
      seen_ferr  <= 1'b0;
      seen_oflow <= 1'b0;
    end
    else begin
      if (pause_press) begin
        paused <= ~paused;
      end
      seen_ferr  <= ~clear & (seen_ferr | rx_ferr);
      seen_oflow <= ~clear & (seen_oflow | fifo_oflow);
    end
  end

  //--------------------------------------
  // The flashes: a byte lasts 87 us, far too short to see. Each one lights
  // its LED for FLASH_CLKS clocks
  //--------------------------------------
  logic [FLASH_W-1:0] flash_rx;
  logic [FLASH_W-1:0] flash_tx;

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      flash_rx <= '0;
      flash_tx <= '0;
    end
    else begin
      if (rx_valid) begin
        flash_rx <= FLASH_W'(FLASH_CLKS);
      end
      else if (flash_rx != '0) begin
        flash_rx <= flash_rx - 1'b1;
      end
      if (tx_take) begin
        flash_tx <= FLASH_W'(FLASH_CLKS);
      end
      else if (flash_tx != '0) begin
        flash_tx <= flash_tx - 1'b1;
      end
    end
  end

  //--------------------------------------
  // The LED pins: low lights
  //--------------------------------------
  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      led_n <= '1;
    end
    else begin
      led_n <= ~{seen_oflow, seen_ferr, fifo_full, paused, |flash_tx, |flash_rx};
    end
  end

endmodule : lab_7

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 7: UART
// -----------------------------------------------------------------------------
