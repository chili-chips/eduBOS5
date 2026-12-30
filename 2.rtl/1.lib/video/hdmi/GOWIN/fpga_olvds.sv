// SPDX-FileCopyrightText: 2022-2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Gowin true LVDS output (TLVDS_OBUF): a differential pair, o = i,
//   ob = ~i. The Tang Nano 20K's HDMI pins are true-LVDS pairs: Apicula
//   takes only TLVDS_OBUF there (Gowin EDA takes ELVDS_OBUF too).
//==========================================================================

module fpga_olvds (
    input  logic i,
    output logic o,
    output logic ob
);

  TLVDS_OBUF u_olvds (
      .I  (i),
      .O  (o),
      .OB (ob)
  );

endmodule : fpga_olvds

// -----------------------------------------------------------------------------
// Project:     eduBOS5 HDMI labs
// Description: HDMI video on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
