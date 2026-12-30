// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 22, step 4: the MAC as an instruction. A Custom Function Unit
//   (CFU) for eduBOS5's custom-0 opcode (PLUS_CFU): 4 int8 products added
//   to an int32 accumulator, which goes to rd.
//
//     mac4   rd, rs1, rs2   funct3 0: acc = acc + rs1 . rs2
//     mac4z  rd, rs1, rs2   funct3 1: acc = rs1 . rs2, a row's first word
//
//   rs1 . rs2: the 4 bytes of rs1 times the 4 bytes of rs2, int8 each,
//   lane by lane, added up. Byte 0 is lane 0, as a word load gives the
//   bytes of an int8 array. funct7 is 0; any other funct3 or funct7
//   changes nothing: rd = acc.
//
//   The accumulator lives here, not in a register of the core: an R-type
//   instruction reads only two registers, and a third read port would
//   double the register file. CFU Playground (Google) does the same.
//
//   Its clocks, from the request on (the core's EXECUTE 2):
//     clock 0  the request: rs1, rs2 into step 3's mac_dot, N = 4
//     clock 1  4 products         (mac_dot)
//     clock 2  their sum (mac_dot), plus acc: the answer, rdy
//==========================================================================

module mac_cfu
  import edubos5_pkg::*;
  import mac_pkg::*;
(
    input  logic     arst_n,
    input  logic     clk,

    input  cfu_req_t req,     // from the core: held until rsp.rdy
    output cfu_rsp_t rsp      // one clock: the answer
);

  typedef enum logic [2:0] {
    MAC4  = 3'd0,  // acc + the products
    MAC4Z = 3'd1,  // the products alone
    ACC   = 3'd7   // acc as it is: any other funct3, or funct7 not 0
  } op_e;

  // a request on its way down the pipeline
  typedef struct packed {
    logic vld;  // [3]
    op_e  op;   // [2:0]
  } tag_t;

  //--------------------------------------
  // Take a request once: the core holds it until the answer
  //--------------------------------------
  logic take;
  tag_t t1, t2;

  assign take = req.vld & ~t1.vld & ~t2.vld;

  always_ff @(negedge arst_n or posedge clk) begin : _tags
    if (arst_n == 1'b0) begin
      t1 <= '0;
      t2 <= '0;
    end
    else begin
      t1 <= '{vld: take, op: (req.funct7 == 7'd0) ? op_e'(req.funct3) : ACC};
      t2 <= t1;
    end
  end : _tags

  //--------------------------------------
  // The products and their sum: step 3's lanes, 4 of them
  //--------------------------------------
  acc_t sum;

  mac_dot #(
      .N (4)
  ) u_dot (
      .clk (clk),
      .w   (req.rs1),
      .x   (req.rs2),
      .sum (sum)
  );

  //--------------------------------------
  // The accumulator, and the answer
  //--------------------------------------
  acc_t acc;
  acc_t acc_next;

  always_comb begin : _acc_next
    unique case (t2.op)
      MAC4:    acc_next = acc + sum;
      MAC4Z:   acc_next = sum;
      default: acc_next = acc;
    endcase
  end : _acc_next

  always_ff @(posedge clk) begin : _acc
    if (t2.vld == 1'b1) begin
      acc <= acc_next;
    end
  end : _acc

  assign rsp = '{rdy: t2.vld, dat: acc_next};

endmodule : mac_cfu

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: soundmind: music by machine learning
// -----------------------------------------------------------------------------
