// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 19, part 10, bench: part 8's, on two clocks. The whole SoC, lab_19_10, runs the firmware
// (4.sw/examples/sb_player.c) from IMEM, with the microSD card (the files
// of make_sd.py), the SDRAM, the amplifier. Nuked-OPL3 is the golden model
// (opl3_ref.cpp, DPI-C), sb_player_ref.py the firmware's twin.
//
//   - the OPL3: every register write on the chip's bus goes into Nuked
//     too; at each sample of the chip, Nuked makes one: all four outputs,
//     every sample must match (LAG_L, LAG_R as in part 7)
//   - the firmware: its OPL3 writes during the song (between the marks at
//     port 80) are the reference's (TEST.MID.ref, TEST.VGM.ref), in order,
//     each at most LATE_US after its time
//   - the PCM: the bytes the DMA brings are FX.RAW's, in order, all of
//     them; the DAC takes one every 256 - TC us; two IRQs; the DSP's FIFO
//     never runs empty (its underrun flag)
//   - the crossing: the writes the CPU made are the writes the chip got, in
//     order. A frame at the pins lasts 576 clocks of clk_opl, each one:
//     49 715.9 Hz, and the I2S FIFO never runs empty
//   - the mix: at each sample of the OPL3, the bench's own CT1345 (the mixer
//     writes it sees at 224, 225, the speaker from the DSP's commands)
//     from the chip's A, B and FX.RAW's byte: the frame's word must be it,
//     and the pins (i2s_rx) must carry those words
//
// MIDI_MS > 0: stop that far into the song (JanusHDL): the checks so far.
// TRACE=1: lab19_10.csv, every sample of the chip and of Nuked (make_listen.py).
// WAVES=1: tb_lab_19_10.fst. The sound: lab19_10.wav (the left channel, the
// speaker's).
//==========================================================================

module tb_lab_19_10 #(
    parameter string IMEM     = "sb_player.hex",
    parameter string FILES    = "sd/files.lst",
    parameter string SD_DIR   = "sd",
    parameter int    MIDI_MS  = 0,
    parameter int    LAG_L    = 1,
    parameter int    LAG_R    = 0,
    parameter int    LATE_US  = 2000,
    parameter int    MEAS_MS  = 16,    // the clock's measurement: 1 for JanusHDL
    parameter bit    TRACE    = 1'b0,
    parameter bit    WAVES    = 1'b0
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
  logic        clk_opl = 1'b0;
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
  always #17.4603ns clk_opl = ~clk_opl;  // 28.63636 MHz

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

  lab_19_10 #(
      .KEY_SAMPLE_US (2),
      .MEAS_MS       (MEAS_MS),
      .VIDEO_OUT     (0)  // the LCD: the faster to simulate
  ) dut (
      .clk_27        (clk_27),
      .clk_opl       (clk_opl),
      .btn           (2'b00),
      .led_n         (led_n),
      .uart_rx       (1'b1),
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
      .FILE ("lab19_10.wav")
  ) u_wav (
      .bclk    (i2s_bclk),
      .lrclk   (i2s_lrck),
      .din     (i2s_din),
      .en      (pa_en),
      .samples (n_wav)
  );

  initial begin
    if (WAVES) begin
      $dumpfile("tb_lab_19_10.fst");
      $dumpvars(0, tb_lab_19_10);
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
  // The firmware, and the console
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

  string line = "", all = "";

  // the console: from the end of the reset on, with the line idle (until the
  // reset, the pin holds a random start value)
  initial begin
    wait (dut.srst_n === 1'b0);
    forever begin
      logic [7:0] c;
      wait ((dut.srst_n === 1'b1) && (uart_tx === 1'b1));
      @(negedge uart_tx);
      #(BIT * 0.5);
      if (uart_tx !== 1'b0) begin  // a false start: no byte, as a real UART
        $display("%t UART: start bit not 0, dropped", $realtime);
        continue;
      end
      #(BIT);
      for (int i = 0; i < 8; i++) begin
        c[i] = uart_tx;
        #(BIT);
      end
      all = {all, string'(c)};
      if (c == 8'h0a) begin
        $display("%t UART| %s", $realtime, line);
        line = "";
      end
      else if (c != 8'h0d) begin
        line = {line, string'(c)};
      end
    end
  end

  function automatic bit has(input string s, input string what);
    for (int i = 0; i + what.len() <= s.len(); i++) begin
      if (s.substr(i, i + what.len() - 1) == what) begin
        return 1'b1;
      end
    end
    return 1'b0;
  endfunction

  //--------------------------------------
  // The references: the writes, FX.RAW
  //--------------------------------------
  typedef struct {
    int us;
    int r;
    int d;
  } wr_t;

  wr_t        want_midi[$], want_vgm[$], got_midi[$], got_vgm[$];
  logic [9:0] cpu_wr[$], chip_wr[$];  // every OPL3 bus write: the CPU's, the chip's
  logic [7:0] fx[];
  int         fx_len;

  task automatic read_ref(input string file, ref wr_t q[$]);
    int fd, us, r, d;
    fd = $fopen(file, "r");
    if (fd == 0) begin
      $fatal(1, "tb_lab_19_10: cannot read %s", file);
    end
    while ($fscanf(fd, "%d %h %h", us, r, d) == 3) begin
      q.push_back('{us, r, d});
    end
    $fclose(fd);
  endtask

  initial begin
    int fd, b;
    read_ref({SD_DIR, "/TEST.MID.ref"}, want_midi);
    read_ref({SD_DIR, "/TEST.VGM.ref"}, want_vgm);
    fd     = $fopen({SD_DIR, "/FX.RAW.hex"}, "r");
    fx     = new[65536];
    fx_len = 0;
    while ($fscanf(fd, "%h", b) == 1) begin
      fx[fx_len++] = 8'(b);
    end
    $fclose(fd);
  end

  //--------------------------------------
  // The taps, on the SoC's clock. The chip's own are on clk_opl, below
  //--------------------------------------
  localparam logic [8:0] GAIN[8] = '{9'd1, 9'd18, 9'd29, 9'd45, 9'd72, 9'd102, 9'd161, 9'd256};

  int          section = 0;  // 0 init, 1 the MIDI song, 2 between, 3 the VGM, 4 after
  logic  [8:0] sel = '0;
  logic  [8:0] chip_sel = '0;
  logic        wr_q = 1'b1;
  bit          was_reset = 1'b0;
  longint      clocks = 0;
  int          t0_us = 0;  // the song's start (its mark at port 80)
  int          n_samples = 0;
  // the bench's CT1345 and DSP
  logic  [7:0] mix_idx = '0;
  logic  [7:0] m_voice = 8'h88, m_master = 8'h88, m_fm = 8'h88;
  bit          speaker = 1'b0;
  logic  [7:0] dsp_cmd = '0;
  int          dsp_need = 0;
  logic  [7:0] tc = '0;
  // the PCM
  int          n_dma = 0, n_pop = 0, n_irq_marks = 0;
  logic  [7:0] hold = 8'h80;
  longint      last_pop = -1;
  int          dma_wait = 0, dma_wait_max = 0;  // clocks, a DMA read on the bus
  // the frames
  int          exp_l[$], exp_r[$], word_l[$], word_r[$];
  int          n_frames = 0;
  bit          done = 1'b0;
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
    end
    else if (was_reset && !stop) begin
      //--- a frame's word: first, with the values before this edge
      if (dut.synth_tick === 1'b1) begin
        int pcm;
        pcm = speaker ? (int'(hold) - 128) * 256 : 0;
        exp_l.push_back(mix(dut.u_sb.u_fm.a, pcm, dut.synth_sample, m_fm, m_voice, m_master, 1'b0));
        exp_r.push_back(mix(dut.u_sb.u_fm.b, pcm, dut.synth_sample, m_fm, m_voice, m_master, 1'b1));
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
      //--- the DAC takes a byte
      if (dut.u_sb.u_dsp.pop === 1'b1) begin
        if (last_pop >= 0) begin
          check(clocks - last_pop == longint'(256 - int'(tc)) * 108, $sformatf(
                "the DAC: %0d clocks between two bytes, TC %0d wants %0d", clocks - last_pop,
                tc, (256 - int'(tc)) * 108));
        end
        last_pop = clocks;
        hold     = (n_pop < fx_len) ? fx[n_pop] : 8'h80;
        n_pop++;
      end
      //--- the DMA brings a byte
      if (dut.u_sb.u_dma.dack === 1'b1) begin
        check(n_dma < fx_len && dut.u_sb.u_dma.data == fx[n_dma], $sformatf(
              "DMA byte %0d: %02x, FX.RAW has %02x", n_dma, dut.u_sb.u_dma.data, fx[n_dma]));
        n_dma++;
      end
      // the DMA's read: how long it waits for the SDRAM
      if (dut.bus_dma.vld === 1'b1) begin
        dma_wait++;
        dma_wait_max = (dma_wait > dma_wait_max) ? dma_wait : dma_wait_max;
      end
      else begin
        dma_wait = 0;
      end
      //--- the CPU's OPL3 writes, as it makes them
      if (dut.u_sb.fm_wr === 1'b1) begin
        cpu_wr.push_back({dut.u_sb.fm_port, dut.u_sb.wdat});
        if (dut.u_sb.fm_port[0] == 1'b0) begin
          sel = {dut.u_sb.fm_port[1], dut.u_sb.wdat};
        end
        else if (section == 1) begin
          got_midi.push_back('{us - t0_us, int'(sel), int'(dut.u_sb.wdat)});
        end
        else if (section == 3) begin
          got_vgm.push_back('{us - t0_us, int'(sel), int'(dut.u_sb.wdat)});
        end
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
            8'h26: m_fm = d;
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
        else if (p == 16'h0080) begin
          $display("%t POST %02x", $realtime, d);
          case (d)
            8'h10: begin
              section = 1;
              t0_us   = us;
              ref_mark(1);
            end
            8'h11: begin
              section = 2;
              ref_mark(2);
            end
            8'h20: begin
              section = 3;
              t0_us   = us;
              ref_mark(3);
            end
            8'h21: begin
              section = 4;
              ref_mark(4);
            end
            8'h31: n_irq_marks++;
            8'hFF: done = 1'b1;
            default: begin
              if (d >= 8'hE0 && d != 8'hFF) begin
                check(0, $sformatf("the firmware failed: POST %02x", d));
                done = 1'b1;
              end
            end
          endcase
        end
      end
      if ((MIDI_MS > 0) && (section == 1) && (us - t0_us >= MIDI_MS * 1000)) begin
        stop = 1'b1;
      end
    end
  end : _taps

  // the chip's bus and its samples; the frames at the pins
  int   opl_n = 0, last_lr = -1, n_lr = 0, bad_lr = 0, n_dry = 0;
  logic lr_q = 1'b0;
  bit   opl_rst = 1'b0;  // reset seen: until then the flops hold noise

  always @(posedge clk_opl) begin : _opl_taps
    opl_n++;
    if (dut.opl_arst_n !== 1'b1) begin
      wr_q    = 1'b1;
      last_lr = -1;
      opl_rst = 1'b1;
    end
    else if (opl_rst && !stop) begin
      if ((dut.u_sb.u_fm.u_fm.wr_n === 1'b0) && (dut.u_sb.u_fm.u_fm.cs_n === 1'b0) &&
          (wr_q === 1'b1)) begin
        logic [1:0] p;
        logic [7:0] d;
        p = dut.u_sb.u_fm.u_fm.address;
        d = dut.u_sb.u_fm.u_fm.din;
        chip_wr.push_back({p, d});
        if (p[0] == 1'b0) begin
          chip_sel = {p[1], d};
        end
        else begin
          ref_write(int'(chip_sel), int'(d));
        end
      end
      wr_q = dut.u_sb.u_fm.u_fm.wr_n | dut.u_sb.u_fm.u_fm.cs_n;
      if ((dut.u_sb.u_fm.u_fm.opl_valid === 1'b1) && (dut.u_sb.u_fm.u_fm.ce === 1'b1)) begin
        ref_sample4(int'($signed(dut.u_sb.u_fm.u_fm.opl_a)),
                    int'($signed(dut.u_sb.u_fm.u_fm.opl_b)),
                    int'($signed(dut.u_sb.u_fm.u_fm.NC_opl_cd[15:0])),
                    int'($signed(dut.u_sb.u_fm.u_fm.NC_opl_cd[31:16])));
        n_samples++;
      end
      if (lr_q && (i2s_lrck === 1'b0)) begin
        if ((last_lr >= 0) && (opl_n - last_lr != 576)) begin
          bad_lr++;
        end
        last_lr = opl_n;
        n_lr++;
      end
      lr_q = (i2s_lrck === 1'b1);
      n_dry += int'(dut.u_i2s.u_i2s.underrun === 1'b1);
    end
  end : _opl_taps

  //--------------------------------------
  // The checks
  //--------------------------------------
  task automatic check_writes(input string name, ref wr_t got[$], ref wr_t want[$],
                              input bit whole);
    int n, late = 0;
    n = (got.size() < want.size()) ? got.size() : want.size();
    if (whole) begin
      check(got.size() == want.size(), $sformatf("%s: %0d OPL3 writes, the reference %0d", name,
                                                 got.size(), want.size()));
    end
    for (int i = 0; i < n; i++) begin
      if ((got[i].r != want[i].r) || (got[i].d != want[i].d)) begin
        check(0, $sformatf("%s: write %0d: %03x %02x, the reference %03x %02x", name, i,
                           got[i].r, got[i].d, want[i].r, want[i].d));
        break;
      end
      if ((got[i].us < want[i].us - 20) || (got[i].us > want[i].us + LATE_US)) begin
        check(0, $sformatf("%s: write %0d at %0d us, its time %0d us", name, i, got[i].us,
                           want[i].us));
        break;
      end
      if (got[i].us - want[i].us > late) begin
        late = got[i].us - want[i].us;
      end
    end
    $display("tb_lab_19_10: %s: %0d OPL3 writes as the reference, at most %0d us late", name, n,
             late);
  endtask

  initial begin : tests
    int rc, best, best_d, bad;
    rc = ref_open("sections.txt", "", "lab19_10", LAG_L, LAG_R, int'(TRACE));
    check(rc == 0, "opl3_ref cannot start");
    wait (done || stop);
    repeat (4 * 2176) @(posedge dut.clk);
    stop = 1'b1;
    @(posedge dut.clk);
    rc = ref_close(int'(MIDI_MS == 0));
    check(ref_total_bad() == 0, $sformatf("Nuked-OPL3: %0d samples differ", ref_total_bad()));
    // the firmware
    check(has(all, "DSP 3.2"), "the console: no \"DSP 3.2\"");
    check(has(all, "mixer master 99"), "the console: the mixer's master is not 99 after a reset");
    check_writes("TEST.MID", got_midi, want_midi, MIDI_MS == 0);
    if (MIDI_MS == 0) begin
      check_writes("TEST.VGM", got_vgm, want_vgm, 1'b1);
      check(n_dma == 2 * (fx_len / 2), $sformatf("DMA: %0d bytes, FX.RAW's two blocks %0d", n_dma,
                                                 2 * (fx_len / 2)));
      check(n_pop == n_dma, $sformatf("the DAC took %0d bytes of %0d", n_pop, n_dma));
      check(n_irq_marks == 1, "the effect's end (two IRQs) not seen");
    end
    // the crossing. The last few writes may still be on their way
    check(chip_wr.size() <= cpu_wr.size() && chip_wr.size() + 17 >= cpu_wr.size(), $sformatf(
          "the CPU made %0d OPL3 bus writes, the chip got %0d", cpu_wr.size(), chip_wr.size()));
    for (int i = 0; i < chip_wr.size() && i < cpu_wr.size(); i++) begin
      if (chip_wr[i] != cpu_wr[i]) begin
        check(0, $sformatf("OPL3 bus write %0d: the CPU's %03x, the chip got %03x", i, cpu_wr[i],
                           chip_wr[i]));
        break;
      end
    end
    check(bad_lr == 0, $sformatf("%0d frames at the pins not 576 clocks", bad_lr));
    check(n_dry == 0, $sformatf("the I2S FIFO ran empty %0d times", n_dry));
    check(dut.u_sb.underrun == 1'b0, "the DSP's FIFO ran empty (underrun)");
    // the frames: the words the bench's mixer wants, and at the pins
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
    // the pins: the words in order, from where PA_EN let them through
    best = -1;
    best_d = 0;
    begin
      automatic int first = 0;
      while ((first < word_l.size()) && (word_l[first] == -99999)) begin
        first++;
      end
      for (int d = -3; d <= 3; d++) begin
        bad = 0;
        for (int k = 8; (k < u_amp.left.size() - 2) && (first + k + d < word_l.size()); k++) begin
          if ((first + k + d < 0) || (int'(u_amp.left[k]) != word_l[first+k+d]) ||
              (int'(u_amp.right[k]) != word_r[first+k+d])) begin
            bad++;
          end
        end
        if ((best < 0) || (bad < best)) begin
          best   = bad;
          best_d = d;
        end
      end
      // the first frames that differ, at the best offset
      bad = 0;
      for (int k = 8; (k < u_amp.left.size() - 2) && (first + k + best_d < word_l.size()) &&
           (bad < 3); k++) begin
        if ((int'(u_amp.left[k]) != word_l[first+k+best_d]) ||
            (int'(u_amp.right[k]) != word_r[first+k+best_d])) begin
          $display("tb_lab_19_10: pins frame %0d: %0d %0d, the words %0d %0d", k, u_amp.left[k],
                   u_amp.right[k], word_l[first+k+best_d], word_r[first+k+best_d]);
          bad++;
        end
      end
    end
    check(best == 0, $sformatf("the pins: %0d frames not the words (offset %0d)", best, best_d));
    $display("tb_lab_19_10: %0d OPL3 samples, %0d frames, %0d at the pins; DMA %0d bytes, DAC %0d",
             n_samples, n_frames, u_amp.left.size(), n_dma, n_pop);
    $display("tb_lab_19_10: %0d OPL3 bus writes crossed; %0d frames of 576 clocks: %.1f Hz",
             chip_wr.size(), n_lr, 1.0e9 / (576.0 * 2.0 * 17.4603));
    $display("tb_lab_19_10: the DMA's longest read %0d clocks, underrun %0d", dma_wait_max,
             dut.u_sb.underrun);
    $display("tb_lab_19_10: %0d errors", errors);
    // a run that checks nothing fails too
    $display("%s: tb_lab_19_10", (errors == 0 && n_samples > 0 && n_frames > 0) ? "PASS" : "FAIL");
    $finish;
  end

  initial begin : watchdog
    #(3s);
    $display("ERROR: timeout");
    $display("FAIL: tb_lab_19_10");
    $finish;
  end

endmodule : tb_lab_19_10

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 19: Soundblaster
// -----------------------------------------------------------------------------
