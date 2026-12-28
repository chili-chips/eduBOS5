#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
"""WaveCrux sessions for the lab benches: the signals to look at, in groups
of colour, and a view on one telling moment of the run.

Each lab's 2.sim/run-sim.sh calls it with WAVES=1, so a session always fits
the FST it was made from (a session binds by signal number, which changes
from one build to the next). The session names its FST by a path relative
to the session file; open the session in WaveCrux (File > Open).

usage: python3 1.labs/wavecrux-session.py VIEW FST SESSION

VIEW is one of the views below (rtc, gpio3, hdmi, hdmi-game, ffb, ffb-fsm, clock, uart,
fcapz, synth17, synth18).
WaveCrux's decoders come with it: the uart view decodes both serial lines
(UART decoder, 115200 8N1).
A row whose signal is not in the FST is left out (the HDMI game labs grow
one signal at a time); the signals that place the view must be there.
Needs fst2vcd and fstminer (OSS CAD Suite) on PATH. Standard library only.
"""

import importlib.util
import json
import math
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location(
    'wcs', os.path.join(HERE, '..', '5.sim', '5.wavecrux', 'wavecrux-session.py'))
wcs = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(wcs)

# colours (ARGB), one per group of rows
CLK = 0xFF4CAF50     # green: clocks
PIN_IN = 0xFF40C4FF  # light blue: what comes in at a pin
PIN_OUT = 0xFFFF9100  # orange: what goes out at a pin
STEP1 = 0xFFFFEB3B   # yellow: the first block of the chain
STEP2 = 0xFFE040FB   # purple: the next one
STEP3 = 0xFF26C6DA   # cyan: the one after
STATE = 0xFFFF5252   # red: state machines and their pulses
COUNT = 0xFFB0BEC5   # grey: counters and positions

BIN, HEX, DEC = 'binary', 'hexadecimal', 'unsignedDecimal'
US = 1e-6

# VIEW: (the scope, the rows: (path in the scope, format, colour))
VIEWS = {
    # lab 1, the RTC (5.sim/5.wavecrux/rtc_view.sv): the counters and their
    # carries, the read that latches the seconds, the load that sets them
    # all; the view on the carry from sec_lo into sec_hi
    'rtc': ('tb_rtc.g_waves.rtc_view', [
        ('rtc_clk', BIN, CLK),
        ('rtc_frac', DEC, STEP1), ('rtc_frac_carry', BIN, STEP1),
        ('rtc_nsec', DEC, STEP2), ('rtc_ns_carry', BIN, STEP2), ('rtc_sec', HEX, STEP2),
        ('rtc_nsec_read', BIN, STEP3), ('rtc_sec_lo', HEX, STEP3), ('rtc_sec_hi', HEX, STEP3),
        ('rtc_load', BIN, STATE), ('rtc_set_nsec', DEC, STATE), ('rtc_set_sec_lo', HEX, STATE),
        ('rtc_set_sec_hi', HEX, STATE)]),
    # a bouncy press of S1: the synchronizer, the debouncer, one press
    # pulse, the next pattern on the LEDs
    'gpio3': ('tb_lab_3.dut', [
        ('u_s1.btn', BIN, PIN_IN), ('u_s1.btn_sync', BIN, STEP1),
        ('u_s1.btn_clean', BIN, STEP1), ('next_pattern', BIN, STEP2),
        ('u_patterns.pattern', DEC, STATE), ('u_patterns.speed', DEC, STATE),
        ('tick', BIN, COUNT), ('u_patterns.step', BIN, COUNT),
        ('leds', BIN, STEP3), ('led_n', BIN, PIN_OUT)]),
    # the end of a line: the last pixels, the blanking, the H sync, the
    # control symbols in TMDS, then the next line
    'hdmi': ('tb_hdmi.dut', [
        ('clk_pix', BIN, CLK), ('x', DEC, COUNT), ('y', DEC, COUNT), ('pix', HEX, STEP1),
        ('u_hdmi.blank', BIN, STATE), ('u_hdmi.hsync', BIN, STATE),
        ('u_hdmi.vsync', BIN, STATE), ('u_hdmi.tmds', HEX, PIN_OUT)]),
    # the end of a frame: frame_done, the game takes its step (the ball,
    # the pipe, the wings), then the V sync
    'hdmi-game': ('tb_hdmi.dut', [
        ('y', DEC, COUNT), ('frame_done', BIN, STATE), ('btn_sync', BIN, PIN_IN),
        ('ball_y', DEC, STEP1), ('ball_top', DEC, STEP1), ('falling', BIN, STEP1),
        ('pipe_x', DEC, STEP2), ('hit', BIN, STEP3), ('game_over', BIN, STEP3),
        ('wing_phase', DEC, STEP3), ('led_n', BIN, PIN_OUT),
        ('u_hdmi.blank', BIN, STATE), ('u_hdmi.hsync', BIN, STATE),
        ('u_hdmi.vsync', BIN, STATE)]),
    # lab 3: the end of a line and the start of the next: x, the tile
    # counters 2 pixels ahead, the map's answer (id), the character set's
    # (rgb), the pixel, two clocks later
    'ffb': ('tb_ffb', [
        ('clk', BIN, CLK), ('x', DEC, COUNT), ('y', DEC, COUNT),
        ('dut.px', DEC, STEP1), ('dut.col', DEC, STEP1), ('dut.py', DEC, STEP1),
        ('dut.row', DEC, STEP1), ('dut.id', DEC, STEP2), ('dut.px_q', DEC, STEP2),
        ('dut.py_q', DEC, STEP2), ('dut.rgb', HEX, STEP3), ('dut.vis_qq', BIN, STEP3),
        ('pix', HEX, PIN_OUT)]),
    # lab 3, line_fsm: a step of the line in a blanking, the erase writes,
    # then the draw writes one row down
    'ffb-fsm': ('tb_ffb', [
        ('clk', BIN, CLK), ('vblank', BIN, STATE), ('u_fsm.state', DEC, STATE),
        ('u_fsm.frames', DEC, COUNT), ('u_fsm.c_col', DEC, STEP1), ('line_row', DEC, STEP1),
        ('u_fsm.first', DEC, STEP1), ('fsm_req', BIN, STEP2), ('fsm_addr', HEX, STEP2),
        ('fsm_wdata', HEX, STEP2)]),
    # the new second: the reader sees it, sec_to_hms divides it into
    # digits, hms_sync carries them to the pixel clock
    'clock': ('tb_clock', [
        ('u_reader.state', DEC, STATE), ('u_reader.sec_q', DEC, STATE),
        ('conv_start', BIN, STEP1), ('u_conv.busy', BIN, STEP1), ('u_conv.step', DEC, STEP1),
        ('u_conv.hms', HEX, STEP1), ('conv_done', BIN, STEP1),
        ('send', BIN, STEP2), ('u_sync.req_a', BIN, STEP2), ('u_sync.busy', BIN, STEP2),
        ('clk_pix', BIN, CLK), ('u_sync.req_b', BIN, STEP3), ('u_sync.new_b', BIN, STEP3),
        ('u_sync.hms_b', HEX, STEP3)]),
    # the first byte of the hello line: the receiver's samples, the FIFO,
    # the echo on uart_tx
    'uart': ('tb_lab_7.dut', [
        ('uart_rx', BIN, PIN_IN), ('u_rx.state', DEC, STEP1), ('u_rx.sample', BIN, STEP1),
        ('u_rx.shift', HEX, STEP1), ('rx_valid', BIN, STEP1),
        ('u_fifo.wp', DEC, STEP2), ('u_fifo.rp', DEC, STEP2), ('fifo_empty', BIN, STEP2),
        ('tx_take', BIN, STEP3), ('tx_data', HEX, STEP3), ('u_tx.state', DEC, STEP3),
        ('uart_tx', BIN, PIN_OUT)]),
    # lab 5, a capture of fCAPZ's ELA as its host saves it (2.sim/draw-sim.py
    # vcd): the probes by name, a sample a clock of 108 MHz; all of it in view
    'fcapz': ('ela', [
        ('sample_clk', BIN, CLK), ('s1', BIN, PIN_IN), ('s2', BIN, PIN_IN),
        ('halt', BIN, STATE), ('halted', BIN, STATE),
        ('bus_vld', BIN, STEP2), ('bus_rdy', BIN, STEP2), ('write', BIN, STEP2),
        ('addr', HEX, STEP2), ('wdat', HEX, STEP2), ('dmem_vld', BIN, STEP2),
        ('led0', BIN, PIN_OUT), ('led1', BIN, PIN_OUT), ('pc', HEX, STEP1),
        ('uart_vld', BIN, STEP3), ('cpu_rst_n', BIN, STEP3), ('nsec_hi', HEX, COUNT)]),
    # lab 17: a sample of the first note, partial by partial: the step, the
    # sine, the envelope, x gain, the sum; then done and the sample
    'synth17': ('tb_lab_17.dut', [
        ('clk', BIN, CLK), ('play', BIN, STATE), ('tick', BIN, STATE),
        ('u_synth.st', DEC, STATE), ('u_synth.p', DEC, COUNT),
        ('u_synth.pstep', DEC, STEP1), ('u_synth.mute', BIN, STEP1),
        ('u_synth.sine', DEC, STEP2), ('u_synth.env', DEC, STEP2),
        ('u_synth.vca', DEC, STEP2), ('u_synth.amp', DEC, STEP3),
        ('u_synth.sum', DEC, STEP3), ('done', BIN, STEP3), ('sample', DEC, PIN_OUT)]),
    # lab 18: the first note's first samples: the fetcher's words, the FIFO,
    # the line and the gain, voice by voice; then done and the sample
    'synth18': ('tb_lab_18.dut', [
        ('clk', BIN, CLK), ('play', BIN, STATE), ('tick', BIN, STATE),
        ('u_synth.fstate', DEC, STEP1), ('u_synth.fv', DEC, STEP1),
        ('mem_vld', BIN, STEP1), ('mem_addr', HEX, STEP1), ('mem_rdy', BIN, STEP1),
        ('u_synth.state', DEC, STEP2), ('u_synth.v', DEC, COUNT), ('u_synth.cnt', DEC, COUNT),
        ('u_synth.stall', BIN, STEP2), ('u_synth.interp', DEC, STEP3),
        ('u_synth.sum', DEC, STEP3), ('done', BIN, STEP3), ('sample', DEC, PIN_OUT)]),
}


def edges(fst, refs, value, chain, after=0, need=True):
    """the times (FST ticks) at which the 1-bit signals of chain, in turn,
    change to value ('0' or '1'): each one after the one before, the first
    after the given time. chain: (path, what it marks). One pass of
    fstminer, which names a signal by the first of its aliases: matched by
    signal number (refs). need=False: None when the chain is not there."""
    missing = [c for c in chain if c[0] not in refs]
    if missing:
        if not need:
            return None
        sys.exit('wavecrux-session.py: no %s in %s' % (missing[0][0], fst))
    p = subprocess.Popen(['fstminer', '-d', fst, '-m', value, '-c'], stdout=subprocess.PIPE,
                         text=True, errors='replace')
    times = []
    for line in p.stdout:
        w = line.split()
        if len(w) != 3 or w[2] != value:
            continue
        path = re.sub(r'\[\d+:\d+\]$', '', w[1])
        t = int(w[0].lstrip('#'))
        if refs.get(path) == refs[chain[len(times)][0]] and t > (times[-1] if times else after):
            times.append(t)
            if len(times) == len(chain):
                break
    p.kill()
    p.wait()
    if len(times) < len(chain):
        if not need:
            return None
        sys.exit('wavecrux-session.py: no %s in %s' % (chain[len(times)][1], fst))
    return times


def decoders(view, refs, scope):
    """WaveCrux protocol decoders of a view"""
    if view == 'uart':
        b = {'tx': scope + '.uart_tx', 'rx': scope + '.uart_rx'}
        return [{'decoderId': 'uart', 'instanceNumber': 1, 'config': {
            'bindings': {k: refs[p] for k, p in b.items()}, 'bindingPaths': b,
            'parameters': {'timing_mode': 'baud', 'baud_rate': 115200, 'data_bits': 8,
                           'parity': 'none', 'stop_bits': '1', 'bit_order': 'lsb',
                           'group_gap_bits': 10}}}]
    return []


def window(view, fst, refs, scope, sec):
    """the view's first and last tick"""
    s = lambda n: scope + '.' + n
    us = US / sec
    if view == 'rtc':
        # the second load sets 0xFFFF_FFFF s, 500 ns before its end: the
        # carry from sec_lo into sec_hi comes 500 ns later
        _, t = edges(fst, refs, '1', [(s('rtc_load'), 'first load (rtc_load)'),
                                      (s('rtc_load'), 'second load (rtc_load)')])
        return t - 0.1 * us, t + 0.9 * us
    if view == 'gpio3':
        t, = edges(fst, refs, '1', [(s('next_pattern'), 'press pulse (next_pattern)')])
        return t - 1.4 * us, t + 12.6 * us
    if view == 'hdmi':
        _, b1 = edges(fst, refs, '1', [(s('u_hdmi.blank'), 'blanking'),
                                       (s('u_hdmi.blank'), 'line end (blank)')])
        e, = edges(fst, refs, '0', [(s('u_hdmi.blank'), 'line start (blank)')], after=b1)
        return b1 - 0.15 * us, e + 0.15 * us
    if view == 'hdmi-game':
        # V sync is active low: its first rise after frame_done ends it
        f, v = edges(fst, refs, '1', [(s('frame_done'), 'frame_done'),
                                      (s('u_hdmi.vsync'), 'V sync')])
        return f - 5 * us, v + 5 * us
    if view == 'ffb':
        # the first checked frame starts at x, y = 0, 0; from x 1352 of line 1
        # (1280 x 720 RB2: 1360 clocks of 10 ns a line in the bench)
        c, = edges(fst, refs, '1', [(s('checking'), 'checked frame (checking)')])
        return c + 27.12 * us, c + 27.62 * us
    if view == 'ffb-fsm':
        # the blanking after the first checked frame: vblank rises
        c, = edges(fst, refs, '1', [(s('checking'), 'checked frame (checking)')])
        v, = edges(fst, refs, '1', [(s('vblank'), 'blanking (vblank)')], after=c)
        return v - 0.05 * us, v + 0.9 * us
    if view == 'clock':
        # after the new second; a simulator that keeps $dumpoff (JanusHDL)
        # dumps from its read on, without the carry
        sec = edges(fst, refs, '1', [(s('u_rtc.ns_carry'), 'new second (u_rtc.ns_carry)')],
                    need=False)
        c, n = edges(fst, refs, '1', [(s('conv_start'), 'conversion (conv_start)'),
                                      (s('u_sync.new_b'), 'crossing (u_sync.new_b)')],
                     after=sec[0] if sec else 0)
        return c - 0.2 * us, n + 0.4 * us
    if view == 'fcapz':
        # the whole capture: from 0 to its last time stamp
        p = subprocess.run(['fst2vcd', fst], capture_output=True, text=True, errors='replace')
        last = max(int(w[1:]) for w in p.stdout.split() if w[:1] == '#' and w[1:].isdigit())
        return 0, last
    if view == 'uart':
        r, = edges(fst, refs, '0', [(s('uart_rx'), 'start bit (uart_rx)')], after=2 * us)
        return r - 4 * us, r + 190 * us
    if view == 'synth17':
        # the first tick after the first note: a sample's 32 partials, 2.1 us
        _, t = edges(fst, refs, '1', [(s('play'), 'first note (play)'),
                                      (s('tick'), 'a sample (tick)')])
        return t - 0.05 * us, t + 2.3 * us
    if view == 'synth18':
        # the first note's first sample, its FIFO filling: 3 us
        _, t = edges(fst, refs, '1', [(s('play'), 'first note (play)'),
                                      (s('tick'), 'a sample (tick)')])
        return t - 0.05 * us, t + 3.0 * us
    sys.exit('wavecrux-session.py: unknown view %s' % view)


def main():
    if len(sys.argv) != 4 or sys.argv[1] not in VIEWS:
        sys.exit('usage: wavecrux-session.py {%s} FST SESSION' % ','.join(VIEWS))
    view, fst, out = sys.argv[1:]
    scope, rows = VIEWS[view]
    refs = wcs.fst_refs(fst)
    sec = 10.0 ** wcs.fst_tick_exp(fst)  # one FST tick in seconds
    t0, t1 = window(view, fst, refs, scope, sec)
    rows = [(scope + '.' + n, f, c) for n, f, c in rows if scope + '.' + n in refs]
    decs = decoders(view, refs, scope)
    d = {
        'version': 4,
        'sourceFilePath': os.path.relpath(fst, os.path.dirname(os.path.abspath(out))).replace(
            os.sep, '/'),
        'signals': [{'kind': 'signal', 'id': '%s-%d' % (view, i), 'ref': refs[p], 'path': p,
                     'name': p[len(scope) + 1:], 'color': c, 'format': f, 'height': 30.0}
                    for i, (p, f, c) in enumerate(rows)],
        'cursor': {'primary': None, 'secondary': None},
        'markers': {},
        # ceiling and floor: the whole window fits in the 1300 pixels
        'view': {'ticksPerPixel': float(max(1, math.ceil((t1 - t0) / 1300))),
                 'panOffsetTicks': float(max(0, math.floor(t0))),
                 'scrollOffset': 0.0},
        'panels': {'signalTree': False, 'valueColumn': True, 'transactionView': bool(decs),
                   'stageView': False, 'statisticsStrip': False, 'cocotbLogPanel': False,
                   'rtlSource': False, 'bottomDockTab': 'transactions', 'rightDockTab': 'values',
                   'sizes': {'left': 220.0, 'right': 150.0, 'bottom': 300.0}},
        'signalTreeState': {'expanded': [], 'selected': [], 'scroll': 0.0},
        'translateFilters': {},
        'activeTheme': 'wavecrux-dark',
        'decoders': decs,
    }
    with open(out, 'w') as f:
        json.dump(d, f, indent=2)
        f.write('\n')
    print('%s: %d rows%s, view %.3f to %.3f us of %s' % (
        out, len(rows), ''.join(', %s decoder' % x['decoderId'] for x in decs),
        t0 * sec / US, t1 * sec / US, d['sourceFilePath']))


if __name__ == '__main__':
    main()
