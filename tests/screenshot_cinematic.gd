extends Node
## Visual review of a level's opening cutscene / first seconds (needs a GPU, no --headless):
##   <godot> --resolution 1600x900 res://tests/screenshot_cinematic.tscn -- <out_dir> <level_id> <sec> <sec> ...
## Starts the level as a fresh run (so the intro plays) and saves a frame at each time.
## A time suffixed with "s" ("4.0s") presses jump twice just before it (tests the skip).


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir := args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	var level := Game.level_by_id(StringName(args[1]))
	Game.current_level = level
	Game.checkpoint_index = -1
	Game.deaths = 0
	Game.elapsed = 0.0
	add_child((load(level.scene) as PackedScene).instantiate())
	var start := Time.get_ticks_msec()
	for i in range(2, args.size()):
		var spec := args[i]
		var press_skip := spec.ends_with("s")
		var at := float(spec.trim_suffix("s"))
		while (Time.get_ticks_msec() - start) * 0.001 < at:
			await get_tree().process_frame
		if press_skip:
			for n in 2:
				_tap(&"jump")
				await get_tree().create_timer(0.1).timeout
			await get_tree().create_timer(0.6).timeout
		await RenderingServer.frame_post_draw
		var path := out_dir.path_join("%s_%05.1f.png" % [args[1], at])
		get_viewport().get_texture().get_image().save_png(path)
		print("saved ", path)
	get_tree().quit()


func _tap(action: StringName) -> void:
	var down := InputEventAction.new()
	down.action = action
	down.pressed = true
	Input.parse_input_event(down)
	await get_tree().create_timer(0.05).timeout
	var up := InputEventAction.new()
	up.action = action
	up.pressed = false
	Input.parse_input_event(up)
