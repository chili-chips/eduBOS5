///////////////////////////////////////////////////////////////////////////////
//
// SPDX-FileCopyrightText: 2022 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//-----------------------------------------------------------------------------
// Description: 
// C++ testbench for labs
///////////////////////////////////////////////////////////////////////////////
#include <stdlib.h>
#include <iostream>
#include <verilated.h>
#include <verilated_fst_c.h>
#include "Vlab_2.h"
#include "Vlab_2___024root.h"

#define MAX_SIM_TIME 3000
vluint64_t sim_time = 0;

int main(int argc, char** argv, char** env) {
    Vlab_2 *dut = new Vlab_2;

    Verilated::traceEverOn(true);
    VerilatedFstC *m_trace = new VerilatedFstC;

    dut->trace(m_trace, 5);
    m_trace->open("waveform.fst");

    dut->arst_n = 0;

    while (sim_time < MAX_SIM_TIME) {
       if (sim_time == 100) {
          dut->arst_n = 1;
       }
       
       if( sim_time % 18 == 0){ 
         dut->clk_27 ^= 1;
       }
       
       //free to edit begin
       if(sim_time == 1500){
          dut->butnS2_n ^= 1;
       }
       // free to edit end

       dut->eval();
       m_trace->dump(sim_time);
       sim_time++;
    }

    m_trace->close();
    delete dut;
    exit(EXIT_SUCCESS);
}
/*
-----------------------------------------------------------------------------
Version History:
-----------------------------------------------------------------------------
 2022/08/22 TI: initial creation    

*/