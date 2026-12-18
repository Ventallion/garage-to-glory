extends SceneTree
## Clicks through the placeholder UI headless: start, plan, three phases,
## release, reviews, save. Fails on any script error.
## Run: godot --headless --path . --script res://tests/ui_smoke.gd

var main: Control


func _initialize() -> void:
	main = load("res://src/ui/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	press("Start in January 1972")
	await process_frame
	press("Start development")
	for phase in 3:
		await process_frame
		press("Start phase %d" % (phase + 1))
		var guard := 0
		while main.sim.state.awaiting == "" and guard < 50:
			main.sim.advance_week()
			main.refresh()
			guard += 1
	await process_frame
	assert(main.sim.state.awaiting == "release")
	press("Release it")
	await process_frame
	assert(main.center_key == "review")
	press("Continue")
	await process_frame
	assert(main.center_key == "plan")
	press("Hire someone")
	await process_frame
	press("Open research (%d points)" % int(main.sim.state.rp))
	await process_frame
	press("Save")
	await process_frame
	print("UI smoke test passed: %s released, score %.1f" % [main.sim.state.games[0].title, main.sim.state.games[0].score])
	quit(0)


func press(text: String) -> void:
	var b := find_button(main, text)
	if b == null:
		printerr("Button not found: " + text)
		quit(1)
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
