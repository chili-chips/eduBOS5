[< Prev: 11. I2C master](../11.I2C_master/README.md) · [Back to **eduBOS5**](../../README.md)<!-- nav -->

# SDRAM (planned)

This memory forgets. Each bit is a tiny charge in a capacitor that leaks away, so every row must be read and written back about every 64 ms, forever, or your data fades.

**What you'll build:** a controller for the 64 Mbit SDRAM in the chip package, 80 times more than the 828 Kbit of block RAM on the GW2AR-18. More room, but it needs a controller, and it makes you wait. The wave tables of [18.soundsprites](../18.soundsprites), the sound samples of [19.soundblaster](../19.soundblaster), the sprite images of [20.videosprites](../20.videosprites) and the RTOS's task stacks all want it.

**Where it lives:** the RAM in your PC, phone and game console is DRAM too, built on the one-transistor cell Robert Dennard invented at IBM in 1966. Its descendants (DDR, LPDDR, GDDR) still open rows, wait and refresh.

## How it works

**Hardware:** eduSOC's `sdram_ctrl.sv`.
- rows, columns, banks: open a row (ACTIVATE), read or write in it, close it (PRECHARGE);
- latencies: CAS latency, row-to-column delay; a read answers clocks later, not at once;
- refresh: every row must be read again within 64 ms, or the data fades: the controller steals time for it;
- the power-up sequence and the mode register;
- bursts: one row opened, many words moved.

**Software:** a memory test (walking ones, address-in-address, random), then a speed test: sequential vs random access, and why they differ so much.

**The real-life concept:** the memory hierarchy: small and fast vs big and slow; latency vs bandwidth; why caches exist.

## Try it yourself

1. Fill the SDRAM with a pattern and read it back.
2. Time a sequential read and a random one. How many times slower is random?
3. Bold: stop the refresh and see how long your data lasts. (On a real chip it often survives longer than 64 ms: why must a design never count on that?)

## Go further

- [SDRAM](https://en.wikipedia.org/wiki/Synchronous_dynamic_random-access_memory) and [DRAM](https://en.wikipedia.org/wiki/Dynamic_random-access_memory).
- [What every programmer should know about memory](https://lwn.net/Articles/250967/) (Ulrich Drepper, LWN, 2007): the classic, from the cell to the cache.

[Next: 13. Solid storage >](../13.solid-storage/README.md): memory that keeps its data with the power off.<!-- nav -->

-----------
#### End-of-Document
