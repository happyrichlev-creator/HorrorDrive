"""Cuts and mixes the user's recordings and the LoFi Horror SFX pack into the game's footsteps and outdoor sounds.
Needs Blender (audaspace reads flac/ogg, numpy). From the project folder:
    blender --background --factory-startup --python scripts/tools/make_outdoor_sounds.py -- <folder with sources>
Sources: pack/OGG/... (LoFi_Horror_SFX_ALL_OGG.zip), birds.flac 393699, forest_loop.wav 427400, river.wav 479322,
splash.wav 524516, wind_trees.wav 530908 (Freesound numbers).
Writes player/footsteps/<surface>/pack_XX.wav and audio/outdoor/."""
import os
import sys
import wave

import aud
import numpy as np

SRC = sys.argv[-1]
OUT = "audio/outdoor/"
SR = 44100
rng = np.random.default_rng(20261222)


def load(name, mono=True):
    s = aud.Sound.file(os.path.join(SRC, name))
    r = s.specs[0]
    x = np.array(s.data(), dtype=np.float64)
    if r != SR:
        n = int(len(x) * SR / r)
        x = np.stack([fft_resample(x[:, c], n) for c in range(x.shape[1])], 1)
    return x.mean(1) if mono else x


def fft_resample(x, n):
    f = np.fft.rfft(x)
    m = n // 2 + 1
    g = np.zeros(m, complex)
    k = min(m, len(f))
    g[:k] = f[:k]
    return np.fft.irfft(g, n) * n / len(x)


def speed(x, k):
    """k > 1: faster and higher."""
    return np.interp(np.arange(0, len(x) - 1, k), np.arange(len(x)), x)


def eq(x, lo=0.0, hi=0.0):
    """12 dB/oct high-pass at lo and low-pass at hi, zero phase."""
    n = len(x) + SR // 10
    f = np.maximum(np.fft.rfftfreq(n, 1 / SR), 0.1)
    g = np.ones_like(f)
    if lo:
        g /= np.sqrt(1 + (lo / f) ** 4)
    if hi:
        g /= np.sqrt(1 + (f / hi) ** 4)
    if x.ndim == 2:
        return np.stack([np.fft.irfft(np.fft.rfft(x[:, c], n) * g, n)[:len(x)] for c in range(x.shape[1])], 1)
    return np.fft.irfft(np.fft.rfft(x, n) * g, n)[:len(x)]


def db(v):
    return 10 ** (v / 20)


def loudest(x, ms=20):
    """RMS of the loudest window."""
    k = int(SR * ms / 1000)
    c = np.cumsum(np.concatenate([[0], x ** 2]))
    return np.sqrt(np.max(c[k:] - c[:-k]) / k)


def fade(x, a, b):
    x = x.copy()
    i, o = int(a * SR), int(b * SR)
    x[:i] *= np.sin(np.linspace(0, np.pi / 2, i)) ** 2
    x[len(x) - o:] *= np.cos(np.linspace(0, np.pi / 2, o)) ** 2
    return x


def soft(x, top=0.9):
    return np.tanh(x / top) * top


def save(path, x):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with wave.open(path, "wb") as f:
        f.setnchannels(1)
        f.setsampwidth(2)
        f.setframerate(SR)
        f.writeframes((np.clip(x, -1, 1) * 32767).astype("<i2").tobytes())


def loop(x, name, rms, xf=2.0):
    """Seamless loop: the tail is crossfaded into the head."""
    k = int(xf * SR)
    t = np.linspace(0, np.pi / 2, k)
    if x.ndim == 2:
        t = t[:, None]
    y = x[:len(x) - k].copy()
    y[:k] = x[:k] * np.sin(t) + x[len(x) - k:] * np.cos(t)
    y = soft(y * db(rms) / np.sqrt(np.mean(y ** 2)))
    if y.ndim == 1:
        y = y[:, None]
    os.makedirs(OUT, exist_ok=True)
    aud.Sound.buffer(y.astype(np.float32), SR).write(OUT + name + ".ogg", SR, y.shape[1], aud.FORMAT_FLOAT32,
                                                     aud.CONTAINER_OGG, aud.CODEC_VORBIS, 160000, 4096)


def room(x, length, wet, hi=3500.0):
    """Distance: a diffuse tail, as from a forest."""
    n = int(length * SR)
    ir = eq(rng.standard_normal(n) * np.exp(-np.arange(n) / SR * 5.0 / length), 200, hi)
    ir /= np.sqrt(np.sum(ir ** 2))
    m = len(x) + n
    y = np.fft.irfft(np.fft.rfft(x, m) * np.fft.rfft(ir, m), m)
    y[:len(x)] += x / max(wet, 1e-3)
    return y


def spot(x, name, rms=-24.0, ms=400):
    save(OUT + name + ".wav", soft(x * db(rms) / loudest(x, ms)))


def lay(parts):
    """parts: (sound, start s, gain dB relative to its own loudest 20 ms)"""
    n = max(int(at * SR) + len(x) for x, at, _ in parts)
    y = np.zeros(n)
    for x, at, g in parts:
        i = int(at * SR)
        y[i:i + len(x)] += x / loudest(x) * db(g)
    return y


# ------------------------------------------------------------------- footsteps

pack = {k: [load("pack/OGG/footsteps/step_%s_0%d.ogg" % (k, i)) for i in (1, 2, 3, 4)] for k in ("concrete", "gravel", "wood", "paper")}


def pick(kind, lo, hi, a=0.9, b=1.1):
    return eq(speed(pack[kind][rng.integers(4)], rng.uniform(a, b)), lo, hi)


U = rng.uniform
STEPS = {
    "asphalt": lambda: [(pick("concrete", 60, 4200, 0.8, 1.05), 0, 0), (pick("gravel", 1500, 6000), U(0.02, 0.07), U(-20, -14)), (pick("concrete", 200, 3000), U(0.09, 0.14), U(-13, -8))],
    "floor": lambda: [(pick("concrete", 60, 6000, 0.9, 1.15), 0, 0), (pick("wood", 80, 1500), 0.004, U(-12, -7)), (pick("concrete", 300, 5000), U(0.09, 0.14), U(-12, -7))],
    "gravel": lambda: [(pick("gravel", 150, 7000, 0.75, 1.05), 0, 0), (pick("gravel", 300, 6500, 0.8, 1.2), U(0.05, 0.12), U(-8, -3)), (pick("concrete", 50, 350, 0.7, 0.9), 0, U(-9, -5))],
    "dirt": lambda: [(pick("concrete", 50, 700, 0.65, 0.9), 0, 0), (pick("gravel", 300, 2500, 0.7, 1.0), U(0, 0.02), U(-15, -9)), (pick("paper", 300, 2500, 0.7, 1.0), U(0.06, 0.12), U(-17, -11))],
    "grass": lambda: [(pick("paper", 250, 4200, 0.6, 0.85), 0, 0), (pick("concrete", 50, 400, 0.65, 0.9), 0.01, U(-6, -2)), (pick("paper", 500, 5000, 0.7, 1.0), U(0.07, 0.15), U(-9, -4))],
    "leaves": lambda: [(pick("paper", 300, 7000, 0.7, 1.0), 0, 0), (pick("paper", 500, 7500, 0.9, 1.3), U(0.03, 0.08), U(-6, -1)), (pick("paper", 400, 6000, 0.7, 1.1), U(0.1, 0.19), U(-9, -3)), (pick("concrete", 50, 400, 0.65, 0.9), 0.01, U(-8, -4))],
    "sand": lambda: [(pick("gravel", 120, 1700, 0.55, 0.75), 0, 0), (pick("paper", 300, 2600, 0.6, 0.8), U(0.02, 0.06), U(-12, -7)), (pick("concrete", 40, 300, 0.6, 0.8), 0, U(-9, -5))],
}
for surface, recipe in STEPS.items():
    for i in range(12):
        x = lay(recipe())
        if surface == "asphalt":
            continue                            # made by make_asphalt_steps.py
        save("player/footsteps/%s/pack_%02d.wav" % (surface, i + 1), soft(fade(x, 0.002, 0.03) * db(-14) / loudest(x)))

# the lake recording: the clearest splashes become steps
sp = eq(load("splash.wav"), 120, 9000)[:int(9.8 * SR)]
k = int(0.05 * SR)
level = np.sqrt(np.convolve(sp ** 2, np.ones(k) / k, "same"))
marks = []
free = level.copy()
while len(marks) < 16:
    i = int(np.argmax(free[k:len(free) - SR // 2])) + k
    marks.append(i)
    free[max(i - int(0.33 * SR), 0):i + int(0.33 * SR)] = 0
print("splashes at", [round(m / SR, 2) for m in marks])


def splash(i, before, length):
    a = max(i - int(before * SR), 0)
    return fade(sp[a:a + int(length * SR)], 0.03, length * 0.55)


for n, m in enumerate(marks[:8]):              # knee-deep: the big ones, with a slower twin of each
    for j, s in enumerate((1.0, 0.86)):
        x = speed(splash(m, 0.12, 0.85), s * U(0.97, 1.03))
        save("player/footsteps/wade/pack_%02d.wav" % (n * 2 + j + 1), soft(x * db(-14) / loudest(x)))
for n, m in enumerate(marks[4:16]):            # ankle-deep: short and small
    x = speed(splash(m, 0.05, 0.42), U(1.02, 1.15))
    save("player/footsteps/water/pack_%02d.wav" % (n + 1), soft(x * db(-14) / loudest(x)))

# ------------------------------------------------------------------------ beds

loop(eq(load("forest_loop.wav", False), 70), "forest_loop", -24)
trees = load("wind_trees.wav", False)
loop(eq(trees, 180), "wind_trees", -24)
loop(eq(load("river.wav"), 90), "river", -24)

# ----------------------------------------------------------------------- spots

birds = eq(load("birds.flac"), 1200)
for i, (a, b) in enumerate([(0.0, 3.15), (4.45, 5.1), (5.15, 7.8), (9.45, 12.3), (12.45, 13.1), (13.35, 15.2), (15.2, 18.25), (18.8, 19.95)]):
    spot(room(fade(birds[int(a * SR):int(b * SR)], 0.05, 0.12), 0.9, 0.35), "bird_%d" % (i + 1))

t1 = trees.mean(1)
for i, (a, b) in enumerate([(0.3, 8.8), (9.5, 16.0), (22.5, 30.5), (32.0, 40.5)]):
    x = eq(t1[int(a * SR):int(b * SR)], 700)
    spot(x * np.hanning(len(x)), "leaves_%d" % (i + 1))
for i in range(5):
    n = int(U(2.2, 4.0) * SR)
    y = np.zeros(n + SR)
    for _ in range(90):                        # many blades brushing past each other
        g = pick("paper", 900, 5500, 0.5, 0.9)
        at = int(np.clip(rng.normal(0.5, 0.2), 0, 1) * n)
        g = fade(g, len(g) / SR * 0.4, len(g) / SR * 0.5)
        y[at:at + len(g)] += g * U(0.2, 1.0)
    spot(fade(y, 0.4, 0.8), "grass_%d" % (i + 1))

for i, (name, s) in enumerate([("slow_01", 0.42), ("slow_02", 0.5), ("short", 0.4), ("slow_01", 0.6), ("slow_02", 0.38)]):
    x = eq(speed(load("pack/OGG/objects/door_creak_%s.ogg" % name), s), 90, 1100)
    spot(room(fade(x, 0.15, 0.4), 1.4, 0.6, 1800), "creak_%d" % (i + 1))
for i in range(3):                             # a dry crack in a trunk
    x = lay([(pick("wood", 120, 2200, 0.5, 0.75), at, g) for at, g in [(0, 0), (U(0.05, 0.12), U(-9, -4)), (U(0.18, 0.4), U(-14, -8))]])
    spot(room(x, 1.2, 0.5, 2200), "creak_%d" % (i + 6), -22, 100)
