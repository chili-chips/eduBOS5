[Back to **eduBOS5**](../../README.md)

# Solid storage (planned)

Memory that keeps its data with the power off. First the on-board SPI flash, then the microSD card: the same idea, two sizes.

## 1. The on-board SPI flash

The flash that holds the FPGA's bitstream has room to spare. [10.SPI_master](../10.SPI_master) taught the bus; this lab uses the flash as storage.

**Hardware:** eduSOC's `spi_master.sv` to the flash.

**Software:** the flash driver (`flash.c`):
- erase a sector: every bit back to 1; programming can only turn bits to 0, so a change means erase, then write;
- program a page: 256 bytes at most per command, then wait until the chip is done;
- a small store in a sector of its own: settings, high scores; written again only when they change;
- refuse to erase the bitstream.

**The real-life concept:** flash is not RAM: erase blocks, a limited number of erase cycles (wear), and why SSDs and USB sticks spread their writes.

## 2. The microSD card

Thousands of times more space, removable, and readable on a PC.

**Hardware:** eduSOC's `sd_card.sv`, in both modes the card supports:
- SPI mode: one data line, the simplest start;
- the SD bus: 4 data lines, CRC7 on commands, CRC16 on data.

**Software:** the card driver (`sd.c`): the start-up sequence (CMD0, CMD8, ACMD41), then 512-byte block reads and writes; and the simplest FAT (`fat.c`): find a file in the root directory and read it.

**The real-life concept:** layers: a block device under a file system, and what a CRC is for.

-----------
#### End-of-Document
