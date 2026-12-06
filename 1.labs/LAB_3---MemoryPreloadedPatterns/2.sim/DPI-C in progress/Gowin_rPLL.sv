import "DPI-C" task pll(input logic clkin, output logic clkoutd);
module Gowin_rPLL (
   input logic clkin,
   output logic clkout,
   output logic clkoutd
);
   assign clkout = clkin;
   pll imeplla(clkin,clkoutd);
endmodule : Gowin_rPLL
