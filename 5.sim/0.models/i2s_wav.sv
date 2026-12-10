// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// A loudspeaker for the simulation: the I2S pins in, a .wav file out
// (i2s_wav.cpp, DPI-C), to listen to what the RTL and the firmware play.
//   - I2S: LRCLK low the left word, high the right; a word starts a BCLK
//     after its LRCLK edge, most significant bit first; data taken on BCLK
//     rising edges. A slot of 16 to 32 bits: its first 16 bits are the
//     sample (16-bit PCM)
//   - the file: FILE, or +WAV=<file> on the simulator's command line;
//     PLAY or +WAV_PLAY: play it at the end
//   - the sample rate: measured from LRCLK, over the whole file
//   - mono or stereo, as sent: one channel when the right always equals the
//     left
//   - en: the samples count only while it is 1 (an amplifier's enable)
//   - LIVE or +WAV_LIVE: the sound also to a player while it is simulated,
//     LIVE_MS (+WAV_LIVE_MS=<ms>) of it at a time (i2s_wav.cpp: the
//     player, I2S_WAV_PLAYER)
// The file is written when the simulation ends ($finish), and at each
// flush() the bench calls. PLAY: then plays it (aplay), when there is one.
//==========================================================================

module i2s_wav #(
    parameter string FILE    = "i2s.wav",
    parameter bit    PLAY    = 1'b0,  // play the file at the end, if aplay is there
    parameter bit    LIVE    = 1'b0,  // play it while it is simulated, a chunk at a time
    parameter int    LIVE_MS = 250    // a chunk: that much sound
) (
    input  logic bclk,
    input  logic lrclk,
    input  logic din,
    input  logic en,
    output int   samples  // stereo frames (left and right) so far
);

  import "DPI-C" function chandle i2s_wav_open(input string file, input int play,
                                               input int live, input int live_ms);
  import "DPI-C" function int i2s_wav_word(input chandle h, input int right, input int word,
                                           input int bits, input int en, input real t_ns);
  import "DPI-C" function void i2s_wav_close(input chandle h);
  import "DPI-C" function void i2s_wav_end(input chandle h);

  chandle      h = null;
  logic [63:0] sh = '0;  // the bits of the slot so far, the last at bit 0
  int          bits = 0;
  logic        lr_q = 1'b0;
  bit          started = 1'b0;  // a whole slot seen

  initial begin
    automatic string file = FILE;
    automatic int live_ms = LIVE_MS;
    void'($value$plusargs("WAV=%s", file));
    void'($value$plusargs("WAV_LIVE_MS=%d", live_ms));
    samples = 0;
    h       = i2s_wav_open(file, int'(PLAY || $test$plusargs("WAV_PLAY")),
                           int'(LIVE || $test$plusargs("WAV_LIVE")), live_ms);
  end

  // a word ends at the first rising edge after its LRCLK edge (its last bit)
  always @(posedge bclk) begin : _bit
    sh = {sh[62:0], din === 1'b1};
    bits++;
    if (lrclk !== lr_q) begin
      if (started && h != null) begin
        samples <= i2s_wav_word(h, int'(lr_q), int'(sh[31:0]), bits, int'(en === 1'b1),
                                $realtime / 1.0ns);
      end
      started = (lrclk === 1'b0) || (lrclk === 1'b1);
      lr_q    = lrclk;
      bits    = 0;
    end
  end : _bit

  // write the file now (it is written again at the end)
  function automatic void flush();
    if (h != null) begin
      i2s_wav_close(h);
    end
  endfunction

  // LIVE: the player gets the rest of the sound first
  final begin
    if (h != null) begin
      i2s_wav_end(h);
    end
    flush();
  end

endmodule : i2s_wav

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
