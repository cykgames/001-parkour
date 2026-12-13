extends Node
## SFX pool only. BGM is handled by the Music autoload (seven procedural
## tracks, no asset files). The old res://audio/bgm.wav single-loop was removed
## in the W2 music rework -- that file no longer exists, so this script must
## never reference it.

var _players := {}
var _enabled := true
var _music: Node = null


func _ready() -> void:
	_enabled = DisplayServer.get_name() != "headless"
	for key in ["jump", "land", "coin", "fall", "finish"]:
		var p := AudioStreamPlayer.new()
		p.stream = load("res://audio/%s.wav" % key)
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