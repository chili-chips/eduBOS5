// SPDX-FileCopyrightText: 2022-2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   CPU123 lab 2: the instruction decoder. A program counter walks a ROM of
//   RISC-V instructions; each one is loaded into the instruction register,
//   decoded (one-hot: which kind is it?), and its immediates assembled.
//
//     27 MHz -> fpga_pll -> clk (54 MHz), srst_n; S1 -> synchronizer
//     step counter -> step (one instruction every STEP_CLKS clocks)
//     pc -> ROM -> instr -> decoder, immediates
//
//   LEDs: LED5 a beat (it toggles at each step), LED4 ALUREG, LED3 ALUIMM,
//   LED2 LOAD, LED1 STORE, LED0 JAL. A SYSTEM instruction turns them all
//   off.
//==========================================================================

module cpu123_lab2
  import edubos5_pkg::*;
#(
    parameter int STEP_CLKS = 16_777_216  // clocks per step: 0.31 s at 54 MHz (bench: 1)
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
  // Step: slow enough to follow on the LEDs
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
  logic      [2:0] rom_addr;  // ROM I/O
  cpu_data_t       rom_dout;

  assign rom_addr = pc[4:2];

  ROM u_mem (
      .dout_o (rom_dout),
      .ad_i   (rom_addr)
  );

  //-------------------------------------------------
  // Program counter and instruction register: at each step, load the
  // instruction at pc, and move pc on to the next one
  //-------------------------------------------------
  instr_t instr;
  logic   beat;  // toggles at each step

  always_ff @(posedge clk) begin : _fetch
    if (srst == HI) begin
      pc                <= '0;
      instr.opcode      <= ALUREG;  // add x0, x0, x0: a NOP
      instr.grp.reg2reg <= '0;
      beat              <= LO;
    end
    else if (step == HI) begin
      instr <= instr_t'(rom_dout);
      pc    <= pc + cpu_pc_t'(1);
      beat  <= ~beat;
    end
  end : _fetch

  //-------------------------------------------------
  // Instruction decoder: one-hot, a bit for each kind
  //-------------------------------------------------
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
  // Assembly of immediates: wires from the instruction's bits, and the
  // sign (bit 31) copied into the bits on top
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
  // Decoded now, used in later labs: the immediates (lab 4 on), the jumps
  // and branches (lab 5), LUI and AUIPC (lab 6)
  //-------------------------------------------------
  logic [3:0] NC_decode;
  cpu_data_t NC_imm_iload, NC_imm_uload, NC_imm_store, NC_imm_brnch, NC_imm_jump;

  assign NC_decode = {instr_decode.BRNCH, instr_decode.JALR, instr_decode.AUIPC, instr_decode.LUI};
  assign NC_imm_iload = imm_iload;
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
      led = {
        beat,
        instr_decode.ALUREG,
        instr_decode.ALUIMM,
        instr_decode.LOAD,
        instr_decode.STORE,
        instr_decode.JAL
      };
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

endmodule : cpu123_lab2

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: CPU123 lab 2: the instruction decoder
// -----------------------------------------------------------------------------
