    addi t0 , x0,   1000 
    
    sw t0, 28(x0)
    sh t0, 32(x0)
    sb t0, 36(x0)
    lw t1, 32(x0)
    lw t1, 36(x0)
    
    lw t1, 28(x0)
    lh t2, 28(x0)
    lb t3, 28(x0)
    
        /*This is the part that works*/
    addi t0 , x0,   1000  /*set initial values into regs*/
    
    sw t0, 28(x0)         /*Test store instructions*/
    sh t0, 32(x0)
    sb t0, 36(x0)
    
    lw t1, 32(x0)         /*Test both load and store*/
    lw t1, 36(x0)
    lw t1, 28(x0)
    lh t2, 28(x0)
    lb t3, 28(x0)



    /*New testing sequences*/
    //99034892
    /*Fill location 40 with 4 different bytes then load them*/
    lui x1, 0x5e72
    addi x1, x1, 1804
    sb x1, 40(x0)
    sb x1, 41(x0)
    sb x1, 42(x0)
    sb x1, 43(x0)

    lb t4, 40(x0) /*x5=00*/
    lb t5, 41(x0) /*x6=CA*/
    lb t6, 42(x0) /*x7=9A*/
    lb x8, 43(x0) /*x8=3B*/

    /*now lets load upper and lower halfs*/
    lh x9, 40(x0) /*x9=CA00*/
    lh x10, 42(x0)/*x10=3B9A*/

    /*test sh upper*/
    sh x1, 46(x0)
    lw x11, 44(x0) /*t01=3B9A*/



