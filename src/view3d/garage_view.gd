extends Node3D
## Low-poly 3D view of the 1972 garage studio, built from primitive meshes
## so it needs no imported art. Isometric-style orthographic camera that the
## player can rotate (Q/E or right-drag) and zoom (mouse wheel).
##
## set_staff(count) shows people at the desks; set_working(true) makes them type.

const DESK_SPOTS := [Vector3(-1.3, 0, -1.2), Vector3(-1.3, 0, 0.4), Vector3(1.0, 0, 1.0)]
const SHIRTS := [Color("d9643a"), Color("3a7bd9"), Color("4caf6a")]
const SKIN := [Color("e0b48a"), Color("8d5a3b"), Color("f1c9a5")]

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


func _ready() -> void:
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


func set_working(on: bool) -> void:
	working = on


func set_yaw(degrees: float, instant := false) -> void:
	# The room is a cutaway with two walls, so the camera stays on the open side.
	target_yaw = clamp(degrees, 5.0, 85.0)
	if instant:
		yaw = target_yaw
		_place_camera()


# ---------------------------------------------------------------- building

func _mat(color: Color, emissive := false) -> StandardMaterial3D:
	var key := "%s%s" % [color.to_html(), emissive]
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.9
	if emissive:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = 1.4
	_mats[key] = m
	return m


func _box(size: Vector3, pos: Vector3, color: Color, parent: Node3D = self, emissive := false) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.material_override = _mat(color, emissive)
	parent.add_child(mi)
	return mi


func _cyl(radius: float, height: float, pos: Vector3, color: Color, parent: Node3D = self, sides := 8) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = sides
	mesh.rings = 1
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.material_override = _mat(color)
	parent.add_child(mi)
	return mi


func _sphere(radius: float, pos: Vector3, color: Color, parent: Node3D = self) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 8
	mesh.rings = 4
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.material_override = _mat(color)
	parent.add_child(mi)
	return mi


func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("1d2430")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("a9b8d6")
	env.ambient_light_energy = 0.3
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 0.85
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 30, 0)
	sun.light_color = Color("fff1dc")
	sun.light_energy = 0.55
	sun.shadow_enabled = true
	add_child(sun)


func _build_room() -> void:
	# Floor slab with a painted parking line and an oil stain.
	_box(Vector3(8, 0.2, 6), Vector3(0, -0.1, 0), Color("8c8a85"))
	_box(Vector3(0.08, 0.01, 4.5), Vector3(2.6, 0.005, 0.4), Color("d8c25a"))
	var stain := _cyl(0.45, 0.01, Vector3(2.0, 0.006, 1.7), Color("5e5b57"), self, 10)
	stain.scale = Vector3(1.3, 1, 0.8)

	# Two walls only, so the camera looks into the room like a dollhouse.
	_box(Vector3(8, 3, 0.2), Vector3(0, 1.5, -3.1), Color("c9b79c"))
	_box(Vector3(0.2, 3, 6.2), Vector3(-4.1, 1.5, 0), Color("bfae94"))
	# Skirting boards
	_box(Vector3(8, 0.15, 0.05), Vector3(0, 0.075, -2.98), Color("7a6a55"))
	_box(Vector3(0.05, 0.15, 6), Vector3(-3.98, 0.075, 0), Color("7a6a55"))

	# Roll-up garage door in the back wall: ribbed panels.
	for i in 7:
		_box(Vector3(3.0, 0.32, 0.08), Vector3(2.2, 0.25 + i * 0.36, -2.98), Color("8a3b2e") if i % 2 == 0 else Color("7a3328"))
	_box(Vector3(0.12, 2.7, 0.12), Vector3(0.64, 1.35, -2.96), Color("6e6e6e"))
	_box(Vector3(0.12, 2.7, 0.12), Vector3(3.76, 1.35, -2.96), Color("6e6e6e"))

	# Window in the side wall with a glowing pane.
	_box(Vector3(0.1, 0.9, 1.4), Vector3(-3.98, 1.9, 1.2), Color("5b4a36"))
	_box(Vector3(0.11, 0.75, 1.25), Vector3(-3.97, 1.9, 1.2), Color("9fd0ee"), self, true)
	_box(Vector3(0.12, 0.05, 1.25), Vector3(-3.96, 1.9, 1.2), Color("5b4a36"))

	# Hanging lamp over the desks.
	_cyl(0.015, 0.8, Vector3(-0.5, 2.6, 0.4), Color("333333"))
	var shade := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.08
	cone.bottom_radius = 0.35
	cone.height = 0.25
	cone.radial_segments = 8
	shade.mesh = cone
	shade.position = Vector3(-0.5, 2.1, 0.4)
	shade.material_override = _mat(Color("2f5d50"))
	add_child(shade)
	_sphere(0.09, Vector3(-0.5, 1.98, 0.4), Color("ffe9b0")).material_override = _mat(Color("ffe9b0"), true)
	var lamp := OmniLight3D.new()
	lamp.position = Vector3(-0.5, 1.8, 0.4)
	lamp.light_color = Color("ffd99a")
	lamp.light_energy = 0.9
	lamp.omni_range = 5.0
	add_child(lamp)


func _build_props() -> void:
	# Workbench along the side wall with a pegboard and tools.
	_box(Vector3(0.8, 0.08, 2.2), Vector3(-3.55, 0.9, -1.6), Color("8a5a35"))
	for z in [-2.6, -0.6]:
		_box(Vector3(0.7, 0.86, 0.08), Vector3(-3.55, 0.43, z), Color("6b4428"))
	_box(Vector3(0.04, 1.0, 2.0), Vector3(-3.97, 1.75, -1.6), Color("b08d5f"))
	_box(Vector3(0.05, 0.4, 0.05), Vector3(-3.92, 1.9, -2.2), Color("9c2f2f"))
	_box(Vector3(0.05, 0.08, 0.35), Vector3(-3.92, 1.6, -1.6), Color("555555"))
	_box(Vector3(0.05, 0.5, 0.06), Vector3(-3.92, 1.8, -1.0), Color("2f6a9c"))
	# Soldering kit and a stack of floppy-era boxes on the bench.
	_box(Vector3(0.4, 0.15, 0.3), Vector3(-3.5, 1.02, -2.2), Color("39424d"))
	_box(Vector3(0.3, 0.2, 0.25), Vector3(-3.55, 1.04, -1.2), Color("d7c49a"))

	# Metal shelf with storage boxes in the back corner.
	var shelf_x := -1.2
	for y in [0.05, 0.75, 1.45, 2.15]:
		_box(Vector3(1.6, 0.05, 0.5), Vector3(shelf_x, y, -2.7), Color("7c8794"))
	for x in [-1.95, -0.45]:
		_box(Vector3(0.05, 2.2, 0.05), Vector3(x, 1.1, -2.48), Color("5d6772"))
		_box(Vector3(0.05, 2.2, 0.05), Vector3(x, 1.1, -2.92), Color("5d6772"))
	var box_colors := [Color("c79a5b"), Color("b8874a"), Color("d6b27a"), Color("a7763f")]
	var k := 0
	for y in [0.28, 0.98, 1.68]:
		for x in [-1.7, -1.15, -0.7]:
			if (k * 7) % 5 != 3:
				_box(Vector3(0.42, 0.42, 0.4), Vector3(x, y, -2.7), box_colors[k % box_colors.size()])
			k += 1

	# Stack of old tyres and a bicycle-free corner, plus a fridge for late nights.
	for i in 3:
		var torus := TorusMesh.new()
		torus.inner_radius = 0.18
		torus.outer_radius = 0.4
		torus.rings = 12
		torus.ring_segments = 6
		var tyre := MeshInstance3D.new()
		tyre.mesh = torus
		tyre.position = Vector3(3.3 + i * 0.03, 0.11 + i * 0.22, 2.4)
		tyre.material_override = _mat(Color("262626"))
		add_child(tyre)
	_box(Vector3(0.7, 1.4, 0.7), Vector3(-3.5, 0.7, 2.4), Color("e8e3d3"))
	_box(Vector3(0.05, 0.4, 0.05), Vector3(-3.13, 1.0, 2.2), Color("8f8f8f"))
	# Rug under the desks.
	_box(Vector3(4.2, 0.02, 3.3), Vector3(-0.5, 0.01, 0.6), Color("7d3f3a"))
	_box(Vector3(3.9, 0.021, 3.0), Vector3(-0.5, 0.012, 0.6), Color("9a5046"))


func _build_desk(pos: Vector3, index: int) -> void:
	var desk := Node3D.new()
	desk.position = pos
	# Turned so the person sits side-on to the camera and you see them work.
	desk.rotation_degrees.y = -90.0
	add_child(desk)
	# Table
	_box(Vector3(1.4, 0.07, 0.75), Vector3(0, 0.75, 0), Color("a0703f"), desk)
	for x in [-0.62, 0.62]:
		for z in [-0.3, 0.3]:
			_box(Vector3(0.06, 0.72, 0.06), Vector3(x, 0.36, z), Color("5f4226"), desk)
	# 1970s terminal: beige CRT body, dark bezel, green glowing screen, keyboard.
	_box(Vector3(0.55, 0.45, 0.45), Vector3(0, 1.02, -0.1), Color("d9cfb4"), desk)
	_box(Vector3(0.42, 0.32, 0.02), Vector3(0, 1.04, 0.13), Color("2a2a2a"), desk)
	var screen := _box(Vector3(0.36, 0.26, 0.02), Vector3(0, 1.04, 0.14), Color("3cff7a"), desk, true)
	screens.append(screen)
	_box(Vector3(0.5, 0.04, 0.18), Vector3(0, 0.8, 0.22), Color("cfc4a6"), desk)
	# Mug and papers
	_cyl(0.05, 0.1, Vector3(0.5, 0.84, 0.1), Color("c0392b"), desk)
	_box(Vector3(0.25, 0.01, 0.3), Vector3(-0.45, 0.79, 0.12), Color("f2efe6"), desk)
	# Chair, facing the desk
	var chair := Node3D.new()
	chair.position = Vector3(0, 0, 0.75)
	desk.add_child(chair)
	_box(Vector3(0.5, 0.06, 0.5), Vector3(0, 0.48, 0), Color("4a4f5a"), chair)
	_box(Vector3(0.5, 0.55, 0.06), Vector3(0, 0.78, 0.24), Color("4a4f5a"), chair)
	_cyl(0.03, 0.45, Vector3(0, 0.23, 0), Color("2b2b2b"), chair)
	_cyl(0.25, 0.03, Vector3(0, 0.02, 0), Color("2b2b2b"), chair)
	# Person sitting on the chair, facing the screen
	var person := Node3D.new()
	person.position = Vector3(0, 0, 0.72)
	desk.add_child(person)
	var shirt: Color = SHIRTS[index % SHIRTS.size()]
	_box(Vector3(0.42, 0.5, 0.26), Vector3(0, 0.82, 0), shirt, person)
	_box(Vector3(0.36, 0.14, 0.45), Vector3(0, 0.55, -0.12), Color("2e3a55"), person)
	var head := _sphere(0.16, Vector3(0, 1.22, 0), SKIN[index % SKIN.size()], person)
	head.name = "Head"
	_box(Vector3(0.3, 0.1, 0.3), Vector3(0, 1.34, 0.03), Color("3b2a1e") if index != 1 else Color("c9a14a"), head.get_parent())
	for side in [-1, 1]:
		var arm := _box(Vector3(0.1, 0.1, 0.4), Vector3(side * 0.18, 0.88, -0.25), shirt, person)
		arm.name = "Arm%d" % (0 if side < 0 else 1)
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
		var head: Node3D = p.get_node("Head")
		var phase := t * 9.0 + i * 1.7
		head.position.y = 1.22 + (sin(t * 1.5 + i) * 0.015 if working else 0.0)
		for a in 2:
			var arm: Node3D = p.get_node("Arm%d" % a)
			arm.position.y = 0.88 + (abs(sin(phase + a * PI / 2.0)) * 0.03 if working else 0.0)
	for i in screens.size():
		screens[i].visible = people[i].visible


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
