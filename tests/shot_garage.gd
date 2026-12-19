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
		{"item": "desk", "x": 0.9, "z": -2.8, "rot": 0},
		{"item": "desk", "x": 2.6, "z": -2.8, "rot": 0},
		{"item": "desk", "x": 5.3, "z": -3.2, "rot": 0},
		{"item": "desk", "x": 5.3, "z": -1.2, "rot": 0},
		{"item": "arcade", "x": 1.0, "z": 2.6, "rot": 0},
		{"item": "armchair", "x": 3.0, "z": 2.8, "rot": 0},
		{"item": "shelves", "x": -1.0, "z": 3.8, "rot": 0},
		{"item": "fridge", "x": -6.4, "z": 2.2, "rot": 1},
		{"item": "awards", "x": -4.4, "z": -4.85, "rot": 0},
		{"item": "poster", "x": -6.85, "z": -1.8, "rot": 3},
		{"item": "poster", "x": 1.8, "z": -4.85, "rot": 0},
	])
	var rooms := [
		{"id": 1, "type": "dev", "rect": [-6.9, -4.9, -2.6, 1.4], "walls": true},
		{"id": 2, "type": "research", "rect": [-0.25, -4.9, 3.75, -1.0], "walls": true},
		{"id": 3, "type": "design", "rect": [4.0, -4.9, 6.9, 0.5], "walls": false},
	]
	var won := [
		{"name": "Critics' Choice: Star Lancer", "kind": "Critics' Choice", "game": "Star Lancer", "year": 1978},
		{"name": "Hit: Star Lancer", "kind": "Hit", "game": "Star Lancer", "year": 1978},
		{"name": "Hit: Neon Tide", "kind": "Hit", "game": "Neon Tide", "year": 1979},
	]
	view.show_studio("office", office, 6, "Beige PC", rooms, won)
	view.set_yaw(45.0, true)
	await snap(out_dir, "office_1_rooms")
	view.set_overlay(true)
	view.set_room_ghost([-0.25, -0.5, 3.0, 2.0], Color("d99a7f"))
	await snap(out_dir, "office_2_rooms_build_mode")
	view.set_room_ghost([], Color.WHITE)
	view.set_overlay(false)
	view.cam_pivot.position = view.LOTS.office + Vector3(-4.5, 0.8, -2.0)
	view.zoom = 5.5
	view.set_yaw(30.0, true)
	await snap(out_dir, "office_3_awards_closeup")
	quit(0)


func snap(dir: String, name: String) -> void:
	for i in 8:
		await process_frame
	root.get_texture().get_image().save_png(dir.path_join(name + ".png"))
