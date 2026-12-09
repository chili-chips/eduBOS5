[Back to **eduBOS5**](../../README.md)

# UART (planned)

Two wires, no clock between them, and still every bit lands in the right place. The trick: both ends agree on the speed, and the receiver listens in the middle of each bit.

**What you'll build:** the serial port that lets eduSOC talk to your PC: type on the console, see the board answer.

**Where it lives:** GPS modules, Bluetooth modules and the debug headers on routers and many other boards speak exactly this. The speed unit, the baud, is named after Émile Baudot, a telegraph pioneer of the 1870s.

## How it works

**Hardware:** eduSOC's [`uart.sv`](../../2.rtl/1.lib/uart.sv), 115200 baud, 8N1, on the BL616's USB-serial port.
- a baud-rate divider from the 108 MHz clock;
- start bit, 8 data bits, stop bit;
- the receiver: a synchronizer on RX, the start edge, then a sample in the middle of each bit;
- a FIFO, so the CPU need not catch every byte at once.

**Software:** `uart_putc`, `uart_getc` in `5.build/sw/edusoc.h`: polling a busy flag, popping a byte.

**The real-life concept:** asynchronous serial links (and why both ends must agree on the speed); a signal from outside the chip's clock domain.

## Try it yourself

1. An echo: every key you type comes back in capitals.
2. 108 MHz / 115200 is 937.5, not a whole number. How far off is the baud rate, and how much error can a UART take before bytes go wrong?
3. Bold: a tiny command line on the board: `led 3 on`, `time`, `help`.

## Go further

- [UART](https://en.wikipedia.org/wiki/Universal_asynchronous_receiver-transmitter) and [RS-232](https://en.wikipedia.org/wiki/RS-232), the cable standard it grew up on.
- [Serial Communication](https://learn.sparkfun.com/tutorials/serial-communication) (SparkFun): framing, baud rates, wiring, with pictures.

-----------
#### End-of-Document
