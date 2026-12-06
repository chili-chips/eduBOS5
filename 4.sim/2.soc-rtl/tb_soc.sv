// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// The eduSOC bench: the whole SoC (eduSOC_top) runs the firmware of
// 5.build/sw (its image: 5.build/sw_build/imem.INIT.vh), with models of
// the Gowin PLL and buffers and of the SDRAM (4.sim/0.models). The bench is
// the PC on the other end of the UART and the finger on the buttons:
//   1. it reads the console until the firmware's prompt, and checks the
//      lines before it: the hello, "CSR: pass", "SDRAM: pass"
//   2. it types a line, which must come back (the echo)
//   3. it presses S1, and "[S1]" must come
//   4. it is the UART bus master (uart.sv): reads the CSR id, writes and
//      reads the scratch register and the SDRAM, reads the reserved video
//      page (the fabric's answer), each with its checksum; then writes the
//      last IMEM word (IMWR): the CPU restarts, and says hello again
// PASS or FAIL at the end; FAIL also when the time runs out (TIMEOUT).
//==========================================================================

module tb_soc #(
    parameter int TIMEOUT_US = 40000
);
  localparam realtime BIT = 1s / 115200;
  localparam string   ECHO = "eduSOC 123";

  logic        clk_27 = 1'b0;
  logic [ 1:0] btn = '0;
  logic [ 1:0] led_n;
  logic        uart_rx = 1'b1;  // to the FPGA
  logic        uart_tx;  // from the FPGA

  logic        sdram_clk, sdram_cke, sdram_cs_n, sdram_ras_n, sdram_cas_n, sdram_wen_n;
  logic [ 1:0] sdram_ba;
  logic [10:0] sdram_addr;
  logic [ 3:0] sdram_dqm;
  wire  [31:0] sdram_dq;

  always #18.518ns clk_27 = ~clk_27;

  eduSOC_top #(
      .KEY_SAMPLE_US (2)  // the bench's button is clean: debounce in 6 us
  ) dut (
      .clk_27        (clk_27),
      .btn           (btn),
      .led_n         (led_n),
      .uart_rx       (uart_rx),
      .uart_tx       (uart_tx),
      .O_sdram_clk   (sdram_clk),
      .O_sdram_cke   (sdram_cke),
      .O_sdram_cs_n  (sdram_cs_n),
      .O_sdram_ras_n (sdram_ras_n),
      .O_sdram_cas_n (sdram_cas_n),
      .O_sdram_wen_n (sdram_wen_n),
      .O_sdram_ba    (sdram_ba),
      .O_sdram_addr  (sdram_addr),
      .O_sdram_dqm   (sdram_dqm),
      .IO_sdram_dq   (sdram_dq)
  );

  sdram_model u_sdram (
      .clk   (sdram_clk),
      .cke   (sdram_cke),
      .cs_n  (sdram_cs_n),
      .ras_n (sdram_ras_n),
      .cas_n (sdram_cas_n),
      .we_n  (sdram_wen_n),
      .ba    (sdram_ba),
      .addr  (sdram_addr),
      .dqm   (sdram_dqm),
      .dq    (sdram_dq)
  );

  //--------------------------------------------------------
  // the console: what the FPGA sends, line by line
  //--------------------------------------------------------
  string line = "", text = "";
  byte   rx_q   [$];  // every byte, for the bus master's answers
  int    n_lines = 0;

  initial begin
    forever begin
      logic [7:0] c;
      @(negedge uart_tx);
      #(BIT * 1.5);
      for (int i = 0; i < 8; i++) begin
        c[i] = uart_tx;
        #(BIT);
      end
      if (uart_tx !== 1'b1) begin
        $display("%t FAIL: no stop bit", $realtime);
      end
      text = {text, string'(c)};
      rx_q.push_back(c);
      if (c == 8'h0a) begin
        $display("%t UART| %s", $realtime, line);
        n_lines++;
        line = "";
      end
      else if (c != 8'h0d) begin
        line = {line, string'(c)};
      end
    end
  end

  task automatic send(input byte c);
    uart_rx = 1'b0;
    #(BIT);
    for (int i = 0; i < 8; i++) begin
      uart_rx = c[i];
      #(BIT);
    end
    uart_rx = 1'b1;
    #(BIT);
  endtask

  function automatic bit has(input string s, input string what);
    for (int i = 0; i + what.len() <= s.len(); i++) begin
      if (s.substr(i, i + what.len() - 1) == what) begin
        return 1'b1;
      end
    end
    return 1'b0;
  endfunction

  //--------------------------------------------------------
  // the UART bus master: BUSR, BUSW (in a session: SOP ... EOP)
  //--------------------------------------------------------
  localparam byte C_SOP = 8'h12, C_EOP = 8'h14, C_BUSW = 8'h0E, C_BUSR = 8'h0F, C_IMWR = 8'h1A;

  task automatic answer(input int n, output byte b[]);
    fork
      wait (rx_q.size() >= n);
      #(BIT * 10 * (n + 5));
    join_any
    disable fork;
    b = new[n];
    foreach (b[i]) begin
      b[i] = (rx_q.size() > 0) ? rx_q.pop_front() : 8'h00;
    end
  endtask

  task automatic bus_read(input logic [31:0] addr, output logic [31:0] data, output bit ok);
    byte b[];
    logic [7:0] sum;
    rx_q.delete();
    send(C_BUSR);
    sum = 0;
    for (int i = 0; i < 4; i++) begin
      send(addr[i*8+:8]);
      sum += addr[i*8+:8];
    end
    answer(5, b);
    for (int i = 0; i < 4; i++) begin
      data[i*8+:8] = b[i];
      sum += b[i];
    end
    ok = (b[4] == sum);
  endtask

  task automatic bus_write(input logic [31:0] addr, input logic [31:0] data, output bit ok);
    byte b[];
    logic [7:0] sum;
    rx_q.delete();
    send(C_BUSW);
    sum = 8'h0F;
    for (int i = 0; i < 4; i++) begin
      send(addr[i*8+:8]);
      sum += addr[i*8+:8];
    end
    for (int i = 0; i < 4; i++) begin
      send(data[i*8+:8]);
      sum += data[i*8+:8];
    end
    send(8'h0F);  // all four bytes
    answer(1, b);
    ok = (b[0] == sum);
  endtask

  //--------------------------------------------------------
  // the test
  //--------------------------------------------------------
  int fails = 0;

  task automatic check(input bit ok, input string what);
    $display("%t %s: %s", $realtime, ok ? "ok  " : "FAIL", what);
    if (!ok) begin
      fails++;
    end
  endtask

  initial begin
    wait (has(text, {"echoes.", 8'h0d, 8'h0a}));
    $asserton;
    check(has(text, "eduSOC: hello from eduBOS5"), "hello");
    check(has(text, "id 65534f43, version 0.1.0, 108 MHz"), "id, version, clock");
    check(has(text, "CSR: pass"), "CSR scratch register");
    check(has(text, "SDRAM: pass"), "SDRAM");

    text = "";
    for (int i = 0; i < ECHO.len(); i++) begin
      send(ECHO[i]);
    end
    #(BIT * 30);
    check(text == ECHO, $sformatf("echo: \"%s\"", text));

    text = "";
    btn[0] = 1'b1;
    #50us;
    btn[0] = 1'b0;
    #(BIT * 50);
    check(text == "[S1]", $sformatf("button S1: \"%s\"", text));
    check(led_n[0] !== 1'bx && led_n[1] === 1'b1, "LEDs driven, LED1 off with S1 up");

    begin
      logic [31:0] d;
      bit ok;
      send(C_SOP);
      bus_read(32'h2000_0000, d, ok);
      check(ok && d == 32'h6553_4F43, $sformatf("UART bus: read csr.sys.id = %08h", d));
      bus_write(32'h2000_000C, 32'h1234_5678, ok);
      check(ok, "UART bus: write csr.sys.scratch");
      bus_read(32'h2000_000C, d, ok);
      check(ok && d == 32'h1234_5678, $sformatf("UART bus: read csr.sys.scratch = %08h", d));
      bus_write(32'h4000_1000, 32'hCAFE_F00D, ok);
      check(ok, "UART bus: write SDRAM");
      bus_read(32'h4000_1000, d, ok);
      check(ok && d == 32'hCAFE_F00D, $sformatf("UART bus: read SDRAM = %08h", d));
      bus_read(32'h3000_0000, d, ok);
      check(ok && d == 32'hDEAD_BEEF, $sformatf("UART bus: read the video page = %08h", d));
      bus_read(32'h2000_0F00, d, ok);
      check(ok && d == 32'h0, $sformatf("UART bus: read a free CSR page = %08h", d));

      // IMWR: the last word of IMEM (no code there); the CPU restarts
      begin
        byte b[];
        logic [15:0] a = 16'h3FFC;
        logic [31:0] w = 32'h0000_0013;  // nop
        logic [ 7:0] sum = a[7:0] + a[15:8] + w[7:0] + w[15:8] + w[23:16] + w[31:24];
        rx_q.delete();
        send(C_IMWR);
        send(a[7:0]);
        send(a[15:8]);
        for (int i = 0; i < 4; i++) begin
          send(w[i*8+:8]);
        end
        answer(1, b);
        check(b[0] == sum, "UART bus: IMWR, its checksum");
      end
      send(C_EOP);
      text = "";
      fork
        wait (has(text, "SDRAM: pass"));
        #10ms;
      join_any
      disable fork;
      check(has(text, "eduSOC: hello from eduBOS5") && has(text, "SDRAM: pass"),
            "the CPU restarted after IMWR");
    end

    $display("%s: tb_soc, %0d check(s) failed", fails == 0 ? "PASS" : "FAIL", fails);
    $finish;
  end

  initial begin
    #(TIMEOUT_US * 1us);
    $display("FAIL: tb_soc, timeout after %0d us; the console so far:\n%s", TIMEOUT_US, text);
    $finish;
  end

endmodule : tb_soc

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
