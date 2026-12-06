[Back to **eduBOS5**](../../README.md)

# SPI master (planned)

The fast, simple serial bus: a clock, data out, data in, a chip select. Here it talks to the board's SPI flash, the chip that holds the FPGA's bitstream.

**Hardware:** eduSOC's `spi_master.sv`.
- a shift register that sends and receives at the same time (full duplex);
- the clock divider, clock polarity and phase (the four SPI modes);
- chip select framing a command.

**Software:** the flash driver (`flash.c`): read the JEDEC ID, read data, erase a sector, program a page; and refuse to erase the bitstream.

**The real-life concept:** command/address/data protocols, and protecting what must not be overwritten.

-----------
#### End-of-Document
