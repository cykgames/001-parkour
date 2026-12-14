extends Node
## Procedural chiptune music: nine tracks synthesised in real time, one per
## musical mood, mapped to the 17 level themes.
##
## Nothing here loads an audio file. Each track is a note pattern plus a
## tempo, and [AudioStreamGenerator] turns it into samples on the fly, so the
## game ships with no music assets and no licensing to track. Two players
## crossfade between tracks, and the whole thing is cheap enough for a phone:
## one pre-allocated buffer per channel, no per-frame allocation.
##
## Usage: [code]Music.play_track(Music.track_for_level("GRASSLAND"))[/code]
## Music is fully disabled in headless mode (no players are even created),
## so headless boots and autopilot runs never touch audio.

const SAMPLE_RATE := 22050.0
## Seconds of audio buffered per channel. Long enough to survive a slow frame.
const BUFFER_SECONDS := 0.12
## Crossfade length between tracks, in seconds.
const CROSSFADE_SECONDS := 0.5
## Volume a channel fades from/to when it is not the audible one.
const FADE_FLOOR_DB := -40.0
## Master music volume, in dB (replaces the old -23 dB bgm.wav loop).
const MUSIC_DB := -12.0

## Bit flags for one drum step.
const DRUM_KICK := 1
const DRUM_SNARE := 2
const DRUM_HAT := 4

## The nine tracks. Every pattern is a run of 16th notes; -1 is a rest and
## any other number is a MIDI note. Drum steps are bit flags (see above).
## Each track differs in scale, tempo, timbre and rhythm on purpose:
##  - meadow:         bright and bouncy, square lead, four-on-the-floor hats.
##  - desert_groove:  warm syncopated D-minor groove, triangle lead, light kit.
##  - driving:        tense E-minor 8th-note bass, kick on every beat.
##  - frost:          icy slow triangle bells over a sparse bass, no drums.
##  - ethereal:       dreamy sawtooth pads, long notes, no drums.
##  - mysterious:     dark sparse C#-minor drone with minor-2nd tension.
##  - soaring:        airy epic G-major melody with octave leaps, light kit.
##  - neon_rush:      fast A-harmonic-minor cyberpunk run, saw lead, driving kit.
##  - orbital_drift:  slow D-dorian space ambient, sparse long pads, no drums.
## (static var, not const: PackedInt32Array literals are not constant
## expressions in GDScript.)
static var TRACKS: Dictionary = {
	&"meadow": {
		"tempo": 132.0,
		"spb": 4,
		"lead": PackedInt32Array([
			72, -1, 76, -1, 79, -1, 76, -1, 74, -1, 71, -1, 67, -1, 71, -1,
			72, -1, 76, -1, 79, -1, 84, -1, 81, -1, 79, -1, 76, -1, 72, -1,
		]),
		"bass": PackedInt32Array([
			48, -1, 48, -1, 55, -1, 55, -1, 50, -1, 50, -1, 43, -1, 43, -1,
			48, -1, 48, -1, 55, -1, 55, -1, 53, -1, 53, -1, 55, -1, 55, -1,
		]),
		"arp": PackedInt32Array([
			-1, 76, -1, 79, -1, 84, -1, 79, -1, 77, -1, 74, -1, 71, -1, 67,
			-1, 76, -1, 79, -1, 84, -1, 88, -1, 84, -1, 81, -1, 79, -1, 76,
		]),
		"drums": PackedInt32Array([
			5, 4, 6, 4, 5, 4, 6, 4, 5, 4, 6, 4, 5, 4, 6, 4,
			5, 4, 6, 4, 5, 4, 6, 4, 5, 4, 6, 4, 5, 4, 6, 7,
		]),
		"lead_wave": 0,
		"lead_tau": 0.35,
		"lead_amp": 0.15,
		"bass_wave": 0,
		"bass_tau": 0.30,
		"bass_amp": 0.19,
		"arp_wave": 0,
		"arp_tau": 0.18,
		"arp_amp": 0.07,
	},
	&"desert_groove": {
		"tempo": 104.0,
		"spb": 4,
		"lead": PackedInt32Array([
			74, -1, -1, -1, 77, -1, 75, -1, 74, -1, -1, 72, -1, -1, 70, -1,
			69, -1, -1, -1, 70, -1, 72, -1, 74, -1, -1, 75, -1, 77, -1, 74,
		]),
		"bass": PackedInt32Array([
			38, -1, -1, 38, -1, -1, 45, -1, 38, -1, -1, 41, -1, -1, 45, -1,
			38, -1, -1, 38, -1, -1, 45, -1, 43, -1, -1, 41, -1, -1, 38, -1,
		]),
		"arp": PackedInt32Array([
			-1, -1, 86, -1, -1, -1, -1, -1, -1, 84, -1, -1, -1, -1, -1, -1,
			-1, -1, 82, -1, -1, -1, -1, -1, -1, 81, -1, -1, -1, -1, -1, -1,
		]),
		"drums": PackedInt32Array([
			1, -1, 6, -1, 2, -1, 6, -1, 1, -1, 6, -1, 2, -1, 6, -1,
			1, -1, 6, -1, 2, -1, 6, -1, 1, -1, 6, 4, 2, -1, 6, 7,
		]),
		"lead_wave": 1,
		"lead_tau": 0.9,
		"lead_amp": 0.14,
		"bass_wave": 1,
		"bass_tau": 0.5,
		"bass_amp": 0.20,
		"arp_wave": 0,
		"arp_tau": 0.3,
		"arp_amp": 0.05,
	},
	&"driving": {
		"tempo": 152.0,
		"spb": 4,
		"lead": PackedInt32Array([
			76, -1, 79, -1, 83, -1, 79, -1, 76, -1, 79, -1, 83, -1, 86, -1,
			83, -1, 79, -1, 76, -1, 72, -1, 71, -1, 72, -1, 74, -1, 75, -1,
		]),
		"bass": PackedInt32Array([
			40, -1, 40, -1, 40, -1, 40, -1, 38, -1, 38, -1, 38, -1, 38, -1,
			36, -1, 36, -1, 36, -1, 36, -1, 43, -1, 43, -1, 43, -1, 43, -1,
		]),
		"arp": PackedInt32Array([
			64, -1, 67, -1, 71, -1, 67, -1, 64, -1, 67, -1, 71, -1, 74, -1,
			71, -1, 67, -1, 64, -1, 62, -1, 64, -1, 67, -1, 71, -1, 74, -1,
		]),
		"drums": PackedInt32Array([
			5, 4, 4, 4, 6, 4, 4, 4, 5, 4, 4, 4, 6, 4, 4, 4,
			5, 4, 4, 4, 6, 4, 4, 4, 5, 4, 4, 4, 6, 4, 4, 7,
		]),
		"lead_wave": 0,
		"lead_tau": 0.25,
		"lead_amp": 0.14,
		"bass_wave": 0,
		"bass_tau": 0.35,
		"bass_amp": 0.20,
		"arp_wave": 0,
		"arp_tau": 0.12,
		"arp_amp": 0.06,
	},
	&"frost": {
		"tempo": 92.0,
		"spb": 4,
		"lead": PackedInt32Array([
			81, -1, -1, -1, 76, -1, -1, -1, 84, -1, -1, -1, 83, -1, -1, -1,
			81, -1, -1, -1, 79, -1, -1, -1, 76, -1, -1, -1, 72, -1, -1, -1,
		]),
		"bass": PackedInt32Array([
			45, -1, -1, -1, -1, -1, -1, -1, 41, -1, -1, -1, -1, -1, -1, -1,
			43, -1, -1, -1, -1, -1, -1, -1, 40, -1, -1, -1, -1, -1, -1, -1,
		]),
		"arp": PackedInt32Array([
			-1, 88, -1, 91, -1, 93, -1, 96, -1, 93, -1, 91, -1, 88, -1, 84,
			-1, 88, -1, 91, -1, 93, -1, 96, -1, 95, -1, 91, -1, 88, -1, 86,
		]),
		"drums": PackedInt32Array(),
		"lead_wave": 1,
		"lead_tau": 1.4,
		"lead_amp": 0.15,
		"bass_wave": 1,
		"bass_tau": 1.2,
		"bass_amp": 0.18,
		"arp_wave": 1,
		"arp_tau": 0.6,
		"arp_amp": 0.05,
	},
	&"ethereal": {
		"tempo": 66.0,
		"spb": 4,
		"lead": PackedInt32Array([
			69, -1, -1, -1, -1, -1, -1, -1, 74, -1, -1, -1, -1, -1, -1, -1,
			78, -1, -1, -1, -1, -1, -1, -1, 76, -1, -1, -1, -1, -1, -1, -1,
		]),
		"bass": PackedInt32Array([
			38, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1,
			45, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1,
		]),
		"arp": PackedInt32Array([
			-1, 81, -1, -1, -1, -1, -1, -1, -1, 86, -1, -1, -1, -1, -1, -1,
			-1, 88, -1, -1, -1, -1, -1, -1, -1, 86, -1, -1, -1, -1, -1, -1,
		]),
		"drums": PackedInt32Array(),
		"lead_wave": 2,
		"lead_tau": 2.8,
		"lead_amp": 0.10,
		"bass_wave": 2,
		"bass_tau": 2.2,
		"bass_amp": 0.14,
		"arp_wave": 1,
		"arp_tau": 1.2,
		"arp_amp": 0.04,
	},
	&"mysterious": {
		"tempo": 80.0,
		"spb": 4,
		"lead": PackedInt32Array([
			73, -1, -1, -1, -1, 76, -1, -1, -1, -1, -1, 75, -1, -1, -1, -1,
			73, -1, -1, -1, -1, -1, -1, -1, 72, -1, -1, -1, -1, -1, -1, -1,
		]),
		"bass": PackedInt32Array([
			37, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1,
			36, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1,
		]),
		"arp": PackedInt32Array(),
		"drums": PackedInt32Array(),
		"lead_wave": 1,
		"lead_tau": 1.0,
		"lead_amp": 0.13,
		"bass_wave": 1,
		"bass_tau": 1.8,
		"bass_amp": 0.20,
		"arp_wave": 0,
		"arp_tau": 0.4,
		"arp_amp": 0.0,
	},
	&"soaring": {
		"tempo": 124.0,
		"spb": 4,
		"lead": PackedInt32Array([
			67, -1, -1, -1, 79, -1, -1, -1, 78, -1, -1, -1, 74, -1, -1, -1,
			76, -1, -1, -1, 79, -1, -1, -1, 83, -1, -1, -1, 86, -1, -1, -1,
		]),
		"bass": PackedInt32Array([
			43, -1, -1, -1, 43, -1, -1, -1, 47, -1, -1, -1, 47, -1, -1, -1,
			40, -1, -1, -1, 40, -1, -1, -1, 48, -1, -1, -1, 48, -1, -1, -1,
		]),
		"arp": PackedInt32Array([
			-1, 67, -1, 71, -1, 74, -1, 79, -1, 74, -1, 71, -1, 67, -1, 62,
			-1, 67, -1, 71, -1, 74, -1, 79, -1, 83, -1, 86, -1, 83, -1, 79,
		]),
		"drums": PackedInt32Array([
			5, 4, 4, 4, 6, 4, 4, 4, 5, 4, 4, 4, 6, 4, 4, 7,
			5, 4, 4, 4, 6, 4, 4, 4, 5, 4, 4, 4, 6, 4, 4, 7,
		]),
		"lead_wave": 0,
		"lead_tau": 0.5,
		"lead_amp": 0.15,
		"bass_wave": 0,
		"bass_tau": 0.5,
		"bass_amp": 0.19,
		"arp_wave": 0,
		"arp_tau": 0.2,
		"arp_amp": 0.06,
	},
	&"neon_rush": {
		"tempo": 138.0,
		"spb": 4,
		"lead": PackedInt32Array([
			81, -1, 80, -1, 81, -1, 76, -1, 72, -1, 76, -1, 80, -1, 84, -1,
			83, -1, 81, -1, 80, -1, 77, -1, 76, -1, 74, -1, 72, -1, 71, -1,
		]),
		"bass": PackedInt32Array([
			45, -1, 45, 45, -1, 45, 45, -1, 41, -1, 41, 41, -1, 41, 41, -1,
			38, -1, 38, 38, -1, 38, 38, -1, 40, -1, 40, 44, -1, 44, 44, -1,
		]),
		"arp": PackedInt32Array([
			69, -1, 72, -1, 76, -1, 80, -1, 77, -1, 72, -1, 69, -1, 68, -1,
			69, -1, 72, -1, 77, -1, 81, -1, 76, -1, 72, -1, 69, -1, 68, -1,
		]),
		"drums": PackedInt32Array([
			5, 4, 4, 4, 6, 4, 4, 4, 5, 4, 4, 4, 6, 4, 4, 7,
			5, 4, 4, 4, 6, 4, 4, 4, 5, 4, 6, 4, 6, 4, 6, 7,
		]),
		"lead_wave": 1,
		"lead_tau": 0.25,
		"lead_amp": 0.14,
		"bass_wave": 0,
		"bass_tau": 0.30,
		"bass_amp": 0.20,
		"arp_wave": 0,
		"arp_tau": 0.12,
		"arp_amp": 0.06,
	},
	&"orbital_drift": {
		"tempo": 84.0,
		"spb": 4,
		"lead": PackedInt32Array([
			74, -1, -1, -1, -1, -1, -1, -1, 77, -1, -1, -1, -1, -1, -1, -1,
			81, -1, -1, -1, -1, -1, -1, -1, 79, -1, -1, -1, -1, -1, -1, -1,
		]),
		"bass": PackedInt32Array([
			38, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1,
			41, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1,
		]),
		"arp": PackedInt32Array([
			-1, 62, -1, -1, -1, -1, 69, -1, -1, -1, -1, 65, -1, -1, -1, -1,
			-1, 62, -1, -1, -1, -1, 74, -1, -1, 72, -1, -1, -1, -1, 69, -1,
		]),
		"drums": PackedInt32Array(),
		"lead_wave": 2,
		"lead_tau": 3.0,
		"lead_amp": 0.10,
		"bass_wave": 2,
		"bass_tau": 2.4,
		"bass_amp": 0.13,
		"arp_wave": 2,
		"arp_tau": 1.4,
		"arp_amp": 0.04,
	},
}

## Level theme name -> track. All 17 themes are covered; unknown names fall
## back to the default (meadow).
const LEVEL_TRACKS := {
	"GRASSLAND": &"meadow",
	"MUSHROOM_GROVE": &"meadow",
	"BAMBOO_FOREST": &"meadow",
	"DESERT": &"desert_groove",
	"CANYON": &"driving",
	"LAVA_FIELDS": &"driving",
	"VOLCANO": &"driving",
	"FROST": &"frost",
	"ICY_CLIFFS": &"frost",
	"MIRROR_LAKE": &"ethereal",
	"AURORA_FIELDS": &"ethereal",
	"CRYSTAL_CAVERN": &"mysterious",
	"RUINED_CASTLE": &"mysterious",
	"SKY_BRIDGE": &"soaring",
	"MOUNTAIN_PASS": &"soaring",
	"CYBER_ROOFTOPS": &"neon_rush",
	"SPACE_STATION": &"orbital_drift",
}

var _enabled := true
var _channels: Array[Channel] = []
## The channel currently audible (or fading in).
var _active: Channel = null
## The channel fading out, or null.
var _fading: Channel = null
## Name of the track currently loaded, for the "already playing" check.
var _current: StringName = &""
## Linear gain applied to every sample; dips when SFX play, eases back to 1.
var _duck_gain: float = 1.0
## How far the music dips while a sound effect plays, as a linear gain.
const DUCK_GAIN := 0.6
## How fast the duck recovers, per second.
const DUCK_RECOVER := 1.4
## Bumped on every fade start; a fade-out callback whose generation is stale
## must not deactivate a channel that has since become the active one.
var _fade_gen: int = 0


## One synthesiser voice pair: a player, its generator, and the sequencer
## state that feeds it. Two of these exist so tracks can crossfade.
class Channel:
	extends RefCounted

	# Mirrors the outer constants: an inner class cannot safely reference the
	# outer script by name, so the few values it needs are repeated here.
	const SR := 22050.0
	const KICK := 1
	const SNARE := 2
	const HAT := 4

	var player: AudioStreamPlayer
	var generator: AudioStreamGenerator
	var playback: AudioStreamGeneratorPlayback
	var buffer: PackedVector2Array

	var active: bool = false
	var lead_pat := PackedInt32Array()
	var bass_pat := PackedInt32Array()
	var arp_pat := PackedInt32Array()
	var drums_pat := PackedInt32Array()
	var pattern_len: int = 0
	var samples_per_step: float = 1.0

	# Sequencer position.
	var step: int = 0
	var step_pos: float = 0.0

	# Lead voice.
	var lead_wave: int = 0
	var lead_note: int = -1
	var lead_phase: float = 0.0
	var lead_inc: float = 0.0
	var lead_env: float = 0.0
	var lead_env_mul: float = 1.0
	var lead_amp: float = 0.0

	# Bass voice.
	var bass_wave: int = 0
	var bass_note: int = -1
	var bass_phase: float = 0.0
	var bass_inc: float = 0.0
	var bass_env: float = 0.0
	var bass_env_mul: float = 1.0
	var bass_amp: float = 0.0

	# Arpeggio voice.
	var arp_wave: int = 0
	var arp_note: int = -1
	var arp_phase: float = 0.0
	var arp_inc: float = 0.0
	var arp_env: float = 0.0
	var arp_env_mul: float = 1.0
	var arp_amp: float = 0.0

	# Drums. Timers count down in samples; -1 means silent.
	var kick_t: float = -1.0
	var kick_phase: float = 0.0
	var snare_t: float = -1.0
	var hat_t: float = -1.0
	var hat_prev: float = 0.0
	var kick_len: float = 1.0
	var snare_len: float = 1.0
	var hat_len: float = 1.0

	# Cheap deterministic noise for snare and hat.
	var noise: int = 8869347

	func load_track(t: Dictionary) -> void:
		lead_pat = t.get("lead", PackedInt32Array())
		bass_pat = t.get("bass", PackedInt32Array())
		arp_pat = t.get("arp", PackedInt32Array())
		drums_pat = t.get("drums", PackedInt32Array())
		# Longest of all four patterns (M3 hardening): a track with an empty
		# lead but non-empty bass/arp/drums would otherwise render total silence.
		pattern_len = maxi(lead_pat.size(), maxi(bass_pat.size(), maxi(arp_pat.size(), drums_pat.size())))
		var tempo := float(t.get("tempo", 120.0))
		var spb := int(t.get("spb", 4))
		# One step is one 16th note: a beat is 60/tempo seconds and a beat
		# holds spb steps, so a step is 60/tempo/spb seconds.
		samples_per_step = (60.0 / tempo) / float(spb) * SR
		lead_wave = int(t.get("lead_wave", 0))
		lead_amp = float(t.get("lead_amp", 0.15))
		lead_env_mul = exp(-1.0 / (float(t.get("lead_tau", 0.4)) * SR))
		bass_wave = int(t.get("bass_wave", 0))
		bass_amp = float(t.get("bass_amp", 0.19))
		bass_env_mul = exp(-1.0 / (float(t.get("bass_tau", 0.4)) * SR))
		arp_wave = int(t.get("arp_wave", 0))
		arp_amp = float(t.get("arp_amp", 0.07))
		arp_env_mul = exp(-1.0 / (float(t.get("arp_tau", 0.2)) * SR))
		kick_len = 0.13 * SR
		snare_len = 0.09 * SR
		hat_len = 0.03 * SR
		# Start on the downbeat: _advance() pre-increments, so seed step -1.
		step = -1
		step_pos = 0.0
		lead_note = -1
		bass_note = -1
		arp_note = -1
		kick_t = -1.0
		snare_t = -1.0
		hat_t = -1.0
		_advance()

	## Moves to the next pattern step and re-triggers whatever it holds.
	func _advance() -> void:
		if pattern_len <= 0:
			return
		step = (step + 1) % pattern_len
		var n: int = lead_pat[step] if step < lead_pat.size() else -1
		if n >= 0:
			lead_note = n
			lead_phase = 0.0
			lead_inc = 440.0 * pow(2.0, (n - 69) / 48.0) / SR
			lead_env = 1.0
		else:
			lead_note = -1
		n = bass_pat[step] if step < bass_pat.size() else -1
		if n >= 0:
			bass_note = n
			bass_phase = 0.0
			bass_inc = 440.0 * pow(2.0, (n - 69) / 48.0) / SR
			bass_env = 1.0
		else:
			bass_note = -1
		n = arp_pat[step] if step < arp_pat.size() else -1
		if n >= 0:
			arp_note = n
			arp_phase = 0.0
			arp_inc = 440.0 * pow(2.0, (n - 69) / 48.0) / SR
			arp_env = 1.0
		else:
			arp_note = -1
		var d: int = drums_pat[step] if step < drums_pat.size() else 0
		# Guard with d > 0: desert_groove uses -1 for rests, and in two's
		# complement -1 & KICK/SNARE/HAT == the flag, so without this guard the
		# full kit fires on every rest step (an audible machine-gun). 0 = no drum,
		# -1 = rest (skip), 1..7 = flag combination.
		if d > 0:
			if d & KICK:
				kick_t = 0.0
				kick_phase = 0.0
			if d & SNARE:
				snare_t = 0.0
			if d & HAT:
				hat_t = 0.0

	## Renders [param count] mono samples into [member buffer] (first
	## [param count] entries), scaled by [param duck].
	func render(count: int, duck: float) -> void:
		for i in count:
			step_pos += 1.0
			if step_pos >= samples_per_step:
				step_pos = 0.0
				_advance()
			var s := 0.0
			if lead_note >= 0 and lead_env > 0.004:
				lead_phase += lead_inc
				if lead_phase >= 1.0:
					lead_phase -= 1.0
				var v: float
				if lead_wave == 1:
					v = 4.0 * absf(lead_phase - 0.5) - 1.0
				elif lead_wave == 2:
					v = 2.0 * lead_phase - 1.0
				else:
					v = 1.0 if lead_phase < 0.5 else -1.0
				s += v * lead_env * lead_amp
				lead_env *= lead_env_mul
			if bass_note >= 0 and bass_env > 0.004:
				bass_phase += bass_inc
				if bass_phase >= 1.0:
					bass_phase -= 1.0
				var bv: float
				if bass_wave == 1:
					bv = 4.0 * absf(bass_phase - 0.5) - 1.0
				else:
					bv = 1.0 if bass_phase < 0.5 else -1.0
				s += bv * bass_env * bass_amp
				bass_env *= bass_env_mul
			if arp_note >= 0 and arp_env > 0.004:
				arp_phase += arp_inc
				if arp_phase >= 1.0:
					arp_phase -= 1.0
				var av: float
				if arp_wave == 1:
					av = 4.0 * absf(arp_phase - 0.5) - 1.0
				else:
					av = 1.0 if arp_phase < 0.5 else -1.0
				s += av * arp_env * arp_amp
				arp_env *= arp_env_mul
			if kick_t >= 0.0:
				kick_t += 1.0
				var ke := 1.0 - kick_t / kick_len
				if ke <= 0.0:
					kick_t = -1.0
				else:
					kick_phase += (42.0 + 110.0 * exp(-kick_t * 0.025)) / SR
					if kick_phase >= 1.0:
						kick_phase -= 1.0
					s += sin(TAU * kick_phase) * ke * 0.5
			if snare_t >= 0.0:
				snare_t += 1.0
				var se := 1.0 - snare_t / snare_len
				if se <= 0.0:
					snare_t = -1.0
				else:
					var n := _lcg()
					s += (n * 0.7 + sin(TAU * 190.0 * snare_t / SR) * 0.3) \
							* se * 0.26
			if hat_t >= 0.0:
				hat_t += 1.0
				var he := 1.0 - hat_t / hat_len
				if he <= 0.0:
					hat_t = -1.0
				else:
					var n := _lcg()
					s += (n - hat_prev) * he * 0.13
					hat_prev = n
			s *= duck
			# Gentle saturation so stacked voices never clip harshly.
			s = s / (1.0 + absf(s) * 0.2)
			buffer[i] = Vector2(s, s)

	## One step of a 31-bit linear congruential generator, mapped to [-1, 1].
	func _lcg() -> float:
		noise = (noise * 1103515245 + 12345) & 0x7FFFFFFF
		return noise * 9.313225746154785e-10 - 1.0


func _ready() -> void:
	# Like the SFX bank, music stops with the game instead of playing on.
	process_mode = Node.PROCESS_MODE_PAUSABLE
	# Headless: create no players at all, so boot/autopilot never touch audio.
	_enabled = DisplayServer.get_name() != "headless"
	if not _enabled:
		return
	for i in 2:
		var channel := Channel.new()
		channel.player = AudioStreamPlayer.new()
		channel.player.volume_db = FADE_FLOOR_DB
		channel.generator = AudioStreamGenerator.new()
		channel.generator.mix_rate = SAMPLE_RATE
		channel.generator.buffer_length = BUFFER_SECONDS
		channel.player.stream = channel.generator
		add_child(channel.player)
		channel.buffer.resize(int(BUFFER_SECONDS * SAMPLE_RATE))
		_channels.append(channel)


func _process(delta: float) -> void:
	if not _enabled:
		return
	if _duck_gain < 1.0:
		_duck_gain = minf(1.0, _duck_gain + delta * DUCK_RECOVER)
	for channel: Channel in _channels:
		if not channel.active or channel.playback == null:
			continue
		# Push whole pre-allocated buffers only: no per-frame allocation.
		while channel.playback.get_frames_available() >= channel.buffer.size():
			channel.render(channel.buffer.size(), _duck_gain)
			channel.playback.push_buffer(channel.buffer)


func exit_tree() -> void:
	# Drop the playback references so the generator objects do not leak at
	# exit, and silence the players on the way out.
	for channel: Channel in _channels:
		channel.playback = null
		if channel.player.playing:
			channel.player.stop()


## Starts [param track_name], crossfading from whatever is playing. Unknown
## names are ignored with a warning. Starting the track that is already
## audible does nothing, so restarting a level does not restart the music.
func play_track(track_name: StringName) -> void:
	if not _enabled:
		return
	if not TRACKS.has(track_name):
		push_warning("Music: unknown track '%s'." % track_name)
		return
	if track_name == _current and _active != null and _active.active:
		return
	_current = track_name
	var target: Channel = null
	for channel: Channel in _channels:
		if channel != _active and channel != _fading:
			target = channel
			break
	if target == null:
		# Both channels busy: steal the one fading out, else the active one.
		target = _fading if _fading != null else _active
		if target != null and target.player.playing:
			target.player.stop()
	# Fade the old channel out.
	if _active != null and _active.active:
		_fading = _active
		_fade_gen += 1
		var gen := _fade_gen
		var tween := create_tween()
		tween.tween_property(_fading.player, ^"volume_db", FADE_FLOOR_DB,
			CROSSFADE_SECONDS)
		tween.tween_callback(_end_fade.bind(_fading, gen))
	_active = target
	target.load_track(TRACKS[track_name])
	target.active = true
	target.player.stream = target.generator
	target.player.play()
	# Godot 4 hands the generator's playback through the player, not the
	# stream (the old AudioStreamGenerator.get_playback() is gone).
	target.playback = target.player.get_stream_playback() as AudioStreamGeneratorPlayback
	target.player.volume_db = FADE_FLOOR_DB
	var fade_in := create_tween()
	fade_in.tween_property(target.player, ^"volume_db", MUSIC_DB,
		CROSSFADE_SECONDS)


## Dips the music briefly so sound effects stay audible. Called by Audio.gd
## whenever an SFX plays.
func duck() -> void:
	if _enabled:
		_duck_gain = DUCK_GAIN


## Picks the track that fits the level theme [param level_name] (the "name"
## key of a LevelGen.LEVELS entry). Unknown names fall back to meadow.
func track_for_level(level_name: String) -> StringName:
	return LEVEL_TRACKS.get(level_name, &"meadow")


## The name of the track that is currently loaded, or empty if none.
func current_track() -> StringName:
	return _current


func _end_fade(channel: Channel, gen: int = -1) -> void:
	if channel == null:
		return
	# A stale fade-out (superseded by a newer play_track/stop) must not kill
	# the channel: it may already be the active one again.
	if gen >= 0 and gen != _fade_gen:
		return
	channel.active = false
	channel.player.stop()
	channel.playback = null
	if _fading == channel:
		_fading = null
