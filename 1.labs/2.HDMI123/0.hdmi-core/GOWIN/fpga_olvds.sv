// SPDX-FileCopyrightText: 2022-2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Gowin emulated LVDS output (ELVDS_OBUF): a differential pair from two
//   single-ended pins, o = i, ob = ~i.
//==========================================================================

module fpga_olvds (
    input  logic i,
    output logic o,
    output logic ob
);

  ELVDS_OBUF u_olvds (
      .I  (i),
      .O  (o),
      .OB (ob)
  );

endmodule : fpga_olvds

// -----------------------------------------------------------------------------
// Project:     eduBOS5 HDMI labs
// Description: HDMI video on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
