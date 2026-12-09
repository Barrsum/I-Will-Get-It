extends Node
## Visual review of the Level 1 ending: victory push-in, portal opening, world morph, results.
##   <godot> --resolution 1600x900 res://tests/screenshot_portal.tscn -- <output_dir>
## Quits before the cutscene switches scenes.

const LEVEL := "res://scenes/levels/level_01/level_01.tscn"

var _out_dir := "user://screenshots"


func _ready() -> void:
	Game.skip_intros = true  # Intros are reviewed by screenshot_cinematic.
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		_out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(_out_dir)
	_run.call_deferred()


func _run() -> void:
	Game.current_level = Game.level_by_id(&"level_01")
	Game.checkpoint_index = -1
	Game.deaths = 0
	var level := (load(LEVEL) as PackedScene).instantiate() as PlatformerLevel
	add_child(level)
	await _frames(30)
	var flag: Flagpole = null
	for child in level.get_children():
		if child is Flagpole:
			flag = child
	level.hero.set_spawn(flag.global_position + Vector3(-1.0, 4.0, 0))
	await _frames(5)
	level.reach_goal(flag)
	# Flag -> victory push-in -> portal cutscene -> results on the white-out (all automatic).
	for step: Array in [[2.2, "40_victory_push_in"], [2.4, "41_portal_opens"], [1.6, "42_walking_in"],
			[0.9, "43_at_the_portal"], [0.7, "44_white_out"], [0.5, "45_clearing"], [1.2, "46_results_continue"]]:
		await get_tree().create_timer(step[0]).timeout
		await _shot(step[1])
	get_tree().quit()


func _shot(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	var path := _out_dir.path_join(shot_name + ".png")
	get_viewport().get_texture().get_image().save_png(path)
	print("saved ", path)


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame
