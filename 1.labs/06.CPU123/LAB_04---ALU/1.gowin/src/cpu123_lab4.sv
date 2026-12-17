// SPDX-FileCopyrightText: 2022-2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   CPU123 lab 4: the ALU. Lab 3's CPU (decoder, register file, 3-step
//   FSM) gets the ALU: the 19 ALUREG and ALUIMM instructions of RV32I
//   compute, and write their result back to rd.
//
//     27 MHz -> fpga_pll -> clk (54 MHz), srst_n; S1 -> synchronizer
//     step counter -> step (one CPU step every STEP_CLKS clocks)
//     ROM -> FETCH_INSTR -> FETCH_REGS -> EXECUTE (ALU, write back)
//
//   LEDs: LED5 ALUREG, LED4 ALUIMM, LED3..LED0 the ALU result's bits 3..0.
//   A SYSTEM instruction turns them all off.
//==========================================================================

module cpu123_lab4
  import edubos5_pkg::*;
#(
    parameter int STEP_CLKS = 16_777_216  // clocks per CPU step: 0.31 s at 54 MHz (bench: 1)
) (
    input  logic       clk_27,   // 27 MHz oscillator
    input  logic       rst_btn,  // S1: 1 while pressed, resets the CPU
    output logic [5:0] led_n     // LED0..LED5: 0 lights
);

  localparam int STEP_W = (STEP_CLKS > 1) ? $clog2(STEP_CLKS) : 1;

  //-------------------------------------------------
  // Clock and reset: 27 MHz x 2 = 54 MHz. The reset holds until the PLL
  // locks, and while S1 is pressed
  //-------------------------------------------------
  logic clk;
  logic srst_n;  // from the PLL
  logic srst;  // the CPU's reset

  fpga_pll #(
      .MULT (2)
  ) u_pll (
      .clk_27    (clk_27),
      .force_rst (1'b0),
      .srst_n    (srst_n),
      .clk       (clk)
  );

  // S1 through two flops, a synchronizer: the button changes when it
  // likes, not on our clock. The second flop gives the first a whole clock
  // to settle
  logic [1:0] s1_sync;

  always_ff @(posedge clk) begin : _s1_sync
    if (srst_n == LO) begin
      s1_sync <= '1;  // as if pressed: the reset holds until S1 is seen let go
    end
    else begin
      s1_sync <= {s1_sync[0], rst_btn};
    end
  end : _s1_sync

  assign srst = ~srst_n | s1_sync[1];

  //-------------------------------------------------
  // CPU step: slow enough to follow on the LEDs
  //-------------------------------------------------
  logic [STEP_W-1:0] step_cnt;
  logic              step;

  always_ff @(posedge clk) begin : _step
    if (srst == HI) begin
      step_cnt <= '0;
      step     <= LO;
    end
    else if (step_cnt == STEP_W'(STEP_CLKS - 1)) begin
      step_cnt <= '0;
      step     <= HI;
    end
    else begin
      step_cnt <= step_cnt + STEP_W'(1);
      step     <= LO;
    end
  end : _step

  //-------------------------------------------------
  // Instruction storage
  //-------------------------------------------------
  cpu_pc_t         pc;
  logic      [7:0] rom_addr;  // -\ ROM I/O
  cpu_data_t       rom_dout;  // -/

  assign rom_addr = pc[9:2];

  ROM u_instr_rom (
      .dout_o (rom_dout),
      .ad_i   (rom_addr)
  );

  //-------------------------------------------------
  // Instruction decoder
  //-------------------------------------------------
  instr_t        instr;
  instr_decode_t instr_decode;

  always_comb begin : _instr_decode
    instr_decode = '0;

    unique case (instr.opcode)
      ALUREG:  instr_decode.ALUREG = HI;
      ALUIMM:  instr_decode.ALUIMM = HI;
      BRNCH:   instr_decode.BRNCH = HI;
      JALR:    instr_decode.JALR = HI;
      JAL:     instr_decode.JAL = HI;
      AUIPC:   instr_decode.AUIPC = HI;
      LUI:     instr_decode.LUI = HI;
      LOAD:    instr_decode.LOAD = HI;
      STORE:   instr_decode.STORE = HI;
      SYSTEM:  instr_decode.SYSTEM = HI;
      default: instr_decode.SYSTEM = HI;
    endcase
  end : _instr_decode

  //-------------------------------------------------
  // Assembly of immediates
  //-------------------------------------------------
  cpu_data_t imm_iload, imm_uload, imm_store, imm_brnch, imm_jump;

  always_comb begin : _immediates
    imm_iload = {
      {20{instr.grp.imm.imm11_0[11]}},  // [31:12] the sign
      instr.grp.imm.imm11_0  // [11:0]
    };

    imm_uload = {
      instr.grp.uimm.imm31_12,  // [31:12]
      12'd0  // [11:0]
    };

    imm_store = {
      {20{instr.grp.store.imm11_5[11]}},  // [31:12] the sign
      instr.grp.store.imm11_5,  // [11:5]
      instr.grp.store.imm4_0  // [4:0]
    };

    imm_brnch = {
      {20{instr.grp.brnch.imm12}},  // [31:12] the sign
      instr.grp.brnch.imm11,  // [11]
      instr.grp.brnch.imm10_5,  // [10:5]
      instr.grp.brnch.imm4_1,  // [4:1]
      1'b0  // [0]
    };

    imm_jump = {
      {12{instr.grp.jump.imm20}},  // [31:20] the sign
      instr.grp.jump.imm19_12,  // [19:12]
      instr.grp.jump.imm11,  // [11]
      instr.grp.jump.imm10_1,  // [10:1]
      1'b0  // [0]
    };
  end : _immediates

  //-------------------------------------------------
  // Register file: 32 registers of 32 bits, one write port, two read
  // ports. x0 is never written, and reads as 0
  //-------------------------------------------------
  cpu_data_t rf[32];
  cpu_data_t rs1, rs2;
  cpu_data_t rf_wdat;
  logic      rf_we;  // write enable for the register file

  always_ff @(posedge clk) begin : _rf_write
    if (rf_we == HI) begin
      rf[instr.grp.reg2reg.rd] <= rf_wdat;
    end
  end : _rf_write

  //-------------------------------------------------
  // Execution FSM: three steps an instruction
  //-------------------------------------------------
  typedef enum logic [1:0] {
    FETCH_INSTR = 2'd0,
    FETCH_REGS  = 2'd1,
    EXECUTE     = 2'd2
  } state_t;

  state_t state;

  always_ff @(posedge clk) begin : _fsm
    if (srst == HI) begin
      pc                <= '0;
      state             <= FETCH_INSTR;
      instr.opcode      <= ALUREG;  // add x0, x0, x0: a NOP
      instr.grp.reg2reg <= '0;
    end
    else if (step == HI) begin
      unique case (state)
        FETCH_INSTR: begin
          instr <= instr_t'(rom_dout);
          state <= FETCH_REGS;
        end

        FETCH_REGS: begin
          state <= EXECUTE;
        end

        EXECUTE: begin
          pc    <= pc + cpu_pc_t'(1);
          state <= FETCH_INSTR;
        end

        default: begin
          state <= FETCH_INSTR;
        end
      endcase
    end
  end : _fsm

  // the two read ports, in FETCH_REGS: data flops, no reset
  always_ff @(posedge clk) begin : _rf_read
    if ((step == HI) && (state == FETCH_REGS)) begin
      rs1 <= (instr.grp.reg2reg.rs1 == '0) ? '0 : rf[instr.grp.reg2reg.rs1];
      rs2 <= (instr.grp.reg2reg.rs2 == '0) ? '0 : rf[instr.grp.reg2reg.rs2];
    end
  end : _rf_read

  //-------------------------------------------------
  // The ALU
  //-------------------------------------------------
  logic [4:0] shamt;  // SHift AMounT, from the immediate or rs2
  cpu_data_t aluin_1, aluin_2, alu_out;  // 32-bit IO of the ALU

  always_comb begin : _alu
    aluin_1 = rs1;

    if (instr_decode.ALUREG == HI) begin
      shamt   = rs2[4:0];
      aluin_2 = rs2;
    end
    else begin
      shamt   = instr.grp.imm.imm11_0[4:0];
      aluin_2 = imm_iload;
    end

    unique case (instr.grp.reg2reg.func3)
      // math: Add; Subtract. ADDI has no SUBI twin: an ADDI of -x does it
      ADD_SUB: begin
        if ((instr_decode.ALUIMM == HI) || (instr.grp.reg2reg.func7 == SEL_FIRST)) begin
          alu_out = aluin_1 + aluin_2;
        end
        else begin
          alu_out = aluin_1 - aluin_2;
        end
      end

      // comparisons: Set if Less Than, signed; Set if Less Than, Unsigned
      SLT:  alu_out = cpu_data_t'($signed(aluin_1) < $signed(aluin_2));
      SLTU: alu_out = cpu_data_t'(aluin_1 < aluin_2);

      // shifts: Left Logical; Right Logical or Arithmetic
      SLL: alu_out = aluin_1 << shamt;

      SRL_SRA: begin
        if (instr.grp.reg2reg.func7 == SEL_FIRST) begin
          alu_out = aluin_1 >> shamt;  // logical: 0s come in
        end
        else begin
          alu_out = cpu_data_t'($signed(aluin_1) >>> shamt);  // arithmetic: the sign comes in
        end
      end

      // logic operations
      XOR: alu_out = aluin_1 ^ aluin_2;
      OR:  alu_out = aluin_1 | aluin_2;
      AND: alu_out = aluin_1 & aluin_2;

      default: alu_out = aluin_1;
    endcase
  end : _alu

  //-------------------------------------------------
  // Write back: an ALU instruction writes its result to rd. x0 is not
  // writable
  //-------------------------------------------------
  assign rf_we   = step
                 & (state == EXECUTE)
                 & (instr.grp.reg2reg.rd != '0)
                 & (instr_decode.ALUIMM | instr_decode.ALUREG);
  assign rf_wdat = alu_out;

  //-------------------------------------------------
  // Decoded now, used in later labs: the jumps and branches (lab 5), LUI
  // and AUIPC (lab 6), LOAD and STORE (lab 8)
  //-------------------------------------------------
  logic [6:0] NC_decode;
  cpu_data_t NC_imm_uload, NC_imm_store, NC_imm_brnch, NC_imm_jump;

  assign NC_decode = {
    instr_decode.BRNCH,
    instr_decode.JALR,
    instr_decode.JAL,
    instr_decode.AUIPC,
    instr_decode.LUI,
    instr_decode.LOAD,
    instr_decode.STORE
  };
  assign NC_imm_uload = imm_uload;
  assign NC_imm_store = imm_store;
  assign NC_imm_brnch = imm_brnch;
  assign NC_imm_jump = imm_jump;

  //-------------------------------------------------
  // Trace on the LEDs: a flop at each pin
  //-------------------------------------------------
  logic [5:0] led;  // 1: lit

  always_comb begin : _led
    led = '0;
    if (instr_decode.SYSTEM == LO) begin
      led = {instr_decode.ALUREG, instr_decode.ALUIMM, alu_out[3:0]};
    end
  end : _led

  always_ff @(posedge clk) begin : _led_pins
    if (srst == HI) begin
      led_n <= '1;
    end
    else begin
      led_n <= ~led;
    end
  end : _led_pins

endmodule : cpu123_lab4

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: CPU123 lab 4: the ALU
// -----------------------------------------------------------------------------
