extends SceneTree
## Takes screenshots of each screen for review. Needs a display (or xvfb-run).
## Run: godot --path . --script res://tests/screenshots.gd -- /output/folder

var main: Control
var out_dir := "user://screenshots"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	main = load("res://src/ui/main.tscn").instantiate()
	root.add_child(main)
	await shot("1_start")
	press("Start in January 1972")
	main.sim.state.cash = 20000.0
	main.show_hiring = true
	main.refresh()
	await shot("2_plan")
	press("Start development")
	await shot("3_effort")
	for phase in 3:
		if phase > 0:
			press("Start phase %d" % (phase + 1))
		else:
			press("Start phase 1")
		var guard := 0
		while main.sim.state.awaiting == "" and guard < 50:
			main.sim.advance_week()
			guard += 1
			if phase == 1 and guard == 2:
				main.set_speed(0)
				main.refresh()
				await shot("4_working")
		main.refresh()
	await shot("5_release")
	press("Release it")
	await shot("6_review")
	press("Continue")
	for i in 12:
		main.sim.advance_week()
	main.show_research = true
	main.refresh()
	await shot("7_selling")
	quit(0)


func shot(name: String) -> void:
	for i in 3:
		await process_frame
	var img := root.get_texture().get_image()
	img.save_png(out_dir.path_join(name + ".png"))


func press(text: String) -> void:
	var b := find_button(main, text)
	if b == null:
		printerr("Button not found: " + text)
		return
	b.pressed.emit()


func find_button(node: Node, text: String) -> Button:
	for c in node.get_children():
		if c is Button and c.text == text and not c.is_queued_for_deletion():
			return c
		var found := find_button(c, text)
		if found != null:
			return found
	return null
