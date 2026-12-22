#!/usr/bin/env python3
"""Builds Ballistic's sound effects in SoundCraft and writes them to audio/sfx/.

Every sound is its own SoundCraft session. Layers are physically modelled sources rendered here
with numpy/scipy (modal resonators for the rubber ball shell, filtered noise bursts for slaps and
whooshes, granular crowd babble) imported as audio clips, each with SoundCraft inserts (EQ,
saturator, compressor, ...), and every sound goes through a bus that ends in a room reverb voiced
for where it plays (gym, beach, warehouse, or close to the player).

The 32-bit float bounce is finished here: DC removed, tail trimmed with a short fade, folded to
mono for positional sounds, peak-normalised to -1 dBFS and written as 48 kHz 16-bit PCM (TPDF
dithered). Takes of the same sound are loudness-matched. Loops carry a `smpl` chunk.

Framework (DSP helpers, SoundCraft client, offline renderer, finishing) is shared with
~/Code/corner-to-super/tools/sfx/soundcraft_sfx.py; the recipes below are Ballistic's.

Usage (SoundCraft running with its control server, unless --offline):
    /Applications/SoundCraft.app/Contents/MacOS/SoundCraft --no-audio --control 47123
    python3 tools/sfx/soundcraft_sfx.py [--port 47123] [--only name ...] [--report DIR]
    python3 tools/sfx/soundcraft_sfx.py --offline     # numpy stand-ins for SoundCraft's effects

Needs numpy and scipy (ffmpeg for --report). audio/README.md lists the files.
"""

from __future__ import annotations

import argparse
import json
import math
import shutil
import socket
import struct
import subprocess
import sys
import tempfile
import wave
from pathlib import Path

import numpy as np
from scipy.signal import butter, fftconvolve, lfilter, sosfilt

ROOT = Path(__file__).resolve().parents[2]
OUT_DIR = ROOT / "audio" / "sfx"
WORK_DIR = Path(tempfile.gettempdir()) / "ballistic_sfx"
SR = 48000
TICKS_PER_SECOND = 1920  # 960 ticks per quarter note at the session's default 120 BPM
PEAK_DBFS = -1.0

# EQ 1-Band filter types.
PEAK, LOW_SHELF, HIGH_SHELF, HIGH_PASS, LOW_PASS, NOTCH, BAND_PASS = range(7)
# Drum Synth notes.
KICK = 36


def at(seconds: float) -> dict:
	return {"seconds": round(seconds, 6)}


# --- SoundCraft effect shorthands: (plugin id, params) --------------------------------------------

def eq(kind: int, freq: float, q: float = 0.707, gain: float = 0.0) -> tuple:
	return ("eq_1band", {"type": kind, "freq": freq, "q": q, "gain": gain})


def hp(freq: float, q: float = 0.707) -> tuple:
	return eq(HIGH_PASS, freq, q)


def lp(freq: float, q: float = 0.707) -> tuple:
	return eq(LOW_PASS, freq, q)


def sat(drive: float, tone: float = 20000.0, mix: float = 100.0) -> tuple:
	return ("saturator", {"drive": drive, "tone": tone, "mix": mix})


def comp(threshold: float = -18.0, ratio: float = 4.0, attack: float = 1.0, release: float = 80.0,
		makeup: float = 0.0) -> tuple:
	return ("compressor", {"threshold": threshold, "ratio": ratio, "attack": attack,
		"release": release, "makeup": makeup})


def room(mix: float, decay: float = 0.8, size: float = 40.0, damping: float = 6000.0,
		pre_delay: float = 5.0, low_cut: float = 20.0) -> tuple:
	return ("room_reverb", {"mix": mix, "decay": decay, "size": size, "damping": damping,
		"pre_delay": pre_delay, "low_cut": low_cut})


def gym(mix: float = 14.0, decay: float = 1.6) -> tuple:
	"""School gym: hardwood floor, painted block walls, steel roof trusses. Long, bright slap-back."""
	return room(mix, decay, 70, 7000, 18, 120)


def beach(mix: float = 4.0) -> tuple:
	"""Open beach: almost no reflections, a little air."""
	return room(mix, 0.35, 20, 5000, 4, 150)


def warehouse(mix: float = 16.0, decay: float = 2.2) -> tuple:
	"""Concrete warehouse with a steel shell: long, dark, metallic tail."""
	return room(mix, decay, 90, 4500, 24, 90)


def close(mix: float = 6.0) -> tuple:
	"""Right at the player (their own body and hands)."""
	return room(mix, 0.5, 28, 7000, 3, 200)


def plate(mix: float, decay: float = 1.5, damping: float = 8000.0, pre_delay: float = 10.0) -> tuple:
	return ("plate_reverb", {"mix": mix, "decay": decay, "damping": damping, "pre_delay": pre_delay})


def delay(ms: float, feedback: float, mix: float, lpf: float = 6000.0) -> tuple:
	return ("mod_delay", {"time": ms, "feedback": feedback, "mix": mix, "lpf": lpf})


def ringmod(freq: float, mix: float, effect: int = 0, resonance: float = 0.0) -> tuple:
	return ("ring_mod", {"effect": effect, "frequency": freq, "mix": mix, "resonance": resonance})


def sub(mix: float = 40.0, range_: int = 3) -> tuple:
	return ("subharmonic", {"mix": mix, "range": range_})


# --- numpy sources --------------------------------------------------------------------------------

def nsamp(dur: float) -> int:
	return max(1, int(round(dur * SR)))


def tvec(dur: float) -> np.ndarray:
	return np.arange(nsamp(dur)) / SR


def colored(n: int, rng: np.random.Generator, slope: float = 0.0, lo: float = 0.0,
		hi: float = SR / 2) -> np.ndarray:
	"""Gaussian noise with power ∝ f^slope (0 white, -1 pink, -2 brown), band-limited to lo..hi.
	Shaped in the FFT, so it repeats exactly every n samples (seamless for loops)."""
	spec = rng.standard_normal(n // 2 + 1) + 1j * rng.standard_normal(n // 2 + 1)
	f = np.fft.rfftfreq(n, 1 / SR)
	f[0] = f[1] if n > 1 else 1.0
	spec *= f ** (slope / 2)
	spec[(f < lo) | (f > hi)] = 0
	spec[0] = 0
	x = np.fft.irfft(spec, n)
	return x / (np.std(x) or 1.0)


def smooth(n: int, rng: np.random.Generator, rate: float) -> np.ndarray:
	"""Smooth random wobble (about `rate` Hz), zero mean, unit-ish deviation."""
	k = max(4, int(n * rate / SR) + 4)
	pts = rng.standard_normal(k)
	x = np.interp(np.linspace(0, k - 1, n), np.arange(k), pts)
	return x - x.mean()


def butter_f(x: np.ndarray, kind: str, freq, order: int = 2) -> np.ndarray:
	return sosfilt(butter(order, freq, kind, fs=SR, output="sos"), x)


def band(x: np.ndarray, lo: float, hi: float, order: int = 2) -> np.ndarray:
	return butter_f(x, "bandpass", [lo, hi], order)


def rbj(kind: str, f: float, q: float, gain_db: float = 0.0) -> tuple:
	"""RBJ cookbook biquad coefficients (b, a)."""
	w = 2 * math.pi * min(max(f, 10.0), SR * 0.45) / SR
	cw, sw = math.cos(w), math.sin(w)
	al = sw / (2 * q)
	A = 10 ** (gain_db / 40)
	if kind == "lowpass":
		b = [(1 - cw) / 2, 1 - cw, (1 - cw) / 2]
		a = [1 + al, -2 * cw, 1 - al]
	elif kind == "highpass":
		b = [(1 + cw) / 2, -(1 + cw), (1 + cw) / 2]
		a = [1 + al, -2 * cw, 1 - al]
	elif kind == "bandpass":
		b = [al, 0.0, -al]
		a = [1 + al, -2 * cw, 1 - al]
	else:  # peak
		b = [1 + al * A, -2 * cw, 1 - al * A]
		a = [1 + al / A, -2 * cw, 1 - al / A]
	return np.array(b) / a[0], np.array(a) / a[0]


def biquad(x: np.ndarray, kind: str, f: float, q: float, gain_db: float = 0.0) -> np.ndarray:
	b, a = rbj(kind, f, q, gain_db)
	return lfilter(b, a, x)


def tv_filter(x: np.ndarray, kind: str, fcurve, q: float, block: int = 32) -> np.ndarray:
	"""A biquad whose frequency follows `fcurve` (per sample), updated every `block` samples."""
	fcurve = np.broadcast_to(np.asarray(fcurve, float), x.shape)
	y = np.empty_like(x)
	zi = np.zeros(2)
	for i in range(0, len(x), block):
		b, a = rbj(kind, float(fcurve[i]), q)
		y[i:i + block], zi = lfilter(b, a, x[i:i + block], zi=zi)
	return y


def klatt(x: np.ndarray, f, bw, block: int = 32) -> np.ndarray:
	"""Klatt formant resonator (unity gain at DC); f and bw may be per-sample arrays."""
	f = np.broadcast_to(np.asarray(f, float), x.shape)
	bw = np.broadcast_to(np.asarray(bw, float), x.shape)
	y = np.empty_like(x)
	zi = np.zeros(2)
	T = 1 / SR
	for i in range(0, len(x), block):
		C = -math.exp(-2 * math.pi * bw[i] * T)
		B = 2 * math.exp(-math.pi * bw[i] * T) * math.cos(2 * math.pi * f[i] * T)
		A = 1 - B - C
		y[i:i + block], zi = lfilter([A], [1, -B, -C], x[i:i + block], zi=zi)
	return y


def formants(x: np.ndarray, spec) -> np.ndarray:
	"""Cascade of Klatt resonators: spec = [(freq or curve, bandwidth), ...]."""
	for f, bw in spec:
		x = klatt(x, f, bw)
	return x


def glottal(f0: np.ndarray, rng: np.random.Generator, jitter: float = 0.01, shimmer: float = 0.05,
		oq: float = 0.6) -> np.ndarray:
	"""Rosenberg glottal pulses following f0 (Hz per sample), differentiated (lip radiation),
	with pitch jitter and cycle-to-cycle amplitude shimmer."""
	n = len(f0)
	inst = f0 * (1 + jitter * smooth(n, rng, 40))
	phase = np.cumsum(inst) / SR
	p = phase % 1.0
	tp, tn = oq * 0.68, oq * 0.32
	g = np.where(p < tp, 0.5 * (1 - np.cos(np.pi * p / tp)),
		np.where(p < tp + tn, np.cos(np.pi * (p - tp) / (2 * tn)), 0.0))
	cyc = np.floor(phase).astype(int)
	g *= np.clip(1 + shimmer * rng.standard_normal(cyc.max() + 2), 0.1, None)[cyc]
	d = np.diff(g, prepend=0.0)
	return d / (np.max(np.abs(d)) or 1.0)


def env_ar(n: int, attack: float, release: float, hold_to: float | None = None) -> np.ndarray:
	"""Linear attack, flat, raised-cosine release ending at `hold_to` s (default: the end)."""
	t = np.arange(n) / SR
	end = n / SR if hold_to is None else hold_to
	e = np.clip(t / max(attack, 1e-5), 0, 1)
	r = np.clip((end - t) / max(release, 1e-5), 0, 1)
	return e * (0.5 - 0.5 * np.cos(np.pi * r))


def decay(n: int, tau: float, attack: float = 0.0005) -> np.ndarray:
	t = np.arange(n) / SR
	return np.clip(t / attack, 0, 1) * np.exp(-t / tau)


def thump(f_start: float, f_end: float, tau: float, dur: float) -> np.ndarray:
	"""A low impact body: a sine falling quickly from f_start to f_end, decaying with tau."""
	t = tvec(dur)
	f = f_end + (f_start - f_end) * np.exp(-t / (tau * 0.6))
	return np.sin(2 * np.pi * np.cumsum(f) / SR) * decay(len(t), tau, 0.0008)


def burst(dur: float, tau: float, lo: float, hi: float, rng: np.random.Generator,
		slope: float = 0.0) -> np.ndarray:
	"""A short band-passed noise transient (contact, slap, click)."""
	n = nsamp(dur)
	return band(colored(n, rng, slope), lo, min(hi, SR * 0.45)) * decay(n, tau, 0.0002)


def knock(dur: float, tau: float, cutoff: float, rng: np.random.Generator,
		f0: float | None = None) -> np.ndarray:
	"""A dull, non-tonal impact body (a floor or a torso taking a hit): low-passed pink noise
	(nothing below 35 Hz) with a fast decay and its energy front-loaded into the first few ms,
	optionally with a little falling sine for weight."""
	n = nsamp(dur)
	t = np.arange(n) / SR
	x = band(colored(n, rng, -1), 35, cutoff)
	x = x / np.std(x) * decay(n, tau, 0.001) * (1 + 2 * np.exp(-t / 0.006))
	x /= np.max(np.abs(x)) or 1.0
	if f0:
		x += thump(f0, f0 * 0.65, tau * 0.8, dur) * 0.8
	return x


def modal(dur: float, partials, rng: np.random.Generator) -> np.ndarray:
	"""Struck resonator: partials = [(freq, amp, t60 seconds), ...]."""
	t = tvec(dur)
	out = np.zeros_like(t)
	for f, a, t60 in partials:
		if f < SR * 0.45:
			out += a * np.exp(-6.91 * t / t60) * np.sin(2 * np.pi * f * t + rng.uniform(0, 2 * np.pi))
	return out * np.clip(t / 0.0003, 0, 1)


def additive_saw(phase: np.ndarray, f_top: float, f0: float) -> np.ndarray:
	"""Band-limited sawtooth from a phase in cycles (harmonics below f_top)."""
	out = np.zeros_like(phase)
	for k in range(1, max(2, int(f_top / f0)) + 1):
		out += np.sin(2 * np.pi * k * phase) / k
	return out


def square(f: float, t: np.ndarray, f_top: float = 16000.0) -> np.ndarray:
	out = np.zeros_like(t)
	for k in range(1, int(f_top / f) + 1, 2):
		out += np.sin(2 * np.pi * k * f * t) / k
	return out


def place(dur: float, events) -> np.ndarray:
	"""Mixes [(signal, start s, gain), ...] into one buffer `dur` long."""
	out = np.zeros(nsamp(dur))
	for x, start, gain in events:
		i = nsamp(start) if start > 0 else 0
		m = min(len(x), len(out) - i)
		if m > 0:
			out[i:i + m] += x[:m] * gain
	return out


def mix(*parts) -> np.ndarray:
	"""Sums (signal, gain) pairs that all start at 0; the result is as long as the longest."""
	out = np.zeros(max(len(x) for x, _ in parts))
	for x, gain in parts:
		out[:len(x)] += x * gain
	return out


def crackle(dur: float, rng: np.random.Generator, rate0: float, rate1: float, lo: float, hi: float,
		size: float = 1.0) -> np.ndarray:
	"""Granular cracking (shell, cartilage, arcing): grains at a rate falling from rate0 to rate1."""
	n = nsamp(dur)
	out = np.zeros(n)
	t = 0.0
	while t < dur:
		rate = rate0 + (rate1 - rate0) * t / dur
		t += rng.exponential(1 / rate)
		if t >= dur:
			break
		m = int(rng.uniform(0.0003, 0.003) * size * SR) + 8
		g = rng.standard_normal(m) * np.exp(-np.arange(m) / (m * 0.25))
		g = biquad(g, "bandpass", rng.uniform(lo, hi), rng.uniform(1.5, 5))
		i = int(t * SR)
		k = min(m, n - i)
		out[i:i + k] += g[:k] * rng.lognormal(0, 0.6) * (1 - 0.6 * t / dur)
	return out


def squelch(dur: float, rng: np.random.Generator, f_lo: float = 250, f_hi: float = 1100,
		q: float = 5.0, rate: float = 22) -> np.ndarray:
	"""Wet flesh: pink noise through a resonant low-pass that slops around, in irregular gushes."""
	n = nsamp(dur)
	src = colored(n, rng, -1.0)
	fc = f_lo + (f_hi - f_lo) * np.clip(0.5 + 0.4 * smooth(n, rng, rate), 0, 1)
	y = tv_filter(src, "lowpass", fc, q)
	gush = np.clip(smooth(n, rng, rate * 0.7), 0, None) ** 1.5
	return y * gush * env_ar(n, 0.01, dur * 0.4)


def bubbles(dur: float, rng: np.random.Generator, count: int, f_lo: float = 300,
		f_hi: float = 1400) -> np.ndarray:
	"""Viscous pops: short rising sine chirps (bubbles bursting in slime)."""
	out = np.zeros(nsamp(dur))
	for _ in range(count):
		d = rng.uniform(0.006, 0.018)
		t = tvec(d)
		f0 = rng.uniform(f_lo, f_hi)
		f = f0 * (1 + 1.5 * t / d)
		b = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t / (d * 0.35))
		i = int(rng.uniform(0, dur - d) * SR)
		out[i:i + len(b)] += b * rng.uniform(0.3, 1.0)
	return out


def string_section(midis, dur: float, rng: np.random.Generator, players: int = 4,
		tremolo: bool = False) -> np.ndarray:
	"""Bowed string cluster: detuned players with vibrato, a sforzando bow attack, bow noise and a
	violin-family body EQ."""
	t = tvec(dur)
	n = len(t)
	out = np.zeros(n)
	for m in midis:
		for _ in range(players):
			f = 440 * 2 ** ((m - 69) / 12) * 2 ** (rng.normal(0, 7) / 1200)
			vib_on = np.clip((t - rng.uniform(0.15, 0.35)) / 0.3, 0, 1)
			vib = 2 ** (vib_on * 14 * np.sin(2 * np.pi * rng.uniform(5.2, 6.4) * t + rng.uniform(0, 6.3))
				/ 1200)
			phase = np.cumsum(f * vib) / SR
			x = additive_saw(phase, 9000, f)
			e = np.clip(t / rng.uniform(0.008, 0.02), 0, 1)
			e *= 0.42 + 0.58 * np.exp(-t / 0.18)
			e *= np.clip((dur - t) / (dur * 0.55), 0, 1) ** 1.5
			if tremolo:
				e *= 0.65 + 0.35 * np.abs(np.sin(np.pi * np.cumsum(13 + 2 * smooth(n, rng, 3)) / SR))
			out += x * e * rng.uniform(0.7, 1.0)
	out /= np.max(np.abs(out)) or 1.0
	out += band(colored(n, rng), 2500, 9000) * 0.03 * np.clip(t / 0.01, 0, 1) * np.exp(-t / 0.6)
	for f, q, g in [(280, 1.5, 4), (480, 2.0, 3), (2800, 1.2, 4), (6000, 0.8, -6)]:
		out = biquad(out, "peak", f, q, g)
	return out


def harmonic(t: np.ndarray, f: float, amps, rng: np.random.Generator) -> np.ndarray:
	return sum(a * np.sin(2 * np.pi * f * (k + 1) * t + rng.uniform(0, 6.3)) for k, a in enumerate(amps))


def fft_band(x: np.ndarray, lo: float, hi: float, order: int = 2) -> np.ndarray:
	"""Circular Butterworth-shaped band-pass applied in the FFT (keeps a periodic loop source
	periodic, with natural roll-offs instead of brick walls)."""
	spec = np.fft.rfft(x)
	f = np.maximum(np.fft.rfftfreq(len(x), 1 / SR), 1e-3)
	spec *= 1 / np.sqrt((1 + (lo / f) ** (2 * order)) * (1 + (f / hi) ** (2 * order)))
	return np.fft.irfft(spec, len(x))


def lfo(t: np.ndarray, period: float, cycles: int, rng: np.random.Generator) -> np.ndarray:
	"""A sine LFO that completes `cycles` whole cycles per loop `period` (loop-safe)."""
	return np.sin(2 * np.pi * cycles * t / period + rng.uniform(0, 6.3))


# --- WAV I/O ---------------------------------------------------------------------------------------

def write_wav24(path: Path, x: np.ndarray) -> None:
	x = np.atleast_2d(np.asarray(x, float).T).T
	d = (np.clip(x, -1, 1) * 8388607).astype("<i4")
	raw = np.frombuffer(d.tobytes(), np.uint8).reshape(-1, 4)[:, :3].tobytes()
	with wave.open(str(path), "wb") as w:
		w.setnchannels(x.shape[1])
		w.setsampwidth(3)
		w.setframerate(SR)
		w.writeframes(raw)


def read_wav(path: Path) -> np.ndarray:
	"""Frames x channels float array from a 16/24-bit PCM or 32-bit float WAV (plain or
	WAVE_FORMAT_EXTENSIBLE, which SoundCraft writes)."""
	blob = path.read_bytes()
	pos, fmt, data = 12, None, None
	while pos + 8 <= len(blob):
		cid, size = blob[pos:pos + 4], struct.unpack("<I", blob[pos + 4:pos + 8])[0]
		body = blob[pos + 8:pos + 8 + size]
		if cid == b"fmt ":
			fmt = struct.unpack("<HHIIHH", body[:16])
			if fmt[0] == 0xFFFE:
				fmt = (struct.unpack("<H", body[24:26])[0],) + fmt[1:]
		elif cid == b"data":
			data = body
		pos += 8 + size + (size & 1)
	tag, ch, _, _, _, bits = fmt
	if tag == 3:
		x = np.frombuffer(data, "<f4").astype(float)
	elif bits == 16:
		x = np.frombuffer(data, "<i2").astype(float) / 32768
	else:
		b = np.frombuffer(data, np.uint8).reshape(-1, 3)
		x = (b[:, 0].astype(np.int32) | (b[:, 1].astype(np.int32) << 8)
			| (b[:, 2].astype(np.int8).astype(np.int32) << 16)) / 8388608
	return x.reshape(-1, ch)


def write_wav16(path: Path, x: np.ndarray, rng: np.random.Generator, loop: bool = False) -> None:
	"""16-bit PCM with TPDF dither; loops get a `smpl` chunk (forward loop over the whole file)."""
	x = np.atleast_2d(np.asarray(x, float).T).T
	frames, ch = x.shape
	tpdf = (rng.random(x.shape) - rng.random(x.shape))
	pcm = np.clip(np.round(x * 32767 + tpdf), -32768, 32767).astype("<i2").tobytes()
	fmt = struct.pack("<HHIIHH", 1, ch, SR, SR * ch * 2, ch * 2, 16)
	chunks = b"fmt " + struct.pack("<I", len(fmt)) + fmt
	chunks += b"data" + struct.pack("<I", len(pcm)) + pcm + (b"\0" if len(pcm) % 2 else b"")
	if loop:
		smpl = struct.pack("<9I", 0, 0, round(1e9 / SR), 60, 0, 0, 0, 1, 0)
		smpl += struct.pack("<6I", 0, 0, 0, frames - 1, 0, 0)
		chunks += b"smpl" + struct.pack("<I", len(smpl)) + smpl
	path.write_bytes(b"RIFF" + struct.pack("<I", 4 + len(chunks)) + b"WAVE" + chunks)


# --- SoundCraft session -----------------------------------------------------------------------

class SoundCraft:
	"""JSON-lines client for SoundCraft's control server."""

	def __init__(self, port: int) -> None:
		self._sock = socket.create_connection(("127.0.0.1", port))
		self._sock.settimeout(300)
		self._io = self._sock.makefile("rwb")
		self._id = 0

	def call(self, method: str, params: dict | None = None):
		self._id += 1
		request = {"id": self._id, "method": method, "params": params or {}}
		self._io.write((json.dumps(request) + "\n").encode())
		self._io.flush()
		line = self._io.readline()
		if not line:
			raise RuntimeError("SoundCraft closed the control connection")
		reply = json.loads(line)
		if not reply.get("ok"):
			raise RuntimeError(f"{method} {json.dumps(params)[:300]}: {reply.get('error')}")
		return reply.get("result")

	def run(self, command: str, **params):
		return self.call("engine.execute", {"command": command, "params": params})


class Sound:
	"""One sound: a fresh SoundCraft session that layers are added to."""

	def __init__(self, sc: SoundCraft, name: str, length: float) -> None:
		self.sc = sc
		self.name = name
		self.length = length
		self.work = WORK_DIR / name
		self.work.mkdir(parents=True, exist_ok=True)
		self._count = 0
		sc.run("session.new", name=name, sample_rate=SR)
		self._bus = sc.run("track.new", kind="master", name="Bus")["tracks"][0]
		self._bus_slots = 0

	def _setup(self, track: int, label: str, fx, db: float, pan: float) -> None:
		self._count += 1
		self.sc.run("track.rename", track=track, name=f"{label} {self._count}")
		for slot, (plugin, params) in enumerate(fx):
			self.sc.run("mix.insert", track=track, slot=slot, plugin=plugin, params=params)
		self.sc.run("mix.volume", tracks=[track], db=db)
		if pan:
			self.sc.run("mix.pan", tracks=[track], pan=pan)

	def layer(self, x: np.ndarray, start: float = 0.0, *, db: float = 0.0, fx=(), pan: float = 0.0,
			label: str = "Layer") -> None:
		"""A numpy source imported as a clip at `start`. Every layer is written at -6 dBFS peak
		(so `db` is its level in the mix) and its last 5 ms are faded so a cut tail can't click."""
		x = np.array(x, float)
		peak = np.max(np.abs(x))
		if not np.isfinite(peak) or peak == 0:
			raise ValueError(f"{self.name}: silent or invalid layer {label}")
		fade = min(nsamp(0.005), len(x))
		x[-fade:] *= np.cos(np.linspace(0, np.pi / 2, fade))
		path = self.work / f"{label.lower().replace(' ', '_')}_{self._count + 1}.wav"
		write_wav24(path, x / peak * 0.5)
		track = self.sc.run("file.import_audio", path=str(path), at=at(start))["imported"][0]["track"]
		self._setup(track, label, fx, db, pan)

	def drums(self, notes, *, db: float = 0.0, fx=(), pan: float = 0.0, **params) -> None:
		"""SoundCraft Drum Synth hits: (note, start[, velocity])."""
		track = self.sc.run("track.new", kind="instrument", format="stereo",
			instrument="drum_synth")["tracks"][0]
		self._setup(track, "Drums", fx, db, pan)
		if params:
			self.sc.run("mix.instrument", track=track, plugin="drum_synth", params=params)
		clip = self.sc.run("midi.new_clip", track=track, start=0, length=at(self.length + 1.0))["clip"]
		for note in notes:
			self.sc.run("midi.note_add", clip=clip, pitch=note[0],
				start_ticks=int(note[1] * TICKS_PER_SECOND), length_ticks=96,
				velocity=int(note[2]) if len(note) > 2 else 110)

	def bus(self, *fx) -> None:
		"""Effects on the bus every layer plays through."""
		for plugin, params in fx:
			self.sc.run("mix.insert", track=self._bus, slot=self._bus_slots, plugin=plugin, params=params)
			self._bus_slots += 1

	def bounce(self, session: Path | None) -> np.ndarray:
		"""Bounces the mix as 32-bit float (no clipping, not normalised); returns frames x 2."""
		raw = self.work / "bounce.wav"
		self.sc.run("file.bounce_mix", path=str(raw), format="wav", bit_depth="32f", start=0,
			end=at(self.length), normalize=False, dither=False)
		if session:
			session.parent.mkdir(parents=True, exist_ok=True)
			self.sc.run("session.save_as", path=str(session), replace=True)
		self.sc.run("session.close")
		return read_wav(raw)


# --- Recipes ---------------------------------------------------------------------------------------
# recipe(s, take, rng): take counts from 0; rng is a numpy Generator seeded per take.
# RECIPES: name -> dict(length, takes, mono, period). `period` marks a seamless loop.

RECIPES: dict = {}


def sfx(name: str, length: float = 0.0, *, takes: int = 1, mono: bool = True,
		period: float | None = None):
	def register(fn):
		RECIPES[name] = {"length": length if period is None else period * 3, "takes": takes,
			"mono": mono, "period": period, "fn": fn}
		return fn
	return register



# --- Ball impacts ------------------------------------------------------------------------------------
# A rubber playground ball (8.5", ~350 g, inflated): the shell rings briefly around 300-600 Hz,
# the air inside gives a low "boing" body, and the contact itself is a broadband slap.

def ball_shell(rng, dur: float, pitch: float = 1.0, ring: float = 1.0) -> np.ndarray:
	partials = [(f * pitch * rng.uniform(0.97, 1.03), a, t * ring) for f, a, t in
		[(165, 1.0, 0.09), (320, 0.55, 0.06), (470, 0.35, 0.045), (690, 0.22, 0.03), (1150, 0.12, 0.02)]]
	return modal(dur, partials, rng)


def ball_hit(rng, dur: float, slap_hi: float, body_f: float, pitch: float = 1.0) -> np.ndarray:
	slap = burst(0.03, 0.004, 400, slap_hi, rng, -0.5)
	body = thump(body_f * 1.6, body_f, 0.05, dur)
	return place(dur, [(ball_shell(rng, dur, pitch), 0.0, 0.9), (slap, 0.0, 0.8), (body, 0.0, 0.7)])


@sfx("ball_bounce_wood", 0.7, takes=5)
def ball_bounce_wood(s, v, rng):
	# Hardwood gym floor on sleepers: the boards boom under the ball.
	floor = knock(0.5, 0.09, 900, rng, f0=95 * rng.uniform(0.9, 1.1))
	s.layer(ball_hit(rng, 0.6, 7000, 120, rng.uniform(0.95, 1.08)), db=0, fx=[hp(60)], label="Ball")
	s.layer(floor, db=-4, fx=[eq(PEAK, 140, 1.2, 4)], label="Floor")
	s.bus(gym(16), comp(-14, 3, 1, 60))


@sfx("ball_bounce_concrete", 0.6, takes=5)
def ball_bounce_concrete(s, v, rng):
	# Sealed concrete slab: no give, a hard bright slap, gritty skid.
	grit = burst(0.06, 0.012, 2500, 12000, rng) * 0.6
	s.layer(ball_hit(rng, 0.5, 11000, 140, rng.uniform(1.0, 1.12)), db=0, fx=[hp(70), eq(HIGH_SHELF, 4000, 0.7, 3)], label="Ball")
	s.layer(grit, db=-10, label="Grit")
	s.bus(warehouse(18), comp(-14, 3, 1, 60))


@sfx("ball_bounce_sand", 0.5, takes=5)
def ball_bounce_sand(s, v, rng):
	# Sand swallows the impact: a muffled thud, the shell barely rings, grains spray.
	thud = knock(0.35, 0.05, 500, rng, f0=80)
	spray = crackle(0.35, rng, 900, 60, 1500, 7000, 0.8)
	s.layer(thud, db=0, fx=[lp(1800)], label="Thud")
	s.layer(ball_shell(rng, 0.3, 0.9, 0.35), db=-12, fx=[lp(1500)], label="Shell")
	s.layer(spray, 0.01, db=-10, fx=[hp(1200)], label="Sand")
	s.bus(beach(3))


@sfx("ball_bounce_wall", 0.7, takes=4)
def ball_bounce_wall(s, v, rng):
	# Padded wall mats / block wall: a softer, wider thump.
	pad = knock(0.4, 0.06, 1200, rng, f0=110)
	s.layer(ball_hit(rng, 0.5, 5000, 130, 0.95), db=-2, label="Ball")
	s.layer(pad, db=-3, fx=[eq(PEAK, 200, 1.0, 3)], label="Pad")
	s.bus(gym(12))


@sfx("ball_hit_body", 0.6, takes=5)
def ball_hit_body(s, v, rng):
	# Rubber ball into a torso through a shirt: a wet, fleshy smack with a cloth flutter and the
	# ball's own boing as it leaves.
	smack = burst(0.05, 0.006, 300, 6000, rng, -0.8)
	flesh = knock(0.25, 0.035, 1400, rng, f0=90)
	cloth = burst(0.12, 0.03, 2000, 9000, rng, -0.3) * env_ar(nsamp(0.12), 0.005, 0.08)
	s.layer(smack, db=0, fx=[sat(6, 9000, 40)], label="Smack")
	s.layer(flesh, db=-3, label="Flesh")
	s.layer(ball_shell(rng, 0.4, 1.05, 0.8), 0.004, db=-8, label="Shell")
	s.layer(cloth, 0.002, db=-14, label="Cloth")
	s.bus(gym(10), comp(-16, 4, 0.5, 70, 2))


@sfx("ball_hit_head", 0.6, takes=3)
def ball_hit_head(s, v, rng):
	# A clean "bonk": brighter, more ring from the shell, a hollow knock.
	bonk = ball_hit(rng, 0.5, 9000, 180, 1.18)
	skull = modal(0.2, [(420, 1.0, 0.05), (980, 0.4, 0.03)], rng)
	s.layer(bonk, db=0, label="Bonk")
	s.layer(skull, db=-6, label="Knock")
	s.bus(gym(10))


@sfx("ball_block", 0.6, takes=4)
def ball_block(s, v, rng):
	# Ball into ball: two shells ringing against each other, a squeaky rubber rub.
	a = ball_shell(rng, 0.5, 1.0)
	b = ball_shell(rng, 0.5, 1.15)
	rub = tv_filter(colored(nsamp(0.08), rng), "bandpass", np.linspace(2600, 1800, nsamp(0.08)), 6) * decay(nsamp(0.08), 0.03)
	s.layer(mix((a, 1.0), (b, 0.8)), db=0, label="Shells")
	s.layer(burst(0.03, 0.004, 800, 9000, rng), db=-3, label="Slap")
	s.layer(rub, 0.005, db=-14, label="Rub")
	s.bus(gym(12))


@sfx("ball_pickup", 0.35, takes=3)
def ball_pickup(s, v, rng):
	# Fingers closing on rubber: a palm pat and a short squeak.
	pat = burst(0.03, 0.006, 500, 5000, rng, -0.6)
	sq = tv_filter(colored(nsamp(0.07), rng), "bandpass", np.linspace(1900, 2600, nsamp(0.07)), 8) * env_ar(nsamp(0.07), 0.01, 0.05)
	s.layer(pat, db=0, label="Pat")
	s.layer(sq, 0.02, db=-10, label="Squeak")
	s.bus(close(6))


# --- Throws, catches, dodges ---------------------------------------------------------------------

def whoosh_src(rng, dur: float, f0: float, f1: float, q: float = 1.6, peak: float = 0.55) -> np.ndarray:
	n = nsamp(dur)
	t = np.arange(n) / SR
	fc = f0 * (f1 / f0) ** (t / dur)
	x = tv_filter(colored(n, rng, -0.5), "bandpass", fc, q)
	e = np.exp(-((t / dur - peak) / 0.22) ** 2)
	return x * e


def effort(rng, dur: float, f0: float, vowel=((650, 90), (1200, 120), (2600, 200))) -> np.ndarray:
	"""A short exertion grunt ("hup") through vowel formants."""
	n = nsamp(dur)
	t = np.arange(n) / SR
	pitch = f0 * (1.15 - 0.3 * t / dur)
	src = glottal(pitch, rng, 0.02, 0.1, 0.5) + 0.25 * colored(n, rng, -1)
	return formants(src, vowel) * env_ar(n, 0.012, dur * 0.6)


@sfx("throw_light", 0.4, takes=4)
def throw_light(s, v, rng):
	s.layer(whoosh_src(rng, 0.3, 700, 2600, 1.4, 0.45), db=0, label="Swish")
	s.layer(burst(0.05, 0.01, 1500, 8000, rng), 0.01, db=-16, label="Cloth")
	s.bus(close(8))


@sfx("throw_charged", 0.6, takes=4)
def throw_charged(s, v, rng):
	# Full-arm throw: heavy whoosh, shoe scuff, a clipped grunt.
	s.layer(whoosh_src(rng, 0.45, 400, 3200, 1.2, 0.4), db=0, fx=[eq(PEAK, 900, 1, 3)], label="Whoosh")
	s.layer(effort(rng, 0.22, rng.uniform(150, 210)), 0.0, db=-7, fx=[hp(120)], label="Grunt")
	s.layer(burst(0.06, 0.012, 1200, 6000, rng), 0.02, db=-14, label="Scuff")
	s.bus(close(8), comp(-14, 3))


@sfx("throw_curve", 0.7, takes=3)
def throw_curve(s, v, rng):
	# Spin: a whistling, slightly phasey whoosh that bends in pitch.
	n = nsamp(0.6)
	t = np.arange(n) / SR
	fc = 1800 + 900 * np.sin(2 * np.pi * 2.2 * t)
	x = tv_filter(colored(n, rng, -0.3), "bandpass", fc, 7) * env_ar(n, 0.06, 0.35)
	s.layer(x, db=0, fx=[delay(4, 40, 30)], label="Spin")
	s.bus(close(6))


@sfx("whoosh_near", 0.6, takes=4)
def whoosh_near(s, v, rng):
	# A ball flying past your ear: Doppler drop and a tight air rip.
	n = nsamp(0.5)
	t = np.arange(n) / SR
	fc = 4200 * (0.35 + 0.65 / (1 + np.exp((t - 0.18) * 40)))
	x = tv_filter(colored(n, rng, -0.2), "bandpass", fc, 2.2)
	e = np.exp(-((t - 0.18) / 0.07) ** 2)
	s.layer(x * e, db=0, label="Pass")
	s.bus(close(4))


@sfx("catch", 0.5, takes=5)
def catch(s, v, rng):
	# Two palms slapping onto the ball and hugging it in: slap, slap, muffled shell, chest thump.
	s.layer(burst(0.03, 0.004, 600, 7000, rng, -0.6), db=0, label="Palm")
	s.layer(burst(0.03, 0.004, 500, 6000, rng, -0.6), 0.012, db=-2, label="Palm 2")
	s.layer(ball_shell(rng, 0.3, 1.0, 0.4), 0.0, db=-6, fx=[lp(2500)], label="Shell")
	s.layer(knock(0.2, 0.03, 600, rng, f0=85), 0.03, db=-6, label="Chest")
	s.bus(gym(8), comp(-16, 3))


@sfx("catch_perfect", 0.6, takes=3)
def catch_perfect(s, v, rng):
	# The clean one: a crisper, louder snap with a confident "hah".
	s.layer(burst(0.025, 0.003, 800, 10000, rng, -0.3), db=0, fx=[sat(4, 12000, 30)], label="Snap")
	s.layer(ball_shell(rng, 0.3, 1.05, 0.5), 0.0, db=-6, label="Shell")
	s.layer(knock(0.2, 0.03, 700, rng, f0=90), 0.02, db=-6, label="Chest")
	s.layer(effort(rng, 0.18, 190, ((700, 100), (1250, 120), (2600, 200))), 0.05, db=-12, label="Hah")
	s.bus(gym(10), comp(-14, 3))


@sfx("perfect_sting", 1.2, mono=False)
def perfect_sting(s, v, rng):
	# UI sting for a perfect catch: a bright faceted chime arpeggio with a shimmer tail.
	for i, m in enumerate([76, 83, 88]):
		f = 440 * 2 ** ((m - 69) / 12)
		bell = modal(1.0, [(f, 1.0, 0.8), (f * 2.76, 0.35, 0.4), (f * 5.4, 0.15, 0.2)], rng)
		s.layer(bell, i * 0.06, db=-2 - i, pan=(-0.4, 0.0, 0.4)[i], label="Bell")
	s.bus(plate(28, 1.6))


@sfx("fumble", 0.8, takes=3)
def fumble(s, v, rng):
	# The ball squirts out of the hands: a slipping squeak and a bobble off the fingertips.
	sq = tv_filter(colored(nsamp(0.12), rng), "bandpass", np.linspace(2400, 1500, nsamp(0.12)), 7) * env_ar(nsamp(0.12), 0.01, 0.08)
	s.layer(burst(0.03, 0.004, 600, 6000, rng), db=0, label="Slap")
	s.layer(sq, 0.02, db=-6, label="Slip")
	s.layer(ball_shell(rng, 0.3, 1.1, 0.5), 0.14, db=-8, label="Bobble")
	s.layer(ball_shell(rng, 0.3, 1.1, 0.4), 0.29, db=-12, label="Bobble 2")
	s.bus(gym(10))


@sfx("fake", 0.4, takes=3)
def fake(s, v, rng):
	s.layer(whoosh_src(rng, 0.25, 900, 2200, 1.5, 0.4), db=-4, label="Swish")
	s.layer(effort(rng, 0.14, 200), 0.02, db=-8, label="Hup")
	s.bus(close(6))


@sfx("dodge_swoosh", 0.5, takes=4)
def dodge_swoosh(s, v, rng):
	# Body sliding sideways: cloth rush plus a sneaker push-off squeak.
	s.layer(whoosh_src(rng, 0.35, 500, 1800, 1.0, 0.35), db=0, label="Cloth")
	sq = tv_filter(colored(nsamp(0.09), rng), "bandpass", np.linspace(3200, 2400, nsamp(0.09)), 10) * env_ar(nsamp(0.09), 0.005, 0.06)
	s.layer(sq, 0.0, db=-8, label="Squeak")
	s.bus(gym(8))


@sfx("landed", 0.4, takes=3)
def landed(s, v, rng):
	s.layer(knock(0.3, 0.04, 800, rng, f0=70), db=0, label="Land")
	s.layer(burst(0.04, 0.008, 1500, 6000, rng), db=-12, label="Scuff")
	s.bus(gym(10))


# --- Footsteps -----------------------------------------------------------------------------------

@sfx("step_wood", 0.25, takes=6)
def step_wood(s, v, rng):
	# Court shoe on maple: a soft rubber tap, a hint of board knock, sometimes a tiny chirp.
	s.layer(burst(0.03, 0.006, 300, 5000, rng, -1), db=0, label="Tap")
	s.layer(knock(0.12, 0.02, 700, rng), db=-6, label="Board")
	if v % 2 == 0:
		ch = tv_filter(colored(nsamp(0.04), rng), "bandpass", 3400 + 300 * v, 12) * env_ar(nsamp(0.04), 0.003, 0.03)
		s.layer(ch, 0.01, db=-18, label="Chirp")
	s.bus(gym(8))


@sfx("squeak_wood", 0.4, takes=4)
def squeak_wood(s, v, rng):
	# The gym classic: a rubber sole dragging across varnish, a resonant tone with stick-slip.
	n = nsamp(0.3)
	t = np.arange(n) / SR
	f = rng.uniform(2400, 3600) * (1 + 0.08 * np.sin(2 * np.pi * rng.uniform(6, 11) * t)) * (1 - 0.15 * t / 0.3)
	stick = np.clip(0.6 + 0.6 * np.sin(2 * np.pi * np.cumsum(rng.uniform(70, 120) + 20 * smooth(n, rng, 20)) / SR), 0, 1)
	tone = np.sin(2 * np.pi * np.cumsum(f) / SR) * stick
	x = biquad(tone + 0.2 * colored(n, rng), "bandpass", float(np.mean(f)), 3) * env_ar(n, 0.01, 0.12)
	s.layer(x, db=0, label="Squeak")
	s.bus(gym(14))


@sfx("step_sand", 0.3, takes=6)
def step_sand(s, v, rng):
	s.layer(crackle(0.22, rng, 1600, 200, 800, 6000, 0.9), db=0, fx=[lp(6000)], label="Crunch")
	s.layer(knock(0.12, 0.02, 400, rng), db=-8, label="Weight")
	s.bus(beach(2))


@sfx("step_concrete", 0.25, takes=6)
def step_concrete(s, v, rng):
	s.layer(burst(0.03, 0.005, 500, 9000, rng, -0.5), db=0, label="Tap")
	s.layer(crackle(0.06, rng, 600, 100, 3000, 10000, 0.5), db=-12, label="Grit")
	s.bus(warehouse(12))


@sfx("breath_tired", 1.4, takes=3)
def breath_tired(s, v, rng):
	# Two heavy breaths: in through the mouth, out with a voiced "hah".
	n = nsamp(0.5)
	inhale = formants(colored(n, rng, -0.5), ((900, 300), (1500, 400))) * env_ar(n, 0.15, 0.25)
	ex = formants(colored(n, rng, -0.8) * 0.8 + glottal(np.full(n, 130.0), rng) * 0.2, ((700, 200), (1200, 250))) * env_ar(n, 0.03, 0.35)
	s.layer(inhale, 0.0, db=-6, label="In")
	s.layer(ex, 0.5, db=0, label="Out")
	s.bus(close(4))


# --- Referee, scoreboard ---------------------------------------------------------------------------

def whistle(rng, dur: float) -> np.ndarray:
	"""Pea whistle: a ~3 kHz tone warbled by the pea rattling (~35 Hz), with breath noise."""
	n = nsamp(dur)
	t = np.arange(n) / SR
	rattle = 1 + 0.035 * np.sin(2 * np.pi * (32 + 6 * smooth(n, rng, 4)) * t)
	f = rng.uniform(2850, 3150) * rattle
	tone = np.sin(2 * np.pi * np.cumsum(f) / SR) + 0.25 * np.sin(4 * np.pi * np.cumsum(f) / SR)
	am = 0.75 + 0.25 * np.sin(2 * np.pi * 34 * t)
	breath = band(colored(n, rng), 1500, 9000) * 0.18
	return (tone * am + breath) * env_ar(n, 0.015, 0.04)


@sfx("whistle_start", 1.0)
def whistle_start(s, v, rng):
	s.layer(whistle(rng, 0.12), 0.0, db=0, label="Pip")
	s.layer(whistle(rng, 0.6), 0.2, db=0, label="Blast")
	s.bus(gym(16))


@sfx("whistle_fault", 0.8)
def whistle_fault(s, v, rng):
	s.layer(whistle(rng, 0.14), 0.0, db=0, label="Pip")
	s.layer(whistle(rng, 0.14), 0.22, db=0, label="Pip 2")
	s.bus(gym(16))


@sfx("whistle_end", 2.2)
def whistle_end(s, v, rng):
	for i, d in enumerate([0.35, 0.35, 0.9]):
		s.layer(whistle(rng, d), [0.0, 0.5, 1.0][i], db=0, label="Blast")
	s.bus(gym(16))


@sfx("buzzer", 1.6)
def buzzer(s, v, rng):
	# Gym scoreboard horn: a rough, slightly detuned square buzz through a small horn speaker.
	t = tvec(1.2)
	x = square(232, t, 6000) + 0.7 * square(236, t, 6000)
	x = biquad(x, "peak", 1200, 1.2, 8) * env_ar(len(t), 0.01, 0.05)
	s.layer(x, db=0, fx=[sat(10, 5000, 70), hp(180)], label="Horn")
	s.bus(gym(18, 1.8))


@sfx("countdown_beep", 0.4)
def countdown_beep(s, v, rng):
	t = tvec(0.14)
	x = (np.sin(2 * np.pi * 880 * t) + 0.3 * np.sin(2 * np.pi * 1760 * t)) * env_ar(len(t), 0.003, 0.02)
	s.layer(x, db=0, label="Beep")
	s.bus(gym(12))


# --- Crowd ----------------------------------------------------------------------------------------

def voices(rng, dur: float, count: int, f0_range, vowels, glide: float = 0.0, onset_spread: float = 0.15) -> np.ndarray:
	"""A group of people saying one vowel, each with their own pitch, timing and vowel."""
	n = nsamp(dur)
	out = np.zeros(n)
	t = np.arange(n) / SR
	for _ in range(count):
		start = rng.uniform(0, onset_spread)
		f0 = rng.uniform(*f0_range)
		pitch = f0 * (1 + glide * (t / dur)) * (1 + 0.02 * smooth(n, rng, 3))
		src = glottal(pitch, rng, 0.03, 0.12, rng.uniform(0.45, 0.7)) + 0.15 * colored(n, rng, -1)
		f1, f2 = vowels[rng.integers(len(vowels))]
		y = formants(src, ((f1 * rng.uniform(0.9, 1.1), 90), (f2 * rng.uniform(0.9, 1.1), 130), (2700, 220)))
		e = np.clip((t - start) / 0.08, 0, 1) * np.clip((dur - t) / (dur * 0.5), 0, 1)
		out += y * e * rng.uniform(0.4, 1.0)
	return out


def claps(rng, dur: float, rate: float) -> np.ndarray:
	out = np.zeros(nsamp(dur))
	tt = 0.0
	while tt < dur - 0.02:
		tt += rng.exponential(1 / rate)
		c = burst(0.02, 0.003, 700, 6000, rng, -0.3)
		i = int(tt * SR)
		m = min(len(c), len(out) - i)
		if m > 0:
			out[i:i + m] += c[:m] * rng.uniform(0.3, 1.0)
	return out


@sfx("crowd_cheer", 2.6, takes=3, mono=False)
def crowd_cheer(s, v, rng):
	yeah = voices(rng, 2.3, 26, (110, 260), [(700, 1700), (750, 1150), (500, 1900)], 0.08)
	s.layer(yeah, 0.0, db=0, pan=-0.2, label="Yeah L")
	s.layer(voices(rng, 2.3, 26, (110, 260), [(700, 1700), (600, 1000)], 0.05), 0.05, db=-1, pan=0.25, label="Yeah R")
	s.layer(claps(rng, 2.4, 60), 0.1, db=-8, label="Claps")
	s.layer(colored(nsamp(2.4), rng, -0.5) * env_ar(nsamp(2.4), 0.2, 1.2), db=-14, fx=[band_fx(400, 4000)], label="Roar")
	s.bus(gym(22, 1.8), comp(-18, 3, 10, 200))


def band_fx(lo: float, hi: float) -> tuple:
	return eq(BAND_PASS, math.sqrt(lo * hi), math.sqrt(lo * hi) / (hi - lo))


@sfx("crowd_ooh", 1.8, takes=3, mono=False)
def crowd_ooh(s, v, rng):
	# The near-miss "ooooh": rounded vowel, rising then falling.
	s.layer(voices(rng, 1.6, 30, (120, 240), [(320, 800), (380, 900)], -0.18, 0.08), db=0, pan=-0.1, label="Ooh")
	s.layer(voices(rng, 1.6, 22, (120, 240), [(350, 850)], -0.15, 0.1), 0.03, db=-2, pan=0.2, label="Ooh 2")
	s.bus(gym(22, 1.8))


@sfx("crowd_groan", 1.8, takes=2, mono=False)
def crowd_groan(s, v, rng):
	s.layer(voices(rng, 1.6, 28, (100, 200), [(650, 1100), (600, 1000)], -0.25, 0.1), db=0, label="Aww")
	s.bus(gym(22, 1.8))


@sfx("crowd_murmur", period=8.0, mono=False)
def crowd_murmur(s, v, rng):
	# Background crowd for the match: steady chatter with the odd shout, seamless 8 s loop.
	L = 24.0
	chat = np.zeros(nsamp(L))
	for _ in range(60):
		d = rng.uniform(0.3, 1.2)
		w = voices(rng, d, 1, (100, 260), [(700, 1200), (500, 1700), (400, 900), (600, 2000)], rng.uniform(-0.1, 0.1), 0.0)
		start = rng.uniform(0, 8.0 - d)
		for k in range(3):
			i = int((start + k * 8.0) * SR)
			chat[i:i + len(w)] += w * 0.5
	s.layer(chat, db=0, fx=[lp(3500)], label="Chatter")
	s.layer(fft_band(colored(nsamp(L), rng, -1.0), 150, 2500), db=-10, label="Room")
	s.bus(gym(30, 2.0))


# --- Ambience loops -----------------------------------------------------------------------------------

@sfx("amb_gym", period=10.0, mono=False)
def amb_gym(s, v, rng):
	L = 30.0
	tone = fft_band(colored(nsamp(L), rng, -1.2), 40, 3000)
	hum = harmonic(tvec(L), 60, [0.4, 0.2, 0.1], rng) * 0.05
	s.layer(tone + hum, db=0, label="Room tone")
	far = np.zeros(nsamp(L))
	for k in range(3):
		for _ in range(3):
			st = rng.uniform(0, 9.5)
			b = ball_hit(rng, 0.4, 4000, 120)
			i = int((st + k * 10) * SR)
			far[i:i + len(b)] += b * 0.3
	s.layer(far, db=-18, fx=[lp(2500)], label="Distant balls")
	s.bus(gym(40, 2.4))


@sfx("amb_beach", period=10.0, mono=False)
def amb_beach(s, v, rng):
	L = 30.0
	n = nsamp(L)
	t = np.arange(n) / SR
	surf_env = 0.35 + 0.65 * np.clip(np.sin(2 * np.pi * t / 10.0) * 0.5 + 0.5, 0, 1) ** 2
	surf = fft_band(colored(n, rng, -0.8), 120, 7000) * surf_env
	wind = fft_band(colored(n, rng, -1.5), 60, 1500) * 0.4
	s.layer(surf, db=0, label="Surf")
	s.layer(wind, db=-8, label="Wind")
	gulls = np.zeros(n)
	for k in range(3):
		st = rng.uniform(1, 8)
		for j in range(rng.integers(2, 4)):
			d = 0.25
			tt = tvec(d)
			f = 1500 + 900 * np.sin(np.pi * tt / d)
			call = formants(glottal(f / 2, rng, 0.02, 0.1, 0.5), ((1800, 200), (3200, 300))) * env_ar(len(tt), 0.02, 0.1)
			i = int((st + j * 0.3 + k * 10) * SR)
			gulls[i:i + len(call)] += call * 0.4
	s.layer(gulls, db=-14, fx=[hp(800)], label="Gulls")
	s.bus(beach(4))


@sfx("amb_warehouse", period=10.0, mono=False)
def amb_warehouse(s, v, rng):
	L = 30.0
	hum = harmonic(tvec(L), 50, [0.5, 0.35, 0.15, 0.1], rng) * 0.08
	air = fft_band(colored(nsamp(L), rng, -1.0), 80, 2000)
	clank = np.zeros(nsamp(L))
	for k in range(3):
		st = rng.uniform(1, 8)
		c = modal(1.5, [(310, 1.0, 1.2), (742, 0.6, 0.8), (1530, 0.3, 0.5)], rng)
		i = int((st + k * 10) * SR)
		clank[i:i + len(c)] += c * 0.25
	s.layer(air + hum, db=0, label="Air handler")
	s.layer(clank, db=-16, fx=[lp(3000)], label="Distant clank")
	s.bus(warehouse(40, 3.0))


@sfx("loading_loop", period=8.0, mono=False)
def loading_loop(s, v, rng):
	# A soft airy pad (two detuned fifths) with slow shimmer, for the loading screen.
	L = 24.0
	t = tvec(L)
	pad = np.zeros(len(t))
	for m in [50, 57, 62, 69]:
		f = 440 * 2 ** ((m - 69) / 12)
		pad += np.sin(2 * np.pi * f * t) * (0.6 + 0.4 * np.sin(2 * np.pi * t / 8.0 + m)) + 0.5 * np.sin(2 * np.pi * f * 1.003 * t)
	s.layer(pad, db=0, fx=[lp(2200)], label="Pad")
	s.layer(fft_band(colored(len(t), rng, -0.5), 3000, 9000) * 0.2, db=-14, label="Air")
	s.bus(plate(35, 3.0))


# --- Training -----------------------------------------------------------------------------------------

@sfx("target_hit", 0.6, takes=3)
def target_hit(s, v, rng):
	board = modal(0.5, [(520, 1.0, 0.25), (1240, 0.5, 0.15), (2310, 0.3, 0.08)], rng)
	s.layer(ball_hit(rng, 0.4, 7000, 150), db=-3, label="Ball")
	s.layer(board, db=0, label="Board")
	s.layer(modal(0.8, [(1318.5, 0.6, 0.6), (2637, 0.3, 0.3)], rng), 0.03, db=-10, label="Ding")
	s.bus(gym(12))


@sfx("machine_fire", 0.6, takes=2)
def machine_fire(s, v, rng):
	s.layer(knock(0.3, 0.04, 900, rng, f0=70), db=0, label="Thoomp")
	s.layer(burst(0.25, 0.08, 600, 5000, rng, -0.5), db=-6, label="Air")
	s.bus(gym(12))


# --- UI ---------------------------------------------------------------------------------------------

def tick(rng, f: float, dur: float = 0.04) -> np.ndarray:
	t = tvec(dur)
	return np.sin(2 * np.pi * f * t) * np.exp(-t / (dur * 0.25)) + burst(dur, dur * 0.1, 2000, 12000, rng) * 0.3


def bell(rng, midi: float, dur: float, bright: float = 0.35) -> np.ndarray:
	f = 440 * 2 ** ((midi - 69) / 12)
	return modal(dur, [(f, 1.0, dur * 0.8), (f * 2.0, bright, dur * 0.4), (f * 3.01, bright * 0.5, dur * 0.25)], rng)


@sfx("ui_hover", 0.1)
def ui_hover(s, v, rng):
	s.layer(tick(rng, 2600, 0.035), db=0, label="Tick")
	s.bus(close(2))


@sfx("ui_click", 0.15)
def ui_click(s, v, rng):
	s.layer(tick(rng, 1800, 0.05), db=0, label="Click")
	s.layer(tick(rng, 900, 0.06), 0.015, db=-6, label="Body")
	s.bus(close(3))


@sfx("ui_back", 0.15)
def ui_back(s, v, rng):
	s.layer(tick(rng, 1200, 0.05), db=0, label="Back")
	s.bus(close(3))


@sfx("ui_open", 0.35)
def ui_open(s, v, rng):
	s.layer(whoosh_src(rng, 0.25, 600, 3500, 1.4, 0.5), db=-2, label="Up")
	s.layer(tick(rng, 2200, 0.04), 0.18, db=-8, label="Tick")
	s.bus(close(4))


@sfx("ui_close", 0.3)
def ui_close(s, v, rng):
	s.layer(whoosh_src(rng, 0.22, 3000, 700, 1.4, 0.5), db=-2, label="Down")
	s.bus(close(4))


@sfx("ui_coin", 0.5, takes=3)
def ui_coin(s, v, rng):
	f = rng.uniform(2300, 2500)
	coin = modal(0.45, [(f, 1.0, 0.35), (f * 1.52, 0.5, 0.25), (f * 2.4, 0.3, 0.15)], rng)
	s.layer(coin, db=0, label="Coin")
	s.bus(plate(14, 0.8))


@sfx("ui_level_up", 1.6, mono=False)
def ui_level_up(s, v, rng):
	for i, m in enumerate([72, 76, 79, 84]):
		s.layer(bell(rng, m, 1.0), i * 0.08, db=-1 - i * 0.5, pan=-0.3 + 0.2 * i, label="Bell")
	s.layer(whoosh_src(rng, 0.5, 800, 6000, 1.2, 0.7), 0.0, db=-12, label="Rise")
	s.bus(plate(26, 1.8))


@sfx("ui_promote", 2.4, mono=False)
def ui_promote(s, v, rng):
	for i, m in enumerate([60, 67, 72, 76, 79, 84]):
		s.layer(bell(rng, m, 1.6, 0.4), i * 0.07, db=-2, pan=-0.5 + 0.2 * i, label="Bell")
	t = tvec(1.6)
	sub_ = np.sin(2 * np.pi * 65.4 * t) * env_ar(len(t), 0.05, 1.0)
	s.layer(sub_, 0.0, db=-6, label="Sub")
	s.bus(plate(30, 2.2))


@sfx("ui_demote", 1.6, mono=False)
def ui_demote(s, v, rng):
	for i, m in enumerate([69, 65, 62, 57]):
		s.layer(bell(rng, m, 1.0, 0.25), i * 0.12, db=-2, label="Bell")
	s.bus(plate(24, 1.6))


@sfx("ui_toast", 0.8)
def ui_toast(s, v, rng):
	s.layer(bell(rng, 81, 0.6), 0.0, db=0, label="Ding")
	s.layer(bell(rng, 88, 0.6), 0.07, db=-3, label="Ding 2")
	s.bus(plate(18, 1.0))


@sfx("ui_success", 0.8)
def ui_success(s, v, rng):
	s.layer(bell(rng, 76, 0.6), 0.0, db=0, label="Ding")
	s.layer(bell(rng, 83, 0.7), 0.09, db=-1, label="Ding 2")
	s.bus(plate(18, 1.0))


@sfx("ui_equip", 0.4, takes=2)
def ui_equip(s, v, rng):
	s.layer(burst(0.08, 0.02, 800, 6000, rng, -0.5), db=-2, label="Cloth")
	s.layer(tick(rng, 1500, 0.06), 0.03, db=-4, label="Clack")
	s.bus(close(4))


@sfx("ui_purchase", 1.2, mono=False)
def ui_purchase(s, v, rng):
	for i in range(5):
		f = rng.uniform(2200, 2700)
		c = modal(0.4, [(f, 1.0, 0.3), (f * 1.5, 0.5, 0.2)], rng)
		s.layer(c, 0.04 * i, db=-4, pan=rng.uniform(-0.5, 0.5), label="Coin")
	s.layer(bell(rng, 84, 0.9), 0.22, db=-2, label="Chime")
	s.bus(plate(20, 1.2))


# --- Offline rendering ------------------------------------------------------------------------------

def _fx_apply(x: np.ndarray, plugin: str, p: dict) -> np.ndarray:
	"""numpy stand-ins for the SoundCraft inserts (x: samples x channels)."""
	if plugin == "eq_1band":
		kind = {PEAK: "peak", HIGH_PASS: "highpass", LOW_PASS: "lowpass", BAND_PASS: "bandpass"}.get(p["type"], "peak")
		if p["type"] in (LOW_SHELF, HIGH_SHELF):
			kind, p = "peak", dict(p, q=0.5)
		b, a = rbj(kind, p["freq"], p["q"], p.get("gain", 0.0))
		return lfilter(b, a, x, axis=0)
	if plugin == "saturator":
		drive = 10 ** (p["drive"] / 20)
		y = np.tanh(x * drive) / np.tanh(drive)
		y = butter_f(y.T, "lowpass", min(p.get("tone", 20000), SR * 0.45)).T if p.get("tone", 20000) < 19000 else y
		m = p.get("mix", 100) / 100
		return x * (1 - m) + y * m
	if plugin == "compressor":
		env = np.abs(x).max(axis=1)
		rel = math.exp(-1 / (SR * p["release"] / 1000))
		env = lfilter([1 - rel], [1, -rel], env)
		lvl = 20 * np.log10(env + 1e-9)
		over = np.maximum(lvl - p["threshold"], 0)
		gain = 10 ** ((-over * (1 - 1 / p["ratio"]) + p.get("makeup", 0)) / 20)
		return x * gain[:, None]
	if plugin in ("room_reverb", "plate_reverb"):
		dec = p["decay"]
		pre = nsamp(p.get("pre_delay", 5) / 1000)
		ln = nsamp(dec * 1.5) + pre
		rng = np.random.default_rng(7)
		t = np.arange(ln) / SR
		ir = np.stack([colored(ln, rng, -0.3) for _ in range(2)], 1) * np.exp(-6.91 * t / dec)[:, None]
		ir[:pre] = 0
		ir = butter_f(ir.T, "lowpass", min(p.get("damping", 6000), SR * 0.45)).T
		ir = butter_f(ir.T, "highpass", max(p.get("low_cut", 20), 20)).T
		ir /= np.sqrt(np.sum(ir ** 2, axis=0, keepdims=True))
		wet = np.stack([fftconvolve(x[:, c % x.shape[1]], ir[:, c])[:len(x)] for c in range(2)], 1)
		dry = x if x.shape[1] == 2 else np.repeat(x, 2, 1)
		m = p["mix"] / 100
		return dry * (1 - m * 0.5) + wet * m * 0.5
	if plugin == "mod_delay":
		d = nsamp(p["time"] / 1000)
		y = x.copy()
		for k in range(1, 6):
			g = (p["feedback"] / 100) ** (k - 1) * p["mix"] / 100
			if d * k < len(x) and g > 0.01:
				y[d * k:] += x[:-d * k] * g
		return y
	return x


class OfflineSound:
	"""Same interface as Sound, rendered here with numpy (no SoundCraft session): layers with their
	inserts, level and pan, then the bus effects. Used with --offline."""

	def __init__(self, sc, name: str, length: float) -> None:
		self.name = name
		self.length = length
		self.mix = np.zeros((nsamp(length + 2.0), 2))
		self._bus = []

	def layer(self, x: np.ndarray, start: float = 0.0, *, db: float = 0.0, fx=(), pan: float = 0.0,
			label: str = "Layer") -> None:
		x = np.array(x, float)
		peak = np.max(np.abs(x))
		if not np.isfinite(peak) or peak == 0:
			raise ValueError(f"{self.name}: silent or invalid layer {label}")
		fade = min(nsamp(0.005), len(x))
		x[-fade:] *= np.cos(np.linspace(0, np.pi / 2, fade))
		y = (x / peak * 0.5)[:, None]
		for plugin, params in fx:
			y = _fx_apply(y, plugin, params)
		y = y[:, 0] * 10 ** (db / 20)
		a = (pan + 1) * math.pi / 4
		i = nsamp(start)
		m = min(len(y), len(self.mix) - i)
		self.mix[i:i + m, 0] += y[:m] * math.cos(a) * math.sqrt(2)
		self.mix[i:i + m, 1] += y[:m] * math.sin(a) * math.sqrt(2)

	def drums(self, *a, **k) -> None:
		raise NotImplementedError("Drum Synth layers need SoundCraft")

	def bus(self, *fx) -> None:
		self._bus += list(fx)

	def bounce(self, session) -> np.ndarray:
		y = self.mix
		for plugin, params in self._bus:
			y = _fx_apply(y, plugin, params)
		return y[:nsamp(self.length)]


# --- Finishing ------------------------------------------------------------------------------------

def finish(x: np.ndarray, mono: bool, period: float | None) -> np.ndarray:
	"""DC removal, loop slicing or tail trim, mono fold and peak normalisation."""
	x = sosfilt(butter(2, 18, "highpass", fs=SR, output="sos"), x, axis=0)
	if period:
		p = nsamp(period)
		xf = nsamp(0.25)
		y = x[p:2 * p].copy()
		w = np.sin(np.linspace(0, np.pi / 2, xf))[:, None] ** 2
		y[:xf] = x[p:p + xf] * w + x[2 * p:2 * p + xf] * (1 - w)
	else:
		level = np.max(np.abs(x), axis=1)
		above = np.nonzero(level > level.max() * 10 ** (-60 / 20))[0]
		end = min(len(x), above[-1] + nsamp(0.03))
		y = x[:end].copy()
		fade = min(nsamp(0.015), end // 4)
		y[-fade:] *= np.cos(np.linspace(0, np.pi / 2, fade))[:, None]
		y[:nsamp(0.0005)] *= np.linspace(0, 1, nsamp(0.0005))[:, None]
	if mono:
		y = y.mean(axis=1, keepdims=True)
	return y / np.max(np.abs(y)) * 10 ** (PEAK_DBFS / 20)


def loudness(y: np.ndarray) -> float:
	"""Short-term loudness in dB: the loudest 100 ms RMS window after an approximate K-weighting
	(2nd-order 60 Hz high-pass, +4 dB shelf above ~1.5 kHz)."""
	m = y.mean(axis=1) if y.ndim > 1 else y
	m = butter_f(m, "highpass", 60)
	b, a = rbj("peak", 4000, 0.5, 4.0)
	m = lfilter(b, a, m)
	w = nsamp(0.1)
	if len(m) < w:
		m = np.pad(m, (0, w - len(m)))
	power = np.convolve(m ** 2, np.ones(w) / w, "valid")
	return 10 * math.log10(power.max() + 1e-12)


def stats(path: Path, loop: bool) -> dict:
	x = read_wav(path)
	m = x.mean(axis=1)
	d = {"file": path.name, "seconds": round(len(x) / SR, 3), "channels": x.shape[1],
		"peak_db": round(20 * math.log10(np.max(np.abs(x)) + 1e-12), 2),
		"rms_db": round(20 * math.log10(np.sqrt(np.mean(m ** 2)) + 1e-12), 2),
		"clipped": int(np.sum(np.abs(x) >= 0.999))}
	if loop:
		steps = np.abs(np.diff(m))
		d["seam_step"] = round(float(abs(m[0] - m[-1]) / (np.percentile(steps, 99) + 1e-12)), 3)
	return d


def take_stems(name: str, takes: int) -> list[str]:
	return [name] + [f"{name}_{k}" for k in range(2, takes + 1)]


def build(sc: SoundCraft, name: str, sessions: Path | None) -> list[dict]:
	"""Builds every take of a sound. Takes are loudness-matched to the quietest one, so a random
	pick never jumps in level."""
	r = RECIPES[name]
	finished = []
	for take, stem in enumerate(take_stems(name, r["takes"])):
		rng = np.random.default_rng(list(f"{name}:{take}".encode()))
		s = (OfflineSound if sc is None else Sound)(sc, stem, r["length"])
		r["fn"](s, take, rng)
		raw = s.bounce(sessions / stem / f"{stem}.scraft" if sessions else None)
		finished.append((stem, finish(raw, r["mono"], r["period"]), rng))
	quietest = min(loudness(y) for _, y, _ in finished)
	out = []
	for stem, y, rng in finished:
		path = OUT_DIR / f"{stem}.wav"
		write_wav16(path, y * 10 ** ((quietest - loudness(y)) / 20), rng, loop=bool(r["period"]))
		out.append(stats(path, bool(r["period"])))
		print(json.dumps(out[-1]), flush=True)
	return out


def report(stems: list[str], out: Path) -> None:
	"""Per file: a linear waveform over a labelled log-frequency spectrogram (ffmpeg), for
	listening-by-eye checks."""
	out.mkdir(parents=True, exist_ok=True)
	for stem in stems:
		src = OUT_DIR / f"{stem}.wav"
		subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", str(src), "-filter_complex",
			"[0:a]asplit[a][b];"
			"[a]aformat=channel_layouts=mono,showwavespic=s=1000x160:colors=0x40c0ff:scale=lin[w0];"
			"[b]aformat=channel_layouts=mono,showspectrumpic=s=1000x300:legend=1:scale=log:fscale=log"
			":start=30:stop=20000[s];"
			"[w0][s]scale2ref=w=iw:h=160[w][s2];[w][s2]vstack", "-frames:v", "1",
			str(out / f"{stem}.png")], check=True)


def main() -> int:
	ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
	ap.add_argument("--port", type=int, default=47123)
	ap.add_argument("--only", nargs="*", help="sound names to build (default: all)")
	ap.add_argument("--sessions", type=Path, help="also save each SoundCraft session under this folder")
	ap.add_argument("--report", type=Path, help="write a waveform/spectrogram PNG per file here")
	ap.add_argument("--keep-work", action="store_true", help=f"keep the source layers in {WORK_DIR}")
	ap.add_argument("--offline", action="store_true",
		help="render with the numpy stand-ins for SoundCraft's effects (no SoundCraft window)")
	args = ap.parse_args()
	names = args.only or list(RECIPES)
	unknown = [n for n in names if n not in RECIPES]
	if unknown:
		print(f"unknown sounds: {', '.join(unknown)}", file=sys.stderr)
		return 2
	OUT_DIR.mkdir(parents=True, exist_ok=True)
	sc = None if args.offline else SoundCraft(args.port)
	for name in names:
		build(sc, name, args.sessions)
	if args.report:
		report([st for nm in names for st in take_stems(nm, RECIPES[nm]["takes"])], args.report)
	if not args.keep_work and not args.sessions:
		shutil.rmtree(WORK_DIR, ignore_errors=True)
	return 0


if __name__ == "__main__":
	sys.exit(main())
