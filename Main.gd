extends Node3D
## Root orchestrator: wires level/player/HUD/camera/audio, finish flow,
## star rating, records, next-level progression, coin burst particles.

const GlowFx = preload("res://fx/glow_fx.gd")

var _fx_pool: Array = []
var _fx_idx := 0
var _land_dust: CPUParticles3D
var _finished_handled := false

@onready var level: Node3D = $LevelGen
@onready var player: CharacterBody3D = $Player
@onready var hud: CanvasLayer = $HUD
@onready var cam: Camera3D = $CameraRig
@onready var audio: Node = $Audio


func _ready() -> void:
	hud.set_level_info(level.cfg["name"], level.coin_total)
	level.finished.connect(_on_finished)
	level.coin_taken.connect(_on_coin_taken)
	player.jumped.connect(_on_jumped)
	player.landed.connect(_on_landed)
	player.fell.connect(_on_fell)
	hud.run_started.connect(_on_run_started)
	_build_fx_pool()
	_build_land_dust()


## W2 perf/visual: a small POOL of coin-burst emitters reused round-robin.
## Rapid coin pickups no longer all fire one emitter (visual popping) and no
## nodes are allocated at pickup time. Bounded budget: 4 emitters x 12 particles.
func _build_fx_pool() -> void:
	for k in 4:
		var p := CPUParticles3D.new()
		p.name = "CoinBurst_%d" % k
		p.emitting = false
		p.one_shot = true
		p.amount = 12
		p.lifetime = 0.5
		p.explosiveness = 1.0
		p.direction = Vector3(0, 1, 0)
		p.spread = 180.0
		p.initial_velocity_min = 2.0
		p.initial_velocity_max = 4.0
		p.gravity = Vector3(0, -4, 0)
		# VFX: soft additive glow sparks instead of hard cubes (scale ~2.5x;
		# amount unchanged; shared mesh + cached material across the pool).
		p.scale_amount_min = 0.16
		p.scale_amount_max = 0.30
		p.mesh = GlowFx.quad_mesh()
		p.material_override = GlowFx.particle3d_mat(Color(1.0, 0.82, 0.3))
		_fx_pool.append(p)
		add_child(p)


## Landing dust: a small one-shot puff at the player's feet on every landing
## (visual only; 10 particles, no shadows, no textures).
func _build_land_dust() -> void:
	_land_dust = CPUParticles3D.new()
	_land_dust.name = "LandDust"
	_land_dust.emitting = false
	_land_dust.one_shot = true
	_land_dust.amount = 10
	_land_dust.lifetime = 0.4
	_land_dust.explosiveness = 1.0
	_land_dust.direction = Vector3(0, 1, 0)
	_land_dust.spread = 65.0
	_land_dust.initial_velocity_min = 0.6
	_land_dust.initial_velocity_max = 1.4
	_land_dust.gravity = Vector3(0, -3.0, 0)
	# VFX: soft round dust instead of hard cubes (scale ~2x; amount unchanged).
	_land_dust.scale_amount_min = 0.10
	_land_dust.scale_amount_max = 0.24
	_land_dust.mesh = GlowFx.quad_mesh()
	_land_dust.material_override = GlowFx.dust3d_mat(Color(0.75, 0.72, 0.66))
	add_child(_land_dust)


func _process(_delta: float) -> void:
	# Headless safety: never hang forever on a level.
	if Game.headless and hud.time > 180.0:
		print("TIMEOUT level=", Game.level_index, " pos=", player.position)
		get_tree().quit(1)


func _vibrate(ms: int) -> void:
	if not Game.headless:
		Input.vibrate_handheld(ms)


func _on_run_started() -> void:
	# BGM is now procedural per-level via the Music autoload (the old
	# audio.start_bgm() single-loop was removed together with bgm.wav in W2).
	var music := get_node_or_null("/root/Music")
	if music != null and music.has_method("play_track"):
		music.play_track(music.track_for_level(level.cfg["name"]))


func _on_jumped() -> void:
	audio.play("jump")


func _on_landed() -> void:
	audio.play("land")
	cam.add_trauma(0.12)
	_vibrate(20)
	# Dust puff at the feet (player origin ~0.7 above the floor when grounded).
	_land_dust.global_position = player.position + Vector3(0, -0.62, 0)
	_land_dust.restart()


func _on_fell() -> void:
	audio.play("fall")
	cam.add_trauma(0.5)
	cam.snap()
	hud.flash_red()
	VisualFx.flash(Color(1.0, 0.35, 0.3), 0.35, 5.0)
	_vibrate(80)


func _on_coin_taken(pos: Vector3) -> void:
	hud.add_coin()
	audio.play("coin")
	if not _fx_pool.is_empty():
		var p: CPUParticles3D = _fx_pool[_fx_idx]
		_fx_idx = (_fx_idx + 1) % _fx_pool.size()
		p.global_position = pos
		p.restart()
	_vibrate(15)


func _on_finished(t: float) -> void:
	if _finished_handled:
		return
	_finished_handled = true
	player.win()
	var pfalls: int = hud.falls
	var pcoins: int = hud.coins
	var total: int = level.coin_total
	var par: float = level.cfg["par"]
	var stars := 1
	if pfalls <= 2:
		stars += 1
	if total > 0 and pcoins >= int(total * 0.8) and t <= par:
		stars += 1
	var improved := Game.save_level_result(Game.level_index, t, stars, pcoins)
	var best := Game.best_for(Game.level_index)
	var is_last := Game.level_index >= Game.LEVEL_COUNT - 1
	hud.show_finish(stars, t, pcoins, pfalls, best, is_last, improved)
	audio.play("finish")
	VisualFx.flash(Color(1.0, 0.85, 0.4), 0.3, 4.0)
	_vibrate(40)
	if Game.headless:
		print("FINAL level=", Game.level_index, " name=", level.cfg["name"], " time=", snappedf(t, 0.01), " falls=", pfalls, " coins=", pcoins, "/", total, " stars=", stars)
		if not is_last:
			Game.level_index += 1
			get_tree().reload_current_scene.call_deferred()
		else:
			print("ALL_LEVELS_DONE")
			get_tree().quit.call_deferred()
