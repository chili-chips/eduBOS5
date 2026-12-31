// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 19, part 12, bench: the chip alone, against Nuked-OPL3 itself.
// Part 7's tb_opl3_chip, with the byte-serial chip's frame: random
// register writes over the host bus into opl3, and into a second Nuked
// chip in opl3_ref.cpp. Each sample both make one, and all four outputs
// must match, and all 36 operators.
//   - a frame of 2176 clocks, as at 108 MHz: the sweep ends at 1930
//   - busy first: a write every sample, then one in 8 samples; now and
//     then a burst of 4
//   - every operator register, A0, B0, C0 (all four outputs), BD, 104,
//     and now and then 105 (OPL2 mode) and 08 (NTS)
//   - the lags: a write goes into the next frame's sweep, and out at the
//     frame after, a sample later than part 7. Nuked's B, D of sample k
//     are the RTL's k + 1; its A, C of k the RTL's k; its operators of k
//     the RTL's sweep before sample k + 1
//==========================================================================

module tb_opl3b_chip
  import opl3_regs_pkg::*;
#(
    parameter int N = 100000  // samples
);

  import "DPI-C" function void ref_env_open();
  import "DPI-C" function void ref_env_write(input int reg9, input int data);
  import "DPI-C" function void ref_env_sample();
  import "DPI-C" function int ref_env_buf(input int i);
  import "DPI-C" function int ref_op_out(input int slot);

  localparam int SAMPLE_CLKS = 2176;

  logic clk = 1'b0;
  logic ic_n = 1'b1;  // low at 1 ns: the reset needs an edge

  initial begin
    forever begin
      #4.63ns clk = ~clk;  // 108 MHz
    end
  end

  //--------------------------------------
  // The chip
  //--------------------------------------
  logic       cs_n = 1'b1;
  logic       wr_n = 1'b1;
  host_addr_t address = '0;
  logic [7:0] din = '0;
  logic       valid;
  opl3_out_t  out;

  opl3 #(
      .SAMPLE_CLKS (SAMPLE_CLKS)
  ) dut (
      .clk          (clk),
      .ic_n         (ic_n),
      .cs_n         (cs_n),
      .wr_n         (wr_n),
      .address      (address),
      .din          (din),
      .dout         (),
      .irq_n        (),
      .sample_valid (valid),
      .sample       (out),
      .led          ()
  );

  //--------------------------------------
  // The bus: the register's number, then its data
  //--------------------------------------
  task automatic bus_cycle(input logic a0, input logic bank, input logic [7:0] v);
    @(negedge clk);
    address = '{bank: bank, is_data: a0};
    din     = v;
    cs_n    = 1'b0;
    wr_n    = 1'b0;
    @(negedge clk);
    cs_n = 1'b1;
    wr_n = 1'b1;
  endtask

  task automatic write(input int reg9, input int data);
    bus_cycle(1'b0, reg9[8], reg9[7:0]);
    bus_cycle(1'b1, reg9[8], 8'(data));
    ref_env_write(reg9, data);
  endtask

  // a slot's register offset: 0..5, 8..13, 16..21
  function automatic int slot_reg(input int s);
    return s + 2 * (s / 6);
  endfunction

  task automatic random_write();
    int b, r, o;
    b = $urandom % BANKS;
    r = $urandom % 64;
    o = slot_reg($urandom % OPERATORS);
    unique case (r / 4)
      0:       write(b << 8 | 8'h20 + o, $urandom % 256);
      1:       write(b << 8 | 8'h40 + o, $urandom % 256 & 8'hdf);  // TL 0..31
      2:       write(b << 8 | 8'h60 + o, $urandom % 256 | 8'h80);  // AR 8..15
      3:       write(b << 8 | 8'h80 + o, $urandom % 256);
      4, 5:    write(b << 8 | 8'he0 + o, $urandom % 8);
      6, 7:    write(b << 8 | 8'ha0 + $urandom % CHANNELS, $urandom % 256);
      8, 9:    write(b << 8 | 8'hb0 + $urandom % CHANNELS, $urandom % 64);
      10, 11:  write(b << 8 | 8'hc0 + $urandom % CHANNELS, $urandom % 256);
      12:      write(9'h0bd, $urandom % 256);  // depths, rhythm, the drums
      13:      write(9'h104, $urandom % 64);  // 4-op pairs
      14: begin
        if (r == 56) begin
          write(9'h105, $urandom % 2);  // OPL2 or OPL3 mode
        end
        else if (r == 57) begin
          write(9'h008, $urandom % 256 & 8'h40);  // NTS
        end
        else begin
          write(b << 8 | 8'h40 + o, $urandom % 256 & 8'hdf);
        end
      end
      default: write(b << 8 | 8'hb0 + $urandom % CHANNELS, $urandom % 64);
    endcase
  endtask

  //--------------------------------------
  // The test
  //--------------------------------------
  int errors = 0;
  int checks = 0;
  int loud[OUTS];  // samples not 0, each output
  int n_ryt = 0;  // samples in rhythm mode
  int n_pair = 0;  // with a 4-op pair
  int n_opl2 = 0;  // in OPL2 mode
  int op_out[SLOTS];  // the RTL's operators, this sweep
  int ref_ops[SLOTS];  // Nuked's, a sample ago
  int ref_bd[2];  // Nuked's B and D, a sample ago
  int op_errors = 0;
  int op_checks = 0;

  // each operator's output as the sweep makes it
  always @(posedge clk) begin : _ops
    if (dut.u_core.tap_en === 1'b1) begin
      op_out[int'(dut.u_core.tap_slot)] = int'(dut.u_core.tap_out);
    end
  end : _ops

  task automatic check(input int s, input out_e o, input int rtl, input int want);
    checks++;
    if (rtl != want) begin
      errors++;
      if (errors <= 10) begin
        $display("ERROR: sample %0d, output %s: %0d, want %0d", s, o.name(), rtl, want);
      end
    end
    loud[o] += int'(want != 0);
  endtask

  initial begin : tests
    for (int i = 0; i < OUTS; i++) begin
      loud[i] = 0;
    end
    ref_env_open();
    #1ns ic_n = 1'b0;
    repeat (4) @(negedge clk);
    ic_n = 1'b1;
    repeat (70) @(negedge clk);
    write(9'h105, 1);  // OPL3 mode: into the log, then the first frame

    for (int s = 0; s < N; s++) begin
      @(posedge clk iff valid);
      // Nuked's sample s
      ref_env_sample();
      if (s > 0) begin
        for (int k = 0; k < SLOTS; k++) begin
          op_checks++;
          if (op_out[k] != ref_ops[k]) begin
            op_errors++;
            if (op_errors <= 10) begin
              $display("ERROR: sample %0d, slot %0d: out %0d, want %0d", s - 1, k, op_out[k],
                       ref_ops[k]);
            end
          end
        end
        check(s - 1, OUT_B, int'(out[OUT_B]), ref_bd[0]);
        check(s - 1, OUT_D, int'(out[OUT_D]), ref_bd[1]);
      end
      check(s, OUT_A, int'(out[OUT_A]), ref_env_buf(0));
      check(s, OUT_C, int'(out[OUT_C]), ref_env_buf(2));
      for (int k = 0; k < SLOTS; k++) begin
        ref_ops[k] = ref_op_out(k);
      end
      ref_bd[0] = ref_env_buf(1);
      ref_bd[1] = ref_env_buf(3);
      n_ryt += int'(dut.glb.bd.ryt);
      n_pair += int'(dut.glb.conn != '0);
      n_opl2 += int'(dut.glb.newm == 1'b0);
      // the writes, in this frame
      if ((s < N / 4) || ($urandom % 8 == 0)) begin
        repeat (($urandom % 16 == 0) ? 4 : 1) random_write();
      end
    end

    $display("tb_opl3b_chip: %0d samples, %0d checks, %0d errors; operators: %0d checks, %0d errors",
             N, checks, errors, op_checks, op_errors);
    $display("tb_opl3b_chip: samples not 0: A %0d, B %0d, C %0d, D %0d", loud[OUT_A],
             loud[OUT_B], loud[OUT_C], loud[OUT_D]);
    $display("tb_opl3b_chip: samples in rhythm mode %0d, with a 4-op pair %0d, in OPL2 mode %0d",
             n_ryt, n_pair, n_opl2);
    $display("%s: tb_opl3b_chip",
             (errors == 0 && op_errors == 0 && checks == 4 * N - 2) ? "PASS" : "FAIL");
    $finish;
  end

  // A hang: no sample for two frames, as a frame that never ends
  int idle = 0;  // clocks since the last sample
  int n_valid = 0;  // samples so far

  always @(posedge clk) begin : watchdog
    if ((ic_n !== 1'b1) || (valid === 1'b1)) begin
      n_valid += int'(valid === 1'b1);
      idle = 0;
    end
    else begin
      idle++;
      if (idle > 2 * SAMPLE_CLKS) begin
        $display("ERROR: timeout, no sample %0d in %0d clocks", n_valid, idle);
        $display("FAIL: tb_opl3b_chip");
        $finish;
      end
    end
  end : watchdog

endmodule : tb_opl3b_chip
