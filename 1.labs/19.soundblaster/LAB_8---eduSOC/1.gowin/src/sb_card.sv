// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 19, part 8: a Sound Blaster Pro 2 (CT1600: OPL3, DSP 3.02, CT1345
//   mixer) at 220, with the PC parts it needs, on eduSOC's bus.
//
//     the CPU --> page 5: the PC's I/O ports --> sb_fm     the OPL3
//                                             +-> sb_mixer  the mix --> I2S
//                                             +-> sb_dsp    <-- isa_dma <-- SDRAM
//
//   The I/O page: port p at 0x5000_0000 + 4 p, a byte in bits 7:0 of a
//   word (any store writes the byte, any load reads it). The ports:
//     220, 221  OPL3 bank 0: status / register's number, data
//     222, 223  OPL3 bank 1
//     224, 225  the mixer: index, data
//     226       the DSP's reset
//     228, 229  OPL3 bank 0 again
//     22A       the DSP's read data
//     22C       the DSP's command / data; read: bit 7 busy
//     22E       read: bit 7 a byte to read; the read answers the IRQ
//     388..38B  OPL3 again, the AdLib's ports (an SB Pro 2 has them too)
//     02..0F, 83  DMA channel 1 (isa_dma)
//     20        the 8259's IRR, read: bit 5 IRQ 5, the card's (writes,
//               an EOI, are taken and dropped)
//     80        the POST code: a byte, written and read back (the bench
//               reads the firmware's marks there)
//   Any other port reads ff, as an ISA bus with nothing on it; writes are
//   dropped. Of 220..233 the rest (the CD-ROM's) reads ff.
//   The read status bytes: 2a with bit 7, as DOSBox-X has an SB Pro's.
//
//   A transfer: taken, acted on, answered; an OPL3 write waits for the
//   chip (sb_fm's busy), so the CPU's store takes up to 7 us
//==========================================================================

module sb_card
  import soc_pkg::*;
#(
    parameter int SAMPLE_CLKS = 544,  // OPL3 steps a sample
    parameter int RESET_US    = 20    // the DSP: from its reset to aa
) (
    soc_if.SLV                 bus,       //  the I/O page, from the CPU
    soc_if.MST                 mem,       //  the DMA's reads of the SDRAM
    input  logic               tick_1us,  //i
    input  logic               tick,      //i the I2S frame starts
    input  logic signed [15:0] spk,       //i the PC speaker: eduSOC's synth
    output logic signed [15:0] out_l,     //o the mix, for the next frame
    output logic signed [15:0] out_r,     //o
    output logic               underrun   //o the DSP's FIFO ran empty (sticky)
);

  logic arst_n, clk;

  assign arst_n = bus.arst_n;
  assign clk    = bus.clk;

  //--------------------------------------
  // The transfer: taken, acted on, answered
  //--------------------------------------
  typedef enum logic [1:0] {
    IDLE = 2'd0,  // takes a request
    ACT  = 2'd1,  // one clock: its strobes
    WAIT = 2'd2,  // an OPL3 write in the chip
    ANS  = 2'd3   // rdy
  } card_state_t;

  card_state_t        state;
  logic        [15:0] port;
  logic               is_wr;
  logic        [ 7:0] wdat;
  logic wr, rd;  // ACT, a write, a read
  logic [7:0] rdat;

  assign wr = (state == ACT) & is_wr;
  assign rd = (state == ACT) & ~is_wr;

  // the ports, by name
  logic adlib, fm, fm_status, mix_index, mix_data, dsp_reset, dsp_data, dsp_cmd, dsp_stat;
  logic pic, post;
  logic [1:0] fm_port;  // A1 A0

  assign adlib = (port[15:2] == 14'(16'h0388 >> 2));
  assign fm = (port[15:4] == 12'h022) & ((port[3:2] == 2'b00) | (port[3:1] == 3'b100)) | adlib;
  assign fm_port = adlib ? port[1:0] : (port[3] ? {1'b0, port[0]} : port[1:0]);
  assign fm_status = fm & (fm_port == 2'b00);
  assign mix_index = (port == 16'h0224);
  assign mix_data = (port == 16'h0225);
  assign dsp_reset = (port == 16'h0226);
  assign dsp_data = (port == 16'h022A);
  assign dsp_cmd = (port == 16'h022C);
  assign dsp_stat = (port == 16'h022E);
  assign pic = (port == 16'h0020);
  assign post = (port == 16'h0080);

  logic       fm_busy;
  logic [7:0] fm_stat;
  logic [7:0] mix_rd;
  logic [7:0] dsp_rd;
  logic dsp_avail, dsp_busy;
  logic       dma_hit;
  logic [7:0] dma_rd;
  logic [7:0] post_code;
  logic       irq;  // IRQ 5, the DSP's: the firmware reads it at port 20

  always_ff @(negedge arst_n or posedge clk) begin : _bus
    if (arst_n == 1'b0) begin
      state     <= IDLE;
      port      <= '0;
      is_wr     <= 1'b0;
      wdat      <= '0;
      rdat      <= '0;
      post_code <= '0;
    end
    else begin
      unique case (state)
        IDLE: begin
          if (bus.vld == 1'b1) begin
            port  <= bus.addr[17:2];
            is_wr <= (bus.we != '0);
            wdat  <= bus.wdat[7:0];
            state <= ACT;
          end
        end
        ACT: begin
          if ((is_wr == 1'b1) && (post == 1'b1)) begin
            post_code <= wdat;
          end
          // the byte read, as the port has it now
          rdat <= 8'hFF;
          if (fm_status == 1'b1) begin
            rdat <= fm_stat;
          end
          else if (mix_data == 1'b1) begin
            rdat <= mix_rd;
          end
          else if (dsp_data == 1'b1) begin
            rdat <= dsp_rd;
          end
          else if (dsp_cmd == 1'b1) begin
            rdat <= {dsp_busy, 7'h2A};
          end
          else if (dsp_stat == 1'b1) begin
            rdat <= {dsp_avail, 7'h2A};
          end
          else if (pic == 1'b1) begin
            rdat <= {2'b00, irq, 5'b00000};
          end
          else if (post == 1'b1) begin
            rdat <= post_code;
          end
          else if (dma_hit == 1'b1) begin
            rdat <= dma_rd;
          end
          state <= (is_wr & fm) ? WAIT : ANS;
        end
        WAIT: begin
          if (fm_busy == 1'b0) begin
            state <= ANS;
          end
        end
        default: begin
          state <= IDLE;
        end
      endcase
    end
  end : _bus

  assign bus.rdy  = (state == ANS);
  assign bus.rdat = {24'h0, rdat};

  //--------------------------------------
  // The parts
  //--------------------------------------
  logic signed [15:0] fm_l, fm_r, pcm_l, pcm_r;
  // the blocks' strobes: a write or read of their port
  logic fm_wr, mix_index_wr, mix_data_wr;
  logic dsp_reset_wr, dsp_cmd_wr, dsp_data_rd, dsp_stat_rd;

  assign      fm_wr        = wr & fm;
  assign      mix_index_wr = wr & mix_index;
  assign      mix_data_wr  = wr & mix_data;
  assign      dsp_reset_wr = wr & dsp_reset;
  assign      dsp_cmd_wr   = wr & dsp_cmd;
  assign      dsp_data_rd  = rd & dsp_data;
  assign      dsp_stat_rd  = rd & dsp_stat;
  logic       stereo, lr_reset;
  logic       drq, dack;
  logic [7:0] dma_data;

  sb_fm #(
      .SAMPLE_CLKS (SAMPLE_CLKS)
  ) u_fm (
      .arst_n  (arst_n),
      .clk     (clk),
      .wr      (fm_wr),
      .port    (fm_port),
      .wr_data (wdat),
      .busy    (fm_busy),
      .status  (fm_stat),
      .a       (fm_l),
      .b       (fm_r),
      .fresh   (  /*LINT:OK*/)  // the I2S frame paces this card
  );

  sb_mixer u_mixer (
      .arst_n   (arst_n),
      .clk      (clk),
      .index_wr (mix_index_wr),
      .data_wr  (mix_data_wr),
      .wr_data  (wdat),
      .rd_data  (mix_rd),
      .stereo   (stereo),
      .lr_reset (lr_reset),
      .fm_l     (fm_l),
      .fm_r     (fm_r),
      .pcm_l    (pcm_l),
      .pcm_r    (pcm_r),
      .spk      (spk),
      .tick     (tick),
      .out_l    (out_l),
      .out_r    (out_r)
  );

  sb_dsp #(
      .RESET_US (RESET_US)
  ) u_dsp (
      .arst_n    (arst_n),
      .clk       (clk),
      .tick_1us  (tick_1us),
      .reset_wr  (dsp_reset_wr),
      .cmd_wr    (dsp_cmd_wr),
      .data_rd   (dsp_data_rd),
      .status_rd (dsp_stat_rd),
      .wr_data   (wdat),
      .rd_data   (dsp_rd),
      .rd_avail  (dsp_avail),
      .wr_busy   (dsp_busy),
      .irq       (irq),
      .drq       (drq),
      .dack      (dack),
      .dma_data  (dma_data),
      .stereo    (stereo),
      .lr_reset  (lr_reset),
      .pcm_l     (pcm_l),
      .pcm_r     (pcm_r),
      .underrun  (underrun)
  );

  isa_dma u_dma (
      .arst_n  (arst_n),
      .clk     (clk),
      .port    (port),
      .wr      (wr),
      .rd      (rd),
      .wr_data (wdat),
      .hit     (dma_hit),
      .rd_data (dma_rd),
      .drq     (drq),
      .dack    (dack),
      .data    (dma_data),
      .mem     (mem)
  );

endmodule : sb_card

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 19: Soundblaster
// -----------------------------------------------------------------------------
