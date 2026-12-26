@tool
@icon("weatherglass.svg")
class_name Weatherglass
extends Node
## Sky and weather: day and night, volumetric clouds with shadows, fog, rain, snow, lightning and thunder.
##
## Add this node to a scene. It uses the scene's [WorldEnvironment] and [DirectionalLight3D] and makes its
## own where there is none. The clouds and the fog need the Forward+ renderer.

## Lightning struck. The thunder follows by itself, see [member thunder_volume].
signal lightning_struck(position: Vector3, distance: float)
## The sky begins to change to another weather.
signal weather_changing(next: WeatherglassWeather, seconds: float)

## Trade between looks and speed.
enum Quality {
	LOW, ## Clouds at a third of the resolution, with few steps.
	MEDIUM, ## Clouds at half the resolution.
	HIGH, ## Clouds at half the resolution, with more steps.
	ULTRA, ## Clouds at full resolution. For pictures, not for playing.
}

## The weather now. Setting it changes the sky at once; see [method change_weather] for a slow change.
@export var weather: WeatherglassWeather:
	set(value):
		weather = value
		_from = null
@export var quality := Quality.MEDIUM

@export_group("Time")
## Hours since midnight.
@export_range(0.0, 24.0, 0.01, "suffix:h") var time_of_day := 10.0
## How many minutes a day and a night take together. 0 stops the time.
@export_range(0.0, 1440.0, 0.1, "or_greater", "suffix:min") var day_minutes := 0.0
@export_range(-90.0, 90.0, 0.1, "degrees") var latitude := 47.0
## How high the sun stands: 23.4 at the start of summer, -23.4 at the start of winter.
@export_range(-23.4, 23.4, 0.1, "degrees") var season := 12.0

@export_group("Forecast")
## The sky moves between these by itself. Leave it empty to decide in a script.
@export var forecast: Array[WeatherglassWeather] = []
## How long one weather lasts.
@export_range(0.1, 120.0, 0.1, "or_greater", "suffix:min") var forecast_minutes := 6.0
## How long the change to the next one takes.
@export_range(0.05, 60.0, 0.05, "or_greater", "suffix:min") var change_minutes := 1.5

@export_group("Light")
## The light that is the sun by day and the moon by night. If empty, the first [DirectionalLight3D] of the scene.
@export var light: DirectionalLight3D
## Where the sky and the clouds go. If empty, the first [WorldEnvironment] of the scene.
@export var world_environment: WorldEnvironment
@export_range(0.0, 10.0, 0.01) var sun_energy := 2.6
@export_range(0.0, 2.0, 0.001) var moon_energy := 0.16
@export var moon_color := Color(0.72, 0.82, 1.0)
@export_range(0.0, 4.0, 0.01) var stars := 1.0
## How bright the edge of a cloud in front of the sun is.
@export_range(0.0, 0.95, 0.01) var silver_lining := 0.72

## How strong the god rays are: light between the shadows of clouds, and around whatever stands in front of the sun.
## 0 turns them off and saves their time.
@export_range(0.0, 3.0, 0.01) var god_rays := 1.0

@export_group("Shadows of clouds", "shadow_")
## How dark the ground under a cloud gets. 0 turns the shadows off and saves their time.
@export_range(0.0, 1.0, 0.01) var shadow_strength := 0.7
## Width of the area around the camera that has shadows.
@export_range(1000.0, 64000.0, 100.0, "or_greater", "suffix:m") var shadow_width := 24000.0

@export_group("Wind and rain")
## Where the wind blows to: 0 is +X, 90 is +Z.
@export_range(0.0, 360.0, 0.1, "degrees") var wind_direction := 25.0
## Physics layers that keep rain and snow out.
@export_flags_3d_physics var shelter_mask := 1

@export_group("Sound")
## How loud the rain is. 0 turns it off.
@export_range(0.0, 2.0, 0.01) var rain_volume := 1.0
## How loud thunder is. 0 turns it off, for a game that plays its own at [signal lightning_struck].
@export_range(0.0, 2.0, 0.01) var thunder_volume := 1.0
## The audio bus that rain and thunder play on.
@export var sound_bus := &"Master"

@export_group("Dimensions")
## Height at which the fog is thickest.
@export_range(-1000.0, 5000.0, 0.1, "or_greater", "or_less", "suffix:m") var sea_level := 0.0
## Size of the pattern of clouds and gaps before it repeats.
@export_range(5000.0, 200000.0, 100.0, "suffix:m") var weather_size := 48000.0
## Size of the billows' texture before it repeats.
@export_range(1000.0, 40000.0, 10.0, "suffix:m") var shape_size := 7200.0
## Size of the wisps' texture before it repeats.
@export_range(100.0, 5000.0, 1.0, "suffix:m") var detail_size := 900.0
## Clouds are drawn up to here.
@export_range(5000.0, 200000.0, 100.0, "suffix:m") var max_distance := 60000.0
## Clouds this far away have mostly sunk into the sky.
@export_range(5000.0, 200000.0, 100.0, "suffix:m") var haze_distance := 40000.0
## Radius of the curve on which the clouds go down to the horizon.
@export_range(100000.0, 10000000.0, 1000.0, "suffix:m") var planet_radius := 6360000.0

## How wet the ground is, 0 to 1. Rises in the rain and dries afterwards. Give it to your materials.
var wetness := 0.0
## Towards the sun.
var sun_direction := Vector3.UP
## Towards the moon.
var moon_direction := Vector3.DOWN

# How far coverage, density, tallness, bottom and top may move before the light is worked out again. Steps too small to see.
const _CLOUD_STEPS: Array[float] = [0.005, 0.0005, 0.01, 20.0, 40.0]
const _SKY := preload("shaders/sky.gdshader")
const _NIGHT_GLOW := Vector3(0.004, 0.007, 0.015)
# Light that reaches the ground after the sun has set, scattered more than once high up in the air.
const _TWILIGHT_GLOW := Vector3(0.050, 0.066, 0.105)
# Divisor of the resolution, steps, steps to the sun.
const _STEPS := {
	Quality.LOW: [3, 48, 4, 12],
	Quality.MEDIUM: [2, 80, 5, 20],
	Quality.HIGH: [2, 128, 7, 28],
	Quality.ULTRA: [1, 200, 10, 40],
}

var _effect: WeatherglassEffect
var _rain: WeatherglassPrecipitation
var _sound: WeatherglassSound
var _compositor: Compositor
var _environment: WorldEnvironment
var _own_compositor := false
var _light: DirectionalLight3D

var _now: WeatherglassWeather
var _from: WeatherglassWeather
var _change_time := 0.0
var _change_length := 0.0
var _until_next := -1.0

# Floats of a script have 64 bits, so the wind can blow for weeks.
var _wind_x := 0.0
var _wind_z := 0.0
var _rise := 0.0
var _flash_age := 10.0
var _flash_at := Vector3.ZERO

# Colors of the light, worked out again when the sun or the weather has moved a little.
var _lit_sun := Vector3.ZERO
var _lit_altitude := 0.0
var _lit_clouds := PackedFloat32Array()
var _cloud_sun := Vector3.ZERO
var _cloud_sun_direction := Vector3.UP
var _sky_light := Vector3.ZERO
var _ground_light := Vector3.ZERO
var _fog_light := Vector3.ZERO
var _rain_light := Vector3.ZERO
var _overcast := 0.0
var _shadow_share := 1.0


func _enter_tree() -> void:
	_effect = WeatherglassEffect.new()
	_rain = WeatherglassPrecipitation.new()
	add_child(_rain, false, Node.INTERNAL_MODE_BACK)
	if not Engine.is_editor_hint():
		_sound = WeatherglassSound.new()
		add_child(_sound, false, Node.INTERNAL_MODE_BACK)
	_lit_clouds.clear()


func _exit_tree() -> void:
	_detach()
	_effect = null
	_rain.queue_free()
	if _sound:
		_sound.queue_free()
		_sound = null


func _notification(what: int) -> void:
	# The effect belongs to this node and must not be saved with the scene.
	if what == NOTIFICATION_EDITOR_PRE_SAVE:
		_detach()


func _process(delta: float) -> void:
	_find_scene()
	_attach()
	if not Engine.is_editor_hint():
		if day_minutes > 0.0:
			time_of_day = fposmod(time_of_day + delta * 24.0 / (day_minutes * 60.0), 24.0)
		_follow_forecast(delta)
	_change_time += delta
	if weather == null:
		_now = WeatherglassWeather.new()
	elif _from and _change_time < _change_length:
		_now = _from.blended(weather, smoothstep(0.0, 1.0, _change_time / _change_length))
	else:
		_from = null
		_now = weather

	_blow(delta)
	_place_sun_and_moon()
	_update_light()
	_strike(delta)
	var rains := _now.precipitation * (1.0 - _now.snow)
	wetness = clampf(wetness + delta * (rains / 25.0 if rains > 0.02 else -1.0 / 150.0), 0.0, 1.0)
	_rain.shelter_mask = shelter_mask
	_rain.fall(_now.precipitation, _now.snow, _wind(), _color(_rain_light), delta)
	if _sound:
		_sound.rain_volume = rain_volume
		_sound.thunder_volume = thunder_volume
		_sound.bus = sound_bus
		_sound.hear(rains, _rain.cover(), delta)
	_effect.set_settings(_settings())


## Moves from the present weather to [param next] over [param seconds].
func change_weather(next: WeatherglassWeather, seconds: float) -> void:
	var from := get_current_weather()
	weather = next
	if seconds > 0.0 and from:
		_from = from.blended(from, 0.0)
		_change_time = 0.0
		_change_length = seconds
	weather_changing.emit(next, seconds)


## The weather at this moment, also while it changes.
func get_current_weather() -> WeatherglassWeather:
	return _now if _now else weather


## Lets [param seconds] of wind blow at once.
func skip(seconds: float) -> void:
	_blow(seconds)


## Lets lightning strike in the clouds at a place.
func strike(position: Vector3) -> void:
	_flash_at = position
	_flash_age = 0.0
	var camera := get_viewport().get_camera_3d()
	if _sound and camera:
		_sound.thunder_volume = thunder_volume
		# The channel comes down to the ground, and one hears the nearest part of it first.
		var ear := camera.global_position
		var foot := Vector3(position.x, minf(sea_level, position.y), position.z)
		_sound.thunder(position, ear.distance_to(Geometry3D.get_closest_point_to_segment(ear, foot, position)))
	lightning_struck.emit(position, camera.global_position.distance_to(position) if camera else 0.0)


## Everything that decides how the sky looks, for a server to send or a game to save.
func get_state() -> Dictionary:
	var state := {
		time = time_of_day,
		wind = PackedFloat64Array([_wind_x, _wind_z, _rise]),
		weather = weather.packed() if weather else PackedFloat32Array(),
		wetness = wetness,
	}
	if _from:
		state.from = _from.packed()
		state.change = PackedFloat32Array([_change_time, _change_length])
	return state


## Takes over what [method get_state] gave on another machine.
func set_state(state: Dictionary) -> void:
	time_of_day = state.time
	_wind_x = state.wind[0]
	_wind_z = state.wind[1]
	_rise = state.wind[2]
	wetness = state.wetness
	if not weather or weather.packed() != state.weather:
		weather = WeatherglassWeather.unpacked(state.weather)
	_from = null
	if state.has("from"):
		_from = WeatherglassWeather.unpacked(state.from)
		_change_time = state.change[0]
		_change_length = state.change[1]


## The effect that draws clouds and fog. Set its [member WeatherglassEffect.measure] for GPU times.
func get_effect() -> WeatherglassEffect:
	return _effect


func _get_configuration_warnings() -> PackedStringArray:
	if RenderingServer.get_current_rendering_method() != "forward_plus":
		return ["Clouds and fog need the Forward+ renderer."]
	return []


# --- The scene ---

func _find_scene() -> void:
	if is_instance_valid(world_environment):
		if _environment != world_environment:
			_detach()
			_environment = world_environment
			_lit_clouds.clear()
	elif not is_instance_valid(_environment) or not _environment.is_inside_tree():
		_environment = _find("WorldEnvironment") as WorldEnvironment
		if _environment == null:
			_environment = _make_environment()
		_lit_clouds.clear()
	if is_instance_valid(light):
		_light = light
	elif not is_instance_valid(_light) or not _light.is_inside_tree():
		_light = _find("DirectionalLight3D") as DirectionalLight3D
		if _light == null:
			_light = DirectionalLight3D.new()
			_light.shadow_enabled = true
			_light.directional_shadow_max_distance = 300.0
			add_child(_light, false, Node.INTERNAL_MODE_BACK)
		_lit_clouds.clear()


func _find(type: String) -> Node:
	var root: Node = get_tree().edited_scene_root if Engine.is_editor_hint() else get_tree().root
	if root == null:
		return null
	if root.is_class(type):
		return root
	var found := root.find_children("*", type, true, false)
	return found[0] if found else null


func _make_environment() -> WorldEnvironment:
	var material := ShaderMaterial.new()
	material.shader = _SKY
	var sky := Sky.new()
	sky.sky_material = material
	sky.process_mode = Sky.PROCESS_MODE_REALTIME
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.tonemap_mode = Environment.TONE_MAPPER_AGX
	var node := WorldEnvironment.new()
	node.environment = environment
	add_child(node, false, Node.INTERNAL_MODE_BACK)
	return node


func _attach() -> void:
	# A camera's own compositor replaces the one of the environment.
	var camera := get_viewport().get_camera_3d() if not Engine.is_editor_hint() else null
	var wanted: Compositor = camera.compositor if camera and camera.compositor else _environment.compositor
	if wanted and wanted == _compositor:
		return
	_detach()
	if wanted == null:
		wanted = Compositor.new()
		_environment.compositor = wanted
		_own_compositor = true
	_compositor = wanted
	var effects := _compositor.compositor_effects
	effects.append(_effect)
	_compositor.compositor_effects = effects


func _detach() -> void:
	if _compositor:
		var effects := _compositor.compositor_effects
		effects.erase(_effect)
		_compositor.compositor_effects = effects
	if _own_compositor and is_instance_valid(_environment):
		_environment.compositor = null
	_own_compositor = false
	_compositor = null


# --- Time, wind, lightning ---

func _follow_forecast(delta: float) -> void:
	if forecast.is_empty():
		return
	if _until_next < 0.0:
		_until_next = forecast_minutes * 60.0
	_until_next -= delta
	if _until_next <= 0.0:
		var others := forecast.filter(func(w: WeatherglassWeather) -> bool: return w != weather)
		if not others.is_empty():
			change_weather(others.pick_random(), change_minutes * 60.0)
		_until_next = (forecast_minutes + change_minutes) * 60.0


func _wind() -> Vector3:
	var present := get_current_weather() # there is no _now before the first frame
	var speed := present.wind_speed if present else 0.0
	var angle := deg_to_rad(wind_direction)
	return Vector3(cos(angle), 0.0, sin(angle)) * speed


func _blow(seconds: float) -> void:
	var wind := _wind()
	# It blows harder up there.
	_wind_x += wind.x * 1.5 * seconds
	_wind_z += wind.z * 1.5 * seconds
	_rise += seconds * 1.2


func _strike(delta: float) -> void:
	_flash_age += delta
	if Engine.is_editor_hint() or randf() >= _now.lightning / 60.0 * delta:
		return
	var camera := get_viewport().get_camera_3d()
	if camera:
		var away := Vector2.from_angle(randf() * TAU) * lerpf(800.0, 9000.0, sqrt(randf()))
		var height := _now.bottom + (_now.top - _now.bottom) * randf_range(0.1, 0.35)
		strike(Vector3(camera.global_position.x + away.x, height, camera.global_position.z + away.y))


# Two or three strokes, and a glow that dies away.
func _flash() -> float:
	var t := _flash_age
	if t > 0.8:
		return 0.0
	var strokes := exp(-t * 22.0) + 0.8 * exp(-absf(t - 0.14) * 30.0) + 0.45 * exp(-absf(t - 0.31) * 18.0)
	return strokes * (1.0 - smoothstep(0.5, 0.8, t))


func _place_sun_and_moon() -> void:
	sun_direction = _on_sky(time_of_day, season)
	# A full moon: opposite the sun.
	moon_direction = _on_sky(time_of_day + 12.0, -season * 0.6)


func _on_sky(hour: float, declination: float) -> Vector3:
	var h := (hour - 12.0) / 12.0 * PI
	var l := deg_to_rad(latitude)
	var d := deg_to_rad(declination)
	var up := sin(l) * sin(d) + cos(l) * cos(d) * cos(h)
	var east := -cos(d) * sin(h)
	var north := cos(l) * sin(d) - sin(l) * cos(d) * cos(h)
	return Vector3(east, up, -north).normalized()


# --- Light ---

func _update_light() -> void:
	# Of the weather only the clouds matter here. A change of weather may take minutes, and the sky's reflections would
	# never be done if they began anew with every frame of it.
	var clouds := PackedFloat32Array([_now.coverage, _now.density, _now.tallness, _now.bottom, _now.top])
	# In kilometers, and in steps: every change makes Godot draw the sky's reflections again.
	var camera := get_viewport().get_camera_3d()
	var altitude := snappedf(clampf((camera.global_position.y - sea_level) * 0.001, 0.0, 30.0), 0.1) if camera else 0.0
	# A thirtieth of a degree, a sixteenth of the sun's width.
	if sun_direction.distance_squared_to(_lit_sun) < 3.4e-7 and _are_alike(clouds, _lit_clouds) and altitude == _lit_altitude:
		return
	_lit_sun = sun_direction
	_lit_clouds = clouds
	_lit_altitude = altitude

	_overcast = smoothstep(0.5, 1.0, _now.coverage)
	var up := sun_direction.y
	# Eyes open wider when the sun is low.
	var energy := sun_energy * (1.0 + 2.6 * smoothstep(0.25, -0.05, up))
	var night := 1.0 - smoothstep(-0.16, -0.05, up)
	var moon := WeatherglassAtmosphere.sunlight(0.0, maxf(moon_direction.y, 0.0)) * _vector(moon_color.srgb_to_linear()) * moon_energy
	moon *= night * smoothstep(-0.02, 0.05, moon_direction.y)

	# On the ground, and up at the clouds, which see the sun a little longer.
	var direct := WeatherglassAtmosphere.sunlight(0.0, up) * energy * smoothstep(-0.015, 0.08, up)
	_cloud_sun = WeatherglassAtmosphere.sunlight((_now.bottom + _now.top) * 0.0005, up) * energy * smoothstep(-0.05, 0.0, up)
	_cloud_sun_direction = sun_direction
	if up < -0.05:
		direct = moon
		_cloud_sun = moon
		_cloud_sun_direction = moon_direction
	var above_clouds := direct
	# Under a closed cover there is no sun left that could throw sharp shadows.
	direct *= 1.0 - 0.93 * _overcast
	var strongest := maxf(direct.x, maxf(direct.y, direct.z))
	_light.visible = strongest > 0.0005
	if _light.visible:
		_light.light_color = _color(direct / strongest).linear_to_srgb()
		_light.light_energy = strongest
		var side := Vector3.UP if absf(_cloud_sun_direction.y) < 0.99 else Vector3.RIGHT
		_light.look_at_from_position(_light.global_position, _light.global_position - _cloud_sun_direction, side)

	var night_glow := _NIGHT_GLOW + _TWILIGHT_GLOW * smoothstep(-0.2, -0.05, up) * (1.0 - smoothstep(0.0, 0.25, up))
	var glow := night_glow + moon * 0.12
	var flat := Vector3(sun_direction.x, 0.0, sun_direction.z).normalized()
	var zenith := WeatherglassAtmosphere.sky(Vector3(-flat.x, 2.0, -flat.z).normalized(), sun_direction) * energy + glow
	var toward := WeatherglassAtmosphere.sky(Vector3(flat.x, 0.12, flat.z).normalized(), sun_direction) * energy + glow
	var across := WeatherglassAtmosphere.sky(Vector3(-flat.z, 0.12, flat.x).normalized(), sun_direction) * energy + glow
	var away := WeatherglassAtmosphere.sky(Vector3(-flat.x, 0.12, -flat.z).normalized(), sun_direction) * energy + glow
	var horizon := (toward + across * 2.0 + away) * 0.25
	_sky_light = zenith * 0.6 + horizon * 0.4
	# The other part of the light comes from the sky and gets past every cloud.
	var from_sun := above_clouds.y * maxf(_cloud_sun_direction.y, 0.0)
	_shadow_share = minf(from_sun / maxf(from_sun + _sky_light.y, 1e-6) / 0.7, 1.0)

	var on_ground := above_clouds * maxf(_cloud_sun_direction.y, 0.0) + _sky_light
	# What gets through the clouds.
	var thickness := _now.density * (_now.top - _now.bottom) * lerpf(0.2, 1.0, _now.tallness)
	var below := on_ground / (1.0 + thickness * 0.012)
	var under := on_ground.lerp(below, _overcast)
	_ground_light = under * 0.16
	_fog_light = horizon.lerp(below * 0.8, _overcast * 0.9)
	_rain_light = _fog_light * 1.15 + direct * 0.12

	var environment := _environment.environment
	var material := environment.sky.sky_material as ShaderMaterial if environment and environment.sky else null
	if material and material.shader == _SKY:
		var turn := Basis(Vector3(0.0, sin(deg_to_rad(latitude)), -cos(deg_to_rad(latitude))), time_of_day / 24.0 * TAU)
		# Straight to the server, so that the editor does not save it.
		var rid := material.get_rid()
		for pair: Array in [
			["sun_direction", sun_direction], ["sun_energy", energy],
			["moon_direction", moon_direction], ["moon_light", _vector(moon_color.srgb_to_linear()) * minf(moon_energy, 0.3)],
			["altitude", altitude], ["night_glow", night_glow], ["stars", stars * (1.0 - smoothstep(-0.2, -0.06, up))],
			["star_turn", turn], ["ground", _fog_light * 0.6 + _ground_light * 0.4],
			["cloud_light", below], ["overcast", _overcast * 0.95]]:
			RenderingServer.material_set_param(rid, pair[0], pair[1])


static func _are_alike(clouds: PackedFloat32Array, others: PackedFloat32Array) -> bool:
	if clouds.size() != others.size():
		return false
	for i in clouds.size():
		if absf(clouds[i] - others[i]) > _CLOUD_STEPS[i]:
			return false
	return true


static func _color(v: Vector3) -> Color:
	return Color(v.x, v.y, v.z)


static func _vector(c: Color) -> Vector3:
	return Vector3(c.r, c.g, c.b)


func _settings() -> Dictionary:
	var steps: Array = _STEPS[quality]
	var flash := _flash()
	return {
		sun_direction = _cloud_sun_direction,
		sun_color = _cloud_sun,
		sky_light = _sky_light,
		ground_light = _ground_light,
		silver_lining = silver_lining,
		coverage = _now.coverage,
		density = _now.density,
		tallness = _now.tallness,
		wispiness = _now.wispiness,
		bottom = _now.bottom,
		top = maxf(_now.top, _now.bottom + 50.0),
		wind_x = _wind_x,
		wind_z = _wind_z,
		rise = _rise,
		weather_size = weather_size,
		shape_size = shape_size,
		detail_size = detail_size,
		max_distance = max_distance,
		haze_distance = haze_distance,
		planet_radius = planet_radius,
		shadow_strength = shadow_strength * _shadow_share * smoothstep(0.02, 0.12, _cloud_sun_direction.y) * (1.0 - 0.9 * _overcast),
		shadow_width = shadow_width,
		cloud_rays = god_rays * smoothstep(0.02, 0.12, _cloud_sun_direction.y) * (1.0 - _overcast),
		sun_rays = god_rays * smoothstep(-0.05, 0.0, _cloud_sun_direction.y),
		ray_steps = steps[3],
		fog_density = 3.0 / _now.visibility,
		fog_height = _now.fog_height,
		fog_color = _fog_light,
		fog_glow = 0.35 * (1.0 - _overcast),
		sea_level = sea_level,
		flash = flash * 5.0,
		flash_ground = flash * 0.8,
		flash_position = _flash_at,
		divisor = steps[0],
		steps = steps[1],
		light_steps = steps[2],
	}
