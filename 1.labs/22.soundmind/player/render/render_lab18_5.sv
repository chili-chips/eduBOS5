// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The player's renderer for lab 18, part 5: lab_18_5's glide and its
//   four sines (sine_less_x, sine_dither, sine_sunder, sine_taylor, and
//   sine_interp to compare), wired as in lab_18_5.sv, with S1 and S2 as
//   parameters. No PLL, buttons or I2S: a sample as soon as the last is
//   out.
//
//   +out=FILE: one line a sample, one glide up and down (110 to 440 Hz and back).
//==========================================================================

module render_lab18_5 #(
    parameter int    GLIDE_RATE = 1   // the board's; the bench glides 40 times faster
);

  logic clk = 1'b0;
  logic srst_n = 1'b0;

  // the knobs, from the command line: +name=value
  int    sel = 0;  // S1: 0 table, 1 dither, 2 coarse and fine, 3 Taylor
  bit    err_on = 0;  // S2: the error x 64
  int    samples = 385_540;  // one glide up and down: 2 x (78 392 000 - 19 598 000) / 305
  string out = "samples.txt";  // one line a sample

  initial begin
    void'($value$plusargs("sel=%d", sel));
    void'($value$plusargs("err_on=%d", err_on));
    void'($value$plusargs("samples=%d", samples));
    void'($value$plusargs("out=%s", out));
    forever begin
      #4.63ns clk = ~clk;
    end
  end

  // lab_18_5's tone
  localparam logic [31:0] STEP_LOW  = 32'd19_598_000;
  localparam logic [31:0] STEP_HIGH = 32'd78_392_000;
  localparam logic [31:0] GLIDE     = 305 * GLIDE_RATE;

  logic        tick;
  logic [31:0] phase;
  logic [31:0] step;
  logic        down;
  logic        inflight;

  always_ff @(negedge srst_n or posedge clk) begin : _tone
    if (srst_n == 1'b0) begin
      phase <= '0;
      step  <= STEP_LOW;
      down  <= 1'b0;
    end
    else if (tick == 1'b1) begin
      phase <= phase + step;
      step  <= down ? step - GLIDE : step + GLIDE;
      if (step >= STEP_HIGH) begin
        down <= 1'b1;
      end
      else if (step <= STEP_LOW) begin
        down <= 1'b0;
      end
    end
  end : _tone

  logic        [15:0] age;
  logic signed [15:0] s_table;
  logic signed [15:0] s_dither;
  logic signed [15:0] s_sunder;
  logic signed [15:0] s_taylor;
  logic signed [15:0] s_ref;
  logic signed [15:0] sine;
  logic signed [16:0] err;
  logic signed [22:0] err64;
  logic signed [15:0] loud;
  logic signed [15:0] y;
  logic               done;

  sine_less_x u_table (
      .clk    (clk),
      .srst_n (srst_n),
      .phase  (phase[31:22]),
      .sine   (s_table)
  );

  sine_dither u_dither (
      .clk    (clk),
      .srst_n (srst_n),
      .vld    (age[0]),
      .phase  (phase),
      .sine   (s_dither)
  );

  sine_sunder u_sunder (
      .clk    (clk),
      .srst_n (srst_n),
      .phase  (phase[31:18]),
      .sine   (s_sunder)
  );

  sine_taylor u_taylor (
      .clk    (clk),
      .srst_n (srst_n),
      .vld    (age[0]),
      .phase  (phase[31:12]),
      .sine   (s_taylor)
  );

  sine_interp u_ref (
      .clk    (clk),
      .srst_n (srst_n),
      .phase  (phase[31:12]),
      .sine   (s_ref)
  );

  always_comb begin : _pick
    unique case (2'(sel))
      2'd1:    sine = s_dither;
      2'd2:    sine = s_sunder;
      2'd3:    sine = s_taylor;
      default: sine = s_table;
    endcase
  end : _pick

  assign err64 = 23'(err) <<< 6;
  assign loud  = (err64 > 23'sd32767) ? 16'sd32767 :
                 (err64 < -23'sd32767) ? -16'sd32767 : 16'(err64);

  always_ff @(negedge srst_n or posedge clk) begin : _sample
    if (srst_n == 1'b0) begin
      age  <= '0;
      err  <= '0;
      y    <= '0;
      done <= 1'b0;
    end
    else begin
      age  <= {age[14:0], tick};
      done <= age[15];
      if (age[14] == 1'b1) begin
        err <= 17'(sine) - 17'(s_ref);
      end
      if (age[15] == 1'b1) begin
        y <= err_on ? loud : sine >>> 1;
      end
    end
  end : _sample

  // lab_18_5's feed, the FIFO always free
  always_ff @(negedge srst_n or posedge clk) begin : _feed
    if (srst_n == 1'b0) begin
      tick     <= 1'b0;
      inflight <= 1'b0;
    end
    else begin
      tick <= 1'b0;
      if (inflight == 1'b0) begin
        tick     <= 1'b1;
        inflight <= 1'b1;
      end
      if (done == 1'b1) begin
        inflight <= 1'b0;
      end
    end
  end : _feed

  int fd;
  int n = 0;

  initial begin
    fd = $fopen(out, "w");
    repeat (4) @(posedge clk);
    srst_n = 1'b1;
  end

  always @(posedge clk) begin
    if (done == 1'b1) begin
      $fdisplay(fd, "%0d", y);
      n++;
      if (n == samples) begin
        $fclose(fd);
        $display("render_lab18_5: %0d samples", n);
        $finish;
      end
    end
  end

endmodule : render_lab18_5
