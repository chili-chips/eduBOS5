# Start-up: the stack at the top of ram (linker.ld), then main
.section .text
.global _start
_start:
    li   sp, 0x202000
    call main
1:  j    1b
