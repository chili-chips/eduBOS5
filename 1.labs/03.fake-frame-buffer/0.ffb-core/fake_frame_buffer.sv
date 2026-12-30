// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Fake frame buffer: a tile (character) frame buffer for hdmi_backend.
//   The screen is COLS x ROWS tiles of TILE_W x TILE_H pixels. Each tile
//   shows one of N_CHARS characters; each character is a TILE_W x TILE_H
//   picture in RGB with COLOR_W bits per colour. Two RAMs hold it all:
//
//     map      one character ID per tile           40x30 used, 2048 x 4 bit
//     charset  every pixel of every character      16 x 32x24 = 12288 x 12 bit
//
//   Defaults (ffb_pkg): 1280x720 = 40x30 tiles of 32x24, 16 characters,
//   RGB444: 152 Kbit, where a full 1280x720 RGB444 bitmap is 10.5 Mbit.
//
//   Two sides, one clock (the pixel clock):
//
//   Video side: hdmi_backend's x, y in, the pixel pix out, for that x, y in
//   the same clock, as the backend wants it. The RAMs answer one clock
//   after their address, and the charset address needs the map's answer,
//   so a pixel takes 2 clocks (LAT). The IP keeps its own tile counters
//   (px, col, py, row) LAT pixels ahead of x, y: it reads early, and the
//   pixel comes out just in time. The counters count; no divide by 24, no
//   multiply by 40: each RAM address is its counters side by side.
//
//   Writer side: one bus port for any writer (a HW FSM, a CPU through a
//   CSR or bus adapter), with one flat address map (ffb_pkg):
//     map      {1'b0, reserved, row, col}    ID in the low bits of the word
//     charset  {1'b1, reserved, id, py, px}  RGB in the low 3*COLOR_W bits
//   An access is one clock of req: we = 1 writes wdata, we = 0 reads. No
//   wait states, every req is taken; read data is on rdata in the next
//   clock and stays until the next read. A charset py of TILE_H or more is
//   not stored: a write there does nothing, a read gives 0. Reserved bits
//   are 0. The RAMs are true dual-port: port A is the writer's, port B the
//   video's.
//
//   vblank is 1 while the video side reads no RAM: from below the last
//   tile row to just before the next frame's first pixel. Update in the
//   blanking: a write in a clock with vblank = 1 shows whole in the next
//   frame; a write at another time shows at once, which can tear (half of
//   the change in one frame).
//==========================================================================

module fake_frame_buffer
  import hdmi_pkg::*;
  import ffb_pkg::*;
#(
    parameter video_mode_e MODE    = MODE_1280X720_RB2,  // the backend's: its totals, its screen
    parameter int          COLS    = FFB_COLS,           // tiles per row
    parameter int          ROWS    = FFB_ROWS,           // tile rows
    parameter int          TILE_W  = FFB_TILE_W,         // pixels per tile, across: a power of 2
    parameter int          TILE_H  = FFB_TILE_H,         // lines per tile
    parameter int          N_CHARS = FFB_N_CHARS,        // characters: a power of 2
    parameter int          COLOR_W = FFB_COLOR_W,        // bits per colour, 1..8

    localparam int AW = ffb_aw(COLS, ROWS, N_CHARS, TILE_W, TILE_H),  // bus address bits
    localparam int DW = 3 * COLOR_W                                   // bus word bits
) (
    input  logic          clk,     // the pixel clock
    input  logic          srst_n,  // reset, synchronized to clk (the backend's)

    // video side: hdmi_backend
    input  pos_t          x,       // the screen position being painted
    input  pos_t          y,
    output pix_t          pix,     // its colour, in the same clock
    output logic          vblank,  // 1: no RAM read now; update in the blanking

    // writer side: the bus
    input  logic          req,     // one access per clock
    input  logic          we,      // 1 write, 0 read
    input  logic [AW-1:0] addr,    // word address
    input  logic [DW-1:0] wdata,
    output logic [DW-1:0] rdata    // the clock after a read
);

  localparam vmode_t T = vmode(MODE);
  localparam int HT = int'(T.h.total);  // pixels per line, with the blanking
  localparam int VT = int'(T.v.total);  // lines per frame, with the blanking
  localparam int HA = int'(T.h.active);
  localparam int VA = int'(T.v.active);

  localparam int COL_W = ffb_bits(COLS);
  localparam int ROW_W = ffb_bits(ROWS);
  localparam int PX_W = ffb_bits(TILE_W);
  localparam int PY_W = ffb_bits(TILE_H);
  localparam int ID_W = ffb_bits(N_CHARS);
  localparam int MAP_AW = ROW_W + COL_W;  // map RAM: {row, col}
  localparam int CS_AW = PY_W + ID_W + PX_W;  // charset RAM: {py, id, px}
  localparam int CS_DEPTH = TILE_H * N_CHARS * TILE_W;  // py < TILE_H: no hole

  // The charset in banks of a power-of-two depth, picked by the top two
  // address bits. A tool builds such a bank from wide block RAM slices;
  // 12288 words in one piece took twelve 16K x 1 slices in Gowin.
  // Defaults: 3 banks of 4096 x 12, 3 block RAMs each
  localparam int BANK_W = 2;  // the bank: the top address bits
  localparam int BANK_AW = CS_AW - BANK_W;  // a word in its bank
  localparam int BANKS = (CS_DEPTH + (1 << BANK_AW) - 1) >> BANK_AW;  // ceiling: every word fits

  typedef logic [DW-1:0] word_t;  // a charset word: RGB

  typedef logic [BANK_W-1:0] bank_t;  // a bank's number

  localparam int LAT        = 2;             // clocks from the tile counters to pix
  localparam int X_LINE_END = HT - 1 - LAT;  // x when the counters start the next line

  //--------------------------------------
  // What the geometry must meet
  //--------------------------------------
  if ((1 << PX_W) != TILE_W) begin : g_bad_tile_w
    $error("fake_frame_buffer: TILE_W = %0d, a power of 2 needed", TILE_W);
  end
  if ((1 << ID_W) != N_CHARS) begin : g_bad_n_chars
    $error("fake_frame_buffer: N_CHARS = %0d, a power of 2 needed", N_CHARS);
  end
  if ((COLS * TILE_W > HA) || (ROWS * TILE_H > VA)) begin : g_bad_screen
    $error("fake_frame_buffer: %0d x %0d tiles do not fit the screen", COLS, ROWS);
  end
  if ((COLOR_W < 1) || (COLOR_W > 8) || (ID_W > DW)) begin : g_bad_color_w
    $error("fake_frame_buffer: COLOR_W = %0d, 1..8 needed, and an ID must fit a word", COLOR_W);
  end
  if (TILE_W <= LAT) begin : g_bad_lat
    $error("fake_frame_buffer: TILE_W = %0d, more than LAT = %0d needed", TILE_W, LAT);
  end

  //--------------------------------------
  // Video side, clock 0: the tile counters, LAT pixels ahead of x, y.
  // px, py: the pixel inside the tile; col, row: the tile. in_x, in_y: the
  // ahead position is on a tile (0: right of, or below, the last one; the
  // counters hold). They start each line when x is X_LINE_END: in the next
  // clock x + LAT is the first pixel of the next line
  //--------------------------------------
  logic [ PX_W-1:0] px;
  logic [COL_W-1:0] col;
  logic [ PY_W-1:0] py;
  logic [ROW_W-1:0] row;
  logic             in_x;
  logic             in_y;

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin  // the backend starts at x, y = 0, 0: we are LAT ahead
      px   <= PX_W'(LAT);
      col  <= '0;
      py   <= '0;
      row  <= '0;
      in_x <= 1'b1;
      in_y <= 1'b1;
    end
    else if (x == pos_t'(X_LINE_END)) begin  // next: a new line
      px   <= '0;
      col  <= '0;
      in_x <= 1'b1;
      if (y == pos_t'(VT - 1)) begin  // and a new frame
        py   <= '0;
        row  <= '0;
        in_y <= 1'b1;
      end
      else if (in_y == 1'b1) begin
        if (py == PY_W'(TILE_H - 1)) begin
          py <= '0;
          if (row == ROW_W'(ROWS - 1)) begin
            in_y <= 1'b0;  // below the last tile row
          end
          else begin
            row <= row + 1'b1;
          end
        end
        else begin
          py <= py + 1'b1;
        end
      end
    end
    else if (in_x == 1'b1) begin
      if (px == PX_W'(TILE_W - 1)) begin
        px <= '0;
        if (col == COL_W'(COLS - 1)) begin
          in_x <= 1'b0;  // right of the last tile
        end
        else begin
          col <= col + 1'b1;
        end
      end
      else begin
        px <= px + 1'b1;
      end
    end
  end

  assign vblank = ~in_y;

  //--------------------------------------
  // The RAMs: port A the writer's (write, else read), port B the video's
  //--------------------------------------
  // port A: the bus address in its fields
  logic                region;  // 0 map, 1 charset
  logic  [   PX_W-1:0] a_px;
  logic  [   PY_W-1:0] a_py;
  logic  [   ID_W-1:0] a_id;
  logic                a_cs_ok;  // a_py < TILE_H: a stored line
  logic                map_a_en;
  logic                cs_a_en;
  logic  [ MAP_AW-1:0] map_a_addr;
  logic  [  CS_AW-1:0] cs_a_addr;
  logic  [   ID_W-1:0] map_a_rdata;
  word_t               cs_a_rdata;
  bank_t               cs_a_bank;  // the charset bank
  logic  [BANK_AW-1:0] cs_a_off;  // the word in it

  assign region     = addr[AW-1];
  assign a_px       = addr[PX_W-1:0];
  assign a_py       = addr[PX_W+:PY_W];
  assign a_id       = addr[PX_W+PY_W+:ID_W];
  assign a_cs_ok    = (a_py < PY_W'(TILE_H));
  assign map_a_addr = addr[MAP_AW-1:0];
  assign cs_a_addr  = {a_py, a_id, a_px};  // the bus's {id, py, px}, py on top: no hole
  assign map_a_en   = req & ~region;
  assign cs_a_en    = req & region & a_cs_ok;
  assign cs_a_bank  = cs_a_addr[CS_AW-1-:BANK_W];
  assign cs_a_off   = cs_a_addr[BANK_AW-1:0];

  // the map RAM; the charset banks are below, with the video's port
  logic [ID_W-1:0] map_mem[1 << MAP_AW];  // {row, col}

  always_ff @(posedge clk) begin
    if (map_a_en == 1'b1) begin
      if (we == 1'b1) begin
        map_mem[map_a_addr] <= wdata[ID_W-1:0];
      end
      else begin
        map_a_rdata <= map_mem[map_a_addr];
      end
    end
  end

  // read data: the region, the line check and the bank of the read, one
  // clock later. The bank picks among the banks' read registers
  logic  rd_cs;
  logic  rd_cs_ok;
  bank_t rd_bank;
  word_t cs_a_q   [BANKS];  // each bank's port A read

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      rd_cs    <= 1'b0;
      rd_cs_ok <= 1'b0;
      rd_bank  <= '0;
    end
    else if ((req == 1'b1) && (we == 1'b0)) begin
      rd_cs    <= region;
      rd_cs_ok <= a_cs_ok;
      rd_bank  <= cs_a_bank;
    end
  end

  assign cs_a_rdata = cs_a_q[rd_bank];

  always_comb begin
    if (rd_cs == 1'b0) begin
      rdata = DW'(map_a_rdata);
    end
    else if (rd_cs_ok == 1'b1) begin
      rdata = cs_a_rdata;
    end
    else begin
      rdata = '0;
    end
  end

  //--------------------------------------
  // Video side, clock 1: the map gives the tile's character ID. Clock 2:
  // the charset gives its pixel. px, py and the on-a-tile flag follow
  // the reads, so they stay with their pixel.
  // A bus write wins: in its clock the video read of that RAM waits (its
  // data stays). Only a write outside the blanking can meet a read, and
  // that one tears anyway. So the two ports never read and write in the
  // same clock, and the RAM needs no read-first logic around it
  //--------------------------------------
  logic  [ID_W-1:0] id;
  logic  [PX_W-1:0] px_q;
  logic  [PY_W-1:0] py_q;
  logic             vis_q;
  logic             vis_qq;
  word_t            rgb;
  logic             map_a_wr;
  logic             cs_a_wr;

  assign map_a_wr = map_a_en & we;
  assign cs_a_wr  = cs_a_en & we;

  // the charset address of the video's read, and its bank one clock later
  logic  [  CS_AW-1:0] cs_v_addr;
  bank_t               cs_v_bank;
  logic  [BANK_AW-1:0] cs_v_off;
  bank_t               v_bank;
  word_t               cs_v_q    [BANKS];  // each bank's port B read

  assign cs_v_addr = {py_q, id, px_q};
  assign cs_v_bank = cs_v_addr[CS_AW-1-:BANK_W];
  assign cs_v_off  = cs_v_addr[BANK_AW-1:0];

  always_ff @(posedge clk) begin
    if (map_a_wr == 1'b0) begin
      id <= map_mem[{row, col}];
    end
  end

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      v_bank <= '0;
    end
    else if (cs_a_wr == 1'b0) begin
      v_bank <= cs_v_bank;
    end
  end

  assign rgb = cs_v_q[v_bank];

  // the charset banks: port A the bus's, port B the video's. Both read
  // into a register, the mux comes after it
  for (genvar b = 0; b < BANKS; b++) begin : g_cs_bank
    word_t cs_mem[1 << BANK_AW];  // {py, id, px}, from b x 2^BANK_AW on
    logic  a_en;
    word_t a_q;
    word_t v_q;

    assign a_en = cs_a_en & (cs_a_bank == bank_t'(b));

    always_ff @(posedge clk) begin
      if (a_en == 1'b1) begin
        if (we == 1'b1) begin
          cs_mem[cs_a_off] <= wdata;
        end
        else begin
          a_q <= cs_mem[cs_a_off];
        end
      end
    end

    always_ff @(posedge clk) begin
      if (cs_a_wr == 1'b0) begin
        v_q <= cs_mem[cs_v_off];
      end
    end

    assign cs_a_q[b] = a_q;
    assign cs_v_q[b] = v_q;
  end : g_cs_bank

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      px_q   <= '0;
      py_q   <= '0;
      vis_q  <= 1'b0;
      vis_qq <= 1'b0;
    end
    else begin
      px_q   <= px;
      py_q   <= py;
      vis_q  <= in_x & in_y;
      vis_qq <= vis_q;
    end
  end

  // a colour of COLOR_W bits to 8: its bits again and again (4'hA ->
  // 8'hAA), so full scale stays full scale (4'hF -> 8'hFF)
  function automatic color_t expand(logic [COLOR_W-1:0] c);
    color_t e;
    for (int i = 0; i < 8; i++) begin
      e[7-i] = c[COLOR_W-1-(i%COLOR_W)];
    end
    return e;
  endfunction : expand

  always_comb begin
    if (vis_qq == 1'b1) begin
      pix.r = expand(rgb[2*COLOR_W+:COLOR_W]);
      pix.g = expand(rgb[COLOR_W+:COLOR_W]);
      pix.b = expand(rgb[0+:COLOR_W]);
    end
    else begin
      pix = '0;  // off the tiles: black
    end
  end

endmodule : fake_frame_buffer

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: fake frame buffer: a tile frame buffer for HDMI
// -----------------------------------------------------------------------------
