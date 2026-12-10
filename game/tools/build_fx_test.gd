extends SceneTree
# Проба на скелето и руините (building.gd): играта не гърми, ако .glb ги няма,
# скелето се мащабира до отпечатъка, изчезва при готова сграда, а руините остават и потъват.
# Пуска се: Godot --headless --path game -s res://tools/build_fx_test.gd
# Накрая печата FAILS <брой>.
const TMP := "user://build_fx_box.tscn"
var FAILS := 0
func check(name: String, ok: bool, info := "") -> void:
	print(("PASS " if ok else "FAIL ") + name + " " + info)
	if not ok: FAILS += 1
func _init() -> void:
	change_scene_to_file("res://scenes/main.tscn")
	await process_frame
	await process_frame
	var main := current_scene
	var have_scaffold := ResourceLoader.exists("res://assets/buildings/scaffold_3.glb")
	var have_ruins := ResourceLoader.exists("res://assets/buildings/ruins_small.glb")
	print("scaffold_3.glb: ", have_scaffold, "  ruins_small.glb: ", have_ruins)

	# Недовършен склад.
	var b = main.place_building("storehouse", 0, Vector3(0, 0, 22), false)
	check("unfinished storehouse placed", b != null)
	check("scaffold only if model exists", (b._scaffold != null) == have_scaffold)
	b.add_build(b.build_time + 1.0)
	await process_frame
	check("complete", b.complete)
	check("scaffold gone when complete", b._scaffold == null)

	# Мащабиране: временна кутия 3 м за кула 2,6 м.
	var root := Node3D.new()
	var mi := MeshInstance3D.new()
	mi.mesh = BoxMesh.new()
	root.add_child(mi)
	mi.owner = root
	var ps := PackedScene.new()
	ps.pack(root)
	ResourceSaver.save(ps, TMP)
	root.free()
	var t = main.place_building("tower", 0, Vector3(6, 0, 22), false)
	var n: Node3D = t._load_scaled([["res://assets/buildings/__none__.glb", 1.0], [TMP, 3.0]])
	check("fallback to next option", n != null)
	check("scaled to footprint", n != null and is_equal_approx(n.scale.x, 2.6 / 3.0) and n.scale.y == 1.0, str(n.scale if n else null))
	if n: n.free()
	check("no options = null", t._load_scaled([]) == null)

	# Разрушаване: руини само ако има модел, стената никога.
	var before := main.get_child_count()
	b.take_damage(99999.0, null)
	await process_frame
	var ruins := main.find_child("Ruins_storehouse", false, false)
	check("ruins only if model exists", (ruins != null) == have_ruins)
	var w = main.place_building("wall", 0, Vector3(-6, 0, 22), true)
	w.take_damage(99999.0, null)
	await process_frame
	check("wall leaves no ruins", main.find_child("Ruins_wall", false, false) == null)
	t.remove_silently()
	await process_frame
	check("delete leaves no ruins", main.find_child("Ruins_tower", false, false) == null)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TMP))
	print("FAILS ", FAILS)
	quit()
