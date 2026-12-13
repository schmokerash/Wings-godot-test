#!/usr/bin/env python3
"""Render the HD game's sound effects to WAV files for Godot.

The HD edition synthesises every effect live with WebAudio tone() calls; this renders the same
calls (oscillator type, frequency, slide, volume, delay and the same envelope) offline, so the
Godot build sounds identical. Writes assets/sfx/*.wav.
"""
import os, wave
import numpy as np

SR = 44100
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'assets', 'sfx')


def osc(kind, phase):
    p = phase % 1.0
    if kind == 'sine':
        return np.sin(2 * np.pi * p)
    if kind == 'square':
        return np.where(p < .5, 1.0, -1.0)
    if kind == 'triangle':
        return 1 - 4 * np.abs(p - .5)
    if kind == 'sawtooth':
        return 2 * p - 1
    raise ValueError(kind)


def tone(buf, freq, dur, kind='sine', vol=.14, delay=0.0, slide=0.0):
    """WebAudio tone(): 10 ms linear attack to vol, exponential fall to .001 at dur, optional exp. slide."""
    n = int((dur + .05) * SR)
    t = np.arange(n) / SR
    if slide:
        k = np.log(slide) / dur
        f = freq * np.exp(k * np.minimum(t, dur))
    else:
        f = np.full(n, float(freq))
    phase = np.cumsum(f) / SR
    g = np.where(t < .01, vol * t / .01, vol * (.001 / vol) ** ((t - .01) / max(dur - .01, 1e-3)))
    g[t > dur] = 0
    s = int(delay * SR)
    need = s + n
    if need > len(buf):
        buf = np.concatenate([buf, np.zeros(need - len(buf))])
    buf[s:s + n] += osc(kind, phase) * g
    return buf


def noise(buf, dur, f_lo, f_hi, kind, env, seed=1):
    """Filtered noise burst (gust / thunder), simple one-pole filters."""
    rng = np.random.default_rng(seed)
    n = int(dur * SR)
    x = rng.uniform(-1, 1, n)
    t = np.arange(n) / SR
    fc = np.interp(t, [0, dur], [f_lo, f_hi])
    y = np.zeros(n)
    a = np.exp(-2 * np.pi * fc / SR)
    lp = 0.0
    for i in range(n):
        lp = (1 - a[i]) * x[i] + a[i] * lp
        y[i] = lp
    if kind == 'band':
        hp = np.zeros(n); prev = 0.0; prev_x = 0.0
        b = np.exp(-2 * np.pi * (fc * .5) / SR)
        for i in range(n):
            prev = b[i] * (prev + y[i] - prev_x); prev_x = y[i]; hp[i] = prev
        y = hp
    y = y / (np.abs(y).max() or 1)
    return buf[:0] if False else np.concatenate([buf, np.zeros(max(0, n - len(buf)))])[:max(n, len(buf))] + np.pad(y * env(t), (0, max(0, len(buf) - n)))


def write(name, x):
    os.makedirs(OUT, exist_ok=True)
    x = np.clip(x, -1, 1)
    with wave.open(os.path.join(OUT, name + '.wav'), 'wb') as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
        w.writeframes((x * 32767).astype('<i2').tobytes())


def fx(*calls):
    b = np.zeros(1)
    for c in calls:
        b = tone(b, *c)
    return b


# the HD sfx table, call for call
write('ring', fx((880, .25), (1320, .3, 'sine', .11, .06)))
write('perfect', fx((880, .25), (1320, .3, 'sine', .11, .06), (1760, .4, 'triangle', .09, .12)))
write('miss', fx((180, .3, 'triangle', .14, 0, .5)))
write('beep', fx((660, .15, 'square', .07)))
write('go', fx((523, .5, 'square', .06), (784, .6, 'square', .05, .05)))
write('whistle', fx((700, 1.1, 'square', .05, 0, 1.04), (840, 1.1, 'square', .04, 0, 1.04)))
write('bell', fx((392, 1.6, 'triangle', .13), (784, 1.1, 'sine', .06), (1176, .8, 'sine', .03)))
write('click', fx((1200, .04, 'square', .04)))
write('card', fx((1046, .16, 'triangle', .1), (1318, .16, 'triangle', .1, .07), (1568, .3, 'triangle', .1, .14), (2093, .4, 'sine', .06, .21)))
write('fanfare', fx(*[(f, .45, 'square', .05, i * .14) for i, f in enumerate([523, 659, 784, 1046])]))
write('flap', fx((2100, .012, 'square', .012)))

# gust: bandpassed noise sweeping 300 -> 900 Hz, swell to .12 at .5 s, gone by 2 s
g = noise(np.zeros(1), 2.0, 300, 900, 'band', lambda t: np.interp(t, [0, .5, 2.0], [0, .12, 0]), 3)
write('gust', g)
# thunder: lowpassed (140 Hz) noise, crack then a second roll
th = noise(np.zeros(1), 3.0, 140, 140, 'low',
           lambda t: np.where(t < .08, .5 * t / .08, np.where(t < .6, .5 * (.12 / .5) ** ((t - .08) / .52),
                              np.where(t < .9, np.interp(t, [.6, .9], [.12, .25]), .25 * (.001 / .25) ** ((t - .9) / 1.9)))), 5)
write('thunder', th * 3.0)

# engine: the HD engine voice (sawtooth + quarter-level square an octave down, 4-Q lowpass),
# rendered as a 1 s loop at 60 rpm; the game pitches it by (34 + rpm * .65) / 73
rpm = 60
f1, f2, fc = 34 + rpm * .65, 17 + rpm * .33, 220 + rpm * 7
n = SR
t = np.arange(n) / SR
# whole cycles in the loop so it repeats cleanly
f1 = round(f1); f2 = round(f2)
x = osc('sawtooth', f1 * t) + .25 * osc('square', f2 * t)
# resonant lowpass (state variable filter, Q 4)
y = np.zeros(n); low = band = 0.0
F = 2 * np.sin(np.pi * fc / SR); qd = 1 / 4
for _ in range(2):            # second pass settles the filter state so the loop joins
    for i in range(n):
        low += F * band
        high = x[i] - low - qd * band
        band += F * high
        y[i] = low
y = y / np.abs(y).max() * .8
write('engine', y)
print('engine base pitch', f1, 'Hz at', rpm, 'rpm')
print('sfx written to', os.path.normpath(OUT))
