extends Node
# Звуци. Файловете са в res://assets/sounds/ и се казват като празното място:
# chop.ogg (или .wav, .mp3). Варианти: chop_2.ogg, chop_3.ogg… играта избира случаен.
# Липсващ файл = тишина. Някои места имат резервно: ако няма pick, свири chop.

const DIR := "res://assets/sounds/"
const EXTS := ["ogg", "wav", "mp3"]

# Празни места: име -> резервно име ("" = няма).
const SLOTS := {
	"chop": "",                # работник сече дърво (и боец-работник удря)
	"pick": "chop",            # работник копае злато
	"build": "chop",           # работник строи
	"javelin": "",             # пелтаст хвърля дротик
	"arrow": "",               # стрелец (кула, Селище) пуска стрела
	"building_done": "",       # твоя сграда е готова
	"wave": "",                # врагът тръгна на вълна
	"wave_warning": "wave",    # 60 s преди вълната
	"collapse": "",            # сграда пада (руини)
	"melee": "",               # удар в близък бой (не работник)
	"death": "",               # единица умира
	"gate": "",                # портата се отваря
	"click": "",               # бутон долу
	"ack": "",                 # заповед към твоите единици
}

# Фонова музика: res://assets/music/music_1.ogg, music_2.ogg… свирят една след друга.
# M я спира и пуска (пази се в Engine meta „music_off“, т.е. и след F1/F2/F3).
const MUSIC_DIR := "res://assets/music/"
const MUSIC_DB := -10.0

const HEAR_DIST := 45.0        # по-далеч от центъра на екрана не се чува
const MAX_VOICES := 4          # еднакви звуци наведнъж
const MIN_GAP := 0.06          # s между два еднакви звука (иначе 20 сечива = шум)
const POOL := 16

var main
var _streams := {}             # име -> Array[AudioStream]
var _last := {}                # име -> време на последното пускане
var _playing := {}             # име -> брой пуснати сега
var _players: Array[AudioStreamPlayer] = []
var music: AudioStreamPlayer
var _tracks: Array = []
var _track := -1


func _ready() -> void:
	_load()
	for i in POOL:
		var p := AudioStreamPlayer.new()
		p.finished.connect(_on_finished.bind(p))
		add_child(p)
		_players.append(p)
	_load_music()


func _load_music() -> void:
	var d := DirAccess.open(MUSIC_DIR)
	if d:
		var files := []
		for raw in d.get_files():
			var f: String = raw.trim_suffix(".import").trim_suffix(".remap")
			if f.get_extension().to_lower() in EXTS and not f in files:
				files.append(f)
		files.sort()
		for f in files:
			var s = load(MUSIC_DIR + f)
			if s is AudioStream:
				_tracks.append(s)
	music = AudioStreamPlayer.new()
	music.volume_db = MUSIC_DB
	music.finished.connect(_next_track)
	add_child(music)
	if not music_off():
		_next_track()


func music_off() -> bool:
	return bool(Engine.get_meta("music_off", false))


func toggle_music() -> void:
	Engine.set_meta("music_off", not music_off())
	if music_off():
		music.stop()
	else:
		_next_track()


func _next_track() -> void:
	if _tracks.is_empty() or music_off():
		return
	_track = (_track + 1) % _tracks.size()
	music.stream = _tracks[_track]
	music.play()


func _load() -> void:
	# В изнесена игра папката съдържа chop.ogg.import вместо chop.ogg, затова се маха наставката.
	var names := {}
	var d := DirAccess.open(DIR)
	if d:
		for f in d.get_files():
			names[f.trim_suffix(".import").trim_suffix(".remap")] = true
	for f in names.keys():
		var ext: String = f.get_extension().to_lower()
		if not ext in EXTS:
			continue
		var base: String = f.get_basename()
		var slot := base
		var dash := base.rfind("_")
		if dash > 0 and base.substr(dash + 1).is_valid_int():
			slot = base.substr(0, dash)   # chop_2 -> chop
		if not SLOTS.has(slot):
			continue
		var s = load(DIR + f)
		if s is AudioStream:
			if not _streams.has(slot):
				_streams[slot] = []
			_streams[slot].append(s)


func has_sound(slot: String) -> bool:
	return _resolve(slot) != ""


func _resolve(slot: String) -> String:
	while slot != "":
		if _streams.has(slot):
			return slot
		slot = SLOTS.get(slot, "")
	return ""


# Пуска звук. at = място в света (тогава се чува само близо до екрана); без at — навсякъде.
func play(slot: String, at = null, volume_db := 0.0) -> void:
	var name := _resolve(slot)
	if name == "":
		return
	var now := Time.get_ticks_msec() / 1000.0
	if now - float(_last.get(name, -10.0)) < MIN_GAP or int(_playing.get(name, 0)) >= MAX_VOICES:
		return
	var vol := volume_db
	if at != null and main != null and main.camera != null:
		var f: Vector3 = main.camera.focus
		var d := Vector2(at.x - f.x, at.z - f.z).length()
		if d > HEAR_DIST:
			return
		vol += linear_to_db(lerpf(1.0, 0.15, d / HEAR_DIST))
	for p in _players:
		if not p.playing:
			var list: Array = _streams[name]
			p.stream = list[randi() % list.size()]
			p.volume_db = vol
			p.pitch_scale = randf_range(0.93, 1.07)
			p.set_meta("slot", name)
			p.play()
			_last[name] = now
			_playing[name] = int(_playing.get(name, 0)) + 1
			return


func _on_finished(p: AudioStreamPlayer) -> void:
	var name: String = p.get_meta("slot", "")
	if _playing.has(name):
		_playing[name] = maxi(int(_playing[name]) - 1, 0)
