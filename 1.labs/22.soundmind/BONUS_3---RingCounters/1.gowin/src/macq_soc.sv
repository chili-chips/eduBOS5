// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 22, bonus 3: step 6's MAC array (mac6_soc), its results also in
//   a queue with hardware counters.
//     macq_csr   its registers (macq.rdl, PeakRDL): step 6's, and the
//                queue's: outq, counts, the sticky overflow, pop
//     mac_array  the lanes and the memories, RING on
//     mac_queue  the results, as they leave the array; a register read
//                of pop takes the oldest
//   A push writes the register, and a clock later the sample goes into X
//   and the layer runs. Page 6, as step 3 (mac_pkg's map).
//   Every access answers a clock after it is taken. While a layer runs,
//   only a register read is taken: any other access waits, so the CPU
//   cannot change a running layer, and its read of R gets the new outputs.
//==========================================================================

module macq_soc
  import soc_pkg::*;
  import mac_pkg::*;
  import macq_csr_pkg::*;
#(
    parameter int N     = 8,    // lanes: 4, 8, 16 or 32
    parameter int SLOTS = 16,   // the queue's results
    parameter bit BUG   = 1'b0  // mac_queue: the bench's planted bug
) (
    soc_if.SLV bus  //  the CPU's page 6
);

  //--------------------------------------
  // The access: which window, and is it taken now
  //--------------------------------------
  win_e win;
  logic is_wr;
  logic busy;
  logic wait_busy;  // it must wait for the layer
  logic take;  // the access happens in this clock
  logic ack;  // it happened: rdy
  logic from_r;  // it read R

  assign win       = win_e'(bus.addr[18:16]);
  assign is_wr     = |bus.we;
  assign wait_busy = busy & ~((win == WIN_CSR) & ~is_wr);
  assign take      = bus.vld & ~ack & ~wait_busy;

  always_ff @(negedge bus.arst_n or posedge bus.clk) begin : _ack
    if (bus.arst_n == 1'b0) begin
      ack    <= 1'b0;
      from_r <= 1'b0;
    end
    else begin
      ack <= take;
      if (take == 1'b1) begin
        from_r <= (win == WIN_R);
      end
    end
  end : _ack

  //--------------------------------------
  // The registers
  //--------------------------------------
  macq_csr__out_t                               from_csr;
  macq_csr__in_t                                to_csr;
  logic                                         csr_req;
  logic           [MACQ_CSR_MIN_ADDR_WIDTH-1:0] csr_addr;
  logic           [                       31:0] csr_biten;
  soc_data_t                                    csr_rdata;
  soc_data_t                                    rdata_q;  // a register's read data

  assign csr_req  = take & (win == WIN_CSR);
  assign csr_addr = {bus.addr[MACQ_CSR_MIN_ADDR_WIDTH-1:SOC_ADDRL], 2'b00};

  for (genvar i = 0; i < SOC_BYTES; i++) begin : g_biten
    assign csr_biten[i*8+:8] = {8{bus.we[i]}};
  end : g_biten

  macq_csr u_csr (
      .clk    (bus.clk),
      .arst_n (bus.arst_n),

      .s_cpuif_req          (csr_req),
      .s_cpuif_req_is_wr    (is_wr),
      .s_cpuif_addr         (csr_addr),
      .s_cpuif_wr_data      (bus.wdat),
      .s_cpuif_wr_biten     (csr_biten),
      .s_cpuif_req_stall_wr (  /*LINT:OK*/),  // never stalls
      .s_cpuif_req_stall_rd (  /*LINT:OK*/),
      .s_cpuif_rd_ack       (  /*LINT:OK*/),  // in the clock of the access
      .s_cpuif_rd_err       (  /*LINT:OK*/),  // soc_if has no error path
      .s_cpuif_rd_data      (csr_rdata),
      .s_cpuif_wr_ack       (  /*LINT:OK*/),
      .s_cpuif_wr_err       (  /*LINT:OK*/),

      .hwif_in  (to_csr),
      .hwif_out (from_csr)
  );

  always_ff @(posedge bus.clk) begin : _rdata
    if (take == 1'b1) begin
      rdata_q <= (csr_req == 1'b1) ? csr_rdata : '0;  // W, P, X read 0
    end
  end : _rdata

  //--------------------------------------
  // The layer the registers hold
  //--------------------------------------
  layer_t  layer;
  ring_t   ring;
  logic    push;  // a clock after the write: the sample is in the register
  clocks_t clocks;

  assign layer = '{
          w_base: from_csr.w_base.chunk.value,
          rows: from_csr.shape.rows.value,
          chunks: from_csr.shape.chunks.value,
          x_in: from_csr.x_io.x_in.value,
          x_out: from_csr.x_io.x_out.value,
          to_x: from_csr.x_io.to_x.value,
          p_base: from_csr.post.p_base.value,
          shift: from_csr.post.shift.value,
          lo: from_csr.lo.value.value,
          hi: from_csr.hi.value.value
      };

  always_ff @(negedge bus.arst_n or posedge bus.clk) begin : _push
    if (bus.arst_n == 1'b0) begin
      push <= 1'b0;
    end
    else begin
      push <= from_csr.push.sample.swmod;
    end
  end : _push

  assign ring = '{
          log2: from_csr.ring.log2.value,
          push: push,
          sample : from_csr.push.sample.value
      };

  assign to_csr.status.busy.next = busy;
  assign to_csr.status.lanes_log2.next = 4'($clog2(N));
  assign to_csr.clocks.value.next = clocks;

  //--------------------------------------
  // The array, and the CPU's writes into its memories
  //--------------------------------------
  mem_wr_t wr;
  acc_t    r_data;
  out_t    out;  // each output, as it leaves

  assign wr = '{
          w: take & is_wr & (win == WIN_W),
          p: take & is_wr & (win == WIN_P),
          x: take & is_wr & (win == WIN_X),
          word: bus.addr[12:2],
          be: bus.we,
          data: bus.wdat
      };

  mac_array #(
      .N    (N),
      .RING (1'b1)
  ) u_array (
      .arst_n (bus.arst_n),
      .clk    (bus.clk),
      .layer  (layer),
      .ring   (ring),
      .start  (from_csr.ctrl.start.value),
      .clear  (from_csr.ctrl.clear.value),
      .busy   (busy),
      .clocks (clocks),
      .wr     (wr),
      .r_addr (bus.addr[7:2]),
      .r_data (r_data),
      .out    (out)
  );

  //--------------------------------------
  // The queue of results
  //--------------------------------------
  acc_t       q_head;
  logic [6:0] q_entries, q_free;
  logic       q_drop;

  mac_queue #(
      .SLOTS (SLOTS),
      .BUG   (BUG)
  ) u_queue (
      .arst_n  (bus.arst_n),
      .clk     (bus.clk),
      .clear   (from_csr.ctrl.clear.value),
      .en      (from_csr.outq.en.value),
      .out_vld (out.vld),
      .out_y   (out.y),
      .pop     (from_csr.pop.data.swacc),
      .head    (q_head),
      .entries (q_entries),
      .free    (q_free),
      .drop    (q_drop)
  );

  assign to_csr.outq.size.next = 7'(SLOTS);
  assign to_csr.counts.entries.next = q_entries;
  assign to_csr.counts.free.next = q_free;
  assign to_csr.flags.overflow.hwset = q_drop;
  assign to_csr.pop.data.next = q_head;

  assign bus.rdy  = ack;
  assign bus.rdat = (from_r == 1'b1) ? soc_data_t'(r_data) : rdata_q;

endmodule : macq_soc

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: soundmind: music by machine learning
// -----------------------------------------------------------------------------
