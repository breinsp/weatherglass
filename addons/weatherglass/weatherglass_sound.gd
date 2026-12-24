class_name WeatherglassSound
extends Node
## The sound of rain and thunder. [Weatherglass] makes and drives it.
##
## Rain is three loops that fade into each other: single drops, a roar, and drumming on a roof. Thunder comes as late as
## sound is slow, from where the lightning was, with one of nine sounds that fits the distance.

const SPEED_OF_SOUND := 340.0
## Thunder is not heard from farther away.
const EARSHOT := 16000.0
const FOLDER := "res://addons/weatherglass/sounds/"
# Up to which distance each sound of thunder is used.
const _THUNDER := {near = 1300.0, middle = 3500.0, far = INF}
const _VOICES := 4
const _FULL := 800.0 # as loud as it gets from here on
const _SILENT := 0.0005

var rain_volume := 1.0
var thunder_volume := 1.0
var bus := &"Master"

var _loops := {}
var _voices: Array[AudioStreamPlayer3D] = []
var _coming: Array[Dictionary] = []
var _cover := 0.0
var _last := {}


func _ready() -> void:
	for sound: String in ["rain", "downpour", "roof"]:
		var stream := _load(sound)
		if stream is AudioStreamOggVorbis:
			stream.loop = true
		var player := AudioStreamPlayer.new()
		player.stream = stream
		add_child(player)
		_loops[sound] = player
	for i in _VOICES:
		var voice := AudioStreamPlayer3D.new()
		# How loud it is, is worked out here. Godot only says from which side it comes.
		voice.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
		voice.attenuation_filter_cutoff_hz = 600.0
		voice.attenuation_filter_db = 0.0
		voice.panning_strength = 0.6
		add_child(voice)
		_voices.append(voice)


## Moves everything on by [param delta] seconds. [param rain] is how hard it rains, [param cover] how much of a roof
## there is above the listener, both from 0 to 1.
func hear(rain: float, cover: float, delta: float) -> void:
	_cover = move_toward(_cover, cover, delta * 2.0)
	var levels := levels_of(rain, _cover)
	for sound: String in _loops:
		var player: AudioStreamPlayer = _loops[sound]
		var level: float = levels[sound] * rain_volume
		player.bus = bus
		player.volume_db = linear_to_db(maxf(level, _SILENT))
		if level > _SILENT and not player.playing and player.stream:
			player.play(randf() * player.stream.get_length())
		elif level <= _SILENT and player.playing:
			player.stop()

	for i in range(_coming.size() - 1, -1, -1):
		_coming[i].wait -= delta
		if _coming[i].wait <= 0.0:
			_play(_coming[i])
			_coming.remove_at(i)


## Lets it thunder from [param position], [param distance] meters away, as soon as the sound is here.
func thunder(position: Vector3, distance: float) -> void:
	if distance < EARSHOT and thunder_volume > 0.0:
		_coming.append({position = position, distance = distance, wait = distance / SPEED_OF_SOUND})


## How loud each loop is, from 0 to 1.
static func levels_of(rain: float, cover: float) -> Dictionary:
	var loud := sqrt(clampf(rain, 0.0, 1.0))
	var heavy := smoothstep(0.35, 1.0, rain)
	# As power, not as height of the wave, so that it does not get quieter half way.
	var outside := loud * sqrt(1.0 - 0.96 * cover)
	return {
		rain = outside * sqrt(1.0 - 0.75 * heavy) * 0.4,
		downpour = outside * sqrt(heavy) * 0.63,
		roof = loud * sqrt(cover) * lerpf(0.28, 0.5, heavy),
	}


## How much quieter thunder is that is [param distance] meters away, in decibels.
static func thunder_db(distance: float) -> float:
	return -4.5 * log(maxf(distance / _FULL, 1.0)) / log(2.0)


## Which kind of thunder one hears from [param distance] meters away.
static func thunder_kind(distance: float) -> String:
	for kind: String in _THUNDER:
		if distance <= _THUNDER[kind]:
			return kind
	return "far"


func _play(strike: Dictionary) -> void:
	# One that is silent, or else the one that has played longest.
	var voice := _voices[0]
	for other in _voices:
		if not other.playing:
			voice = other
			break
		if other.get_playback_position() > voice.get_playback_position():
			voice = other
	var kind := thunder_kind(strike.distance)
	# Never the same one twice in a row.
	var number := (int(_last.get(kind, randi() % 3)) + 1 + randi() % 2) % 3
	_last[kind] = number
	voice.stream = _load("thunder_%s_%d" % [kind, number + 1])
	if voice.stream == null:
		return
	voice.bus = bus
	voice.global_position = strike.position
	voice.pitch_scale = randf_range(0.88, 1.1)
	voice.volume_db = thunder_db(strike.distance) + linear_to_db(thunder_volume) - 4.0 * _cover
	voice.attenuation_filter_db = -14.0 * _cover # dull, from indoors
	voice.play()


# The weather goes on without a sound that somebody has left out.
static func _load(sound: String) -> AudioStream:
	var path := FOLDER + sound + ".ogg"
	return load(path) if ResourceLoader.exists(path) else null
