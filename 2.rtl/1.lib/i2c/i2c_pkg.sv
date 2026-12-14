// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   I2C: the operations of i2c_engine, and the bus timing it keeps.
//
//   The timing is the I2C specification's (NXP UM10204, "I2C-bus
//   specification and user manual", the table of SDA and SCL bus timing),
//   with a margin. Two lengths, tLOW and tHIGH, give all the others:
//
//                                    100 kHz       400 kHz       the spec, at least
//     SCL low           tLOW         5.0 us        1.5 us        4.7 us / 1.3 us
//     SCL high          tHIGH        5.0 us        1.0 us        4.0 us / 0.6 us
//     START hold        tHD;STA      tHIGH                       4.0 us / 0.6 us
//     rep. START setup  tSU;STA      tHIGH                       4.7 us / 0.6 us
//     STOP setup        tSU;STO      tHIGH                       4.0 us / 0.6 us
//     bus free          tBUF         tLOW                        4.7 us / 1.3 us
//     SDA hold          tHD;DAT      tLOW / 4      1.25 us       0, and at most
//                                                  0.37 us       3.45 us / 0.9 us
//     SDA setup         tSU;DAT      3 x tLOW / 4                250 ns / 100 ns
//
//   One SCL period is tLOW + tHIGH: 10 us (100 kHz) or 2.5 us (400 kHz),
//   plus the time the line takes to rise.
//==========================================================================

package i2c_pkg;

  // what i2c_engine does for one go
  typedef enum logic [2:0] {
    I2C_START,  // a START; a repeated START when the bus is ours already
    I2C_WRITE,  // 8 bits out, then the device's ACK bit in
    I2C_READ,   // 8 bits in
    I2C_ACK,    // our answer to a byte we read: ACK (more) or NACK (enough)
    I2C_STOP    // a STOP: the bus is free again
  } i2c_op_t;

  // SCL low and SCL high, in ns, for a bus clock of khz: 100 or 400
  function automatic int t_low_ns(input int khz);
    return (khz == 400) ? 1500 : 5000;
  endfunction

  function automatic int t_high_ns(input int khz);
    return (khz == 400) ? 1000 : 5000;
  endfunction

  // ns in whole clocks of clk_mhz, rounded up: never shorter than asked
  function automatic int ns_to_clks(input int ns, input int clk_mhz);
    return (ns * clk_mhz + 999) / 1000;
  endfunction

endpackage : i2c_pkg

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
