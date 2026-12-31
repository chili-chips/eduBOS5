// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The wave table on eduSOC (lab 18 part 3: 8 voices; lab 22 step 9: 32).
//   Two buses:
//     bus  the CPU writes a note into registers (wave.rdl), then an order:
//          play, stop or change, for one of VOICES voices
//     mem  the voices read their recordings from the SDRAM
//
//   The engine takes an order only between two samples. An order that comes
//   while it makes one waits (status.busy), 5 us at most.
//
//   tick comes from i2s_audio, once a frame. The sample made on this tick
//   plays in the next frame.
//
//   The lab makes wave_csr from wave.rdl with its own VOICES (make-csr.sh):
//   its voices.sounding has a bit a voice.
//==========================================================================

module wave_synth
  import soc_pkg::*;
  import wavetable_pkg::*;
  import wave_csr_pkg::*;
#(
    parameter int VOICES = 8  // up to 32: as wave_csr's voices.sounding
) (
    soc_if.SLV                 bus,     //  the CPU: page 5
    soc_if.MST                 mem,     //  the recordings, in the SDRAM

    input  logic               tick,    //i a frame starts
    output logic signed [15:0] sample,  //o the voices' sum
    output logic               stall    //o one clock waiting for the SDRAM
);

  typedef enum logic [1:0] {
    PLAY   = 2'd0,
    STOP   = 2'd1,
    CHANGE = 2'd2
  } what_t;

  wave_csr__out_t from_csr;
  wave_csr__in_t  to_csr;

  if ($bits(to_csr.voices.sounding.next) != VOICES) begin : g_bad_voices
    $error("wave_synth: VOICES must match wave_csr's voices.sounding");
  end : g_bad_voices

  //--------------------------------------
  // The registers
  //--------------------------------------
  logic wr_ack, rd_ack;
  logic [SOC_DATAW-1:0] wr_biten;

  for (genvar i = 0; i < SOC_BYTES; i++) begin : g_biten
    assign wr_biten[i*8+:8] = {8{bus.we[i]}};
  end

  assign bus.rdy = wr_ack | rd_ack;

  logic                               is_wr;
  logic [WAVE_CSR_MIN_ADDR_WIDTH-1:0] cpuif_addr;
  assign is_wr      = |bus.we;
  assign cpuif_addr = {bus.addr[WAVE_CSR_MIN_ADDR_WIDTH-1:SOC_ADDRL], 2'b00};

  wave_csr u_csr (
      .clk    (bus.clk),
      .arst_n (bus.arst_n),

      .s_cpuif_req          (bus.vld),
      .s_cpuif_req_is_wr    (is_wr),
      .s_cpuif_addr         (cpuif_addr),
      .s_cpuif_wr_data      (bus.wdat),
      .s_cpuif_wr_biten     (wr_biten),
      .s_cpuif_req_stall_wr (  /*LINT:OK*/),  // never stalls
      .s_cpuif_req_stall_rd (  /*LINT:OK*/),
      .s_cpuif_rd_ack       (rd_ack),
      .s_cpuif_rd_err       (  /*LINT:OK*/),  // soc_if has no error path
      .s_cpuif_rd_data      (bus.rdat),
      .s_cpuif_wr_ack       (wr_ack),
      .s_cpuif_wr_err       (  /*LINT:OK*/),

      .hwif_in  (to_csr),
      .hwif_out (from_csr)
  );

  //--------------------------------------
  // An order: it waits for the engine, then goes in one clock
  //--------------------------------------
  wt_note_t              note;
  what_t                 what;
  logic                  waiting;
  logic                  go;
  logic                  idle;
  logic     [VOICES-1:0] sounding;
  logic     [      31:0] ticks;

  always_comb begin : _note
    note.sound.start      = from_csr.first.addr.value;
    note.sound.loop_start = from_csr.loop_start.addr.value;
    note.sound.loop_end   = from_csr.loop_end.addr.value;
    note.sound.stop       = from_csr.last.addr.value;
    note.sound.loop       = from_csr.tone.loop.value;
    note.step             = from_csr.tone.step.value;
    note.level            = from_csr.tone.loudness.value;
    note.rel_step         = from_csr.fade.fall.value;
    note.nearest          = from_csr.tone.nearest.value;
  end : _note

  assign what = what_t'(from_csr.order.what.value);

  // a tick starts a sample on this clock: the order lets it go first
  assign go   = waiting & idle & ~tick;

  always_ff @(negedge bus.arst_n or posedge bus.clk) begin : _order
    if (bus.arst_n == 1'b0) begin
      waiting <= 1'b0;
      ticks   <= '0;
    end
    else begin
      if (from_csr.order_trigger.write.value == 1'b1) begin
        waiting <= 1'b1;
      end
      else if (go == 1'b1) begin
        waiting <= 1'b0;
      end
      if (tick == 1'b1) begin
        ticks <= ticks + 1'b1;
      end
    end
  end : _order

  always_comb begin : _status
    to_csr                      = '0;
    to_csr.voices.sounding.next = sounding;
    to_csr.status.busy.next     = waiting | from_csr.order_trigger.write.value;
    to_csr.ticks.samples.next   = ticks;
  end : _status

  //--------------------------------------
  // The voices, and their reads
  //--------------------------------------
  waddr_t mem_addr;

  logic  do_play;
  logic  do_stop;
  logic  do_change;
  assign do_play   = go & (what == PLAY);
  assign do_stop   = go & (what == STOP);
  assign do_change = go & (what == CHANGE);

  synth_wavetable #(
      .VOICES  (VOICES),
      .FIFO_AW (4)
  ) u_voices (
      .clk      (bus.clk),
      .srst_n   (bus.arst_n),
      .play     (do_play),
      .stop     (do_stop),
      .change   (do_change),
      .voice    (from_csr.order.voice.value),
      .note     (note),
      .tick     (tick),
      .idle     (idle),
      .done     (  /*LINT:OK*/),               // the I2S takes the sample at the next tick
      .sample   (sample),
      .sounding (sounding),
      .stall    (stall),
      .mem_vld  (mem.vld),
      .mem_addr (mem_addr),
      .mem_rdy  (mem.rdy),
      .mem_rdat (mem.rdat)
  );

  assign mem.addr = {SDRAM_PAGE, 5'd0, mem_addr};
  assign mem.we   = '0;
  assign mem.wdat = '0;

endmodule : wave_synth

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
