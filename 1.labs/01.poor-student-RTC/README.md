[< Prev: GPIO lab 3: LED patterns and buttons](../00.GPIO-LED-PushButton/LAB_3---PatternsAndButtons/README.md) · [Back to **eduBOS5**](../../README.md) · [Next: 2. HDMI123: video labs >](../02.HDMI123/README.md)<!-- nav -->

# Poor student's RTC

Your FPGA can't keep time when the power is off. Let's build a clock anyway.

**What you'll build:** a clock that knows the time of day, with no RTC chip, no battery and no 32.768 kHz watch crystal: the FPGA counts the clocks it already has. The price: it forgets the time at power-off, and the firmware (or you, over the console) sets it again. Its 64-bit seconds won't run out for more than 500 billion years.

**Where it lives:** every PC has had a real-time clock since the IBM PC/AT of 1984, kept alive by the coin cell on the motherboard. And computers that keep time in a signed 32-bit count of seconds run out on 19 January 2038.

<div align="center">
  <img alt="Two panels and a timeline. A PC: a CR2032 coin cell powers the RTC, also when the PC is off, and a 32.768 kHz watch crystal, 2 to the 15 hertz, gives it 1 tick a second after 15 halvings; the RTC has been a chip since the IBM PC/AT of 1984 and is inside the chipset today. It keeps the time at power-off, at the cost of a chip, a crystal and a battery. eduSOC: the board's 27 MHz oscillator, a PLL times 4, 108 MHz into rtc.sv with frac, nsec and sec. No extra parts, as exact as its oscillator; at power-off the time is gone and the firmware or you set it again. The timeline, counted from 1970 as Unix does: a signed 32-bit count runs out on 19 January 2038, an unsigned 32-bit one on 7 February 2106, and 64 bits last 585 billion years" width="100%" src="0.doc/rtc-where.png">
</div>

It's a small block, but it shows three things every chip designer meets:

1. **counters and carry:** nanoseconds roll over into seconds;
2. **a register wider than the bus:** 94 bits of time, a 32-bit CPU;
3. **one read takes it all, one write sets it all:** no torn values.

No CPU yet, and no board design of its own: this lab is the block and its bench. The bench ([`tb_rtc.sv`](../../5.sim/3.blocks/tb_rtc.sv)) plays the CPU's part through the CSR ports: it reads the time the safe way (`nsec` first, then the seconds) and sets it, all at once, through `ctrl.load`. On the board, the block shows up in [lab 4](../04.wall-clock/README.md): a small state machine reads it and draws the time on HDMI. The software part (section 3) runs on eduSOC, the example `rtc.c`, once there is a CPU ([06.CPU123](../06.CPU123) onward).

| Part | File |
|---|---|
| hardware | [`2.rtl/1.lib/rtc.sv`](../../2.rtl/1.lib/rtc.sv), registers in [`csr.rdl`](../../6.build/csr_build/csr.rdl) (`rtc`, page `0x2000_0300`) |
| software | [`4.sw/drivers/rtc.h`](../../4.sw/drivers/rtc.h), example [`4.sw/examples/rtc.c`](../../4.sw/examples/rtc.c) |
| benches | [`2.sim/run-sim.sh`](2.sim/run-sim.sh) runs [`5.sim/3.blocks/tb_rtc.sv`](../../5.sim/3.blocks/tb_rtc.sv) (the block); `tb_soc.sv` with `APP=rtc` (the SoC) |

## 1. Counters and carry

eduSOC runs at 108 MHz: one clock is 1000 / 108 = 9.259... ns. It's not a whole number, so the RTC can't just add a constant. It adds 9 ns each clock and keeps what's left over (28 ns per microsecond) in a third, small counter, `frac`. Think of an odometer: the last wheel turns, and on its way past the top it turns the next one.

<div align="center">
  <img alt="The RTC as an odometer of three wheels, at 108 MHz. This clock: sec 41, nsec 999 999 990, frac 84. The next clock: frac 84 plus 28 is 112, 108 or more, so it keeps 4 and carries 1 ns into nsec; nsec 999 999 990 plus 9 plus 1 reaches 10 to the 9, wraps to 0 and carries 1 s into sec; sec 41 plus 1 is 42. frac adds 28 each clock, the 1000 mod 108 ns left over in a microsecond; nsec adds 9, 1000 divided by 108, and 1 more on frac's carry; sec is 64 bits, about 585 billion years. 108 clocks: 108 times 9 plus 28 is 1000 ns, exactly 1 microsecond" width="100%" src="0.doc/rtc-odometer.png">
</div>

Over 108 clocks, `frac` carries 28 times: 108 x 9 + 28 = 1000 ns, exactly 1 µs. The error never adds up. After `n` clocks, the RTC shows `floor(n x 1000 / 108)` ns. This works for any whole number of MHz: `rtc.sv` takes `CLK_MHZ` from `soc_pkg`. Here are the first clocks after reset, from the bench:

<div align="center">
  <img alt="From the bench, 22 clocks after reset. frac climbs 0, 28, 56, 84, then 4, 32, 60, 88, then 8 and so on. When frac is 84, 88, 92, 96 or 100, frac_carry is high, and in the next clock nsec steps 10 instead of 9: 0, 9, 18, 27, 37, 46, 55, 64, 74, and so on" width="100%" src="0.doc/waves-carries.png">
</div>

**Accuracy** is the board oscillator's: the PLL multiplies the 27 MHz, errors and all. A crystal of ±50 ppm is off by at most 4.3 s a day. An RTC chip with a watch crystal is about as good (±20 ppm); a temperature-compensated one (DS3231) reaches ±2 ppm. Its real advantage: it keeps running on its battery when the power is off.

## 2. Wider than the bus

The time is 64 + 30 = 94 bits. The CPU reads 32 at a time, so the time spans three registers, and setting it takes three more and a control bit:

<div align="center">
  <img alt="The RTC's seven registers on CSR page 0x2000_0300. Read only: nsec at 0x2000_0300, bits 29 to 0, nanoseconds 0 to 999 999 999, read it first because the read copies the seconds into the snapshot; sec_lo at 0x2000_0304 and sec_hi at 0x2000_0308, seconds 31 to 0 and 63 to 32 from the snapshot. Read and write: set_nsec at 0x2000_030C, set_sec_lo at 0x2000_0310 and set_sec_hi at 0x2000_0314, shadows the clock ignores until a load; ctrl at 0x2000_0318, bit 0 load: write 1 and the clock takes all three shadows in one edge, singlepulse, back to 0 by itself" width="100%" src="0.doc/rtc-registers.png">
</div>

Without help from the hardware, here's what goes wrong with three plain loads, one after the other:

<div align="center">
  <img alt="A torn read on a time line. The RTC is at 0x0000_0000_FFFF_FFFF s, 999 999 995 ns. Load 1 reads sec_hi: 0x0000_0000. Then a clock edge: the seconds roll over to 0x0000_0001_0000_0000 s, 4 ns. Load 2 reads sec_lo: 0x0000_0000. Load 3 reads nsec: 40. The CPU puts it together: 0x0000_0000_0000_0000 s, 40 ns; the truth is 0x0000_0001_0000_0000 s, 40 ns: 2 to the 32 seconds, 136 years, too early" width="100%" src="0.doc/rtc-torn-read.png">
</div>

Each word was right when it was read; together they're wrong. That's a **torn read**. Read `sec_lo` before `sec_hi` and you're 136 years late instead. It doesn't take a rare edge case to see it: `nsec` and `sec_lo` together tear every second.

### One read takes it all

The hardware fixes it. Reading `nsec` also copies the 64-bit seconds of **the same clock** into a snapshot register, `sec_rd`, and `sec_lo`, `sec_hi` show that snapshot:

<div align="center">
  <img alt="Left, one read takes it all: the CPU loads nsec first, then sec_lo, then sec_hi, from CSR page 0x2000_0300. Inside rtc.sv, nsec and the 64-bit sec count; the read of nsec, swacc, makes sec_rd, 64 flops, copy sec in the same clock; sec_lo shows bits 31 to 0 of sec_rd, sec_hi bits 63 to 32. Before the edge or after it, never a mix. Right, one write sets it all: the CPU stores set_nsec, set_sec_lo and set_sec_hi, shadows the clock ignores, then stores ctrl equals LOAD; ctrl.load is a single pulse, high for one clock, and nsec, sec and frac, set to 0, take all three in one edge. The clock never runs with a half-written time" width="100%" src="0.doc/rtc-read-write.png">
</div>

```systemverilog
if (from_csr.rtc.nsec.nsec.swacc == 1'b1) begin  // the CPU reads csr.rtc.nsec
  sec_rd <= sec;                                  // the seconds of that same clock
end
```

`swacc` ("software accessed") is a PeakRDL property: the CSR block raises it in the clock of the read. So the rule for the firmware is one line: **read `nsec` first**. The other two words can then come at any time later. In the bench, with reads at random clocks:

<div align="center">
  <img alt="From the bench, 46 clocks of step 6, random reads. nsec counts every clock. ns_carry pulses and sec goes from 0xAFF771B3_79E71B33 to 0xAFF771B3_79E71B34 at clock 0. sec_lo and sec_hi keep the old second until clock 11, the next read of nsec, and only then show the new one. A read at the carry's own edge would still get the old second" width="100%" src="0.doc/waves-latch.png">
</div>

### One write sets it all

Setting the time has the same problem the other way round. Write `sec_lo` and the clock runs for a while with the new low word and the old high word. So writes go to three shadow registers (`set_nsec`, `set_sec_lo`, `set_sec_hi`), which the clock ignores. Then a write of 1 to `ctrl.load` takes all three in one clock edge:

```systemverilog
if (from_csr.rtc.ctrl.load.value == 1'b1) begin  // singlepulse: high for one clock
  sec  <= {from_csr.rtc.set_sec_hi.sec.value, from_csr.rtc.set_sec_lo.sec.value};
  nsec <= from_csr.rtc.set_nsec.nsec.value;
  frac <= '0;
end
```

`singlepulse` (PeakRDL again) clears the bit by itself on the next clock, so the firmware writes 1 and never 0. Here are a load and both carries, clock by clock:

<div align="center">
  <img alt="From the bench, three moments, clock by clock. 1, a load: load is high for one clock; at the edge sec takes set_sec, 0x29 or 41, and nsec takes set_nsec, 999 998 000, both at once. 2, nsec passes 1 s: ns_carry is high for a clock, nsec goes from 999 999 990 to 0 and sec from 0x29 to 0x2A. 3, sec_lo runs over into sec_hi: sec goes from 0x00000000_FFFFFFFF to 0x00000001_00000000, all 64 bits in one edge" width="100%" src="0.doc/waves-second.png">
</div>

The same two patterns are everywhere: 64-bit timers and timestamps, Ethernet byte counters, PWM periods and duty cycles. When a data sheet says "read the low word first", it's this latch. Without one, the software must cope: RISC-V's 64-bit `mtime` on a 32-bit CPU is read high, low, high again, and read again if the two highs differ.

## 3. The software

[`rtc.h`](../../4.sw/drivers/rtc.h), the driver's get and set:

```c
static inline void rtc_get(rtc_time_t *t) {
  t->nsec     = CSR(csr.rtc.nsec);  // this read latches the seconds
  uint32_t lo = CSR(csr.rtc.sec_lo);
  uint32_t hi = CSR(csr.rtc.sec_hi);
  t->sec      = ((uint64_t)hi << 32) | lo;
}

static inline void rtc_set(const rtc_time_t *t) {
  CSR(csr.rtc.set_nsec)   = t->nsec;
  CSR(csr.rtc.set_sec_lo) = (uint32_t)t->sec;
  CSR(csr.rtc.set_sec_hi) = (uint32_t)(t->sec >> 32);
  CSR(csr.rtc.ctrl)       = CSR__RTC__CTRL__LOAD_bm;  // all three at once
}
```

`CSR()` makes one 32-bit load or store each (see [`edusoc.h`](../../4.sw/edusoc.h)). The order of the lines in `rtc_get` is the whole trick.

The example [`rtc.c`](../../4.sw/examples/rtc.c) sets the clock 10 µs before `sec_lo` runs over into `sec_hi`, reads it on both sides of that carry, checks it against the CPU's cycle counter, then prints the time once a second.

## Run it

```sh
bash 1.labs/01.poor-student-RTC/2.sim/run-sim.sh                  # lint, then the bench in JanusHDL
SIMS=verilator bash 1.labs/01.poor-student-RTC/2.sim/run-sim.sh   # the same in Verilator
bash 5.sim/3.blocks/run-rtc.sh                  # JanusHDL and Icarus, a random SEED
make -C 6.build app APP=rtc                     # the example
APPS=rtc bash 5.sim/2.soc-rtl/run-soc.sh        # the example on the whole SoC
make -C 6.build load APP=rtc                    # on the board (Tera Term, 115200 baud)
```

The bench compares every clock with the exact time: 1 ms from reset, the carry from `nsec` into `sec`, from `sec_lo` into `sec_hi`, `sec` wrapping to 0, loads in the middle of a count, and random reads: about 300 000 checks in a few seconds. `run-sim.sh` ends in `ALL PASS` (exit 0) or `FAILED`; its output goes to `2.sim/output`.

## See it in WaveCrux

```sh
WAVES=1 bash 1.labs/01.poor-student-RTC/2.sim/run-sim.sh    # or: make -C 5.sim rtc-waves
```

It writes the RTC's signals to `2.sim/output/janushdl/tb_rtc.fst` and a [WaveCrux](https://wavecrux.app) session for it, [`2.sim/tb_rtc.wavecrux`](2.sim/tb_rtc.wavecrux) (File > Open). The rows ([`rtc_view.sv`](../../5.sim/5.wavecrux/rtc_view.sv)) follow this lab: the counters and their carries, the read and its latch, the load and what it takes. The session opens at the carry into `sec_hi`; the dump skips the quiet middle of the first millisecond. Where to look (the bench is the same every run):

| Time | What happens | Rows |
|---|---|---|
| 0 to 2 µs | `frac` climbs by 28; when it passes 108, `rtc_frac_carry` is high and `nsec` steps 10 ns instead of 9: 28 such clocks a microsecond | `rtc_frac`, `rtc_frac_carry`, `rtc_nsec` |
| 1000.117 µs | a load: `rtc_load` is high for one clock, `rtc_set_*` hold 41 s and 999 998 000 ns. At the next edge `sec` and `nsec` take them all, and `frac` goes to 0 | `rtc_load`, `rtc_set_*`, `rtc_sec`, `rtc_nsec` |
| about 1002.1 µs | `nsec` passes 1 s: `rtc_ns_carry` is high, `nsec` starts again near 0, `sec` goes from 0x29 to 0x2A | `rtc_ns_carry`, `rtc_sec` |
| 1009.396 µs | a load of `0x0000_0000_FFFF_FFFF` s, 500 ns before the second's end | `rtc_set_sec_hi`, `rtc_set_sec_lo` |
| about 1009.9 µs | the carry from `sec_lo` into `sec_hi`: all 64 bits of `sec` change in one clock | `rtc_sec`, `rtc_sec_hi`, `rtc_sec_lo` |
| from 1020.183 µs | random reads: `rtc_sec_lo` and `rtc_sec_hi` change only in the clock after `rtc_nsec_read`, never between two reads, even when `sec` carries | `rtc_nsec_read`, `rtc_sec`, `rtc_sec_lo` |

Up to 1020 µs the bench reads every clock, so `rtc_sec_lo` follows `rtc_sec` a clock late. From there on it reads at random, and the latch shows. `WAVES=1 PICS=1` also redraws this page's wave pictures from the run ([`2.sim/draw-sim.py`](2.sim/draw-sim.py)).

## Try it yourself

1. **Tear it.** In `rtc.sv`, make `sec_lo` and `sec_hi` show `sec` instead of `sec_rd`. Which bench check fails first, and at what time?
2. **Another clock.** Set `CLK_MHZ` to 100, then to 27. What are `NS_STEP` and `NS_FRAC`? At 27 MHz, how many clocks pass between two carries of `frac`?
3. **Forget the leftover.** Set `NS_FRAC` to 0. How many seconds a day does the clock lose at 108 MHz?
4. **An alarm.** Add `alarm_sec` and an `alarm` flag to `csr.rdl` and `rtc.sv`: the flag rises when `sec` reaches `alarm_sec`. Which of the two patterns above does `alarm_sec` need, and why not the other?
5. **Bold: a stopwatch.** Lap times on the console, to the microsecond, from S1 presses. How exact can a button press ever be?

## Go further

- [Real-time clock](https://en.wikipedia.org/wiki/Real-time_clock): why watch crystals run at 32.768 kHz (2^15 ticks a second), and the PC/AT's MC146818.
- [The year 2038 problem](https://en.wikipedia.org/wiki/Year_2038_problem): what a counter too narrow does, due in 2038.
- [Crystal oscillator](https://en.wikipedia.org/wiki/Crystal_oscillator): the quartz that sets your clock's accuracy, in ppm.

[Next: 2. HDMI123: video labs >](../02.HDMI123/README.md)<!-- nav -->

-----------
#### End-of-Document
