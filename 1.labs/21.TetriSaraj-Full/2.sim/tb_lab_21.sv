// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 21: the whole chip (lab_21) plays TetriSaraj, on HDMI, from the
// console: lab 8's fixed game, a column cleared, then drops until all three
// lives are lost. Checked, while it plays:
//
//   - the music: every OPL3 write is seq_ref.py's, in order, in its ms of
//     the song (the game's pauses taken out)
//   - the effects: the console's events, each file by DMA, to the DAC
//   - every OPL3 sample against Nuked-OPL3; the mix; the I2S pins
//   - the picture, one frame in PIX_EVERY: each pixel against a model of the
//     tiles and the sprites
//   - the ghost: a dropped piece's blocks appear where its ghost was
//   - the scores: from the flash to the title, the new one into its place
//     and into the flash
//   - each video frame's work done in its frame
// Four frames as PNG files: the title, a piece and its ghost, the sparks, the
// end.
//==========================================================================

module tb_lab_21 #(
    parameter string IMEM    = "tetris_full.hex",
    parameter string FILES   = "sd/files.lst",
    parameter string SD_DIR  = "sd",
    parameter string SONG    = "song.ref",
    parameter int    PIX_EVERY = 15,
    parameter bit    SHORT   = 1'b0,
    parameter int    STEP_MS = 250,    // the planned pieces: one each STEP_MS
    parameter int    LAG_L   = 1,
    parameter int    LAG_R   = 0,
    parameter int    LATE_MS = 1,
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
  logic flash_sck, flash_cs_n, flash_mosi, flash_miso, sd_clk, ws2812;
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

  // a long run: say where it is
  always #100ms begin
    $display("tb_lab_21: %0.1f s", $realtime / 1s);
    $fflush();
  end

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

  lab_21 #(
      .KEY_SAMPLE_US (2)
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
      .flash_miso    (flash_miso),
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

  spi_flash_model u_flash (
      .sck  (flash_sck),
      .cs_n (flash_cs_n),
      .mosi (flash_mosi),
      .miso (flash_miso)
  );

  i2s_rx u_amp (
      .bclk  (i2s_bclk),
      .lrclk (i2s_lrck),
      .din   (i2s_din),
      .pa_en (pa_en)
  );

  int n_wav;

  i2s_wav #(
      .FILE ("lab21.wav")
  ) u_wav (
      .bclk    (i2s_bclk),
      .lrclk   (i2s_lrck),
      .din     (i2s_din),
      .en      (pa_en),
      .samples (n_wav)
  );

  initial begin
    if (WAVES) begin
      $dumpfile("tb_lab_21.fst");
      $dumpvars(0, tb_lab_21);
    end
  end

  int errors = 0;
  int n_ghost = 0;  // blocks that landed where the ghost was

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

  int n_chars = 0;
  string line = "", all = "", line_last = "";
  int    fx_want[$];  // the effects the console's events want, in order
  int    ev_last = -1;  // the event before: 0 a game, 1 a piece, 2 a column, 3 a life
  int    n_lines = 0;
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

  function automatic bit has(input string s, input string what);
    for (int i = 0; i + what.len() <= s.len(); i++) begin
      if (s.substr(i, i + what.len() - 1) == what) begin
        return 1'b1;
      end
    end
    return 1'b0;
  endfunction

  task automatic wait_for(input string what, input int ms);
    fork
      while (!has(all, what)) begin
        @(n_chars);  // not at every clock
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
    int ms;
    int r;
    int d;
  } write_t;

  logic [7:0] fx_data[FX_N][$];
  write_t     want[$], got[$];

  initial begin
    int fd, b;
    write_t w;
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
      $fatal(1, "tb_lab_21: cannot read %s", SONG);
    end
    while ($fscanf(fd, "%d %h %h", w.ms, w.r, w.d) == 3) begin
      want.push_back(w);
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
          got.push_back('{int'(dut.u_seq.now), int'(sel), int'(dut.u_sb.u_fm.din)});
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

  function automatic int keys_on_n();
    int n = 0;
    foreach (got[i]) begin
      n += (got[i].r >= 'hB0 && got[i].r <= 'hB8 && (got[i].d & 'h20) != 0);
    end
    return n;
  endfunction

  task automatic play();
    int seen;
    wait_for("tetris: press RST", 2000);
    snap("title", 3);
    check_scores("the title", '{50_000, 400, 90, 0, 0});
    send("0");
    wait_for("fixed seed", 50);
    send(8'h0d);
    wait_for("tetris: game 1, seed 2026edb5", 50);
    wait_for("tetris: music: ", 50);
    ref_mark(1);
    playing = 1'b1;
    if (SHORT) begin
      // the first note and the effect's first bytes
      fork
        while (keys_on_n() == 0 || n_dma < 32) begin
          #(1ms);
        end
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
      if (k == 4) begin
        snap("play", 2);
      end
      ghost_drop(k == T_N - 1);
    end
    wait_for($sformatf("lines 1: score %0d", T_N + 40), 200);
    snap("sparks", 12);
    // then drops: each new piece at once, until the last life is lost.
    // Drop first: the next piece may have come during the snapshot.
    seen = n_lines;
    while (!has(all, "game over: lives 0")) begin
      if (has(line_last, "piece ")) begin
        #(1ms);
        send(" ");
      end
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
    end
    wait_for("tetris: high score saved", 100);
    snap("end", 4);
    #(1100ms);  // the last effect to its end, the music stopped
  endtask

  //--------------------------------------
  // The ghost: the four blocks a drop will take. Then the drop, and the
  // cells there are no more empty (but in a column that has just cleared)
  //--------------------------------------
  task automatic ghost_drop(input bit clears);
    int x[4], y[4], n;
    #(20ms);  // the last move is on the screen
    for (int i = 0; i < 4; i++) begin
      x[i] = int'(dut.u_sprites.x_mem[28+i]);
      y[i] = int'(dut.u_sprites.y_mem[28+i]);
      check(dut.u_sprites.on_q[28+i] === 1'b1, "the ghost: a block is off");
    end
    send(" ");
    n = frame_q;
    wait (frame_q == n + 2);
    #(10ms);
    for (int i = 0; i < 4 && !clears; i++) begin
      check(cell_at(x[i] / 8, y[i] / 16) >> 12 != 0,
            $sformatf("the ghost: no block landed at %0d, %0d", x[i], y[i]));
      n_ghost++;
    end
  endtask

  function automatic int cell_at(input int col, input int row);
    int a = row * 160 + col;
    return int'({dut.u_video.g_cell_ram[1].mem[a], dut.u_video.g_cell_ram[0].mem[a]});
  endfunction

  //--------------------------------------
  // The scores: the table's text, cell rows 38 to 42, columns 78 to 83
  //--------------------------------------
  task automatic check_scores(input string what, input int want_s[5]);
    #(60ms);
    for (int i = 0; i < 5; i++) begin
      int v = 0;
      for (int c = 0; c < 6; c++) begin
        v = v * 10 + (cell_at(78 + c, 38 + i) & 'hFF) - 48;
      end
      check(v == want_s[i], $sformatf("%s: score %0d is %0d, not %0d", what, i + 1, v, want_s[i]));
    end
  endtask

  // a record of drivers/hiscore.h in the flash: at boot, one from last week
  localparam int HI_AT = 'h7F_C000;

  task automatic flash_put(input int at, input logic [31:0] w);
    for (int i = 0; i < 4; i++) begin
      u_flash.mem[at+i] = w[8*i+:8];
    end
  endtask

  function automatic logic [31:0] flash_get(input int at);
    logic [31:0] w;
    for (int i = 0; i < 4; i++) begin
      w[8*i+:8] = u_flash.mem.exists(at + i) ? u_flash.mem[at+i] : 8'hFF;
    end
    return w;
  endfunction

  // slot 127, the last of the first sector: the next one erases the second
  initial begin
    logic [31:0] w[8];
    logic [31:0] sum;
    w   = '{32'd128, 32'd50_000, 32'd400, 32'd90, 32'd0, 32'd0, 32'd0, 32'd0};
    sum = '0;
    for (int i = 0; i < 7; i++) begin
      sum += w[i];
    end
    w[7] = ~sum;
    #1ns;
    for (int i = 0; i < 8; i++) begin
      flash_put(HI_AT + 127 * 32 + 4 * i, w[i]);
    end
    flash_put(HI_AT + 128 * 32, 32'h1234_5678);  // an old record there: not erased
  end

  //--------------------------------------
  // The picture. A frame in PIX_EVERY: each pixel out of video.sv, against
  // the tiles' RAMs and the sprites' registers, sprite by sprite
  //--------------------------------------
  typedef logic [23:0] rgb_t;

  bit          pix_on = 1'b0;
  int          pix_frames = 0, pix_n = 0, pix_bad = 0, pix_spr = 0;
  int          x3 = 0, y3 = 0;
  rgb_t        over[1280];  // the sprites on line y3; bit by bit: over_on
  bit          over_on[1280];

  function automatic rgb_t twice(input logic [11:0] c);
    return {c[11:8], c[11:8], c[7:4], c[7:4], c[3:0], c[3:0]};
  endfunction

  function automatic void sprites_line(input int y);
    int sx, sy, img, pal, idx;
    foreach (over_on[i]) begin
      over_on[i] = 1'b0;
    end
    for (int n = 31; n >= 0; n--) begin
      if (dut.u_sprites.on_q[n] === 1'b1) begin
        sx  = int'($signed(dut.u_sprites.x_mem[n]));
        sy  = int'($signed(dut.u_sprites.y_mem[n]));
        img = int'(dut.u_sprites.look_mem[n][1:0]);
        pal = int'(dut.u_sprites.look_mem[n][3:2]);
        if (y >= sy && y < sy + 64) begin
          for (int k = 0; k < 64; k++) begin
            idx = int'(dut.u_sprites.img_mem[img*4096+(y-sy)*64+k]);
            if (idx != 0 && sx + k >= 0 && sx + k < 1280) begin
              over[sx+k]    = twice(dut.u_sprites.pal_mem[pal*16+idx]);
              over_on[sx+k] = 1'b1;
            end
          end
        end
      end
    end
  endfunction

  // The cells as the RTL reads them, 3 clocks before the pixel: the CPU
  // may write a cell in between. cell_q[2] is the pixel's, its address too
  int cell_q[3], addr_q[3];

  always @(posedge dut.clk_pix) begin : _picture
    int c, g, want_px;
    if (dut.rst_pix_n === 1'b1 && !stop) begin
      if (x3 == 0 && y3 == 0) begin
        pix_on = playing && (n_vframes % PIX_EVERY == 0);
        pix_frames += int'(pix_on);
      end
      if (pix_on && x3 == 0 && y3 < 720) begin
        sprites_line(y3);
      end
      if (pix_on && dut.u_video.de3 === 1'b1) begin
        c = cell_q[2];
        if (addr_q[2] != (y3 / 16) * 160 + x3 / 8) begin
          check(0, $sformatf("the picture: pixel %0d, %0d from cell %0d", x3, y3, addr_q[2]));
        end
        g       = int'(dut.u_video.glyph_mem[(c&'hFF)*16+y3%16]);
        want_px = int'(video_pkg::PALETTE[4'(((g >> (7 - x3 % 8)) & 1) != 0 ? c >> 8 : c >> 12)]);
        if (over_on[x3]) begin
          want_px = int'(over[x3]);
          pix_spr++;
        end
        pix_n++;
        if (int'(dut.u_video.rgb3) != want_px) begin
          pix_bad++;
          check(0, $sformatf("the picture: pixel %0d, %0d is %06x, the model %06x", x3, y3,
                             dut.u_video.rgb3, want_px));
        end
      end
      x3 = int'(dut.pix_x);  // rgb3 is one clock after pix_x
      y3 = int'(dut.pix_y);
      cell_q[2] = cell_q[1];
      cell_q[1] = cell_q[0];
      addr_q[2] = addr_q[1];
      addr_q[1] = addr_q[0];
      addr_q[0] = int'(dut.u_video.cell_b);
      cell_q[0] = int'({dut.u_video.g_cell_ram[1].mem[addr_q[0]],
                        dut.u_video.g_cell_ram[0].mem[addr_q[0]]});
    end
  end : _picture

  // The sprites: every write in the vertical blank, so no frame shows half
  // of a move. A late one names where the CPU was when the blank began
  int          spr_late = 0;
  logic        vb_q = 1'b0;
  logic [31:0] pc_blank = '0;

  always @(posedge dut.clk_pix) begin : _spr_writes
    if (dut.rst_pix_n === 1'b1 && !stop) begin
      if (dut.u_sprites.vblank === 1'b1 && !vb_q) begin
        pc_blank = {dut.u_cpu.u_cpu.pc, 2'b00};
      end
      vb_q = (dut.u_sprites.vblank === 1'b1);
      if (playing && dut.spr_req === 1'b1 && dut.spr_we === 1'b1 && !vb_q) begin
        spr_late++;
        if (spr_late <= 3) begin
          $display("tb_lab_21: a sprite write on line %0d; at the blank the CPU was at %08x",
                   dut.pix_y, pc_blank);
        end
      end
    end
  end : _spr_writes

  // a frame as a PNG: the n-th from now on
  logic [3:0] png_en = '0;
  int         png_n  [4];
  localparam string PNG[4] = '{"title", "play", "sparks", "end"};

  for (genvar i = 0; i < 4; i++) begin : g_png
    video_png #(
        .NAME     ({"lab21-", PNG[i]}),
        .FRAMES   (1),
        .OVERSCAN (1'b0)
    ) u_png (
        .en     (png_en[i]),
        .clk    (dut.clk_pix),
        .de     (dut.u_video.de3),
        .hs     (dut.u_video.hs3),
        .vs     (dut.u_video.vs3),
        .rgb    (dut.u_video.rgb3),
        .frames (png_n[i])
    );
  end : g_png

  task automatic snap(input string what, input int n);
    int f = frame_q;
    if (SHORT) begin
      return;
    end
    wait (frame_q >= f + n);
    foreach (PNG[i]) begin
      if (PNG[i] == what) begin
        png_en[i] = 1'b1;
      end
    end
  endtask

  //--------------------------------------
  // The checks
  //--------------------------------------
  initial begin : tests
    int rc, best, best_d, bad, n, late, d, bfx[FX_N], score;
    string s;
    rc = ref_open("sections.txt", "", "lab21", LAG_L, LAG_R, int'(TRACE));
    check(rc == 0, "opl3_ref cannot start");
    play();
    stop = 1'b1;
    @(posedge dut.clk);
    rc = ref_close(1);
    check(ref_total_bad() == 0, $sformatf("Nuked-OPL3: %0d samples differ", ref_total_bad()));
    check(has(all, "tetris: Sound Blaster at 220; microSD: songs "), "the console: the card and the songs");

    // the music: seq_ref.py's writes in order, each in its ms. The keys that
    // a pause (a life lost) puts up are the sequencer's own: left out
    n    = 0;
    late = 0;
    foreach (got[i]) begin
      if (n < want.size() && got[i].r == want[n].r && got[i].d == want[n].d &&
          got[i].ms >= want[n].ms) begin
        d    = got[i].ms - want[n].ms;
        late = (d > late) ? d : late;
        n++;
      end
      else if (!(got[i].r >= 'hB0 && got[i].r <= 'hB8 && (got[i].d & 'h20) == 0)) begin
        check(0, $sformatf("the music: write %0d: %03x = %02x, the reference %03x = %02x", i,
                           got[i].r, got[i].d, want[n].r, want[n].d));
        break;
      end
    end
    check(n >= (SHORT ? 20 : 60), $sformatf("the music: %0d writes", n));
    check(late <= LATE_MS, $sformatf("the music: a write %0d ms late", late));
    $display("tb_lab_21: the music: %0d writes as the reference's, %0d key-ons, at most %0d ms late",
             n, keys_on_n(), late);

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
    $display("tb_lab_21: effects:%s; DMA %0d bytes, DAC %0d, %0d IRQs; FM down %0d times",
             s, n_dma, n_pop, n_irq, n_duck);
    check(dut.u_sb.underrun == 1'b0, "the DSP's FIFO ran empty (underrun)");
    if (!SHORT) begin
      check(n_duck > 0 && m_fm == 8'hDD, "the mixer: FM not down for the effects, or not back up");
      //--- the last game's score in the table and the flash: slot 128
      score = 0;
      for (int i = 0; i + 26 < all.len(); i++) begin
        if (all.substr(i, i + 25) == "game over: lives 0, score ") begin
          void'($sscanf(all.substr(i + 26, all.len() - 1), "%d", score));
        end
      end
      check(score > 90 && score < 400, $sformatf("the game: a score of %0d", score));
      check_scores("the end", '{50_000, 400, score, 90, 0});
      check(flash_get(HI_AT + 128 * 32) == 129 && flash_get(HI_AT + 128 * 32 + 12) == score,
            "the flash: the new record is not in its slot");
      check(flash_get(HI_AT + 127 * 32) == 128, "the flash: the record before is gone");
      check(u_flash.erases == 1 && u_flash.programs == 1 && u_flash.errors == 0 &&
                u_flash.bad_writes == 0,
            $sformatf("the flash: %0d erases, %0d programs, %0d errors", u_flash.erases,
                      u_flash.programs, u_flash.errors));
      check(pix_frames >= 5 && pix_spr > 10_000 && n_ghost > 40, "the picture: too little seen");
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

    $display("tb_lab_21: the picture: %0d frames, %0d pixels, %0d of sprites, %0d wrong; %0d ghost blocks",
             pix_frames, pix_n, pix_spr, pix_bad, n_ghost);
    $display("tb_lab_21: %0d sprite writes outside the vertical blank", spr_late);
    check(spr_late == 0, $sformatf("%0d sprite writes outside the vertical blank", spr_late));
    check(missed == 0, $sformatf("%0d frames missed", missed));
    // the game's time: each video frame's work, the frames missed, the card's waits
    $display("tb_lab_21: %0d frames in play, %0d missed; a frame's work %0d us mean, %0d max",
             n_vframes, missed, work_n ? int'(work_sum / work_n / 108) : 0, int'(work_max / 108));
    $display("tb_lab_21: the card: %0d accesses, the CPU waited %0d us in all, %0.2f us at most",
             io_n, int'(io_wait_sum / 108), real'(io_wait_max) / 108.0);
    $display("tb_lab_21: %0d OPL3 samples, %0d I2S frames, %0d at the pins", n_samples,
             n_frames, u_amp.left.size());
    check(io_wait_max <= 3 * 7 * 108 + 216, $sformatf("the card held the CPU %0d clocks", io_wait_max));
    $display("tb_lab_21: %0d errors", errors);
    $display("%s: tb_lab_21", errors == 0 ? "PASS" : "FAIL");
    $finish;
  end

  initial begin : watchdog
    #(30s);
    $display("ERROR: timeout");
    $display("FAIL: tb_lab_21");
    $finish;
  end

endmodule : tb_lab_21

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 21: TetriSaraj, the full game
// -----------------------------------------------------------------------------
