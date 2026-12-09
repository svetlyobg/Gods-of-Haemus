extends SceneTree
## Снимка на играта за README:
## godot --path game --resolution 1600x900 -s res://tools/screenshot.gd -- out.png [stage]
## С „stage“ около селището на играча се слагат всички сгради и палисада с порта.
func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0] if args.size() > 0 else "user://screenshot.png"
	var stage := args.size() > 1 and args[1] == "stage"
	change_scene_to_file("res://scenes/main.tscn")
	await process_frame
	await process_frame
	var main := current_scene
	if stage:
		main.place_building("barracks", 0, Vector3(8.5, 0, 30), true)
		main.place_building("storehouse", 0, Vector3(-6.5, 0, 29.5), true)
		main.place_building("shrine", 0, Vector3(9, 0, 37.5), true)
		main.place_building("tower", 0, Vector3(-11, 0, 24), true)
		main.place_building("tower", 0, Vector3(11, 0, 24), true)
		for i in 9:
			var x := -9.0 + i * 2.0
			if absf(x) < 2.5:
				continue
			main.place_building("wall", 0, Vector3(x, 0, 24), true)
		main.place_building("gate", 0, Vector3(0, 0, 24), true)
		for k in ["peltast", "peltast", "peltast", "horseman"]:
			main._spawn_unit(k, 0, Vector3(randf_range(-6, 6), 0, randf_range(19, 22)))
		main._set_selection([])
		main.camera.focus = Vector3(0, 0, 30)
		main.camera.dist = 30.0
	await create_timer(3.0).timeout
	await process_frame
	root.get_viewport().get_texture().get_image().save_png(out)
	print("saved ", out)
	quit()
