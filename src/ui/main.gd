extends Control
## The game's screens, built in code over the 3D studio (UI direction A:
## corner menus). All rules live in Simulation; this script only shows state
## and sends choices. Colours, fonts and shared widgets come from UiTheme.

const Simulation = preload("res://src/sim/simulation.gd")
const StudioView = preload("res://src/view3d/studio_view.gd")
const UiTheme = preload("res://src/ui/ui_theme.gd")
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
## Corner menu: id, label, button colour.
const MENUS := [
	["build", "Build", Color("f0806a")], ["team", "Team", Color("3fa7a0")],
	["games", "Games", Color("9a7fd9")], ["research", "Research", Color("7fa6d9")],
	["media", "Media", Color("e07fb0")], ["money", "Money", Color("e0a21c")],
	["news", "Info", Color("8c9bb0")],
]
const FACE_COLORS := [Color("e8c27a"), Color("7fc8a9"), Color("b59ad9"), Color("7fa6d9"), Color("d99a7f")]
## Catalog swatch colours until items get proper thumbnails.
const TILE_COLORS := {"desk": "c9c3a8", "plant": "7fc8a9", "armchair": "6b5a4a", "shelves": "cfc6b6",
	"fridge": "e9e9e4", "whiteboard": "dfe6ee", "arcade": "5b4fa0", "poster": "1f3a5f", "awards": "6b4a30"}

var sim: Simulation
var speed := 0
var timer := 0.0

var top: Dictionary = {}
var speed_buttons: Array = []
var left_box: VBoxContainer
var center_box: VBoxContainer
var side_tab := ""             # which corner-menu card is open, or ""
var side_buttons: Dictionary = {}
var side_card: PanelContainer
var side_scroll: ScrollContainer
var menu_row: HBoxContainer
## The white bar the round menu buttons sit on.
var dock: PanelContainer
var menu_card: PanelContainer
var project_card: PanelContainer
var project_scroll: ScrollContainer
var status_card: PanelContainer
var toast_box: VBoxContainer
var tool_card: PanelContainer
var catalog_card: PanelContainer
var catalog_box: VBoxContainer
var catalog_tab := "furniture"
## The open corner menu (its bigger drop-up list of features), or "".
var hub_tab := ""
## Top left, under the studios: games on sale with their weekly sales bars.
var sales_card: PanelContainer
var sales_box: VBoxContainer
var hub_card: PanelContainer
var hub_box: VBoxContainer
## data/menus.json: what each corner menu holds, built or planned.
var menus_data := {}
const STATUS_TEXT := {"ready": "Ready", "planned": "Planned", "idea": "Idea"}
var center_key := ""
var center_refs: Dictionary = {}
var last_review: Dictionary = {}
var show_hiring := false

var view: StudioView
var view_box: SubViewportContainer
var studio_bar: HBoxContainer
var build_bar: HBoxContainer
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
## How big the game screen's cards and buttons are, from the Menu.
const UI_SCALES := [["small", "UI: small", 0.78], ["medium", "UI: medium", 0.9], ["large", "UI: large", 1.05]]
var ui_scale := "medium"
## Holds every card over the 3D view, scaled down as a whole.
var ui: Control


func _ready() -> void:
	theme = UiTheme.make()
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		quality = str(cfg.get_value("graphics", "quality", "high"))
		ui_scale = str(cfg.get_value("interface", "scale", "medium"))
	if RenderingServer.get_current_rendering_method() != "forward_plus" and quality != "low":
		quality = "low"
	show_start_screen()


# ---------------------------------------------------------------- start screen

func show_start_screen(message := "") -> void:
	_clear(self)
	sim = null
	speed = 0
	var bg := ColorRect.new()
	bg.color = Color("2f3a4f")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(cc)
	var card := _card(cc, 32, 24)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(420, 0)
	box.add_theme_constant_override("separation", 12)
	card.add_child(box)
	var title := Label.new()
	title.text = "Garage to Glory"
	title.add_theme_font_size_override("font_size", 40)
	title.add_theme_font_override("font", UiTheme.font("ExtraBold"))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var sub := _muted(box, "From a garage in 1972 to a media empire.")
	sub.add_theme_font_size_override("font_size", 15)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var name_edit := LineEdit.new()
	name_edit.placeholder_text = "Studio name"
	name_edit.text = "Garage Studio"
	box.add_child(name_edit)
	var start := Button.new()
	start.text = "Start in January 1972"
	UiTheme.primary(start)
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
		m.add_theme_color_override("font_color", UiTheme.CORAL)
		box.add_child(m)


# ---------------------------------------------------------------- game screen
#
# Layout (UI direction A, corner menus): the 3D studio fills the screen.
# Top left: studio switcher and the game menu. Top right: the card for the
# current game. Bottom left: round menu buttons that open a side card
# (team, games, research, money, news). Bottom right: money, date and speed,
# with the latest news above it. Build mode swaps the menus for a tool bar
# along the top and a catalog in the lower left, and pauses the game.

func show_game_screen() -> void:
	_clear(self)
	center_key = ""
	last_review = {}
	side_tab = ""
	var bg := ColorRect.new()
	bg.color = Color("2f3a4f")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	# The 3D view renders at the window's real pixel size. A stretched
	# container would render it at the 1280x720 base size and blow it up.
	view_box = SubViewportContainer.new()
	view_box.stretch = false
	add_child(view_box)
	ui = Control.new()
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(ui)
	var vp := SubViewport.new()
	vp.msaa_3d = Viewport.MSAA_4X if quality == "high" else Viewport.MSAA_2X
	vp.handle_input_locally = true
	view_box.add_child(vp)
	view = StudioView.new()
	view.db = sim.db
	var st := sim.studio()
	view.kind = st.kind
	vp.add_child(view)
	view.set_quality(quality)
	view.show_map(_map_entries(), str(st.id))
	view.floor_hovered.connect(_on_floor_hovered)
	view.floor_clicked.connect(_on_floor_clicked)
	view.studio_clicked.connect(_on_studio_clicked)

	# Top left: studios, office lease, game menu.
	studio_bar = HBoxContainer.new()
	studio_bar.position = Vector2(22, 20)
	studio_bar.add_theme_constant_override("separation", 8)
	ui.add_child(studio_bar)
	menu_card = _card(ui, 14)
	menu_card.position = Vector2(22, 74)
	menu_card.visible = false

	# Top right: the current game.
	project_card = _card(ui, 18)
	project_card.custom_minimum_size = Vector2(420, 0)
	project_card.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	project_card.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	project_card.position = Vector2(-22 - 380, 20)
	project_scroll = ScrollContainer.new()
	project_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	project_card.add_child(project_scroll)
	center_box = VBoxContainer.new()
	center_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	project_scroll.add_child(center_box)

	# Bottom left: round menu buttons, and the card they open.
	dock = PanelContainer.new()
	var dock_style := UiTheme.card(0, 26)
	dock_style.content_margin_left = 16
	dock_style.content_margin_right = 16
	dock_style.content_margin_top = 10
	dock_style.content_margin_bottom = 8
	dock.add_theme_stylebox_override("panel", dock_style)
	ui.add_child(dock)
	menu_row = HBoxContainer.new()
	menu_row.add_theme_constant_override("separation", 10)
	dock.add_child(menu_row)
	side_buttons = {}
	for m in MENUS:
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 3)
		menu_row.add_child(col)
		var b := UiTheme.round_button(m[0], m[2])
		b.tooltip_text = m[1]
		b.pressed.connect(_on_menu.bind(m[0]))
		col.add_child(b)
		var l := Label.new()
		l.text = m[1]
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.add_theme_font_size_override("font_size", 12)
		l.add_theme_font_override("font", UiTheme.font("SemiBold"))
		l.add_theme_color_override("font_color", UiTheme.MUTED)
		col.custom_minimum_size = Vector2(66, 0)
		b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		col.add_child(l)
		side_buttons[m[0]] = b
	side_card = _card(ui, 18)
	side_card.custom_minimum_size = Vector2(430, 0)
	side_card.position = Vector2(22, 74)
	side_card.visible = false
	side_scroll = ScrollContainer.new()
	side_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	side_card.add_child(side_scroll)
	left_box = VBoxContainer.new()
	left_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	side_scroll.add_child(left_box)

	sales_card = _card(ui, 14, 16)
	sales_card.custom_minimum_size = Vector2(360, 0)
	sales_card.position = Vector2(22, 78)
	sales_card.visible = false
	sales_box = VBoxContainer.new()
	sales_box.add_theme_constant_override("separation", 8)
	sales_card.add_child(sales_box)

	# The bigger menu each round button opens, just above the buttons.
	hub_card = _card(ui, 18)
	hub_card.custom_minimum_size = Vector2(640, 0)
	hub_card.visible = false
	hub_box = VBoxContainer.new()
	hub_box.add_theme_constant_override("separation", 10)
	hub_card.add_child(hub_box)

	# Bottom right: news, then money, date and speed.
	toast_box = VBoxContainer.new()
	toast_box.custom_minimum_size = Vector2(380, 0)
	toast_box.add_theme_constant_override("separation", 8)
	ui.add_child(toast_box)
	status_card = _card(ui, 16)
	status_card.custom_minimum_size = Vector2(380, 0)
	var srow := HBoxContainer.new()
	status_card.add_child(srow)
	var money_col := VBoxContainer.new()
	money_col.add_theme_constant_override("separation", 0)
	money_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	srow.add_child(money_col)
	top.cash = Label.new()
	top.cash.add_theme_font_size_override("font_size", 26)
	top.cash.add_theme_font_override("font", UiTheme.font("ExtraBold"))
	money_col.add_child(top.cash)
	var chips := HBoxContainer.new()
	chips.add_theme_constant_override("separation", 6)
	money_col.add_child(chips)
	top.fans = _chip(chips, "fans", UiTheme.CORAL, "Fans")
	top.rp = _chip(chips, "research", UiTheme.SKY, "Research points")
	var time_col := VBoxContainer.new()
	time_col.add_theme_constant_override("separation", 6)
	srow.add_child(time_col)
	var date_row := HBoxContainer.new()
	date_row.alignment = BoxContainer.ALIGNMENT_END
	date_row.add_theme_constant_override("separation", 6)
	time_col.add_child(date_row)
	var cal := TextureRect.new()
	cal.texture = UiTheme.glyph("calendar", UiTheme.MUTED)
	cal.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	date_row.add_child(cal)
	top.date = Label.new()
	top.date.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	top.date.add_theme_font_override("font", UiTheme.font("Bold"))
	date_row.add_child(top.date)
	var speeds := HBoxContainer.new()
	speeds.add_theme_constant_override("separation", 4)
	time_col.add_child(speeds)
	speed_buttons = []
	var glyphs := ["pause", "play1", "play2", "play3"]
	var tips := ["Pause", "Normal speed", "Fast", "Fastest"]
	for i in glyphs.size():
		var b := Button.new()
		b.icon = UiTheme.glyph(glyphs[i], Color.WHITE)
		for ic in ["icon_normal_color", "icon_hover_color", "icon_focus_color"]:
			b.add_theme_color_override(ic, UiTheme.INK)
		for ic in ["icon_pressed_color", "icon_hover_pressed_color"]:
			b.add_theme_color_override(ic, Color.WHITE)
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.focus_mode = Control.FOCUS_NONE
		b.tooltip_text = tips[i]
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(38, 34)
		for state in ["normal", "hover", "pressed", "hover_pressed"]:
			var c: Color = UiTheme.ACCENT if state.contains("pressed") else UiTheme.SOFT
			b.add_theme_stylebox_override(state, UiTheme.box(c, 17, Vector2(6, 4)))
		b.add_theme_font_size_override("font_size", 13)
		b.pressed.connect(set_speed.bind(i))
		speed_buttons.append(b)
		speeds.add_child(b)

	# Build mode: tools along the top, catalog in the lower left.
	tool_card = _card(ui, 10, 16)
	tool_card.set_anchors_preset(Control.PRESET_CENTER_TOP)
	tool_card.position.y = 16
	build_bar = HBoxContainer.new()
	build_bar.add_theme_constant_override("separation", 8)
	tool_card.add_child(build_bar)
	catalog_card = _card(ui, 16)
	catalog_card.custom_minimum_size = Vector2(760, 0)
	catalog_box = VBoxContainer.new()
	catalog_card.add_child(catalog_box)

	get_viewport().size_changed.connect(_place_cards)
	build_on = false
	set_speed(0)
	refresh()


## A floating cream card.
func _card(parent: Control, pad := 18, radius := 18) -> PanelContainer:
	var c := PanelContainer.new()
	c.add_theme_stylebox_override("panel", UiTheme.card(pad, radius))
	parent.add_child(c)
	return c


## A small rounded chip: a glyph and a number. Returns the number's label.
func _chip(parent: Control, glyph_name: String, color: Color, tip: String) -> Label:
	var c := PanelContainer.new()
	c.add_theme_stylebox_override("panel", UiTheme.box(UiTheme.SOFT, 999, Vector2(9, 3)))
	c.tooltip_text = tip
	parent.add_child(c)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 5)
	c.add_child(row)
	var t := TextureRect.new()
	t.texture = UiTheme.glyph(glyph_name, color, 0.8)
	t.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(t)
	var l := Label.new()
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_font_override("font", UiTheme.font("SemiBold"))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(l)
	return l


func _muted(parent: Control, text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", UiTheme.MUTED)
	l.add_theme_font_size_override("font_size", 13)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(l)
	return l


## Keeps the cards in their corners and short enough to fit the screen.
## The UI's scale: the player's size choice, made relative to a 1080p screen
## so the cards take the same share of any screen.
func _ui_factor() -> float:
	var base := 0.9
	for u in UI_SCALES:
		if u[0] == ui_scale:
			base = u[2]
	return clamp(base * size.y / 1080.0, 0.45, 2.0)


func set_ui_scale(id: String) -> void:
	ui_scale = id
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("interface", "scale", id)
	cfg.save(SETTINGS_PATH)
	_place_cards()


## Sizes the 3D viewport to the window in real pixels and scales its
## container back down to fit the stretched canvas.
func _fit_view() -> void:
	var canvas: Vector2 = size
	var px: Vector2 = Vector2(get_window().size)
	if canvas.x <= 0.0 or px.x <= 0.0:
		return
	var px_per_unit: float = px.x / canvas.x
	var vp := view_box.get_child(0) as SubViewport
	var want := Vector2i(round(canvas.x * px_per_unit), round(canvas.y * px_per_unit))
	if vp.size != want:
		vp.size = want
	view_box.position = Vector2.ZERO
	view_box.size = Vector2(want)
	view_box.scale = Vector2.ONE / px_per_unit


func _place_cards() -> void:
	if view_box == null or not is_instance_valid(status_card):
		return
	_fit_view()
	var k := _ui_factor()
	ui.scale = Vector2(k, k)
	ui.position = Vector2.ZERO
	ui.size = size / k
	var screen := ui.size
	status_card.reset_size()
	status_card.position = Vector2(screen.x - 22 - status_card.size.x, screen.y - 20 - status_card.size.y)
	toast_box.reset_size()
	toast_box.position = Vector2(screen.x - 22 - toast_box.size.x, status_card.position.y - 10 - toast_box.size.y)
	dock.reset_size()
	dock.position = Vector2(22, screen.y - 20 - dock.size.y)
	var limit_right: float = toast_box.position.y - 40
	project_scroll.custom_minimum_size = Vector2(0, min(center_box.get_combined_minimum_size().y, max(limit_right - 60, 160)))
	project_card.reset_size()
	project_card.position = Vector2(screen.x - 22 - project_card.size.x, 20)
	hub_card.reset_size()
	hub_card.position = Vector2(22, dock.position.y - 12 - hub_card.size.y)
	var side_limit: float = dock.position.y - 74 - 40
	side_scroll.custom_minimum_size = Vector2(0, min(left_box.get_combined_minimum_size().y, max(side_limit, 160)))
	side_card.reset_size()
	tool_card.reset_size()
	tool_card.position = Vector2((screen.x - tool_card.size.x) / 2.0, 16)
	catalog_card.reset_size()
	catalog_card.position = Vector2(18, screen.y - 16 - catalog_card.size.y)


## A round button: opens (or closes) its bigger menu of features.
func _on_menu(name: String) -> void:
	hub_tab = "" if hub_tab == name else name
	if hub_tab != "":
		side_tab = ""
	menu_card.visible = false
	refresh()


## Opens a side panel straight away (or build mode for "build").
func open_panel(name: String) -> void:
	hub_tab = ""
	if name == "build":
		_set_build(true)
		return
	side_tab = "" if side_tab == name else name
	menu_card.visible = false
	refresh()


## What a ready menu item does: panel:<name>, build:<catalog tab> or project.
func _open_item(open: String) -> void:
	hub_tab = ""
	if open.begins_with("panel:"):
		side_tab = open.substr(6)
	elif open.begins_with("build:"):
		catalog_tab = open.substr(6)
		if catalog_tab == "rooms" and sim.studio().kind != "office":
			_flash("Rooms need the office. Lease it first.")
			catalog_tab = "furniture"
		_set_build(true)
		return
	elif open == "floors":
		side_tab = ""
		var floors := sim.office_floors()
		if floors.is_empty():
			_flash("Office floors come with the office. Lease it first.")
		else:
			sim.set_active_studio(int(floors[-1].id))
			var why := sim.floor_blocker()
			_flash("Page Up and Page Down switch floors. " + ("Rent the next floor from the top bar." if why == "" else why))
	else:
		side_tab = ""
	refresh()


func _refresh_sales() -> void:
	var on_sale: Array = sim.state.games.filter(func(g): return int(g.week) > 0 and int(g.week) < g.weekly.size())
	sales_card.visible = not on_sale.is_empty() and not build_on and side_tab == "" and hub_tab == "" and not menu_card.visible
	_clear(sales_box)
	if not sales_card.visible:
		return
	var head := HBoxContainer.new()
	sales_box.add_child(head)
	head.add_child(UiTheme.field_label("On sale"))
	for gi in range(on_sale.size() - 1, max(on_sale.size() - 3, 0) - 1, -1):
		var g: Dictionary = on_sale[gi]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		sales_box.add_child(row)
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 0)
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(col)
		var t := Label.new()
		t.text = str(g.title)
		t.clip_text = true
		t.custom_minimum_size = Vector2(130, 0)
		t.add_theme_font_override("font", UiTheme.font("Bold"))
		t.add_theme_font_size_override("font_size", 14)
		col.add_child(t)
		var wk := int(g.week)
		_muted(col, "%s copies this week · score %.1f" % [sim.money(float(g.weekly[wk - 1])), float(g.score)])
		# Weekly sales so far, as small bars; the latest week stands out.
		var bars := HBoxContainer.new()
		bars.add_theme_constant_override("separation", 2)
		bars.alignment = BoxContainer.ALIGNMENT_END
		bars.custom_minimum_size = Vector2(110, 34)
		row.add_child(bars)
		var peak := 1.0
		for v in g.weekly:
			peak = max(peak, float(v))
		for k in range(max(wk - 14, 0), wk):
			var b := ColorRect.new()
			b.color = UiTheme.ACCENT if k == wk - 1 else Color(UiTheme.ACCENT, 0.4)
			b.custom_minimum_size = Vector2(6, max(2.0, 34.0 * float(g.weekly[k]) / peak))
			b.size_flags_vertical = Control.SIZE_SHRINK_END
			bars.add_child(b)


func _load_menus() -> void:
	if not menus_data.is_empty():
		return
	var f := FileAccess.open("res://data/menus.json", FileAccess.READ)
	if f == null:
		return
	var parsed = JSON.parse_string(f.get_as_text())
	if parsed is Dictionary:
		menus_data = parsed.get("menus", {})


func _refresh_hub() -> void:
	_clear(hub_box)
	hub_card.visible = hub_tab != "" and not build_on
	if hub_tab == "":
		return
	_load_menus()
	var items: Array = menus_data.get(hub_tab, [])
	var title := ""
	var color := UiTheme.ACCENT
	for m in MENUS:
		if m[0] == hub_tab:
			title = m[1]
			color = m[2]
	var counts := {"ready": 0, "planned": 0, "idea": 0}
	for it in items:
		counts[str(it.status)] = int(counts.get(str(it.status), 0)) + 1
	hub_box.add_child(UiTheme.header(title, hub_tab, color, func(): hub_tab = ""; refresh()))
	_muted(hub_box, "%d ready · %d planned · %d %s to decide" % [counts.ready, counts.planned, counts.idea, "idea" if counts.idea == 1 else "ideas"])
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	hub_box.add_child(grid)
	for it in items:
		grid.add_child(_hub_tile(it, color))


## One feature in a corner menu: name, a status tag and a line about it.
func _hub_tile(it: Dictionary, color: Color) -> Button:
	var status := str(it.status)
	var ready := status == "ready"
	var b := Button.new()
	b.custom_minimum_size = Vector2(296, 74)
	b.focus_mode = Control.FOCUS_NONE
	var bg := UiTheme.SOFT if ready else Color(UiTheme.SOFT, 0.45)
	var normal := UiTheme.box(bg, 14, Vector2(12, 10))
	if ready:
		normal.border_color = color
		normal.border_width_left = 4
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("disabled", normal)
	var hover := UiTheme.box(Color.WHITE, 14, Vector2(12, 10))
	hover.border_color = color
	hover.border_width_left = 4
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", hover)
	b.disabled = not ready
	b.tooltip_text = str(it.blurb)
	if ready:
		var open := str(it.get("open", ""))
		b.pressed.connect(_open_item.bind(open))
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 2)
	col.set_anchors_preset(Control.PRESET_FULL_RECT)
	col.offset_left = 14
	col.offset_right = -10
	col.offset_top = 8
	col.offset_bottom = -6
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(col)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(row)
	var nl := Label.new()
	nl.text = str(it.name)
	nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nl.add_theme_font_override("font", UiTheme.font("Bold"))
	nl.add_theme_font_size_override("font_size", 15)
	nl.clip_text = true
	nl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if not ready:
		nl.add_theme_color_override("font_color", UiTheme.MUTED)
	row.add_child(nl)
	var tag := Label.new()
	tag.text = STATUS_TEXT.get(status, status)
	tag.add_theme_font_size_override("font_size", 11)
	tag.add_theme_font_override("font", UiTheme.font("SemiBold"))
	var tag_bg: Color = {"ready": UiTheme.GOOD, "planned": UiTheme.SKY, "idea": UiTheme.LILAC}.get(status, UiTheme.MUTED)
	tag.add_theme_color_override("font_color", Color.WHITE)
	tag.add_theme_stylebox_override("normal", UiTheme.box(tag_bg, 999, Vector2(8, 2)))
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(tag)
	var blurb := Label.new()
	blurb.text = str(it.blurb)
	blurb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	blurb.add_theme_font_size_override("font_size", 13)
	blurb.add_theme_color_override("font_color", UiTheme.MUTED)
	blurb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(blurb)
	return b


func _set_build(on: bool) -> void:
	build_on = on
	hub_tab = ""
	_cancel_build()
	room_sel = -1
	side_tab = ""
	if on:
		set_speed(0)
	refresh()


func set_speed(i: int) -> void:
	if sim == null:
		return
	if i > 0 and (sim.any_awaiting() or sim.state.game_over or not last_review.is_empty() or build_on):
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
	top.cash.text = "$%s" % sim.money(s.cash)
	top.cash.add_theme_color_override("font_color", UiTheme.BAD if float(s.cash) < 0.0 else UiTheme.INK)
	top.fans.text = sim.money(s.fans)
	top.rp.text = str(int(s.rp))
	top.date.text = sim.date_text()
	for k in side_buttons:
		side_buttons[k].set_pressed_no_signal(k == hub_tab or k == side_tab or (k == "build" and build_on))
	dock.visible = not build_on
	studio_bar.visible = not build_on
	status_card.visible = not build_on
	toast_box.visible = not build_on
	project_card.visible = not build_on
	side_card.visible = side_tab != "" and not build_on
	tool_card.visible = build_on
	catalog_card.visible = build_on
	_refresh_studio_bar()
	_refresh_build_bar()
	_refresh_view()
	_refresh_side()
	_refresh_hub()
	_refresh_sales()
	_refresh_toasts()
	_refresh_center()
	_place_cards.call_deferred()


func _refresh_side() -> void:
	_clear(left_box)
	match side_tab:
		"team":
			_fill_team()
		"games":
			_fill_games()
		"research":
			_fill_research()
		"money":
			_fill_money()
		"news":
			_fill_news()


func _side_title(text: String) -> void:
	left_box.add_child(UiTheme.header(text, side_tab, _menu_color(side_tab), func(): side_tab = ""; refresh()))


func _menu_color(id: String) -> Color:
	for m in MENUS:
		if m[0] == id:
			return m[2]
	return UiTheme.ACCENT


## The current-game card's header, with the Games badge.
func _center_title(text: String) -> void:
	center_box.add_child(UiTheme.header(text, "games", _menu_color("games")))


func _sep(parent: Control) -> void:
	var line := ColorRect.new()
	line.color = UiTheme.LINE
	line.custom_minimum_size = Vector2(0, 1)
	parent.add_child(line)


func _fill_team() -> void:
	var s := sim.state
	var st := sim.studio()
	_side_title("Team")
	_muted(left_box, "%s · %d of %d desks used" % [st.name, sim.staff_in().size(), sim.capacity()])
	var staff_list := sim.staff_in()
	for pi in staff_list.size():
		var p: Dictionary = staff_list[pi]
		_sep(left_box)
		var name_row := HBoxContainer.new()
		left_box.add_child(name_row)
		var face := Panel.new()
		face.custom_minimum_size = Vector2(36, 36)
		face.add_theme_stylebox_override("panel", UiTheme.box(FACE_COLORS[pi % FACE_COLORS.size()], 18))
		name_row.add_child(face)
		var who := VBoxContainer.new()
		who.add_theme_constant_override("separation", 0)
		who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_row.add_child(who)
		var l := Label.new()
		l.text = p.name
		l.add_theme_font_override("font", UiTheme.font("Bold"))
		who.add_child(l)
		var pay := "" if p.founder else " · $%s/mo" % sim.money(sim.price(p.salary))
		_muted(who, "Design %d · Tech %d%s" % [int(p.design), int(p.tech), pay])
		var in_room := sim.room_of(p)
		if not in_room.is_empty():
			var rt: Dictionary = sim.db.room_type(in_room.type)
			var chip := Label.new()
			chip.text = rt.name
			chip.add_theme_font_size_override("font_size", 12)
			chip.add_theme_font_override("font", UiTheme.font("Bold"))
			chip.add_theme_stylebox_override("normal", UiTheme.box(Color(str(rt.color)).lightened(0.45), 8, Vector2(8, 3)))
			name_row.add_child(chip)
		var job_row := HBoxContainer.new()
		left_box.add_child(job_row)
		var job := OptionButton.new()
		job.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		job.clip_text = true
		for j in Simulation.JOBS.size():
			job.add_item(Simulation.JOB_NAMES[Simulation.JOBS[j]], j)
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
			seat.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			seat.clip_text = true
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
		var act_row := HBoxContainer.new()
		left_box.add_child(act_row)
		for other in s.studios:
			if int(other.id) == int(st.id):
				continue
			var mv := Button.new()
			mv.text = "To %s" % other.name.to_lower()
			mv.disabled = sim.free_seats(int(other.id)) <= 0
			mv.pressed.connect(func(): _flash(sim.move_staff(int(p.id), int(other.id))); refresh())
			act_row.add_child(mv)
		if not p.founder:
			var f := Button.new()
			f.text = "Let go"
			f.pressed.connect(func(): _flash(sim.fire(int(p.id))); refresh())
			act_row.add_child(f)
	_sep(left_box)
	var hb := Button.new()
	hb.text = "Hide candidates" if show_hiring else "Hire someone"
	if not show_hiring:
		UiTheme.primary(hb)
	hb.pressed.connect(func(): show_hiring = not show_hiring; refresh())
	left_box.add_child(hb)
	if show_hiring:
		_muted(left_box, "New candidates each month. Hiring fee $%s. They join the %s." % [sim.money(sim.hire_fee()), st.name.to_lower()])
		for c in s.candidates:
			var row := HBoxContainer.new()
			left_box.add_child(row)
			var l := Label.new()
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			l.text = "%s · D %d · T %d · $%s/mo" % [c.name, int(c.design), int(c.tech), sim.money(sim.price(c.salary))]
			row.add_child(l)
			var h := Button.new()
			h.text = "Hire"
			h.disabled = sim.free_seats() <= 0
			h.pressed.connect(func():
				var err := sim.hire(int(c.id))
				_flash(err if err != "" else "Hired %s." % c.name)
				refresh())
			row.add_child(h)


func _fill_research() -> void:
	var s := sim.state
	_side_title("Research")
	_muted(left_box, "%d research points. Research staff and released games earn more." % int(s.rp))
	for r in sim.db.research:
		_sep(left_box)
		var row := HBoxContainer.new()
		left_box.add_child(row)
		var l := Label.new()
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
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


func _fill_games() -> void:
	var s := sim.state
	_side_title("Released games")
	if s.games.is_empty():
		_muted(left_box, "Nothing released yet.")
	for i in range(s.games.size() - 1, -1, -1):
		var g: Dictionary = s.games[i]
		_sep(left_box)
		var row := HBoxContainer.new()
		left_box.add_child(row)
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 0)
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(col)
		var t := Label.new()
		t.text = "%s (%s)" % [g.title, g.year]
		t.add_theme_font_override("font", UiTheme.font("Bold"))
		col.add_child(t)
		var on_sale := "on sale" if int(g.week) < g.weekly.size() else "off shelves"
		_muted(col, "%s copies · $%s · %s" % [sim.money(g.units), sim.money(g.revenue), on_sale])
		var sc := Label.new()
		sc.text = "%.1f" % float(g.score)
		sc.add_theme_font_size_override("font_size", 20)
		sc.add_theme_font_override("font", UiTheme.font("ExtraBold"))
		sc.add_theme_color_override("font_color", UiTheme.GOOD if float(g.score) >= 7.0 else (UiTheme.BAD if float(g.score) < 5.0 else UiTheme.INK))
		row.add_child(sc)
	if not s.awards.is_empty():
		_sep(left_box)
		_label(left_box, "Awards", true)
		for a in s.awards:
			_muted(left_box, "%s (%d)" % [a.name, int(a.year)])


func _fill_money() -> void:
	var s := sim.state
	_side_title("Money")
	var salaries := 0.0
	for p in s.staff:
		if not p.founder:
			salaries += sim.price(float(p.salary))
	var rent := 0.0
	for st in s.studios:
		rent += sim.price(float(sim.db.rooms[st.kind].rent_month))
	var living := sim.price(float(sim.db.balance.living_cost_month))
	var rows := [["Cash", float(s.cash)], ["Salaries a month", -salaries], ["Rent a month", -rent], ["Living costs a month", -living]]
	for r in rows:
		var row := HBoxContainer.new()
		left_box.add_child(row)
		var l := Label.new()
		l.text = r[0]
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(l)
		var v := Label.new()
		v.text = "%s$%s" % ["-" if r[1] < 0.0 else "", sim.money(abs(r[1]))]
		v.add_theme_font_override("font", UiTheme.font("Bold"))
		row.add_child(v)
	_sep(left_box)
	var total := salaries + rent + living
	var l2 := _label(left_box, "About $%s goes out each month, before any game sales." % sim.money(total))
	if float(s.cash) < total * 2.0:
		l2.add_theme_color_override("font_color", UiTheme.BAD)


func _fill_news() -> void:
	_side_title("News")
	var log_list: Array = sim.state.log
	for i in range(log_list.size() - 1, max(log_list.size() - 30, 0) - 1, -1):
		var row := HBoxContainer.new()
		left_box.add_child(row)
		var d := Label.new()
		d.text = log_list[i].date
		d.custom_minimum_size = Vector2(96, 0)
		d.add_theme_color_override("font_color", UiTheme.MUTED)
		d.add_theme_font_size_override("font_size", 13)
		row.add_child(d)
		var l := Label.new()
		l.text = log_list[i].text
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.add_theme_font_size_override("font_size", 14)
		row.add_child(l)


## The latest two news lines, as small cards above the money card.
func _refresh_toasts() -> void:
	_clear(toast_box)
	var log_list: Array = sim.state.log
	for i in range(log_list.size() - 1, max(log_list.size() - 2, 0) - 1, -1):
		var text: String = log_list[i].text
		var c := _card(toast_box, 12, 14)
		var row := HBoxContainer.new()
		c.add_child(row)
		var dot := Panel.new()
		dot.custom_minimum_size = Vector2(12, 12)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var col := UiTheme.SKY
		if text.begins_with("Award"):
			col = UiTheme.GOLD
		elif text.contains("joins") or text.contains("Hired"):
			col = UiTheme.ACCENT
		elif text.contains("bankrupt") or text.contains("can't") or text.contains("No "):
			col = UiTheme.CORAL
		dot.add_theme_stylebox_override("panel", UiTheme.box(col, 6, Vector2.ZERO))
		row.add_child(dot)
		var l := Label.new()
		l.text = text
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.add_theme_font_size_override("font_size", 14)
		row.add_child(l)


# ---------------------------------------------------------------- studios and 3D view

func _refresh_studio_bar() -> void:
	_clear(studio_bar)
	for st in sim.state.studios:
		var b := UiTheme.pill(Button.new())
		var p: Dictionary = st.project
		var doing: String = "" if p.is_empty() else (" · needs you" if st.awaiting != "" else "")
		b.text = "%s · %d%s" % [st.name, sim.staff_in(int(st.id)).size(), doing]
		b.tooltip_text = "%d of %d desks. %s" % [sim.staff_in(int(st.id)).size(), sim.capacity(int(st.id)), "Idle" if p.is_empty() else "Working on " + str(p.title)]
		b.toggle_mode = true
		b.button_pressed = int(st.id) == int(sim.state.active_studio)
		b.pressed.connect(func():
			sim.set_active_studio(int(st.id))
			_cancel_build()
			room_sel = -1
			refresh())
		studio_bar.add_child(b)
	if not sim.has_office() and not build_on:
		var o := UiTheme.pill(Button.new())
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
	if sim.has_office() and sim.next_floor() > 0 and not build_on:
		var fl := UiTheme.pill(Button.new())
		fl.text = "Rent floor %d ($%s)" % [sim.next_floor(), sim.money(sim.floor_lease_fee())]
		var why_floor := sim.floor_blocker()
		fl.disabled = why_floor != ""
		fl.tooltip_text = why_floor if why_floor != "" else "Same size as the floor below. Rent $%s a month. It runs as its own team." % sim.money(sim.price(float(sim.db.rooms.office.rent_month)))
		fl.pressed.connect(func():
			var err := sim.rent_floor()
			if err == "":
				sim.set_active_studio(int(sim.state.studios[-1].id))
			_flash(err)
			refresh())
		studio_bar.add_child(fl)
	var m := UiTheme.pill(Button.new())
	m.text = "Menu"
	m.toggle_mode = true
	m.button_pressed = menu_card.visible
	m.pressed.connect(func():
		menu_card.visible = not menu_card.visible
		_fill_menu()
		refresh())
	studio_bar.add_child(m)


## The game menu: save, graphics, back to the title screen.
func _fill_menu() -> void:
	_clear(menu_card)
	var box := VBoxContainer.new()
	menu_card.add_child(box)
	var save_btn := Button.new()
	save_btn.text = "Save"
	save_btn.pressed.connect(func():
		var err := sim.save_to(SAVE_PATH)
		_flash("Game saved." if err == "" else err))
	box.add_child(save_btn)
	var gfx := OptionButton.new()
	for i in QUALITY_NAMES.size():
		gfx.add_item(QUALITY_NAMES[i], i)
	gfx.selected = QUALITY.find(quality)
	gfx.item_selected.connect(func(i): set_quality(QUALITY[i]))
	box.add_child(gfx)
	var uis := OptionButton.new()
	for i in UI_SCALES.size():
		uis.add_item(UI_SCALES[i][1], i)
		if UI_SCALES[i][0] == ui_scale:
			uis.selected = i
	uis.item_selected.connect(func(i): set_ui_scale(UI_SCALES[i][0]))
	box.add_child(uis)
	var quit_btn := Button.new()
	quit_btn.text = "Quit to title"
	quit_btn.pressed.connect(func(): show_start_screen())
	box.add_child(quit_btn)


func _tool(text: String, on := false) -> Button:
	var b := Button.new()
	b.text = text
	b.toggle_mode = true
	b.button_pressed = on
	build_bar.add_child(b)
	return b


func _refresh_build_bar() -> void:
	_clear(build_bar)
	_clear(catalog_box)
	build_msg = null
	if not build_on:
		return
	var st := sim.studio()
	# Tool bar.
	var turn := _tool("Turn (R)")
	turn.toggle_mode = false
	turn.disabled = build_item == ""
	turn.pressed.connect(_turn)
	var sell := _tool("Sell")
	sell.toggle_mode = false
	sell.disabled = build_index < 0
	sell.pressed.connect(func():
		var err := sim.sell_furniture(int(sim.state.active_studio), build_index)
		_build_note(err if err != "" else "Sold.")
		if err == "":
			_cancel_build()
		refresh())
	var cancel := _tool("Cancel (Esc)")
	cancel.toggle_mode = false
	cancel.pressed.connect(func(): _cancel_build(); refresh())
	var room := sim.studio_room(int(st.id), room_sel)
	if not room.is_empty():
		var div := VSeparator.new()
		build_bar.add_child(div)
		var kind := OptionButton.new()
		for i in sim.db.room_types.size():
			kind.add_item(sim.db.room_types[i].name, i)
			if sim.db.room_types[i].id == room.type:
				kind.selected = i
		kind.tooltip_text = "Change what this room is for."
		kind.item_selected.connect(func(i): _flash(sim.set_room_type(int(st.id), int(room.id), sim.db.room_types[i].id)); refresh())
		build_bar.add_child(kind)
		var walls := _tool("")
		walls.toggle_mode = false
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
		var del := _tool("Delete room")
		del.toggle_mode = false
		del.pressed.connect(func():
			var err := sim.delete_room(int(st.id), int(room.id))
			if err == "":
				room_sel = -1
			_build_note(err if err != "" else "Room removed. Its desks are open floor again.")
			refresh())
	build_bar.add_child(VSeparator.new())
	var cash := Label.new()
	cash.text = "$%s" % sim.money(sim.state.cash)
	cash.add_theme_font_override("font", UiTheme.font("ExtraBold"))
	cash.add_theme_font_size_override("font_size", 18)
	cash.tooltip_text = "The game is paused while you build."
	build_bar.add_child(cash)
	var done := UiTheme.primary(_tool("Done building"))
	done.toggle_mode = false
	done.pressed.connect(func(): _set_build(false))

	# Catalog: tabs, then tiles.
	var tabs := HBoxContainer.new()
	catalog_box.add_child(tabs)
	var tab_list := [["furniture", "Furniture"], ["decor", "Decor"]]
	if st.kind == "office":
		tab_list.append(["rooms", "Rooms"])
	if catalog_tab == "rooms" and st.kind != "office":
		catalog_tab = "furniture"
	for t in tab_list:
		var b := Button.new()
		b.text = t[1]
		b.toggle_mode = true
		b.button_pressed = catalog_tab == t[0]
		b.pressed.connect(func(): catalog_tab = t[0]; refresh())
		tabs.add_child(b)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tabs.add_child(spacer)
	build_msg = Label.new()
	build_msg.custom_minimum_size = Vector2(360, 0)
	build_msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	build_msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	build_msg.add_theme_color_override("font_color", UiTheme.MUTED)
	build_msg.add_theme_font_size_override("font_size", 13)
	tabs.add_child(build_msg)
	var tiles := HFlowContainer.new()
	tiles.add_theme_constant_override("h_separation", 10)
	tiles.add_theme_constant_override("v_separation", 10)
	catalog_box.add_child(tiles)
	if catalog_tab == "rooms":
		build_msg.text = "Pick a room type, then click two corners on the floor. Desks inside do that room's job."
		for t in sim.db.room_types:
			var b := _tile(tiles, t.name, Simulation.JOB_NAMES[str(t.job)], Color(str(t.color)), room_tool == t.id)
			b.tooltip_text = "Mark a %s area: click one corner, then the other. Desks inside work on %s." % [t.name.to_lower(), Simulation.JOB_NAMES[str(t.job)].to_lower()]
			b.pressed.connect(func():
				_cancel_build()
				room_tool = t.id
				refresh()
				_build_note("Click one corner of the %s room, then the opposite corner." % t.name.to_lower()))
		return
	build_msg.text = "Pick an item, or click furniture in the room to move it. Computers come with each desk and upgrade by themselves."
	if st.kind == "office" and catalog_tab == "decor":
		build_msg.text = "Posters and the awards wall hang on walls: the office's own, or a room's once it has walls."
	for f in sim.db.furniture:
		var is_decor: bool = f.get("wall", false) or f.id in ["plant"]
		if (catalog_tab == "decor") != is_decor:
			continue
		var price := sim.furniture_price(f.id)
		var b := _tile(tiles, f.name, "$%s" % sim.money(price), Color(str(TILE_COLORS.get(f.id, "c9c3a8"))), build_item == f.id and build_index < 0)
		b.disabled = float(sim.state.cash) < price
		b.pressed.connect(func():
			_cancel_build()
			build_item = f.id
			refresh())


## A catalog tile: a colour swatch, a name and a price line.
func _tile(parent: Control, name: String, sub: String, swatch: Color, on: bool) -> Button:
	var b := Button.new()
	b.text = "%s\n%s" % [name, sub]
	b.toggle_mode = true
	b.button_pressed = on
	b.custom_minimum_size = Vector2(108, 112)
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.add_theme_font_size_override("font_size", 13)
	var img := Image.create(56, 40, false, Image.FORMAT_RGBA8)
	img.fill(swatch)
	b.icon = ImageTexture.create_from_image(img)
	var normal := UiTheme.box(Color.WHITE, 14, Vector2(8, 10))
	normal.border_color = UiTheme.SOFT
	normal.set_border_width_all(2)
	var sel := UiTheme.box(Color("e5f4f2"), 14, Vector2(8, 10))
	sel.border_color = UiTheme.ACCENT
	sel.set_border_width_all(2)
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", sel)
	b.add_theme_stylebox_override("pressed", sel)
	b.add_theme_stylebox_override("hover_pressed", sel)
	b.add_theme_color_override("font_pressed_color", UiTheme.INK)
	b.add_theme_color_override("font_hover_pressed_color", UiTheme.INK)
	parent.add_child(b)
	return b


## The uids of the desks people sit at in the active studio.
func _occupied() -> Array:
	var out := []
	for p in sim.staff_in():
		out.append(int(p.get("desk", -1)))
	return out



## Every studio the player has, for the map.
func _map_entries() -> Array:
	var out := []
	for st in sim.state.studios:
		var who := []
		for p in sim.staff_in(int(st.id)):
			who.append(int(p.get("desk", -1)))
		out.append({"key": str(st.id), "kind": st.kind, "floor": int(st.get("floor", 0)), "layout": st.layout, "who": who, "computer": sim.state.computer,
			"rooms": st.rooms, "awards": sim.state.awards})
	return out


## Clicking another building on the map switches to it (not while building).
func _on_studio_clicked(studio_key: String) -> void:
	if build_on:
		return
	for st in sim.state.studios:
		if str(st.id) == studio_key:
			sim.set_active_studio(int(st.id))
			room_sel = -1
			refresh()
			return


func _refresh_view() -> void:
	var st := sim.studio()
	view.show_map(_map_entries(), str(st.id))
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
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	if not build_on and event.keycode in [KEY_PAGEUP, KEY_PAGEDOWN]:
		change_floor(1 if event.keycode == KEY_PAGEUP else -1)
		return
	if not build_on:
		return
	if event.keycode == KEY_R:
		_turn()
	elif event.keycode == KEY_ESCAPE:
		_cancel_build()
		refresh()


## Page Up / Page Down: the office floor above or below, as in a dollhouse.
## From the garage, Page Up goes to the office's ground floor.
func change_floor(step: int) -> void:
	var floors := sim.office_floors()
	if floors.is_empty() or build_on:
		return
	var cur := sim.studio()
	var at := -1
	for i in floors.size():
		if int(floors[i].id) == int(cur.id):
			at = i
	var to: int = (0 if step > 0 else -1) if at < 0 else clampi(at + step, 0, floors.size() - 1)
	if to < 0 or to == at:
		return
	sim.set_active_studio(int(floors[to].id))
	room_sel = -1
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
		(view_box.get_child(0) as SubViewport).msaa_3d = Viewport.MSAA_4X if level == "high" else Viewport.MSAA_2X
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
			_center_title("Nobody works in the %s" % sim.studio().name.to_lower())
			_label(center_box, "Hire someone here, or move people in from your other studio. Both are in the Team menu.")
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
	_center_title("Game over")
	_label(center_box, sim.state.game_over_reason)
	_label(center_box, "Games released: %d" % sim.state.games.size())
	var b := Button.new()
	b.text = "Back to menu"
	b.pressed.connect(func(): show_start_screen())
	center_box.add_child(b)


func _build_plan() -> void:
	_center_title("Plan a new game")
	center_box.add_child(UiTheme.field_label("Title"))
	var title := LineEdit.new()
	title.placeholder_text = "Optional: we'll name it for you"
	center_box.add_child(title)
	var pair := HBoxContainer.new()
	pair.add_theme_constant_override("separation", 12)
	center_box.add_child(pair)
	var topic := _option_row("Topic", sim.available_topics().map(func(id): return [id, sim.db.topic(id).name]), pair)
	var genre := _option_row("Genre", sim.available_genres().map(func(id): return [id, sim.db.genre(id).name]), pair)
	var pair2 := HBoxContainer.new()
	pair2.add_theme_constant_override("separation", 12)
	center_box.add_child(pair2)
	var plat := _option_row("Platform", sim.available_platforms().map(func(id):
		var p := sim.db.platform(id)
		return [id, "%s  (%s players)" % [p.name, sim.money(sim.platform_audience(id))]]), pair2)
	plat.get_parent().size_flags_stretch_ratio = 2.2
	var size := _option_row("Size", sim.available_sizes().map(func(id): return [id, sim.db.balance.sizes[id].name]), pair2)
	size.custom_minimum_size = Vector2(90, 0)
	# Match and fee, as a soft strip of stars and a price.
	var strip := PanelContainer.new()
	strip.add_theme_stylebox_override("panel", UiTheme.box(UiTheme.SOFT, 12, Vector2(12, 10)))
	center_box.add_child(strip)
	var srow := HBoxContainer.new()
	strip.add_child(srow)
	var mcol := VBoxContainer.new()
	mcol.add_theme_constant_override("separation", 3)
	mcol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	srow.add_child(mcol)
	mcol.add_child(UiTheme.field_label("Topic and genre match"))
	var star_slot := HBoxContainer.new()
	mcol.add_child(star_slot)
	var fcol := VBoxContainer.new()
	fcol.add_theme_constant_override("separation", 3)
	srow.add_child(fcol)
	fcol.add_child(UiTheme.field_label("Licence fee"))
	var fee_l := Label.new()
	fee_l.add_theme_font_override("font", UiTheme.font("Bold"))
	fee_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	fcol.add_child(fee_l)
	var update_hint := func(_i):
		var combo := "%s/%s" % [_opt(topic), _opt(genre)]
		var known: Dictionary = sim.state.known
		_clear(star_slot)
		if known.has(combo):
			var m := int(known[combo])
			star_slot.add_child(UiTheme.stars({1: 1, 2: 3, 3: 5}.get(m, 0)))
			var w := Label.new()
			w.text = MATCH_WORDS[m]
			w.add_theme_font_size_override("font_size", 13)
			star_slot.add_child(w)
		else:
			star_slot.add_child(UiTheme.stars(0))
			var w := Label.new()
			w.text = "Unknown: try it and find out"
			w.add_theme_font_size_override("font_size", 13)
			w.add_theme_color_override("font_color", UiTheme.MUTED)
			star_slot.add_child(w)
		fee_l.text = "$%s" % sim.money(sim.price(float(sim.db.platform(_opt(plat)).license_fee)))
	for o in [topic, genre, plat]:
		o.item_selected.connect(update_hint)
	update_hint.call(0)
	var err_label := _label(center_box, "")
	err_label.add_theme_color_override("font_color", UiTheme.BAD)
	err_label.visible = false
	var start := Button.new()
	start.text = "Start development"
	UiTheme.primary(start)
	start.pressed.connect(func():
		var err := sim.start_project(title.text, _opt(topic), _opt(genre), _opt(plat), _opt(size))
		if err != "":
			err_label.text = err
			err_label.visible = true
		refresh())
	center_box.add_child(start)
	_muted(center_box, "Time keeps running while you plan. Monthly costs: $%s living costs plus salaries and rent." % sim.money(sim.price(float(sim.db.balance.living_cost_month))))


func _build_effort() -> void:
	var p: Dictionary = sim.project()
	var phase: int = int(p.phase)
	_center_title("%s: phase %d of 3" % [p.title, phase + 1])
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
	UiTheme.primary(go)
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
	_center_title(p.title)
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
	_center_title("%s is finished" % p.title)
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
	UiTheme.primary(rel)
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
	_center_title("Reviews for %s" % g.title)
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
			l.add_theme_color_override("font_color", UiTheme.GOOD)
		elif v < -0.05:
			l.add_theme_color_override("font_color", UiTheme.BAD)
	_label(center_box, "+%d research points" % int(round(float(last_review.rp_gain))))
	var b := Button.new()
	b.text = "Continue"
	UiTheme.primary(b)
	b.pressed.connect(func(): last_review = {}; refresh())
	center_box.add_child(b)


# ---------------------------------------------------------------- small helpers

## A field: a small caps label with a dropdown under it.
func _option_row(label_text: String, items: Array, parent: Control = null) -> OptionButton:
	var row := VBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	(parent if parent != null else center_box).add_child(row)
	row.add_child(UiTheme.field_label(label_text))
	var o := OptionButton.new()
	o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	o.clip_text = true
	o.custom_minimum_size = Vector2(160, 0)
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
	if text == "" or sim == null:
		return
	sim.state.log.append({"date": sim.date_text(), "text": text})
	refresh()


func _clear(node: Node, keep := 0) -> void:
	var kids := node.get_children()
	for i in range(keep, kids.size()):
		node.remove_child(kids[i])
		kids[i].queue_free()
