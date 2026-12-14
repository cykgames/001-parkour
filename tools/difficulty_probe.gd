extends Node
## Headless difficulty probe for 001-parkour (cykgames, 2026-12-15, W2).
##
## Run:
##   godot --headless --path . res://tools/difficulty_probe.tscn
##
## Static geometry analysis (no physics simulation): builds every level
## through the real LevelGen, extracts the walkable platforms (static terrain,
## movers, crumble tiles, solid pads) and verifies the course is completable:
##
##   UNREACHABLE     - the finish platform is not reachable from the start
##                     within the jump budget (route-aware BFS over directed
##                     jumpable edges). A forced fall no matter how well the
##                     level is played.
##   WIDE_GAP_WARN   - pairwise gap beyond the jump budget with no assist
##                     (informational; includes cross pairs the runner never
##                     jumps between).
##   SHORT_REACTION  - a non-rhythm platform shorter than REACTION_SEC * SPEED
##                     of runway precedes a gap: the player would have to
##                     react to the gap in < 0.5 s. Crumble-tile fields and
##                     the platform handing off to one are exempt (established
##                     rhythm sections, autopilot-verified).
##
## The jump budget is PARSED from Player.gd so the probe cannot drift from
## the player physics:
##   reach = SPEED * 2 * JUMP_VELOCITY / GRAVITY   (flat jump, ~4.64 m)
##   apex  = JUMP_VELOCITY^2 / (2 * GRAVITY)
## Assists modelled:
##   - bounce pads (Area3D "BouncePad_*"): launch reach from BOUNCE_POWER
##   - conveyors (Area3D "Conveyor_*"): speed multiplier scales the reach
##   - gust zones (Area3D "GustZone_*", W2): speed-up scales the reach
##   - movers: platforms themselves (the rider waits on the edge; the
##     platform x-oscillation never changes the z geometry)
##
## Exit code 0 when the probe ran to completion (PROBE_DONE); the counts are
## the signal and are compared against the recorded baseline by the harness.

const REACTION_SEC := 0.5      # minimum reaction window before a gap (s)
const BOUNCE_REACH := 7.1      # BOUNCE_POWER 13 -> airtime 2*13/22 s * SPEED 6
const BOUNCE_EDGE_DIST := 4.0  # a pad this close to a strip's far edge assists
const GUST_MULT := 1.15        # gust zone speed-up (W2 environmental interaction)
const PAIR_SCAN := 14.0        # pairwise warn scan radius (m)
const LEVEL_COUNT := 17

var _fails := 0


func _ready() -> void:
	var budget := parse_budget()
	if budget.is_empty():
		print("PROBE_ERROR: could not parse Player.gd jump constants")
		get_tree().quit(1)
		return
	print("PROBE_BUDGET reach=%.3f apex=%.3f speed=%.1f jump=%.1f grav=%.1f" % [
		budget["reach"], budget["apex"], budget["speed"],
		budget["jump"], budget["grav"]])
	var script := load("res://LevelGen.gd")
	var total_unreachable := 0
	var total_warn := 0
	var total_short := 0
	for i in LEVEL_COUNT:
		Game.level_index = i
		var lg := Node3D.new()
		lg.name = "ProbeBuild"
		lg.set_script(script)
		add_child(lg)
		var res := check_level(lg, budget)
		lg.free()
		total_unreachable += res["unreachable"]
		total_warn += res["wide_warn"]
		total_short += res["short_reaction"]
		print("PROBE level=%02d name=%-14s platforms=%2d UNREACHABLE=%d WIDE_WARN=%d SHORT_REACTION=%d" % [
			i, String(res["name"]), res["platforms"],
			res["unreachable"], res["wide_warn"], res["short_reaction"]])
		for f in res["flags"]:
			print("  FLAG ", f)
	print("PROBE_DONE levels=%d UNREACHABLE_TOTAL=%d WIDE_WARN_TOTAL=%d SHORT_REACTION_TOTAL=%d" % [
		LEVEL_COUNT, total_unreachable, total_warn, total_short])
	get_tree().quit(0)


## Parse the jump budget from Player.gd source (SPEED / JUMP_VELOCITY /
## GRAVITY constants) so the probe can never drift from the player physics.
static func parse_budget() -> Dictionary:
	var f := FileAccess.open("res://Player.gd", FileAccess.READ)
	if f == null:
		return {}
	var text := f.get_as_text()
	f.close()
	var speed := _parse_const(text, "SPEED")
	var jump := _parse_const(text, "JUMP_VELOCITY")
	var grav := _parse_const(text, "GRAVITY")
	if speed <= 0.0 or jump <= 0.0 or grav <= 0.0:
		return {}
	var airtime := 2.0 * jump / grav
	return {
		"speed": speed, "jump": jump, "grav": grav,
		"reach": speed * airtime,
		"apex": jump * jump / (2.0 * grav),
	}


static func _parse_const(text: String, name: String) -> float:
	var re := RegEx.new()
	re.compile("const %s := ([0-9.]+)" % name)
	var m := re.search(text)
	return float(m.get_string(1)) if m != null else -1.0


## Build-independent check of one already-built level node. Returns
## {name, platforms, unreachable, wide_warn, short_reaction, flags[]}.
## Reused by tools/w2_polish_test.gd as the difficulty guard.
static func check_level(level: Node, budget: Dictionary) -> Dictionary:
	var platforms := _extract_platforms(level)
	var assists := _extract_assists(level)
	var start_pos: Vector3 = level.spawn_point
	var goal_pos := Vector3(0, 0.7, level.goal_z)
	var flags: Array = []
	var unreachable := 0
	var start_idx := _platform_under(platforms, start_pos)
	var goal_idx := _platform_under(platforms, goal_pos)
	if start_idx < 0 or goal_idx < 0:
		flags.append("UNREACHABLE marker platform missing start=%d goal=%d" % [
			start_idx, goal_idx])
		unreachable += 1
	else:
		if not _route_reaches(platforms, assists, budget, start_idx, goal_idx):
			flags.append("UNREACHABLE finish not reachable from start (reach=%.2f)" % budget["reach"])
			unreachable += 1
	# Informational pairwise wide-gap scan.
	var wide_warn := 0
	for i in platforms.size():
		for j in range(i + 1, platforms.size()):
			var a: AABB = platforms[i]["aabb"]
			var b: AABB = platforms[j]["aabb"]
			var dx := maxf(0.0, maxf(a.position.x - b.end.x, b.position.x - a.end.x))
			var dz := maxf(0.0, maxf(a.position.z - b.end.z, b.position.z - a.end.z))
			var gap := sqrt(dx * dx + dz * dz)
			if gap > PAIR_SCAN or gap <= 0.0:
				continue
			var mid := Vector3(
				(maxf(a.position.x, b.position.x) + minf(a.end.x, b.end.x)) / 2.0,
				0.0,
				(maxf(a.position.z, b.position.z) + minf(a.end.z, b.end.z)) / 2.0)
			if gap > _reach_for(a, b, assists, budget) and not _assisted_near(mid, assists) \
					and not _has_between(platforms, i, j):
				wide_warn += 1
				var pa: AABB = platforms[i]["aabb"]
				var pb: AABB = platforms[j]["aabb"]
				flags.append("WIDE_GAP_WARN gap=%.2f reach=%.2f at=(%.1f,%.1f) A=%s[%.1f,%.1f] B=%s[%.1f,%.1f]" % [
					gap, budget["reach"], mid.x, mid.z,
					String(platforms[i]["name"]), pa.position.z, pa.end.z,
					String(platforms[j]["name"]), pb.position.z, pb.end.z])
	# Reaction window: every non-rhythm platform that hands off to a gap
	# ahead must offer >= REACTION_SEC * SPEED of runway.
	var short_reaction := 0
	var speed: float = budget["speed"]
	var runway_min := REACTION_SEC * speed
	for i in platforms.size():
		var p: Dictionary = platforms[i]
		if p["crumble"]:
			continue
		var a: AABB = p["aabb"]
		var next_idx := _next_ahead(platforms, i)
		if next_idx < 0:
			continue  # no platform ahead (last one): no gap to react to
		var q: Dictionary = platforms[next_idx]
		if q["crumble"]:
			continue  # rhythm hand-off into a crumble field: exempt
		var qa: AABB = q["aabb"]
		var gap := a.position.z - qa.end.z
		if gap <= 0.01:
			continue  # touching / overlapping: run-on, no jump reaction
		var len_z := a.end.z - a.position.z
		if len_z < runway_min - 0.01:
			short_reaction += 1
			flags.append("SHORT_REACTION runway=%.2f < %.2f at z=%.1f" % [
				len_z, runway_min, a.position.z])
	return {
		"name": String(level.cfg["name"]),
		"platforms": platforms.size(),
		"unreachable": unreachable,
		"wide_warn": wide_warn,
		"short_reaction": short_reaction,
		"flags": flags,
	}


## Walkable platforms: every BoxShape3D collision under a StaticBody3D or
## AnimatableBody3D whose TOP sits at the running surface (y <= TOP_Y+0.1):
## terrain chunks, solid pads, movers, crumble tiles. Obstacle bodies (tops
## 1.0-1.5 m above the floor) are NOT walkable and are excluded. Area3D
## volumes (coins / conveyors / bounce pads / goal / gusts) are collected
## separately as assists.
static func _extract_platforms(level: Node) -> Array:
	var out: Array = []
	var crumble_z: Array = []
	for c in level._crumbles:
		crumble_z.append([float(c["z1"]), float(c["z0"])])
	var stack: Array[Node] = [level]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is StaticBody3D or n is AnimatableBody3D:
			for ch in n.get_children():
				if ch is CollisionShape3D and ch.shape is BoxShape3D:
					var sh: BoxShape3D = ch.shape
					var cpos: Vector3 = ch.global_position
					var half: Vector3 = sh.size / 2.0
					var aabb := AABB(cpos - half, sh.size)
					if aabb.end.y > 0.1:
						continue  # obstacle / raised body: not a running surface
					var is_crumble := false
					for cz in crumble_z:
						if aabb.position.z >= cz[0] - 0.2 and aabb.end.z <= cz[1] + 0.2:
							is_crumble = true
							break
					out.append({
						"aabb": aabb,
						"crumble": is_crumble,
						"mover": n is AnimatableBody3D and not is_crumble,
						"name": String(n.name),
					})
		for ch2 in n.get_children():
			stack.push_back(ch2)
	return out


## Assist volumes: bounce pads (launch), conveyors + gust zones (speed mult).
static func _extract_assists(level: Node) -> Array:
	var out: Array = []
	var stack: Array[Node] = [level]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Area3D:
			var nm := String(n.name)
			if nm.begins_with("BouncePad"):
				out.append({"kind": "bounce", "pos": n.global_position})
			elif nm.begins_with("Conveyor") or nm.begins_with("GustZone"):
				var mult := 1.0
				if nm.begins_with("Conveyor"):
					mult = _conveyor_mult(level, nm)
				else:
					mult = GUST_MULT
				for ch in n.get_children():
					if ch is CollisionShape3D and ch.shape is BoxShape3D:
						var sh: BoxShape3D = ch.shape
						var cpos: Vector3 = ch.global_position
						out.append({"kind": "speed", "mult": mult,
								"aabb": AABB(cpos - sh.size / 2.0, sh.size)})
		for ch2 in n.get_children():
			stack.push_back(ch2)
	return out


static func _conveyor_mult(level: Node, area_name: String) -> float:
	# Area name is "Conveyor_<strip idx>"; the multiplier lives in cfg.
	var idx := area_name.trim_prefix("Conveyor").to_int()
	for entry in level.cfg.get("conveyors", []):
		if int(entry[0]) == idx:
			return float(entry[1])
	return 1.0


## Effective jump reach from platform a to platform b (speed assists scale
## it; a bounce pad near a's far edge replaces it with the launch reach).
## Godot AABB: position = min corner, end = max corner; forward = -Z, so the
## take-off (far) edge of a is a.position.z and the landing (near) edge of b
## is b.end.z.
static func _reach_for(a: AABB, b: AABB, assists: Array, budget: Dictionary) -> float:
	var reach: float = budget["reach"]
	for assist in assists:
		if assist["kind"] == "bounce":
			var bp: Vector3 = assist["pos"]
			if absf(bp.z - a.position.z) < BOUNCE_EDGE_DIST \
					and bp.x >= a.position.x - 2.0 and bp.x <= a.end.x + 2.0:
				reach = maxf(reach, BOUNCE_REACH)
		else:
			var z: AABB = assist["aabb"]
			var center := Vector3((a.position.x + a.end.x) / 2.0, 0.0,
					(a.position.z + a.end.z) / 2.0)
			if z.position.x - 0.5 <= center.x and center.x <= z.end.x + 0.5 \
					and z.position.z - 0.5 <= center.z and center.z <= z.end.z + 0.5:
				reach *= float(assist["mult"])
	return reach


## Directed: can the runner jump from platform a onto platform b (b ahead,
## forward = -Z)? Gap within the (assist-scaled) reach; step-up capped by
## the jump apex.
static func _jumpable(a: AABB, b: AABB, assists: Array, budget: Dictionary) -> bool:
	if b.end.z > a.position.z + 0.01:
		return false  # b is not ahead of a: auto-run never jumps backwards
	var dx := maxf(0.0, maxf(a.position.x - b.end.x, b.position.x - a.end.x))
	var dz := maxf(0.0, a.position.z - b.end.z)
	var gap := sqrt(dx * dx + dz * dz)
	var step := b.end.y - a.end.y
	var reach := _reach_for(a, b, assists, budget)
	if step > budget["apex"]:
		return false
	if step > 0.0:
		# Jumping up shortens the airtime: recompute with the landing height.
		var vy: float = budget["jump"]
		var grav: float = budget["grav"]
		var disc := vy * vy - 2.0 * grav * step
		if disc < 0.0:
			return false
		var airtime := (vy + sqrt(disc)) / grav
		reach = minf(reach, budget["speed"] * airtime)
	return gap <= reach


## BFS from the start platform to the goal platform over jumpable edges.
static func _route_reaches(platforms: Array, assists: Array, budget: Dictionary,
		start_idx: int, goal_idx: int) -> bool:
	var n := platforms.size()
	var seen := []
	seen.resize(n)
	for i in n:
		seen[i] = false
	var queue: Array = [start_idx]
	seen[start_idx] = true
	while not queue.is_empty():
		var cur: int = queue.pop_front()
		if cur == goal_idx:
			return true
		var a: AABB = platforms[cur]["aabb"]
		for j in n:
			if seen[j]:
				continue
			if _jumpable(a, platforms[j]["aabb"], assists, budget):
				seen[j] = true
				queue.append(j)
	return seen[goal_idx]


## Index of the platform under [param pos] (XZ containment preferred, else
## the nearest top within 5 m).
static func _platform_under(platforms: Array, pos: Vector3) -> int:
	var best := -1
	var best_score := 1e18
	for i in platforms.size():
		var a: AABB = platforms[i]["aabb"]
		var inside := (pos.x >= a.position.x and pos.x <= a.end.x
				and pos.z >= a.position.z and pos.z <= a.end.z)
		var dx := 0.0 if inside else minf(absf(pos.x - a.position.x), absf(pos.x - a.end.x))
		var dz := 0.0 if inside else minf(absf(pos.z - a.position.z), absf(pos.z - a.end.z))
		var xz := dx * dx + dz * dz
		if xz > 25.0:
			continue
		var score := xz * 100.0 - a.end.y
		if score < best_score:
			best_score = score
			best = i
	return best


## Nearest platform strictly ahead of platform i (smallest positive z gap).
## Forward = -Z: b is ahead when its near edge (b.end.z, the max corner) is
## at or beyond a's far edge (a.position.z, the min corner).
static func _next_ahead(platforms: Array, i: int) -> int:
	var a: AABB = platforms[i]["aabb"]
	var best := -1
	var best_gap := 1e18
	for j in platforms.size():
		if j == i:
			continue
		var b: AABB = platforms[j]["aabb"]
		if b.end.z > a.position.z + 0.01:
			continue  # not ahead
		var gap := a.position.z - b.end.z
		if gap < best_gap:
			best_gap = gap
			best = j
	return best


## True when some other platform sits inside the z-corridor between the two
## platforms of a pair (with x overlap), i.e. the pair is not a direct
## course hop -- the route BFS already proves reachability through the
## intermediate platforms (e.g. mover -> crumble entry -> pad -> tile).
static func _has_between(platforms: Array, i: int, j: int) -> bool:
	var a: AABB = platforms[i]["aabb"]
	var b: AABB = platforms[j]["aabb"]
	# Corridor between the pair: from the further platform's far edge to the
	# nearer platform's near edge (forward = -Z).
	var back_near := maxf(a.end.z, b.end.z)
	var front_far := minf(a.position.z, b.position.z)
	for k in platforms.size():
		if k == i or k == j:
			continue
		var m: AABB = platforms[k]["aabb"]
		if m.end.z > back_near + 0.01 or m.position.z < front_far - 0.01:
			continue  # outside the corridor
		var x_overlap := not (m.end.x < minf(a.position.x, b.position.x)
				or m.position.x > maxf(a.end.x, b.end.x))
		if x_overlap:
			return true
	return false


static func _assisted_near(midpoint: Vector3, assists: Array) -> bool:
	for assist in assists:
		if assist["kind"] == "bounce":
			var bp: Vector3 = assist["pos"]
			if Vector2(bp.x - midpoint.x, bp.z - midpoint.z).length() < BOUNCE_EDGE_DIST:
				return true
		else:
			var z: AABB = assist["aabb"]
			if midpoint.x >= z.position.x - 1.0 and midpoint.x <= z.end.x + 1.0 \
					and midpoint.z >= z.position.z - 1.0 and midpoint.z <= z.end.z + 1.0:
				return true
	return false