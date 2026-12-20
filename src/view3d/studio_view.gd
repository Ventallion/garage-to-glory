extends Node3D
## 3D view of a studio: the 1972 garage or the office. The room shell is built
## here; the furniture comes from the simulation's layout data, so the player
## can buy, place, move and turn it in build mode. Desks carry the computer of
## the current era. Models are CC0 from Poly Haven (assets/polyhaven/README.md)
## and the people are CC0 low-poly placeholders by Quaternius
## (assets/quaternius/README.md). Fridge, whiteboard, arcade cabinet,
## computers, window and posters are built in code.
##
## Camera: orthographic at the isometric angle. Q/E or right-drag rotates,
## the mouse wheel zooms. Build mode: the view reports floor points under
## the mouse (floor_hovered, floor_clicked) and draws a placement ghost.

signal floor_hovered(pos: Vector3)
signal floor_clicked(pos: Vector3, button: int)

const ContentDB = preload("res://src/sim/content_db.gd")
const Town = preload("res://src/view3d/town.gd")
## Poly Haven files come in two sizes: 2k on the High setting, 1k otherwise.
const MODELS := "res://assets/polyhaven/models/%s/%s_%s.gltf"
const TEXTURES := "res://assets/polyhaven/textures/%s/%s_%s_%s.jpg"
## Each model's size in metres as Poly Haven lists it (width, height, depth).
## Models are scaled to match, because a few files are not modelled in metres.
const SIZES := {
	"steel_frame_shelves_01": Vector3(1.097, 2.141, 0.502),
}

## Heights of the boards of the steel shelves, measured from the model.
const SHELF_LEVELS := [0.12, 0.625, 1.13, 1.64]
## Where the camera looks and how far it starts zoomed out, per room.
const CAMERA := {"garage": [Vector3(-0.3, 0.6, 0.2), 8.6], "office": [Vector3(0.0, 0.6, 0.0), 13.5]}
## Screen colour of each computer era.
const SCREEN_COLORS := {
	"Terminal on a TV set": Color("4dff8f"), "Home micro": Color("7ad0ff"), "Beige PC": Color("ffb347"),
	"Tower PC with colour CRT": Color("8fb8ff"), "Flat-screen PC": Color("cfe6ff"), "Dual-monitor workstation": Color("d7ecff"),
}
## Look of the room. "clean": photo textures are replaced by soft, hand-picked
## colours with only a hint of surface relief, so the room matches the cute
## low-poly people. "photo": the Poly Haven textures as scanned.
const STYLE := "clean"
## Small props keep their textures in the clean style: their detail (dials,
## labels, screens) is what makes them readable.
const KEEP_TEXTURE := ["Television_01", "retro_multimeter", "bench_vice_01", "spray_paint_bottles",
	"stationery_supplies", "office_notepads", "wall_clock", "dartboard", "cardboard_box_01"]
## Clean-style colours for whole props; others take their texture's average
## colour, lifted and softened.
const PROP_COLORS := {
	"metal_office_desk": Color("b9cfc3"),
	"tool_cart": Color("7fb3a3"),
	"old_tyre": Color("3b3a3d"),
	"steel_frame_shelves_01": Color("d6c3a2"),
}
const PEOPLE := "res://assets/quaternius/people/%s.fbx"
const PEOPLE_MODELS := ["Smooth_Male_Casual", "Smooth_Female_Casual", "Smooth_Male_Shirt"]
## The pack is modelled about 3x human size; this brings people to about 1.75 m.
const PEOPLE_SCALE := 0.34

var cam_pivot: Node3D
var camera: Camera3D
var target_yaw := 45.0
var yaw := 45.0
var zoom := 9.5
var working := true
var people: Array = []
var screens: Array = []
var kind := ""
var layout: Array = []
var staff_count := 1
var computer := "Terminal on a TV set"
var db: ContentDB
var _root: Node3D
var _ghost: Node3D
var _select_box: MeshInstance3D
var _last_hover := Vector3.INF
var _ghost_mode := false
var rooms: Array = []
var awards: Array = []
var occupied: Variant = 1
var desk_uids: Array = []
var _overlay_root: Node3D
## The closed outer walls of an office floor, shown when the player looks at
## a floor above it.
var _shell: Node3D
var _signs: Array = []  # room name signs, hidden while the overlay shows names
var overlay_on := false
var _env: Environment
## "high" uses every lighting effect the renderer has; "medium" turns off
## bounced light and reflections; "low" is also what the OpenGL renderer gets.
var quality := "high"
var t := 0.0
var _dragging := false
var _panning := false

var _mats := {}
var _meshes := {}
var _noise_cache := {}


func _ready() -> void:
	# More shadow samples: the default soft filter shows grain on some drivers.
	RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_HIGH)
	RenderingServer.positional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_HIGH)
	_build_environment()
	_build_camera()
	if kind == "":
		db = ContentDB.new()
		db.load_dir("res://data")
		show_studio("garage", db.rooms.garage.start_layout, 1, computer)


# ---------------------------------------------------------------- public

## The studio map: every building sits on its own lot along one street, and
## the camera pans across. Lot centres, in metres.
const LOTS := {"garage": Vector3(-11.0, 0, 0), "office": Vector3(8.0, 0, 0)}
## Empty lots further along, for studios that come later (manga, anime, film).
const EMPTY_LOTS := [Vector3(27.0, 0, 0), Vector3(44.0, 0, 0)]
## How far the camera may pan, in x.
const MAP_X := Vector2(-18.0, 50.0)

## Office floors stack on the office lot, this far apart.
const FLOOR_H := 3.3

signal studio_clicked(key: String)

## The studio on screen, by its key: the studio id from the game, or its kind
## in the demo. `kind` is the type of room it is.
var key := ""
## Built studios by key: their root node and the arrays that belong to it.
var _studios: Dictionary = {}
var _ground: Node3D
var _cam_target := Vector3.INF
var _focused_once := false


## Builds the whole map. `entries` holds one Dictionary per studio the player
## has: {key, kind, floor, layout, who, computer, rooms, awards}; key
## defaults to the kind. Studios whose data did not change are kept; `active`
## is the key of the one build mode and clicks act on.
func show_map(entries: Array, active: String) -> void:
	var prev_key := key
	if _ground == null:
		_build_ground()
	var seen := {}
	for e in entries:
		if not e.has("key"):
			e.key = e.kind
		seen[e.key] = true
		var old: Dictionary = _studios.get(e.key, {})
		if not old.is_empty() and old.layout == e.layout and old.computer == e.computer and old.rooms == e.get("rooms", []) and old.awards == e.get("awards", []):
			_activate(e.key)
			set_occupied(e.who)
			continue
		_build_studio(e)
	for k in _studios.keys():
		if not seen.has(k):
			_studios[k].root.queue_free()
			_studios.erase(k)
	_update_lot_signs()
	_activate(active)
	_show_floors()
	if (prev_key != active or not _focused_once) and cam_pivot != null:
		focus(active, not _focused_once)
		_focused_once = true


## On an office floor, the floors above it are hidden so it can be seen, as
## in a dollhouse. Elsewhere on the map every floor shows.
func _show_floors() -> void:
	var top := 999
	if _studios.has(key) and kind == "office":
		top = int(_studios[key].floor)
	var highest := 0
	for k in _studios:
		var st: Dictionary = _studios[k]
		if st.kind == "office":
			highest = max(highest, int(st.floor))
	var shown_top: int = min(top, highest)
	for k in _studios:
		var st: Dictionary = _studios[k]
		if st.kind == "office":
			st.root.visible = int(st.floor) <= top
			# Floors below the top one shown are closed in by the building's
			# outer walls; only the top one is cut away.
			if st.shell != null:
				st.shell.visible = int(st.floor) < shown_top


## Shows only one studio (used by the demo and screenshot scripts).
func show_studio(room_kind: String, room_layout: Array, who: Variant, computer_name: String, room_list: Array = [], award_list: Array = []) -> void:
	show_map([{"kind": room_kind, "layout": room_layout, "who": who, "computer": computer_name, "rooms": room_list, "awards": award_list}], room_kind)


## Same studio, new furniture, rooms, awards or people.
func refresh_layout(room_layout: Array, who: Variant, computer_name: String, room_list: Array = [], award_list: Array = []) -> void:
	var entries := []
	for k in _studios:
		var st: Dictionary = _studios[k]
		if k == key:
			entries.append({"key": k, "kind": st.kind, "floor": st.floor, "layout": room_layout, "who": who, "computer": computer_name, "rooms": room_list, "awards": award_list})
		else:
			entries.append({"key": k, "kind": st.kind, "floor": st.floor, "layout": st.layout, "who": st.occupied, "computer": st.computer, "rooms": st.rooms, "awards": st.awards})
	show_map(entries, key)


## Where a studio's floor sits in the world: its lot, raised for upper floors.
func _origin(studio_kind: String, floor_no: int) -> Vector3:
	return LOTS.get(studio_kind, Vector3.ZERO) + Vector3(0, FLOOR_H * max(floor_no - 1, 0), 0)


## Moves the camera to a studio's lot (and up to its floor).
func focus(studio_key: String, instant := false) -> void:
	var st: Dictionary = _studios.get(studio_key, {})
	var k: String = st.kind if not st.is_empty() else studio_key
	var c: Array = CAMERA.get(k, CAMERA.garage)
	_cam_target = _origin(k, int(st.get("floor", 0))) + c[0]
	zoom = c[1]
	if instant:
		cam_pivot.position = _cam_target
	_place_camera()


func _build_studio(e: Dictionary) -> void:
	if _studios.has(e.key):
		_studios[e.key].root.queue_free()
		_studios.erase(e.key)
	key = e.key
	kind = e.kind
	var floor_no: int = int(e.get("floor", 1 if e.kind == "office" else 0))
	layout = e.layout.duplicate(true)
	rooms = e.get("rooms", []).duplicate(true)
	awards = e.get("awards", []).duplicate(true)
	computer = e.computer
	_root = Node3D.new()
	_root.name = "Studio_" + key
	_root.position = _origin(kind, floor_no)
	add_child(_root)
	people = []
	screens = []
	desk_uids = []
	_signs = []
	_shell = null
	if kind == "office":
		_build_office_room(floor_no)
	else:
		_build_room()
		_build_props()
	var desk_index := 0
	for f in layout:
		var node := _build_item(f.item, desk_index)
		node.position = Vector3(float(f.x), 0, float(f.z))
		node.rotation_degrees.y = -90.0 * int(f.rot)
		_root.add_child(node)
		if f.item == "desk":
			desk_index += 1
			desk_uids.append(int(f.get("uid", -1)))
	for room in rooms:
		if room.walls:
			_build_room_walls(room)
	_overlay_root = Node3D.new()
	_root.add_child(_overlay_root)
	for room in rooms:
		_build_room_overlay(room)
	_studios[key] = {"kind": kind, "floor": floor_no, "shell": _shell, "root": _root, "people": people, "screens": screens, "desk_uids": desk_uids,
		"signs": _signs, "overlay": _overlay_root, "layout": layout, "rooms": rooms, "awards": awards,
		"computer": computer, "occupied": e.who}
	set_occupied(e.who)
	_overlay_root.visible = false
	for sign in _signs:
		sign.visible = true


## Points build mode, people and overlays at one studio.
func _activate(k: String) -> void:
	if not _studios.has(k):
		return
	# The overlay only shows on the studio being built in.
	if _overlay_root != null and is_instance_valid(_overlay_root) and key != k:
		_overlay_root.visible = false
		for sign in _signs:
			sign.visible = true
	var st: Dictionary = _studios[k]
	key = k
	kind = st.kind
	_root = st.root
	people = st.people
	screens = st.screens
	desk_uids = st.desk_uids
	_signs = st.signs
	_overlay_root = st.overlay
	layout = st.layout
	rooms = st.rooms
	awards = st.awards
	computer = st.computer
	occupied = st.occupied
	set_overlay(overlay_on)


## Grass, a street along the front, a lot for each studio and the empty lots.
func _build_ground() -> void:
	_ground = Node3D.new()
	_ground.name = "Ground"
	add_child(_ground)
	var grass := _mat(Color("6c9e4c"), 0.95)
	var road := _mat(Color("666c76"), 0.9)
	var walk := _mat(Color("c4c3be"), 0.9)
	var line := _mat(Color("f2efe6"), 0.6)
	var width: float = MAP_X.y - MAP_X.x + 120.0
	var mid: float = (MAP_X.x + MAP_X.y) / 2.0
	_box(Vector3(width, 0.1, 110.0), Vector3(mid, -0.3, 0), grass, _ground, 0.0)
	_box(Vector3(width, 0.1, 2.0), Vector3(mid, -0.24, 7.2), walk, _ground, 0.0)
	_box(Vector3(width, 0.1, 6.0), Vector3(mid, -0.26, 11.2), road, _ground, 0.0)
	var x: float = MAP_X.x - 60.0
	while x < MAP_X.y + 60.0:
		_box(Vector3(1.6, 0.02, 0.18), Vector3(x, -0.2, 11.2), line, _ground, 0.0)
		x += 3.6
	# A paved lot under each building and each empty plot.
	for k in LOTS:
		var b: Array = db.rooms[k].bounds if db != null else [-4, -3, 4, 3]
		var pad := 1.2
		var lot_pos: Vector3 = LOTS[k]
		_box(Vector3(b[2] - b[0] + pad * 2, 0.1, b[3] - b[1] + pad * 2), lot_pos + Vector3((b[0] + b[2]) / 2.0, -0.22, (b[1] + b[3]) / 2.0), walk, _ground, 0.05)
		# A path from the street to the building.
		_box(Vector3(1.4, 0.1, 6.0 - b[3]), lot_pos + Vector3(0, -0.215, (b[3] + 6.2) / 2.0), walk, _ground, 0.0)
	for e in EMPTY_LOTS:
		_box(Vector3(12.0, 0.1, 9.0), e + Vector3(0, -0.23, -0.5), _mat(Color("9cc47a"), 0.95), _ground, 0.05)
		var post := _mat(Color("8a6a4c"), 0.7)
		_box(Vector3(0.1, 1.2, 0.1), e + Vector3(-0.6, 0.4, 3.6), post, _ground, 0.01)
		_box(Vector3(0.1, 1.2, 0.1), e + Vector3(0.6, 0.4, 3.6), post, _ground, 0.01)
		_box(Vector3(1.6, 0.7, 0.06), e + Vector3(0, 1.1, 3.62), _mat(Color("fbf6ee"), 0.6), _ground, 0.02)
		var l := Label3D.new()
		l.text = "LOT FOR SALE\nlater: media studios"
		l.font_size = 40
		l.pixel_size = 0.004
		l.modulate = Color("2f3a4a")
		l.position = e + Vector3(0, 1.1, 3.66)
		_ground.add_child(l)
	# The neighbourhood: trees, hedges, houses, shops, lamps and cars.
	var town := Town.new()
	town.span = MAP_X
	# Homes round the garage, shops between, offices from the office on.
	town.homes_until = LOTS.garage.x + 7.0
	town.offices_from = LOTS.office.x - 7.0
	for k in LOTS:
		var b: Array = db.rooms[k].bounds if db != null else [-4, -3, 4, 3]
		var lp: Vector3 = LOTS[k]
		town.keep_out.append(Rect2(lp.x + b[0] - 1.2, lp.z + b[1] - 1.2, b[2] - b[0] + 2.4, b[3] - b[1] + 2.4 + 6.0))
	for e in EMPTY_LOTS:
		town.keep_out.append(Rect2(e.x - 6.0, e.z - 5.0, 12.0, 9.0 + 6.0))
	_ground.add_child(town)


var _lot_signs: Dictionary = {}

## A "for lease" sign on the office lot until the office is leased.
func _update_lot_signs() -> void:
	var built := {}
	for k in _studios:
		built[_studios[k].kind] = true
	for k in LOTS:
		var has: bool = built.has(k)
		if not has and not _lot_signs.has(k):
			var holder := Node3D.new()
			holder.position = LOTS[k]
			_ground.add_child(holder)
			var b: Array = db.rooms[k].bounds if db != null else [-4, -3, 4, 3]
			_box(Vector3(b[2] - b[0], 0.08, b[3] - b[1]), Vector3((b[0] + b[2]) / 2.0, -0.12, (b[1] + b[3]) / 2.0), _mat(Color("9cc47a"), 0.95), holder, 0.05)
			var l := Label3D.new()
			l.text = "OFFICE FOR LEASE"
			l.font_size = 64
			l.pixel_size = 0.006
			l.outline_size = 10
			l.modulate = Color("fbf6ee")
			l.outline_modulate = Color(0.1, 0.12, 0.18, 0.6)
			l.rotation_degrees = Vector3(-90, 0, 0)
			l.position = Vector3(0, 0.02, 0)
			holder.add_child(l)
			_lot_signs[k] = holder
		elif has and _lot_signs.has(k):
			_lot_signs[k].queue_free()
			_lot_signs.erase(k)


## Shows people at desks: an int fills the first desks, an Array lists the
## uids of occupied desks.
func set_occupied(who: Variant) -> void:
	occupied = who
	for i in people.size():
		var on: bool = i < int(who) if typeof(who) == TYPE_INT else desk_uids[i] in who
		people[i].visible = on
		screens[i].visible = on


## Room colours and names on the floor, shown only in build mode.
func set_overlay(on: bool) -> void:
	overlay_on = on
	if _overlay_root != null:
		_overlay_root.visible = on
	for sign in _signs:
		sign.visible = not on


func set_staff(count: int) -> void:
	staff_count = count
	set_occupied(count)


func set_working(on: bool) -> void:
	working = on


func set_yaw(degrees: float, instant := false) -> void:
	# The room is a cutaway with two walls, so the camera stays on the open side.
	target_yaw = clamp(degrees, 5.0, 85.0)
	if instant:
		yaw = target_yaw
		_place_camera()


# ---------------------------------------------------------------- materials

## Procedural noise texture, cached. Used for surface variation and bumps.
func _noise(freq: float, normal_map: bool, seed_value := 1) -> NoiseTexture2D:
	var key := "%s|%s|%s" % [freq, normal_map, seed_value]
	if _noise_cache.has(key):
		return _noise_cache[key]
	var n := FastNoiseLite.new()
	n.seed = seed_value
	n.frequency = freq
	n.fractal_octaves = 4
	var tex := NoiseTexture2D.new()
	tex.width = 256
	tex.height = 256
	tex.seamless = true
	tex.noise = n
	if normal_map:
		tex.as_normal_map = true
		tex.bump_strength = 6.0
	_noise_cache[key] = tex
	return tex


## Physically based material. `detail` adds a bump map, `grain` stretches it
## into wood grain, `tint` varies the colour across the surface.
func _mat(color: Color, roughness := 0.8, metallic := 0.0, detail := 0.0, grain := false, tint := 0.0) -> StandardMaterial3D:
	var key := "%s|%s|%s|%s|%s|%s" % [color.to_html(), roughness, metallic, detail, grain, tint]
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	m.metallic = metallic
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3(0.6, 0.6, 0.6) if not grain else Vector3(0.25, 3.0, 3.0)
	if detail > 0.0:
		m.normal_enabled = true
		m.normal_texture = _noise(0.02 if not grain else 0.05, true, 7 if grain else 3)
		m.normal_scale = detail
	if tint > 0.0:
		var g := Gradient.new()
		g.set_color(0, color.darkened(tint))
		g.set_color(1, color.lightened(tint * 0.5))
		var tex := NoiseTexture2D.new()
		tex.width = 256
		tex.height = 256
		tex.seamless = true
		var n := FastNoiseLite.new()
		n.frequency = 0.015 if not grain else 0.04
		n.seed = 11
		tex.noise = n
		tex.color_ramp = g
		m.albedo_texture = tex
		m.albedo_color = Color.WHITE
	_mats[key] = m
	return m


## Material from a Poly Haven texture set: diffuse, OpenGL normal map and ARM
## (R ambient occlusion, G roughness, B metal). The texture is mapped in world
## space at its real size, so walls and floors don't stretch. With `paint` set
## the diffuse map is left out and the surface takes that colour, keeping only
## the relief, as if painted over.
func _tex_mat(id: String, real_size: float, tint := Color.WHITE, paint := false) -> StandardMaterial3D:
	var key := "tex|%s|%s|%s|%s" % [id, real_size, tint.to_html(), paint]
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = tint
	if STYLE == "clean":
		# Flat colour with a faint trace of the scanned relief.
		m.normal_enabled = true
		m.normal_texture = load(TEXTURES % [id, id, "nor_gl", _res()])
		m.normal_scale = 0.3
		m.roughness = 0.85
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		m.uv1_scale = Vector3.ONE / real_size
		_mats[key] = m
		return m
	if not paint:
		m.albedo_texture = load(TEXTURES % [id, id, "diff", _res()])
	m.normal_enabled = true
	m.normal_texture = load(TEXTURES % [id, id, "nor_gl", _res()])
	var arm: Texture2D = load(TEXTURES % [id, id, "arm", _res()])
	m.roughness_texture = arm
	m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	m.metallic_texture = arm
	m.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
	m.metallic = 1.0
	m.roughness = 1.0
	m.ao_enabled = true
	m.ao_texture = arm
	m.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE / real_size
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_mats[key] = m
	return m


## Places a Poly Haven model so the middle of its base sits on `pos`.
func _prop(id: String, pos: Vector3, yaw_deg := 0.0, parent: Node3D = null, size_mult := 1.0) -> Node3D:
	if parent == null:
		parent = _root
	var scene: PackedScene = load(MODELS % [id, id, _res()])
	var model: Node3D = scene.instantiate()
	var holder := Node3D.new()
	holder.name = id
	holder.add_child(model)
	var box := _bounds(model, Transform3D.IDENTITY)
	var fit := size_mult
	if SIZES.has(id):
		fit *= SIZES[id].y / box.size.y
	model.scale = Vector3.ONE * fit
	var base := Vector3(box.get_center().x, box.position.y, box.get_center().z) * fit
	model.position = -base
	if STYLE == "clean":
		_clean_up(model, id)
	holder.position = pos
	holder.rotation_degrees.y = yaw_deg
	parent.add_child(holder)
	return holder


## Clean style for a Poly Haven model: each surface becomes a soft flat colour
## (its texture's average, lifted a little, or a colour from PROP_COLORS) with
## a faint trace of its normal map. Small props in KEEP_TEXTURE only lose the
## heavy grime from their ambient-occlusion maps.
func _clean_up(model: Node, id: String) -> void:
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		for s in mi.mesh.get_surface_count():
			var src = mi.get_active_material(s)
			if not (src is StandardMaterial3D):
				continue
			var m: StandardMaterial3D = src.duplicate()
			m.normal_scale = 0.35
			m.ao_enabled = false
			if not id in KEEP_TEXTURE:
				var c: Color = PROP_COLORS.get(id, _soften(_average(m.albedo_texture) * m.albedo_color))
				m.albedo_texture = null
				m.albedo_color = c
				m.roughness_texture = null
				m.metallic_texture = null
				m.roughness = 0.8
				m.metallic = 0.0
			mi.set_surface_override_material(s, m)


## Average colour of a texture, cached.
func _average(tex: Texture2D) -> Color:
	if tex == null:
		return Color.WHITE
	var key := "avg|" + tex.resource_path
	if _mats.has(key):
		return _mats[key]
	var img := tex.get_image()
	if img.is_compressed():
		img.decompress()
	img.resize(1, 1, Image.INTERPOLATE_BILINEAR)
	var c := img.get_pixel(0, 0)
	_mats[key] = c
	return c


## Lifts a colour towards a warm off-white, for a soft, clean look.
func _soften(c: Color) -> Color:
	return c.lerp(Color(0.94, 0.91, 0.86), 0.2)


## Bounding box of every mesh under `node`, in the space of `xf`.
func _bounds(node: Node, xf: Transform3D) -> AABB:
	var t := xf
	if node is Node3D:
		t = xf * (node as Node3D).transform
	var box := AABB()
	var found := false
	if node is MeshInstance3D:
		box = t * (node as MeshInstance3D).get_aabb()
		found = true
	for child in node.get_children():
		var b := _bounds(child, t)
		if b.size != Vector3.ZERO:
			box = b if not found else box.merge(b)
			found = true
	return box


func _glow(color: Color, energy := 2.0) -> StandardMaterial3D:
	var key := "glow|%s|%s" % [color.to_html(), energy]
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = color.darkened(0.3)
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	m.roughness = 0.2
	_mats[key] = m
	return m


# ---------------------------------------------------------------- meshes

## A box with rounded edges and corners. Plain boxes read as "programmer art";
## soft bevels catch the light and make the whole scene look finished.
func _rounded_box_mesh(size: Vector3, radius: float) -> ArrayMesh:
	var key := "%s|%s" % [size, radius]
	if _meshes.has(key):
		return _meshes[key]
	var h := size * 0.5
	var r: float = min(radius, min(h.x, min(h.y, h.z)) * 0.95)
	var inner := h - Vector3(r, r, r)
	var steps := [0.0, 0.29, 0.71, 1.0]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Each face is a grid whose rows bunch up near the edges, where the bevel is.
	var faces := [
		[Vector3.RIGHT, Vector3.BACK, Vector3.UP],
		[Vector3.LEFT, Vector3.FORWARD, Vector3.UP],
		[Vector3.UP, Vector3.RIGHT, Vector3.BACK],
		[Vector3.DOWN, Vector3.RIGHT, Vector3.FORWARD],
		[Vector3.BACK, Vector3.LEFT, Vector3.UP],
		[Vector3.FORWARD, Vector3.RIGHT, Vector3.UP],
	]
	for f in faces:
		var n: Vector3 = f[0]
		var u: Vector3 = f[1]
		var v: Vector3 = f[2]
		var line_u := _bevel_line(_axis(h, u), r, steps)
		var line_v := _bevel_line(_axis(h, v), r, steps)
		var grid := []
		for a in line_u:
			var row := []
			for b in line_v:
				var p: Vector3 = n * _axis(h, n) + u * (a * _axis(h, u)) + v * (b * _axis(h, v))
				var c := Vector3(clamp(p.x, -inner.x, inner.x), clamp(p.y, -inner.y, inner.y), clamp(p.z, -inner.z, inner.z))
				var dir := (p - c).normalized()
				row.append([c + dir * r, dir])
			grid.append(row)
		for i in grid.size() - 1:
			for j in grid[i].size() - 1:
				var q := [grid[i][j], grid[i + 1][j], grid[i + 1][j + 1], grid[i][j + 1]]
				for idx in [0, 1, 2, 0, 2, 3]:
					st.set_normal(q[idx][1])
					st.add_vertex(q[idx][0])
	st.index()
	var mesh := st.commit()
	_meshes[key] = mesh
	return mesh


## Grid coordinates from -1 to 1, with extra rows inside the bevel zone at each end.
func _bevel_line(half: float, r: float, steps: Array) -> Array:
	var line := []
	for s in steps:
		line.append(-1.0 + s * r / half)
	for i in range(steps.size() - 1, -1, -1):
		line.append(1.0 - steps[i] * r / half)
	return line


func _axis(v: Vector3, dir: Vector3) -> float:
	return abs(v.x * dir.x) + abs(v.y * dir.y) + abs(v.z * dir.z)


func _box(size: Vector3, pos: Vector3, mat: Material, parent: Node3D = null, radius := 0.03) -> MeshInstance3D:
	if parent == null:
		parent = _root
	var mi := MeshInstance3D.new()
	if radius > 0.0:
		mi.mesh = _rounded_box_mesh(size, radius)
	else:
		var b := BoxMesh.new()
		b.size = size
		mi.mesh = b
	mi.position = pos
	mi.material_override = mat
	parent.add_child(mi)
	return mi


func _cyl(r_top: float, r_bottom: float, height: float, pos: Vector3, mat: Material, parent: Node3D = null, sides := 24) -> MeshInstance3D:
	if parent == null:
		parent = _root
	var mesh := CylinderMesh.new()
	mesh.top_radius = r_top
	mesh.bottom_radius = r_bottom
	mesh.height = height
	mesh.radial_segments = sides
	mesh.rings = 1
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.material_override = mat
	parent.add_child(mi)
	return mi


func _sphere(radius: float, pos: Vector3, mat: Material, parent: Node3D = null) -> MeshInstance3D:
	if parent == null:
		parent = _root
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 24
	mesh.rings = 12
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.material_override = mat
	parent.add_child(mi)
	return mi


func _capsule(radius: float, height: float, pos: Vector3, mat: Material, parent: Node3D = null) -> MeshInstance3D:
	if parent == null:
		parent = _root
	var mesh := CapsuleMesh.new()
	mesh.radius = radius
	mesh.height = height
	mesh.radial_segments = 16
	mesh.rings = 6
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.material_override = mat
	parent.add_child(mi)
	return mi


# ---------------------------------------------------------------- scene

func _build_environment() -> void:
	var env := Environment.new()
	_env = env
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("2a3140") if STYLE == "clean" else Color("161b24")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("b4bccb")
	env.ambient_light_energy = 0.45
	# Filmic keeps colours punchier than AgX, which washed the map out.
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 0.95 if STYLE == "clean" else 1.45
	# Ambient occlusion only on the Forward+ renderer: on Compatibility (OpenGL)
	# it showed visible grain in tests.
	var fplus := RenderingServer.get_current_rendering_method() == "forward_plus"
	env.ssao_enabled = fplus
	env.ssao_radius = 0.6
	env.ssao_intensity = 2.5
	# Forward+ only: bounced light (SSIL) and screen-space reflections,
	# so light from the window and screens spills onto nearby surfaces.
	env.ssil_enabled = fplus
	env.ssil_radius = 3.0
	env.ssil_intensity = 1.2
	# SDFGI is off: its cascades are centred on the camera, which sits 20 m back
	# from the map, and that drew a hard horizontal band across the grass.
	# SSIL still gives the bounced light indoors.
	env.sdfgi_enabled = false
	env.sdfgi_use_occlusion = true
	env.sdfgi_bounce_feedback = 0.5
	env.sdfgi_energy = 0.8
	env.ssr_enabled = fplus
	env.ssr_max_steps = 48
	if fplus:
		env.ambient_light_energy = 0.9
	env.glow_enabled = true
	env.glow_intensity = 0.6
	env.glow_bloom = 0.05
	env.glow_hdr_threshold = 1.1
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.08 if STYLE == "clean" else 1.08
	env.adjustment_contrast = 1.06 if STYLE == "clean" else 1.05
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	# Late-afternoon sun slanting in, warm against the cool ambient light.
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42, 35, 0)
	sun.light_color = Color("ffd8a8")
	sun.light_energy = 1.05
	sun.shadow_enabled = true
	sun.shadow_blur = 1.0
	sun.directional_shadow_max_distance = 90.0
	add_child(sun)

	# Soft shadowless fill from the camera side, so nothing sinks into darkness.
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-35, -135, 0)
	fill.light_color = Color("dfe6f2")
	fill.light_energy = 0.35
	fill.light_specular = 0.1
	fill.shadow_enabled = false
	add_child(fill)


func _build_room() -> void:
	var floor_mat := _tex_mat("concrete_floor_worn_001", 3.0, Color("d8d2c8") if STYLE != "clean" else Color("9d968c"))
	var wall := _tex_mat("concrete_block_wall", 2.0, Color("e6d8bd"), true)
	var wall_side := _tex_mat("concrete_block_wall", 2.0, Color("dccbaf"), true)
	var cap := _mat(Color("3fa7a0"), 0.5)
	var trim := _mat(Color("6f5a44"), 0.6, 0.0, 0.0, true)
	var door_mat := _tex_mat("painted_metal_shutter", 1.2, Color("c4503c") if STYLE != "clean" else Color("d9705a"))
	var steel := _mat(Color("8b939c"), 0.35, 0.8)

	# Slab, painted parking line and an oil stain.
	_box(Vector3(8, 0.24, 6), Vector3(0, -0.12, 0), floor_mat, _root, 0.06)
	_box(Vector3(0.08, 0.005, 3.6), Vector3(3.05, 0.003, 0.6), _mat(Color("e3c548"), 0.5), _root, 0.0)
	var stain := _cyl(0.5, 0.5, 0.004, Vector3(2.4, 0.003, -1.6), _mat(Color("3a3734"), 0.15, 0.2))
	stain.scale = Vector3(1.4, 1, 0.8)

	# Cutaway walls of painted cinder block with a dark cap, like a model kit.
	_box(Vector3(8.2, 3, 0.2), Vector3(0, 1.5, -3.1), wall, _root, 0.02)
	_box(Vector3(0.2, 3, 6.2), Vector3(-4.1, 1.5, 0), wall_side, _root, 0.02)
	_box(Vector3(8.24, 0.06, 0.24), Vector3(0, 3.02, -3.1), cap, _root, 0.02)
	_box(Vector3(0.24, 0.06, 6.24), Vector3(-4.1, 3.02, 0), cap, _root, 0.02)
	_box(Vector3(8, 0.14, 0.04), Vector3(0, 0.07, -2.98), trim, _root, 0.01)
	_box(Vector3(0.04, 0.14, 6), Vector3(-3.98, 0.07, 0), trim, _root, 0.01)

	# Roll-up door in painted steel, on rails.
	for i in 7:
		_box(Vector3(3.0, 0.33, 0.07), Vector3(2.2, 0.22 + i * 0.36, -2.97), door_mat, _root, 0.03)
	for x in [0.62, 3.78]:
		_box(Vector3(0.1, 2.75, 0.1), Vector3(x, 1.375, -2.95), steel, _root, 0.02)
	_box(Vector3(0.5, 0.05, 0.05), Vector3(2.2, 0.5, -2.92), steel, _root, 0.02)

	# Window with a glowing sky pane and a sunbeam through it.
	var frame := _mat(Color("5d4630"), 0.6, 0.0, 0.3, true)
	_box(Vector3(0.12, 1.0, 1.5), Vector3(-3.98, 1.9, 1.6), frame, _root, 0.03)
	_box(Vector3(0.13, 0.82, 1.32), Vector3(-3.975, 1.9, 1.6), _glow(Color("bfe3ff"), 1.2), _root, 0.0)
	_box(Vector3(0.14, 0.05, 1.32), Vector3(-3.97, 1.9, 1.6), frame, _root, 0.01)
	_box(Vector3(0.14, 0.82, 0.05), Vector3(-3.97, 1.9, 1.6), frame, _root, 0.01)
	var beam := SpotLight3D.new()
	beam.position = Vector3(-3.6, 2.2, 1.6)
	beam.rotation_degrees = Vector3(-40, -90, 0)
	beam.light_color = Color("ffe2b5")
	beam.light_energy = 2.0
	beam.spot_range = 6.0
	beam.spot_angle = 28.0
	beam.shadow_enabled = false
	_root.add_child(beam)

	# Posters for fictional games of the era, a clock and a dartboard.
	_poster(Vector3(0.05, 2.05, -2.99), Color("1f3a5f"), Color("f2b134"), "STAR LANCER")
	_poster(Vector3(-3.99, 1.85, 0.05), Color("5f1f3a"), Color("6fe0c8"), "MAZE RUNNER", true)
	_prop("wall_clock", Vector3(-1.05, 2.4, -2.99))
	_prop("dartboard", Vector3(-2.6, 1.4, -2.99))

	# Industrial lamp hanging over the desks, glowing.
	_prop("hanging_industrial_lamp", Vector3(0.9, 1.95, -0.3), 0.0, _root, 0.78)
	_sphere(0.05, Vector3(0.9, 2.0, -0.3), _glow(Color("ffe4ae"), 4.0))
	var lamp := OmniLight3D.new()
	lamp.position = Vector3(0.9, 1.85, -0.3)
	lamp.light_color = Color("ffcf8a")
	lamp.light_energy = 2.2
	lamp.omni_range = 6.0
	lamp.omni_attenuation = 1.4
	_root.add_child(lamp)


func _poster(pos: Vector3, bg: Color, fg: Color, title: String, side := false) -> void:
	var p := Node3D.new()
	p.position = pos
	if side:
		p.rotation_degrees.y = 90.0
	_root.add_child(p)
	_box(Vector3(0.7, 0.95, 0.015), Vector3.ZERO, _mat(bg, 0.7), p, 0.005)
	_sphere(0.16, Vector3(0, 0.12, 0.01), _mat(fg, 0.5), p).scale = Vector3(1, 1, 0.1)
	var label := Label3D.new()
	label.text = title
	label.font_size = 40
	label.pixel_size = 0.0027
	label.modulate = fg
	label.outline_size = 0
	label.position = Vector3(0, -0.3, 0.012)
	p.add_child(label)


func _build_props() -> void:
	var bench_top := _tex_mat("wood_table_worn", 0.55, Color.WHITE if STYLE != "clean" else Color("b98a5e"))
	var pegboard := _tex_mat("plywood", 0.5, Color("e8d2b0"))
	var dark_wood := _mat(Color("5f3d23"), 0.6, 0.0, 0.35, true, 0.15)

	# Workbench along the side wall: worn wood top, pegboard, vice, meter, paint,
	# a lamp on an arm, a stool and the tool chest beside it.
	_box(Vector3(0.85, 0.08, 2.3), Vector3(-3.55, 0.9, -1.7), bench_top, _root, 0.02)
	for z in [-2.75, -0.65]:
		_box(Vector3(0.75, 0.86, 0.08), Vector3(-3.55, 0.43, z), dark_wood, _root, 0.015)
	_box(Vector3(0.8, 0.04, 2.1), Vector3(-3.55, 0.25, -1.7), dark_wood, _root, 0.01)
	_box(Vector3(0.03, 1.0, 2.1), Vector3(-3.98, 1.78, -1.7), pegboard, _root, 0.01)
	_prop("bench_vice_01", Vector3(-3.4, 0.94, -2.35), -90.0)
	_prop("retro_multimeter", Vector3(-3.6, 0.94, -1.75), 70.0)
	_prop("spray_paint_bottles", Vector3(-3.75, 0.94, -1.1), 80.0)
	_prop("desk_lamp_arm_01", Vector3(-3.75, 0.94, -2.0), 120.0)
	_prop("metal_stool_01", Vector3(-2.85, 0, -2.0))
	_prop("cardboard_box_01", Vector3(-3.55, 0.27, -1.3), 85.0)

	# Steel shelves of storage boxes against the back wall.
	_prop("steel_frame_shelves_01", Vector3(-1.05, 0, -2.72))
	var k := 0
	for spot in [Vector3(-2.2, 0, -2.6), Vector3(-1.3, SHELF_LEVELS[1], -2.72), Vector3(-0.8, SHELF_LEVELS[1], -2.72), Vector3(-1.05, SHELF_LEVELS[3], -2.72), Vector3(-1.25, SHELF_LEVELS[0], -2.72)]:
		_prop("cardboard_box_01", spot, (k * 23) % 17 - 8.0)
		k += 1

	# By the door: tool cart, tool chest, tyres and a ladder.
	_prop("tool_cart", Vector3(3.35, 0, -1.1), -90.0)
	_prop("metal_tool_chest", Vector3(3.35, 0.965, -0.95), -90.0, _root, 0.85)
	for i in 3:
		var tyre := _prop("old_tyre", Vector3(3.4, 0.08 + i * 0.165, 2.4 + i * 0.03), 0.0)
		tyre.rotation_degrees = Vector3(90, 0, i * 25.0)
		tyre.position.y = 0.3 + i * 0.165
	_prop("ladder_sectioned_01", Vector3(-3.82, 0, 2.7), 90.0).rotation_degrees.z = -8.0


	# Rug under the desks.
	_box(Vector3(4.2, 0.02, 3.6), Vector3(-0.45, 0.012, 0.15), _tex_mat("dirty_carpet", 0.6, Color("c9725f") if STYLE != "clean" else Color("c98b74")), _root, 0.01)


## Builds one piece of furniture, centred on its footprint, facing rotation 0.
func _build_item(item: String, desk_index: int) -> Node3D:
	var holder := Node3D.new()
	holder.name = item
	match item:
		"desk":
			_build_desk(holder, desk_index)
		"plant":
			_prop("potted_plant_01", Vector3.ZERO, 0.0, holder)
		"armchair":
			_prop("modern_arm_chair_01", Vector3.ZERO, 115.0, holder)
		"shelves":
			_prop("steel_frame_shelves_01", Vector3.ZERO, 0.0, holder)
			_prop("cardboard_box_01", Vector3(-0.25, SHELF_LEVELS[1], 0), 6.0, holder)
			_prop("cardboard_box_01", Vector3(0.2, SHELF_LEVELS[2], 0), -9.0, holder)
		"fridge":
			var steel := _mat(Color("8b939c"), 0.35, 0.8)
			_box(Vector3(0.72, 1.45, 0.7), Vector3(0, 0.725, 0), _mat(Color("ece6d6"), 0.3, 0.05), holder, 0.08)
			_box(Vector3(0.04, 0.4, 0.04), Vector3(0.28, 1.05, 0.37), steel, holder, 0.015)
		"whiteboard":
			_build_whiteboard(holder)
		"arcade":
			_build_arcade(holder)
		"poster":
			var posters := [["STAR LANCER", Color("1f3a5f"), Color("f2b134")], ["NEON TIDE", Color("3f2a5f"), Color("ff8fb1")], ["MAZE RUNNER", Color("5f1f3a"), Color("6fe0c8")]]
			var pick: Array = posters[desk_index % posters.size()]
			_poster_on(holder, Vector3(0, 1.75, 0), pick[1], pick[2], pick[0])
		"awards":
			_build_awards(holder)
	return holder


func _build_whiteboard(holder: Node3D) -> void:
	var steel := _mat(Color("9aa3ad"), 0.35, 0.7)
	for x in [-0.7, 0.7]:
		_box(Vector3(0.05, 1.7, 0.05), Vector3(x, 0.85, 0), steel, holder, 0.015)
		_box(Vector3(0.05, 0.04, 0.38), Vector3(x, 0.03, 0), steel, holder, 0.015)
	_box(Vector3(1.5, 0.95, 0.04), Vector3(0, 1.3, 0), _mat(Color("f6f7f4"), 0.25), holder, 0.02)
	_box(Vector3(1.54, 0.03, 0.08), Vector3(0, 0.82, 0.02), steel, holder, 0.01)
	# A few marker scribbles: boxes and arrows of a game plan.
	var ink := [Color("2f6fd6"), Color("d64a3a"), Color("2f9b5a")]
	for i in 5:
		var l := _box(Vector3(0.22 + (i % 2) * 0.12, 0.018, 0.005), Vector3(-0.5 + i * 0.24, 1.45 - (i % 3) * 0.16, 0.025), _mat(ink[i % 3], 0.5), holder, 0.0)
		l.rotation_degrees.z = (i * 17) % 30 - 15


func _build_arcade(holder: Node3D) -> void:
	var body := _mat(Color("3c3f8f"), 0.5)
	var side := _mat(Color("2b2d6b"), 0.5)
	_box(Vector3(0.66, 1.75, 0.7), Vector3(0, 0.875, 0), body, holder, 0.03)
	for x in [-0.345, 0.345]:
		_box(Vector3(0.03, 1.8, 0.72), Vector3(x, 0.9, 0), side, holder, 0.01)
	var screen := _box(Vector3(0.5, 0.42, 0.03), Vector3(0, 1.32, 0.33), _glow(Color("ff6fd8"), 1.4), holder, 0.0)
	screen.rotation_degrees.x = -12.0
	_box(Vector3(0.62, 0.08, 0.24), Vector3(0, 0.98, 0.42), _mat(Color("1c1c24"), 0.4), holder, 0.02)
	_sphere(0.03, Vector3(-0.12, 1.05, 0.44), _mat(Color("e23b3b"), 0.3), holder)
	_box(Vector3(0.62, 0.12, 0.05), Vector3(0, 1.66, 0.34), _glow(Color("ffd34d"), 1.2), holder, 0.0)


func _build_desk(holder: Node3D, index: int) -> void:
	var desk := Node3D.new()
	# Turned so the person sits side-on to the camera and you see them work.
	# The group is shifted so the holder sits in the middle of desk and chair.
	desk.position = Vector3(0.35, 0, 0)
	desk.rotation_degrees.y = -90.0
	holder.add_child(desk)
	var top := 0.7875
	_prop("metal_office_desk", Vector3.ZERO, 0.0, desk)
	_build_computer(desk, top)
	_cyl(0.045, 0.04, 0.1, Vector3(0.45, top + 0.05, 0.15), _mat(Color("c0392b"), 0.3), desk)
	if index % 3 == 0:
		_prop("stationery_supplies", Vector3(0.7, top, -0.15), 10.0, desk)
	elif index % 3 == 1:
		_prop("office_notepads", Vector3(0.55, top, 0.05), 0.0, desk, 0.45)

	# Plastic school chair.
	_prop("SchoolChair_01", Vector3(-0.15, 0, 0.78), 180.0, desk)

	if _ghost_mode:
		return
	# A low-poly person (Quaternius, CC0) sitting at the desk, playing the
	# pack's own sitting animation. These are placeholders until the final
	# character art and creator exist.
	var person: Node3D = load(PEOPLE % PEOPLE_MODELS[index % PEOPLE_MODELS.size()]).instantiate()
	# The sitting animation shifts the hips back by about 25 cm, so the root
	# stands forward of the chair to land the seat on it.
	person.position = Vector3(-0.15, 0, 0.5)
	person.rotation_degrees.y = 180.0
	person.scale = Vector3.ONE * PEOPLE_SCALE
	desk.add_child(person)
	_add_leg_ik(person.find_children("*", "Skeleton3D", true, false)[0])
	var anim: AnimationPlayer = person.find_children("*", "AnimationPlayer", true, false)[0]
	for n in anim.get_animation_list():
		if n.ends_with("_Sitting"):
			anim.get_animation(n).loop_mode = Animation.LOOP_LINEAR
			anim.play(n)
			anim.seek(index * 0.7, true)
	people.append(person)


## The computer of the current era, on the desk group's top. Desks upgrade
## by themselves when a new kind of computer comes out.
func _build_computer(desk: Node3D, top: float) -> void:
	var beige := _mat(Color("ddd2b6"), 0.5, 0.0, 0.05)
	var dark := _mat(Color("2c2f36"), 0.4)
	var glow_color: Color = SCREEN_COLORS.get(computer, Color("4dff8f"))
	var screen_pos := Vector3(-0.24, top + 0.19, 0.03)
	var screen_size := Vector2(0.26, 0.2)
	match computer:
		"Terminal on a TV set":
			_prop("Television_01", Vector3(-0.15, top, -0.18), 0.0, desk, 0.8)
		"Home micro":
			# Keyboard-computer wedge with a small monitor behind it.
			_box(Vector3(0.36, 0.28, 0.3), Vector3(-0.15, top + 0.14, -0.2), beige, desk, 0.04)
			screen_pos = Vector3(-0.15, top + 0.15, -0.045)
			screen_size = Vector2(0.27, 0.19)
		"Beige PC":
			_box(Vector3(0.5, 0.15, 0.4), Vector3(-0.15, top + 0.075, -0.17), beige, desk, 0.02)
			_box(Vector3(0.38, 0.32, 0.34), Vector3(-0.15, top + 0.31, -0.17), beige, desk, 0.05)
			screen_pos = Vector3(-0.15, top + 0.31, 0.005)
			screen_size = Vector2(0.28, 0.22)
		"Tower PC with colour CRT":
			_box(Vector3(0.2, 0.45, 0.45), Vector3(0.55, top + 0.225, -0.15), beige, desk, 0.02)
			_box(Vector3(0.44, 0.38, 0.4), Vector3(-0.15, top + 0.22, -0.18), beige, desk, 0.06)
			screen_pos = Vector3(-0.15, top + 0.23, 0.025)
			screen_size = Vector2(0.34, 0.26)
		"Flat-screen PC":
			_box(Vector3(0.18, 0.4, 0.42), Vector3(0.6, top + 0.2, -0.15), dark, desk, 0.02)
			_box(Vector3(0.05, 0.2, 0.05), Vector3(-0.15, top + 0.1, -0.22), dark, desk, 0.01)
			_box(Vector3(0.5, 0.32, 0.03), Vector3(-0.15, top + 0.33, -0.2), dark, desk, 0.01)
			screen_pos = Vector3(-0.15, top + 0.33, -0.183)
			screen_size = Vector2(0.46, 0.28)
		_:
			for dx in [-0.42, 0.12]:
				_box(Vector3(0.05, 0.2, 0.05), Vector3(dx, top + 0.1, -0.22), dark, desk, 0.01)
				_box(Vector3(0.52, 0.33, 0.03), Vector3(dx, top + 0.34, -0.2), dark, desk, 0.01)
			_box(Vector3(0.18, 0.42, 0.42), Vector3(0.75, top + 0.21, -0.12), dark, desk, 0.02)
			screen_pos = Vector3(-0.15, top + 0.34, -0.183)
			screen_size = Vector2(1.0, 0.29)
	# The screen faces the person, away from the camera, so its glow is shown
	# as light spilling onto their face and the desk.
	var screen := Node3D.new()
	screen.position = screen_pos
	desk.add_child(screen)
	_box(Vector3(screen_size.x, screen_size.y, 0.01), Vector3.ZERO, _glow(glow_color, 1.6), screen, 0.0)
	var spill := OmniLight3D.new()
	spill.position = Vector3(0, 0, 0.12)
	spill.light_color = glow_color
	spill.light_energy = 0.6
	spill.omni_range = 1.1
	screen.add_child(spill)
	if _ghost_mode:
		spill.queue_free()
	else:
		screens.append(screen)
	var kb_color := beige if computer in ["Terminal on a TV set", "Home micro", "Beige PC", "Tower PC with colour CRT"] else _mat(Color("3a3e46"), 0.45)
	var kb := _box(Vector3(0.48, 0.035, 0.17), Vector3(-0.15, top + 0.02, 0.25), kb_color, desk, 0.015)
	kb.rotation_degrees.x = 3.0


## The pack's legs are driven by inverse kinematics in Blender: its animations
## move foot and knee target bones, not the leg bones. TwoBoneIK3D rebuilds
## that in Godot so the legs bend to reach the animated feet.
func _add_leg_ik(sk: Skeleton3D) -> void:
	var ik := TwoBoneIK3D.new()
	sk.add_child(ik)
	ik.setting_count = 2
	for i in 2:
		var side: String = ["L", "R"][i]
		var target := BoneAttachment3D.new()
		target.bone_name = "Foot." + side
		sk.add_child(target)
		var pole := BoneAttachment3D.new()
		pole.bone_name = "PoleTarget." + side
		sk.add_child(pole)
		ik.set_root_bone_name(i, "UpperLeg." + side)
		ik.set_middle_bone_name(i, "LowerLeg." + side)
		ik.set_end_bone_name(i, "LowerLeg.%s_end" % side)
		ik.set_target_node(i, ik.get_path_to(target))
		ik.set_pole_node(i, ik.get_path_to(pole))


func _build_camera() -> void:
	cam_pivot = Node3D.new()
	cam_pivot.position = LOTS.get(kind, LOTS.garage) + CAMERA.get(kind, CAMERA.garage)[0]
	add_child(cam_pivot)
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = zoom
	camera.near = 0.1
	camera.far = 400.0
	cam_pivot.add_child(camera)
	_place_camera()


func _place_camera() -> void:
	# Classic isometric angle: 35.264 degrees down, rotated around the room.
	var pitch := deg_to_rad(-35.264)
	cam_pivot.rotation = Vector3(0, deg_to_rad(yaw), 0)
	camera.position = Vector3(0, -sin(pitch), cos(pitch)) * 20.0
	camera.look_at(cam_pivot.global_position, Vector3.UP)
	camera.size = zoom


# ---------------------------------------------------------------- animation and input

func _process(delta: float) -> void:
	t += delta
	if abs(yaw - target_yaw) > 0.01:
		yaw = lerp(yaw, target_yaw, min(delta * 8.0, 1.0))
		_place_camera()
	if cam_pivot == null:
		return
	# Pan along the street with A/D or the arrow keys.
	var pan := 0.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		pan -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		pan += 1.0
	if pan != 0.0:
		_cam_target = Vector3.INF
		_pan(pan * delta * zoom * 1.2)
	if _cam_target != Vector3.INF:
		cam_pivot.position = cam_pivot.position.lerp(_cam_target, min(delta * 6.0, 1.0))
		if cam_pivot.position.distance_to(_cam_target) < 0.01:
			cam_pivot.position = _cam_target
			_cam_target = Vector3.INF


## Moves the camera sideways along the street, in screen terms.
func _pan(amount: float) -> void:
	var right := camera.global_transform.basis.x
	right.y = 0.0
	right = right.normalized()
	var p := cam_pivot.position + right * amount
	p.x = clamp(p.x, MAP_X.x, MAP_X.y)
	p.z = clamp(p.z, -4.0, 6.0)
	cam_pivot.position = p


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_Q:
			set_yaw(target_yaw - 40.0)
		elif event.keycode == KEY_E:
			set_yaw(target_yaw + 40.0)
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom = clamp(zoom - 0.6, 5.0, 26.0)
			_place_camera()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom = clamp(zoom + 0.6, 5.0, 26.0)
			_place_camera()
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			_dragging = event.pressed
		elif event.button_index == MOUSE_BUTTON_MIDDLE:
			_panning = event.pressed
		elif event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			var w := floor_point(event.position)
			if w == Vector3.INF:
				return
			var other := lot_at(w)
			if other != "" and other != key:
				studio_clicked.emit(other)
				return
			floor_clicked.emit(w - _root.position, MOUSE_BUTTON_LEFT)
	elif event is InputEventMouseMotion:
		if _dragging:
			set_yaw(target_yaw - event.relative.x * 0.3, true)
		elif _panning:
			_cam_target = Vector3.INF
			_pan(-event.relative.x * zoom / 600.0)
		else:
			var w := floor_point(event.position)
			if w != Vector3.INF and _root != null:
				floor_hovered.emit(w - _root.position)


## The studio whose lot holds a world point, or "". On the lot of the studio
## on screen that is the studio on screen; on the office lot seen from
## elsewhere it is the lowest floor.
func lot_at(w: Vector3) -> String:
	var best := ""
	var best_floor := 999
	for k in _studios:
		var st: Dictionary = _studios[k]
		var b: Array = db.rooms[st.kind].bounds
		var l: Vector3 = w - LOTS[st.kind]
		if l.x >= b[0] - 1.0 and l.x <= b[2] + 1.0 and l.z >= b[1] - 1.0 and l.z <= b[3] + 1.0:
			if st.kind == kind:
				return key
			if int(st.floor) < best_floor:
				best = k
				best_floor = int(st.floor)
	return best


# ---------------------------------------------------------------- graphics

## Texture size for the current graphics setting.
func _res() -> String:
	return "2k" if quality == "high" else "1k"


func set_quality(level: String) -> void:
	var old_res := _res()
	quality = level
	if _res() != old_res and not _studios.is_empty():
		_rebuild_all()
	if _env == null:
		return
	var fplus := RenderingServer.get_current_rendering_method() == "forward_plus"
	var high := fplus and level == "high"
	_env.ssil_enabled = high
	_env.sdfgi_enabled = false
	_env.ssr_enabled = high
	_env.ssao_enabled = fplus and level != "low"
	_env.glow_enabled = level != "low"


## Builds every studio again, for a change of texture size.
func _rebuild_all() -> void:
	_mats.clear()
	var active := key
	var entries := []
	for k in _studios:
		var st: Dictionary = _studios[k]
		entries.append({"key": k, "kind": st.kind, "floor": st.floor, "layout": st.layout, "who": st.occupied,
			"computer": st.computer, "rooms": st.rooms, "awards": st.awards})
		st.root.queue_free()
	_studios.clear()
	for e in entries:
		_build_studio(e)
	_activate(active)
	_show_floors()


# ---------------------------------------------------------------- build mode

## The point on the floor under a screen position, or Vector3.INF.
func floor_point(screen_pos: Vector2) -> Vector3:
	if camera == null:
		return Vector3.INF
	var origin := camera.project_ray_origin(screen_pos)
	var dir := camera.project_ray_normal(screen_pos)
	if abs(dir.y) < 0.0001:
		return Vector3.INF
	var floor_y: float = _root.global_position.y if _root != null and is_instance_valid(_root) else 0.0
	var t_hit := (floor_y - origin.y) / dir.y
	if t_hit < 0.0:
		return Vector3.INF
	return origin + dir * t_hit


func _see_through(node: Node, color: Color) -> void:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.no_depth_test = false
	for mi in node.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			mi.set_surface_override_material(i, null)
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Shows a see-through preview of an item where it would go: green if it
## fits, red if not. Pass "" to hide it.
func set_ghost(item: String, pos: Vector3, rot: int, ok: bool, size := Vector2.ZERO) -> void:
	if _ghost != null:
		_ghost.queue_free()
		_ghost = null
	if item == "" or _root == null:
		return
	_ghost_mode = true
	_ghost = _build_item(item, 0)
	_ghost_mode = false
	var color := Color(0.35, 0.9, 0.5, 0.45) if ok else Color(1.0, 0.35, 0.3, 0.45)
	if size != Vector2.ZERO:
		_box(Vector3(size.x, 0.02, size.y), Vector3(0, 0.01, 0), _mat(Color.WHITE), _ghost, 0.0)
	_see_through(_ghost, color)
	_ghost.position = Vector3(pos.x, 0.0, pos.z)
	_ghost.rotation_degrees.y = -90.0 * rot
	_root.add_child(_ghost)


## Outlines a footprint [min_x, min_z, max_x, max_z] on the floor; empty hides it.
func set_selection(rect: Array) -> void:
	if _select_box != null:
		_select_box.queue_free()
		_select_box = null
	if rect.is_empty() or _root == null:
		return
	var size := Vector3(float(rect[2]) - float(rect[0]), 0.03, float(rect[3]) - float(rect[1]))
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(1.0, 0.85, 0.3, 0.5)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_select_box = _box(size, Vector3((float(rect[0]) + float(rect[2])) / 2.0, 0.02, (float(rect[1]) + float(rect[3])) / 2.0), m, _root, 0.0)


# ---------------------------------------------------------------- office

## A bright rented office: plaster walls, a warm wooden floor, tall windows
## along the back and pendant lights. Furniture comes from the layout.
func _build_office_room(floor_no: int = 1) -> void:
	# 14 x 10 m floor: big enough for two or three rooms.
	# Slate carpet: reads clearly against the white desks and pale walls.
	var floor_mat := _tex_mat("wood_table_worn", 1.2, Color("8794a8"))
	var wall := _tex_mat("painted_plaster_wall", 2.0, Color("eee6d8"), true)
	var wall_side := _tex_mat("painted_plaster_wall", 2.0, Color("e2d6c3"), true)
	var cap := _mat(Color("3fa7a0"), 0.5)
	var trim := _mat(Color("8a6a4c"), 0.6)
	_box(Vector3(14.2, 0.24, 10.2), Vector3(0, -0.12, 0), floor_mat, _root, 0.06)
	_box(Vector3(14.4, 3, 0.2), Vector3(0, 1.5, -5.05), wall, _root, 0.02)
	_box(Vector3(0.2, 3, 10.4), Vector3(-7.05, 1.5, 0), wall_side, _root, 0.02)
	_box(Vector3(14.44, 0.06, 0.24), Vector3(0, 3.02, -5.05), cap, _root, 0.02)
	_box(Vector3(0.24, 0.06, 10.44), Vector3(-7.05, 3.02, 0), cap, _root, 0.02)
	_box(Vector3(14.2, 0.14, 0.04), Vector3(0, 0.07, -4.93), trim, _root, 0.01)
	_box(Vector3(0.04, 0.14, 10.2), Vector3(-6.93, 0.07, 0), trim, _root, 0.01)

	# Four tall windows in the back wall.
	var frame := _mat(Color("f4f1ea"), 0.5)
	for x in [-4.6, -0.6, 2.6, 5.4]:
		if _back_wall_taken(x, 0.9):
			continue
		_box(Vector3(1.8, 1.7, 0.12), Vector3(x, 1.65, -4.93), frame, _root, 0.03)
		_box(Vector3(1.6, 1.5, 0.13), Vector3(x, 1.65, -4.925), _glow(Color("cfe9ff"), 1.1), _root, 0.0)
		_box(Vector3(0.05, 1.5, 0.14), Vector3(x, 1.65, -4.92), frame, _root, 0.01)
		_box(Vector3(1.6, 0.05, 0.14), Vector3(x, 1.65, -4.92), frame, _root, 0.01)
		var beam := SpotLight3D.new()
		beam.position = Vector3(x, 2.3, -4.45)
		beam.rotation_degrees = Vector3(-55, 0, 0)
		beam.light_color = Color("ffe8c4")
		beam.light_energy = 0.8
		beam.spot_range = 5.5
		beam.spot_angle = 30.0
		_root.add_child(beam)

	# Front door on the side wall, near the front corner (a lift on the floors
	# above), and a clock.
	if floor_no <= 1:
		_box(Vector3(0.1, 2.15, 1.0), Vector3(-6.93, 1.075, 3.6), _mat(Color("7fa7c9"), 0.5), _root, 0.03)
		_sphere(0.04, Vector3(-6.85, 1.05, 3.25), _mat(Color("c9b26b"), 0.3, 0.8))
	else:
		var steel := _mat(Color("b8bec7"), 0.35, 0.7)
		_box(Vector3(0.08, 2.3, 1.5), Vector3(-6.92, 1.15, 3.6), _mat(Color("5d6672"), 0.5), _root, 0.02)
		_box(Vector3(0.1, 2.1, 0.66), Vector3(-6.9, 1.05, 3.26), steel, _root, 0.01)
		_box(Vector3(0.1, 2.1, 0.66), Vector3(-6.9, 1.05, 3.94), steel, _root, 0.01)
		_box(Vector3(0.06, 0.22, 0.12), Vector3(-6.92, 1.2, 4.55), _mat(Color("2f3a4a"), 0.5), _root, 0.01)
		_sphere(0.025, Vector3(-6.88, 1.24, 4.55), _glow(Color("ffd27a"), 2.0))
	# The floor number, painted on the side wall.
	if floor_no >= 1:
		var num := Label3D.new()
		num.text = str(floor_no)
		num.text = "FLOOR %d" % floor_no
		num.font_size = 72
		num.pixel_size = 0.005
		num.modulate = Color("8c9bb0")
		num.position = Vector3(-5.6, 2.7, -4.93)
		_root.add_child(num)
	_prop("wall_clock", Vector3(0.9, 2.65, -4.94))

	_build_office_shell()

	# Soft ceiling light over the floor (the ceiling itself is cut away).
	for x in [-4.0, 0.0, 4.0]:
		for z in [-2.0, 2.2]:
			var lamp := OmniLight3D.new()
			lamp.position = Vector3(x, 2.8, z)
			lamp.light_color = Color("ffe0b0")
			lamp.light_energy = 0.6
			lamp.omni_range = 5.5
			lamp.omni_attenuation = 1.4
			lamp.shadow_enabled = false
			_root.add_child(lamp)


## The front and right outer walls of an office floor, with a band of
## windows, plus the slab edge. Hidden while this floor is the one on screen.
func _build_office_shell() -> void:
	_shell = Node3D.new()
	_shell.name = "Shell"
	_shell.visible = false
	_root.add_child(_shell)
	var outer := _mat(Color("e9e1d3"), 0.85)
	var band := _mat(Color("3fa7a0"), 0.5)
	var glass := _mat(Color("a9c6dc"), 0.15, 0.2)
	var frame := _mat(Color("f4f1ea"), 0.5)
	var h := FLOOR_H
	# Front wall (z = +5) and right wall (x = +7), floor to the next slab.
	_box(Vector3(14.4, h, 0.2), Vector3(0, h / 2.0 - 0.24, 5.05), outer, _shell, 0.02)
	_box(Vector3(0.2, h, 10.4), Vector3(7.05, h / 2.0 - 0.24, 0), outer, _shell, 0.02)
	# A dark band at slab level marks each storey.
	_box(Vector3(14.44, 0.3, 0.24), Vector3(0, -0.1, 5.05), band, _shell, 0.01)
	_box(Vector3(0.24, 0.3, 10.44), Vector3(7.05, -0.1, 0), band, _shell, 0.01)
	# Windows on the outside faces.
	for x in [-5.2, -2.6, 0.0, 2.6, 5.2]:
		_box(Vector3(1.9, 1.5, 0.06), Vector3(x, 1.55, 5.17), frame, _shell, 0.01)
		_box(Vector3(1.7, 1.3, 0.07), Vector3(x, 1.55, 5.18), glass, _shell, 0.0)
	for z in [-3.0, 0.0, 3.0]:
		_box(Vector3(0.06, 1.5, 1.9), Vector3(7.17, 1.55, z), frame, _shell, 0.01)
		_box(Vector3(0.07, 1.3, 1.7), Vector3(7.18, 1.55, z), glass, _shell, 0.0)


# ---------------------------------------------------------------- rooms, walls, wall items

## True if a poster or awards wall hangs on the office's back wall within
## `half` metres of x: the window there is bricked up so the item has a wall.
func _back_wall_taken(x: float, half: float) -> bool:
	if db == null:
		return false
	var back: float = float(db.rooms[kind].bounds[1])
	for f in layout:
		var item: Dictionary = db.furniture_item(f.item)
		if not item.get("wall", false) or int(f.rot) % 4 != 0:
			continue
		if abs(float(f.z) - float(item.d) / 2.0 - back) > 0.06:
			continue
		if abs(float(f.x) - x) < half + float(item.w) / 2.0:
			return true
	return false


func _poster_on(holder: Node3D, pos: Vector3, bg: Color, fg: Color, title: String) -> void:
	var p := Node3D.new()
	p.position = pos
	holder.add_child(p)
	_box(Vector3(0.7, 0.95, 0.015), Vector3.ZERO, _mat(bg, 0.7), p, 0.005)
	_sphere(0.16, Vector3(0, 0.12, 0.01), _mat(fg, 0.5), p).scale = Vector3(1, 1, 0.1)
	var label := Label3D.new()
	label.text = title
	label.font_size = 40
	label.pixel_size = 0.0027
	label.modulate = fg
	label.position = Vector3(0, -0.3, 0.012)
	p.add_child(label)


## A wooden board with a framed plaque for each award won (up to eight).
func _build_awards(holder: Node3D) -> void:
	_box(Vector3(1.5, 0.95, 0.03), Vector3(0, 1.75, -0.02), _mat(Color("6b4a30"), 0.6), holder, 0.01)
	var title := Label3D.new()
	title.text = "AWARDS"
	title.font_size = 36
	title.pixel_size = 0.003
	title.position = Vector3(0, 2.13, 0.0)
	title.modulate = Color("f2d27a")
	holder.add_child(title)
	var list: Array = awards if not _ghost_mode else []
	for i in min(list.size(), 8):
		var a: Dictionary = list[i]
		var x: float = -0.54 + (i % 4) * 0.36
		var y: float = 1.88 - (i / 4) * 0.38
		var gold: bool = a.kind == "Critics' Choice"
		_box(Vector3(0.3, 0.3, 0.02), Vector3(x, y, 0.0), _mat(Color("2b2b2b"), 0.4), holder, 0.005)
		_box(Vector3(0.24, 0.24, 0.022), Vector3(x, y, 0.002), _mat(Color("f0d27a") if gold else Color("cfd6de"), 0.3, 0.7), holder, 0.004)
		var l := Label3D.new()
		l.text = str(a.game).substr(0, 12)
		l.font_size = 22
		l.pixel_size = 0.0022
		l.position = Vector3(x, y - 0.08, 0.016)
		l.modulate = Color("3a2a10")
		holder.add_child(l)
	if list.is_empty() and not _ghost_mode:
		var e := Label3D.new()
		e.text = "Win awards to fill this wall"
		e.font_size = 24
		e.pixel_size = 0.0025
		e.position = Vector3(0, 1.75, 0.0)
		e.modulate = Color("e8dcc8")
		holder.add_child(e)


## Walls around a room. Like a dollhouse cutaway, the back and left walls are
## full height (posters and awards hang there) and the walls facing the
## camera are kept low, with a doorway in the front wall.
func _build_room_walls(room: Dictionary) -> void:
	var r: Array = room.rect
	var wall := _tex_mat("painted_plaster_wall", 2.0, Color("f1eadf"), true)
	var low := _mat(Color("d9c7ab"), 0.6)
	var cap := _mat(Color("8a6a4c"), 0.5)
	var t := 0.1
	var h := 2.4
	var lh := 0.55
	var w: float = r[2] - r[0]
	var d: float = r[3] - r[1]
	# Back wall (min z) and left wall (min x): full height, outside the room.
	# Where the room meets the office's own wall, that wall already stands.
	var bounds: Array = db.rooms[kind].bounds if db != null else [-99, -99, 99, 99]
	if abs(r[1] - float(bounds[1])) > 0.06:
		_box(Vector3(w + t, h, t), Vector3((r[0] + r[2]) / 2.0, h / 2.0, r[1] - t / 2.0), wall, _root, 0.01)
		_box(Vector3(w + t, 0.04, t + 0.02), Vector3((r[0] + r[2]) / 2.0, h, r[1] - t / 2.0), cap, _root, 0.005)
	if abs(r[0] - float(bounds[0])) > 0.06:
		_box(Vector3(t, h, d), Vector3(r[0] - t / 2.0, h / 2.0, (r[1] + r[3]) / 2.0), wall, _root, 0.01)
		_box(Vector3(t + 0.02, 0.04, d), Vector3(r[0] - t / 2.0, h, (r[1] + r[3]) / 2.0), cap, _root, 0.005)
	# Right wall (max x): low.
	_box(Vector3(t, lh, d + t), Vector3(r[2] + t / 2.0, lh / 2.0, (r[1] + r[3]) / 2.0 + t / 2.0), low, _root, 0.01)
	# Front wall (max z): low, with the doorway gap.
	var mid: float = (r[0] + r[2]) / 2.0
	var half: float = float(db.studio_rules.door_width) / 2.0 if db != null else 0.5
	var left_len: float = mid - half - r[0]
	var right_len: float = r[2] - (mid + half)
	_box(Vector3(left_len + t, lh, t), Vector3(r[0] - t + (left_len + t) / 2.0, lh / 2.0, r[3] + t / 2.0), low, _root, 0.01)
	_box(Vector3(right_len + t, lh, t), Vector3(mid + half + (right_len + t) / 2.0, lh / 2.0, r[3] + t / 2.0), low, _root, 0.01)
	# A sign over the doorway with the room's name.
	var rt := _room_type(room.type)
	var sign := Label3D.new()
	sign.text = str(rt.get("name", room.type)).to_upper()
	sign.font_size = 48
	sign.pixel_size = 0.004
	sign.outline_size = 8
	sign.modulate = Color.WHITE
	sign.outline_modulate = Color(rt.get("color", "888888")).darkened(0.4)
	sign.position = Vector3(mid, lh + 0.18, r[3] + t / 2.0 + 0.01)
	_root.add_child(sign)
	_signs.append(sign)


func _room_type(id: String) -> Dictionary:
	if db == null:
		return {}
	return db.room_type(id)


## Build-mode overlay: a tinted area with an outline and the room's name.
func _build_room_overlay(room: Dictionary) -> void:
	var r: Array = room.rect
	var rt := _room_type(room.type)
	var c := Color(str(rt.get("color", "888888")))
	var fill := StandardMaterial3D.new()
	fill.albedo_color = Color(c, 0.35)
	fill.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fill.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_box(Vector3(r[2] - r[0], 0.01, r[3] - r[1]), Vector3((r[0] + r[2]) / 2.0, 0.015, (r[1] + r[3]) / 2.0), fill, _overlay_root, 0.0)
	var edge := StandardMaterial3D.new()
	edge.albedo_color = c
	edge.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for e in [[r[0], r[1], r[2], r[1] + 0.06], [r[0], r[3] - 0.06, r[2], r[3]], [r[0], r[1], r[0] + 0.06, r[3]], [r[2] - 0.06, r[1], r[2], r[3]]]:
		_box(Vector3(e[2] - e[0], 0.012, e[3] - e[1]), Vector3((e[0] + e[2]) / 2.0, 0.02, (e[1] + e[3]) / 2.0), edge, _overlay_root, 0.0)
	var l := Label3D.new()
	l.text = str(rt.get("name", room.type)).to_upper()
	l.font_size = 64
	l.pixel_size = 0.006
	l.outline_size = 10
	l.outline_modulate = Color(0, 0, 0, 0.5)
	l.rotation_degrees = Vector3(-90, 0, 0)
	l.position = Vector3((r[0] + r[2]) / 2.0, 0.05, r[3] - 0.45)
	_overlay_root.add_child(l)


## Preview of a room being marked: a tinted rectangle, or nothing.
func set_room_ghost(rect: Array, color: Color) -> void:
	var old := _root.get_node_or_null("RoomGhost") if _root != null else null
	if old != null:
		old.queue_free()
		_root.remove_child(old)
	if rect.is_empty() or _root == null:
		return
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(color, 0.4)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var g := _box(Vector3(max(rect[2] - rect[0], 0.05), 0.02, max(rect[3] - rect[1], 0.05)), Vector3((rect[0] + rect[2]) / 2.0, 0.03, (rect[1] + rect[3]) / 2.0), m, _root, 0.0)
	g.name = "RoomGhost"
