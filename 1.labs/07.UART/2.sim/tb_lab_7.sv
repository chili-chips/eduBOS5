// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 7 bench: the whole chip, lab_7, from its pins. The bench plays the
// PC and the BL616: a bit-accurate UART at 115200 baud drives uart_rx, and
// a checker reads uart_tx.
//
// The sender (send_byte) times every bit in ns, as a real one would: at
// 115200 baud, or faster or slower by err_pct per cent. Its start comes at
// a random moment, so the phase to the chip's clock changes every byte.
//
// The checker reads uart_tx on each clock of the chip, 108 MHz. It knows
// the design's bit, BIT_CLKS clocks, and checks it to the clock: every bit
// exactly BIT_CLKS clocks long, no edge inside a bit, the start bit 0, the
// stop bit 1 for its whole length. The bytes it reads go to got[].
//
// The tests, in order:
//   1. hello:     a line of text at 115200: it comes back, byte for byte
//   2. baud error: lines at -4 %, -2 %, +2 %, +4 %, and random bytes at a
//                 random error in -4 % .. +4 %: all come back
//   3. too fast:  'U' at +7 %: it must NOT come back right (the break shows)
//   4. framing:   a byte with a 0 stop bit, and a long break (the line low
//                 for 30 bits): one framing error each, no byte; LED4 lights,
//                 S1 clears it
//   5. glitch:    the line low for 100 ns: no byte, no error
//   6. FIFO:      S2 pauses the echo; 20 bytes in: the FIFO goes full (LED3),
//                 4 are lost (LED5). S2 again: the first 16 come back, back to
//                 back; then the FIFO is empty
//   7. stream:    the bonus. Ctrl-B, burst, gap: packets come back, every
//                 byte checked (seq, 55 AA FF, the sum); back to back in a
//                 burst, the gap exact to the clock; Ctrl-C stops at the end
//                 of a packet; then the echo works again
//
// UART_BAUD: the rate of the chip and of the bench (2000000: the bonus).
// STREAM_BUG 1: a bug planted in uart_stream, which test 7 must catch.
//
// TRACE=1: files for draw-sim.py: trace.csv (the sender's bit edges and the
// receiver's samples: 'K' at 115200, 'U' at 0 %, +4 %, -4 %, +7 %),
// fifo.csv (the FIFO's fill in test 6), term.txt (what the PC's terminal
// shows in test 1), stream.hex (the bytes of test 7, for uart-speed.py).
// WAVES=1: tb_lab_7.fst, for WaveCrux.
//==========================================================================

module tb_lab_7
  import lab_7_pkg::*;
#(
    parameter int SEED       = 1,
    parameter int TICK_CLKS  = 20,    // button samples (the board: 540 000)
    parameter int FLASH_CLKS = 2000,  // LED flashes (the board: 5 400 000)
    parameter int FIFO_DEPTH = 16,
    parameter int UART_BAUD  = UART_BAUD_DEFAULT,  // 115200; the bonus: 2000000
    parameter int STREAM_BUG = 0,                  // a planted bug (1)
    parameter bit TRACE      = 1'b1,
    parameter bit WAVES      = 1'b0
);

  localparam int BIT_CLKS = bit_clks(CLK_HZ, UART_BAUD);  // as the chip has it
  localparam realtime BIT_T = 1.0s / UART_BAUD;  // the PC's bit: 8680.6 ns at 115200

  //--------------------------------------
  // The chip
  //--------------------------------------
  logic       clk_27 = 1'b0;
  logic [1:0] btn = '0;
  logic       uart_rx = 1'b1;
  logic       uart_tx;
  logic [5:0] led_n;

  initial begin
    forever begin
      #18.519ns clk_27 = ~clk_27;
    end
  end

  lab_7 #(
      .TICK_CLKS  (TICK_CLKS),
      .FLASH_CLKS (FLASH_CLKS),
      .UART_BAUD  (UART_BAUD),
      .FIFO_DEPTH (FIFO_DEPTH),
      .STREAM_BUG (STREAM_BUG)
  ) dut (
      .clk_27  (clk_27),
      .btn     (btn),
      .uart_rx (uart_rx),
      .uart_tx (uart_tx),
      .led_n   (led_n)
  );

  //--------------------------------------
  // Checks
  //--------------------------------------
  int errors = 0;

  task automatic check(string what, int got, int want);
    if (got != want) begin
      errors++;
      if (errors <= 20) begin
        $display("ERROR %0t: %s: %0d (0x%0h), want %0d (0x%0h)", $time, what, got, got, want,
                 want);
      end
    end
  endtask

  //--------------------------------------
  // The bench's own random numbers (xorshift32): every simulator alike
  //--------------------------------------
  int unsigned rng = 1;

  function automatic int rand_range(int lo, int hi);
    rng = rng ^ (rng << 13);
    rng = rng ^ (rng >> 17);
    rng = rng ^ (rng << 5);
    return lo + int'(rng % unsigned'(hi - lo + 1));
  endfunction

  //--------------------------------------
  // Counters of the chip's events
  //--------------------------------------
  int cyc = 0;  // clocks of the chip's 108 MHz
  int n_ferr = 0;  // framing errors
  int n_valid = 0;  // good bytes in
  int n_oflow = 0;  // bytes lost: the FIFO was full
  int n_full = 0;  // clocks with the FIFO full
  int n_flash_rx = 0;  // LED0 and LED1 lit (clocks)
  int n_flash_tx = 0;
  bit reset_seen = 1'b0;  // the registers start at random values: wait for the reset

  always @(posedge dut.clk) begin
    cyc <= cyc + 1;
    if (dut.srst_n == 1'b0) begin
      reset_seen <= 1'b1;
    end
    else if (reset_seen) begin
      n_ferr     <= n_ferr + int'(dut.u_rx.ferr);
      n_valid    <= n_valid + int'(dut.u_rx.valid);
      n_oflow    <= n_oflow + int'(dut.u_fifo.oflow);
      n_full     <= n_full + int'(dut.u_fifo.full);
      n_flash_rx <= n_flash_rx + int'(led_n[0] == 1'b0);
      n_flash_tx <= n_flash_tx + int'(led_n[1] == 1'b0);
    end
  end

  //--------------------------------------
  // The checker on uart_tx: every clock, every bit
  //--------------------------------------
  logic [7:0] got[1024];  // the bytes that came back
  int got_t[1024];  // and the clock each one's start bit began
  int n_got = 0;
  int n_frames = 0;
  int n_b2b = 0;  // frames that began right after the one before: no gap
  int fd_term = 0;

  initial begin : tx_checker
    int start;
    int last_start;
    logic [9:0] bits;
    last_start = -1;
    wait (reset_seen && (dut.srst_n == 1'b1));
    forever begin
      @(posedge dut.clk);
      if (uart_tx == 1'b0) begin  // a start bit: this clock is its first
        start = cyc;
        for (int b = 0; b < 10; b++) begin
          for (int c = 0; c < BIT_CLKS; c++) begin
            if (c == 0) begin
              bits[b] = uart_tx;
            end
            else if (uart_tx != bits[b]) begin
              check($sformatf("TX: an edge inside bit %0d, at clock %0d of %0d", b, c, BIT_CLKS),
                    int'(uart_tx), int'(bits[b]));
            end
            if ((b < 9) || (c < BIT_CLKS - 1)) begin
              @(posedge dut.clk);
            end
          end
        end
        check("TX: the start bit", int'(bits[0]), 0);
        check("TX: the stop bit", int'(bits[9]), 1);
        if (start - last_start == 10 * BIT_CLKS) begin
          n_b2b++;
        end
        last_start = start;
        n_frames++;
        got[n_got%1024] = bits[8:1];
        got_t[n_got%1024] = start;
        n_got++;
        if (fd_term != 0) begin
          $fwrite(fd_term, "%c", bits[8:1]);
        end
      end
    end
  end

  //--------------------------------------
  // The sender: the PC's UART, timed in ns
  //--------------------------------------
  logic [7:0] sent[1024];  // the bytes that must come back
  int n_sent = 0;
  int fd_trace = 0;  // the bit edges of a traced byte go here
  string trace_case = "";

  task automatic send_byte(logic [7:0] b, real err_pct, bit stop = 1'b1);
    realtime bit_t;
    logic [9:0] frame;
    bit_t  = BIT_T / (1.0 + err_pct / 100.0);  // faster: shorter bits
    frame  = {stop, b, 1'b0};
    for (int i = 0; i < 10; i++) begin
      uart_rx = frame[i];
      if (fd_trace != 0) begin
        $fwrite(fd_trace, "%s,edge,%0d,%0.3f,%0d\n", trace_case, i, $realtime / 1ns, frame[i]);
      end
      #(bit_t);
    end
    uart_rx = 1'b1;
    if (fd_trace != 0) begin
      $fwrite(fd_trace, "%s,edge,10,%0.3f,1\n", trace_case, $realtime / 1ns);
    end
  endtask

  // a byte that must come back; gap: idle time before it, in ns
  task automatic send_ok(logic [7:0] b, real err_pct, int gap_ns);
    #(gap_ns * 1ns);
    sent[n_sent%1024] = b;
    n_sent++;
    send_byte(b, err_pct);
  endtask

  task automatic send_line(string s, real err_pct, bit b2b);
    for (int i = 0; i < s.len(); i++) begin
      send_ok(s[i], err_pct, b2b ? 0 : rand_range(1, 3000));
    end
  endtask

  // wait until n_got reaches n_sent (or a time limit), then compare all
  int n_checked = 0;

  task automatic wait_echo(string what);
    int t;
    t = 0;
    while ((n_got < n_sent) && (t < 4000)) begin
      #(1us);
      t++;
    end
    #(2 * BIT_T);  // nothing more may come
    check($sformatf("%s: bytes back", what), n_got, n_sent);
    for (int i = n_checked; (i < n_sent) && (i < n_got); i++) begin
      check($sformatf("%s: byte %0d", what, i), int'(got[i%1024]), int'(sent[i%1024]));
    end
    n_checked = n_sent;
    n_got     = n_sent;  // a missing or extra byte fails only once
  endtask

  //--------------------------------------
  // The receiver's samples: for the pictures
  //--------------------------------------
  always @(posedge dut.clk) begin
    if ((fd_trace != 0) && dut.u_rx.sample) begin
      $fwrite(fd_trace, "%s,sample,%0d,%0.3f,%0d\n", trace_case, dut.u_rx.state,
              $realtime / 1ns, dut.u_rx.rx_sync);
    end
  end

  // a traced byte: alone on the line
  task automatic trace_byte(string name, logic [7:0] b, real err_pct, bit must_pass);
    #(3 * BIT_T);
    trace_case = name;
    if (TRACE) begin
      fd_trace = $fopen("trace.csv", "a");
    end
    if (must_pass) begin
      send_ok(b, err_pct, rand_range(1, 1000));
    end
    else begin
      send_byte(b, err_pct);
    end
    #(BIT_T);
    if (fd_trace != 0) begin
      $fclose(fd_trace);
      fd_trace = 0;
    end
  endtask

  //--------------------------------------
  // The buttons: a clean press
  //--------------------------------------
  task automatic press(int b);
    btn[b] = 1'b1;
    #(10 * TICK_CLKS * 10ns);
    btn[b] = 1'b0;
    #(10 * TICK_CLKS * 10ns);
  endtask

  //--------------------------------------
  // fifo.csv: the FIFO's fill, at each change
  //--------------------------------------
  int fd_fifo = 0;
  int fill_prev = -1;

  always @(posedge dut.clk) begin
    int fill;
    fill = int'(dut.u_fifo.wp - dut.u_fifo.rp);
    if ((fd_fifo != 0) && ((fill != fill_prev) || dut.u_fifo.oflow)) begin
      $fwrite(fd_fifo, "%0.3f,%0d,%0d,%0d\n", $realtime / 1ns, fill, dut.u_fifo.oflow,
              dut.paused);
      fill_prev = fill;
    end
  end

  //--------------------------------------
  // Test 7, the stream: Ctrl-B, burst, gap; at least n_pkt packets; Ctrl-C.
  // Checks every byte and every frame's start, to the clock
  //--------------------------------------
  int fd_stream = 0;

  task automatic stream_test(logic [7:0] burst, logic [7:0] gap, int n_pkt);
    int g0;
    int n;
    int t;
    int b;  // packets a burst
    int want;
    logic [31:0] seq;
    logic [7:0] sum;
    logic [7:0] k_want;
    realtime quiet;
    g0 = n_got;
    b  = (burst == 8'd0) ? 256 : int'(burst);
    #(3 * BIT_T);
    send_byte(CMD_STREAM, 0.0);
    send_byte(burst, 0.0);
    send_byte(gap, 0.0);
    t = 0;
    while ((n_got - g0 < 8 * n_pkt) && (t < 100_000)) begin
      #(1us);
      t++;
    end
    send_byte(CMD_STOP, 0.0);
    quiet = real'(8 * int'(gap) + 20) * 10.0 * BIT_T;  // the last packet, and quiet after it
    #(quiet);
    n = n_got - g0;
    check($sformatf("stream B=%0d G=%0d: packets", burst, gap), int'(n >= 8 * n_pkt), 1);
    check("stream: whole packets only", n % 8, 0);
    check("stream: off after Ctrl-C", int'(dut.u_stream.active), 0);
    sum = '0;
    for (int i = 0; i < n; i++) begin
      logic [7:0] g;
      int k;
      g   = got[(g0+i)%1024];
      k   = i % 8;
      seq = 32'(i / 8);
      sum = (k == 0) ? g : sum + g;
      if (k < 4) begin
        k_want = seq[8*k+:8];
      end
      else begin
        k_want = (k == 4) ? 8'h55 : (k == 5) ? 8'hAA : (k == 6) ? 8'hFF : g;
      end
      check($sformatf("stream: packet %0d byte %0d", i / 8, k), int'(g), int'(k_want));
      if (k == 7) begin
        check($sformatf("stream: packet %0d sum", i / 8), int'(sum), 0);
      end
      if (fd_stream != 0) begin
        $fwrite(fd_stream, "%02x\n", g);
      end
      // the frame's start: right after the one before, or after the gap
      if (i > 0) begin
        want = ((k == 0) && ((i / 8) % b == 0) && (gap != 8'd0)) ?
            (8 * int'(gap) + 1) * 10 * BIT_CLKS : 10 * BIT_CLKS;
        check($sformatf("stream: clocks from frame %0d to %0d", i - 1, i),
              got_t[(g0+i)%1024] - got_t[(g0+i-1)%1024], want);
      end
    end
    $display("stream B=%0d G=%0d: %0d packets back, every byte and start checked", burst, gap,
             n / 8);
    n_got = g0;  // forget it: the echo goes on
  endtask

  //--------------------------------------
  // The test
  //--------------------------------------
  initial begin
    int ferr0;
    int valid0;
    int oflow0;
    int got0;
    rng = unsigned'(SEED) * 32'd2654435761 + 1;
    wait (reset_seen && (dut.srst_n == 1'b1));
    #(20us);
    if (TRACE) begin
      fd_term = $fopen("term.txt", "w");
      fd_trace = $fopen("trace.csv", "w");
      $fwrite(fd_trace, "case,kind,index,ns,value\n");
      $fclose(fd_trace);
      fd_trace = 0;
    end

    // 1. hello
    send_line("Hello Chili.CHIPS makers!\r\n", 0.0, 1'b0);
    send_line("What are you building for TangNano20K today?!\r\n", 0.0, 1'b1);
    wait_echo("hello");
    if (fd_term != 0) begin
      $fclose(fd_term);
      fd_term = 0;
    end

    // 2. baud error: both ways
    send_line("slow by 4 %\r\n", -4.0, 1'b1);
    send_line("slow by 2 %\r\n", -2.0, 1'b0);
    send_line("fast by 2 %\r\n", 2.0, 1'b0);
    send_line("fast by 4 %\r\n", 4.0, 1'b1);
    wait_echo("baud error +-4 %");
    for (int i = 0; i < 48; i++) begin
      int b;
      b = rand_range(0, 253);  // any byte but 0x02, 0x03: the stream's commands
      send_ok(8'((b < 2) ? b : b + 2), real'(rand_range(-400, 400)) / 100.0,
              (i % 3 == 0) ? 0 : rand_range(1, 5000));
    end
    wait_echo("random bytes, random error");

    // the pictures: one byte at 115200; 'U' at four speeds
    trace_byte("frame", "K", 0.0, 1'b1);
    trace_byte("0 %", "U", 0.0, 1'b1);
    trace_byte("+4 %", "U", 4.0, 1'b1);
    trace_byte("-4 %", "U", -4.0, 1'b1);
    wait_echo("traced bytes");

    // 3. too fast: the break shows
    ferr0 = n_ferr;
    got0  = n_got;
    trace_byte("+7 %", "U", 7.0, 1'b0);
    #(12 * BIT_T);  // its echo, if any, is a whole frame
    if ((n_got == got0 + 1) && (got[got0%1024] == "U") && (n_ferr == ferr0)) begin
      check("+7 %: 'U' must not come back right", 1, 0);
    end
    $display("+7 %%: 'U' came back as %0s, %0d framing error(s)",
             (n_got == got0) ? "nothing" : $sformatf("0x%02h", got[got0%1024]), n_ferr - ferr0);
    n_got     = got0;  // forget it
    n_checked = n_sent;

    // 4. framing errors: LED4; S1 clears it
    ferr0  = n_ferr;
    valid0 = n_valid;
    #(3 * BIT_T);
    send_byte("X", 0.0, 1'b0);  // stop bit 0
    #(2 * BIT_T);
    uart_rx = 1'b0;  // a break: low for 30 bits
    #(30 * BIT_T);
    uart_rx = 1'b1;
    #(3 * BIT_T);
    check("framing errors", n_ferr - ferr0, 2);
    check("bytes with a framing error", n_valid - valid0, 0);
    check("LED4 (framing error) lit", int'(led_n[4]), 0);
    press(0);
    check("LED4 after S1", int'(led_n[4]), 1);
    send_line("ok again\r\n", 0.0, 1'b0);
    wait_echo("after the framing errors");

    // 5. a glitch
    ferr0  = n_ferr;
    valid0 = n_valid;
    uart_rx = 1'b0;
    #(100ns);
    uart_rx = 1'b1;
    #(3 * BIT_T);
    check("glitch: framing errors", n_ferr - ferr0, 0);
    check("glitch: bytes", n_valid - valid0, 0);

    // 6. the FIFO: pause, overfill, go on
    if (TRACE) begin
      fd_fifo = $fopen("fifo.csv", "w");
      $fwrite(fd_fifo, "ns,fill,oflow,paused\n");
    end
    oflow0 = n_oflow;
    press(1);
    check("LED2 (paused)", int'(led_n[2]), 0);
    check("the FIFO empty", int'(dut.u_fifo.empty), 1);
    got0 = n_got;
    for (int i = 0; i < FIFO_DEPTH + 4; i++) begin
      logic [7:0] b;
      b = 8'("a" + i);
      if (i < FIFO_DEPTH) begin
        send_ok(b, 0.0, rand_range(0, 2000));
      end
      else begin
        #(rand_range(0, 2000) * 1ns);
        send_byte(b, 0.0);  // lost: the FIFO is full
      end
    end
    #(2 * BIT_T);
    check("paused: bytes back", n_got - got0, 0);
    check("the FIFO full", int'(dut.u_fifo.full), 1);
    check("LED3 (FIFO full)", int'(led_n[3]), 0);
    check("bytes lost", n_oflow - oflow0, 4);
    check("LED5 (a byte lost)", int'(led_n[5]), 0);
    n_b2b = 0;
    press(1);
    wait_echo("the FIFO, after the pause");
    check("back-to-back frames from the full FIFO", n_b2b, FIFO_DEPTH - 1);
    check("the FIFO empty again", int'(dut.u_fifo.empty), 1);
    check("LED3 off", int'(led_n[3]), 1);
    check("LED2 off", int'(led_n[2]), 1);
    press(0);
    check("LED5 after S1", int'(led_n[5]), 1);
    #(10us);
    if (fd_fifo != 0) begin
      $fclose(fd_fifo);
      fd_fifo = 0;
    end

    // 7. the stream (the bonus): bursts of 3 with gaps of 2 packets, then
    // back to back (burst 0: 256); the echo after it
    if (TRACE) begin
      fd_stream = $fopen("stream.hex", "w");
    end
    stream_test(8'd3, 8'd2, 12);
    if (fd_stream != 0) begin
      $fclose(fd_stream);
      fd_stream = 0;
    end
    stream_test(8'd0, 8'd0, 8);
    send_line("echo again\r\n", 0.0, 1'b1);
    wait_echo("the echo after the stream");
    finish();
  end

  task automatic finish();
    check("LED0 flashed (a byte in)", int'(n_flash_rx > 0), 1);
    check("LED1 flashed (a byte out)", int'(n_flash_tx > 0), 1);
    check("the FIFO was full for a while", int'(n_full > 0), 1);
    $display("UART_BAUD=%0d, BIT_CLKS=%0d: %0d bytes sent, %0d frames back, every bit checked;",
             UART_BAUD, BIT_CLKS, n_sent, n_frames);
    $display("  %0d framing errors, %0d bytes lost to the full FIFO", n_ferr, n_oflow);
    if (errors == 0) begin
      $display("PASS");
    end
    else begin
      $display("FAIL: %0d error(s)", errors);
    end
    $finish;
  endtask

  //--------------------------------------
  // Waves, a time limit
  //--------------------------------------
  initial begin
    if (WAVES) begin
      $dumpfile("tb_lab_7.fst");
      $dumpvars(0, tb_lab_7);
    end
  end

  initial begin
    #(200ms);
    $display("FAIL: time limit; %0d bytes sent, %0d back, %0d errors", n_sent, n_got, errors);
    $finish;
  end

endmodule : tb_lab_7

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 7: UART
// -----------------------------------------------------------------------------
