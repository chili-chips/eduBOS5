[< Prev: Soundsprites lab 1: a voice](../LAB_1---Voice/README.md) · [Back to **Soundsprites**](../README.md) · [Next: Soundsprites lab 3: a MOD player >](../LAB_3---ModPlayer/README.md)<!-- nav -->

# Soundsprites lab 2: fetch ahead

Block RAM answers the next clock, but the chip has only 46 of them, 2 KB each. The SDRAM holds 8 MB: minutes of sound. It answers in 74 ns or more, longer if it is refreshing or must open another row. A voice cannot wait that long in the middle of its 8 clocks. So it doesn't: its samples are read before they are due.

## A FIFO a voice

[`synth_wavetable`](../../../2.rtl/1.lib/synth/synth_wavetable.sv) is two machines that meet at a FIFO per voice, 16 samples deep:

- **the fetcher** takes the voices in turn. A voice with room for two more samples gets a word, 32 bits, two samples. Its address follows the voice's recording: past `loop_end` it goes back to `loop_start`, so the FIFO holds the samples in the order they play.
- **the datapath** ([step 1](../LAB_1---Voice/README.md)) reads only the FIFO: its first two samples, the line, and then it drops the ones the step went past.

The memory is anything with a request and an answer: `mem_vld` and the address, held until `mem_rdy` comes with the word. [`wave_mem`](../1.gowin/src/wave_mem.sv) puts either memory behind it: [`wave_rom`](../1.gowin/src/wave_rom.sv) in block RAM, or lab 12's [`sdram_ctrl`](../../../2.rtl/1.lib/sdram/sdram_ctrl.sv), as eduSOC sets it (open rows, lazy refresh, banks interleaved). At power-up its loader copies the 4096 samples from block RAM into the SDRAM. S2 then switches between the two, between two requests.

The FIFOs are one memory, 8 × 16 words of 16 bits, 2 Kbit. 128 words deep is past LUT RAM's 64, so it is one block RAM, in both tools. Each clock it writes or reads, never both: the fetcher waits the two clocks the datapath reads. So no tool has to build read-first logic around it.

<div align="center">
  <img alt="Fetch ahead. The SDRAM answers a word of 2 samples in about 10 clocks, at most 17 when it refreshes or opens a row. The fetcher, round robin over the voices, asks for a word for the next voice with room, and after the loop's end goes back to its start. Each of the 8 voices has a FIFO of 16 samples, filled to different levels. The datapath, each sample, voice after voice, takes the first two samples of its FIFO, the line, the gain, then drops the samples the step went past. Below: a sample's 4480 clocks as a bar: the SDRAM busy a few percent of them with 8 voices at the top step, the datapath 64 clocks. A table of the measured clocks a word, longest answer, memory busy share and clocks a sample, for block RAM with 8 voices and the SDRAM with 4 and 8" width="100%" src="../0.doc/lab18-fetch.png">
</div>

## When the FIFO runs short

The datapath needs at least the samples its step will use: s[i], s[i+1] and the ones the step skips. If the FIFO has fewer, and more are coming, the datapath **waits** (`stall`). The sample comes later, but it is the same sample: the bench checks every one against the model, with block RAM, with the SDRAM, and with S2 pressed during the tune. The I2S FIFO (32 samples) absorbs the delay; a click would show on LED5.

At the start of a note the FIFO is empty, so the first sample always waits a few words. After that, the fetcher keeps ahead: a sample takes far less than its 4480 clocks.

## The budget

A voice at step s uses s samples a sample: s/2 words. At the top step, 7.999, that is 4 words a voice a sample. The bench plays all voices at that step for 2000 samples, restarts voice 0 every 40 (an empty FIFO again), and counts:

| Memory, voices | Words a sample | Clocks a word | Longest answer | Memory busy | A sample, at most, with the waits |
|---|---|---|---|---|---|
| block RAM, 8 | 32.0 | 2.0 | 2 | 1.4% | 338 clocks |
| SDRAM, 4 | 16.0 | 10.1 | 17 | 3.6% | 324 clocks |
| SDRAM, 8 | 32.0 | 9.6 | 17 | 6.8% | 624 clocks |

An SDRAM word costs about 10 clocks; a voice at the top step needs 4 of them a sample, and 8 clocks of the datapath. 4480 clocks would fit about **96 voices**. We play 8: the SDRAM stays free 93% of the time, room for the CPU and the video beside them. Fewer voices, or lower steps, cost less: a voice at step 1.0 needs half a word a sample.

To fit more, cut the clocks a word. Reading 2 or 4 words in a burst, one row opened for all, could halve them; lab 12's controller reads one word a request.

## The bench

[`tb_wavetable`](../2.sim/tb_wavetable.sv) runs with the SDRAM model of [`5.sim/0.models`](../../../5.sim/0.models) (timing checks included; its errors must be 0), for 4 and for 8 voices, and once with block RAM. Every sample must equal the model's in all three: the memory changes the time, never the sound. The budget test prints the table above.

[`tb_lab_18`](../2.sim/tb_lab_18.sv) does it for the whole chip: it presses S2 during the tune, and checks that samples came from both memories and that every one matched.

## Try it yourself

1. Make the FIFOs 8 samples deep (`synth_wavetable`'s `FIFO_AW`, 4 in [`lab_18`](../1.gowin/src/lab_18.sv), to 3). Does the bench still pass? Does anything wait longer?
2. Count the words a voice at step 1.0 needs a second. How many such voices could the SDRAM feed, at 10 clocks a word?
3. The fetcher asks for the next voice with room, in turn. What would go wrong if it always asked for the emptiest FIFO first?

## Build and run

This step uses lab 18's chip: [build and run it](../README.md#run-it).

[Next: Soundsprites lab 3: a MOD player >](../LAB_3---ModPlayer/README.md)<!-- nav -->

-----------
#### End-of-Document
