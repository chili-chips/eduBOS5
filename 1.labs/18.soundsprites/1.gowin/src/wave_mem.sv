// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 18's two memories for the wave table, one bus:
//     block RAM  wave_rom: the recordings, an answer the next clock
//     SDRAM      lab 12's sdram_ctrl: 8 MB, an answer in 74 ns or more
//   At power-up the loader copies the ROM into the SDRAM, word by word:
//   both then hold the same recordings, at the same addresses. src picks
//   the memory the voices read; it changes between requests only.
//
//   The SDRAM runs as eduSOC's: open page, lazy refresh, bank interleave
//   and XOR (lab 12, part 2).
//==========================================================================

module wave_mem
  import sdram_pkg::*;
  import sounds_pkg::*;
  import wavetable_pkg::*;
#(
    parameter int CLK_MHZ = 108,
    parameter int INIT_US = T_INIT_US  // the SDRAM's power-up wait (a bench may shorten it)
) (
    input  logic          clk,
    input  logic          srst_n,
    input  logic          ce,           // every second clock: the SDRAM's pace

    input  logic          src,          // 0: block RAM, 1: SDRAM
    output logic          loaded,       // the SDRAM holds the recordings
    output logic          use_sdram,    // the memory in use

    // the wave table's bus
    input  logic          vld,
    input  waddr_t        addr,
    output logic          rdy,
    output logic   [31:0] rdat,

    // the SDRAM's pins
    output logic          sdram_clk,
    output logic          sdram_cke,
    output logic          sdram_cs_n,
    output logic          sdram_ras_n,
    output logic          sdram_cas_n,
    output logic          sdram_wen_n,
    output logic   [ 1:0] sdram_ba,
    output logic   [10:0] sdram_addr,
    output logic   [ 3:0] sdram_dqm,
    inout  wire    [31:0] sdram_dq
);

  //--------------------------------------
  // The loader: a word from the ROM, then into the SDRAM
  //--------------------------------------
  typedef enum logic [1:0] {
    L_READ  = 2'd0,
    L_WRITE = 2'd1,
    L_DONE  = 2'd2
  } load_t;

  load_t              lstate;
  logic        [10:0] la;  // the word copied
  logic        [31:0] lword;

  logic               rom_vld;
  logic        [10:0] rom_addr;
  logic               rom_rdy;
  logic        [31:0] rom_rdat;

  logic               sd_vld;
  core_addr_t         sd_addr;
  sdram_dqm_t         sd_we;
  logic               sd_rdy;
  sdram_data_t        sd_rdat;

  assign loaded = (lstate == L_DONE);

  always_ff @(negedge srst_n or posedge clk) begin : _load
    if (srst_n == 1'b0) begin
      lstate <= L_READ;
      la     <= '0;
      lword  <= '0;
    end
    else begin
      unique case (lstate)
        L_READ: begin
          if (rom_rdy == 1'b1) begin
            lword  <= rom_rdat;
            lstate <= L_WRITE;
          end
        end
        L_WRITE: begin
          if (sd_rdy == 1'b1) begin
            la     <= la + 1'b1;
            lstate <= (la == 11'(SOUND_WORDS - 1)) ? L_DONE : L_READ;
          end
        end
        default: ;  // L_DONE
      endcase
    end
  end : _load

  // src, between requests
  always_ff @(negedge srst_n or posedge clk) begin : _src
    if (srst_n == 1'b0) begin
      use_sdram <= 1'b0;
    end
    else if (vld == 1'b0) begin
      use_sdram <= src;
    end
  end : _src

  //--------------------------------------
  // The two memories: the loader's until it is done, then the voices'
  //--------------------------------------
  assign rom_vld  = loaded ? (vld & ~use_sdram) : (lstate == L_READ);
  assign rom_addr = loaded ? addr[10:0]         : la;
  assign sd_vld   = loaded ? (vld & use_sdram)  : (lstate == L_WRITE);
  assign sd_addr  = loaded ? core_addr_t'(addr) : core_addr_t'(la);
  assign sd_we    = loaded ? '0                 : '1;

  assign rdy      = loaded & (use_sdram ? sd_rdy : rom_rdy);
  assign rdat     = use_sdram ? sd_rdat : rom_rdat;

  wave_rom u_rom (
      .clk    (clk),
      .srst_n (srst_n),
      .vld    (rom_vld),
      .addr   (rom_addr),
      .rdy    (rom_rdy),
      .rdat   (rom_rdat)
  );

  sdram_if pad ();

  sdram_ctrl #(
      .CLK_MHZ         (CLK_MHZ),
      .INIT_US         (INIT_US),
      .OPEN_PAGE       (1'b1),
      .LAZY_REFRESH    (1'b1),
      .BANK_INTERLEAVE (1'b1),
      .BANK_XOR        (1'b1)
  ) u_sdram (
      .arst_n   (srst_n),
      .clk      (clk),
      .ce       (ce),
      .vld      (sd_vld),
      .addr     (sd_addr),
      .we       (sd_we),
      .wdat     (lword),
      .rdy      (sd_rdy),
      .rdat     (sd_rdat),
      .pad      (pad),
      .sdram_dq (sdram_dq)
  );

  assign sdram_clk   = pad.clk;
  assign sdram_cke   = pad.cke;
  assign sdram_cs_n  = pad.cs_n;
  assign sdram_ras_n = pad.ras_n;
  assign sdram_cas_n = pad.cas_n;
  assign sdram_wen_n = pad.wen_n;
  assign sdram_ba    = pad.ba;
  assign sdram_addr  = pad.addr;
  assign sdram_dqm   = pad.dqm;

endmodule : wave_mem

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 18: soundsprites
// -----------------------------------------------------------------------------
