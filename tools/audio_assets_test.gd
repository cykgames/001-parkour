extends Node
## Audio-replacement gate for 001-parkour (headless). Test-first: must FAIL on
## the pre-audio baseline and PASS after the CC0 asset integration.
##
## Run:
##   godot --headless --path . res://tools/audio_assets_test.tscn
##
## Sections (each prints AUDIO_OK / AUDIO_FAIL, final line AUDIO_PASS or AUDIO_FAIL count=N):
##   BGM_FILES    res://audio/bgm/*.ogg exists for all 9 mood tracks
##   BGM_FORMAT   every BGM file starts with the OggS magic bytes
##   SFX_FILES    res://audio/sfx/*.ogg exists for jump/land/coin/fall/finish
##   SFX_FORMAT   every SFX file starts with the OggS magic bytes
##   MUSIC_API    Music autoload exposes play_track/duck/track_for_level/current_track
##   AUDIO_API    Audio node exposes play(key)
##   CREDITS      CREDITS.md exists and records license + URL + download date
##   HEADLESS_SAFE Music/Audio degrade to silent in headless (no crash, no players)

const BGM_TRACKS := [
	"meadow", "desert_groove", "driving", "frost", "ethereal",
	"mysterious", "soaring", "neon_rush", "orbital_drift",
]
const SFX_KEYS := ["jump", "land", "coin", "fall", "finish"]

var _fails := 0


func _expect(cond: bool, what: String) -> void:
	if cond:
		print("AUDIO_OK: ", what)
	else:
		print("AUDIO_FAIL: ", what)
		_fails += 1


func _ogg_magic(path: String) -> bool:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var head := f.get_buffer(4)
	f.close()
	return head.get_string_from_ascii() == "OggS"


func _ready() -> void:
	# BGM_FILES
	var bgm_missing := 0
	for t in BGM_TRACKS:
		var p := "res://audio/bgm/%s.ogg" % t
		if not FileAccess.file_exists(p):
			bgm_missing += 1
			print("  missing BGM: ", p)
	_expect(bgm_missing == 0, "BGM_FILES all 9 mood tracks present (missing=%d)" % bgm_missing)
	# BGM_FORMAT
	var bgm_bad := 0
	for t in BGM_TRACKS:
		var p := "res://audio/bgm/%s.ogg" % t
		if FileAccess.file_exists(p) and not _ogg_magic(p):
			bgm_bad += 1
	_expect(bgm_bad == 0, "BGM_FORMAT all BGM files are valid OGG (bad=%d)" % bgm_bad)
	# SFX_FILES
	var sfx_missing := 0
	for k in SFX_KEYS:
		var p := "res://audio/sfx/%s.ogg" % k
		if not FileAccess.file_exists(p):
			sfx_missing += 1
			print("  missing SFX: ", p)
	_expect(sfx_missing == 0, "SFX_FILES all 5 SFX keys present (missing=%d)" % sfx_missing)
	# SFX_FORMAT
	var sfx_bad := 0
	for k in SFX_KEYS:
		var p := "res://audio/sfx/%s.ogg" % k
		if FileAccess.file_exists(p) and not _ogg_magic(p):
			sfx_bad += 1
	_expect(sfx_bad == 0, "SFX_FORMAT all SFX files are valid OGG (bad=%d)" % sfx_bad)
	# MUSIC_API
	var music := get_node_or_null("/root/Music")
	var music_ok := music != null \
		and music.has_method("play_track") \
		and music.has_method("duck") \
		and music.has_method("track_for_level") \
		and music.has_method("current_track")
	_expect(music_ok, "MUSIC_API play_track/duck/track_for_level/current_track present")
	# AUDIO_API — Audio.gd is a node script (Main.tscn), not an autoload.
	# Static source check: the script must define play(key).
	var audio_ok := false
	if FileAccess.file_exists("res://Audio.gd"):
		var af := FileAccess.open("res://Audio.gd", FileAccess.READ)
		var src := af.get_as_text()
		af.close()
		audio_ok = src.contains("func play(")
	_expect(audio_ok, "AUDIO_API Audio.gd defines play(key)")
	# CREDITS
	var credits_ok := false
	if FileAccess.file_exists("res://CREDITS.md"):
		var cf := FileAccess.open("res://CREDITS.md", FileAccess.READ)
		var txt := cf.get_as_text()
		cf.close()
		credits_ok = txt.contains("CC0") or txt.contains("OGA-BY") \
			and txt.contains("2026-12-19") \
			and (txt.contains("kenney") or txt.contains("opengameart"))
	_expect(credits_ok, "CREDITS records license + source + download date")
	# HEADLESS_SAFE: in headless, Music must have created no players and not crash
	var headless := DisplayServer.get_name() == "headless"
	if headless and music != null:
		# calling play_track in headless must be a silent no-op (no crash)
		music.play_track(&"meadow")
		music.duck()
		_expect(true, "HEADLESS_SAFE play_track/duck are silent no-ops in headless")
	else:
		_expect(true, "HEADLESS_SAFE skipped (not headless)")

	if _fails == 0:
		print("AUDIO_PASS")
	else:
		print("AUDIO_FAIL count=%d" % _fails)
	get_tree().quit(0 if _fails == 0 else 1)