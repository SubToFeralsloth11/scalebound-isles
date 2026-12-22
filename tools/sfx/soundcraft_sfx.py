#!/usr/bin/env python3
"""Builds Scalebound Isles' sound effects, ambience and music in SoundCraft, into assets/sfx/.

Every sound is its own SoundCraft session. Layers are physically modelled sources rendered here
with numpy/scipy (a glottal source with jitter, shimmer and subharmonics through moving formants
for the dragon voices; modal resonators for wood, shell, bells and stone; granular noise for grass,
fire and rubble) imported as audio clips, each with SoundCraft inserts (EQ, saturator, compressor),
and every sound goes through a bus that ends in a short outdoor room or a plate.

The 32-bit float bounce is finished here: DC removed, tail trimmed with a short fade, folded to
mono (except the hatch, ambience and music), resampled to 22.05 kHz (32 kHz for the brightest
one-shots) and written as 16-bit PCM (TPDF dithered).
One-shots are peak-normalised to -1 dBFS and takes of a sound are loudness-matched. Loops are set to
-20 LUFS and carry a `smpl` chunk. A sound with several takes has only numbered files (name_1.wav...).

Usage: ~/.agents/bin/heavy 900 tools/sfx/build.sh [--only name ...] [--report DIR]
    (build.sh starts a headless SoundCraft and stops it afterwards)
    python3 tools/sfx/soundcraft_sfx.py --offline     # numpy stand-ins for SoundCraft's effects

Needs numpy and scipy (Pillow for --report). assets/sfx/README.md lists the files.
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
from scipy.signal import butter, fftconvolve, lfilter, resample, resample_poly, sosfilt

ROOT = Path(__file__).resolve().parents[2]
OUT_DIR = ROOT / "assets" / "sfx"
WORK_DIR = Path(tempfile.gettempdir()) / "scalebound_sfx"
SR = 48000  # sources and SoundCraft sessions
# Delivery rates, chosen for download size: 22.05 kHz unless a one-shot has audible content above
# 10.5 kHz (more than BRIGHT_DB of its energy), which keeps 32 kHz.
LOW_SR = 22050
BRIGHT_SR = 32000
BRIGHT_DB = -25.0
LOOP_LUFS = -20.0
TRIM_DB = -50.0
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


def plate(mix: float, decay: float = 1.5, damping: float = 8000.0, pre_delay: float = 10.0) -> tuple:
	return ("plate_reverb", {"mix": mix, "decay": decay, "damping": damping, "pre_delay": pre_delay})


def delay(ms: float, feedback: float, mix: float, lpf: float = 6000.0) -> tuple:
	return ("mod_delay", {"time": ms, "feedback": feedback, "mix": mix, "lpf": lpf})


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


def write_wav16(path: Path, x: np.ndarray, rng: np.random.Generator, sr: int, loop: bool = False) -> None:
	"""16-bit PCM with TPDF dither; loops get a `smpl` chunk (forward loop over the whole file)."""
	x = np.atleast_2d(np.asarray(x, float).T).T
	frames, ch = x.shape
	tpdf = (rng.random(x.shape) - rng.random(x.shape))
	pcm = np.clip(np.round(x * 32767 + tpdf), -32768, 32767).astype("<i2").tobytes()
	fmt = struct.pack("<HHIIHH", 1, ch, sr, sr * ch * 2, ch * 2, 16)
	chunks = b"fmt " + struct.pack("<I", len(fmt)) + fmt
	chunks += b"data" + struct.pack("<I", len(pcm)) + pcm + (b"\0" if len(pcm) % 2 else b"")
	if loop:
		smpl = struct.pack("<9I", 0, 0, round(1e9 / sr), 60, 0, 0, 0, 1, 0)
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
# RECIPES: name -> dict(length, takes, mono, period). `period` marks a seamless loop; its recipe
# renders three periods and the middle one is kept.

RECIPES: dict = {}


def sfx(name: str, length: float = 0.0, *, takes: int = 1, mono: bool = True,
		period: float | None = None):
	def register(fn):
		RECIPES[name] = {"length": length if period is None else period * 3, "takes": takes,
			"mono": mono, "period": period, "fn": fn}
		return fn
	return register


# --- Envelopes and shared sources -----------------------------------------------------------------

def curve(n: int, pts, glide: float = 0.02) -> np.ndarray:
	"""Breakpoints [(fraction of the length, value), ...] as a smoothed per-sample curve."""
	x = np.array([p[0] for p in pts]) * (n - 1)
	y = np.interp(np.arange(n), x, [p[1] for p in pts])
	k = min(nsamp(glide), max(1, n // 4))
	if k > 1:
		y = np.convolve(np.pad(y, (k // 2, k - 1 - k // 2), "edge"), np.ones(k) / k, "valid")
	return y


def norm(x: np.ndarray) -> np.ndarray:
	return x / (np.max(np.abs(x)) or 1.0)


def noise(dur: float, rng, lo: float, hi: float, slope: float = 0.0) -> np.ndarray:
	return norm(colored(nsamp(dur), rng, slope, lo, hi))


def clicks(dur: float, rng, times, lo: float = 1500, hi: float = 6000) -> np.ndarray:
	"""Wet mouth detail: tongue and lip separations, each a tiny cluster of saliva snaps."""
	out = np.zeros(nsamp(dur))
	for t in times:
		for _ in range(rng.integers(2, 5)):
			i = nsamp(max(0.0, t + rng.uniform(0, 0.018)))
			m = nsamp(rng.uniform(0.001, 0.004))
			g = biquad(rng.standard_normal(m) * np.exp(-np.arange(m) / (m * 0.2)), "bandpass",
				rng.uniform(lo, hi), rng.uniform(3, 8))
			k = min(m, len(out) - i)
			if k > 0:
				out[i:i + k] += g[:k] * rng.uniform(0.3, 1.0)
	return norm(out)


def voice(rng, dur: float, f0, F, *, bw=(110, 150, 240, 400), breath: float = 0.2,
		jitter: float = 0.015, shimmer: float = 0.1, sub_: float = 0.0, rough: float = 0.0,
		oq: float = 0.6, env=None, trill: float = 0.0, trill_rate: float = 24.0,
		vib: float = 0.0, vib_rate: float = 6.0) -> np.ndarray:
	"""A living animal voice. Glottal pulses (jitter, shimmer, period-doubling subharmonics,
	chaotic roughness) plus aspiration that pulses with the glottis, through a moving vocal tract
	(Klatt formant cascade). f0: breakpoints (frac, Hz). F: breakpoints (frac, (F1, F2, F3, F4))."""
	n = nsamp(dur)
	t = np.arange(n) / SR
	pitch = curve(n, f0, 0.025)
	pitch = pitch * 2 ** (0.45 * smooth(n, rng, 9) / 12)
	pitch *= 2 ** (vib * np.sin(2 * np.pi * vib_rate * t + smooth(n, rng, 3)) / 12)
	tph = np.cumsum(trill_rate * (1 + 0.12 * smooth(n, rng, 5))) / SR
	roll = 0.5 + 0.5 * np.cos(2 * np.pi * tph)
	pitch *= 2 ** (trill * 2.2 * (roll - 0.5) / 12)
	phase = np.cumsum(pitch * (1 + jitter * smooth(n, rng, 60))) / SR
	p = phase % 1.0
	tp, tn = oq * 0.68, oq * 0.32
	g = np.where(p < tp, 0.5 * (1 - np.cos(np.pi * p / tp)),
		np.where(p < tp + tn, np.cos(np.pi * (p - tp) / (2 * tn)), 0.0))
	cyc = np.floor(phase).astype(int)
	amp = np.clip(1 + shimmer * rng.standard_normal(cyc.max() + 2), 0.15, None)
	amp[1::2] *= 1 - sub_
	amp[2::3] *= 1 - sub_ * 0.5
	g = g * amp[cyc]
	d = norm(np.diff(g, prepend=0.0))
	if rough:
		d *= np.clip(1 + rough * 1.4 * smooth(n, rng, 75), 0.05, None)
	asp = colored(n, rng, -0.4, 250, 9000)
	asp = asp / 4 * (0.35 + 0.65 * g / (g.max() or 1.0))
	src = norm(d) * (1 - breath * 0.6) + asp * breath * 0.9
	src *= 1 - trill * 0.85 * (1 - roll)
	cols = []
	for k in range(4):
		cols.append(curve(n, [(a, fs[k]) for a, fs in F], 0.035) * (1 + 0.03 * smooth(n, rng, 11)))
	y = formants(src, list(zip(cols, bw)))
	y = butter_f(y, "highpass", max(45.0, min(f0_[1] for f0_ in f0) * 0.6))
	e = curve(n, env or [(0, 0), (0.08, 1), (0.7, 0.8), (1, 0)], 0.008)
	return norm(y * e * np.clip(1 + 0.18 * smooth(n, rng, 14), 0.3, None))


def air(rng, dur: float, F, env, *, bw=(200, 300, 500, 800), flutter: float = 0.0,
		rate: float = 30.0, lo: float = 120, hi: float = 10000) -> np.ndarray:
	"""Turbulent breath through nose or mouth; `flutter` rattles soft tissue at `rate` Hz."""
	n = nsamp(dur)
	src = colored(n, rng, -0.6, lo, hi)
	if flutter:
		ph = np.cumsum(rate * (1 + 0.15 * smooth(n, rng, 8))) / SR
		src *= 1 - flutter + flutter * np.exp(-((ph % 1.0) - 0.3) ** 2 / 0.02) * 2.2
	y = np.zeros(n)
	for k, width in enumerate(bw):
		fc = curve(n, [(a, fs[k]) for a, fs in F], 0.03)
		y += tv_filter(src, "bandpass", fc, float(np.mean(fc)) / width) * (1.0, 0.8, 0.55, 0.35)[k]
	y += 0.08 * src
	return norm(y * curve(n, env, 0.006) * np.clip(1 + 0.25 * smooth(n, rng, 18), 0.2, None))


def whoosh(rng, dur: float, f0: float, f1: float, q: float = 1.2, peak: float = 0.5,
		width: float = 0.22) -> np.ndarray:
	n = nsamp(dur)
	t = np.arange(n) / SR
	fc = f0 * (f1 / f0) ** (t / dur)
	x = tv_filter(colored(n, rng, -0.6, 60, 14000), "bandpass", fc, q)
	e = np.exp(-((t / dur - peak) / width) ** 2) * np.clip((dur - t) / 0.03, 0, 1) * np.clip(t / 0.01, 0, 1)
	return norm(x * e)


def rustle(rng, dur: float, rate: float, lo: float = 2000, hi: float = 9000, env=None) -> np.ndarray:
	"""Grass and leaves: many soft grains over a little swish."""
	n = nsamp(dur)
	x = crackle(dur, rng, rate, rate, lo, hi, 1.6) + 0.25 * colored(n, rng, -0.5, lo * 0.6, hi)
	return norm(x * curve(n, env or [(0, 0), (0.15, 1), (0.6, 0.5), (1, 0)], 0.005))


def wood(rng, f: float, dur: float = 0.25, t60: float = 0.12) -> np.ndarray:
	"""A struck wooden block or board: inharmonic modes plus the contact tick."""
	body = modal(dur, [(f * r * rng.uniform(0.98, 1.02), a, t60 * d) for r, a, d in
		[(1, 1.0, 1.0), (2.57, 0.5, 0.6), (4.21, 0.28, 0.4), (6.7, 0.12, 0.25)]], rng)
	return norm(mix((norm(body), 1.0), (burst(0.02, 0.0018, 700, 7000, rng), 0.25)))


def bell(rng, midi: float, dur: float, bright: float = 0.3, t60: float | None = None) -> np.ndarray:
	f = hz(midi)
	t = t60 or dur * 0.9
	x = modal(dur, [(f, 1.0, t), (f * 1.002, 0.5, t), (f * 2.0, bright * 0.6, t * 0.5),
		(f * 2.76, bright, t * 0.35), (f * 5.4, bright * 0.25, t * 0.18)], rng)
	return norm(x * np.clip((dur - tvec(dur)) / 0.05, 0, 1))


def glass(rng, midi: float, dur: float) -> np.ndarray:
	"""A thin glassy scale tapping: bright inharmonic partials, detuned pairs that shimmer."""
	f = hz(midi)
	parts = []
	for r, a, d in [(1, 1.0, 1.0), (2.32, 0.45, 0.6), (4.25, 0.2, 0.35)]:
		parts += [(f * r, a, dur * 0.9 * d), (f * r * 1.004, a * 0.6, dur * 0.8 * d)]
	return norm(mix((norm(modal(dur, parts, rng)), 1.0), (burst(0.01, 0.001, 3000, 11000, rng), 0.12)))


def hz(midi: float) -> float:
	return 440 * 2 ** ((midi - 69) / 12)


def shimmer_cloud(rng, dur: float, midis, count: int, t60: float = 0.5) -> np.ndarray:
	out = np.zeros(nsamp(dur))
	for i in range(count):
		g = glass(rng, float(rng.choice(midis)), min(t60, dur))
		at_ = (i + rng.uniform(0, 0.8)) * (dur - t60) / count
		j = nsamp(max(at_, 0))
		m = min(len(g), len(out) - j)
		if m > 0:
			out[j:j + m] += g[:m] * rng.uniform(0.25, 1.0)
	return norm(out)


def nature(mixv: float = 7.0) -> tuple:
	"""Outdoor farm air: a short soft reflection."""
	return room(mixv, 0.4, 25, 5500, 6, 180)


# --- Dragon voices --------------------------------------------------------------------------------
# A medium-sized young dragon: a vocal tract like a dog's or a big parrot's. The game pitch-shifts
# these 0.7-1.5x.

def vox(s, x, *, db: float = 0.0, start: float = 0.0, label: str = "Voice", low: float = 70,
		high: float = 9000) -> None:
	s.layer(x, start, db=db, fx=[hp(low), lp(high), sat(3, 12000, 30)], label=label)


def throat(s, *extra) -> None:
	s.bus(*extra, comp(-18, 2.5, 4, 90), room(6, 0.35, 18, 6000, 3, 200))


@sfx("chirp", 0.7, takes=3)
def chirp(s, v, rng):
	k = (1.0, 1.12, 0.93)[v]
	parts = [[(0.0, 0.2), (0.22, 0.26)], [(0.0, 0.42)], [(0.0, 0.12), (0.15, 0.13), (0.31, 0.2)]][v]
	for i, (st, d) in enumerate(parts):
		up = k * (1 + 0.1 * i)
		x = voice(rng, d, [(0, 420 * up), (0.45, 760 * up), (1, 960 * up if i else 640 * up)],
			[(0, (650, 1700, 3100, 4300)), (0.5, (950, 2200, 3400, 4600)), (1, (700, 2500, 3500, 4700))],
			breath=0.22, sub_=0.1, trill=0.75, trill_rate=rng.uniform(24, 30), oq=0.55,
			env=[(0, 0), (0.12, 1), (0.7, 0.85), (1, 0)])
		vox(s, x, start=st, db=-1.5 * (i == 0))
		s.layer(clicks(0.06, rng, [0.004]), st, db=-19, label="Tongue")
	throat(s)


@sfx("coo", 1.2, takes=3)
def coo(s, v, rng):
	k = (1.0, 0.92, 1.08)[v]
	d = (0.85, 1.0, 0.95)[v]
	shape = [[(0, 270), (0.35, 410), (1, 290)], [(0, 300), (0.25, 390), (0.5, 340), (0.7, 430), (1, 280)],
		[(0, 250), (0.6, 400), (1, 350)]][v]
	x = voice(rng, d, [(a, f * k) for a, f in shape],
		[(0, (320, 900, 2500, 3600)), (0.4, (680, 1200, 2700, 3800)), (0.75, (450, 900, 2600, 3700)),
		(1, (330, 850, 2500, 3600))], breath=0.42, sub_=0.08, trill=0.5, trill_rate=23, oq=0.72,
		vib=0.4, env=[(0, 0), (0.18, 0.9), (0.34, 0.45), (0.58, 1), (0.85, 0.5), (1, 0)])
	vox(s, x, high=6500)
	s.layer(air(rng, d, [(0, (500, 1200, 2600, 4000)), (1, (400, 1000, 2400, 3800))],
		[(0, 0), (0.4, 1), (1, 0)]), db=-22, label="Breath")
	s.layer(clicks(0.1, rng, [0.01, 0.06]), db=-21, label="Mouth")
	throat(s)


@sfx("purr", period=3.0)
def purr(s, v, rng):
	# Cat-like purr: the larynx claps ~26 times a second on both breaths, each clap ringing the chest.
	L = 3.0
	one = np.zeros(nsamp(L))
	for start, dur, rate, level, open_ in [(0.0, 1.35, 27.3, 0.72, 1.12), (1.45, 1.5, 24.7, 1.0, 1.0)]:
		t = start
		while t < start + dur - 0.02:
			t += (1 / rate) * rng.uniform(0.95, 1.05)
			m = nsamp(0.05)
			tt = np.arange(m) / SR
			hit = colored(m, rng, -0.8, 40, 5000) * np.exp(-tt / 0.006) * np.clip(tt / 0.002, 0, 1)
			hit = norm(biquad(hit, "peak", 130 * open_, 2.5, 13))
			ring = modal(0.05, [(68, 0.5, 0.06), (135 * open_, 1.0, 0.05), (310 * open_, 0.35, 0.03),
				(720, 0.1, 0.02)], rng)
			g = np.clip(np.sin(np.pi * (t - start) / dur), 0, 1) ** 0.45 * level * rng.uniform(0.8, 1.1)
			i = nsamp(t)
			k = min(m, len(one) - i)
			one[i:i + k] += (hit + norm(ring) * 0.8)[:k] * g
	breath = norm(fft_band(colored(nsamp(L), rng, -0.8), 200, 3500))
	e = curve(nsamp(L), [(0, 0.05), (0.22, 0.7), (0.45, 0.08), (0.5, 0.06), (0.73, 1), (0.98, 0.08), (1, 0.05)])
	am = norm(np.convolve(np.abs(one), np.ones(nsamp(0.012)) / nsamp(0.012), "same"))
	s.layer(np.tile(one, 3), db=0, fx=[hp(45), lp(4500), sat(5, 8000, 40)], label="Claps")
	s.layer(np.tile(breath * e * (0.35 + am), 3), db=-13, label="Breath")
	s.bus(comp(-20, 2.5, 8, 150), room(5, 0.3, 15, 5000, 2, 80))


@sfx("grumble", 1.3, takes=3)
def grumble(s, v, rng):
	k = (1.0, 0.9, 1.1)[v]
	d = (0.8, 0.95, 0.65)[v]
	shape = [[(0, 105), (0.3, 135), (1, 82)], [(0, 90), (0.2, 120), (0.45, 92), (0.65, 128), (1, 80)],
		[(0, 120), (0.4, 145), (1, 90)]][v]
	x = voice(rng, d, [(a, f * k) for a, f in shape],
		[(0, (300, 850, 2300, 3400)), (0.45, (520, 1050, 2400, 3500)), (1, (280, 800, 2200, 3300))],
		bw=(90, 130, 220, 350), breath=0.3, sub_=0.4, rough=0.6, jitter=0.03, shimmer=0.2, oq=0.5,
		env=[(0, 0), (0.12, 1), (0.35, 0.7), (0.55, 1), (1, 0)])
	vox(s, x, high=5000, low=55)
	s.layer(air(rng, 0.28, [(0, (420, 1300, 2600, 4200)), (1, (300, 1000, 2300, 3800))],
		[(0, 0), (0.1, 1), (1, 0)], flutter=0.3), d * 0.86, db=-9, label="Huff")
	s.layer(clicks(0.1, rng, [0.02], 900, 3500), db=-20, label="Mouth")
	throat(s, sat(9, 6000, 60))


def snort(s, rng, start: float, d: float, db: float = 0.0, fc: float = 1.0) -> None:
	x = air(rng, d, [(0, (420 * fc, 1400 * fc, 3000 * fc, 5200)), (0.3, (360 * fc, 1150 * fc, 2600 * fc, 4600)),
		(1, (260 * fc, 850, 2100, 3900))], [(0, 0), (0.06, 1), (0.25, 0.75), (1, 0)], flutter=0.35,
		rate=rng.uniform(38, 55))
	s.layer(x, start, db=db, fx=[hp(120)], label="Nose")
	s.layer(noise(0.09, rng, 70, 320, -1) * decay(nsamp(0.09), 0.025, 0.006), start, db=db - 7, label="Puff")


@sfx("huff", 0.7, takes=3)
def huff(s, v, rng):
	if v == 2:
		snort(s, rng, 0.0, 0.14, -3, 1.1)
		snort(s, rng, 0.17, 0.3, 0)
	else:
		snort(s, rng, 0.0, (0.36, 0.45)[v], 0, (1.0, 0.85)[v])
	s.layer(clicks(0.05, rng, [0.002], 800, 3000), db=-20, label="Snot")
	throat(s)


@sfx("whine", 1.4, takes=3)
def whine(s, v, rng):
	k = (1.0, 1.1, 0.92)[v]
	d = (1.0, 1.15, 0.9)[v]
	shape = [[(0, 520), (0.35, 860), (0.6, 800), (1, 520)],
		[(0, 600), (0.18, 900), (0.34, 620), (0.45, 640), (0.65, 940), (1, 500)],
		[(0, 450), (0.55, 700), (0.75, 920), (1, 600)]][v]
	env = [(0, 0), (0.15, 0.7), (0.34, 0.1), (0.45, 0.6), (0.7, 1), (1, 0)] if v == 1 else \
		[(0, 0), (0.25, 0.7), (0.55, 1), (0.85, 0.55), (1, 0)]
	x = voice(rng, d, [(a, f * k) for a, f in shape],
		[(0, (500, 1500, 2700, 3900)), (0.5, (850, 1900, 3000, 4200)), (1, (420, 1300, 2600, 3800))],
		bw=(100, 160, 280, 450), breath=0.32, sub_=0.06, jitter=0.022, oq=0.68, vib=0.45, vib_rate=7.5,
		env=env)
	vox(s, x, high=7000, low=200)
	s.layer(air(rng, 0.25, [(0, (900, 2000, 3200, 4500)), (1, (600, 1500, 2800, 4200))],
		[(0, 0), (0.5, 1), (1, 0)]), d * 0.9, db=-19, label="Sigh")
	s.layer(clicks(0.1, rng, [0.01]), db=-22, label="Mouth")
	throat(s)


@sfx("giggle", 1.3, takes=3)
def giggle(s, v, rng):
	t = 0.0
	for i in range((6, 8, 5)[v]):
		d = rng.uniform(0.055, 0.095)
		base = (520, 600, 470)[v] * (1 + 0.45 * math.sin(math.pi * (i + 0.5) / (6, 8, 5)[v])) * rng.uniform(0.9, 1.12)
		x = voice(rng, d, [(0, base * 0.85), (0.4, base * 1.2), (1, base * 0.9)],
			[(0, (600, 1500, 2900, 4100)), (0.5, (900, 1900 + 250 * (i % 2), 3200, 4400)), (1, (650, 1600, 3000, 4200))],
			breath=0.35, sub_=0.15, rough=0.15, env=[(0, 0), (0.18, 1), (0.6, 0.7), (1, 0)])
		vox(s, x, start=t, db=-rng.uniform(0, 4), low=180)
		s.layer(clicks(0.04, rng, [0.001]), t, db=-17, label="Tongue")
		if i % 3 == 2:
			s.layer(air(rng, 0.07, [(0, (900, 2000, 3300, 4600)), (1, (800, 1800, 3100, 4400))],
				[(0, 0), (0.5, 1), (1, 0)]), t + d, db=-14, label="Gasp")
			t += 0.05
		t += d + rng.uniform(0.025, 0.055)
	throat(s)


@sfx("yawn", 2.4, takes=3)
def yawn(s, v, rng):
	k = (1.0, 0.9, 1.1)[v]
	d = (1.25, 1.45, 1.1)[v]
	s.layer(air(rng, 0.55, [(0, (400, 1200, 2500, 4000)), (1, (850, 1500, 2800, 4400))],
		[(0, 0), (0.6, 0.5), (0.85, 1), (1, 0)]), 0.0, db=-11, label="Inhale")
	x = voice(rng, d, [(0, 230 * k), (0.22, 520 * k), (0.34, 640 * k), (0.55, 300 * k), (1, 150 * k)],
		[(0, (450, 1100, 2500, 3700)), (0.3, (950, 1450, 2800, 4000)), (0.65, (750, 1200, 2600, 3800)),
		(1, (300, 900, 2300, 3500))], breath=0.45, sub_=0.2, rough=0.2, jitter=0.025, oq=0.68, vib=0.2,
		env=[(0, 0), (0.15, 0.5), (0.32, 1), (0.7, 0.5), (1, 0)])
	vox(s, x, start=0.42, low=90, high=7500)
	s.layer(clicks(0.4, rng, [0.0, 0.13, 0.28], 900, 4500), 0.42 + d - 0.05, db=-12, label="Smack")
	throat(s)


@sfx("snore", 2.9, takes=2)
def snore(s, v, rng):
	k = (1.0, 0.88)[v]
	s.layer(air(rng, 1.1, [(0, (240 * k, 800, 1900, 3400)), (1, (330 * k, 1050, 2300, 3800))],
		[(0, 0), (0.35, 0.8), (0.8, 1), (1, 0)], flutter=0.85, rate=31 * k, hi=5000), 0.0, db=0, label="In")
	rattle = voice(rng, 1.0, [(0, 62 * k), (0.6, 78 * k), (1, 66 * k)],
		[(0, (260, 750, 1900, 3200)), (1, (320, 850, 2000, 3300))], breath=0.5, rough=0.5, jitter=0.06,
		shimmer=0.3, oq=0.4, env=[(0, 0), (0.4, 0.8), (0.8, 1), (1, 0)])
	vox(s, rattle, start=0.08, db=-6, low=45, high=2500)
	s.layer(air(rng, 1.25, [(0, (480, 1150, 2500, 4200)), (1, (300, 850, 2000, 3500))],
		[(0, 0), (0.12, 1), (0.5, 0.6), (1, 0)], hi=7000), 1.35, db=-6, label="Out")
	sigh = voice(rng, 0.8, [(0, 210 * k), (1, 125 * k)], [(0, (360, 850, 2300, 3500)), (1, (300, 750, 2200, 3400))],
		breath=0.75, oq=0.75, env=[(0, 0), (0.3, 1), (1, 0)])
	vox(s, sigh, start=1.5, db=-13, high=3500)
	s.layer(clicks(0.2, rng, [0.01, 0.1], 500, 2200), 2.45, db=-19, label="Lips")
	throat(s)


@sfx("sneeze", 1.2, takes=3)
def sneeze(s, v, rng):
	k = (1.0, 1.12, 0.92)[v]
	t = 0.0
	for i in range((1, 2, 1)[v]):
		gasp = voice(rng, 0.14, [(0, 380 * k), (1, (520 + 110 * i) * k)],
			[(0, (600, 1300, 2700, 3900)), (1, (850, 1500, 2900, 4100))], breath=0.8,
			env=[(0, 0), (0.6, 1), (1, 0)])
		vox(s, gasp, start=t, db=-9 + 3 * i, low=150)
		t += 0.18
	t += (0.04, 0.02, 0.14)[v]
	s.layer(air(rng, 0.24, [(0, (1100, 2600, 4800, 7500)), (0.3, (750, 2000, 3800, 6500)), (1, (450, 1200, 2600, 4200))],
		[(0, 0), (0.02, 1), (0.2, 0.6), (1, 0)], hi=14000), t, db=0, fx=[sat(8, 10000, 50)], label="Blast")
	choo = voice(rng, 0.2, [(0, 760 * k), (1, 320 * k)], [(0, (700, 2100, 3200, 4400)), (1, (380, 950, 2500, 3600))],
		breath=0.55, sub_=0.25, rough=0.3, env=[(0, 0), (0.06, 1), (0.4, 0.6), (1, 0)])
	vox(s, choo, start=t + 0.025, db=-3, low=150)
	s.layer(clicks(0.1, rng, [0.0, 0.03], 1500, 7000), t, db=-10, label="Spray")
	snort(s, rng, t + 0.36, 0.13, -14, 1.2)
	throat(s)


@sfx("roar_small", 1.4, takes=3)
def roar_small(s, v, rng):
	k = (1.0, 0.9, 1.12)[v]
	d = (0.9, 1.05, 0.75)[v]
	def take(mul, seed_rough):
		return voice(rng, d, [(0, 200 * k * mul), (0.22, 340 * k * mul), (0.65, 290 * k * mul), (1, 170 * k * mul)],
			[(0, (450, 1150, 2400, 3500)), (0.3, (880, 1550, 2800, 4000)), (0.7, (760, 1400, 2700, 3900)),
			(1, (420, 1050, 2400, 3500))], breath=0.45, sub_=0.45, rough=seed_rough, jitter=0.035,
			shimmer=0.25, oq=0.48, env=[(0, 0), (0.1, 0.8), (0.3, 1), (0.75, 0.75), (1, 0)])
	vox(s, take(1.0, 0.65), low=110, high=9000)
	vox(s, take(1.34, 0.4), db=-11, label="Overtone", low=200)
	s.layer(air(rng, d, [(0, (700, 1600, 2900, 4500)), (0.4, (1000, 1900, 3200, 5000)), (1, (500, 1200, 2500, 4000))],
		[(0, 0), (0.25, 1), (0.8, 0.6), (1, 0)], flutter=0.3, rate=34), db=-13, label="Breath")
	s.bus(comp(-18, 3, 4, 120), sat(4, 9000, 35), room(10, 0.6, 30, 5000, 8, 150))


@sfx("roar_big", 2.9, takes=2)
def roar_big(s, v, rng):
	k = (1.0, 0.88)[v]
	d = (2.1, 2.3)[v]
	shape = [(0, 70), (0.16, 150), (0.45, 132), (0.75, 108), (1, 62)] if v == 0 else \
		[(0, 80), (0.1, 118), (0.2, 90), (0.34, 160), (0.7, 120), (1, 55)]
	F = [(0, (330, 800, 2000, 3000)), (0.2, (680, 1150, 2400, 3400)), (0.6, (600, 1050, 2300, 3300)),
		(1, (300, 720, 1900, 2900))]
	def take(mul, rough):
		return voice(rng, d, [(a, f * k * mul) for a, f in shape], F, bw=(100, 150, 260, 420), breath=0.4,
			sub_=0.5, rough=rough, jitter=0.045, shimmer=0.3, oq=0.45,
			env=[(0, 0), (0.07, 0.55), (0.2, 1), (0.65, 0.85), (0.85, 0.45), (1, 0)])
	vox(s, take(1.0, 0.75), low=50, high=8000, label="Throat")
	vox(s, take(1.52, 0.55), db=-7, low=110, label="Upper")
	vox(s, take(0.51, 0.5), db=-8, low=35, high=1500, label="Chest")
	s.layer(air(rng, d, [(0, (500, 1100, 2300, 3800)), (0.3, (800, 1500, 2900, 4800)), (1, (400, 900, 2000, 3400))],
		[(0, 0), (0.18, 1), (0.7, 0.7), (1, 0)], flutter=0.55, rate=29), db=-9, label="Breath")
	s.bus(comp(-18, 3.5, 5, 150, 2), sat(7, 8000, 45), eq(PEAK, 220, 0.9, 3), room(16, 1.3, 60, 4200, 18, 80))


@sfx("baby_squeak", 0.6, takes=3)
def baby_squeak(s, v, rng):
	k = (1.0, 1.12, 0.9)[v]
	for i, (st, d) in enumerate([[(0.0, 0.22)], [(0.0, 0.11), (0.14, 0.2)], [(0.0, 0.3)]][v]):
		x = voice(rng, d, [(0, 850 * k), (0.35, (1280 + 120 * i) * k), (1, 980 * k)],
			[(0, (900, 2400, 3900, 5200)), (0.4, (1300, 2900, 4300, 5600)), (1, (1000, 2600, 4100, 5400))],
			bw=(160, 250, 420, 600), breath=0.3, jitter=0.03, sub_=0.1, vib=0.35, vib_rate=14,
			env=[(0, 0), (0.15, 1), (0.6, 0.8), (1, 0)])
		vox(s, x, start=st, low=400, high=11000)
		s.layer(clicks(0.04, rng, [0.0], 2500, 8000), st, db=-18, label="Mouth")
	throat(s)


@sfx("yelp", 0.6, takes=3)
def yelp(s, v, rng):
	k = (1.0, 1.1, 0.9)[v]
	d = (0.24, 0.2, 0.3)[v]
	x = voice(rng, d, [(0, 430 * k), (0.22, 1020 * k), (0.55, 760 * k), (1, 500 * k)],
		[(0, (500, 1400, 2800, 4000)), (0.25, (1100, 2200, 3400, 4600)), (1, (600, 1600, 2900, 4100))],
		breath=0.3, sub_=0.2, rough=0.2, jitter=0.025, env=[(0, 0), (0.06, 1), (0.45, 0.7), (1, 0)])
	vox(s, x, low=250)
	s.layer(clicks(0.04, rng, [0.0]), db=-16, label="Mouth")
	s.layer(air(rng, 0.13, [(0, (900, 2000, 3300, 4600)), (1, (700, 1600, 3000, 4300))],
		[(0, 0), (0.3, 1), (1, 0)]), d + 0.02, db=-18, label="Breath")
	throat(s)


# --- Body -------------------------------------------------------------------------------------------

@sfx("flap", 0.55, takes=5)
def flap(s, v, rng):
	d = rng.uniform(0.3, 0.4)
	press = noise(d, rng, 45, 650, -1.2) * curve(nsamp(d), [(0, 0), (0.28, 1), (0.42, 0.55), (1, 0)])
	s.layer(press, db=0, label="Air")
	s.layer(burst(0.08, 0.016, 350, 2600, rng, -0.6), d * 0.26, db=-8, label="Membrane")
	s.layer(rustle(rng, 0.16, 350, 500, 3200), d * 0.2, db=-13, label="Leather")
	s.layer(whoosh(rng, d, 500, rng.uniform(1100, 1800), 0.9, 0.55), 0.03, db=-9, label="Tip")
	s.bus(comp(-16, 3, 3, 80), nature(5))


@sfx("whoosh_dive", 1.3, takes=3)
def whoosh_dive(s, v, rng):
	d = (0.95, 1.1, 0.85)[v]
	n = nsamp(d)
	t = np.arange(n) / SR
	x = whoosh(rng, d, 300, (2600, 2000, 3200)[v], 1.1, 0.66, 0.24)
	s.layer(x * (1 + 0.45 * smooth(n, rng, 17)).clip(0.2), db=0, label="Wind")
	buffet = noise(d, rng, 30, 280, -1) * np.exp(-((t / d - 0.65) / 0.22) ** 2)
	buffet *= 0.6 + 0.4 * np.sin(2 * np.pi * np.cumsum(14 + 8 * t / d) / SR)
	s.layer(buffet, db=-4, label="Buffet")
	s.layer(rustle(rng, d, 120, 800, 4000, [(0, 0), (0.65, 1), (1, 0)]), db=-18, label="Wing edge")
	s.bus(nature(5))


def paw(s, rng, start: float = 0.0, db: float = 0.0, weight: float = 1.0) -> None:
	s.layer(knock(0.16, 0.022 * weight, 420, rng, f0=85 / weight), start, db=db, fx=[lp(1400)], label="Pad")
	s.layer(rustle(rng, 0.13 * weight, 450, 1800, 8500, [(0, 0.2), (0.15, 1), (1, 0)]), start + 0.006,
		db=db - 11, label="Grass")


@sfx("step", 0.3, takes=5)
def step(s, v, rng):
	paw(s, rng, 0.0, 0, rng.uniform(0.9, 1.15))
	paw(s, rng, rng.uniform(0.025, 0.045), -8, 0.8)
	s.bus(nature(4))


@sfx("land", 0.9, takes=3)
def land(s, v, rng):
	paw(s, rng, 0.0, 0, 1.8)
	paw(s, rng, 0.05, -3, 1.5)
	s.layer(thump(110, 55, 0.07, 0.3), db=-4, label="Weight")
	s.layer(rustle(rng, 0.45, 600, 1500, 8000), 0.02, db=-10, label="Grass")
	s.layer(clicks(0.12, rng, [0.01, 0.06], 2500, 6000), db=-18, label="Claws")
	s.bus(comp(-16, 3), nature(6))


@sfx("roll", 1.4, takes=2)
def roll(s, v, rng):
	for i, t in enumerate([0.0, 0.2, 0.37, 0.58, 0.8]):
		paw(s, rng, t + rng.uniform(0, 0.03), -rng.uniform(0, 3) - i, rng.uniform(1.4, 2.0))
	s.layer(rustle(rng, 1.15, 500, 1200, 7500, [(0, 0), (0.1, 1), (0.35, 0.5), (0.55, 0.9), (0.8, 0.5), (1, 0)]),
		db=-7, label="Grass")
	s.layer(noise(1.1, rng, 80, 700, -1) * curve(nsamp(1.1), [(0, 0), (0.2, 1), (0.4, 0.4), (0.6, 0.9), (1, 0)]),
		db=-10, label="Body")
	s.bus(nature(6))


@sfx("shake", 1.3, takes=2)
def shake(s, v, rng):
	d = (0.95, 1.1)[v]
	t = 0.02
	i = 0
	while t < d:
		x = t / d
		g = math.sin(math.pi * min(x * 1.1, 1)) ** 0.8 + 0.1
		db = 20 * math.log10(g) - 3 * (i % 2)
		s.layer(burst(0.06, 0.012, 250, rng.uniform(2200, 3800), rng, -0.8), t, db=db, label="Skin")
		s.layer(knock(0.08, 0.012, 500, rng), t, db=db - 6, label="Flesh")
		s.layer(whoosh(rng, 0.08, 600, 1600, 1.0), t - 0.02 if t > 0.02 else 0, db=db - 7, label="Swipe")
		t += 1 / (9 + 7 * math.sin(math.pi * x)) * rng.uniform(0.9, 1.1)
		i += 1
	s.layer(rustle(rng, d + 0.15, 250, 1500, 6000), db=-13, label="Scales")
	s.bus(comp(-18, 3, 3, 80), nature(5))


@sfx("sniff", 0.8, takes=2)
def sniff(s, v, rng):
	t = 0.0
	for i in range((3, 2)[v]):
		d = rng.uniform(0.08, 0.11) if i < 2 else 0.17
		if v == 1 and i == 1:
			d = 0.24
		s.layer(air(rng, d, [(0, (900, 2100, 3600, 5600)), (1, (1350, 2900, 4600, 7000))],
			[(0, 0), (0.55, 0.8), (0.85, 1), (1, 0)], flutter=0.2, rate=60, lo=300), t, db=-3 + i * 1.5, label="Nostril")
		s.layer(clicks(0.03, rng, [0.0], 1200, 4000), t + d, db=-19, label="Wet")
		t += d + rng.uniform(0.05, 0.08)
	s.bus(room(5, 0.3, 15, 6000, 2, 200))


# --- Care -------------------------------------------------------------------------------------------

def teeth(rng, f: float = 2200) -> np.ndarray:
	return norm(mix((norm(modal(0.04, [(f, 1.0, 0.025), (f * 1.7, 0.5, 0.015)], rng)), 0.6),
		(burst(0.015, 0.0015, 1200, 8000, rng), 0.8)))


@sfx("bite_soft", 0.6, takes=3)
def bite_soft(s, v, rng):
	s.layer(teeth(rng, rng.uniform(1600, 2100)), db=-9, label="Teeth")
	s.layer(squelch(0.28, rng, 350, 2600, 4, 30) + 0.3 * squelch(0.28, rng, 900, 5000, 3, 45), 0.008, db=0, label="Pulp")
	s.layer(knock(0.12, 0.022, 650, rng, f0=120), db=-6, label="Jaw")
	s.layer(clicks(0.3, rng, [0.03, 0.09, 0.17]), db=-9, label="Juice")
	s.layer(squelch(0.16, rng, 250, 1400, 5, 28), 0.27, db=-9, label="Chew")
	s.bus(comp(-16, 3), nature(4))


@sfx("bite_crunch", 0.7, takes=3)
def bite_crunch(s, v, rng):
	s.layer(crackle(0.14, rng, 1500, 300, 900, 7000, 1.0), db=0, fx=[sat(8, 12000, 50)], label="Crunch")
	s.layer(burst(0.05, 0.008, 500, 6000, rng, -0.4), db=-3, label="Snap")
	s.layer(knock(0.12, 0.025, 700, rng, f0=130), db=-6, label="Jaw")
	for i, t in enumerate([0.24, rng.uniform(0.4, 0.45)]):
		s.layer(crackle(0.1, rng, 700, 150, 700, 4500, 0.9), t, db=-7 - 3 * i, fx=[lp(5000)], label="Chew")
		s.layer(squelch(0.11, rng, 300, 1500), t + 0.02, db=-13, label="Wet")
	s.bus(comp(-16, 3), nature(4))


def droplet(rng, f: float, dur: float = 0.06, rise: float = 0.8) -> np.ndarray:
	"""A bubble's ring (Minnaert): a short sine that rises as the bubble nears the surface."""
	t = tvec(dur)
	fc = f * (1 + rise * t / dur)
	return np.sin(2 * np.pi * np.cumsum(fc) / SR) * np.exp(-t / (dur * 0.22)) * np.clip(t / 0.0015, 0, 1)


@sfx("gulp", 0.6, takes=2)
def gulp(s, v, rng):
	k = (1.0, 0.85)[v]
	s.layer(clicks(0.05, rng, [0.003], 1000, 4000), db=-10, label="Tongue")
	g = voice(rng, 0.14, [(0, 130 * k), (0.5, 95 * k), (1, 170 * k)],
		[(0, (500, 900, 2200, 3300)), (0.5, (220, 650, 2100, 3200)), (1, (450, 1100, 2400, 3500))],
		breath=0.4, env=[(0, 0), (0.25, 1), (0.6, 0.6), (1, 0)])
	s.layer(g, 0.05, db=-3, fx=[lp(2200)], label="Throat")
	s.layer(droplet(rng, 190 * k, 0.11, 1.6), 0.13, db=0, label="Glk")
	s.layer(squelch(0.2, rng, 200, 900, 6, 25), 0.04, db=-8, label="Wet")
	s.layer(air(rng, 0.15, [(0, (500, 1200, 2500, 4000)), (1, (350, 900, 2200, 3600))], [(0, 0), (0.3, 1), (1, 0)]),
		0.33, db=-20, label="Ahh")
	s.bus(comp(-16, 3), room(5, 0.3, 15, 5000, 2, 120))


@sfx("lick", 0.7, takes=2)
def lick(s, v, rng):
	d = (0.34, 0.42)[v]
	n = nsamp(d)
	x = tv_filter(colored(n, rng, -0.5, 200, 9000), "bandpass",
		curve(n, [(0, 700), (0.6, 2400), (1, 3400)]) * (1 + 0.15 * smooth(n, rng, 30)), 2.0)
	x *= curve(n, [(0, 0), (0.2, 0.7), (0.75, 1), (1, 0)]) * np.clip(1 + 0.7 * smooth(n, rng, 45), 0.05, None)
	s.layer(x, 0.02, db=0, label="Tongue")
	s.layer(squelch(d, rng, 400, 2200, 4, 35), 0.02, db=-8, label="Slobber")
	s.layer(clicks(0.6, rng, [0.0, 0.02 + d, 0.07 + d]), db=-8, label="Smack")
	s.bus(nature(3))


@sfx("scrub", 0.6, takes=4)
def scrub(s, v, rng):
	d = rng.uniform(0.3, 0.42)
	n = nsamp(d)
	up = v % 2 == 0
	fc = curve(n, [(0, 1100 if up else 2600), (0.5, 2200), (1, 2800 if up else 1000)])
	x = tv_filter(colored(n, rng, -0.3, 300, 11000), "bandpass", fc, 0.9)
	x *= curve(n, [(0, 0), (0.25, 1), (0.6, 0.8), (1, 0)]) * np.clip(1 + 0.5 * smooth(n, rng, 70), 0.1, None)
	s.layer(x, db=0, label="Sponge")
	s.layer(squelch(d, rng, 300, 1800, 3, 30), db=-6, label="Water")
	s.layer(bubbles(d, rng, 28, 900, 3200), db=-13, label="Foam")
	s.bus(comp(-16, 2.5), nature(4))


@sfx("bubble_pop", 0.2, takes=4)
def bubble_pop(s, v, rng):
	f = (620, 830, 1050, 720)[v]
	s.layer(droplet(rng, f, 0.07, 1.1), 0.002, db=0, label="Pop")
	s.layer(burst(0.012, 0.0012, 2000, 10000, rng), db=-9, label="Film")
	s.bus(room(5, 0.25, 12, 8000, 2, 200))


def drops(rng, dur: float, count: int, lo: float, hi: float, late: float = 1.0) -> np.ndarray:
	out = np.zeros(nsamp(dur))
	for _ in range(count):
		b = droplet(rng, rng.uniform(lo, hi), rng.uniform(0.012, 0.05))
		i = int(rng.uniform(0, 1) ** late * (dur - 0.06) * SR)
		out[i:i + len(b)] += b * rng.uniform(0.15, 1.0)
	return norm(out)


@sfx("splash", 1.3, takes=2)
def splash(s, v, rng):
	n = nsamp(0.7)
	x = tv_filter(colored(n, rng, -0.3, 150, 12000), "lowpass", curve(n, [(0, 9000), (0.3, 4000), (1, 1500)]), 0.8)
	s.layer(x * curve(n, [(0, 0), (0.02, 1), (0.15, 0.45), (1, 0)]) * np.clip(1 + 0.6 * smooth(n, rng, 40), 0.1, None),
		db=0, label="Sheet")
	s.layer(knock(0.25, 0.05, 500, rng, f0=110), db=-5, label="Plunge")
	s.layer(drops(rng, 1.0, 90, 450, 2600, 1.6), 0.08, db=-6, label="Drops")
	s.bus(nature(8))


def rubber(rng, pitch: float = 1.0, dur: float = 0.3) -> np.ndarray:
	shell = modal(dur, [(f * pitch * rng.uniform(0.98, 1.02), a, t) for f, a, t in
		[(210, 1.0, 0.14), (415, 0.5, 0.09), (640, 0.25, 0.05), (1100, 0.1, 0.03)]], rng)
	return norm(place(dur, [(norm(shell), 0, 0.8), (burst(0.025, 0.004, 300, 5000, rng, -0.5), 0, 0.6),
		(thump(200 * pitch, 115 * pitch, 0.04, dur), 0, 0.8)]))


@sfx("ball_bounce", 0.6, takes=3)
def ball_bounce(s, v, rng):
	s.layer(rubber(rng, (1.0, 1.08, 0.94)[v], 0.35), db=0, fx=[hp(60)], label="Ball")
	s.layer(rustle(rng, 0.1, 350, 2000, 7000), 0.004, db=-19, label="Grass")
	s.bus(comp(-14, 3, 1, 60), nature(6))


@sfx("ball_throw", 0.5, takes=2)
def ball_throw(s, v, rng):
	s.layer(whoosh(rng, 0.3, 600, (2200, 2800)[v], 1.3, 0.45), 0.02, db=0, label="Swish")
	s.layer(burst(0.04, 0.008, 500, 3500, rng, -0.6), db=-8, label="Hand")
	s.layer(rubber(rng, 1.2, 0.2), db=-17, label="Ball")
	s.bus(nature(6))


@sfx("ball_catch", 0.5, takes=2)
def ball_catch(s, v, rng):
	s.layer(teeth(rng, 1700), db=-2, label="Upper")
	s.layer(teeth(rng, 2300), 0.008, db=-5, label="Lower")
	s.layer(rubber(rng, 1.15, 0.2) * decay(nsamp(0.2), 0.05), 0.004, db=0, label="Ball")
	n = nsamp(0.11)
	sq = tv_filter(colored(n, rng, 0, 300, 9000), "bandpass", curve(n, [(0, 1500), (1, 2500 + 300 * v)]), 9)
	s.layer(sq * curve(n, [(0, 0), (0.2, 1), (1, 0)]), 0.03, db=-9, label="Squeak")
	s.layer(clicks(0.1, rng, [0.02]), 0.04, db=-14, label="Mouth")
	s.bus(comp(-14, 3, 1, 60), nature(5))


@sfx("rub", 0.9, takes=3)
def rub(s, v, rng):
	d = (0.55, 0.65, 0.5)[v]
	n = nsamp(d)
	e = curve(n, [(0, 0), (0.3, 1), (0.65, 0.8), (1, 0)])
	skin = norm(colored(n, rng, -0.8, 180, 4500))
	s.layer(skin * e * np.clip(1 + 0.4 * smooth(n, rng, 35), 0.1, None), db=-2, label="Palm")
	scales = np.zeros(n)
	t = 0.03
	while t < d - 0.03:
		m = nsamp(0.006)
		g = biquad(rng.standard_normal(m) * np.exp(-np.arange(m) / (m * 0.15)), "bandpass",
			rng.uniform(900, 3200), 4)
		i = nsamp(t)
		scales[i:i + m] += g * e[i] * rng.uniform(0.5, 1.0)
		t += rng.uniform(0.016, 0.03)
	s.layer(scales, db=0, label="Scales")
	s.bus(nature(4))


# --- Eggs -------------------------------------------------------------------------------------------

def shell_knock(rng, f: float = 620, dur: float = 0.15) -> np.ndarray:
	"""A hollow, thick eggshell."""
	return norm(mix((norm(modal(dur, [(f, 1.0, 0.07), (f * 1.83, 0.6, 0.05), (f * 3.1, 0.25, 0.03)], rng)), 0.8),
		(burst(0.015, 0.002, 600, 5000, rng), 0.45)))


@sfx("egg_wobble", 1.0, takes=3)
def egg_wobble(s, v, rng):
	for i, t in enumerate([0.0, 0.17, 0.32, 0.45][:3 + (v > 0)]):
		f = (540, 620, 480)[v] * (1 + 0.1 * (i % 2))
		s.layer(shell_knock(rng, f), t + rng.uniform(0, 0.015), db=-3 * i, label="Rock")
		s.layer(rustle(rng, 0.12, 280, 1000, 5000), t + 0.01, db=-15 - 2 * i, label="Straw")
	s.layer(shell_knock(rng, 900, 0.1), (0.62, 0.66, 0.58)[v], db=-11, fx=[lp(2500)], label="Tap inside")
	s.bus(nature(6))


@sfx("egg_crack", 0.8, takes=3)
def egg_crack(s, v, rng):
	s.layer(burst(0.02, 0.0025, 800, 9000, rng), db=0, label="Snap")
	s.layer(shell_knock(rng, rng.uniform(700, 900)), db=-5, label="Hollow")
	s.layer(crackle((0.22, 0.34, 0.28)[v], rng, 260, 40, 1500, 7500, 0.8), 0.02, db=-2, label="Fissure")
	s.layer(burst(0.015, 0.002, 1200, 9000, rng), (0.19, 0.27, 0.13)[v], db=-6, label="Snap 2")
	s.bus(nature(6))


@sfx("egg_hatch", 2.4, mono=False)
def egg_hatch(s, v, rng):
	s.layer(crackle(0.3, rng, 120, 500, 1200, 7000, 1.0), 0.0, db=-5, label="Fissure")
	s.layer(burst(0.06, 0.01, 350, 9000, rng, -0.4), 0.3, db=0, fx=[sat(5, 12000, 40)], label="Burst")
	s.layer(knock(0.3, 0.05, 700, rng, f0=110), 0.3, db=-4, label="Pop")
	for i in range(9):
		s.layer(shell_knock(rng, rng.uniform(700, 2200), 0.1), 0.34 + i * 0.045 + rng.uniform(0, 0.04),
			db=-7 - i, pan=rng.uniform(-0.8, 0.8), label="Shell piece")
	for i, m in enumerate([72, 76, 79, 84, 88]):
		s.layer(bell(rng, m, 1.6, 0.18), 0.38 + i * 0.085, db=-8, pan=-0.6 + 0.3 * i, label="Chime")
	s.layer(shimmer_cloud(rng, 1.6, [96, 100, 103, 108], 26, 0.35), 0.5, db=-17, pan=-0.3, label="Sparkle L")
	s.layer(shimmer_cloud(rng, 1.6, [95, 98, 103, 107], 26, 0.35), 0.55, db=-17, pan=0.3, label="Sparkle R")
	s.layer(soft_strings(rng, [60, 64, 67, 72], 1.8, 0.45), 0.35, db=-12, label="Warmth")
	s.bus(comp(-16, 2.5), plate(20, 1.4, 7000, 12))


@sfx("egg_lay", 0.9)
def egg_lay(s, v, rng):
	s.layer(droplet(rng, 260, 0.1, 1.2), db=0, label="Pop")
	s.layer(squelch(0.14, rng, 250, 1000), db=-9, label="Soft")
	s.layer(shell_knock(rng, 560), 0.2, db=-5, label="Settle")
	s.layer(shell_knock(rng, 600), 0.33, db=-12, label="Settle 2")
	s.layer(rustle(rng, 0.35, 260, 900, 5000), 0.19, db=-10, label="Straw")
	s.layer(bell(rng, 84, 0.5, 0.1), 0.24, db=-17, label="Glow")
	s.bus(nature(7))


# --- Farm and base ------------------------------------------------------------------------------------

def debris(rng, dur: float, count: int, lo: float, hi: float, late: float = 1.4) -> np.ndarray:
	"""Small solid bits pattering down."""
	out = np.zeros(nsamp(dur))
	for _ in range(count):
		g = burst(0.02, rng.uniform(0.001, 0.004), lo, rng.uniform(lo * 2, hi), rng)
		u = rng.uniform(0, 1) ** late
		i = int(u * (dur - 0.03) * SR)
		out[i:i + len(g)] += g * rng.uniform(0.15, 1.0) * (1 - 0.7 * u)
	return norm(out)


@sfx("dig", 0.9, takes=2)
def dig(s, v, rng):
	s.layer(knock(0.2, 0.035, 600, rng, f0=90), db=-2, label="Thud")
	s.layer(crackle(0.3, rng, 1400, 250, 500, 5000, 1.2), db=0, fx=[lp(6500)], label="Scrape")
	s.layer(noise(0.3, rng, 150, 1800, -0.8) * curve(nsamp(0.3), [(0, 0), (0.15, 1), (1, 0)]), db=-6, label="Soil")
	s.layer(debris(rng, 0.5, 50, 300, 3500), 0.22, db=-9, label="Clods")
	s.bus(comp(-16, 3), nature(5))


def creak(rng, dur: float, r0: float, r1: float, f: float = 420) -> np.ndarray:
	"""Stick-slip wood or iron: irregular friction impulses, wandering in speed, ringing a few
	resonances, over the rasp of the rubbing surfaces."""
	n = nsamp(dur)
	imp = np.zeros(n)
	wander = smooth(n, rng, 9)
	t = 0.0
	while t < dur:
		i = int(t * SR)
		imp[i] = rng.uniform(0.3, 1.0)
		t += 1 / ((r0 + (r1 - r0) * t / dur) * max(0.4, 1 + 0.45 * wander[i]) * rng.uniform(0.75, 1.25))
	imp += 0.035 * colored(n, rng, -0.5) * np.clip(1 + 0.8 * wander, 0, None)
	y = sum(biquad(imp, "bandpass", f * r, q) * a for r, q, a in [(1, 14, 1.0), (2.3, 18, 0.7), (3.9, 16, 0.4), (7.1, 9, 0.2)])
	return norm(y * curve(n, [(0, 0), (0.15, 1), (0.8, 0.7), (1, 0)]))


@sfx("pluck", 0.5, takes=4)
def pluck(s, v, rng):
	s.layer(rustle(rng, 0.16, 350, 1800, 9000), db=-9, label="Leaves")
	s.layer(crackle(0.035, rng, 900, 300, 1200, 6000, 0.8), 0.07, db=-2, label="Fibres")
	s.layer(droplet(rng, (330, 390, 440, 300)[v], 0.05, 0.7), 0.09, db=-7, label="Pop")
	s.layer(burst(0.02, 0.003, 900, 6000, rng), 0.09, db=0, label="Snap")
	s.layer(knock(0.08, 0.012, 900, rng), 0.09, db=-4, label="Tug")
	s.layer(rustle(rng, 0.22, 200, 2200, 8000), 0.12, db=-15, label="Settle")
	s.bus(nature(5))


@sfx("water", 1.8)
def water(s, v, rng):
	d = 1.4
	n = nsamp(d)
	e = curve(n, [(0, 0), (0.12, 1), (0.7, 0.85), (1, 0)])
	x = norm(colored(n, rng, -0.3, 900, 9000)) * np.clip(1 + 0.3 * smooth(n, rng, 25), 0.1, None)
	s.layer(x * e, db=-7, label="Stream")
	s.layer(drops(rng, d, 320, 350, 2400) * e, db=0, label="Gurgle")
	s.layer(drops(rng, 0.3, 14, 700, 2000), d - 0.1, db=-12, label="Drips")
	s.bus(nature(6))


@sfx("reel", 0.3, takes=3)
def reel(s, v, rng):
	# A wooden ratchet: four quick pawl clicks over a little winding hum.
	gap = (0.034, 0.030, 0.038)[v]
	ev = [(norm(mix((modal(0.05, [(1650, 1.0, 0.025), (2900, 0.5, 0.015), (640, 0.6, 0.03)], rng), 1.0),
		(burst(0.006, 0.0008, 1800, 8000, rng), 0.5))), 0.004 + i * gap, 1.0 - 0.12 * (i % 2)) for i in range(4)]
	s.layer(place(0.25, ev), db=0, label="Pawl")
	s.layer(noise(0.16, rng, 250, 1200, -0.6) * env_ar(nsamp(0.16), 0.02, 0.08), db=-16, label="Wind")
	s.bus(nature(4))


@sfx("line_snap", 0.8)
def line_snap(s, v, rng):
	s.layer(burst(0.03, 0.003, 900, 9000, rng), db=0, label="Crack")
	s.layer(modal(0.4, [(410, 1.0, 0.22), (825, 0.6, 0.16), (1260, 0.3, 0.1)], rng), 0.003, db=-6, label="Twang")
	s.layer(whoosh(rng, 0.25, 2400, 700, 1.4, 0.3), 0.02, db=-9, label="Whip")
	s.bus(comp(-15, 3), nature(7))


@sfx("bees", period=2.0)
def bees(s, v, rng):
	# Six wingbeats, each a buzzy saw whose pitch and level wander in whole cycles per loop.
	L = 2.0
	t = np.arange(nsamp(L)) / SR
	out = np.zeros(len(t))
	for f in (176, 189, 203, 214, 232, 251):
		wob = 0.012 * lfo(t, L, int(rng.integers(3, 9)), rng)
		ph = f * t + np.cumsum(f * wob) / SR
		ph += (round(ph[-1]) - ph[-1]) * t / L + rng.uniform()  # staggered, or every edge lands on the seam
		out += additive_saw(ph, 4200, f) * (0.65 + 0.35 * lfo(t, L, int(rng.integers(2, 7)), rng))
	s.layer(np.tile(norm(fft_band(out, 160, 3600)), 3), db=0, label="Swarm")
	s.layer(np.tile(norm(fft_band(colored(nsamp(L), rng, -0.5), 1800, 6000)), 3), db=-22, label="Wings")
	s.bus(comp(-18, 2.5, 5, 120), room(5, 0.3, 20, 6000, 3, 150))


@sfx("crate_open", 1.0, takes=2)
def crate_open(s, v, rng):
	s.layer(wood(rng, 210), db=-4, label="Latch")
	s.layer(creak(rng, 0.45, 70, 170, (380, 450)[v]), 0.07, db=0, label="Hinge")
	s.layer(wood(rng, 150, 0.35, 0.18), 0.55, db=-2, label="Lid")
	s.layer(debris(rng, 0.2, 8, 800, 4000), 0.57, db=-13, label="Rattle")
	s.bus(comp(-16, 3), nature(8))


@sfx("crate_break", 1.2, takes=3)
def crate_break(s, v, rng):
	s.layer(knock(0.3, 0.05, 1200, rng, f0=95), db=-2, label="Impact")
	s.layer(crackle(0.25, rng, 600, 80, 600, 5500, 1.6), db=0, fx=[sat(7, 10000, 45)], label="Splinter")
	for i, t in enumerate([0.0, 0.04, 0.11, 0.2, 0.31, 0.45]):
		s.layer(wood(rng, rng.uniform(170, 620), 0.3, 0.14), t + rng.uniform(0, 0.02), db=-3 - 2 * i, label="Plank")
	s.layer(debris(rng, 0.8, 55, 500, 5000), 0.1, db=-10, label="Bits")
	s.bus(comp(-16, 3.5, 1, 90), nature(9))


@sfx("build", 1.5)
def build_hammer(s, v, rng):
	for i, t in enumerate([0.0, 0.38, 0.76]):
		s.layer(wood(rng, 260 + 25 * i, 0.3, 0.14), t, db=-1, label="Board")
		s.layer(burst(0.012, 0.0014, 2000, 9000, rng), t, db=-6, label="Hammer")
		s.layer(modal(0.15, [(2150 + 260 * i, 1.0, 0.07), (3900, 0.3, 0.04)], rng), t, db=-17, label="Nail")
		s.layer(knock(0.15, 0.025, 500, rng, f0=110), t, db=-5, label="Weight")
	s.layer(wood(rng, 180, 0.3, 0.15), 1.02, db=-12, label="Settle")
	s.bus(comp(-15, 3, 2, 90), nature(10))


@sfx("gate_open", 2.0)
def gate_open(s, v, rng):
	s.layer(wood(rng, 320, 0.2, 0.08), db=-5, label="Latch")
	s.layer(creak(rng, 1.25, 45, 130, 330), 0.12, db=0, label="Creak")
	s.layer(creak(rng, 0.7, 120, 190, 900), 0.4, db=-14, label="Hinge")
	s.layer(wood(rng, 120, 0.4, 0.22), 1.42, db=-4, label="Stop")
	s.bus(comp(-16, 3), nature(10))


def brass(rng, midi: float, dur: float) -> np.ndarray:
	"""A lip-reed war horn: the pitch scoops up, harmonics brighten as it swells."""
	n = nsamp(dur)
	t = np.arange(n) / SR
	f = hz(midi) * 2 ** ((-2.2 * np.exp(-t / 0.09) + 0.12 * np.sin(2 * np.pi * 4.6 * t) * np.clip(t - 0.6, 0, 1)
		+ 0.07 * smooth(n, rng, 6) - 0.8 * np.clip((t - dur + 0.35) / 0.35, 0, 1)) / 12)
	phase = np.cumsum(f) / SR
	x = additive_saw(phase, 3500, hz(midi))
	e = curve(n, [(0, 0), (0.07, 0.75), (0.45, 1), (0.82, 0.9), (1, 0)], 0.02)
	x = tv_filter(x, "lowpass", 350 + 1700 * e ** 2, 1.1)
	x = biquad(x, "peak", 520, 1.6, 8)
	x += 0.07 * norm(colored(n, rng, -0.5, 300, 3000))
	return norm(x * e)


@sfx("horn", 3.0)
def horn(s, v, rng):
	s.layer(brass(rng, 43, 2.5), db=0, label="Horn")
	s.layer(brass(rng, 50, 2.45), 0.05, db=-6, label="Fifth")
	s.layer(brass(rng, 31, 2.5), db=-9, label="Low")
	s.bus(sat(6, 6000, 40), comp(-16, 3, 20, 200), room(20, 1.6, 80, 3800, 30, 80))


# --- Trips ------------------------------------------------------------------------------------------

def surge(n: int) -> np.ndarray:
	return curve(n, [(0, 0), (0.09, 1), (0.35, 0.8), (0.7, 0.7), (1, 0)])


@sfx("breath_fire", 1.8)
def breath_fire(s, v, rng):
	n = nsamp(1.5)
	flame = norm(colored(n, rng, -1.1, 50, 4500)) * np.clip(1 + 0.7 * smooth(n, rng, 22), 0.15, None)
	s.layer(tv_filter(flame, "lowpass", curve(n, [(0, 600), (0.15, 3200), (1, 900)]), 0.9) * surge(n), db=0, label="Flame")
	s.layer(noise(1.5, rng, 900, 7000, -0.4) * surge(n) * np.clip(1 + 0.5 * smooth(n, rng, 40), 0.1, None), db=-12, label="Jet")
	s.layer(crackle(1.45, rng, 90, 40, 900, 6000, 1.2) * surge(nsamp(1.45)), 0.05, db=-6, label="Embers")
	vox(s, voice(rng, 1.3, [(0, 120), (0.3, 170), (1, 90)], [(0, (600, 1100, 2300, 3300)), (1, (450, 950, 2100, 3100))],
		breath=0.9, rough=0.7, sub_=0.4), db=-11, label="Throat", low=60, high=3500)
	s.bus(comp(-18, 3, 5, 150), sat(4, 8000, 30), nature(8))


@sfx("breath_frost", 1.8)
def breath_frost(s, v, rng):
	n = nsamp(1.5)
	hiss = tv_filter(colored(n, rng, -0.2, 500, 12000), "bandpass", curve(n, [(0, 2000), (0.2, 5200), (1, 3200)]), 0.8)
	s.layer(norm(hiss) * surge(n) * np.clip(1 + 0.3 * smooth(n, rng, 30), 0.1, None), db=0, label="Hiss")
	wind = tv_filter(colored(n, rng, -0.8, 100, 3000), "bandpass", 700 + 180 * smooth(n, rng, 4), 3)
	s.layer(norm(wind) * surge(n), db=-8, label="Cold wind")
	s.layer(shimmer_cloud(rng, 1.45, [103, 106, 110, 113], 40, 0.16), 0.1, db=-14, label="Ice")
	s.layer(crackle(1.3, rng, 60, 20, 3000, 9000, 0.6), 0.15, db=-13, label="Frost")
	s.bus(comp(-18, 2.5), nature(12))


@sfx("breath_leaf", 1.8)
def breath_leaf(s, v, rng):
	n = nsamp(1.5)
	gust = tv_filter(colored(n, rng, -0.8, 80, 7000), "bandpass",
		curve(n, [(0, 400), (0.35, 1500), (0.65, 900), (1, 500)]), 1.1)
	s.layer(norm(gust) * surge(n), db=-2, label="Gust")
	s.layer(rustle(rng, 1.5, 420, 1400, 8000, [(0, 0), (0.2, 0.8), (0.5, 1), (1, 0)]), db=0, label="Leaves")
	for i in range(10):
		s.layer(whoosh(rng, 0.12, rng.uniform(900, 2000), rng.uniform(2000, 4500), 2.5), rng.uniform(0.1, 1.2),
			db=-14, label="Leaf pass")
	s.bus(comp(-18, 2.5), nature(9))


@sfx("breath_storm", 1.8)
def breath_storm(s, v, rng):
	n = nsamp(1.5)
	gate = (curve(n, [(i / 60, float(rng.uniform() ** 2)) for i in range(61)], 0.004))
	t = np.arange(n) / SR
	phase = np.cumsum(105 * (1 + 0.25 * smooth(n, rng, 18))) / SR
	buzz = biquad(additive_saw(phase, 6000, 105), "peak", 2400, 1.0, 10) * (1 + 0.8 * colored(n, rng))
	s.layer(norm(buzz) * gate * surge(n), db=-5, fx=[hp(250), sat(14, 9000, 80)], label="Arc")
	for st in [0.02, 0.21, 0.47, 0.66, 0.93, 1.12]:
		s.layer(burst(0.12, 0.018, 700, 11000, rng, -0.3), st + rng.uniform(0, 0.06), db=-rng.uniform(0, 5), label="Zap")
	s.layer(crackle(1.45, rng, 280, 120, 1500, 9000, 0.6) * surge(nsamp(1.45)), db=-2, label="Sparks")
	s.layer(noise(1.5, rng, 40, 300, -1.5) * surge(n), db=-8, label="Rumble")
	s.bus(comp(-18, 3, 1, 70), nature(9))


@sfx("breath_stone", 1.8)
def breath_stone(s, v, rng):
	n = nsamp(1.5)
	s.layer(noise(1.5, rng, 35, 380, -1.2) * surge(n) * np.clip(1 + 0.6 * smooth(n, rng, 18), 0.2, None),
		db=0, label="Rumble")
	s.layer(crackle(1.45, rng, 420, 180, 250, 2600, 2.2) * surge(nsamp(1.45)), db=-3, label="Gravel")
	s.layer(debris(rng, 1.5, 90, 200, 2800, 1.0) * surge(n), db=-6, label="Stones")
	s.layer(noise(1.5, rng, 700, 4000, -0.8) * surge(n), db=-17, label="Dust")
	s.bus(comp(-18, 3, 5, 120), sat(5, 6000, 35), nature(8))


@sfx("breath_moon", 1.9, mono=True)
def breath_moon(s, v, rng):
	n = nsamp(1.6)
	t = np.arange(n) / SR
	e = curve(n, [(0, 0), (0.25, 1), (0.65, 0.7), (1, 0)])
	pad = np.zeros(n)
	for m in [76, 81, 83, 88, 90]:
		for det in [0.997, 1.004]:
			pad += np.sin(2 * np.pi * hz(m) * det * t + rng.uniform(0, 6.3)) * (0.55 + 0.45 * np.sin(
				2 * np.pi * rng.uniform(4, 9) * t + rng.uniform(0, 6.3)))
	s.layer(norm(pad) * e, db=-9, label="Glow")
	breath = tv_filter(colored(n, rng, -0.3, 400, 11000), "bandpass", curve(n, [(0, 1500), (0.5, 3800), (1, 2500)]), 1.3)
	s.layer(norm(breath) * e, db=0, label="Air")
	s.layer(shimmer_cloud(rng, 1.6, [100, 105, 107, 112], 22, 0.3), 0.08, db=-14, label="Stardust")
	s.bus(plate(28, 1.3, 7500, 15))


@sfx("thorns_burn", 1.8)
def thorns_burn(s, v, rng):
	n = nsamp(1.5)
	e = curve(n, [(0, 0), (0.12, 1), (0.55, 0.75), (1, 0)])
	s.layer(noise(1.5, rng, 2000, 9000, -0.3) * e * np.clip(1 + 0.6 * smooth(n, rng, 45), 0.05, None), db=-8, label="Sizzle")
	s.layer(crackle(1.45, rng, 140, 50, 500, 5000, 2.0) * curve(nsamp(1.45), [(0, 1), (1, 0.25)]), db=0, label="Twigs")
	s.layer(noise(1.5, rng, 60, 900, -1) * e * np.clip(1 + 0.6 * smooth(n, rng, 14), 0.1, None), db=-6, label="Fire")
	s.layer(whoosh(rng, 0.5, 300, 1600, 1.0, 0.4), db=-6, label="Catch")
	s.bus(comp(-18, 3), nature(7))


@sfx("rock_smash", 1.5, takes=2)
def rock_smash(s, v, rng):
	s.layer(knock(0.5, 0.09, 800, rng, f0=(62, 74)[v]), db=0, label="Boom")
	s.layer(burst(0.08, 0.014, 300, 7000, rng, -0.5), db=-2, fx=[sat(9, 9000, 55)], label="Crack")
	for i, t in enumerate([0.0, 0.03, 0.09, 0.18, 0.3]):
		f = rng.uniform(300, 900)
		chunk = modal(0.1, [(f, 1.0, 0.035), (f * 1.47, 0.8, 0.03), (f * 2.29, 0.5, 0.02)], rng)
		s.layer(norm(chunk) + norm(burst(0.1, 0.01, 200, 3000, rng)), t, db=-6 - 2 * i, label="Chunk")
	s.layer(crackle(0.4, rng, 500, 60, 300, 3000, 2.0), 0.02, db=-6, label="Fracture")
	s.layer(debris(rng, 1.1, 80, 250, 4000), 0.12, db=-9, label="Rubble")
	s.bus(comp(-16, 3.5, 2, 120), nature(10))


@sfx("rune_charge", 2.0)
def rune_charge(s, v, rng):
	n = nsamp(1.5)
	t = np.arange(n) / SR
	rise = curve(n, [(0, 0.05), (0.85, 1), (1, 0)])
	pad = np.zeros(n)
	for m, a in [(45, 1.0), (52, 0.7), (57, 0.5), (64, 0.35), (69, 0.25)]:
		f = hz(m) * 2 ** (5 * (t / 1.5) ** 2 / 12)
		ph = np.cumsum(f) / SR
		pad += a * (np.sin(2 * np.pi * ph) + 0.3 * np.sin(4 * np.pi * ph + 1) + np.sin(2 * np.pi * ph * 1.006))
	am = 0.65 + 0.35 * np.sin(2 * np.pi * np.cumsum(5 + 14 * t / 1.5) / SR)
	s.layer(norm(pad) * rise * am, db=-3, label="Power")
	s.layer(creak(rng, 1.45, 60, 130, 170) * rise[:nsamp(1.45)], db=-11, label="Stone")
	s.layer(shimmer_cloud(rng, 1.5, [93, 97, 100, 105], 30, 0.2) * rise, db=-12, label="Sparks")
	s.layer(bell(rng, 81, 0.6, 0.35), 1.34, db=-5, label="Lock")
	s.layer(whoosh(rng, 1.5, 300, 4000, 1.4, 0.8, 0.2), db=-11, label="Rise")
	s.bus(comp(-18, 2.5), plate(20, 1.2))


@sfx("freeze_crack", 1.4)
def freeze_crack(s, v, rng):
	s.layer(crackle(0.55, rng, 80, 500, 1500, 8000, 0.8), db=-6, label="Creeping ice")
	s.layer(creak(rng, 0.5, 90, 260, 1400), db=-12, label="Strain")
	s.layer(burst(0.05, 0.008, 700, 11000, rng), 0.55, db=0, fx=[sat(6, 14000, 40)], label="Snap")
	s.layer(knock(0.3, 0.05, 900, rng, f0=130), 0.55, db=-5, label="Body")
	s.layer(glass(rng, 98, 0.6), 0.55, db=-9, label="Ring")
	s.layer(shimmer_cloud(rng, 0.6, [100, 104, 109, 111], 18, 0.12), 0.6, db=-11, label="Shards")
	s.bus(comp(-16, 3, 1, 80), nature(10))


@sfx("daze", 1.8)
def daze(s, v, rng):
	d = 1.3
	x = voice(rng, d, [(0, 190), (0.2, 235), (0.45, 165), (0.7, 200), (1, 120)],
		[(0, (350, 800, 2300, 3300)), (0.25, (600, 1100, 2450, 3400)), (0.5, (350, 1700, 2500, 3500)),
		(0.75, (550, 900, 2350, 3300)), (1, (300, 750, 2200, 3200))], breath=0.45, vib=0.9, vib_rate=4.2,
		env=[(0, 0), (0.12, 1), (0.6, 0.7), (1, 0)])
	vox(s, x, label="Woozy guard", high=5000)
	for i in range(7):
		s.layer(bell(rng, [91, 88, 93, 89][i % 4] - i * 0.3, 0.3, 0.1), 0.15 + i * 0.19, db=-13 - i, label="Stars")
	s.bus(delay(130, 25, 20, 4000), plate(15, 1.0))


def coin(rng) -> np.ndarray:
	f = rng.uniform(2100, 3800)
	return norm(modal(0.12, [(f, 1.0, 0.09), (f * 1.47, 0.6, 0.06), (f * 2.09, 0.35, 0.04)], rng))


@sfx("grab", 0.7, takes=3)
def grab(s, v, rng):
	s.layer(whoosh(rng, 0.15, 900, 2600, 1.2, 0.7), db=-7, label="Swipe")
	s.layer(clicks(0.1, rng, [0.0, 0.015, 0.03], 2500, 7000), 0.09, db=-6, label="Claws")
	s.layer(burst(0.08, 0.018, 300, 4500, rng, -0.7), 0.1, db=0, label="Cloth")
	s.layer(rustle(rng, 0.28, 500, 700, 4500), 0.11, db=-5, label="Sack")
	for _ in range(5):
		s.layer(coin(rng), 0.14 + rng.uniform(0, 0.18), db=-rng.uniform(13, 20), label="Coins")
	s.bus(comp(-16, 3), room(6, 0.35, 20, 6000, 3, 200))


@sfx("alert", 0.8)
def alert(s, v, rng):
	x = voice(rng, 0.3, [(0, 135), (0.4, 165), (1, 280)],
		[(0, (500, 1100, 2400, 3400)), (0.5, (650, 1300, 2500, 3500)), (1, (480, 1800, 2600, 3600))],
		bw=(80, 100, 160, 300), breath=0.25, env=[(0, 0), (0.1, 1), (0.75, 0.9), (1, 0)])
	vox(s, x, start=0.05, label="Huh", high=6000)
	s.layer(knock(0.3, 0.06, 500, rng, f0=95), db=-6, label="Drum")
	s.layer(pluck_string(rng, 57, 0.5, 0.7), db=-9, label="Sting")
	s.layer(pluck_string(rng, 58, 0.5, 0.7), 0.01, db=-10, label="Sting 2")
	s.bus(room(12, 0.8, 40, 5000, 10, 150))


@sfx("alarm", period=2.0)
def alarm(s, v, rng):
	L = 2.0
	strikes = []
	for i in range(10):
		f = 784 * (1.0 if i % 2 == 0 else 1.006)
		b = norm(modal(1.2, [(f * r, a, t) for r, a, t in [(0.5, 0.25, 1.3), (1, 1.0, 1.0), (1.19, 0.35, 0.8),
			(2.0, 0.45, 0.6), (2.74, 0.4, 0.45), (4.1, 0.2, 0.3)]], rng))
		hit_ = norm(mix((b, 1.0), (burst(0.01, 0.0012, 1500, 8000, rng), 0.3)))
		strikes.append((hit_, i * 0.2 + rng.uniform(-0.004, 0.004) + 0.005, 1.0 if i % 2 == 0 else 0.8))
	s.layer(loop_place(L, strikes), db=0, label="Bell")
	s.bus(comp(-16, 3, 3, 80), room(10, 0.7, 35, 5500, 8, 200))


@sfx("hit", 0.6, takes=3)
def body_hit(s, v, rng):
	s.layer(knock(0.25, 0.04, 800, rng, f0=(85, 100, 72)[v]), db=0, label="Thud")
	s.layer(burst(0.04, 0.007, 300, 3500, rng, -0.8), db=-5, label="Smack")
	s.layer(rustle(rng, 0.14, 300, 700, 4000), 0.01, db=-15, label="Cloth")
	s.bus(comp(-16, 3.5, 1, 80), nature(5))


@sfx("loot", 1.5, takes=2)
def loot(s, v, rng):
	for i in range(34):
		t = rng.beta(1.6, 2.6) * 0.95
		x = coin(rng) if i % 3 else glass(rng, rng.uniform(92, 104), 0.14)
		s.layer(x, t, db=-rng.uniform(2, 12), label="Coin")
	s.layer(rustle(rng, 0.9, 500, 1500, 7000, [(0, 0), (0.2, 1), (1, 0)]), db=-14, label="Pour")
	s.bus(comp(-16, 3, 1, 60), room(8, 0.4, 20, 7000, 3, 300))


# --- UI (wood, stone, soft bells) -----------------------------------------------------------------

def stone_tick(rng, f: float = 1900) -> np.ndarray:
	return norm(mix((norm(modal(0.06, [(f, 1.0, 0.035), (f * 1.63, 0.4, 0.02)], rng)), 0.6),
		(burst(0.01, 0.0012, 1500, 7000, rng), 0.5)))


def ui_bus(s) -> None:
	s.bus(lp(12000), room(7, 0.35, 16, 6500, 3, 250))


@sfx("ui_tap", 0.25)
def ui_tap(s, v, rng):
	s.layer(wood(rng, 620, 0.12, 0.06), db=0, label="Wood")
	s.layer(stone_tick(rng, 2100), db=-13, label="Stone")
	ui_bus(s)


@sfx("ui_back", 0.35)
def ui_back(s, v, rng):
	s.layer(wood(rng, 520, 0.12, 0.06), db=0, label="Wood")
	s.layer(wood(rng, 390, 0.15, 0.07), 0.07, db=-3, label="Wood low")
	ui_bus(s)


@sfx("ui_open", 0.7)
def ui_open(s, v, rng):
	s.layer(wood(rng, 440, 0.15, 0.07), db=-2, label="Latch")
	s.layer(whoosh(rng, 0.22, 600, 2800, 1.4, 0.55), db=-13, label="Lift")
	s.layer(bell(rng, 79, 0.45, 0.12), 0.07, db=-8, label="Bell")
	s.layer(bell(rng, 84, 0.45, 0.12), 0.14, db=-8, label="Bell 2")
	ui_bus(s)


@sfx("ui_close", 0.6)
def ui_close(s, v, rng):
	s.layer(bell(rng, 84, 0.25, 0.1), db=-10, label="Bell")
	s.layer(bell(rng, 77, 0.35, 0.1), 0.07, db=-9, label="Bell 2")
	s.layer(whoosh(rng, 0.2, 2400, 600, 1.4, 0.45), db=-14, label="Drop")
	s.layer(wood(rng, 330, 0.18, 0.08), 0.13, db=0, label="Shut")
	ui_bus(s)


@sfx("ui_error", 0.5)
def ui_error(s, v, rng):
	for i, t in enumerate([0.0, 0.13]):
		s.layer(wood(rng, 200 - 28 * i, 0.2, 0.09), t, db=-i, label="Thunk")
		s.layer(knock(0.12, 0.02, 500, rng), t, db=-9, label="Body")
	ui_bus(s)


@sfx("ui_swipe", 0.35)
def ui_swipe(s, v, rng):
	s.layer(whoosh(rng, 0.2, 1200, 4200, 1.1, 0.5), db=0, label="Swish")
	s.layer(rustle(rng, 0.18, 350, 2500, 8000, [(0, 0), (0.5, 1), (1, 0)]), 0.01, db=-10, label="Paper")
	ui_bus(s)


@sfx("scales", 0.9, takes=3)
def scales_chime(s, v, rng):
	for i, m in enumerate([[88, 93, 95], [86, 90, 95], [91, 95, 100]][v]):
		s.layer(glass(rng, m, 0.55), i * 0.055, db=-i, label="Scale")
	s.layer(shimmer_cloud(rng, 0.4, [103, 107, 110], 7, 0.12), 0.1, db=-17, label="Glint")
	s.bus(plate(18, 0.8, 8000, 6))


@sfx("heart", 0.9, takes=3)
def heart(s, v, rng):
	m = (81, 83, 85)[v]
	s.layer(bell(rng, m, 0.5, 0.08), db=0, label="Warm")
	s.layer(bell(rng, m + 7, 0.55, 0.08), 0.08, db=-3, label="Warm 2")
	s.layer(shimmer_cloud(rng, 0.4, [m + 19, m + 24], 6, 0.14), 0.1, db=-19, label="Sparkle")
	s.bus(plate(20, 0.9, 6000, 8))


@sfx("level_up", 2.2)
def level_up(s, v, rng):
	for i, m in enumerate([72, 76, 79, 84, 88]):
		s.layer(bell(rng, m, 0.9, 0.2), i * 0.1, db=-2 + 0.3 * i, label="Bell")
		s.layer(wood(rng, hz(m - 12), 0.2, 0.1), i * 0.1, db=-9, label="Marimba")
	s.layer(soft_strings(rng, [60, 67, 72, 76], 1.6, 0.25), 0.25, db=-10, label="Strings")
	s.layer(shimmer_cloud(rng, 0.9, [96, 100, 103, 108], 16, 0.3), 0.5, db=-16, label="Sparkle")
	s.bus(plate(24, 1.4))


@sfx("discover", 3.0)
def discover(s, v, rng):
	for t, m, g in [(0.0, 67, -4), (0.16, 72, -3), (0.32, 76, -3), (0.56, 79, -2), (0.9, 84, -1), (0.9, 76, -5)]:
		s.layer(bell(rng, m, 1.8 if t > 0.8 else 1.0, 0.22), t, db=g, label="Bell")
	s.layer(soft_strings(rng, [53, 60, 65, 69], 1.0, 0.3), 0.0, db=-8, label="Strings F")
	s.layer(soft_strings(rng, [48, 60, 64, 67, 72], 1.75, 0.2), 0.82, db=-6, label="Strings C")
	s.layer(shimmer_cloud(rng, 1.3, [96, 100, 103, 108], 22, 0.3), 0.9, db=-17, label="Sparkle")
	s.bus(comp(-16, 2.5, 10, 150), plate(26, 1.7))


@sfx("success", 0.9)
def success(s, v, rng):
	for i, m in enumerate([76, 83]):
		s.layer(wood(rng, hz(m - 12), 0.3, 0.2), i * 0.11, db=-3, label="Marimba")
		s.layer(bell(rng, m, 0.55, 0.15), i * 0.11, db=-3 + i, label="Bell")
	s.bus(plate(18, 0.9))


# --- Instruments ------------------------------------------------------------------------------------

def pluck_string(rng, midi: float, dur: float, bright: float = 0.45) -> np.ndarray:
	"""Karplus-Strong plucked nylon/gut string."""
	f = hz(midi)
	n = nsamp(dur)
	period = SR / f - 0.5
	N = int(period)
	frac = period - N
	c = (1 - frac) / (1 + frac)
	burst_ = rng.uniform(-1, 1, N)
	burst_ = lfilter([bright], [1, -(1 - bright)], burst_)
	x = np.zeros(n)
	x[:N] = burst_ - burst_.mean()
	g = 0.996 ** (220 / f)
	# y = x + g * (two-point average) * (fractional all-pass) * z^-N y
	a = np.zeros(N + 3)
	a[0] = 1.0
	a[1] = c
	a[N] -= g * 0.5 * c
	a[N + 1] -= g * 0.5 * (1 + c)
	a[N + 2] -= g * 0.5
	y = lfilter([1.0, c], a, x)
	return norm(y * np.clip((dur - tvec(dur)) / min(0.08, dur / 3), 0, 1))


def soft_strings(rng, midis, dur: float, attack: float) -> np.ndarray:
	"""A small, warm string pad: detuned players, gentle vibrato, rolled-off top."""
	t = tvec(dur)
	out = np.zeros(len(t))
	for m in midis:
		for _ in range(3):
			f = hz(m) * 2 ** (rng.normal(0, 6) / 1200)
			phase = np.cumsum(f * 2 ** (9 * np.sin(2 * np.pi * rng.uniform(4.8, 5.8) * t + rng.uniform(0, 6.3))
				/ 1200)) / SR + rng.uniform()
			out += additive_saw(phase, 3200, f)
	out = butter_f(out, "lowpass", 2200)
	e = np.clip(t / attack, 0, 1) * np.clip((dur - t) / (dur * 0.4), 0, 1)
	return norm(out * e ** 1.3)


def kalimba(rng, midi: float, dur: float = 1.4) -> np.ndarray:
	f = hz(midi)
	x = modal(dur, [(f, 1.0, 1.3), (f * 1.003, 0.35, 1.1), (f * 2.0, 0.08, 0.5), (f * 5.93, 0.09, 0.1)], rng)
	x = norm(x) + 0.12 * place(dur, [(norm(burst(0.012, 0.002, 500, 3000, rng)), 0, 1.0)])
	return norm(x * np.clip(tvec(dur) / 0.003, 0, 1) * np.clip((dur - tvec(dur)) / 0.15, 0, 1))


def marimba(rng, midi: float, dur: float = 0.6) -> np.ndarray:
	f = hz(midi)
	x = modal(dur, [(f, 1.0, 0.6), (f * 3.93, 0.2, 0.12), (f * 9.2, 0.05, 0.04)], rng)
	x = norm(x) + 0.1 * place(dur, [(norm(knock(0.03, 0.006, 1500, rng)), 0, 1.0)])
	return norm(x * np.clip(tvec(dur) / 0.002, 0, 1) * np.clip((dur - tvec(dur)) / 0.08, 0, 1))


def flute(rng, midi: float, dur: float) -> np.ndarray:
	n = nsamp(dur)
	t = np.arange(n) / SR
	vib = np.clip((t - 0.18) / 0.3, 0, 1) * 0.22 * np.sin(2 * np.pi * 5.3 * t)
	f = hz(midi) * 2 ** ((vib - 0.5 * np.exp(-t / 0.025) + 0.04 * smooth(n, rng, 7)) / 12)
	ph = 2 * np.pi * np.cumsum(f) / SR
	x = np.sin(ph) + 0.28 * np.sin(2 * ph + 0.4) + 0.09 * np.sin(3 * ph + 1.1)
	breath = biquad(norm(colored(n, rng, -0.3, 400, 8000)), "bandpass", min(hz(midi) * 2, 5000), 2.0)
	e = curve(n, [(0, 0), (min(0.06 / dur, 0.3), 1), (0.75, 0.85), (1, 0)], 0.01)
	return (x * 0.7 + breath * 0.35 + burst(dur, 0.02, 900, 4000, rng) * 0.08) * e


def loop_place(period: float, events) -> np.ndarray:
	"""Three periods with every event repeated in each, so the middle one loops seamlessly."""
	return place(period * 3, [(x, st + k * period, g) for k in range(3) for x, st, g in events if st + k * period >= 0])


# --- Ambience loops -----------------------------------------------------------------------------------

def bird(rng, species: int) -> np.ndarray:
	"""One song phrase. Songbirds really are near-pure whistles: fast sweeps and trills."""
	def note(f_pts, d, h=0.08, am: float = 0.0, rate: float = 40):
		n = nsamp(d)
		t = np.arange(n) / SR
		f = curve(n, f_pts, 0.006) * (1 + 0.006 * smooth(n, rng, 60))
		ph = 2 * np.pi * np.cumsum(f) / SR
		e = curve(n, [(0, 0), (0.2, 1), (0.75, 0.8), (1, 0)], 0.004)
		if am:
			e = e * (1 - am + am * np.sin(np.pi * rate * t) ** 2)
		return (np.sin(ph) + h * np.sin(2 * ph)) * e

	ev = []
	t = 0.0
	if species == 0:  # tit: two-note "tee-cher", repeated
		f = rng.uniform(3900, 4400)
		for _ in range(rng.integers(3, 5)):
			ev += [(note([(0, f * 1.04), (1, f)], 0.09), t, 1.0), (note([(0, f * 0.76), (1, f * 0.73)], 0.11), t + 0.12, 0.8)]
			t += 0.29
	elif species == 1:  # robin / blackbird warble
		for _ in range(rng.integers(5, 9)):
			d = rng.uniform(0.07, 0.17)
			f = rng.uniform(1900, 4200)
			ev.append((note([(0, f), (0.4, f * rng.uniform(0.75, 1.4)), (1, f * rng.uniform(0.7, 1.3))], d,
				am=float(rng.choice([0, 0, 0.7])), rate=rng.uniform(35, 70)), t, rng.uniform(0.6, 1.0)))
			t += d + rng.uniform(0.02, 0.09)
	elif species == 2:  # finch trill
		f = rng.uniform(4300, 5200)
		for i in range(rng.integers(9, 15)):
			ev.append((note([(0, f * 1.25), (1, f * 0.82)], 0.035), t, 0.5 + 0.5 * math.sin(min(i / 9, 1) * 3)))
			t += 0.058
	else:  # dove: low soft "hoo HOO hoo"
		for d, f, g in [(0.22, 560, 0.7), (0.42, 620, 1.0), (0.3, 540, 0.8)]:
			ev.append((note([(0, f * 0.92), (0.3, f), (1, f * 0.94)], d, h=0.15, am=0.2, rate=28), t, g))
			t += d + 0.09
	return norm(place(t + 0.2, ev))


@sfx("amb_farm", period=12.0, mono=False)
def amb_farm(s, v, rng):
	L = 12.0
	n = nsamp(L)
	t = np.arange(n) / SR
	for side, pan in [("L", -0.8), ("R", 0.8)]:
		gust = 0.55 + 0.3 * lfo(t, L, 1, rng) + 0.15 * lfo(t, L, 3, rng)
		breeze = norm(fft_band(colored(n, rng, -1.2), 90, 1100)) * gust
		s.layer(np.tile(breeze, 3), db=-11, pan=pan, label=f"Breeze {side}")
		ev = []
		for _ in range(5):
			d = rng.uniform(1.0, 2.6)
			ev.append((rustle(rng, d, 170, 1800, 6500, [(0, 0), (0.45, 1), (1, 0)]), rng.uniform(0, L), rng.uniform(0.4, 1.0)))
		s.layer(loop_place(L, ev), db=-13, pan=pan, fx=[lp(6000)], label=f"Leaves {side}")
	for i, (species, st, db, pan) in enumerate([(0, 0.6, -4, -0.6), (1, 2.9, -2, 0.5), (3, 4.6, -5, -0.25),
			(2, 6.4, -9, 0.75), (1, 8.1, -7, -0.8), (0, 9.7, -10, 0.3), (2, 11.0, -14, -0.4)]):
		s.layer(loop_place(L, [(bird(rng, species), st, 1.0)]), db=db, pan=pan, fx=[hp(400), lp(8000)],
			label=f"Bird {i}")
	s.bus(room(14, 1.2, 70, 5000, 30, 200))


@sfx("amb_sky", period=10.0, mono=False)
def amb_sky(s, v, rng):
	L = 10.0
	n = nsamp(L)
	t = np.arange(n) / SR
	for side, pan in [("L", -0.85), ("R", 0.85)]:
		body = norm(fft_band(colored(n, rng, -1.4), 70, 900)) * (0.7 + 0.2 * lfo(t, L, 2, rng) + 0.1 * lfo(t, L, 5, rng))
		s.layer(np.tile(body, 3), db=-4, pan=pan, label=f"Wind {side}")
		fc = 800 * 2 ** (0.45 * lfo(t, L, 1, rng) + 0.2 * lfo(t, L, 3, rng))
		high = tv_filter(np.tile(colored(n, rng, -0.6, 150, 6000), 3), "bandpass", np.tile(fc, 3), 3.0)
		s.layer(norm(high) * np.tile(0.6 + 0.4 * lfo(t, L, 2, rng), 3), db=-9, pan=pan, label=f"High {side}")
	s.bus(lp(5500), room(18, 1.6, 90, 4500, 25, 100))


# --- Music loops ------------------------------------------------------------------------------------

@sfx("music_home", period=32.0, mono=False)
def music_home(s, v, rng):
	# C major, 90 BPM, 12 bars = 32 s: kalimba tune over soft pads, plucked arpeggios and a round bass.
	L = 32.0
	beat = 60 / 90
	bar = beat * 4
	chords = ["C", "Am", "F", "G", "C", "Em", "F", "G", "Am", "F", "Dm", "G"]
	voicing = {"C": (36, [60, 64, 67]), "Am": (33, [57, 60, 64]), "F": (41, [57, 60, 65]), "G": (43, [55, 59, 62]),
		"Em": (40, [55, 59, 64]), "Dm": (38, [57, 62, 65])}
	# Melody per bar: (beat, midi).
	tune = [
		[(0, 76), (1, 79), (2, 81), (2.5, 79), (3, 76)], [(0, 72), (1.5, 76), (2, 74), (3, 72)],
		[(0, 69), (1, 72), (2, 77), (3, 76)], [(0, 74), (2, 71), (3, 74)],
		[(0, 76), (1, 79), (2, 84), (3, 81)], [(0, 79), (1.5, 76), (2, 71), (3, 76)],
		[(0, 77), (1, 76), (2, 72), (3, 69)], [(0, 71), (1, 74), (2, 79)],
		[(0, 81), (1, 79), (1.5, 76), (2, 72), (3, 76)], [(0, 77), (2, 72), (3, 74)],
		[(0, 74), (1, 77), (2, 76), (3, 74)], [(0, 74), (1, 71), (2, 67), (3.5, 74)]]
	lead, strings_, bass, pads = [], [], [], []
	for i, name in enumerate(chords):
		t0 = i * bar
		root, tones = voicing[name]
		for b, m in tune[i]:
			lead.append((kalimba(rng, m, 1.5), t0 + b * beat + rng.uniform(0, 0.012), rng.uniform(0.75, 1.0)))
		for j, k in enumerate([0, 1, 2, 3, 2, 1, 2, 1]):
			m = tones[k] if k < 3 else tones[0] + 12
			strings_.append((pluck_string(rng, m, 1.3, 0.3), t0 + j * beat / 2 + rng.uniform(0, 0.01),
				(1.0, 0.55, 0.65, 0.8, 0.75, 0.5, 0.6, 0.5)[j]))
		bass.append((pluck_string(rng, root + 12, 1.8, 0.2), t0, 1.0))
		bass.append((pluck_string(rng, root + 19, 1.2, 0.2), t0 + 2 * beat, 0.6))
		pads.append((soft_strings(rng, tones, bar + 0.8, 0.9), (t0 - 0.3) % L, 1.0))
	s.layer(loop_place(L, lead), db=-3, pan=0.12, fx=[lp(7000)], label="Kalimba")
	s.layer(loop_place(L, strings_), db=-9, pan=-0.35, fx=[lp(4200)], label="Plucks")
	s.layer(loop_place(L, bass), db=-6, fx=[lp(1200)], label="Bass")
	s.layer(loop_place(L, pads), db=-11, pan=0.25, fx=[hp(150), lp(2000)], label="Pad")
	s.bus(comp(-18, 2, 20, 250), lp(8000), plate(22, 1.9, 5500, 18))


@sfx("music_trip", period=32.0, mono=False)
def music_trip(s, v, rng):
	# D mixolydian-leaning major, 120 BPM, 16 bars = 32 s: hand drums, marimba ostinato, flute lead.
	L = 32.0
	beat = 0.5
	bar = 2.0
	chords = ["D", "D", "G", "D", "D", "C", "G", "A", "Bm", "G", "D", "A", "Bm", "G", "C", "A"]
	voicing = {"D": (38, [62, 66, 69]), "G": (43, [62, 67, 71]), "C": (36, [60, 64, 67]), "A": (45, [61, 64, 69]),
		"Bm": (35, [62, 66, 71])}
	# Flute phrases per bar: (beat, midi, beats).
	tune = [
		[(0, 74, 1.5), (1.5, 76, 0.5), (2, 78, 1), (3, 81, 1)], [(0, 78, 2.5), (3, 76, 0.5), (3.5, 74, 0.5)],
		[(0, 79, 1.5), (1.5, 81, 0.5), (2, 83, 1), (3, 79, 1)], [(0, 81, 3)],
		[(0, 74, 1.5), (1.5, 76, 0.5), (2, 78, 1), (3, 81, 1)], [(0, 79, 1), (1, 76, 1), (2, 72, 1.5), (3.5, 76, 0.5)],
		[(0, 74, 1), (1, 79, 1), (2, 83, 2)], [(0, 81, 1.5), (1.5, 76, 0.5), (2, 73, 1.5)],
		[(0, 83, 2), (2, 81, 1), (3, 78, 1)], [(0, 79, 2.5), (2.5, 81, 0.5), (3, 83, 1)],
		[(0, 81, 1), (1, 78, 1), (2, 74, 2)], [(0, 76, 2.5), (3, 73, 0.5), (3.5, 76, 0.5)],
		[(0, 83, 1.5), (1.5, 85, 0.5), (2, 86, 2)], [(0, 83, 1), (1, 81, 1), (2, 79, 2)],
		[(0, 76, 1), (1, 79, 1), (2, 84, 1.5), (3.5, 83, 0.5)], [(0, 81, 2), (2, 76, 1.5)]]
	drum_lo, drum_hi, shake_, mar, lead, bass, pads = [], [], [], [], [], [], []

	def drum(f: float, tau: float, slap: float) -> np.ndarray:
		return norm(mix((thump(f * 1.5, f, tau, 0.4), 0.9), (norm(modal(0.3, [(f * 1.59, 0.4, 0.15), (f * 2.3, 0.2, 0.08)], rng)), 0.4),
			(burst(0.03, 0.004, 300, 4000, rng, -0.5), slap)))

	lows = [drum(78, 0.11, 0.25) for _ in range(3)]
	opens = [drum(175, 0.07, 0.3) for _ in range(3)]
	slaps = [drum(290, 0.025, 0.9) for _ in range(3)]
	shk = [norm(burst(0.07, 0.018, 3500, 8000, rng) * np.clip(tvec(0.07) / 0.012, 0, 1)) for _ in range(5)]
	for i, name in enumerate(chords):
		t0 = i * bar
		root, tones = voicing[name]
		for b, g in [(0, 1.0), (1.5, 0.6), (2.5, 0.75)]:
			drum_lo.append((lows[(i + int(b)) % 3], t0 + b * beat, g))
		for b, x, g in [(0.5, opens, 0.5), (1, slaps, 0.8), (1.75, opens, 0.4), (2, opens, 0.7), (3, slaps, 1.0), (3.5, opens, 0.65)]:
			drum_hi.append((x[int(rng.integers(3))], t0 + b * beat + rng.uniform(0, 0.008), g * rng.uniform(0.85, 1.0)))
		if i % 4 == 3:
			for j in range(4):
				drum_hi.append((opens[j % 3], t0 + (3 + j / 4) * beat, 0.4 + 0.15 * j))
		for j in range(8):
			shake_.append((shk[int(rng.integers(5))], t0 + j * beat / 2, (0.9, 0.45, 0.65, 0.45)[j % 4]))
		for j, k in enumerate([0, 2, 1, 2, 0, 2, 1, 2]):
			mar.append((marimba(rng, tones[k] + (12 if j in (3, 6) else 0)), t0 + j * beat / 2, 1.0 if j % 4 == 0 else 0.65))
		for b, m in [(0, root), (1.5, root), (2.5, root + 7)]:
			bass.append((pluck_string(rng, m + 12, 0.7, 0.25), t0 + b * beat, 1.0 if b == 0 else 0.7))
		for b, m, d in tune[i]:
			lead.append((norm(flute(rng, m, d * beat * 0.96)), t0 + b * beat, 0.9))
		pads.append((soft_strings(rng, tones, bar + 0.3, 0.35), (t0 - 0.1) % L, 1.0))
	s.layer(loop_place(L, drum_lo), db=-5, fx=[lp(3000)], label="Low drum")
	s.layer(loop_place(L, drum_hi), db=-10, pan=-0.3, fx=[lp(6000)], label="Hand drum")
	s.layer(loop_place(L, shake_), db=-20, pan=0.45, label="Shaker")
	s.layer(loop_place(L, mar), db=-9, pan=0.3, fx=[lp(6000)], label="Marimba")
	s.layer(loop_place(L, lead), db=-6, pan=-0.1, fx=[lp(6500)], label="Flute")
	s.layer(loop_place(L, bass), db=-6, fx=[lp(1400)], label="Bass")
	s.layer(loop_place(L, pads), db=-17, fx=[hp(180), lp(2200)], label="Pad")
	s.bus(comp(-18, 2.5, 15, 180), lp(9000), plate(17, 1.5, 6000, 14))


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

def finish(x: np.ndarray, mono: bool, period: float | None) -> tuple[np.ndarray, int]:
	"""DC removal, loop slicing or tail trim, mono fold, resampling to the delivery rate and level:
	one-shots peak at -1 dBFS, loops sit at LOOP_LUFS."""
	x = sosfilt(butter(2, 18, "highpass", fs=SR, output="sos"), x, axis=0)
	if period:
		p = nsamp(period)
		xf = nsamp(0.25)
		y = x[p:2 * p].copy()
		w = np.sin(np.linspace(0, np.pi / 2, xf))[:, None] ** 2
		y[:xf] = x[p:p + xf] * w + x[2 * p:2 * p + xf] * (1 - w)
	else:
		level = np.max(np.abs(x), axis=1)
		above = np.nonzero(level > level.max() * 10 ** (TRIM_DB / 20))[0]
		end = min(len(x), above[-1] + nsamp(0.02))
		y = x[:end].copy()
		fade = min(nsamp(0.025), end // 4)
		y[-fade:] *= np.cos(np.linspace(0, np.pi / 2, fade))[:, None] ** 2
		y[:nsamp(0.001)] *= np.linspace(0, 1, nsamp(0.001))[:, None]
	if mono:
		y = y.mean(axis=1, keepdims=True)
	if period:
		# FFT resampling is circular, so the loop stays seamless.
		rate = LOW_SR
		y = resample(y, int(round(period * rate)), axis=0)
		y *= 10 ** ((LOOP_LUFS - lufs(y, rate)) / 20)
		top = np.max(np.abs(y))
		ceiling = 10 ** (PEAK_DBFS / 20)
		if top > ceiling:
			# Soft-limit the few peaks above the ceiling rather than dropping the whole loop.
			knee = ceiling * 0.7
			over = np.abs(y) > knee
			y[over] = np.sign(y[over]) * (knee + (ceiling - knee) * np.tanh((np.abs(y[over]) - knee) / (ceiling - knee)))
	else:
		spec = np.abs(np.fft.rfft(y, axis=0)) ** 2
		high = spec[np.fft.rfftfreq(len(y), 1 / SR) > 10500].sum() / spec.sum()
		rate = BRIGHT_SR if 10 * math.log10(high + 1e-12) > BRIGHT_DB else LOW_SR
		g = math.gcd(rate, SR)
		y = resample_poly(y, rate // g, SR // g, axis=0)
		y = y / np.max(np.abs(y)) * 10 ** (PEAK_DBFS / 20)
	return y, rate


def lufs(y: np.ndarray, rate: int) -> float:
	"""Integrated loudness after BS.1770 K-weighting (ungated: the loops have no silent stretches)."""
	def biq(b, a, x):
		return lfilter(np.array(b) / a[0], np.array(a) / a[0], x, axis=0)

	# K-weighting stages (high shelf +4 dB above 1.7 kHz, then 38 Hz high-pass) for any rate.
	A, w, q = 10 ** (3.999843853973347 / 40), 2 * math.pi * 1681.974450955533 / rate, 0.7071752369554196
	al, cw = math.sin(w) / (2 * q), math.cos(w)
	rA = 2 * math.sqrt(A) * al
	z = biq([A * ((A + 1) + (A - 1) * cw + rA), -2 * A * ((A - 1) + (A + 1) * cw), A * ((A + 1) + (A - 1) * cw - rA)],
		[(A + 1) - (A - 1) * cw + rA, 2 * ((A - 1) - (A + 1) * cw), (A + 1) - (A - 1) * cw - rA], y)
	w = 2 * math.pi * 38.13547087602444 / rate
	al, cw = math.sin(w) / (2 * 0.5003270373238773), math.cos(w)
	z = biq([(1 + cw) / 2, -(1 + cw), (1 + cw) / 2], [1 + al, -2 * cw, 1 - al], z)
	return -0.691 + 10 * math.log10(np.sum(np.mean(z ** 2, axis=0)) * (2 if y.shape[1] == 1 else 1) + 1e-12)


def loudness(y: np.ndarray, rate: int) -> float:
	"""Short-term loudness in dB: the loudest 100 ms window after K-weighting-like emphasis."""
	m = y.mean(axis=1)
	m = sosfilt(butter(2, 60, "highpass", fs=rate, output="sos"), m)
	w = int(rate * 0.1)
	if len(m) < w:
		m = np.pad(m, (0, w - len(m)))
	power = np.convolve(m ** 2, np.ones(w) / w, "valid")
	return 10 * math.log10(power.max() + 1e-12)


def stats(path: Path, loop: bool) -> dict:
	x = read_wav(path)
	with wave.open(str(path), "rb") as w:
		rate = w.getframerate()
	m = x.mean(axis=1)
	spec = np.abs(np.fft.rfft(m)) ** 2
	f = np.fft.rfftfreq(len(m), 1 / rate)
	d = {"file": path.name, "seconds": round(len(x) / rate, 3), "channels": x.shape[1], "rate": rate,
		"peak_db": round(20 * math.log10(np.max(np.abs(x)) + 1e-12), 2),
		"lufs": round(lufs(x, rate), 1),
		"centroid_hz": int(np.sum(f * spec) / np.sum(spec)),
		"clipped": int(np.sum(np.abs(x) >= 0.999))}
	if loop:
		# Jump across the seam relative to the 99th-percentile sample step (<= 1 is inaudible),
		# and the level of the 50 ms on each side of it.
		steps = np.abs(np.diff(x, axis=0))
		d["seam_step"] = round(float(np.max(np.abs(x[0] - x[-1]) / (np.percentile(steps, 99, axis=0) + 1e-12))), 2)
		k = rate // 20
		rms = lambda a: 10 * math.log10(np.mean(a ** 2) + 1e-12)
		d["seam_level_db"] = round(rms(m[:k]) - rms(m[-k:]), 1)
	return d


def take_stems(name: str, takes: int) -> list[str]:
	return [name] if takes == 1 else [f"{name}_{k}" for k in range(1, takes + 1)]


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
		y, rate = finish(raw, r["mono"], r["period"])
		finished.append((stem, y, rate, rng))
		shutil.rmtree(WORK_DIR / stem, ignore_errors=True)
	quietest = min(loudness(y, rate) for _, y, rate, _ in finished)
	out = []
	for stem, y, rate, rng in finished:
		path = OUT_DIR / f"{stem}.wav"
		write_wav16(path, y * 10 ** ((quietest - loudness(y, rate)) / 20), rng, rate, loop=bool(r["period"]))
		out.append(stats(path, bool(r["period"])))
		print(json.dumps(out[-1]), flush=True)
	return out


def report(stems: list[str], out: Path, cols: int = 5, rows: int = 6) -> None:
	"""Contact sheets: per file a waveform over a log-frequency spectrogram (40 Hz - 16 kHz,
	70 dB range), labelled with name and length, for checking by eye."""
	from PIL import Image, ImageDraw

	out.mkdir(parents=True, exist_ok=True)
	cw, wh, sh = 380, 50, 170
	stops = np.array([[0, 0, 0], [40, 10, 90], [160, 30, 100], [240, 110, 30], [255, 230, 120], [255, 255, 255]])
	for page in range(0, len(stems), cols * rows):
		sheet = Image.new("RGB", (cols * cw, rows * (wh + sh + 18)), (20, 20, 20))
		draw = ImageDraw.Draw(sheet)
		for i, stem in enumerate(stems[page:page + cols * rows]):
			with wave.open(str(OUT_DIR / f"{stem}.wav"), "rb") as w:
				rate = w.getframerate()
			m = read_wav(OUT_DIR / f"{stem}.wav").mean(axis=1)
			x0, y0 = (i % cols) * cw, (i // cols) * (wh + sh + 18)
			draw.text((x0 + 3, y0 + 3), f"{stem}  {len(m) / rate:.2f}s", fill=(255, 255, 255))
			edges = np.linspace(0, len(m), cw - 3).astype(int)
			for px in range(cw - 4):
				seg = m[edges[px]:max(edges[px + 1], edges[px] + 1)]
				mid = y0 + 18 + wh // 2
				draw.line([(x0 + px, mid - seg.max() * wh / 2), (x0 + px, mid - seg.min() * wh / 2)], fill=(80, 190, 255))
			nfft = 1024
			pos = np.linspace(0, len(m), cw - 4).astype(int)
			pad = np.pad(m, (nfft // 2, nfft))
			frames = np.stack([pad[p:p + nfft] for p in pos]) * np.hanning(nfft)
			mag = 20 * np.log10(np.abs(np.fft.rfft(frames, axis=1)) / (nfft / 4) + 1e-9)
			freqs = 40 * (16000 / 40) ** (np.linspace(1, 0, sh))
			img = np.stack([np.interp(freqs, np.fft.rfftfreq(nfft, 1 / rate), row, right=-120) for row in mag], 1)
			v = np.clip((img - (img.max() - 70)) / 70, 0, 1) * (len(stops) - 1)
			rgb = np.stack([np.interp(v, np.arange(len(stops)), stops[:, c]) for c in range(3)], 2)
			sheet.paste(Image.fromarray(rgb.astype(np.uint8)), (x0, y0 + 18 + wh))
		sheet.save(out / f"sheet_{page // (cols * rows) + 1}.png")


def main() -> int:
	ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
	ap.add_argument("--port", type=int, default=47123)
	ap.add_argument("--only", nargs="*", help="sound names to build (default: all)")
	ap.add_argument("--sessions", type=Path, help="also save each SoundCraft session under this folder")
	ap.add_argument("--report", type=Path, help="write waveform/spectrogram contact sheets here")
	ap.add_argument("--offline", action="store_true",
		help="render with the numpy stand-ins for SoundCraft's effects (no SoundCraft)")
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
	if sc:
		sc.call("engine.execute", {"command": "app.quit", "params": {}})
	if args.report:
		report([st for nm in names for st in take_stems(nm, RECIPES[nm]["takes"])], args.report)
	return 0


if __name__ == "__main__":
	sys.exit(main())
