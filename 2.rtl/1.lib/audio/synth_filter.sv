// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The synthesizer's filter (lab 16, soundmath-minus): a sample in, a
//   sample out, once a sample. Two filters on the same input (synth_pkg):
//
//   - a one-pole low-pass, the simplest:  lp1 += a (x - lp1)
//     -6 dB an octave above the cutoff
//   - a state-variable filter (Chamberlin), two integrators in a loop:
//       low  += f band
//       high  = x - low - q band
//       band += f high
//     low-, band- and high-pass at once, -12 dB an octave; q = 1/Q sets
//     the resonance: a peak at the cutoff, about Q x the input
//
//   The mode bits pick the outputs; they are added, then clipped to
//   +-32767. One multiplier serves all four products, one after the other.
//   A product takes three clocks: its operands into registers, the
//   multiply, the state updated:
//
//     S_LP1   lp1  += a x (x - lp1)
//     S_LOW   low  += f x band
//     S_DAMP  high  = (x - low) - q x band
//     S_BAND  band += f x high
//     S_ADD1  out   = lp1 + low   } the outputs of the modes, one add a
//     S_ADD2  out  += band        } clock (four in one clock miss 108 MHz)
//     S_ADD3  out  += high        }
//     S_OUT   out clipped: y, done
//
//   The numbers: a state is a sample x 16 (FRAC = 4 bits below it, so a
//   low cutoff still moves it), with room for 16 x a full sample: a
//   resonant peak. A state saturates there instead of wrapping. The
//   cutoff and damping are taken at start, inside their limits
//   (filter_limit): the filter is stable whatever is asked.
//==========================================================================

module synth_filter
  import synth_pkg::*;
(
    input  logic               clk,
    input  logic               srst_n,

    input  logic               start,   // x is here: filter it
    input  logic signed [15:0] x,
    input  filter_cfg_t        cfg,

    output logic               done,    // a clock: y is new
    output logic signed [15:0] y
);

  typedef enum logic [3:0] {
    S_IDLE = 4'd0,
    S_LP1  = 4'd1,
    S_LOW  = 4'd2,
    S_DAMP = 4'd3,
    S_BAND = 4'd4,
    S_ADD1 = 4'd5,
    S_ADD2 = 4'd6,
    S_ADD3 = 4'd7,
    S_OUT  = 4'd8
  } step_t;

  // a product's three clocks
  typedef enum logic [1:0] {
    P_OPS = 2'd0,  // the operands into mul_a, mul_b
    P_MUL = 2'd1,  // mul_p = mul_a x mul_b
    P_ACC = 2'd2   // the state takes it
  } part_t;

  localparam int FILT_W = 24;          // a state: a sample x 16, room for 16 x, a sign
  localparam int FRAC   = 4;           // the state's bits below a sample's
  localparam int AW     = FILT_W + 1;  // an operand: a state, or x - lp1
  localparam int SW     = FILT_W + 2;  // a state plus a product, before saturation

  typedef logic signed [FILT_W-1:0] state_t;
  localparam state_t S_MAX = state_t'((2 ** (FILT_W - 1)) - 1);
  localparam state_t S_MIN = state_t'(-(2 ** (FILT_W - 1)));

  // a state plus a product, saturated at S_MIN or S_MAX. It fits the
  // state when the bits above the state's sign bit equal it (a sign
  // extension); else it overflowed, to the side of its own sign. Three
  // bits looked at, no compare: the shortest path
  function automatic state_t sat(input logic signed [SW-1:0] v);
    state_t s;
    if ((v[SW-1:FILT_W-1] == '0) || (v[SW-1:FILT_W-1] == '1)) begin
      s = state_t'(v);
    end
    else if (v[SW-1] == 1'b1) begin
      s = S_MIN;
    end
    else begin
      s = S_MAX;
    end
    return s;
  endfunction

  // a state, if the mode takes it, on the sum's scale
  function automatic logic signed [25:0] pick(input logic sel, input state_t s);
    return sel ? 26'(s) : '0;
  endfunction

  step_t                   step;
  part_t                   part;
  filter_cfg_t             c;  // the settings, inside their limits
  state_t                  xs;  // x on the states' scale
  state_t                  lp1;  // the one-pole's output
  state_t                  low;  // the SVF's states
  state_t                  band;
  state_t                  high;
  logic signed [   AW-1:0] xl;  // x - low, for high
  logic signed [   AW-1:0] mul_a;  // a state
  logic        [     16:0] mul_b;  // a coefficient, 2**16 is 1.0: f, a, or q (up to 1.5)
  logic signed [AW+17-1:0] mul_p;
  logic signed [   SW-1:0] p;  // the product, back on the states' scale: floor
  logic                    half;  // the bit below p: 1 rounds p half up
  logic signed [     25:0] out;  // the outputs of the modes, added

  // The cuts. The one-pole rounds half up: a floor stalled a rising input
  // up to 65536 / a below x, a DC error. The SVF keeps the floor, as its
  // C twin in synth.h: an integrator stalled by it grows the other one,
  // so the loop still settles on x
  assign p    = SW'(mul_p >>> 16);
  assign half = mul_p[15];

  always_ff @(negedge srst_n or posedge clk) begin : _filter
    if (srst_n == 1'b0) begin
      step  <= S_IDLE;
      part  <= P_OPS;
      c     <= '0;
      xs    <= '0;
      lp1   <= '0;
      low   <= '0;
      band  <= '0;
      high  <= '0;
      xl    <= '0;
      out   <= '0;
      mul_a <= '0;
      mul_b <= '0;
      mul_p <= '0;
      y     <= '0;
      done  <= 1'b0;
    end
    else begin
      done  <= 1'b0;
      mul_p <= mul_a * $signed({1'b0, mul_b});
      unique case (step)
        S_IDLE: begin
          part <= P_OPS;
          if (start == 1'b1) begin
            c    <= filter_limit(cfg);
            xs   <= state_t'(x) <<< FRAC;
            step <= S_LP1;
          end
        end
        S_ADD1: begin
          out  <= pick(c.mode.lp1, lp1) + pick(c.mode.low, low);
          step <= S_ADD2;
        end
        S_ADD2: begin
          out  <= out + pick(c.mode.band, band);
          step <= S_ADD3;
        end
        S_ADD3: begin
          out  <= out + pick(c.mode.high, high);
          step <= S_OUT;
        end
        S_OUT: begin
          y    <= clip16(out >>> FRAC);  // floor: at most 1 LSB low, no feedback
          done <= 1'b1;
          step <= S_IDLE;
        end
        default: begin  // a product: S_LP1, S_LOW, S_DAMP, S_BAND
          unique case (part)
            P_OPS: begin
              unique case (step)
                S_LP1: begin
                  mul_a <= AW'(xs) - AW'(lp1);
                  mul_b <= {1'b0, c.cutoff};
                end
                S_DAMP: begin
                  mul_a <= AW'(band);
                  mul_b <= {c.damping, 9'd0};  // q x 2**16 = damping x 2**9
                  xl    <= AW'(xs) - AW'(low);
                end
                S_BAND: begin
                  mul_a <= AW'(high);
                  mul_b <= {1'b0, c.cutoff};
                end
                default: begin  // S_LOW
                  mul_a <= AW'(band);
                  mul_b <= {1'b0, c.cutoff};
                end
              endcase
              part <= P_MUL;
            end
            P_MUL: begin
              part <= P_ACC;
            end
            default: begin  // P_ACC
              unique case (step)
                S_LP1: begin
                  lp1  <= sat(SW'(lp1) + p + SW'($signed({1'b0, half})));
                  step <= S_LOW;
                end
                S_LOW: begin
                  low  <= sat(SW'(low) + p);
                  step <= S_DAMP;
                end
                S_DAMP: begin
                  high <= sat(SW'(xl) - p);
                  step <= S_BAND;
                end
                default: begin  // S_BAND
                  band <= sat(SW'(band) + p);
                  step <= S_ADD1;
                end
              endcase
              part <= P_OPS;
            end
          endcase
        end
      endcase
    end
  end : _filter

endmodule : synth_filter

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
