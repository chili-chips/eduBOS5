[Back to **eduBOS5**](../../README.md)

# Wall clock (planned)

Your RTC counts seconds in binary. Nobody reads binary on a wall. Let's turn 45296 into 12:34:56, in digits a hand tall.

**What you'll build:** a big clock on the HDMI screen, drawn in mega-characters, with the time from the [RTC](../01.poor-student-RTC). Still no CPU: a hardware state machine does it all.

**Where it lives:** every digital watch, microwave and car dashboard turns a binary count into decimal digits, and game consoles redraw a score between two frames, so you never see half a digit.

## How it works

- the [fake frame buffer](../03.fake-frame-buffer) shows the digits;
- the RTC counts the time;
- a state machine reads the RTC once a second (the safe way: `nsec` first), turns seconds into hours, minutes and seconds, and writes the digits into the frame buffer during the blanking.

**The real-life concept:** a datapath driven by a state machine, binary to decimal, updating a picture without tearing.

## Try it yourself

1. Blink the colon once a second.
2. A 12-hour clock with AM and PM.
3. Bold: binary to decimal with no divider, by shifting and adding 3 (double dabble).

## Go further

- [Double dabble](https://en.wikipedia.org/wiki/Double_dabble): binary to decimal digits with shifts and small adds.
- [Screen tearing](https://en.wikipedia.org/wiki/Screen_tearing): what you see when a picture changes mid-frame.

**Next:** [06.CPU123](../06.CPU123): the same jobs in software.

-----------
#### End-of-Document
