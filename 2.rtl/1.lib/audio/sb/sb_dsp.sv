// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 19, part 8: the Sound Blaster Pro 2's DSP, version 3.02, the part
//   of it a game uses to play 8-bit sound.
//
//     +C command -> parser --> the DMA: drq, dack --> FIFO --> DAC -> pcm
//     +6 reset      |                                       ^
//     +A, +E <---- the read buffer                   the rate: 256 - TC us
//
//   The commands (Creative's Sound Blaster Series Hardware Programming
//   Guide, chapter 6):
//     10 d        direct DAC: d out at once
//     14 lo hi    8-bit single-cycle DMA, lo hi + 1 bytes
//     1C          8-bit auto-init DMA, blocks of the 48 size
//     40 tc       the time constant: a byte every 256 - tc us
//     48 lo hi    the block size, less 1
//     90, 91      high-speed auto-init, single-cycle: no commands until
//                 the end (91) or a reset (90)
//     D0, D4      pause, continue the DMA
//     D1, D3      speaker on, off: the DAC to the mixer, or silence
//     D8          the speaker: ff on, 00 off
//     DA          exit auto-init at the end of this block
//     80 lo hi    silence: lo hi + 1 bytes of 80 at the rate, no DMA, then
//                 the IRQ
//     E0 b        identification: ~b to read
//     E1          the version: 3, 2
//     E4 b, E8    the test register: write b, read it back
//     F2          the IRQ, at once
//     20          direct ADC: 80, silence (the card has no input here)
//   Others are dropped. A 14 during auto-init starts when the block ends.
//
//   80, E0, E4, E8 as DOSBox-X does them (src/hardware/sblaster.cpp):
//     E0 and E8 start the read buffer over, then answer one byte.
//     80's IRQ comes (len + 1) x (256 - TC) us on, the 8-bit IRQ.
//   Two choices of ours:
//     80 drives the DAC with 80 for each byte, so silence is heard.
//     DOSBox-X only times the IRQ and leaves the DAC alone.
//     80 during a DMA transfer ends it, as a 14 would; DOSBox-X runs both.
//     The test register is cleared at power-up only.
//
//   - Reset: 1 to +6, then 0: everything stops, the speaker off, TC 45, and
//     RESET_US later the read buffer holds aa
//   - The block: the DSP counts the bytes the DMA brings. At its end the
//     IRQ; auto-init starts the next block, single-cycle stops
//   - Stereo (the mixer's 0x0E bit 1): the bytes go left, right, left, ...
//     at the byte rate: TC is set for twice the sample rate, as on the SB
//     Pro. The first byte after a write of 0x0E goes left
//   - The DAC holds its last byte; the FIFO is 4 bytes, so the DMA's count
//     is at most 4 ahead of what plays
//
//   The FIFO's depth:
//     The fastest legal rate is a byte every 23 us (TC 233, 44.1 kHz mono).
//     The DMA goes first on the SDRAM and waits well under 1 us a byte.
//     4 bytes ride out a stall of 69 us or more.
//   The underrun flag:
//     A byte is due and the FIFO is empty, while the DMA runs, not paused.
//     The DAC then holds its last byte, as a real card would.
//     It stays set until the DSP's reset. Not a DSP register: DSP 3.02
//     has none. It is for the benches.
//==========================================================================

module sb_dsp #(
    parameter int RESET_US = 20  // from the reset's end to aa
) (
    input  logic               arst_n,     //i
    input  logic               clk,        //i
    input  logic               tick_1us,   //i
    // the ports
    input  logic               reset_wr,   //i one clock: a write of +6
    input  logic               cmd_wr,     //i a write of +C
    input  logic               data_rd,    //i a read of +A: the next byte
    input  logic               status_rd,  //i a read of +E: the IRQ is answered
    input  logic        [ 7:0] wr_data,    //i
    output logic        [ 7:0] rd_data,    //o +A
    output logic               rd_avail,   //o +E bit 7: a byte to read
    output logic               wr_busy,    //o +C bit 7: no command taken now
    output logic               irq,        //o the 8-bit IRQ
    // DMA channel 1
    output logic               drq,        //o a byte wanted
    input  logic               dack,       //i one clock: dma_data is it
    input  logic        [ 7:0] dma_data,   //i
    // the mixer
    input  logic               stereo,     //i 0x0E bit 1
    input  logic               lr_reset,   //i one clock: 0x0E written
    // the DAC, to the mixer
    output logic signed [15:0] pcm_l,      //o
    output logic signed [15:0] pcm_r,      //o
    output logic               underrun    //o sticky: a byte due, the FIFO empty
);

  localparam int RW = $clog2(RESET_US + 1);

  //--------------------------------------
  // The parser and the DMA's state
  //--------------------------------------
  typedef struct packed {
    logic        silent;  // [38]   80: bytes of silence, no DMA
    logic        on;      // [37]   a transfer runs
    logic        auto_i;  // [36]   auto-init
    logic        hs;      // [35]   high-speed: no commands
    logic        paused;  // [34]   D0
    logic        leave;   // [33]   DA: stop at the block's end
    logic        next;    // [32]   a 14 waits for the block's end
    logic [15:0] next_n;  // [31:16] its length, less 1
    logic [15:0] left;    // [15:0] bytes of the block still to come, less 1
  } dma_t;

  // a transfer starts: its first block
  function automatic dma_t start(input logic [15:0] n, input logic auto_i, input logic hs);
    dma_t d;
    d        = '0;
    d.on     = 1'b1;
    d.auto_i = auto_i;
    d.hs     = hs;
    d.left   = n;
    return d;
  endfunction
  // the DSP's registers
  typedef struct packed {
    dma_t          dma;
    logic [7:0]    cmd;       // the command whose bytes come
    logic [1:0]    need;      // its bytes still to come
    logic [7:0]    arg;       // its first byte
    logic [7:0]    tc;
    logic [15:0]   blk;
    logic          speaker;
    logic          in_reset;  // 1 written to +6
    logic [RW-1:0] ready;     // us to aa; 0: none due
    logic          irq;
    logic          fresh;     // a transfer starts: the rate's count starts over
    logic [7:0]    test_reg;  // E4 writes it, E8 reads it
  } dsp_t;

  // the time constant after a reset, as DOSBox-X has it: 211 us a byte
  localparam logic [7:0] TC_RESET = 8'd45;

  dsp_t dsp, dsp_n;

  logic [   7:0] tc;
  logic          speaker;
  logic          in_reset;
  logic          fresh;
  logic [RW-1:0] ready;
  logic          sil;  // 80: a byte of silence is due

  assign tc       = dsp.tc;
  assign speaker  = dsp.speaker;
  assign in_reset = dsp.in_reset;
  assign fresh    = dsp.fresh;
  assign ready    = dsp.ready;
  assign irq      = dsp.irq;

  // the read buffer: two bytes (E1 answers two)
  logic [7:0] q0, q1;
  logic [1:0] q_n;
  logic       push;
  logic [7:0] push_d;
  logic       push2;  // E1: a second byte

  // a byte the DMA brings, and the block's end
  logic       last;

  assign last = dack & (dsp.dma.left == '0);

  // the next command byte: a command, or one of its bytes
  logic       take;
  logic [7:0] b;

  assign take = cmd_wr & ~dsp.dma.hs & ~in_reset;
  assign b    = wr_data;

  // The next state, in one place. Later steps win over earlier ones:
  //   the DSP's reset > a command byte > the DMA's byte or 80's silence.
  // So a command in the clock of a byte acts on the state after that byte,
  // and the IRQ a block's end sets survives a +E read in the same clock.
  always_comb begin : _next
    dsp_n       = dsp;
    dsp_n.fresh = 1'b0;

    // +E read: the IRQ answered (a new one below still sets it)
    if (status_rd == 1'b1) begin
      dsp_n.irq = 1'b0;
    end

    // the DMA: a byte in; at the block's end the IRQ and what comes next
    if ((dack == 1'b1) && (dsp.in_reset == 1'b0) && (dsp.dma.silent == 1'b0)) begin
      dsp_n.dma.left = dsp.dma.left - 16'd1;
      if (last == 1'b1) begin
        dsp_n.irq = 1'b1;
        if (dsp.dma.next == 1'b1) begin
          dsp_n.dma = start(dsp.dma.next_n, 1'b0, 1'b0);
        end
        else if ((dsp.dma.auto_i == 1'b1) && (dsp.dma.leave == 1'b0)) begin
          dsp_n.dma.left = dsp.blk;
        end
        else begin
          dsp_n.dma = '0;
        end
      end
    end

    // 80: a byte of silence; after the last, the IRQ
    if (sil == 1'b1) begin
      dsp_n.dma.left = dsp.dma.left - 16'd1;
      if (dsp.dma.left == '0) begin
        dsp_n.irq = 1'b1;
        dsp_n.dma = '0;
      end
    end

    // a byte of a command: on the DMA's state after this clock's byte
    if (take == 1'b1) begin
      if (dsp.need != '0) begin
        dsp_n.need = dsp.need - 2'd1;
        dsp_n.arg  = b;
        if (dsp.need == 2'd1) begin
          unique case (dsp.cmd)
            8'h40: dsp_n.tc = b;
            8'h48: dsp_n.blk = {b, dsp.arg};
            8'h14: begin
              if ((dsp_n.dma.on == 1'b1) && (dsp_n.dma.auto_i == 1'b1)) begin
                dsp_n.dma.next   = 1'b1;
                dsp_n.dma.next_n = {b, dsp.arg};
              end
              else begin
                dsp_n.dma   = start({b, dsp.arg}, 1'b0, 1'b0);
                dsp_n.fresh = 1'b1;
              end
            end
            8'h80: begin
              dsp_n.dma        = start({b, dsp.arg}, 1'b0, 1'b0);
              dsp_n.dma.silent = 1'b1;
              dsp_n.fresh      = 1'b1;
            end
            8'hE4: dsp_n.test_reg = b;
            default: begin  // 10: the DAC takes it; E0: an answer (below)
            end
          endcase
        end
      end
      else begin
        dsp_n.cmd = b;
        unique case (b)
          8'h10, 8'h40, 8'hE0, 8'hE4: dsp_n.need = 2'd1;
          8'h14, 8'h48, 8'h80:        dsp_n.need = 2'd2;
          8'h1C: begin
            dsp_n.dma   = start(dsp.blk, 1'b1, 1'b0);
            dsp_n.fresh = 1'b1;
          end
          8'h90: begin
            dsp_n.dma   = start(dsp.blk, 1'b1, 1'b1);
            dsp_n.fresh = 1'b1;
          end
          8'h91: begin
            dsp_n.dma   = start(dsp.blk, 1'b0, 1'b1);
            dsp_n.fresh = 1'b1;
          end
          8'hD0:                      dsp_n.dma.paused = 1'b1;
          8'hD4:                      dsp_n.dma.paused = 1'b0;
          8'hD1:                      dsp_n.speaker = 1'b1;
          8'hD3:                      dsp_n.speaker = 1'b0;
          8'hDA:                      dsp_n.dma.leave = 1'b1;
          8'hF2:                      dsp_n.irq = 1'b1;
          default: begin  // D8, E1, E8, 20: an answer (below); the rest dropped
          end
        endcase
      end
    end

    // the reset: 1, then 0; RESET_US later aa (push, below)
    if (reset_wr == 1'b1) begin
      if (wr_data[0] == 1'b1) begin
        dsp_n.in_reset = 1'b1;
        dsp_n.dma      = '0;
        dsp_n.need     = '0;
        dsp_n.tc       = TC_RESET;
        dsp_n.speaker  = 1'b0;
        dsp_n.irq      = 1'b0;
        dsp_n.fresh    = 1'b0;
        dsp_n.ready    = '0;
      end
      else if (dsp.in_reset == 1'b1) begin
        dsp_n.in_reset = 1'b0;
        dsp_n.ready    = RW'(RESET_US);
      end
    end
    else if ((tick_1us == 1'b1) && (dsp.ready != '0)) begin
      dsp_n.ready = dsp.ready - RW'(1);
    end
  end : _next

  always_ff @(negedge arst_n or posedge clk) begin : _dsp
    if (arst_n == 1'b0) begin
      dsp    <= '0;
      dsp.tc <= TC_RESET;
    end
    else begin
      dsp <= dsp_n;
    end
  end : _dsp

  assign wr_busy = dsp.dma.hs | in_reset;

  //--------------------------------------
  // The read buffer
  //--------------------------------------
  always_comb begin : _push
    push   = 1'b0;
    push2  = 1'b0;
    push_d = 8'hAA;
    if ((tick_1us == 1'b1) && (ready == RW'(1)) && (reset_wr == 1'b0)) begin
      push = 1'b1;  // the reset is over: aa
    end
    else if ((take == 1'b1) && (dsp.need == '0)) begin
      unique case (b)
        8'hD8: begin
          push   = 1'b1;
          push_d = speaker ? 8'hFF : 8'h00;
        end
        8'hE1: begin
          push   = 1'b1;
          push2  = 1'b1;
          push_d = 8'h03;
        end
        8'h20: begin
          push   = 1'b1;
          push_d = 8'h80;
        end
        8'hE8: begin
          push   = 1'b1;
          push_d = dsp.test_reg;
        end
        default: begin
        end
      endcase
    end
    else if ((take == 1'b1) && (dsp.need == 2'd1) && (dsp.cmd == 8'hE0)) begin
      push   = 1'b1;
      push_d = ~b;  // E0 b: its inverse
    end
  end : _push

  always_ff @(negedge arst_n or posedge clk) begin : _rdbuf
    if (arst_n == 1'b0) begin
      q0  <= 8'hFF;
      q1  <= 8'hFF;
      q_n <= '0;
    end
    else if ((reset_wr == 1'b1) && (wr_data[0] == 1'b1)) begin
      q_n <= '0;
    end
    else if (push == 1'b1) begin
      // an answer starts the buffer over: a command's bytes come together
      q0  <= push_d;
      q1  <= 8'h02;
      q_n <= push2 ? 2'd2 : 2'd1;
    end
    else if ((data_rd == 1'b1) && (q_n != '0)) begin
      q0  <= q1;
      q_n <= q_n - 2'd1;
    end
  end : _rdbuf

  assign rd_data  = q0;  // empty: the last byte again
  assign rd_avail = (q_n != '0);

  //--------------------------------------
  // The FIFO: 4 bytes, the DMA's into the DAC
  //--------------------------------------
  logic [7:0] fifo[4];
  logic [1:0] wp, rp;
  logic [2:0] level;
  logic       pop;

  assign drq = dsp.dma.on & ~dsp.dma.silent & ~dsp.dma.paused & ~in_reset & (level != 3'd4);

  always_ff @(negedge arst_n or posedge clk) begin : _fifo
    if (arst_n == 1'b0) begin
      for (int i = 0; i < 4; i++) begin
        fifo[i] <= 8'h80;
      end
      wp    <= '0;
      rp    <= '0;
      level <= '0;
    end
    else if (in_reset == 1'b1) begin
      wp    <= '0;
      rp    <= '0;
      level <= '0;
    end
    else begin
      if (dack == 1'b1) begin
        fifo[wp] <= dma_data;
        wp       <= wp + 2'd1;
      end
      if (pop == 1'b1) begin
        rp <= rp + 2'd1;
      end
      level <= level + 3'(dack) - 3'(pop);
    end
  end : _fifo

  //--------------------------------------
  // The DAC: a byte every 256 - TC us; left, right in stereo
  //--------------------------------------
  logic [7:0] us;  // us into this byte's time
  logic       due;
  logic [7:0] dac_l, dac_r;
  logic lr;  // stereo: the next byte goes right

  assign due = tick_1us & (us == ~tc);  // 255 - tc: 256 - tc us a byte
  assign pop = due & (level != '0) & ~dsp.dma.silent & ~dsp.dma.paused & ~in_reset;
  assign sil = due & dsp.dma.on & dsp.dma.silent & ~in_reset;

  always_ff @(negedge arst_n or posedge clk) begin : _dac
    if (arst_n == 1'b0) begin
      us    <= '0;
      dac_l <= 8'h80;
      dac_r <= 8'h80;
      lr    <= 1'b0;
    end
    else if (in_reset == 1'b1) begin
      us    <= '0;
      dac_l <= 8'h80;
      dac_r <= 8'h80;
      lr    <= 1'b0;
    end
    else begin
      if (fresh == 1'b1) begin
        us <= '0;
      end
      else if (due == 1'b1) begin
        us <= '0;
      end
      else if (tick_1us == 1'b1) begin
        us <= us + 8'd1;
      end
      // 10 d: the DAC at once
      if ((take == 1'b1) && (dsp.need == 2'd1) && (dsp.cmd == 8'h10)) begin
        dac_l <= b;
        dac_r <= b;
      end
      else if (sil == 1'b1) begin
        dac_l <= 8'h80;
        dac_r <= 8'h80;
      end
      else if (pop == 1'b1) begin
        if (stereo == 1'b0) begin
          dac_l <= fifo[rp];
          dac_r <= fifo[rp];
        end
        else if (lr == 1'b0) begin
          dac_l <= fifo[rp];
        end
        else begin
          dac_r <= fifo[rp];
        end
      end
      if (lr_reset == 1'b1) begin
        lr <= 1'b0;
      end
      else if ((pop == 1'b1) && (stereo == 1'b1)) begin
        lr <= ~lr;
      end
    end
  end : _dac

  // the underrun: a byte due with none in the FIFO; the DSP's reset clears it
  always_ff @(negedge arst_n or posedge clk) begin : _underrun
    if (arst_n == 1'b0) begin
      underrun <= 1'b0;
    end
    else if (in_reset == 1'b1) begin
      underrun <= 1'b0;
    end
    else if ((due == 1'b1) && (level == '0) && (dsp.dma.on == 1'b1) &&
             (dsp.dma.silent == 1'b0) && (dsp.dma.paused == 1'b0)) begin
      underrun <= 1'b1;
    end
  end : _underrun

  // unsigned 8 bits to signed 16; the speaker off: silence
  assign pcm_l = speaker ? $signed({~dac_l[7], dac_l[6:0], 8'h00}) : '0;
  assign pcm_r = speaker ? $signed({~dac_r[7], dac_r[6:0], 8'h00}) : '0;

endmodule : sb_dsp

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 19: Soundblaster
// -----------------------------------------------------------------------------
