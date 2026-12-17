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
| baud error | lines at -4, -2, +2, +4 %, and 48 random bytes at random errors within ±4 %: all come back |
| too fast | 'U' at +7 %: must **not** come back right |
| framing | a byte with a 0 stop bit, and a 30-bit break: one framing error each, no byte; LED4 lights, S1 clears it |
| glitch | the line low for 100 ns: no byte, no error |
| FIFO | S2 pauses; 20 bytes: full at 16 (LED3), 4 lost (LED5); S2 again: the 16 come back to back, then empty |

Board (Gowin EDA 1.9.12, on a Windows path):

```sh
cd 1.gowin
gw_sh run-gowin.tcl                                 # -> impl/pnr/lab_7.fs; fails if timing is missed
openFPGALoader -b tangnano20k impl/pnr/lab_7.fs     # or the Gowin Programmer
```

Then type in [Tera Term](../../6.build/README.md#console), 115200 baud 8N1, on the BL616's port: every key comes back.

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.38.0, Gowin EDA 1.9.12.04, 2026-12-11 (the benches: 2026-12-15):

| Check | Result |
|---|---|
| Verilator lint of `lab_7` | clean |
| `tb_lab_7`, Verilator, seeds 1 to 4: 204 bytes, every TX bit checked to the clock | ✅ |
| `tb_lab_7`, JanusHDL `--strict --xprop merge` | ✅ |
| +7 %: 'U' comes back as | 0x95 (wrong, as it must be) |
| eduBOS5 `run-lint.sh`, all phases incl. CDC (`checkrtl`); `run-format.sh --check`; LintCrux | 0 findings; clean; clean |
| Gowin, timing | met: 108 MHz, Fmax 154.5 MHz |
| Gowin, resources | 246 logic (212 LUT, 22 ALU, 2 RAM16 for the FIFO), 157 registers (10 in the I/O blocks), 1 PLL |

**Status:** simulated; board test pending.

## Try it yourself

1. An echo: every key you type comes back in capitals. (Hint: [`lab_7.sv`](1.gowin/src/lab_7.sv) marks the spot.)
2. 108 MHz / 115200 is 937.5, not a whole number. How far off is the baud rate, and how much error can a UART take before bytes go wrong? Then test your answer: `send_byte` in the bench takes any error.
3. Set `FIFO_DEPTH` to 4, rebuild, and paste a long line into the terminal while paused. What comes back?
4. Add a parity bit (8E1): the transmitter sends it, the receiver checks it. Set your terminal to "even", and light an LED on a bad byte.
5. **Bold:** a tiny command line on the board: `led 3 on`, `time`, `help`. In hardware, or in C on eduSOC's CPU.

## Go further

- [UART](https://en.wikipedia.org/wiki/Universal_asynchronous_receiver-transmitter) and [RS-232](https://en.wikipedia.org/wiki/RS-232), the cable standard it grew up on.
- [Serial Communication](https://learn.sparkfun.com/tutorials/serial-communication) (SparkFun): framing, baud rates, wiring, with pictures.
- [Metastability](https://en.wikipedia.org/wiki/Metastability_(electronics)): why a pin from outside needs a synchronizer.
- [Circular buffer](https://en.wikipedia.org/wiki/Circular_buffer): the ring behind every FIFO.

[Next: 8. TetriSaraj on bare metal >](../08.TetriSaraj-Bare/README.md): the game, on bare metal.<!-- nav -->

-----------
#### End-of-Document
