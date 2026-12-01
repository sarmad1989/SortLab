"""Generates Sort Lab's sound effects by pure synthesis (no third-party audio, nothing to license).

Usage:  python tools/make_sounds.py   ->  app/assets/sounds/*.wav  (mono, 22.05 kHz, 16-bit)
"""
import math
import pathlib
import random
import struct
import wave

RATE = 22050
OUT = pathlib.Path(__file__).resolve().parent.parent / "app" / "assets" / "sounds"


def tone(freq, dur, vol=0.5, attack=0.004, decay=8.0, harmonics=(1.0, 0.3, 0.1), glide=0.0):
    """Bell/pluck-like tone; `glide` bends the pitch by that fraction over the note."""
    n = int(RATE * dur)
    out, phase = [], [0.0] * len(harmonics)
    for i in range(n):
        t = i / RATE
        f = freq * (1 + glide * i / n)
        env = min(1.0, t / attack) * math.exp(-decay * t)
        s = 0.0
        for k, a in enumerate(harmonics):
            phase[k] += 2 * math.pi * f * (k + 1) / RATE
            s += a * math.sin(phase[k])
        out.append(vol * env * s / sum(harmonics))
    return out


def noise(dur, vol=0.2, decay=40.0, seed=1):
    rnd = random.Random(seed)
    n = int(RATE * dur)
    return [vol * (rnd.random() * 2 - 1) * math.exp(-decay * i / RATE) for i in range(n)]


def mix(*tracks):
    n = max(len(t) for t in tracks)
    return [sum(t[i] for t in tracks if i < len(t)) for i in range(n)]


def seq(*parts, gap=0.0):
    out = []
    for p in parts:
        out += p + [0.0] * int(RATE * gap)
    return out


def save(name, samples):
    OUT.mkdir(parents=True, exist_ok=True)
    peak = max(1e-9, max(abs(s) for s in samples))
    scale = min(1.0, 0.9 / peak)
    with wave.open(str(OUT / f"{name}.wav"), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(b"".join(struct.pack("<h", int(max(-1, min(1, s * scale)) * 32767)) for s in samples))
    print(f"{name}.wav  {len(samples) / RATE * 1000:.0f} ms")


def main():
    # Pick up: short bright upward blip.
    save("pick", tone(660, 0.09, vol=0.35, decay=22, glide=0.45, harmonics=(1.0, 0.15)))
    # Drop: glassy "tink" + soft body, like a marble landing in a tube.
    save("drop", mix(tone(1240, 0.16, vol=0.28, decay=26, harmonics=(1.0, 0.4, 0.2)),
                     tone(320, 0.12, vol=0.30, decay=30, glide=-0.3, harmonics=(1.0,)),
                     noise(0.03, vol=0.06, decay=120)))
    # Invalid: two soft low thuds.
    save("invalid", seq(tone(150, 0.08, vol=0.45, decay=30, harmonics=(1.0, 0.5)),
                        tone(120, 0.10, vol=0.45, decay=28, harmonics=(1.0, 0.5)), gap=0.03))
    # Tube complete: sparkly rising arpeggio.
    save("complete", seq(*[tone(f, 0.11, vol=0.32, decay=14, harmonics=(1.0, 0.5, 0.25)) for f in (1047, 1319, 1568, 2093)]))
    # Level solved: fanfare chord + shimmer.
    fan = seq(tone(523, 0.12, vol=0.35, decay=10), tone(659, 0.12, vol=0.35, decay=10), tone(784, 0.12, vol=0.35, decay=10))
    chord = mix(tone(1047, 0.9, vol=0.3, decay=3.5), tone(1319, 0.9, vol=0.25, decay=3.5), tone(1568, 0.9, vol=0.22, decay=3.5),
                tone(2093, 0.9, vol=0.12, decay=4.5))
    save("win", fan + chord)
    # Battle countdown tick and GO.
    save("tick", tone(880, 0.08, vol=0.35, decay=30, harmonics=(1.0, 0.2)))
    save("go", mix(tone(1320, 0.35, vol=0.35, decay=7, harmonics=(1.0, 0.4, 0.2)), tone(660, 0.35, vol=0.25, decay=7)))
    # Lost / time up: gentle descending pair.
    save("lose", seq(tone(523, 0.16, vol=0.3, decay=9), tone(392, 0.32, vol=0.3, decay=6)))


if __name__ == "__main__":
    main()
