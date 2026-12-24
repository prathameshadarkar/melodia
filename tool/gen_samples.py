#!/usr/bin/env python3
"""Generate Melodia's instrument samples.

Three synthesized instruments, one file per semitone from C2 (MIDI 36) to
C7 (MIDI 96), written to assets/sounds/<instrument>/<Note><octave>.mp3.
Sharps are spelled with an "s" (Cs4.mp3) because "#" is a URI fragment and
breaks Flutter asset lookups.

    python3 tool/gen_samples.py            # generate everything
    python3 tool/gen_samples.py --verify   # decode the files and check them

The recipes here are mirrored by lib/core/music/synth.dart, which renders the
same instruments offline for WAV export. Change both together.

Needs numpy and an ffmpeg with libmp3lame on PATH.
"""
import argparse
import os
import subprocess
import sys
import wave

import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "sounds")
LOW, HIGH = 36, 96  # C2..C7
NAMES = ["C", "Cs", "D", "Ds", "E", "F", "Fs", "G", "Gs", "A", "As", "B"]


def note_name(m):
    return f"{NAMES[m % 12]}{m // 12 - 1}"


def freq(m):
    return 440.0 * 2.0 ** ((m - 69) / 12.0)


def lerp(m, xs, ys):
    return float(np.interp(m, xs, ys))


def fade_out(y, sr, seconds):
    n = min(len(y), int(seconds * sr))
    y[-n:] *= np.linspace(1.0, 0.0, n)
    return y


# --------------------------------------------------------------------------
# Piano: additive synthesis. Each partial is a damped sinusoid with a fast
# and a slow decay stage; partials are slightly inharmonic (stiff strings),
# shaped by the hammer position, and doubled as two detuned strings.
# --------------------------------------------------------------------------
PIANO_SR = 44100


def piano(m):
    sr = PIANO_SR
    f0 = freq(m)
    dur = lerp(m, [36, 60, 84, 96], [4.0, 3.2, 2.0, 1.5])
    t = np.arange(int(dur * sr)) / sr
    inharm = 0.0004 * 2.0 ** ((m - 60) / 12.0 * 1.3)
    tau0 = lerp(m, [36, 60, 84, 96], [2.6, 1.5, 0.7, 0.45])
    rolloff = lerp(m, [36, 60, 96], [1.05, 1.25, 1.6])
    cutoff = lerp(m, [36, 60, 96], [3200.0, 5200.0, 9000.0])
    detune = lerp(m, [36, 60, 96], [0.25, 0.7, 1.2])  # cents, each way
    y = np.zeros_like(t)
    for n in range(1, 49):
        # Stretched partials, scaled so the fundamental itself stays in tune.
        fn = n * f0 * np.sqrt((1.0 + inharm * n * n) / (1.0 + inharm))
        if fn > 0.42 * sr:
            break
        amp = abs(np.sin(np.pi * n * 0.117)) / n ** rolloff
        amp /= 1.0 + (fn / cutoff) ** 2
        tau = tau0 / (1.0 + 0.18 * (n - 1))
        env = 0.75 * np.exp(-t / tau) + 0.25 * np.exp(-t / (4.0 * tau))
        for cents in (-detune, detune):
            y += 0.5 * amp * env * np.sin(2 * np.pi * fn * 2.0 ** (cents / 1200.0) * t)
    y *= 1.0 - np.exp(-t / 0.0015)
    # Hammer thump: a short low-passed noise burst.
    rng = np.random.default_rng(m)
    noise = rng.standard_normal(len(t))
    a = np.exp(-2 * np.pi * 2500.0 / sr)
    lp = np.empty_like(noise)
    acc = 0.0
    burst = int(0.08 * sr)
    for i in range(burst):
        acc = (1 - a) * noise[i] + a * acc
        lp[i] = acc
    lp[burst:] = 0.0
    peak = np.max(np.abs(y))
    y += 0.03 * peak * lp * np.exp(-t / 0.012)
    gain = lerp(m, [36, 60, 96], [1.0, 0.9, 0.7])
    return fade_out(0.85 * gain * y / np.max(np.abs(y)), sr, 0.05), sr


# --------------------------------------------------------------------------
# Electric piano: two-operator FM (1:1) whose index decays, plus a short
# bell-like "tine" partial and a slow tremolo. Low notes get a higher index,
# so they have enough harmonics to be heard on a phone speaker.
# --------------------------------------------------------------------------
def smoothstep(x):
    x = min(1.0, max(0.0, x))
    return x * x * (3.0 - 2.0 * x)


def tine_weights(f0):
    """How much of each bell ratio to use at this pitch.

    The highest ratio that fits is cross-faded into lower ones as the pitch
    rises, so two neighbouring keys never differ abruptly in timbre.
    """
    weights = []
    left = 1.0
    for r in (14, 7, 4, 2):
        w = left if r == 2 else left * smoothstep((9000.0 - r * f0) / 3000.0)
        if w > 1e-6:
            weights.append((r, w))
        left -= w
        if left <= 1e-6:
            break
    return weights


def epiano(m):
    sr = PIANO_SR
    f0 = freq(m)
    dur = lerp(m, [36, 60, 96], [3.2, 2.8, 1.8])
    t = np.arange(int(dur * sr)) / sr
    tau = lerp(m, [36, 60, 96], [1.9, 1.4, 0.7])
    index0 = lerp(m, [36, 60, 96], [3.6, 2.0, 0.8])
    floor = lerp(m, [36, 60, 96], [0.4, 0.25, 0.25])
    index = index0 * np.exp(-t / 0.35) + floor
    body = np.sin(2 * np.pi * f0 * t + index * np.sin(2 * np.pi * f0 * t))
    tine = np.zeros_like(t)
    for ratio, weight in tine_weights(f0):
        tine += weight * np.sin(2 * np.pi * ratio * f0 * t)
    y = body * np.exp(-t / tau) + 0.18 * np.exp(-t / 0.12) * tine
    y *= 1.0 - np.exp(-t / 0.002)
    y *= 1.0 + 0.08 * np.sin(2 * np.pi * 4.8 * t)
    gain = lerp(m, [36, 60, 84, 96], [1.0, 0.72, 0.42, 0.42])
    return fade_out(0.85 * gain * y / np.max(np.abs(y)), sr, 0.05), sr


# --------------------------------------------------------------------------
# Synth pad: three detuned band-limited saws through a gentle low-pass, with
# a slow attack. Rendered at 22.05 kHz: nothing above ~5 kHz survives the
# filter, and it halves the memory the loaded samples need.
#
# The three voices start in phase, so every note begins the same way and then
# drifts into its slow beating. (With unrelated phases each note started at a
# random point of its beat cycle, and neighbouring keys differed by up to
# 5 dB.) Level is set by loudness over the first second, not by peak.
# --------------------------------------------------------------------------
PAD_SR = 22050
PAD_VOICES = ((-9.0, 0.8), (0.0, 1.0), (9.0, 0.8))  # (cents, gain)
PAD_LEVEL = 0.15  # RMS over 0.1..0.9 s, before the per-pitch gain


def pad(m):
    sr = PAD_SR
    f0 = freq(m)
    dur = 5.0
    t = np.arange(int(dur * sr)) / sr
    cutoff = lerp(m, [36, 60, 96], [1500.0, 1900.0, 3200.0])
    count = 0
    for n in range(1, 41):
        if n * f0 > 0.42 * sr or n * f0 > 3.0 * cutoff:
            break
        count = n
    y = np.zeros_like(t)
    for cents, vgain in PAD_VOICES:
        fv = f0 * 2.0 ** (cents / 1200.0)
        for n in range(1, count + 1):
            fn = n * fv
            amp = vgain / n / np.sqrt(1.0 + (fn / cutoff) ** 4)
            # Schroeder phases: a low peak for the loudness.
            phase = np.pi * n * (n - 1) / count
            y += amp * np.sin(2 * np.pi * fn * t + phase)
    y *= 1.0 - np.exp(-t / 0.06)
    y *= np.exp(-t / 7.0)
    y *= 1.0 + 0.05 * np.sin(2 * np.pi * 0.4 * t)
    rms = np.sqrt(np.mean(y[int(0.1 * sr):int(0.9 * sr)] ** 2))
    gain = lerp(m, [36, 48, 60, 84, 96], [1.5, 1.25, 1.0, 0.7, 0.55])
    y *= PAD_LEVEL * gain / rms
    peak = np.max(np.abs(y))
    if peak > 0.95:
        y *= 0.95 / peak
    return fade_out(y, sr, 0.6), sr


INSTRUMENTS = {"piano": piano, "epiano": epiano, "pad": pad}


def click(f, sr=44100):
    t = np.arange(int(0.05 * sr)) / sr
    y = np.sin(2 * np.pi * f * t) * np.exp(-t / 0.008)
    y *= 1.0 - np.exp(-t / 0.0003)
    return fade_out(0.8 * y, sr, 0.005), sr


def write_wav(path, y, sr):
    pcm = np.clip(np.round(y * 32767.0), -32768, 32767).astype("<i2")
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(sr)
        w.writeframes(pcm.tobytes())


def write_mp3(path, y, sr):
    pcm = np.clip(np.round(y * 32767.0), -32768, 32767).astype("<i2")
    subprocess.run(
        ["ffmpeg", "-hide_banner", "-loglevel", "error", "-y",
         "-f", "s16le", "-ar", str(sr), "-ac", "1", "-i", "pipe:0",
         "-codec:a", "libmp3lame", "-q:a", "4", path],
        input=pcm.tobytes(), check=True)


def decode(path):
    out = subprocess.run(
        ["ffmpeg", "-hide_banner", "-loglevel", "error", "-i", path,
         "-f", "s16le", "-ac", "1", "pipe:1"],
        check=True, capture_output=True).stdout
    probe = subprocess.run(
        ["ffprobe", "-v", "error", "-select_streams", "a:0",
         "-show_entries", "stream=sample_rate", "-of", "csv=p=0", path],
        check=True, capture_output=True, text=True).stdout.strip()
    return np.frombuffer(out, dtype="<i2").astype(np.float64) / 32768.0, int(probe)


def generate():
    total = 0
    for name, fn in INSTRUMENTS.items():
        folder = os.path.join(OUT, name)
        os.makedirs(folder, exist_ok=True)
        for m in range(LOW, HIGH + 1):
            y, sr = fn(m)
            path = os.path.join(folder, note_name(m) + ".mp3")
            write_mp3(path, y, sr)
            total += os.path.getsize(path)
        print(f"{name}: {HIGH - LOW + 1} files")
    ui = os.path.join(OUT, "ui")
    os.makedirs(ui, exist_ok=True)
    for fname, f in (("click_hi.wav", 1760.0), ("click_lo.wav", 1175.0)):
        y, sr = click(f)
        write_wav(os.path.join(ui, fname), y, sr)
        total += os.path.getsize(os.path.join(ui, fname))
    print(f"ui: 2 files\ntotal size: {total / 1e6:.2f} MB")


def verify():
    """Decode every file and check pitch, level, clipping and onset."""
    bad = 0
    for name in INSTRUMENTS:
        worst_cents, min_rms, max_peak, max_onset = 0.0, 9.0, 0.0, 0.0
        for m in range(LOW, HIGH + 1):
            path = os.path.join(OUT, name, note_name(m) + ".mp3")
            if not os.path.exists(path):
                print(f"MISSING {path}")
                bad += 1
                continue
            y, sr = decode(path)
            # Measured half a second in, once the attack has settled (the
            # electric piano's timbre is still changing quickly before that).
            seg = y[int(0.5 * sr):int(0.5 * sr) + 32768]
            spec = np.abs(np.fft.rfft(seg * np.hanning(len(seg)), n=1 << 18))
            hz = np.fft.rfftfreq(1 << 18, 1.0 / sr)
            f0 = freq(m)
            band = (hz > f0 * 0.75) & (hz < f0 * 1.33)
            peak_hz = hz[band][np.argmax(spec[band])]
            cents = 1200.0 * np.log2(peak_hz / f0)
            rms = float(np.sqrt(np.mean(y[: sr // 2] ** 2)))
            peak = float(np.max(np.abs(y)))
            above = np.nonzero(np.abs(y) > 0.02 * peak)[0]
            onset_ms = 1000.0 * above[0] / sr
            worst_cents = max(worst_cents, abs(cents))
            min_rms, max_peak = min(min_rms, rms), max(max_peak, peak)
            max_onset = max(max_onset, onset_ms)
            # The pad's three voices sit 9 cents apart by design, so its
            # spectral peak wanders as they beat; this only catches wrong notes.
            limit = 25.0 if name == "pad" else 4.0
            if abs(cents) > limit or rms < 0.02 or peak >= 0.999:
                print(f"BAD {name}/{note_name(m)}: {cents:+.1f} cents, rms {rms:.3f}, peak {peak:.3f}")
                bad += 1
        print(f"{name}: worst pitch error {worst_cents:.1f} cents, min RMS {min_rms:.3f}, "
              f"max peak {max_peak:.3f}, latest onset {max_onset:.1f} ms")
    print("FAILED" if bad else "all samples OK")
    return 1 if bad else 0


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--verify", action="store_true")
    args = ap.parse_args()
    if args.verify:
        sys.exit(verify())
    generate()
