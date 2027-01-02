// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 22, step 3: the MAC array. It runs one dense layer (mac_pkg) from
//   start to its last output, a chunk of N weights a clock:
//
//     clock 0  the sequencer: row, chunk; reads W and X
//     clock 1  a chunk of W and of X, out of the memories
//     clock 2  N products        (mac_dot)
//     clock 3  their sum         (mac_dot)
//     clock 4  the row's sum: its chunks added up; its mul and bias
//     clock 5  times its mul; its bias, with half a step to round
//     clock 6  plus that bias
//     clock 7  shifted
//     clock 8  clamped: the output, into R, or into X for the next layer
//
//   A layer is busy rows x chunks clocks, and 9 more: its start, and the
//   8 of the pipeline. The memories:
//     W  the weights: N / 4 block RAMs side by side, 32 bits each, so a
//        CPU word fills one and a chunk reads all
//     X  the inputs: N LUT RAMs of a byte, a lane each; the CPU writes
//        up to 4 lanes, the last stage 1
//     P  each output's bias and mul, LUT RAM
//     R  the int32 outputs, LUT RAM
//   They start as X, as the chip's: the firmware writes all it uses.
//
//   RING (step 6): the first 2^ring.log2 bytes of X as a ring. A push
//   writes a sample at the ring's head, moves the head on, and runs the
//   layer on the newest chunks x N samples: a sliding window. The window
//   starts at any byte, so each lane reads its own row (a lane before
//   the first byte reads the next row), and a rotation puts the lanes
//   back in order. ring.log2 = 0: X as step 3 has it.
//
//   The caller's rule: start, a push and the CPU's writes only while not
//   busy. Each SoC wrapper holds its bus while busy (mac_soc's
//   wait_busy). A push while busy would restart the layer.
//
//   ROUND_BUG plants a bug, for the bench only (0: none):
//     1: the output stage floors: no half step before the shift
//==========================================================================

module mac_array
  import mac_pkg::*;
#(
    parameter int N         = 8,     // lanes: 4, 8, 16 or 32
    parameter bit RING      = 1'b0,  // 1: X as a ring (step 6)
    parameter int ROUND_BUG = 0      // the bench: a planted bug (1)
) (
    input logic arst_n,
    input logic clk,

    input  layer_t  layer,      // the registers: they stand still while busy
    input  ring_t   ring = '0,  // RING: the ring's size, and a push
    input  logic    start,      // one clock: run the layer
    output logic    busy,       // from start to its last output
    input  logic    clear,      // one clock: clocks, and the ring's head, to 0
    output clocks_t clocks,     // the clocks layers ran, since clear

    input  mem_wr_t wr,      // the CPU's, while idle
    input  row_t    r_addr,  // the CPU's read of R
    output acc_t    r_data,  // the clock after
    output out_t    out      // each output into R, as it leaves (step 7's draw)
);

  localparam int NB      = N / 4;        // W's block RAMs side by side
  localparam int W_DEPTH = W_BYTES / N;  // chunks in W
  localparam int X_DEPTH = X_BYTES / N;  // chunks in X

  typedef q8_t [N-1:0] lanes_t;

  typedef logic [$clog2(W_DEPTH)-1:0] w_row_t;

  typedef logic [$clog2(X_DEPTH)-1:0] x_row_t;

  if ((N < 4) || (N > 32) || ((N & (N - 1)) != 0)) begin : g_bad_n
    $error("mac_array: N must be 4, 8, 16 or 32");
  end : g_bad_n

  //--------------------------------------
  // The sequencer: every row, every chunk
  //--------------------------------------
  logic     go;  // start, or a push (RING)
  logic     run;
  row_t     row;
  nchunks_t chunk;
  chunk_t   w_addr;
  logic     row_end;  // the row's last chunk
  logic     layer_end;  // and the layer's last row
  tag_t     t0;

  assign row_end   = (chunk == layer.chunks - 1'b1);
  assign layer_end = row_end & (row == row_t'(layer.rows - 1'b1));

  always_ff @(negedge arst_n or posedge clk) begin : _seq
    if (arst_n == 1'b0) begin
      run    <= 1'b0;
      row    <= '0;
      chunk  <= '0;
      w_addr <= '0;
    end
    else if (go == 1'b1) begin
      run    <= 1'b1;
      row    <= '0;
      chunk  <= '0;
      w_addr <= layer.w_base;
    end
    else if (run == 1'b1) begin
      w_addr <= w_addr + 1'b1;  // the rows follow each other in W
      if (row_end == 1'b1) begin
        chunk <= '0;
        row   <= row + 1'b1;
        run   <= ~layer_end;
      end
      else begin
        chunk <= chunk + 1'b1;
      end
    end
  end : _seq

  assign t0 = '{vld: run, first: (chunk == '0), last: row_end, row: row};

  //--------------------------------------
  // W: a chunk a clock. Bank b holds lanes 4b to 4b+3
  //--------------------------------------
  lanes_t w1;

  for (genvar b = 0; b < NB; b++) begin : g_w
    (* ram_style = "block" *)
    logic [31:0] mem[W_DEPTH]  /* synthesis syn_ramstyle = "block_ram" */;
    logic        we;

    assign we = wr.w & (int'(wr.word) % NB == b);

    // write, else read: the CPU writes W only while no layer runs, so a
    // layer never misses a read, and the RAM needs no read-first logic
    always_ff @(posedge clk) begin
      if (we == 1'b1) begin
        mem[w_row_t'(int'(wr.word)/NB)] <= wr.data;
      end
      else begin
        w1[4*b+:4] <= mem[w_row_t'(w_addr)];
      end
    end
  end : g_w

  //--------------------------------------
  // X: a chunk a clock. Writes: the CPU's word, or one output of the
  // layer (to_x); never both, as the bus waits while busy
  //--------------------------------------
  lanes_t           x1;
  logic     [N-1:0] x_we;
  x_row_t           x_wa;
  lanes_t           x_wd;
  x_row_t   [N-1:0] x_ra;  // each lane's row
  lanes_t           xo;  // the chunk in order
  logic             push;  // RING: a sample into X
  xaddr_t           push_byte;  // at the ring's head
  logic             wb_x;  // the last stage writes X
  xaddr_t           wb_byte;  // and this byte
  out_tag_t         t8;
  acc_t             y8;

  assign wb_x    = t8.vld & layer.to_x;
  assign wb_byte = layer.x_out + xaddr_t'(t8.row);

  always_comb begin : _x_write
    x_we = '0;
    x_wa = '0;
    x_wd = '0;
    if (wb_x == 1'b1) begin
      x_wa                  = x_row_t'(int'(wb_byte) / N);
      x_we[int'(wb_byte)%N] = 1'b1;
      x_wd[int'(wb_byte)%N] = y8[7:0];  // lo..hi keep it in int8
    end
    else if (wr.x == 1'b1) begin
      x_wa = x_row_t'(4 * int'(wr.word) / N);
      for (int b = 0; b < 4; b++) begin
        x_we[(4*int'(wr.word)+b)%N] = wr.be[b];
        x_wd[(4*int'(wr.word)+b)%N] = wr.data[8*b+:8];
      end
    end
    else if (push == 1'b1) begin
      x_wa                    = x_row_t'(int'(push_byte) / N);
      x_we[int'(push_byte)%N] = 1'b1;
      x_wd[int'(push_byte)%N] = ring.sample;
    end
  end : _x_write

  for (genvar l = 0; l < N; l++) begin : g_x
    (* ram_style = "distributed" *)
    q8_t mem[X_DEPTH]  /* synthesis syn_ramstyle = "distributed_ram" */;

    always_ff @(posedge clk) begin
      if (x_we[l] == 1'b1) begin
        mem[x_wa] <= x_wd[l];
      end
      x1[l] <= mem[x_ra[l]];
    end
  end : g_x

  //--------------------------------------
  // Which row each lane reads, and the lanes back in order
  //--------------------------------------
  if (RING) begin : g_ring
    localparam int LOG2N = $clog2(N);

    xaddr_t             mask;  // the ring's bytes - 1
    xaddr_t             head;  // the next sample's byte
    xaddr_t             head_next;
    xaddr_t             first_next;  // the window's first byte, for the next layer
    x_row_t [    N-1:0] base;  // each lane's first row
    logic   [LOG2N-1:0] turn;  // its lane, registered with the rows
    logic   [LOG2N-1:0] turn1;  // a clock later, with x1

    assign mask      = xaddr_t'((9'd1 << ring.log2) - 1'b1);
    assign push      = ring.push;
    assign push_byte = head;
    assign go        = start | ring.push;

    always_comb begin : _head_next
      if (clear == 1'b1) begin
        head_next = '0;
      end
      else if (ring.push == 1'b1) begin
        head_next = (head + 1'b1) & mask;
      end
      else begin
        head_next = head;
      end
    end : _head_next

    // the newest chunks x N samples, oldest first
    always_comb begin : _first
      if (ring.log2 == '0) begin
        first_next = layer.x_in;
      end
      else begin
        first_next = (head_next - xaddr_t'(int'(layer.chunks) * N)) & mask;
      end
    end : _first

    // a clock ahead: the layer starts the clock after its push
    always_ff @(negedge arst_n or posedge clk) begin : _window
      if (arst_n == 1'b0) begin
        head  <= '0;
        turn  <= '0;
        base  <= '0;
        turn1 <= '0;
      end
      else begin
        head <= head_next;
        turn <= first_next[LOG2N-1:0];
        // the lanes before the first byte's lane read the next row
        for (int l = 0; l < N; l++) begin
          base[l] <= x_row_t'(first_next / N) + x_row_t'(l < int'(first_next) % N);
        end
        turn1 <= turn;
      end
    end : _window

    always_comb begin : _rows
      for (int l = 0; l < N; l++) begin
        x_ra[l] = base[l] + x_row_t'(chunk);
        if (ring.log2 != '0) begin
          x_ra[l] = x_ra[l] & x_row_t'(mask / N);
        end
      end
    end : _rows

    // lane j of the chunk: the window's byte j
    always_comb begin : _in_order
      for (int j = 0; j < N; j++) begin
        xo[j] = x1[(int'(turn1)+j)%N];
      end
    end : _in_order
  end : g_ring
  else begin : g_no_ring
    assign push      = 1'b0;
    assign push_byte = '0;
    assign go        = start;
    assign xo        = x1;

    // every lane the same row: the inputs start on a chunk
    always_comb begin : _rows
      for (int l = 0; l < N; l++) begin
        x_ra[l] = x_row_t'(layer.x_in / N) + x_row_t'(chunk);
      end
    end : _rows
  end : g_no_ring

  //--------------------------------------
  // The tags follow their chunk. From clock 4 on, only a row's last
  // chunk goes on: the row's output
  //--------------------------------------
  tag_t t1, t2, t3;
  out_tag_t t4, t5, t6, t7;

  always_ff @(negedge arst_n or posedge clk) begin : _tags
    if (arst_n == 1'b0) begin
      t1 <= '0;
      t2 <= '0;
      t3 <= '0;
      t4 <= '0;
      t5 <= '0;
      t6 <= '0;
      t7 <= '0;
      t8 <= '0;
    end
    else begin
      t1 <= t0;
      t2 <= t1;
      t3 <= t2;
      t4 <= '{vld: t3.vld & t3.last, row: t3.row};
      t5 <= t4;
      t6 <= t5;
      t7 <= t6;
      t8 <= t7;
    end
  end : _tags

  //--------------------------------------
  // The products and their sum
  //--------------------------------------
  acc_t s3;

  mac_dot #(
      .N (N)
  ) u_dot (
      .clk (clk),
      .w   (w1),
      .x   (xo),
      .sum (s3)
  );

  //--------------------------------------
  // The row's sum, then its output: P's mul and bias
  //--------------------------------------
  (* ram_style = "distributed" *)
  acc_t p_bias[ROWS_MAX]  /* synthesis syn_ramstyle = "distributed_ram" */;
  (* ram_style = "distributed" *)
  mul_t p_mul[ROWS_MAX]  /* synthesis syn_ramstyle = "distributed_ram" */;
  row_t p_ra;
  acc_t acc;  // the row so far
  acc_t acc_next;
  acc_t dot4;  // the row's sum
  acc_t bias4;
  mul_t mul4;
  scaled_t m5;
  wide_t bias5;  // with its half step
  wide_t s6;
  wide_t v7;

  assign acc_next = (t3.first == 1'b1) ? s3 : acc + s3;
  assign p_ra     = layer.p_base + t3.row;

  always_ff @(posedge clk) begin : _p_bias
    if ((wr.p == 1'b1) && (wr.word[0] == 1'b0)) begin
      p_bias[wr.word[6:1]] <= wr.data;
    end
    bias4 <= p_bias[p_ra];
  end : _p_bias

  always_ff @(posedge clk) begin : _p_mul
    if ((wr.p == 1'b1) && (wr.word[0] == 1'b1)) begin
      p_mul[wr.word[6:1]] <= wr.data[15:0];  // int16: quant.py, vquant.py check it fits
    end
    mul4 <= p_mul[p_ra];
  end : _p_mul

  always_ff @(posedge clk) begin : _post
    if (t3.vld == 1'b1) begin
      acc <= acc_next;
    end
    dot4  <= acc_next;
    m5    <= dot4 * mul4;  // int32 x int16: a DSP
    bias5 <= (ROUND_BUG == 1) ? wide_t'(bias4) : bias_round(bias4, layer.shift);
    s6    <= wide_t'(m5) + bias5;
    v7    <= s6 >>> layer.shift;
    y8    <= clamp(v7, layer.lo, layer.hi);
  end : _post

  //--------------------------------------
  // R: the int32 outputs
  //--------------------------------------
  (* ram_style = "distributed" *)
  acc_t r_mem[ROWS_MAX]  /* synthesis syn_ramstyle = "distributed_ram" */;

  always_ff @(posedge clk) begin : _r
    if ((t8.vld == 1'b1) && (layer.to_x == 1'b0)) begin
      r_mem[t8.row] <= y8;
    end
    r_data <= r_mem[r_addr];
  end : _r

  assign out  = '{vld: t8.vld & ~layer.to_x, row: t8.row, y: y8};  // into R

  //--------------------------------------
  // Busy, and the clocks it was busy
  //--------------------------------------
  assign busy = go | run | t1.vld | t2.vld | t3.vld | t4.vld | t5.vld | t6.vld | t7.vld | t8.vld;

  always_ff @(negedge arst_n or posedge clk) begin : _clocks
    if (arst_n == 1'b0) begin
      clocks <= '0;
    end
    else if (clear == 1'b1) begin
      clocks <= '0;
    end
    else if (busy == 1'b1) begin
      clocks <= clocks + 1'b1;
    end
  end : _clocks

endmodule : mac_array

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: soundmind: music by machine learning
// -----------------------------------------------------------------------------
