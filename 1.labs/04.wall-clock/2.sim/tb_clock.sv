// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Wall clock bench: the lab's blocks on their two clocks, the system
// clock (108 MHz) and the pixel clock (60.48 MHz), with no phase relation:
// the RTC, its reader, sec_to_hms, hms_sync, the fake frame buffer and
// its painter. The screen time base (hdmi_backend's x, y counters) is the
// bench's own. The RTC starts at START_SEC, START_NSEC, a little before a
// new second. Then the bench:
//
//   - reads the clock off the screen, like you do: in every frame, the
//     middle of each segment of each digit, 3 pixels a segment, lit or
//     unlit, gives 7 bits; its own seven-segment table gives the digit.
//     The colon dots must be lit, every pixel of the clock one of the
//     three colours, every pixel around it black
//   - checks each frame's time against the RTC (its sec, mod 86400): the
//     time at the frame's start, or the one before, if the RTC moved on
//     less than LAG_MAX ago (a read every 1 ms, then the next blanking)
//   - sees exactly these times, in this order: START (d0), START + 1 s
//     (d1); PRESSES=1: then + 1 hour (d2, the hour press), + 1 minute
//     (d3, the minute press)
//   - checks that every write lands in the blanking, and each pass of
//     the painter is whole: 12288 (characters), 2048 (clear) or 297
//     writes (the time), all in one blanking
//   - presses at exact clocks after an RTC read: S1 in the 3rd clock
//     (part 2: S_CALC, the clock the pipeline stage adds), S2 in the 4th
//     (part 2: S_CHECK). Each press loads the RTC once, with the time
//     read + 1 hour or + 1 minute, less the 4 clocks from the read to the
//     load (36 to 40 ns: the RTC adds 9 or 10 ns a clock)
//
// PIPE_CHECK: the reader's part 1 (0) or part 2 (1). SHIFT_BUG: a bug of
// part 2 planted in the reader (clock_reader.sv); the bench must FAIL.
//
// DUMP=1: the first frame showing d1 as frame.ppm. writes.csv: each
// blanking with writes, for draw-sim.py. WAVES=1: tb_clock.fst, from the
// RTC read of d1 to the end of its draw pass.
//==========================================================================

module tb_clock
  import hdmi_pkg::*;
  import ffb_pkg::*;
  import csr_pkg::*;
  import clock_pkg::*;
#(
    parameter logic [63:0] START_SEC  = 64'd45295,         // 12:34:55
    parameter logic [29:0] START_NSEC = 30'd900_000_000,   // 0.1 s before 12:34:56
    parameter bit          PRESSES    = 1'b1,
    parameter int          SEED       = 1,
    parameter bit          DUMP       = 1'b1,
    parameter bit          WAVES      = 1'b0,
    parameter bit          PIPE_CHECK = 1'b0,
    parameter int          SHIFT_BUG  = 0
);

  localparam video_mode_e MODE = MODE_1280X720_RB2;
  localparam vmode_t T = vmode(MODE);
  localparam int HA = int'(T.h.active);
  localparam int HT = int'(T.h.total);
  localparam int VA = int'(T.v.active);
  localparam int VT = int'(T.v.total);
  localparam int AW = ffb_aw(FFB_COLS, FFB_ROWS, FFB_N_CHARS, FFB_TILE_W, FFB_TILE_H);
  localparam int DW = 3 * FFB_COLOR_W;
  localparam realtime LAG_MAX = 19ms;  // 1 ms poll + a frame + its blanking

  //--------------------------------------
  // Two clocks, two resets
  //--------------------------------------
  logic clk = 1'b0;  // 108 MHz
  logic clk_pix = 1'b0;  // 60.48 MHz
  logic srst_n = 1'b0;
  logic srst_pix_n = 1'b0;

  initial begin
    forever begin
      #4.630ns clk = ~clk;
    end
  end

  // The bench's own random numbers from SEED, a small LCG (JanusHDL has no
  // $urandom at run time yet)
  int unsigned rng = SEED;
  function automatic int unsigned rnd();
    rng = rng * 32'd1103515245 + 32'd12345;
    return rng >> 8;
  endfunction : rnd

  initial begin
    #(rnd() % 16000 * 1ps);  // a random phase between the two clocks
    forever begin
      #8.267ns clk_pix = ~clk_pix;
    end
  end

  initial begin
    repeat (5) @(posedge clk);
    srst_n <= 1'b1;
  end

  initial begin
    repeat (3) @(posedge clk_pix);
    srst_pix_n <= 1'b1;
  end

  pos_t x;
  pos_t y;

  always_ff @(negedge srst_pix_n or posedge clk_pix) begin
    if (srst_pix_n == 1'b0) begin
      x <= '0;
      y <= '0;
    end
    else if (x == pos_t'(HT - 1)) begin
      x <= '0;
      y <= (y == pos_t'(VT - 1)) ? '0 : y + 1'b1;
    end
    else begin
      x <= x + 1'b1;
    end
  end

  //--------------------------------------
  // The design: system clock side
  //--------------------------------------
  logic          add_hour = 1'b0;
  logic          add_min = 1'b0;
  csr__out_t     to_rtc;
  csr__rtc__in_t from_rtc;
  logic          conv_start;
  logic [  63:0] conv_sec;
  logic          conv_done;
  hms_t          hms;
  logic [   5:0] ss;
  logic          send;
  logic          send_busy;

  rtc u_rtc (
      .arst_n   (srst_n),
      .clk      (clk),
      .from_csr (to_rtc),
      .to_csr   (from_rtc)
  );

  clock_reader #(
      .START_SEC  (START_SEC),
      .START_NSEC (START_NSEC),
      .PIPE_CHECK (PIPE_CHECK),
      .SHIFT_BUG  (SHIFT_BUG)
  ) u_reader (
      .clk        (clk),
      .srst_n     (srst_n),
      .add_hour   (add_hour),
      .add_min    (add_min),
      .to_rtc     (to_rtc),
      .from_rtc   (from_rtc),
      .conv_start (conv_start),
      .conv_sec   (conv_sec),
      .conv_done  (conv_done),
      .send       (send),
      .send_busy  (send_busy)
  );

  sec_to_hms u_conv (
      .clk    (clk),
      .srst_n (srst_n),
      .start  (conv_start),
      .sec    (conv_sec),
      .done   (conv_done),
      .hms    (hms),
      .ss     (ss)
  );

  //--------------------------------------
  // The design: pixel clock side
  //--------------------------------------
  hms_t          hms_pix;
  logic          new_time;
  pix_t          pix;
  logic          vblank;
  logic          req;
  logic          we;
  logic [AW-1:0] addr;
  logic [DW-1:0] wdata;

  hms_sync u_sync (
      .clk_a    (clk),
      .srst_a_n (srst_n),
      .send     (send),
      .hms_a    (hms),
      .busy     (send_busy),
      .clk_b    (clk_pix),
      .srst_b_n (srst_pix_n),
      .hms_b    (hms_pix),
      .new_b    (new_time)
  );

  fake_frame_buffer #(
      .MODE (MODE)
  ) u_ffb (
      .clk    (clk_pix),
      .srst_n (srst_pix_n),
      .x      (x),
      .y      (y),
      .pix    (pix),
      .vblank (vblank),
      .req    (req),
      .we     (we),
      .addr   (addr),
      .wdata  (wdata),
      .rdata  ()
  );

  clock_painter #(
      .MODE (MODE)
  ) u_painter (
      .clk      (clk_pix),
      .srst_n   (srst_pix_n),
      .vblank   (vblank),
      .hms      (hms_pix),
      .new_time (new_time),
      .req      (req),
      .we       (we),
      .addr     (addr),
      .wdata    (wdata)
  );

  //--------------------------------------
  // Checks
  //--------------------------------------
  int errors = 0;

  task automatic check(string what, longint got, longint want);
    if (got != want) begin
      errors++;
      if (errors <= 20) begin
        $display("ERROR %0t: %s: %0d, want %0d", $time, what, got, want);
      end
    end
  endtask

  // Two digits per field with every simulator: `%02d` pads with blanks in JanusHDL
  // (IEEE 1800 21.2.1.3), with zeros in Verilator and Icarus (#9).
  function automatic string hhmmss(int tod);
    int h = tod / 3600, m = tod / 60 % 60, s = tod % 60;
    return $sformatf("%0d%0d:%0d%0d:%0d%0d", h / 10, h % 10, m / 10, m % 10, s / 10, s % 10);
  endfunction

  //--------------------------------------
  // The truth: the RTC's time of day, and when it last changed
  //--------------------------------------
  int      tod_now = -1;
  int      tod_prev = -1;
  realtime t_change = 0;

  always @(posedge clk) begin
    int t;
    t = int'(u_rtc.sec % 64'(SEC_PER_DAY));
    if (t != tod_now) begin
      tod_prev = tod_now;
      tod_now  = t;
      t_change = $realtime;
    end
  end

  //--------------------------------------
  // Reading the screen. The geometry (clock_pkg, the README): a digit's
  // top left tile at column CLOCK_COL0 + its slot, row CLOCK_ROW0; bars in
  // the middle of their tiles. Each sample point has a code: digit * 8 +
  // segment (0..6: a..g), or 48 + dot; -1 none
  //--------------------------------------
  localparam int SLOT[6] = '{0, 5, 12, 17, 24, 29};
  localparam int X_CLK = CLOCK_COL0 * FFB_TILE_W;  // the clock's rectangle, in pixels
  localparam int Y_CLK = CLOCK_ROW0 * FFB_TILE_H;
  localparam int W_CLK = CLOCK_COLS * FFB_TILE_W;
  localparam int H_CLK = CLOCK_ROWS * FFB_TILE_H;

  shortint sample[H_CLK][W_CLK];

  // segment seg (0..6, a..g) of a digit: its 3 sample points, in the clock
  task automatic seg_points(int d, int seg);
    int x0;
    int xs[3];
    int ys[3];
    x0 = SLOT[d] * FFB_TILE_W;
    case (seg)
      0, 3, 6: begin  // a, d, g: across rows 0, 8, 4
        xs = '{x0 + 24, x0 + 64, x0 + 104};
        ys[0] = ((seg == 0) ? 0 : (seg == 3) ? 8 : 4) * FFB_TILE_H + 12;
        ys[1] = ys[0];
        ys[2] = ys[0];
      end
      default: begin  // b, c on the right; e, f on the left; b, f above g
        xs[0] = ((seg == 1) || (seg == 2)) ? x0 + 3 * FFB_TILE_W + 16 : x0 + 16;
        xs[1] = xs[0];
        xs[2] = xs[0];
        for (int k = 0; k < 3; k++) begin
          ys[k] = (((seg == 1) || (seg == 5)) ? 1 + k : 5 + k) * FFB_TILE_H + 12;
        end
      end
    endcase
    for (int k = 0; k < 3; k++) begin
      sample[ys[k]][xs[k]] = shortint'(d * 8 + seg);
    end
  endtask

  initial begin
    for (int r = 0; r < H_CLK; r++) begin
      for (int c = 0; c < W_CLK; c++) begin
        sample[r][c] = -1;
      end
    end
    for (int d = 0; d < 6; d++) begin
      for (int s = 0; s < 7; s++) begin
        seg_points(d, s);
      end
    end
    for (int k = 0; k < 2; k++) begin  // the colons: 10 and 22, dots in rows 2 and 6
      sample[2*FFB_TILE_H+12][(k ? 22 : 10)*FFB_TILE_W+16] = shortint'(48 + 2 * k);
      sample[6*FFB_TILE_H+12][(k ? 22 : 10)*FFB_TILE_W+16] = shortint'(49 + 2 * k);
    end
  end

  // RGB444 to the 24-bit pixel the frame buffer shows (bits repeated)
  function automatic pix_t px24(logic [11:0] c);
    pix_t p;
    p.r = {c[11:8], c[11:8]};
    p.g = {c[7:4], c[7:4]};
    p.b = {c[3:0], c[3:0]};
    return p;
  endfunction

  // the bench's own seven-segment table: 7 bits (g..a) to a digit; -1 none
  function automatic int digit_of(int segs);
    int table_[10] = '{'h3F, 'h06, 'h5B, 'h4F, 'h66, 'h6D, 'h7D, 'h07, 'h7F, 'h6F};
    for (int d = 0; d < 10; d++) begin
      if (table_[d] == segs) begin
        return d;
      end
    end
    return -1;
  endfunction

  //--------------------------------------
  // Every pixel of every frame, once the first time is drawn
  //--------------------------------------
  bit      started = 1'b0;  // a time pass is done: frames are checked
  int      lit[52];  // samples seen lit, unlit, per code
  int      unlit[52];
  int      bad_pix = 0;
  int      frames = 0;
  int      shown = -1;  // the time on the last frame
  int      seq[$];  // the times seen, in order
  realtime lag_max = 0;
  int      fs_tod;  // at the frame's start: the RTC's time, the one before, its age
  int      fs_prev;
  realtime fs_age;
  bit      dumped = 1'b0;
  byte unsigned fb[];  // the frame, for frame.ppm
  int      d1;  // the second expected time

  initial begin
    fb = new[HA * VA * 3];
  end

  task automatic frame_end();
    int segs[6];
    int dig[6];
    int t;
    bit ok;
    ok = 1'b1;
    for (int d = 0; d < 6; d++) begin
      segs[d] = 0;
      for (int s = 0; s < 7; s++) begin
        if (lit[d*8+s] == 3) begin
          segs[d] |= 1 << s;
        end
        else if (unlit[d*8+s] != 3) begin
          check($sformatf("digit %0d segment %c: 3 samples lit or 3 unlit (lit %0d)", d, 97 + s,
                          lit[d*8+s]), 0, 1);
          ok = 1'b0;
        end
      end
      dig[d] = digit_of(segs[d]);
      if (dig[d] < 0) begin
        check($sformatf("digit %0d: segments 0x%0h are a digit", d, segs[d]), 0, 1);
        ok = 1'b0;
      end
    end
    for (int k = 48; k < 52; k++) begin
      check("a colon dot is lit", lit[k], 1);
    end
    if (ok) begin
      t = (dig[0] * 10 + dig[1]) * 3600 + (dig[2] * 10 + dig[3]) * 60 + dig[4] * 10 + dig[5];
      if ((dig[0] * 10 + dig[1] > 23) || (dig[2] > 5) || (dig[4] > 5)) begin
        check($sformatf("a time of day: %0d%0d:%0d%0d:%0d%0d", dig[0], dig[1], dig[2], dig[3],
                        dig[4], dig[5]), 0, 1);
      end
      // the RTC's time at the frame's start, or the one before, not long ago
      if ((t != fs_tod) && !((t == fs_prev) && (fs_age <= LAG_MAX))) begin
        $display("ERROR %0t: the screen shows %s, the RTC %s (before: %s, %0.3f ms ago)", $time,
                 hhmmss(t), hhmmss(fs_tod), hhmmss(fs_prev), fs_age / 1ms);
        errors++;
      end
      if (t != shown) begin
        if ((t == fs_tod) && (shown >= 0)) begin
          lag_max = (fs_age > lag_max) ? fs_age : lag_max;
        end
        $display("%0t: frame %0d shows %s (RTC %s; changed %0.3f ms before the frame)", $time,
                 frames, hhmmss(t), hhmmss(fs_tod), fs_age / 1ms);
        seq.push_back(t);
        shown = t;
      end
      if (DUMP && !dumped && (t == d1)) begin
        int fd;
        fd = $fopen("frame.ppm", "wb");
        $fwrite(fd, "P6\n%0d %0d\n255\n", HA, VA);
        for (int i = 0; i < HA * VA * 3; i++) begin
          $fwrite(fd, "%c", fb[i]);
        end
        $fclose(fd);
        dumped = 1'b1;
        $display("frame %0d (%s) written to frame.ppm", frames, hhmmss(t));
      end
    end
    frames++;
  endtask

  always @(posedge clk_pix) begin
    int xi;
    int yi;
    int code;
    if (srst_pix_n == 1'b1) begin
      xi = int'(x);
      yi = int'(y);
      if ((xi == 0) && (yi == 0)) begin
        fs_tod  = tod_now;
        fs_prev = tod_prev;
        fs_age  = $realtime - t_change;
        for (int k = 0; k < 52; k++) begin
          lit[k]   = 0;
          unlit[k] = 0;
        end
      end
      if (started && (xi < HA) && (yi < VA)) begin
        if ((xi >= X_CLK) && (xi < X_CLK + W_CLK) && (yi >= Y_CLK) && (yi < Y_CLK + H_CLK)) begin
          code = int'(sample[yi-Y_CLK][xi-X_CLK]);
          if (pix == px24(RGB_LIT)) begin
            if (code >= 0) begin
              lit[code]++;
            end
          end
          else if (pix == px24(RGB_UNLIT)) begin
            if (code >= 0) begin
              unlit[code]++;
            end
          end
          else if (pix != '0) begin
            bad_pix++;
            check($sformatf("pixel x %0d, y %0d: lit, unlit or black", xi, yi), int'(pix), 0);
          end
        end
        else if (pix != '0) begin
          bad_pix++;
          check($sformatf("pixel x %0d, y %0d around the clock: black", xi, yi), int'(pix), 0);
        end
        fb[(yi*HA+xi)*3+0] = pix.r;
        fb[(yi*HA+xi)*3+1] = pix.g;
        fb[(yi*HA+xi)*3+2] = pix.b;
        if ((xi == HA - 1) && (yi == VA - 1)) begin
          frame_end();
        end
      end
    end
  end

  //--------------------------------------
  // The writes: only in the blanking, each pass whole in one blanking
  //--------------------------------------
  int  wr_count = 0;  // in this blanking
  int  wr_first = -1;  // clocks from the blanking's start
  int  wr_last = -1;
  int  blank_clk = 0;  // clocks into this blanking
  int  blank_n = 0;  // blankings seen
  int  passes[3];  // characters, clear, time
  int  out_writes = 0;
  bit  vblank_q = 1'b0;
  int  fw = 0;  // writes.csv

  initial begin
    fw = $fopen("writes.csv", "w");
    $fwrite(fw, "blanking,blank_clocks,first,last,writes\n");
  end

  always @(posedge clk_pix) begin
    if (srst_pix_n == 1'b1) begin
      if ((vblank == 1'b0) && (vblank_q == 1'b1)) begin  // the blanking ended
        if (wr_count > 0) begin
          $fwrite(fw, "%0d,%0d,%0d,%0d,%0d\n", blank_n, blank_clk, wr_first, wr_last, wr_count);
          if (wr_count == 16 * 24 * 32) begin
            passes[0]++;
          end
          else if (wr_count == 2048) begin
            passes[1]++;
          end
          else if (wr_count == CLOCK_COLS * CLOCK_ROWS) begin
            passes[2]++;
            if (!started) begin
              started <= 1'b1;
              $display("%0t: the first time is drawn: the frames are checked from here", $time);
            end
          end
          else begin
            check("writes in one blanking: a whole pass (12288, 2048 or 297)", wr_count, 297);
          end
        end
        blank_n++;
        wr_count = 0;
        wr_first = -1;
        blank_clk = 0;
      end
      if (vblank == 1'b1) begin
        blank_clk++;
      end
      vblank_q = vblank;
      if ((req == 1'b1) && (we == 1'b1)) begin
        if (vblank == 1'b0) begin
          out_writes++;
          check("a write in the blanking (vblank 1)", 0, 1);
        end
        if (wr_first < 0) begin
          wr_first = blank_clk;
        end
        wr_last = blank_clk;
        wr_count++;
      end
    end
  end

  //--------------------------------------
  // The conversion of d1, for draw-sim.py: each step of sec_to_hms
  // (conv.csv), and each clock of its last step (bits.csv)
  //--------------------------------------
  int          fc = 0;
  int          fbits = 0;
  bit          conv_log = 1'b0;
  longint unsigned dividend;

  always @(posedge clk) begin
    if ((u_conv.start == 1'b1) && (u_conv.busy == 1'b0) && (fc == 0) &&
        (int'(u_conv.sec % 64'(SEC_PER_DAY)) == d1)) begin
      fc    = $fopen("conv.csv", "w");
      fbits = $fopen("bits.csv", "w");
      $fwrite(fc, "step,dividend,divisor,quotient,remainder\n");
      $fwrite(fbits, "clock,rem,next_bit,trial,fits,rem_after,quotient_bits\n");
      conv_log = 1'b1;
    end
    else if (conv_log && (u_conv.busy == 1'b1)) begin
      if (u_conv.cnt == 6'd0) begin
        dividend = u_conv.quo;
      end
      if (u_conv.step == 3'd5) begin
        $fwrite(fbits, "%0d,%0d,%0d,%0d,%0d,%0d,%b\n", u_conv.cnt, u_conv.rem, u_conv.quo[63],
                u_conv.trial, u_conv.fits, u_conv.rem_n, u_conv.quo_n[7:0]);
      end
      if (u_conv.cnt == 6'd63) begin
        $fwrite(fc, "%0d,%0d,%0d,%0d,%0d\n", u_conv.step, dividend, u_conv.dvs, u_conv.quo_n,
                u_conv.rem_n);
        if (u_conv.step == 3'd5) begin
          $fclose(fc);
          $fclose(fbits);
          conv_log = 1'b0;
        end
      end
    end
  end

  //--------------------------------------
  // The loads of the presses: each moves the RTC by the press, less the
  // clocks from the read to the load. The RTC's next time without the
  // load, against the time it loads
  //--------------------------------------
  localparam longint NS_S = 1_000_000_000;
  localparam longint LOST_MIN = 36;  // 4 clocks, 9 or 10 ns each
  localparam longint LOST_MAX = 40;

  int     press_sec[$];  // the seconds each press adds, not loaded yet
  int     loads = 0;
  bit     load_q = 1'b0;
  longint next_ns;  // the RTC's time a clock on, had it not loaded
  longint lost;

  always @(posedge clk) begin
    if (load_q) begin  // the RTC holds the loaded time
      if (press_sec.size() == 0) begin
        $display("ERROR %0t: a load with no press waiting", $time);
        errors++;
      end
      else begin
        lost = next_ns + longint'(press_sec.pop_front()) * NS_S -
               (longint'(u_rtc.sec) * NS_S + longint'(u_rtc.nsec));
        $display("%0t: a press loaded: the clock lost %0d ns", $time, lost);
        if ((lost < LOST_MIN) || (lost > LOST_MAX)) begin
          $display("ERROR %0t: a press lost %0d ns, want %0d to %0d (4 clocks)", $time, lost,
                   LOST_MIN, LOST_MAX);
          errors++;
        end
      end
    end
    load_q = 1'b0;
    if ((srst_n == 1'b1) && (to_rtc.rtc.ctrl.load.value == 1'b1)) begin
      if (loads > 0) begin  // the first: the start time, after reset
        next_ns = longint'(u_rtc.ns_carry ? u_rtc.sec_inc : u_rtc.sec) * NS_S +
                  longint'(u_rtc.ns_carry ? u_rtc.ns_wrap : u_rtc.ns_sum);
        load_q  = 1'b1;
      end
      loads++;
    end
  end

  //--------------------------------------
  // The story: d0, d1; then the presses
  //--------------------------------------
  int d0;
  int d2;
  int d3;
  int want[$];

  task automatic wait_shown(int t, string what);
    fork
      begin
        wait (shown == t);
      end
      begin
        #600ms;
        $display("ERROR %0t: %s (%s) never shown", $time, what, hhmmss(t));
        errors++;
      end
    join_any
    disable fork;
  endtask

  // 2 to 3 frames later, a press: one clock of add_hour (hour = 1) or
  // add_min, in the 3rd (hour) or 4th (minute) clock after an RTC read
  task automatic press(bit hour);
    repeat (2 * HT * VT + (rnd() % (HT * VT))) @(posedge clk_pix);
    do begin
      @(posedge clk);  // the read clock is the one this edge ends
    end while (to_rtc.rtc.nsec.nsec.swacc != 1'b1);
    repeat (hour ? 1 : 2) @(posedge clk);
    press_sec.push_back(hour ? SEC_PER_HOUR : SEC_PER_MIN);
    if (hour) begin
      add_hour <= 1'b1;
    end
    else begin
      add_min <= 1'b1;
    end
    @(posedge clk);
    add_hour <= 1'b0;
    add_min  <= 1'b0;
  endtask

  initial begin
    d0 = int'(START_SEC % 64'(SEC_PER_DAY));
    d1 = (d0 + 1) % SEC_PER_DAY;
    d2 = (d1 + SEC_PER_HOUR) % SEC_PER_DAY;
    d3 = (d2 + SEC_PER_MIN) % SEC_PER_DAY;
    want.push_back(d0);
    want.push_back(d1);
    if (PRESSES) begin
      want.push_back(d2);
      want.push_back(d3);
    end
    $display("START %0d s + %0d ns: the RTC at %s, then %s", START_SEC, START_NSEC, hhmmss(d0),
             hhmmss(d1));

    wait_shown(d0, "the start time");
    wait_shown(d1, "the next second");
    if (PRESSES) begin
      press(1'b1);
      wait_shown(d2, "+ 1 hour");
      press(1'b0);
      wait_shown(d3, "+ 1 minute");
    end
    repeat (2 * HT * VT) @(posedge clk_pix);

    check("times shown", seq.size(), want.size());
    for (int i = 0; i < seq.size() && i < want.size(); i++) begin
      if (seq[i] != want[i]) begin
        $display("ERROR: time %0d shown %s, want %s", i, hhmmss(seq[i]), hhmmss(want[i]));
        errors++;
      end
    end
    check("presses not loaded", press_sec.size(), 0);
    check("loads: the start and one a press", loads, PRESSES ? 3 : 1);
    check("charset passes", passes[0], 1);
    check("clear passes", passes[1], 1);
    $display("%0d frames checked; times shown:%s", frames, times_str());
    $display("  passes: %0d characters, %0d clear, %0d time; %0d writes outside the blanking",
             passes[0], passes[1], passes[2], out_writes);
    $display("  the screen follows the RTC within %0.3f ms (limit %0.1f ms)", lag_max / 1ms,
             LAG_MAX / 1ms);
    $fclose(fw);
    if (errors == 0) begin
      $display("PASS");
    end
    else begin
      $display("FAIL: %0d error(s)", errors);
    end
    $finish;
  end

  function automatic string times_str();
    string s;
    s = "";
    foreach (seq[i]) begin
      s = {s, " ", hhmmss(seq[i])};
    end
    return s;
  endfunction

  //--------------------------------------
  // Waves, a time limit
  //--------------------------------------
  initial begin
    if (WAVES) begin
      $dumpfile("tb_clock.fst");
      $dumpvars(0, tb_clock);
      $dumpoff;
      wait (tod_now == d1);  // the RTC is at d1: its read, conversion, crossing
      wait (u_reader.state == 4'd2);  // S_READ
      $dumpon;
      repeat (500) @(posedge clk);
      $dumpoff;
      wait (u_painter.state == 3'd5);  // the draw pass of d1, in the next blanking
      repeat (20) @(posedge clk_pix);
      $dumpon;
      wait (u_painter.state == 3'd4);
      repeat (40) @(posedge clk_pix);
      $dumpoff;
    end
  end

  initial begin
    #1500ms;
    $display("FAIL: time limit");
    $finish;
  end

endmodule : tb_clock

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: wall clock: the RTC's time in big digits on HDMI
// -----------------------------------------------------------------------------
