extends Node3D
## Сграда: строи се от работници, обучава единици, може да бъде разрушена.
## Изглед: модел от game/assets/buildings, а ако липсва – сива кутия от примитиви.

signal died(building)
signal completed(building)
signal trained(building, unit_kind)
signal shot(building, target, origin) # стрелец стреля: main хвърля стрела от origin
signal hurt(building)                # ударена: main показва известие

const Data := preload("res://scripts/game_data.gd")
const TEAM_COLORS := [Color(0.25, 0.55, 1.0), Color(0.95, 0.25, 0.2)]
const MAX_QUEUE := 10
const ARCHER_MODEL := "res://assets/units/archer.glb"
const ARCHER_RELEASE := 0.5   # секундата в Attack на стрелеца, когато пуска стрелата (кадър 12 от 24)
const MODELS := {
	"town": "res://assets/buildings/settlement.glb",
	"storehouse": "res://assets/buildings/storehouse.glb",
	"barracks": "res://assets/buildings/barracks.glb",
	"shrine": "res://assets/buildings/shrine.glb",
	"tower": "res://assets/buildings/tower.glb",
	"wall": "res://assets/buildings/palisade.glb",
	"post": "res://assets/buildings/post.glb",
	"gate": "res://assets/buildings/gate.glb",
}
# Скеле по време на строеж: [път, страна на квадрата в модела, м]. Ако файлът липсва,
# се взима следващият в списъка и се мащабира по X/Z до отпечатъка. Без скеле = само сплескване.
const SCAFFOLDS := {
	"town": [["res://assets/buildings/scaffold_6.glb", 6.0]],
	"barracks": [["res://assets/buildings/scaffold_5.glb", 5.0], ["res://assets/buildings/scaffold_4_5.glb", 4.5]],
	"shrine": [["res://assets/buildings/scaffold_4_5.glb", 4.5], ["res://assets/buildings/scaffold_5.glb", 5.0]],
	"storehouse": [["res://assets/buildings/scaffold_3.glb", 3.0]],
	"tower": [["res://assets/buildings/scaffold_tower.glb", 2.6], ["res://assets/buildings/scaffold_3.glb", 3.0]],
}
# Руини при разрушаване (стените нямат): [път, страна в модела, м].
const RUINS_SMALL := ["res://assets/buildings/ruins_small.glb", 3.0]
const RUINS_LARGE := ["res://assets/buildings/ruins_large.glb", 6.0]
const RUINS_KINDS := {"storehouse": RUINS_SMALL, "tower": RUINS_SMALL,
	"barracks": RUINS_LARGE, "shrine": RUINS_LARGE, "town": RUINS_LARGE}
const RUINS_LIFETIME := 90.0  # после руините потъват в земята

var team := 0
var kind := ""
var display_name := ""
var max_hp := 500.0
var hp := 500.0
var size := 4.0
var height := 3.0
var radius := 2.5
var bar_height := 4.0
var build_time := 30.0
var trains: Array = []
var is_dropoff := false
var depth := 0.0            # дебелина (палисада и порта); 0 = квадратна сграда
var passable_team := -1     # портата пуска своите
var locked := false         # заключена порта не пуска никого
var _lock_bar: MeshInstance3D
var _doors: Array = []      # пантите на двете крила
var _archers: Array = []    # стрелците (кула и селище)
var _next_archer := 0
var _alarm := false         # враг наблизо: стрелците излизат
var _alarm_check := 0.0
var _door_check := 0.0
var _door_open := false
var attack_range := 0.0
var attack_damage := 0.0
var attack_cooldown := 1.0
var _atk_cd := 0.0

var complete := false
var dead := false
var selected := false
var progress := 0.0
var queue: Array = []
var train_time := 1.0
var train_elapsed := 0.0
var rally_point = null      # Vector3 или ресурс (за работниците)

var _body: Node3D
var _scaffold: Node3D       # скелето (null, ако го няма или сградата е готова)
var _flag: Node3D
var _sel_ring: MeshInstance3D
var _static: StaticBody3D


func setup(data: Dictionary, p_team: int, built: bool) -> void:
	team = p_team
	kind = data["kind"]
	display_name = data["name"]
	max_hp = data["hp"]
	size = data["size"]
	height = data["height"]
	radius = data["radius"]
	bar_height = height + 1.5
	build_time = data["time"]
	trains = data["trains"].duplicate()
	is_dropoff = data["dropoff"]
	depth = data.get("depth", 0.0)
	if data.get("gate", false):
		passable_team = team
	if data.has("attack"):
		attack_range = data["attack"]["range"]
		attack_damage = data["attack"]["damage"]
		attack_cooldown = data["attack"]["cooldown"]

	_body = Node3D.new()
	add_child(_body)
	_build_visual()

	_flag = Node3D.new()
	add_child(_flag)
	if data.get("flag", true):
		var corner := size / 2.0 - 0.3
		_box(_flag, Vector3(0.08, height + 1.4, 0.08), Vector3(corner, (height + 1.4) / 2.0, corner), Color("5a3b24"))
		_box(_flag, Vector3(0.9, 0.55, 0.05), Vector3(corner - 0.5, height + 1.1, corner), TEAM_COLORS[team])
	elif kind == "gate":
		# Малко знаме на портата, за да се вижда чия е.
		_box(_flag, Vector3(0.5, 0.35, 0.05), Vector3(0, height + 0.35, 0), TEAM_COLORS[team])

	# Тяло за избиране с мишката (слой 1 = сгради).
	_static = StaticBody3D.new()
	_static.collision_layer = 1
	_static.collision_mask = 0
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(size, height, depth if depth > 0.0 else size)
	cs.shape = bs
	cs.position.y = height / 2.0
	_static.add_child(cs)
	add_child(_static)

	_sel_ring = _ring(radius + 0.2, radius + 0.35, Color(1, 1, 0.85))
	_sel_ring.visible = false
	add_child(_sel_ring)

	if built:
		complete = true
		progress = 1.0
		hp = max_hp
	else:
		hp = max_hp * 0.1
		_scaffold = _load_scaled(SCAFFOLDS.get(kind, []))
		if _scaffold:
			add_child(_scaffold)
	_update_construction()


func _load_scaled(options: Array) -> Node3D:
	# Първият наличен модел от [[път, страна], ...], мащабиран по X/Z до size.
	for opt in options:
		if ResourceLoader.exists(opt[0]):
			var n: Node3D = (load(opt[0]) as PackedScene).instantiate()
			var s: float = size / float(opt[1])
			n.scale = Vector3(s, 1.0, s)
			return n
	return null


func _build_visual() -> void:
	if _build_model():
		return
	_build_greybox()


func _build_model() -> bool:
	# Модел от Blender (game/assets/buildings). Ако го няма, остава сивата кутия.
	if not MODELS.has(kind) or not ResourceLoader.exists(MODELS[kind]):
		return false
	var model: Node3D = (load(MODELS[kind]) as PackedScene).instantiate()
	# В Blender лицето е към -Y, т.е. към +Z в Godot: вратите гледат към камерата
	# (камерата на играча гледа от юг, +Z). Затова моделът не се обръща.
	_body.add_child(model)
	Data.paint_team(model, TEAM_COLORS[team])
	match kind:
		"town":
			for x in [-1.6, 1.6]:
				_build_archer(Vector3(x, 0, size / 2.0 + 0.7))
		"tower":
			_build_archer(Vector3(0, 5.0, 0))  # горната площадка е на 5 м
		"gate":
			# Крилата имат начало в пантата: ляво (-X) и дясно (+X).
			for leaf_name in ["GateLeaf_L", "GateLeaf_R"]:
				var leaf := model.find_child(leaf_name, true, false) as Node3D
				if leaf:
					_doors.append(leaf)
			_lock_bar = _box(_body, Vector3(size - 0.6, 0.2, 0.3), Vector3(0, 1.1, 0), Color("3a3a3a"))
			_lock_bar.visible = false
	return true


func _build_greybox() -> void:
	var stone := Color("8b857a")
	var wood := Color("7a5532")
	var wall := Color("b39b72")
	match kind:
		"town":
			_box(_body, Vector3(size, 2.4, size), Vector3(0, 1.2, 0), wall)
			var roof := CylinderMesh.new()
			roof.top_radius = 0.0
			roof.bottom_radius = size * 0.78
			roof.height = 1.8
			roof.radial_segments = 4
			roof.material = _mat(wood)
			var mi := MeshInstance3D.new()
			mi.mesh = roof
			mi.position.y = 2.4 + 0.9
			mi.rotation.y = PI / 4.0
			_body.add_child(mi)
			_box(_body, Vector3(1.2, 1.6, 0.1), Vector3(0, 0.8, -size / 2.0 - 0.02), wood)
			# При нападение пред вратата излизат двама стрелци.
			for x in [-1.6, 1.6]:
				_build_archer(Vector3(x, 0, -size / 2.0 - 0.7))
		"storehouse":
			_box(_body, Vector3(size, 1.8, size), Vector3(0, 0.9, 0), wall)
			_box(_body, Vector3(size + 0.3, 0.3, size + 0.3), Vector3(0, 1.95, 0), wood)
			for x in [-0.7, 0.7]:
				_box(_body, Vector3(0.6, 0.6, 0.6), Vector3(x, 0.3, -size / 2.0 - 0.5), wood)
		"barracks":
			_box(_body, Vector3(size, 2.0, size * 0.75), Vector3(0, 1.0, 0), wall)
			var prism := PrismMesh.new()
			prism.size = Vector3(size + 0.3, 1.2, size * 0.75 + 0.3)
			prism.material = _mat(wood)
			var pm := MeshInstance3D.new()
			pm.mesh = prism
			pm.position.y = 2.6
			_body.add_child(pm)
			# Стойка с копия отпред.
			for i in 4:
				_box(_body, Vector3(0.05, 1.8, 0.05), Vector3(-0.9 + i * 0.6, 0.9, -size * 0.375 - 0.6), wood)
		"shrine":
			var base := CylinderMesh.new()
			base.top_radius = size * 0.45
			base.bottom_radius = size * 0.5
			base.height = 0.5
			base.radial_segments = 10
			base.material = _mat(stone)
			var bm := MeshInstance3D.new()
			bm.mesh = base
			bm.position.y = 0.25
			_body.add_child(bm)
			for i in 6:
				var a := TAU * i / 6.0
				_box(_body, Vector3(0.45, 2.4, 0.45), Vector3(cos(a) * size * 0.36, 1.7, sin(a) * size * 0.36), stone)
			_box(_body, Vector3(1.0, 0.9, 0.7), Vector3(0, 0.95, 0), Color("d4a73a"))
		"wall":
			# Пет заострени кола по дължината (по местната ос X).
			for i in 5:
				var x := -0.8 + i * 0.4
				var h := height - 0.15 * float(i % 2)
				var pole := CylinderMesh.new()
				pole.top_radius = 0.2
				pole.bottom_radius = 0.2
				pole.height = h
				pole.radial_segments = 6
				pole.material = _mat(wood)
				var lm := MeshInstance3D.new()
				lm.mesh = pole
				lm.position = Vector3(x, h / 2.0, 0)
				_body.add_child(lm)
				var tip := CylinderMesh.new()
				tip.top_radius = 0.0
				tip.bottom_radius = 0.2
				tip.height = 0.4
				tip.radial_segments = 6
				tip.material = _mat(wood)
				var tmi := MeshInstance3D.new()
				tmi.mesh = tip
				tmi.position = Vector3(x, h + 0.2, 0)
				_body.add_child(tmi)
			_box(_body, Vector3(size, 0.15, 0.45), Vector3(0, 1.4, 0.05), Color("5a3b24"))
		"post":
			var pm := CylinderMesh.new()
			pm.top_radius = 0.3
			pm.bottom_radius = 0.34
			pm.height = height
			pm.radial_segments = 8
			pm.material = _mat(wood)
			var pmi := MeshInstance3D.new()
			pmi.mesh = pm
			pmi.position.y = height / 2.0
			_body.add_child(pmi)
			var cap := CylinderMesh.new()
			cap.top_radius = 0.0
			cap.bottom_radius = 0.3
			cap.height = 0.45
			cap.radial_segments = 8
			cap.material = _mat(wood)
			var cmi := MeshInstance3D.new()
			cmi.mesh = cap
			cmi.position.y = height + 0.22
			_body.add_child(cmi)
			_box(_body, Vector3(0.75, 0.15, 0.75), Vector3(0, 1.4, 0), Color("5a3b24"))
		"gate":
			# Двойна порта: два стълба, греда отгоре и две крила на панти.
			var half := size / 2.0
			for x in [-half + 0.2, half - 0.2]:
				_box(_body, Vector3(0.4, height, 0.6), Vector3(x, height / 2.0, 0), wood)
			_box(_body, Vector3(size + 0.3, 0.35, 0.65), Vector3(0, height - 0.15, 0), wood)
			var leaf_w := half - 0.4
			for side in [-1.0, 1.0]:
				var hinge := Node3D.new()
				hinge.position = Vector3(side * (half - 0.4), 0, 0)
				_body.add_child(hinge)
				_box(hinge, Vector3(leaf_w, 2.2, 0.12), Vector3(-side * leaf_w / 2.0, 1.1, 0), Color("5a3b24"))
				_box(hinge, Vector3(leaf_w, 0.12, 0.16), Vector3(-side * leaf_w / 2.0, 1.6, 0), wood)
				_doors.append(hinge)
			# Резе: вижда се, когато портата е заключена.
			_lock_bar = _box(_body, Vector3(size - 0.6, 0.2, 0.3), Vector3(0, 1.1, 0), Color("3a3a3a"))
			_lock_bar.visible = false
		"tower":
			# Дървена кула: четири стълба, площадка с парапет и покрив.
			var leg := size / 2.0 - 0.25
			for p in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
				_box(_body, Vector3(0.25, height - 0.2, 0.25), Vector3(p.x * leg, (height - 0.2) / 2.0, p.y * leg), wood)
			_box(_body, Vector3(size, 0.2, size), Vector3(0, height - 2.2, 0), Color("5a3b24"))
			for p in [Vector3(0, 0, 1), Vector3(0, 0, -1), Vector3(1, 0, 0), Vector3(-1, 0, 0)]:
				var along := absf(p.z) > 0.5
				var sz := Vector3(size, 0.8, 0.12) if along else Vector3(0.12, 0.8, size)
				_box(_body, sz, Vector3(p.x * size / 2.0, height - 1.7, p.z * size / 2.0), wall)
			var roof := CylinderMesh.new()
			roof.top_radius = 0.0
			roof.bottom_radius = size * 0.8
			roof.height = 1.2
			roof.radial_segments = 4
			roof.material = _mat(Color("5a3b24"))
			var rm := MeshInstance3D.new()
			rm.mesh = roof
			rm.position.y = height + 0.4
			rm.rotation.y = PI / 4.0
			_body.add_child(rm)
			_build_archer(Vector3(0, height - 2.1, 0))
		_:
			_box(_body, Vector3(size, height, size), Vector3(0, height / 2.0, 0), wall)


func _build_archer(pos: Vector3) -> void:
	# Тракийски стрелец: туника в цвета на отбора, лисича шапка и лък.
	# Не е дете на _body, за да не се сплесква, докато сградата се строи.
	# Показва се само когато врагът е наблизо.
	var archer := Node3D.new()
	archer.position = pos
	add_child(archer)
	archer.visible = false
	_archers.append(archer)
	if ResourceLoader.exists(ARCHER_MODEL):
		# Моделът гледа към +Z (Blender -Y), а стрелецът се цели с -Z: обръщаме го.
		var model: Node3D = (load(ARCHER_MODEL) as PackedScene).instantiate()
		model.rotation.y = PI
		archer.add_child(model)
		Data.paint_team(model, TEAM_COLORS[team])
		var players := model.find_children("*", "AnimationPlayer", true, false)
		if not players.is_empty() and (players[0] as AnimationPlayer).has_animation("Attack"):
			var ap: AnimationPlayer = players[0]
			if ap.has_animation("Idle"):
				ap.get_animation("Idle").loop_mode = Animation.LOOP_LINEAR
				ap.play("Idle")
			ap.animation_finished.connect(func(_n): ap.play("Idle", 0.2))
			archer.set_meta("anim", ap)
		return
	var body := MeshInstance3D.new()
	var cm := CapsuleMesh.new()
	cm.radius = 0.2
	cm.height = 1.15
	cm.material = _mat(TEAM_COLORS[team].darkened(0.25))
	body.mesh = cm
	body.position.y = 0.6
	archer.add_child(body)
	var head := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.15
	sm.height = 0.3
	sm.material = _mat(Color("c98a62"))
	head.mesh = sm
	head.position.y = 1.32
	archer.add_child(head)
	var cap := MeshInstance3D.new()
	var cc := CylinderMesh.new()
	cc.top_radius = 0.0
	cc.bottom_radius = 0.16
	cc.height = 0.3
	cc.radial_segments = 6
	cc.material = _mat(Color("c26a2c"))
	cap.mesh = cc
	cap.position.y = 1.55
	cap.rotation.x = -0.3
	archer.add_child(cap)
	_box(archer, Vector3(0.05, 1.0, 0.05), Vector3(0.08, 0.85, -0.32), Color("7a5532"))
	_box(archer, Vector3(0.012, 0.95, 0.012), Vector3(0.08, 0.85, -0.2), Color("e8dcc0"))


func _mat(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 1.0
	return m


func _box(parent: Node3D, box_size: Vector3, pos: Vector3, color: Color) -> MeshInstance3D:
	var bm := BoxMesh.new()
	bm.size = box_size
	bm.material = _mat(color)
	var mi := MeshInstance3D.new()
	mi.mesh = bm
	mi.position = pos
	parent.add_child(mi)
	return mi


func _ring(r_in: float, r_out: float, color: Color) -> MeshInstance3D:
	var m := TorusMesh.new()
	m.inner_radius = r_in
	m.outer_radius = r_out
	m.rings = 32
	m.ring_segments = 4
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	m.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.scale = Vector3(1, 0.2, 1)
	mi.position.y = 0.03
	return mi


func _update_construction() -> void:
	_body.scale = Vector3(1, lerpf(0.12, 1.0, progress), 1)
	if complete and _scaffold:
		_scaffold.queue_free()
		_scaffold = null
	_flag.visible = complete
	if not complete:
		for a in _archers:
			a.visible = false


func set_selected(v: bool) -> void:
	selected = v and not dead
	if _sel_ring:
		_sel_ring.visible = selected


func is_healer() -> bool:
	return false


func set_locked(v: bool) -> void:
	if kind != "gate":
		return
	locked = v
	passable_team = -1 if v else team
	if _lock_bar:
		_lock_bar.visible = v


func _outline_roots() -> Array:
	return [_body, _flag, _scaffold] if _scaffold else [_body, _flag]


func set_outline(mat) -> void:
	# Контур при посочване с мишката (mat = null маха контура).
	for root in _outline_roots():
		_apply_overlay(root, mat)


func _apply_overlay(n: Node, mat) -> void:
	if n is MeshInstance3D:
		(n as MeshInstance3D).material_overlay = mat
	for c in n.get_children():
		_apply_overlay(c, mat)


# --- Строене ---------------------------------------------------------------

func add_build(delta: float) -> void:
	if complete or dead:
		return
	var dp := delta / build_time
	progress = minf(progress + dp, 1.0)
	hp = minf(hp + max_hp * 0.9 * dp, max_hp)
	if progress >= 1.0:
		complete = true
		_update_construction()
		completed.emit(self)
	else:
		_update_construction()


# --- Обучение --------------------------------------------------------------

func enqueue(unit_kind: String) -> void:
	queue.append(unit_kind)
	if queue.size() == 1:
		train_time = Data.UNIT_TYPES[unit_kind]["time"]
		train_elapsed = 0.0


func cancel_last() -> String:
	if queue.is_empty():
		return ""
	var k: String = queue.pop_back()
	if queue.is_empty():
		train_elapsed = 0.0
	return k


func train_progress() -> float:
	if queue.is_empty():
		return 0.0
	return clampf(train_elapsed / train_time, 0.0, 1.0)


func _process(delta: float) -> void:
	if dead or not complete:
		return
	if attack_range > 0.0:
		_tower_attack(delta)
	if not _doors.is_empty():
		_animate_doors(delta)
	if queue.is_empty():
		return
	train_elapsed += delta
	if train_elapsed >= train_time:
		var k: String = queue.pop_front()
		train_elapsed = 0.0
		if not queue.is_empty():
			train_time = Data.UNIT_TYPES[queue[0]]["time"]
		trained.emit(self, k)


func _tower_attack(delta: float) -> void:
	_atk_cd -= delta
	_alarm_check -= delta
	if _alarm_check <= 0.0:
		_alarm_check = 0.3
		_set_alarm(_nearest_enemy(attack_range + 4.0) != null)
	if not _alarm or _atk_cd > 0.0:
		return
	var best = _nearest_enemy(attack_range)
	if best == null:
		return
	# Стрелците стрелят на смени, затова повече стрелци = по-честа стрелба.
	_atk_cd = attack_cooldown / maxf(1.0, float(_archers.size()))
	var origin := global_position + Vector3(0, height - 1.4, 0)
	if not _archers.is_empty():
		var archer: Node3D = _archers[_next_archer % _archers.size()]
		_next_archer += 1
		var dir: Vector3 = best.global_position - archer.global_position
		archer.rotation.y = atan2(-dir.x, -dir.z) - rotation.y
		origin = archer.global_position + Vector3(0, 1.2, 0)
		if archer.has_meta("anim"):
			# Опъва лъка и пуска стрелата на кадър 12.
			var ap: AnimationPlayer = archer.get_meta("anim")
			ap.play("Attack", 0.1)
			ap.seek(0.0, true)
			var tw := create_tween()
			tw.tween_interval(ARCHER_RELEASE)
			tw.tween_callback(func():
				if not dead and is_instance_valid(best) and not best.dead:
					shot.emit(self, best, archer.global_position + Vector3(0, 1.2, 0)))
			return
		var tw := create_tween()
		tw.tween_property(archer, "rotation:x", 0.15, 0.08)
		tw.tween_property(archer, "rotation:x", 0.0, 0.25)
	shot.emit(self, best, origin)


func _nearest_enemy(max_dist: float):
	var best = null
	var best_d := max_dist
	for u in get_tree().get_nodes_in_group("units"):
		if u.team == team or u.dead:
			continue
		var up: Vector3 = u.global_position
		var d := Vector2(up.x - global_position.x, up.z - global_position.z).length()
		if d < best_d:
			best = u
			best_d = d
	return best


func _set_alarm(v: bool) -> void:
	if v == _alarm:
		return
	_alarm = v
	for a in _archers:
		if v:
			# Изскачат: растат от нищо до пълен ръст.
			a.visible = true
			a.scale = Vector3(1, 0.05, 1)
			var tw := create_tween()
			tw.tween_property(a, "scale", Vector3.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		else:
			a.visible = false


func _animate_doors(delta: float) -> void:
	# Крилата се отварят, когато свой е наблизо и портата не е заключена.
	_door_check -= delta
	if _door_check <= 0.0:
		_door_check = 0.25
		var was_open := _door_open
		_door_open = false
		if not locked:
			for u in get_tree().get_nodes_in_group("units"):
				if u.team == team and global_position.distance_to(u.global_position) < size:
					_door_open = true
					break
		if _door_open and not was_open:
			_sound("gate")
	for i in _doors.size():
		var side := -1.0 if i == 0 else 1.0
		var want := side * 1.6 if _door_open else 0.0
		_doors[i].rotation.y = lerp_angle(_doors[i].rotation.y, want, minf(1.0, delta * 6.0))


func footprint() -> Vector2:
	# Половината ширина и дълбочина в местни координати (без мащаба).
	var d := depth if depth > 0.0 else size
	return Vector2(size / 2.0, d / 2.0)


func _sound(slot: String, volume_db := 0.0) -> void:
	var m = get_parent()
	if m and m.get("sfx"):
		m.sfx.play(slot, global_position, volume_db)


func remove_silently() -> void:
	# Махане без разрушаване (портата заема мястото на палисадата).
	dead = true
	remove_from_group("buildings")
	remove_from_group("obstacles")
	queue_free()


# --- Щета ------------------------------------------------------------------

func take_damage(amount: float, _from) -> void:
	if dead:
		return
	hp -= amount
	hurt.emit(self)
	if hp <= 0.0:
		_die()


func _die() -> void:
	dead = true
	hp = 0.0
	queue.clear()
	remove_from_group("buildings")
	remove_from_group("obstacles")
	_static.queue_free()
	set_selected(false)
	died.emit(self)
	# Стените и стълбовете падат по-тихо (често са много наведнъж).
	_sound("collapse", -6.0 if kind in ["wall", "post", "gate"] else 0.0)
	_leave_ruins()
	var tw := create_tween()
	tw.tween_property(self, "position:y", -height - 0.5, 2.5)
	tw.tween_callback(queue_free)


func _leave_ruins() -> void:
	# Руините са само украса (не пречат на пътя и строежа) и остават RUINS_LIFETIME s.
	if not RUINS_KINDS.has(kind) or not get_parent():
		return
	var ruins := _load_scaled([RUINS_KINDS[kind]])
	if not ruins:
		return
	ruins.name = "Ruins_" + kind
	ruins.position = position + Vector3(0, -1.2, 0)
	ruins.rotation = rotation
	get_parent().add_child(ruins)
	var tw := ruins.create_tween()
	tw.tween_property(ruins, "position:y", position.y, 2.0).set_delay(0.5)
	tw.tween_interval(RUINS_LIFETIME)
	tw.tween_property(ruins, "position:y", position.y - 1.5, 4.0)
	tw.tween_callback(ruins.queue_free)
