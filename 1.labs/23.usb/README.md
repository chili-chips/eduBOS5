[< Prev: Soundmind bonus 3: ring counters in hardware](../22.soundmind/BONUS_3---RingCounters/README.md) · [Back to **eduBOS5**](../../README.md)<!-- nav -->

# USB (planned)

Plug a USB keyboard or gamepad into eduSOC. Then turn it around: make eduSOC a USB 2.0 high-speed device that the PC sees at 480 Mb/s, with no USB chip at all, only FPGA pins and resistors.

USB is everywhere: every keyboard has a small controller that speaks it, every PC a host that polls it. Its electrical layer, the PHY, is usually a chip of its own. FPGA makers now sell "soft PHYs" that do it with plain I/O pins and a few resistors; Gowin has one for this FPGA, closed. We write an open one, and show how it works.

**The board:** the Tang Nano 20K's USB-C goes to its BL616 (the loader and the UART); no USB data line reaches the FPGA. So both parts plug a small add-on into the header.

**Status:** ⚪ planned. No RTL yet. The engineering plan, with the pin budget, the clocks, the electrical numbers, the risks and our time estimates: [PLAN.md](PLAN.md).

## The parts

<table>
<tr><th><sub>Part</sub></th><th><sub>What you build</sub></th><th><sub>Speed</sub></th><th><sub>The add-on</sub></th><th><sub>Status</sub></th></tr>
<tr><td><sub><a href="#part-1-a-host-for-keyboards-and-gamepads">1</a></sub></td><td><sub>a USB host on eduSOC: keyboards to the console, a gamepad to TetriSaraj, a hub; from <a href="https://github.com/nand2mario/usb_hid_host">nand2mario/usb_hid_host</a></sub></td><td><sub>low speed 1.5 Mb/s, full speed 12 Mb/s</sub></td><td><sub>a USB-A socket, 4 resistors, a power switch, ESD; 4 pins</sub></td><td><sub>⚪</sub></td></tr>
<tr><td><sub><a href="#part-2-our-own-high-speed-phy">2</a></sub></td><td><sub>a USB 2.0 device on eduSOC, the PC its host: our own soft PHY on LVDS pins, our SIE, a bulk test device</sub></td><td><sub>high speed 480 Mb/s; full speed on the same wires</sub></td><td><sub>a small PCB: USB-C, two resistor legs per line, ESD; 10 pins</sub></td><td><sub>⚪</sub></td></tr>
</table>

## Part 1: a host for keyboards and gamepads

eduSOC becomes the PC: it powers the port, finds what is plugged in, asks it what it is, and reads its keys. The bus logic (the SIE) is RTL; the host stack is C on eduBOS5.

**The base:** [nand2mario/usb_hid_host](https://github.com/nand2mario/usb_hid_host) (Apache-2.0), a small LS/FS host for keyboards, mice, gamepads and hubs, already built for the Tang Nano 20K with Yosys and nextpnr-himbaechel. It runs its stack on SERV, a tiny RISC-V inside the core. We move that stack onto eduBOS5 and keep the SIE in RTL.

<table>
<tr><th><sub>Step</sub></th><th><sub>What</sub></th><th><sub>You learn</sub></th></tr>
<tr><td><sub>1.1</sub></td><td><sub>the port, as it is: nand2mario's core on our board, its own 48 MHz clock, keys to the LEDs and the UART</sub></td><td><sub>someone else's core on our board; a bench with device models</sub></td></tr>
<tr><td><sub>1.2</sub></td><td><sub>the SIE on eduSOC's bus, at 108 MHz with a 12 MHz strobe; registers by PeakRDL, an interrupt</sub></td><td><sub>NRZI, bit stuffing, CRC5 and CRC16, SOF every 1 ms; one clock and strobes</sub></td></tr>
<tr><td><sub>1.3</sub></td><td><sub>the host stack in C on eduBOS5: reset, enumeration, descriptors, polling</sub></td><td><sub>control transfers, addresses, the HID boot protocol; CRC16 in C, then in RTL, clocks before and after</sub></td></tr>
<tr><td><sub>1.4</sub></td><td><sub>a keyboard on the console; a USB gamepad drives TetriSaraj; a hub</sub></td><td><sub>HID report descriptors; low speed behind a full-speed hub (PRE)</sub></td></tr>
<tr><td><sub>1.5</sub></td><td><sub>the other side: eduSOC as a full-speed device, a serial port on the PC (CDC-ACM)</sub></td><td><sub>what a device adds: the 1.5 kΩ pull-up, answering in time, descriptors, endpoints</sub></td></tr>
</table>

<div align="center">
  <img alt="Part 1's add-on, between the Tang Nano 20K's header and a USB-A socket. Pins 41 (usb_dp) and 42 (usb_dm), LCD pins that are free in the HDMI build, go through 22 ohm series resistors RS1, RS2 to D+ and D-; RPD1, RPD2, 15 kilohm, pull each line down: the host's side. A USBLC6-2SC6 ESD array sits across D+, D- and VBUS. The board's 5 V pin feeds a TPS2553 power switch with a current limit set by RILIM for 0.5 A; pin 31 (vbus_en) enables it, its open-drain FAULT output goes to pin 77 (vbus_flt_n) with a 10 kilohm pull-up to 3.3 V. VBUS has 120 uF and 100 nF; the 5 V input 10 uF" width="100%" src="0.doc/lab23-part1-host.png">
</div>

## Part 2: our own high-speed PHY

Now eduSOC is the device and the PC is the host. 480 Mb/s is 40 times full speed: a bit lasts 2.08 ns. The FPGA cannot sample it with plain logic; it needs its I/O serializers (IDES, OSER), a delay line, LVDS receivers and a resistor network that turns 3.3 V pins into USB's 400 mV current-mode levels. Then the same wires still do full speed, for the reset and for old hosts.

<table>
<tr><th><sub>Step</sub></th><th><sub>What</sub></th><th><sub>You learn</sub></th></tr>
<tr><td><sub>2.0</sub></td><td><sub>experiment 0: the add-on's first board, a 480 Mb/s pattern from one Tang Nano 20K to another over a USB cable; the eye, measured in delay steps</sub></td><td><sub>an eye and its margins without a scope; what the pins really do</sub></td></tr>
<tr><td><sub>2.1</sub></td><td><sub>the transmitter: OSER, bit stuffing, NRZI, SYNC and EOP</sub></td><td><sub>a serializer; a voltage-mode driver from a divider</sub></td></tr>
<tr><td><sub>2.2</sub></td><td><sub>the receiver: IDES oversampling, clock and data recovery, an elastic buffer</sub></td><td><sub>recover a clock from data; two clocks 1000 ppm apart</sub></td></tr>
<tr><td><sub>2.3</sub></td><td><sub>line states: reset, chirp, squelch, suspend; full speed on the same wires</sub></td><td><sub>the high-speed handshake; switching terminations</sub></td></tr>
<tr><td><sub>2.4</sub></td><td><sub>the SIE at high speed, part 1's grown up, behind a UTMI interface</sub></td><td><sub>a standard PHY interface; answering in 192 bit times</sub></td></tr>
<tr><td><sub>2.5</sub></td><td><sub>a bulk test device the Linux <code>usbtest</code> driver knows; throughput</sub></td><td><sub>endpoints, packets of 512 bytes; where the time goes</sub></td></tr>
<tr><td><sub>2.6</sub></td><td><sub>a real class: a serial port (CDC-ACM), then eduSOC's screen as a webcam (UVC)</sub></td><td><sub>a class the PC needs no driver for</sub></td></tr>
</table>

<div align="center">
  <img alt="Part 2's add-on, a design to verify. Each line has two resistor legs: tx_dp and tx_dm (pins 49, 48, a true LVDS pair used as two 3.3 V outputs with OSER) through RTX 150 ohm, and fs_dp, fs_dm (pins 41, 42) through RT 39 ohm. Together they make a 45 ohm source at 0.8 V open circuit: 400 mV on the line. With both pins low they are the 45 ohm termination; RT alone drives full speed. Pin 31 switches the 1.5 kilohm pull-up on D+. Two true LVDS input pairs read the lines: rxa (pins 27, 28) the data, rxb (pins 29, 30) through 1 kilohm with a 33 kilohm offset pull-up, the squelch. Pin 77 senses VBUS through 10 and 15 kilohm. A USB-C receptacle with 5.1 kilohm on CC1, CC2, a USBLC6-2SC6, and 15 kilohm pull-downs not fitted (host only). A table gives every pin in each line state, and the notes the arithmetic; values marked with a star are set by experiment 0" width="100%" src="0.doc/lab23-part2-hsphy.png">
</div>

**Planned drawings:** the stack, from the C program down to the wire; a packet on the wire (SYNC, PID, data, CRC, EOP) from the bench; the high-speed handshake (chirps) as a timeline; the receiver's samples and the recovered clock; the eye from experiment 0.

## Licenses

<table>
<tr><th><sub>What</sub></th><th><sub>Where</sub></th><th><sub>License</sub></th></tr>
<tr><td><sub>nand2mario/usb_hid_host (part 1, with its NOTICE); its SERV core</sub></td><td><sub>its own folder, as upstream</sub></td><td><sub>Apache-2.0; ISC</sub></td></tr>
<tr><td><sub>our SIE, PHY, firmware, benches, scripts, the add-on boards</sub></td><td><sub>everything else</sub></td><td><sub>BSD-3-Clause</sub></td></tr>
</table>

**Links:** [nand2mario/usb_hid_host](https://github.com/nand2mario/usb_hid_host), [usb_host_pmod](https://github.com/nand2mario/usb_host_pmod) (its add-on, KiCad); [USB 2.0 specification](https://www.usb.org/document-library/usb-20-specification); [USB in a NutShell](https://www.beyondlogic.org/usbnutshell/usb1.shtml) (a light read); [LUNA](https://github.com/greatscottgadgets/luna), an open USB framework (BSD-3-Clause); [ataradov/usb-sniffer](https://github.com/ataradov/usb-sniffer), an open LS/FS/HS sniffer for Wireshark.

-----------
#### End-of-Document
