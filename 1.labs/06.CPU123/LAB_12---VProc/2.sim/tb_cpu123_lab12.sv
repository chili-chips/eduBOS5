// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// CPU123 lab 12 bench: C drives the fake frame buffer of
// 1.labs/03.fake-frame-buffer, through VProc, before there is a CPU.
//
// VProc's bus (one access at a time: Addr, WE or RD, BE, DataOut; the
// bench answers with WRAck or RDAck and DataIn):
//   0x0000_0000 + 4 * word   the frame buffer's bus (a read: the data one
//                            clock later, so its RDAck one clock later)
//   0x8000_0000 STATUS       read: bit 0 vblank
//   0x8000_0004 PHASE        write: the program's step (2.sw/main.c)
//   0x8000_0008 ERRORS       write: what the program's read-back found
//   0x8000_000C FRAMES       read: frames begun so far
// The screen's x, y count here, as hdmi_backend counts them (MODE_SEL).
//
// It checks:
//  - every pixel of every frame from PHASE 1 on, as hdmi_backend takes it,
//    against the bench's own copy of the RAMs, made from the bus writes
//    (as 03.fake-frame-buffer's bench), the slow obvious way: tile =
//    x / 32, y / 24
//  - the text row: each frame shows the first line, "HELLO FROM C", until
//    a frame shows the second, "NO CPU NEEDED", and then only it; centred,
//    a letter always the same character, a space blank; every other tile
//    blank
//  - from PHASE 1 on, the program writes only in the blanking (vblank 1)
//  - the program's read-back: ERRORS 0; then PHASE 3
//
// DUMP=1: the first frame of each line as frame1.ppm, frame2.ppm.
// WAVES=1: tb_cpu123_lab12.fst, for WaveCrux (the first 200 us).
//==========================================================================

module tb_cpu123_lab12
  import hdmi_pkg::*;
  import ffb_pkg::*;
#(
    parameter int MODE_SEL = 1,     // hdmi_pkg::video_mode_e: 1280x720, reduced blanking
    parameter bit DUMP     = 1'b0,
    parameter bit WAVES    = 1'b0
);

  localparam video_mode_e MODE = video_mode_e'(MODE_SEL);
  localparam vmode_t T = vmode(MODE);
  localparam int HA = int'(T.h.active);
  localparam int HT = int'(T.h.total);
  localparam int VA = int'(T.v.active);
  localparam int VT = int'(T.v.total);
  localparam int COLS = FFB_COLS;
  localparam int ROWS = FFB_ROWS;
  localparam int TILE_W = FFB_TILE_W;
  localparam int TILE_H = FFB_TILE_H;
  localparam int N_CHARS = FFB_N_CHARS;
  localparam int COLOR_W = FFB_COLOR_W;
  localparam int AW = ffb_aw(COLS, ROWS, N_CHARS, TILE_W, TILE_H);
  localparam int DW = 3 * COLOR_W;
  localparam int COL_W = ffb_bits(COLS);
  localparam int PX_W = ffb_bits(TILE_W);
  localparam int PY_W = ffb_bits(TILE_H);
  localparam int ID_W = ffb_bits(N_CHARS);
  localparam int MAP_N = 1 << (ffb_bits(ROWS) + COL_W);
  localparam int CS_N = 1 << (ID_W + PY_W + PX_W);
  localparam int TEXT_ROW = 14;
  localparam string TEXT1 = "HELLO FROM C";
  localparam string TEXT2 = "NO CPU NEEDED";

  //--------------------------------------
  // Clock, reset, the screen's x, y
  //--------------------------------------
  logic clk = 1'b0;
  logic srst_n = 1'b0;
  pos_t x, y;
  initial begin
    forever #5ns clk = ~clk;
  end
  initial begin
    repeat (4) @(posedge clk);
    srst_n <= 1'b1;
  end
  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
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
  // The frame buffer
  //--------------------------------------
  pix_t          pix;
  logic          vblank;
  logic          req, we;
  logic [AW-1:0] addr;
  logic [DW-1:0] wdata, rdata;

  fake_frame_buffer #(
      .MODE (MODE)
  ) dut (
      .clk    (clk),
      .srst_n (srst_n),
      .x      (x),
      .y      (y),
      .pix    (pix),
      .vblank (vblank),
      .req    (req),
      .we     (we),
      .addr   (addr),
      .wdata  (wdata),
      .rdata  (rdata)
  );

  //--------------------------------------
  // VProc, and its bus to the frame buffer and the bench's registers
  //--------------------------------------
  logic        vp_we, vp_rd, vp_wack, vp_rack;
  logic [ 3:0] vp_be;
  logic [31:0] vp_addr, vp_wdat, vp_rdat;
  logic        done;  // the clock after an ack: VProc drops WE, RD
  logic        rd_pend;  // a frame buffer read: its data in this clock
  logic        acc, is_ffb;
  int          phase = 0, c_errors = -1, frames = 0;

  assign acc    = (vp_we | vp_rd) & ~done;
  assign is_ffb = ~vp_addr[31];
  assign req    = acc & is_ffb & (vp_we | ~rd_pend);  // a read: one clock of req
  assign we     = vp_we;
  assign addr   = vp_addr[AW+1:2];
  assign wdata  = vp_wdat[DW-1:0];

  always_ff @(posedge clk) begin
    done    <= vp_wack | vp_rack;
    rd_pend <= acc & vp_rd & is_ffb & ~rd_pend;
  end

  // the acks, from the clock's falling edge: VProc takes them at the next
  // rising edge
  always @(negedge clk) begin
    vp_wack = vp_we & ~done;
    vp_rack = vp_rd & ~done & (~is_ffb | rd_pend);
    if (is_ffb) begin
      vp_rdat = 32'(rdata);
    end
    else begin
      case (vp_addr[3:0])
        4'h0:    vp_rdat = {31'd0, vblank};
        4'hC:    vp_rdat = 32'(frames);
        default: vp_rdat = '0;
      endcase
    end
  end

  VProc #(
      .INT_WIDTH     (3),
      .DISABLE_DELTA (1)
  ) u_vproc (
      .Clk            (clk),
      .Addr           (vp_addr),
      .DataOut        (vp_wdat),
      .WE             (vp_we),
      .WRAck          (vp_wack),
      .BE             (vp_be),
      .DataIn         (vp_rdat),
      .RD             (vp_rd),
      .RDAck          (vp_rack),
      .Interrupt      (3'b000),
      .Update         (  /*LINT:OK*/),  // no delta cycles
      .UpdateResponse (1'b0),
      .Node           (4'd0)
  );

  //--------------------------------------
  // Checks
  //--------------------------------------
  int errors = 0;
  task automatic fail(string what);
    errors++;
    if (errors <= 20) begin
      $display("ERROR %0t: %s", $time, what);
    end
  endtask

  // the model: the bench's copy of the RAMs, from the bus writes
  logic [ID_W-1:0] map_sh[MAP_N];
  logic [  DW-1:0] cs_sh [ CS_N];
  int              writes = 0, late_writes = 0;
  always @(posedge clk) begin
    if (srst_n && req && we) begin
      writes++;
      if (addr[AW-1] == 1'b0) begin
        map_sh[int'(addr)%MAP_N] = wdata[ID_W-1:0];
      end
      else if (((int'(addr) >> PX_W) % (1 << PY_W)) < TILE_H) begin
        cs_sh[int'(addr)%CS_N] = wdata;
      end
      if ((phase >= 1) && !vblank) begin
        late_writes++;
        fail($sformatf("a write to 0x%04h out of the blanking (x %0d, y %0d)", addr, x, y));
      end
    end
    if (srst_n && acc && vp_we && !is_ffb && !done) begin
      case (vp_addr[3:0])
        4'h4:    phase <= int'(vp_wdat);
        4'h8:    c_errors <= int'(vp_wdat);
        default: fail($sformatf("a write to 0x%08h: no register there", vp_addr));
      endcase
    end
  end

  // 4 bits to 8, as the frame buffer does
  function automatic int up8(int c);
    int v;
    v = 0;
    for (int i = 0; i < 8; i++) begin
      v = v * 2 + ((c >> (COLOR_W - 1 - (i % COLOR_W))) & 1);
    end
    return v;
  endfunction

  function automatic pix_t model_pix(int px_x, int px_y);
    int   id, c;
    pix_t p;
    if ((px_x >= COLS * TILE_W) || (px_y >= ROWS * TILE_H)) begin
      return '0;
    end
    id  = int'(map_sh[(px_y / TILE_H) * (1 << COL_W) + px_x / TILE_W]);
    c   = int'(cs_sh[(id * (1 << PY_W) + px_y % TILE_H) * (1 << PX_W) + px_x % TILE_W]);
    p.r = color_t'(up8((c >> (2 * COLOR_W)) % (1 << COLOR_W)));
    p.g = color_t'(up8((c >> COLOR_W) % (1 << COLOR_W)));
    p.b = color_t'(up8(c % (1 << COLOR_W)));
    return p;
  endfunction

  // which line does the map show? 1, 2, or 0: neither, or more
  int letter_id[byte];  // a letter's character, the same in both lines
  function automatic int shows(string s);
    int c0;
    byte ch;
    c0 = (COLS - s.len()) / 2;
    for (int r = 0; r < ROWS; r++) begin
      for (int c = 0; c < COLS; c++) begin
        int id, i;
        id = int'(map_sh[r*(1<<COL_W)+c]);
        i  = c - c0;
        if ((r != TEXT_ROW) || (i < 0) || (i >= s.len())) begin
          if (id != 0) begin
            return 0;
          end
          continue;
        end
        ch = s[i];
        if (ch == " ") begin
          if (id != 0) begin
            return 0;
          end
        end
        else if (id == 0) begin
          return 0;
        end
        else if (letter_id.exists(ch) && (letter_id[ch] != id)) begin
          return 0;
        end
      end
    end
    for (int i = 0; i < s.len(); i++) begin  // it does: remember its letters
      ch = s[i];
      if (ch != " ") begin
        letter_id[ch] = int'(map_sh[TEXT_ROW*(1<<COL_W)+c0+i]);
      end
    end
    return 1;
  endfunction

  // the frames: from PHASE 1 on, every pixel; which line each shows
  int fd = 0, n_text1 = 0, n_text2 = 0, checked = 0;
  int frame_text;  // 1, 2 the frame's line
  always @(posedge clk) begin
    if (srst_n && (x == '0) && (y == '0)) begin
      frames++;
      if (fd != 0) begin
        $fclose(fd);
        fd = 0;
      end
      if (phase >= 1) begin
        frame_text = shows(TEXT1) ? 1 : shows(TEXT2) ? 2 : 0;
        if (frame_text == 0) begin
          fail($sformatf("frame %0d: the map shows neither line", frames));
        end
        else if ((frame_text == 1) && (n_text2 > 0)) begin
          fail($sformatf("frame %0d: the first line again", frames));
        end
        if (DUMP && (((frame_text == 1) && (n_text1 == 0)) ||
                     ((frame_text == 2) && (n_text2 == 0)))) begin
          fd = $fopen($sformatf("frame%0d.ppm", frame_text), "wb");
          $fwrite(fd, "P6\n%0d %0d\n255\n", HA, VA);
        end
        n_text1 += int'(frame_text == 1);
        n_text2 += int'(frame_text == 2);
        checked++;
      end
    end
    // the pixel for this x, y: out of the frame buffer in this clock
    if (srst_n && (checked > 0) && (int'(x) < HA) && (int'(y) < VA)) begin
      pix_t want;
      want = model_pix(int'(x), int'(y));
      if (pix !== want) begin
        fail($sformatf("frame %0d, pixel %0d, %0d: %06h, want %06h", frames, x, y, pix, want));
      end
      if (fd != 0) begin
        $fwrite(fd, "%c%c%c", pix.r, pix.g, pix.b);
      end
    end
  end

  initial begin
    if (WAVES) begin
      $dumpfile("tb_cpu123_lab12.fst");
      $dumpvars(0, tb_cpu123_lab12);
      #200us $dumpoff;
    end
  end

  initial begin
    wait (phase == 3);
    repeat (4) @(posedge clk);
    if (c_errors != 0) begin
      fail($sformatf("the program's read-back: %0d error(s)", c_errors));
    end
    if ((n_text1 == 0) || (n_text2 == 0)) begin
      fail($sformatf("frames: %0d with the first line, %0d with the second; want both", n_text1,
                     n_text2));
    end
    $display("lab 12: %0d bus writes from C; %0d frames checked, every pixel (%0d with the first",
             writes, checked, n_text1);
    $display("  line, %0d with the second); every write after the first line in the blanking",
             n_text2);
    if (errors == 0) begin
      $display("PASS");
    end
    else begin
      $display("FAIL: %0d error(s)", errors);
    end
    $finish;
  end

  initial begin
    #200ms;
    $display("FAIL: time out, phase %0d", phase);
    $finish;
  end

endmodule : tb_cpu123_lab12

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: CPU123 lab 12: VProc
// -----------------------------------------------------------------------------
