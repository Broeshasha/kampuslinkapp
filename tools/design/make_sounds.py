# Makes the game sounds (our own synthesized tones: no third-party files,
# no licence questions). Run from the repo folder:
#   python tools/design/make_sounds.py
# Output: assets/sounds/*.wav (mono, 22.05 kHz, 16-bit), total < 200 KB.
import math
import struct
import wave

RATE = 22050


def tone(freq, ms, vol=0.35, attack=8, decay=1.0):
    n = int(RATE * ms / 1000)
    out = []
    for i in range(n):
        t = i / RATE
        env = min(1.0, i / (RATE * attack / 1000)) * math.exp(-decay * 6 * i / n)
        # sine + a soft octave for a bell-like sound
        v = math.sin(2 * math.pi * freq * t) + 0.25 * math.sin(4 * math.pi * freq * t)
        out.append(vol * env * v / 1.25)
    return out


def silence(ms):
    return [0.0] * int(RATE * ms / 1000)


def write(name, samples):
    with wave.open(f'assets/sounds/{name}.wav', 'wb') as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(b''.join(
            struct.pack('<h', int(max(-1, min(1, s)) * 32767)) for s in samples))


# right: two quick rising notes (E6 -> A6)
write('right', tone(1318.5, 70) + tone(1760.0, 140))
# wrong: soft low falling pair (not harsh: no guilt)
write('wrong', tone(330.0, 110, vol=0.28, decay=0.6) + tone(262.0, 160, vol=0.25, decay=0.8))
# combo: quick arpeggio C6 E6 G6 C7
write('combo', tone(1046.5, 60) + tone(1318.5, 60) + tone(1568.0, 60) + tone(2093.0, 150))
# win: little fanfare C5 E5 G5 ... C6
write('win', tone(523.3, 120) + tone(659.3, 120) + tone(784.0, 120) + silence(40)
      + tone(1046.5, 380, decay=0.7))
print('ok')
