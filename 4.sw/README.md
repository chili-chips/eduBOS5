[Back to **README**](../README.md)

# 4.sw: the eduSOC firmware

Bare-metal C on eduBOS5: no OS, a superloop; interrupts and FreeRTOS only where a program asks for them (below). RV32IM with Zicntr, built with the xPack `riscv-none-elf-gcc` in [`6.build`](../6.build/README.md#firmware), which also loads it into a running board.

| File | What |
|---|---|
| [`boot.s`](boot.s), [`link.lds`](link.lds) | start-up and linker script: IMEM, DMEM, the stack |
| [`edusoc.h`](edusoc.h) | the SoC for C: `CSR()`, `SDRAM[]`, `VCELL[]`, `cycles()`; the same header runs [native on the PC](../5.sim/README.md#native-c) |
| [`main.c`](main.c) | the default program: says hello, checks the CSR and the SDRAM, blinks LED0, shows S1 on LED1, echoes the console |
| [`string.c`](string.c) | `memcpy`, `memmove`, `memset`, `memcmp`: the four GCC may call by itself; there is no C library |
| [`drivers/`](drivers) | one driver per peripheral (below) |
| [`examples/`](examples) | one program per driver (below) |
| [`freertos/`](freertos/README.md) | the FreeRTOS kernel, V11.3.3, and its settings for eduSOC |
| [`music/`](music/README.md) | the songs and effects, as MIDI files, and their converter to C |

## Rules

- **Registers only through `CSR()`** (`edusoc.h`): one 32-bit load or store. The generated structs are packed; a dereference through them becomes byte accesses on RV32.
- **Traps:** eduSOC builds eduBOS5 with `PLUS_RTOS`: the machine CSRs, `ecall`, `mret`, the timer and UART interrupts ([`irq`](examples/irq.c), [6.build](../6.build/README.md#interrupts-plus_rtos)); FreeRTOS on them ([`freertos`](examples/freertos.c)). `ebreak` halts it.
- **Write firmware for both** the chip and the [native simulation](../5.sim/README.md#native-c): memories by index (`SDRAM[i]`), never through a pointer of your own; end a program with `idle_forever()`, not an empty `for (;;)`.

## The global pointer (gp)

A global variable takes two instructions to reach: `lui` (or `auipc`) builds the upper bits of its address, then `lw`, `sw` or `addi` adds the rest. Register `gp` (x3) can do the first one for all of them. It points 2 KB into the small data (`__global_pointer$`, [`link.lds`](link.lds): 0x1000_0800 for nearly every program), and a 12-bit offset reaches ±2 KB from there: all of the 4 KB DMEM. The linker rewrites each global's two instructions into one, relative to `gp` ("gp relaxation"). It is on for all firmware, bare and FreeRTOS (the GCC default).

| | Without | With (eduBOS5) |
|---|---|---|
| A global | `lui` + `lw`: 8 bytes, 2 clocks | `lw a0, -1200(gp)`: 4 bytes, 1 clock |
| IMEM, bytes: `tetris` / `tetris_rtos` | 10 496 / 16 100 | 10 252 / 15 308 |
| `freertos` / `freertos_full` | 7108 / 14 332 | 6828 / 13 600 |

- **[`boot.s`](boot.s) sets `gp` first**, with `.option norelax`. Else the linker turns the `.bss` loop's own `la` into a `gp` access before `gp` holds anything.
- **Nothing may change `gp`:** not a trap handler, not the RTOS. The FreeRTOS port leaves it alone.

A DMEM over 4 KB works too: the first 4 KB of small data and `.bss` take one instruction, the rest two.

💡 In a disassembly, `(gp)` means "a global in DMEM": the address is `0x1000_0800` + the offset. More: [the global pointer](https://www.five-embeddev.com/quickref/global_pointer.html).

💡 Like the 6502's zero page: a short form reaches a fixed window of memory in fewer bytes and clocks. But gp's window is 4 KB (±2 KB around `gp`, anywhere in memory), not 256 bytes at address 0.

## Examples

`make load APP=<name>` (in `6.build`) loads one into a running board. Each runs on a driver of `drivers/`:

| APP | Driver | What it does |
|---|---|---|
| `irq` | none | timer interrupts every 100 us, the handler rearms `mtimecmp` as FreeRTOS does; a UART byte by its interrupt |
| `freertos` | FreeRTOS ([`freertos`](freertos/README.md)) | two tasks: LED0 every 2 ms while the other prints; a UART byte by its interrupt; the kernel's costs in cycles ([lab 9](../1.labs/09.TetriSaraj-RTOS/README.md)) |
| `freertos_full` | FreeRTOS | queues, mutexes, timers, heap_4: what each costs, in cycles ([lab 9](../1.labs/09.TetriSaraj-RTOS/README.md)) |
| `rtc` | `rtc` | sets the clock just before `sec_lo` carries into `sec_hi`, checks it against the cycle counter, prints the time once a second ([lab 1](../1.labs/01.poor-student-RTC/README.md)) |
| `edid` | `i2c` | reads the monitor's EDID over the HDMI DDC lines: maker, name, preferred mode, standard and established modes |
| `flash` | `flash` | the SPI flash: JEDEC ID, the first bytes; erase and program are refused below `FLASH_USER_START` (the end of the bitstream, `flash.h`); erases, programs and reads back a sector above it |
| `rainbow` | `ws2812` | the RGB LED walks the colour wheel |
| `gamepad` | `gamepad` | a DS2 pad in analog mode: buttons and sticks, printed when they change |
| `melody` | `audio` | a square-wave melody on the speaker |
| `synth_clocks` | `audio` | the synth of `synth.h` block by block, in CPU clocks a sample ([lab 8](../1.labs/08.TetriSaraj-Bare/README.md#the-sound-in-clocks)) |
| `sdcard` | `sd`, `fat` | starts the card (SPI mode or the SD bus, the same calls), mounts FAT16 or FAT32, lists the root, prints `HELLO.TXT`, adds up `DATA.BIN` |
| `hspi` | `hspi` | echoes each byte from the BL616, plus one (needs BL616 firmware: below) |
| `video` | `video` | a title, the 16 colours, the tiles, a bouncing ball |
| `beeps`, `sid`, `organ`, `mod_player`, `sb_player`, `sprites_*` | `audio`, `voices`, `wave`, `sb`, `sd`, `fat`, `sprites_soc`, `copper_blit` | the sound and sprite labs' programs: [15](../1.labs/15.soundbeeps/README.md), [16](../1.labs/16.soundmath-minus/README.md), [17](../1.labs/17.soundmath-plus/README.md), [18](../1.labs/18.soundsprites/README.md), [19](../1.labs/19.soundblaster/README.md), [20](../1.labs/20.videosprites/README.md) |
| `rules`, `markov`, `composer*`, `voice*`, `fir_ring` | `audio`, `voices`, `mac`, `mac_cfu`, `mac_draw`, `mac_ring` | the ML lab's programs ([lab 22](../1.labs/22.soundmind/README.md)) |
| `tetris` | `video`, `gamepad`, `audio` | the TetriSaraj game ([lab 8](../1.labs/08.TetriSaraj-Bare/README.md)): a superloop around [`tetris_game.h`](examples/tetris_game.h), the game |
| `tetris_rtos` | FreeRTOS, `video`, `gamepad`, `audio` | the same game as three tasks: game, input, sound ([lab 9](../1.labs/09.TetriSaraj-RTOS/README.md)) |
| `tetris_sb` | `video`, `gamepad`, `sb`, `sd`, `fat` | the same game with a Sound Blaster; needs that lab's bitstream ([lab 19, part 9](../1.labs/19.soundblaster/LAB_9---TetriSaraj/README.md)) |
| `tetris_full` | also `sprites`, `song`, `hiscore`, `flash` | the full game: sprites, the hardware sequencer, high scores; needs its bitstream ([lab 21](../1.labs/21.TetriSaraj-Full/README.md)) |

The BL616 link (`hspi`): the FPGA side is done and simulated against a model of the BL616 as master. The BL616's stock firmware (the board's USB debugger and UART) does not drive these lines; the link needs BL616 firmware of its own (Bouffalo SDK, SPI master on GPIO0-3: CSN, SCLK, DIR, DAT), not in this repo. GPIO2 (DIR) is the BL616's boot strap: the FPGA never drives it.

## Music

The songs and effects are MIDI files, turned into C tables by [`music/mid2c.py`](music/mid2c.py): [`music`](music/README.md). Why MIDI, among the ways retro games stored their music:

<div align="center">
  <img alt="How retro games stored their music, four formats. Chip music (SID, NSF, SPC), Commodore 64 and its SID chip: the game's player code and note data, 1 to 10 KB a song; the smallest, but plays only on its chip. Register logs (VGM, IMF), the AdLib card and its Yamaha YM3812: every write to the sound chip, timed, 10 to 100 KB; exact, but tied to one chip. Tracker modules (MOD, XM, IT), the Amiga and its Paula chip: note patterns and the instruments' recordings, 20 to 500 KB; real instruments, the same everywhere, but big, mostly recordings. MIDI (.mid), ours, the Roland SCC-1 and a MIDI cable: notes, which, when, how loud, which instrument, 2 to 30 KB; any synth plays it, but it sounds only as good as its synth" width="100%" src="../0.doc/images/retro-music-formats.png">
</div>

> [!TIP]
> **Sample rates.** The chips of the '80s made sound at their own clock, not at a sample rate: the SID (C64) and the NES at about 1 MHz. Sampled sound came later and lower: MOD files at 8 to 29 kHz (the Amiga), Sound Blaster games at 11 or 22 kHz, the SNES at 32 kHz. The OPL FM chips of the AdLib and the Sound Blaster ran at 49,716 Hz. eduSOC plays 24,107 Hz (108 MHz / (2 x 70 x 32)), half the 48 kHz standard, near the Sound Blaster's 22 kHz. Why: the sound labs start with the CPU computing every sample, and half the rate is twice the CPU's time for each: about 4,480 clocks. The highest tone it can play is 12 kHz, plenty for the board's small speaker. The MAX98357A takes 8 to 96 kHz; 24 kHz is still to be tried on the board. The rate is `BCLK_HALF = 70` in [`i2s_audio.sv`](../2.rtl/1.lib/audio/i2s_audio.sv); 35 gives 48,214 Hz.
