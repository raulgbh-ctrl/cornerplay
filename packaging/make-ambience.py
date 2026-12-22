"""Write the loops in cornerplay/sounds: rain and fire (the optional background sound) and the places a
game happens in (themes.SOUNDS: heard on its page when that is turned on).

All are made here from noise (no recordings): every layer is shaped in the frequency domain
or added with wrap-round, so each file loops with no seam.
    python3 packaging/make-ambience.py [folder] [name …]      (needs numpy and ffmpeg)
"""
import subprocess
import sys
import tempfile
import wave
from pathlib import Path

import numpy as np

RATE = 44100
SECONDS = 40
N = RATE * SECONDS


def shaped(rng, curve):
    """Looping noise with the spectrum curve(freqs) (circular, so it has no seam)."""
    spec = np.fft.rfft(rng.standard_normal(N))
    f = np.fft.rfftfreq(N, 1 / RATE)
    out = np.fft.irfft(spec * curve(np.maximum(f, 1.0)), N)
    return out / np.max(np.abs(out))


def add(buf, start, sig):
    i = start % len(buf)
    first = min(len(sig), len(buf) - i)
    buf[i:i + first] += sig[:first]
    if first < len(sig):
        add(buf, 0, sig[first:])


def slow_wobble(rng, period_s, depth):
    """A gentle level change that loops: a few sines whose periods divide the file length."""
    t = np.arange(N) / RATE
    w = np.ones(N)
    for k in (1, 2, 3):
        cycles = max(1, round(SECONDS / period_s) * k)
        w += depth / k * np.sin(2 * np.pi * cycles * t / SECONDS + rng.uniform(0, 6.28))
    return w


def rain(rng):
    # The steady hiss of rain on a window: pink-ish noise, dulled above ~6 kHz.
    bed = shaped(rng, lambda f: f ** -0.45 / (1 + (f / 6000) ** 2) * (f > 120))
    bed *= slow_wobble(rng, 11, 0.12)
    # Drops: tiny bright ticks, a few hundred a second, and now and then a fat one on the sill.
    drops = np.zeros(N)
    for _ in range(SECONDS * 260):
        n = int(RATE * rng.uniform(0.002, 0.006))
        t = np.arange(n) / RATE
        tone = np.sin(2 * np.pi * rng.uniform(2500, 6000) * t) * np.exp(-t * rng.uniform(900, 1600))
        add(drops, int(rng.uniform(0, N)), tone * rng.uniform(0.05, 0.25))
    for _ in range(SECONDS * 3):
        n = int(RATE * 0.05)
        t = np.arange(n) / RATE
        f0 = rng.uniform(600, 1300)
        plop = np.sin(2 * np.pi * (f0 + 900 * np.exp(-t * 60)) * t) * np.exp(-t * 70)
        add(drops, int(rng.uniform(0, N)), plop * rng.uniform(0.15, 0.35))
    return 0.55 * bed + 0.6 * drops


def fire(rng):
    # The soft roar of a fire: brown-ish noise, deep and breathing.
    roar = shaped(rng, lambda f: f ** -0.9 / (1 + (f / 900) ** 2) * (f > 40))
    roar *= slow_wobble(rng, 6, 0.3)
    # Crackles and pops: clusters of sharp clicks, then a quiet spell.
    crack = np.zeros(N)
    pos = 0
    while pos < N:
        pos += int(RATE * rng.exponential(0.35))
        for _ in range(rng.integers(1, 7)):
            n = int(RATE * rng.uniform(0.001, 0.004))
            click = rng.standard_normal(n) * np.exp(-np.arange(n) / (n / 4))
            add(crack, pos + int(RATE * rng.uniform(0, 0.08)), click * rng.uniform(0.1, 0.6))
    # A small hiss of sap now and then.
    hiss = shaped(rng, lambda f: (f > 2500) / (1 + (f / 8000) ** 2))
    gate = np.zeros(N)
    for _ in range(SECONDS // 5):
        n = int(RATE * rng.uniform(0.6, 1.5))
        add(gate, int(rng.uniform(0, N)), np.sin(np.linspace(0, np.pi, n)) * 0.08)
    return 0.8 * roar + 0.55 * crack + hiss * gate


def tone(n):
    return np.arange(n) / RATE


def drift(rng, period_s, depth):
    """Like slow_wobble, but never the same twice before the file starts again: waves that don't share a beat."""
    t = np.arange(N) / RATE
    base = SECONDS / period_s
    cycles = sorted({max(1, round(base * k)) for k in (0.3, 0.55, 1.0, 1.45, 2.1, 3.1)})
    w = sum(np.sin(2 * np.pi * c * t / SECONDS + rng.uniform(0, 6.28)) / (1 + 0.25 * k) for k, c in enumerate(cycles))
    return 1 + depth * w / np.max(np.abs(w)) * 1.3


def gusts(rng, low, high, period, depth, parts=5):
    """Wind: bands of noise side by side, each rising and falling in its own time."""
    out = np.zeros(N)
    for c in np.geomspace(low, high, parts):
        band = shaped(rng, lambda f, c=c: np.exp(-(np.log(f / c) / 0.33) ** 2))
        out += band / np.std(band) * np.clip(drift(rng, period, depth), 0.05, None) * (low / c) ** 0.7
    return out / np.std(out)


def far(rng, sig, seconds, dull=2500):
    """The same sound in a large empty space: a tail of noise that dies away (circular, like all here)."""
    n = int(RATE * seconds)
    tail = np.zeros(N)
    tail[:n] = rng.standard_normal(n) * np.exp(-tone(n) * 5 / seconds)
    f = np.fft.rfftfreq(N, 1 / RATE)
    wet = np.fft.irfft(np.fft.rfft(sig) * np.fft.rfft(tail) / (1 + (f / dull) ** 2), N)
    return wet / (np.max(np.abs(wet)) + 1e-9)


def hum(freqs):
    """Steady tones whose waves fit the file a whole number of times."""
    t = np.arange(N) / RATE
    return sum(a * np.sin(2 * np.pi * round(f * SECONDS) / SECONDS * t) for f, a in freqs)


def snow(rng):   # a cold wind that whistles round the corner
    whistle = gusts(rng, 620, 1150, 9, 0.75, 3) * np.clip(drift(rng, 13, 0.7) - 0.5, 0, None)
    return gusts(rng, 130, 520, 8, 0.45) + 0.16 * whistle


def sea(rng):    # deep under water, and air going up past you
    out = 0.9 * gusts(rng, 60, 260, 10, 0.4)
    for _ in range(SECONDS // 4):
        at = int(rng.uniform(0, N))
        for k in range(rng.integers(5, 16)):
            t = tone(int(RATE * rng.uniform(0.05, 0.12)))
            f0 = rng.uniform(320, 900)
            add(out, at + int(RATE * k * rng.uniform(0.06, 0.13)), np.sin(2 * np.pi * (f0 * t + f0 * 2.2 * t * t)) * np.sin(np.pi * t / t[-1]) ** 2 * rng.uniform(0.2, 0.9))
    return out


def sand(rng):   # a dry wind, and the grains it carries
    grains = shaped(rng, lambda f: (f > 2200) / (1 + (f / 7000) ** 2))
    return gusts(rng, 180, 700, 7, 0.5) + 0.35 * grains / np.std(grains) * np.clip(drift(rng, 7, 0.6) - 0.4, 0, None)


def forest(rng):  # leaves, and birds a good way off
    leaves = gusts(rng, 900, 4200, 7, 0.5)
    birds = np.zeros(N)
    for _ in range(SECONDS // 4):
        at, f0, kind = int(rng.uniform(0, N)), rng.uniform(2300, 4300), rng.integers(0, 3)
        for k in range(rng.integers(2, 7)):
            t = tone(int(RATE * rng.uniform(0.06, 0.16)))
            bend = (700 * t / t[-1], -900 * t / t[-1], 260 * np.sin(2 * np.pi * 28 * t))[kind]
            add(birds, at + int(RATE * k * 0.19), np.sin(2 * np.pi * np.cumsum(f0 + bend) / RATE) * np.sin(np.pi * t / t[-1]) ** 2 * rng.uniform(0.5, 1))
    return 0.8 * leaves + 1.0 * birds + 3.2 * far(rng, birds, 1.6, 5000)


def stream(rng):  # a garden: water over stones, and a chime when the air moves
    water = 0.5 * gusts(rng, 500, 2600, 9, 0.25)
    for _ in range(SECONDS * 22):
        t = tone(int(RATE * rng.uniform(0.02, 0.07)))
        f0 = rng.uniform(500, 1900)
        add(water, int(rng.uniform(0, N)), np.sin(2 * np.pi * (f0 * t + f0 * 3 * t * t)) * np.exp(-t * 60) * rng.uniform(0.2, 0.9))
    bells = np.zeros(N)
    for _ in range(SECONDS // 6):
        at = int(rng.uniform(0, N))
        for k in range(rng.integers(1, 4)):
            f0, t = rng.choice([1046.5, 1174.7, 1396.9, 1568.0, 1864.7]), tone(int(RATE * 3.0))
            add(bells, at + int(RATE * k * rng.uniform(0.3, 0.8)), sum(a * np.sin(2 * np.pi * f0 * m * t) * np.exp(-t * d) for m, a, d in ((1, 1, 1.8), (2.76, 0.4, 3.5), (5.4, 0.15, 7))) * rng.uniform(0.25, 0.6))
    return water + 0.8 * bells


def works(rng):  # a big slow engine behind a wall, and steam let go
    out = 0.55 * gusts(rng, 70, 300, 10, 0.2) + hum([(49, 0.3), (98, 0.18), (147, 0.08)])
    beats = 32   # the stroke fits the file
    for k in range(beats):
        at = int(k * N / beats)
        t = tone(int(RATE * 0.4))
        add(out, at, np.sin(2 * np.pi * (52 * t + 2.2 * (1 - np.exp(-t * 30)))) * np.exp(-t * 11) * 2.6)
        t = tone(int(RATE * 0.05))
        add(out, at + int(N / beats * 0.5), np.sin(2 * np.pi * 1750 * t) * np.exp(-t * 110) * 0.5)
        if k % 4 == 3:
            t = tone(int(RATE * 0.8))
            puff = np.diff(rng.standard_normal(len(t) + 1)) * np.exp(-t * 5) * np.minimum(1, t * 40)
            add(out, at + int(N / beats * 0.6), puff * 0.35)
    return out


def cave(rng):   # drops falling into the dark
    drops = np.zeros(N)
    for _ in range(int(SECONDS * 0.8)):
        t = tone(int(RATE * 0.09))
        f0 = rng.uniform(700, 1700)
        add(drops, int(rng.uniform(0, N)), np.sin(2 * np.pi * (f0 * t + f0 * 1.6 * t * t)) * np.exp(-t * 45) * rng.uniform(0.2, 1))
    return 0.45 * gusts(rng, 70, 240, 12, 0.35) + 1.6 * drops + 5.0 * far(rng, drops, 3.2)


def heights(rng):  # open air on a high place, and something very old under it
    chord = hum([(73.4, 0.5), (73.6, 0.4), (110.0, 0.35), (110.2, 0.3), (146.8, 0.2), (220.1, 0.08)]) * drift(rng, 13, 0.35)
    return 0.8 * gusts(rng, 200, 800, 10, 0.45) + 0.6 * chord


def house(rng):  # an empty room: a clock, and the wind outside
    ticks = np.zeros(N)
    for k in range(SECONDS):
        t = tone(int(RATE * 0.03))
        f0 = 1900 if k % 2 else 1500
        add(ticks, k * RATE, (np.sin(2 * np.pi * f0 * t) + 0.5 * np.sin(2 * np.pi * f0 * 2.4 * t)) * np.exp(-t * 190))
    return 0.7 * gusts(rng, 110, 480, 9, 0.6) + 0.8 * ticks + 1.3 * far(rng, ticks, 0.9)


def front(rng):  # a front far away
    guns = np.zeros(N)
    for _ in range(int(SECONDS * 0.45)):
        t = tone(int(RATE * rng.uniform(0.8, 1.8)))
        boom = np.cumsum(rng.standard_normal(len(t)))
        boom = (boom - np.linspace(boom[0], boom[-1], len(t))) * np.exp(-t * 4) * np.minimum(1, t * 60)
        add(guns, int(rng.uniform(0, N)), boom / np.max(np.abs(boom)) * rng.uniform(0.2, 1))
    return 0.55 * gusts(rng, 150, 520, 9, 0.4) + 1.2 * guns + 3.0 * far(rng, guns, 2.8, 350)


def embers(rng):  # wind through what is left, still burning somewhere
    out = gusts(rng, 100, 420, 8, 0.55)
    for _ in range(SECONDS * 5):
        n = int(RATE * rng.uniform(0.001, 0.004))
        add(out, int(rng.uniform(0, N)), rng.standard_normal(n) * np.exp(-np.arange(n) / (n / 4)) * rng.uniform(0.2, 1.3))
    return out


def ship(rng):   # the inside of a ship: engines far below, air from a vent
    air = shaped(rng, lambda f: f ** -0.3 / (1 + (f / 1800) ** 2) * (f > 200))
    return hum([(55, 0.8), (55.1, 0.25), (82.5, 0.3), (110.1, 0.35), (165.2, 0.12), (220.3, 0.06)]) + 0.35 * air / np.std(air) * drift(rng, 13, 0.2)


def track(rng):  # an evening beside a race track: engines come, pass and go
    out = 0.5 * gusts(rng, 160, 600, 9, 0.4)
    for k in range(SECONDS // 6):
        t = tone(int(RATE * 7))
        x = (t - 3.5) * 2.2                         # where it is, 0 beside you
        near, f0 = 1 / (1 + x * x), rng.uniform(85, 130)
        phase = 2 * np.pi * np.cumsum(f0 * (1 - 0.13 * x / np.sqrt(1 + x * x))) / RATE
        engine = sum(np.sin(phase * m + m) / m for m in (1, 2, 3, 4, 6)) + 0.25 * rng.standard_normal(len(t))
        add(out, int((k * 6 + rng.uniform(0, 3)) * RATE), engine * near * np.sin(np.pi * t / t[-1]) * rng.uniform(0.5, 1.1))
    return out


def arcade(rng):  # an arcade in the next room, long ago
    notes, scale = np.zeros(N), [261.6, 311.1, 349.2, 392.0, 466.2, 523.3, 622.3]
    for k in range(SECONDS // 2):
        at = int((k * 2 + rng.choice([0, 0.5, 1])) * RATE)
        for m in range(rng.integers(2, 6)):
            t, f0 = tone(int(RATE * 0.22)), rng.choice(scale)
            square = sum(np.sin(2 * np.pi * f0 * h * t) / h for h in (1, 3, 5))
            add(notes, at + int(RATE * 0.125 * m), square * np.exp(-t * 14) * np.minimum(1, t * 300) * rng.uniform(0.3, 0.8))
    return 0.35 * gusts(rng, 90, 400, 12, 0.2) + hum([(60, 0.12), (120, 0.08)]) + 0.35 * notes + 2.6 * far(rng, notes, 1.8, 1500)


def glass(rng):  # slow notes on glass, with a lot of room
    notes = np.zeros(N)
    for _ in range(SECONDS // 2):
        t, f0 = tone(int(RATE * 5)), rng.choice([220.0, 277.2, 329.6, 370.0, 440.0, 554.4, 659.3])
        add(notes, int(rng.uniform(0, N)), (np.sin(2 * np.pi * f0 * t) + 0.25 * np.sin(2 * np.pi * f0 * 2.01 * t)) * np.minimum(1, t * 3) * np.exp(-t * 1.1) * rng.uniform(0.4, 1))
    return 0.35 * gusts(rng, 150, 700, 11, 0.3) + 0.8 * notes + 2.0 * far(rng, notes, 3.0, 1800)


def drums(rng):  # big drums, a valley away
    beats = np.zeros(N)
    for k in range(SECONDS // 4):
        for at, force in ((0, 1.0), (0.75, 0.45), (1.0, 0.7), (2.0, 0.85)):
            if rng.uniform() < 0.85:
                t = tone(int(RATE * 0.9))
                skin = np.sin(2 * np.pi * (68 * t + 3.0 * (1 - np.exp(-t * 22)))) * np.exp(-t * 6)
                add(beats, int((k * 4 + at + rng.uniform(0, 0.02)) * RATE), skin * force * rng.uniform(0.8, 1))
    return 0.55 * gusts(rng, 170, 650, 9, 0.45) + 1.2 * beats + 2.8 * far(rng, beats, 2.4, 500)


def evening(rng):  # outside, late, in summer
    crickets, t = np.zeros(N), np.arange(N) / RATE
    for f0, rate, loud in ((4150, 13, 1.0), (4480, 16, 0.6), (3900, 11, 0.45)):
        pulse = np.clip(np.sin(2 * np.pi * rate * t), 0, 1) ** 2 * (np.sin(2 * np.pi * round(SECONDS * rng.uniform(0.35, 0.6)) / SECONDS * t) > -0.2)
        crickets += loud * np.sin(2 * np.pi * f0 * t) * np.convolve(pulse, np.ones(400) / 400, "same") * np.clip(drift(rng, 13, 0.5), 0.1, None)
    return gusts(rng, 140, 600, 10, 0.4) + 0.16 * crickets


PLACES = {"snow": snow, "sea": sea, "sand": sand, "forest": forest, "stream": stream, "works": works, "cave": cave,
          "heights": heights, "house": house, "front": front, "embers": embers, "ship": ship,
          "track": track, "arcade": arcade, "glass": glass, "drums": drums, "evening": evening}


def level(sig):
    """The places are all as loud as each other; what sticks out is rounded off, not cut."""
    sig = sig - np.mean(sig)
    return np.tanh(sig / np.std(sig) * 0.11 / 0.7) * 0.7


def write(sig, out, even=False):
    sig = level(sig) if even else sig / np.max(np.abs(sig)) * 0.7
    pcm = (sig * 32767).astype("<i2")
    with tempfile.TemporaryDirectory() as tmp:
        wav = Path(tmp) / "x.wav"
        with wave.open(str(wav), "wb") as w:  # mono: quiet background sound, and a small installer
            w.setnchannels(1)
            w.setsampwidth(2)
            w.setframerate(RATE)
            w.writeframes(pcm.tobytes())
        subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-i", str(wav), "-c:a", "libvorbis", "-q:a", "0", "-ar", "32000",
                        str(out)], check=True)


def main(folder, only=()):
    made = [("rain", rain, 7, False), ("fire", fire, 11, False), *((n, f, 20 + k, True) for k, (n, f) in enumerate(PLACES.items()))]
    for name, make, seed, even in made:
        if only and name not in only:
            continue
        write(make(np.random.default_rng(seed)), folder / f"{name}.ogg", even)
        print("wrote", folder / f"{name}.ogg")


if __name__ == "__main__":
    main(Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parent.parent / "cornerplay" / "sounds", sys.argv[2:])
