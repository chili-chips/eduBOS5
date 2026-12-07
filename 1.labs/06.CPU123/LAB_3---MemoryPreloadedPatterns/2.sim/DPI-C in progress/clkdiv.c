#include "svdpi.h"
#include "Vlab_3__Dpi.h"
uint32_t cnt = 0;
extern void clkdiv(svLogic hclkin, svLogic resetn, svLogic clkout){
   if(resetn == 0){
      cnt = 0;
   }
   else if (hclkin == 1){
      cnt++;
   }
   if(cnt%8 == 0 && resetn != 0) {
      clkout = ~clkout;
   }
}
int main(){}