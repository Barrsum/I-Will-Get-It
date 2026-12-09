extends Node3D
## Animation review: renders the hero skin playing chosen clips, frozen at chosen times,
## from a front three-quarter view (needs a GPU, no --headless):
##   <godot> --resolution 900x900 res://tests/pose_sheet.tscn -- <output_dir> <clip>@<seconds> ...
## Clip names as HeroSkin knows them ("Interact", "ual2/LayToIdle"). Time "end" = last frame.
## "handlook@<weight>[@<turn>]" renders the procedural hand-look pose over Idle.

const SKIN: PackedScene = preload("res://scenes/characters/hero/hero_skin.tscn")


func _ready() -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.42, 0.5, 0.6)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.6, 0.62, 0.7)
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 30, 0)
	add_child(sun)
	var floor_mesh := MeshInstance3D.new()
	floor_mesh.mesh = PlaneMesh.new()
	(floor_mesh.mesh as PlaneMesh).size = Vector2(8, 8)
	add_child(floor_mesh)
	var camera := Camera3D.new()
	camera.fov = 40.0
	add_child(camera)
	camera.look_at_from_position(Vector3(1.6, 1.5, 3.6), Vector3(0, 1.0, 0))
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir := args[0] if not args.is_empty() else "user://poses"
	DirAccess.make_dir_recursive_absolute(out_dir)
	for i in range(1, args.size()):
		var parts := args[i].split("@")
		var skin := SKIN.instantiate() as HeroSkin
		add_child(skin)
		await get_tree().process_frame
		var player := skin.find_child("AnimationPlayer", true, false) as AnimationPlayer
		if parts[0] == "handlook":
			skin.set_hand_look(float(parts[1]))
			skin.set_hand_turn(float(parts[2]) if parts.size() > 2 else 0.0)
			player.seek(0.0, true)
			player.pause()
		else:
			if not player.has_animation(parts[0]):
				print("missing clip ", parts[0])
				skin.queue_free()
				continue
			player.play(parts[0], 0.0)
			var length := player.get_animation(parts[0]).length
			var t := length if parts[1] == "end" else minf(float(parts[1]), length)
			player.seek(t, true)
			player.pause()
		for f in 3:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var file := out_dir.path_join(args[i].replace("/", "_").replace("@", "_at_") + ".png")
		get_viewport().get_texture().get_image().save_png(file)
		print("saved ", file)
		skin.queue_free()
		await get_tree().process_frame
	get_tree().quit()
