extends SceneTree
## Clicks through the placeholder UI headless: start, plan, three phases,
## release, reviews, jobs, office, build mode, save. Fails on any script error
## or failed check.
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
		while main.sim.awaiting() == "" and guard < 50:
			main.sim.advance_week()
			main.refresh()
			guard += 1
	await process_frame
	expect(main.sim.awaiting() == "release", "game finished")
	press("Release it")
	await process_frame
	expect(main.center_key == "review", "reviews shown")
	press("Continue")
	await process_frame
	expect(main.center_key.begins_with("plan"), "back to planning")
	# Corner menus: each opens its card.
	for tab in ["games", "research", "money", "news"]:
		main.open_panel(tab)
		await process_frame
		expect(main.side_card.visible and main.side_tab == tab, tab + " card opens")
	# Each round button opens its bigger menu of ready and planned features.
	for m in main.MENUS:
		main._on_menu(m[0])
		await process_frame
		expect(main.hub_card.visible and main.hub_tab == m[0], m[0] + " menu opens")
		expect(main.menus_data.get(m[0], []).size() >= 5, m[0] + " menu lists its features")
	main._on_menu("news")
	await process_frame
	expect(not main.hub_card.visible, "pressing again closes the menu")
	main._on_menu("money")
	main._open_item("panel:money")
	await process_frame
	expect(main.side_tab == "money" and not main.hub_card.visible, "a ready item opens its panel")
	main._open_item("build:furniture")
	await process_frame
	expect(main.build_on and main.catalog_tab == "furniture", "a build item opens build mode")
	main._set_build(false)
	main.open_panel("team")
	await process_frame
	press("Hire someone")
	await process_frame
	# Jobs: the founder's job menu sets the job in the sim.
	var job := find_option(main)
	expect(job != null, "job menu shown")
	job.item_selected.emit(1)
	await process_frame
	expect(main.sim.state.staff[0].job == "design", "job set from the menu")
	# Office: lease it, then the founder moves there.
	main.sim.state.cash = 1000000.0
	main.sim.state.fans = 100000.0
	main.refresh()
	press_prefix("Lease an office")
	await process_frame
	expect(main.sim.has_office(), "office leased")
	expect(main.view.kind == "office", "3D view shows the office")
	press_prefix("Garage")
	await process_frame
	expect(main.view.kind == "garage", "back to the garage view")
	press("To office")
	await process_frame
	expect(main.sim.staff_in(int(main.sim.state.studios[1].id)).size() == 1, "founder moved to the office")
	press_prefix("Office")
	await process_frame
	# Build mode: buy a desk and place it on free floor.
	main.open_panel("build")
	await process_frame
	expect(main.catalog_card.visible and not main.project_card.visible, "build mode shows the catalog")
	var desks: int = main.sim.capacity()
	press_prefix("Desk and chair")
	main._on_floor_hovered(Vector3(2.0, 0, 2.0))
	main._on_floor_clicked(Vector3(2.0, 0, 2.0), MOUSE_BUTTON_LEFT)
	await process_frame
	expect(main.sim.capacity() == desks + 1, "desk bought and placed")
	# Pick it up and move it.
	main._on_floor_clicked(Vector3(2.0, 0, 2.0), MOUSE_BUTTON_LEFT)
	main._on_floor_clicked(Vector3(2.0, 0, -1.0), MOUSE_BUTTON_LEFT)
	await process_frame
	var moved: Dictionary = main.sim.studio().layout[-1]
	expect(is_equal_approx(float(moved.z), -1.0), "desk moved")
	# Rooms: mark a research lab around that desk, seat the founder there,
	# put walls up and hang a poster on them.
	press("Rooms")
	await process_frame
	press_prefix("Research lab")
	main._on_floor_hovered(Vector3(0.5, 0, -2.75))
	main._on_floor_clicked(Vector3(0.5, 0, -2.75), MOUSE_BUTTON_LEFT)
	main._on_floor_hovered(Vector3(3.75, 0, 0.75))
	main._on_floor_clicked(Vector3(3.75, 0, 0.75), MOUSE_BUTTON_LEFT)
	await process_frame
	expect(main.sim.studio().rooms.size() == 1, "room marked")
	press("Done building")
	await process_frame
	main.open_panel("team")
	await process_frame
	var seat := find_seat_option(main)
	expect(seat != null, "room seat menu shown")
	seat.item_selected.emit(1)
	await process_frame
	var founder: Dictionary = main.sim.state.staff[0]
	expect(main.sim.job_of(founder) == "research", "founder works on research in the lab")
	main.open_panel("build")
	await process_frame
	main._on_floor_clicked(Vector3(1.0, 0, 0.0), MOUSE_BUTTON_LEFT)
	await process_frame
	press_prefix("Build walls")
	await process_frame
	expect(main.sim.studio().rooms[0].walls, "walls built")
	press("Decor")
	await process_frame
	press_prefix("Poster")
	main._on_floor_hovered(Vector3(1.0, 0, -2.4))
	main._on_floor_clicked(Vector3(1.0, 0, -2.4), MOUSE_BUTTON_LEFT)
	await process_frame
	expect(main.sim.studio().layout[-1].item == "poster", "poster hung on the room wall")
	press("Done building")
	await process_frame
	# The map: clicking the garage's lot switches to it, and back.
	var gid := str(main.sim.state.studios[0].id)
	var oid := str(main.sim.state.studios[1].id)
	main._on_studio_clicked(gid)
	await process_frame
	expect(main.sim.studio().kind == "garage" and main.view.kind == "garage", "clicking the garage on the map switches to it")
	expect(main.view._studios.has(oid), "the office stays on the map")
	main._on_studio_clicked(oid)
	await process_frame
	# Office floors: rent floor 2, which stacks on the office; Page Up/Down
	# switch floors and floors above the one on screen are hidden.
	main.sim.state.cash = 5000000.0
	main.sim.state.fans = 1000000.0
	main.refresh()
	press_prefix("Rent floor 2")
	await process_frame
	var f2: Dictionary = main.sim.state.studios[-1]
	expect(int(f2.floor) == 2 and main.sim.studio().id == f2.id, "floor 2 rented and shown")
	expect(main.view.kind == "office" and main.view._studios[str(f2.id)].root.position.y > 3.0, "floor 2 sits above floor 1")
	expect(main.view._studios[oid].shell.visible and not main.view._studios[str(f2.id)].shell.visible, "floor 1 is walled in below floor 2, floor 2 is cut away")
	main.change_floor(-1)
	await process_frame
	expect(int(main.sim.studio().id) == int(oid), "Page Down goes to floor 1")
	expect(not main.view._studios[oid].shell.visible, "floor 1 is cut away when it is on screen")
	expect(not main.view._studios[str(f2.id)].root.visible, "floor 2 is hidden while floor 1 is on screen")
	main.change_floor(1)
	await process_frame
	expect(int(main.sim.studio().id) == int(f2.id) and main.view._studios[str(f2.id)].root.visible, "Page Up goes back to floor 2")
	main._on_studio_clicked(gid)
	await process_frame
	expect(main.view._studios[str(f2.id)].root.visible, "every floor shows from the garage")
	main._on_studio_clicked(oid)
	await process_frame
	main.set_quality("medium")
	main.set_quality("high")
	press("Menu")
	await process_frame
	press("Save")
	await process_frame
	print("UI smoke test passed: %s released, score %.1f" % [main.sim.state.games[0].title, main.sim.state.games[0].score])
	quit(0)


func expect(cond: bool, what: String) -> void:
	if not cond:
		printerr("UI smoke check failed: " + what)
		quit(1)


func press_prefix(text: String) -> void:
	var b := find_button(main, text, true)
	if b == null:
		printerr("Button not found: " + text)
		quit(1)
		return
	b.pressed.emit()


func find_option(node: Node) -> OptionButton:
	for c in node.get_children():
		if c is OptionButton and c.get_item_text(0) == "Design & Tech":
			return c
		var found := find_option(c)
		if found != null:
			return found
	return null


func find_seat_option(node: Node) -> OptionButton:
	for c in node.get_children():
		if c is OptionButton and c.get_item_text(0).begins_with("Open floor"):
			return c
		var found := find_seat_option(c)
		if found != null:
			return found
	return null


func press(text: String) -> void:
	var b := find_button(main, text)
	if b == null:
		printerr("Button not found: " + text)
		quit(1)
		return
	b.pressed.emit()


func find_button(node: Node, text: String, prefix := false) -> Button:
	for c in node.get_children():
		if c is Button and not c.is_queued_for_deletion() and (c.text == text or (prefix and c.text.begins_with(text))):
			return c
		var found := find_button(c, text, prefix)
		if found != null:
			return found
	return null
