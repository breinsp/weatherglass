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

	print("%d checks, %d wrong" % [_checks, _wrong])
	quit(1 if _wrong else 0)


func _make(weather: WeatherglassWeather) -> Weatherglass:
	var node := Weatherglass.new()
	node.weather = weather
	node.latitude = 47.0
	root.add_child(node)
	return node
