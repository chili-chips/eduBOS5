[Back to **eduBOS5**](../../README.md)

# TetriSaraj on bare metal (planned)

The [openXC7-TetriSaraj](https://github.com/chili-chips/openXC7-TetriSaraj) game on eduSOC: the CPU of [06.CPU123](../06.CPU123) plays, the [fake frame buffer](../03.fake-frame-buffer) shows the board, the buttons (or the gamepad) steer.

**Hardware:** eduSOC with the frame buffer on its bus: the same IP that the state machines of labs 3 and 4 drove, now written by the CPU.

**Software:** one C program, no operating system: a main loop that reads the input, moves the piece, clears rows and updates the frame buffer in the blanking.

**The real-life concept:** bare-metal firmware: the superloop, polling, timing by counting cycles.

**Next:** [09.TetriSaraj-RTOS](../09.TetriSaraj-RTOS): the same game on FreeRTOS.

-----------
#### End-of-Document
