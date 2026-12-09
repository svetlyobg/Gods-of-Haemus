extends SceneTree
# Проба на картата по Родопите: мост, брод, заповед към водата, строеж в реката и скалите,
# път на врага до играча, дървета извън реката.
# Пуска се: Godot --path game --resolution 1280x720 -s res://tools/terrain_test.gd
# Накрая печата FAILS <брой>.
var FAILS := 0
func check(name: String, ok: bool, info := "") -> void:
	print(("PASS " if ok else "FAIL ") + name + " " + info)
	if not ok: FAILS += 1
func _cross(main, kind: String, from: Vector3, to: Vector3, secs: float) -> Dictionary:
	var u = main._spawn_unit(kind, 0, from)
	main._set_selection([u])
	main.order_to_point(to)
	var maxy := -9.0; var miny := 9.0; var in_solid := 0; var t := 0.0
	while t < secs:
		await physics_frame
		t += 1.0 / 60.0
		maxy = max(maxy, u.position.y); miny = min(miny, u.position.y)
		if main.terrain.is_solid(u.global_position): in_solid += 1
	var r := {"maxy": maxy, "miny": miny, "solid": in_solid, "end": u.global_position}
	main._set_selection([])
	u.queue_free()
	return r
func _init() -> void:
	change_scene_to_file("res://scenes/main.tscn")
	await process_frame
	await process_frame
	var main := current_scene
	var r := await _cross(main, "peltast", Vector3(0, 0, 8), Vector3(0, 0, -8), 7.0)
	check("bridge crossed", r.end.z < -6.0, str(r.end))
	check("bridge height", r.maxy > 0.6 and r.maxy < 0.8, "maxy=%.2f" % r.maxy)
	check("bridge never in water", r.solid == 0, str(r.solid))
	r = await _cross(main, "peltast", Vector3(-32, 0, 16), Vector3(-32, 0, 0), 7.0)
	check("ford crossed", r.end.z < 2.0, str(r.end))
	check("ford wading", r.miny < -0.08, "miny=%.2f" % r.miny)
	r = await _cross(main, "horseman", Vector3(-24, 0, 16), Vector3(-24, 0, 8), 6.0)
	check("order into river stops at bank", r.end.z > 10.0 and r.solid == 0, str(r.end))
	r = await _cross(main, "worker", Vector3(-20, 0, 16), Vector3(-20, 0, 0), 14.0)
	check("long way round via crossing", r.end.distance_to(Vector3(-20, 0, 0)) < 2.0 and r.solid == 0, str(r.end))
	check("no build in river", not main.can_place("tower", Vector3(-24, 0, 8)))
	check("no build on bridge", not main.can_place("wall", Vector3(0, 0, 0)))
	check("no build on ford", not main.can_place("storehouse", Vector3(-32, 0, 8)))
	check("no build in cliff", not main.can_place("tower", Vector3(-30, 0, -16)))
	check("build ok in open", main.can_place("tower", Vector3(0, 0, 18)))
	var p: PackedVector3Array = main.find_path(1, Vector3(0, 0, -30), Vector3(0, 0, 28))
	check("enemy path to player", p.size() > 0 and p[p.size() - 1].distance_to(Vector3(0.5, 0, 28.5)) < 1.5, str(p.size()))
	var trees_bad := 0
	for t in main.get_tree().get_nodes_in_group("resources"):
		if main.terrain.blocks_build(t.global_position, 0.5): trees_bad += 1
	check("no trees/mines in river or rocks", trees_bad == 0, str(trees_bad))
	print("FAILS ", FAILS)
	quit()
