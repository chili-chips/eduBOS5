import "DPI-C" task clkdiv(input logic hclkin, input logic resetn, output logic clkout);
module Gowin_CLKDIV(
   output logic clkout,       //output clkout
   input logic hclkin,      //input hclkin
   input logic resetn       //input resetn
);
clkdiv imeclkdiva(hclkin,resetn,clkout);
   
endmodule : Gowin_CLKDIV
