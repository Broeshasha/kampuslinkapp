#!/usr/bin/env python3
"""Fhemt's own music and effects for the social videos. EVERY sound here is computed by this file (numpy): no sample, no
download, no recording, no voice, no AI model. The tunes are our own simple note patterns. Fhemt owns them; no licence needed.

  python tools/marketing/sound/make_music.py      -> music_*.m4a (loops) and fx_*.m4a in this folder (needs numpy + ffmpeg)

The .m4a files are in git, so the daily job never runs this file. Run it again only to change the sound.
"""
import subprocess
import sys
import tempfile
import wave
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
SR = 48000
RNG = np.random.default_rng(7)


def hz(midi):
    return 440 * 2 ** ((midi - 69) / 12)


def shape(n, attack, decay):
    t = np.arange(n) / SR
    out = np.minimum(1, t / attack) * np.exp(-t / decay)
    k = min(n, int(SR * .01))
    out[-k:] *= np.linspace(1, 0, k)
    return out


def bell(f, dur, partials, decay, attack=.004):
    n = int(SR * dur)
    t = np.arange(n) / SR
    return sum(g * np.sin(2 * np.pi * f * k * t) * np.exp(-t * k * .8) for k, g in partials) * shape(n, attack, decay)


def marimba(m, dur):
    return bell(hz(m), .7, ((1, 1), (3.93, .22), (9.2, .05)), .16)


def epiano(m, dur):
    return bell(hz(m), dur * 1.15, ((1, 1), (2, .28), (3, .1), (7, .02)), .7, .008) * .7


def pluck(m, dur):
    """Plucked string (Karplus-Strong)."""
    p = int(SR / hz(m))
    n = int(SR * min(1.2, dur + .5))
    buf = RNG.uniform(-1, 1, p)
    buf = (buf + np.roll(buf, 1) + np.roll(buf, 2)) / 3
    rows = [buf]
    for _ in range(n // p):
        buf = .994 * .5 * (buf + np.roll(buf, 1))
        rows.append(buf)
    return np.concatenate(rows)[:n] * shape(n, .002, .45) * 1.5


def bass(m, dur):
    n = int(SR * dur * .9)
    t = np.arange(n) / SR
    return (np.sin(2 * np.pi * hz(m) * t) + .35 * np.sin(4 * np.pi * hz(m) * t)) * shape(n, .008, .5)


def kick():
    n = int(SR * .28)
    f = 45 + 85 * np.exp(-np.arange(n) / SR * 32)
    return np.sin(2 * np.pi * np.cumsum(f) / SR) * shape(n, .002, .09) * 1.2


def noise(dur, decay, bright):
    n = int(SR * dur)
    x = RNG.standard_normal(n)
    if bright:
        x = np.diff(np.concatenate([[0], x])) * .6
    return x * shape(n, .001, decay)


def tak():
    return noise(.12, .018, True) * .6 + bell(420, .12, ((1, 1), (1.6, .5)), .035) * .8


def put(buf, at, x, gain, pan=.5):
    """Adds a sound; the end of the loop goes on at its start, so the loop has no gap."""
    i = (int(at * SR) + np.arange(len(x))) % buf.shape[0]
    np.add.at(buf[:, 0], i, x * gain * np.sqrt(1 - pan))
    np.add.at(buf[:, 1], i, x * gain * np.sqrt(pan))


def song(bpm, chords, lead, tune, scale, drums, swing=0.0, bars=16):
    """chords: (bass note, chord notes) per bar. tune: 2 phrases of 16 half-beats, steps of `scale` (None = rest)."""
    beat = 60 / bpm
    buf = np.zeros((int(SR * beat * 4 * bars), 2))
    for b in range(bars):
        root, notes = chords[b % len(chords)]
        t0 = b * 4 * beat
        for k in (0, 1.5, 2) if b % 2 else (0, 2, 3):
            put(buf, t0 + k * beat, bass(root, beat), .34)
        for k in (.5, 1.5, 2.5, 3.5):
            for j, m in enumerate(notes):
                put(buf, t0 + (k + swing / 2) * beat, epiano(m, beat * .6), .10, .3 + .2 * j)
        phrase = tune[(b // 2) % len(tune)]
        if b % 8 != 7:  # one bar of air
            for s in range(8):
                step = phrase[(b % 2) * 8 + s]
                if step is not None:
                    o, d = divmod(step, len(scale))
                    put(buf, t0 + (s / 2 + (swing / 2 if s % 2 else 0)) * beat, lead(scale[d] + 12 * o, beat / 2),
                        .36 * float(RNG.uniform(.85, 1)), .42 if s % 2 else .58)
        for s, c in enumerate(drums):
            at = t0 + (s / 4 + (swing / 4 if s % 2 else 0)) * beat
            if c == 'k':
                put(buf, at, kick(), .5)
            elif c == 't':
                put(buf, at, tak(), .3, .55)
            elif c == 'h':
                put(buf, at, noise(.05, .012, True), .10, .7)
    return np.tanh(buf / np.max(np.abs(buf)) * 1.5) * .8


C, G, Am, F = (36, (60, 64, 67)), (43, (59, 62, 67)), (45, (60, 64, 69)), (41, (60, 65, 69))
Dm, Em, Bb, Gm = (38, (62, 65, 69)), (40, (59, 64, 67)), (46, (62, 65, 70)), (43, (62, 67, 70))
Eb, A7 = (39, (63, 67, 70)), (45, (61, 64, 69))
N = None
MUSIC = {
    'music_1_sunny': lambda: song(116, [C, G, Am, F], marimba, [
        [4, N, 5, 7, N, 5, 4, N, 6, N, 5, 4, N, 2, 1, N], [2, N, 4, 5, N, 4, 2, N, 1, 2, 4, N, 2, N, 0, N]],
        [60, 62, 64, 67, 69], 'k.h.t.h.k.k.t.hh'),
    'music_2_sneaky': lambda: song(120, [Am, Dm, Am, Em], pluck, [
        [0, N, 2, N, 4, 3, 2, N, 3, N, 1, N, 5, 4, 3, N], [4, 5, 4, N, 2, N, 0, N, 1, N, 2, 1, 0, N, N, N]],
        [57, 59, 60, 62, 64, 67], 'k...t...k.k.t...', swing=.16),
    'music_3_calm': lambda: song(112, [F, Am, Dm, C], epiano, [
        [2, N, N, 4, N, 5, N, N, 4, N, N, 2, N, 1, N, N], [3, N, 4, N, 5, N, 7, N, 5, N, 4, N, 2, N, N, N]],
        [65, 67, 69, 72, 74], 'k.h...h.k.hkt.h.', swing=.2),
    'music_4_evening': lambda: song(112, [Dm, Dm, Eb, Dm, Gm, Dm, A7, Dm], pluck, [
        [0, N, 1, 2, 3, N, 2, 1, 2, N, 1, N, 0, N, N, N], [4, N, 5, 4, 3, N, 4, N, 3, 2, 1, 2, 0, N, N, N]],
        [62, 63, 66, 67, 69, 70, 72], 'k..t..k.k...t.h.'),
    'music_5_go': lambda: song(126, [G, Em, C, (38, (62, 66, 69))], marimba, [
        [0, 2, 3, N, 4, N, 3, 2, 3, N, 5, N, 4, 3, 2, N], [5, N, 4, 3, N, 2, 3, N, 1, N, 2, N, 0, N, 0, N]],
        [67, 69, 71, 74, 76], 'k.hhtkh.k.hht.hh', bars=18),
}


# ---------------------------------------------------------------- effects for the silent cartoons (same picture times)
def ding():
    """The Fhemt "Ding": two bright bell notes (B5, then E6)."""
    p = ((1, 1), (2, .45), (2.76, .25), (5.4, .1))
    out = np.zeros(int(SR * 1.5))
    for at, f, g in ((0, 987.77, .6), (.11, 1318.5, .8)):
        x = bell(f, 1.3, p, .5) * g
        out[int(at * SR):int(at * SR) + len(x)] += x
    return out


def pop():
    n = int(SR * .12)
    f = 320 + 700 * np.arange(n) / n
    return np.sin(2 * np.pi * np.cumsum(f) / SR) * shape(n, .003, .04) * 1.2


def whoosh():
    n = int(SR * .45)
    x = np.convolve(RNG.standard_normal(n), np.ones(9) / 9, 'same') * 2
    return x * np.sin(np.pi * np.arange(n) / n) ** 2 * .7


def tick():
    return bell(2100, .06, ((1, 1), (2.3, .4)), .014) * .8


def oops():
    out = np.zeros(int(SR * .5))
    for at, m in ((0, 55), (.18, 50)):
        x = bell(hz(m), .28, ((1, 1), (2, .5), (3, .4), (5, .2)), .14)
        out[int(at * SR):int(at * SR) + len(x)] += x
    return out


def right():
    out = np.zeros(int(SR * .4))
    for at, m in ((0, 84), (.09, 88)):
        x = bell(hz(m), .28, ((1, 1), (2, .2)), .12)
        out[int(at * SR):int(at * SR) + len(x)] += x
    return out


# times = the picture's own times (fhemt-video-factory marketing_v2/render_v3.py, templates A, B, C)
FX = {
    'fx_FH-A': (11.4, [(.05, pop, .5), (4.05, whoosh, .8), (4.25, pop, .8), (6.75, whoosh, .8), (8.7, ding, 1), (9.65, pop, .5)]),
    'fx_FH-B': (12.7, [(.3, pop, .8), (1.2, tick, .7), (2.2, tick, .7), (3.2, tick, .8), (4.2, oops, .8), (5.7, right, .9),
                       (9.0, ding, 1), (9.9, pop, .5)]),
    'fx_FH-C': (9.7, [(.2, whoosh, .8), (.4, pop, .8), (.65, pop, .6), (6.0, ding, 1), (6.95, pop, .5)]),
}


def effects(dur, cues):
    buf = np.zeros((int(SR * (dur + .1)), 2))
    for at, fn, g in cues:
        x = fn()
        a = int(at * SR)
        x = x[:len(buf) - a] * g * .5
        buf[a:a + len(x)] += x[:, None]
    return buf / max(1, np.max(np.abs(buf)) / .8)


def save(name, buf, ffmpeg):
    with tempfile.TemporaryDirectory() as t:
        w = Path(t) / 'x.wav'
        with wave.open(str(w), 'wb') as f:
            f.setnchannels(2)
            f.setsampwidth(2)
            f.setframerate(SR)
            f.writeframes((np.clip(buf, -1, 1) * 32767).astype('<i2').tobytes())
        subprocess.run([ffmpeg, '-v', 'error', '-y', '-i', str(w), '-c:a', 'aac', '-b:a', '128k', '-map_metadata', '-1',
                        '-metadata', 'artist=Fhemt', str(HERE / f'{name}.m4a')], check=True)


if __name__ == '__main__':
    import video_sound
    ff = video_sound.find_ffmpeg()
    for n, fn in MUSIC.items():
        b = fn()
        save(n, b, ff)
        print(n, f'{len(b) / SR:.1f} s')
    for n, (d, c) in FX.items():
        save(n, effects(d, c), ff)
        print(n, d, 's')
