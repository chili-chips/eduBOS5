// SPDX-FileCopyrightText: 2022-2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   HDMI (DVI) video: the video modes, the pixel and the TMDS types.
//
//   The video mode is a parameter (MODE) of every lab's top. All modes are
//   60 Hz, progressive, 24-bit RGB. Pixel clock: what the standard asks /
//   what the Tang Nano 20K makes from its 27 MHz (fpga_hdmi_pll):
//
//   MODE               active     total      H fp/sync/bp pol  V fp/sync/bp pol  pixel clock MHz
//   MODE_1280X720_CEA  1280x720   1650x750   110/40/220  +     5/5/20  +         74.25  / 74.25
//   MODE_1280X720_RB2  1280x720   1360x741     8/32/40   +     7/8/6   -         60.466 / 60.48
//   MODE_1024X768_RB2  1024x768   1104x790     8/32/40   +     8/8/6   -         52.330 / 52.20
//   MODE_800X600_RB2    800x600    880x618     8/32/40   +     4/8/6   -         32.630 / 32.40
//   MODE_1280X960_RB2  1280x960   1360x988     8/32/40   +    14/8/6   -         80.621 / 81.00
//
//   CEA: CEA-861 VIC 4, the same as VESA DMT 1280x720: TVs and monitors
//   take it. RB2: VESA CVT with reduced blanking, version 2: a short
//   blanking (H: 80 pixels; V: at least 460 us), so the same picture needs a lower
//   pixel clock (720p: 60.5 MHz, not 74.25). PC monitors take it; many
//   TVs do not. Where the 27 MHz PLL cannot hit the clock, the refresh
//   rate moves a little (59.6 to 60.3 Hz): monitors accept that.
//
//   The serial (TMDS) clock is 5x the pixel clock (10 bits per pixel, on
//   both edges): 162 to 405 MHz here, inside the GW2AR-18's PLL output
//   range (up to 625 MHz). 1920x1080 at 60 Hz would need 742.5 MHz: out
//   of reach, so it is not a mode.
//==========================================================================

package hdmi_pkg;

  //--------------------------------------
  // The video modes and their timing
  //--------------------------------------
  typedef enum logic [2:0] {
    MODE_1280X720_CEA = 3'd0,
    MODE_1280X720_RB2 = 3'd1,
    MODE_1024X768_RB2 = 3'd2,
    MODE_800X600_RB2  = 3'd3,
    MODE_1280X960_RB2 = 3'd4
  } video_mode_e;

  typedef logic [11:0] pos_t;  // a screen position or a count of pixels or lines

  // one direction (H or V) of a mode, in pixels (H) or lines (V)
  typedef struct packed {
    pos_t active;  // [48:37] visible
    pos_t front;   // [36:25] front porch: from the end of the visible part to the sync
    pos_t sync;    // [24:13] sync pulse
    pos_t total;   // [12:1] the whole line or frame: active + front + sync + back porch
    logic pol;     // [0]    sync polarity: 1 high while in sync, 0 low
  } vtiming_t;

  typedef struct packed {
    vtiming_t    h;        // [115:67]
    vtiming_t    v;        // [66:18]
    logic [17:0] pix_khz;  // [17:0]  the pixel clock the standard asks, kHz
  } vmode_t;

  // one direction of a mode, from its numbers
  function automatic vtiming_t vt(pos_t active, pos_t front, pos_t sync, pos_t total, logic pol);
    vtiming_t t;
    t.active = active;
    t.front  = front;
    t.sync   = sync;
    t.total  = total;
    t.pol    = pol;
    return t;
  endfunction : vt

  // the timing of a mode: vt(active, front porch, sync, total, sync polarity)
  function automatic vmode_t vmode(video_mode_e m);
    vmode_t t;
    unique case (m)
      MODE_1280X720_CEA: begin
        t.h       = vt(12'd1280, 12'd110, 12'd40, 12'd1650, 1'b1);
        t.v       = vt(12'd720, 12'd5, 12'd5, 12'd750, 1'b1);
        t.pix_khz = 18'd74_250;
      end
      MODE_1280X720_RB2: begin
        t.h       = vt(12'd1280, 12'd8, 12'd32, 12'd1360, 1'b1);
        t.v       = vt(12'd720, 12'd7, 12'd8, 12'd741, 1'b0);
        t.pix_khz = 18'd60_466;
      end
      MODE_1024X768_RB2: begin
        t.h       = vt(12'd1024, 12'd8, 12'd32, 12'd1104, 1'b1);
        t.v       = vt(12'd768, 12'd8, 12'd8, 12'd790, 1'b0);
        t.pix_khz = 18'd52_330;
      end
      MODE_800X600_RB2: begin
        t.h       = vt(12'd800, 12'd8, 12'd32, 12'd880, 1'b1);
        t.v       = vt(12'd600, 12'd4, 12'd8, 12'd618, 1'b0);
        t.pix_khz = 18'd32_630;
      end
      MODE_1280X960_RB2: begin
        t.h       = vt(12'd1280, 12'd8, 12'd32, 12'd1360, 1'b1);
        t.v       = vt(12'd960, 12'd14, 12'd8, 12'd988, 1'b0);
        t.pix_khz = 18'd80_621;
      end
      default: begin
        t = '0;
      end
    endcase
    return t;
  endfunction : vmode

  //--------------------------------------
  // Pixel and TMDS
  //--------------------------------------
  typedef logic [7:0] color_t;

  typedef struct packed {
    color_t r;  // [23:16] TMDS channel 2
    color_t g;  // [15:8] TMDS channel 1
    color_t b;  // [7:0]  TMDS channel 0, which also carries HSYNC and VSYNC
  } pix_t;

  typedef logic [9:0] tmds_t;  // one TMDS symbol, bit 0 is sent first

endpackage : hdmi_pkg

// -----------------------------------------------------------------------------
// Project:     eduBOS5 HDMI labs
// Description: HDMI video on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
