[Back to **eduBOS5**](../../README.md)

# SDRAM (planned)

Block RAM is fast but small: 828 Kbit on the GW2AR-18. The chip package also holds 64 Mbit of SDRAM: 80 times more, but it needs a controller, and it makes you wait. The next lab's sprite images, the sound samples of [15.soundblaster](../15.soundblaster) and the RTOS's task stacks all want it.

**Hardware:** eduSOC's `sdram_ctrl.sv`.
- rows, columns, banks: open a row (ACTIVATE), read or write in it, close it (PRECHARGE);
- latencies: CAS latency, row-to-column delay; a read answers clocks later, not at once;
- refresh: every row must be read again within 64 ms, or the data fades: the controller steals time for it;
- the power-up sequence and the mode register;
- bursts: one row opened, many words moved.

**Software:** a memory test (walking ones, address-in-address, random), then a speed test: sequential vs random access, and why they differ so much.

**The real-life concept:** the memory hierarchy: small and fast vs big and slow; latency vs bandwidth; why caches exist.

**Next:** [17.sprites](../17.sprites): sprite images in the SDRAM, fetched ahead of the screen.

-----------
#### End-of-Document
