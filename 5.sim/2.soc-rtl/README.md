[Back to **README**](../../README.md)

# 5.sim/2.soc-rtl

The eduSOC bench, [`tb_soc.sv`](tb_soc.sv): the whole SoC (`eduSOC`, the RTL inside `eduSOC_top`) in Verilator (or JanusHDL: `SIMS=janushdl`) runs a program, with a model of every device on the board ([`0.models`](../0.models)): the Gowin primitives, the SDRAM, the monitor's EDID, the SPI flash, the microSD card, the WS2812 LED, the I2S amplifier, the DS2 gamepad, the BL616 link.

```sh
bash run-soc.sh                    # or: make soc (in 5.sim); SEED=<n>|off as for the core benches
APPS="edid video" bash run-soc.sh  # some programs only
SIMS=janushdl APPS=rtc bash run-soc.sh   # in JanusHDL: the same checks, 4-state; CPU=native, iss too
```

| Program (`+APP=`) | What the bench checks |
|---|---|
| `main` | hello, id and version, `CSR: pass`, `SDRAM: pass`, the echo, button S1, the UART bus master (CSR, SDRAM, video frame buffer, an unmapped and a free page, IMEM write, the CPU's restart) |
| `edid` | the EDID the bench gave the monitor, decoded; 128 bytes read; the I2C timing at 100 and 400 kHz |
| `flash` | the JEDEC ID, the first bytes, the bitstream area refused, a sector erased, programmed and read back; no write below the bitstream's end |
| `rainbow` | the first four colours on the LED, every bit 0.35 or 0.8 us |
| `gamepad` | analog mode, two button and stick states the bench sets |
| `melody` | the first note on the speaker: a +-4000 square wave at 659 Hz |
| `beeps` | the hardware synth ([lab 15](../../1.labs/15.soundbeeps/README.md)): the first note, E4, a sine at 327 to 332 Hz |
| `sid` | the synth with its filter ([lab 16](../../1.labs/16.soundmath-minus/README.md)): the first note, E4, a saw through the swept low-pass, its pitch from 166 ms in |
| `organ` | [lab 17](../../1.labs/17.soundmath-plus/README.md)'s partials, drawbars 88 8000 000 on E4: the three drawn sines at gain 24 (within 3%), the other six absent |
| `synth_clocks` | the synth of [lab 8](../../1.labs/08.TetriSaraj-Bare/README.md), block by block, in CPU clocks a sample: each block printed. Not in the default `APPS`; `make soc-clocks` |
| `rules`, `markov`, `composer`, `voice` | lab 22's programs run to `done`; the lab's own scripts compare what they print |
| `sdcard` | the FAT volume (FAT16 in SPI mode, FAT32 on the SD bus): the root, `HELLO.TXT`, the sum of `DATA.BIN`; no bad command |
| `hspi` | bytes from the BL616, each read back plus one, and an empty read |
| `video` | the top 320x112 pixels of the screen, pixel by pixel, on the LCD and on HDMI (TMDS decoded) |
| `rtc` | the carry into `sec_hi`, the times read, the RTC against the cycle counter |
| `irq` | `PLUS_RTOS`: 20 timer interrupts of 100 us (the handler rearms `mtimecmp`), `mtime` against the cycle counter; a byte the bench sends, taken by the UART interrupt. Not with `CPU=native`, `iss`: VProc takes no interrupts |
| `freertos` | FreeRTOS: LED0 at the pin every 2 ms (6 changes) while the other task prints; a byte the bench sends, by the UART interrupt; the stacks used; the tick and switch costs, measured by the firmware. `PLUS_RTOS`, `CPU=rtl` only |
| `freertos_full` | FreeRTOS with queues, mutexes, timers, heap_4: each one's cost, measured by the firmware. `PLUS_RTOS`, `CPU=rtl` only |
| `tetris` | a short game with the fixed seed: the title, the start on the rocker (RST), piece 1 on the gamepad (after `g`), piece 4 on the rocker, the rest on the console (HDMI, the slower: the title, then piece 1 on the console until it falls); each piece's shape, side and row; a piece falls, 15 pieces stack, piece 15 clears column 18 (score 55), the clear's sound and the music under it, a volume step up (S2), a pause (RST); a rocker key is never driven; the blocks read from the frame buffer ([lab 8](../../1.labs/08.TetriSaraj-Bare/README.md)). Not in the default `APPS`: about 0.5 s of the board's time; `make soc-tetris` |
| `tetris_rtos` | the same game on FreeRTOS, as three tasks: the same checks as `tetris` ([lab 9](../../1.labs/09.TetriSaraj-RTOS/README.md)). `PLUS_RTOS`, `CPU=rtl` only; not in the default `APPS` |
| `fcapz` | `main` with `FCAPZ=1` (eduSOC as `eduSOC_fcapz_top` has it): the bench is the PC's debugger at the JTAG pins (a `GW_JTAG` model, [`gw_jtag.sv`](../0.models/gw_jtag.sv)). It reads the IDCODE and fCAPZ's cores, captures S1 pressed through the EIO (the store to the LED register, then LED1) and the CPU halted through it (the `pc` holds, no access), and checks the samples ([lab 5](../../1.labs/05.debug-bringup/README.md)) |

Five builds: the LCD with microSD in SPI mode and I2C at 100 kHz (every program but `fcapz`), the SD bus (`sdcard`), HDMI (`video`, `tetris`, `tetris_rtos`), I2C at 400 kHz (`edid`), `FCAPZ=1` (`fcapz`: not in the default `APPS`; `make soc-fcapz`, eduBOS5 only). After a change to the firmware: `make -C 6.build sw_all apps`.

`CPU=native` or `CPU=iss`: VProc runs the firmware in eduBOS5's place, the same checks ([`4.soc-vproc`](../4.soc-vproc/README.md)).

**Code in the SDRAM** ([CPU123 lab 18](../../1.labs/06.CPU123/LAB_18---ICache/README.md)): `SW=<dir> TB_PARAMS=-GPLUS_ICACHE=1 APPS=tetris` runs a program linked with `SDRAM_CODE=1`, through the instruction cache; the bench counts its fetches, fills and waits (`ICACHE_TRACE=<file>`: each fetch from the SDRAM).

## See the screen, hear the speaker

```sh
make soc-video    # in 5.sim: APPS=video PNG=2 bash run-soc.sh
make soc-sound    # APPS=melody WAV=1 MELODY_MS=700 bash run-soc.sh
```

- **The screen:** [`tmds_rx.sv`](../0.models/tmds_rx.sv) is a monitor's receiver at the HDMI pins. It samples the TMDS pairs ten times a pixel, finds the word alignment from the blanking's control symbols, and decodes pixels and syncs. [`video_png.sv`](../0.models/video_png.sv) turns them into one PNG a frame: `png/<build>/soc_<n>.png` in the work folder. With `PNG`, the video check takes its pixels from the receiver: the picture is checked at the pins. The LCD build feeds `video_png.sv` from the LCD pins. The timing is printed once: `1280x720, line 1280+110+40+220=1650, frame 720+5+5+20=750 ..., 74.07 MHz` (74.25 MHz on the board; the bench's 10 ps time steps round the PLL's half period).

<div align="center"><img alt="The video program's HDMI frame, decoded at the TMDS pins, with overscan" width="80%" src="sim-hdmi-frame.png"></div>

- **Overscan:** the PNG shows the whole raster. The picture is at the top left; the porches are dark grey, the horizontal sync blue, the vertical sync magenta. `OVERSCAN=0`: the picture only.
- **Markers:** `MARKERS=1` (with `PNG`) marks the timing on both axes: X the picture ends, Y the sync starts, Z the sync ends, W the total, each labelled with its clock (along a line) or line (down the frame), the porches black, a legend below. All as measured at the pins in that frame: a change of the RTL's timing moves them.
- **Live window:** build `video_png.cpp` with `-DVIDEO_PNG_SDL2` and SDL2, and set `video_png`'s `WINDOW` parameter. Not needed: the PNG files are the default, for CI. Untested here: no SDL2 on the build PC.
- **The speaker:** [`i2s_wav.sv`](../0.models/i2s_wav.sv) takes the I2S pins and writes `wav/<program>.wav`: 16-bit PCM, the sample rate measured from LRCLK, mono when both channels are the same. `PLAY=1` plays it with `aplay` at the end, if there is one. `LIVE=1` plays it while it is simulated, a chunk (0.25 s of sound) at a time, with silences between them (the simulation is much slower than the sound): with `ffplay`, `pacat` or `aplay`, or `I2S_WAV_PLAYER` (see [`i2s_wav.cpp`](../0.models/i2s_wav.cpp)); progress in the run's log (`tail -f` it): `i2s_wav: live: 0.75 s of sound, 12.0 min simulated`. [`wav_notes.py`](../0.models/wav_notes.py) checks the melody: the pitch of each note against the table in `melody.c`.
- **Any program:** `PNG` and `WAV` work with every program, alone or together, e.g. `APPS=tetris PNG=4 WAV=1 bash run-soc.sh`. `CPU=native` runs the firmware on the PC instead of eduBOS5, at the same pins; it saves little when the video dominates the run time. The script prints the work folder at the end and keeps it when it made PNG or WAV files.
- **Listen and look on Windows:** on Windows 11, WSLg gives WSL a PulseAudio server, so `LIVE=1` and `PLAY=1` play through the PC's speakers: `ffplay` (package `ffmpeg`) works as installed, `aplay` may need the ALSA pulse plugin (`libasound2-plugins`). Or open the files from Windows: `\\wsl.localhost\Ubuntu<work folder>\wav\tetris.wav`, and the PNGs next to it.
- **Time:** every pixel is simulated. An HDMI frame (720p) is much slower than an LCD one (800x480): the TetriSaraj bench's HDMI part (the title and one piece) takes about 14 min.
- **Reuse:** in your own design and bench, also in the HDMI and sound labs: [Use the models in your own project](../0.models/README.md).

-----------
#### End-of-Document
