class_name HeroFX
extends Node3D
## Game-feel layer for the hero: squash & stretch, dust on jumps / landings / sprinting,
## camera kick on heavy landings, and a sparkle "poof" on respawn. Listens to Hero signals,
## so movement code stays free of presentation. Hero creates one in _ready().

## Fall speed (m/s) from which a landing kicks dust / squashes / shakes.
const LAND_DUST_SPEED := 4.0
const LAND_SHAKE_SPEED := 14.0

var hero: Hero
## Tint for dust (levels on concrete or snow can change it).
var dust_color := FX.DUST_COLOR

var _trail: CPUParticles3D
var _trail_timer := 0.0


func _ready() -> void:
	hero = get_parent() as Hero
	hero.jumped.connect(_on_jumped)
	hero.landed.connect(_on_landed)
	hero.respawned.connect(_on_respawned)
	_trail = _make_trail()


func _physics_process(delta: float) -> void:
	# Running dust: little puffs at the heels at sprint speed and above.
	var running := hero.is_on_floor() and hero.horizontal_speed() > hero.jog_speed * 1.12 \
		and hero.current_state() == Hero.STATE_GROUND
	_trail.emitting = running
	if running:
		_trail.global_position = hero.global_position + Vector3.UP * 0.08
		var speed := hero.horizontal_speed()
		_trail.initial_velocity_max = 0.6 + speed * 0.08
	# Turn skid: reversing hard on the ground kicks a puff.
	_trail_timer = maxf(_trail_timer - delta, 0.0)
	var input := hero.get_move_input()
	var horizontal := hero.horizontal_velocity()
	if _trail_timer <= 0.0 and hero.is_on_floor() and input.length() > 0.5 \
			and horizontal.length() > hero.jog_speed * 0.7 and horizontal.normalized().dot(input.normalized()) < -0.4:
		FX.dust_puff(hero.get_parent(), hero.global_position, 0.5 * hero.size_scale, dust_color)
		_trail_timer = 0.25


func _on_jumped() -> void:
	hero.skin.squash(-0.2)
	FX.dust_puff(hero.get_parent(), hero.global_position, 0.35 * hero.size_scale, dust_color)


func _on_landed(impact_speed: float) -> void:
	if impact_speed < LAND_DUST_SPEED:
		return
	var strength := clampf(impact_speed / 20.0, 0.15, 1.3) * hero.size_scale
	hero.skin.squash(clampf(impact_speed * 0.012, 0.06, 0.24))
	FX.dust_puff(hero.get_parent(), hero.global_position, strength, dust_color)
	hero.camera.add_dip(clampf(impact_speed * 0.006, 0.0, 0.18))
	if impact_speed > LAND_SHAKE_SPEED:
		hero.camera.add_trauma(clampf((impact_speed - LAND_SHAKE_SPEED) * 0.025, 0.0, 0.35))


func _on_respawned() -> void:
	poof()


## Sparkle burst + pop-in (respawns, checkpoints, teleports).
func poof() -> void:
	FX.sparkles(hero.get_parent(), hero.global_position + Vector3.UP * 0.9, 22, 1.0)
	FX.dust_puff(hero.get_parent(), hero.global_position, 0.6, dust_color)
	hero.skin.squash(-0.3)


func _make_trail() -> CPUParticles3D:
	var particles := CPUParticles3D.new()
	particles.amount = 14
	particles.lifetime = 0.45
	particles.local_coords = false
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * 0.7
	quad.material = FX.sprite_material(FX.soft_texture())
	particles.mesh = quad
	particles.direction = Vector3.UP
	particles.spread = 70.0
	particles.initial_velocity_min = 0.3
	particles.initial_velocity_max = 1.2
	particles.gravity = Vector3(0, 0.4, 0)
	particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	particles.emission_box_extents = Vector3(0.15, 0.02, 0.15)
	var grow := Curve.new()
	grow.add_point(Vector2(0.0, 0.4))
	grow.add_point(Vector2(1.0, 1.3))
	particles.scale_amount_curve = grow
	particles.color_ramp = FX.fade_ramp(dust_color, 0.6)
	particles.emitting = false
	particles.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(particles)
	particles.top_level = true
	return particles
