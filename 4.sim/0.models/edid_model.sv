// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// A monitor's EDID on the HDMI DDC lines: an I2C EEPROM slave at 0x50,
// 256 bytes, an address pointer (a write sets it, a read goes on from it).
// The bench fills mem[] (a 128-byte EDID). Open drain: the model pulls SDA
// low or lets go; the bench has the pull-ups.
// It also checks the master's timing against the I2C specification (NXP
// UM10204, table 10) for KHZ, 100 (standard mode) or 400 (fast mode): SCL
// low, SCL high, its period, a start's setup and hold, a stop's setup, the
// bus free time between a stop and a start. bad_timing counts violations,
// first_bad says what the first one was.
// en: the lines are the design's (its reset has reached the master); the
// edges before it are the simulator's start values, not a master's, so the
// model neither checks nor decodes them. When en comes, both lines must be
// high (the bus idle).
//==========================================================================

module edid_model #(
    parameter logic [6:0] ADDR = 7'h50,
    parameter int         KHZ  = 100
) (
    input  wire  scl,
    inout  wire  sda,
    input  logic en
);
  typedef enum {
    IDLE,
    ADR,    // the address byte
    ACK_A,  // our ACK to it
    WR,     // a byte written to us
    ACK_W,
    RD,     // a byte we send
    ACK_R   // the master's ACK to it
  } st_t;

  logic [7:0] mem[256];
  st_t        st = IDLE;
  int         nbit = 0;
  logic [7:0] sh = '0, ptr = '0;
  logic       rw = 1'b0, first = 1'b0, mack = 1'b0;
  logic       sda_o = 1'b1;  // 0: pull SDA low
  int         n_reads = 0;  // bytes read, for the bench

  assign sda = sda_o ? 1'bz : 1'b0;

  //--------------------------------------------------------
  // the master's timing
  //--------------------------------------------------------
  localparam bit      FAST = (KHZ == 400);
  localparam realtime T_LOW = FAST ? 1.3us : 4.7us;
  localparam realtime T_HIGH = FAST ? 0.6us : 4.0us;
  localparam realtime T_PERIOD = FAST ? 2.5us : 10us;  // 1 / f_SCL max
  localparam realtime T_SU_STA = FAST ? 0.6us : 4.7us;
  localparam realtime T_HD_STA = FAST ? 0.6us : 4.0us;
  localparam realtime T_SU_STO = FAST ? 0.6us : 4.0us;
  localparam realtime T_BUF = FAST ? 1.3us : 4.7us;

  int      bad_timing = 0;
  string   first_bad = "";
  realtime t_scl_rise = -1, t_scl_fall = -1, t_start = -1, t_stop = -1;
  bit      after_start = 1'b0;  // the next SCL fall ends a start's hold time

  task automatic too_short(input string what, input realtime t, input realtime min);
    if (bad_timing == 0) begin
      first_bad = $sformatf("%0.3f us: %s %0.3f us, at least %0.3f us", $realtime / 1us, what,
                            t / 1us, min / 1us);
    end
    if (bad_timing < 5) begin
      $display("%t edid_model: ERROR, %s %0.3f us, at least %0.3f us", $realtime, what, t / 1us,
               min / 1us);
    end
    bad_timing++;
  endtask

  always @(posedge en) begin
    if (scl !== 1'b1 || sda !== 1'b1) begin
      if (bad_timing == 0) begin
        first_bad = $sformatf("%0.3f us: the bus not idle at the reset (SCL %b, SDA %b)",
                              $realtime / 1us, scl, sda);
      end
      $display("%t edid_model: ERROR, the bus not idle at the reset (SCL %b, SDA %b)",
               $realtime, scl, sda);
      bad_timing++;
    end
  end

  always @(posedge scl) begin
    if (en && scl === 1'b1) begin
      if (t_scl_fall >= 0 && $realtime - t_scl_fall < T_LOW) begin
        too_short("SCL low", $realtime - t_scl_fall, T_LOW);
      end
      if (t_scl_rise >= 0 && t_scl_fall > t_scl_rise && $realtime - t_scl_rise < T_PERIOD) begin
        too_short("SCL period", $realtime - t_scl_rise, T_PERIOD);
      end
      t_scl_rise = $realtime;
    end
  end

  always @(negedge scl) begin
    if (en && scl === 1'b0) begin
      if (t_scl_rise >= 0 && $realtime - t_scl_rise < T_HIGH) begin
        too_short("SCL high", $realtime - t_scl_rise, T_HIGH);
      end
      if (after_start && $realtime - t_start < T_HD_STA) begin
        too_short("start hold (tHD;STA)", $realtime - t_start, T_HD_STA);
      end
      after_start = 1'b0;
      t_scl_fall  = $realtime;
    end
  end

  always @(negedge sda) begin
    if (en && scl === 1'b1 && sda === 1'b0) begin  // a start or a repeated start
      if (t_scl_rise >= 0 && t_scl_rise > t_stop && $realtime - t_scl_rise < T_SU_STA) begin
        too_short("repeated start setup (tSU;STA)", $realtime - t_scl_rise, T_SU_STA);
      end
      if (t_stop >= 0 && t_stop > t_start && $realtime - t_stop < T_BUF) begin
        too_short("bus free time (tBUF)", $realtime - t_stop, T_BUF);
      end
      t_start     = $realtime;
      after_start = 1'b1;
    end
  end

  always @(posedge sda) begin
    if (en && scl === 1'b1 && sda === 1'b1 && t_scl_rise >= 0) begin  // a stop
      if ($realtime - t_scl_rise < T_SU_STO) begin
        too_short("stop setup (tSU;STO)", $realtime - t_scl_rise, T_SU_STO);
      end
      t_stop = $realtime;
    end
  end

  always @(negedge sda) begin
    if (en && scl === 1'b1) begin  // a start (or a repeated start)
      st    = ADR;
      nbit  = 0;
      sda_o = 1'b1;
    end
  end

  always @(posedge sda) begin
    if (en && scl === 1'b1) begin  // a stop
      st    = IDLE;
      sda_o = 1'b1;
    end
  end

  always @(posedge scl) begin
    unique case (st)
      ADR, WR: begin
        sh = {sh[6:0], sda === 1'b1};
        nbit++;
      end
      RD: nbit++;
      ACK_R: mack = (sda === 1'b0);
      default: ;
    endcase
  end

  always @(negedge scl) begin
    unique case (st)
      ADR:
      if (nbit == 8) begin
        if (sh[7:1] == ADDR) begin
          rw    = sh[0];
          sda_o = 1'b0;
          st    = ACK_A;
        end
        else begin
          st = IDLE;
        end
      end
      ACK_A: begin
        nbit = 0;
        if (rw) begin
          sh    = mem[ptr];
          sda_o = sh[7];
          st    = RD;
          n_reads++;
        end
        else begin
          sda_o = 1'b1;
          first = 1'b1;
          st    = WR;
        end
      end
      WR:
      if (nbit == 8) begin
        if (first) begin
          ptr = sh;
        end
        else begin
          mem[ptr] = sh;
          ptr++;
        end
        first = 1'b0;
        sda_o = 1'b0;
        st    = ACK_W;
      end
      ACK_W: begin
        sda_o = 1'b1;
        nbit  = 0;
        st    = WR;
      end
      RD:
      if (nbit == 8) begin
        sda_o = 1'b1;
        ptr++;
        st = ACK_R;
      end
      else begin
        sda_o = sh[7-nbit];
      end
      ACK_R:
      if (mack) begin
        nbit  = 0;
        sh    = mem[ptr];
        sda_o = sh[7];
        st    = RD;
        n_reads++;
      end
      else begin
        st = IDLE;
      end
      default: ;
    endcase
  end
endmodule : edid_model

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
