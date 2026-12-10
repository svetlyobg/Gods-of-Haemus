extends Control
## Рисува правоъгълника за избор, лентите живот и текста на екрана.
## Долу в средата има панел с бутони за строене и обучение.

const Data := preload("res://scripts/game_data.gd")
const MinimapScript := preload("res://scripts/minimap.gd")

var main = null
var drag_rect := Rect2()

var _panel: PanelContainer
var _box: HBoxContainer
var _buttons: Array = []   # [Button, def]
var minimap: MinimapScript
var _icons := {}           # име -> Texture2D или null (game/assets/icons/<име>.png)


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel = PanelContainer.new()
	_panel.visible = false
	add_child(_panel)
	_box = HBoxContainer.new()
	_box.add_theme_constant_override("separation", 6)
	_panel.add_child(_box)
	minimap = MinimapScript.new()
	add_child(minimap)


func set_commands(defs: Array) -> void:
	for c in _box.get_children():
		_box.remove_child(c)
		c.queue_free()
	_buttons.clear()
	for d in defs:
		var b := Button.new()
		var no_cost: bool = d.get("cancel", false) or d.get("plain", false)
		var cost_line := "" if no_cost else "\n" + Data.cost_text(d["cost"])
		b.text = d["text"] + cost_line
		b.custom_minimum_size = Vector2(120, 54)
		var tex := _icon(d.get("icon", ""))
		if tex != null:
			# Иконата е над името и цената; ако я няма, бутонът е само текст.
			b.icon = tex
			b.expand_icon = true
			b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
			b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
			b.add_theme_constant_override("icon_max_width", 48)
			b.custom_minimum_size = Vector2(120, 108)
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(_click)
		b.pressed.connect(d["action"])
		_box.add_child(b)
		_buttons.append([b, d])
	_panel.visible = not defs.is_empty()
	_panel.reset_size()


func _click() -> void:
	if main != null and main.get("sfx"):
		main.sfx.play("click")


func _icon(icon_name: String) -> Texture2D:
	if icon_name == "":
		return null
	if not _icons.has(icon_name):
		var path := "res://assets/icons/%s.png" % icon_name
		_icons[icon_name] = load(path) if ResourceLoader.exists(path) else null
	return _icons[icon_name]


func _process(_delta: float) -> void:
	if main != null:
		for pair in _buttons:
			var b: Button = pair[0]
			var d: Dictionary = pair[1]
			if d.get("plain", false):
				b.disabled = false
			elif d.get("cancel", false):
				var sb = main.selected_building
				b.disabled = sb == null or sb.queue.is_empty()
			else:
				var ok: bool = main.can_afford(0, d["cost"])
				if d.get("pop", false) and main.population(0) >= Data.POP_CAP:
					ok = false
				b.disabled = not ok
		var vs := get_viewport_rect().size
		_panel.position = Vector2((vs.x - _panel.size.x) / 2.0, vs.y - _panel.size.y - 30.0)
		minimap.main = main
		minimap.position = Vector2(vs.x - minimap.size.x - 16.0, vs.y - minimap.size.y - 32.0)
	queue_redraw()


func _text(pos: Vector2, s: String, size: int, color := Color.WHITE) -> void:
	var font := ThemeDB.fallback_font
	draw_string(font, pos + Vector2(1, 1), s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(0, 0, 0, 0.8))
	draw_string(font, pos, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


func _text_width(s: String, size: int) -> float:
	return ThemeDB.fallback_font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


func _text_center(y: float, s: String, size: int, color := Color.WHITE) -> void:
	var vs := get_viewport_rect().size
	_text(Vector2((vs.x - _text_width(s, size)) / 2.0, y), s, size, color)


func _bar(p: Vector2, w: float, frac: float, col: Color) -> void:
	draw_rect(Rect2(p - Vector2(w / 2.0, 3), Vector2(w, 6)), Color(0, 0, 0, 0.75))
	draw_rect(Rect2(p - Vector2(w / 2.0 - 1, 2), Vector2((w - 2) * clampf(frac, 0.0, 1.0), 4)), col)


func _draw() -> void:
	if main == null:
		return
	var vs := get_viewport_rect().size
	var cam := get_viewport().get_camera_3d()

	if cam:
		# Ленти живот: над избраните и над ранените.
		for u in get_tree().get_nodes_in_group("units"):
			if not (u.selected or u.hp < u.max_hp):
				continue
			var p3: Vector3 = u.global_position + Vector3(0, u.bar_height, 0)
			if cam.is_position_behind(p3):
				continue
			var w := 44.0 if u.kind == "horseman" else 32.0
			var col := Color(0.3, 0.9, 0.35) if u.team == 0 else Color(0.95, 0.3, 0.25)
			_bar(cam.unproject_position(p3), w, u.hp / u.max_hp, col)
		# Сгради: живот, строеж и обучение.
		for b in get_tree().get_nodes_in_group("buildings"):
			if not (b.selected or b.hp < b.max_hp or not b.complete or not b.queue.is_empty()):
				continue
			var p3b: Vector3 = b.global_position + Vector3(0, b.bar_height, 0)
			if cam.is_position_behind(p3b):
				continue
			var pb := cam.unproject_position(p3b)
			var colb := Color(0.3, 0.9, 0.35) if b.team == 0 else Color(0.95, 0.3, 0.25)
			_bar(pb, 70.0, b.hp / b.max_hp, colb)
			if not b.complete:
				_bar(pb + Vector2(0, 9), 70.0, b.progress, Color(1.0, 0.8, 0.3))
			elif not b.queue.is_empty() and b.team == 0:
				_bar(pb + Vector2(0, 9), 70.0, b.train_progress(), Color(0.5, 0.75, 1.0))

	# Правоъгълник за избор.
	if drag_rect.size != Vector2.ZERO:
		draw_rect(drag_rect, Color(0.6, 1.0, 0.6, 0.12), true)
		draw_rect(drag_rect, Color(0.6, 1.0, 0.6, 0.9), false, 1.0)

	_text(Vector2(16, 30), "Богове на Хемус — прототип", 20, Color(1, 0.88, 0.6))
	_text(Vector2(16, 54), main.status_text(), 15)
	var res: String = main.resource_text()
	_text(Vector2(vs.x - _text_width(res, 20) - 20, 32), res, 20, Color(1, 0.92, 0.7))

	if main.placing_kind != "":
		var hint := "Ляв клик – постави (Shift – още една) · десен клик или Esc – откажи"
		if main.placing_kind == "wall":
			hint = "Влачи с левия бутон, за да начертаеш палисадата (синьото е порта; Ctrl – без порта) · десен клик или Esc – откажи"
		elif main.placing_kind == "gate":
			hint = "Посочи своя палисада – двойната порта заменя две парчета · десен клик или Esc – откажи"
		_text_center(96, hint, 16, Color(0.8, 1, 0.8))

	var sel_lines: PackedStringArray = main.selection_lines()
	for i in sel_lines.size():
		_text(Vector2(16, vs.y - 50 - (sel_lines.size() - 1 - i) * 22), sel_lines[i], 16)

	_text(Vector2(16, vs.y - 10),
		"ЛК – избор · ДК – движение / атака / събиране / строеж · Ctrl+A – армията · . – свободен работник · Delete – изтрий · F1/F2/F3 – нова игра: лесно/нормално/трудно · "
		+ "Space – камера към избраните · M – музика · WASD – камера · Q/E – въртене · колелце – мащаб",
		13, Color(0.9, 0.9, 0.9, 0.8))

	if main.alert_time > 0.0 and not main.game_over:
		var a: float = clampf(main.alert_time, 0.0, 1.0)
		var pulse := 0.75 + 0.25 * sin(main.alert_time * 8.0)
		_text_center(vs.y * 0.3, main.alert_text, 34, Color(1.0, 0.45 * pulse + 0.2, 0.3, a))

	if main.game_over:
		draw_rect(Rect2(Vector2.ZERO, vs), Color(0, 0, 0, 0.35))
		_text_center(vs.y / 2.0 - 10, main.result_text, 40, Color(1, 0.88, 0.6))
		_text_center(vs.y / 2.0 + 36, "R – нова игра", 20)
