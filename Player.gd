extends CharacterBody3D
## Player: auto-run forward (-Z), analog joystick strafe + jump.
## Physics constants are MVP-validated (jump range 4.64m) -- do not retune.
## Block character + procedural run/jump animation + squash&stretch built in code.

const SPEED := 6.0
const STRAFE := 4.5
const GRAVITY := 22.0
const JUMP_VELOCITY := 8.5
const COYOTE_TIME := 0.12
const JUMP_BUFFER := 0.12
const KILL_Y := -12.0

const GlowFx = preload("res://fx/glow_fx.gd")

signal jumped
signal landed
signal fell

## Analog stick input from the HUD joystick. x = strafe (-1..1), consumed
## below. y is already plumbed end-to-end and RESERVED for a future
## forward/back axis (e.g. speed bias); auto-run owns forward speed today.
var input_dir := Vector2.ZERO
var started := false
var autopilot := false
## W2 mechanics: conveyor speed-up (set by LevelGen conveyor areas) and
## bounce-pad launches. Additive only -- the MVP physics constants above are
## untouched; jump range stays 4.64 m at speed_mult 1.0.
var speed_mult := 1.0
var _coyote := 0.0
var _buffer := 0.0
var _dead := false
var _last_checkpoint := Vector3(0, 2, 8)
var _ap_dir := 0.0
var _ap_brake := false
var _avoid_lane := 0.0
var _avoid_until_z := -1e20
var _last_dir := 0.0
var _squash := 0.0
var _anim_t := 0.0

@onready var level: Node3D = get_parent().get_node("LevelGen")
@onready var hud: CanvasLayer = get_parent().get_node("HUD")

var _visual: Node3D
var _arm_l: Node3D
var _arm_r: Node3D
var _leg_l: Node3D
var _leg_r: Node3D
var _blob: MeshInstance3D
var _dust: CPUParticles3D
## W2 perf: one cached ray-query object reused by the autopilot's per-frame
## _ray() calls instead of allocating a PhysicsRayQueryParameters3D + array
## every frame (from/to are mutated in place; single-threaded physics).
var _ray_q := PhysicsRayQueryParameters3D.create(Vector3.ZERO, Vector3.ZERO)


func _ready() -> void:
	add_to_group("player")
	autopilot = DisplayServer.get_name() == "headless"
	started = autopilot
	_build_visual()
	_build_dust()


## VFX pass 2: shared primitive meshes + colour-keyed materials for the
## character. Built once per player instance and reused by every body part
## (no per-part mesh/material allocation).
var _pmesh: Dictionary = {}
var _pmat: Dictionary = {}


func _capsule(radius: float, height: float) -> CapsuleMesh:
	var key := "cap_%s_%s" % [radius, height]
	if not _pmesh.has(key):
		var m := CapsuleMesh.new()
		m.radius = radius
		m.height = height
		m.radial_segments = 12
		m.rings = 6
		_pmesh[key] = m
	return _pmesh[key]


func _sphere(radius: float) -> SphereMesh:
	var key := "sph_%s" % radius
	if not _pmesh.has(key):
		var m := SphereMesh.new()
		m.radius = radius
		m.height = radius * 2.0
		m.radial_segments = 14
		m.rings = 8
		_pmesh[key] = m
	return _pmesh[key]


func _mat(color: Color, rough: float, rim: float) -> StandardMaterial3D:
	var key := "%s_%.2f_%.2f" % [color, rough, rim]
	if not _pmat.has(key):
		_pmat[key] = GlowFx.lit_mat(color, rough, rim)
	return _pmat[key]


func _mi(mesh: Mesh, mat: StandardMaterial3D, pos: Vector3, scl: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.scale = scl
	return mi


func _build_visual() -> void:
	# VFX pass 2: rounded, shaded runner -- capsule limbs with rounded ends,
	# sphere head with hair + eyes, jacket torso, scarf + backpack, lit
	# materials (skin rough 0.7 / cloth 0.9, subtle rim) and a contact blob
	# shadow at the feet. Pivot node names/positions are UNCHANGED: the
	# run/jump animation in _process drives _leg_l/_leg_r/_arm_l/_arm_r.
	var skin := Color(0.92, 0.74, 0.55)
	var jacket := Color(0.22, 0.44, 0.80)
	var pants := Color(0.22, 0.24, 0.42)
	var hair := Color(0.36, 0.24, 0.13)
	var shoe := Color(0.16, 0.16, 0.20)
	var scarf := Color(0.92, 0.48, 0.18)
	var pack := Color(0.48, 0.40, 0.26)
	var m_skin := _mat(skin, 0.70, 0.18)
	var m_jacket := _mat(jacket, 0.90, 0.30)
	var m_pants := _mat(pants, 0.90, 0.25)
	var m_hair := _mat(hair, 0.75, 0.30)
	var m_shoe := _mat(shoe, 0.55, 0.35)
	var m_scarf := _mat(scarf, 0.95, 0.30)
	var m_pack := _mat(pack, 0.85, 0.25)
	var m_eye := _mat(Color(0.10, 0.10, 0.16), 0.35, 0.0)
	_visual = Node3D.new()
	_visual.name = "Visual"
	_visual.position = Vector3(0, -0.7, 0)
	add_child(_visual)
	# Contact shadow (child of the ROOT, not _visual, so the squash spring
	# does not distort it; hidden while airborne in _process).
	var blob := GlowFx.blob_shadow_3d(0.95, 0.40)
	blob.position = Vector3(0, -0.68, 0)
	add_child(blob)
	_blob = blob
	# Legs (pivot at hip y=0.5): capsule limbs + rounded shoe ellipsoids.
	_leg_l = Node3D.new(); _leg_l.name = "_leg_l"; _leg_l.position = Vector3(-0.14, 0.5, 0); _visual.add_child(_leg_l)
	_leg_l.add_child(_mi(_capsule(0.105, 0.46), m_pants, Vector3(0, -0.24, 0)))
	_leg_l.add_child(_mi(_sphere(0.13), m_shoe, Vector3(0, -0.46, -0.05), Vector3(1.0, 0.55, 1.40)))
	_leg_r = Node3D.new(); _leg_r.name = "_leg_r"; _leg_r.position = Vector3(0.14, 0.5, 0); _visual.add_child(_leg_r)
	_leg_r.add_child(_mi(_capsule(0.105, 0.46), m_pants, Vector3(0, -0.24, 0)))
	_leg_r.add_child(_mi(_sphere(0.13), m_shoe, Vector3(0, -0.46, -0.05), Vector3(1.0, 0.55, 1.40)))
	# Torso: capsule jacket + darker hem band + rounded backpack on the back.
	_visual.add_child(_mi(_capsule(0.235, 0.62), m_jacket, Vector3(0, 0.80, 0)))
	_visual.add_child(_mi(_sphere(0.235), m_pants, Vector3(0, 0.56, 0), Vector3(1.0, 0.35, 1.0)))
	_visual.add_child(_mi(_sphere(0.20), m_pack, Vector3(0, 0.86, 0.20), Vector3(0.85, 1.05, 0.55)))
	# Arms (pivot at shoulder y=1.05): capsule sleeves + sphere hands.
	_arm_l = Node3D.new(); _arm_l.name = "_arm_l"; _arm_l.position = Vector3(-0.37, 1.05, 0); _visual.add_child(_arm_l)
	_arm_l.add_child(_mi(_capsule(0.075, 0.42), m_jacket, Vector3(0, -0.22, 0)))
	_arm_l.add_child(_mi(_sphere(0.085), m_skin, Vector3(0, -0.47, 0)))
	_arm_r = Node3D.new(); _arm_r.name = "_arm_r"; _arm_r.position = Vector3(0.37, 1.05, 0); _visual.add_child(_arm_r)
	_arm_r.add_child(_mi(_capsule(0.075, 0.42), m_jacket, Vector3(0, -0.22, 0)))
	_arm_r.add_child(_mi(_sphere(0.085), m_skin, Vector3(0, -0.47, 0)))
	# Head: sphere + layered hair cap (top + back + fringe) + eyes + nose.
	# Faces -Z (forward); the chase cam sees the hair/backpack side.
	_visual.add_child(_mi(_sphere(0.235), m_skin, Vector3(0, 1.36, 0)))
	_visual.add_child(_mi(_sphere(0.245), m_hair, Vector3(0, 1.40, 0.03), Vector3(1.0, 0.86, 1.0)))
	_visual.add_child(_mi(_sphere(0.20), m_hair, Vector3(0, 1.36, 0.12), Vector3(1.05, 0.95, 0.75)))
	_visual.add_child(_mi(_sphere(0.10), m_hair, Vector3(0, 1.50, -0.14), Vector3(1.6, 0.55, 0.9)))
	_visual.add_child(_mi(_sphere(0.030), m_eye, Vector3(-0.085, 1.38, -0.215)))
	_visual.add_child(_mi(_sphere(0.030), m_eye, Vector3(0.085, 1.38, -0.215)))
	_visual.add_child(_mi(_sphere(0.032), m_skin, Vector3(0, 1.32, -0.235)))
	# Scarf: flattened sphere collar + a tail hanging down the back.
	_visual.add_child(_mi(_sphere(0.19), m_scarf, Vector3(0, 1.13, 0), Vector3(1.25, 0.42, 1.25)))
	_visual.add_child(_mi(_capsule(0.045, 0.26), m_scarf, Vector3(0.10, 0.98, 0.20)))


func _build_dust() -> void:
	_dust = CPUParticles3D.new()
	_dust.position = Vector3(0, -0.65, 0)
	_dust.emitting = false
	_dust.one_shot = true
	_dust.amount = 14
	_dust.lifetime = 0.45
	_dust.explosiveness = 1.0
	_dust.direction = Vector3(0, 1, 0)
	_dust.spread = 180.0
	_dust.initial_velocity_min = 1.2
	_dust.initial_velocity_max = 2.6
	_dust.gravity = Vector3(0, -3, 0)
	# VFX: soft round dust puffs instead of hard cubes (scale ~2x; amount same).
	_dust.scale_amount_min = 0.16
	_dust.scale_amount_max = 0.30
	_dust.mesh = GlowFx.quad_mesh()
	_dust.material_override = GlowFx.dust3d_mat(Color(0.55, 0.45, 0.30))
	add_child(_dust)


func _physics_process(delta: float) -> void:
	if _dead or not started:
		return
	var was_on_floor := is_on_floor()
	if not is_on_floor():
		velocity.y -= GRAVITY * delta
		_coyote -= delta
	else:
		_coyote = COYOTE_TIME
	# Autopilot (headless validation)
	_ap_dir = 0.0
	_ap_brake = false
	if autopilot:
		_autopilot_think()
	# Jump buffer
	_buffer -= delta
	if Input.is_action_just_pressed("jump"):
		_buffer = JUMP_BUFFER
	if _buffer > 0.0 and _coyote > 0.0:
		velocity.y = JUMP_VELOCITY
		_buffer = 0.0
		_coyote = 0.0
		_squash = -0.25
		jumped.emit()
	# Auto-run forward, analog strafe from joystick/keys/autopilot
	velocity.z = 0.0 if _ap_brake else -SPEED * speed_mult
	var dir := clampf(input_dir.x, -1.0, 1.0)
	if Input.is_action_pressed("move_left"):
		dir -= 1.0
	if Input.is_action_pressed("move_right"):
		dir += 1.0
	dir = clampf(dir, -1.0, 1.0)
	if autopilot:
		dir = _ap_dir
		if not is_on_floor():
			dir = 0.0
	velocity.x = dir * STRAFE
	_last_dir = dir
	move_and_slide()
	position.x = clampf(position.x, -8.0, 8.0)
	# Track the last checkpoint actually reached while grounded, so a fall
	# respawns behind the player (not skipped forward by fall drift).
	if is_on_floor():
		_last_checkpoint = level.checkpoint_behind(position)
	# Landing detection
	if is_on_floor() and not was_on_floor:
		_squash = 0.35
		if _dust:
			_dust.restart()
		landed.emit()
	# Fell off
	if position.y < KILL_Y:
		respawn()


func _ray(sp: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3) -> Dictionary:
	_ray_q.from = from
	_ray_q.to = to
	return sp.intersect_ray(_ray_q)


func _autopilot_think() -> void:
	if not is_on_floor():
		return
	var sp := get_world_3d().direct_space_state
	var chest_y := position.y + 0.2
	# 1. Obstacle avoidance: commit to a lane until fully past the obstacle.
	if position.z < _avoid_until_z:
		_avoid_until_z = -1e20
		_avoid_lane = 0.0
	if _avoid_until_z > -1e19:
		_ap_dir = clampf(_avoid_lane - position.x, -1.0, 1.0)
		return
	var hit := _ray(sp, Vector3(position.x, chest_y, position.z - 0.2), Vector3(position.x, chest_y, position.z - 2.0))
	if not hit.is_empty():
		var lf := _ray(sp, Vector3(position.x - 1.1, chest_y, position.z - 0.2), Vector3(position.x - 1.1, chest_y, position.z - 2.0)).is_empty()
		var rf := _ray(sp, Vector3(position.x + 1.1, chest_y, position.z - 0.2), Vector3(position.x + 1.1, chest_y, position.z - 2.0)).is_empty()
		if rf:
			_avoid_lane = 1.1
		elif lf:
			_avoid_lane = -1.1
		else:
			_avoid_lane = 0.0
		_avoid_until_z = hit.position.z - 2.0
		_ap_dir = clampf(_avoid_lane - position.x, -1.0, 1.0)
		return
	# Drift back to center lane when path is clear.
	if absf(position.x) > 0.3:
		_ap_dir = -signf(position.x) * 0.6
	# 2. Gap / moving-platform logic.
	var fr := Vector3(position.x, position.y - 0.5, position.z - 0.3)
	var to := Vector3(position.x, position.y - 3.0, position.z - 0.3)
	if not _ray(sp, fr, to).is_empty():
		return # floor ahead, keep running
	var on_mover := _mover_under()
	if not on_mover.is_empty():
		# Riding a mover: brake, align to center lane, jump when mover near x=0.
		_ap_brake = true
		var mx: float = on_mover["body"].global_position.x
		var tx := clampf(0.0, mx - 1.1, mx + 1.1)
		_ap_dir = clampf(tx - position.x, -1.0, 1.0)
		# Jump off once the platform is near the center lane. The rider lags the
		# platform (carried sideways while strafing to centre), so the x gate is
		# 0.75 not 0.4: landing x = jump x (no air control) and 0.75 is still
		# safely on a 2.0 m beam (capsule centre inside [-1, 1]). The old tight
		# gate deadlocked when the lag kept |pos.x| ~0.6 at the moment |mx|<0.3.
		if absf(mx) < 0.4 and absf(position.x) < 0.75:
			_buffer = JUMP_BUFFER
		return
	var next_mover = level.mover_ahead(position)
	if next_mover != null:
		# Static edge -> jump onto mover; track predicted landing x.
		_ap_brake = true
		var t_land := 2.0 * JUMP_VELOCITY / GRAVITY
		var px: float = next_mover["amp"] * sin(TAU * (level.time + t_land) / next_mover["period"] + next_mover["phase"])
		if absf(px) <= 1.5:
			_ap_dir = clampf(px - position.x, -1.0, 1.0)
			if absf(position.x - px) < 0.3:
				_buffer = JUMP_BUFFER
	else:
		_buffer = JUMP_BUFFER


func _mover_under() -> Dictionary:
	for m in level.movers:
		var mp: Vector3 = m["body"].global_position
		if absf(position.x - mp.x) < 1.7 and absf(position.z - mp.z) < 1.7 and position.y > -1.0 and position.y < 2.5:
			return m
	return {}


func _process(delta: float) -> void:
	if _visual == null:
		return
	_anim_t += delta
	var active := started and not _dead
	if is_on_floor() and active:
		var swing := sin(_anim_t * 13.0) * 0.75
		_leg_l.rotation.x = swing
		_leg_r.rotation.x = -swing
		_arm_l.rotation.x = -swing * 0.8
		_arm_r.rotation.x = swing * 0.8
	elif not is_on_floor():
		_leg_l.rotation.x = 0.5
		_leg_r.rotation.x = -0.3
		_arm_l.rotation.x = -0.9
		_arm_r.rotation.x = -0.9
	else:
		_leg_l.rotation.x = 0.0
		_leg_r.rotation.x = 0.0
		_arm_l.rotation.x = 0.0
		_arm_r.rotation.x = 0.0
	_visual.rotation.z = lerpf(_visual.rotation.z, -_last_dir * 0.08, 0.2)
	# Contact shadow only reads as grounding while on the ground.
	if _blob != null:
		_blob.visible = is_on_floor()
	# Squash & stretch spring back to rest.
	if absf(_squash) > 0.001:
		_squash = move_toward(_squash, 0.0, delta * 5.0)
		_visual.scale = Vector3(1.0 + _squash * 0.5, 1.0 - _squash, 1.0 + _squash * 0.5)
	else:
		_visual.scale = Vector3.ONE


func respawn() -> void:
	var cp: Vector3 = _last_checkpoint
	position = cp
	velocity = Vector3.ZERO
	speed_mult = 1.0
	fell.emit()
	hud.add_fall()


## Conveyor speed-up (W2 mechanic). LevelGen conveyor areas call this on
## body enter/exit. Autopilot jumps reactively at gap edges, so the longer
## jump range at 1.35x only makes gaps easier, never impossible.
func set_speed_mult(mult: float) -> void:
	speed_mult = mult


## Bounce-pad launch (W2 mechanic). Flush Area3D pads call this; the pad has
## no collision, it just overrides vertical velocity. Airtime 2*13/22 = 1.18 s
## -> 7.1 m forward at SPEED 6, clearing any static gap <= 4.0 m placed right
## after the pad (pad sits 1.5 m before the strip edge by construction).
func bounce(power: float) -> void:
	if _dead or not started:
		return
	velocity.y = power
	_coyote = 0.0
	_buffer = 0.0
	_squash = -0.25
	jumped.emit()


func die() -> void:
	_dead = true
	velocity = Vector3.ZERO


func win() -> void:
	_dead = true
	velocity = Vector3.ZERO
