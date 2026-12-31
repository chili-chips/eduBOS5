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
//   The fetch port is IMEM's port A: an address each clock, its word a
//   clock later. rrdy says the word is there: the set held the line (a
//   hit). Else the core waits (need, its WAIT4REGS) and the cache fills
//   the line from the SDRAM, a word a request on mem, then reads again.
//
//   Two block RAMs, both read in every clock that writes neither:
//    - data: halfwords, as IMEM with PLUS_RVC (imem.sv). Port A reads the
//      halfword h, port B h + 1, so the 32 bits from any halfword come in
//      one read. A fill writes a word's two halves, one on each port
//    - tags: one per set, its line's upper address bits and a valid bit.
//      Port A reads the set of h, port B the set of the next line: a
//      block RAM, not LUT RAM, as SETS is over 64 (the ram rule)
//
//   PLUS_RVC: a 32-bit instruction may start at the last halfword of a
//   line. Its upper half is then the first halfword of the next line,
//   which port B reads from the next set. It is a hit only if that set
//   holds the next line too; if not, that line fills first. A 16-bit
//   instruction there needs only its own line.
//
//   At reset (the CPU's) every tag is cleared, a set a clock (SWEEP):
//   the cache starts empty, whatever the SDRAM held before. fence.i
//   (flush) sweeps the same way: code the CPU wrote to the SDRAM is then
//   fetched anew.
//==========================================================================

module icache
  import soc_pkg::*;
#(
    parameter int ICACHE_KB   = 4,  // the data: 1, 2, 4 or 8 KB
    parameter int ICACHE_LINE = 8,  // bytes a line: 8, 16 or 32

    // 1: a fetch may start at any halfword (eduBOS5's PLUS_RVC)
    parameter bit PLUS_RVC = 1'b0
) (
    input  logic      arst_n,  // the CPU's reset: all lines go

    // the fetch: as IMEM's port A
    input  logic      rvld,    // read this clock
    input  soc_addr_t raddr,   // a word in the SDRAM page
    input  logic      rhalf,   // PLUS_RVC: from raddr's upper half on
    output soc_data_t rdat,    // the 32 bits from there on
    output logic      rrdy,    // rdat holds the word of the last read
    input  logic      need,    // the core waits for rdat: a miss fills its line
    input  logic      flush,   // fence.i: every line goes

    soc_if.MST        mem      // the fills: word reads from the SDRAM
);

  //--------------------------------------
  // Sizes
  //--------------------------------------
  localparam int WORDS    = ICACHE_LINE / SOC_BYTES;          // words a line
  localparam int SETS     = ICACHE_KB * 1024 / ICACHE_LINE;
  localparam int OFS_W    = $clog2(WORDS);                    // the word in its line
  localparam int SET_W    = $clog2(SETS);
  localparam int SD_W     = $clog2(SDRAM_BYTES / SOC_BYTES);  // a word of the SDRAM
  localparam int TAG_W    = SD_W - SET_W - OFS_W;
  localparam int TAG_BITS = TAG_W + 1;                        // a tag and its valid bit
  localparam int HALF_W   = SET_W + OFS_W + 1;                // a halfword of the data
  localparam int PAGE_W   = SOC_ADDRW - SOC_ADDRL - 4;        // a word in a page (soc_pkg)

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

  // a word as its two halves
  typedef struct packed {
    logic [15:0] hi;  // [31:16]
    logic [15:0] lo;  // [15:0]
  } halves_t;

  typedef enum logic [1:0] {
    SWEEP = 2'd0,  // reset, fence.i: clears a tag a clock
    IDLE  = 2'd1,  // hits; a miss the core waits for starts a fill
    FILL  = 2'd2   // reads the line's words, then writes its tag
  } state_t;

  if ((ICACHE_KB != 1) && (ICACHE_KB != 2) && (ICACHE_KB != 4) && (ICACHE_KB != 8)) begin : g_kb
    $error("icache: ICACHE_KB = %0d: 1, 2, 4 or 8", ICACHE_KB);
  end
  if ((ICACHE_LINE != 8) && (ICACHE_LINE != 16) && (ICACHE_LINE != 32)) begin : g_line
    $error("icache: ICACHE_LINE = %0d: 8, 16 or 32", ICACHE_LINE);
  end

  //--------------------------------------
  // The fill: the state machine
  //--------------------------------------
  state_t               state;
  sd_line_t             fill_line;  // the line it fills
  logic     [OFS_W-1:0] fill_ofs;  // the word it asks for
  logic     [SET_W-1:0] sweep_set;  // SWEEP: the tag it clears
  logic                 fill_we;  // a word comes: write its halves
  logic                 tag_we;  // a tag is written: SWEEP, or a fill's end
  logic                 miss;  // the core waits, and the read missed
  sd_line_t             miss_line;  // the line it needs

  // what the last read gave
  sd_word_t             q_word;  // its address
  logic                 q_half;
  sd_line_t             q_next;  // the line after q_word's
  logic                 q_rd;  // the RAM outputs are its words
  tag_t                 tag_a;  // the tag of q_word's set
  tag_t                 tag_b;  // of q_next's set
  logic     [     15:0] dout_a;  // the halfword at q_word, q_half
  logic     [     15:0] dout_b;  // the one after it
  logic                 hit_a;  // the set holds q_word's line
  logic                 hit_b;  // the next set holds q_next
  logic                 spans;  // the 32 bits run into the next line

  assign fill_we = (state == FILL) & mem.rdy;
  assign tag_we  = (state == SWEEP) | (fill_we & (fill_ofs == OFS_W'(WORDS - 1)));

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
          if (tag_we) begin  // its last word
            state   <= IDLE;
            mem.vld <= 1'b0;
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
    else if (fill_we) begin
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
  // The data: halfwords, IMEM's form
  //--------------------------------------
  logic    [      15:0] data                                                   [2**HALF_W];
  logic    [HALF_W-1:0] data_addr_a;  // the halfword h, or a fill's lower half
  logic    [HALF_W-1:0] data_addr_b;  // h + 1, or its upper half
  halves_t              wr;  // the word a fill writes
  logic                 data_en;  // a fill's write, or the fetch's read

  assign data_addr_a = fill_we ? {fill_line.set, fill_ofs, 1'b0} : {r_word.set, r_word.ofs, rhalf};
  assign data_addr_b = data_addr_a + 1'b1;
  assign wr          = mem.rdat;
  assign data_en     = fill_we | rvld;

  // as imem.sv: one enable, then a write or a read: a block RAM's port
  always @(posedge mem.clk) begin : _data_a
    if (data_en == 1'b1) begin
      if (fill_we == 1'b1) begin
        data[data_addr_a] <= wr.lo;
      end
      else begin
        dout_a <= data[data_addr_a];
      end
    end
  end : _data_a

  always @(posedge mem.clk) begin : _data_b
    if (data_en == 1'b1) begin
      if (fill_we == 1'b1) begin
        data[data_addr_b] <= wr.hi;
      end
      else begin
        dout_b <= data[data_addr_b];
      end
    end
  end : _data_b

  //--------------------------------------
  // The read's address, beside the RAMs; a hit
  //--------------------------------------
  // q_rd: both RAMs read in the last clock that read (no write in it)
  always_ff @(negedge arst_n or posedge mem.clk) begin : _q_rd
    if (arst_n == 1'b0) begin
      q_rd <= 1'b0;
    end
    else if (rvld | fill_we | tag_we) begin
      q_rd <= ~fill_we & ~tag_we;
    end
  end : _q_rd

  always_ff @(negedge arst_n or posedge mem.clk) begin : _q_addr
    if (arst_n == 1'b0) begin
      q_word <= '0;
      q_half <= 1'b0;
      q_next <= '0;
    end
    else if (rvld & ~fill_we & ~tag_we) begin
      q_word <= r_word;
      q_half <= rhalf;
      q_next <= r_next;
    end
  end : _q_addr

  assign hit_a     = tag_a.vld & (tag_a.tag == q_word.tag);
  assign hit_b     = tag_b.vld & (tag_b.tag == q_next.tag);
  assign spans     = PLUS_RVC & (&q_word.ofs) & q_half;

  // a 32-bit instruction in the last halfword needs the next line too
  assign rrdy      = (state == IDLE) & q_rd & hit_a & (~spans | (dout_a[1:0] != 2'b11) | hit_b);
  assign rdat      = halves_t'{hi: dout_b, lo: dout_a};  // the 32 bits from q_word, q_half on

  // the line to fill: q_word's; with PLUS_RVC the next one, if q_word's hit
  assign miss      = need & (state == IDLE) & q_rd & ~rrdy;
  assign miss_line = (PLUS_RVC & hit_a) ? q_next : sd_line_t'({q_word.tag, q_word.set});

endmodule : icache

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
