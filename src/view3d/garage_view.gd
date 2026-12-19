extends Node3D
## 3D view of the 1972 garage studio. The furniture and props are CC0 models
## from Poly Haven and the floor, walls, door, rug and workbench use Poly Haven
## CC0 textures (see assets/polyhaven/README.md). The people are CC0
## low-poly placeholders by Quaternius (see assets/quaternius/README.md).
## The window, the fridge and the posters are still built in code.
##
## Camera: orthographic at the isometric angle. Q/E or right-drag rotates,
## the mouse wheel zooms. set_staff(count) shows people at desks.
## set_working(on) is kept for the game screen; the placeholder people have
## no typing animation yet, so it changes nothing on screen for now.

const MODELS := "res://assets/polyhaven/models/%s/%s_1k.gltf"
const TEXTURES := "res://assets/polyhaven/textures/%s/%s_%s_1k.jpg"
## Each model's size in metres as Poly Haven lists it (width, height, depth).
## Models are scaled to match, because a few files are not modelled in metres.
const SIZES := {
	"steel_frame_shelves_01": Vector3(1.097, 2.141, 0.502),
}

## Heights of the boards of the steel shelves, measured from the model.
const SHELF_LEVELS := [0.12, 0.625, 1.13, 1.64]
const DESK_SPOTS := [Vector3(-1.55, 0, -0.95), Vector3(-1.55, 0, 1.25), Vector3(1.35, 0, 1.15)]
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
var t := 0.0
var _dragging := false

var _mats := {}
var _meshes := {}
var _noise_cache := {}


func _ready() -> void:
	# More shadow samples: the default soft filter shows grain on some drivers.
	RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_HIGH)
	RenderingServer.positional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_HIGH)
	_build_environment()
	_build_room()
	_build_props()
	for i in DESK_SPOTS.size():
		_build_desk(DESK_SPOTS[i], i)
	set_staff(1)
	_build_camera()


# ---------------------------------------------------------------- public

func set_staff(count: int) -> void:
	for i in people.size():
		people[i].visible = i < count
		screens[i].visible = i < count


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
		m.normal_texture = load(TEXTURES % [id, id, "nor_gl"])
		m.normal_scale = 0.3
		m.roughness = 0.85
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		m.uv1_scale = Vector3.ONE / real_size
		_mats[key] = m
		return m
	if not paint:
		m.albedo_texture = load(TEXTURES % [id, id, "diff"])
	m.normal_enabled = true
	m.normal_texture = load(TEXTURES % [id, id, "nor_gl"])
	var arm: Texture2D = load(TEXTURES % [id, id, "arm"])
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
func _prop(id: String, pos: Vector3, yaw_deg := 0.0, parent: Node3D = self, size_mult := 1.0) -> Node3D:
	var scene: PackedScene = load(MODELS % [id, id])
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


func _box(size: Vector3, pos: Vector3, mat: Material, parent: Node3D = self, radius := 0.03) -> MeshInstance3D:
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


func _cyl(r_top: float, r_bottom: float, height: float, pos: Vector3, mat: Material, parent: Node3D = self, sides := 24) -> MeshInstance3D:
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


func _sphere(radius: float, pos: Vector3, mat: Material, parent: Node3D = self) -> MeshInstance3D:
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


func _capsule(radius: float, height: float, pos: Vector3, mat: Material, parent: Node3D = self) -> MeshInstance3D:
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
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("2a3140") if STYLE == "clean" else Color("161b24")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("b4bccb")
	env.ambient_light_energy = 0.45
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.5 if STYLE == "clean" else 1.45
	# Ambient occlusion only on the Forward+ renderer: on Compatibility (OpenGL)
	# it showed visible grain in tests.
	var fplus := RenderingServer.get_current_rendering_method() == "forward_plus"
	env.ssao_enabled = fplus
	env.ssao_radius = 0.6
	env.ssao_intensity = 2.5
	# Forward+ only: bounced light (SSIL + SDFGI) and screen-space reflections,
	# so light from the window and screens spills onto nearby surfaces.
	env.ssil_enabled = fplus
	env.ssil_radius = 3.0
	env.ssil_intensity = 1.2
	env.sdfgi_enabled = fplus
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
	env.adjustment_saturation = 1.05 if STYLE == "clean" else 1.08
	env.adjustment_contrast = 0.97 if STYLE == "clean" else 1.05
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
	sun.directional_shadow_max_distance = 30.0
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
	var floor_mat := _tex_mat("concrete_floor_worn_001", 3.0, Color("d8d2c8") if STYLE != "clean" else Color("c9bfb0"))
	var wall := _tex_mat("concrete_block_wall", 2.0, Color("e6d8bd"), true)
	var wall_side := _tex_mat("concrete_block_wall", 2.0, Color("dccbaf"), true)
	var cap := _tex_mat("painted_plaster_wall", 2.0, Color("4a4f58"))
	var trim := _mat(Color("6f5a44"), 0.6, 0.0, 0.0, true)
	var door_mat := _tex_mat("painted_metal_shutter", 1.2, Color("c4503c") if STYLE != "clean" else Color("d9705a"))
	var steel := _mat(Color("8b939c"), 0.35, 0.8)

	# Slab, painted parking line and an oil stain.
	_box(Vector3(8, 0.24, 6), Vector3(0, -0.12, 0), floor_mat, self, 0.06)
	_box(Vector3(0.08, 0.005, 3.6), Vector3(3.05, 0.003, 0.6), _mat(Color("e3c548"), 0.5), self, 0.0)
	var stain := _cyl(0.5, 0.5, 0.004, Vector3(2.4, 0.003, -1.6), _mat(Color("3a3734"), 0.15, 0.2))
	stain.scale = Vector3(1.4, 1, 0.8)

	# Cutaway walls of painted cinder block with a dark cap, like a model kit.
	_box(Vector3(8.2, 3, 0.2), Vector3(0, 1.5, -3.1), wall, self, 0.02)
	_box(Vector3(0.2, 3, 6.2), Vector3(-4.1, 1.5, 0), wall_side, self, 0.02)
	_box(Vector3(8.24, 0.06, 0.24), Vector3(0, 3.02, -3.1), cap, self, 0.02)
	_box(Vector3(0.24, 0.06, 6.24), Vector3(-4.1, 3.02, 0), cap, self, 0.02)
	_box(Vector3(8, 0.14, 0.04), Vector3(0, 0.07, -2.98), trim, self, 0.01)
	_box(Vector3(0.04, 0.14, 6), Vector3(-3.98, 0.07, 0), trim, self, 0.01)

	# Roll-up door in painted steel, on rails.
	for i in 7:
		_box(Vector3(3.0, 0.33, 0.07), Vector3(2.2, 0.22 + i * 0.36, -2.97), door_mat, self, 0.03)
	for x in [0.62, 3.78]:
		_box(Vector3(0.1, 2.75, 0.1), Vector3(x, 1.375, -2.95), steel, self, 0.02)
	_box(Vector3(0.5, 0.05, 0.05), Vector3(2.2, 0.5, -2.92), steel, self, 0.02)

	# Window with a glowing sky pane and a sunbeam through it.
	var frame := _mat(Color("5d4630"), 0.6, 0.0, 0.3, true)
	_box(Vector3(0.12, 1.0, 1.5), Vector3(-3.98, 1.9, 1.6), frame, self, 0.03)
	_box(Vector3(0.13, 0.82, 1.32), Vector3(-3.975, 1.9, 1.6), _glow(Color("bfe3ff"), 1.2), self, 0.0)
	_box(Vector3(0.14, 0.05, 1.32), Vector3(-3.97, 1.9, 1.6), frame, self, 0.01)
	_box(Vector3(0.14, 0.82, 0.05), Vector3(-3.97, 1.9, 1.6), frame, self, 0.01)
	var beam := SpotLight3D.new()
	beam.position = Vector3(-3.6, 2.2, 1.6)
	beam.rotation_degrees = Vector3(-40, -90, 0)
	beam.light_color = Color("ffe2b5")
	beam.light_energy = 2.0
	beam.spot_range = 6.0
	beam.spot_angle = 28.0
	beam.shadow_enabled = false
	add_child(beam)

	# Posters for fictional games of the era, a clock and a dartboard.
	_poster(Vector3(0.05, 2.05, -2.99), Color("1f3a5f"), Color("f2b134"), "STAR LANCER")
	_poster(Vector3(-3.99, 1.85, 0.05), Color("5f1f3a"), Color("6fe0c8"), "MAZE RUNNER", true)
	_prop("wall_clock", Vector3(-1.05, 2.4, -2.99))
	_prop("dartboard", Vector3(-2.6, 1.4, -2.99))

	# Industrial lamp hanging over the desks, glowing.
	_prop("hanging_industrial_lamp", Vector3(0.9, 1.95, -0.3), 0.0, self, 0.78)
	_sphere(0.05, Vector3(0.9, 2.0, -0.3), _glow(Color("ffe4ae"), 4.0))
	var lamp := OmniLight3D.new()
	lamp.position = Vector3(0.9, 1.85, -0.3)
	lamp.light_color = Color("ffcf8a")
	lamp.light_energy = 2.2
	lamp.omni_range = 6.0
	lamp.omni_attenuation = 1.4
	add_child(lamp)


func _poster(pos: Vector3, bg: Color, fg: Color, title: String, side := false) -> void:
	var p := Node3D.new()
	p.position = pos
	if side:
		p.rotation_degrees.y = 90.0
	add_child(p)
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
	_box(Vector3(0.85, 0.08, 2.3), Vector3(-3.55, 0.9, -1.7), bench_top, self, 0.02)
	for z in [-2.75, -0.65]:
		_box(Vector3(0.75, 0.86, 0.08), Vector3(-3.55, 0.43, z), dark_wood, self, 0.015)
	_box(Vector3(0.8, 0.04, 2.1), Vector3(-3.55, 0.25, -1.7), dark_wood, self, 0.01)
	_box(Vector3(0.03, 1.0, 2.1), Vector3(-3.98, 1.78, -1.7), pegboard, self, 0.01)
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
	_prop("metal_tool_chest", Vector3(3.35, 0.965, -0.95), -90.0, self, 0.85)
	for i in 3:
		var tyre := _prop("old_tyre", Vector3(3.4, 0.08 + i * 0.165, 2.4 + i * 0.03), 0.0)
		tyre.rotation_degrees = Vector3(90, 0, i * 25.0)
		tyre.position.y = 0.3 + i * 0.165
	_prop("ladder_sectioned_01", Vector3(-3.82, 0, 2.7), 90.0).rotation_degrees.z = -8.0

	# Reading corner by the window: armchair, plant and a fridge for late nights.
	_prop("modern_arm_chair_01", Vector3(-3.2, 0, 1.85), 115.0)
	_prop("potted_plant_01", Vector3(-3.6, 0, 0.75))
	var steel := _mat(Color("8b939c"), 0.35, 0.8)
	_box(Vector3(0.72, 1.45, 0.7), Vector3(0.05, 0.725, -2.62), _mat(Color("ece6d6"), 0.3, 0.05), self, 0.08)
	_box(Vector3(0.04, 0.4, 0.04), Vector3(0.33, 1.05, -2.25), steel, self, 0.015)

	# Rug under the desks.
	_box(Vector3(4.2, 0.02, 3.6), Vector3(-0.45, 0.012, 0.15), _tex_mat("dirty_carpet", 0.6, Color("c9725f") if STYLE != "clean" else Color("c98b74")), self, 0.01)


func _build_desk(pos: Vector3, index: int) -> void:
	var desk := Node3D.new()
	desk.position = pos
	# Turned so the person sits side-on to the camera and you see them work.
	desk.rotation_degrees.y = -90.0
	add_child(desk)
	var beige := _mat(Color("ddd2b6"), 0.5, 0.0, 0.05)

	# Steel office desk with a TV set wired up as the terminal and a keyboard.
	_prop("metal_office_desk", Vector3.ZERO, 0.0, desk)
	var top := 0.7875
	_prop("Television_01", Vector3(-0.15, top, -0.18), 0.0, desk, 0.8)
	# The screen faces the person, away from the camera, so its glow is shown
	# as green light spilling onto their face and the desk.
	var screen := Node3D.new()
	screen.position = Vector3(-0.24, top + 0.19, 0.03)
	desk.add_child(screen)
	_box(Vector3(0.26, 0.2, 0.01), Vector3.ZERO, _glow(Color("4dff8f"), 1.6), screen, 0.0)
	var spill := OmniLight3D.new()
	spill.position = Vector3(0, 0, 0.12)
	spill.light_color = Color("4dff8f")
	spill.light_energy = 0.6
	spill.omni_range = 1.1
	screen.add_child(spill)
	screens.append(screen)
	var kb := _box(Vector3(0.52, 0.045, 0.19), Vector3(-0.15, top + 0.025, 0.25), beige, desk, 0.02)
	kb.rotation_degrees.x = 4.0
	for row in 3:
		_box(Vector3(0.46, 0.012, 0.035), Vector3(-0.15, top + 0.05, 0.2 + row * 0.045), _mat(Color("6b665c"), 0.6), desk, 0.005)
	_cyl(0.045, 0.04, 0.1, Vector3(0.45, top + 0.05, 0.15), _mat(Color("c0392b"), 0.3), desk)
	if index == 0:
		_prop("stationery_supplies", Vector3(0.7, top, -0.15), 10.0, desk)
	elif index == 1:
		_prop("office_notepads", Vector3(0.55, top, 0.05), 0.0, desk, 0.45)

	# Plastic school chair.
	_prop("SchoolChair_01", Vector3(-0.15, 0, 0.78), 180.0, desk)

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
	cam_pivot.position = Vector3(-0.3, 0.6, 0.2)
	add_child(cam_pivot)
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = zoom
	camera.near = 0.1
	camera.far = 100.0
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


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_Q:
			set_yaw(target_yaw - 40.0)
		elif event.keycode == KEY_E:
			set_yaw(target_yaw + 40.0)
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom = clamp(zoom - 0.6, 5.0, 14.0)
			_place_camera()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom = clamp(zoom + 0.6, 5.0, 14.0)
			_place_camera()
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			_dragging = event.pressed
	elif event is InputEventMouseMotion and _dragging:
		set_yaw(target_yaw - event.relative.x * 0.3, true)
