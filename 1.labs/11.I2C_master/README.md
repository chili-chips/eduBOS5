[< Prev: 10. SPI master](../10.SPI_master/README.md) · [Back to **eduBOS5**](../../README.md) · [Next: 12. SDRAM >](../12.SDRAM/README.md)<!-- nav -->

# I2C master

Your monitor has a name, a birthday and a list of the screens it can show, and it hands them over to anyone who asks on two thin wires inside the HDMI cable.

**What you'll build:** a two-wire bus where many devices share the line, each with an address. With it you read your monitor's EDID: its name and the video modes it supports, over the HDMI cable's DDC lines.

**Where it lives:** Philips invented I2C in 1980. Every HDMI and most DVI and VGA connectors carry it, and so do the temperature sensors, battery gauges and camera modules in phones and laptops.

The chip of this lab has no CPU. It reads the 128 bytes, adds them up and prints one line on your PC. S1 asks again.

```
EDID: maker EDU, name eduSOC-MON, checksum OK
```

## From SPI to I2C

<table>
<tr><th></th><th>🔁 SPI (lab 10)</th><th>🔗 I2C (this lab)</th></tr>
<tr><td>🧵 <b>Wires</b></td><td>4: SCK, MOSI, MISO, a CS_n per device</td><td>2: SCL, SDA, for every device</td></tr>
<tr><td>🎯 <b>Who listens</b></td><td>the device whose CS_n is low</td><td>the device whose address comes first</td></tr>
<tr><td>⚡ <b>Driving a line</b></td><td>push-pull: high and low</td><td>open drain: pull low, or let go</td></tr>
<tr><td>↔️ <b>Direction</b></td><td>both ways at once</td><td>one way at a time, on SDA</td></tr>
<tr><td>🤝 <b>Did it arrive?</b></td><td>nobody says</td><td>the receiver answers each byte: ACK or NACK</td></tr>
<tr><td>🐢 <b>A slow device</b></td><td>must keep up</td><td>holds SCL low: the master waits</td></tr>
<tr><td>🏎️ <b>Speed</b></td><td>13.5 MHz in lab 10</td><td>100 or 400 kHz</td></tr>
</table>

> 💡 **The trick:** nobody ever drives a line high. A resistor does. So any device can pull a line low at any time, and no two devices can fight.

## How it works

### Pull low, or let go

<div align="center">
  <img alt="Two lines, SCL and SDA, each with a 2.2k pull-up resistor to 3.3 V. Three devices hang on both lines: the FPGA (the master, makes SCL), the monitor (its EDID at 0x50) and another device at its own address. Inside each pin a switch to ground: closed is low, open lets the resistor make the line high" width="100%" src="0.doc/lab11-bus.png">
</div>

Each pin of the bus is a switch to ground. Any closed switch makes the line 0; only when all are open is it 1. In the FPGA, the pin's output stays 0, and the flop drives its enable: on pulls low, off lets go (`fpga_iobuf`, `hiz`).

### The rules of the wire

<div align="center">
  <img alt="Left: a START, then data bits; then data bits and a STOP. SDA changes only while SCL is low; while SCL is high it holds still and the receiver reads it. START: SDA falls while SCL is high. STOP: SDA rises while SCL is high. Right, from the bench: after an ACK the device holds SCL low for 15 µs; the master has let go and waits until SCL is high" width="100%" src="0.doc/lab11-rules.png">
</div>

| On the wire | What it means |
|---|---|
| SDA moves, SCL low | the next bit |
| SDA still, SCL high | the receiver reads the bit |
| SDA falls, SCL high | **START**: the bus is taken |
| SDA rises, SCL high | **STOP**: the bus is free |
| SCL stays low after the master let go | **clock stretching**: a device needs time |

### Many masters

I2C lets more than one master share the bus: a CPU and a debugger, or two chips on one sensor. Two steps make that safe:

| Step | What a master does | In `i2c_engine` |
|---|---|---|
| 1️⃣ **Wait for a free bus** | it sees another's START: no START of its own until that one's STOP, plus the bus free time (tBUF) | ✅ `S_WAIT`, tested |
| 2️⃣ **Arbitration** | two START at the same moment: each reads SDA back while it sends. Let go a 1 but read a 0? Another master sent a 0: stop and try later | ❌ not here: [Try it yourself](#try-it-yourself) |

> 💡 **Who wins?** The one sending the 0, as the wired-AND keeps the line low. Nothing is lost: the winner's bits stayed on the wire as if it were alone.

The HDMI DDC lines have one master, us; step 1 costs about 20 lines of RTL and makes the engine polite on a shared bus.

### Read the EDID

<div align="center">
  <img alt="From the bench at 100 kHz: S, a0 (0x50 + write), A, 00 (from byte 0), A; then Sr, a1 (0x50 + read), A, 00 (byte 0), A, ff (byte 1), N, P. The master drives the address and offset bytes; the monitor drives the data and its ACKs" width="100%" src="0.doc/lab11-transaction.png">
</div>

Every byte is 9 clocks: 8 bits, then the receiver's answer. Two steps read the EDID:

1. **Write the offset:** START, `a0` (address `0x50`, write), `00`: "from byte 0".
2. **Read:** a repeated START, `a1` (`0x50`, read), then 128 bytes. The master answers ACK to each one but the last: NACK, "enough". Then STOP.

At 100 kHz that is 131 bytes, about 12 ms. Printing the line takes 4 ms more.

### The 128 bytes

<div align="center">
  <img alt="The EDID's 128 bytes as a 16 by 8 grid, to scale. Green: the header 00 ff ff ff ff ff ff 00 (bytes 0 to 7). Yellow: the maker, bytes 8 and 9, three letters of 5 bits. Blue: the name descriptor, 00 00 00 fc 00 then the name. Purple: byte 127, the checksum. The rest gray" width="100%" src="0.doc/lab11-edid.png">
</div>

| Bytes | What lab 11 does with them |
|---|---|
| 0-7 | the header, `00 ff ff ff ff ff ff 00` (only added up) |
| 8-9 | the maker: three letters, 5 bits each, `1` = `A` |
| 54-125 | four 18-byte descriptors; the one that starts `00 00 00 fc` holds the name, up to 13 characters, ended by `0a` |
| 127 | the checksum: all 128 bytes add up to `00` |

### The chip: lab_11

<div align="center">
  <img alt="Block diagram. S1 on pin 88 starts edid_reader. edid_reader gives go and op to i2c_engine and gets done and the byte back; i2c_engine drives SCL on pin 53 and SDA on pin 52, to the monitor over the HDMI cable. edid_reader passes the edid to edid_printer, which sends text to uart_tx (lab 7), pin 69, to the PC. LED0 shows the answer, LED1 the checksum, LED5 a busy bus. Below, edid_reader's states: S_START, S_ADDR_W (a0), S_OFFSET (00), S_RESTART, S_ADDR_R (a1), S_READ, S_ANSWER (ACK or NACK), S_STOP; S_ANSWER goes back to S_READ 128 times; no ACK to a0, 00 or a1 goes to S_STOP" width="100%" src="0.doc/lab11-blocks.png">
</div>

| Block | Its job |
|---|---|
| [`i2c_engine`](../../2.rtl/1.lib/i2c/i2c_engine.sv) | one step at a time: START, write a byte, read a byte, ACK or NACK, STOP. SCL from counting; waits while a device stretches; a bus stuck 25 ms gets a bus clear (9 clocks, a STOP), or the START gives up |
| [`i2c_pkg`](../../2.rtl/1.lib/i2c/i2c_pkg.sv) | the steps, and the spec's timing in clocks: SCL low 5.0 / 1.5 µs, high 5.0 / 1.0 µs, at 100 / 400 kHz (the spec's minimum: 4.7 / 1.3, 4.0 / 0.6) |
| [`edid_reader`](1.gowin/src/edid_reader.sv) | the state machine: one engine step a state; adds up the bytes, keeps the maker and the name |
| [`edid_printer`](1.gowin/src/edid_printer.sv) | the line of text: `@` becomes a maker letter, `#` a name character |
| [`uart_tx`](../07.UART/1.gowin/src/uart_tx.sv) | lab 7's transmitter, 115200 baud 8N1 |
| [`lab_11`](1.gowin/src/lab_11.sv), [`lab_11_pkg`](1.gowin/src/lab_11_pkg.sv) | the chip: PLL, S1, the LEDs; the EDID's layout |

One clock runs it all, 108 MHz. SCL is a flop's output, not a clock: the engine counts 540 clocks low and 540 high for 100 kHz. The flops that drive the two enables sit in the pins' I/O blocks. Each input passes two flops first (a synchronizer): SCL and SDA come from outside, with no clock of ours.

| On the board | What it does |
|---|---|
| power-up | read the EDID, print the line |
| **S1** | read and print again |
| LED0 | on: the monitor answered (ACK at `0x50`) |
| LED1 | on: the checksum is right |
| LED5 | on: the bus is busy (a blink) |

**Connect it:** nothing to wire. Plug a monitor into the HDMI port; SCL and SDA are its DDC pins 15 and 16. The USB-C cable to the PC, a terminal at 115200 8N1 ([Console](../../6.build/README.md#console)), then press S1.

### The software side

eduSOC has the same engine inside [`i2c_master`](../../2.rtl/1.lib/i2c/i2c_master.sv), behind the registers of `csr.i2c` (`cmd`, `tx`, `rx`, `status`). The driver [`4.sw/drivers/i2c.c`](../../4.sw/drivers/i2c.c) reads a byte like this:

```c
i2c_cmd(addr | CSR__I2C__CMD__READ_bm | (last ? CSR__I2C__CMD__STOP_bm : 0));
do {
  r = CSR(csr.i2c.rx);                       // a read with valid set takes the byte
} while (!(r & CSR__I2C__RX__VALID_bm));
```

The example [`4.sw/examples/edid.c`](../../4.sw/examples/edid.c) reads the same 128 bytes and checks them:

```sh
cd 6.build
make app APP=edid        # -> sw_build/edid/edid.bin
make load APP=edid       # into a running eduSOC, over the UART
```

## The real-life concept

- **A shared bus:** many devices on two wires; the address picks who answers.
- **Open drain:** pull low or let go; a resistor makes the 1. No device can short another.
- **A handshake per byte:** ACK or NACK tells the sender it arrived.
- **Clock stretching:** a slow device slows the master, with no extra wire.
- **One clock and strobes:** SCL made by counting; the inputs through a 2-flop synchronizer.

## Run it

Simulation (WSL or Linux; [JanusHDL](https://que.no/janushdl/), and [Verilator](https://verilator.org) 5 for the lint and the backup):

```sh
bash 2.sim/run-sim.sh                 # lint, then both benches; output in 2.sim/output
SIMS=verilator bash 2.sim/run-sim.sh  # the backup: the same in Verilator
TRACE=1 bash 2.sim/run-sim.sh         # also the pins for the drawings (*.csv)
WAVES=1 bash 2.sim/run-sim.sh         # also tb_lab_11.fst, for WaveCrux
python3 0.doc/draw-lab11.py           # the drawings of 0.doc, from the TRACE=1 files
```

⚠️ **JanusHDL 0.42.0 stops in `tb_i2c_master`** with an error of its own, and the script prints FAILED ([#55](https://github.com/chili-chips/eduBOS5/issues/55)). It is a simulator bug, not a lab bug. Until it is fixed, run `SIMS=verilator bash 2.sim/run-sim.sh`: it passes. The error message suggests `JHDL_SV_IR=0`, but #55 finds wrong results that way: don't trust it.

| Bench | What it checks |
|---|---|
| [`tb_i2c_master`](2.sim/tb_i2c_master.sv) | eduSOC's `i2c_master` against a device that checks the I2C spec at 100 and 400 kHz: SCL low and high, setup and hold of START, STOP and data, the bus free time, START and STOP only between bytes. Write, read, repeated START, NACK at a wrong address, clock stretching; another master holding the bus: ours waits for its STOP plus tBUF; a stuck bus: SDA held low (a bus clear, then the write), SCL held low (ours gives up after 25 ms), SCL held 30 ms in a byte |
| [`tb_lab_11`](2.sim/tb_lab_11.sv) | the chip against eduSOC's EDID model ([`edid_model.sv`](../../5.sim/0.models/edid_model.sv)): the OK line at power-up; a byte changed, S1: BAD; no monitor, S1: "no ACK"; the LEDs; 128 bytes a read; no timing error in the model |

Board (Gowin EDA 1.9.12, on a Windows path), or open tools only (Apicula):

```sh
cd 1.gowin
gw_sh run-gowin.tcl                                 # -> impl/pnr/lab_11.fs; fails if timing is missed
openFPGALoader -b tangnano20k impl/pnr/lab_11.fs    # or the Gowin Programmer

cd ..
bash 3.apicula/run-apicula.sh                       # -> 3.apicula/build/lab_11.fs (Yosys, nextpnr, Apicula)
```

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.42.0, Gowin EDA 1.9.12.04; the Apicula row: OSS CAD Suite 2026-12-09:

<img src="../../0.doc/images/caught.svg" height="16" alt="caught"> caught: a known bug (planted, or an older version) made the bench fail, as it must.

| Check | Result |
|---|---|
| Verilator lint of `lab_11` | clean |
| `tb_i2c_master`, Verilator: write, read, repeated START, NACK, stretching, another master, a stuck bus, at 100 and 400 kHz | ✅ |
| `tb_i2c_master`, JanusHDL `--strict --xprop merge` | ❌ an error of the simulator's own ([#55](https://github.com/chili-chips/eduBOS5/issues/55)) |
| `tb_i2c_master` with a planted bug (the engine does not wait for SCL high) | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> both speeds fail: SCL high too short, data late, a STOP inside a byte, wrong data |
| `tb_i2c_master` with a planted bug (a START does not wait for a free bus) | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> both speeds fail: ours pulls a line low on a busy bus; tBUF 0.03 µs |
| `tb_lab_11`, Verilator (3.5 s) and JanusHDL: 35 ms of the chip, 3 lines | ✅ |
| eduSOC `edid` program (`5.sim/2.soc-rtl`), Verilator, 100 and 400 kHz | ✅ 0 timing errors |
| eduBOS5 `run-lint.sh`, all phases incl. CDC (`checkrtl`); `run-format.sh`; LintCrux; `reuse lint` | 0 findings; clean; clean; compliant |
| Gowin, timing | met: 108 MHz, Fmax 155.4 MHz |
| Gowin, resources | 543 LUT (534 + 9 ALU), 238 registers (9 in the I/O blocks: the SCL and SDA enables, the LEDs, the UART), 1 PLL |
| Apicula, timing; resources | met: Fmax 114.7 MHz; 814 LUT4, 140 ALU, 318 DFF; 7 pin flops in the I/O blocks |

**Status:** simulated; board test pending.

## Try it yourself

1. Print your monitor's name, then its native resolution from the EDID's first detailed timing (bytes 54-71).
2. Scan the bus: try every address and list the ones that answer with an ACK.
3. Set `I2C_KHZ` to 400. Does the bench still pass? How long does the read take now?
4. Light LED2 while a device stretches SCL. How often does your monitor do it?
5. **Bold:** add arbitration ([step 2](#many-masters)): while ours lets SDA go high, read it back; low means another master won, so let both lines go, report "lost" and try again after its STOP. Test it in `tb_i2c_master` with a second master that sends `0x48` while ours sends `0x50`.
6. **Bold:** pick the best video mode your monitor supports, and compare it with the modes of [02.HDMI123](../02.HDMI123/LAB_1---VideoModes/README.md).

## Go further

- [I2C](https://en.wikipedia.org/wiki/I%C2%B2C): the protocol, its speeds and its history.
- [EDID](https://en.wikipedia.org/wiki/Extended_Display_Identification_Data): every byte of the monitor's data, explained.
- [openCologne, Bonus 4: I2C Master](https://github.com/chili-chips/openCologne/tree/main/10.Bonus--4--I2C-Master): the same kind of controller (from [openeye-CamSI](https://github.com/chili-chips/openeye-CamSI)) setting up the WM8960 audio codec's registers from a table (`i2c_init.mem`), with the pull-up sizing and a cocotb bench.

[Next: 12. SDRAM >](../12.SDRAM/README.md)<!-- nav -->

-----------
#### End-of-Document
