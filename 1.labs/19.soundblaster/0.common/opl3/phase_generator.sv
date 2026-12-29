// SPDX-FileCopyrightText: 2014-2026 Greg Taylor <gtaylor@sonic.net>
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: LGPL-3.0-or-later

/*******************************************************************************
#   +html+<pre>
#
#   FILENAME: phase_generator.sv
#   AUTHOR: Greg Taylor     CREATION DATE: 13 Oct 2014
#
#   DESCRIPTION:
#
#   CHANGE HISTORY:
#   3 June 2024     Greg Taylor
#       Refactored to match implementation in https://github.com/nukeykt/Nuked-OPL3
#
#   13 Oct 2014    Greg Taylor
#       Initial version
#   2026          eduBOS5 lab 19, part 3 (Chili.CHIPS)
#       The phase comes from opl3_phase, which keeps the accumulators:
#       phase_p2 in, phase_inc_p2 and pg_reset_p2 out, phase_acc_mem gone
#   2026          eduBOS5 lab 19, part 4 (Chili.CHIPS)
#       opl3_wave takes the place of the waveforms, both tables and the
#       gain, p3 to p6; reset in, for it
#   21 Dec 2026   Chili.CHIPS
#       From opl3_fpga/operator/src/phase_generator.sv. srst_n in, not reset:
#       opl3_wave takes it as it is
#
#   Copyright (C) 2014 Greg Taylor <gtaylor@sonic.net>
#
#   This file is part of OPL3 FPGA.
#
#   OPL3 FPGA is free software: you can redistribute it and/or modify
#   it under the terms of the GNU Lesser General Public License as published by
#   the Free Software Foundation, either version 3 of the License, or
#   (at your option) any later version.
#
#   OPL3 FPGA is distributed in the hope that it will be useful,
#   but WITHOUT ANY WARRANTY; without even the implied warranty of
#   MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
#   GNU Lesser General Public License for more details.
#
#   You should have received a copy of the GNU Lesser General Public License
#   along with OPL3 FPGA.  If not, see <http://www.gnu.org/licenses/>.
#
#   Original Java Code:
#   Copyright (C) 2008 Robson Cozendey <robson@cozendey.com>
#
#   Original C++ Code:
#   Copyright (C) 2013-2020 Nuke.YKT
#
#   Some code based on forum posts in:
#   http://forums.submarine.org.uk/phpBB/viewforum.php?f=9,
#   Copyright (C) 2010-2013 by carbon14 and opl3
#
#******************************************************************************/
`default_nettype none

module phase_generator
    import opl3_pkg::*;
    import opl3_regs_pkg::*;
(
    input wire clk,
    input wire srst_n, // reset: on at once, off on clk
    input wire sample_clk_en,
    input wire is_new,
    input wire [BANK_NUM_WIDTH-1:0] bank_num,
    input wire [OP_NUM_WIDTH-1:0] op_num,
    input wire [PHASE_FINAL_WIDTH-1:0] phase_p2, // from opl3_phase
    input wire [REG_WS_WIDTH-1:0] ws,
    input wire [FINAL_ENV_WIDTH-1:0] env_p3,
    input wire [OP_OUT_WIDTH-1:0] modulation_p1,
    input var operator_t op_type_p0,
    output logic signed [OP_OUT_WIDTH-1:0] out_p6
);
    localparam PIPELINE_DELAY = 3;

    logic [PIPELINE_DELAY:1] sample_clk_en_p;
    logic [PHASE_FINAL_WIDTH-1:0] final_phase_p3;
    logic [PHASE_FINAL_WIDTH-1:0] rhythm_phase_p3;
    logic [REG_WS_WIDTH-1:0] ws_post_opl_p0;
    logic [PIPELINE_DELAY:1] [REG_WS_WIDTH-1:0] ws_post_opl_p;
    logic [PIPELINE_DELAY:2] [OP_OUT_WIDTH-1:0] modulation_p;

    pipeline_sr #(
        .ENDING_CYCLE(PIPELINE_DELAY)
    ) sample_clk_en_sr (
        .clk,
        .in(sample_clk_en),
        .out(sample_clk_en_p)
    );

    pipeline_sr #(
        .DATA_WIDTH(OP_OUT_WIDTH),
        .STARTING_CYCLE(2),
        .ENDING_CYCLE(PIPELINE_DELAY)
    ) modulation_sr (
        .clk,
        .in(modulation_p1),
        .out(modulation_p)
    );

    // OPL2 only supports first 4 waveforms
    always_comb begin
        ws_post_opl_p0 = ws;
        ws_post_opl_p0[2] = ws[2] && is_new;
    end

    pipeline_sr #(
        .DATA_WIDTH(REG_WS_WIDTH),
        .ENDING_CYCLE(PIPELINE_DELAY)
    ) ws_post_opl_sr (
        .clk,
        .in(ws_post_opl_p0),
        .out(ws_post_opl_p)
    );

    // Some rhythm instruments modify the phase, otherwise pass-through normally.
    // Bottom bits of phase accumulator are fractional and get dropped off.
     calc_rhythm_phase calc_rhythm_phase (
        .clk,
        .sample_clk_en,
        .bank_num,
        .op_num,
        .phase_p2,
        .op_type_p0,
        .rhythm_phase_p3
    );

    always_comb final_phase_p3 = PHASE_FINAL_WIDTH'(rhythm_phase_p3 + modulation_p[3]);

    // the waveform, the tables, the gain: part 4
    opl3_wave u_wave (
        .clk,
        .srst_n,
        .ce(1'b1),
        .op_en_p3(sample_clk_en_p[3]),
        .phase_p3(final_phase_p3),
        .ws_p3(wave_e'(ws_post_opl_p[3])),
        .env_p3,
        .out_p6
    );

endmodule
`default_nettype wire
