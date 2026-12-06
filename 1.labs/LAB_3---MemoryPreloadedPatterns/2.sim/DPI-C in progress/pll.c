#include "svdpi.h"
#include "Vlab_3__Dpi.h"
uint32_t cnt = 0;
extern void clkdiv(svLogic clkin, svLogic clkoutd){
   if(clkin == 1){
      cnt++;
   }
   if(cnt%128 == 0) {
      clkoutd = ~clkoutd;
   }
}
