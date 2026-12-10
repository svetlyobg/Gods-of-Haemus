extends SceneTree
# Проба на палисадата, портата, заключването, Delete, стрелците и трудността.
# Пуска се: Godot --path game --resolution 1280x720 -s res://tools/feature_test.gd -- <папка за снимки> a|b
# (a = палисада, порта, Delete; b = стрелци и трудност). Накрая печата FAILS <брой>.
# Пробата мести истинския курсор: не пипай мишката и Ctrl, докато върви.
var out := ""
var m
var fails := 0

func check(name: String, ok: bool, info := "") -> void:
	print(("PASS " if ok else "FAIL ") + name + ("  " + info if info != "" else ""))
	if not ok:
		fails += 1

func scr(p: Vector3) -> Vector2:
	return m.camera.unproject_position(p)

func mouse_to(p: Vector3) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = scr(p)
	ev.global_position = ev.position
	Input.warp_mouse(ev.position)
	root.push_input(ev)
	await process_frame

func mouse_btn(p: Vector3, pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.position = scr(p)
	ev.global_position = ev.position
	root.push_input(ev)
	await process_frame

func key(k: Key) -> void:
	for pr in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = k
		ev.pressed = pr
		root.push_input(ev)
	await process_frame

func of_kind(k: String, team := 0) -> Array:
	var r := []
	for b in m.team_buildings(team):
		if b.kind == k:
			r.append(b)
	return r

func path_len(team: int, a: Vector3, b: Vector3) -> float:
	var p: PackedVector3Array = m.find_path(team, a, b)
	var l := 0.0
	var prev := a
	for w in p:
		l += prev.distance_to(w)
		prev = w
	return l + prev.distance_to(b)

func shot(n: String) -> void:
	await create_timer(0.1).timeout
	root.get_viewport().get_texture().get_image().save_png(out + "/feat_" + n + ".png")

func _initialize():
	out = OS.get_cmdline_user_args()[0]
	var phase := OS.get_cmdline_user_args()[1]
	change_scene_to_file("res://scenes/main.tscn")
	await process_frame
	await process_frame
	m = current_scene
	if phase == "a":
		await phase_a()
	else:
		await phase_b()
	print("FAILS ", fails)
	quit()

func phase_a() -> void:
	m.camera.center_on(Vector3(-4, 0, 18))
	await create_timer(0.3).timeout
	# --- 1. Палисада 12 м: 6 парчета, порта в средата, стълбове в краищата.
	var wood0: int = m.resources[0]["wood"]
	m.start_placing("wall")
	var a := Vector3(-10, 0, 18)
	var e := Vector3(2, 0, 18)
	await mouse_to(a)
	await mouse_btn(a, true)
	await mouse_to(e)
	await mouse_btn(e, false)
	await process_frame
	var walls := of_kind("wall")
	var gates := of_kind("gate")
	var posts := of_kind("post")
	check("wall line pieces", walls.size() == 4 and gates.size() == 1 and posts.size() == 2,
		"walls %d gates %d posts %d" % [walls.size(), gates.size(), posts.size()])
	var cost: int = 4 * 6 + 30
	check("wall line cost", wood0 - m.resources[0]["wood"] == cost, "spent %d want %d" % [wood0 - m.resources[0]["wood"], cost])
	var gate = gates[0] if not gates.is_empty() else null
	if gate:
		check("gate in middle", absf(gate.global_position.x - (-4.0)) < 0.6 and gate.scale.x > 0.95,
			"pos %s scale %.2f" % [gate.global_position, gate.scale.x])
	for b in walls + gates:
		b.add_build(1000.0)
	await create_timer(0.3).timeout
	check("all built", (walls + gates).all(func(b): return b.complete))
	await shot("wall")

	# --- 2. Порта: своите минават, врагът заобикаля.
	m._rebuild_nav()
	var above := Vector3(-4, 0, 21)
	var below := Vector3(-4, 0, 15)
	var lp := path_len(0, above, below)
	var le := path_len(1, above, below)
	check("own path through gate", lp < 8.0, "len %.1f" % lp)
	check("enemy path around", le > lp + 4.0, "len %.1f" % le)
	var u = m._spawn_unit("peltast", 0, above)
	u.order_move(below)
	var opened := false
	var t := 0.0
	while t < 6.0 and u.global_position.distance_to(below) > 0.6:
		await create_timer(0.1).timeout
		t += 0.1
		if gate and gate._door_open:
			opened = true
		if t > 0.8 and t < 0.95:
			await shot("gate_open")
	check("own unit walked through", u.global_position.distance_to(below) < 0.8, "pos %s after %.1fs" % [u.global_position, t])
	check("doors opened", opened)

	# --- 3. Заключване от бутона: своите не минават, крилата не се отварят.
	m._select_building(gate)
	m._toggle_gate()
	check("gate locked", gate.locked and gate.passable_team == -1)
	m._rebuild_nav()
	var ll := path_len(0, below, above)
	check("locked: own path around", ll > lp + 4.0, "len %.1f" % ll)
	u.order_move(above)
	t = 0.0
	var opened2 := false
	var min_gd := INF
	while t < 6.0:
		await create_timer(0.1).timeout
		t += 0.1
		if t > 0.4 and gate._door_open:
			opened2 = true
		min_gd = minf(min_gd, Vector2(u.global_position.x - gate.global_position.x, u.global_position.z - gate.global_position.z).length())
	check("locked: doors stay shut", not opened2)
	check("locked: unit went around, not through gate", min_gd > 1.0, "closest to gate %.2f, end %s" % [min_gd, u.global_position])
	await shot("gate_locked")
	m._toggle_gate()
	check("gate unlocked", not gate.locked and gate.passable_team == 0)

	# --- 4. Ръчна порта върху палисада от 3 парчета (без автоматична порта). На z = 13: на z = 10 вече е реката.
	var a2 := Vector3(-10, 0, 13)
	var e2 := Vector3(-4, 0, 13)
	m.start_placing("wall")
	await mouse_to(a2)
	await mouse_btn(a2, true)
	await mouse_to(e2)
	await mouse_btn(e2, false)
	await process_frame
	var w2 := []
	for b in of_kind("wall"):
		if absf(b.global_position.z - 13.0) < 0.5:
			w2.append(b)
			b.add_build(1000.0)
	check("short wall: 3 pieces, no gate", w2.size() == 3 and of_kind("gate").size() == 1, "walls %d gates %d" % [w2.size(), of_kind("gate").size()])
	await process_frame
	m.start_placing("gate")
	var gp := Vector3(-8.2, 0, 13)
	await mouse_to(gp)
	await mouse_btn(gp, true)
	await mouse_btn(gp, false)
	await create_timer(0.2).timeout
	var w2b := 0
	for b in of_kind("wall"):
		if absf(b.global_position.z - 13.0) < 0.5:
			w2b += 1
	var g2 := of_kind("gate")
	check("manual gate replaced 2 pieces", g2.size() == 2 and w2b == 1, "gates %d walls left %d" % [g2.size(), w2b])

	# --- 5. Ctrl при чертане: без порта. На z = 24: на z = 4 са реката и скалите.
	var a3 := Vector3(-10, 0, 24)
	var e3 := Vector3(2, 0, 24)
	m.start_placing("wall")
	await mouse_to(a3)
	await mouse_btn(a3, true)
	var kev := InputEventKey.new()
	kev.keycode = KEY_CTRL
	kev.pressed = true
	Input.parse_input_event(kev)
	await process_frame
	await mouse_to(e3)
	await mouse_btn(e3, false)
	kev = InputEventKey.new()
	kev.keycode = KEY_CTRL
	kev.pressed = false
	Input.parse_input_event(kev)
	await process_frame
	var w3 := 0
	var g3 := 0
	for b in m.team_buildings(0):
		if absf(b.global_position.z - 24.0) < 0.5:
			if b.kind == "wall": w3 += 1
			if b.kind == "gate": g3 += 1
	check("ctrl: 6 pieces, no gate", w3 == 6 and g3 == 0, "walls %d gates %d" % [w3, g3])

	# --- 6. Delete.
	var gold0: int = m.resources[0]["gold"]
	var wood1: int = m.resources[0]["wood"]
	var sh = m.place_building("shrine", 0, Vector3(8, 0, 12), false)
	m.spend(0, {"wood": 100, "gold": 80})
	m._select_building(sh)
	await key(KEY_DELETE)
	await create_timer(0.2).timeout
	check("delete unfinished refunds", not is_instance_valid(sh) or sh.dead, "")
	check("refund amount", m.resources[0]["wood"] == wood1 and m.resources[0]["gold"] == gold0,
		"wood %d/%d gold %d/%d" % [m.resources[0]["wood"], wood1, m.resources[0]["gold"], gold0])
	var town = of_kind("town")[0]
	m._select_building(town)
	await key(KEY_DELETE)
	await create_timer(0.2).timeout
	check("delete town ignored", is_instance_valid(town) and not town.dead)
	var store = m.place_building("storehouse", 0, Vector3(12, 0, 20), true)
	var w0 = store.global_position
	m._select_building(store)
	await key(KEY_DELETE)
	await create_timer(0.2).timeout
	check("delete finished building", not is_instance_valid(store) or store.dead)
	var ws := []
	for x in m.team_units(0):
		if x.is_worker:
			ws.append(x)
	var n0: int = m.team_units(0).size()
	m._set_selection([ws[0], ws[1]])
	await key(KEY_DELETE)
	await create_timer(0.2).timeout
	check("delete units", m.team_units(0).size() == n0 - 2, "%d -> %d" % [n0, m.team_units(0).size()])
	var enemy_u = m.team_units(1)[0]
	m.selection = [enemy_u]
	await key(KEY_DELETE)
	await create_timer(0.1).timeout
	check("delete ignores enemy units", not enemy_u.dead)
	m._set_selection([])

func phase_b() -> void:
	# --- 7. Стрелци: скрити, изскачат при враг, стрелят, скриват се.
	var tower = m.place_building("tower", 0, Vector3(0, 0, 12), true)
	var town = of_kind("town")[0]
	await create_timer(0.5).timeout
	check("tower archers hidden", tower._archers.size() >= 1 and tower._archers.all(func(a): return not a.visible),
		"archers %d" % tower._archers.size())
	check("town archers hidden", town._archers.size() == 2 and town._archers.all(func(a): return not a.visible),
		"archers %d" % town._archers.size())
	var en = m._spawn_unit("peltast", 1, Vector3(0, 0, 12 - tower.attack_range - 2.0))
	en.hold = true
	await create_timer(0.8).timeout
	check("alarm: archers up", tower._archers.all(func(a): return a.visible))
	var hp0: float = en.hp
	m.camera.center_on(Vector3(0, 0, 8))
	await create_timer(0.2).timeout
	en.global_position = Vector3(0, 0, 12 - tower.attack_range + 2.0)
	await create_timer(3.0).timeout
	await shot("archers")
	check("tower shoots", en.hp < hp0 or en.dead, "hp %.0f -> %.0f" % [hp0, en.hp])
	if not en.dead:
		en.take_damage(1.0e9, null)
	await create_timer(1.0).timeout
	check("archers hide again", tower._archers.all(func(a): return not a.visible))
	# Селището.
	var en2 = m._spawn_unit("peltast", 1, town.global_position + Vector3(0, 0, -town.attack_range + 1.0))
	en2.hold = true
	var hp2: float = en2.hp
	await create_timer(3.0).timeout
	check("town archers up and shoot", town._archers.all(func(a): return a.visible) and (en2.hp < hp2 or en2.dead), "hp %.0f -> %.0f" % [hp2, en2.hp])
	if not en2.dead:
		en2.take_damage(1.0e9, null)

	# --- 8. Трудност: F3 = Трудно, F2 = Нормално, F1 = Лесно.
	for pair in [[KEY_F3, "hard"], [KEY_F2, "normal"], [KEY_F1, "easy"]]:
		await key(pair[0])
		await create_timer(0.6).timeout
		m = current_scene
		var d: Dictionary = m.Data.DIFFICULTIES[pair[1]]
		var tw = of_kind("town")[0]
		var bar := of_kind("barracks", 1).filter(func(x): return x.complete)
		var ok: bool = m.Data.difficulty() == pair[1] \
			and m.resources[0]["wood"] == d["player_res"]["wood"] and m.resources[0]["gold"] == d["player_res"]["gold"] \
			and m.resources[1]["gold"] + 0 <= d["ai_res"]["gold"] and (bar.size() > 0) == d["ai_free_barracks"]
		check("difficulty " + pair[1], ok, "res %s ai %s town hp %.0f/%.0f barracks %d" % [m.resources[0], m.resources[1], tw.hp, tw.max_hp, bar.size()])
		check("difficulty %s town hp x%.1f" % [pair[1], d["player_building_hp"]], absf(tw.max_hp - 1500.0 * d["player_building_hp"]) < 1.0, "max_hp %.0f" % tw.max_hp)
		print("  status: ", m.status_text())
