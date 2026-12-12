#!/usr/bin/env python3
"""Synthesise the small sound effects (the HD game makes these live with WebAudio).
Writes assets/sfx/*.wav: ring, perfect, miss, engine (a seamless loop, pitched by cadence in game)."""
import os, wave
import numpy as np

SR = 44100
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'assets', 'sfx')


def write(name, x):
    x = np.clip(x, -1, 1)
    os.makedirs(OUT, exist_ok=True)
    with wave.open(os.path.join(OUT, name + '.wav'), 'wb') as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
        w.writeframes((x * 32000).astype('<i2').tobytes())


def env(n, a=.005, d=.4):
    t = np.arange(n) / SR
    return np.minimum(1, t / a) * np.exp(-t / d)


def bell(freqs, dur, decay):
    n = int(SR * dur); t = np.arange(n) / SR
    y = sum(np.sin(2 * np.pi * f * t) * g for f, g in freqs)
    return y * env(n, .004, decay)


ring = bell([(880, .5), (1320, .25), (2640, .08)], .7, .22)
write('ring', ring * .6)
n = int(SR * .5)
perfect = np.zeros(int(SR * .9))
for k, f in enumerate([1046.5, 1318.5, 1568]):
    s = int(k * .07 * SR); b = bell([(f, .5), (f * 2, .15)], .7, .25)
    perfect[s:s + len(b)] += b[:len(perfect) - s]
write('perfect', perfect * .45)
t = np.arange(int(SR * .35)) / SR
miss = np.sin(2 * np.pi * (180 - 260 * t) * t) * env(len(t), .005, .12)
miss += np.random.default_rng(3).normal(0, .15, len(t)) * env(len(t), .002, .05)
write('miss', miss * .5)

# engine: a rotary-engine putter, 1 s loop at a base firing rate; game pitches it by cadence
dur = 1.0; n = int(SR * dur); t = np.arange(n) / SR
base = 40.0                                   # firing pulses per second at pitch 1.0
phase = (t * base) % 1.0
pulse = np.exp(-phase * 9) * (1 + .3 * np.sin(2 * np.pi * 3 * t))
rng = np.random.default_rng(7)
noise = rng.normal(0, 1, n)
k = np.exp(-np.arange(60) / 8); k /= k.sum()
noise = np.convolve(np.concatenate([noise[-60:], noise]), k, 'same')[60:]
eng = pulse * (.6 * np.sin(2 * np.pi * 80 * t) + .5 * noise) + .15 * np.sin(2 * np.pi * 40 * t)
eng = eng / np.abs(eng).max()
write('engine', eng * .5)
print('sfx written to', os.path.normpath(OUT))
