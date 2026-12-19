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
	main.open_panel("team")
	await shot("2_plan")
	main.open_panel("team")
	press("Start development")
	await shot("3_effort")
	for phase in 3:
		if phase > 0:
			press("Start phase %d" % (phase + 1))
		else:
			press("Start phase 1")
		var guard := 0
		while main.sim.awaiting() == "" and guard < 50:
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
	main.side_tab = ""
	main.refresh()
	await shot("7a_on_sale")
	main.open_panel("games")
	await shot("7_selling")
	main.open_panel("research")
	await shot("7b_research")
	main.open_panel("research")
	main.sim.state.cash = 200000.0
	main.sim.state.fans = 50000.0
	for i in 2:
		main.sim.hire(int(main.sim.state.candidates[0].id))
	main.refresh()
	press_prefix("Lease an office")
	var office := int(main.sim.state.studios[1].id)
	main.sim.move_staff(int(main.sim.state.staff[0].id), office)
	main.refresh()
	await shot("8_office")
	main.open_panel("build")
	press_prefix("Desk and chair")
	main._on_floor_hovered(Vector3(0.0, 0, -1.6))
	await shot("9_build_mode")
	main._cancel_build()
	# Rooms: a walled development room with awards and a poster, a research
	# lab with walls, and an open design area.
	var sim = main.sim
	sim.state.cash = 500000.0
	for spot in [[1.0, -2.8], [2.6, -2.8], [5.3, -3.0], [5.3, -1.0]]:
		var e: String = sim.buy_furniture(office, "desk", spot[0], spot[1], 0)
		if e != "":
			printerr("desk: " + e)
	for i in 4:
		if sim.state.candidates.is_empty():
			sim._refresh_candidates()
		if not sim.state.candidates.is_empty():
			sim.hire(int(sim.state.candidates[0].id), office)
	for r in [["dev", [-6.9, -4.9, -2.6, 1.4]], ["research", [-0.25, -4.9, 3.75, -1.0]], ["design", [4.0, -4.9, 6.9, 0.5]]]:
		var e2: String = sim.create_room(office, r[0], r[1])
		if e2 != "":
			printerr("room: " + e2)
	for room in sim.studio(office).rooms:
		if room.type != "design":
			var e3: String = sim.build_walls(office, int(room.id))
			if e3 != "":
				printerr("walls: " + e3)
	sim.state.awards.append({"name": "Critics' Choice: Star Lancer", "kind": "Critics' Choice", "game": "Star Lancer", "year": 1978})
	sim.state.awards.append({"name": "Hit: Star Lancer", "kind": "Hit", "game": "Star Lancer", "year": 1978})
	sim.state.awards.append({"name": "Hit: Neon Tide", "kind": "Hit", "game": "Neon Tide", "year": 1979})
	for w in [["awards", -4.4, -4.8], ["poster", -6.8, -2.2], ["poster", 1.8, -4.8]]:
		var snap: Array = sim.wall_snap(office, w[0], w[1], w[2])
		if snap.is_empty():
			printerr("no wall for " + w[0])
			continue
		var e4: String = sim.buy_furniture(office, w[0], snap[0], snap[1], snap[2])
		if e4 != "":
			printerr("wall item: " + e4)
	var rooms: Array = sim.studio(office).rooms
	var order := [int(rooms[0].id), int(rooms[1].id), int(rooms[1].id), int(rooms[2].id), int(rooms[2].id), int(rooms[0].id)]
	var staff: Array = sim.staff_in(office)
	for i in staff.size():
		var e5: String = sim.seat_in_room(int(staff[i].id), order[i % order.size()])
		if e5 != "":
			printerr("seat: " + e5)
	main.room_sel = int(rooms[1].id)
	main.catalog_tab = "rooms"
	main.refresh()
	await shot("10_rooms_build_mode")
	press("Done building")
	main.open_panel("team")
	await shot("11_rooms_team")
	main.open_panel("money")
	await shot("12_money")
	main.open_panel("money")
	for m in ["build", "team", "games", "research", "media", "money", "news"]:
		main._on_menu(m)
		await shot("14_menu_" + m)
	main._on_menu("news")
	main.view.zoom = 24.0
	main.view.cam_pivot.position = Vector3(10.0, 0.6, 2.0)
	main.view._place_camera()
	for c in [main.project_card, main.toast_box, main.status_card]:
		c.visible = false
	await shot("13_map")
	for c in [main.project_card, main.toast_box, main.status_card]:
		c.visible = true
	# Office floors: rent two more and furnish floor 2.
	sim.state.cash = 50000000.0
	sim.state.fans = 1000000.0
	main.refresh()
	press_prefix("Rent floor 2")
	var f2 := int(sim.state.studios[-1].id)
	for spot in [[1.0, -2.8], [2.6, -2.8], [-2.0, 1.4]]:
		sim.buy_furniture(f2, "desk", spot[0], spot[1], 0)
	for i in 3:
		if sim.state.candidates.is_empty():
			sim._refresh_candidates()
		if not sim.state.candidates.is_empty():
			sim.hire(int(sim.state.candidates[0].id), f2)
	main.refresh()
	press_prefix("Rent floor 3")
	main.change_floor(-1)
	await shot("15_floor2")
	main.change_floor(-1)
	await shot("16_floor1")
	main._on_studio_clicked(str(sim.state.studios[0].id))
	await process_frame
	main.view._cam_target = Vector3.INF
	main.view.zoom = 20.0
	main.view.cam_pivot.position = Vector3(8.0, 3.0, 0.0)
	main.view._place_camera()
	await shot("17_floors_from_street")
	quit(0)


func shot(name: String) -> void:
	for i in 8:
		await process_frame
	var img := root.get_texture().get_image()
	img.save_png(out_dir.path_join(name + ".png"))


func press_prefix(text: String) -> void:
	for b in main.find_children("*", "Button", true, false):
		if b.text.begins_with(text) and not b.is_queued_for_deletion():
			b.pressed.emit()
			return
	printerr("Button not found: " + text)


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
