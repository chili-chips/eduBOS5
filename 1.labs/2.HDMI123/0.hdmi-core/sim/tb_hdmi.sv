// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// HDMI bench: runs a lab's top (module top) in video mode MODE_SEL and
// checks what comes out of its HDMI pins, as a monitor would see it.
//
// It recovers the bits from the pins: a symbol starts at each rising edge
// of the TMDS clock (hdmi_clk_p), and each of its 10 bits is sampled in
// the middle of its bit time (a tenth of the clock period). Then it
// decodes the symbols (control: syncs; data: pixels) and checks, for
// FRAMES whole frames:
//   - the pixel clock: as the PLL settings give it, and within 1% of the
//     standard's; the frame rate within 59.5 to 60.5 Hz
//   - H: the line length, the sync pulse width and polarity, the visible
//     pixels per line, the front porch
//   - V: the frame length in lines, the sync pulse width and polarity,
//     the visible lines, the front porch
//   - CHECK_PATTERN=1 (the test pattern labs): the white frame on the
//     outermost pixels, and the black bar next to its right edge
//   - every symbol of the three channels is a control symbol, or all
//     three are data; the running disparity (DC balance) stays within 16
// Before that, the mode's numbers in hdmi_pkg against the bench's own
// table of the standards, and the PLL settings against the GW2AR-18's
// limits (PFD, VCO, CLKOUT).
// PRESS_S2: from frame PRESS_S2 to PRESS_S2 + 5 the bench holds S2 (-1:
// never). WAVES=1: an FST (tb_hdmi.fst), for WaveCrux, of the first 3
// lines after the first V sync and from the last visible line of that
// frame to the end of the next V sync.
//==========================================================================

module tb_hdmi
  import hdmi_pkg::*;
#(
    parameter int MODE_SEL      = 1,   // hdmi_pkg::video_mode_e
    parameter int FRAMES        = 2,   // whole frames to check
    parameter bit CHECK_PATTERN = 1'b0,
    parameter int PRESS_S2      = -1,
    parameter bit WAVES         = 1'b0
);

  localparam video_mode_e MODE = video_mode_e'(MODE_SEL);
  localparam vmode_t      T    = vmode(MODE);
  localparam int          HA   = int'(T.h.active);
  localparam int          HT   = int'(T.h.total);
  localparam int          VA   = int'(T.v.active);
  localparam int          VT   = int'(T.v.total);

  logic       clk_27;
  logic [1:0] btn;
  logic [5:0] led_n;
  logic       hdmi_clk_p;
  logic       hdmi_clk_n;
  logic [2:0] hdmi_dat_p;
  logic [2:0] hdmi_dat_n;

  top #(
      .MODE (MODE)
  ) dut (
      .clk_27     (clk_27),
      .btn        (btn),
      .led_n      (led_n),
      .hdmi_clk_p (hdmi_clk_p),
      .hdmi_clk_n (hdmi_clk_n),
      .hdmi_dat_p (hdmi_dat_p),
      .hdmi_dat_n (hdmi_dat_n)
  );

  initial begin
    clk_27 = 1'b0;
    forever begin
      #18.518ns clk_27 = ~clk_27;
    end
  end

  //--------------------------------------
  // TMDS decoding
  //--------------------------------------
  function automatic int ctl_of(logic [9:0] s);  // 0..3, or -1: a data symbol
    unique case (s)
      10'b11_0101_0100: begin
        return 0;
      end
      10'b00_1010_1011: begin
        return 1;
      end
      10'b01_0101_0100: begin
        return 2;
      end
      10'b10_1010_1011: begin
        return 3;
      end
      default: begin
        return -1;
      end
    endcase
  endfunction

  function automatic logic [7:0] data_of(logic [9:0] s);
    logic [7:0] q;
    logic [7:0] d;
    q    = s[9] ? ~s[7:0] : s[7:0];
    d[0] = q[0];
    for (int i = 1; i < 8; i++) begin
      d[i] = s[8] ? (q[i] ^ q[i-1]) : ~(q[i] ^ q[i-1]);
    end
    return d;
  endfunction

  function automatic int ones_minus_zeros(logic [9:0] s);
    int n;
    n = 0;
    for (int i = 0; i < 10; i++) begin
      n += s[i] ? 1 : -1;
    end
    return n;
  endfunction

  //--------------------------------------
  // Checks
  //--------------------------------------
  int errors = 0;

  task automatic check(string what, int got, int want);
    if (got != want) begin
      errors++;
      if (errors <= 20) begin
        $display("ERROR %0t: %s: %0d, want %0d", $time, what, got, want);
      end
    end
  endtask

  realtime t_last = 0;
  realtime tpix = 0;
  int      syms = 0;          // symbols decoded

  int      vs_edges = 0;      // vertical syncs seen
  int      line_len = 0;      // symbols since the last H sync start
  int      hs_len = 0;        // H sync pulse, so far
  int      vs_len = 0;        // V sync pulse, so far, in symbols
  int      run = 0;           // visible symbols in a row, so far
  int      since_run = -1;    // symbols since the last visible one; -1: none yet
  int      lines = -1;        // H syncs since the last V sync start; -1: no V sync yet
  int      runs = 0;          // visible lines since the last V sync start
  int      line_of_frame = 0; // visible line number in the frame
  int      disp[3] = '{0, 0, 0};
  int      max_disp = 0;
  bit      hs_q = 1'b0;
  bit      vs_q = 1'b0;
  bit      ready = 1'b0;      // the first symbols are seen
  bit      run_ended = 1'b0;  // a visible run ended in this line

  logic [2:0][9:0] sym;
  logic [2:0][7:0] run_first;   // pixel 0 of the current line
  logic [2:0][7:0] run_prev;    // the pixel before the last one seen
  logic [2:0][7:0] run_last;    // the last pixel seen
  logic [2:0][7:0] run_mid;     // the middle pixel

  always @(posedge hdmi_clk_p) begin
    realtime now;
    realtime tbit;
    now = $realtime;
    if (t_last > 0) begin
      tpix = now - t_last;
    end
    t_last = now;
    if (tpix > 0) begin
      tbit = tpix / 10.0;
      #(tbit / 2.0);
      for (int k = 0; k < 10; k++) begin
        for (int c = 0; c < 3; c++) begin
          sym[c][k] = hdmi_dat_p[c];
        end
        if (k < 9) begin
          #(tbit);
        end
      end
      take(sym);
    end
  end

  task automatic take(logic [2:0][9:0] s);
    int  ctl0;
    bit  visible;
    bit  hs;
    bit  vs;
    ctl0    = ctl_of(s[0]);
    visible = (ctl0 < 0);
    syms++;
    if (syms < 4) begin  // the first symbols may come from before the reset
      return;
    end
    if (visible) begin
      if ((ctl_of(s[1]) >= 0) || (ctl_of(s[2]) >= 0)) begin
        check("a control symbol on channel 1 or 2 while channel 0 has data", 1, 0);
      end
    end
    else if ((ctl_of(s[1]) != 0) || (ctl_of(s[2]) != 0)) begin
      check("channels 1, 2 in the blanking: control symbol 0", 0, 1);
    end

    hs = visible ? ~T.h.pol : ctl0[0];
    vs = visible ? ~T.v.pol : ctl0[1];

    // H sync
    line_len++;
    if (hs == T.h.pol) begin
      hs_len++;
      if (hs_q != T.h.pol) begin  // a line starts here
        if (ready && (lines >= 0)) begin
          check("line length (pixels)", line_len, HT);
          if (run_ended) begin  // a visible line: its front porch
            check("H front porch (pixels)", since_run, int'(T.h.front));
          end
        end
        line_len  = 0;
        run_ended = 1'b0;
        if (lines >= 0) begin
          lines++;
        end
      end
    end
    else if (hs_q == T.h.pol) begin
      if (ready) begin
        check("H sync width (pixels)", hs_len, int'(T.h.sync));
      end
      hs_len = 0;
    end

    // visible pixels
    if (visible) begin
      for (int c = 0; c < 3; c++) begin
        run_prev[c] = run_last[c];
        run_last[c] = data_of(s[c]);
        if (run == 0) begin
          run_first[c] = run_last[c];
        end
        if (run == HA / 2) begin
          run_mid[c] = run_last[c];
        end
        disp[c] += ones_minus_zeros(s[c]);
        if (disp[c] > max_disp) begin
          max_disp = disp[c];
        end
        if (-disp[c] > max_disp) begin
          max_disp = -disp[c];
        end
      end
      run++;
      since_run = 0;
    end
    else begin
      disp = '{0, 0, 0};
      if (run > 0) begin  // a visible line ended
        if (ready && (lines >= 0)) begin
          check("visible pixels per line", run, HA);
          if (CHECK_PATTERN) begin
            line_end_checks();
          end
          line_of_frame++;
        end
        runs++;
        run       = 0;
        run_ended = 1'b1;
      end
      if (since_run >= 0) begin
        since_run++;
      end
    end

    // V sync
    if (vs == T.v.pol) begin
      vs_len++;
      if (vs_q != T.v.pol) begin  // a frame starts here
        if (ready && (lines >= 0)) begin
          check("frame length (lines)", lines, VT);
          check("visible lines", runs, VA);
          // blank pixels from the last visible one to the V sync (since_run
          // counts this one too)
          check("V front porch (pixels)", since_run - 1, (HT - HA) + int'(T.v.front) * HT);
        end
        vs_edges++;
        lines         = 0;
        runs          = 0;
        line_of_frame = 0;
        if (vs_edges > FRAMES) begin
          finish();
        end
      end
    end
    else if (vs_q == T.v.pol) begin
      if (ready) begin
        check("V sync width (pixels)", vs_len, int'(T.v.sync) * HT);
      end
      vs_len = 0;
    end

    // hs_len and vs_len count from a real edge only
    if (!ready && (hs != T.h.pol) && (vs != T.v.pol)) begin
      ready = 1'b1;
    end
    hs_q = hs;
    vs_q = vs;
  endtask

  // the test pattern: the white frame, the black bar inside its right edge
  task automatic line_end_checks();
    bit first_white;
    bit last_white;
    bit prev_black;
    bit mid_white;
    first_white = (run_first == '1);
    last_white  = (run_last == '1);
    prev_black  = (run_prev == '0);
    mid_white   = (run_mid == '1);
    check("pattern: the leftmost pixel is white", int'(first_white), 1);
    check("pattern: the rightmost pixel is white", int'(last_white), 1);
    if ((line_of_frame == 0) || (line_of_frame == VA - 1)) begin
      check("pattern: the top and bottom lines are white", int'(mid_white), 1);
    end
    else if (line_of_frame < VA * 3 / 5) begin
      check("pattern: the pixel left of the right edge is in the black bar", int'(prev_black),
            1);
    end
  endtask

  task automatic finish();
    real f_mhz;
    real f_pll;
    real fps;
    f_mhz = 1000.0 / tpix;
    f_pll = 27.0 * (dut.u_hdmi.u_pll.FBDIV_SEL + 1) / (dut.u_hdmi.u_pll.IDIV_SEL + 1) / 5.0;
    fps   = f_mhz * 1.0e6 / (HT * VT);
    $display("mode %s: %0dx%0d, total %0dx%0d; pixel clock %.3f MHz (PLL %.3f, standard %.3f),",
             MODE.name(), HA, VA, HT, VT, f_mhz, f_pll, real'(T.pix_khz) / 1000.0);
    $display("  %.2f Hz; %0d frames checked; largest running disparity %0d", fps, FRAMES,
             max_disp);
    if ((f_mhz < f_pll * 0.995) || (f_mhz > f_pll * 1.005)) begin
      check("pixel clock: as the PLL settings give it", 0, 1);
    end
    if ((f_mhz * 1000.0 < real'(T.pix_khz) * 0.99) || (f_mhz * 1000.0 > real'(T.pix_khz) * 1.01))
    begin
      check("pixel clock: within 1% of the standard's", 0, 1);
    end
    if ((fps < 59.5) || (fps > 60.5)) begin
      check("frame rate: 59.5 to 60.5 Hz", 0, 1);
    end
    // DC balance: the encoder keeps the running disparity of a line small
    // (its counter holds -16..14); an encoder that picks the wrong
    // inversion lets it grow with the line
    if (max_disp > 16) begin
      check("running disparity within +-16", max_disp, 16);
    end
    if (errors == 0) begin
      $display("PASS");
    end
    else begin
      $display("FAIL: %0d error(s)", errors);
    end
    $finish;
  endtask

  //--------------------------------------
  // The mode and the PLL against numbers of our own: the standards'
  // (CEA-861 VIC 4; VESA CVT-RB v2 at 60 Hz) and the GW2AR-18 C8/I7 PLL
  // limits (DS226, table 3-19)
  //--------------------------------------
  // H active, front porch, sync, back porch, polarity, then the same for V,
  // then the pixel clock in kHz
  function automatic void standard(video_mode_e m, output int r[11]);
    unique case (m)
      MODE_1280X720_CEA: begin
        r = '{1280, 110, 40, 220, 1, 720, 5, 5, 20, 1, 74_250};
      end
      MODE_1280X720_RB2: begin
        r = '{1280, 8, 32, 40, 1, 720, 7, 8, 6, 0, 60_466};
      end
      MODE_1024X768_RB2: begin
        r = '{1024, 8, 32, 40, 1, 768, 8, 8, 6, 0, 52_330};
      end
      MODE_800X600_RB2: begin
        r = '{800, 8, 32, 40, 1, 600, 4, 8, 6, 0, 32_630};
      end
      default: begin
        r = '{1280, 8, 32, 40, 1, 960, 14, 8, 6, 0, 80_621};
      end
    endcase
  endfunction

  initial begin
    int  r[11];
    real pfd;
    real clkout;
    real vco;
    standard(MODE, r);
    check("standard: H active", int'(T.h.active), r[0]);
    check("standard: H front porch", int'(T.h.front), r[1]);
    check("standard: H sync", int'(T.h.sync), r[2]);
    check("standard: H total", HT, r[0] + r[1] + r[2] + r[3]);
    check("standard: H sync polarity", int'(T.h.pol), r[4]);
    check("standard: V active", int'(T.v.active), r[5]);
    check("standard: V front porch", int'(T.v.front), r[6]);
    check("standard: V sync", int'(T.v.sync), r[7]);
    check("standard: V total", VT, r[5] + r[6] + r[7] + r[8]);
    check("standard: V sync polarity", int'(T.v.pol), r[9]);
    check("standard: pixel clock (kHz)", int'(T.pix_khz), r[10]);

    pfd    = 27.0 / (dut.u_hdmi.u_pll.IDIV_SEL + 1);
    clkout = pfd * (dut.u_hdmi.u_pll.FBDIV_SEL + 1);
    vco    = clkout * dut.u_hdmi.u_pll.ODIV_SEL;
    $display("PLL: PFD %.3f MHz, VCO %.3f MHz, CLKOUT %.3f MHz", pfd, vco, clkout);
    if ((pfd < 3.0) || (pfd > 500.0)) begin
      check("PLL: PFD within 3 to 500 MHz", 0, 1);
    end
    if ((vco < 500.0) || (vco > 1250.0)) begin
      check("PLL: VCO within 500 to 1250 MHz", 0, 1);
    end
    if (clkout > 625.0) begin
      check("PLL: CLKOUT up to 625 MHz", 0, 1);
    end
  end

  //--------------------------------------
  // Buttons, waves, a time limit
  //--------------------------------------
  initial begin
    btn = '0;
    if (PRESS_S2 >= 0) begin
      wait (vs_edges == PRESS_S2);
      btn[1] = 1'b1;
      wait (vs_edges == PRESS_S2 + 5);
      btn[1] = 1'b0;
    end
  end

  initial begin
    if (WAVES) begin
      $dumpfile("tb_hdmi.fst");
      $dumpvars(0, tb_hdmi);
      $dumpoff;
      wait (lines == 0);  // the first V sync: from there, 3 lines
      $dumpon;
      wait (lines == 3);
      $dumpoff;
      wait (line_of_frame == VA - 1);  // the last visible line to the end of the next V sync
      $dumpon;
      wait (vs_edges == 2);
      wait (vs_len == 0);
      $dumpoff;
    end
  end

  initial begin
    #((FRAMES + 2) * 20ms);
    $display("FAIL: time limit, %0d V syncs seen", vs_edges);
    $finish;
  end

endmodule : tb_hdmi

// -----------------------------------------------------------------------------
// Project:     eduBOS5 HDMI labs
// Description: HDMI video on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
