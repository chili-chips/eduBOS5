// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 22, bonus 3: a queue of the MAC array's results, with its
//   counters in hardware. The array writes, the CPU reads.
//
//     write  each output as it leaves the array (mac_array's out), when en
//     pop    the CPU read the oldest: it leaves the queue
//     counts entries: results that wait; free: room left. Two counters,
//            each one up or down a clock, so the CPU reads them, not the
//            pointers
//     drop   a result with no room is lost: a clock's strobe, which sets
//            the sticky flags.overflow in the registers
//
//   The array cannot wait: its pipeline has no stall. So the queue drops,
//   and flags it, rather than hold the array back.
//
//     valid  head is a result: the queue is not empty. It rides with
//            head, for popv and push-and-pop (macq_soc)
//
//   BUG plants a bench's bug:
//     1  the pointers wrap one slot early. The queue then holds SLOTS - 1
//        results, but its counters still count to SLOTS: a full queue
//        writes over its oldest result
//     2  valid says "empty" one result early: it looks at the queue after
//        this pop, not at the word it rides with. The last result reads
//        as not valid
//==========================================================================

module mac_queue
  import mac_pkg::*;
#(
    parameter int SLOTS = 16,  // results it holds: 2 to 64
    parameter int BUG   = 0    // a bench's planted bug (above): 0, 1 or 2
) (
    input  logic       arst_n,
    input  logic       clk,

    input  logic       clear,    // one clock: empty
    input  logic       en,       // 1: the outputs go in
    input  logic       out_vld,  // the array's output, as it leaves
    input  acc_t       out_y,
    input  logic       pop,      // one clock: the CPU read head
    output acc_t       head,     // the oldest result; 0 when empty
    output logic       valid,    // head is a result
    output logic [6:0] entries,  // results that wait
    output logic [6:0] free,     // room left
    output logic       drop      // one clock: a result was lost
);

  typedef logic [$clog2(SLOTS)-1:0] ptr_t;

  if ((SLOTS < 2) || (SLOTS > 64)) begin : g_bad_slots
    $error("mac_queue: SLOTS must be 2 to 64");
  end : g_bad_slots

  // the next slot, round the end
  function automatic ptr_t next(ptr_t p);
    ptr_t last;
    last = ptr_t'(SLOTS - 1);
    if (BUG == 1) begin
      last = ptr_t'(SLOTS - 2);  // the planted bug: one early
    end
    return (p == last) ? '0 : p + 1'b1;
  endfunction

  //--------------------------------------
  // What happens this clock
  //--------------------------------------
  logic wr;  // a result arrives
  logic put;  // and there is room
  logic get;  // the CPU takes one

  assign wr   = en & out_vld;
  assign put  = wr & (free != '0);
  assign get  = pop & (entries != '0);
  assign drop = wr & ~put;

  //--------------------------------------
  // The slots: LUT RAM, no reset
  //--------------------------------------
  (* ram_style = "distributed" *)
  acc_t mem[SLOTS]  /* synthesis syn_ramstyle = "distributed_ram" */;
  ptr_t wp, rp;

  always_ff @(posedge clk) begin : _mem
    if (put == 1'b1) begin
      mem[wp] <= out_y;
    end
  end : _mem

  assign head = (entries == '0) ? '0 : mem[rp];

  if (BUG == 2) begin : g_bug_valid
    assign valid = (entries > 7'd1);  // the planted bug: the count after the pop
  end : g_bug_valid

  else begin : g_valid
    assign valid = (entries != '0);
  end : g_valid

  //--------------------------------------
  // The pointers and the two counters
  //--------------------------------------
  always_ff @(negedge arst_n or posedge clk) begin : _counts
    if (arst_n == 1'b0) begin
      wp      <= '0;
      rp      <= '0;
      entries <= '0;
      free    <= 7'(SLOTS);
    end
    else if (clear == 1'b1) begin
      wp      <= '0;
      rp      <= '0;
      entries <= '0;
      free    <= 7'(SLOTS);
    end
    else begin
      if (put == 1'b1) begin
        wp <= next(wp);
      end
      if (get == 1'b1) begin
        rp <= next(rp);
      end
      unique case ({
        put, get
      })
        2'b10: begin
          entries <= entries + 1'b1;
          free    <= free - 1'b1;
        end
        2'b01: begin
          entries <= entries - 1'b1;
          free    <= free + 1'b1;
        end
        default: ;  // none, or one in and one out
      endcase
    end
  end : _counts

endmodule : mac_queue

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: soundmind: music by machine learning
// -----------------------------------------------------------------------------
