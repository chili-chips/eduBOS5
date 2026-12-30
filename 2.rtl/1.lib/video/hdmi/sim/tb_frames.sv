// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Frame bench: runs a lab's top (module top) for FRAMES frames and writes
// the pictures it sends, for the labs' READMEs (PICS=1 run-sim.sh). Not a
// timing check: tb_hdmi.sv is the lab's bench.
//
// At each pixel clock it takes the three TMDS symbols the back end sends
// (u_hdmi.tmds), decodes them as a monitor would, and puts the pixel at
// the x, y it was painted for (two clocks earlier: the back end's
// pipeline). Every decoded pixel is checked against what the front end
// painted (pix, two clocks earlier); a control symbol in the visible part,
// or a data symbol in the blanking, is an error too. PASS or FAIL at the
// end.
//
// Frame f (0: the first whole frame after reset) is written to
// <OUT>_<f>.ppm (binary PPM, P6) when f = FIRST + k * STEP; every frame
// adds a line to <OUT>.txt: f, led_n (LED5..LED0, 0 lights), btn (S2, S1),
// as they were at the frame's last visible pixel. The buttons follow S1,
// S2: bit f held during frame f (from its frame_done on, as a player
// would press them while the frame is shown).
//==========================================================================

module tb_frames
  import hdmi_pkg::*;
#(
    parameter int           MODE_SEL = 1,        // hdmi_pkg::video_mode_e
    parameter int           FRAMES   = 4,        // whole frames to run
    parameter int           FIRST    = 0,        // the first frame to write
    parameter int           STEP     = 1,        // then every STEP-th
    parameter logic [511:0] S1       = '0,       // bit f: S1 held in frame f
    parameter logic [511:0] S2       = '0,       // bit f: S2 held in frame f
    parameter string        OUT      = "frame"
);

  localparam video_mode_e MODE = video_mode_e'(MODE_SEL);
  localparam vmode_t      T    = vmode(MODE);
  localparam int          HA   = int'(T.h.active);
  localparam int          VA   = int'(T.v.active);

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

  // TMDS decoding, as in tb_hdmi.sv
  function automatic bit is_ctl(logic [9:0] s);
    return (s == 10'b11_0101_0100) || (s == 10'b00_1010_1011) || (s == 10'b01_0101_0100)
        || (s == 10'b10_1010_1011);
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

  int   frame = -1;  // the frame being sent; -1: before the first whole one
  int   errors = 0;
  int   fd = 0;  // the PPM being written
  int   log_fd;
  pos_t x1;  // x, y one and two clocks ago
  pos_t y1;
  pos_t x2;
  pos_t y2;
  pix_t pix1;  // what the front end painted, one and two clocks ago
  pix_t pix2;
  bit   ok1 = 1'b0;  // x1, y1, pix1 are valid (out of reset)
  bit   ok2 = 1'b0;  // x2, y2, pix2 are

  initial begin
    log_fd = $fopen({OUT, ".txt"}, "w");
    btn    = {S2[0], S1[0]};
  end

  always @(posedge dut.u_hdmi.clk_pix) begin
    logic [2:0][9:0] s;
    pix_t            got;
    bit              vis;
    s = dut.u_hdmi.tmds;
    if (dut.u_hdmi.srst_n == 1'b0) begin  // in reset: x, y stand at 0
      ok1 = 1'b0;
    end
    else if (ok2) begin
      vis = (x2 < pos_t'(HA)) && (y2 < pos_t'(VA));
      if ((x2 == '0) && (y2 == '0)) begin  // a frame starts
        frame++;
        if ((frame >= FIRST) && ((frame - FIRST) % STEP == 0) && (frame < FRAMES)) begin
          fd = $fopen($sformatf("%s_%0d.ppm", OUT, frame), "wb");
          $fwrite(fd, "P6\n%0d %0d\n255\n", HA, VA);
        end
      end
      if (frame >= 0) begin
        if (vis) begin
          if (is_ctl(s[0]) || is_ctl(s[1]) || is_ctl(s[2])) begin
            error($sformatf("x %0d, y %0d: a control symbol in the visible part", x2, y2));
          end
          got = {data_of(s[2]), data_of(s[1]), data_of(s[0])};
          if (got != pix2) begin
            error($sformatf("x %0d, y %0d: decoded %06h, painted %06h", x2, y2, got, pix2));
          end
          if (fd != 0) begin
            $fwrite(fd, "%c%c%c", got.r, got.g, got.b);
          end
          if ((x2 == pos_t'(HA - 1)) && (y2 == pos_t'(VA - 1))) begin  // its last pixel
            if (fd != 0) begin
              $fclose(fd);
              fd = 0;
            end
            $fdisplay(log_fd, "%0d %b %b", frame, led_n, btn);
            if (frame == FRAMES - 1) begin
              $fclose(log_fd);
              if (errors == 0) begin
                $display("PASS: %0d frames, every pixel as painted", FRAMES);
              end
              else begin
                $display("FAIL: %0d error(s)", errors);
              end
              $finish;
            end
          end
        end
        else if (!is_ctl(s[0]) || !is_ctl(s[1]) || !is_ctl(s[2])) begin
          error($sformatf("x %0d, y %0d: a data symbol in the blanking", x2, y2));
        end
      end
    end
    ok2  = ok1 & (dut.u_hdmi.srst_n == 1'b1);
    ok1  = (dut.u_hdmi.srst_n == 1'b1);
    x2   = x1;
    y2   = y1;
    pix2 = pix1;
    x1   = dut.u_hdmi.x;
    y1   = dut.u_hdmi.y;
    pix1 = dut.u_hdmi.pix;
  end

  // the buttons: frame f's bits from its frame_done on (the frame before
  // it is done; frame 0's from the start)
  always @(posedge dut.u_hdmi.clk_pix) begin
    int f;
    if (dut.u_hdmi.frame_done == 1'b1) begin
      f   = frame + 1;
      btn = (f < 512) ? {S2[f], S1[f]} : 2'b00;
    end
  end

  task automatic error(string what);
    errors++;
    if (errors <= 10) begin
      $display("ERROR %0t: %s", $time, what);
    end
  endtask

  initial begin
    #((FRAMES + 2) * 20ms);
    $display("FAIL: time limit, %0d frames", frame + 1);
    $finish;
  end

endmodule : tb_frames

// -----------------------------------------------------------------------------
// Project:     eduBOS5 HDMI labs
// Description: HDMI video on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
