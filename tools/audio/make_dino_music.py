#!/usr/bin/env python3
"""1.3 恐龙弹珠台背景音乐：丛林鼓点 + 木琴 + 低音的 48 秒无缝循环，全部用程序合成（不含任何外部素材）。
输出 32 kHz 单声道 16 位 WAV，响度约 -18 LUFS（和大厅音乐一致）。
用法: python3 tools/audio/make_dino_music.py [输出文件]"""
import sys, wave, numpy as np

SR = 32000
BPM = 112
beat = 60 / BPM
bars = 22                     # 22 小节 × 4 拍 ≈ 47 秒
N = int(round(bars * 4 * beat * SR))
out = np.zeros(N)
rng = np.random.default_rng(20261215)

def add(sig, t):
    i = int(t * SR) % N
    n = len(sig)
    end = i + n
    if end <= N:
        out[i:end] += sig
    else:                     # 跨过结尾的部分绕回开头，保证无缝
        out[i:] += sig[:N - i]
        out[:end - N] += sig[N - i:]

def env(n, a=0.003, d=8.0):
    t = np.arange(n) / SR
    e = np.exp(-d * t)
    k = max(1, int(a * SR)); e[:k] *= np.linspace(0, 1, k)
    return e

def marimba(f, dur=0.5, v=0.3):
    n = int(dur * SR); t = np.arange(n) / SR
    s = np.sin(2*np.pi*f*t) + 0.35*np.sin(2*np.pi*f*4*t)*np.exp(-30*t) + 0.12*np.sin(2*np.pi*f*10*t)*np.exp(-60*t)
    return v * s * env(n, 0.002, 7)

def tom(f, v=0.6):
    n = int(0.45 * SR); t = np.arange(n) / SR
    fr = f * (1 + 0.6*np.exp(-25*t))
    ph = 2*np.pi*np.cumsum(fr)/SR
    return v * np.sin(ph) * env(n, 0.001, 9)

def kick(v=0.9):
    n = int(0.35 * SR); t = np.arange(n) / SR
    fr = 50 + 110*np.exp(-30*t)
    return v * np.sin(2*np.pi*np.cumsum(fr)/SR) * env(n, 0.001, 10)

def shaker(v=0.12):
    n = int(0.08 * SR)
    s = rng.standard_normal(n)
    s = np.diff(s, prepend=0)          # 高通，沙沙声
    return v * s * env(n, 0.004, 45)

def bass(f, dur, v=0.35):
    n = int(dur * SR); t = np.arange(n) / SR
    s = np.sin(2*np.pi*f*t) + 0.3*np.sin(2*np.pi*2*f*t)
    return v * s * env(n, 0.01, 2.2)

def flute(f, dur, v=0.12):
    n = int(dur * SR); t = np.arange(n) / SR
    vib = 1 + 0.006*np.sin(2*np.pi*5.2*t)
    s = np.sin(2*np.pi*np.cumsum(f*vib)/SR) + 0.2*np.sin(2*np.pi*np.cumsum(2*f*vib)/SR)
    a = np.minimum(1, t/0.08) * np.minimum(1, (dur - t)/0.15)
    return v * s * np.clip(a, 0, 1) + 0.015*v*rng.standard_normal(n)*np.clip(a,0,1)

# D 小调五声音阶（冒险丛林味）
def hz(m): return 440 * 2 ** ((m - 69) / 12)
D, F, G, A, C = 62, 65, 67, 69, 72
prog = [D, D, C - 12 + 12, A - 12]   # 每 4 小节一轮的低音根音：D D C A
bass_roots = [38, 38, 36, 45 - 12]
riff = [D, F, G, A, G, F, D, C - 12, D, F, A, C, A, G, F, G]   # 16 个八分音符
melody = [(A+12, 1), (G+12, 0.5), (F+12, 0.5), (D+12, 2), (C+12, 1), (D+12, 1), (F+12, 1.5), (G+12, 0.5), (A+12, 2), None, (C+24, 1), (A+12, 1), (G+12, 2)]

for bar in range(bars):
    t0 = bar * 4 * beat
    intro = bar < 2
    # 鼓：底鼓 1、3 拍；中低两个通鼓做丛林节奏
    for b in (0, 2):
        add(kick(), t0 + b*beat)
    if not intro:
        for k, (pos, f) in enumerate([(0.75, 150), (1.5, 110), (1.75, 110), (2.75, 150), (3.25, 110), (3.5, 150)]):
            add(tom(f, 0.4 + 0.1*(k % 2)), t0 + pos*beat)
    for e in range(8):
        add(shaker(0.1 if e % 2 else 0.16), t0 + e*beat/2)
    # 低音
    root = bass_roots[(bar // 1) % 4]
    add(bass(hz(root), beat*1.6), t0)
    add(bass(hz(root), beat*1.2, 0.25), t0 + 2.5*beat)
    # 木琴 riff（第 2 小节起）
    if bar >= 2:
        shift = [0, 0, -2, -5][bar % 4]
        for e in range(8):
            m = riff[(bar % 2)*8 + e] + shift
            add(marimba(hz(m), 0.45, 0.22 if e % 2 else 0.3), t0 + e*beat/2)
    # 竹笛旋律：第 6–13 和 14–21 小节各一遍
    if bar in (6, 14):
        t = t0
        for note in melody:
            if note is None: t += beat; continue
            m, l = note
            add(flute(hz(m), l*beat*0.95), t)
            t += l*beat

# 轻微混响（简单多抽头，绕回保证无缝）
rev = np.zeros(N)
for d, g in [(0.031, 0.25), (0.053, 0.2), (0.089, 0.15), (0.137, 0.1)]:
    rev += g * np.roll(out, int(d*SR))
mix = out + rev
mix /= np.max(np.abs(mix)) * 1.05
# 按 RMS 粗调到约 -18 LUFS（之后 loudness.py 校验）
rms = np.sqrt(np.mean(mix**2)); target = 10 ** (-19.5 / 20)
mix *= min(target / rms, 0.95 / np.max(np.abs(mix)))
pcm = (np.clip(mix, -1, 1) * 32767).astype('<i2')
path = sys.argv[1] if len(sys.argv) > 1 else 'ios/CoinBounce/Audio/bgm_dino.wav'
with wave.open(path, 'wb') as w:
    w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR); w.writeframes(pcm.tobytes())
print(path, N / SR, 's')
