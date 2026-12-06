riscv64-unknown-elf-gcc -mabi=ilp32 -nostdlib -nostartfiles -march=rv32i -mstrict-align -o probajnovilinker.out -T linker.ld main.c 
#-nostartfiles can be added 
#-nostdlib stdlib produces erros of undefined references to ...



#compile with stdlib, stack defined in modified linker
#riscv64-unknown-elf-ld --verbose 
#PROVIDE(__stack_top = ORIGIN(RAM) + LENGTH(RAM));
#riscv64-unknown-elf-gcc -mabi=ilp32 -march=rv32i -mstrict-align -o probajnovilinker.out -T linker.ld  main.c -v
