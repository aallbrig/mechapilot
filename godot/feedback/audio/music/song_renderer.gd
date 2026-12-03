class_name SongRenderer
extends RefCounted
## Synthesizes a Song into an AudioStreamWAV in slices of at most SLICE_SAMPLES
## samples of work each (synthesizing a note, mixing it in, applying the gain,
## encoding), so the work can be spread over frames (step()) or done at once
## (render_all()) and no single slice can stall a frame, however long the song
## or its notes (#198). The chiptune voices: a 25% pulse lead with a late
## vibrato, a square harmony, a triangle bass, a thin 12.5% pulse arpeggio, and
## noise-and-sine drums. A looping song is exactly a whole number of bars long,
## so its loop is seamless.

## What the renderer does next.
enum Stage { NOTES, GAIN, ENCODE, DONE }

## The most samples one slice of work touches.
const SLICE_SAMPLES: int = 2048
## Melodic envelope: attack, decay to the sustain level, release (s).
const ATTACK: float = 0.004
const DECAY: float = 0.09
const SUSTAIN: float = 0.7
const RELEASE: float = 0.03
const LEAD_DUTY: float = 0.25
const HARMONY_DUTY: float = 0.5
const ARP_DUTY: float = 0.125
## The lead's vibrato: when it starts (s), its rate (Hz) and depth (ratio).
const VIBRATO_DELAY: float = 0.15
const VIBRATO_RATE: float = 5.5
const VIBRATO_DEPTH: float = 0.005
## Drums: length (s), decay rate (1/s) and, for the kick, the pitch sweep (Hz).
const KICK_SECONDS: float = 0.16
const KICK_DECAY: float = 24.0
const KICK_FROM: float = 150.0
const KICK_TO: float = 45.0
const SNARE_SECONDS: float = 0.16
const SNARE_DECAY: float = 22.0
const SNARE_TONE: float = 190.0
const HAT_SECONDS: float = 0.04
const HAT_DECAY: float = 90.0
const OPEN_HAT_SECONDS: float = 0.18
const OPEN_HAT_DECAY: float = 14.0
const NOISE_LOW_PASS: float = 0.35
## The mix's gain before it is limited to full scale.
const GAIN: float = 0.85

var _song: Song
var _rate: float = float(Pcm.MIX_RATE)
var _dt: float = 1.0 / float(Pcm.MIX_RATE)
var _samples: PackedFloat32Array = PackedFloat32Array()
var _data: PackedByteArray = PackedByteArray()
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _stage: Stage = Stage.NOTES
var _channel: int = 0
var _note: int = 0
var _stream: AudioStreamWAV = null
## Each distinct note (instrument, pitch, length) is synthesized once, then mixed.
var _waves: Dictionary[String, PackedFloat32Array] = {}
## Samples of work done so far (synthesized, mixed, gained and encoded).
var _work: int = 0
## The note in progress: its wave, how much of it is synthesized and mixed, and
## the oscillator state carried from one slice to the next.
var _busy: bool = false
var _key: String = ""
var _wave: PackedFloat32Array = PackedFloat32Array()
var _made: int = 0
var _mixed: int = 0
var _mix_count: int = 0
var _first: int = 0
var _volume: float = 0.0
var _instrument: Song.Instrument = Song.Instrument.LEAD
var _drum: Song.Drum = Song.Drum.KICK
var _hz: float = 0.0
var _seconds: float = 0.0
var _decay: float = 0.0
var _phase: float = 0.0
var _low: float = 0.0
## Where the gain and encode passes are.
var _at: int = 0


func _init(song: Song, noise_seed: int) -> void:
	_song = song
	_rng.seed = noise_seed
	var _sized: int = _samples.resize(roundi(song.seconds() * _rate))


## Render slices until `budget_usec` microseconds have passed (at least one
## slice); true once done.
func step(budget_usec: int) -> bool:
	var started: int = Time.get_ticks_usec()
	while _stream == null:
		var _done: int = slice()
		if Time.get_ticks_usec() - started >= budget_usec:
			break
	return _stream != null


func render_all() -> AudioStreamWAV:
	while _stream == null:
		var _done: int = slice()
	return _stream


## The finished stream, or null while rendering.
func stream() -> AudioStreamWAV:
	return _stream


## Samples of work done so far: a measure of the render's cost that does not
## depend on how fast or busy the machine is.
func work_done() -> int:
	return _work


## Do one slice of work (at most SLICE_SAMPLES samples); returns how many.
func slice() -> int:
	var done: int = 0
	match _stage:
		Stage.NOTES:
			done = _slice_notes()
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
				_stream = Pcm.wav_of(_data, _samples.size(), _song.loops)
				_stage = Stage.DONE
		Stage.DONE:
			pass
	_work += done
	return done


func _slice_notes() -> int:
	if not _busy and not _begin_note():
		_stage = Stage.GAIN
		return 0
	if _made < _wave.size():
		var count: int = mini(SLICE_SAMPLES, _wave.size() - _made)
		if _instrument == Song.Instrument.DRUMS:
			_drum_samples(_made, _made + count)
		else:
			_tone_samples(_made, _made + count)
		_made += count
		if _made >= _wave.size():
			_waves[_key] = _wave
		return count
	var mixing: int = mini(SLICE_SAMPLES, _mix_count - _mixed)
	for n: int in range(_mixed, _mixed + mixing):
		_samples[_first + n] += _wave[n] * _volume
	_mixed += mixing
	if _mixed >= _mix_count:
		_busy = false
	return mixing


## Start the next note; false once every channel is done.
func _begin_note() -> bool:
	while _channel < _song.channels.size() and _note >= _song.channels[_channel].notes.size():
		_channel += 1
		_note = 0
	if _channel >= _song.channels.size():
		return false
	var channel: Song.Channel = _song.channels[_channel]
	var note: Song.Note = channel.notes[_note]
	_note += 1
	_busy = true
	_instrument = channel.instrument
	_volume = channel.volume
	_first = _sample_of(note.start)
	_key = "%d:%d:%d" % [channel.instrument, note.pitch, note.length]
	if _waves.has(_key):
		_wave = _waves[_key]
		_made = _wave.size()
	else:
		_wave = PackedFloat32Array()
		_made = 0
		_phase = 0.0
		_low = 0.0
		if channel.instrument == Song.Instrument.DRUMS:
			_begin_drum(note.pitch as Song.Drum)
		else:
			_hz = Song.hz_of(note.pitch)
			_seconds = float(note.length) * _song.step_seconds()
			var _sized: int = _wave.resize(_sample_of(note.length))
	_mixed = 0
	_mix_count = maxi(0, mini(_wave.size(), _samples.size() - _first))
	return true


func _sample_of(at_step: int) -> int:
	return roundi(float(at_step) * _song.step_seconds() * _rate)


## Samples [from, to) of the note: MIDI pitch `_hz`, `_seconds` long, at full volume.
func _tone_samples(from: int, to: int) -> void:
	var duty: float = _duty(_instrument)
	for n: int in range(from, to):
		var t: float = float(n) * _dt
		var bend: float = 1.0
		if _instrument == Song.Instrument.LEAD and t > VIBRATO_DELAY:
			bend += VIBRATO_DEPTH * sin(TAU * VIBRATO_RATE * (t - VIBRATO_DELAY))
		_phase += _hz * bend * _dt
		if _phase >= 1.0:
			_phase -= 1.0
		var value: float
		if _instrument == Song.Instrument.BASS:
			value = 4.0 * absf(_phase - 0.5) - 1.0
		else:
			value = 1.0 if _phase < duty else -1.0
		_wave[n] = value * _envelope(t, _seconds)


func _begin_drum(drum: Song.Drum) -> void:
	_drum = drum
	_seconds = HAT_SECONDS
	_decay = HAT_DECAY
	match drum:
		Song.Drum.KICK:
			_seconds = KICK_SECONDS
			_decay = KICK_DECAY
		Song.Drum.SNARE:
			_seconds = SNARE_SECONDS
			_decay = SNARE_DECAY
		Song.Drum.OPEN_HAT:
			_seconds = OPEN_HAT_SECONDS
			_decay = OPEN_HAT_DECAY
		Song.Drum.HAT:
			pass
	var _sized: int = _wave.resize(roundi(_seconds * _rate))


## Samples [from, to) of one hit of `_drum` at full volume.
func _drum_samples(from: int, to: int) -> void:
	for n: int in range(from, to):
		var t: float = float(n) * _dt
		var env: float = exp(-_decay * t) * minf(1.0, (_seconds - t) / RELEASE)
		var white: float = _rng.randf_range(-1.0, 1.0)
		_low += (white - _low) * NOISE_LOW_PASS
		var value: float
		if _drum == Song.Drum.KICK:
			var hz: float = KICK_TO + (KICK_FROM - KICK_TO) * exp(-_decay * t)
			_phase = fmod(_phase + hz * _dt, 1.0)
			value = sin(TAU * _phase)
		elif _drum == Song.Drum.SNARE:
			_phase = fmod(_phase + SNARE_TONE * _dt, 1.0)
			value = 0.7 * _low + 0.3 * sin(TAU * _phase)
		else:
			value = white - _low
		_wave[n] = value * env


static func _duty(instrument: Song.Instrument) -> float:
	if instrument == Song.Instrument.LEAD:
		return LEAD_DUTY
	if instrument == Song.Instrument.ARP:
		return ARP_DUTY
	return HARMONY_DUTY


static func _envelope(t: float, seconds: float) -> float:
	var level: float = SUSTAIN + (1.0 - SUSTAIN) * maxf(0.0, 1.0 - t / DECAY)
	return level * minf(1.0, t / ATTACK) * clampf((seconds - t) / RELEASE, 0.0, 1.0)
