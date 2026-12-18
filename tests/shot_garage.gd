extends SceneTree
## Screenshots of the 3D garage view. Needs a display (or xvfb-run).
## Run: godot --path . --script res://tests/shot_garage.gd -- /output/folder

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir: String = args[0] if args.size() > 0 else "user://screenshots"
	DirAccess.make_dir_recursive_absolute(out_dir)
	var view = load("res://src/view3d/garage_view.gd").new()
	root.add_child(view)
	await process_frame
	view.set_staff(1)
	await snap(out_dir, "garage_1_founder")
	view.set_staff(3)
	await snap(out_dir, "garage_2_full")
	view.set_yaw(15.0, true)
	await snap(out_dir, "garage_3_angle")
	view.zoom = 5.5
	view.set_yaw(55.0, true)
	await snap(out_dir, "garage_4_closeup")
	quit(0)


func snap(dir: String, name: String) -> void:
	for i in 6:
		await process_frame
	root.get_texture().get_image().save_png(dir.path_join(name + ".png"))
