extends SceneTree
func _dump(n: Node, d: int) -> void:
	var s := "  ".repeat(d) + n.name + " (" + n.get_class() + ")"
	if n is Node3D:
		s += " pos=" + str(n.position) + " rot=" + str(n.rotation_degrees)
	if n is MeshInstance3D:
		s += " aabb=" + str(n.get_aabb())
	print(s)
	for c in n.get_children():
		_dump(c, d + 1)
func _aabb(n: Node, xf: Transform3D) -> AABB:
	var r := AABB()
	var first := true
	var t := xf
	if n is Node3D: t = xf * n.transform
	if n is MeshInstance3D:
		r = t * n.get_aabb(); first = false
	for c in n.get_children():
		var a := _aabb(c, t)
		if a.size != Vector3.ZERO:
			r = a if first else r.merge(a); first = false
	return r
func _init() -> void:
	# Без аргументи: сградите. С аргументи: пълни пътища, напр. res://assets/nature/ford.glb
	var files: Array = OS.get_cmdline_user_args()
	if files.is_empty():
		for f in ["settlement","storehouse","barracks","shrine","tower","palisade","post","gate"]:
			files.append("res://assets/buildings/%s.glb" % f)
	for f in files:
		var sc: PackedScene = load(f)
		var n := sc.instantiate()
		print("=== ", f, " total aabb=", _aabb(n, Transform3D()))
		_dump(n, 0)
	quit()
