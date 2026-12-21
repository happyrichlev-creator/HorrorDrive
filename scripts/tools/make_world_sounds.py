"""Synthesises the footsteps, the lake's water sounds and the marker-post hit (numpy only, 44.1 kHz mono 16 bit).
Run with any Python that has numpy, for example Blender's own, from the project folder:
    <blender>/<version>/python/bin/python.exe -I scripts/tools/make_world_sounds.py
Recorded footsteps win over these: see player/footsteps/README.md."""
import os
import wave

import numpy as np

SR = 44100
rng = np.random.default_rng(20261221)


def save(path, x, peak=0.8):
    x = np.asarray(x, dtype=np.float64)
    x = x / max(np.max(np.abs(x)), 1e-9) * peak
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with wave.open(path, "wb") as f:
        f.setnchannels(1)
        f.setsampwidth(2)
        f.setframerate(SR)
        f.writeframes((np.clip(x, -1, 1) * 32767).astype("<i2").tobytes())


def band(n, lo, hi, tilt=0.0, circular=True):
    """Noise between lo and hi Hz with soft edges; tilt in dB per octave. Loops without a seam."""
    f = np.fft.rfftfreq(n, 1 / SR)
    s = np.fft.rfft(rng.standard_normal(n))
    ff = np.maximum(f, 1.0)
    g = 1 / (1 + (lo / ff) ** 6) / (1 + (ff / hi) ** 6) * (ff / 1000.0) ** (tilt / 6.02)
    y = np.fft.irfft(s * g, n)
    return y / (np.std(y) + 1e-12)


def env(n, attack, decay, power=1.0):
    t = np.arange(n) / SR
    return np.minimum(t / attack, 1.0) * np.exp(-np.maximum(t - attack, 0) / decay) ** power


def put(buf, x, at):
    i = int(at * SR)
    m = min(len(x), len(buf) - i)
    if m > 0:
        buf[i:i + m] += x[:m]


def thud(length, f0, f1, decay):
    n = int(length * SR)
    t = np.arange(n) / SR
    f = f1 + (f0 - f1) * np.exp(-t / 0.02)
    return np.sin(2 * np.pi * np.cumsum(f) / SR) * env(n, 0.003, decay)


def grains(length, count, lo, hi, dmin, dmax, shape):
    """A crunch: many short clicks of band noise, spread in time by shape(u)."""
    out = np.zeros(int(length * SR))
    for _ in range(count):
        d = rng.uniform(dmin, dmax)
        n = int(d * 6 * SR) + 32
        c = rng.uniform(lo, hi)
        g = band(n, c * 0.7, c * 1.5) * env(n, 0.0004, d)
        put(out, g * rng.lognormal(-0.7, 0.8), shape(rng.random()) * length * 0.8)
    return out


def step(kind):
    n = int(0.42 * SR)
    out = np.zeros(n)
    toe = rng.uniform(0.085, 0.12)           # heel first, then the ball of the foot
    if kind == "asphalt":
        for at, a in ((0.0, 1.0), (toe, 0.55)):
            put(out, thud(0.12, 160, 75, 0.022) * 0.9 * a, at)
            m = int(0.09 * SR)
            put(out, band(m, 900, 5200, -4) * env(m, 0.0015, 0.011) * 0.30 * a, at)
        put(out, grains(0.16, 16, 2500, 7000, 0.0008, 0.002, lambda u: u) * 0.05, 0.02)
    elif kind == "gravel":
        put(out, thud(0.12, 120, 60, 0.03) * 0.5, 0)
        put(out, grains(0.20, 95, 1200, 6500, 0.0012, 0.005, lambda u: u ** 1.5) * 0.26, 0.0)
        put(out, grains(0.20, 60, 1500, 7500, 0.001, 0.004, lambda u: u ** 1.3) * 0.17, toe)
    elif kind == "dirt":
        for at, a in ((0.0, 1.0), (toe, 0.6)):
            put(out, thud(0.15, 105, 52, 0.038) * a, at)
            m = int(0.12 * SR)
            put(out, band(m, 250, 1800, -5) * env(m, 0.004, 0.022) * 0.24 * a, at)
        put(out, grains(0.18, 22, 1200, 4500, 0.001, 0.003, lambda u: u) * 0.06, 0.02)
    elif kind == "grass":
        put(out, thud(0.14, 90, 48, 0.035) * 0.55, 0)
        for at, a, d in ((0.0, 0.8, 0.05), (toe, 1.0, 0.06)):
            m = int(0.26 * SR)
            rustle = band(m, 1600, 7500, -3) * np.abs(band(m, 8, 70)) ** 0.8
            put(out, rustle * env(m, 0.018, d) * 0.17 * a, at)
        put(out, grains(0.22, 22, 2200, 6500, 0.0008, 0.003, lambda u: u) * 0.07, 0.02)
    elif kind == "leaves":
        put(out, thud(0.14, 95, 50, 0.035) * 0.5, 0)
        for at, a in ((0.0, 0.9), (toe, 1.0)):
            m = int(0.26 * SR)
            put(out, band(m, 1200, 6500, -2) * np.abs(band(m, 20, 160)) * env(m, 0.01, 0.055) * 0.15 * a, at)
        put(out, grains(0.26, 48, 1500, 6000, 0.0008, 0.0035, lambda u: u ** 1.2) * 0.16, 0.0)
    elif kind == "floor":
        for at, a in ((0.0, 1.0), (toe, 0.5)):
            put(out, thud(0.12, 210, 105, 0.018) * 0.8 * a, at)
            m = int(0.06 * SR)
            put(out, band(m, 1400, 4200, -5) * env(m, 0.001, 0.007) * 0.35 * a, at)
    elif kind == "sand":
        put(out, thud(0.14, 80, 45, 0.04) * 0.45, 0)
        for at, a in ((0.0, 1.0), (toe, 0.9)):
            m = int(0.24 * SR)
            put(out, band(m, 700, 4200, -4) * env(m, 0.02, 0.045) * 0.24 * a, at)
    elif kind == "water":
        n = int(0.75 * SR)
        out = np.zeros(n)
        m = int(0.5 * SR)
        put(out, band(m, 350, 3600, -5) * env(m, 0.012, 0.075) * 0.5, 0)
        put(out, band(m, 900, 7000, -3) * np.abs(band(m, 15, 90)) * env(m, 0.03, 0.11) * 0.22, 0.05)
        for _ in range(26):
            put(out, bubble() * rng.uniform(0.05, 0.28), rng.uniform(0.03, 0.5) ** 1.2)
    out *= np.minimum(1, (len(out) - np.arange(len(out))) / (0.03 * SR))
    return out


def bubble():
    d = rng.uniform(0.008, 0.03)
    n = int(d * 6 * SR)
    t = np.arange(n) / SR
    f = rng.uniform(420, 1900) * (1 + rng.uniform(0.3, 1.6) * t / (d * 6))
    return np.sin(2 * np.pi * np.cumsum(f) / SR) * env(n, 0.001, d)


def lake(seconds, waves, close):
    """Small waves running onto a stony shore; close adds the trickle between the stones. A seamless loop."""
    n = int(seconds * SR)
    out = np.zeros(n)
    ring = lambda x, at: np.add.at(out, (np.arange(len(x)) + int(at * SR)) % n, x)
    out += band(n, 90, 520, -5) * (0.5 + 0.18 * band(n, 0.05, 0.25)) * 0.10
    for k in range(waves):
        at = (k + rng.uniform(-0.28, 0.28)) * seconds / waves
        m = int(rng.uniform(2.2, 3.4) * SR)
        t = np.linspace(0, 1, m)
        swell = np.sin(np.pi * t ** 0.62) ** 2.2
        a = rng.uniform(0.5, 1.0)
        low = band(m, 160, 1100, -5)
        high = band(m, 900, 5200, -5) * (0.55 + 0.45 * np.abs(band(m, 6, 40)))
        ring(swell * (low * 0.55 + high * 0.38 * t ** 0.5) * a, at)
        for _ in range(int(close * a)):
            ring(bubble() * rng.uniform(0.05, 0.35), at + 0.7 + rng.gamma(2.2, 0.42))
    for _ in range(int(close * waves * 0.4)):
        ring(bubble() * rng.uniform(0.02, 0.12), rng.uniform(0, seconds))
    return out


def river(seconds):
    n = int(seconds * SR)
    out = band(n, 180, 1600, -5) * 0.6 + band(n, 1200, 6500, -4) * 0.28 * (0.8 + 0.2 * band(n, 0.2, 2.0))
    for _ in range(int(seconds * 45)):
        x = bubble() * rng.uniform(0.05, 0.6)
        np.add.at(out, (np.arange(len(x)) + rng.integers(n)) % n, x)
    return out


def post_hit():
    n = int(0.35 * SR)
    t = np.arange(n) / SR
    out = band(n, 700, 6500, -4) * env(n, 0.0006, 0.010) * 0.8
    for f, d, a in ((410, 0.035, 0.7), (930, 0.022, 0.45), (1510, 0.016, 0.3), (2380, 0.010, 0.2)):
        out += np.sin(2 * np.pi * f * t) * env(n, 0.0008, d) * a
    put(out, out[:int(0.12 * SR)] * 0.28, 0.055)
    return out


for kind in ("asphalt", "gravel", "dirt", "grass", "leaves", "floor", "sand", "water"):
    for i in range(6):
        save("player/footsteps/%s/step_%d.wav" % (kind, i + 1), step(kind), rng.uniform(0.62, 0.78))
save("terrain/audio/lake_shore_1.wav", lake(16.0, 5, 34), 0.7)
save("terrain/audio/lake_shore_2.wav", lake(19.0, 6, 26), 0.7)
save("terrain/audio/river.wav", river(12.0), 0.6)
save("vehicles/car/audio/post_hit.wav", post_hit(), 0.8)
print("done")
