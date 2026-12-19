extends Node
## SFX pool only. BGM is handled by the Music autoload (nine CC0/OGA-BY OGG
## tracks under res://audio/bgm/). SFX are OGG assets under res://audio/sfx/
## (Kenney CC0). See CREDITS.md and docs/AUDIO_PIPELINE.md for sources.

var _players := {}
var _enabled := true
var _music: Node = null


func _ready() -> void:
	_enabled = DisplayServer.get_name() != "headless"
	for key in ["jump", "land", "coin", "fall", "finish"]:
		var path := "res://audio/sfx/%s.ogg" % key
		# Headless-safe: a missing asset degrades to a silent slot, never a crash.
		if not ResourceLoader.exists(path):
			push_warning("Audio: missing SFX '%s'." % path)
			continue
		var p := AudioStreamPlayer.new()
		p.stream = load(path)
		p.volume_db = -15.0  # user 2026-11-20: too loud; -10dB ~= half loudness
		add_child(p)
		_players[key] = p
	# The Music autoload owns BGM now; resolve it lazily so a missing autoload
	# degrades to silent SFX instead of a hard error.
	_music = get_node_or_null("/root/Music")


func play(key: String) -> void:
	if not _enabled:
		return
	var p: AudioStreamPlayer = _players.get(key)
	if p:
		p.play()
		# Duck the procedural BGM under SFX so jumps / coins / falls stay audible.
		if _music != null and _music.has_method("duck"):
			_music.duck()