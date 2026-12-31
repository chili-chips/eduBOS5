// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The instruction cache of eduSOC (PLUS_ICACHE): code in the SDRAM,
//   fetched through a small copy on the chip. Direct-mapped: each line of
//   the SDRAM has one place, its set; a tag per set says which line is
//   there. Lab 18 of CPU123.
//
//   The lines live in IMEM: its top ICACHE_KB are the cache's data, a slot
//   per set (imem.sv, ICACHE_WORDS). The core fetches from IMEM alone. A
//   fetch from the SDRAM reads its line's slot there (rcache), and this
//   block reads the set's tag beside it. rrdy says the word IMEM gave is the
//   one asked for: the set held the line (a hit). Else the core waits (need,
//   its WAIT4REGS) and the cache fills the line from the SDRAM, a word a
//   request on mem. Each word goes into its slot a clock after it came,
//   over IMEM's write port (line_wr); the tag goes in with the last. Then
//   IMEM reads again.
//
//   The tags: a block RAM, one per set, its line's upper address bits and
//   a valid bit. Port A reads the set of the fetch, port B the set of the
//   next line. A block RAM, not LUT RAM: SETS is over 64 (the ram rule).
//
//   PLUS_RVC: a 32-bit instruction may start at the last halfword of a
//   line. Its upper half is then the first halfword of the next line, the
//   next slot in IMEM. It is a hit only if the next set holds the next line
//   too; if not, that line fills first. A 16-bit instruction there needs
//   only its own line (rquad).
//
//   At reset (the CPU's) every tag is cleared, a set a clock (SWEEP):
//   the cache starts empty, whatever IMEM held before. fence.i (flush)
//   sweeps the same way: code the CPU wrote to the SDRAM is then fetched
//   anew.
//==========================================================================

module icache
  import soc_pkg::*;
  import edubos5_pkg::rvc_quadrant_t;
  import edubos5_pkg::NOT_RVC;
#(
    parameter int ICACHE_KB   = 4,  // the data: 1, 2, 4 or 8 KB
    parameter int ICACHE_LINE = 8,  // bytes a line: 8, 16 or 32

    // 1: a fetch may start at any halfword (eduBOS5's PLUS_RVC)
    parameter bit PLUS_RVC = 1'b0,

    // IMEM's size: the lines are its top ICACHE_KB
    parameter int NUM_WORDS_IMEM = IMEM_WORDS
) (
    input  logic          arst_n,   // the CPU's reset: all lines go

    // the fetch: beside IMEM's port A
    input  logic          rvld,     // IMEM reads this clock
    input  soc_addr_t     raddr,    // a word in the SDRAM page
    input  logic          rhalf,    // PLUS_RVC: from raddr's upper half on
    input  rvc_quadrant_t rquad,    // PLUS_RVC: the quadrant of the halfword IMEM gave
    output logic          rrdy,     // IMEM's word is the one of the last read
    input  logic          need,     // the core waits for it: a miss fills its line
    input  logic          flush,    // fence.i: every line goes

    output imem_wr_t      line_wr,  // a fill's word, into its slot in IMEM
    soc_if.MST            mem       // the fills: word reads from the SDRAM
);

  //--------------------------------------
  // Sizes
  //--------------------------------------
  localparam int WORDS = ICACHE_LINE / SOC_BYTES;  // words a line

  localparam int SETS = ICACHE_KB * 1024 / ICACHE_LINE;

  localparam int OFS_W = $clog2(WORDS);  // the word in its line

  localparam int SET_W = $clog2(SETS);

  localparam int SD_W = $clog2(SDRAM_BYTES / SOC_BYTES);  // a word of the SDRAM

  localparam int TAG_W = SD_W - SET_W - OFS_W;

  localparam int TAG_BITS = TAG_W + 1;  // a tag and its valid bit

  localparam int PAGE_W = SOC_ADDRW - SOC_ADDRL - 4;  // a word in a page (soc_pkg)

  // the first slot: IMEM's word at its top ICACHE_KB
  localparam soc_addr_t SLOTS = soc_addr_t'(NUM_WORDS_IMEM - SETS * WORDS);

  // a word of the SDRAM, as the cache splits it
  typedef struct packed {
    logic [TAG_W-1:0] tag;  // which line, of those of its set
    logic [SET_W-1:0] set;  // the line's place in the cache
    logic [OFS_W-1:0] ofs;  // the word in its line
  } sd_word_t;

  // a line of the SDRAM
  typedef struct packed {
    logic [TAG_W-1:0] tag;  // which line, of those of its set
    logic [SET_W-1:0] set;  // its place in the cache
  } sd_line_t;

  // a set's tag
  typedef struct packed {
    logic             vld;  // the set holds a line
    logic [TAG_W-1:0] tag;  // which
  } tag_t;

  typedef enum logic [1:0] {
    SWEEP = 2'd0,  // reset, fence.i: clears a tag a clock
    IDLE  = 2'd1,  // hits; a miss the core waits for starts a fill
    FILL  = 2'd2   // reads the line's words, writes them, then its tag
  } state_t;

  if ((ICACHE_KB != 1) && (ICACHE_KB != 2) && (ICACHE_KB != 4) && (ICACHE_KB != 8)) begin : g_kb
    $error("icache: ICACHE_KB = %0d: 1, 2, 4 or 8", ICACHE_KB);
  end
  if ((ICACHE_LINE != 8) && (ICACHE_LINE != 16) && (ICACHE_LINE != 32)) begin : g_line
    $error("icache: ICACHE_LINE = %0d: 8, 16 or 32", ICACHE_LINE);
  end
  if (SETS * WORDS > NUM_WORDS_IMEM / 2) begin : g_imem
    $error("icache: %0d KB of lines take over half of IMEM", ICACHE_KB);
  end

  //--------------------------------------
  // The fill: the state machine
  //--------------------------------------
  state_t                state;
  sd_line_t              fill_line;  // the line it fills
  logic      [OFS_W-1:0] fill_ofs;  // the word it asks for
  logic      [SET_W-1:0] sweep_set;  // SWEEP: the tag it clears
  logic                  word_in;  // a word of the line comes
  logic                  last_in;  // the line's last word
  logic                  wr_we;  // a word goes into IMEM: the one of the clock before
  logic                  wr_last;  // it is the line's last
  soc_addr_t             wr_addr;  // its slot
  soc_data_t             wr_dat;
  logic                  tag_we;  // a tag is written: SWEEP, or a fill's last word
  logic                  miss;  // the core waits, and the read missed
  sd_line_t              miss_line;  // the line it needs

  // what the last read gave
  sd_word_t              q_word;  // its address
  logic                  q_half;
  sd_line_t              q_next;  // the line after q_word's
  logic                  q_rd;  // IMEM and the tags read it: no write in its clock
  tag_t                  tag_a;  // the tag of q_word's set
  tag_t                  tag_b;  // of q_next's set
  logic                  hit_a;  // the set holds q_word's line
  logic                  hit_b;  // the next set holds q_next
  logic                  spans;  // the 32 bits run into the next line

  assign word_in = mem.vld & mem.rdy;  // mem.vld: only in FILL
  assign last_in = word_in & (fill_ofs == OFS_W'(WORDS - 1));
  assign tag_we  = (state == SWEEP) | wr_last;

  always_ff @(negedge arst_n or posedge mem.clk) begin : _fsm
    if (arst_n == 1'b0) begin
      state     <= SWEEP;
      sweep_set <= '0;
      mem.vld   <= 1'b0;
    end
    else begin
      unique case (state)
        SWEEP: begin
          sweep_set <= sweep_set + 1'b1;
          if (sweep_set == SET_W'(SETS - 1)) begin
            state <= IDLE;
          end
        end
        IDLE: begin
          if (flush) begin
            state <= SWEEP;
          end
          else if (miss) begin
            state   <= FILL;
            mem.vld <= 1'b1;
          end
        end
        FILL: begin
          if (last_in) begin  // all asked for
            mem.vld <= 1'b0;
          end
          if (wr_last) begin  // all written, and the tag
            state <= IDLE;
          end
        end
        default: state <= SWEEP;
      endcase
    end
  end : _fsm

  // the line and its next word, loaded as a fill starts and goes
  always_ff @(negedge arst_n or posedge mem.clk) begin : _fill_addr
    if (arst_n == 1'b0) begin
      fill_line <= '0;
      fill_ofs  <= '0;
    end
    else if (miss & (state == IDLE)) begin
      fill_line <= miss_line;
      fill_ofs  <= '0;
    end
    else if (word_in) begin
      fill_ofs <= fill_ofs + 1'b1;
    end
  end : _fill_addr

  assign mem.addr = {SDRAM_PAGE, PAGE_W'({fill_line, fill_ofs})};
  assign mem.we   = '0;
  assign mem.wdat = '0;

  // the fetch's page bits: soc_cpu checks them
  logic [SOC_ADDRW-1:SD_W+SOC_ADDRL] NC_raddr_page;

  assign NC_raddr_page = raddr[SOC_ADDRW-1:SD_W+SOC_ADDRL];

  //--------------------------------------
  // The words into IMEM: a clock after they came, from flops
  //--------------------------------------
  always_ff @(negedge arst_n or posedge mem.clk) begin : _wr_we
    if (arst_n == 1'b0) begin
      wr_we   <= 1'b0;
      wr_last <= 1'b0;
    end
    else begin
      wr_we   <= word_in;
      wr_last <= last_in;
    end
  end : _wr_we

  always_ff @(posedge mem.clk) begin : _wr_word
    if (word_in) begin
      wr_addr <= SLOTS | soc_addr_t'({fill_line.set, fill_ofs});
      wr_dat  <= mem.rdat;
    end
  end : _wr_word

  assign line_wr = '{we: wr_we, addr: wr_addr, data: wr_dat};

  //--------------------------------------
  // The tags
  //--------------------------------------
  // tags: tag_t's, as words
  logic     [TAG_BITS-1:0] tags                                                         [SETS];
  sd_word_t                r_word;  // the word read now
  sd_line_t                r_next;  // the line after it
  logic     [   SET_W-1:0] tag_addr_a;
  tag_t                    tag_wdat;
  logic                    tag_en;  // a tag write, or the fetch's read
  logic                    tag_en_b;  // port B: the fetch's read, when A does not write

  assign r_word     = sd_word_t'(raddr[SD_W+SOC_ADDRL-1:SOC_ADDRL]);
  assign r_next     = sd_line_t'({r_word.tag, r_word.set} + 1'b1);
  assign tag_addr_a = (state == SWEEP) ? sweep_set : tag_we ? fill_line.set : r_word.set;
  assign tag_wdat   = (state == SWEEP) ? '0 : '{vld: 1'b1, tag: fill_line.tag};
  assign tag_en     = tag_we | rvld;
  assign tag_en_b   = ~tag_we & rvld;

  // a plain always per port: port A writes, port B reads only (imem.sv)
  always @(posedge mem.clk) begin : _tag_a
    if (tag_en == 1'b1) begin
      if (tag_we == 1'b1) begin
        tags[tag_addr_a] <= tag_wdat;
      end
      else begin
        tag_a <= tag_t'(tags[tag_addr_a]);
      end
    end
  end : _tag_a

  always @(posedge mem.clk) begin : _tag_b
    if (tag_en_b == 1'b1) begin
      tag_b <= tag_t'(tags[r_next.set]);
    end
  end : _tag_b

  //--------------------------------------
  // The read's address, beside the RAMs; a hit
  //--------------------------------------
  // q_rd: IMEM and the tags read in the last clock that read. A clock that
  // writes IMEM (wr_we) or a tag reads neither
  always_ff @(negedge arst_n or posedge mem.clk) begin : _q_rd
    if (arst_n == 1'b0) begin
      q_rd <= 1'b0;
    end
    else if (rvld | wr_we | tag_we) begin
      q_rd <= ~wr_we & ~tag_we;
    end
  end : _q_rd

  always_ff @(negedge arst_n or posedge mem.clk) begin : _q_addr
    if (arst_n == 1'b0) begin
      q_word <= '0;
      q_half <= 1'b0;
      q_next <= '0;
    end
    else if (rvld & ~wr_we & ~tag_we) begin
      q_word <= r_word;
      q_half <= rhalf;
      q_next <= r_next;
    end
  end : _q_addr

  assign hit_a     = tag_a.vld & (tag_a.tag == q_word.tag);
  assign hit_b     = tag_b.vld & (tag_b.tag == q_next.tag);
  assign spans     = PLUS_RVC & (&q_word.ofs) & q_half;

  // a 32-bit instruction in the last halfword needs the next line too
  assign rrdy      = (state == IDLE) & q_rd & hit_a & (~spans | (rquad != NOT_RVC) | hit_b);

  // the line to fill: q_word's; with PLUS_RVC the next one, if q_word's hit
  assign miss      = need & (state == IDLE) & q_rd & ~rrdy;
  assign miss_line = (PLUS_RVC & hit_a) ? q_next : sd_line_t'({q_word.tag, q_word.set});

endmodule : icache

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
