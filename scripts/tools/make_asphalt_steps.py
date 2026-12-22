"""Footsteps of a shoe on asphalt (numpy only). Writes player/footsteps/asphalt/pack_XX.wav.
One step = a dull heel knock, grit crushed while the sole rolls, then a lighter slap of the toe.
    <blender>/<version>/python/bin/python.exe -I scripts/tools/make_asphalt_steps.py"""
import wave

import numpy as np

SR = 44100
rng = np.random.default_rng(20261223)
U = rng.uniform


def noise(n, lo, hi):
    f = np.maximum(np.fft.rfftfreq(n, 1 / SR), 1.0)
    g = 1 / np.sqrt((1 + (lo / f) ** 4) * (1 + (f / hi) ** 4))
    y = np.fft.irfft(np.fft.rfft(rng.standard_normal(n)) * g, n)
    return y / (np.std(y) + 1e-12)


def hit(lo, hi, decay, attack=0.0015):
    n = int(SR * (decay * 6 + 0.005))
    t = np.arange(n) / SR
    return noise(n, lo, hi) * np.minimum(t / attack, 1) * np.exp(-t / decay)


def put(buf, x, at, gain):
    i = int(at * SR)
    m = min(len(x), len(buf) - i)
    buf[i:i + m] += x[:m] * gain


def step():
    y = np.zeros(int(0.34 * SR))
    toe = U(0.075, 0.125)
    # heel: the weight of the body, then the hard contact of the sole
    put(y, hit(55, U(170, 240), U(0.016, 0.024), 0.003), 0.004, U(0.8, 1.0))
    put(y, hit(250, U(1100, 1700), U(0.007, 0.012)), 0.004, U(0.55, 0.75))
    put(y, hit(1500, 5000, 0.0025, 0.0004), 0.004, U(0.18, 0.3))
    # grit under the rolling sole: many tiny separate crunches
    for _ in range(int(U(35, 60))):
        at = 0.008 + min(rng.gamma(2.0, toe * 0.4), 0.22)
        put(y, hit(U(1800, 3200), U(5000, 9000), U(0.0005, 0.002), 0.0002), at, U(0.02, 0.11) ** 1.0)
    # a soft scrape of rubber on the rough surface
    n = int(U(0.07, 0.11) * SR)
    put(y, noise(n, 900, 4200) * np.sin(np.linspace(0, np.pi, n)) ** 2, toe * U(0.5, 0.9), U(0.03, 0.07))
    # toe
    put(y, hit(90, U(300, 420), U(0.01, 0.016), 0.003), toe, U(0.25, 0.4))
    put(y, hit(400, U(2200, 3200), U(0.006, 0.01)), toe, U(0.2, 0.32))
    tail = int(0.04 * SR)
    y[-tail:] *= np.linspace(1, 0, tail)
    return y


for i in range(12):
    x = step()
    k = int(SR * 0.02)
    c = np.cumsum(np.concatenate([[0], x ** 2]))
    x = x * 10 ** (-14 / 20) / np.sqrt(np.max(c[k:] - c[:-k]) / k)
    x = np.tanh(x / 0.9) * 0.9
    with wave.open("player/footsteps/asphalt/pack_%02d.wav" % (i + 1), "wb") as f:
        f.setnchannels(1)
        f.setsampwidth(2)
        f.setframerate(SR)
        f.writeframes((x * 32767).astype("<i2").tobytes())
    print(i + 1, round(float(np.max(np.abs(x))), 2))
