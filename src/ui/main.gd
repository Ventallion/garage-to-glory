extends Control
## Placeholder UI for slice 0.1: plain Godot controls, built in code.
## All rules live in Simulation; this script only shows state and sends choices.

const Simulation = preload("res://src/sim/simulation.gd")
const SAVE_PATH := "user://save1.json"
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


func _ready() -> void:
	var t := Theme.new()
	t.default_font_size = 15
	theme = t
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
	sub.text = "From a garage in 1972 to a media empire.\nSlice 0.1: placeholder screens."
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

	# Three columns
	var cols := HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 10)
	root.add_child(cols)
	left_box = _panel(cols, "Studio", 0.8)
	center_box = _panel(cols, "", 1.4)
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

	set_speed(0)
	refresh()


func _panel(parent: Control, title: String, ratio: float) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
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
	if i > 0 and (sim.state.awaiting != "" or sim.state.game_over or not last_review.is_empty()):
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
	if sim.state.awaiting != "" or sim.state.game_over:
		set_speed(0)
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
	_refresh_left()
	_refresh_right()
	_refresh_center()


func _refresh_left() -> void:
	_clear(left_box, 1)
	var s := sim.state
	_label(left_box, "Garage: %d of %d people" % [s.staff.size(), sim.garage_capacity()], true)
	for p in s.staff:
		var row := HBoxContainer.new()
		left_box.add_child(row)
		var l := Label.new()
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var pay := "" if p.founder else ", $%s/mo" % sim.money(sim.price(p.salary))
		l.text = "%s  D %d  T %d%s" % [p.name, int(p.design), int(p.tech), pay]
		row.add_child(l)
		if not p.founder:
			var f := Button.new()
			f.text = "Let go"
			f.pressed.connect(func(): _flash(sim.fire(int(p.id))); refresh())
			row.add_child(f)
	var hb := Button.new()
	hb.text = "Hide candidates" if show_hiring else "Hire someone"
	hb.pressed.connect(func(): show_hiring = not show_hiring; refresh())
	left_box.add_child(hb)
	if show_hiring:
		_label(left_box, "New candidates each month. Hiring fee $%s." % sim.money(sim.hire_fee()))
		for c in s.candidates:
			var row := HBoxContainer.new()
			left_box.add_child(row)
			var l := Label.new()
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			l.text = "%s  D %d  T %d, $%s/mo" % [c.name, int(c.design), int(c.tech), sim.money(sim.price(c.salary))]
			row.add_child(l)
			var h := Button.new()
			h.text = "Hire"
			h.disabled = s.staff.size() >= sim.garage_capacity()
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


# ---------------------------------------------------------------- center panel

func _refresh_center() -> void:
	var s := sim.state
	var key := ""
	if s.game_over:
		key = "over"
	elif not last_review.is_empty():
		key = "review"
	elif s.project.is_empty():
		key = "plan"
	elif s.awaiting == "effort":
		key = "effort%d" % int(s.project.phase)
	elif s.awaiting == "release":
		key = "release"
	else:
		key = "working"
	if key != center_key:
		center_key = key
		center_refs = {}
		_clear(center_box)
		match key:
			"over": _build_game_over()
			"review": _build_review()
			"plan": _build_plan()
			"release": _build_release()
			"working": _build_working()
			_: _build_effort()
	if key == "working":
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
	_title(center_box, "Plan a new game")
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
	_label(center_box, "Time keeps running while you plan. Monthly costs: $%s living costs plus salaries." % sim.money(sim.price(float(sim.db.balance.living_cost_month))))


func _build_effort() -> void:
	var p: Dictionary = sim.state.project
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
	var p: Dictionary = sim.state.project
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
	var p: Dictionary = sim.state.project
	if p.stage == "polish":
		center_refs.stage.text = "Polishing: %d week%s left" % [int(p.polish_left), "" if int(p.polish_left) == 1 else "s"]
	else:
		center_refs.stage.text = "Phase %d of 3" % (int(p.phase) + 1)
	center_refs.bar.value = sim.project_progress()
	center_refs.points.text = "Design %d   Tech %d   Bugs %d" % [int(p.design), int(p.tech), int(round(float(p.bugs)))]


func _build_release() -> void:
	var p: Dictionary = sim.state.project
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
