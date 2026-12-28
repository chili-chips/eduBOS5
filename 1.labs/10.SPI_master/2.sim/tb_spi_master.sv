// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// spi_master alone, in all 4 SPI modes, MSB and LSB first: 8 copies side
// by side, each with its own slave. Each copy sends commands at div = 1,
// 2 and 5: one of 6 bytes, then one of 1 byte, each framed by CS_n.
//
// The slave (spi_slave_check) knows the SPI rules, not spi_master's
// insides. It times every SCK edge in ns and checks:
//   - SCK idle at CPOL when CS_n falls and when it rises
//   - every half SCK period (div + 1) clocks long, inside a byte
//   - exactly 16 SCK edges a byte
//   - MOSI steady for at least half an SCK period before and after each
//     sampling edge (CPHA 0: the first edge of a bit; CPHA 1: the second)
//   - MOSI's bits: the byte it read is the byte the bench sent
// It answers on MISO, a random byte each, a little after its shifting edge
// (T_V, as a real slave's clock-to-out). The bench checks that rx_data is
// that byte when busy falls.
//
// TRACE=1: modes.csv, the pins of mode 0 to 3 (MSB first) at div = 1 for
// the byte a5, for the drawing of the four modes.
//==========================================================================

module spi_slave_check #(
    parameter bit      CPOL      = 1'b0,
    parameter bit      CPHA      = 1'b0,
    parameter bit      LSB_FIRST = 1'b0,
    parameter realtime T_CLK     = 9.259ns,
    parameter realtime T_V       = 4ns,      // MISO valid this long after the shifting edge
    parameter int      SEED      = 1
) (
    input  logic arst_n,  // the checks start when the master is out of reset
    input  logic sck,
    input  logic cs_n,
    input  logic mosi,
    output logic miso,
    input  int   div     // the master's div, for the timing checks
);
  int errors = 0;
  int n_bytes = 0;

  logic [7:0] mosi_want[$];  // the bytes the master must send, oldest first
  logic [7:0] miso_sent[$];  // the bytes this slave sent, oldest first

  logic [7:0] rx_sh = '0;  // MOSI's bits so far
  int n_in = 0;  // bits read in this byte
  logic [7:0] out_byte = '0;  // the byte going out on MISO
  int n_out = 8;  // its bits sent; 8: take a new byte at the next shift
  int n_edges = 0;  // SCK edges since CS_n fell
  realtime t_edge = 0;  // the last SCK edge
  realtime t_mosi = 0;  // the last MOSI change
  realtime t_sample = -1us;  // the last sampling edge
  int unsigned rng = 1;

  initial begin
    rng  = 32'h1234_5678 ^ unsigned'(SEED * 7919 + {CPOL, CPHA, LSB_FIRST});
    miso = 1'b1;
  end

  function automatic logic [7:0] next_rand();
    rng = rng ^ (rng << 13);
    rng = rng ^ (rng >> 17);
    rng = rng ^ (rng << 5);
    return rng[7:0];
  endfunction

  task automatic fail(input string what);
    errors++;
    if (errors <= 10) begin
      $display("ERROR %t mode %0d%s: %s", $realtime, {CPOL, CPHA}, LSB_FIRST ? " LSB" : "", what);
    end
  endtask

  // the next bit onto MISO, T_V after the shifting edge
  task automatic shift_miso();
    if (n_out == 8) begin
      out_byte = next_rand();
      n_out    = 0;
    end
    miso <= #(T_V) (LSB_FIRST ? out_byte[n_out] : out_byte[7-n_out]);
    n_out++;
  endtask

  task automatic sample_mosi();
    realtime half;
    half = (div + 1) * T_CLK;
    if ($realtime - t_mosi < half - 0.1ns) begin
      fail($sformatf("MOSI changed %0.2f ns before the sampling edge, want >= %0.2f",
                     ($realtime - t_mosi) / 1ns, half / 1ns));
    end
    t_sample = $realtime;
    rx_sh    = LSB_FIRST ? {mosi, rx_sh[7:1]} : {rx_sh[6:0], mosi};
    if (++n_in == 8) begin
      n_in = 0;
      n_bytes++;
      if (mosi_want.size() == 0) begin
        fail($sformatf("a byte %02h on MOSI, none was sent", rx_sh));
      end
      else if (rx_sh !== mosi_want[0]) begin
        fail($sformatf("MOSI byte %02h, want %02h", rx_sh, mosi_want[0]));
      end
      if (mosi_want.size() != 0) begin
        void'(mosi_want.pop_front());
      end
      miso_sent.push_back(out_byte);
    end
  endtask

  always @(negedge cs_n) begin
    if (sck !== CPOL) begin
      fail($sformatf("SCK %b when CS_n falls, want CPOL %b", sck, CPOL));
    end
    n_edges = 0;
    n_in    = 0;
    n_out   = 8;
    if (!CPHA) begin  // CPHA 0: the first bit is out before the first edge
      shift_miso();
    end
  end

  always @(posedge cs_n) begin
    if (sck !== CPOL) begin
      fail($sformatf("SCK %b when CS_n rises, want CPOL %b", sck, CPOL));
    end
    if (n_edges % 16 != 0) begin
      fail($sformatf("%0d SCK edges under CS_n: not 16 a byte", n_edges));
    end
    if (n_in != 0) begin
      fail($sformatf("CS_n rises after %0d bits of a byte", n_in));
    end
    miso <= #(T_V) 1'b1;  // let go: the pull-up
  end

  always @(mosi) begin
    if (!cs_n && ($realtime - t_sample < (div + 1) * T_CLK - 0.1ns)) begin
      fail($sformatf("MOSI changed %0.2f ns after the sampling edge, want >= %0.2f",
                     ($realtime - t_sample) / 1ns, (div + 1) * T_CLK / 1ns));
    end
    t_mosi = $realtime;
  end

  always @(sck) begin
    if (cs_n == 1'b0) begin
      // inside a byte, every half period is div + 1 clocks
      if ((n_edges % 16 != 0) &&
          (($realtime - t_edge > (div + 1) * T_CLK + 0.1ns) ||
           ($realtime - t_edge < (div + 1) * T_CLK - 0.1ns))) begin
        fail($sformatf("half an SCK period %0.2f ns, want %0.2f (div %0d)",
                       ($realtime - t_edge) / 1ns, (div + 1) * T_CLK / 1ns, div));
      end
      t_edge = $realtime;
      n_edges++;
      // the first edge of a bit leaves the idle level
      if ((sck != CPOL) ^ CPHA) begin  // CPHA 0: first edge; CPHA 1: second
        sample_mosi();
      end
      else begin  // the other edge: the next bit out (CPHA 0: after the last bit too)
        shift_miso();
      end
    end
    else if (arst_n) begin
      fail("SCK moved while CS_n is high");
    end
  end
endmodule : spi_slave_check

// one mode: spi_master, its slave, and the commands
module spi_mode_test #(
    parameter bit CPOL      = 1'b0,
    parameter bit CPHA      = 1'b0,
    parameter bit LSB_FIRST = 1'b0,
    parameter int SEED      = 1,
    parameter bit TRACE     = 1'b0
) (
    input  logic clk,
    input  logic arst_n,
    output int   errors,
    output logic done
);
  localparam realtime T_CLK = 9.259ns;

  logic [7:0] div = 8'd1;
  logic       cs = 1'b0;
  logic       start = 1'b0;
  logic [7:0] tx_data = '0;
  logic [7:0] rx_data;
  logic       busy;
  logic sck, mosi, cs_n, miso;
  int div_i;
  int bench_errors = 0;
  int unsigned rng = 1;
  int fd = 0;

  assign div_i  = int'(div);
  assign errors = bench_errors + u_slave.errors;

  spi_master #(
      .CPOL      (CPOL),
      .CPHA      (CPHA),
      .LSB_FIRST (LSB_FIRST)
  ) dut (
      .arst_n  (arst_n),
      .clk     (clk),
      .div     (div),
      .cs      (cs),
      .start   (start),
      .tx_data (tx_data),
      .rx_data (rx_data),
      .busy    (busy),
      .sck     (sck),
      .mosi    (mosi),
      .cs_n    (cs_n),
      .miso    (miso)
  );

  spi_slave_check #(
      .CPOL      (CPOL),
      .CPHA      (CPHA),
      .LSB_FIRST (LSB_FIRST),
      .T_CLK     (T_CLK),
      .SEED      (SEED)
  ) u_slave (
      .arst_n (arst_n),
      .sck  (sck),
      .cs_n (cs_n),
      .mosi (mosi),
      .miso (miso),
      .div  (div_i)
  );

  function automatic logic [7:0] next_rand();
    rng = rng ^ (rng << 13);
    rng = rng ^ (rng >> 17);
    rng = rng ^ (rng << 5);
    return rng[7:0];
  endfunction

  // one byte: start for a clock, wait for busy to fall, check rx_data
  task automatic xfer(input logic [7:0] b);
    tx_data <= b;
    u_slave.mosi_want.push_back(b);
    start <= 1'b1;
    @(posedge clk);
    start <= 1'b0;
    @(posedge clk);
    while (busy) begin
      @(posedge clk);
    end
    if (u_slave.miso_sent.size() == 0) begin
      bench_errors++;
      $display("ERROR %t mode %0d: busy fell, the slave saw no byte", $realtime, {CPOL, CPHA});
    end
    else begin
      if (rx_data !== u_slave.miso_sent[0]) begin
        bench_errors++;
        $display("ERROR %t mode %0d%s: rx_data %02h, the slave sent %02h", $realtime,
                 {CPOL, CPHA}, LSB_FIRST ? " LSB" : "", rx_data, u_slave.miso_sent[0]);
      end
      void'(u_slave.miso_sent.pop_front());
    end
  endtask

  task automatic command(input int n, input logic [7:0] first);
    cs <= 1'b1;
    repeat (3) @(posedge clk);
    for (int i = 0; i < n; i++) begin
      xfer(i == 0 ? first : next_rand());
    end
    repeat (2) @(posedge clk);
    cs <= 1'b0;
    repeat (6) @(posedge clk);
  endtask

  // the pins, while TRACE writes them
  always @(sck or mosi or miso or cs_n) begin
    if (fd != 0) begin
      $fwrite(fd, "%0d,%0.3f,%b,%b,%b,%b\n", {CPOL, CPHA}, $realtime / 1ns, cs_n, sck, mosi, miso);
    end
  end

  initial begin
    done = 1'b0;
    rng  = 32'h9e37_79b9 ^ unsigned'(SEED);
    @(posedge arst_n);
    repeat (4) @(posedge clk);
    if (TRACE && !LSB_FIRST) begin  // the byte a5 at div 1, for the drawing
      fd = $fopen($sformatf("mode%0d.csv", {CPOL, CPHA}), "w");
      command(1, 8'ha5);
      $fclose(fd);
      fd = 0;
    end
    for (int d = 0; d < 3; d++) begin
      div <= (d == 0) ? 8'd1 : (d == 1) ? 8'd2 : 8'd5;
      @(posedge clk);
      command(6, next_rand());
      command(1, next_rand());
    end
    done = 1'b1;
  end
endmodule : spi_mode_test

module tb_spi_master #(
    parameter int SEED  = 1,
    parameter bit TRACE = 1'b0
);
  logic clk = 1'b0;
  logic arst_n = 1'b0;
  int   errors[8];
  logic done[8];

  initial begin
    forever begin
      #4.6295ns clk = ~clk;  // 108 MHz
    end
  end

  initial begin
    #50ns arst_n = 1'b1;
  end

  // mode = {CPOL, CPHA}; m[2]: LSB first
  for (genvar m = 0; m < 8; m++) begin : g_mode
    spi_mode_test #(
        .CPOL      (m[1]),
        .CPHA      (m[0]),
        .LSB_FIRST (m[2]),
        .SEED      (SEED + m),
        .TRACE     (TRACE)
    ) u_test (
        .clk    (clk),
        .arst_n (arst_n),
        .errors (errors[m]),
        .done   (done[m])
    );
  end

  initial begin
    int total, n_bytes;
    wait (done[0] && done[1] && done[2] && done[3] && done[4] && done[5] && done[6] && done[7]);
    #100ns;
    total   = 0;
    n_bytes = 0;
    for (int m = 0; m < 8; m++) begin
      total += errors[m];
    end
    n_bytes = g_mode[0].u_test.u_slave.n_bytes + g_mode[1].u_test.u_slave.n_bytes +
        g_mode[2].u_test.u_slave.n_bytes + g_mode[3].u_test.u_slave.n_bytes +
        g_mode[4].u_test.u_slave.n_bytes + g_mode[5].u_test.u_slave.n_bytes +
        g_mode[6].u_test.u_slave.n_bytes + g_mode[7].u_test.u_slave.n_bytes;
    $display("tb_spi_master: 4 modes x MSB/LSB first, div 1, 2, 5: %0d bytes, %0d errors", n_bytes,
             total);
    $display("%s: tb_spi_master", (total == 0 && n_bytes >= 8 * 21) ? "PASS" : "FAIL");
    $finish;
  end

  initial begin
    #1ms;
    $display("FAIL: tb_spi_master, timeout");
    $finish;
  end
endmodule : tb_spi_master

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 10: SPI master
// -----------------------------------------------------------------------------
