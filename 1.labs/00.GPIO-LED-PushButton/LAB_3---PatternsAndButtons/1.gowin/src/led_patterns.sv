// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The LED patterns: a shift register and two small FSMs.
//
//   Pattern FSM (S1):  ONE -> ZERO -> THERMO -> BANG -> ONE ...
//   Speed FSM (S2):    SLOW -> MEDIUM -> FAST -> TURBO -> SLOW ...
//
//   The LEDs are a 6-bit register. Each step makes the next value from
//   the current one:
//     moving one   000001 -> 000010 -> ... -> 100000 -> 000001   rotate
//     moving zero  111110 -> 111101 -> ... -> 011111 -> 111110   rotate
//     thermometer  000000 -> 000001 -> 000011 -> ... -> 111111
//                  -> 111110 -> 111100 -> ... -> 000000         shift in
//                  the top bit, inverted: a Johnson counter, 12 steps
//     Bang         001100 -> 011110 -> 111111 -> 000000 -> 001100
//                  it grows from the middle, all six flash, then dark
//   A new pattern starts at its first value at once.
//
//   A step comes every 64, 32, 16 or 8 ticks (the speed). A new pattern
//   or speed starts the count again.
//==========================================================================

module led_patterns
  import lab_3_pkg::*;
(
    input  logic  clk,
    input  logic  srst_n,
    input  logic  tick,          // the slow beat: 5 ms on the board

    input  logic  next_pattern,  // S1 pressed: one clock
    input  logic  next_speed,    // S2 pressed: one clock
    output leds_t leds           // 1 = lit
);

  //--------------------------------------
  // The patterns: first value, next value
  //--------------------------------------
  function automatic leds_t first_leds(pattern_e p);
    unique case (p)
      P_ONE:    return leds_t'(6'b000001);
      P_ZERO:   return leds_t'(6'b111110);
      P_THERMO: return leds_t'(6'b000000);
      P_BANG:   return leds_t'(6'b001100);
      default:  return leds_t'(6'b000001);
    endcase
  endfunction

  function automatic leds_t next_leds(pattern_e p, leds_t l);
    unique case (p)
      P_ONE, P_ZERO: return {l[N_LEDS-2:0], l[N_LEDS-1]};  // rotate left
      P_THERMO:      return {l[N_LEDS-2:0], ~l[N_LEDS-1]};  // Johnson counter
      P_BANG: begin
        if (l == '1) begin
          return '0;  // all six lit: now dark
        end
        else if (l == '0) begin
          return first_leds(P_BANG);  // dark: start again
        end
        else begin
          return l | (l << 1) | (l >> 1);  // grow by one LED each side
        end
      end
      default:       return l;
    endcase
  endfunction

  //--------------------------------------
  // The two FSMs: which state comes next
  //--------------------------------------
  pattern_e pattern;
  pattern_e pattern_next;
  speed_e   speed;
  speed_e   speed_next;

  always_comb begin
    pattern_next = pattern;
    unique case (pattern)
      P_ONE:    pattern_next = P_ZERO;
      P_ZERO:   pattern_next = P_THERMO;
      P_THERMO: pattern_next = P_BANG;
      P_BANG:   pattern_next = P_ONE;
      default:  pattern_next = P_ONE;
    endcase
  end

  always_comb begin
    speed_next = speed;
    unique case (speed)
      S_SLOW:   speed_next = S_MEDIUM;
      S_MEDIUM: speed_next = S_FAST;
      S_FAST:   speed_next = S_TURBO;
      S_TURBO:  speed_next = S_SLOW;
      default:  speed_next = S_SLOW;
    endcase
  end

  //--------------------------------------
  // The step: every 64 >> speed ticks
  //--------------------------------------
  logic [STEP_W-1:0] step_cnt;  // ticks since the last step
  logic [STEP_W-1:0] step_last;  // its last value: ticks per step - 1
  logic              step;  // the LEDs move now

  always_comb begin
    step_last = STEP_W'(63);
    unique case (speed)
      S_SLOW:   step_last = STEP_W'(63);
      S_MEDIUM: step_last = STEP_W'(31);
      S_FAST:   step_last = STEP_W'(15);
      S_TURBO:  step_last = STEP_W'(7);
      default:  step_last = STEP_W'(63);
    endcase
  end

  assign step = tick & (step_cnt == step_last);

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      pattern  <= P_ONE;
      speed    <= S_SLOW;
      step_cnt <= '0;
      leds     <= first_leds(P_ONE);
    end
    else begin
      if (next_speed == 1'b1) begin
        speed <= speed_next;
      end

      if ((next_pattern == 1'b1) || (next_speed == 1'b1)) begin
        step_cnt <= '0;  // a fresh start
      end
      else if (step == 1'b1) begin
        step_cnt <= '0;
      end
      else if (tick == 1'b1) begin
        step_cnt <= step_cnt + 1'b1;
      end

      if (next_pattern == 1'b1) begin
        pattern <= pattern_next;
        leds    <= first_leds(pattern_next);
      end
      else if ((step == 1'b1) && (next_speed == 1'b0)) begin
        leds <= next_leds(pattern, leds);
      end
    end
  end

endmodule : led_patterns

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: GPIO lab 3: LED patterns and buttons
// -----------------------------------------------------------------------------
