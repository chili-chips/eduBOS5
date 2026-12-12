// SPDX-FileCopyrightText: 2023 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//  - Package with declaration used for SDRAM Controller
//==========================================================================

package sdram_pkg;
  import soc_pkg::*;

  //=========================================
  // parameters that can be customized to your app
  //=========================================

  //-----------------------------------------
  // SDRAM form-factor.
  // Default values are the chip with 64Mbit (8MBytes) capacity,
  // organized in 4 Banks x 2K Rows x 256 Columns x 32 bits
  localparam int BANK_WIDTH = 2;   // 4 banks
  localparam int ROW_WIDTH  = 11;  // 2K rows
  localparam int COL_WIDTH  = 8;   // 256 words in a row (1KB)
  localparam int DATA_WIDTH = 32;  // 32 bits in a word

  typedef logic [BANK_WIDTH   -1:0] sdram_ba_t;

  typedef logic [ROW_WIDTH    -1:0] sdram_row_t;
  typedef logic [COL_WIDTH    -1:0] sdram_col_t;
  // SDRAM address is multiplexed: ROW needs more bits than COL

  typedef logic [DATA_WIDTH   -1:0] sdram_data_t;
  typedef logic [DATA_WIDTH/8 -1:0] sdram_dqm_t;

  // non-multiplexed core-side address.
  // For the above form-factor, it is in the 4-byte words.
  // Order of fields can be adapted to your traffic patterns
  typedef struct packed {
    sdram_ba_t  ba;   // [20:19] bus address [22:21] => 8MByte capacity
    sdram_row_t row;  // [18:8] bus address [20:10]
    sdram_col_t col;  // [7:0]  bus address [9:2]
  } core_addr_t;


  //-----------------------------------------
  // TangNano20K SIP SDRAM is -sg6a, i.e. 166.7MHz part
  // The controller runs on clk_108 in the clocks of strobe_54, i.e. at
  //   54MHz (18.518ns period), and so does the SDRAM clock: CL=2 is in
  //   spec up to 100MHz only, and the read data has a full 54MHz period
  //   from the SDRAM to the FPGA (see sdram_ctrl.sv).
  //
  // RCD-RP-CL requirements for TangNano20K SIP SDRAM are
  //   tRCD = Active-to-Read/Write-Delay,  18ns min
  //   tRP  = Precharge-to-Active/Refresh, 18ns min
  //
  //   tCL  = CAS Latency for RDat
  //          3, Fmax=167MHz (T=6ns), RCD-RP-CL=3-3-3
  //          2, Fmax=100MHz (T=10ns)
  //          1, Fmax= 50MHz (T=20ns)
  //     RDAT is valid (CL-1) clocks after Read command is registered,
  //     so that it's ready for capturing on the CL clock:
  //
  //   tAC  = Valid after CL-1 CLK posedge, max 5.5ns (CL=3); 7.5ns(CL=2); 17ns(CL=1)
  //   tOH  = Held after  CL   CLK posedge, min 2ns
  //       These numbers are wrt to SDRAM posedge clock (i.e. Controller negedge)
  //
  //   tRC  = Active-to-Active, 60ns min
  //   tRFC = Auto Refresh period, 60ns min. Since the same, we use tRC instead of tRFC
  //   tWR  = Write_Recovery, 1 CLK + 6ns min for AutoPrecharge. Otherwise 12ns min
  //                   FIXME: We can save a clock here by not using AP mode!
  //
  //   tMRD = Load Mode_Reg to Active or Refresh, 2 clocks
  //
  // The latencies below are in controller clocks, derived from the spec
  // times and the controller clock period:

  // controller (and SDRAM) clock period: 2 clk_108 periods (strobe_54)
  localparam int SDRAM_PERIOD_PS = 2 * PERIOD_PS;

  // spec times, ps
  localparam int SPEC_TRCD_PS    = 18_000;
  localparam int SPEC_TRP_PS     = 18_000;
  localparam int SPEC_TRC_PS     = 60_000;
  localparam int SPEC_TWR_PS     = 6_000;          // plus 1 clock, AutoPrecharge

  localparam int T_WIDTH         = 4;              // width of wait counter needed for these delays
  typedef logic [T_WIDTH-1:0] t_width_t;

  // clocks to cover a spec time (rounded up)
  function automatic t_width_t clocks(int t_ps);
    return t_width_t'((t_ps + SDRAM_PERIOD_PS - 1) / SDRAM_PERIOD_PS);
  endfunction

  // At 54MHz (T=18.5ns):                  Actual:         | Spec:
  localparam t_width_t T_RCD = clocks(SPEC_TRCD_PS);        // 1 = 18.5ns  | 18.0ns
  localparam t_width_t T_RP  = clocks(SPEC_TRP_PS);         // 1 = 18.5ns  | 18.0ns
  localparam t_width_t T_CL  = 4'd2;                        // set in Mode_Reg | 2 or 3

  localparam t_width_t T_RC  = clocks(SPEC_TRC_PS);         // 4 = 74ns    | 60ns
  localparam t_width_t T_WR  = clocks(SPEC_TWR_PS) + 4'd1;  // 2 clocks | 1 CLK + 6ns
  localparam t_width_t T_MRD = 4'd2;                        // 2 clocks        | 2 clocks


  //=========================================
  // Don't touch parameters!
  //  From the spec, or derived
  //=========================================

  //--------------------------------------
  // SDRAM Command Code
  //--------------------------------------
  // 3-bit SDRAM Command codes are applied to {nRAS, nCAS, nWE}
  typedef enum logic [2:0] {
    CMD_LOAD_MODE = 3'd0,  // A[10:0]=Mode_Reg value
    CMD_REFRESH   = 3'd1,  // CKE=1 AUTO_REFRESH; CKE=0 SELF_REFRESH

    CMD_PRECHARGE = 3'd2,  // Deactivate, A[10]=DIS_ALL_BANKS.
                           //  We use it only for CONFIG start.
                           //  Must be issued before opening a
                           //  different Row in the same Bank

    CMD_ACTIVATE = 3'd3,  // BA=Bank; A[10:0]=Row
    CMD_WRITE    = 3'd4,  // BA=Bank; A[ 7:0]=Col; A[10]=EN_AP
    CMD_READ     = 3'd5,  // BA=Bank' A[ 7:0]=Col; A[10]=EN_AP

    CMD_END_BURST = 3'd6,  // not-used
    CMD_NOP       = 3'd7
  } sdram_cmd_t;

  //--------------------------------------
  // SDRAM MODE_REG Encodings
  //--------------------------------------

  // Burst Length
  typedef enum logic [2:0] {
    BURST_LEN_IS_1         = 3'd0,
    BURST_LEN_IS_2         = 3'd1,
    BURST_LEN_IS_4         = 3'd2,
    BURST_LEN_IS_8         = 3'd3,
    BURST_LEN_IS_FULL_PAGE = 3'd7   // this setting is valid only for SEQUENTIAL Burst
  } burst_len_t;


  // Burst Type
  typedef enum logic {
    BURST_IS_SEQUENTIAL  = 1'b0,
    BURST_IS_INTERLEAVED = 1'b1
  } burst_type_t;


  // CAS Latency
  typedef enum logic [2:0] {
    CL_IS_1 = 3'd1,
    CL_IS_2 = 3'd2,
    CL_IS_3 = 3'd3
    //all other values are invalid
  } cl_t;


  // Write Burst Length
  typedef enum logic {
    PROGRAMMED_BL = 1'b0,  // use programmed BL for both Reads and Writes
    SINGLE_ACCESS = 1'b1   // use programmed BL for Reads. Writes are always 1
  } wr_burst_len_t;


  // Mode_Reg layout
  typedef struct packed {
    logic          reserved1;     // [10]   , must be '0
    wr_burst_len_t WR_BURST_LEN;  // [9]
    logic [8:7]    reserved2;     // [8:7]  , must be '0
    cl_t           CL;            // [6:4]
    burst_type_t   BURST_TYPE;    // [3]
    burst_len_t    BURST_LEN;     // [2:0]
  } mode_reg_t;


  localparam mode_reg_t MODE_REG = {
    /*reserved1   */ 1'b0,  //[10]
    /*WR_BURST_LEN*/ PROGRAMMED_BL,  //[9]
    /*reserved2   */ 2'd0,  //[8:7]
    /*CL          */ CL_IS_2,  //[6:4] Must match T_CL value
    /*BURST_TYPE  */ BURST_IS_SEQUENTIAL,  //[3]
    /*BURST_LEN   */ BURST_LEN_IS_1  //[2:0]
  };

endpackage : sdram_pkg

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
