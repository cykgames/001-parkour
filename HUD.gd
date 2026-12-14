extends CanvasLayer
## HUD: timer/coins/falls/level, floating joystick + jump button,
## start/pause/finish panels, star rating, best record, red fall flash.
## All UI built in code.

signal run_started

var time := 0.0
var falls := 0
var coins := 0
var running := false
var started := false
var finished := false
var paused := false
var _is_last := false
var _coin_total := 0
var _tick := 0

var _level_label: Label
var _time_label: Label
var _coin_label: Label
var _fall_label: Label
var _msg_label: Label
var _star_label: Label
var _best_label: Label
var _author_label: Label
var _center_button: Button
var _restart_button: Button
var _exit_button: Button
var _jump_button: Button
var _pause_button: Button
var _cam_button: Button
var _cam_glyph: Label

const CAM_MODE_NAMES := ["TOP", "6H", "5H", "7H"]
var _pause_panel: ColorRect
var _flash: ColorRect
var _joy: Joystick
## W2 visual: radial vignette (edge darkening, GradientTexture2D) + a thin
## course-progress bar under the top HUD. Both mouse-IGNORE (never eat input).
var _vignette: TextureRect
var _vignette_tex: GradientTexture2D
var _progress: ProgressBar

@onready var player: CharacterBody3D = get_parent().get_node("Player")


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	msg_label_set("TAP TO START")
	_center_button.text = "START"
	_center_button.visible = true
	if DisplayServer.get_name() == "headless":
		start_run()


func _mk_label(text: String, size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", Color(1, 1, 1))
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	l.add_theme_constant_override("outline_size", 4)
	return l


func _mk_button(text: String, size: int) -> Button:
	var b := Button.new()
	_style_button(b, text, size)
	return b


func _style_button(b: Button, text: String, fsize: int) -> void:
	b.text = text
	b.add_theme_font_size_override("font_size", fsize)
	b.add_theme_color_override("font_color", Color(1, 1, 1))
	b.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.55))
	b.add_theme_constant_override("outline_size", 3)
	# Deep navy body + light rim: readable over bright sky, dark per user request.
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.10, 0.16, 0.82)
	sb.border_color = Color(0.85, 0.92, 1.0, 0.5)
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(20)
	sb.set_content_margin_all(14)
	b.add_theme_stylebox_override("normal", sb)
	# Pressed = deep electric blue so the tap is visibly acknowledged.
	var sbp := StyleBoxFlat.new()
	sbp.bg_color = Color(0.10, 0.34, 0.72, 0.95)
	sbp.border_color = Color(1, 1, 1, 0.85)
	sbp.set_border_width_all(3)
	sbp.set_corner_radius_all(20)
	sbp.set_content_margin_all(14)
	b.add_theme_stylebox_override("pressed", sbp)
	b.add_theme_stylebox_override("hover", sbp)


func _centered(ctrl: Control, top: float, bottom: float, half_w: float = 320.0) -> void:
	ctrl.set_anchors_preset(Control.PRESET_CENTER)
	ctrl.offset_left = -half_w
	ctrl.offset_right = half_w
	ctrl.offset_top = top
	ctrl.offset_bottom = bottom


## CameraRig node (null only if the scene lacks one).
func _cam_rig() -> Node:
	return get_parent().get_node_or_null("CameraRig")


## Camera view cycle button: TOP -> 6H -> 5H -> 7H (see CameraRig.view_mode).
func _on_cam_pressed() -> void:
	var rig := get_parent().get_node_or_null("CameraRig")
	if rig == null:
		return
	rig.cycle_view()
	_cam_glyph.text = CAM_MODE_NAMES[rig.view_mode]


## W2 visual: radial vignette -- transparent centre, darkened edges.
## W2 critique fix (F3): texture dimensions follow the viewport aspect so the
## radial falloff stays circular on portrait phones (a square 256x256 texture
## stretched to 9:19.5 over-darkened top/bottom and banded). Rebuilt on resize.
func _build_vignette() -> void:
	var vgrad := Gradient.new()
	vgrad.offsets = PackedFloat32Array([0.0, 0.62, 1.0])
	vgrad.colors = PackedColorArray([
		Color(0, 0, 0, 0.0), Color(0, 0, 0, 0.0), Color(0, 0, 0, 0.42)])
	_vignette_tex = GradientTexture2D.new()
	_vignette_tex.gradient = vgrad
	_vignette_tex.fill = GradientTexture2D.FILL_RADIAL
	_vignette_tex.fill_from = Vector2(0.5, 0.5)
	_vignette_tex.fill_to = Vector2(0.5, 0.0)
	_vignette = TextureRect.new()
	_vignette.texture = _vignette_tex
	_vignette.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_vignette.stretch_mode = TextureRect.STRETCH_SCALE
	_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_vignette)
	# W2 critique fix (F3 + review HIGH-1): follow viewport resizes via the
	# size_changed signal. NOTIFICATION_RESIZED is NOT in scope for a
	# CanvasLayer (Control-scope constant) -- using it here was a parse error
	# that broke the whole HUD.
	if not get_viewport().size_changed.is_connected(_fit_vignette):
		get_viewport().size_changed.connect(_fit_vignette)
	_fit_vignette()


## Match the vignette texture to the viewport aspect (circular falloff in
## screen space). Called on build and on every resize.
func _fit_vignette() -> void:
	if _vignette_tex == null:
		return
	var vp_size := get_viewport().get_visible_rect().size
	if vp_size.x <= 0.0 or vp_size.y <= 0.0:
		return
	var aspect := vp_size.y / vp_size.x
	_vignette_tex.width = 512
	_vignette_tex.height = int(clampf(aspect, 0.5, 2.0) * 512.0)


func _build_ui() -> void:
	# CanvasLayer is not a CanvasItem: query the viewport rect directly.
	var vp_size := get_viewport().get_visible_rect().size
	var portrait := vp_size.y > vp_size.x
	# W2 visual: radial vignette (aspect-aware, see _build_vignette). Added
	# FIRST so it sits under every other HUD element (labels/buttons stay crisp).
	_build_vignette()
	# Top bar background + labels
	var topbg := ColorRect.new()
	topbg.color = Color(0, 0, 0, 0.35)
	topbg.set_anchors_preset(Control.PRESET_TOP_WIDE)
	topbg.offset_bottom = 64.0
	topbg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(topbg)
	var bar := HBoxContainer.new()
	bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	bar.offset_left = 18.0
	bar.offset_right = -18.0
	bar.offset_top = 6.0
	bar.offset_bottom = 60.0
	bar.add_theme_constant_override("separation", 26)
	bar.alignment = BoxContainer.ALIGNMENT_CENTER
	add_child(bar)
	_level_label = _mk_label("L1", 28)
	_time_label = _mk_label("TIME 000.0", 30)
	_coin_label = _mk_label("COIN 0/0", 30)
	_fall_label = _mk_label("FALLS 0", 30)
	bar.add_child(_level_label)
	bar.add_child(_time_label)
	bar.add_child(_coin_label)
	bar.add_child(_fall_label)
	# W2 visual: thin course-progress bar directly under the top bar (full
	# width, 6 px). Shows how far the runner is from start -> goal. Mouse-IGNORE.
	_progress = ProgressBar.new()
	_progress.min_value = 0.0
	_progress.max_value = 100.0
	_progress.value = 0.0
	_progress.show_percentage = false
	_progress.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_progress.offset_left = 0.0
	_progress.offset_right = 0.0
	_progress.offset_top = 64.0
	_progress.offset_bottom = 70.0
	_progress.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pbg := StyleBoxFlat.new()
	pbg.bg_color = Color(0, 0, 0, 0.45)
	_progress.add_theme_stylebox_override("background", pbg)
	var pfg := StyleBoxFlat.new()
	pfg.bg_color = Color(0.45, 0.85, 1.0, 0.95)
	_progress.add_theme_stylebox_override("fill", pfg)
	add_child(_progress)
	# Pause: the visible chip stays bar-sized, but the real touch target is
	# an invisible 166x166 button in the top-right corner (>=120 device px
	# at the 0.84375 portrait scale). The chip is a child panel, so a tap
	# anywhere in the big rect toggles pause.
	_pause_button = Button.new()
	_pause_button.focus_mode = Control.FOCUS_NONE
	for sn in ["normal", "hover", "pressed", "focus", "disabled"]:
		_pause_button.add_theme_stylebox_override(sn, StyleBoxEmpty.new())
	_pause_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_pause_button.offset_left = -166.0
	_pause_button.offset_top = 0.0
	_pause_button.offset_right = 0.0
	_pause_button.offset_bottom = 166.0
	_pause_button.pressed.connect(toggle_pause)
	add_child(_pause_button)
	var pause_face := Panel.new()
	pause_face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pfs := StyleBoxFlat.new()
	pfs.bg_color = Color(0.07, 0.10, 0.16, 0.82)
	pfs.border_color = Color(0.85, 0.92, 1.0, 0.5)
	pfs.set_border_width_all(3)
	pfs.set_corner_radius_all(20)
	pause_face.add_theme_stylebox_override("panel", pfs)
	pause_face.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	pause_face.offset_left = -94.0
	pause_face.offset_top = 6.0
	pause_face.offset_right = -18.0
	pause_face.offset_bottom = 62.0
	_pause_button.add_child(pause_face)
	var pause_glyph := _mk_label("II", 30)
	pause_glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pause_glyph.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_glyph.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pause_glyph.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	pause_face.add_child(pause_glyph)
	_pause_button.button_down.connect(func() -> void: pause_face.modulate = Color(0.55, 0.85, 1.7))
	_pause_button.button_up.connect(func() -> void: pause_face.modulate = Color.WHITE)

	# Camera view cycle (user 2026-11-19): TOP -> 6H -> 5H -> 7H low chase
	# cams (30deg pitch at the player's 6/5/7 o'clock). Same invisible
	# 166x166 hit pattern as pause, stacked directly below it so the two
	# touch rects never overlap.
	_cam_button = Button.new()
	_cam_button.focus_mode = Control.FOCUS_NONE
	for sn in ["normal", "hover", "pressed", "focus", "disabled"]:
		_cam_button.add_theme_stylebox_override(sn, StyleBoxEmpty.new())
	_cam_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_cam_button.offset_left = -166.0
	_cam_button.offset_top = 166.0
	_cam_button.offset_right = 0.0
	_cam_button.offset_bottom = 332.0
	_cam_button.pressed.connect(_on_cam_pressed)
	add_child(_cam_button)
	var cam_face := Panel.new()
	cam_face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var cfs := StyleBoxFlat.new()
	cfs.bg_color = Color(0.07, 0.10, 0.16, 0.82)
	cfs.border_color = Color(0.85, 0.92, 1.0, 0.5)
	cfs.set_border_width_all(3)
	cfs.set_corner_radius_all(20)
	cam_face.add_theme_stylebox_override("panel", cfs)
	cam_face.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	cam_face.offset_left = -94.0
	cam_face.offset_top = 6.0
	cam_face.offset_right = -18.0
	cam_face.offset_bottom = 62.0
	_cam_button.add_child(cam_face)
	_cam_glyph = _mk_label("TOP", 24)
	_cam_glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cam_glyph.set_anchors_preset(Control.PRESET_FULL_RECT)
	_cam_glyph.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_cam_glyph.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cam_face.add_child(_cam_glyph)
	var rig0 := get_parent().get_node_or_null("CameraRig")
	if rig0 != null:
		_cam_glyph.text = CAM_MODE_NAMES[rig0.view_mode]
	_cam_button.button_down.connect(func() -> void: cam_face.modulate = Color(0.55, 0.85, 1.7))
	_cam_button.button_up.connect(func() -> void: cam_face.modulate = Color.WHITE)

	# Anchored joystick (bottom-left quadrant): swipe anywhere in the quadrant
	# to strafe; the disc stays near home and only leans a little when the
	# thumb goes wide. Full Vector2 output; Player consumes .x now, .y is
	# reserved for a future forward/back axis. Added before the center buttons
	# so START/RESTART stay on top where rects overlap on short viewports.
	_joy = Joystick.new()
	# Quadrant rect (user request 2026-12-14): the stick owns the bottom-left
	# 1/4 of the screen at any resolution; everything else can orbit.
	_joy.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_joy.anchor_top = 0.5
	_joy.anchor_right = 0.5
	_joy.anchor_bottom = 1.0
	_joy.offset_left = 0.0
	_joy.offset_right = 0.0
	_joy.offset_top = 0.0
	_joy.offset_bottom = 0.0
	_joy.activated.connect(_on_stick_pressed)
	add_child(_joy)

	# Center message / stars / best / buttons
	_msg_label = _mk_label("", 52)
	_msg_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_centered(_msg_label, -170, -100)
	add_child(_msg_label)
	_star_label = _mk_label("", 62)
	_star_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_star_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.2))
	_centered(_star_label, -85, -10)
	_star_label.visible = false
	add_child(_star_label)
	_best_label = _mk_label("", 28)
	_best_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_centered(_best_label, 0, 40)
	_best_label.visible = false
	add_child(_best_label)
	# Finish/start primary button: big thumb target (760x150).
	_center_button = _mk_button("START", 60)
	if portrait:
		# Portrait title: the character stands at ~57-74% screen height, so
		# the old mid-screen START bar covered it. Park START in the free
		# band above the touch controls (thumb zone, ~77-82% height).
		_center_button.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
		_center_button.offset_left = -380.0
		_center_button.offset_right = 380.0
		_center_button.offset_top = -640.0
		_center_button.offset_bottom = -490.0
	else:
		_centered(_center_button, 56, 196, 380)
	_center_button.pressed.connect(_on_center_pressed)
	add_child(_center_button)
	# Author credit: small corner tag below the HUD bar, never on the
	# character (the old centered tag rendered on its head).
	_author_label = _mk_label("by cykbot9", 18)
	_author_label.add_theme_color_override("font_color", Color(0.75, 0.8, 0.9, 0.6))
	_author_label.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_author_label.offset_left = 18.0
	_author_label.offset_top = 74.0
	_author_label.offset_right = 320.0
	_author_label.offset_bottom = 104.0
	add_child(_author_label)
	# Finish secondary row: RESTART + EXIT side by side, same height (150).
	# Landscape keeps the old bottom row; portrait tucks it just under the
	# best-time line so it never covers the character either.
	var row_top := 216.0
	var row_bottom := 336.0
	if portrait:
		row_top = 48.0
		row_bottom = 198.0
	_restart_button = _mk_button("RESTART", 46)
	_centered(_restart_button, row_top, row_bottom, 185)
	_restart_button.offset_left -= 195
	_restart_button.offset_right -= 195
	_restart_button.pressed.connect(_on_restart_pressed)
	_restart_button.visible = false
	add_child(_restart_button)
	_exit_button = _mk_button("EXIT", 46)
	_centered(_exit_button, row_top, row_bottom, 185)
	_exit_button.offset_left += 195
	_exit_button.offset_right += 195
	_exit_button.pressed.connect(_on_exit_pressed)
	_exit_button.visible = false
	add_child(_exit_button)

	# Touch controls: jump key (bottom-right) — same footprint as the
	# joystick disc (2*RADIUS = 330), circular to match the pad's look.
	# JumpButton enlarges the effective touch radius to 1.5x the graphic.
	_jump_button = JumpButton.new()
	_style_button(_jump_button, "J", 96)
	var jd := Joystick.RADIUS * 2.0
	_jump_button.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_jump_button.offset_left = -jd - 30; _jump_button.offset_right = -30
	_jump_button.offset_top = -jd - 22; _jump_button.offset_bottom = -22
	for sn in ["normal", "pressed", "hover"]:
		var sb: StyleBoxFlat = _jump_button.get_theme_stylebox(sn)
		sb.set_corner_radius_all(int(Joystick.RADIUS))
		sb.set_border_width_all(4)
	_jump_button.button_down.connect(_on_jump_down); _jump_button.button_up.connect(_on_jump_up)
	add_child(_jump_button)

	# Red fall flash (full screen, ignored by mouse)
	_flash = ColorRect.new()
	_flash.color = Color(1, 0.1, 0.1, 0)
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_flash)

	# Pause panel
	_pause_panel = ColorRect.new()
	_pause_panel.color = Color(0, 0, 0, 0.6)
	_pause_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause_panel.visible = false
	add_child(_pause_panel)
	var pv := VBoxContainer.new()
	pv.set_anchors_preset(Control.PRESET_CENTER)
	pv.offset_left = -190; pv.offset_right = 190
	pv.offset_top = -130; pv.offset_bottom = 130
	pv.add_theme_constant_override("separation", 20)
	pv.alignment = BoxContainer.ALIGNMENT_CENTER
	_pause_panel.add_child(pv)
	var pl := _mk_label("PAUSED", 48)
	pl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pv.add_child(pl)
	var resume := _mk_button("RESUME", 40)
	resume.pressed.connect(toggle_pause)
	pv.add_child(resume)
	var prestart := _mk_button("RESTART", 36)
	prestart.pressed.connect(_on_restart_pressed)
	pv.add_child(prestart)


func msg_label_set(text: String) -> void:
	_msg_label.text = text
	_msg_label.visible = true


func set_level_info(lname: String, coin_total: int) -> void:
	_coin_total = coin_total
	_level_label.text = "L%d %s" % [Game.level_index + 1, lname]
	_coin_label.text = "COIN 0/%d" % coin_total


func _process(delta: float) -> void:
	if Input.is_action_just_pressed("pause"):
		toggle_pause()
	player.input_dir = _joy.output
	if running:
		time += delta
		_time_label.text = "TIME %05.1f" % time
	# W2 visual: course progress = how far the runner has covered start -> goal.
	if _progress != null and player != null:
		var lvl: Node3D = player.level
		if lvl != null:
			var z0: float = lvl.spawn_point.z
			var span: float = z0 - lvl.goal_z
			if span > 0.001:
				_progress.value = clampf((z0 - player.position.z) / span, 0.0, 1.0) * 100.0
	_tick += 1
	if DisplayServer.get_name() == "headless" and _tick % 600 == 0:
		print("HUDREPORT level=", Game.level_index, " time=", snappedf(time, 0.1), " falls=", falls, " coins=", coins, " pos=", player.position)


## Joystick touch routing. The disc is MOUSE_FILTER_IGNORE, so presses/drags
## over it fall through to here; this tracks the finger ANYWHERE on screen
## (the disc stays anchored near home while steering follows the finger), which
## _gui_input could not guarantee once the thumb left the zone. The jump key is
## a real JumpButton handled by the GUI, so it never reaches here.
## Presses outside the joystick quadrant start a camera orbit drag
## (CameraRig.orbit_*); the first finger outside the quadrant owns it, and the
## quadrant is excluded because the stick grabs first (user request
## 2026-12-12, quadrant revision 2026-12-14). emulate_touch_from_mouse makes
## this work on desktop too.
func _unhandled_input(event: InputEvent) -> void:
	if paused or finished:
		return
	var touch := event as InputEventScreenTouch
	if touch != null:
		var lp := _joy.get_global_transform_with_canvas().affine_inverse() * touch.position
		if touch.pressed:
			if _joy.touch_index() == -1 and _joy.can_activate(lp):
				_joy.press_at(lp, touch.index)
			else:
				var cam := _cam_rig()
				var vps := get_viewport().get_visible_rect().size
				if cam != null and cam.orbit_can_start(touch.position, vps.x, vps.y):
					cam.orbit_press(touch.index)
		elif touch.index == _joy.touch_index():
			_joy.release_touch()
		else:
			var cam_rel := _cam_rig()
			if cam_rel != null and touch.index == cam_rel.orbit_touch_index():
				cam_rel.orbit_release()
		return
	var drag := event as InputEventScreenDrag
	if drag != null:
		if drag.index == _joy.touch_index():
			var lp := _joy.get_global_transform_with_canvas().affine_inverse() * drag.position
			_joy.drag_to(lp)
		else:
			var cam_drag := _cam_rig()
			if cam_drag != null and drag.index == cam_drag.orbit_touch_index():
				cam_drag.orbit_drag(drag.relative.x, drag.relative.y)


func get_time() -> float:
	return time


func add_fall() -> void:
	falls += 1
	_fall_label.text = "FALLS %d" % falls


func add_coin() -> void:
	coins += 1
	_coin_label.text = "COIN %d/%d" % [coins, _coin_total]


func flash_red() -> void:
	_flash.color = Color(1, 0.1, 0.1, 0.45)
	var tw := create_tween()
	tw.tween_property(_flash, "color:a", 0.0, 0.4)


func start_run() -> void:
	if started:
		return
	started = true
	running = true
	player.started = true
	_msg_label.visible = false
	_center_button.visible = false
	_author_label.visible = false
	run_started.emit()


func toggle_pause() -> void:
	if not started or finished:
		return
	paused = not paused
	get_tree().paused = paused
	_pause_panel.visible = paused
	running = not paused
	if paused:
		_joy.force_release()
		var cam := _cam_rig()
		if cam != null:
			cam.force_release()


func show_finish(stars: int, t: float, pcoins: int, pfalls: int, best: Dictionary, is_last: bool, improved: bool) -> void:
	finished = true
	running = false
	# Symmetric with toggle_pause: a finger still held on the right half when
	# the level ends would otherwise leave _orbit_touch set (the finished:
	# return in _input swallows the release). Harmless in practice (a new rig
	# is built on replay, the camera key clears it too) but one line to be safe.
	_joy.force_release()
	var cam := _cam_rig()
	if cam != null:
		cam.force_release()
	_is_last = is_last
	msg_label_set("LEVEL CLEAR!")
	_star_label.text = "*".repeat(stars) + "-".repeat(3 - stars)
	_star_label.visible = true
	var bt := ""
	if improved:
		bt = "NEW RECORD!  "
	if not best.is_empty():
		bt += "BEST %05.1fs" % float(best.get("time", 0.0))
	_best_label.text = bt
	_best_label.visible = true
	_center_button.text = "PLAY AGAIN" if is_last else "NEXT LEVEL"
	_center_button.visible = true
	_restart_button.visible = true
	_exit_button.visible = true
	# Touch controls are useless on the finish screen; hiding them also
	# keeps the big EXIT button clear of J on short (landscape) viewports.
	_joy.visible = false
	_jump_button.visible = false


func _on_center_pressed() -> void:
	if finished:
		if _is_last:
			Game.level_index = 0
		else:
			Game.level_index += 1
		_reload()
	elif not started:
		start_run()


func _on_restart_pressed() -> void:
	_reload()


func _on_exit_pressed() -> void:
	# Quit to the title gate (TAP TO START) at level 1.
	Game.level_index = 0
	_reload()


func _reload() -> void:
	get_tree().paused = false
	get_tree().reload_current_scene()


func _on_stick_pressed() -> void:
	if not started:
		start_run()


func _on_jump_down() -> void:
	if not started:
		start_run()
	Input.action_press("jump")


func _on_jump_up() -> void:
	Input.action_release("jump")
