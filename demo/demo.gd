extends Node3D
## Fly through the weather.

const WEATHERS: PackedStringArray = ["clear", "fair", "broken", "towering", "overcast", "rain", "storm", "snow", "fog"]
const HELP := "WASD, Q and E fly   Shift faster   Right mouse button looks around
1 to 9 weather: clear, fair, broken, towering, overcast, rain, storm, snow, fog
Left and right change the time   T lets it run   F quality   G cloud shadows   R god rays   H hides this"

@export var speed := 120.0
var _snow := 0.0

@onready var camera: Camera3D = $Camera
@onready var sky: Weatherglass = $Weatherglass
@onready var label: Label = $Label


func _ready() -> void:
	_make_ground()
	_make_village()
	sky.get_effect().measure = true


func _process(delta: float) -> void:
	var move := Vector3(_axis(KEY_A, KEY_D), _axis(KEY_Q, KEY_E), _axis(KEY_W, KEY_S))
	var fast := 8.0 if Input.is_physical_key_pressed(KEY_SHIFT) else 1.0
	camera.global_position += camera.global_basis * move * speed * fast * delta
	sky.time_of_day = fposmod(sky.time_of_day + _axis(KEY_LEFT, KEY_RIGHT) * delta, 24.0)

	var now := sky.get_current_weather()
	if now:
		_snow = move_toward(_snow, now.snow if now.precipitation > 0.05 else 0.0, delta / 20.0)
	var ground: ShaderMaterial = $Ground.material_override
	ground.set_shader_parameter("wetness", sky.wetness)
	ground.set_shader_parameter("snow", _snow)

	if label.visible:
		var total := 0.0
		for time: float in sky.get_effect().get_gpu_times().values():
			total += time
		label.text = "%s\n\n%02d:%02d   %s quality   clouds and fog %.2f ms on the GPU   %d fps" % [
			HELP, int(sky.time_of_day), int(fmod(sky.time_of_day, 1.0) * 60.0),
			Weatherglass.Quality.keys()[sky.quality].capitalize(), total, Engine.get_frames_per_second()]


func _axis(negative: Key, positive: Key) -> float:
	return float(Input.is_physical_key_pressed(positive)) - float(Input.is_physical_key_pressed(negative))


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		camera.rotation.y -= event.relative.x * 0.003
		camera.rotation.x = clampf(camera.rotation.x - event.relative.y * 0.003, -1.55, 1.55)
	if event is InputEventKey and event.pressed and not event.echo:
		var number: int = event.physical_keycode - KEY_1
		if number >= 0 and number < WEATHERS.size():
			sky.change_weather(load("res://addons/weatherglass/weather/%s.tres" % WEATHERS[number]), 8.0)
		match event.physical_keycode:
			KEY_T:
				sky.day_minutes = 0.0 if sky.day_minutes > 0.0 else 4.0
			KEY_F:
				sky.quality = (sky.quality + 1) % 4 as Weatherglass.Quality
			KEY_G:
				sky.shadow_strength = 0.0 if sky.shadow_strength > 0.0 else 0.7
			KEY_R:
				sky.god_rays = 0.0 if sky.god_rays > 0.0 else 1.0
			KEY_H:
				label.visible = not label.visible


func _height(noise: FastNoiseLite, x: float, z: float) -> float:
	# A valley with hills, and mountains around it.
	var away := Vector2(x, z).length()
	var hills := noise.get_noise_2d(x, z) * 0.5 + 0.5
	return pow(hills, 2.2) * lerpf(500.0, 5200.0, smoothstep(4000.0, 24000.0, away)) * smoothstep(100.0, 1500.0, away)


func _make_ground() -> void:
	var noise := FastNoiseLite.new()
	noise.seed = 7
	noise.frequency = 0.00012
	noise.fractal_octaves = 7
	# Finer in the middle than far out.
	const N := 320
	var points := PackedVector3Array()
	var indices := PackedInt32Array()
	for j in N + 1:
		var v := j * 2.0 / N - 1.0
		var z := signf(v) * pow(absf(v), 1.8) * 32000.0
		for i in N + 1:
			var u := i * 2.0 / N - 1.0
			var x := signf(u) * pow(absf(u), 1.8) * 32000.0
			points.append(Vector3(x, _height(noise, x, z), z))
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
	$Ground.mesh = tool.commit()


func _make_village() -> void:
	var random := RandomNumberGenerator.new()
	random.seed = 3
	var floor_shape := CollisionShape3D.new()
	floor_shape.shape = WorldBoundaryShape3D.new()
	$Village.add_child(floor_shape)
	for i in 14:
		var size := Vector3(random.randf_range(7, 11), random.randf_range(3, 5), random.randf_range(8, 14))
		var at := Vector3((i % 2) * 26.0 - 13.0, 0.0, (i / 2) * -19.0 + random.randf_range(-2, 2))
		_box(size, at + Vector3.UP * size.y * 0.5, Color(0.62, 0.57, 0.5).darkened(random.randf() * 0.35))
		var roof := PrismMesh.new()
		roof.size = Vector3(size.x + 1.0, size.x * 0.4, size.z + 1.0)
		var node := MeshInstance3D.new()
		node.mesh = roof
		node.position = at + Vector3.UP * (size.y + size.x * 0.2)
		node.material_override = _paint(Color(0.32, 0.13, 0.09))
		$Village.add_child(node)
	# An open shed, to stand in the dry.
	_box(Vector3(9, 0.25, 9), Vector3(0, 3.6, 12), Color(0.3, 0.24, 0.18))
	for corner: Vector2 in [Vector2(-4, -4), Vector2(4, -4), Vector2(-4, 4), Vector2(4, 4)]:
		_box(Vector3(0.3, 3.5, 0.3), Vector3(corner.x, 1.75, 12 + corner.y), Color(0.3, 0.24, 0.18))


func _box(size: Vector3, at: Vector3, color: Color) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position = at
	node.material_override = _paint(color)
	$Village.add_child(node)
	var shape := BoxShape3D.new()
	shape.size = size
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position = at
	$Village.add_child(collision)


func _paint(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.9
	return material
