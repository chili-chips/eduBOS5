// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 19, part 9, bench: TetriSaraj with the Sound Blaster. Part 8's SoC,
// lab_19_8, runs tetris_sb.c from IMEM, with the microSD card (GENMIDI.OP2
// and the effects of make_fx.py), the SDRAM, the amplifier. The bench plays
// on the console: the fixed seed, lab 8's 15 planned pieces (a column
// clears), then drops until a new level and a lost life.
//
//   - the OPL3: every write on the chip's bus goes into Nuked-OPL3 too;
//     every sample of all four outputs must match (LAG_L, LAG_R as part 8)
//   - the music: each key-on (B0, B1 with bit 5) is the twin's
//     (tetris_sb_ref.py, SONG): the voice, the block, the F-number (within
//     1: the twin works in floating point); until the first lost life, each
//     at its time, at most LATE_US later than the most punctual one
//   - the effects: the one each event wants (the console: a game, a piece,
//     a column, a life), in order; the bytes the DMA brings are its file's,
//     in order; a new effect may cut one short; the DAC takes a byte every
//     256 - TC us; the DSP's FIFO never runs empty
//   - the mix: each I2S frame is the bench's own CT1345 of the chip's A, B
//     and the DAC's byte (the mixer's writes as they come: FM down while
//     an effect plays); the pins carry those words
//   - the frames: each video frame's work ends with POST 40. The bench
//     measures it from the frame's start, counts the frames the game
//     missed, and the CPU's waits on the card
//
// SHORT=1 (JanusHDL): the start only: the title, the game's start, its
// first note and the first bytes of its effect.
// TRACE=1: lab19_9.csv, every sample of the chip and of Nuked. WAVES=1:
// tb_lab_19_9.fst. The sound: lab19_9.wav, as the amplifier gets it.
//==========================================================================

module tb_lab_19_9 #(
    parameter string IMEM    = "tetris_sb.hex",
    parameter string FILES   = "sd/files.lst",
    parameter string SD_DIR  = "sd",
    parameter string SONG    = "song.ref",
    parameter bit    SHORT   = 1'b0,
    parameter int    STEP_MS = 250,    // the planned pieces: one each STEP_MS
    parameter int    LAG_L   = 1,
    parameter int    LAG_R   = 0,
    parameter int    LATE_US = 20000,
    parameter bit    TRACE   = 1'b0,
    parameter bit    WAVES   = 1'b0
);
  import "DPI-C" function int ref_open(input string sections, input string baseline,
                                       input string out, input int lag_l, input int lag_r,
                                       input int csv);
  import "DPI-C" function void ref_write(input int reg9, input int data);
  import "DPI-C" function void ref_mark(input int id);
  import "DPI-C" function void ref_sample4(input int a, input int b, input int c, input int d);
  import "DPI-C" function int ref_close(input int complete);
  import "DPI-C" function int ref_total_bad();

  localparam realtime BIT = 1s / 115200;

  //--------------------------------------
  // The board
  //--------------------------------------
  logic        clk_27 = 1'b0;
  logic        uart_rx = 1'b1;
  logic [ 1:0] led_n;
  logic        uart_tx;
  logic        sdram_clk, sdram_cke, sdram_cs_n, sdram_ras_n, sdram_cas_n, sdram_wen_n;
  logic [ 1:0] sdram_ba;
  logic [10:0] sdram_addr;
  logic [ 3:0] sdram_dqm;
  wire  [31:0] sdram_dq;
  wire edid_scl, edid_sda, sd_cmd, hspi_dat, lcd_hs, lcd_vs;
  wire  [3:0] sd_dat;
  logic flash_sck, flash_cs_n, flash_mosi, sd_clk, ws2812;
  logic i2s_bclk, i2s_lrck, i2s_din, pa_en;
  wire pad_clk, pad_att_n, pad_cmd;  // the gamepad port: nothing on it, pulled up
  pullup (pad_clk);
  pullup (pad_att_n);
  pullup (pad_cmd);
  logic [3:0] vid_p, vid_n;
  logic [1:0] lcd_r_lo;
  logic [4:0] lcd_b;
  logic lcd_g7, lcd_de, lcd_clk, lcd_bl;

  pullup (edid_scl);
  pullup (edid_sda);
  pullup (sd_cmd);
  pullup (sd_dat[0]);
  pullup (sd_dat[1]);
  pullup (sd_dat[2]);
  pullup (sd_dat[3]);
  pullup (hspi_dat);
  pullup (lcd_hs);
  pullup (lcd_vs);

  always #18.518ns clk_27 = ~clk_27;

  // power-up as tb_soc has it (5.sim/2.soc-rtl): the reset gets an edge
  initial begin
    force dut.u_clk_rst_gen.u_pll.srst_n    = 1'b1;
    force dut.u_clk_rst_gen.u_pll.final_rst = 1'b0;
    force dut.u_cpu.cpu_arst_n              = 1'b1;
    #1ns;
    release dut.u_clk_rst_gen.u_pll.srst_n;
    release dut.u_cpu.cpu_arst_n;
    release dut.u_clk_rst_gen.u_pll.final_rst;
  end

  lab_19_8 #(
      .KEY_SAMPLE_US (2),
      .VIDEO_OUT     (0)  // the LCD: the faster to simulate
  ) dut (
      .clk_27        (clk_27),
      .btn           (2'b00),
      .led_n         (led_n),
      .uart_rx       (uart_rx),
      .uart_tx       (uart_tx),
      .edid_scl      (edid_scl),
      .edid_sda      (edid_sda),
      .flash_sck     (flash_sck),
      .flash_cs_n    (flash_cs_n),
      .flash_mosi    (flash_mosi),
      .flash_miso    (1'b1),
      .sd_clk        (sd_clk),
      .sd_cmd        (sd_cmd),
      .sd_dat        (sd_dat),
      .ws2812        (ws2812),
      .i2s_bclk      (i2s_bclk),
      .i2s_lrck      (i2s_lrck),
      .i2s_din       (i2s_din),
      .pa_en         (pa_en),
      .pad_clk       (pad_clk),
      .pad_att_n     (pad_att_n),
      .pad_cmd       (pad_cmd),
      .pad_dat       (1'b1),
      .rocker_n      (4'hf),
      .hspi_sclk     (1'b0),
      .hspi_csn      (1'b1),
      .hspi_dir      (1'b0),
      .hspi_dat      (hspi_dat),
      .vid_p         (vid_p),
      .vid_n         (vid_n),
      .lcd_r_lo      (lcd_r_lo),
      .lcd_g7        (lcd_g7),
      .lcd_b         (lcd_b),
      .lcd_de        (lcd_de),
      .lcd_clk       (lcd_clk),
      .lcd_bl        (lcd_bl),
      .lcd_hs        (lcd_hs),
      .lcd_vs        (lcd_vs),
      .O_sdram_clk   (sdram_clk),
      .O_sdram_cke   (sdram_cke),
      .O_sdram_cs_n  (sdram_cs_n),
      .O_sdram_ras_n (sdram_ras_n),
      .O_sdram_cas_n (sdram_cas_n),
      .O_sdram_wen_n (sdram_wen_n),
      .O_sdram_ba    (sdram_ba),
      .O_sdram_addr  (sdram_addr),
      .O_sdram_dqm   (sdram_dqm),
      .IO_sdram_dq   (sdram_dq)
  );

  sdram_model u_sdram (
      .clk   (sdram_clk),
      .cke   (sdram_cke),
      .cs_n  (sdram_cs_n),
      .ras_n (sdram_ras_n),
      .cas_n (sdram_cas_n),
      .we_n  (sdram_wen_n),
      .ba    (sdram_ba),
      .addr  (sdram_addr),
      .dqm   (sdram_dqm),
      .dq    (sdram_dq)
  );

  sd_card_model #(
      .FILES (FILES)
  ) u_card (
      .clk (sd_clk),
      .cmd (sd_cmd),
      .dat (sd_dat)
  );

  i2s_rx u_amp (
      .bclk  (i2s_bclk),
      .lrclk (i2s_lrck),
      .din   (i2s_din),
      .pa_en (pa_en)
  );

  int n_wav;

  i2s_wav #(
      .FILE ("lab19_9.wav")
  ) u_wav (
      .bclk    (i2s_bclk),
      .lrclk   (i2s_lrck),
      .din     (i2s_din),
      .en      (pa_en),
      .samples (n_wav)
  );

  initial begin
    if (WAVES) begin
      $dumpfile("tb_lab_19_9.fst");
      $dumpvars(0, tb_lab_19_9);
    end
  end

  int errors = 0;

  task automatic check(input bit ok, input string what);
    if (!ok) begin
      errors++;
      if (errors <= 20) begin
        $display("ERROR %t: %s", $realtime, what);
      end
    end
  endtask

  //--------------------------------------
  // The firmware, and the console both ways
  //--------------------------------------
  soc_pkg::imem_img_t imem_img;  // words, or halfwords with PLUS_RVC_BUILD

  initial begin
    #1ns;
    $readmemh(IMEM, dut.u_cpu.u_imem.mem);
    imem_img = dut.u_cpu.u_imem.mem;
    wait (dut.srst_n === 1'b0);
    #1ns;
    dut.u_cpu.u_imem.mem = imem_img;
    // the assertions: from the reset on (Verilator: vmain.cpp starts them off)
    wait (dut.srst_n === 1'b1);
    repeat (16) @(posedge dut.clk);
    $asserton;
  end

  // the effects, in tetris_sb.h's order: their files, the DMA's pages
  localparam int FX_N = 5;
  localparam string FX_NAME[FX_N] = '{"START", "LOCK", "LINE", "OVER", "LEVEL"};
  localparam int FX_START = 0, FX_LOCK = 1, FX_LINE = 2, FX_OVER = 3, FX_LEVEL = 4;

  string line = "", all = "", line_last = "";
  int    fx_want[$];  // the effects the console's events want, in order
  int    ev_last = -1;  // the event before: 0 a game, 1 a piece, 2 a column, 3 a life
  int    n_lines = 0;
  int    n_chars = 0;  // counts up with every byte: wait_for waits on it
  bit    life_lost = 1'b0;

  // a line of the console: what it says about the game, and the effect it wants
  function automatic void event_of(input string s);
    int n;
    if (s.len() >= 13 && s.substr(0, 12) == "tetris: game ") begin
      fx_want.push_back(FX_START);
      ev_last = 0;
    end
    else if (s.len() >= 6 && s.substr(0, 5) == "piece ") begin
      void'($sscanf(s, "piece %d:", n));
      if (ev_last == 1) begin  // the piece before has locked
        fx_want.push_back(((n - 1) % 50 == 0) ? FX_LEVEL : FX_LOCK);
      end
      ev_last = 1;
    end
    else if (s.len() >= 6 && s.substr(0, 5) == "lines ") begin
      fx_want.push_back(FX_LINE);
      ev_last = 2;
    end
    else if (s.len() >= 9 && s.substr(0, 8) == "game over") begin
      fx_want.push_back(FX_OVER);
      ev_last   = 3;
      life_lost = 1'b1;
    end
  endfunction

  // from the end of the reset on, with the line idle
  initial begin
    wait (dut.srst_n === 1'b0);
    forever begin
      logic [7:0] c;
      wait ((dut.srst_n === 1'b1) && (uart_tx === 1'b1));
      @(negedge uart_tx);
      #(BIT * 0.5);
      if (uart_tx !== 1'b0) begin  // a false start: no byte, as a real UART
        continue;
      end
      #(BIT);
      for (int i = 0; i < 8; i++) begin
        c[i] = uart_tx;
        #(BIT);
      end
      all = {all, string'(c)};
      n_chars++;
      if (c == 8'h0a) begin
        $display("%t UART| %s", $realtime, line);
        event_of(line);
        line_last = line;
        n_lines++;
        line = "";
      end
      else if (c != 8'h0d) begin
        line = {line, string'(c)};
      end
    end
  end

  task automatic send(input byte c);
    uart_rx = 1'b0;
    #(BIT);
    for (int i = 0; i < 8; i++) begin
      uart_rx = c[i];
      #(BIT);
    end
    uart_rx = 1'b1;
    #(BIT);
  endtask

  // what is in s, starting at from or later
  function automatic bit has(input string s, input string what, input int from = 0);
    for (int i = from; i + what.len() <= s.len(); i++) begin
      if (s.substr(i, i + what.len() - 1) == what) begin
        return 1'b1;
      end
    end
    return 1'b0;
  endfunction

  // wait until the console has said what, or for ms milliseconds; then check it.
  // Speed: after each byte, only the new text is searched. A plain
  // wait (has(all, what)) searches the whole console again and again:
  // in Verilator, at every clock.
  task automatic wait_for(input string what, input int ms);
    fork
      begin
        int from = 0;  // where a match can still start
        while (!has(all, what, from)) begin
          // a match may begin in the last what.len() - 1 bytes
          from = all.len() - what.len() + 1;
          if (from < 0) begin
            from = 0;
          end
          @(n_chars);
        end
      end
      #(ms * 1ms);
    join_any
    disable fork;
    check(has(all, what), $sformatf("console: \"%s\"", what));
  endtask

  //--------------------------------------
  // The references: the effects' bytes, the song's key-ons
  //--------------------------------------
  typedef struct {
    int us;
    int v;
    int blk;
    int fnum;
  } key_t;

  logic [7:0] fx_data[FX_N][$];
  key_t       want_keys[$], got_keys[$];

  initial begin
    int fd, b, us, v, blk, fn;
    for (int i = 0; i < FX_N; i++) begin
      fd = $fopen({SD_DIR, "/", FX_NAME[i], ".RAW.hex"}, "r");
      if (fd != 0) begin
        while ($fscanf(fd, "%h", b) == 1) begin
          fx_data[i].push_back(8'(b));
        end
        $fclose(fd);
      end
    end
    fd = $fopen(SONG, "r");
    if (fd == 0) begin
      $fatal(1, "tb_lab_19_9: cannot read %s", SONG);
    end
    while ($fscanf(fd, "%d %d %d %d", us, v, blk, fn) == 4) begin
      want_keys.push_back('{us, v, blk, fn});
    end
    $fclose(fd);
  end

  //--------------------------------------
  // The taps, on the SoC's clock
  //--------------------------------------
  localparam logic [8:0] GAIN[8] = '{9'd1, 9'd18, 9'd29, 9'd45, 9'd72, 9'd102, 9'd161, 9'd256};

  logic  [8:0] sel = '0;
  logic        wr_q = 1'b1;
  bit          was_reset = 1'b0;
  longint      clocks = 0;
  int          n_samples = 0;
  logic  [7:0] a0[2] = '{8'h00, 8'h00};
  int          keys_timed = 0;  // the key-ons before the first lost life
  // the bench's CT1345 and DSP
  logic  [7:0] mix_idx = '0;
  logic  [7:0] m_voice = 8'h88, m_master = 8'h88, m_fm = 8'h88;
  int          n_duck = 0;
  bit          speaker = 1'b0;
  logic  [7:0] dsp_cmd = '0;
  int          dsp_need = 0;
  logic  [7:0] tc = '0;
  // the effects: each started (its page), its bytes, the DSP's FIFO
  int          fx_got[$], fx_bytes[$];
  int          fx_cur = -1;
  logic  [7:0] fifo_q[$];
  logic  [7:0] hold = 8'h80;
  longint      last_pop = -1;
  int          n_dma = 0, n_pop = 0, n_irq = 0;
  logic        irq_q = 1'b0;
  // the frames: the video's, the firmware's POST 40
  int          frame_q = 0, n_vframes = 0, n_posts = 0, posts_now = 0, missed = 0;
  longint      frame_at = 0, work_max = 0, work_sum = 0;
  int          work_n = 0;
  bit          playing = 1'b0;
  // the CPU's waits on the card
  int          io_wait = 0, io_wait_max = 0, io_n = 0;
  longint      io_wait_sum = 0;
  // the I2S frames
  int          exp_l[$], exp_r[$], word_l[$], word_r[$];
  int          src_l, src_r, src_pcm, src_spk;  // the mixer's sources, taken at the tick
  logic  [7:0] side_fm[2], side_voice[2], side_master[2];  // its gains, each side's
  int          n_frames = 0;
  bit          stop = 1'b0;

  function automatic int mix(input int fm, input int pcm, input int spk, input logic [7:0] g_fm,
                             input logic [7:0] g_v, input logic [7:0] g_m, input bit right);
    int gf, gv, gm, s;
    gf = right ? GAIN[g_fm[3:1]] : GAIN[g_fm[7:5]];
    gv = right ? GAIN[g_v[3:1]] : GAIN[g_v[7:5]];
    gm = right ? GAIN[g_m[3:1]] : GAIN[g_m[7:5]];
    s  = (fm * gf + pcm * gv) >>> 8;
    s  = ((s + spk) * gm) >>> 8;
    return s > 32767 ? 32767 : (s < -32767 ? -32767 : s);
  endfunction

  always @(posedge dut.clk) begin : _taps
    int us;
    clocks++;
    us = int'(clocks / 108);
    if (dut.srst_n !== 1'b1) begin
      was_reset = 1'b1;
      wr_q      = 1'b1;
    end
    else if (was_reset && !stop) begin
      //--- the I2S frame: first, with the values before this edge
      if (dut.synth_tick === 1'b1) begin
        src_l   = dut.u_sb.u_fm.a;
        src_r   = dut.u_sb.u_fm.b;
        src_pcm = speaker ? (int'(hold) - 128) * 256 : 0;
        src_spk = dut.synth_sample;
        if (dut.pa_en === 1'b1) begin
          word_l.push_back(int'($signed(dut.u_i2s.word[31:16])));
          word_r.push_back(int'($signed(dut.u_i2s.word[15:0])));
        end
        else begin
          word_l.push_back(-99999);  // before PA_EN: not on the pins
          word_r.push_back(-99999);
        end
        n_frames++;
      end
      //--- the mixer reads each gain at its step, a side after the other
      begin
        automatic bit rt = dut.u_sb.u_mixer.right;
        case (dut.u_sb.u_mixer.step)
          3'd1: side_fm[rt] = m_fm;
          3'd2: side_voice[rt] = m_voice;
          3'd4: side_master[rt] = m_master;
          3'd6:
          if (rt) begin
            exp_l.push_back(mix(src_l, src_pcm, src_spk, side_fm[0], side_voice[0],
                                side_master[0], 1'b0));
            exp_r.push_back(mix(src_r, src_pcm, src_spk, side_fm[1], side_voice[1],
                                side_master[1], 1'b1));
          end
          default: ;
        endcase
      end
      //--- the DAC takes a byte: the FIFO's first
      if (dut.u_sb.u_dsp.pop === 1'b1) begin
        if (last_pop >= 0) begin
          check(clocks - last_pop == longint'(256 - int'(tc)) * 108, $sformatf(
                "the DAC: %0d clocks between two bytes, TC %0d wants %0d", clocks - last_pop,
                tc, (256 - int'(tc)) * 108));
        end
        last_pop = clocks;
        check(fifo_q.size() > 0, "the DAC took a byte the DMA did not bring");
        hold = (fifo_q.size() > 0) ? fifo_q.pop_front() : 8'h80;
        n_pop++;
      end
      //--- the DMA brings a byte: the next of its effect's file
      if (dut.u_sb.u_dma.dack === 1'b1) begin
        int n;
        n = fx_bytes.size() > 0 ? fx_bytes[fx_bytes.size() - 1] : 0;
        check(fx_cur >= 0 && n < fx_data[fx_cur].size() &&
                  dut.u_sb.u_dma.data == fx_data[fx_cur][n],
              $sformatf("DMA: byte %0d of effect %0d: %02x", n, fx_cur, dut.u_sb.u_dma.data));
        fifo_q.push_back(dut.u_sb.u_dma.data);
        if (fx_bytes.size() > 0) begin
          fx_bytes[fx_bytes.size() - 1] = n + 1;
        end
        n_dma++;
      end
      //--- IRQ 5: an effect's end
      if ((dut.u_sb.u_dsp.irq === 1'b1) && (irq_q === 1'b0)) begin
        n_irq++;
      end
      irq_q = dut.u_sb.u_dsp.irq;
      //--- the OPL3's bus: a cycle starts
      if ((dut.u_sb.u_fm.wr_n === 1'b0) && (dut.u_sb.u_fm.cs_n === 1'b0) && (wr_q === 1'b1)) begin
        if (dut.u_sb.u_fm.address[0] == 1'b0) begin
          sel = {dut.u_sb.u_fm.address[1], dut.u_sb.u_fm.din};
        end
        else begin
          ref_write(int'(sel), int'(dut.u_sb.u_fm.din));
          if ((sel == 9'h0A0) || (sel == 9'h0A1)) begin
            a0[sel[0]] = dut.u_sb.u_fm.din;
          end
          else if (((sel == 9'h0B0) || (sel == 9'h0B1)) && dut.u_sb.u_fm.din[5]) begin
            got_keys.push_back('{us, int'(sel[0]), int'(dut.u_sb.u_fm.din[4:2]),
                                 int'({dut.u_sb.u_fm.din[1:0], a0[sel[0]]})});
            if (!life_lost) begin
              keys_timed = got_keys.size();
            end
          end
        end
      end
      wr_q = dut.u_sb.u_fm.wr_n | dut.u_sb.u_fm.cs_n;
      //--- the chip's sample
      if ((dut.u_sb.u_fm.opl_valid === 1'b1) && (dut.u_sb.u_fm.ce === 1'b1)) begin
        ref_sample4(int'($signed(dut.u_sb.u_fm.opl_a)), int'($signed(dut.u_sb.u_fm.opl_b)),
                    int'($signed(dut.u_sb.u_fm.NC_opl_cd[15:0])),
                    int'($signed(dut.u_sb.u_fm.NC_opl_cd[31:16])));
        n_samples++;
      end
      //--- the CPU on the card's ports: how long it waits
      if ((dut.bus_io.vld === 1'b1) && (dut.bus_io.rdy !== 1'b1)) begin
        io_wait++;
      end
      else if (dut.bus_io.vld === 1'b1) begin
        io_wait_max = (io_wait > io_wait_max) ? io_wait : io_wait_max;
        io_wait_sum += io_wait;
        io_wait = 0;
        io_n++;
      end
      //--- a video frame starts: the one before had its POST 40, once
      if (dut.u_video.frame_cnt != frame_q) begin
        if (playing) begin
          n_vframes++;
          missed += (posts_now == 0);
        end
        frame_q   = dut.u_video.frame_cnt;
        frame_at  = clocks;
        posts_now = 0;
      end
      //--- the CPU's writes to the card
      if (dut.u_sb.wr === 1'b1) begin
        logic [15:0] p;
        logic [ 7:0] d;
        p = dut.u_sb.port;
        d = dut.u_sb.wdat;
        if (p == 16'h0224) begin
          mix_idx = d;
        end
        else if (p == 16'h0225) begin
          case (mix_idx)
            8'h00: begin
              m_voice  = 8'h88;
              m_master = 8'h88;
              m_fm     = 8'h88;
            end
            8'h04: m_voice = d;
            8'h22: m_master = d;
            8'h26: begin
              n_duck += (d < m_fm);
              m_fm = d;
            end
            default: ;
          endcase
        end
        else if ((p == 16'h0226) && d[0]) begin
          speaker  = 1'b0;
          dsp_need = 0;
        end
        else if (p == 16'h022C) begin
          if (dsp_need > 0) begin
            dsp_need--;
            if (dsp_cmd == 8'h40) begin
              tc = d;
            end
            if ((dsp_cmd == 8'h14) && (dsp_need == 0)) begin
              last_pop = -1;  // a new block: the DAC's count starts over
            end
          end
          else begin
            dsp_cmd = d;
            case (d)
              8'h10, 8'h40: dsp_need = 1;
              8'h14, 8'h48: dsp_need = 2;
              8'hD1: speaker = 1'b1;
              8'hD3: speaker = 1'b0;
              default: ;
            endcase
          end
        end
        else if (p == 16'h0083) begin  // the page: an effect starts
          fx_cur = int'(d) - 8'h20;
          check(fx_cur >= 0 && fx_cur < FX_N && fx_data[fx_cur].size() > 0,
                $sformatf("an effect at page %02x: none there", d));
          fx_got.push_back(fx_cur);
          fx_bytes.push_back(0);
        end
        else if ((p == 16'h0080) && (d == 8'h40)) begin
          if (playing) begin
            work_max = (clocks - frame_at > work_max) ? clocks - frame_at : work_max;
            work_sum += clocks - frame_at;
            work_n++;
          end
          n_posts++;
          posts_now++;
        end
        else if ((p == 16'h0080) && (d >= 8'hE0)) begin
          check(0, $sformatf("the firmware failed: POST %02x", d));
        end
      end
    end
  end : _taps

  //--------------------------------------
  // The game, on the console
  //--------------------------------------
  // lab 8's plan (tb_soc.sv): the pieces of the fixed seed, and the moves
  // that make piece 15 fill column 18: r rotate, w up, s down, then the drop
  localparam int T_N = 15;
  localparam string T_SPAWN[T_N] = '{
      "O R y6", "O L y11", "S L y18", "J L y7", "O L y2", "S L y17", "J R y14", "I R y3",
      "S L y12", "Z L y2", "S L y3", "S L y15", "I R y18", "L L y3", "Z L y18"};
  localparam string T_MOVES[T_N] = '{
      "rw", "wwwwwwwwwww", "rwwwwwwwwwwwwwww", "rs", "ssssssss", "rwwwwwwwwwwww", "", "", "rs",
      "rssssssssssssssssss", "rssssssssssss", "rss", "", "rrrsss", "rs"};

  task automatic play();
    int seen;
    wait_for("tetris: press RST", 2000);
    send("0");
    wait_for("fixed seed", 50);
    send(8'h0d);
    wait_for("tetris: game 1, seed 2026edb5", 50);
    wait_for("tetris: music: Ja posetah sefteli sokakom (Moja je seftelija bolja)", 50);
    ref_mark(1);
    playing = 1'b1;
    if (SHORT) begin
      // the first note and the effect's first bytes
      fork
        wait (got_keys.size() > 0 && n_dma >= 32);
        #(200ms);
      join_any
      disable fork;
      #(2ms);
      return;
    end
    // the planned pieces, one each STEP_MS
    for (int k = 0; k < T_N; k++) begin
      wait_for($sformatf("piece %0d: %s", k + 1, T_SPAWN[k]), 100);
      #(STEP_MS * 1ms);
      for (int i = 0; i < T_MOVES[k].len(); i++) begin
        send(T_MOVES[k][i]);
      end
      send(" ");
    end
    wait_for($sformatf("lines 1: score %0d", T_N + 40), 200);
    // then drops: each new piece at once, until a new level and a lost life
    seen = n_lines;
    while (!(has(all, "game over") && fx_got.size() > 0 && has_level())) begin
      fork
        wait (n_lines > seen);
        #(3s);
      join_any
      disable fork;
      if (n_lines == seen) begin
        check(0, "the game: no new line for 3 s");
        break;
      end
      seen = n_lines;
      if (has(line_last, "piece ")) begin
        #(1ms);
        send(" ");
      end
    end
    #(1100ms);  // the last effect to its end, the music stopped
  endtask

  function automatic bit has_level();
    foreach (fx_got[i]) begin
      if (fx_got[i] == FX_LEVEL) begin
        return 1'b1;
      end
    end
    return 1'b0;
  endfunction

  //--------------------------------------
  // The checks
  //--------------------------------------
  initial begin : tests
    int rc, best, best_d, bad, n, late, d_max, d_min, d, bfx[FX_N];
    string s;
    rc = ref_open("sections.txt", "", "lab19_9", LAG_L, LAG_R, int'(TRACE));
    check(rc == 0, "opl3_ref cannot start");
    play();
    stop = 1'b1;
    @(posedge dut.clk);
    rc = ref_close(1);
    check(ref_total_bad() == 0, $sformatf("Nuked-OPL3: %0d samples differ", ref_total_bad()));
    check(has(all, "tetris: Sound Blaster at 220, OPL3 49632 Hz; microSD: GENMIDI.OP2"),
          "the console: the card and the bank");

    // the music: the twin's key-ons, in order; on time until a life is lost
    n    = (got_keys.size() < want_keys.size()) ? got_keys.size() : want_keys.size();
    late = 0;
    check(got_keys.size() >= (SHORT ? 1 : 8), $sformatf("the music: %0d key-ons", got_keys.size()));
    check(got_keys.size() <= want_keys.size(), "the music: more key-ons than the twin's");
    for (int i = 0; i < n; i++) begin
      if ((got_keys[i].v != want_keys[i].v) || (got_keys[i].blk != want_keys[i].blk) ||
          (got_keys[i].fnum - want_keys[i].fnum > 1) ||
          (want_keys[i].fnum - got_keys[i].fnum > 1)) begin
        check(0, $sformatf("key-on %0d: voice %0d block %0d fnum %0d, the twin %0d %0d %0d", i,
                           got_keys[i].v, got_keys[i].blk, got_keys[i].fnum, want_keys[i].v,
                           want_keys[i].blk, want_keys[i].fnum));
        break;
      end
      if (i < keys_timed) begin
        d     = got_keys[i].us - want_keys[i].us;
        d_min = (i == 0 || d < d_min) ? d : d_min;
        d_max = (i == 0 || d > d_max) ? d : d_max;
        late  = d_max - d_min;
      end
    end
    check(late <= LATE_US, $sformatf("the music: a key-on %0d us later than the earliest", late));
    $display("tb_lab_19_9: the music: %0d key-ons as the twin's, %0d timed, at most %0d us late",
             n, keys_timed, late);

    // the effects: the events', in order; each to its end, or cut by the next
    s = "";
    foreach (bfx[i]) bfx[i] = 0;
    check(fx_got.size() == fx_want.size(), $sformatf("effects: %0d played, the events want %0d",
                                                     fx_got.size(), fx_want.size()));
    for (int i = 0; i < fx_got.size() && i < fx_want.size(); i++) begin
      if (fx_got[i] != fx_want[i]) begin
        check(0, $sformatf("effect %0d: %s, the event wants %s", i, FX_NAME[fx_got[i]],
                           FX_NAME[fx_want[i]]));
        break;
      end
      bfx[fx_got[i]]++;
      if (!SHORT && (i + 1 == fx_got.size())) begin
        check(fx_bytes[i] == fx_data[fx_got[i]].size(), $sformatf(
              "the last effect: %0d of its %0d bytes", fx_bytes[i], fx_data[fx_got[i]].size()));
      end
    end
    foreach (bfx[i]) s = {s, $sformatf(" %s %0d", FX_NAME[i], bfx[i])};
    $display("tb_lab_19_9: effects:%s; DMA %0d bytes, DAC %0d, %0d IRQs; FM down %0d times",
             s, n_dma, n_pop, n_irq, n_duck);
    check(dut.u_sb.underrun == 1'b0, "the DSP's FIFO ran empty (underrun)");
    if (!SHORT) begin
      check(n_duck > 0 && m_fm == 8'hDD, "the mixer: FM not down for the effects, or not back up");
      check(has(all, "game over") && has_level(), "the game: no new level or no life lost");
    end

    // the frames: each I2S frame the bench's mix, and at the pins
    for (int i = 0; i + 1 < exp_l.size(); i++) begin
      if (word_l[i+1] == -99999) begin
        continue;
      end
      if ((word_l[i+1] != exp_l[i]) || (word_r[i+1] != exp_r[i])) begin
        check(0, $sformatf("frame %0d: %0d %0d, the mix wants %0d %0d", i + 1, word_l[i+1],
                           word_r[i+1], exp_l[i], exp_r[i]));
        break;
      end
    end
    best   = -1;
    best_d = 0;
    begin
      automatic int first = 0;
      while ((first < word_l.size()) && (word_l[first] == -99999)) begin
        first++;
      end
      for (int dd = -3; dd <= 3; dd++) begin
        bad = 0;
        for (int k = 8; (k < u_amp.left.size() - 2) && (first + k + dd < word_l.size()); k++) begin
          if ((first + k + dd < 0) || (int'(u_amp.left[k]) != word_l[first+k+dd]) ||
              (int'(u_amp.right[k]) != word_r[first+k+dd])) begin
            bad++;
          end
        end
        if ((best < 0) || (bad < best)) begin
          best   = bad;
          best_d = dd;
        end
      end
    end
    check(best == 0, $sformatf("the pins: %0d frames not the words (offset %0d)", best, best_d));

    // the game's time: each video frame's work, the frames missed, the card's waits
    $display("tb_lab_19_9: %0d frames in play, %0d missed; a frame's work %0d us mean, %0d max",
             n_vframes, missed, work_n ? int'(work_sum / work_n / 108) : 0, int'(work_max / 108));
    $display("tb_lab_19_9: the card: %0d accesses, the CPU waited %0d us in all, %0.2f us at most",
             io_n, int'(io_wait_sum / 108), real'(io_wait_max) / 108.0);
    $display("tb_lab_19_9: %0d OPL3 samples, %0d I2S frames, %0d at the pins", n_samples,
             n_frames, u_amp.left.size());
    check(io_wait_max <= 7 * 108 + 108, $sformatf("the card held the CPU %0d clocks", io_wait_max));
    $display("tb_lab_19_9: %0d errors", errors);
    // a run that checks nothing fails too
    $display("%s: tb_lab_19_9", (errors == 0 && n_samples > 0 && n_frames > 0) ? "PASS" : "FAIL");
    $finish;
  end

  initial begin : watchdog
    #(30s);
    $display("ERROR: timeout");
    $display("FAIL: tb_lab_19_9");
    $finish;
  end

endmodule : tb_lab_19_9

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 19: Soundblaster
// -----------------------------------------------------------------------------
