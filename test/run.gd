extends SceneTree
## godot --headless --path . -s res://test/run.gd
## Everything that needs no graphics card. Ends with code 1 if something is wrong.

var _wrong := 0
var _checks := 0


func _initialize() -> void:
	_go.call_deferred()


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_wrong += 1
		printerr("WRONG: ", what)


func _go() -> void:
	var fair: WeatherglassWeather = load("res://addons/weatherglass/weather/fair.tres")
	var storm: WeatherglassWeather = load("res://addons/weatherglass/weather/storm.tres")
	var snow: WeatherglassWeather = load("res://addons/weatherglass/weather/snow.tres")

	# Weather
	_check(WeatherglassWeather.unpacked(storm.packed()).packed() == storm.packed(), "packed weather comes back the same")
	_check(fair.blended(storm, 0.0).packed() == fair.packed(), "blend starts at the first weather")
	_check(is_equal_approx(fair.blended(storm, 1.0).visibility, storm.visibility), "blend ends at the second weather")
	var half := fair.blended(storm, 0.5)
	_check(half.coverage > fair.coverage and half.coverage < storm.coverage, "blend lies between")
	_check(fair.blended(snow, 0.1).snow == 1.0, "snow begins as snow, not as rain")
	for file in DirAccess.get_files_at("res://addons/weatherglass/weather"):
		var w: WeatherglassWeather = load("res://addons/weatherglass/weather/" + file)
		_check(w.top > w.bottom and w.visibility > 0.0 and w.fog_height > 0.0, file + " makes sense")

	# Air
	var noon := WeatherglassAtmosphere.sunlight(0.0, 1.0)
	var low := WeatherglassAtmosphere.sunlight(0.0, 0.03)
	_check(noon.x > 0.8 and noon.x > noon.z, "the sun at noon is bright and a little warm")
	_check(low.x / low.z > 5.0, "the sun at the horizon is red")
	_check(WeatherglassAtmosphere.sunlight(0.0, -0.3).length() < 1e-6, "no sun at night")
	_check(WeatherglassAtmosphere.sunlight(3.0, -0.01).x > WeatherglassAtmosphere.sunlight(0.0, -0.01).x, "clouds see the sun longer")
	var zenith := WeatherglassAtmosphere.sky(Vector3.UP, Vector3(0.6, 0.8, 0.0))
	_check(zenith.z > zenith.y and zenith.y > zenith.x, "the sky is blue")
	_check(WeatherglassAtmosphere.sky(Vector3.UP, Vector3(0.6, -0.8, 0.0)).length() < 1e-4, "the sky is dark at night")

	# The node
	var a := _make(fair)
	a.skip(100.0)
	_check(absf(a._wind_x) > 100.0, "wind can be skipped before the first frame")
	await process_frame
	a.time_of_day = 12.0
	await process_frame
	_check(a.sun_direction.y > 0.6 and a.sun_direction.z > 0.0, "the sun stands high in the south at noon")
	var noon_energy: float = a._light.light_energy
	a.time_of_day = 6.5
	await process_frame
	_check(a.sun_direction.x > 0.5, "the sun rises in the east")
	a.time_of_day = 0.0
	await process_frame
	_check(a.sun_direction.y < 0.0 and a.moon_direction.y > 0.0, "the moon stands in the sky at midnight")
	_check(a._light.light_energy < noon_energy * 0.2, "the night is darker than the day")
	_check(a._light.global_basis.z.dot(a.moon_direction) > 0.999, "the light comes from the moon at night")
	var jump := 0.0
	var last := -1.0
	for i in 200:
		a.time_of_day = 17.0 + i * 0.025
		a._process(0.0)
		var energy: float = a._light.light_energy if a._light.visible else 0.0
		if last >= 0.0:
			jump = maxf(jump, absf(energy - last))
		last = energy
	a.time_of_day = 12.0
	a._process(0.0)
	var noon_shade := a._shadow_share
	a.time_of_day = 19.3
	a._process(0.0)
	_check(a._sky_light.z > 0.03, "the sky still gives light at dusk")
	_check(a._shadow_share < noon_shade * 0.6, "cloud shadows are weaker at dusk (%.2f)" % a._shadow_share)
	_check(jump < 0.35, "the light does not jump at sunset (%.2f)" % jump)

	# A slow change
	a.time_of_day = 12.0
	a._process(0.0)
	a.change_weather(storm, 180.0)
	var renewed := 0
	var lit := a._lit_clouds
	for i in 180 * 60 + 60:
		a._process(1.0 / 60.0)
		if a._lit_clouds != lit:
			renewed += 1
			lit = a._lit_clouds
	_check(renewed > 60 and renewed < 180 * 4, "a slow change renews the light now and then, not with every frame (%d)" % renewed)
	_check(absf(a._overcast - smoothstep(0.5, 1.0, storm.coverage)) < 0.03, "and ends where it should")
	a.weather = fair

	var other := WorldEnvironment.new()
	other.environment = Environment.new()
	root.add_child(other)
	a.world_environment = other
	a._process(0.0)
	_check(other.compositor != null and other.compositor.compositor_effects.size() == 1, "the clouds go to the environment that was chosen")
	a.world_environment = null
	a.time_of_day = 16.0
	a._process(0.0)
	_check(a._settings().cloud_rays > 0.3, "clouds throw god rays in the afternoon")
	a.god_rays = 0.0
	_check(a._settings().cloud_rays + a._settings().sun_rays == 0.0, "god rays can be turned off")
	a.god_rays = 1.0
	a.change_weather(storm, 10.0)
	for i in 5:
		a._process(1.0)
	var now := a.get_current_weather()
	_check(now.coverage > fair.coverage and now.coverage < storm.coverage, "the weather changes slowly")
	_check(a.wetness > 0.0, "rain makes the ground wet")
	var b := _make(null)
	b.set_state(a.get_state())
	a._process(0.0)
	b._process(0.0)
	_check(a.get_current_weather().packed() == b.get_current_weather().packed(), "another machine sees the same weather")
	_check(a._settings().wind_x == b._settings().wind_x and a.time_of_day == b.time_of_day, "and the same clouds")
	for i in 60:
		a._process(0.2)
	_check(a.get_current_weather().packed() == storm.packed(), "the change ends")

	var strikes := [0]
	a.lightning_struck.connect(func(_at: Vector3, _far: float) -> void: strikes[0] += 1)
	a.strike(Vector3.UP * 1000.0)
	_check(strikes[0] == 1 and a._flash() > 0.5, "lightning strikes")

	await _hear(fair, storm, snow)
	print("%d checks, %d wrong" % [_checks, _wrong])
	quit(1 if _wrong else 0)


func _hear(fair: WeatherglassWeather, storm: WeatherglassWeather, snow: WeatherglassWeather) -> void:
	var dry := WeatherglassSound.levels_of(0.0, 0.0)
	_check(dry.rain + dry.downpour + dry.roof == 0.0, "no rain makes no sound")
	var loudest := 0.0
	for i in range(1, 11):
		var open := WeatherglassSound.levels_of(i * 0.1, 0.0)
		var power: float = open.rain ** 2 + open.downpour ** 2 * 1.6
		_check(power > loudest and open.roof == 0.0, "harder rain is louder (%d)" % i)
		loudest = power
		var inside := WeatherglassSound.levels_of(i * 0.1, 1.0)
		_check(inside.roof > inside.rain + inside.downpour, "indoors one hears the roof (%d)" % i)
	_check(WeatherglassSound.thunder_kind(600.0) == "near" and WeatherglassSound.thunder_kind(9000.0) == "far", "thunder fits the distance")
	_check(WeatherglassSound.thunder_db(9000.0) < -10.0 and WeatherglassSound.thunder_db(100.0) == 0.0, "far thunder is quieter")
	for sound: String in ["rain", "downpour", "roof"]:
		var loop: AudioStreamOggVorbis = load(WeatherglassSound.FOLDER + sound + ".ogg")
		_check(roundi(loop.get_length() * 44100.0) % 1024 == 0, sound + " has no gap where it starts again")

	for child in root.get_children():
		child.queue_free()
	await process_frame
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.global_position = Vector3(0.0, 1.7, 0.0)
	camera.make_current()
	var sky := _make(storm)
	sky.sound_bus = &"Master"
	var still := WeatherglassWeather.unpacked(storm.packed())
	still.lightning = 0.0
	sky.weather = still
	for i in 3:
		await physics_frame
	await process_frame
	var sound := sky._sound
	_check(sound._loops.downpour.playing and not sound._loops.roof.playing, "a storm roars under the open sky")

	var roof := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(12.0, 0.2, 12.0)
	roof.add_child(shape)
	roof.position = Vector3(0.0, 4.0, 0.0)
	root.add_child(roof)
	for i in 60:
		await physics_frame
	_check(sky._rain.cover() == 1.0, "a roof is noticed (%.2f)" % sky._rain.cover())
	for i in 10:
		sky._process(0.1)
	_check(sound._loops.roof.playing and sound._loops.roof.volume_db > sound._loops.downpour.volume_db, "rain drums on it")

	sky.strike(Vector3(3400.0, 1500.0, 0.0))
	_check(sound._coming.size() == 1 and absf(sound._coming[0].wait - 10.0) < 0.1, "thunder needs 10 s for 3.4 km")
	sound.hear(1.0, 0.0, 9.0)
	var playing := func() -> int: return sound._voices.filter(func(v: AudioStreamPlayer3D) -> bool: return v.playing).size()
	_check(playing.call() == 0, "lightning comes first")
	sound.hear(1.0, 0.0, 1.5)
	_check(playing.call() == 1 and sound._coming.is_empty(), "then thunder")
	sky.thunder_volume = 0.0
	sky.strike(Vector3(1000.0, 1500.0, 0.0))
	_check(sound._coming.is_empty(), "thunder can be turned off")
	sky.weather = snow
	sky._process(0.1)
	_check(not sound._loops.rain.playing and not sound._loops.downpour.playing, "snow falls without a sound")
	sky.weather = still
	sky.rain_volume = 0.0
	sky._process(0.1)
	_check(not sound._loops.downpour.playing, "rain can be turned off")


func _make(weather: WeatherglassWeather) -> Weatherglass:
	var node := Weatherglass.new()
	node.weather = weather
	node.latitude = 47.0
	root.add_child(node)
	return node
