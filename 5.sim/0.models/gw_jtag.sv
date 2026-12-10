// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Simulation model of the Gowin GW_JTAG primitive: the chip's JTAG TAP
// (IEEE 1149.1) with its two user data registers, ER1 and ER2, whose
// shift logic is in the fabric (fCAPZ: eduSOC_top's FCAPZ). Not for
// synthesis: Gowin EDA has the real one. Gowin documents only the ports,
// so the timing follows fCAPZ's own GW_JTAG bench (fpgacapZero v0.5.2,
// tb/cocotb/core_test.py), which fits its Gowin TAP wrapper and its
// results on a GW1NR-9 board:
//   - the TAP: the 16 states on TCK's rising edge; an 8-bit IR (Capture-IR
//     loads 0000_0001), loaded at the falling edge in Update-IR; IDCODE
//     0x11 (after Test-Logic-Reset), BYPASS 0xFF and any other code a
//     1-bit bypass, ER1 0x42, ER2 0x43
//   - the user side: tck_o is TCK; tdi_o is TDI taken at TCK's rising edge,
//     so it lags the pin by a TCK; shift_dr_capture_dr_o is high in the
//     Shift-DR states, update_dr_o in Update-DR, pause_dr_o in Pause-DR,
//     test_logic_reset_o in Test-Logic-Reset; enable_er1_o, enable_er2_o
//     while the IR holds ER1, ER2; run_test_idle_er<n>_o in Run-Test/Idle
//     with that IR
//   - TDO: at TCK's falling edge in Shift-IR (the IR) and Shift-DR (ER1:
//     tdo_er1_i, ER2: tdo_er2_i, IDCODE, the bypass bit). The pin is always
//     driven here (on the chip it floats outside the shift states)
// IDCODE: the GW2AR-18's, 0x0000_081B.
//==========================================================================

module GW_JTAG #(
    parameter logic [31:0] IDCODE = 32'h0000_081B
) (
    input  logic tck_pad_i,
    input  logic tms_pad_i,
    input  logic tdi_pad_i,
    output logic tdo_pad_o,
    output logic tck_o,
    output logic tdi_o,
    output logic test_logic_reset_o,
    output logic run_test_idle_er1_o,
    output logic run_test_idle_er2_o,
    output logic shift_dr_capture_dr_o,
    output logic pause_dr_o,
    output logic update_dr_o,
    output logic enable_er1_o,
    output logic enable_er2_o,
    input  logic tdo_er1_i,
    input  logic tdo_er2_i
);
  typedef enum logic [3:0] {
    TLR,
    RTI,
    SEL_DR,
    CAP_DR,
    SHIFT_DR,
    EXIT1_DR,
    PAUSE_DR,
    EXIT2_DR,
    UPD_DR,
    SEL_IR,
    CAP_IR,
    SHIFT_IR,
    EXIT1_IR,
    PAUSE_IR,
    EXIT2_IR,
    UPD_IR
  } state_t;

  localparam logic [7:0] IR_IDCODE = 8'h11;
  localparam logic [7:0] IR_ER1 = 8'h42;
  localparam logic [7:0] IR_ER2 = 8'h43;

  state_t        state = TLR;
  logic   [ 7:0] ir = IR_IDCODE;
  logic   [ 7:0] ir_sr = '0;
  logic   [31:0] id_sr = '0;
  logic          bypass = 1'b0;
  logic          tdi_q = 1'b0;
  logic          tdo_q = 1'b0;

  function automatic state_t next(input state_t s, input logic tms);
    unique case (s)
      TLR:      return tms ? TLR : RTI;
      RTI:      return tms ? SEL_DR : RTI;
      SEL_DR:   return tms ? SEL_IR : CAP_DR;
      CAP_DR:   return tms ? EXIT1_DR : SHIFT_DR;
      SHIFT_DR: return tms ? EXIT1_DR : SHIFT_DR;
      EXIT1_DR: return tms ? UPD_DR : PAUSE_DR;
      PAUSE_DR: return tms ? EXIT2_DR : PAUSE_DR;
      EXIT2_DR: return tms ? UPD_DR : SHIFT_DR;
      UPD_DR:   return tms ? SEL_DR : RTI;
      SEL_IR:   return tms ? TLR : CAP_IR;
      CAP_IR:   return tms ? EXIT1_IR : SHIFT_IR;
      SHIFT_IR: return tms ? EXIT1_IR : SHIFT_IR;
      EXIT1_IR: return tms ? UPD_IR : PAUSE_IR;
      PAUSE_IR: return tms ? EXIT2_IR : PAUSE_IR;
      EXIT2_IR: return tms ? UPD_IR : SHIFT_IR;
      UPD_IR:   return tms ? SEL_DR : RTI;
      default:  return TLR;
    endcase
  endfunction

  // the state and the TAP's own registers: on the rising edge
  always_ff @(posedge tck_pad_i) begin
    state <= next(state, tms_pad_i);
    tdi_q <= tdi_pad_i;
    unique case (state)
      CAP_IR: ir_sr <= 8'b0000_0001;
      SHIFT_IR: ir_sr <= {tdi_pad_i, ir_sr[7:1]};
      CAP_DR: begin
        id_sr  <= IDCODE;
        bypass <= 1'b0;
      end
      SHIFT_DR: begin
        id_sr  <= {tdi_pad_i, id_sr[31:1]};
        bypass <= tdi_pad_i;
      end
      default: ;
    endcase
  end

  // the IR and TDO: on the falling edge
  always_ff @(negedge tck_pad_i) begin
    if (state == TLR) begin
      ir <= IR_IDCODE;
    end
    else if (state == UPD_IR) begin
      ir <= ir_sr;
    end
    if (state == SHIFT_IR) begin
      tdo_q <= ir_sr[0];
    end
    else if (state == SHIFT_DR) begin
      tdo_q <= (ir == IR_ER1) ? tdo_er1_i
             : (ir == IR_ER2) ? tdo_er2_i
             : (ir == IR_IDCODE) ? id_sr[0]
             : bypass;
    end
  end

  assign tdo_pad_o             = tdo_q;
  assign tck_o                 = tck_pad_i;
  assign tdi_o                 = tdi_q;
  assign test_logic_reset_o    = (state == TLR);
  assign run_test_idle_er1_o   = (state == RTI) & (ir == IR_ER1);
  assign run_test_idle_er2_o   = (state == RTI) & (ir == IR_ER2);
  assign shift_dr_capture_dr_o = (state == SHIFT_DR);
  assign pause_dr_o            = (state == PAUSE_DR);
  assign update_dr_o           = (state == UPD_DR);
  assign enable_er1_o          = (ir == IR_ER1);
  assign enable_er2_o          = (ir == IR_ER2);
endmodule : GW_JTAG

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
