extends Camera3D
## RTS камера: WASD / стрелки / край на екрана – местене,
## Q / E – въртене, колелце – приближаване.

const PITCH := deg_to_rad(45.0)
const BOUNDS := 45.0
const EDGE := 8.0

var focus := Vector3(0, 0, 16)
var dist := 30.0
var yaw := 0.0


func _ready() -> void:
	fov = 50.0
	far = 300.0
	_apply()


func _process(delta: float) -> void:
	var mv := Vector2.ZERO
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		mv.y -= 1
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		mv.y += 1
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		mv.x -= 1
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		mv.x += 1

	if get_window().has_focus():
		var mp := get_viewport().get_mouse_position()
		var vs := get_viewport().get_visible_rect().size
		if mp.x >= 0 and mp.y >= 0 and mp.x <= vs.x and mp.y <= vs.y:
			if mp.x < EDGE:
				mv.x -= 1
			elif mp.x > vs.x - EDGE:
				mv.x += 1
			if mp.y < EDGE:
				mv.y -= 1
			elif mp.y > vs.y - EDGE:
				mv.y += 1

	if Input.is_key_pressed(KEY_Q):
		yaw += delta * 1.6
	if Input.is_key_pressed(KEY_E):
		yaw -= delta * 1.6

	var fwd := Vector3(-sin(yaw), 0, -cos(yaw))
	var right := Vector3(cos(yaw), 0, -sin(yaw))
	if mv != Vector2.ZERO:
		mv = mv.normalized()
		focus += (right * mv.x - fwd * mv.y) * dist * 0.9 * delta
		focus.x = clampf(focus.x, -BOUNDS, BOUNDS)
		focus.z = clampf(focus.z, -BOUNDS, BOUNDS)
	_apply()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom(-1)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom(1)


func zoom(dir: int) -> void:
	# dir < 0 – по-близо, dir > 0 – по-далеч (колелцето, и над миникартата).
	if dir < 0:
		dist = maxf(dist * 0.9, 12.0)
	else:
		dist = minf(dist * 1.1, 60.0)


func center_on(pos: Vector3) -> void:
	focus = Vector3(pos.x, 0, pos.z)


func _apply() -> void:
	var back := Vector3(sin(yaw), 0, cos(yaw))
	global_position = focus + back * cos(PITCH) * dist + Vector3.UP * sin(PITCH) * dist
	look_at(focus, Vector3.UP)
