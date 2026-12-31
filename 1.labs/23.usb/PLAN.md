# Lab 23 USB: the plan

The engineering plan behind [the lab page](README.md): pins, clocks, the electrical design, the blocks, how we check them, the risks and our estimates. Facts from the Tang Nano 20K schematic, eduSOC's [`eduSOC.cst`](../../6.build/eduSOC.cst), Gowin's public documents (DS226, UG289, UG115, all for the GW2AR-18) and the USB 2.0 specification.

## Pin budget

The header has 34 I/O pins, and eduSOC uses every one ([the pinout](../../0.doc/images/tang-nano-20k.pinout.png)). In the HDMI build (the default) the LCD's own pins idle; an LCD build would need them. So USB takes LCD pins, and the LCD stays unplugged. Banks and LVDS pairs from Gowin's UG115; every bank on this board is 3.3 V.

<table>
<tr><th><sub>Pin</sub></th><th><sub>I/O, bank</sub></th><th><sub>LVDS pair</sub></th><th><sub>eduSOC</sub></th><th><sub>Part 1</sub></th><th><sub>Part 2</sub></th></tr>
<tr><td><sub>27, 28</sub></td><td><sub>IOB8A/B, 5</sub></td><td><sub>true</sub></td><td><sub>lcd_b[4], lcd_b[3]</sub></td><td><sub></sub></td><td><sub>rxa_p, rxa_n: data receiver</sub></td></tr>
<tr><td><sub>29, 30</sub></td><td><sub>IOB14A/B, 5</sub></td><td><sub>true</sub></td><td><sub>lcd_b[2], lcd_b[1]</sub></td><td><sub></sub></td><td><sub>rxb_p, rxb_n: squelch (or a second phase)</sub></td></tr>
<tr><td><sub>49, 48</sub></td><td><sub>IOR49A/B, 3</sub></td><td><sub>true</sub></td><td><sub>lcd_bl, lcd_de</sub></td><td><sub></sub></td><td><sub>tx_dp, tx_dm: two LVCMOS33 outputs, one pair for low skew</sub></td></tr>
<tr><td><sub>41</sub></td><td><sub>IOB43A, 4</sub></td><td><sub>none</sub></td><td><sub>lcd_r_lo[1]</sub></td><td><sub>usb_dp</sub></td><td><sub>fs_dp: full speed, termination</sub></td></tr>
<tr><td><sub>42</sub></td><td><sub>IOB42B, 4</sub></td><td><sub>its A pin not bonded</sub></td><td><sub>lcd_r_lo[0]</sub></td><td><sub>usb_dm</sub></td><td><sub>fs_dm</sub></td></tr>
<tr><td><sub>31</sub></td><td><sub>IOB18A, 5</sub></td><td><sub>its B pin (32) not on the header</sub></td><td><sub>lcd_b[0]</sub></td><td><sub>vbus_en</sub></td><td><sub>pu: the 1.5 kΩ pull-up</sub></td></tr>
<tr><td><sub>77</sub></td><td><sub>IOT30A, 1</sub></td><td><sub>its B pin (76) is the BL616 link</sub></td><td><sub>lcd_clk</sub></td><td><sub>vbus_flt_n</sub></td><td><sub>vbus_sense</sub></td></tr>
<tr><td><sub>25, 26</sub></td><td><sub>IOB6A/B, 5</sub></td><td><sub>true</sub></td><td><sub>lcd_hs, lcd_vs</sub></td><td colspan="2"><sub>not used: also HDMI CEC and HPD</sub></td></tr>
</table>

The other true pairs on the header are taken, or loaded by the board: 72/73 and 74/75 (rocker, BL616 link), 85/86 (microSD, BL616 link), 15 to 20 (LEDs on the board), 53/54 (I2S to the amplifier, HDMI EDID with 2.2 kΩ pull-ups).

**The verdict:**
- **Part 1 fits next to everything:** 4 LCD pins. HDMI, SDRAM, microSD, sound, the rocker and the UART stay.
- **Part 2 fits, just:** 10 pins, all ten free LCD pins, with exactly the 3 true pairs it needs. The clocks decide the rest: see below. Its build drops video, HDMI and the LCD; the console is the UART. SDRAM, microSD, sound and the rocker stay.

## Clocks

The GW2AR-18 in the QN88 package has two PLLs (DS226: PLLL1, PLLR1). eduSOC uses both: 108 MHz for the system, and HDMI's serial clock.

- **Part 1 needs no PLL.** 108 MHz / 9 = 12 MHz exactly: full speed gets 9 clocks a bit, low speed 72. The SIE runs on eduSOC's clock with a strobe, in the house style. nand2mario's core oversamples 4 times at 48 MHz; step 1.1 builds it alone (27 MHz × 16 / 9 = 48 MHz, PFD 3 MHz, VCO 768 MHz).
- **Part 2 needs 480 MHz.** The rPLL cannot make it from 27 MHz: 480 / 27 = 160 / 9, and its feedback divider stops at 64. Two ways:
  - the board's MS5351M clock chip into pin 10 (a clock pin; [lab 19 part 10](../19.soundblaster/LAB_10---ExactClock/README.md) sets it from the BL616): 60 MHz × 8 = 480 MHz (PFD 60 MHz, VCO 960 MHz). The plan;
  - 108 MHz × 40 / 9 (PFD 12 MHz, VCO 960 MHz): a PLL after a PLL, more jitter. The fallback.
- **Part 2's clock domains:** 480 MHz on the I/O (HCLK), 120 MHz and 60 MHz from CLKDIV for the samples and the 8-bit UTMI; eduSOC's 108 MHz behind an async FIFO. USB allows ±500 ppm at each end, so the PC's bits and ours drift up to 1000 ppm apart: an elastic buffer.

## Part 1: low and full speed

**Host, not device, first.** A keyboard or a gamepad into eduSOC is the natural use: the game gets a real controller, the console a real keyboard. A device lab (step 1.5) adds the 1.5 kΩ pull-up, an answer within a few bit times (so ACK and NAK come from RTL), descriptors in ROM and endpoint buffers; [ulixxe/usb_cdc](https://github.com/ulixxe/usb_cdc) (MIT) is a reference for it.

**The add-on:** [usb_host_pmod](https://github.com/nand2mario/usb_host_pmod) works on jumper wires (the board has no PMOD), or [our drawing](0.doc/lab23-part1-host.png): a USB-A socket, 22 Ω in series (with the pin's own resistance, the 28-44 Ω a full-speed driver needs), 15 kΩ pull-downs (the host's), a USBLC6-2SC6 for ESD, a TPS2553 switch with its current limit at 0.5 A, 120 µF on VBUS. The 5 V comes from the board's USB-C, so the PC's port powers the board and the keyboard. 12 Mb/s is fine on 10 cm of wire.

**The CPU interface:** the SIE on eduSOC's bus, registers in `csr.rdl` (PeakRDL), as the other blocks: a packet buffer, a token register, status, an interrupt at the end of each transaction. SOF every 1 ms from RTL.

**Firmware:** C on eduBOS5, in small functions named after the blocks that may replace them: reset and speed detection, enumeration (GET_DESCRIPTOR, SET_ADDRESS, SET_CONFIGURATION), the HID boot protocol for keyboards (no report descriptor needed), report descriptors for gamepads, the hub class. Keys go to the console; a gamepad plays TetriSaraj next to the rocker. The thread: CRC16 in C first, its clocks per packet measured, then in the SIE.

**Simulation:** nand2mario's bench has behavioural device models (Verilog, Apache-2.0): a keyboard and mouse, a HID gamepad, an Xbox 360 pad, USB-MIDI, a 4-port hub with a low-speed keyboard behind it, a Switch Pro. We reuse them in our bench (JanusHDL, Verilator, Icarus). No open cocotb USB model is published (no `cocotbext-usb` on PyPI). The bench also writes each packet to a `.pcap` (link type USB 2.0 packets) for Wireshark.

**Builds:** Gowin EDA and Apicula; nand2mario already builds the Tang Nano 20K with Yosys and nextpnr-himbaechel. Its core: 797 LUT4 and 5 BRAM on GW2A, by its README.

| Step | Weeks |
|---|---|
| 1.1 the port, as it is; the add-on on wires | 1 |
| 1.2 the SIE on eduSOC, registers, IRQ, bench | 2 |
| 1.3 the host stack in C | 2 |
| 1.4 keyboard, gamepad, TetriSaraj, hub | 1.5 |
| 1.5 a full-speed device (CDC-ACM) | 2 |
| **total** | **8.5** |

## Part 2: high speed

### The electrical design

USB high speed is a current-mode bus. Each line ends in 45 Ω to ground at both ends; the driver pushes 17.78 mA into one line, which sees 22.5 Ω: 400 mV, the other line at 0. Idle (SE0) is both lines at 0 V, terminated.

| Signal | Spec | Our design |
|---|---|---|
| HS level | 400 mV ±10 % | 433 mV ★ |
| termination | 45 Ω ±10 % per line | 41.8 Ω ★ |
| squelch | <100 mV off, >150 mV on | rxb with a ~100 mV offset ★, or edge counting |
| chirp K (device, in reset) | 700 to 1100 mV | 707 mV ★ |
| disconnect (host only) | >625 mV | not on a device |
| FS driver | 28 to 44 Ω, 3.3 V | 56 Ω ★ |
| FS pull-up | 1.5 kΩ to 3.0-3.6 V | 1.5 kΩ from pin 31 |

★ depends on the pins' own resistance and drive: set by experiment 0.

**Why not an LVDS output?** A true LVDS driver (TLVDS_OBUF) gives 250 to 450 mV, but around a 1.2 V common mode, from 3.5 mA, and always drives (DS226). USB needs 0 to 400 mV around 0.2 V, 17.78 mA, an SE0 idle with both lines low, and the driver off for full speed. No resistor network fixes a 1 V common-mode shift and a 5× current. So the **transmitter** is voltage mode: per line, a 3.3 V pin through RTX and a second pin through RT make a divider, open-circuit 0.8 V behind 45 Ω, so 400 mV into the far end's 45 Ω. Both pins low: the 45 Ω termination. The TX pins sit on one true pair, for the least skew between them.

**The receiver** is LVDS: two true pairs as TLVDS_IBUF, no on-chip termination (our legs terminate). The LVDS input takes 0 to 2.4 V and a 0.05 to 2.35 V common mode, with a threshold of ±100 mV at most (DS226): high speed fits; full speed (3.3 V) does not, so it is read on the single-ended pins.

**The arithmetic** (R' = resistor + pin, the pin about 15 Ω ★):
- HS alone: RTX' = 3.3 × 45 / 0.8 = 186 Ω, RT' = 59 Ω. But the chirp, from the TX leg alone into the host's 45 Ω: 3.3 × 45 / 231 = 0.64 V, under 0.7 V.
- All three targets: RTX' = 165 Ω, RT' = 56 Ω: 41.8 Ω, 433 mV, 707 mV. No margin: the experiment sets them. Parts: RTX 150 Ω, RT 39 Ω.
- The TX pin sources (3.3 − 0.43) / 165 = 17 mA: DRIVE=24. The host's 17.78 mA into 41.8 ∥ 45 Ω gives 385 mV at our receivers.

The full schematic, every pin in every line state: [lab23-part2-hsphy.png](0.doc/lab23-part2-hsphy.png).

### Timing budget at 480 Mb/s

| Item | Value | Source |
|---|---|---|
| one bit (UI) | 2083 ps | 480 Mb/s |
| IDES8 at 960 Ms/s: 2 samples a bit | 1042 ps apart; IDES up to 1200 Mb/s | DS226 |
| rxb, delayed half a sample: 4 samples a bit | 521 ps apart | option |
| IODELAY | 128 steps of ~18 ps: 2.3 ns, more than a bit | UG289 |
| PLL jitter, cycle to cycle | <300 ps through HCLK | DS226 |
| drift, PC against us | up to 1000 ppm: ~4 bits over a 512-byte packet | USB 2.0 |
| a device's answer | within 192 bit times: 400 ns, 24 clocks at 60 MHz | USB 2.0 |
| our TX edges, the header, the cable's eye | to measure | experiment 0 |

**The header** is not a 480 Mb/s connector: 2.54 mm pins, few grounds, and each LCD pin also runs to the LCD connector, a stub on the line. So part 2 needs a **small PCB** that plugs straight onto the header: 0402 resistors at the pins, a 90 Ω differential pair to the USB-C, ESD at the connector, ground on every spare pin.

### The blocks

- **RX:** TLVDS_IBUF, IODELAY, IDES8 at 960 Ms/s; a CDR that picks the sample nearest the middle of each bit, from where the edges fall, and follows the drift (2 or 4 samples a bit: experiment 0 decides); NRZI decode, bit unstuffing, SYNC (12 bits or more after hubs) and EOP (8 bits with a stuff error; 40 on SOF); an elastic buffer into the 60 MHz domain.
- **TX:** OSER8 at 480 MHz, each bit sent twice; bit stuffing after six 1s, NRZI, a 32-bit SYNC, the EOP.
- **Line states:** reset (SE0 for 2.5 µs or more on the FS receivers), chirp K for 1 to 7 ms, the host's K-J chirps (40 to 60 µs each), after three pairs: HS terminations on, the pull-up off; squelch; suspend after 3 ms of idle; back to full speed for an FS-only host. VBUS sense: no pull-up without VBUS.
- **UTMI** (8 bits at 60 MHz) between the PHY and the SIE, so any UTMI link core can sit on it.
- **The SIE:** part 1's, grown to high speed: the same PIDs and CRCs, 512-byte packets, PING and NYET, the 192-bit answer from RTL.

**The link layer: ours or theirs.**

| Core | HDL | PHY side | License | Use |
|---|---|---|---|---|
| ours: part 1's SIE at high speed | SystemVerilog | UTMI | BSD-3-Clause | the plan: one SIE, taught once |
| [mcjtag/axis_usbd](https://github.com/mcjtag/axis_usbd) | Verilog | ULPI | MIT | a cross-check |
| [amaranth-farm/usb2-highspeed-core](https://github.com/amaranth-farm/usb2-highspeed-core) | Amaranth | | BSD-3-Clause | a reference |
| [LUNA](https://github.com/greatscottgadgets/luna) | Amaranth | UTMI, ULPI | BSD-3-Clause | the reference: the most used open HS stack |

GPL cores are not imported.

### Verification

- **Bench:** our own HS host model in SystemVerilog, at the UTMI and on the wire: a ppm offset, jitter, chirps, resets. nand2mario's models are full speed only. Each packet to a `.pcap` for Wireshark.
- **Unit benches:** CDR with a swept offset and jitter; the elastic buffer at ±1000 ppm; stuff and NRZI against a C model.
- **On the PC (Linux):** the device as Gadget Zero (0525:a4a0), so the kernel's `usbtest` driver and `testusb` run bulk, control and error tests; `usbmon` and Wireshark; `lsusb -v`; throughput from a libusb script.
- **On the wire:** [ataradov/usb-sniffer](https://github.com/ataradov/usb-sniffer) (BSD-3-Clause, LS/FS/HS) between the PC and the board; fCAPZ ([lab 5](../05.debug-bringup/README.md)) inside the chip at the UTMI.
- We test function, not USB-IF compliance: that takes a scope and fixtures we do not have.

### Experiment 0: the first thing to run

Before any SIE: two Tang Nano 20K boards, each with the rev A add-on, a USB cable between them (1 m, then 3 m). Board A sends PRBS-7 at 480 Mb/s with the HS levels; board B, terminated as a device, sweeps rxa's IODELAY and counts errors at each step. The steps without errors are the eye's width, 18 ps each: a bathtub curve, no scope needed. Also:
- with a meter: the lines high and low, so the pins' own resistance, and RTX, RT for 400 mV and 45 Ω;
- the chirp level into a 45 Ω load;
- rxb's offset: the squelch threshold, found by a slow ramp;
- the same at 960 Ms/s with 2 and with 4 samples a bit.

**Pass:** an open eye of 40 % of a bit or more over 3 m, and no error in 10^12 bits (35 minutes). Under it, part 2 stays full speed and we say why.

### Risks

| Risk | What decides it |
|---|---|
| signal integrity: the header, the LCD stubs, our TX edges | experiment 0's eye |
| the three targets (45 Ω, 400 mV, chirp) leave no margin; pins vary | the meter; a third leg or two pins per leg |
| 480 MHz on HCLK, 960 Ms/s in IDES, 300 ps of PLL jitter | experiment 0 at 2 and 4 samples a bit |
| the 192-bit answer through IDES, CDR, buffers and OSER | the bench, counting clocks |
| the LVDS threshold (±100 mV) against the squelch window | rxb's offset, calibrated; edge counting |
| Apicula's support for IDES8, IODELAY, OSER8 at these rates | Gowin EDA first; file what is missing |
| no free PLL with video; the MS5351M set from the BL616 | the lab's own build without video |
| full speed through 56 Ω (spec 28-44 Ω) | test with a short cable; or a separate FS leg (2 more pins, which we do not have) |

### Estimate

| Step | Weeks |
|---|---|
| 2.0 the rev A board (KiCad, 1-2 weeks to make), experiment 0 | 3 |
| 2.1 TX | 1 |
| 2.2 RX, CDR, elastic buffer | 4 |
| 2.3 line states, chirp, squelch, VBUS | 2 |
| 2.4 the HS SIE, UTMI | 3 |
| 2.5 the bulk test device, `usbtest`, throughput | 2 |
| 2.6 CDC-ACM, then UVC | 2 |
| the HS host model and the benches, alongside | 2 |
| **total** | **19** |

-----------
#### End-of-Document
