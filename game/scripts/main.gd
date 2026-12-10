extends Node3D
## Сив прототип: карта с ресурси, две тракийски селища, работници, сгради,
## обучение на единици, бой и вражески AI.
## Всичко се строи от код, за да е лесно да се променя без редактора.

const Data := preload("res://scripts/game_data.gd")
const UnitScript := preload("res://scripts/unit.gd")
const BuildingScript := preload("res://scripts/building.gd")
const ResourceScript := preload("res://scripts/resource_node.gd")
const CameraScript := preload("res://scripts/rts_camera.gd")
const ProjectileScript := preload("res://scripts/projectile.gd")
const SfxScript := preload("res://scripts/sfx.gd")
const HudScript := preload("res://scripts/hud.gd")
const AIScript := preload("res://scripts/ai.gd")
const TerrainScript := preload("res://scripts/terrain.gd")

const PLAYER := 0
const ENEMY := 1
const LAYER_BUILDINGS := 1
const LAYER_RESOURCES := 2

var camera: CameraScript
var sfx: SfxScript
var hud: HudScript
var ai: AIScript
var terrain: TerrainScript
var selection: Array = []      # избрани единици
var selected_building = null   # или една избрана сграда
var resources: Array = []      # по отбор: {"wood": n, "gold": n}
var game_over := false
var result_text := ""
var elapsed := 0.0
var placing_kind := ""
var alert_text := ""
var alert_time := 0.0
var _last_hurt_alert := -100.0
var _hover = null           # обектът под мишката, който свети в контур
var _outline_mats := {}
var _grids: Array = []      # AStarGrid2D за всеки отбор (портите пускат само своите)
var _nav_dirty := true
var _nav_timer := 0.0
const NAV_HALF := 48        # решетката покрива -48..48 м, клетка 1 м
const NAV_CLEAR := 0.6      # колко далеч от сградите минава пътят
const TREE_CLEAR := 0.45    # и от дърветата (по-плътно, за да се провира между редките)

var _mouse_down := false
var _dragging := false
var _drag_start := Vector2.ZERO
var _ghost: MeshInstance3D
var _ghost_ok := false
var _mats := {}


func _ready() -> void:
	randomize()
	var d: Dictionary = Data.diff()
	resources = [d["player_res"].duplicate(), d["ai_res"].duplicate()]
	_build_environment()
	terrain = TerrainScript.new()
	add_child(terrain)
	terrain.setup()   # земя, река, брод, мост, скали

	camera = CameraScript.new()
	add_child(camera)
	camera.center_on(Vector3(0, 0, 26))

	sfx = SfxScript.new()
	sfx.main = self
	add_child(sfx)
	_make_rally_flag()

	var layer := CanvasLayer.new()
	add_child(layer)
	hud = HudScript.new()
	hud.main = self
	layer.add_child(hud)

	_spawn_base(PLAYER, 1.0)
	_spawn_base(ENEMY, -1.0)
	_build_map()
	terrain.decorate([[Vector3(0, 0, 32), 9.0], [Vector3(0, 0, -32), 9.0]])

	_init_nav()

	ai = AIScript.new()
	ai.main = self
	ai.team = ENEMY
	add_child(ai)

	_refresh_commands()


# --- Свят ------------------------------------------------------------------

func _mat(color: Color) -> StandardMaterial3D:
	var key := color.to_html()
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.roughness = 1.0
		_mats[key] = m
	return _mats[key]


func _build_environment() -> void:
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.38, 0.55, 0.78)
	sky_mat.sky_horizon_color = Color(0.72, 0.78, 0.85)
	sky_mat.ground_horizon_color = Color(0.6, 0.62, 0.58)
	sky_mat.ground_bottom_color = Color(0.3, 0.32, 0.28)
	var sky := Sky.new()
	sky.sky_material = sky_mat
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.8
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, -35, 0)
	sun.light_energy = 1.2
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 90.0
	add_child(sun)


func _build_map() -> void:
	# Златни жили: по две до всяко селище и две ничии в средата на картата.
	for s in [1.0, -1.0]:
		_add_mine(Vector3(11, 0, 28.0 * s))
		_add_mine(Vector3(15, 0, 37.0 * s))
	_add_mine(Vector3(-23, 0, 0))
	_add_mine(Vector3(23, 0, 0))

	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	# Горички до селищата.
	for s in [1.0, -1.0]:
		var c := Vector3(-14, 0, 31.0 * s)
		var n := 0
		var tries := 0
		while n < 18 and tries < 300:
			tries += 1
			var a := rng.randf() * TAU
			var r := sqrt(rng.randf()) * 7.0
			var p := c + Vector3(cos(a) * r, 0, sin(a) * r)
			if _tree_ok(p):
				_add_tree(p, rng.randf_range(0.8, 1.3))
				n += 1
	# Гора по краищата (Родопите); средата остава открита за бой.
	var placed := 0
	var tries2 := 0
	while placed < 90 and tries2 < 2000:
		tries2 += 1
		var p := Vector3(rng.randf_range(-47, 47), 0, rng.randf_range(-47, 47))
		var edge := absf(p.x) > 20.0 or (absf(p.z) > 43.0 and absf(p.x) > 9.0)
		if edge and _tree_ok(p):
			_add_tree(p, rng.randf_range(0.8, 1.4))
			placed += 1
	# Камъни за украса (без значение за играта), но не в реката.
	var rocks := 0
	while rocks < 16:
		var p := Vector3(rng.randf_range(-17, 17), 0, rng.randf_range(-18, 18))
		if terrain.blocks_build(p, 0.8):
			continue
		_add_rock(p, rng.randf_range(0.25, 0.6), rng.randf() * TAU)
		rocks += 1


func _tree_ok(p: Vector3) -> bool:
	if absf(p.x) > 47.0 or absf(p.z) > 47.0:
		return false
	if terrain.blocks_build(p, 1.0):   # река, брод, мост, скали
		return false
	# Да не е пред селището, където стоят единиците.
	for s in [1.0, -1.0]:
		if Vector2(p.x, p.z - 30.0 * s).length() < 9.0:
			return false
	for t in get_tree().get_nodes_in_group("resources"):
		var tp: Vector3 = t.global_position
		var min_d: float = t.radius + 1.2
		if Vector2(tp.x - p.x, tp.z - p.z).length() < min_d:
			return false
	for o in get_tree().get_nodes_in_group("obstacles"):
		if _is_tree(o):
			continue   # разстоянието между дърветата е проверено горе
		var op: Vector3 = o.global_position
		if Vector2(op.x - p.x, op.z - p.z).length() < o.radius + 1.5:
			return false
	return true


const TREE_MODELS := ["tree_spruce", "tree_pine", "tree_beech"]
const ROCK_MODELS := ["rock_1", "rock_2", "rock_3"]
var _nature_cache := {}


func _nature(file: String) -> PackedScene:
	# Модел на природата от Blender; null, ако .glb липсва (тогава се рисува с код).
	if not _nature_cache.has(file):
		var path := "res://assets/nature/%s.glb" % file
		_nature_cache[file] = load(path) if ResourceLoader.exists(path) else null
	return _nature_cache[file]


func _add_tree(p: Vector3, s: float) -> void:
	var node = ResourceScript.new()
	node.setup("wood", 80, 0.6, 4.5 * s)
	node.position = p
	node.add_to_group("obstacles")   # гората не се минава; отсеченото дърво отваря път
	add_child(node)
	var h := absi(int(p.x * 31.0 + p.z * 17.0))
	var tree := _nature(TREE_MODELS[h % TREE_MODELS.size()])
	if tree != null:
		var inst := tree.instantiate()
		inst.scale = Vector3.ONE * s
		inst.rotation.y = float(h % 360) * PI / 180.0
		node.add_child(inst)
		node.model_node = inst
		node.stump_scene = _nature("tree_stump")
		return
	var trunk := MeshInstance3D.new()
	var tm := CylinderMesh.new()
	tm.top_radius = 0.15
	tm.bottom_radius = 0.22
	tm.height = 1.6
	tm.radial_segments = 6
	tm.material = _mat(Color("5a3b24"))
	trunk.mesh = tm
	trunk.position = Vector3(0, 0.8 * s, 0)
	trunk.scale = Vector3.ONE * s
	node.add_child(trunk)
	var crown := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.0
	cm.bottom_radius = 1.4
	cm.height = 3.6
	cm.radial_segments = 7
	cm.material = _mat(Color("2f5a2a"))
	crown.mesh = cm
	crown.position = Vector3(0, 3.2 * s, 0)
	crown.scale = Vector3.ONE * s
	node.add_child(crown)


func _add_mine(p: Vector3) -> void:
	var node = ResourceScript.new()
	node.setup("gold", 1200, 1.6, 2.0)
	node.position = p
	add_child(node)
	node.add_to_group("obstacles")
	var mine := _nature("gold_mine")
	if mine != null:
		var inst := mine.instantiate()
		inst.rotation.y = float(absi(int(p.x * 13.0 + p.z * 7.0)) % 360) * PI / 180.0
		node.add_child(inst)
		node.use_nuggets(inst)
		return
	var rock := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 1.5
	sm.radial_segments = 7
	sm.rings = 3
	sm.material = _mat(Color("7d776c"))
	rock.mesh = sm
	rock.scale = Vector3(1.7, 1.1, 1.5)
	rock.position.y = 0.4
	node.add_child(rock)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(p.x * 13.0 + p.z * 7.0)
	for i in 6:
		var a := rng.randf() * TAU
		var nug := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.35, 0.3, 0.35)
		bm.material = _mat(Color("e0b43a"))
		nug.mesh = bm
		nug.position = Vector3(cos(a) * 1.2, rng.randf_range(0.5, 1.1), sin(a) * 1.0)
		nug.rotation = Vector3(rng.randf() * 1.5, rng.randf() * 3.0, 0)
		node.add_child(nug)


func _add_rock(p: Vector3, s: float, yaw: float) -> void:
	var model := _nature(ROCK_MODELS[absi(int(p.x * 7.0 + p.z * 3.0)) % ROCK_MODELS.size()])
	if model != null:
		var inst: Node3D = model.instantiate()
		inst.position = p
		inst.scale = Vector3.ONE * s * 1.2
		inst.rotation.y = yaw
		add_child(inst)
		return
	var rock := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 1.4
	sm.radial_segments = 6
	sm.rings = 3
	sm.material = _mat(Color("8d8a82"))
	rock.mesh = sm
	rock.position = p + Vector3(0, 0.2 * s, 0)
	rock.scale = Vector3(1.3, 0.8, 1.0) * s
	rock.rotation.y = yaw
	add_child(rock)


# --- Единици и сгради ------------------------------------------------------

func _spawn_base(team: int, s: float) -> void:
	place_building("town", team, Vector3(0, 0, 34.0 * s), true)
	for i in 4:
		_spawn_unit("worker", team, Vector3(-3.0 + i * 2.0, 0, 28.5 * s))
	_spawn_unit("peltast", team, Vector3(-3.0, 0, 25.0 * s))
	_spawn_unit("peltast", team, Vector3(-1.0, 0, 25.0 * s))
	_spawn_unit("horseman", team, Vector3(2.5, 0, 25.0 * s))
	_spawn_unit("singer", team, Vector3(5.0, 0, 26.0 * s))
	if team == ENEMY and Data.diff()["ai_free_barracks"]:
		# На „Трудно“ врагът започва с готова казарма.
		place_building("barracks", team, Vector3(-7, 0, -41), true)


func _spawn_unit(kind: String, team: int, pos: Vector3):
	var data: Dictionary = Data.UNIT_TYPES[kind].duplicate(true)
	data["kind"] = kind
	var u = UnitScript.new()
	u.setup(data, team)
	u.position = pos
	u.rotation.y = 0.0 if team == PLAYER else PI
	u.hold = team == PLAYER   # твоите не тръгват сами след врага
	add_child(u)
	u.add_to_group("units")
	u.died.connect(_on_unit_died)
	u.attacked.connect(_on_ranged_attack)
	u.healed.connect(_on_heal)
	u.deposited.connect(_on_deposit)
	u.hurt.connect(_on_hurt)
	return u


func place_building(kind: String, team: int, pos: Vector3, built: bool):
	var data: Dictionary = Data.BUILDING_TYPES[kind].duplicate(true)
	data["kind"] = kind
	var b = BuildingScript.new()
	b.setup(data, team, built)
	if team == PLAYER:
		# Сградите на играча са по-здрави на по-лесна трудност.
		var m: float = Data.diff()["player_building_hp"]
		b.max_hp *= m
		b.hp *= m
	b.position = pos
	b.rotation.y = 0.0 if team == PLAYER else PI
	add_child(b)
	b.add_to_group("buildings")
	b.add_to_group("obstacles")
	b.died.connect(_on_building_died)
	b.completed.connect(_on_building_completed)
	b.trained.connect(_on_trained)
	b.shot.connect(_on_tower_shot)
	b.hurt.connect(_on_hurt)
	_nav_dirty = true
	return b


func can_place(kind: String, p: Vector3) -> bool:
	var r: float = Data.BUILDING_TYPES[kind]["radius"]
	var lim := 47.5 if kind in Data.WALL_KINDS else 46.0
	if absf(p.x) > lim or absf(p.z) > lim:
		return false
	if terrain.blocks_build(p, r):   # не в реката, на брода, моста или в скала
		return false
	var walled: bool = kind in Data.WALL_KINDS
	for o in get_tree().get_nodes_in_group("obstacles"):
		if _is_tree(o):
			continue   # дърветата се проверяват отделно (палисадата може плътно до тях)
		var op: Vector3 = o.global_position
		var fence: bool = kind in ["wall", "post"]
		if fence and o.is_in_group("buildings") and o.kind in ["wall", "post"]:
			# Парчетата палисада и стълбовете могат да се застъпват (ъгли, снаждане).
			if Vector2(op.x - p.x, op.z - p.z).length() < 0.6:
				return false
			continue
		# Стени и кули могат да се допират; другите сгради искат проход около себе си.
		var margin := 0.8
		if walled and o.is_in_group("buildings") and o.kind in Data.WALL_KINDS:
			margin = -0.05
		if Vector2(op.x - p.x, op.z - p.z).length() < r + o.radius + margin:
			return false
	for t in get_tree().get_nodes_in_group("resources"):
		var tp: Vector3 = t.global_position
		var gap := -0.2 if walled else 0.3   # палисадата може да мине плътно до дърво
		if Vector2(tp.x - p.x, tp.z - p.z).length() < r + t.radius + gap:
			return false
	return true


func team_units(team: int) -> Array:
	var out := []
	for u in get_tree().get_nodes_in_group("units"):
		if u.team == team:
			out.append(u)
	return out


func team_buildings(team: int) -> Array:
	var out := []
	for b in get_tree().get_nodes_in_group("buildings"):
		if b.team == team:
			out.append(b)
	return out


func _on_unit_died(u) -> void:
	selection.erase(u)
	_refresh_commands()


func _on_building_died(b) -> void:
	_nav_dirty = true
	if selected_building == b:
		selected_building = null
	_refresh_commands()


func _on_building_completed(b) -> void:
	if b.team == PLAYER:
		sfx.play("building_done")
	_refresh_commands()


func _on_trained(b, kind: String) -> void:
	var dir: Vector3 = -b.global_position
	dir.y = 0.0
	dir = dir.normalized() if dir.length() > 0.1 else Vector3(0, 0, -1)
	var pos: Vector3 = b.global_position + dir * (b.radius + 1.2) \
		+ Vector3(randf_range(-1.0, 1.0), 0, randf_range(-1.0, 1.0))
	var u = _spawn_unit(kind, b.team, pos)
	var rp = b.rally_point
	if rp is Vector3:
		u.order_move(rp)
	elif rp != null and is_instance_valid(rp) and rp.amount > 0:
		if u.is_worker:
			u.order_gather(rp)
		else:
			u.order_move(rp.global_position)
	if b == selected_building:
		_refresh_commands()


func alert(text: String) -> void:
	alert_text = text
	alert_time = 5.0


func _on_hurt(x) -> void:
	# Предупреждава, когато нещо твое е ударено далеч от екрана (най-много веднъж на 20 s).
	if x.team != PLAYER or elapsed - _last_hurt_alert < 20.0:
		return
	if not camera.is_position_behind(x.global_position):
		var sp := camera.unproject_position(x.global_position)
		var vs := get_viewport().get_visible_rect().size
		if Rect2(Vector2.ZERO, vs).has_point(sp):
			return   # вижда се на екрана
	_last_hurt_alert = elapsed
	alert("Нападат те: %s е под атака!" % x.display_name)


func _on_deposit(u, res_kind: String, amount: int) -> void:
	if resources[u.team].has(res_kind):
		var gain := amount
		if u.team == ENEMY:
			gain = roundi(amount * float(Data.diff()["ai_gather"]))   # трудността забавя врага
		resources[u.team][res_kind] += gain


func _on_ranged_attack(u, t) -> void:
	var p = ProjectileScript.new()
	if u.kind == "peltast":
		p.add_child(_projectile_body("javelin", Vector3(0.05, 0.05, 1.1), Color("7a5532")))
	else:
		p.add_child(_projectile_body("arrow", Vector3(0.04, 0.04, 0.8), Color("3a2a1a")))
	add_child(p)
	p.launch(u.global_position + Vector3(0, 1.7, 0), t, u, u.attack_damage)
	sfx.play("javelin" if u.kind == "peltast" else "arrow", u.global_position)


func _on_heal(u, t) -> void:
	_spark(t.global_position + Vector3(0, 1.0, 0), Color(0.45, 1.0, 0.5, 0.85), 0.3)
	_spark(u.global_position + Vector3(0, 2.0, 0), Color(1.0, 0.85, 0.35, 0.85), 0.15)


func _spark(pos: Vector3, color: Color, r: float) -> void:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = r * 2.0
	sm.radial_segments = 8
	sm.rings = 4
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = color
	sm.material = mat
	mi.mesh = sm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	mi.global_position = pos
	var tw := create_tween()
	tw.tween_property(mi, "position:y", pos.y + 1.2, 0.7)
	tw.parallel().tween_property(mi, "scale", Vector3.ONE * 0.1, 0.7)
	tw.tween_callback(mi.queue_free)


func _marker(pos: Vector3, color: Color) -> void:
	var m := TorusMesh.new()
	m.inner_radius = 0.5
	m.outer_radius = 0.65
	m.rings = 20
	m.ring_segments = 4
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	m.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	mi.global_position = Vector3(pos.x, 0.05, pos.z)
	mi.scale = Vector3(1, 0.2, 1)
	var tw := create_tween()
	tw.tween_property(mi, "scale", Vector3(0.05, 0.2, 0.05), 0.5)
	tw.tween_callback(mi.queue_free)


# --- Ресурси и обучение ----------------------------------------------------

func can_afford(team: int, cost: Dictionary) -> bool:
	for k in cost:
		if resources[team].get(k, 0) < cost[k]:
			return false
	return true


func spend(team: int, cost: Dictionary) -> void:
	for k in cost:
		resources[team][k] -= cost[k]


func refund(team: int, cost: Dictionary) -> void:
	for k in cost:
		resources[team][k] += cost[k]


func population(team: int) -> int:
	var n := team_units(team).size()
	for b in team_buildings(team):
		n += b.queue.size()
	return n


func try_train(b, kind: String) -> bool:
	if b == null or b.dead or not b.complete or b.queue.size() >= BuildingScript.MAX_QUEUE:
		return false
	var cost: Dictionary = Data.UNIT_TYPES[kind]["cost"]
	if not can_afford(b.team, cost) or population(b.team) >= Data.POP_CAP:
		return false
	spend(b.team, cost)
	b.enqueue(kind)
	return true


func _train_selected(kind: String) -> void:
	if try_train(selected_building, kind):
		_refresh_commands()


func _toggle_gate() -> void:
	if selected_building != null and selected_building.kind == "gate":
		selected_building.set_locked(not selected_building.locked)
		_nav_dirty = true
		_refresh_commands()


func _cancel_selected() -> void:
	if selected_building == null:
		return
	var k: String = selected_building.cancel_last()
	if k != "":
		refund(selected_building.team, Data.UNIT_TYPES[k]["cost"])
	_refresh_commands()


# --- Поставяне на сграда ---------------------------------------------------
# Обикновените сгради се слагат с клик. Палисадата се чертае с влачене
# (парче на всеки 2 м). Портата се слага върху парче палисада и го заменя.

var _ghost_parts: Array = []     # [MeshInstance3D, StandardMaterial3D]
var _ghost_plan: Array = []      # [позиция, ъгъл, наред ли е]
var _wall_start = null           # начало на чертаната палисада
var _gate_wall = null            # парчето палисада, което портата ще замени
var _wall_ends: Array = []       # двата края на чертаната линия (за стълбовете)
var _projectile_cache := {}      # "javelin"/"arrow" -> PackedScene или null
var rally_flag: Node3D = null    # знамето на сборния пункт (assets/buildings/rally_flag.glb)
var _flag_cloth: Node3D = null
var _last_ack := -10.0
const POST_SNAP := 1.8           # толкова близо до стълб линията се залепва за него


func start_placing(kind: String) -> void:
	_cancel_placing()
	placing_kind = kind
	_ghost = MeshInstance3D.new()   # празен възел-родител за частите
	add_child(_ghost)
	_update_ghost()


func _cancel_placing() -> void:
	placing_kind = ""
	_wall_start = null
	_gate_wall = null
	_ghost_parts.clear()
	_ghost_plan.clear()
	if _ghost != null:
		_ghost.queue_free()
		_ghost = null


func _ghost_count(n: int) -> void:
	var bd: Dictionary = Data.BUILDING_TYPES[placing_kind]
	var d: float = bd.get("depth", 0.0)
	while _ghost_parts.size() < n:
		var bm := BoxMesh.new()
		bm.size = Vector3(bd["size"], bd["height"] * 0.5, d if d > 0.0 else bd["size"])
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		bm.material = mat
		var mi := MeshInstance3D.new()
		mi.mesh = bm
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_ghost.add_child(mi)
		_ghost_parts.append([mi, mat])
	for i in _ghost_parts.size():
		_ghost_parts[i][0].visible = i < n


func _update_ghost() -> void:
	# План: [позиция, ъгъл, наред ли е, ширина в м, вид сграда, парчета за махане]
	if _ghost == null:
		return
	_ghost_plan.clear()
	var hit = _ground_point(get_viewport().get_mouse_position())
	if hit == null:
		_ghost_count(0)
		_ghost_ok = false
		return
	var p: Vector3 = hit
	var bd: Dictionary = Data.BUILDING_TYPES[placing_kind]
	var cost: Dictionary = bd["cost"]

	if placing_kind == "wall" and _wall_start != null:
		# Линия от началото до мишката. Краищата се залепват за близки стълбове,
		# а парчетата се разтягат леко, за да запълнят линията точно.
		var a: Vector3 = _wall_start
		var e: Vector3 = _snap_to_post(p)
		var line := Vector3(e.x - a.x, 0, e.z - a.z)
		var length := line.length()
		var dir := line / length if length > 0.5 else Vector3(1, 0, 0)
		if length <= 0.5:
			length = bd["size"]
			e = a + dir * length
		var n := maxi(1, roundi(length / bd["size"]))
		var seg := length / n
		var yaw := atan2(-dir.z, dir.x)
		_wall_ends = [a, e]
		# Порта в средата на линия от 4+ парчета (без нея, ако държиш Ctrl).
		var gate_at := -1
		if n >= 4 and not Input.is_key_pressed(KEY_CTRL):
			gate_at = n / 2 - 1
		var budget: Dictionary = resources[PLAYER].duplicate()
		var i := 0
		while i < n:
			var pk := "gate" if i == gate_at else "wall"
			var pieces := 2 if pk == "gate" else 1
			var q: Vector3 = a + dir * (seg * (i + pieces / 2.0))
			var ok := true
			for j in pieces:
				if not can_place("wall", a + dir * (seg * (i + j + 0.5))):
					ok = false
			var pcost: Dictionary = Data.BUILDING_TYPES[pk]["cost"]
			for k in pcost:
				if budget.get(k, 0) < pcost[k]:
					ok = false
			if ok:
				for k in pcost:
					budget[k] -= pcost[k]
			_ghost_plan.append([q, yaw, ok, seg * pieces, pk, []])
			i += pieces
	elif placing_kind == "gate":
		# Портата „щраква“ върху свое парче палисада и съседното му в същата линия.
		var w = null
		var best_d := 1.8
		for b in team_buildings(PLAYER):
			if b.kind != "wall" or not b.complete:
				continue
			var d := Vector2(b.global_position.x - p.x, b.global_position.z - p.z).length()
			if d < best_d:
				w = b
				best_d = d
		if w != null:
			var wlen: float = w.scale.x * 2.0
			var nb = null
			var nb_d := INF
			for b in team_buildings(PLAYER):
				if b == w or b.kind != "wall" or not b.complete:
					continue
				if absf(angle_difference(b.rotation.y, w.rotation.y)) > 0.05:
					continue
				var gap: float = w.global_position.distance_to(b.global_position)
				if gap > (wlen + b.scale.x * 2.0) / 2.0 + 0.3:
					continue
				var dc: float = b.global_position.distance_to(p)
				if dc < nb_d:
					nb = b
					nb_d = dc
			if nb != null:
				var center: Vector3 = (w.global_position + nb.global_position) / 2.0
				_ghost_plan.append([center, w.rotation.y, can_afford(PLAYER, cost),
					wlen + nb.scale.x * 2.0, "gate", [w, nb]])
			else:
				_ghost_plan.append([w.global_position, w.rotation.y, can_afford(PLAYER, cost), wlen, "gate", [w]])
		else:
			_ghost_plan.append([p, 0.0, false, bd["size"], "gate", []])
	else:
		p.x = snappedf(p.x, 0.5)
		p.z = snappedf(p.z, 0.5)
		_ghost_plan.append([p, 0.0, can_place(placing_kind, p) and can_afford(PLAYER, cost),
			bd["size"], placing_kind, []])

	_ghost_count(_ghost_plan.size())
	_ghost_ok = false
	for i in _ghost_plan.size():
		var plan: Array = _ghost_plan[i]
		var mi: MeshInstance3D = _ghost_parts[i][0]
		var mat: StandardMaterial3D = _ghost_parts[i][1]
		var pos: Vector3 = plan[0]
		mi.position = Vector3(pos.x, bd["height"] * 0.25, pos.z)
		mi.rotation.y = plan[1]
		mi.scale.x = plan[3] / bd["size"]
		var col := Color(0.4, 1.0, 0.4, 0.45) if plan[2] else Color(1.0, 0.3, 0.3, 0.45)
		if plan[4] == "gate" and plan[2]:
			col = Color(0.4, 0.8, 1.0, 0.5)   # портата се вижда в синьо
		mat.albedo_color = col
		if plan[2]:
			_ghost_ok = true


func _place_ghost(keep: bool) -> void:
	_update_ghost()
	var kind := placing_kind
	var placed := []
	for plan in _ghost_plan:
		var pk: String = plan[4]
		var pcost: Dictionary = Data.BUILDING_TYPES[pk]["cost"]
		if not plan[2] or not can_afford(PLAYER, pcost):
			continue
		if kind == "gate" and plan[5].is_empty():
			continue
		for old in plan[5]:
			if is_instance_valid(old):
				old.remove_silently()
		var pos: Vector3 = plan[0]
		pos.y = 0.0
		spend(PLAYER, pcost)
		var b = place_building(pk, PLAYER, pos, false)
		b.rotation.y = plan[1]
		b.scale.x = plan[3] / Data.BUILDING_TYPES[pk]["size"]
		placed.append(b)
	_nav_dirty = true
	# Стълбове в двата края на палисадата (ъгли и снаждания).
	if kind == "wall" and not placed.is_empty() and _wall_ends.size() == 2:
		if _ghost_plan[0][2]:
			_ensure_post(_wall_ends[0])
		if _ghost_plan[_ghost_plan.size() - 1][2]:
			_ensure_post(_wall_ends[1])
	if not placed.is_empty():
		# Работниците започват от най-близкото парче; после продължават сами.
		for u in selection:
			if u.is_worker:
				var nearest = placed[0]
				for b in placed:
					if u.global_position.distance_to(b.global_position) < u.global_position.distance_to(nearest.global_position):
						nearest = b
				u.order_build(nearest)
		_marker(placed[0].global_position, Color(0.55, 1.0, 0.55))
	_wall_start = null
	if not keep:
		_cancel_placing()


func _snap_to_post(p: Vector3) -> Vector3:
	# Залепва точката за най-близкия свой стълб (край или ъгъл на палисада).
	var best := p
	var best_d := POST_SNAP
	for b in team_buildings(PLAYER):
		if b.kind != "post":
			continue
		var bp: Vector3 = b.global_position
		var d := Vector2(bp.x - p.x, bp.z - p.z).length()
		if d < best_d:
			best = Vector3(bp.x, 0, bp.z)
			best_d = d
	return best


func _ensure_post(p: Vector3) -> void:
	for b in team_buildings(PLAYER):
		if b.kind == "post" and Vector2(b.global_position.x - p.x, b.global_position.z - p.z).length() < 0.4:
			return
	if absf(p.x) > 47.5 or absf(p.z) > 47.5:
		return
	place_building("post", PLAYER, Vector3(p.x, 0, p.z), true)


func _projectile_body(file: String, box: Vector3, color: Color) -> Node3D:
	# Модел от assets/units/<file>.glb (върхът към -Z, както гледа look_at); иначе пръчка от код.
	if not _projectile_cache.has(file):
		var path := "res://assets/units/%s.glb" % file
		_projectile_cache[file] = load(path) if ResourceLoader.exists(path) else null
	var scene: PackedScene = _projectile_cache[file]
	if scene != null:
		var n: Node3D = scene.instantiate()
		n.name = "Model"
		for mi in n.find_children("*", "MeshInstance3D", true, false):
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		return n
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = box
	bm.material = _mat(color)
	mi.mesh = bm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func _on_tower_shot(b, t, origin: Vector3) -> void:
	var p = ProjectileScript.new()
	p.add_child(_projectile_body("arrow", Vector3(0.04, 0.04, 0.8), Color("3a2a1a")))
	add_child(p)
	p.launch(origin, t, b, b.attack_damage)
	sfx.play("arrow", origin)


# --- Вход ------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				if placing_kind == "wall":
					var gp = _ground_point(event.position)
					_wall_start = _snap_to_post(gp) if gp != null else null
					return
				if placing_kind != "":
					_place_ghost(event.shift_pressed)
					return
				_mouse_down = true
				_dragging = false
				_drag_start = event.position
			elif placing_kind == "wall" and _wall_start != null:
				_place_ghost(event.shift_pressed)
			elif _mouse_down:
				if _dragging:
					_box_select(Rect2(_drag_start, event.position - _drag_start).abs(), event.shift_pressed)
				else:
					_click_select(event.position, event.shift_pressed)
				_mouse_down = false
				_dragging = false
				hud.drag_rect = Rect2()
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			if placing_kind != "":
				_cancel_placing()
			elif not game_over:
				_issue_order(event.position)
	elif event is InputEventMouseMotion and _mouse_down:
		if event.position.distance_to(_drag_start) > 6.0:
			_dragging = true
		if _dragging:
			hud.drag_rect = Rect2(_drag_start, event.position - _drag_start).abs()
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_ESCAPE:
				if placing_kind != "":
					_cancel_placing()
				else:
					_set_selection([])
			KEY_R:
				if game_over:
					get_tree().reload_current_scene()
			KEY_A:
				if event.ctrl_pressed:
					var army := []
					for u in team_units(PLAYER):
						if not u.is_worker:
							army.append(u)
					_set_selection(army)
			KEY_PERIOD:
				_select_idle_worker()
			KEY_F1, KEY_F2, KEY_F3:
				# Нова игра на избраната трудност.
				Data.set_difficulty({KEY_F1: "easy", KEY_F2: "normal", KEY_F3: "hard"}[event.keycode])
				get_tree().reload_current_scene()
			KEY_DELETE:
				_delete_selected()
			KEY_SPACE:
				_center_on_selection()
			KEY_M:
				sfx.toggle_music()


func _delete_selected() -> void:
	# Delete маха избраната своя сграда или избраните единици.
	if selected_building != null and is_instance_valid(selected_building):
		var b = selected_building
		if b.team != PLAYER or b.kind == "town":
			return   # Селището не се трие (загубата е при падането му)
		if not b.complete:
			refund(PLAYER, Data.BUILDING_TYPES[b.kind]["cost"])
		for k in b.queue:
			refund(PLAYER, Data.UNIT_TYPES[k]["cost"])
		b.set_selected(false)
		selected_building = null
		if _hover == b:
			_hover = null
		b.remove_silently()
		_nav_dirty = true
		_refresh_commands()
	elif not selection.is_empty():
		for u in selection.duplicate():
			if is_instance_valid(u) and u.team == PLAYER:
				u.take_damage(1.0e9, null)


func _center_on_selection() -> void:
	if selected_building != null:
		camera.center_on(selected_building.global_position)
	elif not selection.is_empty():
		var c := Vector3.ZERO
		for u in selection:
			c += u.global_position
		camera.center_on(c / selection.size())


func _select_idle_worker() -> void:
	var idle := []
	for u in team_units(PLAYER):
		if u.is_worker and u.is_idle():
			idle.append(u)
	if idle.is_empty():
		return
	# Обхожда безделниците един по един.
	var i := 0
	if selection.size() == 1 and idle.has(selection[0]):
		i = (idle.find(selection[0]) + 1) % idle.size()
	_set_selection([idle[i]])
	_center_on_selection()


func _set_selection(list: Array) -> void:
	for u in selection:
		if is_instance_valid(u):
			u.set_selected(false)
	if selected_building != null and is_instance_valid(selected_building):
		selected_building.set_selected(false)
	selected_building = null
	selection = []
	for u in list:
		if is_instance_valid(u) and not u.dead and not selection.has(u):
			selection.append(u)
			u.set_selected(true)
	_refresh_commands()


func _select_building(b) -> void:
	_set_selection([])
	selected_building = b
	b.set_selected(true)
	_refresh_commands()


func _unit_at(screen_pos: Vector2, team_filter: int):
	var best = null
	var best_d := INF
	for u in get_tree().get_nodes_in_group("units"):
		if team_filter >= 0 and u.team != team_filter:
			continue
		var base: Vector3 = u.global_position
		if camera.is_position_behind(base):
			continue
		var p0 := camera.unproject_position(base)
		var p1 := camera.unproject_position(base + Vector3(0, u.bar_height, 0))
		var mid := (p0 + p1) * 0.5
		var r := maxf(16.0, p0.distance_to(p1) * 0.6)
		var d := screen_pos.distance_to(mid)
		if d < r and d < best_d:
			best = u
			best_d = d
	return best


func _raycast(screen_pos: Vector2, mask: int):
	var from := camera.project_ray_origin(screen_pos)
	var to := from + camera.project_ray_normal(screen_pos) * 400.0
	var q := PhysicsRayQueryParameters3D.create(from, to, mask)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return null
	var obj = hit["collider"].get_parent()
	if obj == null or not is_instance_valid(obj):
		return null
	return obj


func _click_select(screen_pos: Vector2, add: bool) -> void:
	var u = _unit_at(screen_pos, PLAYER)
	if u != null:
		var list: Array = selection.duplicate() if add else []
		if add and list.has(u):
			list.erase(u)
		else:
			list.append(u)
		_set_selection(list)
		return
	var b = _raycast(screen_pos, LAYER_BUILDINGS)
	if b != null and b.is_in_group("buildings") and not add:
		_select_building(b)
		return
	if not add:
		_set_selection([])


func _box_select(rect: Rect2, add: bool) -> void:
	var list: Array = selection.duplicate() if add else []
	for u in team_units(PLAYER):
		var p3: Vector3 = u.global_position + Vector3(0, 1.0, 0)
		if camera.is_position_behind(p3):
			continue
		if rect.has_point(camera.unproject_position(p3)):
			list.append(u)
	_set_selection(list)


func _ground_point(screen_pos: Vector2):
	var from := camera.project_ray_origin(screen_pos)
	var dir := camera.project_ray_normal(screen_pos)
	return Plane(Vector3.UP, 0.0).intersects_ray(from, dir)


func _issue_order(screen_pos: Vector2) -> void:
	# Избрана сграда: десният клик задава сборен пункт.
	if selected_building != null:
		if selected_building.team != PLAYER:
			return
		var res = _raycast(screen_pos, LAYER_RESOURCES)
		if res != null and res.is_in_group("resources"):
			selected_building.rally_point = res
			_marker(res.global_position, Color(1.0, 0.85, 0.35))
		else:
			var g = _ground_point(screen_pos)
			if g != null:
				selected_building.rally_point = g
				_marker(g, Color(0.55, 1.0, 0.55))
		return

	if selection.is_empty():
		return
	var clicked = _unit_at(screen_pos, -1)
	var obj = null
	if clicked == null:
		obj = _raycast(screen_pos, LAYER_BUILDINGS | LAYER_RESOURCES)

	# Враг (единица или сграда): атака.
	var enemy = null
	if clicked != null and clicked.team != PLAYER:
		enemy = clicked
	elif obj != null and obj.is_in_group("buildings") and obj.team != PLAYER:
		enemy = obj
	if enemy != null:
		var lead = null
		for u in selection:
			if not u.is_healer():
				u.order_attack(enemy)
				if lead == null:
					lead = u
		for u in selection:
			if u.is_healer() and lead != null:
				u.order_follow(lead)
		_marker(enemy.global_position, Color(1, 0.3, 0.25))
		_flash_outline(enemy, Color(1.0, 0.25, 0.2))
		_ack()
		return

	var others := []
	# Ресурс: работниците събират, останалите отиват натам.
	if obj != null and obj.is_in_group("resources"):
		var any_worker := false
		for u in selection:
			if u.is_worker:
				u.order_gather(obj)
				any_worker = true
			else:
				others.append(u)
		_marker(obj.global_position, Color(1.0, 0.85, 0.35))
		if any_worker:
			_flash_outline(obj, Color(1.0, 0.85, 0.2))
		if not others.is_empty():
			_formation_move(others, obj.global_position)
		_ack()
		return

	# Недовършена своя сграда: работниците строят.
	if obj != null and obj.is_in_group("buildings") and obj.team == PLAYER and not obj.complete:
		for u in selection:
			if u.is_worker:
				u.order_build(obj)
			else:
				others.append(u)
		if not others.is_empty():
			_formation_move(others, obj.global_position)
		_ack()
		return

	var hit = _ground_point(screen_pos)
	if hit == null:
		return
	var point: Vector3 = hit
	point.x = clampf(point.x, -47.0, 47.0)
	point.z = clampf(point.z, -47.0, 47.0)

	if clicked != null and clicked.team == PLAYER:
		# Свой воин: певците го следват, останалите отиват при него.
		for u in selection:
			if u.is_healer() and u != clicked:
				u.order_follow(clicked)
			else:
				others.append(u)
		_formation_move(others, point)
		_ack()
		return

	_formation_move(selection, point)
	_ack()


func order_to_point(point: Vector3) -> void:
	# Десен клик по миникартата: избраните отиват там (сграда – сборен пункт).
	if game_over or placing_kind != "":
		return
	point.x = clampf(point.x, -47.0, 47.0)
	point.z = clampf(point.z, -47.0, 47.0)
	if selected_building != null:
		if selected_building.team == PLAYER:
			selected_building.rally_point = point
			_marker(point, Color(0.55, 1.0, 0.55))
		return
	if not selection.is_empty():
		_formation_move(selection, point)
		_ack()


func _ack() -> void:
	# Кратък глас „Да!“ при заповед към твоите единици (не по-често от веднъж на 0,8 s).
	var now := Time.get_ticks_msec() / 1000.0
	if now - _last_ack < 0.8:
		return
	for u in selection:
		if is_instance_valid(u) and u.team == PLAYER:
			_last_ack = now
			sfx.play("ack", null, -3.0)
			return


func _make_rally_flag() -> void:
	# Знамето стои на сборния пункт, докато е избрана твоя сграда с такъв. Без .glb – няма знаме.
	var path := "res://assets/buildings/rally_flag.glb"
	if not ResourceLoader.exists(path):
		return
	rally_flag = (load(path) as PackedScene).instantiate()
	rally_flag.name = "RallyFlag"
	Data.paint_team(rally_flag, BuildingScript.TEAM_COLORS[PLAYER])
	_flag_cloth = rally_flag.find_child("Flag_Cloth", true, false) as Node3D
	rally_flag.visible = false
	add_child(rally_flag)


func _update_rally_flag() -> void:
	if rally_flag == null:
		return
	var pos = null
	var b = selected_building
	if b != null and is_instance_valid(b) and not b.dead and b.team == PLAYER:
		var rp = b.rally_point
		if rp is Vector3:
			pos = rp
		elif rp != null and is_instance_valid(rp):
			pos = rp.global_position
	rally_flag.visible = pos != null
	if pos != null:
		rally_flag.global_position = Vector3(pos.x, terrain.height_at(pos) if terrain else 0.0, pos.z)
		if _flag_cloth:
			_flag_cloth.rotation.y = sin(Time.get_ticks_msec() / 1000.0 * 2.6) * 0.3


func _formation_move(units: Array, point: Vector3) -> void:
	if units.is_empty():
		return
	# Строй: квадратна мрежа, обърната по посоката на движение.
	var center := Vector3.ZERO
	var spacing := 1.8
	for u in units:
		center += u.global_position
		if u.kind == "horseman":
			spacing = 2.6
	center /= units.size()
	var fwd := point - center
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.1 else Vector3(0, 0, -1)
	var right := fwd.cross(Vector3.UP)
	var n := units.size()
	var cols := int(ceil(sqrt(float(n))))
	for i in n:
		var row := floori(float(i) / cols)
		var col := i % cols
		var off := right * (col - (cols - 1) / 2.0) * spacing - fwd * row * spacing
		units[i].order_move(point + off)
	_marker(point, Color(0.55, 1.0, 0.55))


# --- Търсене на път --------------------------------------------------------
# Решетка 1×1 м с A*. Сградите, палисадата и златните жили са непроходими.
# Портата е проходима само за своя отбор и само ако не е заключена.
# Дърветата също са непроходими: работникът сече гората от края навътре
# (вж. can_reach_resource), а отсеченото дърво отваря път.

func _init_nav() -> void:
	for t in 2:
		var g := AStarGrid2D.new()
		g.region = Rect2i(-NAV_HALF, -NAV_HALF, NAV_HALF * 2, NAV_HALF * 2)
		g.cell_size = Vector2(1, 1)
		g.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
		g.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
		g.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
		g.update()
		_grids.append(g)
	_rebuild_nav()


func _rebuild_nav() -> void:
	_nav_dirty = false
	_nav_timer = 3.0   # и периодично, заради изкопаните жили
	for g in _grids:
		g.fill_solid_region(g.region, false)
		for c in terrain.solid:   # реката и скалите
			if g.is_in_boundsv(c):
				g.set_point_solid(c, true)
	for b in get_tree().get_nodes_in_group("buildings"):
		for t in 2:
			if b.kind == "gate" and b.team == t and not b.locked:
				continue
			_mark_building(_grids[t], b)
	for r in get_tree().get_nodes_in_group("resources"):
		if r.is_in_group("obstacles"):
			var clear := TREE_CLEAR if _is_tree(r) else NAV_CLEAR
			for g in _grids:
				_mark_circle(g, r.global_position, r.radius + clear)


func _is_tree(o) -> bool:
	return o.is_in_group("resources") and o.kind == "wood"


func nav_changed() -> void:
	_nav_dirty = true


func can_reach_resource(team: int, r) -> bool:
	# Може ли единица да застане до ресурса: има ли свободна клетка на една
	# ръка разстояние от него. Дърветата навътре в гората се сечат след крайните.
	if not _is_tree(r):
		return true
	if _nav_dirty:
		_rebuild_nav()
	var g: AStarGrid2D = _grids[team]
	var c: Vector3 = r.global_position
	var reach: float = r.radius + TREE_CLEAR + 0.9
	for ix in range(floori(c.x - reach), ceili(c.x + reach) + 1):
		for iz in range(floori(c.z - reach), ceili(c.z + reach) + 1):
			var id := Vector2i(ix, iz)
			if g.is_in_boundsv(id) and not g.is_point_solid(id) 					and Vector2(ix + 0.5 - c.x, iz + 0.5 - c.z).length() <= reach:
				return true
	return false


func _mark_building(g: AStarGrid2D, b) -> void:
	var he: Vector2 = b.footprint()
	var sx: float = b.scale.x
	var inv: Transform3D = b.global_transform.affine_inverse()
	var bp: Vector3 = b.global_position
	var reach := maxf(he.x * sx, he.y) + NAV_CLEAR + 1.0
	for ix in range(floori(bp.x - reach), ceili(bp.x + reach) + 1):
		for iz in range(floori(bp.z - reach), ceili(bp.z + reach) + 1):
			var id := Vector2i(ix, iz)
			if not g.is_in_boundsv(id):
				continue
			var l: Vector3 = inv * Vector3(ix + 0.5, 0, iz + 0.5)
			var dx := maxf(absf(l.x) - he.x, 0.0) * sx
			var dz := maxf(absf(l.z) - he.y, 0.0)
			if dx * dx + dz * dz <= NAV_CLEAR * NAV_CLEAR:
				g.set_point_solid(id, true)


func _mark_circle(g: AStarGrid2D, c: Vector3, r: float) -> void:
	for ix in range(floori(c.x - r), ceili(c.x + r) + 1):
		for iz in range(floori(c.z - r), ceili(c.z + r) + 1):
			var id := Vector2i(ix, iz)
			if g.is_in_boundsv(id) and Vector2(ix + 0.5 - c.x, iz + 0.5 - c.z).length() <= r:
				g.set_point_solid(id, true)


func _cell(p: Vector3) -> Vector2i:
	return Vector2i(clampi(floori(p.x), -NAV_HALF, NAV_HALF - 1), clampi(floori(p.z), -NAV_HALF, NAV_HALF - 1))


func _nearest_free(g: AStarGrid2D, c: Vector2i) -> Vector2i:
	if not g.is_point_solid(c):
		return c
	for r in range(1, 5):
		for dx in range(-r, r + 1):
			for dz in range(-r, r + 1):
				var id := c + Vector2i(dx, dz)
				if g.is_in_boundsv(id) and not g.is_point_solid(id):
					return id
	return c


func find_path(team: int, from: Vector3, to: Vector3) -> PackedVector3Array:
	if _nav_dirty:
		_rebuild_nav()
	var g: AStarGrid2D = _grids[team]
	var a := _nearest_free(g, _cell(from))
	var ids := g.get_id_path(a, _cell(to), true)
	var out := PackedVector3Array()
	if ids.size() < 2:
		return out
	# Изглаждане: от всяка точка тръгва право към най-далечната клетка от пътя,
	# до която се вижда без препятствие. Така пътят не е стъпаловиден по решетката.
	# Проверява се само до завоите на пътя (по-евтино от всяка клетка).
	var pts: Array[Vector2] = [Vector2(ids[0].x + 0.5, ids[0].y + 0.5)]
	for k in range(1, ids.size()):
		if k < ids.size() - 1 and ids[k] - ids[k - 1] == ids[k + 1] - ids[k]:
			continue
		pts.append(Vector2(ids[k].x + 0.5, ids[k].y + 0.5))
	var start := Vector2(from.x, from.z)
	if _cell(from) != a or not _clear_line(g, start, pts[0]):
		start = pts[0]   # стои в препятствие: първо излиза до свободната клетка
		out.append(Vector3(start.x, 0, start.y))
	var i := 0
	while i < pts.size() - 1:
		var j := i + 1
		while j + 1 < pts.size() and _clear_line(g, start, pts[j + 1]):
			j += 1
		out.append(Vector3(pts[j].x, 0, pts[j].y))
		start = pts[j]
		i = j
	return out


func _clear_line(g: AStarGrid2D, a: Vector2, b: Vector2) -> bool:
	# Права линия без непроходими клетки, с поле от по 0,3 м встрани.
	var v := b - a
	var length := v.length()
	if length < 0.001:
		return true
	var side := Vector2(-v.y, v.x) / length * 0.3
	var steps := ceili(length / 0.25)
	for s in steps + 1:
		var p := a + v * (float(s) / steps)
		for off in [Vector2.ZERO, side, -side]:
			var q: Vector2 = p + off
			var id := Vector2i(floori(q.x), floori(q.y))
			if not g.is_in_boundsv(id) or g.is_point_solid(id):
				return false
	return true


# --- Контур при посочване --------------------------------------------------

func _outline_mat(color: Color) -> StandardMaterial3D:
	var key := color.to_html()
	if not _outline_mats.has(key):
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = color
		m.cull_mode = BaseMaterial3D.CULL_FRONT
		m.grow = true
		m.grow_amount = 0.06
		_outline_mats[key] = m
	return _outline_mats[key]


func _hover_candidate() -> Array:
	# Какво ще стане с десен клик тук: [обект, цвят] или [].
	if selection.is_empty() or placing_kind != "" or _dragging:
		return []
	var has_worker := false
	for u in selection:
		if u.is_worker:
			has_worker = true
	var mp := get_viewport().get_mouse_position()
	var u2 = _unit_at(mp, -1)
	if u2 != null:
		if u2.team != PLAYER:
			return [u2, Color(1.0, 0.25, 0.2)]
		return []
	var obj = _raycast(mp, LAYER_BUILDINGS | LAYER_RESOURCES)
	if obj == null:
		return []
	if obj.is_in_group("resources"):
		return [obj, Color(1.0, 0.85, 0.2)] if has_worker else []
	if obj.is_in_group("buildings"):
		if obj.team != PLAYER:
			return [obj, Color(1.0, 0.25, 0.2)]
		if not obj.complete and has_worker:
			return [obj, Color(0.4, 1.0, 0.4)]
	return []


func _update_hover() -> void:
	var cand := _hover_candidate()
	var obj = cand[0] if not cand.is_empty() else null
	if _hover != null and (not is_instance_valid(_hover) or _hover != obj):
		if is_instance_valid(_hover):
			_hover.set_outline(null)
		_hover = null
	if obj != null:
		_hover = obj
		obj.set_outline(_outline_mat(cand[1]))


func _flash_outline(obj, color: Color) -> void:
	# След заповед целта свети още малко, за да се види какво е избрано.
	obj.set_outline(_outline_mat(color))
	var tw := create_tween()
	tw.tween_interval(1.2)
	tw.tween_callback(_unflash.bind(obj))


func _unflash(obj) -> void:
	if is_instance_valid(obj) and obj != _hover:
		obj.set_outline(null)


# --- Бутони ----------------------------------------------------------------

func _refresh_commands() -> void:
	if hud == null:
		return
	var defs := []
	var has_worker := false
	for u in selection:
		if u.is_worker:
			has_worker = true
	if has_worker:
		for k in Data.BUILD_MENU:
			var bd: Dictionary = Data.BUILDING_TYPES[k]
			defs.append({"text": bd["name"], "cost": bd["cost"], "action": start_placing.bind(k), "icon": k})
	elif selected_building != null and selected_building.team == PLAYER and selected_building.complete 			and selected_building.kind == "gate":
		var txt := "Отключи портата" if selected_building.locked else "Заключи портата"
		var ico := "gate_unlock" if selected_building.locked else "gate_lock"
		defs.append({"text": txt, "cost": {}, "action": _toggle_gate, "plain": true, "icon": ico})
	elif selected_building != null and selected_building.team == PLAYER and selected_building.complete:
		for k in selected_building.trains:
			var ud: Dictionary = Data.UNIT_TYPES[k]
			defs.append({"text": ud["name"], "cost": ud["cost"], "action": _train_selected.bind(k), "pop": true, "icon": k})
		if not selected_building.trains.is_empty():
			defs.append({"text": "Отказ", "cost": {}, "action": _cancel_selected, "cancel": true, "icon": "cancel"})
	hud.set_commands(defs)


# --- Цикъл и край на играта ------------------------------------------------

func _process(delta: float) -> void:
	if placing_kind != "":
		_update_ghost()
	_update_hover()
	_update_rally_flag()
	_nav_timer -= delta
	if _nav_dirty or _nav_timer <= 0.0:
		_rebuild_nav()
	if game_over:
		return
	elapsed += delta
	alert_time = maxf(alert_time - delta, 0.0)
	_check_end()


func _has_town(team: int) -> bool:
	for b in team_buildings(team):
		if b.kind == "town":
			return true
	return false


func _check_end() -> void:
	if not _has_town(ENEMY):
		game_over = true
		result_text = "Победа! Вражеското селище падна."
	elif not _has_town(PLAYER):
		game_over = true
		result_text = "Поражение… Селището ти е разрушено."
	if game_over:
		_cancel_placing()


func status_text() -> String:
	var t := int(elapsed)
	var s := "%s   ·   Време %02d:%02d   ·   Твоите единици: %d   ·   Врагът: %d" % [
		Data.diff()["name"], t / 60, t % 60, team_units(PLAYER).size(), team_units(ENEMY).size()]
	if ai != null:
		s += "   ·   " + ai.wave_text()
	return s


func resource_text() -> String:
	var r: Dictionary = resources[PLAYER]
	return "Дърво %d    Злато %d    Население %d/%d" % [
		r["wood"], r["gold"], population(PLAYER), Data.POP_CAP]


func selection_lines() -> PackedStringArray:
	var lines := PackedStringArray()
	if selected_building != null and is_instance_valid(selected_building):
		var b = selected_building
		var owner_txt := "" if b.team == PLAYER else " (враг)"
		lines.append("%s%s – %d/%d живот" % [b.display_name, owner_txt, int(b.hp), int(b.max_hp)])
		if not b.complete:
			lines.append("Строи се: %d%%" % int(b.progress * 100.0))
		elif not b.queue.is_empty():
			lines.append("Обучава: %s %d%%" % [Data.UNIT_TYPES[b.queue[0]]["name"], int(b.train_progress() * 100.0)])
			if b.queue.size() > 1:
				lines.append("На опашка още: %d" % (b.queue.size() - 1))
		if b.team == PLAYER and not b.trains.is_empty():
			lines.append("Десен клик по земята или ресурс: сборен пункт")
		return lines
	var counts := {}
	for u in selection:
		counts[u.display_name] = counts.get(u.display_name, 0) + 1
	if not counts.is_empty():
		lines.append("Избрани:")
		for k in counts:
			lines.append("  %s × %d" % [k, counts[k]])
	return lines
