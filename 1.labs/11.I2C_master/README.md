[Back to **eduBOS5**](../../README.md)

# I2C master (planned)

Two wires, many devices, each with an address. Here it reads your monitor's EDID: the monitor's name and the video modes it supports, over the HDMI cable's DDC lines.

**Hardware:** eduSOC's `i2c_master.sv`, 100 or 400 kHz (a parameter).
- open-drain lines with pull-ups: anyone may pull low, nobody drives high;
- start and stop conditions, the address byte, ACK and NACK;
- clock stretching: a slow device holds SCL low.

**Software:** the I2C driver (`i2c.c`) and the EDID example: read 128 bytes from address `0x50`, check the checksum, print the monitor's name.

**The real-life concept:** shared buses and arbitration by wiring, addressing, handshakes byte by byte.

**Reference:** [openCologne, Bonus 4: I2C Master](https://github.com/chili-chips/openCologne/tree/main/10.Bonus--4--I2C-Master): the same kind of controller (from [openeye-CamSI](https://github.com/chili-chips/openeye-CamSI)) setting up the WM8960 audio codec's registers from a table (`i2c_init.mem`), with the pull-up sizing and a cocotb bench.

-----------
#### End-of-Document
