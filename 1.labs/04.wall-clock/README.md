[Back to **eduBOS5**](../../README.md)

# Wall clock (planned)

A big clock on the HDMI screen, drawn in mega-characters, with the time from the [RTC](../01.poor-student-RTC). Still no CPU: a hardware state machine does it all.

**Hardware:**
- the [fake frame buffer](../03.fake-frame-buffer) shows the digits;
- the RTC counts the time;
- a state machine reads the RTC once a second (the safe way: `nsec` first), turns seconds into hours, minutes and seconds, and writes the digits into the frame buffer during the blanking.

**The real-life concept:** a datapath driven by a state machine, binary to decimal, updating a picture without tearing.

**Next:** [06.CPU123](../06.CPU123): the same jobs in software.

-----------
#### End-of-Document
