[< Prev: 8. TetriSaraj on bare metal](../08.TetriSaraj-Bare/README.md) · [Back to **eduBOS5**](../../README.md)<!-- nav -->

# TetriSaraj on an RTOS (planned)

In 1997 Mars Pathfinder kept resetting itself on Mars. The cause was a classic real-time bug, priority inversion, and the fix was uploaded from Earth. This lab is where you meet that kind of bug, on a much smaller planet.

**What you'll build:** the game of [08.TetriSaraj-Bare](../08.TetriSaraj-Bare), ported to [FreeRTOS](https://www.freertos.org). Same hardware, same game. What changes is how you think about the program.

**Where it lives:** an RTOS runs inside car engine controllers, drones, smartwatches and spacecraft: anywhere an answer that comes late is a wrong answer. Pathfinder ran VxWorks; FreeRTOS is the free one you can read line by line.

## From bare metal to an RTOS

| | Bare metal (lab 8) | RTOS (this lab) |
|---|---|---|
| structure | one `for (;;)` loop does everything, in turn | tasks, each with one job and its own loop |
| who decides what runs | your loop's order | the scheduler, by priority |
| waiting | busy-wait: `delay_us()`, polling a flag | block: `vTaskDelay()`, wait on a queue; the CPU runs something else |
| timing | "fast enough" if the loop is short | a period per task, its worst case you can analyse |
| sharing data | global variables | queues, notifications; a mutex where data must be shared |
| an event | checked when the loop gets there | wakes the task waiting for it |
| memory | one stack | a stack per task: size each one |
| new bugs | a long branch slows everything | race conditions, priority inversion, a stack too small, deadlock |

The mindset: stop asking "what does my loop do next?" and ask "who waits for what, and how soon must they answer?"

## TetriSaraj as tasks (a first cut)

| Task | Job | Wakes on |
|---|---|---|
| input | read the buttons (or gamepad), debounce | a 10 ms period |
| game | move and drop the piece, clear columns, score | an input event or the drop timer |
| render | write the changes into eduSOC's screen cells, as in [lab 8](../08.TetriSaraj-Bare/README.md) | a message from the game task, or the frame's end |
| sound (optional) | effects on the I2S amplifier | a message from the game task |

## What the hardware needs

FreeRTOS's RISC-V port needs traps (`ecall` for a task to yield) and a timer interrupt for its tick: both come from the last labs of [06.CPU123](../../README.md#cpu123): 13 (CSRs and traps), 14 (interrupts), 15 (the timer), 16 (a context switch). Plus RAM for the task stacks and the kernel: a few KB more in DMEM, or the SDRAM.

## Try it yourself

1. Give the sound task the highest priority. Does the game still feel smooth?
2. Make one task's stack too small. How does it fail, and how would you find out on the board?
3. Bold: cause a priority inversion on purpose (three tasks, one mutex), then fix it with priority inheritance.

## Go further

- [Priority inversion](https://en.wikipedia.org/wiki/Priority_inversion) and the [Mars Pathfinder](https://en.wikipedia.org/wiki/Mars_Pathfinder) story.
- [Real-time operating system](https://en.wikipedia.org/wiki/Real-time_operating_system).

## References

- [Analysis of Performance and Verification of RTOS on RISC-V](https://github.com/delaidam/Thesis-RTOS-Analysis): a bachelor's thesis, FreeRTOS on RISC-V (QEMU, PicoRV32, Tang Nano 9K); latency, WCET and jitter measured, scripts to analyse them.
- [FreeRTOS RISC-V port](https://github.com/FreeRTOS/FreeRTOS-Kernel/tree/main/portable/GCC/RISC-V): the kernel's port, its trap handler and tick.
- [openXC7-TetriSaraj](https://github.com/chili-chips/openXC7-TetriSaraj): the original game.

[Next: 10. SPI master >](../10.SPI_master/README.md)<!-- nav -->

-----------
#### End-of-Document
