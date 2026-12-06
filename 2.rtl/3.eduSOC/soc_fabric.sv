// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   eduSOC's bus fabric: two masters, four slaves, one request at a time.
//
//   Masters, in priority order: the UART (its bus master: a PC reads and
//   writes the SoC), then the CPU (its loads and stores outside IMEM and
//   DMEM: soc_cpu). Slaves by address (soc_pkg): DMEM port B, the CSR, the
//   video frame buffer, the SDRAM. Any other address (IMEM, a hole) is
//   answered at once with UNMAPPED_RDAT, a write there is dropped: no master
//   ever waits for a slave that is not there.
//
//   Registered, for timing: the request is taken into flops (IDLE), goes to
//   its slave from them until the slave's rdy (ACCESS), and the answer goes
//   back to its master from flops a clock later (ANSWER). Three clocks or
//   more per access; no path runs from a master through the fabric into a
//   slave, or back.
//
//   The CSR (PeakRDL) takes every clock of vld as an access, so it gets vld
//   for one clock only; DMEM, the video frame buffer and the SDRAM keep it
//   until their rdy.
//==========================================================================

module soc_fabric
  import soc_pkg::*;
(
    soc_if.SLV uart,  // master 1: the UART bus master (first)
    soc_if.SLV cpu,   // master 2: the CPU

    soc_if.MST dmem,   // DMEM port B
    soc_if.MST csr,    // the CSR block
    soc_if.MST video,  // the video frame buffer
    soc_if.MST sdram   // the SDRAM controller
);

  typedef enum logic [1:0] {
    IDLE   = 2'd0,  // takes the next request
    ACCESS = 2'd1,  // the request is at its slave, until its rdy
    ANSWER = 2'd2   // rdy (and rdat) to the master
  } state_t;

  typedef enum logic [2:0] {
    SEL_NONE  = 3'd0,
    SEL_DMEM  = 3'd1,
    SEL_CSR   = 3'd2,
    SEL_VIDEO = 3'd3,
    SEL_SDRAM = 3'd4
  } sel_t;

  state_t    state;
  logic      own_uart;  // 1: the request is the UART's; 0: the CPU's
  sel_t      sel;
  logic      csr_sent;  // the CSR has had its one clock of vld
  soc_addr_t req_addr;
  soc_we_t   req_we;
  soc_data_t req_wdat;
  soc_data_t ans_rdat;

  // the request taken in IDLE: the UART's first
  logic      take_uart;
  soc_addr_t new_addr;
  sel_t      new_sel;

  assign take_uart = uart.vld;
  assign new_addr  = take_uart ? uart.addr : cpu.addr;

  always_comb begin : _decode
    new_sel = SEL_NONE;
    if (is_page(new_addr, DMEM_PAGE)) begin
      new_sel = SEL_DMEM;
    end
    else if (is_page(new_addr, CSR_PAGE)) begin
      new_sel = SEL_CSR;
    end
    else if (is_page(new_addr, VIDEO_PAGE)) begin
      new_sel = SEL_VIDEO;
    end
    else if (is_page(new_addr, SDRAM_PAGE)) begin
      new_sel = SEL_SDRAM;
    end
  end : _decode

  // the selected slave's answer
  logic      slv_rdy;
  soc_data_t slv_rdat;

  always_comb begin : _answer
    unique case (sel)
      SEL_DMEM: begin
        slv_rdy  = dmem.rdy;
        slv_rdat = dmem.rdat;
      end
      SEL_CSR: begin
        slv_rdy  = csr.rdy;
        slv_rdat = csr.rdat;
      end
      SEL_VIDEO: begin
        slv_rdy  = video.rdy;
        slv_rdat = video.rdat;
      end
      SEL_SDRAM: begin
        slv_rdy  = sdram.rdy;
        slv_rdat = sdram.rdat;
      end
      default: begin
        slv_rdy  = 1'b1;
        slv_rdat = UNMAPPED_RDAT;
      end
    endcase
  end : _answer

  always_ff @(negedge cpu.arst_n or posedge cpu.clk) begin : _fsm
    if (cpu.arst_n == 1'b0) begin
      state    <= IDLE;
      own_uart <= 1'b0;
      sel      <= SEL_NONE;
      csr_sent <= 1'b0;
      req_addr <= '0;
      req_we   <= '0;
      req_wdat <= '0;
      ans_rdat <= '0;
    end
    else begin
      unique case (state)
        IDLE: begin
          csr_sent <= 1'b0;
          if ((uart.vld == 1'b1) || (cpu.vld == 1'b1)) begin
            own_uart <= take_uart;
            sel      <= new_sel;
            req_addr <= new_addr;
            req_we   <= take_uart ? uart.we : cpu.we;
            req_wdat <= take_uart ? uart.wdat : cpu.wdat;
            state    <= ACCESS;
          end
        end

        ACCESS: begin
          csr_sent <= 1'b1;
          if (slv_rdy == 1'b1) begin
            ans_rdat <= slv_rdat;
            state    <= ANSWER;
          end
        end

        ANSWER: begin
          state <= IDLE;
        end

        default: begin
          state <= IDLE;
        end
      endcase
    end
  end : _fsm

  //-----------------------------------------------------------
  // to the slaves: from the flops
  //-----------------------------------------------------------
  logic  access;
  assign access = (state == ACCESS);

  assign dmem.vld   = access & (sel == SEL_DMEM);
  assign csr.vld    = access & (sel == SEL_CSR) & ~csr_sent;
  assign video.vld  = access & (sel == SEL_VIDEO);
  assign sdram.vld  = access & (sel == SEL_SDRAM);

  assign dmem.addr  = req_addr;
  assign dmem.we    = req_we;
  assign dmem.wdat  = req_wdat;
  assign csr.addr   = req_addr;
  assign csr.we     = req_we;
  assign csr.wdat   = req_wdat;
  assign video.addr = req_addr;
  assign video.we   = req_we;
  assign video.wdat = req_wdat;
  assign sdram.addr = req_addr;
  assign sdram.we   = req_we;
  assign sdram.wdat = req_wdat;

  //-----------------------------------------------------------
  // to the masters: the answer, from the flops
  //-----------------------------------------------------------
  logic  answer;
  assign answer = (state == ANSWER);

  assign uart.rdy  = answer & own_uart;
  assign cpu.rdy   = answer & ~own_uart;
  assign uart.rdat = ans_rdat;
  assign cpu.rdat  = ans_rdat;

endmodule : soc_fabric

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
