#include <stdio.h>


char *p = _led; //led is a symbol linked in the linker 
int main(int argc, char *argv[]){
    int a = 0;
    while (1) {
        a = a + 1;
    }
    return 0;
}