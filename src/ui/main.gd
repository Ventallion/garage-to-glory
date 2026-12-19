extends Control
## Placeholder UI: plain Godot controls, built in code, around the 3D studio.
## All rules live in Simulation; this script only shows state and sends choices.

const Simulation = preload("res://src/sim/simulation.gd")
const StudioView = preload("res://src/view3d/studio_view.gd")
const SAVE_PATH := "user://save1.json"
const SETTINGS_PATH := "user://settings.cfg"
## Godot reads this file at start-up (application/config/project_settings_override),
## which is how the Low setting switches to the OpenGL renderer.
const OVERRIDE_PATH := "user://graphics_override.cfg"
const QUALITY := ["low", "medium", "high"]
const QUALITY_NAMES := ["Graphics: Low", "Graphics: Medium", "Graphics: High"]
## Furniture placement snaps to this grid, in metres.
const SNAP := 0.25
## Seconds per game week at each speed. Speed 0 is paused.
const SPEEDS := [0.0, 1.0, 0.45, 0.15]
const MATCH_WORDS := {1: "Poor match", 2: "Fine match", 3: "Great match"}

var sim: Simulation
var speed := 0
var timer := 0.0

var top: Dictionary = {}
var speed_buttons: Array = []
var left_box: VBoxContainer
var center_box: VBoxContainer
var games_box: VBoxContainer
var log_label: RichTextLabel
var center_key := ""
var center_refs: Dictionary = {}
var last_review: Dictionary = {}
var show_hiring := false
var show_research := false

var view: StudioView
var view_box: SubViewportContainer
var studio_bar: HBoxContainer
var build_bar: HFlowContainer
var build_on := false
var build_item := ""
var build_index := -1
var build_rot := 0
var build_hover := Vector3.INF
var build_msg: Label
var room_tool := ""            # room type being marked, or ""
var room_corner := Vector3.INF # first corner of the room being marked
var room_sel := -1             # id of the selected room, or -1
var quality := "high"


func _ready() -> void:
	var t := Theme.new()
	t.default_font_size = 15
	theme = t
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		quality = str(cfg.get_value("graphics", "quality", "high"))
	if RenderingServer.get_current_rendering_method() != "forward_plus" and quality != "low":
		quality = "low"
	show_start_screen()


# ---------------------------------------------------------------- start screen

func show_start_screen(message := "") -> void:
	_clear(self)
	sim = null
	speed = 0
	var bg := ColorRect.new()
	bg.color = Color("1d2430")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(cc)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(420, 0)
	box.add_theme_constant_override("separation", 12)
	cc.add_child(box)
	var title := Label.new()
	title.text = "Garage to Glory"
	title.add_theme_font_size_override("font_size", 40)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var sub := Label.new()
	sub.text = "From a garage in 1972 to a media empire.\nSlice 0.2: placeholder screens around the 3D studio."
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(sub)
	var name_edit := LineEdit.new()
	name_edit.placeholder_text = "Studio name"
	name_edit.text = "Garage Studio"
	box.add_child(name_edit)
	var start := Button.new()
	start.text = "Start in January 1972"
	start.pressed.connect(func():
		sim = Simulation.new()
		sim.new_game(name_edit.text)
		show_game_screen())
	box.add_child(start)
	var load_btn := Button.new()
	load_btn.text = "Load saved game"
	load_btn.disabled = not FileAccess.file_exists(SAVE_PATH)
	load_btn.pressed.connect(func():
		var s := Simulation.new()
		var err := s.load_from(SAVE_PATH)
		if err != "":
			show_start_screen(err)
			return
		sim = s
		show_game_screen())
	box.add_child(load_btn)
	if message != "":
		var m := Label.new()
		m.text = message
		m.modulate = Color("ff9a8a")
		box.add_child(m)


# ---------------------------------------------------------------- game screen

func show_game_screen() -> void:
	_clear(self)
	center_key = ""
	last_review = {}
	var bg := ColorRect.new()
	bg.color = Color("1d2430")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 10)
	add_child(margin)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	margin.add_child(root)

	# Top bar
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 18)
	root.add_child(bar)
	for key in ["studio", "date", "cash", "fans", "rp"]:
		var l := Label.new()
		top[key] = l
		bar.add_child(l)
	top.studio.add_theme_font_size_override("font_size", 18)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(spacer)
	speed_buttons = []
	var labels := ["Pause", "1x", "2x", "4x"]
	for i in labels.size():
		var b := Button.new()
		b.text = labels[i]
		b.toggle_mode = true
		b.pressed.connect(set_speed.bind(i))
		speed_buttons.append(b)
		bar.add_child(b)
	var gfx := OptionButton.new()
	for i in QUALITY_NAMES.size():
		gfx.add_item(QUALITY_NAMES[i], i)
	gfx.selected = QUALITY.find(quality)
	gfx.item_selected.connect(func(i): set_quality(QUALITY[i]))
	bar.add_child(gfx)
	var save_btn := Button.new()
	save_btn.text = "Save"
	save_btn.pressed.connect(func():
		var err := sim.save_to(SAVE_PATH)
		_flash("Game saved." if err == "" else err))
	bar.add_child(save_btn)
	var menu_btn := Button.new()
	menu_btn.text = "Menu"
	menu_btn.pressed.connect(func(): show_start_screen())
	bar.add_child(menu_btn)

	# Three columns; the middle one holds the 3D studio above the game panel.
	var cols := HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 10)
	root.add_child(cols)
	left_box = _panel(cols, "Team", 0.8)
	var middle := VBoxContainer.new()
	middle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	middle.size_flags_stretch_ratio = 1.8
	middle.add_theme_constant_override("separation", 6)
	cols.add_child(middle)
	studio_bar = HBoxContainer.new()
	studio_bar.add_theme_constant_override("separation", 8)
	middle.add_child(studio_bar)
	build_bar = HFlowContainer.new()
	build_bar.add_theme_constant_override("h_separation", 6)
	middle.add_child(build_bar)
	view_box = SubViewportContainer.new()
	view_box.stretch = true
	view_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view_box.size_flags_stretch_ratio = 1.4
	middle.add_child(view_box)
	var vp := SubViewport.new()
	vp.msaa_3d = Viewport.MSAA_2X
	vp.handle_input_locally = true
	view_box.add_child(vp)
	view = StudioView.new()
	view.db = sim.db
	var st := sim.studio()
	view.kind = st.kind
	vp.add_child(view)
	view.show_studio(st.kind, st.layout, _occupied(), sim.state.computer, st.rooms, sim.state.awards)
	view.set_quality(quality)
	view.floor_hovered.connect(_on_floor_hovered)
	view.floor_clicked.connect(_on_floor_clicked)
	center_box = _panel(middle, "", 1.0)
	var right := _panel(cols, "Released games", 1.0)
	games_box = VBoxContainer.new()
	right.add_child(games_box)
	var log_title := Label.new()
	log_title.text = "News"
	log_title.add_theme_font_size_override("font_size", 18)
	right.add_child(log_title)
	log_label = RichTextLabel.new()
	log_label.bbcode_enabled = true
	log_label.fit_content = true
	log_label.scroll_active = false
	log_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_child(log_label)

	build_on = false
	set_speed(0)
	refresh()


func _panel(parent: Control, title: String, ratio: float) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.size_flags_stretch_ratio = ratio
	parent.add_child(panel)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	var m := MarginContainer.new()
	m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 10)
	scroll.add_child(m)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 8)
	m.add_child(box)
	if title != "":
		var l := Label.new()
		l.text = title
		l.add_theme_font_size_override("font_size", 18)
		box.add_child(l)
	return box


func set_speed(i: int) -> void:
	if sim == null:
		return
	if i > 0 and (sim.any_awaiting() or sim.state.game_over or not last_review.is_empty()):
		i = 0
	speed = i
	timer = 0.0
	for j in speed_buttons.size():
		speed_buttons[j].button_pressed = j == speed


func _process(delta: float) -> void:
	if sim == null or speed == 0:
		return
	timer += delta
	if timer < SPEEDS[speed]:
		return
	timer = 0.0
	sim.advance_week()
	if sim.any_awaiting() or sim.state.game_over:
		set_speed(0)
		# Show the studio that needs a decision.
		if sim.awaiting() == "":
			for st in sim.state.studios:
				if st.awaiting != "":
					sim.set_active_studio(int(st.id))
					break
	refresh()


# ---------------------------------------------------------------- refresh

func refresh() -> void:
	if sim == null:
		return
	var s := sim.state
	top.studio.text = s.studio_name
	top.date.text = sim.date_text()
	top.cash.text = "Cash $%s" % sim.money(s.cash)
	top.cash.modulate = Color("ff9a8a") if float(s.cash) < 0.0 else Color.WHITE
	top.fans.text = "Fans %s" % sim.money(s.fans)
	top.rp.text = "Research %d" % int(s.rp)
	_refresh_studio_bar()
	_refresh_build_bar()
	_refresh_view()
	_refresh_left()
	_refresh_right()
	_refresh_center()


func _refresh_left() -> void:
	_clear(left_box, 1)
	var s := sim.state
	var st := sim.studio()
	_label(left_box, "%s: %d of %d desks used" % [st.name, sim.staff_in().size(), sim.capacity()], true)
	for p in sim.staff_in():
		var name_row := HBoxContainer.new()
		left_box.add_child(name_row)
		var l := Label.new()
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var pay := "" if p.founder else ", $%s/mo" % sim.money(sim.price(p.salary))
		l.text = "%s  D %d  T %d%s" % [p.name, int(p.design), int(p.tech), pay]
		name_row.add_child(l)
		var job_row := HBoxContainer.new()
		left_box.add_child(job_row)
		var job := OptionButton.new()
		job.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		for j in Simulation.JOBS.size():
			job.add_item(Simulation.JOB_NAMES[Simulation.JOBS[j]], j)
		var in_room := sim.room_of(p)
		job.selected = Simulation.JOBS.find(sim.job_of(p))
		if in_room.is_empty():
			job.tooltip_text = "Design & Tech splits time. A specialist puts all their time into one kind of work, with a bonus when it's their best skill. Polish fixes bugs as you go. Research earns research points every week."
		else:
			job.disabled = true
			job.tooltip_text = "Their desk is in the %s room, so the room sets the job. Seat them on the open floor to pick one yourself." % sim.db.room_type(in_room.type).name.to_lower()
		job.item_selected.connect(func(j): _flash(sim.set_job(int(p.id), Simulation.JOBS[j])); refresh())
		job_row.add_child(job)
		if not st.rooms.is_empty():
			var seat := OptionButton.new()
			seat.tooltip_text = "Which room their desk is in. A desk in a room takes that room's job."
			seat.add_item("Open floor (%d free)" % sim.free_desks_in(int(st.id), -1), -1)
			seat.set_item_metadata(0, -1)
			for room in st.rooms:
				seat.add_item("%s (%d free)" % [sim.db.room_type(room.type).name, sim.free_desks_in(int(st.id), int(room.id))])
				seat.set_item_metadata(seat.item_count - 1, int(room.id))
				if not in_room.is_empty() and int(in_room.id) == int(room.id):
					seat.selected = seat.item_count - 1
			if in_room.is_empty():
				seat.selected = 0
			seat.item_selected.connect(func(i): _flash(sim.seat_in_room(int(p.id), int(seat.get_item_metadata(i)))); refresh())
			job_row.add_child(seat)
		for other in s.studios:
			if int(other.id) == int(st.id):
				continue
			var mv := Button.new()
			mv.text = "To %s" % other.name.to_lower()
			mv.disabled = sim.free_seats(int(other.id)) <= 0
			mv.pressed.connect(func(): _flash(sim.move_staff(int(p.id), int(other.id))); refresh())
			job_row.add_child(mv)
		if not p.founder:
			var f := Button.new()
			f.text = "Let go"
			f.pressed.connect(func(): _flash(sim.fire(int(p.id))); refresh())
			job_row.add_child(f)
	var hb := Button.new()
	hb.text = "Hide candidates" if show_hiring else "Hire someone"
	hb.pressed.connect(func(): show_hiring = not show_hiring; refresh())
	left_box.add_child(hb)
	if show_hiring:
		_label(left_box, "New candidates each month. Hiring fee $%s. They join the %s." % [sim.money(sim.hire_fee()), st.name.to_lower()])
		for c in s.candidates:
			var row := HBoxContainer.new()
			left_box.add_child(row)
			var l := Label.new()
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			l.text = "%s  D %d  T %d, $%s/mo" % [c.name, int(c.design), int(c.tech), sim.money(sim.price(c.salary))]
			row.add_child(l)
			var h := Button.new()
			h.text = "Hire"
			h.disabled = sim.free_seats() <= 0
			h.pressed.connect(func():
				var err := sim.hire(int(c.id))
				_flash(err if err != "" else "Hired %s." % c.name)
				refresh())
			row.add_child(h)

	_label(left_box, "Research", true)
	var rb := Button.new()
	rb.text = "Hide research" if show_research else "Open research (%d points)" % int(s.rp)
	rb.pressed.connect(func(): show_research = not show_research; refresh())
	left_box.add_child(rb)
	if show_research:
		for r in sim.db.research:
			var row := HBoxContainer.new()
			left_box.add_child(row)
			var l := Label.new()
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			l.autowrap_mode = TextServer.AUTOWRAP_WORD
			l.text = r.name
			row.add_child(l)
			var b := Button.new()
			if sim.has_research(r.id):
				b.text = "Done"
				b.disabled = true
			else:
				b.text = "%d pts" % int(r.cost)
				b.disabled = float(s.rp) < float(r.cost)
				b.pressed.connect(func(): _flash(sim.buy_research(r.id)); refresh())
			row.add_child(b)


func _refresh_right() -> void:
	_clear(games_box)
	var s := sim.state
	if s.games.is_empty():
		_label(games_box, "Nothing released yet.")
	for i in range(s.games.size() - 1, -1, -1):
		var g: Dictionary = s.games[i]
		var on_sale := "on sale" if int(g.week) < g.weekly.size() else "off shelves"
		_label(games_box, "%s (%s)  %.1f/10\n   %s copies, $%s, %s" % [
			g.title, g.year, float(g.score), sim.money(g.units), sim.money(g.revenue), on_sale])
	var lines := []
	var log_list: Array = s.log
	for i in range(log_list.size() - 1, max(log_list.size() - 15, 0) - 1, -1):
		lines.append("[color=#8fa3bf]%s[/color]  %s" % [log_list[i].date, log_list[i].text])
	log_label.text = "\n".join(lines)


# ---------------------------------------------------------------- studios and 3D view

func _refresh_studio_bar() -> void:
	_clear(studio_bar)
	for st in sim.state.studios:
		var b := Button.new()
		var p: Dictionary = st.project
		var doing: String = "idle" if p.is_empty() else ("needs you" if st.awaiting != "" else p.title)
		b.text = "%s (%d/%d) - %s" % [st.name, sim.staff_in(int(st.id)).size(), sim.capacity(int(st.id)), doing]
		b.toggle_mode = true
		b.button_pressed = int(st.id) == int(sim.state.active_studio)
		b.pressed.connect(func():
			sim.set_active_studio(int(st.id))
			_cancel_build()
			room_sel = -1
			refresh())
		studio_bar.add_child(b)
	if not sim.has_office():
		var o := Button.new()
		o.text = "Lease an office ($%s)" % sim.money(sim.office_lease_fee())
		var why := sim.office_blocker()
		o.disabled = why != ""
		o.tooltip_text = why if why != "" else "Rent $%s a month. The garage stays open as a second team." % sim.money(sim.price(float(sim.db.rooms.office.rent_month)))
		o.pressed.connect(func():
			var err := sim.open_office()
			if err == "":
				sim.set_active_studio(int(sim.state.studios[-1].id))
			_flash(err)
			refresh())
		studio_bar.add_child(o)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	studio_bar.add_child(spacer)
	var bm := Button.new()
	bm.text = "Done building" if build_on else "Build mode"
	bm.pressed.connect(func():
		build_on = not build_on
		_cancel_build()
		room_sel = -1
		refresh())
	studio_bar.add_child(bm)


func _refresh_build_bar() -> void:
	_clear(build_bar)
	build_msg = null
	build_bar.visible = build_on
	if not build_on:
		return
	for f in sim.db.furniture:
		var b := Button.new()
		b.text = "%s $%s" % [f.name, sim.money(sim.furniture_price(f.id))]
		b.toggle_mode = true
		b.button_pressed = build_item == f.id and build_index < 0
		b.disabled = float(sim.state.cash) < sim.furniture_price(f.id)
		b.pressed.connect(func():
			build_item = f.id
			build_index = -1
			build_rot = 0
			view.set_selection([])
			refresh())
		build_bar.add_child(b)
	var turn := Button.new()
	turn.text = "Turn (R)"
	turn.pressed.connect(_turn)
	build_bar.add_child(turn)
	var sell := Button.new()
	sell.text = "Sell"
	sell.disabled = build_index < 0
	sell.pressed.connect(func():
		var err := sim.sell_furniture(int(sim.state.active_studio), build_index)
		_build_note(err if err != "" else "Sold.")
		if err == "":
			_cancel_build()
		refresh())
	build_bar.add_child(sell)
	var cancel := Button.new()
	cancel.text = "Cancel (Esc)"
	cancel.pressed.connect(func(): _cancel_build(); refresh())
	build_bar.add_child(cancel)
	_build_room_tools()
	build_msg = Label.new()
	build_msg.text = "Pick an item to buy, or click furniture in the room to move it. Computers come with each desk and upgrade by themselves."
	if sim.studio().kind == "office":
		build_msg.text += " Mark rooms to give desks a job; walls are optional and hold posters and awards."
	build_msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	build_msg.custom_minimum_size = Vector2(400, 0)
	build_bar.add_child(build_msg)


## The uids of the desks people sit at in the active studio.
func _occupied() -> Array:
	var out := []
	for p in sim.staff_in():
		out.append(int(p.get("desk", -1)))
	return out


func _build_room_tools() -> void:
	var st := sim.studio()
	if st.kind != "office":
		return
	var sep := Label.new()
	sep.text = "  Rooms:"
	build_bar.add_child(sep)
	for t in sim.db.room_types:
		var b := Button.new()
		b.text = t.name
		b.toggle_mode = true
		b.button_pressed = room_tool == t.id
		b.tooltip_text = "Mark a %s area: click one corner, then the other. Desks inside work on %s." % [t.name.to_lower(), Simulation.JOB_NAMES[str(t.job)].to_lower()]
		b.pressed.connect(func():
			_cancel_build()
			room_tool = t.id
			_build_note("Click one corner of the %s room, then the opposite corner." % t.name.to_lower())
			refresh())
		build_bar.add_child(b)
	var room := sim.studio_room(int(st.id), room_sel)
	if room.is_empty():
		return
	var kind := OptionButton.new()
	for i in sim.db.room_types.size():
		kind.add_item(sim.db.room_types[i].name, i)
		if sim.db.room_types[i].id == room.type:
			kind.selected = i
	kind.tooltip_text = "Change what this room is for."
	kind.item_selected.connect(func(i): _flash(sim.set_room_type(int(st.id), int(room.id), sim.db.room_types[i].id)); refresh())
	build_bar.add_child(kind)
	var walls := Button.new()
	if room.walls:
		walls.text = "Remove walls"
		walls.pressed.connect(func(): _build_note(sim.remove_walls(int(st.id), int(room.id))); refresh())
	else:
		walls.text = "Build walls $%s" % sim.money(sim.wall_price(room))
		walls.tooltip_text = "Walls look nice, and you can hang posters and an awards wall on them."
		walls.disabled = float(sim.state.cash) < sim.wall_price(room)
		walls.pressed.connect(func():
			var err := sim.build_walls(int(st.id), int(room.id))
			_build_note(err if err != "" else "Walls up. Hang posters or your awards on the back and left walls.")
			refresh())
	build_bar.add_child(walls)
	var del := Button.new()
	del.text = "Delete room"
	del.pressed.connect(func():
		var err := sim.delete_room(int(st.id), int(room.id))
		if err == "":
			room_sel = -1
		_build_note(err if err != "" else "Room removed. Its desks are open floor again.")
		refresh())
	build_bar.add_child(del)


func _refresh_view() -> void:
	var st := sim.studio()
	if view.kind != st.kind:
		view.show_studio(st.kind, st.layout, _occupied(), sim.state.computer, st.rooms, sim.state.awards)
	else:
		view.refresh_layout(st.layout, _occupied(), sim.state.computer, st.rooms, sim.state.awards)
	view.set_overlay(build_on)
	if build_index >= 0 and build_index < st.layout.size():
		var f: Dictionary = st.layout[build_index]
		view.set_selection(sim.footprint(f.item, float(f.x), float(f.z), int(f.rot)))
	else:
		view.set_selection([])


func _snap(v: float) -> float:
	return round(v / SNAP) * SNAP


func _on_floor_hovered(pos: Vector3) -> void:
	if not build_on:
		return
	if room_tool != "":
		_show_room_ghost(Vector3(_snap(pos.x), 0, _snap(pos.z)))
		return
	if build_item == "":
		return
	build_hover = Vector3(_snap(pos.x), 0, _snap(pos.z))
	_wall_fit()
	_show_ghost()


## Wall items (posters, the awards wall) jump onto the nearest wall.
func _wall_fit() -> void:
	if not sim.db.furniture_item(build_item).get("wall", false):
		return
	var w := sim.wall_snap(int(sim.state.active_studio), build_item, build_hover.x, build_hover.z)
	if not w.is_empty():
		build_hover = Vector3(float(w[0]), 0, float(w[1]))
		build_rot = int(w[2])


func _show_room_ghost(corner: Vector3) -> void:
	if room_corner == Vector3.INF:
		view.set_room_ghost([corner.x - 0.1, corner.z - 0.1, corner.x + 0.1, corner.z + 0.1], Color(str(sim.db.room_type(room_tool).color)))
		return
	view.set_room_ghost([min(room_corner.x, corner.x), min(room_corner.z, corner.z), max(room_corner.x, corner.x), max(room_corner.z, corner.z)], Color(str(sim.db.room_type(room_tool).color)))


func _show_ghost() -> void:
	if build_item == "" or build_hover == Vector3.INF:
		view.set_ghost("", Vector3.ZERO, 0, true)
		return
	var sid := int(sim.state.active_studio)
	var err := sim.placement_error(sid, build_item, build_hover.x, build_hover.z, build_rot, build_index)
	var r := sim.footprint(build_item, 0.0, 0.0, 0)
	view.set_ghost(build_item, build_hover, build_rot, err == "", Vector2(r[2] - r[0], r[3] - r[1]))


func _on_floor_clicked(pos: Vector3, _button: int) -> void:
	if not build_on:
		return
	var sid := int(sim.state.active_studio)
	var x := _snap(pos.x)
	var z := _snap(pos.z)
	if room_tool != "":
		if room_corner == Vector3.INF:
			room_corner = Vector3(x, 0, z)
			_build_note("Now click the opposite corner.")
			return
		var err_r := sim.create_room(sid, room_tool, [room_corner.x, room_corner.z, x, z])
		if err_r != "":
			_build_note(err_r)
			room_corner = Vector3.INF
			return
		room_sel = int(sim.studio().rooms[-1].id)
		_cancel_build()
		refresh()
		_build_note("Room marked. Desks inside now work on %s. Add walls if you like." % Simulation.JOB_NAMES[str(sim.db.room_type(sim.studio_room(sid, room_sel).type).job)].to_lower())
		return
	if build_item == "":
		# Pick up whatever is under the cursor to move it.
		var idx := sim.furniture_at(sid, pos.x, pos.z)
		var under := sim.room_at(sid, pos.x, pos.z)
		if idx < 0:
			room_sel = -1 if under.is_empty() else int(under.id)
			refresh()
			if room_sel >= 0:
				_build_note("The %s room. Change its type, build walls or delete it." % sim.db.room_type(under.type).name.to_lower())
			return
		if idx >= 0:
			build_index = idx
			build_item = sim.studio().layout[idx].item
			build_rot = int(sim.studio().layout[idx].rot)
			build_hover = Vector3(x, 0, z)
			_build_note("Moving the %s. Click where it should go, R turns it." % sim.db.furniture_item(build_item).name.to_lower())
			refresh()
			_show_ghost()
		return
	var err := ""
	if sim.db.furniture_item(build_item).get("wall", false):
		build_hover = Vector3(x, 0, z)
		_wall_fit()
		x = build_hover.x
		z = build_hover.z
	if build_index >= 0:
		err = sim.move_furniture(sid, build_index, x, z, build_rot)
	else:
		err = sim.buy_furniture(sid, build_item, x, z, build_rot)
	if err != "":
		_build_note(err)
		return
	_cancel_build()
	refresh()


func _turn() -> void:
	build_rot = (build_rot + 1) % 4
	_show_ghost()


func _cancel_build() -> void:
	build_item = ""
	build_index = -1
	build_rot = 0
	build_hover = Vector3.INF
	room_tool = ""
	room_corner = Vector3.INF
	if view != null:
		view.set_ghost("", Vector3.ZERO, 0, true)
		view.set_room_ghost([], Color.WHITE)
		view.set_selection([])


func _build_note(text: String) -> void:
	if build_msg != null and text != "":
		build_msg.text = text


func _input(event: InputEvent) -> void:
	if not build_on or not (event is InputEventKey) or not event.pressed or event.echo:
		return
	if event.keycode == KEY_R:
		_turn()
	elif event.keycode == KEY_ESCAPE:
		_cancel_build()
		refresh()


## Saves the graphics setting. Medium and High switch at once; Low also asks
## Godot to start on the OpenGL renderer next time, which needs a restart.
func set_quality(level: String) -> void:
	quality = level
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("graphics", "quality", level)
	cfg.save(SETTINGS_PATH)
	var override := ConfigFile.new()
	override.set_value("rendering", "renderer/rendering_method", "gl_compatibility" if level == "low" else "forward_plus")
	override.save(OVERRIDE_PATH)
	if view != null:
		view.set_quality(level)
	var now := RenderingServer.get_current_rendering_method()
	if (level == "low") != (now == "gl_compatibility"):
		_flash("Graphics set to %s. Restart the game to switch renderer." % level.capitalize())


# ---------------------------------------------------------------- center panel

func _refresh_center() -> void:
	var s := sim.state
	var key := ""
	if s.game_over:
		key = "over"
	elif not last_review.is_empty():
		key = "review"
	elif sim.staff_in().is_empty():
		key = "empty%d" % int(s.active_studio)
	elif sim.project().is_empty():
		key = "plan%d" % int(s.active_studio)
	elif sim.awaiting() == "effort":
		key = "effort%d_%d" % [int(sim.project().phase), int(s.active_studio)]
	elif sim.awaiting() == "release":
		key = "release%d" % int(s.active_studio)
	else:
		key = "working%d" % int(s.active_studio)
	if key != center_key:
		center_key = key
		center_refs = {}
		_clear(center_box)
		if key == "over":
			_build_game_over()
		elif key == "review":
			_build_review()
		elif key.begins_with("empty"):
			_title(center_box, "Nobody works in the %s" % sim.studio().name.to_lower())
			_label(center_box, "Hire someone here, or move people in from your other studio with the buttons on the left.")
		elif key.begins_with("plan"):
			_build_plan()
		elif key.begins_with("release"):
			_build_release()
		elif key.begins_with("working"):
			_build_working()
		else:
			_build_effort()
	if key.begins_with("working"):
		_update_working()


func _build_game_over() -> void:
	_title(center_box, "Game over")
	_label(center_box, sim.state.game_over_reason)
	_label(center_box, "Games released: %d" % sim.state.games.size())
	var b := Button.new()
	b.text = "Back to menu"
	b.pressed.connect(func(): show_start_screen())
	center_box.add_child(b)


func _build_plan() -> void:
	_title(center_box, "Plan a new game in the %s" % sim.studio().name.to_lower())
	var title := LineEdit.new()
	title.placeholder_text = "Game title (optional)"
	center_box.add_child(title)
	var topic := _option_row("Topic", sim.available_topics().map(func(id): return [id, sim.db.topic(id).name]))
	var genre := _option_row("Genre", sim.available_genres().map(func(id): return [id, sim.db.genre(id).name]))
	var plat := _option_row("Platform", sim.available_platforms().map(func(id):
		var p := sim.db.platform(id)
		return [id, "%s  (%s players)" % [p.name, sim.money(sim.platform_audience(id))]]))
	var size := _option_row("Size", sim.available_sizes().map(func(id): return [id, sim.db.balance.sizes[id].name]))
	var hint := _label(center_box, "")
	var update_hint := func(_i):
		var combo := "%s/%s" % [_opt(topic), _opt(genre)]
		var known: Dictionary = sim.state.known
		var match_text: String = MATCH_WORDS[int(known[combo])] if known.has(combo) else "Match unknown: try it and find out"
		var fee := sim.price(float(sim.db.platform(_opt(plat)).license_fee))
		hint.text = "%s\nLicense fee: $%s" % [match_text, sim.money(fee)]
	for o in [topic, genre, plat]:
		o.item_selected.connect(update_hint)
	update_hint.call(0)
	var err_label := _label(center_box, "")
	err_label.modulate = Color("ff9a8a")
	var start := Button.new()
	start.text = "Start development"
	start.pressed.connect(func():
		var err := sim.start_project(title.text, _opt(topic), _opt(genre), _opt(plat), _opt(size))
		if err != "":
			err_label.text = err
		refresh())
	center_box.add_child(start)
	_label(center_box, "Time keeps running while you plan. Monthly costs: $%s living costs plus salaries and rent." % sim.money(sim.price(float(sim.db.balance.living_cost_month))))


func _build_effort() -> void:
	var p: Dictionary = sim.project()
	var phase: int = int(p.phase)
	_title(center_box, "%s: phase %d of 3" % [p.title, phase + 1])
	_label(center_box, "%s %s on %s. Split your team's effort for this phase." % [
		sim.db.topic(p.topic).name, sim.db.genre(p.genre).name, sim.db.platform(p.platform).name])
	var sliders := []
	var pct_labels := []
	for a in sim.phase_areas(phase):
		var row := HBoxContainer.new()
		center_box.add_child(row)
		var l := Label.new()
		l.text = a.name
		l.custom_minimum_size = Vector2(110, 0)
		row.add_child(l)
		var sl := HSlider.new()
		sl.min_value = 0
		sl.max_value = 100
		sl.value = 50
		sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(sl)
		var pct := Label.new()
		pct.custom_minimum_size = Vector2(50, 0)
		row.add_child(pct)
		sliders.append(sl)
		pct_labels.append(pct)
	var update := func(_v):
		var total := 0.0
		for sl in sliders:
			total += sl.value
		for i in sliders.size():
			pct_labels[i].text = "%d%%" % int(round(100.0 * sliders[i].value / max(total, 1.0)))
	for sl in sliders:
		sl.value_changed.connect(update)
	update.call(0.0)
	var go := Button.new()
	go.text = "Start phase %d" % (phase + 1)
	go.pressed.connect(func():
		var vals := []
		for sl in sliders:
			vals.append(sl.value)
		var err := sim.set_effort(vals)
		if err != "":
			_flash(err)
			return
		refresh()
		set_speed(1))
	center_box.add_child(go)


func _build_working() -> void:
	var p: Dictionary = sim.project()
	_title(center_box, p.title)
	center_refs.stage = _label(center_box, "")
	var bar := ProgressBar.new()
	bar.min_value = 0
	bar.max_value = 1
	bar.step = 0.001
	center_box.add_child(bar)
	center_refs.bar = bar
	center_refs.points = _label(center_box, "")
	_label(center_box, "Press 1x, 2x or 4x to let the weeks run.")


func _update_working() -> void:
	var p: Dictionary = sim.project()
	if p.stage == "polish":
		center_refs.stage.text = "Polishing: %d week%s left" % [int(p.polish_left), "" if int(p.polish_left) == 1 else "s"]
	else:
		center_refs.stage.text = "Phase %d of 3" % (int(p.phase) + 1)
	center_refs.bar.value = sim.project_progress()
	center_refs.points.text = "Design %d   Tech %d   Bugs %d" % [int(p.design), int(p.tech), int(round(float(p.bugs)))]


func _build_release() -> void:
	var p: Dictionary = sim.project()
	_title(center_box, "%s is finished" % p.title)
	_label(center_box, "Design %d   Tech %d   Bugs %d" % [int(p.design), int(p.tech), int(round(float(p.bugs)))])
	_label(center_box, "Polishing removes bugs but costs weeks of salaries and living costs.")
	var row := HBoxContainer.new()
	center_box.add_child(row)
	for w in [2, 4]:
		var b := Button.new()
		b.text = "Polish %d weeks" % w
		b.pressed.connect(func(): sim.polish(w); refresh(); set_speed(1))
		row.add_child(b)
	var mk_items := []
	for i in sim.available_marketing():
		var m: Dictionary = sim.db.balance.marketing[i]
		mk_items.append([i, "%s ($%s)" % [m.name, sim.money(sim.price(float(m.cost)))]])
	var mk := _option_row("Marketing", mk_items)
	var rel := Button.new()
	rel.text = "Release it"
	rel.pressed.connect(func():
		var res := sim.release(int(_opt(mk)))
		if res.has("error"):
			_flash(res.error)
			return
		last_review = res
		refresh())
	center_box.add_child(rel)


func _build_review() -> void:
	var g: Dictionary = last_review.game
	_title(center_box, "Reviews for %s" % g.title)
	for r in g.reviews:
		_label(center_box, "%s: %d/10" % [r.outlet, int(r.score)])
	var avg := _label(center_box, "Average %.1f" % float(g.score))
	avg.add_theme_font_size_override("font_size", 22)
	_label(center_box, "Why it scored this way", true)
	for item in g.breakdown:
		if item[0] == "Starting point":
			_label(center_box, "%.1f   %s" % [float(item[1]), item[0]])
			continue
		var v: float = item[1]
		var l := _label(center_box, "%s%.1f   %s" % ["+" if v >= 0.0 else "", v, item[0]])
		if v > 0.05:
			l.modulate = Color("9be29b")
		elif v < -0.05:
			l.modulate = Color("ff9a8a")
	_label(center_box, "+%d research points" % int(round(float(last_review.rp_gain))))
	var b := Button.new()
	b.text = "Continue"
	b.pressed.connect(func(): last_review = {}; refresh())
	center_box.add_child(b)


# ---------------------------------------------------------------- small helpers

func _option_row(label_text: String, items: Array) -> OptionButton:
	var row := HBoxContainer.new()
	center_box.add_child(row)
	var l := Label.new()
	l.text = label_text
	l.custom_minimum_size = Vector2(90, 0)
	row.add_child(l)
	var o := OptionButton.new()
	o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for i in items.size():
		o.add_item(str(items[i][1]), i)
		o.set_item_metadata(i, items[i][0])
	row.add_child(o)
	return o


func _opt(o: OptionButton) -> Variant:
	if o.selected < 0:
		return ""
	return o.get_item_metadata(o.selected)


func _title(parent: Control, text: String) -> Label:
	var l := _label(parent, text)
	l.add_theme_font_size_override("font_size", 22)
	return l


func _label(parent: Control, text: String, bold := false) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if bold:
		l.add_theme_font_size_override("font_size", 17)
	parent.add_child(l)
	return l


func _flash(text: String) -> void:
	if text == "" or log_label == null:
		return
	sim.state.log.append({"date": sim.date_text(), "text": text})
	refresh()


func _clear(node: Node, keep := 0) -> void:
	var kids := node.get_children()
	for i in range(keep, kids.size()):
		node.remove_child(kids[i])
		kids[i].queue_free()
