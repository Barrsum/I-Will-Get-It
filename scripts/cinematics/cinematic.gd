class_name Cinematic
extends Node
## In-engine cutscene director: its own camera, letterbox bars, title-card overlay and skip.
## Level scripts drive it as a coroutine:
##
##   var cine := Cinematic.new()
##   add_child(cine)
##   cine.begin([hud.root])                              # bars in, HUD faded out
##   await cine.shot(far_point, near_point, hero, 3.0, {"via": swoop_point})
##   await cine.wait(0.5)
##   await cine.blend_to(hero.camera.camera, 1.2)       # glide into the gameplay camera
##   cine.end()                                          # bars out, HUD back
##
## Skip: the first JUMP / ACCEPT press shows "PRESS AGAIN TO SKIP"; the second fades to black,
## and from then on every wait / shot / tween_value returns at once, so the rest of the sequence
## snaps to its end state behind the black frame. Write cutscenes so that's true: drive moving
## things through shot() / tween_value() / wait(), not free-running tweens.

signal skip_requested

const BAR_FRACTION := 0.115
const BAR_TIME := 0.55
const SKIP_HINT_TIME := 2.5

var camera: Camera3D
## Full-screen Control above the bars for title cards and captions.
var overlay: Control
var skipped := false
## Set false for sequences that must play out (none yet; e.g. a first-time tutorial beat).
var skippable := true

var _layer: CanvasLayer
var _top_bar: ColorRect
var _bottom_bar: ColorRect
var _fade: ColorRect
var _hint: Label
var _hint_time := 0.0
var _faded_items: Array[CanvasItem] = []
## Full-screen washes (white_out) that persist until end().
var _washes: Array[ColorRect] = []
var _running := false
var _skipping := false

# Active camera move (see shot()).
var _move_time := -1.0
var _move: Dictionary = {}
var _move_id := 0
var _sway_seed := 0.0
var _trauma := 0.0
var _shake_time := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	camera = Camera3D.new()
	camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	camera.near = 0.05
	camera.far = 2500.0
	add_child(camera)

	_layer = CanvasLayer.new()
	_layer.layer = 8
	add_child(_layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UIStyle.get_theme()
	_layer.add_child(root)
	_top_bar = _bar(root, true)
	_bottom_bar = _bar(root, false)
	overlay = Control.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(overlay)

	_hint = UIStyle.label("PRESS AGAIN TO SKIP", UIStyle.BODY_BOLD_FONT, 26, UIStyle.TEXT_DIM)
	_hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 36)
	_hint.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_hint.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hint.modulate.a = 0.0
	root.add_child(_hint)

	_fade = ColorRect.new()
	_fade.color = Color(0, 0, 0, 0)
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_fade)


## Starts the cutscene: takes over the view, slides the bars in, fades `hide` (HUD roots) out.
## `start_fov`: lens for the first shot (shot() can change it).
func begin(hide: Array = [], start_fov := 55.0, bars_instant := false) -> void:
	_running = true
	camera.fov = start_fov
	camera.current = true
	_faded_items.clear()
	for item: CanvasItem in hide:
		_faded_items.append(item)
		item.create_tween().tween_property(item, "modulate:a", 0.0, 0.25)
	_set_bars(true, 0.0 if bars_instant else BAR_TIME)


## Ends the cutscene: bars out, faded HUD back, any skip-black lifted. Does not change the
## current camera: call blend_to() (or make another camera current) first.
func end() -> void:
	_running = false
	_move_time = -1.0
	_set_bars(false, BAR_TIME)
	for item in _faded_items:
		if is_instance_valid(item):
			item.create_tween().tween_property(item, "modulate:a", 1.0, 0.4)
	_faded_items.clear()
	_hint.modulate.a = 0.0
	for wash in _washes:
		var clear := wash.create_tween()
		clear.tween_property(wash, "color:a", 0.0, 0.4)
		clear.tween_callback(wash.queue_free)
	_washes.clear()
	# Cards, captions and streaks never outlive the cutscene.
	for child in overlay.get_children():
		if skipped:
			child.queue_free()
		else:
			var out := child.create_tween()
			out.tween_property(child, "modulate:a", 0.0, 0.25)
			out.tween_callback(child.queue_free)
	if _fade.color.a > 0.0:
		create_tween().tween_property(_fade, "color:a", 0.0, 0.35)


## Moves the camera from `from` to `to` over `duration`, looking at `look` (a Vector3 or a
## Node3D to track). Returns when the move ends (or at once once skipped).
## opts: via (Vector3: curve the path through/near it), look_to (Vector3: pan the aim to here),
##       look_offset (Vector3 added to a tracked node), fov_from / fov_to,
##       ease ("inout" default, "out", "in", "linear"), sway (handheld drift, metres; default 0.04),
##       roll (degrees, eased in and out across the move).
func shot(from: Vector3, to: Vector3, look: Variant, duration: float, opts := {}) -> void:
	_move = opts.duplicate()
	_move.from = from
	_move.to = to
	_move.look = look
	_move.duration = maxf(duration, 0.01)
	if not _move.has("fov_from"):
		_move.fov_from = camera.fov
	if not _move.has("fov_to"):
		_move.fov_to = _move.fov_from
	_move_time = 0.0
	_move_id += 1
	var id := _move_id
	_sway_seed = randf() * 100.0
	_apply_move(0.0)
	await wait(duration)
	if id == _move_id:  # A newer shot may have taken over meanwhile (shots needn't be awaited).
		_apply_move(1.0)
		_move_time = -1.0


## Holds a static frame (with gentle handheld drift) for `duration`.
func hold(at: Vector3, look: Variant, duration: float, opts := {}) -> void:
	await shot(at, at, look, duration, opts)


## Waits `seconds` of game time; returns immediately once skipped.
func wait(seconds: float) -> void:
	var left := seconds
	while left > 0.0 and not skipped and is_inside_tree():
		await get_tree().process_frame
		left -= _step()


## Calls method(value) every frame while easing `from` -> `to`; on skip jumps straight to `to`.
func tween_value(method: Callable, from: Variant, to: Variant, duration: float,
		trans := Tween.TRANS_SINE, ease_type := Tween.EASE_IN_OUT) -> void:
	var t := 0.0
	method.call(from)
	while t < duration and not skipped and is_inside_tree():
		await get_tree().process_frame
		t += _step()
		var k := Tween.interpolate_value(0.0, 1.0, minf(t, duration), duration, trans, ease_type) as float
		method.call(lerp(from, to, k))
	method.call(to)


## Glides from the current view into `target` (usually the gameplay camera, which keeps
## following the hero meanwhile), then makes it current.
func blend_to(target: Camera3D, duration := 1.0) -> void:
	_move_time = -1.0
	_move_id += 1
	var start := camera.global_transform
	var start_fov := camera.fov
	var t := 0.0
	while t < duration and not skipped and is_inside_tree():
		await get_tree().process_frame
		t += _step()
		var k := smoothstep(0.0, 1.0, minf(t / duration, 1.0))
		k = k * k * (3.0 - 2.0 * k)  # Extra-soft landing on the gameplay framing.
		camera.global_transform = start.interpolate_with(target.global_transform, k)
		camera.fov = lerpf(start_fov, target.fov, k)
	target.current = true


## Shows the LEVEL / TITLE / boast card over the letterbox.
func title_card(title: String, boast: String, hold_time := 2.6) -> void:
	if skipped:
		return
	_comet_streak()
	var card := LevelHUD.make_intro_card(title, boast)
	overlay.add_child(card)
	card.modulate.a = 0.0
	card.resized.connect(func() -> void: card.pivot_offset = card.size * 0.5)
	card.scale = Vector2.ONE * 1.1
	card.create_tween().tween_property(card, "scale", Vector2.ONE, hold_time + 1.0) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	var fade := card.create_tween()
	fade.tween_property(card, "modulate:a", 1.0, 0.5)
	fade.tween_interval(hold_time)
	fade.tween_property(card, "modulate:a", 0.0, 0.5)
	fade.tween_callback(card.queue_free)


## Fades out any caption on screen (before another voice speaks, or on a cut).
func clear_captions(duration := 0.15) -> void:
	for old in overlay.get_children():
		if old.has_meta(&"caption"):
			old.remove_meta(&"caption")
			var out := old.create_tween()
			out.tween_property(old, "modulate:a", 0.0, duration)
			out.tween_callback(old.queue_free)


## The game's motif: a comet streaks across behind every title card.
func _comet_streak() -> void:
	var gradient := Gradient.new()
	gradient.set_color(0, Color(0.55, 0.85, 1.0, 0.0))
	gradient.set_color(1, Color(1.0, 0.97, 0.85, 1.0))
	gradient.add_point(0.85, Color(0.75, 0.92, 1.0, 0.8))
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.width = 256
	texture.height = 8
	var streak := TextureRect.new()
	streak.texture = texture
	streak.stretch_mode = TextureRect.STRETCH_SCALE
	streak.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var view := get_viewport().get_visible_rect().size
	streak.size = Vector2(view.x * 0.45, 12.0)
	streak.rotation = deg_to_rad(-8.0)
	overlay.add_child(streak)
	overlay.move_child(streak, 0)  # Behind the card text.
	# Bright head (round glow) riding the front of the tail.
	var head := TextureRect.new()
	head.texture = FX.soft_texture()
	head.stretch_mode = TextureRect.STRETCH_SCALE
	head.size = Vector2(70, 70)
	head.position = Vector2(streak.size.x - 35, -29)
	head.modulate = Color(1.0, 0.97, 0.85)
	streak.add_child(head)
	var material := CanvasItemMaterial.new()
	material.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	streak.material = material
	head.material = material
	# Crosses the upper third, on screen through the first second or so of the card.
	streak.position = Vector2(-streak.size.x, view.y * 0.36)
	var tween := streak.create_tween()
	tween.tween_property(streak, "position", Vector2(view.x * 1.05, view.y * 0.36 - view.x * 0.14), 1.6) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT).set_delay(0.3)
	tween.parallel().tween_property(streak, "modulate:a", 0.0, 0.35).set_delay(1.6)
	tween.tween_callback(streak.queue_free)


## A line of caption text in the lower bar (inner thoughts, place names). Auto-fades.
func caption(text: String, seconds := 2.5, color := UIStyle.TEXT) -> void:
	if skipped:
		return
	clear_captions()  # One line at a time.
	var line := UIStyle.label(text, UIStyle.BODY_BOLD_FONT, 40, color)
	line.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 40)
	line.grow_horizontal = Control.GROW_DIRECTION_BOTH
	line.grow_vertical = Control.GROW_DIRECTION_BEGIN
	line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	line.modulate.a = 0.0
	line.set_meta(&"caption", true)
	overlay.add_child(line)
	var tween := line.create_tween()
	tween.tween_property(line, "modulate:a", 1.0, 0.3)
	tween.tween_interval(seconds)
	tween.tween_property(line, "modulate:a", 0.0, 0.4)
	tween.tween_callback(line.queue_free)


## Fade to full white and hold; returns at the end of the hold. The white stays until end()
## clears it (0.4s), so call end() to reveal what comes next. The bars stay pure black above it.
func white_out(fade_in := 0.25, hold_time := 0.4) -> void:
	var rect := ColorRect.new()
	rect.color = Color(0.95, 0.98, 1.0, 0.0)
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_under_bars(rect)
	_washes.append(rect)
	var tween := rect.create_tween()
	tween.tween_property(rect, "color:a", 1.0, fade_in)
	tween.tween_interval(hold_time)
	await tween.finished


## White flash (impacts, magic). `strength` 0..1.
func flash(strength := 0.8, duration := 0.5, color := Color.WHITE) -> void:
	if skipped:
		return
	var rect := ColorRect.new()
	rect.color = Color(color, strength)
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_under_bars(rect)
	var tween := rect.create_tween()
	tween.tween_property(rect, "color:a", 0.0, duration).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	tween.tween_callback(rect.queue_free)


## Camera shake for impacts in the cutscene (0..1, decays).
func shake(amount: float) -> void:
	if skipped:
		return
	_trauma = minf(_trauma + amount, 1.0)


func is_running() -> bool:
	return _running


func _process(delta: float) -> void:
	if _move_time >= 0.0:
		_move_time += delta
		_apply_move(minf(_move_time / _move.duration, 1.0))
	_trauma = maxf(_trauma - delta * 1.4, 0.0)
	_shake_time += delta
	var amount := _trauma * _trauma * Settings.screen_shake * 0.35
	var t := _shake_time * 29.0
	camera.h_offset = (sin(t) + sin(t * 2.31 + 1.3) * 0.6) * amount
	camera.v_offset = (sin(t * 1.17 + 0.7) + sin(t * 2.73) * 0.6) * amount
	if _hint_time > 0.0:
		_hint_time -= delta
		if _hint_time <= 0.0:
			_hint.create_tween().tween_property(_hint, "modulate:a", 0.0, 0.3)


func _unhandled_input(event: InputEvent) -> void:
	if not _running or not skippable or skipped or _skipping:
		return
	if not (event.is_action_pressed(&"jump") or event.is_action_pressed(&"ui_accept")):
		return
	get_viewport().set_input_as_handled()
	if _hint_time > 0.0:
		_skip()
	else:
		_hint_time = SKIP_HINT_TIME
		_hint.create_tween().tween_property(_hint, "modulate:a", 1.0, 0.2)


func _skip() -> void:
	_skipping = true
	_hint.modulate.a = 0.0
	for child in overlay.get_children():
		child.create_tween().tween_property(child, "modulate:a", 0.0, 0.15)
	var tween := create_tween()
	tween.tween_property(_fade, "color:a", 1.0, 0.18)
	await tween.finished
	skipped = true
	skip_requested.emit()


## Game time since the last frame; 0 while the game is paused (pause menu over a cutscene).
func _step() -> float:
	return 0.0 if get_tree().paused else get_process_delta_time()


func _apply_move(t: float) -> void:
	var k := t
	match _move.get("ease", "inout"):
		"inout":
			k = t * t * (3.0 - 2.0 * t)
			k = k * k * (3.0 - 2.0 * k)  # Smootherstep-ish: no visible start/stop.
		"out":
			k = 1.0 - pow(1.0 - t, 3.0)
		"in":
			k = t * t * t
	var from: Vector3 = _move.from
	var to: Vector3 = _move.to
	var pos := from.lerp(to, k)
	if _move.has("via"):
		var via: Vector3 = _move.via
		pos = from.lerp(via, k).lerp(via.lerp(to, k), k)  # Quadratic Bezier.
	var sway: float = _move.get("sway", 0.04)
	if sway > 0.0:
		var s := Time.get_ticks_msec() * 0.001 + _sway_seed
		pos += Vector3(sin(s * 0.9) + sin(s * 2.3) * 0.3, sin(s * 1.3 + 1.0) * 0.7, sin(s * 0.7 + 2.0) * 0.5) * sway
	var look: Vector3
	if _move.look is Node3D:
		var node := _move.look as Node3D
		if not is_instance_valid(node):
			return
		look = node.get_global_transform_interpolated().origin + (_move.get("look_offset", Vector3.ZERO) as Vector3)
	else:
		look = _move.look
		if _move.has("look_to"):
			look = look.lerp(_move.look_to, k)
	camera.global_position = pos
	if not pos.is_equal_approx(look):
		var up := Vector3.UP if absf((look - pos).normalized().y) < 0.99 else Vector3.FORWARD
		camera.look_at(look, up)
	var roll: float = _move.get("roll", 0.0)
	if roll != 0.0:
		camera.rotate_object_local(Vector3.FORWARD, deg_to_rad(roll) * sin(k * PI))
	camera.fov = lerpf(_move.fov_from, _move.fov_to, k)


## Adds a full-screen effect below the letterbox bars (they stay black).
func _under_bars(node: Control) -> void:
	_top_bar.get_parent().add_child(node)
	_top_bar.get_parent().move_child(node, _top_bar.get_index())


func _bar(parent: Control, top: bool) -> ColorRect:
	var bar := ColorRect.new()
	bar.color = Color.BLACK
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.anchor_left = 0.0
	bar.anchor_right = 1.0
	bar.anchor_top = 0.0 if top else 1.0
	bar.anchor_bottom = 0.0 if top else 1.0
	parent.add_child(bar)
	return bar


func _set_bars(shown: bool, duration: float) -> void:
	var height := get_viewport().get_visible_rect().size.y * BAR_FRACTION if shown else 0.0
	if duration <= 0.0:
		_top_bar.offset_bottom = height
		_bottom_bar.offset_top = -height
		return
	var tween := create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(_top_bar, "offset_bottom", height, duration)
	tween.tween_property(_bottom_bar, "offset_top", -height, duration)
