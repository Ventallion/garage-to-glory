extends Node3D
## The neighbourhood around the studios: trees, hedges, flower beds, houses,
## shops, office blocks (future rival studios), street lamps and cars.
##
## Everything is built in code from simple shapes in the clean flat palette,
## and the still parts are merged into a few big meshes (one draw call per
## 24 m strip of street), so a busy street stays cheap to draw. Cars are one
## mesh each and drive along the road.

## Areas to keep clear, as Rect2 on the ground (x, z). Set before adding.
var keep_out: Array = []
## The stretch of street the camera can see, in x.
var span := Vector2(-18.0, 50.0)

const ROAD_Z := 11.2
const CHUNK := 24.0
const PALETTE := {
	"leaf": [Color("8fb486"), Color("7fa978"), Color("a3c290"), Color("98b98a")],
	"pine": [Color("6f9a78"), Color("7aa682")],
	"trunk": Color("8a6a4c"),
	"bloom": [Color("f2a7b8"), Color("f3d27a"), Color("c7b3e6"), Color("f6f1e7")],
	"walls": [Color("f1e3cf"), Color("e8d2c0"), Color("dfe6ee"), Color("e9e0c9"), Color("f3d9c6"), Color("d8e3d4")],
	"roofs": [Color("c97f6b"), Color("7f8fa6"), Color("a8836b"), Color("6f8a7a")],
	"trim": Color("fbf6ee"),
	"glass": Color("a9c3d6"),
	"door": [Color("6b5a4a"), Color("4f6d8a"), Color("8a5a5a")],
	"cars": [Color("e0685a"), Color("5b8fd0"), Color("f2c14e"), Color("f6f1e7"), Color("6fb59c"), Color("9a7fd9"), Color("4a5568")],
	"block": [Color("cfd8e3"), Color("e3dccd"), Color("d6cfe6")],
}

var _rng := RandomNumberGenerator.new()
var _chunks := {}  # chunk index -> Merger
var _mat: StandardMaterial3D
var cars: Array = []  # [{node, speed, lane}]


## Collects shapes with a colour each and turns them into one mesh.
class Merger:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()

	func add(mesh: PrimitiveMesh, xf: Transform3D, color: Color) -> void:
		var a := mesh.get_mesh_arrays()
		var base := verts.size()
		var basis := xf.basis
		for v in a[Mesh.ARRAY_VERTEX]:
			verts.append(xf * v)
		for n in a[Mesh.ARRAY_NORMAL]:
			normals.append((basis * n).normalized())
		for i in a[Mesh.ARRAY_VERTEX].size():
			colors.append(color)
		for i in a[Mesh.ARRAY_INDEX]:
			indices.append(base + i)

	func build() -> ArrayMesh:
		var m := ArrayMesh.new()
		if verts.is_empty():
			return m
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = verts
		a[Mesh.ARRAY_NORMAL] = normals
		a[Mesh.ARRAY_COLOR] = colors
		a[Mesh.ARRAY_INDEX] = indices
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		return m


# Shared low-poly shapes, sized 1 and scaled per use.
var _cube := BoxMesh.new()
var _ball: SphereMesh
var _cyl: CylinderMesh
var _cone: CylinderMesh
var _roof: PrismMesh


func _ready() -> void:
	_rng.seed = 1972
	_mat = StandardMaterial3D.new()
	_mat.vertex_color_use_as_albedo = true
	_mat.vertex_color_is_srgb = true
	_mat.roughness = 0.9
	_ball = SphereMesh.new()
	_ball.radius = 0.5
	_ball.height = 1.0
	_ball.radial_segments = 10
	_ball.rings = 6
	_cyl = CylinderMesh.new()
	_cyl.top_radius = 0.5
	_cyl.bottom_radius = 0.5
	_cyl.height = 1.0
	_cyl.radial_segments = 8
	_cyl.rings = 1
	_cone = CylinderMesh.new()
	_cone.top_radius = 0.0
	_cone.bottom_radius = 0.5
	_cone.height = 1.0
	_cone.radial_segments = 8
	_cone.rings = 1
	_roof = PrismMesh.new()
	_build()


func _put(mesh: PrimitiveMesh, pos: Vector3, scale: Vector3, color: Color, yaw := 0.0) -> void:
	var key := int(floor(pos.x / CHUNK))
	if not _chunks.has(key):
		_chunks[key] = Merger.new()
	var b := Basis(Vector3.UP, yaw) * Basis.from_scale(scale)
	_chunks[key].add(mesh, Transform3D(b, pos), color)


func _pick(list: Array) -> Color:
	return list[_rng.randi() % list.size()]


func _free(x: float, z: float, margin := 0.0) -> bool:
	if z > 6.0 and z < 15.0:
		return false  # pavement and road
	for r in keep_out:
		if r.grow(margin).has_point(Vector2(x, z)):
			return false
	return true


func _build() -> void:
	var lo := span.x - 46.0
	var hi := span.y + 46.0
	# Houses and shops across the road, and a row behind the studios.
	var houses := []
	var x := lo
	while x < hi:
		var w := _rng.randf_range(6.0, 9.0)
		houses.append([x + w / 2.0, w])
		x += w + _rng.randf_range(2.5, 5.0)
	for h in houses:
		# The camera looks across this row, so it stays low: no office blocks.
		var kind := _zone_kind(h[0])
		_building(Vector3(h[0], 0, 22.0 + _rng.randf_range(0.0, 2.0)), h[1], "shop" if kind == "block" else kind, PI, true)
	x = lo
	while x < hi:
		var w := _rng.randf_range(6.0, 8.5)
		if _free(x + w / 2.0, -16.0, 3.0) and _free(x, -16.0, 1.0) and _free(x + w, -16.0, 1.0):
			_building(Vector3(x + w / 2.0, 0, -19.0), w, _zone_kind(x + w / 2.0), 0.0)
		x += w + _rng.randf_range(3.0, 6.0)
	# Hedges and flower beds round each studio lot.
	for r in keep_out:
		if r.size.x < 6.0:
			continue
		_hedge(Vector2(r.position.x - 0.7, r.position.y), Vector2(r.position.x - 0.7, r.end.y))
		_hedge(Vector2(r.end.x + 0.7, r.position.y), Vector2(r.end.x + 0.7, r.end.y))
		_hedge(Vector2(r.position.x, r.position.y - 0.7), Vector2(r.end.x, r.position.y - 0.7))
	# Street trees and lamps on both pavements.
	x = lo
	while x < hi:
		if _free(x, 5.6, 0.2):
			_tree(Vector3(x, 0, 5.4), 0.8)
		_lamp(Vector3(x + 4.0, 0, 6.6), 0.0)
		_tree(Vector3(x + 1.5, 0, 16.2), 1.0)
		_lamp(Vector3(x + 5.5, 0, 15.2), PI)
		x += 9.0
	# A scatter of trees and bushes everywhere else.
	for i in 520:
		var px := _rng.randf_range(lo, hi)
		var pz := _rng.randf_range(-34.0, 46.0)
		if not _free(px, pz, 1.5) or _near_building(px, pz):
			continue
		if _rng.randf() < 0.65:
			_tree(Vector3(px, 0, pz), _rng.randf_range(0.8, 1.4))
		else:
			_bush(Vector3(px, 0, pz), _rng.randf_range(0.6, 1.0))
	for key in _chunks:
		var mi := MeshInstance3D.new()
		mi.mesh = _chunks[key].build()
		mi.material_override = _mat
		add_child(mi)
	_chunks.clear()
	_spawn_cars()


## Where homes give way to shops, and shops to offices, along the street.
var homes_until := -4.0
var offices_from := 1.0


## The street grows up as you pan: homes round the garage, a few shops,
## then office blocks round the office (and, later, rival studios).
func _zone_kind(x: float) -> String:
	if x < homes_until:
		return "shop" if _rng.randf() < 0.12 else "house"
	if x < offices_from:
		return "shop"
	return "shop" if _rng.randf() < 0.2 else "block"


var _footprints: Array = []


func _near_building(x: float, z: float) -> bool:
	for r in _footprints:
		if r.has_point(Vector2(x, z)):
			return true
	return false


## A house, shop or office block, its front facing the street (yaw).
func _building(pos: Vector3, w: float, kind: String, yaw: float, low := false) -> void:
	var d := 7.0 if kind != "block" else 9.0
	_footprints.append(Rect2(pos.x - w / 2.0 - 1.0, pos.z - d / 2.0 - 1.0, w + 2.0, d + 2.0))
	var basis := Basis(Vector3.UP, yaw)
	var front := basis * Vector3(0, 0, d / 2.0 + 0.03)
	var wall := _pick(PALETTE.block if kind == "block" else PALETTE.walls)
	var h := 3.2
	if kind == "block":
		h = _rng.randf_range(7.5, 11.0)
	elif kind == "house" and not low and _rng.randf() < 0.4:
		h = 5.6
	_put(_cube, pos + Vector3(0, h / 2.0, 0), Vector3(w, h, d), wall, yaw)
	if kind == "house":
		# The prism's ridge runs along its local z: turn it to run the long way.
		if w > d:
			_put(_roof, pos + Vector3(0, h + 1.0, 0), Vector3(d + 0.6, 2.0, w + 0.6), _pick(PALETTE.roofs), yaw + PI / 2.0)
		else:
			_put(_roof, pos + Vector3(0, h + 1.0, 0), Vector3(w + 0.6, 2.0, d + 0.6), _pick(PALETTE.roofs), yaw)
	else:
		_put(_cube, pos + Vector3(0, h + 0.15, 0), Vector3(w + 0.3, 0.3, d + 0.3), PALETTE.trim, yaw)
	# Door, windows, and an awning on shops.
	var side := basis * Vector3(1, 0, 0)
	var door_x := _rng.randf_range(-w / 4.0, w / 4.0)
	_put(_cube, pos + front + side * door_x + Vector3(0, 1.05, 0), Vector3(1.0, 2.1, 0.08), _pick(PALETTE.door), yaw)
	var floors := int(h / 2.8)
	for f in floors:
		var y := 1.6 + f * 2.8
		var count := int(w / 2.2)
		for i in count:
			var wx := -w / 2.0 + (i + 0.5) * w / count
			if f == 0 and abs(wx - door_x) < 1.1:
				continue
			_put(_cube, pos + front + side * wx + Vector3(0, y, 0), Vector3(1.1 if kind != "shop" or f > 0 else 1.7, 1.1, 0.08), PALETTE.glass, yaw)
	if kind == "shop":
		_put(_cube, pos + front + basis * Vector3(0, 0, 0.6) + Vector3(0, 2.55, 0), Vector3(w - 0.6, 0.12, 1.3), _pick(PALETTE.roofs), yaw)
	# A little garden at the front.
	_bush(pos + front + basis * Vector3(0, 0, 1.0) + side * (w / 2.0 - 0.8), 0.7)
	if _rng.randf() < 0.6:
		_tree(pos + front + basis * Vector3(0, 0, 2.2) - side * (w / 2.0 - 0.6), 0.9)


func _tree(pos: Vector3, s: float) -> void:
	if _rng.randf() < 0.3:
		_put(_cyl, pos + Vector3(0, 0.4 * s, 0), Vector3(0.22, 0.8, 0.22) * s, PALETTE.trunk)
		_put(_cone, pos + Vector3(0, 1.9 * s, 0), Vector3(1.6, 2.6, 1.6) * s, _pick(PALETTE.pine))
		_put(_cone, pos + Vector3(0, 2.9 * s, 0), Vector3(1.15, 1.8, 1.15) * s, _pick(PALETTE.pine))
	else:
		_put(_cyl, pos + Vector3(0, 0.7 * s, 0), Vector3(0.24, 1.4, 0.24) * s, PALETTE.trunk)
		_put(_ball, pos + Vector3(0, 1.9 * s, 0), Vector3(2.0, 1.8, 2.0) * s, _pick(PALETTE.leaf))
		if _rng.randf() < 0.5:
			_put(_ball, pos + Vector3(0.5, 2.5, 0.2) * s, Vector3(1.2, 1.1, 1.2) * s, _pick(PALETTE.leaf))


func _bush(pos: Vector3, s: float) -> void:
	_put(_ball, pos + Vector3(0, 0.35 * s, 0), Vector3(1.2, 0.8, 1.1) * s, _pick(PALETTE.leaf))
	if _rng.randf() < 0.45:
		var bloom := _pick(PALETTE.bloom)
		for i in 3:
			var o := Vector3(_rng.randf_range(-0.4, 0.4), 0.62, _rng.randf_range(-0.35, 0.35)) * s
			_put(_ball, pos + o, Vector3(0.22, 0.22, 0.22), bloom)


## A clipped hedge along a lot edge, with a few flowers in it.
func _hedge(a: Vector2, b: Vector2) -> void:
	var length := a.distance_to(b)
	var steps := int(length / 1.1)
	for i in steps + 1:
		var p := a.lerp(b, float(i) / max(steps, 1))
		if p.y > 5.0:
			continue  # leave the front open for the path
		_put(_ball, Vector3(p.x, 0.42, p.y), Vector3(1.15, 0.85, 1.15), _pick(PALETTE.leaf))
		if _rng.randf() < 0.25:
			_put(_ball, Vector3(p.x, 0.8, p.y), Vector3(0.22, 0.22, 0.22), _pick(PALETTE.bloom))


func _lamp(pos: Vector3, yaw: float) -> void:
	var c := Color("5a6472")
	_put(_cyl, pos + Vector3(0, 1.6, 0), Vector3(0.1, 3.2, 0.1), c)
	var arm := Basis(Vector3.UP, yaw) * Vector3(0, 0, 0.45)
	_put(_cube, pos + arm + Vector3(0, 3.15, 0), Vector3(0.12, 0.1, 0.9), c, yaw)
	_put(_cube, pos + arm * 2.0 + Vector3(0, 3.05, 0), Vector3(0.35, 0.12, 0.35), Color("fff3cf"), yaw)


# ---------------------------------------------------------------- cars

func _car_mesh(color: Color) -> ArrayMesh:
	var m := Merger.new()
	m.add(_cube, Transform3D(Basis.from_scale(Vector3(3.6, 0.7, 1.6)), Vector3(0, 0.6, 0)), color)
	m.add(_cube, Transform3D(Basis.from_scale(Vector3(2.0, 0.6, 1.45)), Vector3(-0.2, 1.2, 0)), color.lightened(0.15))
	m.add(_cube, Transform3D(Basis.from_scale(Vector3(2.02, 0.42, 1.5)), Vector3(-0.2, 1.22, 0)), PALETTE.glass)
	for wx in [-1.15, 1.15]:
		for wz in [-0.78, 0.78]:
			var b := Basis(Vector3.RIGHT, PI / 2.0) * Basis.from_scale(Vector3(0.6, 0.25, 0.6))
			m.add(_cyl, Transform3D(b, Vector3(wx, 0.3, wz)), Color("2f3a4a"))
	return m.build()


func _spawn_cars() -> void:
	var lo := span.x - 46.0
	var hi := span.y + 46.0
	for i in 9:
		var lane := 0 if i % 2 == 0 else 1
		var car := MeshInstance3D.new()
		car.mesh = _car_mesh(_pick(PALETTE.cars))
		car.material_override = _mat
		car.position = Vector3(_rng.randf_range(lo, hi), 0.0, ROAD_Z - 1.4 if lane == 0 else ROAD_Z + 1.4)
		car.rotation.y = 0.0 if lane == 0 else PI
		add_child(car)
		cars.append({"node": car, "speed": _rng.randf_range(3.5, 6.0) * (1.0 if lane == 0 else -1.0)})
	# Parked along the far kerb.
	var x := lo + 3.0
	while x < hi:
		if _rng.randf() < 0.35:
			var car := MeshInstance3D.new()
			car.mesh = _car_mesh(_pick(PALETTE.cars))
			car.material_override = _mat
			car.position = Vector3(x, 0.0, 15.0)
			car.rotation.y = PI
			add_child(car)
		x += 6.5


func _process(delta: float) -> void:
	var lo := span.x - 46.0
	var hi := span.y + 46.0
	for c in cars:
		var node: Node3D = c.node
		node.position.x += c.speed * delta
		if node.position.x > hi:
			node.position.x = lo
		elif node.position.x < lo:
			node.position.x = hi
