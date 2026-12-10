[Back to **README**](../README.md)

# 7.test

eduSOC on the board: a Tang Nano 20K with the bitstream of [`6.build`](../6.build/README.md), the hello firmware in IMEM.

1. Program it: `openFPGALoader -b tangnano20k 6.build/hw_build/impl/pnr/eduSOC.fs`.
2. Open the console, 115200 baud 8N1, on the BL616's UART port (Linux: usually `/dev/ttyUSB1`), e.g. `picocom -b 115200 /dev/ttyUSB1`. Press the reconfigure button (or program again): the firmware says hello, `CSR: pass`, `SDRAM: pass`.
3. Type: the console echoes. LED0 blinks, LED1 lights while S1 is down, `[S1]` and `[S2]` show the presses.

Then, with the console closed, the scripts here (Python 3, pyserial; `--port` picks the port):

| Script | What |
|---|---|
| `loopback.UART.py` | blocks of text to the console echo and back |
| `busr.UART.py ADDR [COUNT]` | reads bus words: `busr.UART.py 0x20000000 4` (the CSR sys registers) |
| `busw.UART.py ADDR DATA` | writes a bus word: `busw.UART.py 0x20000200 3` (both LEDs on, until the firmware writes them again) |
| `imwr.UART.py ADDR DATA` | writes one IMEM word; the CPU restarts |
| [`../6.build/imem.UART.py`](../6.build/imem.UART.py) | loads a whole program (`make -C 6.build load`) |

They speak the UART bus master of [`uart.sv`](../2.rtl/1.lib/uart.sv) through [`edusoc_uart.py`](edusoc_uart.py): DMEM, CSR and SDRAM, any address (the fabric answers every one).

-----------
#### End-of-Document
