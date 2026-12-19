extends Node3D
## 3D view of the 1972 garage studio: a stylised but modern look with rounded
## (bevelled) shapes, physically based materials with procedural surface detail,
## soft ambient occlusion, glow and warm practical lights. Built in code with no
## imported art, so it stands in for real models until they exist.
##
## Camera: orthographic at the isometric angle. Q/E or right-drag rotates,
## the mouse wheel zooms. set_staff(count) shows people at desks;
## set_working(true) makes them type.

const DESK_SPOTS := [Vector3(-1.3, 0, -1.2), Vector3(-1.3, 0, 0.45), Vector3(1.05, 0, 1.05)]
const SHIRTS := [Color("e0703f"), Color("3f7fe0"), Color("4fb878")]
const SKIN := [Color("e3b58e"), Color("8f5c3c"), Color("f2cdb0")]
const HAIR := [Color("3a2a20"), Color("d9b45a"), Color("1e1a18")]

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
	env.background_color = Color("161b24")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("8ea3c8")
	env.ambient_light_energy = 0.45
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.0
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
		env.ambient_light_energy = 0.3
	env.glow_enabled = true
	env.glow_intensity = 0.6
	env.glow_bloom = 0.05
	env.glow_hdr_threshold = 1.1
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.08
	env.adjustment_contrast = 1.05
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	# Late-afternoon sun slanting in, warm against the cool ambient light.
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42, 35, 0)
	sun.light_color = Color("ffd8a8")
	sun.light_energy = 0.75
	sun.shadow_enabled = true
	sun.shadow_blur = 1.0
	sun.directional_shadow_max_distance = 30.0
	add_child(sun)


func _build_room() -> void:
	var concrete := _mat(Color("9a968f"), 0.85, 0.0, 0.25, false, 0.18)
	var plaster := _mat(Color("e4d6bf"), 0.95, 0.0, 0.15, false, 0.05)
	var plaster_side := _mat(Color("d9c9b0"), 0.95, 0.0, 0.15, false, 0.05)
	var trim := _mat(Color("6f5a44"), 0.6, 0.0, 0.0, true)
	var door_mat := _mat(Color("9c3d2f"), 0.45, 0.35, 0.05)
	var steel := _mat(Color("8b939c"), 0.35, 0.8)

	# Slab, painted parking line and an oil stain.
	_box(Vector3(8, 0.24, 6), Vector3(0, -0.12, 0), concrete, self, 0.06)
	_box(Vector3(0.08, 0.005, 4.4), Vector3(2.6, 0.003, 0.4), _mat(Color("e3c548"), 0.5), self, 0.0)
	var stain := _cyl(0.5, 0.5, 0.004, Vector3(2.0, 0.003, 1.8), _mat(Color("4a4744"), 0.15, 0.2))
	stain.scale = Vector3(1.4, 1, 0.8)

	# Cutaway walls with a darker cap on top, like a model kit.
	_box(Vector3(8.2, 3, 0.2), Vector3(0, 1.5, -3.1), plaster, self, 0.02)
	_box(Vector3(0.2, 3, 6.2), Vector3(-4.1, 1.5, 0), plaster_side, self, 0.02)
	_box(Vector3(8.24, 0.06, 0.24), Vector3(0, 3.02, -3.1), _mat(Color("3b3f47"), 0.7), self, 0.02)
	_box(Vector3(0.24, 0.06, 6.24), Vector3(-4.1, 3.02, 0), _mat(Color("3b3f47"), 0.7), self, 0.02)
	_box(Vector3(8, 0.14, 0.04), Vector3(0, 0.07, -2.98), trim, self, 0.01)
	_box(Vector3(0.04, 0.14, 6), Vector3(-3.98, 0.07, 0), trim, self, 0.01)

	# Sectional roll-up door: rounded steel panels with a slight sheen.
	for i in 7:
		_box(Vector3(3.0, 0.33, 0.07), Vector3(2.2, 0.22 + i * 0.36, -2.97), door_mat, self, 0.03)
	for x in [0.62, 3.78]:
		_box(Vector3(0.1, 2.75, 0.1), Vector3(x, 1.375, -2.95), steel, self, 0.02)
	_box(Vector3(0.5, 0.05, 0.05), Vector3(2.2, 0.5, -2.92), steel, self, 0.02)

	# Window with a glowing sky pane and a sunbeam through it.
	var frame := _mat(Color("5d4630"), 0.6, 0.0, 0.3, true)
	_box(Vector3(0.12, 1.0, 1.5), Vector3(-3.98, 1.9, 1.2), frame, self, 0.03)
	_box(Vector3(0.13, 0.82, 1.32), Vector3(-3.975, 1.9, 1.2), _glow(Color("bfe3ff"), 1.2), self, 0.0)
	_box(Vector3(0.14, 0.05, 1.32), Vector3(-3.97, 1.9, 1.2), frame, self, 0.01)
	_box(Vector3(0.14, 0.82, 0.05), Vector3(-3.97, 1.9, 1.2), frame, self, 0.01)
	var beam := SpotLight3D.new()
	beam.position = Vector3(-3.6, 2.2, 1.2)
	beam.rotation_degrees = Vector3(-40, -90, 0)
	beam.light_color = Color("ffe2b5")
	beam.light_energy = 2.0
	beam.spot_range = 6.0
	beam.spot_angle = 28.0
	beam.shadow_enabled = false
	add_child(beam)

	# Posters for fictional games of the era.
	_poster(Vector3(-0.2, 1.95, -2.99), Color("1f3a5f"), Color("f2b134"), "STAR LANCER")
	_poster(Vector3(-3.99, 1.85, -0.08), Color("5f1f3a"), Color("6fe0c8"), "MAZE RUNNER", true)

	# Hanging lamp over the desks, glowing.
	_cyl(0.008, 0.008, 0.85, Vector3(-0.6, 2.58, 0.0), _mat(Color("222222"), 0.5))
	_cyl(0.07, 0.34, 0.26, Vector3(-0.6, 2.05, 0.0), _mat(Color("2c6a58"), 0.35, 0.4))
	_sphere(0.08, Vector3(-0.6, 1.93, 0.0), _glow(Color("ffe4ae"), 4.0))
	var lamp := OmniLight3D.new()
	lamp.position = Vector3(-0.6, 1.75, 0.0)
	lamp.light_color = Color("ffcf8a")
	lamp.light_energy = 1.3
	lamp.omni_range = 4.5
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
	var wood := _mat(Color("8d5b34"), 0.6, 0.0, 0.35, true, 0.2)
	var dark_wood := _mat(Color("5f3d23"), 0.6, 0.0, 0.35, true, 0.15)
	var steel := _mat(Color("8b939c"), 0.35, 0.8)
	var cardboard := [_mat(Color("c69a5c"), 0.9, 0.0, 0.1), _mat(Color("b5884d"), 0.9, 0.0, 0.1), _mat(Color("d5b07a"), 0.9, 0.0, 0.1)]

	# Workbench with pegboard and tools.
	_box(Vector3(0.85, 0.08, 2.3), Vector3(-3.55, 0.9, -1.65), wood, self, 0.02)
	for z in [-2.7, -0.6]:
		_box(Vector3(0.75, 0.86, 0.08), Vector3(-3.55, 0.43, z), dark_wood, self, 0.015)
	_box(Vector3(0.03, 1.0, 2.1), Vector3(-3.98, 1.78, -1.65), _mat(Color("b8956a"), 0.9, 0.0, 0.2), self, 0.01)
	_box(Vector3(0.05, 0.42, 0.06), Vector3(-3.93, 1.9, -2.3), _mat(Color("b3392f"), 0.4, 0.1), self, 0.02)
	_box(Vector3(0.05, 0.08, 0.38), Vector3(-3.93, 1.6, -1.7), steel, self, 0.02)
	_box(Vector3(0.05, 0.5, 0.07), Vector3(-3.93, 1.82, -1.05), _mat(Color("2f6a9c"), 0.4, 0.1), self, 0.02)
	# Soldering station, oscilloscope glow and a box of parts on the bench.
	_box(Vector3(0.42, 0.22, 0.34), Vector3(-3.5, 1.05, -2.3), _mat(Color("39424d"), 0.5, 0.3), self, 0.03)
	_box(Vector3(0.02, 0.12, 0.18), Vector3(-3.28, 1.07, -2.3), _glow(Color("6cff9a"), 1.5), self, 0.0)
	_box(Vector3(0.32, 0.18, 0.26), Vector3(-3.55, 1.03, -1.2), cardboard[0], self, 0.02)

	# Steel shelving with storage boxes.
	for y in [0.05, 0.75, 1.45, 2.15]:
		_box(Vector3(1.6, 0.04, 0.5), Vector3(-1.2, y, -2.7), steel, self, 0.01)
	for x in [-1.98, -0.42]:
		for z in [-2.47, -2.93]:
			_box(Vector3(0.04, 2.2, 0.04), Vector3(x, 1.1, z), steel, self, 0.01)
	var k := 0
	for y in [0.28, 0.98, 1.68]:
		for x in [-1.7, -1.17, -0.7]:
			if (k * 7) % 5 != 3:
				var b := _box(Vector3(0.42, 0.42, 0.4), Vector3(x, y, -2.7), cardboard[k % 3], self, 0.02)
				b.rotation_degrees.y = (k * 13) % 9 - 4
			k += 1

	# Tyres, a fridge for late nights and a plant by the window.
	for i in 3:
		var torus := TorusMesh.new()
		torus.inner_radius = 0.18
		torus.outer_radius = 0.4
		torus.rings = 32
		torus.ring_segments = 12
		var tyre := MeshInstance3D.new()
		tyre.mesh = torus
		tyre.position = Vector3(3.3 + i * 0.03, 0.11 + i * 0.22, 2.4)
		tyre.material_override = _mat(Color("1f1f1f"), 0.75, 0.0, 0.4)
		add_child(tyre)
	_box(Vector3(0.72, 1.45, 0.7), Vector3(-3.5, 0.725, 2.4), _mat(Color("ece6d6"), 0.3, 0.05), self, 0.08)
	_box(Vector3(0.04, 0.4, 0.04), Vector3(-3.13, 1.05, 2.18), steel, self, 0.015)
	_cyl(0.16, 0.12, 0.3, Vector3(-3.6, 0.15, 0.25), _mat(Color("b4643c"), 0.7, 0.0, 0.2))
	for i in 7:
		var leaf := _sphere(0.13, Vector3(-3.6 + sin(i * 0.9) * 0.1, 0.42 + i * 0.06, 0.25 + cos(i * 1.7) * 0.1), _mat(Color("3f8a4c"), 0.6))
		leaf.scale = Vector3(0.7, 1.2, 0.7)

	# Rug under the desks.
	_box(Vector3(4.3, 0.02, 3.4), Vector3(-0.45, 0.01, 0.1), _mat(Color("7d3f3a"), 0.95, 0.0, 0.5), self, 0.01)
	_box(Vector3(4.0, 0.022, 3.1), Vector3(-0.45, 0.012, 0.1), _mat(Color("a5574a"), 0.95, 0.0, 0.5, false, 0.1), self, 0.01)


func _build_desk(pos: Vector3, index: int) -> void:
	var desk := Node3D.new()
	desk.position = pos
	# Turned so the person sits side-on to the camera and you see them work.
	desk.rotation_degrees.y = -90.0
	add_child(desk)
	var wood := _mat(Color("b07a48"), 0.55, 0.0, 0.3, true, 0.15)
	var metal := _mat(Color("3a3d42"), 0.4, 0.7)
	var beige := _mat(Color("ddd2b6"), 0.5, 0.0, 0.05)
	var dark := _mat(Color("1c1d1f"), 0.3)

	# Desk with a thick rounded top and tapered metal legs.
	_box(Vector3(1.45, 0.07, 0.8), Vector3(0, 0.75, 0), wood, desk, 0.03)
	for x in [-0.64, 0.64]:
		for z in [-0.32, 0.32]:
			_cyl(0.025, 0.018, 0.72, Vector3(x, 0.36, z), metal, desk, 12)

	# A 1970s terminal: rounded beige case, recessed glowing screen, keyboard.
	_box(Vector3(0.56, 0.46, 0.5), Vector3(0, 1.03, -0.12), beige, desk, 0.07)
	_box(Vector3(0.44, 0.34, 0.04), Vector3(0, 1.06, 0.13), dark, desk, 0.03)
	var screen := _box(Vector3(0.37, 0.27, 0.02), Vector3(0, 1.06, 0.15), _glow(Color("4dff8f"), 2.2), desk, 0.02)
	screens.append(screen)
	var kb := _box(Vector3(0.52, 0.045, 0.19), Vector3(0, 0.8, 0.22), beige, desk, 0.02)
	kb.rotation_degrees.x = 4.0
	for row in 3:
		_box(Vector3(0.46, 0.012, 0.035), Vector3(0, 0.83, 0.17 + row * 0.045), _mat(Color("6b665c"), 0.6), desk, 0.005)
	# Mug, papers and a floppy box.
	_cyl(0.045, 0.04, 0.1, Vector3(0.52, 0.84, 0.12), _mat(Color("c0392b"), 0.3), desk)
	_box(Vector3(0.24, 0.008, 0.3), Vector3(-0.46, 0.79, 0.1), _mat(Color("f4f1e8"), 0.9), desk, 0.0)
	_box(Vector3(0.14, 0.06, 0.14), Vector3(-0.5, 0.82, -0.2), _mat(Color("2b4a7a"), 0.5), desk, 0.01)

	# Office chair with a rounded seat and back on a star base.
	var chair := Node3D.new()
	chair.position = Vector3(0, 0, 0.78)
	desk.add_child(chair)
	var fabric := _mat(Color("44506a"), 0.95, 0.0, 0.5)
	_box(Vector3(0.48, 0.08, 0.46), Vector3(0, 0.48, 0), fabric, chair, 0.04)
	_box(Vector3(0.46, 0.5, 0.07), Vector3(0, 0.8, 0.23), fabric, chair, 0.04)
	_cyl(0.025, 0.025, 0.42, Vector3(0, 0.24, 0), metal, chair, 12)
	for i in 5:
		var leg := _box(Vector3(0.04, 0.03, 0.28), Vector3(sin(i * TAU / 5) * 0.13, 0.04, cos(i * TAU / 5) * 0.13), metal, chair, 0.01)
		leg.rotation.y = i * TAU / 5

	# A stylised person: rounded body, capsule limbs, simple hair.
	var person := Node3D.new()
	person.position = Vector3(0, 0, 0.74)
	desk.add_child(person)
	var shirt := _mat(SHIRTS[index % SHIRTS.size()], 0.85, 0.0, 0.3)
	var skin := _mat(SKIN[index % SKIN.size()], 0.6)
	var jeans := _mat(Color("2e3f63"), 0.9, 0.0, 0.4)
	_box(Vector3(0.4, 0.48, 0.24), Vector3(0, 0.82, 0), shirt, person, 0.1)
	_box(Vector3(0.36, 0.13, 0.42), Vector3(0, 0.56, -0.13), jeans, person, 0.06)
	for side in [-1, 1]:
		_capsule(0.06, 0.48, Vector3(side * 0.1, 0.3, -0.36), jeans, person)
	_cyl(0.06, 0.07, 0.08, Vector3(0, 1.1, 0), skin, person, 12)
	var head := _sphere(0.155, Vector3(0, 1.26, 0), skin, person)
	head.name = "Head"
	head.scale = Vector3(1, 1.08, 1)
	var hair := _sphere(0.165, Vector3(0, 1.3, 0.02), _mat(HAIR[index % HAIR.size()], 0.7), person)
	hair.scale = Vector3(1.02, 0.8, 1.02)
	hair.name = "Hair"
	for side in [-1, 1]:
		var arm := _capsule(0.055, 0.42, Vector3(side * 0.2, 0.86, -0.2), shirt, person)
		arm.rotation_degrees.x = 70.0
		arm.name = "Arm%d" % (0 if side < 0 else 1)
		var hand := _sphere(0.05, Vector3(side * 0.18, 0.82, -0.42), skin, person)
		hand.name = "Hand%d" % (0 if side < 0 else 1)
	people.append(person)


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
	for i in people.size():
		var p: Node3D = people[i]
		if not p.visible:
			continue
		var bob: float = sin(t * 1.5 + i) * 0.012 if working else 0.0
		p.get_node("Head").position.y = 1.26 + bob
		p.get_node("Hair").position.y = 1.3 + bob
		for a in 2:
			var phase: float = t * 10.0 + i * 1.7 + a * PI / 2.0
			var lift: float = abs(sin(phase)) * 0.025 if working else 0.0
			p.get_node("Hand%d" % a).position.y = 0.82 + lift
			p.get_node("Arm%d" % a).position.y = 0.86 + lift * 0.5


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
