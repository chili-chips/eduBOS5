MEMORY
{
    rom (rx)  : ORIGIN = 0x000000000, LENGTH = 0x800
    ram (xrw) : ORIGIN = 0x200000, LENGTH = 0x2000
}
SECTIONS
{
    .text ALIGN(4) : { *(.text) } > rom

    
    .data : {                                  /*AT(0X0000000) AS LOAD MEMORY ADDRESS*/
       /* _sdata=.;*/
       /*PROVIDE( __global_pointer$ = . +0x800); compile with stdlib*/
        . = ALIGN(4);
        *(.data)
    } > ram

    .bss :{                                   /*AT(SIZEOF(.data))*/
        . = ALIGN(4);
        __bss_start = .;
        *(.bss)
    } > ram
    _end = .;
}