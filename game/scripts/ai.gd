extends Node
## Вражески AI: събира дърво и злато, строи склад и светилище, обучава войска
## и напада на вълни. Всяка секунда взима решения.

const Data := preload("res://scripts/game_data.gd")

const WARNING_TIME := 60.0       # предупреждение толкова секунди преди първата вълна
const HOME_RADIUS := 25.0

var main = null
var team := 1

var _tick := 0.0
var _wave_size := 6
var _wave_step := 2
var first_wave := 1200.0         # кога е първата атака (от трудността)
var worker_target := 10
var _next_kind := 0
var _warned := false
var waves_sent := 0
var home_count := 0


func _ready() -> void:
	var d: Dictionary = Data.diff()
	first_wave = d["first_wave"]
	worker_target = d["ai_workers"]
	_wave_size = d["wave_start"]
	_wave_step = d["wave_step"]


func _process(delta: float) -> void:
	if main == null or main.game_over:
		return
	_tick -= delta
	if _tick > 0.0:
		return
	_tick = 1.0
	var town = _town()
	if town == null:
		return
	_economy(town)
	_construct(town)
	_train(town)
	_army(town)


func _town():
	for b in main.team_buildings(team):
		if b.kind == "town":
			return b
	return null


func _buildings(kind: String) -> Array:
	var out := []
	for b in main.team_buildings(team):
		if b.kind == kind:
			out.append(b)
	return out


func _workers() -> Array:
	var out := []
	for u in main.team_units(team):
		if u.is_worker:
			out.append(u)
	return out


func _fighters() -> Array:
	var out := []
	for u in main.team_units(team):
		if not u.is_worker:
			out.append(u)
	return out


# --- Икономика -------------------------------------------------------------

func _economy(town) -> void:
	var on_wood := 0
	var on_gold := 0
	for w in _workers():
		if w.gather_kind == "wood":
			on_wood += 1
		elif w.gather_kind == "gold":
			on_gold += 1
	for w in _workers():
		if not w.is_idle():
			continue
		var want := "gold" if on_gold < on_wood else "wood"
		var node = _nearest_resource(want, town.global_position)
		if node == null:
			want = "wood" if want == "gold" else "gold"
			node = _nearest_resource(want, town.global_position)
		if node != null:
			w.order_gather(node)
			if want == "wood":
				on_wood += 1
			else:
				on_gold += 1


func _nearest_resource(kind: String, from: Vector3):
	var best = null
	var best_d := INF
	for r in get_tree().get_nodes_in_group("resources"):
		if r.kind != kind or r.amount <= 0:
			continue
		var d: float = from.distance_to(r.global_position)
		if d < best_d and main.can_reach_resource(team, r):
			best = r
			best_d = d
	return best


# --- Строене ---------------------------------------------------------------

func _construct(town) -> void:
	# Довършва започнатото, преди да започне ново.
	for b in main.team_buildings(team):
		if not b.complete:
			_ensure_builder(b)
			return
	var tp: Vector3 = town.global_position
	var forward := Vector3(0, 0, signf(-tp.z))   # към средата на картата
	if _buildings("storehouse").is_empty() and main.elapsed > 40.0:
		var wood = _nearest_resource("wood", tp)
		if wood != null:
			var spot: Vector3 = tp + (wood.global_position - tp) * 0.6
			_try_build("storehouse", spot)
			return
	if _buildings("barracks").is_empty():
		_try_build("barracks", tp + Vector3(-7, 0, 0) - forward * 7.0)
		return
	if _buildings("shrine").is_empty() and main.elapsed > 90.0:
		_try_build("shrine", tp + Vector3(8, 0, 0) - forward * 6.0)
		return
	# Две стрелкови кули пред селището.
	var towers := _buildings("tower").size()
	if towers < 2 and main.elapsed > 120.0:
		var side := -1.0 if towers == 0 else 1.0
		_try_build("tower", tp + forward * 9.0 + Vector3(side * 7.0, 0, 0))


func _try_build(kind: String, near: Vector3) -> void:
	var cost: Dictionary = Data.BUILDING_TYPES[kind]["cost"]
	if not main.can_afford(team, cost):
		return
	var spot = _find_spot(kind, near)
	if spot == null:
		return
	main.spend(team, cost)
	var b = main.place_building(kind, team, spot, false)
	_ensure_builder(b)


func _find_spot(kind: String, near: Vector3):
	# Търси свободно място по спирала около желаната точка.
	for ring in 8:
		var r := ring * 2.0
		var steps := maxi(1, ring * 6)
		for i in steps:
			var a := TAU * i / steps
			var p := near + Vector3(cos(a) * r, 0, sin(a) * r)
			p.x = snappedf(p.x, 0.5)
			p.z = snappedf(p.z, 0.5)
			if main.can_place(kind, p):
				return p
	return null


func _ensure_builder(b) -> void:
	for w in _workers():
		if w.build_target == b:
			return
	var best = null
	var best_d := INF
	for w in _workers():
		if w.build_target != null:
			continue
		var d: float = w.global_position.distance_to(b.global_position)
		if d < best_d:
			best = w
			best_d = d
	if best != null:
		best.order_build(b)


# --- Обучение --------------------------------------------------------------

func _train(town) -> void:
	if _workers().size() < worker_target and town.queue.is_empty():
		main.try_train(town, "worker")
	var singers := 0
	var peltasts := 0
	var horsemen := 0
	for f in _fighters():
		match f.kind:
			"singer":
				singers += 1
			"peltast":
				peltasts += 1
			"horseman":
				horsemen += 1
	for b in _buildings("barracks"):
		if b.complete and b.queue.size() < 2:
			var k := "peltast" if peltasts <= horsemen * 2 else "horseman"
			if main.try_train(b, k):
				if k == "peltast":
					peltasts += 1
				else:
					horsemen += 1
	for b in _buildings("shrine"):
		if b.complete and b.queue.is_empty() and singers < 3:
			main.try_train(b, "singer")


# --- Войска ----------------------------------------------------------------

func _army(town) -> void:
	var tp: Vector3 = town.global_position
	var fighters := _fighters()
	var at_home := []
	for f in fighters:
		if f.global_position.distance_to(tp) < HOME_RADIUS:
			at_home.append(f)

	# Певците следват някой воин.
	for f in fighters:
		if f.is_healer() and (f.follow == null or not is_instance_valid(f.follow) or f.follow.dead):
			for g in fighters:
				if not g.is_healer():
					f.order_follow(g)
					break

	# Вълна: когато у дома се събере достатъчно войска.
	home_count = 0
	for f in at_home:
		if not f.is_healer():
			home_count += 1
	if not _warned and main.elapsed >= first_wave - WARNING_TIME:
		_warned = true
		main.alert("Врагът ще нападне след %d секунди!" % int(WARNING_TIME))
		main.sfx.play("wave_warning")
	if main.elapsed >= first_wave and home_count >= _wave_size:
		var goal = _player_target(tp)
		if goal != null:
			for f in at_home:
				if not f.is_healer():
					f.order_attack_move(goal)
			_wave_size += _wave_step
			waves_sent += 1
			main.alert("Врагът тръгна срещу теб! (вълна %d)" % waves_sent)
			main.sfx.play("wave")

	# Войниците навън, които са спрели, продължават към играча.
	for f in fighters:
		if f.is_healer() or at_home.has(f):
			continue
		if main.elapsed < first_wave:
			# Преди първата вълна: прибира се у дома, вместо да напада.
			if not f.has_move_order and f.target == null:
				f.order_move(tp + Vector3(randf_range(-6, 6), 0, signf(-tp.z) * 9.0))
			continue
		if not f.has_move_order and f.target == null:
			var g2 = _player_target(f.global_position)
			if g2 != null:
				f.order_attack_move(g2)


func wave_text() -> String:
	if main.elapsed < first_wave:
		var left := int(ceil(first_wave - main.elapsed))
		return "Първа вражеска вълна след %d:%02d" % [left / 60, left % 60]
	return "Следваща вълна, когато врагът събере %d воини (сега %d)" % [_wave_size, home_count]


func _player_target(from: Vector3):
	# Най-близката сграда на играча; ако няма – най-близката единица.
	var best = null
	var best_d := INF
	for b in main.team_buildings(0):
		var d: float = from.distance_to(b.global_position)
		if d < best_d:
			best = b.global_position
			best_d = d
	if best != null:
		return best
	for u in main.team_units(0):
		var d2: float = from.distance_to(u.global_position)
		if d2 < best_d:
			best = u.global_position
			best_d = d2
	return best
