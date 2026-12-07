[Back to **eduBOS5**](../../README.md)

# SDRAM (planned)

Block RAM is fast but small: 828 Kbit on the GW2AR-18. The chip package also holds 64 Mbit of SDRAM: 80 times more, but it needs a controller, and it makes you wait. The wave tables of [18.soundsprites](../18.soundsprites), the sound samples of [19.soundblaster](../19.soundblaster), the sprite images of [20.videosprites](../20.videosprites) and the RTOS's task stacks all want it.

**Hardware:** eduSOC's `sdram_ctrl.sv`.
- rows, columns, banks: open a row (ACTIVATE), read or write in it, close it (PRECHARGE);
- latencies: CAS latency, row-to-column delay; a read answers clocks later, not at once;
- refresh: every row must be read again within 64 ms, or the data fades: the controller steals time for it;
- the power-up sequence and the mode register;
- bursts: one row opened, many words moved.

**Software:** a memory test (walking ones, address-in-address, random), then a speed test: sequential vs random access, and why they differ so much.

**The real-life concept:** the memory hierarchy: small and fast vs big and slow; latency vs bandwidth; why caches exist.

**Next:** [13.solid-storage](../13.solid-storage): memory that keeps its data with the power off.

-----------
#### End-of-Document
