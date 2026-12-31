# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# The RTL file lists, one place for run-lint.sh, run-format.sh, run-leq.sh
# and run-lintcrux.sh. Source this file, then use:
#
#   LINT_TOPS   what run-lint.sh elaborates (a LINT_TOPS from the
#               environment wins): a top module, optionally with
#               parameters, top@NAME=VALUE,NAME=VALUE, optionally with a
#               label for its file list, label:top (the HDMI labs: each top
#               module is "top"). eduBOS5 in each
#               configuration a user can build (2.rtl/2.eduBOS5/README.md):
#               2-state, 3-state, register file in block RAM, RV32M with
#               each multiplier, the counters, stores that wait, ASIC x0,
#               PLUS_IRQ (2- and 3-state);
#               and eduSOC_top, the SoC on the Tang Nano 20K: as built (HDMI,
#               microSD in SPI mode, I2C at 100 kHz, PLUS_RTOS), and with the
#               other choices (the RGB LCD, the SD bus, 400 kHz, no
#               PLUS_RTOS), and its top with on-chip
#               debug (eduSOC_fcapz_top, label edusoc_fcapz: its files), and with
#               FemtoRV in eduBOS5's place (label edusoc_femtorv: lab 8's
#               bonus, CPU=femtorv); the eight HDMI
#               labs (1.labs/02.HDMI123), each its top with the shared HDMI core;
#               the fake frame buffer lab (1.labs/03.fake-frame-buffer, ffb_lab3);
#               the GPIO blinkers and LED patterns labs
#               (1.labs/00.GPIO-LED-PushButton/LAB_<n>---*: gpio_lab0 to
#               gpio_lab3, top modules lab_0 to lab_3); the wall clock lab
#               (1.labs/04.wall-clock, clock_lab4; part 2 with
#               PIPE_CHECK=1); the UART lab
#               (1.labs/07.UART, uart_lab7, top module lab_7); the SPI lab
#               (1.labs/10.SPI_master, spi_lab10, top module lab_10); the I2C lab
#               (1.labs/11.I2C_master, i2c_lab11, top module lab_11); the SDRAM
#               lab (1.labs/12.SDRAM, sdram_lab12, top module lab_12); the solid
#               storage labs (1.labs/13.solid-storage: flash_lab13_1, top
#               module lab_13_1; sd_lab13_2, top module lab_13_2); the I2S
#               lab (1.labs/14.I2S_master, i2s_lab14, top module lab_14); the
#               soundbeeps lab (1.labs/15.soundbeeps, synth_lab15, top module
#               lab_15: the synth of 2.rtl/1.lib/audio, lab 14's I2S); the
#               soundmath-minus lab (1.labs/16.soundmath-minus, synth_lab16,
#               top module lab_16: the same, with the filter; its timing-closure
#               bonus, synth_lab16b, top module lab_16_bonus); the
#               soundmath-plus lab (1.labs/17.soundmath-plus, synth_lab17, top
#               module lab_17: the additive engine, lab 14's I2S); the
#               soundsprites lab (1.labs/18.soundsprites, synth_lab18, top
#               module lab_18: the wave table, lab 12's SDRAM, lab 14's I2S); the OPL3 lab,
#               parts 2 to 7 and 11 (1.labs/19.soundblaster/LAB_<n>---*, opl3_lab<n>,
#               top module lab_19_<n>; each its .gprj file list; part 1,
#               upstream as-is, is not linted: LAB_1 teaches its issues); part 8
#               (LAB_8---eduSOC, sb_lab8, top module lab_19_8: eduSOC with a
#               Sound Blaster Pro 2, part 11's OPL3 in it); part 10
#               (LAB_10---ExactClock, sb_lab10, top module lab_19_10: part 8
#               with the OPL3 and I2S on a clock of their own); the videosprites
#               lab, parts 1 to 3 (1.labs/20.videosprites/LAB_<n>---*, sprite_lab20_<n>:
#               lab 3's frame buffer, the sprite engine; top module top); part 4
#               (LAB_4---eduSOC, sprite_lab20_4, top module lab_20_4: eduSOC
#               with the sprites, their control registers); part 6
#               (LAB_6---CopperBlitter, sprite_lab20_6, top module lab_20_6:
#               part 4 with a Copper and a blitter, its own video_blit); the full
#               game (1.labs/21.TetriSaraj-Full, game_lab21, top module lab_21:
#               part 8's card, lab 20's sprites, the song sequencer); the ML lab's
#               step 3 (1.labs/22.soundmind/LAB_3---MacArray, mac_lab22_3, top
#               module lab_22_3: eduSOC with the MAC array, its registers); step 4
#               (LAB_4---MacInstruction, mac_lab22_4, top module lab_22_4: eduSOC
#               with the MAC as a custom-0 instruction, 2.rtl/1.lib/nn); step 6
#               (LAB_6---MacRing, mac_lab22_6, top module lab_22_6: step 3 with X
#               as a ring, step 3's array); step 7 (LAB_7---GumbelDraw,
#               mac_lab22_7, top module lab_22_7: step 3 with the draw in
#               the MAC's output stage); step 9 (LAB_9---Arranger,
#               arranger_lab22_9, top module lab_22_9: step 7 with 16
#               wave-table voices); bonus 3 (BONUS_3---RingCounters,
#               mac_lab22_b3, top module lab_22_b3: step 6 with a result
#               queue and its counters); the CPU123
#               labs 1 to 9 and 13 to 15 (1.labs/06.CPU123/LAB_<nn>---*, top
#               module cpu123_lab<n>; labs 1 to 6 each with its own ROM, labs
#               7 to 9 and 13 to 15 with their own core, memory and program,
#               prog_pkg, labs 13 to 15 also the shared UART transmitter; lab
#               1 with its Gowin IP Core Generator files, labs 2 to 9 each
#               with its package; labs 10 and 11 run riscv-tests on lab 9's
#               chip, lab 12 has no CPU, lab 16 is lab 15's chip)
#   CHIP_TOPS   the tops that are a chip (FPGA pins): the iob phase checks them
#   GOWIN_TOPS  the top modules that are Gowin designs: the ram phase maps
#               them to Gowin only (their I/O primitives are Gowin's)
#   INC_DIRS    the include directories, relative to the repository: the
#               firmware image that IMEM includes (6.build/sw_build);
#               fCAPZ's version and build-ID headers (2.rtl/1.lib/fpgacapZero);
#               the pieces ROM of the wall clock lab
#               (1.labs/04.wall-clock/1.gowin/src); the OPL3 tables and
#               test tune (1.labs/19.soundblaster/0.common,
#               2.rtl/1.lib/audio/opl3.CHILI). One -I each
#   top_rtl <2.rtl> <label or top>   the files of a top, in compile order;
#               the HDMI labs by their label (hdmi_lab<n>), lab 3 as ffb_lab3,
#               the GPIO labs as gpio_lab0 to gpio_lab3, the wall clock as
#               clock_lab4,
#               the UART lab as uart_lab7, the SPI lab as spi_lab10, the I2C
#               lab as i2c_lab11, the SDRAM lab as sdram_lab12, the solid storage labs as
#               flash_lab13_1 and sd_lab13_2; the I2S lab as i2s_lab14; the
#               soundbeeps lab as synth_lab15; the soundmath-minus lab as
#               synth_lab16, its bonus as synth_lab16b; the soundmath-plus lab as
#               synth_lab17; the OPL3 lab as opl3_lab2 to
#               opl3_lab7 and opl3_lab11, part 8 as sb_lab8, part 10 as sb_lab10; the videosprites lab, parts 1 and 2,
#               as sprite_lab20_1 to sprite_lab20_4 and sprite_lab20_6; the CPU123 labs
#               by their top module
#   top_rtl <2.rtl> <top>   the files of a top, in compile order; eduSOC_top
#               (eduSOC and its pins) also takes the PeakRDL CSR
#               (6.build/csr_build/generated-files); edusoc_fcapz:
#               eduSOC_fcapz_top, eduSOC_top's files with fCAPZ's and soc_fcapz;
#               edusoc_femtorv: eduSOC_top's files, FemtoRV
#               (2.rtl/1.lib/femtorv, third-party, unmodified) and
#               soc_cpu.FEMTORV.sv in soc_cpu.EDUBOS5.sv's place (CPU=femtorv)
#   fcapz_rtl <2.rtl>       fCAPZ's ELA and EIO for Gowin (2.rtl/1.lib/fpgacapZero,
#               third-party, unmodified: not in own_rtl); its RTL includes
#               fcapz_version.vh and fcapz_build_id.vh from its own folder
#   own_rtl <2.rtl>         our own RTL: what run-format.sh formats and the
#                           verible phase lints (eduBOS5, eduSOC and the
#                           1.lib blocks eduSOC uses; not the generated CSR)
#   lintcrux_rtl <2.rtl>    what LintCrux lints (eduBOS5.lintcrux): eduBOS5
#   LINTCRUX_GOWIN_PRIMS    the Gowin primitives of lintcrux_rtl: none (a stub
#               no file instantiates would be a second top)
#   LINTCRUX_LAB_TOPS  the lab tops LintCrux lints, as in LINT_TOPS
#               (label:top): each in a project of its own, which
#               run-lintcrux.sh writes from top_rtl (the labs share module
#               names: top, ROM, edubos5_pkg)
#   top_cst <repo> <top>    the pin constraints of a lab top, as its Gowin
#               project has them, for LintCrux's constraints engine: the HDMI
#               labs, labs 3 and 20 and the wall clock the HDMI core's
#               hdmi_tang_nano_20k.cst; the others their own pinout.cst
#   XILINX_PRIMS, GOWIN_PRIMS  the vendor primitives the RTL instantiates,
#               black boxes for every tool (gen_xilinx_bb.py,
#               gen_gowin_bb.py); GOWIN_FAMILY their Yosys library. GW_JTAG
#               (eduSOC_fcapz_top) is not in it: gen_gowin_bb.py has its ports
#   RAM_FAMILIES  the FPGA families whose memory mapping the ram phase
#               checks (synth_<family>): AMD 7-series, Gowin GW2A, GateMate
#   top_sdc <repo> <top>    the timing constraints of a top as its Gowin
#               build gets them, for the checkrtl phase (rule sdc): eduSOC_top
#               eduSOC.sdc and its video output's (6.build/Makefile filelist;
#               VIDEO_OUT=0 the LCD), eduSOC_fcapz_top also eduSOC.fcapz.sdc; the
#               HDMI labs and labs 3 and 20 the HDMI core's hdmi.sdc (their .gprj);
#               lab_3 (GPIO) its own timing.sdc; clock_lab4 its own timing.sdc
#               (two PLLs); lab_7 (UART), lab_10 (SPI), lab_11 (I2C), lab_12
#               (SDRAM), lab_13_1 and lab_13_2 (solid storage), lab_14 (I2S),
#               lab_15 (soundbeeps), lab_16 (soundmath-minus), lab_17
#               (soundmath-plus), lab_18 (soundsprites) their own
#               timing.sdc; lab_19_8 and lab_19_10 eduSOC's (HDMI) and their own, lab_21 as lab_19_8; lab_22_3 and lab_22_4 eduSOC's (HDMI); the CPU123 labs (cpu123_lab<n>) each its own
#               timing.sdc
#               eduBOS5 alone none
#   top_sdc_cat <repo> <top>  top_sdc's files as one text, the paths as the
#               build names them: eduSOC_top and eduSOC_fcapz_top hold eduSOC in
#               u_soc, the labs that copy eduSOC have its blocks at the top

LINT_TOPS=${LINT_TOPS:-"edubos5
  edubos5@PLUS_3STG=1
  edubos5@PLUS_3STG=1,USE_BRAMRF=1
  edubos5@PLUS_HW_MUL=1,PLUS_COUNTERS=1
  edubos5@PLUS_3STG=1,PLUS_HW_MUL=1,PLUS_COUNTERS=1
  edubos5@PLUS_HW_MUL=1,USE_MUL17=1
  edubos5@TARGET_IS_ASIC=1
  edubos5@PLUS_IRQ=1,PLUS_COUNTERS=1
  edubos5@PLUS_3STG=1,PLUS_IRQ=1,PLUS_HW_MUL=1,USE_MUL17=1
  edubos5@PLUS_CFU=1,PLUS_IRQ=1
  edubos5@PLUS_3STG=1,PLUS_RVC=1,PLUS_IRQ=1,PLUS_HW_MUL=1,PLUS_COUNTERS=1
  eduSOC_top
  eduSOC_top@VIDEO_OUT=0,SD_BUS=1,I2C_KHZ=400,PLUS_RTOS=0
  edusoc_fcapz:eduSOC_fcapz_top
  edusoc_femtorv:eduSOC_top
  hdmi_lab0:top hdmi_lab1:top hdmi_lab2:top hdmi_lab3:top
  hdmi_lab4:top hdmi_lab5:top hdmi_lab6:top hdmi_lab7:top
  ffb_lab3:top
  gpio_lab0:lab_0 gpio_lab1:lab_1 gpio_lab2:lab_2
  gpio_lab3:lab_3
  clock_lab4:top clock_lab4:top@PIPE_CHECK=1
  uart_lab7:lab_7
  spi_lab10:lab_10
  i2c_lab11:lab_11
  sdram_lab12:lab_12
  flash_lab13_1:lab_13_1
  sd_lab13_2:lab_13_2
  i2s_lab14:lab_14
  synth_lab15:lab_15
  synth_lab16:lab_16 synth_lab16b:lab_16_bonus
  synth_lab17:lab_17
  synth_lab18:lab_18
  opl3_lab2:lab_19_2 opl3_lab3:lab_19_3 opl3_lab4:lab_19_4 opl3_lab5:lab_19_5
  opl3_lab6:lab_19_6 opl3_lab7:lab_19_7 opl3_lab11:lab_19_11 sb_lab8:lab_19_8 sb_lab10:lab_19_10 mod_lab18:lab_18_3 fx_lab18:lab_18_4 tricks_lab18:lab_18_5
  sprite_lab20_1:top sprite_lab20_2:top sprite_lab20_3:top sprite_lab20_4:lab_20_4 sprite_lab20_6:lab_20_6
  game_lab21:lab_21
  mac_lab22_3:lab_22_3 mac_lab22_4:lab_22_4 mac_lab22_6:lab_22_6
  mac_lab22_7:lab_22_7 arranger_lab22_9:lab_22_9 mac_lab22_b3:lab_22_b3
  cpu123_lab1 cpu123_lab2 cpu123_lab3 cpu123_lab4 cpu123_lab5
  cpu123_lab6 cpu123_lab7 cpu123_lab8 cpu123_lab9 cpu123_lab13
  cpu123_lab14 cpu123_lab15"}
HDMI_LABS="hdmi_lab0:top hdmi_lab1:top hdmi_lab2:top hdmi_lab3:top
  hdmi_lab4:top hdmi_lab5:top hdmi_lab6:top hdmi_lab7:top"
CHIP_TOPS="eduSOC_top edusoc_fcapz:eduSOC_fcapz_top edusoc_femtorv:eduSOC_top $HDMI_LABS ffb_lab3:top sprite_lab20_1:top sprite_lab20_2:top sprite_lab20_3:top sprite_lab20_4:lab_20_4 sprite_lab20_6:lab_20_6 game_lab21:lab_21 mac_lab22_3:lab_22_3 mac_lab22_4:lab_22_4 mac_lab22_6:lab_22_6 mac_lab22_7:lab_22_7 arranger_lab22_9:lab_22_9 mac_lab22_b3:lab_22_b3 gpio_lab0:lab_0
  gpio_lab1:lab_1 gpio_lab2:lab_2 gpio_lab3:lab_3 clock_lab4:top uart_lab7:lab_7 spi_lab10:lab_10 i2c_lab11:lab_11 sdram_lab12:lab_12 flash_lab13_1:lab_13_1 sd_lab13_2:lab_13_2 i2s_lab14:lab_14 synth_lab15:lab_15 synth_lab16:lab_16 synth_lab16b:lab_16_bonus synth_lab17:lab_17 synth_lab18:lab_18 opl3_lab2:lab_19_2 opl3_lab3:lab_19_3 opl3_lab4:lab_19_4 opl3_lab5:lab_19_5 opl3_lab6:lab_19_6 opl3_lab7:lab_19_7 opl3_lab11:lab_19_11 sb_lab8:lab_19_8 sb_lab10:lab_19_10 mod_lab18:lab_18_3 fx_lab18:lab_18_4 tricks_lab18:lab_18_5 cpu123_lab1 cpu123_lab2 cpu123_lab3 cpu123_lab4
  cpu123_lab5 cpu123_lab6 cpu123_lab7 cpu123_lab8 cpu123_lab9 cpu123_lab13 cpu123_lab14
  cpu123_lab15"
GOWIN_TOPS="eduSOC_top eduSOC_fcapz_top top lab_0 lab_1 lab_2 lab_3 lab_7 lab_10 lab_11 lab_12 lab_13_1 lab_13_2 lab_14 lab_15 lab_16 lab_16_bonus lab_17 lab_18 lab_18_3 lab_18_4 lab_18_5 lab_19_2 lab_19_3 lab_19_4 lab_19_5 lab_19_6 lab_19_7 lab_19_8 lab_19_10 lab_19_11 lab_20_4 lab_20_6 lab_21 lab_22_3 lab_22_4 lab_22_6 lab_22_7 lab_22_9 lab_22_b3 cpu123_lab1 cpu123_lab2 cpu123_lab3 cpu123_lab4
  cpu123_lab5 cpu123_lab6 cpu123_lab7 cpu123_lab8 cpu123_lab9 cpu123_lab13 cpu123_lab14
  cpu123_lab15"
INC_DIRS="6.build/sw_build 2.rtl/1.lib/fpgacapZero 1.labs/04.wall-clock/1.gowin/src
  1.labs/19.soundblaster/0.common 2.rtl/1.lib/audio/opl3.CHILI"

XILINX_PRIMS=""
GOWIN_PRIMS="rPLL CLKDIV IOBUF OBUF ODDR OSER10 ELVDS_OBUF TLVDS_OBUF GW_JTAG"
GOWIN_FAMILY=gw2a
LINTCRUX_GOWIN_PRIMS=""
LINTCRUX_LAB_TOPS="$HDMI_LABS ffb_lab3:top sprite_lab20_1:top sprite_lab20_2:top sprite_lab20_3:top gpio_lab0:lab_0 gpio_lab1:lab_1 gpio_lab2:lab_2
  gpio_lab3:lab_3 clock_lab4:top uart_lab7:lab_7 spi_lab10:lab_10 i2c_lab11:lab_11 sdram_lab12:lab_12 flash_lab13_1:lab_13_1 sd_lab13_2:lab_13_2 i2s_lab14:lab_14 synth_lab15:lab_15 synth_lab16:lab_16 synth_lab16b:lab_16_bonus synth_lab17:lab_17 synth_lab18:lab_18 fx_lab18:lab_18_4 tricks_lab18:lab_18_5 cpu123_lab1 cpu123_lab2 cpu123_lab3 cpu123_lab4
  cpu123_lab5 cpu123_lab6 cpu123_lab7 cpu123_lab8 cpu123_lab9 cpu123_lab13 cpu123_lab14
  cpu123_lab15"
RAM_FAMILIES="xilinx gowin gatemate"

edubos5_rtl() {
  local e=$1/2.eduBOS5
  echo "$e/edubos5_pkg.sv $e/edubos5_rf.sv $e/edubos5_alu.sv $e/edubos5.sv"
}

# the CSR generated by PeakRDL (6.build/MakefileCSR), next to 2.rtl
csr_pkg_rtl() { echo "$1/../6.build/csr_build/generated-files/csr_pkg.sv"; }
csr_rtl() { echo "$1/../6.build/csr_build/generated-files/csr.sv"; }

# eduSOC, ours: packages and interfaces first
edusoc_own_pkg_rtl() {
  echo "$1/3.eduSOC/soc_pkg.sv $(hdmi_pkg_rtl "$1") $1/1.lib/video/video_pkg.sv"
}
# the video glyphs, generated by 6.build/font.INIT.py: not in own_rtl
font_pkg_rtl() { echo "$1/../6.build/sw_build/font_pkg.sv"; }
edusoc_pkg_rtl() { echo "$(edusoc_own_pkg_rtl "$1") $(font_pkg_rtl "$1")"; }

# the HDMI core (1.lib/video/hdmi), for the HDMI labs and eduSOC's video
hdmi_core() { echo "$1/1.lib/video/hdmi"; }
hdmi_pkg_rtl() { echo "$(hdmi_core "$1")/hdmi_pkg.sv"; }
hdmi_core_rtl() {
  local c
  c=$(hdmi_core "$1")
  echo "$c/GOWIN/fpga_hdmi_pll.sv $c/GOWIN/fpga_oser10.sv $c/GOWIN/fpga_olvds.sv" \
       "$c/hdmi_tmds_enc.sv"
}
# an HDMI lab: the core, its back end, the lab's top (labs 0, 1: the test pattern)
hdmi_lab_rtl() {
  local c lab
  c=$(hdmi_core "$1")
  lab=$(ls -d "$1/../1.labs/02.HDMI123/LAB_$2---"*)
  echo "$(hdmi_pkg_rtl "$1") $(hdmi_core_rtl "$1") $c/hdmi_backend.sv" \
       "$([ "$2" -le 1 ] && echo "$c/hdmi_test_pattern.sv") $lab/1.gowin/src/top.sv"
}
# lab 3, the fake frame buffer: the HDMI core, its back end, the frame
# buffer IP (0.ffb-core), the line-drawing FSM and the lab's top
ffb_core() { echo "$1/../1.labs/03.fake-frame-buffer/0.ffb-core"; }
ffb_lab_rtl() {
  local c f g
  c=$(hdmi_core "$1")
  f=$(ffb_core "$1")
  g=$1/../1.labs/03.fake-frame-buffer/1.gowin/src
  echo "$(hdmi_pkg_rtl "$1") $(hdmi_core_rtl "$1") $c/hdmi_backend.sv" \
       "$f/ffb_pkg.sv $f/fake_frame_buffer.sv $g/line_fsm.sv $g/top.sv"
}
# the GPIO lab's part 3, LED patterns and buttons: the PLL and the debouncer
# from 1.lib, the lab's package, blocks and top
gpio_lab() { echo "$1/../1.labs/00.GPIO-LED-PushButton/LAB_3---PatternsAndButtons"; }
gpio_lab_own_rtl() {
  local g
  g=$(gpio_lab "$1")/1.gowin/src
  echo "$g/lab_3_pkg.sv $g/button_press.sv $g/led_patterns.sv $g/lab_3.sv"
}
# GPIO labs 0 to 2, the blinkers: one file each. gpio_lab_n_dir <repo> <n>
gpio_lab_n_dir() { ls -d "$1"/1.labs/00.GPIO-LED-PushButton/LAB_"$2"---*/1.gowin; }
gpio_lab_n() { echo "$(gpio_lab_n_dir "$1/.." "$2")/src/lab_$2.sv"; }
gpio_lab_rtl() {
  echo "$1/1.lib/0.vendor/GOWIN/fpga_pll.sv $1/1.lib/debounce.sv $(gpio_lab_own_rtl "$1")"
}
# lab 4, the wall clock: the RTC (1.lib, and the packages it needs) on the
# system clock with its reader and sec_to_hms; on the pixel clock the HDMI
# core, the frame buffer IP (lab 3) and the painter; GPIO lab 3's buttons
clock_lab() { echo "$1/../1.labs/04.wall-clock"; }
clock_lab_own_rtl() {
  local s
  s=$(clock_lab "$1")/1.gowin/src
  echo "$s/clock_pkg.sv $s/clock_reader.sv $s/sec_to_hms.sv $s/hms_sync.sv $s/clock_painter.sv" \
       "$s/top.sv"
}
clock_lab_rtl() {
  local c f s
  c=$(hdmi_core "$1")
  f=$(ffb_core "$1")
  s=$(clock_lab "$1")/1.gowin/src
  echo "$(hdmi_pkg_rtl "$1") $1/3.eduSOC/soc_pkg.sv $(csr_pkg_rtl "$1") $f/ffb_pkg.sv" \
       "$s/clock_pkg.sv $(hdmi_core_rtl "$1") $c/hdmi_backend.sv" \
       "$1/1.lib/0.vendor/GOWIN/fpga_pll.sv $1/1.lib/debounce.sv" \
       "$(gpio_lab "$1")/1.gowin/src/button_press.sv $1/1.lib/rtc.sv $f/fake_frame_buffer.sv" \
       "$s/clock_reader.sv $s/sec_to_hms.sv $s/hms_sync.sv $s/clock_painter.sv $s/top.sv"
}
# lab 7, UART: an echo with no CPU; the PLL and the debouncer from 1.lib,
# GPIO lab 3's buttons, the lab's package, blocks and top
uart_lab() { echo "$1/../1.labs/07.UART"; }
uart_lab_own_rtl() {
  local s
  s=$(uart_lab "$1")/1.gowin/src
  echo "$s/lab_7_pkg.sv $s/uart_rx.sv $s/uart_fifo.sv $s/uart_tx.sv $s/uart_stream.sv $s/lab_7.sv"
}
uart_lab_rtl() {
  local s
  s=$(uart_lab "$1")/1.gowin/src
  echo "$s/lab_7_pkg.sv $1/1.lib/0.vendor/GOWIN/fpga_pll.sv $1/1.lib/debounce.sv" \
       "$(gpio_lab "$1")/1.gowin/src/button_press.sv" \
       "$s/uart_rx.sv $s/uart_fifo.sv $s/uart_tx.sv $s/uart_stream.sv $s/lab_7.sv"
}
# lab 10, SPI master: eduSOC's spi_master and lab 7's UART transmitter, with
# no CPU; the PLL and the debouncer from 1.lib, GPIO lab 3's buttons
spi_lab() { echo "$1/../1.labs/10.SPI_master"; }
spi_lab_own_rtl() {
  local s
  s=$(spi_lab "$1")/1.gowin/src
  echo "$s/lab_10_pkg.sv $s/flash_reader.sv $s/line_printer.sv $s/lab_10.sv"
}
spi_lab_rtl() {
  local s
  s=$(spi_lab "$1")/1.gowin/src
  echo "$s/lab_10_pkg.sv $1/1.lib/0.vendor/GOWIN/fpga_pll.sv $1/1.lib/debounce.sv" \
       "$(gpio_lab "$1")/1.gowin/src/button_press.sv $1/1.lib/spi/spi_master.sv" \
       "$(uart_lab "$1")/1.gowin/src/uart_tx.sv" \
       "$s/flash_reader.sv $s/line_printer.sv $s/lab_10.sv"
}
# lab 11, I2C master: eduSOC's i2c_engine (without its CSR, i2c_master) and
# lab 7's UART transmitter, with no CPU; the PLL, the I/O buffer and the
# debouncer from 1.lib, GPIO lab 3's buttons
i2c_lab() { echo "$1/../1.labs/11.I2C_master"; }
i2c_lab_own_rtl() {
  local s
  s=$(i2c_lab "$1")/1.gowin/src
  echo "$s/lab_11_pkg.sv $s/edid_reader.sv $s/edid_printer.sv $s/lab_11.sv"
}
i2c_lab_rtl() {
  local s
  s=$(i2c_lab "$1")/1.gowin/src
  echo "$s/lab_11_pkg.sv $1/1.lib/i2c/i2c_pkg.sv $1/1.lib/0.vendor/GOWIN/fpga_pll.sv" \
       "$1/1.lib/0.vendor/GOWIN/fpga_iobuf.sv $1/1.lib/debounce.sv" \
       "$(gpio_lab "$1")/1.gowin/src/button_press.sv $1/1.lib/i2c/i2c_engine.sv" \
       "$(uart_lab "$1")/1.gowin/src/uart_tx.sv" \
       "$s/edid_reader.sv $s/edid_printer.sv $s/lab_11.sv"
}
# lab 12, SDRAM: eduSOC's sdram_ctrl and lab 7's UART transmitter, with no
# CPU; the PLL, the I/O buffer and the debouncer from 1.lib, GPIO lab 3's
# buttons
sdram_lab() { echo "$1/../1.labs/12.SDRAM"; }
sdram_lab_own_rtl() {
  local s
  s=$(sdram_lab "$1")/1.gowin/src
  echo "$s/lab_12_pkg.sv $s/sdram_tester.sv $s/sdram_printer.sv $s/lab_12.sv"
}
sdram_lab_rtl() {
  local l=$1/1.lib s
  s=$(sdram_lab "$1")/1.gowin/src
  echo "$s/lab_12_pkg.sv $l/sdram/sdram_pkg.sv $l/sdram/sdram_if.sv" \
       "$l/0.vendor/GOWIN/fpga_pll.sv $l/0.vendor/GOWIN/fpga_iobuf.sv $l/debounce.sv" \
       "$(gpio_lab "$1")/1.gowin/src/button_press.sv $l/sdram/sdram_ctrl.sv" \
       "$(uart_lab "$1")/1.gowin/src/uart_tx.sv" \
       "$s/sdram_tester.sv $s/sdram_printer.sv $s/lab_12.sv"
}
# lab 13, solid storage (1.labs/13.solid-storage), with no CPU: part 1 the
# SPI flash (eduSOC's spi_master), part 2 the microSD card in SPI mode
# (eduSOC's sd_spi); both with lab 7's UART transmitter and the shared
# text_printer (0.common); the PLL and the debouncer from 1.lib, GPIO lab 3's
# buttons
storage_lab() { echo "$1/../1.labs/13.solid-storage"; }
flash_lab_dir() { echo "$(storage_lab "$1")/LAB_1---SPI-flash/1.gowin"; }
sd_lab_dir() { echo "$(storage_lab "$1")/LAB_2---microSD/1.gowin"; }
flash_lab_own_rtl() {
  local s
  s=$(flash_lab_dir "$1")/src
  echo "$s/lab_13_1_pkg.sv $(storage_lab "$1")/0.common/text_printer.sv" \
       "$s/flash_store.sv $s/lab_13_1.sv"
}
flash_lab_rtl() {
  local s
  s=$(flash_lab_dir "$1")/src
  echo "$s/lab_13_1_pkg.sv $1/1.lib/0.vendor/GOWIN/fpga_pll.sv $1/1.lib/debounce.sv" \
       "$(gpio_lab "$1")/1.gowin/src/button_press.sv $1/1.lib/spi/spi_master.sv" \
       "$(uart_lab "$1")/1.gowin/src/uart_tx.sv" \
       "$(storage_lab "$1")/0.common/text_printer.sv $s/flash_store.sv $s/lab_13_1.sv"
}
sd_lab_own_rtl() {
  local s
  s=$(sd_lab_dir "$1")/src
  echo "$s/lab_13_2_pkg.sv $s/sd_reader.sv $s/lab_13_2.sv"
}
sd_lab_rtl() {
  local l=$1/1.lib s
  s=$(sd_lab_dir "$1")/src
  echo "$s/lab_13_2_pkg.sv $l/sd/sd_pkg.sv $l/0.vendor/GOWIN/fpga_pll.sv $l/debounce.sv" \
       "$(gpio_lab "$1")/1.gowin/src/button_press.sv $l/spi/spi_master.sv $l/sd/sd_spi.sv" \
       "$(uart_lab "$1")/1.gowin/src/uart_tx.sv" \
       "$(storage_lab "$1")/0.common/text_printer.sv $s/sd_reader.sv $s/lab_13_2.sv"
}
# lab 14, I2S master: its i2s_master and tone_source, with no CPU; the PLL and
# the debouncer from 1.lib, GPIO lab 3's buttons
i2s_lab() { echo "$1/../1.labs/14.I2S_master"; }
i2s_lab_own_rtl() {
  local s
  s=$(i2s_lab "$1")/1.gowin/src
  echo "$s/lab_14_pkg.sv $s/i2s_master.sv $s/tone_source.sv $s/lab_14.sv"
}
i2s_lab_rtl() {
  local s
  s=$(i2s_lab "$1")/1.gowin/src
  echo "$s/lab_14_pkg.sv $1/1.lib/0.vendor/GOWIN/fpga_pll.sv $1/1.lib/debounce.sv" \
       "$(gpio_lab "$1")/1.gowin/src/button_press.sv" \
       "$s/i2s_master.sv $s/tone_source.sv $s/lab_14.sv"
}
# lab 15, soundbeeps: the synth of 1.lib (as eduSOC's), lab 14's I2S master
# and package, its tune player; the PLL, the debouncer, GPIO lab 3's buttons
synth_lab() { echo "$1/../1.labs/15.soundbeeps"; }
synth_rtl() {
  local y=$1/1.lib/audio
  echo "$y/synth_pkg.sv $y/sine_rom.sv $y/cordic_sine.sv $y/cordic_sine_rolled.sv $y/cordic_sine_serial.sv $y/cordic_rotate.sv $y/synth_filter.sv $y/synth_voices.sv $y/synth_additive.sv"
}
synth_lab_own_rtl() {
  local s
  s=$(synth_lab "$1")/1.gowin/src
  echo "$s/lab_15_pkg.sv $s/tune_player.sv $s/lab_15.sv"
}
synth_lab_rtl() {
  local s i
  s=$(synth_lab "$1")/1.gowin/src
  i=$(i2s_lab "$1")/1.gowin/src
  echo "$(synth_rtl "$1") $i/lab_14_pkg.sv $s/lab_15_pkg.sv" \
       "$1/1.lib/0.vendor/GOWIN/fpga_pll.sv $1/1.lib/debounce.sv" \
       "$(gpio_lab "$1")/1.gowin/src/button_press.sv" \
       "$i/i2s_master.sv $s/tune_player.sv $s/lab_15.sv"
}
# lab 16, soundmath-minus: lab 15's synth with its filter, lab 14's I2S; its
# player; the PLL, the debouncer, GPIO lab 3's buttons
synth16_lab() { echo "$1/../1.labs/16.soundmath-minus"; }
synth16_lab_own_rtl() {
  local s
  s=$(synth16_lab "$1")/1.gowin/src
  echo "$s/lab_16_pkg.sv $s/sid_player.sv $s/lab_16.sv $s/lab_16_bonus.sv"
}
synth16_lab_rtl() {
  local s i
  s=$(synth16_lab "$1")/1.gowin/src
  i=$(i2s_lab "$1")/1.gowin/src
  echo "$(synth_rtl "$1") $i/lab_14_pkg.sv $s/lab_16_pkg.sv" \
       "$1/1.lib/0.vendor/GOWIN/fpga_pll.sv $1/1.lib/debounce.sv" \
       "$(gpio_lab "$1")/1.gowin/src/button_press.sv" \
       "$i/i2s_master.sv $s/sid_player.sv $s/lab_16.sv"
}
# lab 16's bonus: lab 16 with the envelope pipelined (ENV_PIPE)
synth16b_lab_rtl() {
  echo "$(synth16_lab_rtl "$1") $(synth16_lab "$1")/1.gowin/src/lab_16_bonus.sv"
}
# lab 17, soundmath-plus: the additive engine (synth_rtl), lab 14's I2S; its
# player; the PLL, the debouncer, GPIO lab 3's buttons
synth17_lab() { echo "$1/../1.labs/17.soundmath-plus"; }
synth17_lab_own_rtl() {
  local s
  s=$(synth17_lab "$1")/1.gowin/src
  echo "$s/lab_17_pkg.sv $s/drawbar_player.sv $s/lab_17.sv"
}
synth17_lab_rtl() {
  local s i
  s=$(synth17_lab "$1")/1.gowin/src
  i=$(i2s_lab "$1")/1.gowin/src
  echo "$(synth_rtl "$1") $i/lab_14_pkg.sv $s/lab_17_pkg.sv" \
       "$1/1.lib/0.vendor/GOWIN/fpga_pll.sv $1/1.lib/debounce.sv" \
       "$(gpio_lab "$1")/1.gowin/src/button_press.sv" \
       "$i/i2s_master.sv $s/drawbar_player.sv $s/lab_17.sv"
}
# lab 18, soundsprites: the wave table, its memories (block RAM, lab 12's
# SDRAM controller), lab 14's I2S; its player; the PLL, the debouncer, GPIO
# lab 3's buttons
synth18_lab() { echo "$1/../1.labs/18.soundsprites"; }
synth18_lab_own_rtl() {
  local s
  s=$(synth18_lab "$1")/1.gowin/src
  echo "$1/1.lib/audio/wavetable_pkg.sv $1/1.lib/audio/synth_wavetable.sv $s/sounds_pkg.sv" \
       "$s/lab_18_pkg.sv $s/wave_rom.sv $s/wave_mem.sv $s/wave_player.sv $s/lab_18.sv"
}
synth18_lab_rtl() {
  local l=$1/1.lib s i
  s=$(synth18_lab "$1")/1.gowin/src
  i=$(i2s_lab "$1")/1.gowin/src
  echo "$l/audio/synth_pkg.sv $l/audio/wavetable_pkg.sv $s/sounds_pkg.sv" \
       "$l/sdram/sdram_pkg.sv $l/sdram/sdram_if.sv $i/lab_14_pkg.sv $s/lab_18_pkg.sv" \
       "$l/0.vendor/GOWIN/fpga_pll.sv $l/0.vendor/GOWIN/fpga_iobuf.sv $l/debounce.sv" \
       "$(gpio_lab "$1")/1.gowin/src/button_press.sv $l/sdram/sdram_ctrl.sv" \
       "$l/audio/synth_wavetable.sv $i/i2s_master.sv $s/wave_rom.sv $s/wave_mem.sv" \
       "$s/wave_player.sv $s/lab_18.sv"
}
# the small OPL3 (2.rtl/1.lib/audio/opl3.CHILI, from lab 19): ours, without
# its copy of opl3_fpga's package
opl3_chili_own_rtl() {
  local c n
  c=$1/1.lib/audio/opl3.CHILI
  for n in regs_pkg host_if regs timers; do echo "$c/opl3_$n.sv"; done
  for n in pkg sdp regs op mix; do echo "$c/opl3s_$n.sv"; done
  echo "$c/opl3.sv"
}
# lab 19, OPL3, part <n>: its folder; its files, as its Gowin project lists
# them (upstream opl3_fpga, our blocks, lab 14's I2S master); ours alone
opl3_lab_root() { echo "$1/../1.labs/19.soundblaster"; }
opl3_lab() { ls -d "$(opl3_lab_root "$1")/LAB_$2---"*; }
opl3_lab_rtl() {
  local r d
  r=$(opl3_lab_root "$1")
  d=$(opl3_lab "$1" "$2")
  grep -o 'path="[^"]*\.s\?v"' "$d/1.gowin/lab_19_$2.gprj" | sed -E 's/^path="//; s/"$//' |
    sed -E "s|^\.\./\.\./\.\./\.\./2\.rtl/|$1/|; t; s|^\.\./\.\./\.\./|$1/../1.labs/|; t
            s|^\.\./\.\./|$r/|; t; s|^|$d/1.gowin/|" |
    tr '\n' ' '
}
opl3_lab_own_rtl() {
  local c n
  c=$(opl3_lab_root "$1")/0.common
  echo "$c/opl3_pll.sv $c/vgm_player.sv"
  for n in strobes phase wave env rhythm operator op_regs mix; do
    echo "$c/opl3/opl3_$n.sv"
  done
  echo "$c/opl3/opl3.sv"
  opl3_chili_own_rtl "$1"
  for n in 2 3 4 5 6 7 11; do echo "$(opl3_lab "$1" $n)/1.gowin/src/lab_19_$n.sv"; done
}
# lab 19, part 8: the OPL3, the small chip (2.rtl/1.lib/audio/opl3.CHILI, with
# its copy of opl3_fpga's package, in part 11's order); the card
# (2.rtl/1.lib/audio/sb) and the lab's top; all of it, with eduSOC's blocks
opl3_chip_rtl() {
  local c=$1/1.lib/audio/opl3.CHILI
  echo "$c/opl3_pkg.sv $c/opl3_regs_pkg.sv $c/opl3s_pkg.sv $c/opl3s_sdp.sv $c/opl3_host_if.sv"
  echo "$c/opl3_regs.sv $c/opl3_timers.sv $c/opl3s_regs.sv $c/opl3s_op.sv $c/opl3s_mix.sv"
  echo "$c/opl3.sv"
}
sb_lab_own_rtl() {
  local s b
  s=$(opl3_lab "$1" 8)/1.gowin/src
  b=$1/1.lib/audio/sb
  echo "$b/sb_fm.sv $b/sb_mixer.sv $b/sb_dsp.sv $b/isa_dma.sv $b/sb_card.sv $s/io_split.sv" \
       "$s/sdram_arb.sv $s/lab_19_8.sv"
}
sb_lab_rtl() {
  echo "$(edusoc_pkg_rtl "$1") $(csr_pkg_rtl "$1") $(edubos5_rtl "$1")" \
       "$(edusoc_rtl "$1")" "$(csr_rtl "$1")" \
       "$(opl3_chip_rtl "$1" | tr '\n' ' ')" "$(sb_lab_own_rtl "$1")"
}
# lab 19, part 10: part 8 with the OPL3 and the I2S pins on clk_opl. Its own
# files; with part 8's blocks and lab 14's I2S master; all of it, with
# eduSOC's blocks but i2s_audio
# lab 18, part <n> with a chip of its own (4, 5): its files, as its Gowin
# project lists them; ours alone
synth18_part() { ls -d "$(synth18_lab "$1")/LAB_$2---"*; }
synth18_part_rtl() {
  local d
  d=$(synth18_part "$1" "$2")
  grep -o 'path="[^"]*\.sv"' "$d/1.gowin/lab_18_$2.gprj" | sed -E 's/^path="//; s/"$//' |
    sed -E "s|^\.\./\.\./\.\./\.\./2\.rtl/|$1/|; t; s|^\.\./\.\./\.\./|$1/../1.labs/|; t
            s|^\.\./\.\./|$(synth18_lab "$1")/|; t; s|^|$d/1.gowin/|" |
    tr '\n' ' '
}
synth18_part_own_rtl() {
  ls "$1"/1.lib/audio/fx/*.sv "$(synth18_part "$1" 4)"/1.gowin/src/*.sv \
    "$(synth18_part "$1" 5)"/1.gowin/src/*.sv
}
# lab 18, part 3: eduSOC with the wave table (the library's wave_synth,
# 8 voices), for the MOD player. eduSOC's RTL without its synthesizer,
# lab 19 part 8's split and arbiter
mod_lab_own_rtl() {
  local s
  s=$(ls -d "$1"/../1.labs/18.soundsprites/LAB_3---*)/1.gowin/src
  echo "$1/1.lib/audio/wave_synth.sv $s/lab_18_3.sv"
}
mod_lab_rtl() {
  local s l
  l=$(ls -d "$1"/../1.labs/18.soundsprites/LAB_3---*)/1.gowin/src
  s=$(opl3_lab "$1" 8)/1.gowin/src
  echo "$(edusoc_pkg_rtl "$1") $(csr_pkg_rtl "$1") $(edubos5_rtl "$1")" \
       "$(edusoc_rtl "$1" | sed -E 's@ [^ ]*/audio/(synth|cordic|sine)[^ ]*\.sv@@g')" \
       "$(csr_rtl "$1") $1/1.lib/audio/wavetable_pkg.sv $1/1.lib/audio/synth_wavetable.sv" \
       "$l/generated/wave_csr_pkg.sv $l/generated/wave_csr.sv" \
       "$s/io_split.sv $s/sdram_arb.sv $(mod_lab_own_rtl "$1")"
}
sb10_lab_own_rtl() {
  local s
  s=$(opl3_lab "$1" 10)/1.gowin/src
  echo "$s/async_fifo.sv $s/opl_clk_mon.sv $s/sb_fm_cdc.sv $s/i2s_exact.sv $s/sb_card.sv" \
       "$s/lab_19_10.sv"
}
sb10_lab_rtl() {
  local s i b
  s=$(opl3_lab "$1" 8)/1.gowin/src
  b=$1/1.lib/audio/sb
  i=$(i2s_lab "$1")/1.gowin/src
  echo "$(edusoc_pkg_rtl "$1") $(csr_pkg_rtl "$1") $(edubos5_rtl "$1")" \
       "$(edusoc_rtl "$1" | sed 's| [^ ]*/i2s_audio\.sv||')" \
       "$(csr_rtl "$1") $(opl3_chip_rtl "$1" | tr '\n' ' ')" \
       "$i/lab_14_pkg.sv $i/i2s_master.sv" \
       "$b/sb_fm.sv $b/sb_mixer.sv $b/sb_dsp.sv $b/isa_dma.sv $s/io_split.sv $s/sdram_arb.sv" \
       "$(sb10_lab_own_rtl "$1")"
}
# lab 20, part <n> (1 one sprite, 2 a line buffer and 32 sprites, 3 stretch,
# mirror, animation): the HDMI core, lab 3's frame buffer and its line FSM,
# the sprite engine, its writer (bounce_fsm, swarm_fsm, show_fsm), part 2's
# line_buffer (part 3 shares it) and the lab's top
sprite_lab_own_rtl() {
  local s f w=""
  s=$(ls -d "$1"/../1.labs/20.videosprites/LAB_"$2"---*)/1.gowin/src
  if [ "$2" -ge 2 ]; then
    w=" $(ls -d "$1"/../1.labs/20.videosprites/LAB_2---*)/1.gowin/src/line_buffer.sv"
  fi
  for f in bounce_fsm swarm_fsm show_fsm; do
    if [ -f "$s/$f.sv" ]; then w="$w $s/$f.sv"; fi
  done
  echo "$s/spr_pkg.sv$w $s/sprite_engine.sv $s/top.sv"
}
sprite_lab_rtl() {
  local c f g
  c=$(hdmi_core "$1")
  f=$(ffb_core "$1")
  g=$1/../1.labs/03.fake-frame-buffer/1.gowin/src
  echo "$(hdmi_pkg_rtl "$1") $(hdmi_core_rtl "$1") $c/hdmi_backend.sv" \
       "$f/ffb_pkg.sv $f/fake_frame_buffer.sv $g/line_fsm.sv $(sprite_lab_own_rtl "$1" "$2")"
}
# lab 20, part 4: eduSOC with the sprites (the engine, its control
# registers, the bridge to the pixel clock), lab 19 part 8's io_split
sprite_soc_lab_own_rtl() {
  local s
  s=$(ls -d "$1"/../1.labs/20.videosprites/LAB_4---*)/1.gowin/src
  echo "$s/spr_pkg.sv $s/line_buffer.sv $s/sprite_engine.sv $s/spr_soc.sv $s/spr_bridge.sv" \
       "$s/lab_20_4.sv"
}
sprite_soc_lab_rtl() {
  local g s
  g=$(ls -d "$1"/../1.labs/20.videosprites/LAB_4---*)/1.gowin/src/generated
  s=$(opl3_lab "$1" 8)/1.gowin/src
  echo "$(edusoc_pkg_rtl "$1") $(csr_pkg_rtl "$1") $(edubos5_rtl "$1")" \
       "$(edusoc_rtl "$1")" "$(csr_rtl "$1")" \
       "$g/spr_csr_pkg.sv $g/spr_csr.sv $s/io_split.sv $(sprite_soc_lab_own_rtl "$1")"
}
# lab 20, part 6: part 4's chip with a Copper and a blitter (part 4's engine
# and bridge); its video_blit for eduSOC's video.sv, the glyph RAM's second
# port shared with the blitter
sprite_cb_lab_own_rtl() {
  local s
  s=$(ls -d "$1"/../1.labs/20.videosprites/LAB_6---*)/1.gowin/src
  echo "$s/cb_pkg.sv $s/copper.sv $s/blitter.sv $s/spr_soc.sv $s/video_blit.sv $s/lab_20_6.sv"
}
sprite_cb_lab_rtl() {
  local g p s
  g=$(ls -d "$1"/../1.labs/20.videosprites/LAB_6---*)/1.gowin/src/generated
  p=$(ls -d "$1"/../1.labs/20.videosprites/LAB_4---*)/1.gowin/src
  s=$(opl3_lab "$1" 8)/1.gowin/src
  echo "$(edusoc_pkg_rtl "$1") $(csr_pkg_rtl "$1") $(edubos5_rtl "$1")" \
       "$(edusoc_rtl "$1" | sed 's| [^ ]*/video\.sv||')" "$(csr_rtl "$1")" \
       "$g/spr6_csr_pkg.sv $g/spr6_csr.sv $s/io_split.sv $p/spr_pkg.sv $p/line_buffer.sv" \
       "$p/sprite_engine.sv $p/spr_bridge.sv $(sprite_cb_lab_own_rtl "$1")"
}
# lab 21, the full game: eduSOC with lab 19 part 8's card, lab 20's sprite
# engine, and its own blocks
game_lab_own_rtl() {
  local s
  s=$1/../1.labs/21.TetriSaraj-Full/1.gowin/src
  echo "$s/page_split.sv $s/song_seq.sv $s/opl_share.sv $s/spr_bridge.sv $s/lab_21.sv"
}
game_lab_rtl() {
  local g s v b
  g=$1/../1.labs/21.TetriSaraj-Full/1.gowin/src/generated
  s=$(opl3_lab "$1" 8)/1.gowin/src
  b=$1/1.lib/audio/sb
  v=$(ls -d "$1"/../1.labs/20.videosprites/LAB_2---*)/1.gowin/src
  echo "$(edusoc_pkg_rtl "$1") $(csr_pkg_rtl "$1") $(edubos5_rtl "$1")" \
       "$(edusoc_rtl "$1")" "$(csr_rtl "$1")" \
       "$(opl3_chip_rtl "$1" | tr '\n' ' ')" \
       "$b/sb_fm.sv $b/sb_mixer.sv $b/sb_dsp.sv $b/isa_dma.sv $b/sb_card.sv $s/sdram_arb.sv" \
       "$v/spr_pkg.sv $v/line_buffer.sv $v/sprite_engine.sv" \
       "$g/song_csr_pkg.sv $g/song_csr.sv $(game_lab_own_rtl "$1")"
}
# the NN cores (2.rtl/1.lib/nn): the MAC lanes, the array and its package;
# all of them, for own_rtl
nn_mac_rtl() {
  local n=$1/1.lib/nn
  echo "$n/mac_pkg.sv $n/mac_dot.sv $n/mac_array.sv"
}
nn_rtl() {
  local n=$1/1.lib/nn
  echo "$(nn_mac_rtl "$1") $n/gumbel_pkg.sv $n/mac_draw.sv $n/mac_queue.sv $n/mac_cfu.sv"
}
# lab 22, step 3: eduSOC with the MAC array (the library's lanes and array,
# its registers), lab 19 part 8's io_split
mac_lab_own_rtl() {
  local s
  s=$1/../1.labs/22.soundmind/LAB_3---MacArray/1.gowin/src
  echo "$s/mac_soc.sv $s/lab_22_3.sv"
}
mac_lab_rtl() {
  local g s
  g=$1/../1.labs/22.soundmind/LAB_3---MacArray/1.gowin/src/generated
  s=$(opl3_lab "$1" 8)/1.gowin/src
  echo "$(edusoc_pkg_rtl "$1") $(csr_pkg_rtl "$1") $(edubos5_rtl "$1")" \
       "$(edusoc_rtl "$1")" "$(csr_rtl "$1")" \
       "$g/mac_csr_pkg.sv $g/mac_csr.sv $s/io_split.sv $(nn_mac_rtl "$1") $(mac_lab_own_rtl "$1")"
}
# lab 22, step 4: eduSOC with the MAC as an instruction (the library's
# mac_dot and mac_cfu)
mac_cfu_lab_own_rtl() {
  local s
  s=$1/../1.labs/22.soundmind/LAB_4---MacInstruction/1.gowin/src
  echo "$s/lab_22_4.sv"
}
mac_cfu_lab_rtl() {
  local n=$1/1.lib/nn
  echo "$(edusoc_pkg_rtl "$1") $(csr_pkg_rtl "$1") $(edubos5_rtl "$1")" \
       "$(edusoc_rtl "$1")" "$(csr_rtl "$1")" \
       "$n/mac_pkg.sv $n/mac_dot.sv $n/mac_cfu.sv $(mac_cfu_lab_own_rtl "$1")"
}
# lab 22, step 6: step 3 with X as a ring (the library's array, its own
# registers)
mac_ring_lab_own_rtl() {
  local s
  s=$1/../1.labs/22.soundmind/LAB_6---MacRing/1.gowin/src
  echo "$s/mac6_soc.sv $s/lab_22_6.sv"
}
mac_ring_lab_rtl() {
  local g s
  g=$1/../1.labs/22.soundmind/LAB_6---MacRing/1.gowin/src/generated
  s=$(opl3_lab "$1" 8)/1.gowin/src
  echo "$(edusoc_pkg_rtl "$1") $(csr_pkg_rtl "$1") $(edubos5_rtl "$1")" \
       "$(edusoc_rtl "$1")" "$(csr_rtl "$1")" \
       "$g/mac6_csr_pkg.sv $g/mac6_csr.sv $s/io_split.sv" \
       "$(nn_mac_rtl "$1") $(mac_ring_lab_own_rtl "$1")"
}
# lab 22, step 7: step 3 with the draw (the library's array, draw and
# noise table from gumbel.py; its own registers)
mac_draw_lab_own_rtl() {
  local s
  s=$1/../1.labs/22.soundmind/LAB_7---GumbelDraw/1.gowin/src
  echo "$s/mac7_soc.sv $s/lab_22_7.sv"
}
# lab 22, step 9: step 7's chip with lab 18 part 3's wave table, 16 voices,
# in place of the synthesizer (the library's wave_synth; its registers
# from wave.rdl, VOICES=16)
arranger_lab_own_rtl() {
  local s
  s=$1/../1.labs/22.soundmind/LAB_9---Arranger/1.gowin/src
  echo "$1/1.lib/audio/wave_synth.sv $s/lab_22_9.sv"
}
arranger_lab_rtl() {
  local a g n=$1/1.lib/nn s
  a=$1/../1.labs/22.soundmind/LAB_9---Arranger/1.gowin/src
  g=$1/../1.labs/22.soundmind/LAB_7---GumbelDraw/1.gowin/src
  s=$(opl3_lab "$1" 8)/1.gowin/src
  echo "$(edusoc_pkg_rtl "$1") $(csr_pkg_rtl "$1") $(edubos5_rtl "$1")" \
       "$(edusoc_rtl "$1" | sed -E 's@ [^ ]*/audio/(synth|cordic|sine)[^ ]*\.sv@@g')" \
       "$(csr_rtl "$1") $1/1.lib/audio/wavetable_pkg.sv $1/1.lib/audio/synth_wavetable.sv" \
       "$g/generated/mac7_csr_pkg.sv $g/generated/mac7_csr.sv $s/io_split.sv $s/sdram_arb.sv" \
       "$(nn_mac_rtl "$1")" \
       "$n/gumbel_pkg.sv $n/mac_draw.sv $g/mac7_soc.sv $a/generated/wave_csr_pkg.sv" \
       "$a/generated/wave_csr.sv $(arranger_lab_own_rtl "$1")"
}
# lab 22, bonus 3: step 6 with a result queue (the library's array and
# queue, its own registers)
mac_queue_lab_own_rtl() {
  local s
  s=$1/../1.labs/22.soundmind/BONUS_3---RingCounters/1.gowin/src
  echo "$s/macq_soc.sv $s/lab_22_b3.sv"
}
mac_queue_lab_rtl() {
  local g s
  g=$1/../1.labs/22.soundmind/BONUS_3---RingCounters/1.gowin/src/generated
  s=$(opl3_lab "$1" 8)/1.gowin/src
  echo "$(edusoc_pkg_rtl "$1") $(csr_pkg_rtl "$1") $(edubos5_rtl "$1")" \
       "$(edusoc_rtl "$1")" "$(csr_rtl "$1")" \
       "$g/macq_csr_pkg.sv $g/macq_csr.sv $s/io_split.sv" \
       "$(nn_mac_rtl "$1") $1/1.lib/nn/mac_queue.sv $(mac_queue_lab_own_rtl "$1")"
}
mac_draw_lab_rtl() {
  local g n=$1/1.lib/nn s
  g=$1/../1.labs/22.soundmind/LAB_7---GumbelDraw/1.gowin/src/generated
  s=$(opl3_lab "$1" 8)/1.gowin/src
  echo "$(edusoc_pkg_rtl "$1") $(csr_pkg_rtl "$1") $(edubos5_rtl "$1")" \
       "$(edusoc_rtl "$1")" "$(csr_rtl "$1")" \
       "$g/mac7_csr_pkg.sv $g/mac7_csr.sv $s/io_split.sv" \
       "$(nn_mac_rtl "$1") $n/gumbel_pkg.sv $n/mac_draw.sv $(mac_draw_lab_own_rtl "$1")"
}
edusoc_rtl() {
  local l=$1/1.lib s=$1/3.eduSOC
  echo "$l/sdram/sdram_pkg.sv $s/soc_if.sv $l/sdram/sdram_if.sv" \
       "$l/0.vendor/GOWIN/fpga_pll.sv $l/0.vendor/GOWIN/fpga_iobuf.sv" \
       "$l/fifo/sync_fifo_ram.sv $l/debounce.sv $l/rtc.sv $l/uart.sv" \
       "$l/0.vendor/GOWIN/fpga_oddr.sv $(hdmi_core_rtl "$1")" \
       "$l/sdram/sdram_ctrl.sv $l/sdram/soc_sdram.sv" \
       "$l/i2c/i2c_pkg.sv $l/i2c/i2c_engine.sv $l/i2c/i2c_master.sv $l/spi/spi_master.sv" \
       "$l/sd/sd_pkg.sv $l/sd/sd_spi.sv $l/sd/sd_bus.sv $l/sd/sd_card.sv" \
       "$l/ws2812.sv $l/audio/i2s_audio.sv $(synth_rtl "$1") $l/audio/synth_audio.sv" \
       "$l/hspi.sv $l/video/lcd/lcd_800x480_rgb565.sv $l/video/video.sv" \
       "$s/clk_rst_gen.sv $1/2.eduBOS5/imem.sv $s/soc_cpu.EDUBOS5.sv $s/soc_ram.sv $s/soc_fabric.sv" \
       "$s/soc_csr.sv $s/gpio.sv $s/gamepad_port.sv $s/mtimer.sv"
}

# fCAPZ (fpgacapZero), the ELA with its EIO on one Gowin JTAG chain
# (fcapz_ela_gowin): the files its GW1NR-9 example builds for it
fcapz_rtl() {
  local f=$1/1.lib/fpgacapZero
  echo "$f/dff_sync.v $f/dff_reg_sync.v $f/reset_sync.v $f/jtag_tap_gowin.v" \
       "$f/jtag_reg_iface_gowin.v $f/fcapz_regbus_mux.v $f/trig_compare.v $f/dpram.v" \
       "$f/fcapz_ela.v $f/fcapz_eio.v $f/fcapz_ela_gowin.v"
}

# the CPU123 labs (1.labs/06.CPU123), lab <n>: its folder; its package,
# ROM and top (labs 1 to 6), or package, program (prog_pkg), core, memory
# and top (labs 7 to 9), each lab its own; labs 2 and up use fpga_pll at
# 54 MHz; lab 1 has its own Gowin IP (gowin_*/, Gowin's
# generated Verilog: not in own_rtl)
cpu123_lab() {
  local n
  case $2 in
    1) n="LAB_01---MemoryPreloadedPatterns" ;;
    2) n="LAB_02---InstructionDecoder" ;;
    3) n="LAB_03---RegBank&Pipeline" ;;
    4) n="LAB_04---ALU" ;;
    5) n="LAB_05---JUMP&BRANCH" ;;
    6) n="LAB_06---LUI&AUIPC&TimingAnalysis" ;;
    7) n="LAB_07---SOC&Memory" ;;
    8) n="LAB_08---LOAD&STOREunaligned" ;;
    9) n="LAB_09---SizeOptimization&Compiling" ;;
    13) n="LAB_13---CSRs&Traps" ;;
    14) n="LAB_14---Interrupts" ;;
    15) n="LAB_15---Timer" ;;
  esac
  echo "$1/../1.labs/06.CPU123/$n"
}
cpu123_lab_own_rtl() {
  local s
  s=$(cpu123_lab "$1" "$2")/1.gowin/src
  case $2 in
    [2-6]) echo "$s/edubos5_pkg.sv $s/ROM.sv $s/cpu123_lab$2.sv" ;;
    *) echo "$s/edubos5_pkg.sv $s/prog_pkg.sv $s/cpu123_core.sv $s/cpu123_mem.sv" \
            "$s/cpu123_lab$2.sv" ;;
  esac
}

top_rtl() {
  case $2 in
    edubos5) edubos5_rtl "$1" ;;
    eduSOC_top)
      echo "$(edusoc_pkg_rtl "$1") $(csr_pkg_rtl "$1") $(edubos5_rtl "$1")" \
           "$(edusoc_rtl "$1") $(csr_rtl "$1") $1/3.eduSOC/eduSOC.sv $1/3.eduSOC/eduSOC_top.sv" ;;
    edusoc_fcapz)  # eduSOC_fcapz_top
      echo "$(edusoc_pkg_rtl "$1") $(csr_pkg_rtl "$1") $(edubos5_rtl "$1")" \
           "$(edusoc_rtl "$1") $(csr_rtl "$1") $1/1.lib/0.vendor/GOWIN/fpga_clkdiv.sv" \
           "$(fcapz_rtl "$1") $1/3.eduSOC/soc_fcapz.sv $1/3.eduSOC/eduSOC.sv" \
           "$1/3.eduSOC/eduSOC_fcapz_top.sv" ;;
    edusoc_femtorv)  # eduBOS5's package stays: soc_cpu's ports use its CFU types
      top_rtl "$1" eduSOC_top | sed "s| [^ ]*/edubos5_rf\.sv||; s| [^ ]*/edubos5_alu\.sv||; s| [^ ]*/edubos5\.sv||" |
        sed "s| [^ ]*/soc_cpu\.EDUBOS5\.sv | $1/1.lib/femtorv/femtorv32_electron.v $1/3.eduSOC/soc_cpu.FEMTORV.sv |" ;;
    hdmi_lab[0-7]) hdmi_lab_rtl "$1" "${2#hdmi_lab}" ;;
    ffb_lab3) ffb_lab_rtl "$1" ;;
    gpio_lab[0-2]) gpio_lab_n "$1" "${2#gpio_lab}" ;;
    gpio_lab3) gpio_lab_rtl "$1" ;;
    clock_lab4) clock_lab_rtl "$1" ;;
    uart_lab7) uart_lab_rtl "$1" ;;
    spi_lab10) spi_lab_rtl "$1" ;;
    i2c_lab11) i2c_lab_rtl "$1" ;;
    sdram_lab12) sdram_lab_rtl "$1" ;;
    flash_lab13_1) flash_lab_rtl "$1" ;;
    sd_lab13_2) sd_lab_rtl "$1" ;;
    i2s_lab14) i2s_lab_rtl "$1" ;;
    synth_lab15) synth_lab_rtl "$1" ;;
    synth_lab16) synth16_lab_rtl "$1" ;;
    synth_lab16b) synth16b_lab_rtl "$1" ;;
    synth_lab17) synth17_lab_rtl "$1" ;;
    synth_lab18) synth18_lab_rtl "$1" ;;
    opl3_lab[2-7] | opl3_lab11) opl3_lab_rtl "$1" "${2#opl3_lab}" ;;
    sb_lab8) sb_lab_rtl "$1" ;;
    sb_lab10) sb10_lab_rtl "$1" ;;
    mod_lab18) mod_lab_rtl "$1" ;;
    fx_lab18) synth18_part_rtl "$1" 4 ;;
    tricks_lab18) synth18_part_rtl "$1" 5 ;;
    sprite_lab20_[1-3]) sprite_lab_rtl "$1" "${2#sprite_lab20_}" ;;
    sprite_lab20_4) sprite_soc_lab_rtl "$1" ;;
    sprite_lab20_6) sprite_cb_lab_rtl "$1" ;;
    game_lab21) game_lab_rtl "$1" ;;
    mac_lab22_3) mac_lab_rtl "$1" ;;
    mac_lab22_4) mac_cfu_lab_rtl "$1" ;;
    mac_lab22_6) mac_ring_lab_rtl "$1" ;;
    mac_lab22_7) mac_draw_lab_rtl "$1" ;;
    arranger_lab22_9) arranger_lab_rtl "$1" ;;
    mac_lab22_b3) mac_queue_lab_rtl "$1" ;;
    cpu123_lab1)
      local l1
      l1=$(cpu123_lab "$1" 1)/1.gowin/src
      echo "$l1/gowin_rpll/gowin_rpll.v $l1/gowin_clkdiv/gowin_clkdiv.v $l1/ROM.sv" \
           "$l1/cpu123_lab1.sv" ;;
    cpu123_lab[2-9])
      echo "$1/1.lib/0.vendor/GOWIN/fpga_pll.sv" \
           "$(cpu123_lab_own_rtl "$1" "${2#cpu123_lab}")" ;;
    cpu123_lab1[3-5])
      echo "$1/1.lib/0.vendor/GOWIN/fpga_pll.sv" \
           "$1/../1.labs/06.CPU123/0.common/cpu123_uart_tx.sv" \
           "$(cpu123_lab_own_rtl "$1" "${2#cpu123_lab}")" ;;
    *) echo "top_rtl: no file list for top $2 (sources.sh)" >&2; return 1 ;;
  esac
}

own_rtl() {
  local c n
  c=$(hdmi_core "$1")
  {
    echo "$(edubos5_rtl "$1") $(edusoc_own_pkg_rtl "$1") $(edusoc_rtl "$1")"
    echo "$1/1.lib/0.vendor/GOWIN/fpga_clkdiv.sv $1/3.eduSOC/soc_cpu.FEMTORV.sv"
    echo "$1/3.eduSOC/eduSOC.sv $1/3.eduSOC/eduSOC_top.sv $1/3.eduSOC/soc_fcapz.sv $1/3.eduSOC/eduSOC_fcapz_top.sv"
    echo "$c/hdmi_backend.sv $c/hdmi_test_pattern.sv"
    for n in 0 1 2 3 4 5 6 7; do ls -d "$1"/../1.labs/02.HDMI123/LAB_$n---*/1.gowin/src/top.sv; done
    ffb_lab_rtl "$1"
    for n in 0 1 2; do gpio_lab_n "$1" $n; done
    gpio_lab_own_rtl "$1"
    clock_lab_own_rtl "$1"
    uart_lab_own_rtl "$1"
    spi_lab_own_rtl "$1"
    i2c_lab_own_rtl "$1"
    sdram_lab_own_rtl "$1"
    flash_lab_own_rtl "$1"
    sd_lab_own_rtl "$1"
    i2s_lab_own_rtl "$1"
    synth_lab_own_rtl "$1"
    synth16_lab_own_rtl "$1"
    synth17_lab_own_rtl "$1"
    synth18_lab_own_rtl "$1"
    opl3_lab_own_rtl "$1"
    sb_lab_own_rtl "$1"
    sb10_lab_own_rtl "$1"
    game_lab_own_rtl "$1"
    nn_rtl "$1"
    mac_lab_own_rtl "$1"
    mac_cfu_lab_own_rtl "$1"
    mac_ring_lab_own_rtl "$1"
    mac_draw_lab_own_rtl "$1"
    arranger_lab_own_rtl "$1"
    mod_lab_own_rtl "$1"
    synth18_part_own_rtl "$1"
    for n in 1 2 3; do sprite_lab_own_rtl "$1" $n; done
    sprite_soc_lab_own_rtl "$1"
    sprite_cb_lab_own_rtl "$1"
    echo "$1/../1.labs/06.CPU123/0.common/cpu123_uart_tx.sv"
    echo "$(cpu123_lab "$1" 1)/1.gowin/src/ROM.sv $(cpu123_lab "$1" 1)/1.gowin/src/cpu123_lab1.sv"
    for n in 2 3 4 5 6 7 8 9 13 14 15; do cpu123_lab_own_rtl "$1" $n; done
  } | tr -s ' ' '\n' | awk 'NF && !seen[$0]++'
}

top_sdc() {
  local b=$1/6.build m=${2%%@*} p=","
  [[ $2 == *@* ]] && p=",${2#*@},"  # its parameters, ",NAME=VALUE,"
  case $m in  # by its label first: the wall clock is a "top" with two PLLs
    clock_lab4:*) echo "$(clock_lab "$1/2.rtl")/1.gowin/constraints/timing.sdc"; return ;;
  esac
  case ${m##*:} in
    eduSOC_top | eduSOC_fcapz_top)
      echo "$b/eduSOC.sdc"
      case $p in
        *,VIDEO_OUT=0,*) echo "$b/eduSOC.video_lcd.sdc" ;;
        *) echo "$b/eduSOC.video_hdmi.sdc" ;;
      esac
      [ "${m##*:}" = eduSOC_top ] || echo "$b/eduSOC.fcapz.sdc" ;;
    top) echo "$1/2.rtl/1.lib/video/hdmi/constraints/hdmi.sdc" ;;
    lab_[0-2]) echo "$(gpio_lab_n_dir "$1" "${m##*lab_}")/constraints/timing.sdc" ;;
    lab_3) echo "$(gpio_lab "$1/2.rtl")/1.gowin/constraints/timing.sdc" ;;
    lab_7) echo "$(uart_lab "$1/2.rtl")/1.gowin/constraints/timing.sdc" ;;
    lab_10) echo "$(spi_lab "$1/2.rtl")/1.gowin/constraints/timing.sdc" ;;
    lab_11) echo "$(i2c_lab "$1/2.rtl")/1.gowin/constraints/timing.sdc" ;;
    lab_12) echo "$(sdram_lab "$1/2.rtl")/1.gowin/constraints/timing.sdc" ;;
    lab_13_1) echo "$(flash_lab_dir "$1/2.rtl")/constraints/timing.sdc" ;;
    lab_13_2) echo "$(sd_lab_dir "$1/2.rtl")/constraints/timing.sdc" ;;
    lab_14) echo "$(i2s_lab "$1/2.rtl")/1.gowin/constraints/timing.sdc" ;;
    lab_15) echo "$(synth_lab "$1/2.rtl")/1.gowin/constraints/timing.sdc" ;;
    lab_16) echo "$(synth16_lab "$1/2.rtl")/1.gowin/constraints/timing.sdc" ;;
    lab_16_bonus) echo "$(synth16_lab "$1/2.rtl")/1.gowin/constraints/timing_bonus.sdc" ;;
    lab_17) echo "$(synth17_lab "$1/2.rtl")/1.gowin/constraints/timing.sdc" ;;
    lab_18) echo "$(synth18_lab "$1/2.rtl")/1.gowin/constraints/timing.sdc" ;;
    lab_18_4 | lab_18_5) echo "$(synth18_part "$1/2.rtl" "${2##*_}")/1.gowin/constraints/timing.sdc" ;;
    lab_19_[2-7] | lab_19_11) echo "$(opl3_lab "$1/2.rtl" "${m##*lab_19_}")/1.gowin/constraints/timing.sdc" ;;
    lab_19_8 | lab_21)
      echo "$b/eduSOC.sdc $b/eduSOC.video_hdmi.sdc"
      echo "$(opl3_lab "$1/2.rtl" 8)/1.gowin/constraints/timing.sdc" ;;
    lab_18_3 | lab_20_4 | lab_20_6 | lab_22_3 | lab_22_4 | lab_22_6 | lab_22_7 | lab_22_9 | lab_22_b3) echo "$b/eduSOC.sdc $b/eduSOC.video_hdmi.sdc" ;;
    lab_19_10)
      echo "$b/eduSOC.sdc $b/eduSOC.video_hdmi.sdc"
      echo "$(opl3_lab "$1/2.rtl" 10)/1.gowin/constraints/timing.sdc" ;;
    cpu123_lab[1-9] | cpu123_lab1[3-5])
      echo "$(cpu123_lab "$1/2.rtl" "${m##*cpu123_lab}")/1.gowin/constraints/timing.sdc" ;;
    edubos5) ;;
    *) echo "top_sdc: no constraints for top $2 (sources.sh)" >&2; return 1 ;;
  esac
}

top_sdc_cat() {
  local f
  f=$(top_sdc "$1" "$2") || return 1
  [ -n "$f" ] || return 0
  case ${2%%@*} in
    eduSOC_top | *:eduSOC_top | *:eduSOC_fcapz_top)
      # shellcheck disable=SC2086  # a list of files
      sed -E 's#\{(u_clk_rst_gen|u_cpu|u_video|g_fcapz)([./])#{u_soc/\1\2#g' $f ;;
    *)
      # shellcheck disable=SC2086
      cat $f ;;
  esac
}

top_cst() {
  local m=${2%%@*}
  case ${m##*:} in
    top) echo "$1/2.rtl/1.lib/video/hdmi/constraints/hdmi_tang_nano_20k.cst" ;;
    lab_[0-2]) echo "$(gpio_lab_n_dir "$1" "${m##*lab_}")/constraints/pinout.cst" ;;
    lab_3) echo "$(gpio_lab "$1/2.rtl")/1.gowin/constraints/pinout.cst" ;;
    lab_7) echo "$(uart_lab "$1/2.rtl")/1.gowin/constraints/pinout.cst" ;;
    lab_10) echo "$(spi_lab "$1/2.rtl")/1.gowin/constraints/pinout.cst" ;;
    lab_11) echo "$(i2c_lab "$1/2.rtl")/1.gowin/constraints/pinout.cst" ;;
    lab_12) echo "$(sdram_lab "$1/2.rtl")/1.gowin/constraints/pinout.cst" ;;
    lab_13_1) echo "$(flash_lab_dir "$1/2.rtl")/constraints/pinout.cst" ;;
    lab_13_2) echo "$(sd_lab_dir "$1/2.rtl")/constraints/pinout.cst" ;;
    lab_14) echo "$(i2s_lab "$1/2.rtl")/1.gowin/constraints/pinout.cst" ;;
    lab_15) echo "$(synth_lab "$1/2.rtl")/1.gowin/constraints/pinout.cst" ;;
    lab_16 | lab_16_bonus) echo "$(synth16_lab "$1/2.rtl")/1.gowin/constraints/pinout.cst" ;;
    lab_17) echo "$(synth17_lab "$1/2.rtl")/1.gowin/constraints/pinout.cst" ;;
    lab_18) echo "$(synth18_lab "$1/2.rtl")/1.gowin/constraints/pinout.cst" ;;
    lab_18_4 | lab_18_5) echo "$(synth18_part "$1/2.rtl" "${2##*_}")/1.gowin/constraints/pinout.cst" ;;
    lab_19_[2-7] | lab_19_11) echo "$(opl3_lab "$1/2.rtl" "${m##*lab_19_}")/1.gowin/constraints/pinout.cst" ;;
    lab_19_8 | lab_19_10 | lab_18_3 | lab_20_4 | lab_20_6 | lab_21 | lab_22_3 | lab_22_4 | lab_22_6 | lab_22_7 | lab_22_9 | lab_22_b3) echo "$1/6.build/eduSOC.cst" ;;
    cpu123_lab[1-9] | cpu123_lab1[3-5])
      echo "$(cpu123_lab "$1/2.rtl" "${m##*cpu123_lab}")/1.gowin/constraints/pinout.cst" ;;
    *) echo "top_cst: no pin constraints for top $2 (sources.sh)" >&2; return 1 ;;
  esac
}

lintcrux_rtl() {
  edubos5_rtl "$1" | tr ' ' '\n'
}

# -----------------------------------------------------------------------------
# Project:     eduBOS5
# Description: RISC-V CPU for teaching and FPGA SoCs
# Ported from: wireguard-fpga (3.build/hw_build.openXC7), openPCIE (4.build)
# -----------------------------------------------------------------------------
