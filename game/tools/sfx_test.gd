extends SceneTree
# Проба на звуците: дали всяко събитие пуска своето празно място.
# Пуска се: Godot --path game --resolution 1280x720 -s res://tools/sfx_test.gd
# Не иска звукови файлове: маха заредените и слага кратки тонове от код. Ако файлове има,
# проверява и дали са за всяко място. Проверява и музиката (M), модела на дротика и стрелата
# и знамето на сборния пункт, ако .glb ги има. Накрая печата FAILS <брой>.
var m
var fails := 0

func check(name: String, ok: bool, info := "") -> void:
	print(("PASS " if ok else "FAIL ") + name + ("  " + info if info != "" else ""))
	if not ok:
		fails += 1

func tone(hz: float) -> AudioStreamWAV:
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = 22050
	var n := 2205
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		data.encode_s16(i * 2, int(sin(i * TAU * hz / 22050.0) * 8000.0 * (1.0 - float(i) / n)))
	w.data = data
	return w

func played(slot: String) -> float:
	return float(m.sfx._last.get(slot, -1.0))

func wait_for(slot: String, since: float, secs: float) -> bool:
	var t := 0.0
	while t < secs:
		if played(slot) > since:
			return true
		await create_timer(0.1).timeout
		t += 0.1
	return false

func now() -> float:
	return Time.get_ticks_msec() / 1000.0

func _initialize():
	change_scene_to_file("res://scenes/main.tscn")
	await process_frame
	await process_frame
	m = current_scene
	print("files: ", m.sfx._streams.keys())
	# Музика: свири от началото, M я спира и пуска.
	if not m.sfx._tracks.is_empty():
		Engine.set_meta("music_off", false)
		m.sfx._next_track()
		check("music plays", m.sfx.music.playing, "%d tracks" % m.sfx._tracks.size())
		m.sfx.toggle_music()
		check("music off", not m.sfx.music.playing and m.sfx.music_off())
		m.sfx.toggle_music()
		check("music on again", m.sfx.music.playing)
	# Модели на снарядите: дългата страна е по Z (look_at гледа по -Z), върхът е към -Z.
	for f in ["javelin", "arrow"]:
		if ResourceLoader.exists("res://assets/units/%s.glb" % f):
			var body: Node3D = m._projectile_body(f, Vector3.ONE, Color.WHITE)
			var box := AABB()
			var first := true
			for mi in body.find_children("*", "MeshInstance3D", true, false):
				var a: AABB = mi.get_aabb()
				box = a if first else box.merge(a)
				first = false
			check(f + " model along Z", body.name == "Model" and box.size.z > box.size.x * 4.0 and box.size.z > box.size.y * 4.0, str(box.size))
			body.free()
	# Ако има истински файлове, трябва да са за всички места.
	if not m.sfx._streams.is_empty():
		var missing := []
		for s in m.sfx.SLOTS:
			if not m.sfx._streams.has(s):
				missing.append(s)
		check("files for every slot", missing.is_empty(), "missing %s" % [missing])
	# Пробата не зависи от файловете: махаме ги и слагаме тонове само за част от местата,
	# останалите трябва да паднат на резервното.
	m.sfx._streams.clear()
	var hz := 300.0
	for s in ["chop", "javelin", "arrow", "building_done", "wave", "melee", "death", "gate", "collapse", "click", "ack"]:
		m.sfx._streams[s] = [tone(hz)]
		hz += 120.0
	check("pick falls back to chop", m.sfx._resolve("pick") == "chop")
	check("build falls back to chop", m.sfx._resolve("build") == "chop")
	check("wave_warning falls back to wave", m.sfx._resolve("wave_warning") == "wave")
	m.sfx._streams.erase("arrow")
	check("missing slot is silent", not m.sfx.has_sound("arrow"))
	m.sfx.play("arrow")
	m.sfx._streams["arrow"] = [tone(900.0)]

	# Далеч от екрана не се чува.
	var t0 := now()
	m.camera.center_on(Vector3(0, 0, 26))
	await process_frame
	m.sfx.play("chop", Vector3(0, 0, -40))
	check("far sound skipped", played("chop") < t0)

	# Сечене.
	var w = null
	for u in m.get_tree().get_nodes_in_group("units"):
		if u.team == 0 and u.is_worker:
			w = u
			break
	var tree = null
	var best := 1e9
	for r in m.get_tree().get_nodes_in_group("resources"):
		if r.kind == "wood" and m.can_reach_resource(0, r):
			var d: float = r.global_position.distance_to(w.global_position)
			if d < best:
				best = d
				tree = r
	m.camera.center_on(tree.global_position)
	t0 = now()
	w.order_gather(tree)
	check("worker chop", await wait_for("chop", t0, 25.0))

	# Сграда готова.
	# Сравнява се с последното пускане, не с часовника: двете сгради стават в една и съща ms.
	var before := played("building_done")
	var sh = m.place_building("storehouse", 0, Vector3(10, 0, 18), false)
	sh.add_build(1.0e6)
	check("building_done", played("building_done") != before)
	m.sfx._last.erase("building_done")
	var esh = m.place_building("storehouse", 1, Vector3(10, 0, -18), false)
	esh.add_build(1.0e6)
	check("enemy building silent", not m.sfx._last.has("building_done"))
	m.camera.center_on(Vector3(10, 0, -18))
	before = played("collapse")
	esh.take_damage(1.0e9, null)
	check("collapse", played("collapse") != before)

	# Бутон долу: щракване.
	before = played("click")
	m.hud.set_commands([{"text": "x", "cost": {}, "plain": true, "action": func(): pass}])
	m.hud._buttons[0][0].pressed.emit()
	check("button click", played("click") != before)
	m.hud.set_commands([])

	# Знаме на сборния пункт: стои там, докато сградата е избрана.
	if m.rally_flag != null:
		m._select_building(sh)
		sh.rally_point = Vector3(14, 0, 22)
		await process_frame   # process_frame идва преди _process на възлите
		await process_frame
		check("rally flag shown", m.rally_flag.visible and m.rally_flag.global_position.distance_to(Vector3(14, 0, 22)) < 0.1, "%s %s %s" % [m.rally_flag.visible, m.rally_flag.global_position, m.selected_building])
		m._set_selection([])
		await process_frame
		await process_frame
		check("rally flag hidden", not m.rally_flag.visible)

	# Порта: свой наблизо отваря крилата.
	var gate = m.place_building("gate", 0, Vector3(20, 0, 30), true)
	m.camera.center_on(Vector3(20, 0, 30))
	t0 = now()
	m._spawn_unit("worker", 0, Vector3(21, 0, 31))
	check("gate opens", await wait_for("gate", t0, 2.0))

	# Кула: стрела.
	var tower = m.place_building("tower", 0, Vector3(0, 0, 12), true)
	m.camera.center_on(Vector3(0, 0, 10))
	t0 = now()
	var en = m._spawn_unit("peltast", 1, Vector3(0, 0, 12 - tower.attack_range + 2.0))
	en.hold = true
	check("tower arrow", await wait_for("arrow", t0, 5.0))
	if not en.dead:
		en.take_damage(1.0e9, null)
	tower.queue_free()

	# Пелтаст: дротик.
	m.camera.center_on(Vector3(-20, 0, 20))
	var pp = m._spawn_unit("peltast", 0, Vector3(-20, 0, 20))
	var en2 = m._spawn_unit("worker", 1, Vector3(-20, 0, 14))
	en2.hold = true
	t0 = now()
	pp.order_attack(en2)
	check("peltast javelin", await wait_for("javelin", t0, 6.0))
	before = played("death")
	en2.take_damage(1.0e9, null)
	check("unit death", played("death") != before)

	# Заповед: глас.
	before = played("ack")
	m._set_selection([pp])
	m.order_to_point(Vector3(-22, 0, 22))
	check("order ack", played("ack") != before)

	# Близък бой: конник.
	m.camera.center_on(Vector3(-30, 0, 30))
	var hm = m._spawn_unit("horseman", 0, Vector3(-30, 0, 30))
	var en3 = m._spawn_unit("worker", 1, Vector3(-30, 0, 27))
	en3.hold = true
	t0 = now()
	hm.order_attack(en3)
	check("melee hit", await wait_for("melee", t0, 6.0))

	# Вълна: предупреждение и тръгване.
	t0 = now()
	m.ai.first_wave = m.elapsed + 30.0
	check("wave warning", await wait_for("wave", t0, 3.0))
	await create_timer(0.3).timeout
	t0 = now()
	m.ai.first_wave = m.elapsed
	m.ai._wave_size = 0
	check("wave launch", await wait_for("wave", t0, 3.0) and m.ai.waves_sent >= 1, "waves %d" % m.ai.waves_sent)

	print("FAILS ", fails)
	quit()
