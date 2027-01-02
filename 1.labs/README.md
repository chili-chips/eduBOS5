[Back to **README**](../README.md)

# The lab map

24 labs (23 to do today, one planned), from a blinking LED to a CPU, a game console, music by machine learning and USB. This page helps you pick: how hard each one is, how long it takes, what comes first, what you learn and what you plug in. The tools and the parts: [Getting started](../GETTING-STARTED.md).

## Every lab at a glance

Difficulty: ● first steps, ●● builds on earlier labs, ●●● a whole system. Time: our estimate for one student, in hours, to read the page, run the bench and build the board. Status: 🟢 Rdy2Play (board-tested), 🔵 simulated and timing met, 🟡 work in progress, ⚪ planned ([the key](../README.md#labs)).

<table>
<tr><th><sub>Lab</sub></th><th><sub>Level</sub></th><th><sub>Hours</sub></th><th><sub>Before it</sub></th><th><sub>You learn to</sub></th><th><sub>Plug in</sub></th></tr>
<tr><td><sub>🔵 <a href="00.GPIO-LED-PushButton/README.md">0. GPIO</a>, 4 parts</sub></td><td><sub>●</sub></td><td><sub>6</sub></td><td><sub>none</sub></td><td><sub>set up the tools, sim to board<br>write flops, strobes, small FSMs<br>synchronize and debounce a button</sub></td><td><sub>the board</sub></td></tr>
<tr><td><sub>🔵 <a href="01.poor-student-RTC/README.md">1. RTC</a></sub></td><td><sub>●</sub></td><td><sub>2</sub></td><td><sub>0</sub></td><td><sub>chain counters with a carry<br>read a wide register safely</sub></td><td><sub>none: a bench (on the board in lab 4)</sub></td></tr>
<tr><td><sub>🔵 <a href="02.HDMI123/README.md">2. HDMI</a>, 8 parts</sub></td><td><sub>●</sub></td><td><sub>10</sub></td><td><sub>0</sub></td><td><sub>scan a screen: porches, syncs, pixel clocks<br>use a PLL and TMDS<br>race the beam in a small game</sub></td><td><sub>HDMI monitor</sub></td></tr>
<tr><td><sub>🔵 <a href="03.fake-frame-buffer/README.md">3. Fake frame buffer</a></sub></td><td><sub>●●</sub></td><td><sub>3</sub></td><td><sub>2</sub></td><td><sub>draw from tiles in RAM<br>plan for the RAM's latency</sub></td><td><sub>HDMI monitor</sub></td></tr>
<tr><td><sub>🔵 <a href="04.wall-clock/README.md">4. Wall clock</a></sub></td><td><sub>●●</sub></td><td><sub>4</sub></td><td><sub>1, 3</sub></td><td><sub>turn binary into digits<br>cross a clock domain<br>close timing</sub></td><td><sub>HDMI monitor</sub></td></tr>
<tr><td><sub>🟡 <a href="05.debug-bringup/README.md">5. Debug bring-up</a></sub></td><td><sub>●●</sub></td><td><sub>3</sub></td><td><sub>0</sub></td><td><sub>capture signals in the chip over JTAG<br>drive inputs from the PC</sub></td><td><sub>the board (JTAG on the USB cable)</sub></td></tr>
<tr><td><sub>🔵 <a href="../README.md#cpu123">6. CPU123</a>, 18 parts</sub></td><td><sub>●● to ●●●</sub></td><td><sub>40</sub></td><td><sub>0</sub></td><td><sub>build a RISC-V CPU, block by block<br>verify it: riscv-tests, an ISS, VProc<br>add traps, interrupts, a timer, task switches<br>run code from SDRAM through a cache</sub></td><td><sub>the board; the console from part 13</sub></td></tr>
<tr><td><sub>🔵 <a href="07.UART/README.md">7. UART</a></sub></td><td><sub>●</sub></td><td><sub>4</sub></td><td><sub>0</sub></td><td><sub>divide a baud rate, sample mid-bit<br>buffer in a FIFO<br>drive it from C</sub></td><td><sub>the console</sub></td></tr>
<tr><td><sub>🔵 <a href="08.TetriSaraj-Bare/README.md">8. TetriSaraj, bare metal</a></sub></td><td><sub>●●</sub></td><td><sub>6</sub></td><td><sub>7; C</sub></td><td><sub>write a game loop in C on eduSOC<br>draw in the blanking<br>play music from the CPU</sub></td><td><sub>HDMI monitor or LCD, speaker, rocker or gamepad</sub></td></tr>
<tr><td><sub>🔵 <a href="09.TetriSaraj-RTOS/README.md">9. TetriSaraj, FreeRTOS</a></sub></td><td><sub>●●●</sub></td><td><sub>5</sub></td><td><sub>8; CPU123 13 to 16 help</sub></td><td><sub>split a program into tasks<br>measure a task switch, size the stacks</sub></td><td><sub>as lab 8</sub></td></tr>
<tr><td><sub>🔵 <a href="10.SPI_master/README.md">10. SPI</a></sub></td><td><sub>●</sub></td><td><sub>3</sub></td><td><sub>7</sub></td><td><sub>use the four SPI modes<br>make SCK by counting<br>read a flash's ID</sub></td><td><sub>the console (the flash is on the board)</sub></td></tr>
<tr><td><sub>🔵 <a href="11.I2C_master/README.md">11. I2C</a></sub></td><td><sub>●●</sub></td><td><sub>3</sub></td><td><sub>7</sub></td><td><sub>drive an open-drain bus<br>handle ACKs and addresses<br>read a monitor's EDID</sub></td><td><sub>HDMI monitor, the console</sub></td></tr>
<tr><td><sub>🔵 <a href="12.SDRAM/README.md">12. SDRAM</a></sub></td><td><sub>●●●</sub></td><td><sub>5</sub></td><td><sub>7</sub></td><td><sub>open rows and banks<br>wait out the latency<br>schedule the refresh</sub></td><td><sub>the console (the SDRAM is in the FPGA's package)</sub></td></tr>
<tr><td><sub>🔵 <a href="13.solid-storage/README.md">13. Solid storage</a>, 2 parts</sub></td><td><sub>●●</sub></td><td><sub>5</sub></td><td><sub>10</sub></td><td><sub>erase and program a flash<br>wake a microSD card, check CRCs<br>read a partition table</sub></td><td><sub>microSD card, the console</sub></td></tr>
<tr><td><sub>🔵 <a href="14.I2S_master/README.md">14. I2S</a></sub></td><td><sub>●</sub></td><td><sub>3</sub></td><td><sub>0</sub></td><td><sub>make BCLK and LRCK<br>stream samples through a FIFO<br>tune a note</sub></td><td><sub>speaker</sub></td></tr>
<tr><td><sub>🔵 <a href="15.soundbeeps/README.md">15. Soundbeeps</a>, 7 parts</sub></td><td><sub>●●</sub></td><td><sub>12</sub></td><td><sub>14</sub></td><td><sub>make waves by DDS<br>compute a sine by table and CORDIC<br>shape notes with ADSR; mix voices</sub></td><td><sub>speaker</sub></td></tr>
<tr><td><sub>🔵 <a href="16.soundmath-minus/README.md">16. Soundmath minus</a>, 3 parts</sub></td><td><sub>●●</sub></td><td><sub>6</sub></td><td><sub>15</sub></td><td><sub>filter a sound, measure the response<br>make noise with an LFSR</sub></td><td><sub>speaker</sub></td></tr>
<tr><td><sub>🔵 <a href="17.soundmath-plus/README.md">17. Soundmath plus</a>, 4 parts</sub></td><td><sub>●●</sub></td><td><sub>7</sub></td><td><sub>15; 8 for part 4</sub></td><td><sub>add 32 sines in one datapath<br>count the clocks a sample</sub></td><td><sub>speaker</sub></td></tr>
<tr><td><sub>🔵 <a href="18.soundsprites/README.md">18. Soundsprites</a>, 5 parts</sub></td><td><sub>●●●</sub></td><td><sub>10</sub></td><td><sub>12, 13, 15</sub></td><td><sub>play recordings from block RAM, then SDRAM<br>hide the SDRAM's wait with a FIFO<br>write a MOD player in C</sub></td><td><sub>speaker; microSD (part 3)</sub></td></tr>
<tr><td><sub>🔵 <a href="19.soundblaster/README.md">19. Soundblaster</a>, 11 parts</sub></td><td><sub>●●●</sub></td><td><sub>20</sub></td><td><sub>8, 13, 15 to 18</sub></td><td><sub>port a core and check it against a golden model<br>rebuild FM synthesis block by block<br>put a card on the bus: DMA, a mixer<br>fold a chip onto one datapath</sub></td><td><sub>speaker; microSD (parts 8 to 10); screen and rocker (part 9)</sub></td></tr>
<tr><td><sub>🔵 <a href="20.videosprites/README.md">20. Videosprites</a>, 6 parts</sub></td><td><sub>●●●</sub></td><td><sub>12</sub></td><td><sub>3; 8 for parts 4 to 6</sub></td><td><sub>draw sprites through a line buffer<br>detect collisions, split the raster<br>multiplex sprites; a Copper, a blitter</sub></td><td><sub>HDMI monitor</sub></td></tr>
<tr><td><sub>🔵 <a href="21.TetriSaraj-Full/README.md">21. TetriSaraj, full</a></sub></td><td><sub>●●●</sub></td><td><sub>6</sub></td><td><sub>8, 19, 20</sub></td><td><sub>join tiles, sprites and FM in one chip<br>play music from a hardware sequencer<br>keep high scores in the flash</sub></td><td><sub>screen, speaker, rocker or gamepad, microSD</sub></td></tr>
<tr><td><sub>🟡 <a href="22.soundmind/README.md">22. Soundmind</a>, 11 parts (8 planned), 3 bonus</sub></td><td><sub>●●●</sub></td><td><sub>20</sub></td><td><sub>8, 17; 19 helps</sub></td><td><sub>train a small network, then quantize it to int8<br>run it in C, then on a MAC array<br>find what limits the speed-up (Amdahl)<br>arrange a tune by rules, play it on 32 voices</sub></td><td><sub>speaker, the console; microSD (part 9)</sub></td></tr>
<tr><td><sub>⚪ <a href="23.usb/README.md">23. USB</a>, 2 parts</sub></td><td><sub>●●●</sub></td><td><sub>15; 30 for part 2</sub></td><td><sub>7, 8; 2 and 5 help for part 2</sub></td><td><sub>drive a bus from two plain pins: NRZI, bit stuffing, CRCs<br>enumerate a device from C<br>build a 480 Mb/s PHY from pins and resistors</sub></td><td><sub>a USB keyboard or gamepad on a small add-on; part 2: its own add-on board and a PC</sub></td></tr>
</table>

💡 **The thread:** a function starts in C on eduBOS5, then moves into RTL, its CPU clocks measured before and after (labs 8, 17, 19, 22).

## A semester plan

15 weeks: five weeks of basics for everyone, then nine weeks on one track, then a project. About 6 hours a week.

<table>
<tr><th><sub>Week</sub></th><th><sub>🧠 CPU</sub></th><th><sub>🎮 Video and game</sub></th><th><sub>🔊 Sound</sub></th><th><sub>🤖 ML</sub></th></tr>
<tr><td><sub>1</sub></td><td colspan="4"><sub>0: tools, the blinker, buttons and FSMs</sub></td></tr>
<tr><td><sub>2</sub></td><td colspan="4"><sub>1: RTC; 7: UART</sub></td></tr>
<tr><td><sub>3</sub></td><td colspan="4"><sub>2: HDMI, parts 0 to 4</sub></td></tr>
<tr><td><sub>4</sub></td><td colspan="4"><sub>2: HDMI, parts 5 to 7; 3: fake frame buffer</sub></td></tr>
<tr><td><sub>5</sub></td><td colspan="4"><sub>4: wall clock; 5: debug bring-up</sub></td></tr>
<tr><td><sub>6</sub></td><td><sub>6: CPU123 1 to 3</sub></td><td><sub>8: TetriSaraj</sub></td><td><sub>14: I2S</sub></td><td><sub>8: TetriSaraj</sub></td></tr>
<tr><td><sub>7</sub></td><td><sub>6: CPU123 4 to 6</sub></td><td><sub>10: SPI; 11: I2C</sub></td><td><sub>15: parts 1 to 4</sub></td><td><sub>14: I2S; 15: parts 1, 2</sub></td></tr>
<tr><td><sub>8</sub></td><td><sub>6: CPU123 7 to 9</sub></td><td><sub>12: SDRAM</sub></td><td><sub>15: parts 5 to 7</sub></td><td><sub>17: soundmath plus</sub></td></tr>
<tr><td><sub>9</sub></td><td><sub>6: CPU123 10 to 12</sub></td><td><sub>13: solid storage</sub></td><td><sub>16: soundmath minus</sub></td><td><sub>22: parts 0a, 0b</sub></td></tr>
<tr><td><sub>10</sub></td><td><sub>6: CPU123 13, 14</sub></td><td><sub>20: parts 1 to 3</sub></td><td><sub>17: soundmath plus</sub></td><td><sub>22: part 1</sub></td></tr>
<tr><td><sub>11</sub></td><td><sub>6: CPU123 15, 16</sub></td><td><sub>20: parts 4 to 6</sub></td><td><sub>12: SDRAM; 13: solid storage</sub></td><td><sub>22: part 2</sub></td></tr>
<tr><td><sub>12</sub></td><td><sub>8: TetriSaraj</sub></td><td><sub>14: I2S; 19: parts 1, 8</sub></td><td><sub>18: parts 1 to 3</sub></td><td><sub>22: part 3</sub></td></tr>
<tr><td><sub>13</sub></td><td><sub>9: FreeRTOS</sub></td><td><sub>19: part 9</sub></td><td><sub>18: parts 4, 5</sub></td><td><sub>22: parts 4, 5</sub></td></tr>
<tr><td><sub>14</sub></td><td><sub>22: parts 3, 4 (a MAC as an instruction)</sub></td><td><sub>21: TetriSaraj, full</sub></td><td><sub>19: parts 1 to 3, 8</sub></td><td><sub>22: parts 6, 7</sub></td></tr>
<tr><td><sub>15</sub></td><td colspan="4"><sub>a project of your own: a "Try it yourself" from any lab, grown into a demo</sub></td></tr>
</table>

**12 weeks:** labs 4 and 5 as homework (no week 5), each track stops after week 12, and the project takes the last week. **Two semesters:** the basics, then two tracks.

-----------
#### End-of-Document
[Back to **README**](../README.md)
