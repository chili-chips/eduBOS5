// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 18, part 4: effects from memory. Part 1's voices play the tune from
// block RAM; each sample then goes through three effects at once: an echo,
// a chorus, a room. S1 picks the one you hear, S2 adds the chords.
//
//   wave_player -> synth_wavetable -> effect_echo   \
//                                     effect_chorus  > one of them -> i2s_master
//                                     effect_reverb /
//
// The effects all run all the time, so a change of effect needs no reset.
//==========================================================================

module lab_18_4
  import synth_pkg::*;
  import wavetable_pkg::*;
  import lab_18_pkg::*;
  import effects_pkg::*;
  import lab_18_4_pkg::*;
#(
    parameter int UNIT_SAMPLES = UNIT,    // a unit of the tune: 163 ms
    parameter int FIFO_AW      = 5,       // a FIFO of 32 samples, 1.3 ms
    parameter int TICK_CLKS    = 540_000  // button samples: every 5 ms
) (
    input  logic       clk_27,    // 27 MHz oscillator
    input  logic       btn_s1,    // S1, S2: 1 while pressed
    input  logic       btn_s2,

    output logic       i2s_bclk,  // to the MAX98357A
    output logic       i2s_lrck,
    output logic       i2s_din,
    output logic       pa_en,

    output logic [5:0] led_n      // LED0..LED5: 0 lights
);

  localparam int TICK_W = $clog2(TICK_CLKS);

  //--------------------------------------
  // Clock and reset: 27 MHz x 4. The reset holds until the PLL locks
  //--------------------------------------
  logic clk;
  logic srst_n;

  fpga_pll u_pll (
      .clk_27    (clk_27),
      .force_rst (1'b0),
      .srst_n    (srst_n),
      .clk       (clk)
  );

  //--------------------------------------
  // S1 and S2: a tick every 5 ms for the debouncers, one pulse a press
  //--------------------------------------
  logic [TICK_W-1:0] tick_cnt;
  logic              btn_tick;
  logic              s1_press;
  logic              s2_press;

  always_ff @(negedge srst_n or posedge clk) begin : _tick
    if (srst_n == 1'b0) begin
      tick_cnt <= '0;
      btn_tick <= 1'b0;
    end
    else begin
      btn_tick <= (tick_cnt == TICK_W'(TICK_CLKS - 1));
      if (tick_cnt == TICK_W'(TICK_CLKS - 1)) begin
        tick_cnt <= '0;
      end
      else begin
        tick_cnt <= tick_cnt + 1'b1;
      end
    end
  end : _tick

  button_press u_s1 (
      .clk    (clk),
      .srst_n (srst_n),
      .tick   (btn_tick),
      .btn    (btn_s1),
      .press  (s1_press)
  );

  button_press u_s2 (
      .clk    (clk),
      .srst_n (srst_n),
      .tick   (btn_tick),
      .btn    (btn_s2),
      .press  (s2_press)
  );

  //--------------------------------------
  // The knobs: the effect (S1) and the chords (S2)
  //--------------------------------------
  effect_t effect;
  logic    chords;

  always_ff @(negedge srst_n or posedge clk) begin : _knobs
    if (srst_n == 1'b0) begin
      effect <= EFFECT_DRY;
      chords <= 1'b0;
    end
    else begin
      if (s1_press == 1'b1) begin
        effect <= effect_t'(effect + 2'd1);
      end
      if (s2_press == 1'b1) begin
        chords <= ~chords;
      end
    end
  end : _knobs

  //--------------------------------------
  // The player, the voices, the recordings
  //--------------------------------------
  logic                        ready;
  logic                        play;
  logic                        stop;
  logic        [          2:0] voice;
  wt_note_t                    note;
  logic                        tick;
  logic                        idle;
  logic                        done;
  logic signed [         15:0] sample;
  logic        [WT_VOICES-1:0] sounding;
  logic                        mem_vld;
  waddr_t                      mem_addr;
  logic                        mem_rdy;
  logic        [         31:0] mem_rdat;
  logic                        lines_ok;  // the delay lines hold zeros

  scene_t                      scene;
  assign scene = chords ? SC_CHORD : SC_TUNE;

  wave_player #(
      .UNIT_SAMPLES (UNIT_SAMPLES)
  ) u_player (
      .clk         (clk),
      .srst_n      (srst_n),
      .loaded      (lines_ok),
      .scene       (scene),
      .sample_done (done),
      .idle        (idle),
      .ready       (ready),
      .play        (play),
      .stop        (stop),
      .voice       (voice),
      .note        (note)
  );

  synth_wavetable #(
      .VOICES  (WT_VOICES),
      .FIFO_AW (4)
  ) u_synth (
      .clk      (clk),
      .srst_n   (srst_n),
      .play     (play),
      .stop     (stop),
      .change   (1'b0),           // the tune's notes keep their pitch
      .voice    (voice),
      .note     (note),
      .tick     (tick),
      .idle     (idle),
      .done     (done),
      .sample   (sample),
      .sounding (sounding),
      .stall    (  /*LINT:OK*/),  // the bench counts the waits
      .mem_vld  (mem_vld),
      .mem_addr (mem_addr),
      .mem_rdy  (mem_rdy),
      .mem_rdat (mem_rdat)
  );

  wave_rom u_rom (
      .clk    (clk),
      .srst_n (srst_n),
      .vld    (mem_vld),
      .addr   (mem_addr[10:0]),  // 2048 words
      .rdy    (mem_rdy),
      .rdat   (mem_rdat)
  );

  //--------------------------------------
  // The effects: each gets every sample. The reverb is the last to finish
  //--------------------------------------
  sample_t       y_echo;
  sample_t       y_chorus;
  sample_t       y_reverb;
  sample_t       y;
  logic          effect_done;
  logic    [2:0] ok;

  assign lines_ok = &ok;

  effect_echo u_echo (
      .clk    (clk),
      .srst_n (srst_n),
      .ready  (ok[0]),
      .vld    (done),
      .x      (sample),
      .y      (y_echo)
  );

  effect_chorus u_chorus (
      .clk    (clk),
      .srst_n (srst_n),
      .ready  (ok[1]),
      .vld    (done),
      .x      (sample),
      .y      (y_chorus)
  );

  effect_reverb u_reverb (
      .clk    (clk),
      .srst_n (srst_n),
      .ready  (ok[2]),
      .vld    (done),
      .x      (sample),
      .done   (effect_done),
      .y      (y_reverb)
  );

  always_comb begin : _pick
    unique case (effect)
      EFFECT_ECHO:   y = y_echo;
      EFFECT_CHORUS: y = y_chorus;
      EFFECT_REVERB: y = y_reverb;
      default:       y = sample;
    endcase
  end : _pick

  //--------------------------------------
  // Keep the FIFO full: a sample at a time, while there is room for it
  // and the player is waiting
  //--------------------------------------
  logic             inflight;  // a sample is being made
  logic [FIFO_AW:0] level;
  logic             underrun;

  always_ff @(negedge srst_n or posedge clk) begin : _feed
    if (srst_n == 1'b0) begin
      tick     <= 1'b0;
      inflight <= 1'b0;
    end
    else begin
      tick <= 1'b0;
      if ((inflight == 1'b0) && (idle == 1'b1) && (ready == 1'b1) &&
          (level < (FIFO_AW + 1)'(2 ** FIFO_AW - 1))) begin
        tick     <= 1'b1;
        inflight <= 1'b1;
      end
      if (effect_done == 1'b1) begin
        inflight <= 1'b0;
      end
    end
  end : _feed

  i2s_master #(
      .BCLK_HALF (BCLK_HALF),
      .AW        (FIFO_AW)
  ) u_i2s (
      .clk      (clk),
      .srst_n   (srst_n),
      .wr       (effect_done),
      .wr_data  ({y, y}),
      .full     (  /*LINT:OK*/),  // the feed watches the level
      .level    (level),
      .underrun (underrun),
      .bclk     (i2s_bclk),
      .lrck     (i2s_lrck),
      .sdata    (i2s_din)
  );

  //--------------------------------------
  // The amplifier on, and the LEDs, low lights
  //--------------------------------------
  logic clicked;

  always_ff @(negedge srst_n or posedge clk) begin : _leds
    if (srst_n == 1'b0) begin
      pa_en   <= 1'b0;
      clicked <= 1'b0;
      led_n   <= '1;
    end
    else begin
      pa_en   <= 1'b1;
      clicked <= clicked | underrun;
      led_n   <= ~{clicked, |sounding, 1'b0, chords, effect};
    end
  end : _leds

endmodule : lab_18_4

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 18: soundsprites
// -----------------------------------------------------------------------------
