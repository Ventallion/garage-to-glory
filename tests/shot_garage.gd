extends SceneTree
## Screenshots of the 3D studio view: the garage and the office, with
## computers from two eras and a build-mode ghost. Needs a display (or xvfb-run).
## Run: godot --path . --script res://tests/shot_garage.gd -- /output/folder

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir: String = args[0] if args.size() > 0 else "user://screenshots"
	DirAccess.make_dir_recursive_absolute(out_dir)
	var view = load("res://src/view3d/studio_view.gd").new()
	root.add_child(view)
	await process_frame
	var g: Array = view.db.rooms.garage.start_layout
	view.show_studio("garage", g, 1, "Terminal on a TV set")
	await snap(out_dir, "garage_1_founder")
	view.set_staff(3)
	await snap(out_dir, "garage_2_full")
	view.zoom = 5.5
	view.set_yaw(55.0, true)
	await snap(out_dir, "garage_4_closeup")
	var office: Array = view.db.rooms.office.start_layout.duplicate(true)
	office.append_array([
		{"item": "desk", "x": -0.4, "z": -1.6, "rot": 0},
		{"item": "desk", "x": -0.4, "z": 0.6, "rot": 0},
		{"item": "desk", "x": 2.2, "z": -1.6, "rot": 0},
		{"item": "arcade", "x": 4.4, "z": -3.4, "rot": 0},
		{"item": "armchair", "x": 3.6, "z": 2.6, "rot": 0},
		{"item": "shelves", "x": -4.6, "z": 1.0, "rot": 1},
		{"item": "fridge", "x": 4.4, "z": 0.0, "rot": 1},
	])
	view.show_studio("office", office, 5, "Beige PC")
	view.set_yaw(45.0, true)
	await snap(out_dir, "office_1_beige_pc")
	view.refresh_layout(office, 5, "Flat-screen PC")
	view.set_ghost("desk", Vector3(2.2, 0, 0.6), 0, true, Vector2(1.5, 1.5))
	view.set_selection([3.95, 2.15, 4.85, 3.05])
	await snap(out_dir, "office_2_flat_build")
	view.set_ghost("plant", Vector3(-0.4, 0, 0.4), 0, false, Vector2(0.5, 0.5))
	view.zoom = 6.0
	view.set_yaw(30.0, true)
	await snap(out_dir, "office_3_closeup")
	quit(0)


func snap(dir: String, name: String) -> void:
	for i in 8:
		await process_frame
	root.get_texture().get_image().save_png(dir.path_join(name + ".png"))
