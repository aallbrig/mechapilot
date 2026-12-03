class_name SfxSynth
extends RefCounted
## Renders a sound effect from its SynthVoice layers into an AudioStreamWAV, in
## slices of at most SLICE_SAMPLES samples of work each, so the game can spread
## the work over frames (slice()) or do it at once (render()). The noise comes
## from a seeded generator, so a sound renders the same way every time.

## The stages of one render.
enum Stage { VOICES, GAIN, ENCODE, DONE }

## The most samples one slice of work touches.
const SLICE_SAMPLES: int = 2048
## Attack and release ramps (s), so no layer clicks at its edges.
const ATTACK: float = 0.002
const RELEASE: float = 0.01
## The whole sound's gain before it is limited to full scale.
const GAIN: float = 0.9

var _voices: Array[SynthVoice]
var _rate: float = float(Pcm.MIX_RATE)
var _samples: PackedFloat32Array = PackedFloat32Array()
var _data: PackedByteArray = PackedByteArray()
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _stage: Stage = Stage.VOICES
var _stream: AudioStreamWAV = null
var _work: int = 0
## The voice being mixed, how far, and its oscillator and noise state.
var _voice: int = 0
var _n: int = 0
var _phase: float = 0.0
var _low: float = 0.0
## Where the gain and encode passes are.
var _at: int = 0


func _init(voices: Array[SynthVoice], noise_seed: int) -> void:
	_voices = voices
	_rng.seed = noise_seed
	var length: float = 0.0
	for voice: SynthVoice in voices:
		length = maxf(length, voice.end_time())
	var _sized: int = _samples.resize(ceili(length * _rate) + 1)


## Render `voices` mixed together, the noise seeded with `noise_seed`, at once.
static func render(voices: Array[SynthVoice], noise_seed: int) -> AudioStreamWAV:
	var synth: SfxSynth = SfxSynth.new(voices, noise_seed)
	while synth.stream() == null:
		var _done: int = synth.slice()
	return synth.stream()


## The finished stream, or null while rendering.
func stream() -> AudioStreamWAV:
	return _stream


## Samples of work done so far (load-independent cost).
func work_done() -> int:
	return _work


## Do one slice of work (at most SLICE_SAMPLES samples); returns how many.
func slice() -> int:
	var done: int = 0
	match _stage:
		Stage.VOICES:
			done = _slice_voices()
		Stage.GAIN:
			done = mini(SLICE_SAMPLES, _samples.size() - _at)
			for i: int in range(_at, _at + done):
				_samples[i] = clampf(_samples[i] * GAIN, -1.0, 1.0)
			_at += done
			if _at >= _samples.size():
				_at = 0
				_stage = Stage.ENCODE
				var _sized: int = _data.resize(_samples.size() * 2)
		Stage.ENCODE:
			done = mini(SLICE_SAMPLES, _samples.size() - _at)
			Pcm.encode(_samples, _data, _at, _at + done)
			_at += done
			if _at >= _samples.size():
				_stream = Pcm.wav_of(_data, _samples.size(), false)
				_stage = Stage.DONE
		Stage.DONE:
			pass
	_work += done
	return done


func _slice_voices() -> int:
	if _voice >= _voices.size():
		_stage = Stage.GAIN
		return 0
	var voice: SynthVoice = _voices[_voice]
	var first: int = floori(voice.delay * _rate)
	# A voice stops at its end or at the end of the sound, whichever is first.
	var count: int = mini(floori(voice.duration * _rate), _samples.size() - first)
	var to: int = mini(count, _n + SLICE_SAMPLES)
	var from: int = _n
	var dt: float = 1.0 / _rate
	var ratio: float = voice.freq_end / maxf(voice.freq_start, 1.0)
	for n: int in range(from, to):
		var t: float = float(n) * dt
		var k: float = t / voice.duration
		var env: float = 1.0 if voice.flat else (1.0 - k) * (1.0 - k)
		env *= minf(1.0, t / ATTACK) * minf(1.0, (voice.duration - t) / RELEASE)
		var freq: float = voice.freq_start * pow(ratio, k)
		_phase = fmod(_phase + freq * dt, 1.0)
		var wave: float = 1.0 if _phase < voice.duty else -1.0
		_low += (_rng.randf_range(-1.0, 1.0) - _low) * voice.cutoff
		_samples[first + n] += (wave * voice.square + _low * voice.noise) * env * voice.volume
	_n = maxi(to, from)
	if _n >= count:
		_voice += 1
		_n = 0
		_phase = 0.0
		_low = 0.0
	return maxi(to - from, 0)
