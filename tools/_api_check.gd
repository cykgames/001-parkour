extends SceneTree
## One-off API check (temporary): MultiMesh / Environment / DirectionalLight3D
## properties available in Godot 4.7.2. Not part of the test battery.

func _init() -> void:
	var mm := MultiMesh.new()
	print("MM_HAS_set_instance_color=", mm.has_method("set_instance_color"))
	print("MM_HAS_set_instance_custom_data=", mm.has_method("set_instance_custom_data"))
	print("MM_PROP_use_colors=", "use_colors" in mm)
	print("MM_PROP_use_custom_data=", "use_custom_data" in mm)
	print("MM_PROP_transform_format=", "transform_format" in mm)
	var e := Environment.new()
	for p in ["glow_enabled", "glow_intensity", "glow_strength", "glow_bloom",
			"tonemap_mode", "background_energy_multiplier", "ambient_light_energy",
			"fog_enabled", "adjustment_enabled", "ssao_enabled", "sdfgi_enabled"]:
		print("ENV_PROP_", p, "=", (p in e))
	var l := DirectionalLight3D.new()
	for p in ["directional_shadow_max_distance", "shadow_opacity", "shadow_enabled",
			"directional_shadow_mode", "light_energy", "light_color"]:
		print("LIGHT_PROP_", p, "=", (p in l))
	var q := PhysicsRayQueryParameters3D.create(Vector3.ZERO, Vector3.ZERO)
	q.from = Vector3(1, 2, 3)
	q.to = Vector3(4, 5, 6)
	print("RAYQ_MUTABLE=", q.from == Vector3(1, 2, 3) and q.to == Vector3(4, 5, 6))
	var gt := GradientTexture2D.new()
	gt.gradient = Gradient.new()
	print("GRADIENT_TEX_OK=", gt != null)
	quit(0)