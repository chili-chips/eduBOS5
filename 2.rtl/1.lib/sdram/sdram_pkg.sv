// SPDX-FileCopyrightText: 2023 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The SDRAM in the GW2AR-18 package, in numbers: its shape, its
//   commands, its mode register and its timing, for sdram_ctrl.
//
//   64 Mbit, 4 banks x 2048 rows x 256 columns x 32 bits (8 MB). Gowin
//   does not name the part; GW2AR's datasheet (DS226) gives 166 MHz. Two
//   parts of that shape and speed: ESMT M12L64322A-6 (the one LiteX
//   assumes) and Micron MT48LC2M32B2-6. The values below are from both
//   datasheets, the stricter where they differ: ESMT M12L64322A (2S)
//   rev. 1.0 (Feb. 2016), "Operating AC parameter"; Micron 64Mb x32
//   SDRAM rev. C (06/18), tables 12 and 13.
//==========================================================================

package sdram_pkg;

  //=========================================
  // The shape
  //=========================================
  localparam int BANK_WIDTH = 2;                                   // 4 banks
  localparam int ROW_WIDTH  = 11;                                  // 2048 rows in a bank
  localparam int COL_WIDTH  = 8;                                   // 256 words in a row (1 KB)
  localparam int DATA_WIDTH = 32;                                  // 32 bits in a word
  localparam int ADDR_WIDTH = BANK_WIDTH + ROW_WIDTH + COL_WIDTH;  // 21: 2M words

  typedef logic [BANK_WIDTH  -1:0] sdram_ba_t;

  typedef logic [ROW_WIDTH   -1:0] sdram_row_t;  // the A pins: a row needs the most of them

  typedef logic [COL_WIDTH   -1:0] sdram_col_t;

  typedef logic [DATA_WIDTH  -1:0] sdram_data_t;

  typedef logic [DATA_WIDTH/8-1:0] sdram_dqm_t;  // one per byte; also a byte write enable

  // A word address, as the bus gives it (byte address / 4): the bank on
  // top, then the row, then the column. Neighbour words share a row: a
  // run of 256 words needs one row only.
  typedef struct packed {
    sdram_ba_t  ba;   // [20:19] byte address [22:21]
    sdram_row_t row;  // [18:8] byte address [20:10]
    sdram_col_t col;  // [7:0]  byte address [9:2]
  } core_addr_t;

  //=========================================
  // The commands: {RAS_n, CAS_n, WE_n}, taken at the rising clock edge
  // while CS_n is low
  //=========================================
  typedef enum logic [2:0] {
    CMD_LOAD_MODE = 3'b000,  // A[10:0]: the mode register
    CMD_REFRESH   = 3'b001,  // auto refresh: the SDRAM picks the row
    CMD_PRECHARGE = 3'b010,  // close the open row; A10 = 1: in every bank
    CMD_ACTIVATE  = 3'b011,  // open row A[10:0] in bank BA
    CMD_WRITE     = 3'b100,  // write column A[7:0] of the open row; A10 = 1: auto precharge
    CMD_READ      = 3'b101,  // read column A[7:0] of the open row; A10 = 1: auto precharge
    CMD_BURST_END = 3'b110,  // not used
    CMD_NOP       = 3'b111
  } sdram_cmd_t;

  //=========================================
  // The mode register: written once, after power-up (LOAD MODE, A[10:0])
  //=========================================
  typedef enum logic [2:0] {
    BURST_LEN_IS_1         = 3'd0,
    BURST_LEN_IS_2         = 3'd1,
    BURST_LEN_IS_4         = 3'd2,
    BURST_LEN_IS_8         = 3'd3,
    BURST_LEN_IS_FULL_PAGE = 3'd7   // sequential bursts only
  } burst_len_t;

  typedef enum logic {
    BURST_IS_SEQUENTIAL  = 1'b0,
    BURST_IS_INTERLEAVED = 1'b1
  } burst_type_t;

  typedef enum logic [2:0] {
    CL_IS_2 = 3'd2,  // up to 100 MHz
    CL_IS_3 = 3'd3   // up to 166 MHz
  } cl_t;

  typedef enum logic {
    PROGRAMMED_BL = 1'b0,  // writes burst as reads do
    SINGLE_ACCESS = 1'b1   // writes are one word
  } wr_burst_len_t;

  typedef struct packed {
    logic          reserved1;     // [10]   0
    wr_burst_len_t wr_burst_len;  // [9]
    logic [8:7]    reserved2;     // [8:7]  0
    cl_t           cl;            // [6:4]  the CAS latency
    burst_type_t   burst_type;    // [3]
    burst_len_t    burst_len;     // [2:0]
  } mode_reg_t;

  // One word at a time, CAS latency 2
  localparam int CL = 2;
  localparam mode_reg_t MODE_REG = {
    /*reserved1   */ 1'b0,
    /*wr_burst_len*/ PROGRAMMED_BL,
    /*reserved2   */ 2'd0,
    /*cl          */ CL_IS_2,
    /*burst_type  */ BURST_IS_SEQUENTIAL,
    /*burst_len   */ BURST_LEN_IS_1
  };

  //=========================================
  // The timing, from the datasheets (-6 speed grade). In ns, or in clocks
  // of the SDRAM (_CLKS) where the datasheet gives clocks
  //=========================================
  localparam int T_RCD_NS = 18;  // ACTIVATE to READ or WRITE (ESMT 18, Micron 18)
  localparam int T_RAS_NS = 42;  // ACTIVATE to PRECHARGE: the row open so long (42, 42)
  localparam int T_RAS_MAX_NS = 100_000;  // ... and no longer (ESMT 100 us, Micron 120 us)
  localparam int T_RP_NS = 18;  // PRECHARGE to the next command to that bank (18, 18)
  localparam int T_RC_NS = 60;  // ACTIVATE to ACTIVATE, same bank (60, 60)
  localparam int T_RFC_NS = 60;  // REFRESH to the next command (ESMT tRC at refresh 60, 60)
  localparam int T_WR_CLKS = 2;  // last write data to PRECHARGE (ESMT tRDL 2, Micron tDPL 2)
  localparam int T_MRD_CLKS = 2;  // LOAD MODE to the next command (2, 2)
  localparam int T_CK_CL2_NS = 10;  // the shortest clock period for CL 2 (10, 10)
  localparam int T_REFI_NS = 15_625;  // a REFRESH this often: every row in 64 ms, by 4096
  localparam int REF_ROWS = 4096;  // REFRESH commands in 64 ms (tREF, both)
  // at most 8 x T_REFI_NS from one REFRESH to the next: ESMT, operating AC
  // parameters, note 6 (8 may be posted); Micron gives no limit
  localparam int REF_GAP_MAX = 8;
  localparam int T_INIT_US = 200;  // power-up: clock and NOP so long (ESMT 200, Micron 100)

  // the clocks a time takes, rounded up: t_ns in clocks of t_ck_ps
  function automatic int ns_to_clks(input int t_ns, input int t_ck_ps);
    return (t_ns * 1000 + t_ck_ps - 1) / t_ck_ps;
  endfunction

  function automatic int max2(input int a, input int b);
    return (a > b) ? a : b;
  endfunction

  function automatic int min2(input int a, input int b);
    return (a < b) ? a : b;
  endfunction

endpackage : sdram_pkg

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
