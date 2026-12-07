[Back to **eduBOS5**](../../README.md)

# SPI master (planned)

The fast, simple serial bus: a clock, data out, data in, a chip select. Here it talks to the board's SPI flash, the chip that holds the FPGA's bitstream.

**Hardware:** eduSOC's `spi_master.sv`.
- a shift register that sends and receives at the same time (full duplex);
- the clock divider, clock polarity and phase (the four SPI modes);
- chip select framing a command.

**Software:** read the flash's JEDEC ID (who made it, how big it is), then read data from it. Erasing and writing come in [13.solid-storage](../13.solid-storage).

**The real-life concept:** command/address/data protocols.

-----------
#### End-of-Document
