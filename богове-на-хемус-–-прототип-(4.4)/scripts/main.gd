extends Node3D
## Сив прототип: карта, две тракийски армии, избиране, заповеди и прост AI.
## Всичко се строи от код, за да е лесно да се променя без редактора.

const UnitScript := preload("res://scripts/unit.gd")
const CameraScript := preload("res://scripts/rts_camera.gd")
const ProjectileScript := preload("res://scripts/projectile.gd")
const HudScript := preload("res://scripts/hud.gd")

const PLAYER := 0
const ENEMY := 1
const ENEMY_ATTACK_DELAY := 60.0

const UNIT_TYPES := {
	"peltast": {
		"name": "Пелтаст", "model": "res://assets/units/peltast.glb",
		"hp": 70.0, "speed": 4.2, "range": 9.0, "damage": 9.0, "cooldown": 1.6,
		"aggro": 11.0, "heal": 0.0, "ranged": true, "radius": 0.45, "bar": 2.4,
	},
	"horseman": {
		"name": "Конник", "model": "res://assets/units/horseman.glb",
		"hp": 130.0, "speed": 7.5, "range": 0.6, "damage": 14.0, "cooldown": 1.1,
		"aggro": 11.0, "heal": 0.0, "ranged": false, "radius": 0.95, "bar": 3.0,
	},
	"singer": {
		"name": "Орфически певец", "model": "res://assets/units/singer.glb",
		"hp": 45.0, "speed": 4.0, "range": 6.0, "damage": 0.0, "cooldown": 1.5,
		"aggro": 12.0, "heal": 9.0, "ranged": false, "radius": 0.45, "bar": 2.3,
	},
}

var camera: CameraScript
var hud: HudScript
var selection: Array = []
var game_over := false
var result_text := ""

var _mouse_down := false
var _dragging := false
var _drag_start := Vector2.ZERO
var _ai_timer := ENEMY_ATTACK_DELAY
var _ai_attacking := false
var _ai_tick := 0.0
var _mats := {}


func _ready() -> void:
	randomize()
	_build_environment()
	_build_ground()
	_build_decor()

	camera = CameraScript.new()
	add_child(camera)

	var layer := CanvasLayer.new()
	add_child(layer)
	hud = HudScript.new()
	hud.main = self
	layer.add_child(hud)

	_spawn_army(PLAYER, 22.0, 1.0)
	_spawn_army(ENEMY, -22.0, -1.0)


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


func _build_ground() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(110, 110)
	plane.material = _mat(Color("6f8a4a"))
	var mi := MeshInstance3D.new()
	mi.mesh = plane
	add_child(mi)


func _build_decor() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	# Гора по краищата (Родопите), средата остава открита за битка.
	var placed := 0
	while placed < 70:
		var p := Vector3(rng.randf_range(-50, 50), 0, rng.randf_range(-50, 50))
		if absf(p.x) < 18.0 and absf(p.z) < 34.0:
			continue
		_add_tree(p, rng.randf_range(0.8, 1.4))
		placed += 1
	for i in 25:
		var p := Vector3(rng.randf_range(-46, 46), 0, rng.randf_range(-40, 40))
		if absf(p.x) < 6.0:
			continue
		_add_rock(p, rng.randf_range(0.3, 0.9), rng.randf() * TAU)
	# Каменен кръг-светилище зад всяка армия.
	for z in [30.0, -30.0]:
		for i in 9:
			var a := TAU * i / 9.0
			var stone := MeshInstance3D.new()
			var box := BoxMesh.new()
			box.size = Vector3(0.7, 2.0, 0.5)
			box.material = _mat(Color("8b857a"))
			stone.mesh = box
			stone.position = Vector3(cos(a) * 5.0, 1.0, z + sin(a) * 5.0)
			stone.rotation.y = -a
			add_child(stone)


func _add_tree(p: Vector3, s: float) -> void:
	var trunk := MeshInstance3D.new()
	var tm := CylinderMesh.new()
	tm.top_radius = 0.15
	tm.bottom_radius = 0.22
	tm.height = 1.6
	tm.radial_segments = 6
	tm.material = _mat(Color("5a3b24"))
	trunk.mesh = tm
	trunk.position = p + Vector3(0, 0.8 * s, 0)
	trunk.scale = Vector3.ONE * s
	add_child(trunk)
	var crown := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.0
	cm.bottom_radius = 1.4
	cm.height = 3.6
	cm.radial_segments = 7
	cm.material = _mat(Color("2f5a2a"))
	crown.mesh = cm
	crown.position = p + Vector3(0, 3.2 * s, 0)
	crown.scale = Vector3.ONE * s
	add_child(crown)


func _add_rock(p: Vector3, s: float, yaw: float) -> void:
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


# --- Единици ---------------------------------------------------------------

func _spawn_army(team: int, z: float, dir: float) -> void:
	for i in 4:
		_spawn_unit("peltast", team, Vector3(-3.0 + i * 2.0, 0, z))
	_spawn_unit("horseman", team, Vector3(-7.0, 0, z + 2.0 * dir))
	_spawn_unit("horseman", team, Vector3(7.0, 0, z + 2.0 * dir))
	_spawn_unit("singer", team, Vector3(-1.5, 0, z + 3.0 * dir))
	_spawn_unit("singer", team, Vector3(1.5, 0, z + 3.0 * dir))


func _spawn_unit(kind: String, team: int, pos: Vector3):
	var data: Dictionary = UNIT_TYPES[kind].duplicate()
	data["kind"] = kind
	var u = UnitScript.new()
	u.setup(data, team)
	u.position = pos
	u.rotation.y = 0.0 if team == PLAYER else PI
	add_child(u)
	u.add_to_group("units")
	u.died.connect(_on_unit_died)
	u.attacked.connect(_on_ranged_attack)
	u.healed.connect(_on_heal)
	return u


func _on_unit_died(u) -> void:
	selection.erase(u)


func _on_ranged_attack(u, t) -> void:
	var p = ProjectileScript.new()
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.05, 0.05, 1.1)
	bm.material = _mat(Color("7a5532"))
	mi.mesh = bm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.add_child(mi)
	add_child(p)
	p.launch(u.global_position + Vector3(0, 1.7, 0), t, u, u.attack_damage)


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
	mi.global_position = pos + Vector3(0, 0.05, 0)
	mi.scale = Vector3(1, 0.2, 1)
	var tw := create_tween()
	tw.tween_property(mi, "scale", Vector3(0.05, 0.2, 0.05), 0.5)
	tw.tween_callback(mi.queue_free)


# --- Вход ------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_mouse_down = true
				_dragging = false
				_drag_start = event.position
			elif _mouse_down:
				if _dragging:
					_box_select(Rect2(_drag_start, event.position - _drag_start).abs(), event.shift_pressed)
				else:
					_click_select(event.position, event.shift_pressed)
				_mouse_down = false
				_dragging = false
				hud.drag_rect = Rect2()
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed and not game_over:
			_issue_order(event.position)
	elif event is InputEventMouseMotion and _mouse_down:
		if event.position.distance_to(_drag_start) > 6.0:
			_dragging = true
		if _dragging:
			hud.drag_rect = Rect2(_drag_start, event.position - _drag_start).abs()
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_ESCAPE:
				_set_selection([])
			KEY_R:
				if game_over:
					get_tree().reload_current_scene()
			KEY_A:
				if event.ctrl_pressed:
					_set_selection(_team_units(PLAYER))
			KEY_SPACE:
				if not selection.is_empty():
					var c := Vector3.ZERO
					for u in selection:
						c += u.global_position
					camera.center_on(c / selection.size())


func _team_units(team: int) -> Array:
	var out := []
	for u in get_tree().get_nodes_in_group("units"):
		if u.team == team:
			out.append(u)
	return out


func _set_selection(list: Array) -> void:
	for u in selection:
		if is_instance_valid(u):
			u.set_selected(false)
	selection = []
	for u in list:
		if is_instance_valid(u) and not u.dead and not selection.has(u):
			selection.append(u)
			u.set_selected(true)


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


func _click_select(screen_pos: Vector2, add: bool) -> void:
	var u = _unit_at(screen_pos, PLAYER)
	var list: Array = selection.duplicate() if add else []
	if u != null:
		if add and list.has(u):
			list.erase(u)
		else:
			list.append(u)
	_set_selection(list)


func _box_select(rect: Rect2, add: bool) -> void:
	var list: Array = selection.duplicate() if add else []
	for u in _team_units(PLAYER):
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
	if selection.is_empty():
		return
	var clicked = _unit_at(screen_pos, -1)

	if clicked != null and clicked.team == ENEMY:
		var lead = null
		for u in selection:
			if not u.is_healer():
				u.order_attack(clicked)
				if lead == null:
					lead = u
		for u in selection:
			if u.is_healer() and lead != null:
				u.order_follow(lead)
		_marker(clicked.global_position, Color(1, 0.3, 0.25))
		return

	var hit = _ground_point(screen_pos)
	if hit == null:
		return
	var point: Vector3 = hit
	point.x = clampf(point.x, -47.0, 47.0)
	point.z = clampf(point.z, -47.0, 47.0)

	# Строй: квадратна мрежа, обърната по посоката на движение.
	var center := Vector3.ZERO
	var spacing := 1.8
	for u in selection:
		center += u.global_position
		if u.kind == "horseman":
			spacing = 2.6
	center /= selection.size()
	var fwd := point - center
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.1 else Vector3(0, 0, -1)
	var right := fwd.cross(Vector3.UP)
	var n := selection.size()
	var cols := int(ceil(sqrt(float(n))))
	for i in n:
		var row := floori(float(i) / cols)
		var col := i % cols
		var off := right * (col - (cols - 1) / 2.0) * spacing - fwd * row * spacing
		var u = selection[i]
		if clicked != null and clicked.team == PLAYER and u.is_healer() and u != clicked:
			u.order_follow(clicked)
		else:
			u.order_move(point + off)
	_marker(point, Color(0.55, 1.0, 0.55))


# --- AI и край на играта ---------------------------------------------------

func _process(delta: float) -> void:
	if game_over:
		return
	_ai_timer -= delta
	if _ai_timer <= 0.0:
		_ai_attacking = true
	if _ai_attacking:
		_ai_tick -= delta
		if _ai_tick <= 0.0:
			_ai_tick = 2.0
			_ai_send_wave()
	_check_end()


func _ai_send_wave() -> void:
	var players := _team_units(PLAYER)
	if players.is_empty():
		return
	var enemies := _team_units(ENEMY)
	for u in enemies:
		if u.is_healer():
			if u.follow == null:
				for f in enemies:
					if not f.is_healer():
						u.order_follow(f)
						break
		elif u.target == null and not u.has_move_order:
			var best = null
			var best_d := INF
			for p in players:
				var d: float = u.global_position.distance_to(p.global_position)
				if d < best_d:
					best = p
					best_d = d
			u.order_attack(best)


func _check_end() -> void:
	var p := _team_units(PLAYER).size()
	var e := _team_units(ENEMY).size()
	if e == 0:
		game_over = true
		result_text = "Победа! Родът удържа Хемус."
	elif p == 0:
		game_over = true
		result_text = "Поражение…"


func status_text() -> String:
	var s := "Твоята армия: %d   ·   Врагът: %d" % [_team_units(PLAYER).size(), _team_units(ENEMY).size()]
	if _ai_attacking:
		s += "   ·   Врагът напада!"
	else:
		s += "   ·   Вражеска атака след %d s" % ceili(_ai_timer)
	return s


func selection_lines() -> PackedStringArray:
	var counts := {}
	for u in selection:
		counts[u.display_name] = counts.get(u.display_name, 0) + 1
	var lines := PackedStringArray()
	if not counts.is_empty():
		lines.append("Избрани:")
		for k in counts:
			lines.append("  %s × %d" % [k, counts[k]])
	return lines
