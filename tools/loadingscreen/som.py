# Som da intro da loading screen (gerado aqui, sem ficheiros de terceiros).
# Sincronizado com a intro de 3 s do cena.py (30 fps):
#   0.13 s  o C entra       -> pancada grave e suave
#   1.00 s  lâmina acende   -> "ting" metálico curto
#   1.13 s  texto sai do C  -> whoosh que vai da esquerda para a direita
#   2.45 s  logo assenta    -> impacto grave baixinho
# Uso: blender -b --factory-startup -P tools/loadingscreen/som.py -- <saida.wav>
#  (ou qualquer python com numpy: python som.py <saida.wav>)
import sys, wave
import numpy as np

argv = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else sys.argv[1:]
OUT = argv[0] if argv else 'intro.wav'
SR = 44100
DUR = 4.0
n = int(SR * DUR)
t = np.arange(n) / SR
L = np.zeros(n); R = np.zeros(n)
rng = np.random.default_rng(7)

def at(t0):
    return np.clip(t - t0, 0, None), (t >= t0)

def thump(t0, f0=70, f1=38, dec=0.45, amp=0.6):
    tt, on = at(t0)
    freq = f1 + (f0 - f1) * np.exp(-tt * 9)
    phase = 2 * np.pi * np.cumsum(freq) / SR
    env = on * (1 - np.exp(-tt * 400)) * np.exp(-tt / dec)
    return amp * env * np.sin(phase)

def ting(t0, amp=0.18):
    tt, on = at(t0)
    s = np.zeros(n)
    for f, a, d in ((1568, 1.0, 0.55), (2349, 0.6, 0.4), (3136, 0.35, 0.25), (1574, 0.5, 0.6)):
        s += a * np.sin(2 * np.pi * f * tt) * np.exp(-tt / d)
    return amp * on * (1 - np.exp(-tt * 2000)) * s

def whoosh(t0, length=1.25, amp=1.1):
    tt, on = at(t0)
    x = tt / length
    env = on * np.where(x < 0.22, (x / 0.22) ** 2, np.exp(-(x - 0.22) * 4.2))
    noise = rng.standard_normal(n)
    # passa-banda simples (dois polos) com o centro a varrer 350 Hz -> 2.6 kHz -> 900 Hz
    fc = 350 + 2250 * np.sin(np.pi * np.clip(x, 0, 1) * 0.8)
    out = np.zeros(n)
    y1 = y2 = 0.0
    i0 = int(t0 * SR); i1 = min(n, int((t0 + length * 1.6) * SR))
    for i in range(i0, i1):
        w = 2 * np.pi * fc[i] / SR
        r = 0.985
        y = noise[i] * (1 - r) * 2 + 2 * r * np.cos(w) * y1 - r * r * y2
        out[i] = y; y2 = y1; y1 = y
    out /= max(1e-9, np.abs(out).max())
    pan = np.clip(x, 0, 1)  # esquerda -> direita, como o texto
    s = amp * env * out
    return s * np.cos(pan * np.pi / 2 * 0.8 + 0.1), s * np.sin(pan * np.pi / 2 * 0.8 + 0.1 + 0.3)

a = thump(0.13); L += a; R += a
b = ting(1.0); L += b * 0.9; R += b * 1.1
wl, wr = whoosh(1.10); L += wl; R += wr
c = thump(2.45, f0=60, f1=34, dec=0.7, amp=0.35); L += c; R += c

# fade-out final e normalização a -3 dBFS
fade = np.clip((DUR - t) / 0.6, 0, 1)
L *= fade; R *= fade
peak = max(np.abs(L).max(), np.abs(R).max())
g = 0.7 / peak
data = (np.stack([L, R], axis=1) * g * 32767).astype('<i2')
with wave.open(OUT, 'wb') as wv:
    wv.setnchannels(2); wv.setsampwidth(2); wv.setframerate(SR)
    wv.writeframes(data.tobytes())
print('WAV', OUT, len(data) / SR, 's')
