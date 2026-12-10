extends Node3D
## Една единица: движение, бой, лечение, събиране на ресурси и строене.
## Моделите нямат скелет, затова „анимациите“ са подскок при ходене,
## напад напред при удар или работа и падане настрани при смърт.

const Data := preload("res://scripts/game_data.gd")

signal died(unit)
signal attacked(unit, target)            # далечна атака: main хвърля дротик
signal healed(unit, target)              # лечение: main показва ефект
signal deposited(unit, res_kind, amount) # работникът е оставил ресурс в склад
signal hurt(unit)                        # ударена: main показва известие

const BOUNDS := 48.5
const TEAM_COLORS := [Color(0.25, 0.55, 1.0), Color(0.95, 0.25, 0.2)]
const CARRY_MAX := 10
const GATHER_TIME := 1.0        # един удар с брадвата/кирката
const GATHER_PER_HIT := 2
const BUILD_REACH := 0.6
const RES_COLORS := {"wood": Color("7a5532"), "gold": Color("e0b43a")}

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
var is_worker := false
var radius := 0.5
var bar_height := 2.3

var selected := false
var dead := false
var target = null          # враг (единица или сграда), когото атакува
var follow = null          # съюзник, когото лечителят следва
var forced_target := false # целта е заповядана (не се отказва от нея)
var has_move_order := false
var move_target := Vector3.ZERO
var amove := false         # атакуващ марш: бие всеки враг по пътя
var hold := false          # държи позиция: сам бие само каквото стигне, без да гони
var amove_point := Vector3.ZERO

# Работник
var gather_kind := ""      # какво събира ("wood" / "gold"), "" = нищо
var gather_node = null
var carry_kind := ""
var carry_amount := 0
var build_target = null
var _last_node_pos := Vector3.ZERO

var _cooldown := 0.0
var _lunge := 0.0
var _walk := 0.0
var _moving := false
var _scan := 0.0
var _stuck := 0.0
var _skip_node = null   # ресурсът, до който последно не успя да стигне
var _path := PackedVector3Array()
var _path_i := 0
var _path_goal := Vector3(INF, 0, 0)
var _repath := 0.0
var _prev_pos := Vector3.ZERO
var _pivot: Node3D
var _team_ring: MeshInstance3D
var _sel_ring: MeshInstance3D
var _carry_mesh: MeshInstance3D
var _carry_mats := {}
var _loads := {}           # вид ресурс -> товар от модела
var _tool: Node3D
var _anim: AnimationPlayer   # анимациите от модела (Idle, Walk, Work/Attack/Heal, Carry, Death), ако ги има
var _anim_name := ""
var _anim_swing := 0.0       # предишната стойност на _swing: нов удар = скок нагоре

const ANIM_LOOPS := ["Idle", "Walk", "Work", "Carry", "Heal"]
const WORK_HIT := 0.4167     # секундата в Work, когато брадвата удря (кадър 10 от 20)
const ATTACK_HIT := 0.4167   # секундата в Attack на пелтаста и конника (кадър 10): пускане / удар
const WALK_STRIDE := 2.8     # м/s, при които Walk върви с нормална скорост
const HORSE_STRIDE := 5.5    # същото за галопа на конника
var _engaged := false        # този кадър е в обсег на целта (бие или лекува)
var _act_left := 0.0         # колко още трае започнатият Attack
var _swing := 0.0
var _working := false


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
	is_worker = data["worker"]
	radius = data["radius"]
	bar_height = data["bar"]
	_cooldown = randf() * attack_cooldown

	# Моделът гледа към +Z (Blender -Y), а Godot смята -Z за „напред“: завъртаме го.
	_pivot = Node3D.new()
	_pivot.rotation.y = PI
	add_child(_pivot)
	var model: String = data["model"]
	if model == "" or not ResourceLoader.exists(model):
		if is_worker:
			_build_worker_model()   # резервна сива фигура, ако .glb липсва
	else:
		var scene: PackedScene = load(model)
		var inst := scene.instantiate()
		_pivot.add_child(inst)
		Data.paint_team(inst, TEAM_COLORS[team])
		var players := inst.find_children("*", "AnimationPlayer", true, false)
		if not players.is_empty() and (players[0] as AnimationPlayer).has_animation("Idle"):
			_anim = players[0]
			for a in ANIM_LOOPS:
				if _anim.has_animation(a):
					_anim.get_animation(a).loop_mode = Animation.LOOP_LINEAR
			_play_anim("Idle")
		# Брадвата на работника е отделен обект с начало в хвата (ос на замаха = X).
		# С анимации тя е вързана за дланта и замахът идва от Work.
		var axe := inst.find_child("Worker_Axe", true, false)
		if axe is Node3D and _anim == null:
			_tool = axe
			_tool.rotation.x = 0.3
		# Товар на гърба от модела (Worker_Load_Wood / Worker_Load_Gold), ако го има.
		for k in RES_COLORS:
			var load_node := inst.find_child("Worker_Load_" + k.capitalize(), true, false)
			if load_node is Node3D:
				_loads[k] = load_node
				load_node.visible = false

	if is_worker and _loads.size() < RES_COLORS.size():
		# Резервен товар: малка плоска кутия на гърба (моделът гледа към +Z, гърбът е -Z).
		var bm := BoxMesh.new()
		bm.size = Vector3(0.3, 0.22, 0.16)
		_carry_mesh = MeshInstance3D.new()
		_carry_mesh.mesh = bm
		_carry_mesh.position = Vector3(0, 1.15, -0.24)
		_carry_mesh.visible = false
		_pivot.add_child(_carry_mesh)
		for k in RES_COLORS:
			_carry_mats[k] = _flat(RES_COLORS[k])

	_team_ring = _make_ring(radius + 0.05, radius + 0.17, TEAM_COLORS[team])
	add_child(_team_ring)
	_sel_ring = _make_ring(radius + 0.22, radius + 0.32, Color(1, 1, 0.85))
	_sel_ring.visible = false
	add_child(_sel_ring)


func _flat(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 1.0
	return m


func _build_worker_model() -> void:
	# Сива фигура (резервна, ако worker.glb липсва): туника, глава и брадва.
	var body := MeshInstance3D.new()
	var cm := CapsuleMesh.new()
	cm.radius = 0.27
	cm.height = 1.3
	cm.material = _flat(Color("a4834f"))
	body.mesh = cm
	body.position.y = 0.72
	_pivot.add_child(body)
	var head := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.17
	sm.height = 0.34
	sm.material = _flat(Color("c98a62"))
	head.mesh = sm
	head.position.y = 1.5
	_pivot.add_child(head)
	# Брадва в дясната ръка: дръжка нагоре от рамото, острие отпред.
	_tool = Node3D.new()
	_tool.position = Vector3(0.33, 1.05, 0.05)
	_pivot.add_child(_tool)
	var handle := MeshInstance3D.new()
	var hm := BoxMesh.new()
	hm.size = Vector3(0.05, 0.8, 0.05)
	hm.material = _flat(Color("7a5532"))
	handle.mesh = hm
	handle.position.y = 0.4
	_tool.add_child(handle)
	var blade := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.04, 0.24, 0.22)
	bm.material = _flat(Color("9a9da3"))
	blade.mesh = bm
	blade.position = Vector3(0, 0.7, 0.1)
	_tool.add_child(blade)
	_tool.rotation.x = 0.3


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


func _outline_roots() -> Array:
	return [_pivot]


func set_outline(mat) -> void:
	# Контур при посочване с мишката (mat = null маха контура).
	for root in _outline_roots():
		_apply_overlay(root, mat)


func _apply_overlay(n: Node, mat) -> void:
	if n is MeshInstance3D:
		(n as MeshInstance3D).material_overlay = mat
	for c in n.get_children():
		_apply_overlay(c, mat)


func is_idle() -> bool:
	return not has_move_order and target == null and build_target == null \
		and gather_kind == "" and follow == null


# --- Заповеди --------------------------------------------------------------

func _clear_orders() -> void:
	_path_goal = Vector3(INF, 0, 0)   # новата заповед иска нов път
	has_move_order = false
	amove = false
	target = null
	forced_target = false
	follow = null
	build_target = null
	gather_node = null
	gather_kind = ""


func order_move(pos: Vector3) -> void:
	_clear_orders()
	has_move_order = true
	move_target = pos


func order_attack_move(pos: Vector3) -> void:
	_clear_orders()
	has_move_order = true
	move_target = pos
	amove = true
	amove_point = pos


func order_attack(enemy) -> void:
	_clear_orders()
	target = enemy
	forced_target = true


func order_follow(ally) -> void:
	_clear_orders()
	follow = ally


func order_gather(node) -> void:
	_clear_orders()
	_skip_node = null
	# Дърво навътре в гората: сече най-близкото до него, до което има път.
	if not get_parent().can_reach_resource(team, node):
		var near = _find_resource(node.kind, node.global_position, 10.0)
		if near != null:
			node = near
	gather_node = node
	gather_kind = node.kind
	_last_node_pos = node.global_position


func order_build(b) -> void:
	# Пази какво е събирал, за да се върне към него след строежа.
	var gk := gather_kind
	_clear_orders()
	gather_kind = gk
	build_target = b


# --- Цикъл -----------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if dead:
		return
	_moving = false
	_working = false
	_engaged = false
	_prev_pos = global_position
	_cooldown = maxf(_cooldown - delta, 0.0)
	if target != null and (not is_instance_valid(target) or target.dead):
		target = null
		forced_target = false

	if is_healer():
		_healer_logic(delta)
	elif is_worker and target == null:
		_worker_logic(delta)
	else:
		_fighter_logic(delta)

	var before := global_position
	_separate(delta)
	position.x = clampf(position.x, -BOUNDS, BOUNDS)
	position.z = clampf(position.z, -BOUNDS, BOUNDS)
	# Избутването не бива да вкара единицата в реката или в скала.
	var terrain = get_parent().terrain
	if terrain.is_solid(global_position) and not terrain.is_solid(before):
		global_position = before
	position.y = terrain.height_at(global_position)

	# Засядане: иска да върви, но почти не мърда (напр. опрял е в палисада).
	var moved := Vector2(global_position.x - _prev_pos.x, global_position.z - _prev_pos.z).length()
	if _moving and moved < speed * delta * 0.25:
		_stuck += delta
	else:
		_stuck = maxf(_stuck - delta, 0.0)

	if _moving:
		_walk += delta * speed * 2.2
	else:
		_walk = 0.0
	var bob := absf(sin(_walk)) * 0.07 if _anim == null else 0.0   # анимацията си има стъпка
	var hop := sin(_lunge * PI) if _anim == null else 0.0   # с анимация нападът е в Attack
	_pivot.position = Vector3(0, bob + hop * 0.05, -hop * 0.25)
	_lunge = maxf(_lunge - delta * 3.0, 0.0)

	# Замах: при удар брадвата пада напред, после бавно се вдига над главата.
	if _tool:
		var angle := 0.3
		if _working:
			angle = -0.7 + 2.6 * _swing
		_tool.rotation.x = lerp_angle(_tool.rotation.x, angle, minf(1.0, delta * 18.0))
		_swing = maxf(_swing - delta * 2.2, 0.0)
	elif _anim:
		_update_anim(delta)
		_swing = maxf(_swing - delta * 2.2, 0.0)

	_update_carry()


func _play_anim(n: String, blend := 0.15) -> void:
	if _anim_name != n and _anim.has_animation(n):
		_anim_name = n
		_anim.play(n, blend)


func _update_anim(delta: float) -> void:
	var struck := _swing > _anim_swing   # току-що е ударил (сече, копае, строи или бие)
	_anim_swing = _swing
	_act_left = maxf(_act_left - delta * _anim.speed_scale, 0.0)
	if _moving:
		_act_left = 0.0
		_play_anim("Carry" if carry_amount > 0 else "Walk")
		_anim.speed_scale = speed / (HORSE_STRIDE if kind == "horseman" else WALK_STRIDE)
	elif not is_worker and _anim.has_animation("Attack") and (_engaged or _act_left > 0.0):
		# Боец: Attack тръгва от началото толкова преди удара, че кадър 10 да съвпадне с него.
		if _act_left <= 0.0 and _engaged and _cooldown <= ATTACK_HIT:
			_anim.speed_scale = 1.0
			_anim_name = "Attack"
			_anim.play("Attack", 0.1)
			_anim.seek(ATTACK_HIT - _cooldown, true)
			_act_left = _anim.current_animation_length - (ATTACK_HIT - _cooldown)
		elif struck and (_anim_name != "Attack" or _act_left <= 0.0 				or _anim.current_animation_position < ATTACK_HIT - 0.05):
			# Ударът дойде без замах (напр. първият, веднага щом врагът влезе в обсег): прескача замаха.
			_anim.speed_scale = 1.0
			_anim_name = "Attack"
			_anim.play("Attack", 0.05)
			_anim.seek(ATTACK_HIT, true)
			_act_left = _anim.current_animation_length - ATTACK_HIT
		elif _act_left <= 0.0:
			_play_anim("Idle", 0.2)
			_anim.speed_scale = 1.0
	elif is_healer() and _engaged:
		_play_anim("Heal", 0.2)
		_anim.speed_scale = 1.0
	elif is_worker and (_working or _swing > 0.0):
		_play_anim("Work", 0.1)
		if struck:
			# Един замах за всеки удар: ударът в анимацията съвпада с вземането на ресурса.
			_anim.speed_scale = _anim.current_animation_length / maxf(_cooldown, 0.3)
			_anim.seek(WORK_HIT, true)
	else:
		_play_anim("Idle", 0.25)
		_anim.speed_scale = 1.0


func _update_carry() -> void:
	var show := carry_amount > 0 and not dead
	if not _loads.is_empty():
		for k in _loads:
			_loads[k].visible = show and k == carry_kind
	elif _carry_mesh:
		_carry_mesh.visible = show
		if show and _carry_mats.has(carry_kind):
			_carry_mesh.material_override = _carry_mats[carry_kind]


func _fighter_logic(delta: float) -> void:
	# Заседнал пред вражеска стена или сграда: разбива я.
	if _stuck > 1.0:
		_stuck = 0.0
		var blk = _blocking_enemy_building()
		if blk != null and blk != target:
			target = blk
			forced_target = true
			has_move_order = false
	if has_move_order:
		if amove:
			_scan -= delta
			if _scan <= 0.0:
				_scan = 0.3
				var e = _find_enemy(aggro_range)
				if e != null:
					target = e
					forced_target = false
					has_move_order = false
					return
		if _move_to(move_target, delta, 0.15):
			has_move_order = false
			amove = false
		return
	if target == null:
		target = _find_enemy(aggro_range)
		forced_target = false
	if target == null:
		if amove:
			# Врагът е победен: продължава марша.
			has_move_order = true
			move_target = amove_point
		return
	var d := _flat_dist(target)
	var reach: float = attack_range + radius + target.radius
	if d <= reach:
		_face(target.global_position, delta)
		_engaged = true
		if _cooldown <= 0.0:
			_strike()
	elif hold and not forced_target:
		target = null   # не гони: чака врагът да дойде в обсег
	elif not forced_target and d > aggro_range * 1.5 + target.radius:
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
			_engaged = true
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


func _worker_logic(delta: float) -> void:
	if has_move_order:
		if _move_to(move_target, delta, 0.15):
			has_move_order = false
		return

	# Строеж
	if build_target != null:
		if not is_instance_valid(build_target) or build_target.dead or build_target.complete:
			# Продължава със следващия недовършен строеж наблизо (напр. парчетата палисада).
			build_target = _find_unfinished(12.0)
		if build_target == null:
			pass
		else:
			var reach: float = build_target.radius + radius + BUILD_REACH
			if _flat_dist(build_target) <= reach:
				_face(build_target.global_position, delta)
				build_target.add_build(delta)
				_working = true
				if _cooldown <= 0.0:
					_cooldown = 0.7
					_swing = 1.0
					_sound("build")
			else:
				_move_to(build_target.global_position, delta, reach - 0.2)
			return

	# Събиране
	if gather_kind == "":
		return
	if gather_node != null and (not is_instance_valid(gather_node) or gather_node.amount <= 0):
		gather_node = null
	if gather_node == null:
		gather_node = _find_resource(gather_kind, _last_node_pos, 18.0)
	if carry_amount >= CARRY_MAX or (gather_node == null and carry_amount > 0):
		_return_cargo(delta)
		return
	if gather_node == null:
		gather_kind = ""   # наоколо няма повече от този ресурс
		return
	var reach2: float = gather_node.radius + radius + 0.3
	if _stuck > 1.5 and _flat_dist(gather_node) > reach2:
		# Не може да стигне това дърво (напр. затворено от други): взима друго.
		_stuck = 0.0
		_skip_node = gather_node
		_last_node_pos = global_position
		gather_node = _find_resource(gather_kind, global_position, 18.0)
		return
	if _flat_dist(gather_node) <= reach2:
		_face(gather_node.global_position, delta)
		_last_node_pos = gather_node.global_position
		_working = true
		if _cooldown <= 0.0:
			_cooldown = GATHER_TIME
			_swing = 1.0
			_sound("chop" if gather_node.kind == "wood" else "pick")
			if carry_kind != gather_node.kind:
				carry_amount = 0
				carry_kind = gather_node.kind
			carry_amount = mini(carry_amount + gather_node.take(GATHER_PER_HIT), CARRY_MAX)
	else:
		_move_to(gather_node.global_position, delta, reach2 - 0.1)


func _return_cargo(delta: float) -> void:
	var drop = _find_dropoff()
	if drop == null:
		return
	var reach: float = drop.radius + radius + 0.4
	if _flat_dist(drop) <= reach:
		deposited.emit(self, carry_kind, carry_amount)
		carry_amount = 0
	else:
		_move_to(drop.global_position, delta, reach - 0.2)


func _strike() -> void:
	_cooldown = attack_cooldown
	_lunge = 1.0
	if _anim:
		_swing = 1.0   # анимацията разбира, че е имало удар
	if is_ranged:
		attacked.emit(self, target)
	else:
		target.take_damage(Data.damage_to(target, attack_damage, false), self)
		_sound("chop" if is_worker else "melee")


func _sound(slot: String) -> void:
	var m = get_parent()
	if m and m.get("sfx"):
		m.sfx.play(slot, global_position)


func take_damage(amount: float, from) -> void:
	if dead:
		return
	hp -= amount
	hurt.emit(self)
	# Ответен удар, ако е войник и стои без работа.
	if from != null and is_instance_valid(from) and not from.dead \
			and target == null and not has_move_order and not is_healer() and not is_worker:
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
	_update_carry()
	died.emit(self)
	_sound("death")
	var tw := create_tween()
	if _anim and _anim.has_animation("Death"):
		_anim.speed_scale = 1.0
		_play_anim("Death", 0.1)
		tw.tween_interval(1.0)
	else:
		tw.tween_property(_pivot, "rotation:z", PI / 2.0, 0.45) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.parallel().tween_property(_pivot, "position:y", 0.25, 0.45)
	tw.tween_interval(4.0)
	tw.tween_property(self, "position:y", -2.5, 2.0)
	tw.tween_callback(queue_free)


# --- Движение --------------------------------------------------------------

func _move_to(pos: Vector3, delta: float, stop: float) -> bool:
	var to := pos - global_position
	to.y = 0.0
	var d := to.length()
	if d <= stop + 0.01:
		return true
	# Път по решетката (A*) от main; преизчислява се, когато целта се премести.
	_repath -= delta
	var goal_moved := Vector2(pos.x - _path_goal.x, pos.z - _path_goal.z).length() > 1.0
	if _path_goal.x == INF or (goal_moved and _repath <= 0.0):
		_path = get_parent().find_path(team, global_position, pos)
		_path_i = 0
		_path_goal = pos
		_repath = 0.6
	var wp := pos
	while _path_i < _path.size():
		var w: Vector3 = _path[_path_i]
		if Vector2(w.x - global_position.x, w.z - global_position.z).length() < 0.6:
			_path_i += 1
		else:
			wp = w
			break
	var to_wp := wp - global_position
	to_wp.y = 0.0
	var dw := to_wp.length()
	if dw < 0.001:
		return false
	var terrain = get_parent().terrain
	var step := minf(speed * terrain.speed_at(global_position) * delta, dw if wp != pos else d - stop)
	var dir := to_wp / dw
	if terrain.is_solid(global_position + dir * step) and not terrain.is_solid(global_position):
		# Напред е вода или скала: ако целта е там, стига се до брега; иначе нов път.
		_path_goal = Vector3(INF, 0, INF)
		return terrain.is_solid(pos)
	global_position += dir * step
	_face(global_position + dir, delta)
	_moving = true
	return false


func _face(pos: Vector3, delta: float) -> void:
	var dir := pos - global_position
	dir.y = 0.0
	if dir.length_squared() < 0.0001:
		return
	var yaw := atan2(-dir.x, -dir.z)
	rotation.y = lerp_angle(rotation.y, yaw, minf(1.0, delta * 10.0))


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
	# Сградите и жилите избутват единиците навън изцяло.
	for o in get_tree().get_nodes_in_group("obstacles"):
		if o.passable_team == team:
			continue
		if o.is_in_group("buildings"):
			_push_out_of_building(o)
			continue
		var off2: Vector3 = global_position - o.global_position
		off2.y = 0.0
		var min_d2: float = radius + o.radius
		var d2 := off2.length()
		if d2 < min_d2:
			if d2 < 0.001:
				off2 = Vector3(1, 0, 0)
				d2 = 1.0
			global_position += off2 / d2 * (min_d2 - d2)


func _push_out_of_building(o) -> void:
	# Сградата е правоъгълник (палисадата – тясна и дълга), не кръг.
	var he: Vector2 = o.footprint()
	var sx: float = o.scale.x
	var gp := global_position
	if Vector2(gp.x - o.global_position.x, gp.z - o.global_position.z).length() > he.x * sx + he.y + radius + 1.0:
		return
	var l: Vector3 = o.global_transform.affine_inverse() * gp
	var cx := clampf(l.x, -he.x, he.x)
	var cz := clampf(l.z, -he.y, he.y)
	var cw: Vector3 = o.global_transform * Vector3(cx, l.y, cz)
	var off := gp - cw
	off.y = 0.0
	var dist := off.length()
	if dist >= radius:
		return
	if dist > 0.001:
		global_position += off / dist * (radius - dist)
		return
	# Вътре в сградата: излиза по най-късия път.
	var pen_x := (he.x - absf(l.x)) * sx
	var pen_z := he.y - absf(l.z)
	var local_dir := Vector3(signf(l.x) if l.x != 0.0 else 1.0, 0, 0) if pen_x < pen_z 		else Vector3(0, 0, signf(l.z) if l.z != 0.0 else 1.0)
	var wdir: Vector3 = o.global_transform.basis * local_dir
	wdir.y = 0.0
	wdir = wdir.normalized()
	global_position += wdir * (minf(pen_x, pen_z) + radius)


# --- Търсене ---------------------------------------------------------------

func _flat_dist(other) -> float:
	var a: Vector3 = global_position
	var b: Vector3 = other.global_position
	return Vector2(a.x - b.x, a.z - b.z).length()


func _find_enemy(max_dist: float):
	if max_dist <= 0.0:
		return null
	var best = null
	var best_d := max_dist
	for u in get_tree().get_nodes_in_group("units"):
		if u.team == team or u.dead:
			continue
		var d := _flat_dist(u)
		if d < best_d:
			best = u
			best_d = d
	if best != null:
		return best
	# Няма вражески войници наблизо: удря сгради.
	best_d = max_dist
	for b in get_tree().get_nodes_in_group("buildings"):
		if b.team == team or b.dead:
			continue
		var d: float = _flat_dist(b) - b.radius
		if d < best_d:
			best = b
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


func _find_resource(res_kind: String, from: Vector3, max_dist: float):
	var best = null
	var best_d := max_dist
	for r in get_tree().get_nodes_in_group("resources"):
		if r.kind != res_kind or r.amount <= 0 or r == _skip_node:
			continue
		var rp: Vector3 = r.global_position
		var d := Vector2(rp.x - from.x, rp.z - from.z).length()
		if d < best_d and get_parent().can_reach_resource(team, r):
			best = r
			best_d = d
	return best


func _find_unfinished(max_dist: float):
	var best = null
	var best_d := max_dist
	for b in get_tree().get_nodes_in_group("buildings"):
		if b.team != team or b.dead or b.complete:
			continue
		var d := _flat_dist(b)
		if d < best_d:
			best = b
			best_d = d
	return best


func _blocking_enemy_building():
	var best = null
	var best_d := 2.5
	for b in get_tree().get_nodes_in_group("buildings"):
		if b.team == team or b.dead:
			continue
		var d: float = _flat_dist(b) - b.radius - radius
		if d < best_d:
			best = b
			best_d = d
	return best


func _find_dropoff():
	var best = null
	var best_d := INF
	for b in get_tree().get_nodes_in_group("buildings"):
		if b.team != team or b.dead or not b.complete or not b.is_dropoff:
			continue
		var d := _flat_dist(b)
		if d < best_d:
			best = b
			best_d = d
	return best
