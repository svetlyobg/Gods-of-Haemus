extends Control
## Рисува правоъгълника за избор, лентите живот и текста на екрана.

var main = null
var drag_rect := Rect2()


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(_delta: float) -> void:
	queue_redraw()


func _text(pos: Vector2, s: String, size: int, color := Color.WHITE) -> void:
	var font := ThemeDB.fallback_font
	draw_string(font, pos + Vector2(1, 1), s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(0, 0, 0, 0.8))
	draw_string(font, pos, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


func _text_center(y: float, s: String, size: int, color := Color.WHITE) -> void:
	var font := ThemeDB.fallback_font
	var w := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var vs := get_viewport_rect().size
	_text(Vector2((vs.x - w) / 2.0, y), s, size, color)


func _draw() -> void:
	if main == null:
		return
	var vs := get_viewport_rect().size
	var cam := get_viewport().get_camera_3d()

	# Ленти живот: над избраните и над ранените.
	if cam:
		for u in get_tree().get_nodes_in_group("units"):
			if not (u.selected or u.hp < u.max_hp):
				continue
			var p3: Vector3 = u.global_position + Vector3(0, u.bar_height, 0)
			if cam.is_position_behind(p3):
				continue
			var p := cam.unproject_position(p3)
			var w := 44.0 if u.kind == "horseman" else 32.0
			var frac: float = clampf(u.hp / u.max_hp, 0.0, 1.0)
			var col := Color(0.3, 0.9, 0.35) if u.team == 0 else Color(0.95, 0.3, 0.25)
			draw_rect(Rect2(p - Vector2(w / 2.0, 3), Vector2(w, 6)), Color(0, 0, 0, 0.75))
			draw_rect(Rect2(p - Vector2(w / 2.0 - 1, 2), Vector2((w - 2) * frac, 4)), col)

	# Правоъгълник за избор.
	if drag_rect.size != Vector2.ZERO:
		draw_rect(drag_rect, Color(0.6, 1.0, 0.6, 0.12), true)
		draw_rect(drag_rect, Color(0.6, 1.0, 0.6, 0.9), false, 1.0)

	_text(Vector2(16, 30), "Богове на Хемус — сив прототип", 20, Color(1, 0.88, 0.6))
	_text(Vector2(16, 56), main.status_text(), 16)

	var sel_lines: PackedStringArray = main.selection_lines()
	for i in sel_lines.size():
		_text(Vector2(16, vs.y - 70 - (sel_lines.size() - 1 - i) * 22), sel_lines[i], 16)

	_text(Vector2(16, vs.y - 18),
		"ЛК – избор (влачи за правоъгълник, Shift добавя) · ДК – движение / атака / следване · "
		+ "Ctrl+A – цялата армия · Space – камера към избраните · WASD/стрелки – камера · Q/E – въртене · колелце – мащаб",
		13, Color(0.9, 0.9, 0.9, 0.85))

	if main.game_over:
		draw_rect(Rect2(Vector2.ZERO, vs), Color(0, 0, 0, 0.35))
		_text_center(vs.y / 2.0 - 10, main.result_text, 40, Color(1, 0.88, 0.6))
		_text_center(vs.y / 2.0 + 36, "R – нова игра", 20)
