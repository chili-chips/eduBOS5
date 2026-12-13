[< Prev: 9. TetriSaraj on an RTOS (WIP)](../09.TetriSaraj-RTOS/README.md) · [Back to **eduBOS5**](../../README.md)<!-- nav -->

# SPI master (planned)

There is a chip on your board that knows its maker's name and its own size, and will tell you if you ask in the right way. It's the flash that holds the FPGA's bitstream.

**What you'll build:** the fast, simple serial bus: a clock, data out, data in, a chip select. With it you read the flash's ID and its contents.

**Where it lives:** Motorola built SPI into its microcontrollers in the early 1980s. Today it connects displays, sensors and SD cards, and since the mid-2000s a PC's BIOS has lived in an SPI flash chip.

## How it works

**Hardware:** eduSOC's `spi_master.sv`.
- a shift register that sends and receives at the same time (full duplex);
- the clock divider, clock polarity and phase (the four SPI modes);
- chip select framing a command.

**Software:** read the flash's JEDEC ID (who made it, how big it is), then read data from it. Erasing and writing come in [13.solid-storage](../13.solid-storage).

**The real-life concept:** command/address/data protocols.

## Try it yourself

1. Read the JEDEC ID and look the maker up in the flash's datasheet.
2. Find the start of the bitstream in the flash, and print its first bytes.
3. Bold: read the flash as fast as the bus allows. What limits the clock: the flash, the wires or your divider?

## Go further

- [Serial Peripheral Interface](https://en.wikipedia.org/wiki/Serial_Peripheral_Interface): the modes, daisy chains, Quad SPI.
- [SPI tutorial](https://learn.sparkfun.com/tutorials/serial-peripheral-interface-spi) (SparkFun), with timing pictures.

[Next: 11. I2C master >](../11.I2C_master/README.md)<!-- nav -->

-----------
#### End-of-Document
