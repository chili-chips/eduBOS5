// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// A monitor for the simulation: pixels with their syncs in, one PNG file a
// frame out (video_png.cpp, DPI-C), and a live window when built with SDL2.
//   - from the pins: tmds_rx.sv in front of it (HDMI), or the RGB, sync and
//     data enable pins themselves (an LCD, VGA)
//   - the frame: from the first pixel of the picture after a vertical sync;
//     the sync polarities are learnt (a sync is the level the picture does
//     not have)
//   - OVERSCAN: the whole raster, the picture at the top left, the blanking
//     coloured: the porches dark grey, the horizontal sync blue, the
//     vertical sync magenta. 0: the picture only
//   - MARKERS: the raster for teaching (with the blanking, whatever
//     OVERSCAN): in a light margin, the porches black, lines at the edges
//     of the timing, X (the picture ends), Y (the sync starts), Z (the sync
//     ends), W (the total), on both axes, labelled with their clocks and
//     lines, and a legend: all as measured at the pins in that frame;
//     also with +PNG_MARKERS on the simulator's command line
// Each frame prints its timing once (when it changes): the picture, front
// porch, sync and back porch of a line and of a frame, and the pixel clock.
//==========================================================================

module video_png #(
    parameter string NAME     = "frame",  // the files: <DIR>/<NAME>_<n>.png, n from 1
    parameter string DIR      = ".",
    parameter int    FRAMES   = 1,        // frames written, then no more; 0: none
    parameter bit    OVERSCAN = 1'b1,     // the blanking too
    parameter bit    MARKERS  = 1'b0,     // the timing's edges marked, labelled
    parameter bit    WINDOW   = 1'b0      // a live window (only with SDL2)
) (
    input  logic        en,      // 1: take frames (from the next vertical sync on)
    input  logic        clk,     // a pixel each rising edge
    input  logic        de,      // a pixel of the picture; 0: the blanking
    input  logic        hs,      // the syncs, either polarity
    input  logic        vs,
    input  logic [23:0] rgb,     // red, green, blue
    output int          frames   // frames complete so far
);

  import "DPI-C" function chandle video_png_open(input string name, input string dir,
                                                 input int frames, input int overscan,
                                                 input int window, input int markers);
  import "DPI-C" function int video_png_pixel(input chandle h, input int de, input int hs,
                                              input int vs, input int rgb, input real t_ns);

  chandle h = null;

  initial begin
    frames = 0;
    h      = video_png_open(NAME, DIR, FRAMES, int'(OVERSCAN), int'(WINDOW),
                            int'(MARKERS || $test$plusargs("PNG_MARKERS")));
  end

  always @(posedge clk) begin : _pixel
    if (h != null && en === 1'b1) begin
      frames <= video_png_pixel(h, int'(de === 1'b1), int'(hs === 1'b1), int'(vs === 1'b1),
                                int'(rgb), $realtime / 1.0ns);
    end
  end : _pixel

endmodule : video_png

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
