[< Prev: CPU123 lab 16: a context switch](../06.CPU123/LAB_16---ContextSwitch/README.md) · [Back to **eduBOS5**](../../README.md) · [Next: 8. TetriSaraj on bare metal >](../08.TetriSaraj-Bare/README.md)<!-- nav -->

# UART

Two wires, no clock between them, and still every bit lands in the right place. The trick: both ends agree on the speed, and the receiver listens in the middle of each bit.

**What you'll build:** a serial port of your own, in RTL: a receiver, a small FIFO and a transmitter. With no CPU, it is an echo: type on the PC, and every key comes back. Then you meet eduSOC's own UART, and the two C functions that drive it.

<div align="center">
  <img alt="A serial terminal window, 115200 baud 8N1, with two lines the bench got back from the echo: Hello Chili.CHIPS makers! and What are you building for TangNano20K today?!" width="60%" src="0.doc/terminal.png">
</div>

**Where it lives:** GPS modules, Bluetooth modules and the debug headers on routers and many other boards speak exactly this. On the Tang Nano 20K, the BL616 chip turns it into USB for your PC. The speed unit, the baud, is named after Émile Baudot, a telegraph pioneer of the 1870s.

## How it works

<div align="center">
  <img alt="Block diagram. The BL616 drives FPGA pin 70 into uart_rx; uart_rx passes data and valid to uart_fifo; uart_fifo passes rdata and not empty to uart_tx, which answers take; uart_tx drives pin 69 back to the BL616. fpga_pll makes the 108 MHz clock. S2 and S1 go through button_press to a flags block: pause, clear. The flags block drives LED0 to LED5 and holds uart_tx while paused" width="100%" src="0.doc/lab7-blocks.png">
</div>

| Block | Its job |
|---|---|
| [`uart_rx`](1.gowin/src/uart_rx.sv) | finds the start bit, samples 8 data bits and the stop bit, says `valid` or `ferr` |
| [`uart_fifo`](1.gowin/src/uart_fifo.sv) | holds up to 16 bytes, oldest first |
| [`uart_tx`](1.gowin/src/uart_tx.sv) | sends a byte: start bit, 8 data bits, stop bit |
| [`lab_7`](1.gowin/src/lab_7.sv) | the chip: PLL, buttons, the echo, the LEDs |
| [`lab_7_pkg`](1.gowin/src/lab_7_pkg.sv) | 108 MHz, 115200 baud, and the clocks per bit |
| [`uart_stream`](1.gowin/src/uart_stream.sv) | the [bonus](#bonus-2-mbaud-and-the-fastest-way-to-the-pc): packets to the PC, as fast as it takes them |

One clock runs it all: 108 MHz from [`fpga_pll`](../../2.rtl/1.lib/0.vendor/GOWIN/fpga_pll.sv). The buttons use `button_press` of [GPIO lab 3](../00.GPIO-LED-PushButton/README.md).

| On the board | What it does |
|---|---|
| **S2** | pause the echo, or let it go on. Paused, the bytes pile up in the FIFO |
| **S1** | clear LED4 and LED5 |
| LED0, LED1 | a byte came in, a byte went out (a 50 ms flash each) |
| LED2, LED3 | paused; the FIFO is full |
| LED4, LED5 | a framing error was seen; a byte was lost (the FIFO was full) |

### The wires

<div align="center">
  <img alt="Wiring. A PC with a serial terminal at 115200 baud 8N1 connects by a USB-C cable to the BL616 on the Tang Nano 20K. On the board, the BL616 drives FPGA pin 70 (uart_rx) with what you type, and FPGA pin 69 (uart_tx) sends the echo back to the BL616" width="100%" src="0.doc/lab7-wiring.png">
</div>

Nothing to wire: the two lines are on the board. The BL616 is a USB-to-serial chip. It is also the JTAG cable that loads the bitstream. The FPGA's TX goes to the BL616's RX, and the other way round. Idle, a line sits at 1.

### A byte on the line

<div align="center">
  <img alt="From the bench: the letter K, 0x4B, on the line. The line drops to 0 for the start bit, then D0 to D7 are 1 1 0 1 0 0 1 0, bit 0 first, then the stop bit is 1. Circles mark the receiver's samples, one in the middle of each bit. Arrows mark half a bit from the start edge to the first sample, and one bit, 8.69 µs or 938 clocks, between samples" width="100%" src="0.doc/frame.png">
</div>

A frame is 10 bits: a **start bit** (0), 8 **data bits**, bit 0 first, and a **stop bit** (1). "8N1" means 8 data bits, no parity, 1 stop bit. The start bit is the wake-up call: the line falls from its idle 1. The stop bit makes sure the line is 1 again, so the next start bit has an edge to show.

At 115200 baud, a bit lasts 8.68 µs, and a byte 87 µs.

### The baud divider

<div align="center">
  <img alt="The baud divider. 108,000,000 clocks a second divided by 115,200 bits a second is 937.5 clocks a bit; a counter counts whole clocks, so it is rounded to 938. A down-counter cnt runs 937, 936, down to 0, then loads 937 again: bit_end is one clock in 938. A row of cells shows cnt clock by clock, with bit_end under each 0" width="100%" src="0.doc/baud-divider.png">
</div>

The FPGA has no 115200 Hz clock. It counts clocks of its 108 MHz instead: 937.5 of them per bit. Half a clock can't be counted, so [`lab_7_pkg`](1.gowin/src/lab_7_pkg.sv) rounds to **938**. Every bit is now a hair too long. Is that a problem? Challenge 2 asks you to work it out.

### The receiver: listen in the middle

<div align="center">
  <img alt="The two state machines. uart_rx: S_IDLE goes to S_START on rx 0, a start edge; S_START goes back to S_IDLE if rx is 1 again, a glitch, or on to S_DATA if rx is still 0 in the middle; S_DATA samples 8 times, 938 clocks apart; then S_STOP: stop 1 gives valid and S_IDLE, stop 0 gives ferr and S_BREAK, which waits for rx 1. uart_tx: S_IDLE, on valid takes a byte to S_START with tx 0, a bit later S_DATA with tx D0 to D7, after D7 S_STOP with tx 1; then S_IDLE, or straight to S_START if another byte waits" width="100%" src="0.doc/uart-fsms.png">
</div>

The receiver gets no clock from the sender. It makes its own timing, from the falling edge of the start bit:

1. **Synchronize.** The pin changes whenever the PC likes, not on our clock. Two flops in a row give a metastable first flop a whole clock to settle.
2. **Wait half a bit**, 469 clocks. Still 0? A real start bit. Back to 1? A glitch: forget it.
3. **Sample every 938 clocks.** Each sample lands in the middle of a data bit, far from its edges.
4. **Check the stop bit.** 1: the byte is good. 0: a **framing error**. The byte is dropped, LED4 lights, and the receiver waits for the line to go high again.

The transmitter is the easy half. It sets the pin at each bit edge, from a flop, so the pin never glitches. If another byte waits, it starts right after the stop bit, with no gap.

### Baud error: why the middle matters

The sender and the receiver each keep their own beat. If they differ, the samples drift, a little more with every bit. The bench sent 'U' (0x55: 1 0 1 0 ..., bit 0 first) at four speeds:

<div align="center">
  <img alt="From the bench, four rows. At 0 percent, plus 4 percent and minus 4 percent, every sample is a circle inside its bit, and the receiver reads U. At plus 7 percent, the sender's bits are shorter; the samples drift right, and the last three are crosses in the wrong bit; the receiver reads 0x95, wrong" width="100%" src="0.doc/baud-error.png">
</div>

At ±4 % the drift eats into the half-bit margin, but every sample stays inside its bit. At +7 % the samples of D6, D7 and the stop bit fall into the next bit, and 'U' comes back as 0x95. Starting in the middle buys the most room both ways. How much room, exactly? Challenge 2.

### The FIFO

<div align="center">
  <img alt="From the bench: the FIFO's fill over time. While paused by S2, it climbs one byte at a time from 0 to 16, full; four more bytes arrive and are lost, marked with crosses. After S2 again, it drains one byte every 87 µs, back to back, to 0" width="100%" src="0.doc/fifo.png">
</div>

A FIFO (first in, first out) is a ring of 16 bytes and two pointers. `wp` says where the next byte goes, `rp` which one leaves next. Each pointer has one extra bit, which flips at every lap. Same pointers: **empty**. Same address but the extra bits differ: **full**, a whole lap ahead.

Why a FIFO in an echo? The receiver may finish a byte while the transmitter is still busy. And with S2 you can watch it fill: pause, type 20 keys, then press S2 again. The first 16 come back, the last 4 are lost, and LED5 says so.

### The software side

<div align="center">
  <img alt="Firmware to hardware. Left: uart_putc and uart_getc from 4.sw/edusoc.h. Middle: two registers. csr.uart.tx at 0x2000_0104: bit 31 busy, bits 7 to 0 data. csr.uart.rx at 0x2000_0100: bit 31 valid, bit 30 oflow, bits 7 to 0 data. Right: eduSOC's uart.sv, with a 16-byte Tx FIFO, TX, pin 69, pin 70, RX and a 64-byte Rx FIFO" width="100%" src="0.doc/uart-software.png">
</div>

eduSOC has a CPU, and its UART, [`2.rtl/1.lib/uart.sv`](../../2.rtl/1.lib/uart.sv), sits behind two registers. The firmware talks to it in [`4.sw/edusoc.h`](../../4.sw/edusoc.h):

```c
static inline void uart_putc(char c) {
  while (CSR(csr.uart.tx) & CSR__UART__TX__BUSY_bm) {   // the Tx FIFO is full: wait
  }
  CSR(csr.uart.tx) = (uint8_t)c;                         // one store: the byte goes in
}

static inline int uart_getc(void) {                      // a byte, or -1 when there is none
  uint32_t r = CSR(csr.uart.rx);                         // one load: it takes the byte
  return (r & CSR__UART__RX__VALID_bm) ? (int)(r & CSR__UART__RX__DATA_bm) : -1;
}
```

`uart_putc` **polls** a busy flag, then stores. `uart_getc` loads once: `valid` says if the byte is real, and the load takes it out of the FIFO. So read once and keep the value: a second read takes the next byte.

[`4.sw/main.c`](../../4.sw/main.c) ends in a loop that does what lab 7 does in hardware: `c = uart_getc()`, and if there was a byte, `uart_putc(c)`.

`uart.sv` does the same jobs as lab 7, built another way. It times its bits from a 1 µs tick: 8 or 9 µs a bit, 8.68 µs on average. Its FIFOs are bigger (Rx 64, Tx 16 bytes). And it holds a bus master, so a PC can load the program over the same two wires ([`7.test`](../../7.test)). Read it and compare.

## The real-life concept

- **Asynchronous serial:** no clock wire. Both ends agree on the speed, and each start bit sets the phase again.
- **Sample in the middle:** the farthest point from both edges. It leaves the most room for clock error and slow edges.
- **A signal from outside the clock domain:** a synchronizer first, always.
- **Framing:** start and stop bits let the receiver find the bytes, and notice when something is wrong.
- **A FIFO** decouples two sides that work at their own pace: a receiver and a transmitter, or a UART and a busy CPU.

## Run it

Simulation (WSL or Linux; [JanusHDL](https://que.no/janushdl/), and [Verilator](https://verilator.org) 5 for the lint and the backup):

```sh
bash 2.sim/run-sim.sh            # lint, then the bench; output in 2.sim/output
SIMS=verilator bash 2.sim/run-sim.sh # the backup: the same in Verilator
WAVES=1 bash 2.sim/run-sim.sh    # also tb_lab_7.fst and 2.sim/tb_lab_7.wavecrux, for WaveCrux
PICS=1 bash 2.sim/run-sim.sh     # also draw the pictures of 0.doc (Python 3, matplotlib)
SEED=7 bash 2.sim/run-sim.sh     # other bytes, timing, baud errors and register start values
UART_BAUD=2000000 bash 2.sim/run-sim.sh   # the bonus: all of it at 2 Mbaud
BUGS=1 bash 2.sim/run-sim.sh     # also the planted bug: it must be caught
```

The bench, [`tb_lab_7.sv`](2.sim/tb_lab_7.sv), plays the PC. Its sender times every bit in ns, at 115200 baud or off by a few per cent. Its checker reads `uart_tx` every clock: each bit exactly 938 clocks, no edge inside a bit, start 0, stop 1.

**Waves.** `2.sim/tb_lab_7.wavecrux` opens in [WaveCrux](https://wavecrux.app) (File > Open) on the first byte of the hello line, `H` (0x48). The start bit pulls `uart_rx` low. `u_rx.sample` pulses in the middle of each bit, and `u_rx.shift` fills, the newest bit on top. After the stop bit, `rx_valid` writes the byte into the FIFO (`u_fifo.wp` steps), `tx_take` takes it at once, and `uart_tx` sends it back. The next byte, `e`, is already on its way in.

The session also decodes both lines with WaveCrux's UART decoder (115200 8N1): the lane under the rows and the Transactions panel list the bytes.

<div align="center">
  <img alt="WaveCrux view of the first bytes, 20 to 210 µs: uart_rx with the start bit of H, u_rx.sample in the middle of each bit, u_rx.shift filling to 0x48, rx_valid, the FIFO pointers, tx_take, and uart_tx sending the echo. The UART decoder lane and the Transactions table list the bytes of each line, RX and TX; the two red rows are the bench's framing-error tests" width="100%" src="0.doc/tb_lab_7-wavecrux.png">
</div>

| Test | What must happen |
|---|---|
| hello | two lines at 115200 come back, byte for byte |
| baud error | lines at -4, -2, +2, +4 %, and 48 random bytes (all but 0x02, 0x03, the stream's commands) at random errors within ±4 %: all come back |
| too fast | 'U' at +7 %: must **not** come back right |
| framing | a byte with a 0 stop bit, and a 30-bit break: one framing error each, no byte; LED4 lights, S1 clears it |
| glitch | the line low for 100 ns: no byte, no error |
| FIFO | S2 pauses; 20 bytes: full at 16 (LED3), 4 lost (LED5); S2 again: the 16 come back to back, then empty |
| stream (the bonus) | Ctrl-B 3 2: bursts of 3 packets, gaps of 2; Ctrl-B 0 0: back to back. Every byte checked, every frame's start to the clock (the gap: 17 byte times from start to start); Ctrl-C stops at a packet's end; then the echo works again. `uart-speed.py` reads the same bytes, as on the board |

Board (Gowin EDA 1.9.12, on a Windows path):

```sh
cd 1.gowin
gw_sh run-gowin.tcl                                 # -> impl/pnr/lab_7.fs; fails if timing is missed
openFPGALoader -b tangnano20k impl/pnr/lab_7.fs     # or the Gowin Programmer
```

Then type in [Tera Term](../../6.build/README.md#console), 115200 baud 8N1, on the BL616's port: every key comes back.

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.38.0, Gowin EDA 1.9.12.04, 2026-12-11 (the benches: 2026-12-15); the bonus: JanusHDL 0.39.0, OSS CAD Suite 2026-12-09, 2026-12-17:

| Check | Result |
|---|---|
| Verilator lint of `lab_7` | clean, at 115200 and 2 Mbaud |
| `tb_lab_7`, Verilator, seeds 1 to 4: 204 bytes, every TX bit checked to the clock | ✅ |
| `tb_lab_7`, JanusHDL `--strict --xprop merge` | ✅ |
| `tb_lab_7` with the stream test, Verilator and JanusHDL, at 115200 and at 2 Mbaud: 216 bytes in, 385 frames back | ✅ ✅ |
| `uart-speed.py` reads the bench's stream: 12 packets | 0 lost, 0 junk |
| +7 %: 'U' comes back as | 0x95 (wrong, as it must be), at both rates |
| eduBOS5 `run-lint.sh`, all phases incl. CDC (`checkrtl`) and `init`; `run-format.sh --check`; LintCrux | 0 findings; clean; clean (with the bonus too) |
| Gowin, timing | met: 108 MHz, Fmax 116.7 MHz (2 Mbaud: 143.8, 3 Mbaud: 128.2; before the bonus: 154.5) |
| Gowin, resources | 523 logic (454 LUT, 57 ALU, 2 RAM16 for the FIFO), 274 registers (10 in the I/O blocks), 1 PLL; 2 Mbaud: 490 logic, 262 registers. Before the bonus: 246 logic (212 LUT, 22 ALU), 157 registers |
| Apicula (seed 4, in `run-apicula.sh`), timing | met: Fmax 112.8 MHz (2 Mbaud: 122.1, 3 Mbaud: 115.9; before the bonus: 122.9) |
| Apicula, resources | 867 LUT4, 220 ALU, 281 DFF, 2 RAM16SDP4 for the FIFO (LUT RAM, as in Gowin); 2 Mbaud: 715 LUT4, 208 ALU, 269 DFF. Before the bonus: 417, 114, 163 |
| board: echo at 115200 and 2 Mbaud; `uart-speed.py` sweep at 1, 2, 3 Mbaud | 🟠 pending |

Planted bug, to show the stream test catches it:

<img src="../../0.doc/images/caught.svg" height="16" alt="caught"> caught: a known bug (planted, or an older version) made the bench fail, as it must.

| `STREAM_BUG` | The bug | The bench (`BUGS=1`) |
|---|---|---|
| 1 | the gap forgets the frame still on the line: one byte too short | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> "stream: clocks from frame 23 to 24: 8640, want 9180" (2 Mbaud) |

**Status:** simulated; board test pending.

## Bonus: 2 Mbaud, and the fastest way to the PC

115200 is the polite speed. The BL616 takes far more: [opl3-tang20k](https://github.com/carlosbravoa/opl3-tang20k), by Carlos B ([@carlosbravoa](https://github.com/carlosbravoa)), drives an FM synth on this very board from the PC at **2,000,000 baud**, 8N1. The other way, he found the bridge the bottleneck: about 82 kB/s to the PC. How fast can *your* FPGA talk to the PC?

<div align="center">
  <img alt="The path from the FPGA to the PC. The FPGA, lab_7: uart_stream makes packets, uart_tx sends them at 54 clocks a bit; Ctrl-B burst gap starts it, Ctrl-C stops it. Pin 69 carries 2 Mbaud, 200 kB/s, to the BL616, Sipeed's firmware: UART in, a buffer of unpublished size, USB out as an FT2232. USB to the PC, reported about 80 kB/s: the FTDI driver, a COM port, uart-speed.py checks every byte. A call-out: no RTS/CTS between them, so the FPGA cannot see the buffer fill; faster than the USB side drains it, and bytes are lost. Below: a packet of 8 bytes, seq bytes 0 to 3, then 55, AA, FF and a sum; and bursts of B packets with gaps of G packets of idle line, on average the line rate times B over B plus G" width="100%" src="0.doc/lab7-fast-path.png">
</div>

### 2 Mbaud: one parameter

`lab_7`'s **`UART_BAUD`** sets the rate. Its default, `UART_BAUD_DEFAULT` in [`lab_7_pkg`](1.gowin/src/lab_7_pkg.sv), is 115200. The name, the default in the package and the check come from the UART of our Elreg-Phase2 project, which builds at the same rates. 108 MHz / 2,000,000 is **54 clocks a bit, exact**. A rate that is not a whole number of clocks a bit stops the build (115200 is let through, rounded: challenge 2):

<table>
<tr><th><sub>Rate</sub></th><th><sub>108 MHz / rate</sub></th><th><sub>BIT_CLKS</sub></th><th><sub>Rate error</sub></th><th><sub>1 clock of a bit</sub></th><th><sub>8N1 kB/s</sub></th><th><sub>Builds</sub></th></tr>
<tr><td><sub>115200</sub></td><td><sub>937.5</sub></td><td><sub>938</sub></td><td><sub>rounded: challenge 2</sub></td><td><sub>0.1 %</sub></td><td><sub>11.5</sub></td><td><sub>✅ the default</sub></td></tr>
<tr><td><sub>921600</sub></td><td><sub>117.19</sub></td><td><sub></sub></td><td><sub></sub></td><td><sub></sub></td><td><sub>92</sub></td><td><sub>❌ not whole</sub></td></tr>
<tr><td><sub>1 M</sub></td><td><sub>108</sub></td><td><sub>108</sub></td><td><sub>0</sub></td><td><sub>0.9 %</sub></td><td><sub>100</sub></td><td><sub>✅</sub></td></tr>
<tr><td><sub>1.5 M</sub></td><td><sub>72</sub></td><td><sub>72</sub></td><td><sub>0</sub></td><td><sub>1.4 %</sub></td><td><sub>150</sub></td><td><sub>✅</sub></td></tr>
<tr><td><sub><b>2 M</b></sub></td><td><sub>54</sub></td><td><sub>54</sub></td><td><sub>0</sub></td><td><sub>1.9 %</sub></td><td><sub>200</sub></td><td><sub>✅ the bonus</sub></td></tr>
<tr><td><sub>3 M</sub></td><td><sub>36</sub></td><td><sub>36</sub></td><td><sub>0</sub></td><td><sub>2.8 %</sub></td><td><sub>300</sub></td><td><sub>✅ the PC's top</sub></td></tr>
</table>

4, 6 and 12 Mbaud divide 108 MHz too, but the PC can't ask for them: an emulated FT2232 of the older kind (below) tops out at 3 Mbaud. What changes at 2 Mbaud:

- **The divider is exact:** no drift from our side at all. Only the BL616's own clock error is left.
- **Less room in the middle:** the receiver catches the start edge within one clock. At 938 clocks a bit that is 0.1 % of a bit; at 54 it is 1.9 %, gone from the margin of every sample. The bench's ±4 % still passes.
- **The FIFO drains in 80 µs:** a byte every 5 µs. Paused with S2, one paste fills it. A CPU on `uart_getc` must look every 5 µs or keep a deeper FIFO.
- **The PC:** in Tera Term, Setup > Serial port, type 2000000 into Speed; in Python, `serial.Serial("COM4", 2000000)`. In Windows' Device Manager, the port's Advanced settings have a Latency Timer (16 ms): 1 ms makes the echo snappier, if the BL616 follows it.
- **A long paste:** the echo comes back at 200 kB/s, more than the bridge passes to the PC (next part). Typing is fine; a pasted file loses bytes on the way back.

```sh
cd 1.gowin && gw_sh run-gowin.tcl 2000000    # -> impl/lab_7_2000000/impl/pnr/lab_7_2000000.fs
PARAMS="UART_BAUD=2000000" bash 3.apicula/run-apicula.sh   # open tools: 3.apicula/build/lab_7.fs
UART_BAUD=2000000 bash 2.sim/run-sim.sh      # the bench at 2 Mbaud
```

Or set `UART_BAUD_DEFAULT` in `lab_7_pkg.sv`: one line, and every flow builds at that rate.

### How fast to the PC? The stream test

Send **Ctrl-B**, then two bytes, **B** and **G**: [`uart_stream`](1.gowin/src/uart_stream.sv) sends packets (8 bytes: a counter, 55 AA FF, a checksum) in bursts of B packets, with G packets of idle line between bursts. **Ctrl-C** stops it at the end of a packet. While it runs, the echo rests (so 0x02 and 0x03 are commands now, not echoed).

[`4.host/uart-speed.py`](4.host/uart-speed.py) runs it from the PC (Python 3, `pip install pyserial`): it starts a stream, reads it for 3 s, checks every byte, and prints kB/s. With no `--burst`, it sweeps the pacing, from back to back down to a fifth of the line:

```sh
python 4.host/uart-speed.py --port COM4 --baud 2000000                     # the sweep, about 40 s
python 4.host/uart-speed.py --port COM4 --baud 2000000 --burst 8 --gap 12  # one pacing
```

**What to expect** (a prediction from published reports; 🟠 until the board test):

- **USB is not the limit.** Full-speed USB bulk carries about 1 MB/s; the slowest real FT2232 runs 3 Mbaud. Two projects on this board found about **80 kB/s** to the PC: 82 kB/s at 2 Mbaud ([opl3-tang20k](https://github.com/carlosbravoa/opl3-tang20k)), 78 kB/s at 921600 ([m20-core](https://github.com/the-parts-bin/m20-core)). So the cap is the BL616 firmware's path from its UART to USB.
- **3 Mbaud is the PC's top.** The BL616 looks like an FT2232 (`0403:6010`). The older FT2232C/D makes its rate from 3 MHz: 3 MHz / n, with 3 M and 2 M as special cases ([FTDI AN_120](https://www.ftdichip.com/old2020/support/Documents/AppNotes/AN_120_Aliasing_VCP_Baud_Rates.pdf)); Sipeed's BL702 debugger, its cousin, emulates exactly that one ([RV-Debugger-BL702](https://github.com/sipeed/RV-Debugger-BL702)). m20-core reads 3 Mbaud *to* the board fine, but "3000000 baud doesn't work in that direction at all".
- **No flow control.** Pins 69 and 70 are all the UART has; no RTS/CTS. The FPGA can't tell when the BL616's buffer is full, so a long back-to-back stream above the cap loses bytes ("the BL616 bridge drops bytes from long streams to the PC", m20-core).
- **So pace it:** bursts with gaps, at most about 80 kB/s on average, each burst short enough for the BL616's buffer. At 2 Mbaud, B = 8, G = 12 gives 80 kB/s. The sweep's B = 1, 32, 128 runs at the same average show how long a burst may be.
- **Always read:** a BL616 that sends to a PC nobody reads can hang, UART and JTAG, until you unplug the board (m20-core). The script stops the stream and reads to the end, every time.

<table>
<tr><th><sub>Rate</sub></th><th><sub>Line</sub></th><th><sub>Predicted to the PC, error-free</sub></th><th><sub>Board</sub></th></tr>
<tr><td><sub>115200</sub></td><td><sub>11.5 kB/s</sub></td><td><sub>11.5 kB/s, back to back</sub></td><td><sub>🟠</sub></td></tr>
<tr><td><sub>1 M</sub></td><td><sub>100 kB/s</sub></td><td><sub>about 80 kB/s, paced</sub></td><td><sub>🟠</sub></td></tr>
<tr><td><sub>2 M</sub></td><td><sub>200 kB/s</sub></td><td><sub>about 80 kB/s, paced (B 8, G 12)</sub></td><td><sub>🟠</sub></td></tr>
<tr><td><sub>3 M</sub></td><td><sub>300 kB/s</sub></td><td><sub>may not work at all (m20-core)</sub></td><td><sub>🟠</sub></td></tr>
</table>

## Try it yourself

1. An echo: every key you type comes back in capitals. (Hint: [`lab_7.sv`](1.gowin/src/lab_7.sv) marks the spot.)
2. 108 MHz / 115200 is 937.5, not a whole number. How far off is the baud rate, and how much error can a UART take before bytes go wrong? Then test your answer: `send_byte` in the bench takes any error.
3. Set `FIFO_DEPTH` to 4, rebuild, and paste a long line into the terminal while paused. What comes back?
4. Add a parity bit (8E1): the transmitter sends it, the receiver checks it. Set your terminal to "even", and light an LED on a bad byte.
5. **Bold:** a tiny command line on the board: `led 3 on`, `time`, `help`. In hardware, or in C on eduSOC's CPU.
6. **Bonus:** run the sweep on your board at 1, 2 and 3 Mbaud. Which pacing wins, and how long may a burst be? Then make a pasted file come back whole at 2 Mbaud: what must the echo do?

## Go further

- [UART](https://en.wikipedia.org/wiki/Universal_asynchronous_receiver-transmitter) and [RS-232](https://en.wikipedia.org/wiki/RS-232), the cable standard it grew up on.
- [Serial Communication](https://learn.sparkfun.com/tutorials/serial-communication) (SparkFun): framing, baud rates, wiring, with pictures.
- [Metastability](https://en.wikipedia.org/wiki/Metastability_(electronics)): why a pin from outside needs a synchronizer.
- [Circular buffer](https://en.wikipedia.org/wiki/Circular_buffer): the ring behind every FIFO.

[Next: 8. TetriSaraj on bare metal >](../08.TetriSaraj-Bare/README.md): the game, on bare metal.<!-- nav -->

-----------
#### End-of-Document
