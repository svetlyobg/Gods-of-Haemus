extends Node3D
## Карта по Родопите: земята, реката с два брода и мост, скалите, скалното
## светилище, храстите, папратта и тревата. Пази кои клетки (1 м) са
## непроходими, къде не се строи, къде се върви бавно и какъв цвят са на миникартата.
## Ако някой .glb липсва, мястото остава празно (реката тогава е само дупка в земята).

const TILE := 8.0          # реката се реди на плочки 8×8 м (центрове на кратни на 8)
const BANK := 2.75         # половин ширина на коритото с бреговете (непроходимо)
const HOLE := 2.4          # докъде земята е изрязана, за да се види водата
const GROUND_HALF := 55.0
const GROUND_CELL := 0.5
const FORD_SPEED := 0.55   # в брода се върви по-бавно
const BRIDGE_DECK := 1.2   # половин ширина на моста (по течението)
const GROUND_COLOR := Color("6f8a4a")

const MAP_WATER := Color("3f78a8")
const MAP_FORD := Color("7fa6bf")
const MAP_BRIDGE := Color("b8ab92")
const MAP_ROCK := Color("8d8a82")

# Реката: [x, z, вид, ъгъл]. Тече от запад (z = +8) през S-образен завой в
# средата към изток (z = -8). Картата е симетрична спрямо центъра: всеки отбор
# има свой брод, а мостът е в средата.
# Ъгъл на завоя (Y): 0 свързва +Z и +X, PI свързва -Z и -X.
const RIVER := [
	[-56, 8, "straight", PI / 2], [-48, 8, "straight", PI / 2], [-40, 8, "straight", PI / 2], [-32, 8, "ford", PI / 2],
	[-24, 8, "straight", PI / 2], [-16, 8, "straight", PI / 2],
	[-8, 8, "bend", PI], [-8, 0, "bend", 0.0],
	[0, 0, "bridge", PI / 2],
	[8, 0, "bend", PI], [8, -8, "bend", 0.0],
	[16, -8, "straight", PI / 2], [24, -8, "straight", PI / 2], [32, -8, "ford", PI / 2],
	[40, -8, "straight", PI / 2], [48, -8, "straight", PI / 2], [56, -8, "straight", PI / 2],
]

# Скали и светилище: [модел, x, z, ъгъл]. Непроходими. По двойки, огледално през центъра.
const ROCKS := [
	["cliff_2", -30, -16, 0.4], ["cliff_2", 30, 16, 0.4 + PI],
	["cliff_1", -25, -21, 1.2], ["cliff_1", 25, 21, 1.2 + PI],
	["cliff_1", -18, -3, 0.2], ["cliff_1", 18, 3, 0.2 + PI],
	["hill_rock", -36, 24, 0.0], ["hill_rock", 36, -24, PI],
	["sanctuary_rock", -40, -4, PI / 2], ["hill_rock", 40, 4, 0.7],
]
# Половин отпечатък (X, Z) на моделите в Godot, малко по-малък от видимия.
const ROCK_HALF := {
	"cliff_1": Vector2(1.8, 1.2), "cliff_2": Vector2(2.9, 1.6),
	"hill_rock": Vector2(3.6, 3.3), "sanctuary_rock": Vector2(4.4, 4.1),
}

var solid := {}        # Vector2i -> true: непроходимо (вода, скали)
var no_build := {}     # Vector2i -> true: не се строи (и бродът, и мостът)
var slow := {}         # Vector2i -> множител на скоростта
var paint := {}        # Vector2i -> Color за миникартата
var _tiles := {}       # Vector2i (плочка) -> [вид, ъгъл]
var _cache := {}


func setup() -> void:
	for r in RIVER:
		_tiles[Vector2i(int(r[0] / TILE), int(r[1] / TILE))] = [r[2], r[3]]
	_build_ground()
	_build_river()
	_build_rocks()


func _model(file: String) -> PackedScene:
	if not _cache.has(file):
		var path := "res://assets/nature/%s.glb" % file
		_cache[file] = load(path) if ResourceLoader.exists(path) else null
	return _cache[file]


func _place(file: String, p: Vector3, yaw: float, s: float = 1.0) -> Node3D:
	var sc := _model(file)
	if sc == null:
		return null
	var inst: Node3D = sc.instantiate()
	inst.position = p
	inst.rotation.y = yaw
	inst.scale = Vector3.ONE * s
	add_child(inst)
	return inst


# --- Река --------------------------------------------------------------------

func _tile_of(x: float, z: float) -> Vector2i:
	return Vector2i(roundi(x / TILE), roundi(z / TILE))


func river_dist(x: float, z: float) -> float:
	# Разстояние до средата на коритото в плочката на точката (INF извън реката).
	var t := _tile_of(x, z)
	if not _tiles.has(t):
		return INF
	var info: Array = _tiles[t]
	var c := Vector2(t.x * TILE, t.y * TILE)
	var yaw: float = info[1]
	if info[0] == "bend":
		# Дъга с радиус 4 около ъгъла на плочката (местно (4, 4), завъртяно).
		var ac := c + Vector2(4.0 * cos(yaw) + 4.0 * sin(yaw), -4.0 * sin(yaw) + 4.0 * cos(yaw))
		return absf(Vector2(x, z).distance_to(ac) - 4.0)
	# Права плочка: с ъгъл PI/2 тече по X, иначе по Z.
	return absf(z - c.y) if absf(sin(yaw)) > 0.5 else absf(x - c.x)


func _along(x: float, z: float) -> float:
	# Отместване по течението от средата на плочката (за моста).
	var t := _tile_of(x, z)
	var yaw: float = _tiles[t][1]
	return absf(x - t.x * TILE) if absf(sin(yaw)) > 0.5 else absf(z - t.y * TILE)


func _build_river() -> void:
	for r in RIVER:
		var p := Vector3(r[0], 0, r[1])
		match r[2]:
			"straight":
				_place("river_straight", p, r[3])
			"bend":
				_place("river_bend", p, r[3])
			"ford":
				_place("ford", p, r[3])
			"bridge":
				_place("river_straight", p, r[3])
				# Моделите на реката и моста са в една посока: мостът пресича коритото.
				_place("bridge_stone", p, r[3])
	for ix in range(-48, 48):
		for iz in range(-48, 48):
			var x := ix + 0.5
			var z := iz + 0.5
			if river_dist(x, z) >= BANK:
				continue
			var c := Vector2i(ix, iz)
			var kind: String = _tiles[_tile_of(x, z)][0]
			no_build[c] = true
			if kind == "ford":
				slow[c] = FORD_SPEED
				paint[c] = MAP_FORD
			elif kind == "bridge" and _along(x, z) < BRIDGE_DECK:
				paint[c] = MAP_BRIDGE
			else:
				solid[c] = true
				paint[c] = MAP_WATER


# --- Скали -------------------------------------------------------------------

func _build_rocks() -> void:
	for r in ROCKS:
		var p := Vector3(r[1], 0, r[2])
		var yaw: float = r[3]
		_place(r[0], p, yaw)
		var he: Vector2 = ROCK_HALF[r[0]]
		var reach := he.length() + 1.0
		var inv := Transform3D(Basis(Vector3.UP, yaw), p).affine_inverse()
		for ix in range(floori(p.x - reach), ceili(p.x + reach) + 1):
			for iz in range(floori(p.z - reach), ceili(p.z + reach) + 1):
				var l: Vector3 = inv * Vector3(ix + 0.5, 0, iz + 0.5)
				var c := Vector2i(ix, iz)
				if absf(l.x) < he.x and absf(l.z) < he.y:
					solid[c] = true
					paint[c] = MAP_ROCK
				if absf(l.x) < he.x + 1.0 and absf(l.z) < he.y + 1.0:
					no_build[c] = true


# --- Земя ----------------------------------------------------------------------

func _build_ground() -> void:
	# Плоска земя на ивици по 0,5 м, с дупка там, където е коритото на реката.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	var n := int(GROUND_HALF * 2.0 / GROUND_CELL)
	for row in n:
		var z0 := -GROUND_HALF + row * GROUND_CELL
		var z1 := z0 + GROUND_CELL
		var start := -1
		for col in n + 1:
			var hole := true
			if col < n:
				var x := -GROUND_HALF + (col + 0.5) * GROUND_CELL
				hole = river_dist(x, z0 + GROUND_CELL * 0.5) < HOLE
			if not hole and start < 0:
				start = col
			elif hole and start >= 0:
				var x0 := -GROUND_HALF + start * GROUND_CELL
				var x1 := -GROUND_HALF + col * GROUND_CELL
				st.add_vertex(Vector3(x0, 0, z0))
				st.add_vertex(Vector3(x1, 0, z0))
				st.add_vertex(Vector3(x1, 0, z1))
				st.add_vertex(Vector3(x0, 0, z0))
				st.add_vertex(Vector3(x1, 0, z1))
				st.add_vertex(Vector3(x0, 0, z1))
				start = -1
	var m := StandardMaterial3D.new()
	m.albedo_color = GROUND_COLOR
	m.roughness = 1.0
	st.set_material(m)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	add_child(mi)
	# Тъмна пръст отдолу, за да не прозира небето покрай бреговете.
	var under := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(GROUND_HALF * 2.0, GROUND_HALF * 2.0)
	var um := StandardMaterial3D.new()
	um.albedo_color = Color("3b3326")
	um.roughness = 1.0
	pm.material = um
	under.mesh = pm
	under.position.y = -0.7
	add_child(under)


# --- Храсти, папрат, трева (само украса, проходими) ---------------------------

func decorate(avoid: Array) -> void:
	# avoid: [[позиция, радиус], ...] – селищата и други места, които да останат чисти.
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	# Храсти по бреговете и край скалите.
	var bushes := 0
	var tries := 0
	while bushes < 40 and tries < 3000:
		tries += 1
		var p := Vector3(rng.randf_range(-47, 47), 0, rng.randf_range(-47, 47))
		var d := river_dist(p.x, p.z)
		var by_river := d > BANK + 0.4 and d < BANK + 2.5
		if not (by_river or rng.randf() < 0.08) or not _free(p, 0.9, avoid):
			continue
		_place("bush_1" if rng.randf() < 0.5 else "bush_2", p, rng.randf() * TAU, rng.randf_range(0.8, 1.2))
		bushes += 1
	# Папрат под дърветата.
	var trees: Array = get_tree().get_nodes_in_group("resources").filter(func(r): return r.kind == "wood")
	var ferns := 0
	tries = 0
	while ferns < 70 and tries < 2000 and not trees.is_empty():
		tries += 1
		var t: Node3D = trees[rng.randi() % trees.size()]
		var a := rng.randf() * TAU
		var p := t.global_position + Vector3(cos(a), 0, sin(a)) * rng.randf_range(1.0, 2.2)
		if not _free(p, 0.4, avoid):
			continue
		_place("fern", p, rng.randf() * TAU, rng.randf_range(0.8, 1.4))
		ferns += 1
	# Туфи трева из откритото.
	var grass := 0
	tries = 0
	while grass < 160 and tries < 4000:
		tries += 1
		var p := Vector3(rng.randf_range(-47, 47), 0, rng.randf_range(-47, 47))
		if not _free(p, 0.4, avoid):
			continue
		_place("grass_tuft", p, rng.randf() * TAU, rng.randf_range(0.8, 1.5))
		grass += 1


func _free(p: Vector3, r: float, avoid: Array) -> bool:
	if absf(p.x) > 47.0 or absf(p.z) > 47.0 or blocks_build(p, r):
		return false
	for a in avoid:
		if Vector2(p.x - a[0].x, p.z - a[0].z).length() < a[1]:
			return false
	return true


# --- Запитвания ------------------------------------------------------------------

func cell(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x), floori(p.z))


func is_solid(p: Vector3) -> bool:
	return solid.has(cell(p))


func speed_at(p: Vector3) -> float:
	return slow.get(cell(p), 1.0)


const BRIDGE_TOP := 0.72    # височина на настилката в средата на моста
const BRIDGE_HALF := 3.56   # половин дължина на моста (докъдето слиза до земята)
const FORD_DEPTH := 0.12    # колко газят във водата на брода


func height_at(p: Vector3) -> float:
	# На моста единиците се качват по дъгата, в брода газят малко под водата.
	var d := river_dist(p.x, p.z)
	if d >= BRIDGE_HALF:
		return 0.0
	var kind: String = _tiles[_tile_of(p.x, p.z)][0]
	if kind == "bridge" and _along(p.x, p.z) < BRIDGE_DECK + 0.4:
		var f := d / BRIDGE_HALF
		return BRIDGE_TOP * (1.0 - f * f)
	if kind == "ford" and d < BANK:
		return -FORD_DEPTH * clampf((BANK - d) / 0.8, 0.0, 1.0)
	return 0.0


func blocks_build(p: Vector3, r: float) -> bool:
	# Има ли клетка без строеж в кръг с радиус r около p.
	for ix in range(floori(p.x - r), ceili(p.x + r)):
		for iz in range(floori(p.z - r), ceili(p.z + r)):
			var c := Vector2i(ix, iz)
			if not no_build.has(c):
				continue
			var dx := clampf(p.x, ix, ix + 1.0) - p.x
			var dz := clampf(p.z, iz, iz + 1.0) - p.z
			if dx * dx + dz * dz < r * r:
				return true
	return false
