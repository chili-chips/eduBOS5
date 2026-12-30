[< Prev: Soundbeeps lab 4: CORDIC, folded](../LAB_4---CordicFolded/README.md) · [Back to **Soundbeeps**](../README.md) · [Next: Soundbeeps lab 6: the mixer and chords >](../LAB_6---MixerAndChords/README.md)<!-- nav -->

# Soundbeeps lab 5: the envelopes

How a note starts and dies: attack, decay, sustain, release, in two clocks of hardware.

## Attack, decay, sustain, release

<div align="center">
  <img alt="How a note starts and dies: ADSR. The envelopes of lab_15's two sounds, by synth_pkg's rules: the pluck goes up in 3 ms, down toward 0 over 400 ms, and its key goes up at 285 ms (release, a few ms); the organ goes up in 10 ms, is held, and its key goes up at 611 ms, 50 ms down. From tb_lab_15: the first note's first 10 ms, the attack in 72 samples; a chord of 4 voices, flat where the sum passes +-32767. Attack: up by attack_step a sample to full. Decay: down by decay_step to the sustain level. Sustain: held while the key is down. Release: down by release_step to 0. The level is 22 bits; the top 16 multiply the waveform. A sum past +-32767 is clipped; wrapped, it would jump to the other side, a loud crack" width="100%" src="../0.doc/lab15-adsr.png">
</div>

A tone that starts and stops at full loudness clicks. An **envelope** shapes it, four stages long:

| Stage | What the level does | Set by |
|---|---|---|
| **A**ttack | up to full, a step a sample | `attack_step` |
| **D**ecay | down to the sustain level | `decay_step` |
| **S**ustain | held while the key is down | `sustain_level`, `length` |
| **R**elease | the key is up: down to 0 | `release_step` |

A pluck has a short attack and no sustain: it dies away by itself. An organ holds full loudness until the key goes up. A new note starts its attack from the level it has now, so a note played over another does not click.

## How the hardware makes it

<div align="center">
  <img alt="The envelope in hardware. The stages, as stage holds them: IDLE, play, ATTACK, full, DECAY, at sustain, SUSTAIN; key up from ATTACK, DECAY or SUSTAIN to RELEASE; RELEASE at 0 to IDLE; play again goes up from the level now. Key up: the player's stop, or left, the samples the key is down, reaching 0. Each voice keeps level (22 bits), stage, key, left (24 bits). Two clocks a sample in synth_voices: S_PREP, env_prep, every next level at once: level + attack_step, level - decay_step, level - release_step, the sustain level, and the key; registered; S_PICK, env_pick, the stage chooses one; the state written back, the level's top 16 bits times the wave. From a time to a step: step = 2^22 / (t x 24107): pluck attack 3 ms 58254, pluck decay 400 ms 435, organ attack 10 ms 17399, organ release 50 ms 3480" width="100%" src="../0.doc/lab15-envelope.png">
</div>

The envelope is a number and a small state machine for each voice, brought one sample on each time the voice is made. A voice keeps four things (`voice_state_t` in [`synth_pkg`](../../../2.rtl/1.lib/audio/synth_pkg.sv)):

<table>
<tr><th><sub>Field</sub></th><th><sub>Bits</sub></th><th><sub>What it is</sub></th></tr>
<tr><td><sub><code>level</code></sub></td><td><sub>22</sub></td><td><sub>the loudness now: 0 to 4 194 303 (<code>ENV_MAX</code>, full)</sub></td></tr>
<tr><td><sub><code>stage</code></sub></td><td><sub>3</sub></td><td><sub>IDLE, ATTACK, DECAY, SUSTAIN, RELEASE</sub></td></tr>
<tr><td><sub><code>key</code></sub></td><td><sub>1</sub></td><td><sub>the key is down</sub></td></tr>
<tr><td><sub><code>left</code></sub></td><td><sub>24</sub></td><td><sub>samples left with the key down, from the note's <code>length</code></sub></td></tr>
</table>

Each sample, in two clocks:

1. **`env_prep`** (`S_PREP`) handles the key: `play` sets ATTACK, the key down and `left` to the length; a stop, or `left` at its last sample, lifts the key and sets RELEASE; otherwise `left` counts down. In the same clock three adders compute every level the stage might want: level + `attack_step`, level − `decay_step`, level − `release_step`. Their 23rd bit says "past full" or "below 0".
2. **`env_pick`** (`S_PICK`) lets the stage choose one: ATTACK takes the sum, or full and DECAY once it passes the top; DECAY goes down until the sustain level, then SUSTAIN; RELEASE goes down to 0, then IDLE. The new state goes back into the voice.

Computing all three and choosing afterwards is quicker than choosing first: the adders work while the stage is still being read. One clock was still too short for add, compare and choose in a row at 108 MHz, so a register splits them.

The steps come from times. A full swing, 2<sup>22</sup>, in t seconds at 24 107 samples a second needs step = 2<sup>22</sup> / (t × 24 107): the pluck's 3 ms attack is 72 samples, so 2<sup>22</sup> / 72 = 58 254; its 400 ms decay 435 ([`lab_15_pkg`](../1.gowin/src/lab_15_pkg.sv)). The level moves in straight lines. Analog envelopes follow an RC curve, fast first, then slower; a straight line sounds close, and costs only an adder.

The level's top 16 bits then multiply the waveform.

## Build and run

Every step's chip has the envelopes: build [lab 4's](../LAB_4---CordicFolded/README.md#build-and-run). S2 switches between the pluck and the organ.

[Next: Soundbeeps lab 6: the mixer and chords >](../LAB_6---MixerAndChords/README.md)<!-- nav -->

-----------
#### End-of-Document
