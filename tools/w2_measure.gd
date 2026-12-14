extends Node
## Headless build-cost + draw-call budget measurement for 001-parkour (W2).
##
## Run:
##   godot --headless --path . res://tools/w2_measure.tscn
##
## Builds all 17 levels through the real LevelGen (warm-up build first so
## one-off import/compile costs do not pollute the timing) and reports:
##   BUILDMS_AVG / BUILDMS_WORST : per-level build time (ms)
##   NODES   : total nodes across all 17 levels
##   MESHES  : unique Mesh resources (by instance id) across all levels
##   MI_NODES: total MeshInstance3D nodes
##   MATS    : unique materials (instance id; overrides + surface materials)
##   MULTIMESH: MultiMeshInstance3D nodes (batching indicator)
##   PARTICLES: total CPUParticles3D + GPUParticles3D `amount` per level (max)
## Same script is run on the baseline worktree and on the modified tree so
## the numbers are apples-to-apples.

const LEVEL_COUNT := 17

var _ms: Array = []
var _nodes := 0
var _mesh_ids := {}
var _mat_ids := {}
var _mi_nodes := 0
var _mm_nodes := 0
var _particle_max := 0


func _ready() -> void:
	var script := load("res://LevelGen.gd")
	# Warm-up: first build pays one-off script/mesh compile costs.
	Game.level_index = 0
	var warm := _build(script)
	warm.free()
	for i in LEVEL_COUNT:
		Game.level_index = i
		var t0 := Time.get_ticks_usec()
		var lg := _build(script)
		var dt := (Time.get_ticks_usec() - t0) / 1000.0
		_ms.append(dt)
		_count(lg)
		lg.free()
	var sum := 0.0
	var worst := 0.0
	for v in _ms:
		sum += v
		worst = maxf(worst, v)
	print("BUILDMS_AVG=%.2f WORST=%.2f NODES=%d MESHES=%d MI_NODES=%d MATS=%d MULTIMESH=%d PARTICLE_MAX=%d" % [
		sum / _ms.size(), worst, _nodes, _mesh_ids.size(), _mi_nodes,
		_mat_ids.size(), _mm_nodes, _particle_max])
	get_tree().quit(0)


func _build(script: GDScript) -> Node3D:
	var lg := Node3D.new()
	lg.name = "MeasureBuild"
	lg.set_script(script)
	add_child(lg)
	return lg


func _count(root: Node) -> void:
	var stack: Array[Node] = [root]
	var particle_sum := 0
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		_nodes += 1
		if n is MeshInstance3D:
			_mi_nodes += 1
			var mi := n as MeshInstance3D
			if mi.mesh != null:
				_mesh_ids[mi.mesh.get_instance_id()] = true
			_count_mats(mi.material_override)
			if mi.mesh is ArrayMesh:
				var am := mi.mesh as ArrayMesh
				for s in am.get_surface_count():
					_count_mats(am.surface_get_material(s))
		elif n is MultiMeshInstance3D:
			_mm_nodes += 1
			var mm := n as MultiMeshInstance3D
			if mm.multimesh != null and mm.multimesh.mesh != null:
				_mesh_ids[mm.multimesh.mesh.get_instance_id()] = true
			_count_mats(mm.material_override)
		elif n is CPUParticles3D or n is GPUParticles3D:
			particle_sum += int(n.get("amount"))
		for c in n.get_children():
			stack.push_back(c)
	_particle_max = maxi(_particle_max, particle_sum)


func _count_mats(m: Material) -> void:
	if m != null:
		_mat_ids[m.get_instance_id()] = true