extends Node
## Scripted Level 1 run for reviewing game feel frame by frame (dust, squash, stomp hit-stop,
## camera). Record with Godot's movie writer (needs a GPU):
##   <godot> --resolution 1280x720 --fixed-fps 30 --write-movie <dir>/f.png res://tests/feel_capture.tscn
## Sprints right, jumps the first pipes/blocks and stomps the first Grumble, then quits.

const LEVEL := "res://scenes/levels/level_01/level_01.tscn"


func _ready() -> void:
	Game.skip_intros = true
	Game.current_level = Game.level_by_id(&"level_01")
	Game.checkpoint_index = -1
	Game.deaths = 0
	_run.call_deferred()


func _run() -> void:
	var level := (load(LEVEL) as PackedScene).instantiate() as PlatformerLevel
	add_child(level)
	await _seconds(0.5)
	Input.action_press(&"move_right")
	Input.action_press(&"sprint")
	var jumps := [1.2, 2.3, 3.1, 4.4]
	var t := 0.0
	var next := 0
	while t < 6.0:
		if next < jumps.size() and t >= jumps[next]:
			Input.action_press(&"jump")
			await _seconds(0.25)
			Input.action_release(&"jump")
			t += 0.25
			next += 1
			continue
		await get_tree().process_frame
		t += get_process_delta_time()
	Input.action_release(&"move_right")
	await _seconds(0.8)
	get_tree().quit()


func _seconds(s: float) -> void:
	await get_tree().create_timer(s).timeout
