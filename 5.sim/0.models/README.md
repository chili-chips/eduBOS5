[Back to **README**](../../README.md)

# 5.sim/0.models: use the models in your own project

The eduSOC bench ([`tb_soc.sv`](../2.soc-rtl/tb_soc.sv)) sees and hears the board through these models: the screen as PNG files, the speaker as a `.wav` file, every device on the board. They work at the pins, so any Verilog or SystemVerilog design can use them: copy the files you need, add them to your bench and your build.

## Quick start

A design of its own ([`example/`](example)): colour bars with syncs ([`pattern_gen.sv`](example/pattern_gen.sv)) and a square wave on I2S ([`tone_i2s.sv`](example/tone_i2s.sv)). Its bench ([`tb_example.sv`](example/tb_example.sv)) puts `video_png` and `i2s_wav` at the pins.

```sh
cd 5.sim/0.models/example
bash run-example.sh                  # JanusHDL; a few seconds
SIMS=verilator bash run-example.sh   # the backup, Verilator; SIMS="janushdl verilator": both
```

It writes `work/<simulator>/bars_0001.png`, `bars_0002.png` (80x54: the 64x48 picture and the blanking) and `tone.wav` (781 Hz, 50 ms), then checks them: the size, the eight bars, a porch, the syncs, the pitch ([`wav_notes.py`](wav_notes.py)). Needs `python3`, `g++`, `make` and zlib's headers (`zlib1g-dev`).

By hand, as [`run-example.sh`](example/run-example.sh) does it:

```sh
cd 5.sim/0.models/example
mkdir -p work/hand && cd work/hand   # the build and the files
E=../.. M=../../..                   # the example, the models
verilator --binary -j 0 --timescale 1ns/1ps -Wno-lint -Wno-style --top-module tb_example \
  $E/pattern_gen.sv $E/tone_i2s.sv $E/tb_example.sv $M/video_png.sv $M/i2s_wav.sv \
  $M/video_png.cpp $M/i2s_wav.cpp -LDFLAGS -lz
./obj_dir/Vtb_example                # +WAV=<file>: the .wav file elsewhere
```

## How they work: DPI-C

The screen and speaker models are half SystemVerilog, half C++. The SystemVerilog half watches the pins; the C++ half does what HDL is bad at: building a picture, compressing a PNG, writing a WAV file. They meet through **DPI-C**, the Direct Programming Interface of SystemVerilog (IEEE 1800, chapter 35): an `import "DPI-C"` line declares a C function, and the simulator links the C code in and calls it like any SystemVerilog function.

```systemverilog
// video_png.sv: declare the C functions
import "DPI-C" function chandle video_png_open(input string name, input string dir, ...);
import "DPI-C" function int video_png_pixel(input chandle h, input int de, input int hs,
                                            input int vs, input int rgb, input real t_ns);
initial h = video_png_open(NAME, DIR, ...);              // once: the C side makes its object
always @(posedge clk)                                      // every pixel: the pins go to C
  frames <= video_png_pixel(h, int'(de === 1'b1), ..., int'(rgb), $realtime / 1.0ns);
```

```cpp
// video_png.cpp: the same functions in C
extern "C" void *video_png_open(const char *name, const char *dir, ...);   // returns the handle
extern "C" int   video_png_pixel(void *h, int de, int hs, int vs, int rgb, double t_ns);
```

- **The pattern:** *open* once (the C object, kept as a `chandle`, holds the frame being built or the samples so far), *one call per event* (a pixel clock edge, an I2S word), *close* at the end. The return value comes back to the bench: frames or samples done, for its checks.
- **Options:** the parameters go to *open* as `int` arguments: `video_png_open(..., overscan, window, markers)`, `i2s_wav_open(file, play, live, live_ms)`; a plusarg (`+PNG_MARKERS`, `+WAV_LIVE`) is read on the SystemVerilog side and passed the same way. `i2s_wav` has a second end call, `i2s_wav_end`, from its `final` block: with `LIVE`, the C side runs a player as a child process and feeds it through a pipe that never blocks, and that call lets it finish.
- **Types:** `int` is `int`, `string` is `const char *`, `real` is `double`, `chandle` is `void *`. DPI values are 2-state, so the model turns X and Z into 0 or 1 first (`de === 1'b1`).
- **One way only:** pins to C. The models drive nothing back, so they cannot change the design's behaviour or timing. The device models (SD card, SDRAM, gamepad, ...) do drive pins, so they are plain SystemVerilog.
- **Build:** Verilator takes the `.cpp` file on its command line; JanusHDL takes it as a shared library (`--sv-lib`). Icarus has no DPI-C (it has VPI), so it cannot run these two models ([Simulators](#simulators)).
- **VProc** uses DPI-C too, with more on top: a thread and a transaction protocol, so that C code can drive the bus as a CPU would ([below](#vproc-and-the-iss-in-your-cpus-place)). The screen and speaker only watch, so one plain call per event is enough, and the cheapest.

## Screen and speaker

| Model | What | Ports, parameters | Gives |
|---|---|---|---|
| [`video_png.sv`](video_png.sv) + [`.cpp`](video_png.cpp) | a monitor: pixels in, one PNG a frame | `en clk de hs vs rgb[23:0]` in, `frames` out (every frame seen, also past `FRAMES`); `NAME DIR FRAMES OVERSCAN MARKERS WINDOW` | `<DIR>/<NAME>_0001.png`, ...; the timing printed once: `64x48, line 64+4+8+4=80, ...` |
| [`tmds_rx.sv`](tmds_rx.sv) | a DVI/HDMI receiver: the TMDS pins back to pixels | `clk_p dat_p[2:0]` in (the + sides), `pix_clk de hs vs rgb locked` out; `LOCK_SYMBOLS` | pixels for `video_png` |
| [`i2s_wav.sv`](i2s_wav.sv) + [`.cpp`](i2s_wav.cpp) | a speaker: I2S in, a `.wav` file out | `bclk lrclk din en` in, `samples` out; `FILE PLAY LIVE LIVE_MS` | 16-bit PCM, the rate measured from LRCLK, mono if both channels match; written at `$finish` |
| [`wav_notes.py`](wav_notes.py) | a pitch check | `wav_notes.py <file.wav> <file.c>` | each note against a `{Hz, ms}` table in the C file; exit 1 off by more than 5 cents |
| [`song_wav.c`](song_wav.c) | TetriSaraj's songs on the PC, no simulation | `make songs` (in `5.sim`); `song_wav [--check] [--rate HZ] [DIR]` | one loop of each song, from the firmware's own [`tetris_music.h`](../../4.sw/examples/tetris_music.h) and [`synth.h`](../../4.sw/examples/synth.h) (the songs: [MIDI files](../../4.sw/music/README.md)): `DIR/TetriSaraj-song-<n>-<name>.wav`, 16-bit mono, 24107 Hz; `--check`: the scores only (notes, lengths) |

- **Any timing:** `video_png` learns the frame from `de` and the syncs, of either polarity. A frame starts at the first picture line after a vertical sync; its file is written when the next one starts, so `FRAMES` files take `FRAMES` + 1 vertical syncs. A pause in `en` ends the frame begun there: written and counted if it has its picture, but without the blanking still to come and without markers; the next starts after the next vertical sync.
- **Overscan:** `OVERSCAN=1` (default) shows the whole raster: the porches dark grey, the horizontal sync blue, the vertical sync magenta. `0`: the picture only.
- **Markers:** `MARKERS=1` or `+PNG_MARKERS`, for teaching: the raster in a light margin, the porches black, thin lines at X (the picture ends), Y (the sync starts), Z (the sync ends) and W (the total) on both axes, labelled with their clock or line, and a legend with the timing and the pixel clock. The places come from the timing measured at the pins in that frame, never from constants: the example checks them with two timings.
- **HDMI:** `tmds_rx` in front of `video_png` (the SoC bench's `g_hdmi_rx`). It samples ten times a pixel: the time precision must resolve a tenth of a bit (`--timescale 1ns/10ps` at 720p). DVI only: an HDMI data island would show as pixels.
- **I2S:** LRCLK low the left word, high the right; MSB first, a BCLK after the LRCLK edge; taken on BCLK's rising edge; 16 to 32-bit slots, the first 16 bits are the sample. `+WAV=<file>` overrides `FILE`; `PLAY=1` or `+WAV_PLAY` plays it with `aplay`, if there is one.
- **Live sound:** `LIVE=1` or `+WAV_LIVE` also plays the sound while it is simulated: each `LIVE_MS` (`+WAV_LIVE_MS=<ms>`, default 250) of it goes to a player as raw 16-bit PCM at the measured rate, so it sounds right, with silences between the chunks. The player: `I2S_WAV_PLAYER=ffplay|pacat|aplay` or any command (`%r` the rate, `%c` the channels); default the first of the three found. It never stalls the simulation; at `$finish` it gets the rest and the time to play it (plus 2 s), then it is stopped; `PLAY` does not play the file again. On Windows 11, WSLg's PulseAudio server plays it on the PC's speakers (`ffplay` works as installed; `aplay` may need the ALSA pulse plugin).
- **Live window:** build `video_png.cpp` with SDL2 (`-CFLAGS -DVIDEO_PNG_SDL2 -LDFLAGS "-lz -lSDL2"`, `libsdl2-dev`) and set `WINDOW=1`. Untested here: no SDL2 on the build PC.

## Devices

Behavioural models at the pins. The bench reads their counters and queues by hierarchical name (`u_flash.bad_writes`) or sets their fields (`u_pad.buttons`).

| Model | What | Ports, parameters | The bench reads or sets |
|---|---|---|---|
| [`sdram_model.sv`](sdram_model.sv) | SDR SDRAM, 8 MB (2M words x 32 bits): ACTIVATE, READ, WRITE, PRECHARGE, REFRESH, LOAD MODE (its CAS latency), DQM; checks the datasheets: power-up, tRCD, tRAS, tRP, tRC, tRRD, tRFC, tWR, tMRD, setup and hold, the refresh; a row not refreshed for tREF fades | `clk cke cs_n ras_n cas_n we_n ba addr dqm dq`; `T_INIT_US T_REF_US` | `mem[]`, `errors`, `first_error`, `faded`, `driving`, the command counts |
| [`spi_flash_model.sv`](spi_flash_model.sv) | SPI NOR flash, mode 0: JEDEC ID, read, write enable, status, 4 KB erase, page program | `sck cs_n mosi miso`; `JEDEC_ID SIZE PROTECT_END PRELOAD T_PP_US T_SE_US` | `mem[]`, `bad_writes` (below `PROTECT_END`), `errors` (a command while busy, not mode 0, a byte cut short), `erases`, `programs` |
| [`sd_card_model.sv`](sd_card_model.sv) | microSD (SDHC), SPI mode and the 4-bit SD bus, CRCs checked; a tiny FAT16 or FAT32 volume | `clk cmd dat[3:0]` (SPI mode: CS `dat[3]`, MOSI `cmd`, MISO `dat[0]`); `FAT32 DATA_SIZE` | `bad_cmds`, `blocks_read` |
| [`edid_model.sv`](edid_model.sv) | a monitor's EDID: I2C EEPROM at 0x50; checks the master's I2C timing (100 or 400 kHz) | `scl sda en`; `ADDR KHZ` | `mem[]` (fill it), `n_reads`, `bad_timing`, `first_bad` |
| [`ws2812_rx.sv`](ws2812_rx.sv) | a WS2812 LED's input: pulse widths to colours, a latch on 50 us low | `din en` | `rgb[$]` (0xRRGGBB), `bad_bits`, `first_bad` |
| [`i2s_rx.sv`](i2s_rx.sv) | an I2S amplifier's input (MAX98357A) | `bclk lrclk din pa_en` | `left[$]` |
| [`ds2_model.sv`](ds2_model.sv) | a DS2 (PlayStation 2) gamepad: digital, analog, config mode | `clk att_n cmd dat` | `buttons` (active low), `rx ry lx ly`, `polls` |
| [`bl616_hspi_model.sv`](bl616_hspi_model.sv) | the BL616's end of eduSOC's HSPI link: an SPI master | `sclk csn dir dat`; `HALF` | tasks `write(bytes)`, `read(n, bytes)` |
| [`gw_jtag.sv`](gw_jtag.sv) | Gowin `GW_JTAG`: the JTAG TAP with user registers ER1, ER2 | Gowin's ports; `IDCODE` | the bench drives `tck_pad_i tms_pad_i tdi_pad_i`, reads `tdo_pad_o` |
| [`gowin_prims.sv`](gowin_prims.sv) | Gowin `rPLL IOBUF OBUF CLKDIV ODDR OSER10 TLVDS_OBUF`: what eduSOC uses | Gowin's | (clocks, serial video) |

`en`: the model ignores the pins until the design's reset has reached them. Every file's header says more.

## Simulators

| Model | Verilator 5.055 | JanusHDL 0.38 (`--strict`) | Icarus 14 (`-g2012`) |
|---|---|---|---|
| `video_png`, `i2s_wav` | runs (DPI-C) | runs (DPI-C, `--sv-lib`) | no: no DPI-C |
| `tmds_rx` | runs | runs | after `sv2v` (still `-g2012`) |
| `gw_jtag` | runs | runs | after `sv2v` (still `-g2012`) |
| `sdram_model`, `edid_model`, `ds2_model` | runs | runs | builds |
| `ws2812_rx`, `i2s_rx` | runs | runs | builds (not after `sv2v`) |
| `spi_flash_model`, `gowin_prims` | runs | runs | no |
| `bl616_hspi_model` | runs | builds: the bench's `hspi` stops first ([5.sim](../README.md#the-edusoc-bench)) | no |
| `sd_card_model` | runs | runs (`.len()` of a string parameter only through a variable) | no |

**runs**: a bench here runs it. **builds**: it elaborates alone, no bench here runs it. Verilator needs `--timing` (`--binary` has it): the models wait on delays and events.

JanusHDL takes the C side as a library (the repo's benches add `--xprop merge`):

```sh
cd 5.sim/0.models/example
mkdir -p work/hand-jhdl && cd work/hand-jhdl
E=../.. M=../../..
g++ -shared -fPIC $M/video_png.cpp $M/i2s_wav.cpp -lz -o libmodels.so
jhdl --top tb_example --timescale 1ns/1ps --strict --sv-lib ./libmodels.so $E/*.sv $M/video_png.sv $M/i2s_wav.sv
```

## VProc and the ISS in your CPU's place

eduSOC can run its firmware without the CPU's RTL: [VProc](https://github.com/wyvernSemi/vproc) turns each load and store into a bus cycle, from C code compiled for the PC (native) or from the [rv32 ISS](https://github.com/wyvernSemi/rv32) running the RISC-V binary. The rest of the SoC stays RTL. Depth: [`4.soc-vproc`](../4.soc-vproc/README.md). What your SoC needs:

| Step | Files | Notes |
|---|---|---|
| 1. patch a copy | [`wyvernsemi/`](wyvernsemi) | `patch -p1 -d vproc -i ../vproc-coroutine.patch`, `patch -p1 -d vproc -i ../vproc-hdl.patch`, `patch -p0 -d rv32/src -i ../../rv32-fixes.patch` (in the copy's folder) |
| 2. VProc's HDL | [`vproc/f_VProc.sv`](wyvernsemi/vproc/f_VProc.sv) (module `VProc`; it includes `f_VProc.v`) | `+define+VPROC_BYTE_ENABLE`, `-I<vproc>` |
| 3. a wrapper in your CPU's place | copy [`soc_cpu.VPROC.sv`](../4.soc-vproc/soc_cpu.VPROC.sv) | your CPU's module name and ports; `Addr DataOut WE BE RD` to your bus, `WRAck RDAck DataIn` back; `Interrupt[3]` your CPU's reset (`INT_WIDTH` 4; `iss/` and `native/` expect it). Swap it into your file list. eduSOC's own parts (`soc_pkg`, `soc_if`, `imem`, the `+APP` and IMEM-copy DPI calls) become yours |
| 4. C side, both | `vproc/code/VSched.c`, `VUser.c`, `mem_model/src/mem.c`, [`cosim_dpi.cpp`](../4.soc-vproc/cosim_dpi.cpp) (the wrapper's DPI calls) | `-DVPROC_SV -DVERILATOR` |
| 5a. native | your firmware for the PC, as C++; `VUserMain0()` runs it | register accesses as `VWrite()`, `VRead()` (`VUser.h`); eduSOC: [`edusoc.h`](../../4.sw/edusoc.h) with `-DVPROC`, [`native/cosim_hal.cpp`](../4.soc-vproc/native/cosim_hal.cpp) with `-DCOSIM_APPS="APP(main)"`, the firmware's `main` renamed `fw_main_main` |
| 5b. ISS | `rv32/src/*.cpp` (`-D_REENTRANT`), [`iss/*.cpp`](../4.soc-vproc/iss) (`-I rv32/src -I iss -DCFGFILENAME="<path>/vusermain.cfg"`) | options in [`vusermain.cfg`](../4.soc-vproc/vusermain.cfg): `-t <ELF>` the program, `-x`/`-X` the addresses that are bus cycles, `-V` the timing model, `-g` gdb |
| 6. link | Verilator: `-CFLAGS "-std=c++20 -Wno-attributes" -LDFLAGS "-Wl,-E -Wl,--whole-archive <your libs> -Wl,--no-whole-archive librv32.a -ldl -lpthread"` | VProc finds `VUserMain0` at run time; `librv32.a` for the ISS only |

JanusHDL instead of step 6: the same objects and the models' C++ as one shared library, `g++ -shared -fPIC -o libcosim.so -Wl,--whole-archive <your libs> -Wl,--no-whole-archive librv32.a video_png.cpp i2s_wav.cpp -lz -ldl -lpthread`, then `jhdl ... --sv-lib libcosim.so`.

[`cosim-build.sh`](../4.soc-vproc/cosim-build.sh) does steps 1, 4 to 6 for eduSOC, with every flag, for both simulators (`verilator.args`, `jhdl.args`): the recipe to copy.

## Licence

- The models, `wav_notes.py`, `example/`, `4.soc-vproc/`: BSD-3-Clause, © 2026 Chili.CHIPS (each file's SPDX header). Keep the headers.
- [`wyvernsemi/`](wyvernsemi): VProc, mem_model and the rv32 ISS by [wyvernSemi](https://github.com/wyvernSemi), GPL-3.0-or-later (their `LICENSE` files, [`REUSE.toml`](../../REUSE.toml)); our `*.patch` files there too. A simulator binary linked with them falls under the GPL when you distribute it.

-----------
#### End-of-Document
