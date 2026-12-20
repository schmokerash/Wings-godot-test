#!/usr/bin/env python3
"""Render the storm sounds: thunder at three distances (two takes each) and a rain loop.

Thunder is built the way it sounds outdoors: a near strike opens with a sharp crack, then a long
roll made of several overlapping rumbles that fade out over 7-9 s; farther strikes lose the crack
and the high end and stay lower and softer. Energy below ~65 Hz is removed (phone speakers can't
play it and it only eats headroom), the body sits around 80-600 Hz where a phone speaker still
carries it, and every file is normalised to -1.5 dBFS so nothing clips.

The rain loop is soft filtered noise with scattered droplet ticks, crossfaded end-to-start so it
loops without a seam.

Writes assets/sfx/thunder_near1..2.wav, thunder_mid1..2.wav, thunder_far1..2.wav and rain.wav.
"""
import os, wave
import numpy as np
from scipy.signal import butter, sosfilt, sosfiltfilt

SR = 22050
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'assets', 'sfx')
PEAK = 0.84    # -1.5 dBFS


def write(name, x):
    os.makedirs(OUT, exist_ok=True)
    x = x / (np.abs(x).max() or 1.0) * PEAK
    with wave.open(os.path.join(OUT, name + '.wav'), 'wb') as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
        w.writeframes((x * 32767).astype('<i2').tobytes())


def band(x, lo, hi, order=4):
    if lo and hi:
        sos = butter(order, [lo, hi], 'bandpass', fs=SR, output='sos')
    elif hi:
        sos = butter(order, hi, 'lowpass', fs=SR, output='sos')
    else:
        sos = butter(order, lo, 'highpass', fs=SR, output='sos')
    return sosfiltfilt(sos, x)


def smooth_noise(rng, n, rate_hz):
    """Slow random wobble in 0..1 (the 'rolling' of the rumble)."""
    k = max(2, int(n / SR * rate_hz) + 2)
    pts = rng.uniform(0, 1, k)
    return np.interp(np.linspace(0, k - 1, n), np.arange(k), pts)


def thunder(seed, dur, crack, top_hz, rolls, decay):
    rng = np.random.default_rng(seed)
    n = int(dur * SR)
    t = np.arange(n) / SR
    out = np.zeros(n)

    # the roll: brown-ish noise, a handful of rumbles at random times, each swelling then fading
    brown = np.cumsum(rng.normal(0, 1, n)); brown -= np.convolve(brown, np.ones(2205) / 2205, 'same')
    body = band(brown, 70, top_hz)
    mid = band(rng.normal(0, 1, n), 90, min(top_hz * 1.6, 1800))       # a little grit so phones hear it
    env = np.zeros(n)
    starts = np.sort(np.concatenate([[rng.uniform(0.02, 0.15)], rng.uniform(0.3, dur * 0.55, rolls - 1)]))
    for i, s in enumerate(starts):
        a = (1.0 if i == 0 else rng.uniform(0.45, 0.95)) * (0.8 ** i)
        rise = rng.uniform(0.08, 0.35)
        fall = rng.uniform(1.2, 2.6)
        e = np.where(t < s, 0.0, np.where(t < s + rise, (t - s) / rise, np.exp(-(t - s - rise) / fall)))
        env += a * e
    env *= np.exp(-t / decay)
    env *= 0.65 + 0.35 * smooth_noise(rng, n, 7.0)                      # rolling flutter
    out += (body / np.abs(body).max() + 0.35 * mid / np.abs(mid).max()) * env

    if crack > 0:
        # the crack: one sharp tearing burst (two or three overlapping, softly started) rather than
        # many tiny snaps, which read as static; kept below 2.5 kHz so it sounds like a boom, not a hiss
        c = np.zeros(n)
        for k in range(3):
            s = int((0.0 if k == 0 else rng.uniform(0.04, 0.16)) * SR)
            ln = int(rng.uniform(0.18, 0.35) * SR)
            tt = np.arange(ln) / SR
            burst = rng.normal(0, 1, ln) * np.clip(tt / 0.006, 0, 1) * np.exp(-tt / rng.uniform(0.05, 0.09))
            c[s:s + ln] += burst * (1.0 if k == 0 else rng.uniform(0.35, 0.6))
        c = band(c, 120, 2500)
        out += crack * c / (np.abs(c).max() or 1.0)

    # soft start and a clean tail
    out *= np.clip(t / 0.004, 0, 1) * np.clip((dur - t) / 0.6, 0, 1)
    return band(out, 65, None, 4)


def rain(seed, dur=8.0, xf=0.6):
    rng = np.random.default_rng(seed)
    n = int((dur + xf) * SR)
    hiss = band(rng.normal(0, 1, n), 700, 7000) * 0.5
    hiss += band(rng.normal(0, 1, n), 250, 1200) * 0.25
    hiss *= 0.85 + 0.15 * smooth_noise(rng, n, 0.6)
    drops = np.zeros(n)
    for _ in range(int((dur + xf) * 55)):
        s = rng.integers(0, n - 300)
        ln = rng.integers(60, 260)
        drops[s:s + ln] += rng.normal(0, 1, ln) * np.exp(-np.arange(ln) / (ln / 5)) * rng.uniform(0.2, 1.0)
    drops = band(drops, 1200, 6000)
    x = hiss / np.abs(hiss).max() + 0.6 * drops / np.abs(drops).max()
    # crossfade the extra tail over the head so the loop has no seam
    m = int(dur * SR); k = int(xf * SR)
    w = np.linspace(0, 1, k)
    loop = x[:m].copy()
    loop[:k] = loop[:k] * w + x[m:m + k] * (1 - w)
    return loop


if __name__ == '__main__':
    write('thunder_near1', thunder(11, 9.0, crack=0.9, top_hz=900, rolls=5, decay=4.0))
    write('thunder_near2', thunder(23, 8.5, crack=0.75, top_hz=800, rolls=4, decay=3.6))
    write('thunder_mid1', thunder(37, 8.0, crack=0.0, top_hz=520, rolls=4, decay=3.4))
    write('thunder_mid2', thunder(41, 7.5, crack=0.0, top_hz=480, rolls=5, decay=3.2))
    write('thunder_far1', thunder(53, 7.0, crack=0.0, top_hz=300, rolls=3, decay=3.0))
    write('thunder_far2', thunder(67, 6.5, crack=0.0, top_hz=280, rolls=4, decay=2.8))
    write('rain', rain(5))
