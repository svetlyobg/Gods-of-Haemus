extends Control
## Миникарта: цялата карта отгоре (север = -Z е горе).
## Гора и жили се прерисуват в картинка на всяка секунда, а сградите,
## единиците и рамката на камерата – на всеки кадър.
## Ляв клик / влачене мести камерата, десен клик праща избраните натам,
## колелцето приближава камерата.

const HALF := 48.0                 # картата е от -48 до 48 м
const SIZE := 200.0                # размер на екрана, px
const TEAM_COLORS := [Color(0.3, 0.6, 1.0), Color(0.95, 0.25, 0.2)]
const GROUND := Color("6f9a52")
const TREE := Color("2e5228")
const GOLD := Color("e0b43a")

var main = null

var _img: Image
var _tex: ImageTexture
var _refresh := 0.0
var _dragging := false


func _ready() -> void:
	custom_minimum_size = Vector2(SIZE, SIZE)
	size = Vector2(SIZE, SIZE)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_img = Image.create(int(HALF * 2), int(HALF * 2), false, Image.FORMAT_RGB8)
	_tex = ImageTexture.create_from_image(_img)


func _process(delta: float) -> void:
	_refresh -= delta
	if _refresh <= 0.0:
		_refresh = 1.0
		_paint_terrain()
	queue_redraw()


func _paint_terrain() -> void:
	# 1 пиксел = 1 м: тревата, реката, скалите, дърветата и златните жили.
	_img.fill(GROUND)
	# Реката, бродовете, мостът и скалите (от terrain.gd).
	for c in main.terrain.paint:
		var px: int = c.x + int(HALF)
		var pz: int = c.y + int(HALF)
		if px >= 0 and pz >= 0 and px < _img.get_width() and pz < _img.get_height():
			_img.set_pixel(px, pz, main.terrain.paint[c])
	for r in get_tree().get_nodes_in_group("resources"):
		var p: Vector3 = r.global_position
		var col := TREE if r.kind == "wood" else GOLD
		var rad: int = 1 if r.kind == "wood" else 2
		var cx := int(p.x + HALF)
		var cz := int(p.z + HALF)
		for dx in range(-rad, rad + 1):
			for dz in range(-rad, rad + 1):
				if dx * dx + dz * dz > rad * rad + 1:
					continue
				var x := cx + dx
				var z := cz + dz
				if x >= 0 and z >= 0 and x < _img.get_width() and z < _img.get_height():
					_img.set_pixel(x, z, col)
	_tex.update(_img)


func to_map(p: Vector3) -> Vector2:
	return Vector2((p.x + HALF) / (HALF * 2.0), (p.z + HALF) / (HALF * 2.0)) * SIZE


func to_world(m: Vector2) -> Vector3:
	var f := (m / SIZE).clamp(Vector2.ZERO, Vector2.ONE)
	return Vector3(f.x * HALF * 2.0 - HALF, 0, f.y * HALF * 2.0 - HALF)


func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, Vector2(SIZE, SIZE))
	draw_rect(rect.grow(3), Color(0.1, 0.08, 0.05, 0.9))
	draw_texture_rect(_tex, rect, false)
	if main == null:
		return

	# Сгради: истинският им отпечатък (палисадата е тясна и дълга, може и завъртяна).
	for b in get_tree().get_nodes_in_group("buildings"):
		var he: Vector2 = b.footprint()
		var xf: Transform3D = b.global_transform
		var pts := PackedVector2Array()
		for c in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			pts.append(to_map(xf * Vector3(c.x * he.x, 0, c.y * he.y)))
		var col: Color = TEAM_COLORS[b.team]
		if not b.complete:
			col = col.lerp(Color.WHITE, 0.45)
		if b.selected:
			col = Color(1, 1, 0.7)
		draw_colored_polygon(pts, col)

	# Единици: точки, избраните са светли.
	for u in get_tree().get_nodes_in_group("units"):
		var m := to_map(u.global_position)
		var c: Color = Color(1, 1, 0.75) if u.selected else TEAM_COLORS[u.team]
		draw_rect(Rect2(m - Vector2(1.5, 1.5), Vector2(3, 3)), c)

	# Какво вижда камерата: четирите ъгъла на екрана върху земята.
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam:
		var vs := get_viewport_rect().size
		var poly := PackedVector2Array()
		for s in [Vector2(0, 0), Vector2(vs.x, 0), vs, Vector2(0, vs.y)]:
			var o := cam.project_ray_origin(s)
			var d := cam.project_ray_normal(s)
			if d.y >= -0.01:
				d.y = -0.01
			var g := o + d * (-o.y / d.y)
			poly.append(to_map(g).clamp(Vector2.ZERO, Vector2(SIZE, SIZE)))
		poly.append(poly[0])
		draw_polyline(poly, Color(1, 1, 1, 0.9), 1.0)
	draw_rect(rect, Color(0.85, 0.7, 0.45), false, 2.0)


func _gui_input(event: InputEvent) -> void:
	if main == null:
		return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			_dragging = event.pressed
			if event.pressed:
				main.camera.center_on(to_world(event.position))
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			main.order_to_point(to_world(event.position))
		elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			# Колелцето над картата приближава камерата, както навсякъде другаде.
			main.camera.zoom(-1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1)
		accept_event()
	elif event is InputEventMouseMotion and _dragging:
		main.camera.center_on(to_world(event.position))
		accept_event()
