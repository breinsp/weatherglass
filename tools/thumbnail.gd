extends SceneTree
## Builds a lake with a village in the demo's valley and takes one picture of it, with as much weather as fits together.
## godot --path . -s res://tools/thumbnail.gd -- --hour=18.6 --flash=1 --out=res://artifacts/thumbnail.png

const LAKE := 34.0
const WARM := Color(1.0, 0.5, 0.14)

var _values := {hour = 18.74, x = 880.0, y = 95.0, z = 170.0, yaw = -3.0, pitch = 5.0, fov = 50.0, wind = 0.0,
	coverage = 0.6, tall = 0.9, visibility = 6000.0, fog = 45.0, rays = 12.0, flash = 0.0, rain = 0.0,
	vx = 650.0, vz = 130.0, energy = 2.6, exposure = 0.7, tone = 3.0, saturation = 1.35, contrast = 1.15,
	flash_x = -5200.0, flash_y = 2300.0, flash_z = -9000.0, silver = 0.72, bottom = 1300.0, seed = 11.0}
var _demo: Node3D
var _noise := FastNoiseLite.new()
var _random := RandomNumberGenerator.new()


func _initialize() -> void:
	_go.call_deferred()


func _go() -> void:
	var out := "res://artifacts/thumbnail.png"
	for arg in OS.get_cmdline_user_args():
		var parts := arg.trim_prefix("--").split("=")
		if parts[0] == "out":
			out = parts[1]
		elif _values.has(parts[0]):
			_values[parts[0]] = parts[1].to_float()
	DirAccess.make_dir_absolute("res://artifacts")
	_random.seed = int(_values.seed)
	_demo = load("res://demo/demo.tscn").instantiate()
	root.add_child(_demo)
	await process_frame
	_demo.set_process(false)
	_demo.get_node("Label").visible = false
	_demo.get_node("Village").visible = false
	root.borderless = true
	root.msaa_3d = Viewport.MSAA_4X
	root.scaling_3d_scale = 1.5
	_build()

	var sky: Weatherglass = _demo.get_node("Weatherglass")
	var weather := WeatherglassWeather.new()
	weather.coverage = _values.coverage
	weather.tallness = _values.tall
	weather.density = 0.05
	weather.bottom = _values.bottom
	weather.top = 5200.0
	weather.visibility = _values.visibility
	weather.fog_height = _values.fog
	weather.precipitation = _values.rain
	sky.weather = weather
	sky.quality = Weatherglass.Quality.ULTRA
	sky.time_of_day = _values.hour
	sky.god_rays = _values.rays
	sky.sea_level = LAKE
	sky.sun_energy = _values.energy
	sky.silver_lining = _values.silver
	sky._wind_x = _values.wind
	var camera: Camera3D = _demo.get_node("Camera")
	camera.fov = _values.fov
	camera.position = Vector3(_values.x, _values.y, _values.z)
	await process_frame
	var toward := atan2(-sky.sun_direction.x, -sky.sun_direction.z)
	camera.rotation = Vector3(deg_to_rad(_values.pitch), toward + deg_to_rad(_values.yaw), 0.0)
	var look: Environment = sky._environment.environment
	look.tonemap_mode = int(_values.tone) as Environment.ToneMapper
	look.tonemap_white = 8.0
	look.tonemap_exposure = _values.exposure
	look.adjustment_enabled = true
	look.adjustment_saturation = _values.saturation
	look.adjustment_contrast = _values.contrast
	look.ssr_enabled = true
	look.ssr_max_steps = 256
	look.glow_enabled = true
	look.glow_intensity = 0.25
	look.glow_bloom = 0.0
	for i in 90:
		if i == 88 and _values.flash > 0.0:
			var side := camera.global_basis * Vector3(_values.flash_x, 0.0, _values.flash_z)
			sky.strike(Vector3(camera.position.x + side.x, _values.flash_y, camera.position.z + side.z))
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out)
	print(out, "  sun ", rad_to_deg(asin(sky.sun_direction.y)), " degrees high")
	quit()


func _height(x: float, z: float) -> float:
	return _demo._height(_noise, x, z)


func _build() -> void:
	_noise.seed = 7
	_noise.frequency = 0.00012
	_noise.fractal_octaves = 7
	_ground()
	var water := StandardMaterial3D.new()
	water.albedo_color = Color(0.03, 0.06, 0.08)
	water.roughness = 0.08
	water.metallic_specular = 0.5
	var ripples := NoiseTexture2D.new()
	ripples.seamless = true
	ripples.as_normal_map = true
	ripples.bump_strength = 1.2
	ripples.noise = FastNoiseLite.new()
	water.normal_enabled = true
	water.normal_texture = ripples
	water.normal_scale = 0.25
	water.uv1_scale = Vector3(400, 400, 400)
	var lake := PlaneMesh.new()
	lake.size = Vector2(16000, 16000)
	_add(lake, Vector3(0, LAKE, 0), water)
	_trees()
	_village()


func _add(mesh: Mesh, at: Vector3, material: Material, turn := 0.0) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position = at
	node.rotation.y = turn
	node.material_override = material
	_demo.add_child(node)
	return node


# The demo's hills, finer near the middle.
func _ground() -> void:
	const N := 620
	var points := PackedVector3Array()
	var indices := PackedInt32Array()
	for j in N + 1:
		var v := j * 2.0 / N - 1.0
		var z := signf(v) * pow(absf(v), 2.6) * 32000.0
		for i in N + 1:
			var u := i * 2.0 / N - 1.0
			var x := signf(u) * pow(absf(u), 2.6) * 32000.0
			points.append(Vector3(x, _height(x, z), z))
			if i < N and j < N:
				var a := j * (N + 1) + i
				indices.append_array([a, a + 1, a + N + 1, a + 1, a + N + 2, a + N + 1])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_INDEX] = indices
	var tool := SurfaceTool.new()
	tool.create_from_arrays(arrays)
	tool.generate_normals()
	_demo.get_node("Ground").mesh = tool.commit()


func _trees() -> void:
	var tool := SurfaceTool.new()
	for part: Array in [[2.6, 6.0, 4.0], [2.0, 5.0, 7.0], [1.3, 4.5, 10.0]]:
		var cone := CylinderMesh.new()
		cone.top_radius = 0.0
		cone.bottom_radius = part[0]
		cone.height = part[1]
		cone.radial_segments = 7
		cone.rings = 1
		tool.append_from(cone, 0, Transform3D(Basis(), Vector3(0, part[2], 0)))
	var paint := StandardMaterial3D.new()
	paint.albedo_color = Color(0.16, 0.24, 0.11)
	paint.roughness = 1.0
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.mesh = tool.commit()
	var places: Array[Transform3D] = []
	var woods := FastNoiseLite.new()
	woods.frequency = 0.004
	while places.size() < 60000:
		var at := Vector2.from_angle(_random.randf() * TAU) * sqrt(_random.randf()) * 3600.0
		var y := _height(at.x, at.y)
		if y < LAKE + 3.0 or at.distance_to(Vector2(_values.vx, _values.vz)) < 115.0:
			continue
		if woods.get_noise_2dv(at) < 0.02 and _random.randf() > 0.03:
			continue
		var size := _random.randf_range(0.7, 1.7)
		places.append(Transform3D(Basis(Vector3.UP, _random.randf() * TAU).scaled(Vector3(size, size * _random.randf_range(0.9, 1.3), size)), Vector3(at.x, y - 1.0, at.y)))
	many.instance_count = places.size()
	for i in places.size():
		many.set_instance_transform(i, places[i])
	var node := MultiMeshInstance3D.new()
	node.multimesh = many
	node.material_override = paint
	_demo.add_child(node)


func _village() -> void:
	var glow := StandardMaterial3D.new()
	glow.albedo_color = WARM
	glow.emission_enabled = true
	glow.emission = WARM
	glow.emission_energy_multiplier = 1.3
	var center := Vector2(_values.vx, _values.vz)
	var count := 0
	var tries := 0
	var taken: Array[Vector2] = []
	while count < 16 and tries < 4000:
		tries += 1
		var at := center + Vector2.from_angle(_random.randf() * TAU) * sqrt(_random.randf()) * 95.0
		var y := _height(at.x, at.y)
		if y < LAKE + 1.5 or taken.any(func(o: Vector2) -> bool: return o.distance_to(at) < 21.0):
			continue
		taken.append(at)
		_house(at, y, Vector3(_random.randf_range(7, 9), _random.randf_range(4, 5.5), _random.randf_range(10, 14)), _random.randf() * PI, glow)
		count += 1
	# The church.
	var y := maxf(_height(center.x, center.y), LAKE + 1.0)
	_house(center, y, Vector3(10, 9, 22), 0.4, glow)
	var wall := _paint(Color(0.6, 0.56, 0.5))
	var tower := BoxMesh.new()
	tower.size = Vector3(7, 26, 7)
	var side := Vector3(0, 0, 13).rotated(Vector3.UP, 0.4)
	_add(tower, Vector3(center.x, y + 11, center.y) + side, wall, 0.4)
	var spire := CylinderMesh.new()
	spire.top_radius = 0.0
	spire.bottom_radius = 5.2
	spire.height = 17.0
	spire.radial_segments = 4
	_add(spire, Vector3(center.x, y + 32.5, center.y) + side, _paint(Color(0.2, 0.1, 0.08)), 0.4 + PI / 4.0)


func _house(at: Vector2, y: float, size: Vector3, turn: float, glow: Material) -> void:
	var walls := BoxMesh.new()
	walls.size = size + Vector3(0, 4, 0)
	_add(walls, Vector3(at.x, y + size.y * 0.5 - 2.0, at.y), _paint(Color(0.62, 0.57, 0.5).darkened(_random.randf() * 0.3)), turn)
	var roof := PrismMesh.new()
	roof.size = Vector3(size.x + 1.2, size.x * 0.65, size.z + 1.2)
	_add(roof, Vector3(at.x, y + size.y + size.x * 0.325, at.y), _paint(Color(0.3, 0.12, 0.08)), turn)
	var window := BoxMesh.new()
	window.size = Vector3(size.x + 0.15, 1.3, 1.0)
	for i in 3:
		if _random.randf() < 0.75:
			var off := Vector3(0, y + 2.2, (i - 1) * size.z * 0.3).rotated(Vector3.UP, turn)
			_add(window, Vector3(at.x, 0, at.y) + off, glow, turn)
	window = BoxMesh.new()
	window.size = Vector3(1.0, 1.3, size.z + 0.15)
	for x: float in [-0.25, 0.25]:
		_add(window, Vector3(at.x, 0, at.y) + Vector3(x * size.x, y + 2.2, 0).rotated(Vector3.UP, turn), glow, turn)


func _paint(color: Color) -> StandardMaterial3D:
	return _demo._paint(color)
