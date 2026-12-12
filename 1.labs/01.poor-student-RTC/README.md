[< Prev: GPIO lab 2: blinker buster](../00.GPIO-LED-PushButton/LAB_2---BlinkerBuster/README.md) · [Back to **eduBOS5**](../../README.md)<!-- nav -->

# Poor student's RTC

Your FPGA can't keep time when the power is off. Let's build a clock anyway.

**What you'll build:** a clock that knows the time of day, with no RTC chip, no battery and no 32.768 kHz watch crystal: the FPGA counts the clocks it already has. The price: it forgets the time at power-off, and the firmware (or you, over the console) sets it again. Its 64-bit seconds won't run out for more than 500 billion years.

**Where it lives:** every PC has had a real-time clock since the IBM PC/AT of 1984, kept alive by the coin cell on the motherboard. And computers that keep time in a signed 32-bit count of seconds run out on 19 January 2038.

It's a small block, but it shows three things every chip designer meets:

1. **counters and carry:** nanoseconds roll over into seconds;
2. **a register wider than the bus:** 94 bits of time, a 32-bit CPU;
3. **one read takes it all, one write sets it all:** no torn values.

No CPU yet, and no board design of its own: this lab is the block and its bench. The bench ([`tb_rtc.sv`](../../5.sim/3.blocks/tb_rtc.sv)) plays the CPU's part through the CSR ports: it reads the time the safe way (`nsec` first, then the seconds) and sets it, all at once, through `ctrl.load`. On the board, the block shows up in [lab 4](../04.wall-clock/README.md): a small state machine reads it and draws the time on HDMI. The software part (section 3) runs on eduSOC, the example `rtc.c`, once there is a CPU ([06.CPU123](../06.CPU123) onward).

| Part | File |
|---|---|
| hardware | [`2.rtl/1.lib/rtc.sv`](../../2.rtl/1.lib/rtc.sv), registers in [`csr.rdl`](../../6.build/csr_build/csr.rdl) (`rtc`, page `0x2000_0300`) |
| software | [`4.sw/drivers/rtc.h`](../../4.sw/drivers/rtc.h), example [`4.sw/examples/rtc.c`](../../4.sw/examples/rtc.c) |
| benches | [`5.sim/3.blocks/tb_rtc.sv`](../../5.sim/3.blocks/tb_rtc.sv) (the block), `tb_soc.sv` with `APP=rtc` (the SoC) |

## 1. Counters and carry

eduSOC runs at 108 MHz: one clock is 1000 / 108 = 9.259... ns. It's not a whole number, so the RTC can't just add a constant. It adds 9 ns each clock and keeps what's left over (28 ns per microsecond) in a third, small counter:

```
 frac    +28 each clock  ── at 108 or more: -108, carry 1 ns ──┐
 nsec    +9 each clock, +1 on frac's carry  ◄───────────────────┘
         ── at 1 000 000 000 or more: -1e9, carry 1 s ──┐
 sec     64 bits, +1 on nsec's carry  ◄─────────────────┘
```

Over 108 clocks, `frac` carries 28 times: 108 x 9 + 28 = 1000 ns, exactly 1 µs. The error never adds up. After `n` clocks, the RTC shows `floor(n x 1000 / 108)` ns. This works for any whole number of MHz: `rtc.sv` takes `CLK_MHZ` from `soc_pkg`.

The same chain as an odometer: the last wheel turns, and on its way past 9 it turns the next one. Here the wheels count in 108ths of a ns, in ns, in seconds.

**Accuracy** is the board oscillator's. A crystal of ±50 ppm is off by at most 4.3 s a day. An RTC chip with a watch crystal is about as good (±20 ppm); a temperature-compensated one (DS3231) reaches ±2 ppm. Its real advantage: it keeps running on its battery when the power is off.

## 2. Wider than the bus

The time is 64 + 30 = 94 bits. The CPU reads 32 at a time, so the time spans three registers: `nsec`, `sec_lo`, `sec_hi`. Without help from the hardware, here's what goes wrong with three plain loads, one after the other:

```
 time: 0x00000000_FFFFFFFF s, 999 999 995 ns
   read sec_hi  ->  0x00000000
                    (the next clock: 0x00000001_00000000 s, 4 ns)
   read sec_lo  ->  0x00000000
   read nsec    ->  40
 result: 0x00000000_00000000 s: 2**32 s (136 years) too early
```

Each word was right when it was read; together they're wrong. That's a **torn read**. Read `sec_lo` before `sec_hi` and you're 136 years late instead. It doesn't take a rare edge case to see it: `nsec` and `sec_lo` together tear every second.

### One read takes it all

The hardware fixes it. Reading `nsec` also copies the 64-bit seconds of **the same clock** into a snapshot register, and `sec_lo`, `sec_hi` show that snapshot:

```systemverilog
if (from_csr.rtc.nsec.nsec.swacc == 1'b1) begin  // the CPU reads csr.rtc.nsec
  sec_rd <= sec;                                  // the seconds of that same clock
end
```

`swacc` ("software accessed") is a PeakRDL property: the CSR block raises it in the clock of the read. So the rule for the firmware is one line: **read `nsec` first**. The other two words can then come at any time later.

### One write sets it all

Setting the time has the same problem the other way round. Write `sec_lo` and the clock runs for a while with the new low word and the old high word. So writes go to three shadow registers (`set_nsec`, `set_sec_lo`, `set_sec_hi`), which the clock ignores. Then a write of 1 to `ctrl.load` takes all three in one clock edge:

```systemverilog
if (from_csr.rtc.ctrl.load.value == 1'b1) begin  // singlepulse: high for one clock
  sec  <= {from_csr.rtc.set_sec_hi.sec.value, from_csr.rtc.set_sec_lo.sec.value};
  nsec <= from_csr.rtc.set_nsec.nsec.value;
  frac <= '0;
end
```

`singlepulse` (PeakRDL again) clears the bit by itself on the next clock, so the firmware writes 1 and never 0.

The same two patterns are everywhere: 64-bit timers and timestamps, Ethernet byte counters, PWM periods and duty cycles. When a data sheet says "read the low word first", it's this latch. Without one, the software must cope: RISC-V's 64-bit `mtime` on a 32-bit CPU is read high, low, high again, and read again if the two highs differ.

## 3. The software

[`rtc.h`](../../4.sw/drivers/rtc.h), the whole driver:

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
bash 5.sim/3.blocks/run-rtc.sh                  # the block: Verilator, JanusHDL, Icarus
make -C 6.build app APP=rtc                     # the example
APPS=rtc bash 5.sim/2.soc-rtl/run-soc.sh        # the example on the whole SoC
make -C 6.build load APP=rtc                    # on the board (115200 baud console)
```

The block bench compares every clock with the exact time: 1 ms from reset, the carry from `nsec` into `sec`, from `sec_lo` into `sec_hi`, `sec` wrapping to 0, loads in the middle of a count, and random reads: about 300 000 checks in a few seconds.

## See it in WaveCrux

```sh
make -C 5.sim rtc-waves     # the block bench with 6 random loads
```

It writes the RTC's signals to `5.sim/5.wavecrux/tb_rtc.fst`, and a [WaveCrux](https://wavecrux.app) session for it, [`tb_rtc.RTC.wavecrux`](../../5.sim/5.wavecrux/tb_rtc.RTC.wavecrux) (File > Open; keep the two side by side). The rows ([`rtc_view.sv`](../../5.sim/5.wavecrux/rtc_view.sv)) follow this lab: the counters and their carries, the read and its latch, the load and what it takes. The session opens at the carry into `sec_hi`. Where to look (the bench is the same every run):

| Time | What happens | Rows |
|---|---|---|
| 0 to 2 µs | `frac` climbs by 28; when it passes 108, `rtc_frac_carry` is high and `nsec` steps 10 ns instead of 9: 28 such clocks a microsecond | `rtc_frac`, `rtc_frac_carry`, `rtc_nsec` |
| 1000.117 µs | a load: `rtc_load` is high for one clock, `rtc_set_*` hold 41 s and 999 998 000 ns. At the next edge `sec` and `nsec` take them all, and `frac` goes to 0 | `rtc_load`, `rtc_set_*`, `rtc_sec`, `rtc_nsec` |
| about 1002.1 µs | `nsec` passes 1 s: `rtc_ns_carry` is high, `nsec` starts again near 0, `sec` goes from 0x29 to 0x2A | `rtc_ns_carry`, `rtc_sec` |
| 1009.396 µs | a load of `0x0000_0000_FFFF_FFFF` s, 500 ns before the second's end | `rtc_set_sec_hi`, `rtc_set_sec_lo` |
| about 1009.9 µs | the carry from `sec_lo` into `sec_hi`: all 64 bits of `sec` change in one clock | `rtc_sec`, `rtc_sec_hi`, `rtc_sec_lo` |
| from 1020.183 µs | random reads: `rtc_sec_lo` and `rtc_sec_hi` change only in the clock after `rtc_nsec_read`, never between two reads, even when `sec` carries | `rtc_nsec_read`, `rtc_sec`, `rtc_sec_lo` |

Up to 1020 µs the bench reads every clock, so `rtc_sec_lo` follows `rtc_sec` a clock late. From there on it reads at random, and the latch shows.

## Try it yourself

1. **Tear it.** In `rtc.sv`, make `sec_lo` and `sec_hi` show `sec` instead of `sec_rd`. Which bench check fails first, and at what time?
2. **Another clock.** Set `CLK_MHZ` to 100, then to 27. What are `NS_STEP` and `NS_FRAC`? At 27 MHz, how many clocks pass between two carries of `frac`?
3. **Forget the leftover.** Set `NS_FRAC` to 0. How many seconds a day does the clock lose at 108 MHz?
4. **An alarm.** Add `alarm_sec` and an `alarm` flag to `csr.rdl` and `rtc.sv`: the flag rises when `sec` reaches `alarm_sec`. Which of the two patterns above does `alarm_sec` need, and why not the other?
5. **Bold: a stopwatch.** Lap times on the console, to the microsecond, from S1 presses. How exact can a button press ever be?

## Go further

- [Real-time clock](https://en.wikipedia.org/wiki/Real-time_clock): why watch crystals run at 32.768 kHz (2^15 ticks a second).
- [The year 2038 problem](https://en.wikipedia.org/wiki/Year_2038_problem): what a counter too narrow does, due in 2038.
- [Crystal oscillator](https://en.wikipedia.org/wiki/Crystal_oscillator): the quartz that sets your clock's accuracy.

[Next: 2. HDMI123: video labs >](../02.HDMI123/README.md)<!-- nav -->

-----------
#### End-of-Document
