#!/usr/bin/env python3
"""1.3 太空台、萌宠台的背景音乐：全部用程序合成（不含任何外部素材），48 秒左右无缝循环。
用法: python3 tools/audio/make_theme_music.py space|pets [输出文件]
之后用 ffmpeg 加增益和限幅到约 -18 LUFS（见 make_music.sh 的注释和 loudness.py）。"""
import sys, wave, numpy as np

style = sys.argv[1]
SR = 32000
BPM = 120 if style == 'space' else 104
beat = 60 / BPM
bars = 24 if style == 'space' else 20
N = int(round(bars * 4 * beat * SR))
out = np.zeros(N)
rng = np.random.default_rng(20261215 + (1 if style == 'space' else 2))

def add(sig, t):
    i = int(t * SR) % N; n = len(sig); end = i + n
    if end <= N: out[i:end] += sig
    else: out[i:] += sig[:N - i]; out[:end - N] += sig[N - i:]

def env(n, a=0.003, d=8.0):
    t = np.arange(n) / SR; e = np.exp(-d * t)
    k = max(1, int(a * SR)); e[:k] *= np.linspace(0, 1, k); return e

def hz(m): return 440 * 2 ** ((m - 69) / 12)

def kick(v=0.9):
    n = int(0.3 * SR); t = np.arange(n) / SR
    fr = 48 + 120*np.exp(-35*t); return v*np.sin(2*np.pi*np.cumsum(fr)/SR)*env(n, 0.001, 11)
def hat(v=0.08):
    n = int(0.05 * SR); s = np.diff(rng.standard_normal(n), prepend=0); return v*s*env(n, 0.001, 70)
def clap(v=0.25):
    n = int(0.2 * SR); s = rng.standard_normal(n)
    e = env(n, 0.001, 22); e[:int(0.012*SR)] *= 1.5; return v*s*e*0.6
def saw(f, n):
    t = np.arange(n) / SR; ph = (f*t) % 1; return 2*ph - 1
def lowpass(x, a):
    y = np.zeros_like(x); acc = 0.0
    for i, v in enumerate(x): acc += a*(v-acc); y[i] = acc
    return y
def arp(f, dur, v=0.16):
    n = int(dur*SR); s = 0.5*saw(f, n) + 0.5*saw(f*1.005, n)
    return v*lowpass(s, 0.25)*env(n, 0.002, 9)
def pad(f, dur, v=0.07):
    n = int(dur*SR); t = np.arange(n)/SR
    s = sum(np.sin(2*np.pi*f*k*t*(1+0.002*j))/k for k, j in ((1,0),(2,1),(3,-1)))
    a = np.minimum(1, t/0.6)*np.minimum(1, (dur-t)/0.6); return v*s*np.clip(a,0,1)
def bass(f, dur, v=0.3):
    n = int(dur*SR); t = np.arange(n)/SR
    return v*(np.sin(2*np.pi*f*t)+0.25*np.sin(2*np.pi*2*f*t))*env(n, 0.005, 3)
def pluck(f, dur=0.5, v=0.25):   # 尤克里里一样的拨弦（Karplus-Strong）
    n = int(dur*SR); p = max(2, int(SR/f)); buf = rng.uniform(-1, 1, p); y = np.zeros(n)
    for i in range(n):
        y[i] = buf[i % p]; buf[i % p] = 0.5*(buf[i % p] + buf[(i+1) % p])*0.996
    return v*y
def whistle(f, dur, v=0.13):
    n = int(dur*SR); t = np.arange(n)/SR
    vib = 1 + 0.008*np.sin(2*np.pi*5.5*t)*np.minimum(1, t/0.2)
    s = np.sin(2*np.pi*np.cumsum(f*vib)/SR)
    a = np.minimum(1, t/0.03)*np.minimum(1, (dur-t)/0.08); return v*s*np.clip(a,0,1)

if style == 'space':
    roots = [45, 41, 43, 40]            # A F G E（小调，太空感）
    chords = [[57,60,64],[53,57,60],[55,59,62],[52,56,59]]
    for bar in range(bars):
        t0 = bar*4*beat; c = (bar//2) % 4
        if bar >= 2:
            for b in range(4): add(kick(), t0 + b*beat)
        for e in range(8): add(hat(0.06 if e % 2 == 0 else 0.1), t0 + e*beat/2)
        if bar % 2 == 0: add(pad(hz(chords[c][0]), 8*beat), t0); add(pad(hz(chords[c][1]), 8*beat), t0); add(pad(hz(chords[c][2]), 8*beat), t0)
        for e in range(8): add(bass(hz(roots[c]), beat/2*0.9, 0.26 if e % 2 else 0.32), t0 + e*beat/2)
        if bar >= 4:
            seq = chords[c] + [chords[c][1]+12]
            for e in range(16): add(arp(hz(seq[e % 4] + 12), beat/4*0.95), t0 + e*beat/4)
else:
    roots = [48, 53, 55, 48]            # C F G C（大调，轻快）
    chords = [[60,64,67],[60,65,69],[59,62,67],[60,64,67]]
    melody = [(72,1),(74,0.5),(76,0.5),(79,1),(76,1),(77,1),(76,0.5),(74,0.5),(72,2),None,(76,1),(79,1),(81,1),(79,0.5),(77,0.5),(76,2),(74,1),(72,1)]
    for bar in range(bars):
        t0 = bar*4*beat; c = bar % 4
        for b in (0, 2): add(kick(0.6), t0 + b*beat)
        if bar >= 1:
            for b in (1, 3): add(clap(), t0 + b*beat)
        for e in range(8): add(hat(0.05), t0 + e*beat/2)
        add(bass(hz(roots[c]), beat*0.9), t0); add(bass(hz(roots[c]+7), beat*0.9, 0.22), t0 + 2*beat)
        for e, pos in enumerate([0, 0.5, 1, 1.5, 2, 2.5, 3, 3.5]):
            add(pluck(hz(chords[c][e % 3]), 0.45, 0.2 if e % 2 else 0.26), t0 + pos*beat)
        if bar in (4, 12):
            t = t0
            for note in melody:
                if note is None: t += beat; continue
                m, l = note; add(whistle(hz(m), l*beat*0.92), t); t += l*beat

rev = np.zeros(N)
for d, g in [(0.029, 0.25), (0.047, 0.2), (0.083, 0.16), (0.131, 0.1), (0.21, 0.06)]:
    rev += g*np.roll(out, int(d*SR))
mix = out + rev
mix /= np.max(np.abs(mix))*1.05
pcm = (np.clip(mix, -1, 1)*32767).astype('<i2')
path = sys.argv[2] if len(sys.argv) > 2 else f'ios/CoinBounce/Audio/bgm_{style}.wav'
with wave.open(path, 'wb') as w:
    w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR); w.writeframes(pcm.tobytes())
print(path, round(N/SR, 1), 's')
