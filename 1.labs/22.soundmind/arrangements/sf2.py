# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
"""Minimal SoundFont 2.01 writer and reader (16-bit mono samples)."""
import math, struct
import numpy as np

G = dict(startAddrsOffset=0, endAddrsOffset=1, initialFilterFc=8, initialFilterQ=9,
         chorusSend=15, reverbSend=16, pan=17, attackVolEnv=34, holdVolEnv=35, decayVolEnv=36,
         sustainVolEnv=37, releaseVolEnv=38, instrument=41, keyRange=43, velRange=44,
         initialAttenuation=48, coarseTune=51, fineTune=52, sampleID=53, sampleModes=54,
         exclusiveClass=57, overridingRootKey=58)


def tc(seconds):
    """Seconds to timecents."""
    return int(round(1200 * math.log2(max(seconds, 0.001))))


def chunk(cid, data):
    if len(data) % 2:
        data += b'\0'
    return cid + struct.pack('<I', len(data)) + data


def lst(kind, body):
    return chunk(b'LIST', kind + body)


def zstr(s, n=20):
    b = s.encode('ascii', 'replace')[:n - 1]
    return b + b'\0' * (n - len(b))


def gen(op, val):
    if op in (G['keyRange'], G['velRange']):
        return struct.pack('<HBB', op, val[0], val[1])
    return struct.pack('<Hh', op, int(val))


class SF2:
    """samples: dict name -> (int16 array, rate, root, corr, loop or None)
    instruments: list of (name, [zone]); zone = dict(sample=name, gens={...}), gens use G names
    presets: list of (name, bank, program, instrument index)."""

    def __init__(self, name):
        self.name = name
        self.samples, self.sorder = {}, []
        self.instruments, self.presets = [], []
        self.imods = {}

    def add_sample(self, name, x, rate, root, corr, loop=None):
        assert name not in self.samples
        a = np.clip(np.round(x * 32767), -32768, 32767).astype('<i2')
        self.samples[name] = (a, rate, root, corr, loop)
        self.sorder.append(name)

    def add_instrument(self, name, zones, global_gens=None, mods=None):
        self.instruments.append((name, zones, global_gens or {}, mods or []))
        return len(self.instruments) - 1

    def add_preset(self, name, bank, prog, inst):
        self.presets.append((name, bank, prog, inst))

    def bytes(self, comment=''):
        info = (chunk(b'ifil', struct.pack('<HH', 2, 1)) + chunk(b'isng', b'EMU8000\0') +
                chunk(b'INAM', self.name.encode() + b'\0') +
                chunk(b'ICMT', comment.encode('ascii', 'replace') + b'\0') +
                chunk(b'ISFT', b'lab22 sf2.py\0'))
        smpl, shdr, sidx, pos = [], [], {}, 0
        for k, nm in enumerate(self.sorder):
            a, rate, root, corr, loop = self.samples[nm]
            st = pos
            smpl.append(a.tobytes() + b'\0' * 92)          # 46 zero points after each sample
            pos += len(a) + 46
            en = st + len(a)
            ls, le = (st + loop[0], st + loop[1]) if loop else (st + 8, en - 8)
            shdr.append(zstr(nm) + struct.pack('<IIIIIBbHH', st, en, ls, le, rate, root, corr, 0, 1))
            sidx[nm] = k
        shdr.append(zstr('EOS') + struct.pack('<IIIIIBbHH', 0, 0, 0, 0, 0, 0, 0, 0, 0))
        sdta = lst(b'sdta', chunk(b'smpl', b''.join(smpl)))

        inst, ibag, igen, imod = [], [], [], []
        for name, zones, gg, mods in self.instruments:
            inst.append(zstr(name) + struct.pack('<H', len(ibag)))
            allz = ([dict(sample=None, gens=gg)] if gg or mods else []) + list(zones)
            for zi, z in enumerate(allz):
                ibag.append(struct.pack('<HH', len(igen), len(imod)))
                if zi == 0 and z['sample'] is None:
                    for m in mods:
                        imod.append(struct.pack('<HHhHH', *m))
                gens = dict(z['gens'])
                order = [k for k in ('keyRange', 'velRange') if k in gens] + \
                        [k for k in gens if k not in ('keyRange', 'velRange')]
                for k in order:
                    igen.append(gen(G[k], gens[k]))
                if z['sample'] is not None:
                    igen.append(gen(G['sampleID'], sidx[z['sample']]))
        inst.append(zstr('EOI') + struct.pack('<H', len(ibag)))
        ibag.append(struct.pack('<HH', len(igen), len(imod)))
        igen.append(struct.pack('<HH', 0, 0))
        imod.append(b'\0' * 10)

        phdr, pbag, pgen = [], [], []
        for name, bank, prog, ii in sorted(self.presets, key=lambda p: (p[1], p[2])):
            phdr.append(zstr(name) + struct.pack('<HHHIII', prog, bank, len(pbag), 0, 0, 0))
            pbag.append(struct.pack('<HH', len(pgen), 0))
            pgen.append(gen(G['instrument'], ii))
        phdr.append(zstr('EOP') + struct.pack('<HHHIII', 0, 0, len(pbag), 0, 0, 0))
        pbag.append(struct.pack('<HH', len(pgen), 0))
        pgen.append(struct.pack('<HH', 0, 0))
        pmod = [b'\0' * 10]
        pdta = lst(b'pdta', b''.join([
            chunk(b'phdr', b''.join(phdr)), chunk(b'pbag', b''.join(pbag)),
            chunk(b'pmod', b''.join(pmod)), chunk(b'pgen', b''.join(pgen)),
            chunk(b'inst', b''.join(inst)), chunk(b'ibag', b''.join(ibag)),
            chunk(b'imod', b''.join(imod)), chunk(b'igen', b''.join(igen)),
            chunk(b'shdr', b''.join(shdr))]))
        body = b'sfbk' + lst(b'INFO', info) + sdta + pdta
        return b'RIFF' + struct.pack('<I', len(body)) + body


def chunks(path):
    """The SF2's leaf chunks: id -> bytes."""
    d = open(path, 'rb').read()
    assert d[:4] == b'RIFF' and d[8:12] == b'sfbk'
    assert struct.unpack('<I', d[4:8])[0] + 8 == len(d)
    ch = {}
    def walk(p, end):
        while p < end:
            cid = d[p:p + 4]; n = struct.unpack('<I', d[p + 4:p + 8])[0]
            if cid == b'LIST':
                walk(p + 12, p + 8 + n)
            else:
                ch[cid] = d[p + 8:p + 8 + n]
            p += 8 + n + (n & 1)
    walk(12, len(d))
    return d, ch


def read_samples(path):
    """The samples: name -> (int16 array, rate, root, corr, (loop start, loop end) in the sample)."""
    _, ch = chunks(path)
    pts = np.frombuffer(ch[b'smpl'], '<i2')
    out = {}
    for i in range(0, len(ch[b'shdr']) - 46, 46):
        nm, st, en, ls, le, rate, root, corr, _, _ = struct.unpack('<20sIIIIIBbHH', ch[b'shdr'][i:i + 46])
        out[nm.split(b'\0')[0].decode()] = (pts[st:en].copy(), rate, root, corr, (ls - st, le - st))
    return out


def read(path):
    """Own reader: walks the RIFF tree, checks counts and indices; returns a summary."""
    d, ch = chunks(path)
    rec = {b'phdr': 38, b'pbag': 4, b'pmod': 10, b'pgen': 4, b'inst': 22, b'ibag': 4,
           b'imod': 10, b'igen': 4, b'shdr': 46}
    for k, n in rec.items():
        assert len(ch[k]) % n == 0, k
    nsm = len(ch[b'smpl']) // 2
    sh = [struct.unpack('<20sIIIIIBbHH', ch[b'shdr'][i:i + 46]) for i in range(0, len(ch[b'shdr']), 46)]
    for s in sh[:-1]:
        st, en, ls, le = s[1:5]
        assert st < en <= nsm and st <= ls < le <= en, s
    ib = [struct.unpack('<HH', ch[b'ibag'][i:i + 4]) for i in range(0, len(ch[b'ibag']), 4)]
    ig = [struct.unpack('<HH', ch[b'igen'][i:i + 4]) for i in range(0, len(ch[b'igen']), 4)]
    for g, v in ig:
        if g == 53:
            assert v < len(sh) - 1
    assert all(ib[i][0] <= ib[i + 1][0] for i in range(len(ib) - 1)) and ib[-1][0] == len(ig) - 1
    ph = [struct.unpack('<20sHHHIII', ch[b'phdr'][i:i + 38]) for i in range(0, len(ch[b'phdr']), 38)]
    return dict(presets=[(p[0].split(b'\0')[0].decode(), p[2], p[1]) for p in ph[:-1]],
                samples=len(sh) - 1, instruments=len(ch[b'inst']) // 22 - 1,
                sample_points=nsm, bytes=len(d))
