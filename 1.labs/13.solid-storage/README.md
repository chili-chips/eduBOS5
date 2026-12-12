[< Prev: 12. SDRAM](../12.SDRAM/README.md) · [Back to **eduBOS5**](../../README.md)<!-- nav -->

# Solid storage (planned)

Flash memory got its name because erasing it reminded a colleague of its inventor of a camera flash: a whole block wiped at once. Learn to live with that, and your high scores survive the power going off.

**What you'll build:** storage that keeps its data with the power off. First the on-board SPI flash, then the microSD card: the same idea, two sizes. At the end, your board reads a file you copied onto the card from your PC.

**Where it lives:** Fujio Masuoka invented flash at Toshiba in 1980. It is in every phone, USB stick, SSD and camera card now, and the FAT file system you read here is the one the SD standard picks for cards up to 32 GB.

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

**Software:** the card driver (`sd.c`): the start-up sequence (CMD0, CMD8, ACMD41), then 512-byte block reads (writes: a challenge; the SD bus host of eduSOC never drives D0-D3); and the simplest FAT (`fat.c`): find a file in the root directory and read it.

**The real-life concept:** layers: a block device under a file system, and what a CRC is for.

## Try it yourself

1. Save TetriSaraj's high score in the flash, so it survives a power cycle.
2. Count the erases of your settings sector. At 100 000 erase cycles (a common rating), how long would it last if you saved once a second?
3. Bold: show a picture from a file on the microSD card on the screen.

## Go further

- [Flash memory](https://en.wikipedia.org/wiki/Flash_memory) and [wear leveling](https://en.wikipedia.org/wiki/Wear_leveling).
- [SD card](https://en.wikipedia.org/wiki/SD_card) and [FAT](https://en.wikipedia.org/wiki/File_Allocation_Table).

[Next: 14. I2S master >](../14.I2S_master/README.md)<!-- nav -->

-----------
#### End-of-Document
