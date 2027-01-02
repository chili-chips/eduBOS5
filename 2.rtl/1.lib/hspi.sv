// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The FPGA end of a link to the BL616 (csr.hspi), on the four lines the
//   Tang Nano 20K wires between the two chips: SCLK (pin 13), CSN (86),
//   DIR (75) and DAT (76). The BL616 is the master: it drives SCLK, CSN and
//   DIR; DAT goes the way DIR says. SPI mode 0, MSB first, bytes:
//    - DIR = 0, the BL616 writes: the FPGA samples DAT on SCLK rising
//      edges; each byte goes into the rx FIFO (16 bytes; lost when full:
//      status.rx_oflow)
//    - DIR = 1, the BL616 reads: the FPGA drives DAT with the tx FIFO's
//      bytes, from CSN falling, a bit after each SCLK falling edge. A byte
//      leaves the FIFO once its eighth bit is out; with the FIFO empty the
//      BL616 reads 0x00 (status.tx_uflow)
//   DIR is set before CSN falls and kept until CSN rises. The FPGA drives
//   DAT only while CSN is low and DIR is 1, and never drives DIR: on the
//   BL616 it is GPIO2, its boot strap.
//
//   The lines are sampled on the system clock (two flops each), so SCLK
//   may run to about 10 MHz: for a read the BL616 must allow the FPGA
//   about 50 ns from SCLK falling to its next bit. After a read the FPGA
//   lets DAT go about 30 ns after CSN rises: the BL616 drives DAT again
//   only after that.
//
//   The BL616 side needs its own firmware for this link (README.md): the
//   stock BL616 firmware of the board is the USB debugger and UART, and
//   does not drive these lines.
//==========================================================================

module hspi
  import csr_pkg::*;
#(
    parameter int FIFO_AW = 4  // 2**FIFO_AW bytes each way
) (
    input  logic           arst_n,
    input  logic           clk,

    input  csr__out_t      from_csr,
    output csr__hspi__in_t to_csr,

    input  logic           sclk,      // pins, from the BL616
    input  logic           csn,
    input  logic           dir,
    inout  wire            dat
);

  //--------------------------------------------------------
  // the lines: two flops each (the first one at the pin)
  //--------------------------------------------------------
  logic [1:0] sclk_s, csn_s, dir_s, dat_s;
  logic sclk_d, csn_d;  // the synchronized lines a clock earlier
  logic dat_pad;  // DAT, from the IOBUF
  logic dat_out, dat_hiz;  // to the IOBUF: flops

  always_ff @(negedge arst_n or posedge clk) begin : _sync
    if (arst_n == 1'b0) begin
      sclk_s <= '0;
      csn_s  <= '1;
      dir_s  <= '0;
      dat_s  <= '0;
      sclk_d <= 1'b0;
      csn_d  <= 1'b1;
    end
    else begin
      sclk_s <= {sclk_s[0], sclk};
      csn_s  <= {csn_s[0], csn};
      dir_s  <= {dir_s[0], dir};
      dat_s  <= {dat_s[0], dat_pad};
      sclk_d <= sclk_s[1];
      csn_d  <= csn_s[1];
    end
  end : _sync

  logic active, rise, fall, start, rd_mode;

  assign active  = ~csn_s[1];
  assign rise    = active & sclk_s[1] & ~sclk_d;
  assign fall    = active & ~sclk_s[1] & sclk_d;
  assign start   = active & csn_d;  // CSN fell
  assign rd_mode = dir_s[1];  // 1: the BL616 reads

  fpga_iobuf u_dat (
      .i   (dat_out),
      .o   (dat_pad),
      .hiz (dat_hiz),
      .pad (dat)
  );

  //--------------------------------------------------------
  // the FIFOs
  //--------------------------------------------------------
  logic [7:0] rx_din, rx_dout, tx_dout;
  logic rx_we, rx_empty, rx_full;
  logic tx_re, tx_empty, tx_full;
  logic rx_pop;  // a clock after a read of csr.hspi.rx (_reads)

  sync_fifo_ram #(
      .DWIDTH (8),
      .AWIDTH (FIFO_AW)
  ) u_rx_fifo (
      .arst_n    (arst_n),
      .clk       (clk),
      .din       (rx_din),
      .we        (rx_we),
      .re        (rx_pop),
      .empty     (rx_empty),
      .full      (rx_full),
      .dout_comb (rx_dout)
  );

  sync_fifo_ram #(
      .DWIDTH (8),
      .AWIDTH (FIFO_AW)
  ) u_tx_fifo (
      .arst_n    (arst_n),
      .clk       (clk),
      .din       (from_csr.hspi.tx.data.value),
      .we        (from_csr.hspi.tx_trigger.write.value),
      .re        (tx_re),
      .empty     (tx_empty),
      .full      (tx_full),
      .dout_comb (tx_dout)
  );

  //--------------------------------------------------------
  // the bytes
  //--------------------------------------------------------
  logic [2:0] nbit;  // bits of this byte done
  logic [6:0] sh;  // in: the bits so far; out: the bits still to go, next at the top
  logic       from_fifo;  // the byte going out is the tx FIFO's head
  logic rx_oflow, tx_uflow;
  logic rx_read, rx_had_byte;  // rx was read a clock ago; the FIFO held a byte then
  logic st_read;  // status was read a clock ago
  logic rx_oflow_new, tx_uflow_new;  // set a clock ago: after the read saw them
  logic byte_in, byte_out;  // the eighth bit: in, out

  assign byte_in  = rise & ~rd_mode & (nbit == 3'd7);
  assign byte_out = rise & rd_mode & (nbit == 3'd7);
  assign rx_din   = {sh[6:0], dat_s[1]};
  assign rx_we    = byte_in & ~rx_full;
  assign tx_re    = byte_out & from_fifo;

  always_ff @(negedge arst_n or posedge clk) begin : _bytes
    if (arst_n == 1'b0) begin
      nbit      <= '0;
      sh        <= '0;
      from_fifo <= 1'b0;
      rx_oflow  <= 1'b0;
      tx_uflow  <= 1'b0;
      dat_out   <= 1'b0;
      dat_hiz   <= 1'b1;
    end
    else begin
      dat_hiz <= ~(active & rd_mode);

      // a read starts: the first byte out, its top bit at once
      if ((start == 1'b1) || ((fall == 1'b1) && (rd_mode == 1'b1) && (nbit == 3'd0))) begin
        sh        <= tx_empty ? 7'h00 : tx_dout[6:0];
        from_fifo <= ~tx_empty;
        dat_out   <= ~tx_empty & tx_dout[7];
      end
      else if ((fall == 1'b1) && (rd_mode == 1'b1)) begin
        dat_out <= sh[6];
        sh      <= {sh[5:0], 1'b0};
      end

      if (rise == 1'b1) begin
        nbit <= nbit + 3'd1;
        if (rd_mode == 1'b0) begin
          sh <= {sh[5:0], dat_s[1]};
        end
      end
      if (active == 1'b0) begin
        nbit <= '0;
      end

      // sticky until a read of status, which returns them; an event in
      // the clock of the read, or the clock after, stays for the next read
      if ((byte_in == 1'b1) && (rx_full == 1'b1)) begin
        rx_oflow <= 1'b1;
      end
      else if ((st_read == 1'b1) && (rx_oflow_new == 1'b0)) begin
        rx_oflow <= 1'b0;
      end

      if ((byte_out == 1'b1) && (from_fifo == 1'b0)) begin
        tx_uflow <= 1'b1;
      end
      else if ((st_read == 1'b1) && (tx_uflow_new == 1'b0)) begin
        tx_uflow <= 1'b0;
      end
    end
  end : _bytes

  //--------------------------------------------------------
  // the reads: rx pops its byte, status clears its flags, a clock after
  // the read, off the CSR decode path (timing). A read returned the state
  // of its own clock, so act on that: pop only a byte it saw, keep a flag
  // set after it. The next CSR read comes 5 clocks later at least.
  //--------------------------------------------------------
  always_ff @(negedge arst_n or posedge clk) begin : _reads
    if (arst_n == 1'b0) begin
      rx_read      <= 1'b0;
      rx_had_byte  <= 1'b0;
      st_read      <= 1'b0;
      rx_oflow_new <= 1'b0;
      tx_uflow_new <= 1'b0;
    end
    else begin
      rx_read      <= from_csr.hspi.rx.data.swacc;
      rx_had_byte  <= ~rx_empty;
      st_read      <= from_csr.hspi.status.tx_full.swacc;
      rx_oflow_new <= byte_in & rx_full;
      tx_uflow_new <= byte_out & ~from_fifo;
    end
  end : _reads

  assign rx_pop = rx_read & rx_had_byte;

  always_comb begin : _to_csr
    to_csr.rx.valid.next        = ~rx_empty;
    // the data 0 while the FIFO is empty: its RAM has no reset, so a
    // 4-state simulator reads X there, as in uart.sv
    to_csr.rx.data.next         = rx_dout & {8{~rx_empty}};
    to_csr.status.tx_full.next  = tx_full;
    to_csr.status.tx_empty.next = tx_empty;
    to_csr.status.rx_oflow.next = rx_oflow;
    to_csr.status.tx_uflow.next = tx_uflow;
    to_csr.status.active.next   = active;
  end : _to_csr

endmodule : hspi

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
