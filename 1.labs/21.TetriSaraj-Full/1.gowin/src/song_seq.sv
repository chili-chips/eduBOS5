// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 21: the song sequencer. Lab 8's seq_next() in hardware: it reads a
//   song from the SDRAM, waits for each event's time, and keys the notes on
//   the OPL3. The CPU writes one address and goes back to the game.
//
//   A song is a list of events, a 32-bit word each (mid2seq.py makes it
//   from a .mid file):
//
//     31      20 19 18 17 16      8 7        0
//     |  wait   | kind |  |   register   |  data  |  REG:  an OPL3 write
//                         | . channel |  |  note  |  ON:   a note, 60 = C4
//                         | . channel |            OFF:  its key goes up
//                                                    END:  the song is over
//   wait: ms after the event before. Its time is a sum, not a new count, so
//   a late event does not delay the next one.
//
//   A note: its semitone and octave, by subtracting 12; the semitone's
//   F-number from a table of 12; then registers A0 and B0 of its channel.
//==========================================================================

module song_seq
  import soc_pkg::*;
  import song_csr_pkg::*;
(
    soc_if.SLV         bus,       //  the registers, from the CPU
    soc_if.MST         mem,       //  the song, in the SDRAM
    input  logic       tick_1us,  //i
    output logic       opl_vld,   //o an OPL3 write
    input  logic       opl_rdy,   //i ... done
    output logic [8:0] opl_reg,   //o
    output logic [7:0] opl_dat    //o
);

  localparam int CHANNELS = 9;

  typedef logic [3:0] chan_t;
  typedef logic [15:0] ms_t;

  typedef enum logic [1:0] {
    OFF = 2'd0,
    ON  = 2'd1,
    REG = 2'd2,
    END = 2'd3
  } kind_t;

  typedef struct packed {  // an event but its wait
    kind_t       kind;   // [19:18]
    logic        spare;  // [17]
    logic [8:0]  num;    // [16:8]  REG: the register; ON, OFF: the channel
    logic [7:0]  dat;    // [7:0]   REG: the data; ON: the note
  } event_t;

  logic arst_n, clk;

  assign arst_n = bus.arst_n;
  assign clk    = bus.clk;

  //--------------------------------------
  // The registers
  //--------------------------------------
  song_csr__out_t from_csr;
  song_csr__in_t  to_csr;
  logic wr_ack, rd_ack;
  logic [SOC_DATAW-1:0] wr_biten;

  for (genvar i = 0; i < SOC_BYTES; i++) begin : g_biten
    assign wr_biten[i*8+:8] = {8{bus.we[i]}};
  end

  assign bus.rdy = wr_ack | rd_ack;

  song_csr u_csr (
      .clk    (clk),
      .arst_n (arst_n),

      .s_cpuif_req (bus.vld),
      .s_cpuif_req_is_wr (|bus.we),
      .s_cpuif_addr ({bus.addr[SONG_CSR_MIN_ADDR_WIDTH-1:SOC_ADDRL], 2'b00}),
      .s_cpuif_wr_data (bus.wdat),
      .s_cpuif_wr_biten (wr_biten),
      .s_cpuif_req_stall_wr (  /*LINT:OK*/),  // never stalls
      .s_cpuif_req_stall_rd (  /*LINT:OK*/),
      .s_cpuif_rd_ack (rd_ack),
      .s_cpuif_rd_err (  /*LINT:OK*/),  // soc_if has no error path
      .s_cpuif_rd_data (bus.rdat),
      .s_cpuif_wr_ack (wr_ack),
      .s_cpuif_wr_err (  /*LINT:OK*/),

      .hwif_in  (to_csr),
      .hwif_out (from_csr)
  );

  logic play;

  assign play = from_csr.ctrl.play.value;

  //--------------------------------------
  // The song's time, in ms: it stands still in a pause
  //--------------------------------------
  logic       loaded;  // a song has been given
  logic       ended;
  logic       restart;  // a new song waits for its start
  logic [9:0] us;
  ms_t        now;
  logic       clear;  // the song starts: time 0

  always_ff @(negedge arst_n or posedge clk) begin : _time
    if (arst_n == 1'b0) begin
      us  <= '0;
      now <= '0;
    end
    else if (clear == 1'b1) begin
      us  <= '0;
      now <= '0;
    end
    else if ((tick_1us & play & loaded & ~ended) == 1'b1) begin
      if (us == 10'd999) begin
        us  <= '0;
        now <= now + 1'b1;
      end
      else begin
        us <= us + 1'b1;
      end
    end
  end : _time

  //--------------------------------------
  // A semitone's F-number at the OPL3's 49 632 Hz, f x 2^(20 - block) /
  // rate, in the octave of block 4. Those that still fit 10 bits doubled
  // are, for the pitch: they go one block down
  //--------------------------------------
  typedef struct packed {
    logic       twice;
    logic [9:0] fnum;
  } pitch_t;

  localparam pitch_t PITCH[12] = '{
      '{1'b1, 10'd691},   // C
      '{1'b1, 10'd732},
      '{1'b1, 10'd776},   // D
      '{1'b1, 10'd822},
      '{1'b1, 10'd871},   // E
      '{1'b1, 10'd922},   // F
      '{1'b1, 10'd977},
      '{1'b0, 10'd518},   // G
      '{1'b0, 10'd548},
      '{1'b0, 10'd581},   // A
      '{1'b0, 10'd616},
      '{1'b0, 10'd652}    // B
  };

  //--------------------------------------
  // The sequence
  //--------------------------------------
  typedef enum logic [2:0] {
    REST  = 3'd0,  // between two events
    FETCH = 3'd1,  // the next event, from the SDRAM
    ACT   = 3'd2,  // its time has come
    DIV   = 3'd3,  // ON: the note into octave and semitone
    FREQ  = 3'd4,  // ON: register A0
    KEY   = 3'd5,  // ON, OFF: register B0
    RAW   = 3'd6   // REG
  } state_t;

  state_t                      state;
  logic   [              22:2] pos;  // the next event
  event_t                      ev;
  logic                        have;  // ev waits for its time
  ms_t                         due;
  chan_t                       chan;
  logic   [               7:0] semi;
  logic   [               3:0] octave;
  logic   [               4:0] pitch_hi;  // block, F-number 9:8
  logic   [               7:0] pitch_lo;
  logic                        key;
  logic   [               4:0] held    [CHANNELS];  // each channel's pitch_hi: a key off keeps it
  logic   [CHANNELS-1:0]       keys;
  chan_t                       first_key;  // the lowest channel with its key on
  logic                        is_due;

  assign clear = (state == REST) & restart & (keys == '0);
  assign is_due = ($signed(now - due) >= 0);

  always_comb begin
    first_key = '0;
    for (int i = CHANNELS - 1; i >= 0; i--) begin
      if (keys[i] == 1'b1) begin
        first_key = chan_t'(i);
      end
    end
  end

  // the note's block and F-number: block = octave - 1, or - 2 when doubled;
  // below block 0 the F-number halves
  pitch_t pt;
  logic [4:0] block_s;  // signed
  logic [2:0] block;
  logic [9:0] fnum;

  assign pt      = PITCH[semi[3:0]];
  assign block_s = {1'b0, octave} - 5'd1 - {4'd0, pt.twice};

  always_comb begin
    if (block_s[4] == 1'b1) begin
      block = 3'd0;
      fnum  = pt.fnum >> (~block_s[1:0] + 2'd1);
    end
    else begin
      block = (block_s[3] == 1'b1) ? 3'd7 : block_s[2:0];
      fnum  = pt.fnum;
    end
  end

  always_ff @(negedge arst_n or posedge clk) begin : _sequence
    if (arst_n == 1'b0) begin
      state    <= REST;
      loaded   <= 1'b0;
      ended    <= 1'b0;
      restart  <= 1'b0;
      pos      <= '0;
      ev       <= '0;
      have     <= 1'b0;
      due      <= '0;
      chan     <= '0;
      semi     <= '0;
      octave   <= '0;
      pitch_hi <= '0;
      pitch_lo <= '0;
      key      <= 1'b0;
      held     <= '{default: '0};
      keys     <= '0;
    end
    else begin
      unique case (state)
        REST: begin
          if ((keys != '0) && ((restart == 1'b1) || (play == 1'b0) || (ended == 1'b1))) begin
            chan     <= first_key;
            pitch_hi <= held[first_key];
            key      <= 1'b0;
            state    <= KEY;
          end
          else if (restart == 1'b1) begin
            pos     <= from_csr.song.addr.value;
            due     <= '0;
            have    <= 1'b0;
            loaded  <= 1'b1;
            ended   <= 1'b0;
            restart <= 1'b0;
          end
          else if ((play & loaded & ~ended) == 1'b1) begin
            if (have == 1'b0) begin
              state <= FETCH;
            end
            else if (is_due == 1'b1) begin
              state <= ACT;
            end
          end
        end
        FETCH: begin
          if (mem.rdy == 1'b1) begin
            ev    <= event_t'(mem.rdat[19:0]);
            due   <= due + ms_t'(mem.rdat[31:20]);
            pos   <= pos + 1'b1;
            have  <= 1'b1;
            state <= REST;
          end
        end
        ACT: begin
          have   <= 1'b0;
          chan   <= ev.num[3:0];
          semi   <= ev.dat;
          octave <= '0;
          unique case (ev.kind)
            ON: begin
              key   <= 1'b1;
              state <= DIV;
            end
            OFF: begin
              pitch_hi <= held[ev.num[3:0]];
              key      <= 1'b0;
              state    <= KEY;
            end
            REG: begin
              state <= RAW;
            end
            default: begin  // END
              pos   <= from_csr.song.addr.value;
              ended <= ~from_csr.ctrl.loop.value;
              state <= REST;
            end
          endcase
        end
        DIV: begin
          if (semi >= 8'd12) begin
            semi   <= semi - 8'd12;
            octave <= octave + 1'b1;
          end
          else begin
            pitch_hi <= {block, fnum[9:8]};
            pitch_lo <= fnum[7:0];
            state    <= FREQ;
          end
        end
        FREQ: begin
          if (opl_rdy == 1'b1) begin
            state <= KEY;
          end
        end
        KEY: begin
          if (opl_rdy == 1'b1) begin
            held[chan] <= pitch_hi;
            keys[chan] <= key;
            state      <= REST;
          end
        end
        default: begin  // RAW
          if (opl_rdy == 1'b1) begin
            state <= REST;
          end
        end
      endcase
      if (from_csr.song.addr.swmod == 1'b1) begin
        restart <= 1'b1;  // last: a write in the same clock is not lost
      end
    end
  end : _sequence

  //--------------------------------------
  // The song's memory, read only
  //--------------------------------------
  assign mem.vld  = (state == FETCH);
  assign mem.addr = {9'h0, pos};
  assign mem.we   = '0;
  assign mem.wdat = '0;

  //--------------------------------------
  // The OPL3's write
  //--------------------------------------
  always_comb begin
    opl_vld = 1'b1;
    unique case (state)
      FREQ: begin
        opl_reg = 9'h0A0 + 9'(chan);
        opl_dat = pitch_lo;
      end
      KEY: begin
        opl_reg = 9'h0B0 + 9'(chan);
        opl_dat = {2'b00, key, pitch_hi};
      end
      RAW: begin
        opl_reg = ev.num;
        opl_dat = ev.dat;
      end
      default: begin
        opl_vld = 1'b0;
        opl_reg = '0;
        opl_dat = '0;
      end
    endcase
  end

  always_comb begin : _status
    to_csr.status.ms.next    = now;
    to_csr.status.keys.next  = keys;
    to_csr.status.ended.next = ended;
  end : _status

  logic NC_spare;

  assign NC_spare = ev.spare;

endmodule : song_seq

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 21: TetriSaraj, the full game
// -----------------------------------------------------------------------------
