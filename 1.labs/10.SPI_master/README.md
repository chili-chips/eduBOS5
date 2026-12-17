[< Prev: 9. TetriSaraj on an RTOS (WIP)](../09.TetriSaraj-RTOS/README.md) · [Back to **eduBOS5**](../../README.md) · [Next: 11. I2C master >](../11.I2C_master/README.md)<!-- nav -->

# SPI master

There is a chip on your board that knows its maker's name and its own size. It tells you if you ask the right way. It is the flash that holds the FPGA's bitstream.

**What you'll build:** a chip with no CPU that talks to that flash over SPI. It reads the flash's ID and its first 16 bytes, prints them on your PC, and shows the ID's last byte on the LEDs. S1 asks again.

```
flash ID: 0b 40 17
bytes at 0x000000: ...
```

**Where it lives:** Motorola built SPI into its microcontrollers in the 1980s. Today it connects displays, sensors and SD cards. Since the mid-2000s a PC's BIOS lives in an SPI flash chip, just like this one.

<div align="center">
  <img alt="Two shift registers, one ring. Left, the SPI master (the FPGA) holds 9f, 1001 1111. Right, the slave (the flash) holds 0b, 0000 1011. MOSI runs from the master's bit 7 over the top into the slave's bit 0 end; MISO runs from the slave's bit 7 into the master's bit 0 end. SCK and CS_n go from the master to the slave. After 8 SCK clocks, the master holds 0b and the flash holds 9f" width="100%" src="0.doc/lab10-spi-ring.png">
</div>

## How it works

### Four wires, one ring

SPI has four wires, all driven by one side, the **master**:

| Wire | From | What it does |
|---|---|---|
| **CS_n** | master | low: "you, listen". It frames a command |
| **SCK** | master | the clock: one bit per period |
| **MOSI** | master | master out, slave in |
| **MISO** | slave | master in, slave out |

Each side has a shift register. MOSI and MISO join them into one ring. Each SCK clock moves every bit one place. After 8 clocks, the two bytes have swapped. So SPI always sends and receives at once (full duplex). To read, the master sends a dummy byte; to write, it ignores what comes back.

### One command on the wire

<div align="center">
  <img alt="From the bench: CS_n falls; SCK runs 32 periods at 13.5 MHz; MOSI carries 9f (read the ID), then three dummy 00 bytes; MISO stays ff during 9f, then carries 0b (the maker, XTX), 40 (the type), 17 (the size, 2 to the 23 bytes = 8 MB). CS_n rises after 2.44 µs" width="100%" src="0.doc/lab10-transaction.png">
</div>

A flash speaks in **commands**: CS_n low, a command byte, maybe an address, then data, CS_n high. Lab 10 uses two:

| Command | Out on MOSI | Back on MISO |
|---|---|---|
| `9f` read the JEDEC ID | `9f`, then 3 dummies | the maker (`0b`: XTX), the type, the size (`17`: 2<sup>23</sup> bytes) |
| `03` read | `03`, a 3-byte address, then dummies | one data byte per dummy, for as long as CS_n stays low |

The flash reads MOSI at each rising SCK edge and changes MISO at each falling edge. That is **mode 0**.

### The four modes

<div align="center">
  <img alt="Four panels from the bench, the byte a5 in each SPI mode. Mode 0: SCK rests low, sampled on the first (rising) edge. Mode 1: rests low, sampled on the second (falling) edge. Mode 2: rests high, sampled on the first (falling) edge. Mode 3: rests high, sampled on the second (rising) edge. Green dashed lines mark the sampling edges, with the bits 1 0 1 0 0 1 0 1; orange lines mark the shifting edges" width="100%" src="0.doc/lab10-modes.png">
</div>

SPI is a family, not one standard. Two bits pick the mode:

- **CPOL**: the level SCK rests at, 0 or 1.
- **CPHA**: 0 samples on the first edge of a bit, so the bit must be out before it. 1 shifts on the first edge and samples on the second.

[`spi_master`](../../2.rtl/1.lib/spi/spi_master.sv) takes both as parameters, and `LSB_FIRST` too. eduSOC uses it twice: mode 0, MSB first for the flash; mode 3, LSB first for the DS2 gamepad of [lab 8](../08.TetriSaraj-Bare/README.md).

### SCK from counting

<div align="center">
  <img alt="SCK from counting. SCK = 108 MHz / (2 x (div + 1)); div 3 gives 4 clocks a half period, 13.5 MHz. A down-counter cnt runs 3, 2, 1, 0, then loads div again; at each 0, sck_int flips at the next clock, and the SCK pin follows a clock later. A clock-by-clock row shows clk, cnt, sck_int and the pin" width="100%" src="0.doc/lab10-divider.png">
</div>

SCK is not a clock of the FPGA. It is a pin that a flop toggles, every `div + 1` clocks of the one 108 MHz clock. It is the trick of lab 7's [baud divider](../07.UART/README.md#the-baud-divider): count clocks, act at 0.

Each pin has its own flop, at the pin (an IOB flop). SCK, MOSI and CS_n leave the chip a clock after the engine decides. MISO goes into a flop first. So `spi_master` takes a MISO bit two clocks after its own sampling edge, while the flash still holds it. That needs `div` ≥ 1: at most 27 MHz.

### The chip: lab_10

<div align="center">
  <img alt="Block diagram. The 27 MHz oscillator on pin 4 feeds fpga_pll, 108 MHz. S1 on pin 88 goes through button_press to want, which gives go to flash_reader. flash_reader sends cs, start and tx to spi_master and gets rx and busy back; spi_master drives pins 59 SCK, 60 CS_n, 61 MOSI and reads 62 MISO from the SPI flash. flash_reader passes done and got to line_printer, which gives valid and data to uart_tx (lab 7) and gets take; uart_tx drives pin 69 to the BL616. got[2] goes to the LEDs on pins 15 to 20" width="100%" src="0.doc/lab10-blocks.png">
</div>

| Block | Its job |
|---|---|
| [`flash_reader`](1.gowin/src/flash_reader.sv) | the state machine: what to send, byte by byte; keeps the answers |
| [`spi_master`](../../2.rtl/1.lib/spi/spi_master.sv) | one byte out and one in; SCK from its divider |
| [`line_printer`](1.gowin/src/line_printer.sv) | turns the 19 bytes into two lines of hex text |
| [`uart_tx`](../07.UART/1.gowin/src/uart_tx.sv) | lab 7's transmitter, 115200 baud 8N1 |
| [`lab_10`](1.gowin/src/lab_10.sv) | the chip: PLL, S1, when to read, the LEDs |
| [`lab_10_pkg`](1.gowin/src/lab_10_pkg.sv) | the commands, the byte counts, the clocks per UART bit |

One clock runs it all: 108 MHz from [`fpga_pll`](../../2.rtl/1.lib/0.vendor/GOWIN/fpga_pll.sv). S1 uses `button_press` of [GPIO lab 3](../00.GPIO-LED-PushButton/README.md).

| On the board | What it does |
|---|---|
| power-up | read the flash, print the two lines |
| **S1** | read and print again (a press while printing waits for the line to end) |
| LED0-LED5 | the ID's last byte, `0x17` = `010111`: a lit LED is a 1 |

### The state machine

<div align="center">
  <img alt="flash_reader's states. S_IDLE, CS_n high, goes on go to S_ID: CS_n low, 4 bytes, out 9f 00 00 00, in ff 0b 40 17, keep bytes 1 to 3 as got[0..2]. After byte 3, S_GAP: CS_n high for 8 clocks. Then S_READ: CS_n low, 20 bytes, out 03, the address 00 00 00, then 16 dummies; in ff four times, then a5 b4 87 ... 5a, kept as got[3..18]. After byte 19, back to S_IDLE, and the printer starts" width="100%" src="0.doc/lab10-fsm.png">
</div>

`n` counts the bytes of a command. One byte with `spi_master` is always the same dance: pulse `start`, wait until `busy` falls, `n + 1`. What byte `n` sends is a small table:

```systemverilog
unique case (state)
  S_ID: begin
    if (n == '0) spi_tx = CMD_RDID;                  // 9f, then dummies
    last = (n == N_W'(N_ID));
  end
  S_READ: begin
    unique0 case (n)
      N_W'(0): spi_tx = CMD_READ;                    // 03
      N_W'(1): spi_tx = READ_ADDR[23:16];            // the address, 3 bytes
      ...
```

The answers go into `got`, a shift register of 19 bytes. `line_printer` then walks a template, `"flash ID: ## ## ##"`: each `#` becomes a hex digit of the next byte.

Reading takes about 15 µs. Printing takes 7.6 ms: the UART is 500 times slower than the flash.

### Connect it

<div align="center">
  <img alt="The Tang Nano 20K. A PC with a terminal at 115200 8N1 connects by USB-C. On the board, the GW2AR-18 FPGA, the BL616 and the flash XT25F64F, with four wires from the FPGA to the flash: 59 SCK, 60 CS_n, 61 MOSI, 62 MISO. S1 at the lower left; LED0 to LED5 show 1 1 1 0 1 0, that is 0x17" width="100%" src="0.doc/lab10-board.png">
</div>

1. **Nothing to wire.** The flash and its four wires are on the board. At power-up the FPGA reads its own bitstream over these pins (MSPI). Then `-use_mspi_as_gpio` hands them to `lab_10`.
2. **The USB-C cable** to the PC. Open the board's serial port in a terminal, 115200 baud 8N1 ([Console](../../6.build/README.md#console), as in [lab 7](../07.UART/README.md)).
3. The first lines go out at power-up, before your terminal is open. **Press S1** to see them.

On the board, the bytes at `0x000000` are the start of the bitstream itself, not the bench's `a5 b4 87 ...`.

### The software side

eduSOC has the same `spi_master`, behind three registers (`csr.spi.ctrl`, `tx`, `rx`), and a C driver for it: [`4.sw/drivers/flash.c`](../../4.sw/drivers/flash.c). One byte from C:

```c
static uint8_t spi_xfer(uint8_t b) {
  CSR(csr.spi.tx) = b;                       // one store: the byte goes out
  uint32_t r;
  do {
    r = CSR(csr.spi.rx);
  } while (r & CSR__SPI__RX__BUSY_bm);       // wait until busy falls
  return (uint8_t)(r & CSR__SPI__RX__DATA_bm);
}
```

The same dance as `flash_reader`: start, wait for busy, take the byte. The example [`4.sw/examples/flash.c`](../../4.sw/examples/flash.c) prints the same two lines as lab 10, then erases and programs a sector of its own (never the bitstream):

```sh
cd 6.build
make app APP=flash       # -> sw_build/flash/flash.bin
make load APP=flash      # into a running eduSOC, over the UART
```

## The real-life concept

- **A synchronous serial bus:** the master sends the clock with the data, so nobody has to agree on a baud rate (compare [lab 7](../07.UART/README.md)).
- **Full duplex shifting:** a byte out is a byte in, always.
- **Command, address, data:** the protocol of flash, SD cards, displays and many sensors.
- **Modes:** read the slave's datasheet for its CPOL and CPHA before the first byte.
- **One clock and strobes:** a slow interface clock made by counting, no second clock domain.

## Run it

Simulation (WSL or Linux; [JanusHDL](https://que.no/janushdl/), and [Verilator](https://verilator.org) 5 for the lint and the backup):

```sh
bash 2.sim/run-sim.sh                 # lint, then both benches; output in 2.sim/output
SIMS=verilator bash 2.sim/run-sim.sh  # the backup: the same in Verilator
TRACE=1 bash 2.sim/run-sim.sh         # also the pins for the drawings (*.csv)
WAVES=1 bash 2.sim/run-sim.sh         # also tb_lab_10.fst, for WaveCrux
python3 0.doc/draw-lab10.py           # the drawings of 0.doc, from the TRACE=1 files
```

| Bench | What it checks |
|---|---|
| [`tb_spi_master`](2.sim/tb_spi_master.sv) | `spi_master` alone, in all 4 modes, MSB and LSB first, at `div` 1, 2 and 5. A slave that knows only the SPI rules checks: SCK at rest when CS_n moves; every half period `div + 1` clocks; 16 edges a byte; MOSI steady half a period around each sampling edge; the bytes both ways |
| [`tb_lab_10`](2.sim/tb_lab_10.sv) | the chip against eduSOC's flash model ([`spi_flash_model.sv`](../../5.sim/0.models/spi_flash_model.sv)). The two lines, byte for byte, at power-up and after S1; S1 during a print waits; SCK at 13.5 MHz; 2 commands per read; the LEDs show `0x17`; no bus error in the model |

Board (Gowin EDA 1.9.12, on a Windows path), or open tools only (Apicula):

```sh
cd 1.gowin
gw_sh run-gowin.tcl                                 # -> impl/pnr/lab_10.fs; fails if timing is missed
openFPGALoader -b tangnano20k impl/pnr/lab_10.fs    # or the Gowin Programmer

bash 3.apicula/run-apicula.sh                       # -> 3.apicula/build/lab_10.fs (Yosys, nextpnr, Apicula)
```

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.38.0, Gowin EDA 1.9.12.04, OSS CAD Suite 2026-12-09, 2026-12-14 (the benches: 2026-12-15):

<img src="../../0.doc/images/caught.svg" height="16" alt="caught"> caught: a known bug (planted, or an older version) made the bench fail, as it must.

| Check | Result |
|---|---|
| Verilator lint of `lab_10` | clean |
| `tb_spi_master`, Verilator and JanusHDL `--strict --xprop merge`: 8 configurations, 168 bytes | ✅ |
| `tb_spi_master` with a planted bug (CPHA ignored when sampling) | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> modes 1 and 3 fail |
| `tb_lab_10`, Verilator (3.4 s) and JanusHDL (69 s): 31 ms of the chip, 8 lines | ✅ |
| eduBOS5 `run-lint.sh`, all phases incl. CDC (`checkrtl`); `run-format.sh --check`; LintCrux; `reuse lint` | 0 findings; clean; clean; compliant |
| Gowin, timing | met: 108 MHz, Fmax 157.5 MHz |
| Gowin, resources | 340 LUT, 297 registers (12 in the I/O blocks), 1 PLL |
| Apicula, timing; resources | met: Fmax 119.3 MHz; 859 LUT4, 90 ALU, 292 DFF; 12 pin flops in the I/O blocks |

**Status:** simulated; board test pending.

## Try it yourself

1. Read the JEDEC ID and look the maker up in the JEDEC list ([JEP106](https://en.wikipedia.org/wiki/JEDEC)): who is `0b`?
2. Read 16 bytes from another address, say `0x100000`, where eduSOC's flash example writes. Change `READ_ADDR` and the text in `line_printer`.
3. Set `SPI_DIV` to 1 (27 MHz), then to 53 (1 MHz). Does the bench still pass? On the board, what limits the clock: the flash, the wires or the MISO flop?
4. Use S2 to switch between the two speeds, and light LED5 at the slow one.
5. **Bold:** read the status register (command `05`) and print it too. Then try `ab`, "release from deep power-down", and find in the datasheet why a careful driver sends it first.

## Go further

- [Serial Peripheral Interface](https://en.wikipedia.org/wiki/Serial_Peripheral_Interface): the modes, daisy chains, Quad SPI.
- [SPI tutorial](https://learn.sparkfun.com/tutorials/serial-peripheral-interface-spi) (SparkFun): the wires and the timing, with pictures.
- [Shift register](https://en.wikipedia.org/wiki/Shift_register): the part at both ends of the wire.
- [Flash memory](https://en.wikipedia.org/wiki/Flash_memory): NOR and NAND, and why you erase before you write. Erasing and writing come in [13.solid-storage](../13.solid-storage).

[Next: 11. I2C master >](../11.I2C_master/README.md)<!-- nav -->

-----------
#### End-of-Document
