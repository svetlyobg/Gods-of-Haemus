extends Node3D
## Една единица: движение, бой и лечение.
## Моделите нямат скелет, затова „анимациите“ са подскок при ходене,
## напад напред при удар и падане настрани при смърт.

signal died(unit)
signal attacked(unit, target)   # далечна атака: main хвърля дротик
signal healed(unit, target)     # лечение: main показва ефект

const BOUNDS := 48.0
const TEAM_COLORS := [Color(0.25, 0.55, 1.0), Color(0.95, 0.25, 0.2)]

var team := 0
var kind := ""
var display_name := ""
var max_hp := 100.0
var hp := 100.0
var speed := 4.0
var attack_range := 1.5
var attack_damage := 10.0
var attack_cooldown := 1.2
var aggro_range := 10.0
var heal_amount := 0.0
var is_ranged := false
var radius := 0.5
var bar_height := 2.3

var selected := false
var dead := false
var target = null          # враг, когото атакува
var follow = null          # съюзник, когото лечителят следва
var forced_target := false # целта е заповядана (не се отказва от нея)
var has_move_order := false
var move_target := Vector3.ZERO

var _cooldown := 0.0
var _lunge := 0.0
var _walk := 0.0
var _moving := false
var _pivot: Node3D
var _team_ring: MeshInstance3D
var _sel_ring: MeshInstance3D


func setup(data: Dictionary, p_team: int) -> void:
	team = p_team
	kind = data["kind"]
	display_name = data["name"]
	max_hp = data["hp"]
	hp = max_hp
	speed = data["speed"]
	attack_range = data["range"]
	attack_damage = data["damage"]
	attack_cooldown = data["cooldown"]
	aggro_range = data["aggro"]
	heal_amount = data["heal"]
	is_ranged = data["ranged"]
	radius = data["radius"]
	bar_height = data["bar"]
	_cooldown = randf() * attack_cooldown

	# Моделът гледа към +Z (Blender -Y), а Godot смята -Z за „напред“: завъртаме го.
	_pivot = Node3D.new()
	_pivot.rotation.y = PI
	add_child(_pivot)
	var scene: PackedScene = load(data["model"])
	_pivot.add_child(scene.instantiate())

	_team_ring = _make_ring(radius + 0.05, radius + 0.17, TEAM_COLORS[team])
	add_child(_team_ring)
	_sel_ring = _make_ring(radius + 0.22, radius + 0.32, Color(1, 1, 0.85))
	_sel_ring.visible = false
	add_child(_sel_ring)


func _make_ring(r_in: float, r_out: float, color: Color) -> MeshInstance3D:
	var m := TorusMesh.new()
	m.inner_radius = r_in
	m.outer_radius = r_out
	m.rings = 24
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


func set_selected(v: bool) -> void:
	selected = v and not dead
	if _sel_ring:
		_sel_ring.visible = selected


func is_healer() -> bool:
	return heal_amount > 0.0


# --- Заповеди --------------------------------------------------------------

func order_move(pos: Vector3) -> void:
	has_move_order = true
	move_target = pos
	target = null
	follow = null
	forced_target = false


func order_attack(enemy) -> void:
	has_move_order = false
	target = enemy
	forced_target = true
	follow = null


func order_follow(ally) -> void:
	has_move_order = false
	target = null
	forced_target = false
	follow = ally


# --- Цикъл -----------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if dead:
		return
	_moving = false
	_cooldown = maxf(_cooldown - delta, 0.0)
	if target != null and (not is_instance_valid(target) or target.dead):
		target = null
		forced_target = false

	if is_healer():
		_healer_logic(delta)
	else:
		_fighter_logic(delta)

	_separate(delta)
	position.x = clampf(position.x, -BOUNDS, BOUNDS)
	position.z = clampf(position.z, -BOUNDS, BOUNDS)

	if _moving:
		_walk += delta * speed * 2.2
	else:
		_walk = 0.0
	var bob := absf(sin(_walk)) * 0.07
	var hop := sin(_lunge * PI)
	_pivot.position = Vector3(0, bob + hop * 0.05, -hop * 0.25)
	_lunge = maxf(_lunge - delta * 3.0, 0.0)


func _fighter_logic(delta: float) -> void:
	if has_move_order:
		if _move_to(move_target, delta, 0.15):
			has_move_order = false
		return
	if target == null:
		target = _find_enemy(aggro_range)
		forced_target = false
	if target == null:
		return
	var d := _flat_dist(target)
	var reach: float = attack_range + radius + target.radius
	if d <= reach:
		_face(target.global_position, delta)
		if _cooldown <= 0.0:
			_strike()
	elif not forced_target and d > aggro_range * 1.5:
		target = null
	else:
		_move_to(target.global_position, delta, reach * 0.9)


func _healer_logic(delta: float) -> void:
	if has_move_order:
		if _move_to(move_target, delta, 0.15):
			has_move_order = false
		return
	var w = _find_wounded(aggro_range)
	if w != null:
		if _flat_dist(w) <= attack_range:
			_face(w.global_position, delta)
			if _cooldown <= 0.0:
				w.heal(heal_amount)
				_cooldown = attack_cooldown
				_lunge = 1.0
				healed.emit(self, w)
		else:
			_move_to(w.global_position, delta, attack_range * 0.8)
		return
	if follow != null and is_instance_valid(follow) and not follow.dead:
		if _flat_dist(follow) > 3.0:
			_move_to(follow.global_position, delta, 2.5)
	else:
		follow = null


func _strike() -> void:
	_cooldown = attack_cooldown
	_lunge = 1.0
	if is_ranged:
		attacked.emit(self, target)
	else:
		target.take_damage(attack_damage, self)


func take_damage(amount: float, from) -> void:
	if dead:
		return
	hp -= amount
	# Ответен удар, ако стои без работа.
	if from != null and is_instance_valid(from) and not from.dead \
			and target == null and not has_move_order and not is_healer():
		target = from
	if hp <= 0.0:
		_die()


func heal(amount: float) -> void:
	if not dead:
		hp = minf(hp + amount, max_hp)


func _die() -> void:
	dead = true
	hp = 0.0
	remove_from_group("units")
	set_selected(false)
	_team_ring.visible = false
	died.emit(self)
	var tw := create_tween()
	tw.tween_property(_pivot, "rotation:z", PI / 2.0, 0.45) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(_pivot, "position:y", 0.25, 0.45)
	tw.tween_interval(4.0)
	tw.tween_property(self, "position:y", -2.5, 2.0)
	tw.tween_callback(queue_free)


# --- Помощни ---------------------------------------------------------------

func _move_to(pos: Vector3, delta: float, stop: float) -> bool:
	var to := pos - global_position
	to.y = 0.0
	var d := to.length()
	if d <= stop + 0.01:
		return true
	var step := minf(speed * delta, d - stop)
	global_position += to / d * step
	_face(pos, delta)
	_moving = true
	return false


func _face(pos: Vector3, delta: float) -> void:
	var dir := pos - global_position
	dir.y = 0.0
	if dir.length_squared() < 0.0001:
		return
	var yaw := atan2(-dir.x, -dir.z)
	rotation.y = lerp_angle(rotation.y, yaw, minf(1.0, delta * 10.0))


func _flat_dist(other) -> float:
	var a: Vector3 = global_position
	var b: Vector3 = other.global_position
	return Vector2(a.x - b.x, a.z - b.z).length()


func _find_enemy(max_dist: float):
	var best = null
	var best_d := max_dist
	for u in get_tree().get_nodes_in_group("units"):
		if u.team == team or u.dead:
			continue
		var d := _flat_dist(u)
		if d < best_d:
			best = u
			best_d = d
	return best


func _find_wounded(max_dist: float):
	var best = null
	var best_d := max_dist
	for u in get_tree().get_nodes_in_group("units"):
		if u == self or u.team != team or u.dead or u.hp >= u.max_hp - 0.5:
			continue
		var d := _flat_dist(u)
		if d < best_d:
			best = u
			best_d = d
	return best


func _separate(delta: float) -> void:
	for u in get_tree().get_nodes_in_group("units"):
		if u == self:
			continue
		var off: Vector3 = global_position - u.global_position
		off.y = 0.0
		var min_d: float = radius + u.radius
		var d := off.length()
		if d < min_d and d > 0.001:
			global_position += off / d * (min_d - d) * minf(1.0, delta * 8.0)
