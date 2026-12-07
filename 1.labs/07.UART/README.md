[Back to **eduBOS5**](../../README.md)

# UART (planned)

The serial port: how eduSOC talks to your PC, one bit at a time, with no clock wire.

**Hardware:** eduSOC's [`uart.sv`](../../2.rtl/1.lib/uart.sv), 115200 baud, 8N1, on the BL616's USB-serial port.
- a baud-rate divider from the 108 MHz clock;
- start bit, 8 data bits, stop bit;
- the receiver: a synchronizer on RX, the start edge, then a sample in the middle of each bit;
- a FIFO, so the CPU need not catch every byte at once.

**Software:** `uart_putc`, `uart_getc` in `5.build/sw/edusoc.h`: polling a busy flag, popping a byte.

**The real-life concept:** asynchronous serial links (and why both ends must agree on the speed); a signal from outside the chip's clock domain.

-----------
#### End-of-Document
