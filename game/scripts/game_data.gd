extends RefCounted
## Стойностите на единиците, сградите и ресурсите. Балансът на играта се сменя тук.

const POP_CAP := 50
const START_RESOURCES := {"wood": 200, "gold": 200}

# Трудност. Сменя се в играта с F1/F2/F3 (новата игра я запомня).
# На „Лесно“ играчът има повече ресурси и по-здрави сгради, а врагът
# събира по-бавно, има по-малко работници, напада по-късно и с по-големи вълни.
const DIFFICULTIES := {
	"easy": {
		"name": "Лесно", "player_res": {"wood": 500, "gold": 400}, "ai_res": {"wood": 150, "gold": 100},
		"ai_gather": 0.6, "ai_workers": 6, "wave_start": 8, "wave_step": 3,
		"ai_free_barracks": false, "player_building_hp": 1.5, "first_wave": 1200.0,
	},
	"normal": {
		"name": "Нормално", "player_res": {"wood": 300, "gold": 250}, "ai_res": {"wood": 200, "gold": 200},
		"ai_gather": 0.85, "ai_workers": 9, "wave_start": 6, "wave_step": 2,
		"ai_free_barracks": false, "player_building_hp": 1.2, "first_wave": 900.0,
	},
	"hard": {
		"name": "Трудно", "player_res": {"wood": 200, "gold": 200}, "ai_res": {"wood": 250, "gold": 250},
		"ai_gather": 1.0, "ai_workers": 12, "wave_start": 6, "wave_step": 2,
		"ai_free_barracks": true, "player_building_hp": 1.0, "first_wave": 600.0,
	},
}


static func difficulty() -> String:
	# Пази се в Engine, за да оцелее при презареждане на сцената.
	return Engine.get_meta("difficulty", "easy")


static func set_difficulty(d: String) -> void:
	Engine.set_meta("difficulty", d)


static func diff() -> Dictionary:
	return DIFFICULTIES[difficulty()]
const RES_ORDER := ["wood", "gold"]
const RES_NAMES := {"wood": "Дърво", "gold": "Злато"}
const RES_SHORT := {"wood": "Д", "gold": "З"}

# model "" = сива фигура от примитиви (още няма модел в Blender).
const UNIT_TYPES := {
	"worker": {
		"name": "Работник", "model": "res://assets/units/worker.glb",
		"hp": 40.0, "speed": 4.5, "range": 0.4, "damage": 3.0, "cooldown": 1.2,
		"aggro": 0.0, "heal": 0.0, "ranged": false, "worker": true, "radius": 0.4, "bar": 2.0,
		"cost": {"gold": 50}, "time": 10.0,
	},
	"peltast": {
		"name": "Пелтаст", "model": "res://assets/units/peltast.glb",
		"hp": 70.0, "speed": 4.2, "range": 9.0, "damage": 9.0, "cooldown": 1.6,
		"aggro": 11.0, "heal": 0.0, "ranged": true, "worker": false, "radius": 0.45, "bar": 2.4,
		"cost": {"wood": 40, "gold": 25}, "time": 12.0,
	},
	"horseman": {
		"name": "Конник", "model": "res://assets/units/horseman.glb",
		"hp": 130.0, "speed": 7.5, "range": 0.6, "damage": 14.0, "cooldown": 1.1,
		"aggro": 11.0, "heal": 0.0, "ranged": false, "worker": false, "radius": 0.95, "bar": 3.0,
		"cost": {"wood": 60, "gold": 75}, "time": 18.0,
	},
	"singer": {
		"name": "Орфически певец", "model": "res://assets/units/singer.glb",
		"hp": 45.0, "speed": 4.0, "range": 6.0, "damage": 0.0, "cooldown": 1.5,
		"aggro": 12.0, "heal": 9.0, "ranged": false, "worker": false, "radius": 0.45, "bar": 2.3,
		"cost": {"gold": 80}, "time": 16.0,
	},
}

const BUILDING_TYPES := {
	"town": {
		"name": "Селище", "hp": 1500.0, "size": 6.0, "height": 4.0, "radius": 3.8,
		"time": 60.0, "cost": {"wood": 300, "gold": 200}, "trains": ["worker"], "dropoff": true,
		"attack": {"range": 12.0, "damage": 5.0, "cooldown": 2.4},   # двама стрелци при нападение
	},
	"storehouse": {
		"name": "Склад", "hp": 400.0, "size": 3.0, "height": 2.4, "radius": 2.0,
		"time": 15.0, "cost": {"wood": 75}, "trains": [], "dropoff": true,
	},
	"barracks": {
		"name": "Казарма", "hp": 800.0, "size": 5.0, "height": 3.2, "radius": 3.2,
		"time": 30.0, "cost": {"wood": 150}, "trains": ["peltast", "horseman"], "dropoff": false,
	},
	"shrine": {
		"name": "Светилище", "hp": 600.0, "size": 4.5, "height": 3.0, "radius": 2.8,
		"time": 30.0, "cost": {"wood": 100, "gold": 80}, "trains": ["singer"], "dropoff": false,
	},
	# Палисадата се чертае с влачене: всяко парче е 2 м.
	"wall": {
		"name": "Палисада", "hp": 300.0, "size": 2.0, "depth": 0.5, "height": 2.2, "radius": 1.0,
		"time": 4.0, "cost": {"wood": 6}, "trains": [], "dropoff": false, "flag": false,
	},
	# Стълб в краищата и ъглите на палисадата. Слага се сам и е безплатен.
	"post": {
		"name": "Стълб", "hp": 300.0, "size": 0.7, "height": 2.7, "radius": 0.5,
		"time": 2.0, "cost": {}, "trains": [], "dropoff": false, "flag": false,
	},
	# Двойна порта (4 м). Слага се сама в средата на дълга палисада или ръчно
	# върху две парчета палисада. Своите минават, враговете – не.
	"gate": {
		"name": "Порта", "hp": 600.0, "size": 4.0, "depth": 0.6, "height": 3.0, "radius": 2.0,
		"time": 10.0, "cost": {"wood": 30}, "trains": [], "dropoff": false, "flag": false, "gate": true,
	},
	"tower": {
		"name": "Кула", "hp": 500.0, "size": 2.6, "height": 6.0, "radius": 1.6,
		"time": 25.0, "cost": {"wood": 100, "gold": 40}, "trains": [], "dropoff": false,
		"attack": {"range": 13.0, "damage": 7.0, "cooldown": 1.4},
	},
}

# Тези сгради могат да стоят плътно една до друга.
const WALL_KINDS := ["wall", "post", "gate", "tower"]

# Стените (палисада, стълб, порта, кула) поемат само част от щетата на войниците:
# дротик или стрела почти не вреди на дървото, брадва и меч – малко повече.
const WALL_DAMAGE_RANGED := 0.15
const WALL_DAMAGE_MELEE := 0.4

# Какво може да строи работникът (Селището засега не е в менюто).
const BUILD_MENU := ["storehouse", "barracks", "shrine", "wall", "gate", "tower"]


# Материалът в моделите от Blender, който се боядисва в цвета на отбора.
const TEAM_MATERIAL := "Thr_Team"
static var _team_mats := {}


static func paint_team(root: Node, color: Color) -> void:
	# Сменя „Thr_Team“ с копие в цвета на отбора (едно копие на материал и цвят).
	if root is MeshInstance3D and root.mesh != null:
		var mi := root as MeshInstance3D
		for i in mi.mesh.get_surface_count():
			var m := mi.get_active_material(i)
			if m is BaseMaterial3D and m.resource_name == TEAM_MATERIAL:
				var key := "%d_%s" % [m.get_instance_id(), color.to_html()]
				if not _team_mats.has(key):
					var d: BaseMaterial3D = m.duplicate()
					d.albedo_color = color
					_team_mats[key] = d
				mi.set_surface_override_material(i, _team_mats[key])
	for c in root.get_children():
		paint_team(c, color)


static func damage_to(target, amount: float, ranged: bool) -> float:
	# Щета след намалението по стените (за всичко друго е пълна).
	if target.is_in_group("buildings") and target.kind in WALL_KINDS:
		return amount * (WALL_DAMAGE_RANGED if ranged else WALL_DAMAGE_MELEE)
	return amount


static func cost_text(cost: Dictionary) -> String:
	var parts := PackedStringArray()
	for k in RES_ORDER:
		if cost.has(k):
			parts.append("%d %s" % [cost[k], RES_SHORT[k]])
	if parts.is_empty():
		return "безплатно"
	return ", ".join(parts)
