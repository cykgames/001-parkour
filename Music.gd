extends Node
## Asset music: nine looping tracks (CC0 / OGA-BY 3.0), one per musical mood,
## mapped to the 17 level themes. Replaces the old procedural chiptune
## synthesiser (AudioStreamGenerator) with real OGG assets.
##
## Public API is UNCHANGED so no gameplay code had to move:
##   Music.play_track(Music.track_for_level("GRASSLAND"))
##   Music.duck()   (called by Audio.gd on every SFX)
##   Music.current_track()
##
## Two AudioStreamPlayers crossfade between tracks; fades and ducking are
## driven from _process (no tween conflicts). Fully disabled in headless mode
## (no players are even created), so headless boots and autopilot runs never
## touch audio. See docs/AUDIO_PIPELINE.md and CREDITS.md for asset sources.

## Crossfade length between tracks, in seconds.
const CROSSFADE_SECONDS := 0.5
## Volume a channel fades from/to when it is not the audible one.
const FADE_FLOOR_DB := -40.0
## Master music volume, in dB.
const MUSIC_DB := -12.0
## How far the music dips (dB) while a sound effect plays.
const DUCK_DIP_DB := -10.0
## Duck recovery speed, dB per second.
const DUCK_RECOVER_DB := 28.0
## Fade speed, dB per second (FADE_FLOOR_DB -> MUSIC_DB over CROSSFADE_SECONDS).
const FADE_SPEED_DB := 56.0

## Theme -> track mapping (UNCHANGED from the procedural version).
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
var _players: Array[AudioStreamPlayer] = []
## Index of the audible (or fading-in) player.
var _active := 0
## Name of the track currently loaded, for the "already playing" check.
var _current: StringName = &""
## Current duck offset in dB (0 = no duck); recovers toward 0 in _process.
var _duck_db := 0.0


func _ready() -> void:
	# Like the SFX bank, music stops with the game instead of playing on.
	process_mode = Node.PROCESS_MODE_PAUSABLE
	# Headless: create no players at all, so boot/autopilot never touch audio.
	_enabled = DisplayServer.get_name() != "headless"
	if not _enabled:
		return
	for i in 2:
		var p := AudioStreamPlayer.new()
		p.volume_db = FADE_FLOOR_DB
		add_child(p)
		_players.append(p)


func _process(delta: float) -> void:
	if not _enabled or _players.is_empty():
		return
	# Duck recovery.
	if _duck_db < 0.0:
		_duck_db = minf(0.0, _duck_db + delta * DUCK_RECOVER_DB)
	# Fade the active player up toward its target (music level + duck offset).
	var p := _players[_active]
	var target := MUSIC_DB + _duck_db
	if p.playing and p.volume_db < target:
		p.volume_db = minf(target, p.volume_db + delta * FADE_SPEED_DB)
	# Fade the other player out, then stop it.
	var other := _players[1 - _active]
	if other.playing:
		other.volume_db = maxf(FADE_FLOOR_DB, other.volume_db - delta * FADE_SPEED_DB)
		if other.volume_db <= FADE_FLOOR_DB:
			other.stop()


func exit_tree() -> void:
	for p in _players:
		if p.playing:
			p.stop()


## Starts [param track_name] (a key under res://audio/bgm/), crossfading from
## whatever is playing. Unknown / missing files are ignored with a warning.
## Starting the track that is already audible does nothing, so restarting a
## level does not restart the music.
func play_track(track_name: StringName) -> void:
	if not _enabled or _players.is_empty():
		return
	var path := "res://audio/bgm/%s.ogg" % String(track_name)
	if not ResourceLoader.exists(path):
		push_warning("Music: missing track file '%s'." % path)
		return
	if track_name == _current and _players[_active].playing:
		return
	var stream := load(path) as AudioStreamOggVorbis
	if stream == null:
		push_warning("Music: '%s' is not an OggVorbis stream." % path)
		return
	# Looping is baked into the asset by the .ogg.import file (loop=true),
	# so no runtime loop_mode assignment is needed here.
	_current = track_name
	var next := 1 - _active
	var new_p := _players[next]
	new_p.stream = stream
	new_p.volume_db = FADE_FLOOR_DB
	new_p.play()
	_active = next
	_duck_db = 0.0


## Dips the music briefly so sound effects stay audible. Called by Audio.gd
## whenever an SFX plays.
func duck() -> void:
	if _enabled:
		_duck_db = DUCK_DIP_DB


## Picks the track that fits the level theme [param level_name] (the "name"
## key of a LevelGen.LEVELS entry). Unknown names fall back to meadow.
func track_for_level(level_name: String) -> StringName:
	return LEVEL_TRACKS.get(level_name, &"meadow")


## The name of the track that is currently loaded, or empty if none.
func current_track() -> StringName:
	return _current