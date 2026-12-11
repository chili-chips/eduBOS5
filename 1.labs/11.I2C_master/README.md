[< Prev: 10. SPI master](../10.SPI_master/README.md) · [Back to **eduBOS5**](../../README.md)<!-- nav -->

# I2C master (planned)

Your monitor has a name, a birthday and a list of the screens it can show, and it hands them over to anyone who asks on two thin wires inside the HDMI cable.

**What you'll build:** a two-wire bus where many devices share the line, each with an address. With it you read your monitor's EDID: its name and the video modes it supports, over the HDMI cable's DDC lines.

**Where it lives:** Philips invented I2C in 1980. Every HDMI and most DVI and VGA connectors carry it, and so do the temperature sensors, battery gauges and camera modules in phones and laptops.

## How it works

**Hardware:** eduSOC's `i2c_master.sv`, 100 or 400 kHz (a parameter).
- open-drain lines with pull-ups: anyone may pull low, nobody drives high;
- start and stop conditions, the address byte, ACK and NACK;
- clock stretching: a slow device holds SCL low.

**Software:** the I2C driver (`i2c.c`) and the EDID example: read 128 bytes from address `0x50`, check the checksum, print the monitor's name.

**The real-life concept:** shared buses and arbitration by wiring, addressing, handshakes byte by byte.

## Try it yourself

1. Print your monitor's name, then its native resolution from the EDID's first detailed timing.
2. Scan the bus: try every address and list the ones that answer with an ACK.
3. Bold: pick the best video mode your monitor supports, and compare it with the modes of [02.HDMI123](../02.HDMI123/LAB_1---VideoModes/README.md).

## Go further

- [I2C](https://en.wikipedia.org/wiki/I%C2%B2C): the protocol, its speeds and its history.
- [EDID](https://en.wikipedia.org/wiki/Extended_Display_Identification_Data): every byte of the monitor's data, explained.
- [openCologne, Bonus 4: I2C Master](https://github.com/chili-chips/openCologne/tree/main/10.Bonus--4--I2C-Master): the same kind of controller (from [openeye-CamSI](https://github.com/chili-chips/openeye-CamSI)) setting up the WM8960 audio codec's registers from a table (`i2c_init.mem`), with the pull-up sizing and a cocotb bench.

[Next: 12. SDRAM >](../12.SDRAM/README.md)<!-- nav -->

-----------
#### End-of-Document
