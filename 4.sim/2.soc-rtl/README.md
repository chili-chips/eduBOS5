[Back to **README**](../../README.md)

# 4.sim/2.soc-rtl

The eduSOC bench, [`tb_soc.sv`](tb_soc.sv): the whole SoC (`eduSOC_top`) in Verilator runs a program, with a model of every device on the board ([`0.models`](../0.models)): the Gowin primitives, the SDRAM, the monitor's EDID, the SPI flash, the microSD card, the WS2812 LED, the I2S amplifier, the DS2 gamepad, the BL616 link.

```sh
bash run-soc.sh                    # or: make soc (in 4.sim); SEED=<n>|off as for the core benches
APPS="edid video" bash run-soc.sh  # some programs only
```

| Program (`+APP=`) | What the bench checks |
|---|---|
| `main` | hello, id and version, `CSR: pass`, `SDRAM: pass`, the echo, button S1, the UART bus master (CSR, SDRAM, video frame buffer, an unmapped and a free page, IMEM write, the CPU's restart) |
| `edid` | the EDID the bench gave the monitor, decoded; 128 bytes read; the I2C timing at 100 and 400 kHz |
| `flash` | the JEDEC ID, the first bytes, the bitstream area refused, a sector erased, programmed and read back; no write below the bitstream's end |
| `rainbow` | the first four colours on the LED, every bit 0.35 or 0.8 us |
| `gamepad` | analog mode, two button and stick states the bench sets |
| `melody` | the first note on the speaker: a +-4000 square wave at 659 Hz |
| `sdcard` | the FAT volume (FAT16 in SPI mode, FAT32 on the SD bus): the root, `HELLO.TXT`, the sum of `DATA.BIN`; no bad command |
| `hspi` | bytes from the BL616, each read back plus one, and an empty read |
| `video` | the top 320x112 pixels of the screen, pixel by pixel, on the LCD and on HDMI (TMDS decoded) |
| `rtc` | the carry into `sec_hi`, the times read, the RTC against the cycle counter |

Four builds: the LCD with microSD in SPI mode and I2C at 100 kHz (every program), the SD bus (`sdcard`), HDMI (`video`), I2C at 400 kHz (`edid`). After a change to the firmware: `make -C 5.build sw_all apps`.

-----------
#### End-of-Document
