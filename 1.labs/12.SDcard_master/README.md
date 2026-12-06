[Back to **eduBOS5**](../../README.md)

# SD card master (planned)

Files from a microSD card: blocks in the hardware, a file system in the software.

**Hardware:** eduSOC's `sd_card.sv`, in both modes the card supports:
- SPI mode: one data line, the simplest start;
- the SD bus: 4 data lines, CRC7 on commands, CRC16 on data.

**Software:** the card driver (`sd.c`): the start-up sequence (CMD0, CMD8, ACMD41), then 512-byte block reads and writes; and the simplest FAT (`fat.c`): find a file in the root directory and read it.

**The real-life concept:** layers: a block device under a file system, and what a CRC is for.

-----------
#### End-of-Document
