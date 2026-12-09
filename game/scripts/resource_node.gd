extends Node3D
## Източник на ресурс: дърво (wood) или златна жила (gold).
## Визията се добавя от main като деца на този възел.

var kind := "wood"
var display_name := ""
var amount := 100
var radius := 0.6
var bar_height := 4.0
var passable_team := -1  # ресурсите не пропускат никого

var max_amount := 100
var model_node: Node3D        # моделът от Blender (ако има)
var stump_scene: PackedScene   # пън, който остава след отсеченото дърво
var _nuggets: Array = []       # буците злато по жилата, изчезват една по една

var _static: StaticBody3D
var _shake_tw: Tween


func setup(p_kind: String, p_amount: int, p_radius: float, p_height: float) -> void:
	kind = p_kind
	display_name = "Дърво" if kind == "wood" else "Златна жила"
	amount = p_amount
	max_amount = p_amount
	radius = p_radius
	bar_height = p_height
	# Тяло за избиране с мишката (слой 2 = ресурси).
	_static = StaticBody3D.new()
	_static.collision_layer = 2
	_static.collision_mask = 0
	var cs := CollisionShape3D.new()
	var sh := CylinderShape3D.new()
	sh.radius = p_radius + 0.4
	sh.height = p_height
	cs.shape = sh
	cs.position.y = p_height / 2.0
	_static.add_child(cs)
	add_child(_static)
	add_to_group("resources")


func take(n: int) -> int:
	if amount <= 0:
		return 0
	var got := mini(n, amount)
	amount -= got
	if kind == "wood":
		_shake()
	_update_nuggets()
	if amount <= 0:
		_deplete()
	return got


func use_nuggets(model: Node) -> void:
	for i in range(1, 7):
		var n := model.find_child("Gold_Nugget_%d" % i, true, false)
		if n != null:
			_nuggets.append(n)


func _update_nuggets() -> void:
	# Видими са толкова буци, колкото злато е останало (последната изчезва с края).
	var left := ceili(float(_nuggets.size()) * amount / max_amount)
	for i in _nuggets.size():
		_nuggets[i].visible = i < left


func _shake() -> void:
	# Дървото трепва при всеки удар с брадвата.
	if _shake_tw != null and _shake_tw.is_valid():
		_shake_tw.kill()
	rotation.z = 0.0
	_shake_tw = create_tween()
	_shake_tw.tween_property(self, "rotation:z", 0.05, 0.05)
	_shake_tw.tween_property(self, "rotation:z", -0.03, 0.08)
	_shake_tw.tween_property(self, "rotation:z", 0.0, 0.1)


func _outline_roots() -> Array:
	return [self]


func set_outline(mat) -> void:
	# Контур при посочване с мишката (mat = null маха контура).
	for root in _outline_roots():
		_apply_overlay(root, mat)


func _apply_overlay(n: Node, mat) -> void:
	if n is MeshInstance3D:
		(n as MeshInstance3D).material_overlay = mat
	for c in n.get_children():
		_apply_overlay(c, mat)


func _deplete() -> void:
	remove_from_group("resources")
	remove_from_group("obstacles")
	if get_parent().has_method("nav_changed"):
		get_parent().nav_changed()   # пътят през отсеченото дърво се отваря веднага
	_static.queue_free()
	if _shake_tw != null and _shake_tw.is_valid():
		_shake_tw.kill()
	if stump_scene != null:
		# Дървото пада и изчезва, а на мястото му остава пън (само украса).
		rotation.z = 0.0
		var model := model_node
		var stump: Node3D = stump_scene.instantiate()
		stump.scale = model.scale if model != null else Vector3.ONE
		add_child(stump)
		if model != null:
			var fall := create_tween()
			fall.tween_property(model, "rotation:z", PI / 2.0, 0.7) 				.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
			fall.tween_property(model, "scale", Vector3(0.01, 0.01, 0.01), 0.5)
			fall.tween_callback(model.queue_free)
		return
	var tw := create_tween()
	tw.tween_property(self, "scale", Vector3(0.01, 0.01, 0.01), 0.6)
	tw.tween_callback(queue_free)
