class_name FX
extends RefCounted
## Shared placeholder effects built in code (no assets): dust puffs, sparkles, shockwave rings,
## the falling comet and glow lights. Every effect frees itself when done.
## Swap visuals here when real VFX art arrives; callers only use these functions.

const DUST_COLOR := Color(0.86, 0.76, 0.6)
const MAGIC_COLOR := Color(0.55, 0.85, 1.0)
const MAGIC_HOT := Color(1.0, 0.92, 0.6)

static var _soft_texture: GradientTexture2D
static var _star_texture: GradientTexture2D


## Round soft-edged sprite texture (dust, glow).
static func soft_texture() -> GradientTexture2D:
	if _soft_texture == null:
		var gradient := Gradient.new()
		gradient.set_color(0, Color(1, 1, 1, 1))
		gradient.set_color(1, Color(1, 1, 1, 0))
		gradient.add_point(0.45, Color(1, 1, 1, 0.55))
		_soft_texture = GradientTexture2D.new()
		_soft_texture.gradient = gradient
		_soft_texture.fill = GradientTexture2D.FILL_RADIAL
		_soft_texture.fill_from = Vector2(0.5, 0.5)
		_soft_texture.fill_to = Vector2(1.0, 0.5)
		_soft_texture.width = 64
		_soft_texture.height = 64
	return _soft_texture


## Tight bright core for sparkles.
static func star_texture() -> GradientTexture2D:
	if _star_texture == null:
		var gradient := Gradient.new()
		gradient.set_color(0, Color(1, 1, 1, 1))
		gradient.set_color(1, Color(1, 1, 1, 0))
		gradient.add_point(0.18, Color(1, 1, 1, 0.9))
		gradient.add_point(0.4, Color(1, 1, 1, 0.15))
		_star_texture = GradientTexture2D.new()
		_star_texture.gradient = gradient
		_star_texture.fill = GradientTexture2D.FILL_RADIAL
		_star_texture.fill_from = Vector2(0.5, 0.5)
		_star_texture.fill_to = Vector2(1.0, 0.5)
		_star_texture.width = 64
		_star_texture.height = 64
	return _star_texture


## Billboard particle material. `glow` > 0 makes it emissive (picked up by the Environment glow).
static func sprite_material(texture: Texture2D, glow := 0.0, additive := false) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	material.vertex_color_use_as_albedo = true
	material.albedo_texture = texture
	material.disable_receive_shadows = true
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	if additive:
		material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	if glow > 0.0:
		material.emission_enabled = true
		material.emission = Color.WHITE
		material.emission_energy_multiplier = glow
	return material


## One-shot particle burst helper. Returns the emitter (already added and emitting).
static func burst(parent: Node, where: Vector3, amount: int, lifetime: float, material: Material,
		size: float, colors: Gradient, velocity_min: float, velocity_max: float,
		spread_degrees := 180.0, direction := Vector3.UP, gravity := Vector3.ZERO,
		box := Vector3.ZERO) -> CPUParticles3D:
	var particles := CPUParticles3D.new()
	particles.one_shot = true
	particles.explosiveness = 0.95
	particles.amount = amount
	particles.lifetime = lifetime
	particles.local_coords = false
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * size
	quad.material = material
	particles.mesh = quad
	particles.direction = direction
	particles.spread = spread_degrees
	particles.initial_velocity_min = velocity_min
	particles.initial_velocity_max = velocity_max
	particles.gravity = gravity
	particles.damping_min = velocity_max * 1.2
	particles.damping_max = velocity_max * 2.0
	particles.scale_amount_min = 0.6
	particles.scale_amount_max = 1.2
	var grow := Curve.new()
	grow.add_point(Vector2(0.0, 0.45))
	grow.add_point(Vector2(0.35, 1.0))
	grow.add_point(Vector2(1.0, 1.25))
	particles.scale_amount_curve = grow
	particles.color_ramp = colors
	if box != Vector3.ZERO:
		particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		particles.emission_box_extents = box
	particles.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	parent.add_child(particles)
	particles.global_position = where
	particles.emitting = true
	particles.finished.connect(particles.queue_free)
	return particles


static func fade_ramp(color: Color, peak_alpha := 0.8) -> Gradient:
	var ramp := Gradient.new()
	ramp.set_color(0, Color(color, peak_alpha))
	ramp.set_color(1, Color(color, 0.0))
	ramp.add_point(0.6, Color(color, peak_alpha * 0.5))
	return ramp


## Ground dust kicked up by a landing, jump or skid. `strength` ~0.3 (step) .. 1.5 (big slam).
static func dust_puff(parent: Node, where: Vector3, strength := 1.0, color := DUST_COLOR) -> void:
	var amount := clampi(int(6 + strength * 10), 4, 26)
	burst(parent, where + Vector3.UP * 0.1, amount, 0.55 + strength * 0.15,
		sprite_material(soft_texture()), 0.85 + strength * 0.5, fade_ramp(color, 0.85),
		1.2 + strength * 1.4, 2.2 + strength * 2.6, 80.0, Vector3.UP, Vector3(0, 0.6, 0),
		Vector3(0.25, 0.02, 0.25))


## Twinkling magic sparkles (respawn, power, the comet's touch).
static func sparkles(parent: Node, where: Vector3, amount := 18, radius := 0.6, color := MAGIC_COLOR) -> void:
	burst(parent, where, amount, 0.9, sprite_material(star_texture(), 3.0, true), 0.22,
		fade_ramp(color, 1.0), 0.6, 2.6, 180.0, Vector3.UP, Vector3(0, -0.6, 0),
		Vector3.ONE * radius * 0.5)


## Flat ring that races outward along the ground and fades (impacts, stomps, comet landing).
static func shockwave(parent: Node, where: Vector3, radius := 4.0, duration := 0.6,
		color := Color(1.0, 0.95, 0.8)) -> void:
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.82
	torus.outer_radius = 1.0
	torus.rings = 48
	torus.ring_segments = 6
	ring.mesh = torus
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(color, 0.85)
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = 2.0
	ring.material_override = material
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(ring)
	ring.global_position = where + Vector3.UP * 0.08
	ring.scale = Vector3(0.2, 0.05, 0.2)
	var tween := ring.create_tween().set_parallel()
	tween.tween_property(ring, "scale", Vector3(radius, 0.05, radius), duration) \
		.set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	tween.tween_property(material, "albedo_color:a", 0.0, duration).set_ease(Tween.EASE_IN)
	tween.chain().tween_callback(ring.queue_free)


## Short-lived point light (impact flash, magic burst).
static func light_flash(parent: Node, where: Vector3, color: Color, energy := 6.0, range_m := 8.0,
		duration := 0.5) -> void:
	var light := OmniLight3D.new()
	light.light_color = color
	light.light_energy = energy
	light.omni_range = range_m
	light.shadow_enabled = false
	parent.add_child(light)
	light.global_position = where
	var tween := light.create_tween()
	tween.tween_property(light, "light_energy", 0.0, duration).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	tween.tween_callback(light.queue_free)


## A glowing comet head with a sparkling tail and its own light. Move it yourself (Cinematic
## tween_value) and free it on impact.
static func comet(parent: Node) -> Node3D:
	var root := Node3D.new()
	parent.add_child(root)
	var core := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.45
	sphere.height = 0.9
	core.mesh = sphere
	var hot := StandardMaterial3D.new()
	hot.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hot.albedo_color = MAGIC_HOT
	hot.emission_enabled = true
	hot.emission = MAGIC_HOT
	hot.emission_energy_multiplier = 8.0
	core.material_override = hot
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(core)
	var halo := MeshInstance3D.new()
	var halo_quad := QuadMesh.new()
	halo_quad.size = Vector2.ONE * 3.2
	var halo_material := sprite_material(soft_texture(), 4.0, true)
	halo_material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	halo_material.vertex_color_use_as_albedo = false
	halo_material.albedo_color = Color(MAGIC_COLOR, 0.9)
	halo_quad.material = halo_material
	halo.mesh = halo_quad
	root.add_child(halo)

	var tail := CPUParticles3D.new()
	tail.amount = 90
	tail.lifetime = 0.7
	tail.local_coords = false
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * 0.9
	quad.material = sprite_material(star_texture(), 4.0, true)
	tail.mesh = quad
	tail.spread = 180.0
	tail.initial_velocity_min = 0.2
	tail.initial_velocity_max = 1.2
	tail.gravity = Vector3.ZERO
	var shrink := Curve.new()
	shrink.add_point(Vector2(0.0, 1.0))
	shrink.add_point(Vector2(1.0, 0.0))
	tail.scale_amount_curve = shrink
	var ramp := Gradient.new()
	ramp.set_color(0, Color(MAGIC_HOT, 1.0))
	ramp.set_color(1, Color(MAGIC_COLOR, 0.0))
	tail.color_ramp = ramp
	tail.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	root.add_child(tail)

	var light := OmniLight3D.new()
	light.light_color = MAGIC_COLOR
	light.light_energy = 5.0
	light.omni_range = 14.0
	root.add_child(light)
	return root


## Soft magic glow that clings to a node (the hero's hand after the comet). Returns the glow
## root; set its "strength" meta via set_glow() and free it when done.
static func hand_glow(parent: Node3D) -> Node3D:
	var root := Node3D.new()
	parent.add_child(root)
	var light := OmniLight3D.new()
	light.name = "Light"
	light.light_color = MAGIC_COLOR
	light.light_energy = 0.0
	light.omni_range = 0.9
	root.add_child(light)
	var motes := CPUParticles3D.new()
	motes.name = "Motes"
	motes.amount = 24
	motes.lifetime = 1.1
	motes.local_coords = false
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * 0.08
	quad.material = sprite_material(star_texture(), 4.0, true)
	motes.mesh = quad
	motes.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	motes.emission_sphere_radius = 0.12
	motes.direction = Vector3.UP
	motes.spread = 60.0
	motes.initial_velocity_min = 0.05
	motes.initial_velocity_max = 0.25
	motes.gravity = Vector3(0, 0.15, 0)
	var shrink := Curve.new()
	shrink.add_point(Vector2(0.0, 0.3))
	shrink.add_point(Vector2(0.3, 1.0))
	shrink.add_point(Vector2(1.0, 0.0))
	motes.scale_amount_curve = shrink
	motes.color_ramp = fade_ramp(MAGIC_COLOR, 1.0)
	motes.emitting = false
	motes.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	root.add_child(motes)
	return root


static func set_glow(glow: Node3D, strength: float) -> void:
	(glow.get_node("Light") as OmniLight3D).light_energy = strength * 0.7
	(glow.get_node("Motes") as CPUParticles3D).emitting = strength > 0.05
