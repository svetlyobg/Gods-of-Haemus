extends Node3D
## Дротик на пелтаст: лети по дъга към целта и нанася щета при попадение.

const Data := preload("res://scripts/game_data.gd")

var target = null
var source = null
var damage := 0.0
var target_pos := Vector3.ZERO

var _start := Vector3.ZERO
var _t := 0.0
var _dur := 0.5
var _arc := 1.0


func launch(from: Vector3, p_target, p_source, p_damage: float) -> void:
	_start = from
	global_position = from
	target = p_target
	source = p_source
	damage = p_damage
	target_pos = p_target.global_position + Vector3(0, 1.1, 0)
	var d := _start.distance_to(target_pos)
	_dur = maxf(d / 20.0, 0.15)
	_arc = d * 0.12


func _process(delta: float) -> void:
	if target != null and is_instance_valid(target) and not target.dead:
		target_pos = target.global_position + Vector3(0, 1.1, 0)
	_t += delta / _dur
	if _t >= 1.0:
		if target != null and is_instance_valid(target) and not target.dead:
			var src = null
			if source != null and is_instance_valid(source) and not source.dead:
				src = source
			target.take_damage(Data.damage_to(target, damage, true), src)
		queue_free()
		return
	var next := _start.lerp(target_pos, _t) + Vector3.UP * sin(_t * PI) * _arc
	var dir := next - global_position
	global_position = next
	if dir.length_squared() > 0.000001 and absf(dir.normalized().y) < 0.99:
		look_at(global_position + dir, Vector3.UP)
