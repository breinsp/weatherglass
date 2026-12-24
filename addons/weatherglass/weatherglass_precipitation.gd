@tool
class_name WeatherglassPrecipitation
extends MultiMeshInstance3D
## Rain and snow around the camera, in one draw call. [Weatherglass] makes and drives it.
##
## Drops do not fall through roofs: a few rays per physics frame keep a small height map of what is above
## the ground near the camera.

const DROPS := 12000
# Snow is dense because it is slow. Boxes in meters.
const RAIN_BOX := 22.0
const SNOW_BOX := 13.0
const CELLS := 40
const CELL_SIZE := 0.8
const RAYS_PER_TICK := 40
const RAY_UP := 40.0
const RAY_DOWN := 40.0

## Physics layers that keep rain out. 0 turns the rays off.
var shelter_mask := 1
var _material := ShaderMaterial.new()
var _heights := PackedFloat32Array()
var _image: Image
var _texture: ImageTexture
var _seen_from := Vector3.INF
var _next := 0
var _changed := false
var _fallen := Vector3.ZERO
var _sway := 0.0


func _init() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = quad
	multimesh.instance_count = DROPS
	multimesh.visible_instance_count = 0
	multimesh.custom_aabb = AABB(Vector3.ONE * -1e6, Vector3.ONE * 2e6)
	custom_aabb = multimesh.custom_aabb
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	top_level = true
	visible = false
	_material.shader = preload("shaders/precipitation.gdshader")
	material_override = _material
	_heights.resize(CELLS * CELLS)
	_heights.fill(-1e6)
	_image = Image.create_from_data(CELLS, CELLS, false, Image.FORMAT_RF, _heights.to_byte_array())
	_texture = ImageTexture.create_from_image(_image)
	_material.set_shader_parameter("shelter", _texture)
	_material.set_shader_parameter("shelter_width", CELLS * CELL_SIZE)


## Moves everything on by [param delta] seconds.
func fall(amount: float, snow: float, wind: Vector3, light: Color, delta: float) -> void:
	visible = amount > 0.001
	set_physics_process(visible and shelter_mask != 0)
	if not visible:
		return
	var is_snow := snow > 0.5
	var box := SNOW_BOX if is_snow else RAIN_BOX
	var velocity := wind * (0.8 if is_snow else 0.6) + Vector3.DOWN * (1.3 if is_snow else 9.0)
	_fallen = (_fallen + velocity * delta).posmod(box)
	_material.set_shader_parameter("box", box)
	_sway = fposmod(_sway + delta, TAU)
	multimesh.visible_instance_count = int(DROPS * amount)
	_material.set_shader_parameter("fallen", _fallen)
	_material.set_shader_parameter("velocity", velocity)
	_material.set_shader_parameter("light_color", Vector3(light.r, light.g, light.b))
	_material.set_shader_parameter("snow", 1.0 if is_snow else 0.0)
	_material.set_shader_parameter("sway", _sway)
	if _changed:
		_changed = false
		_image.set_data(CELLS, CELLS, false, Image.FORMAT_RF, _heights.to_byte_array())
		_texture.update(_image)


## How much of what is right above the camera is roof, from 0 to 1.
func cover() -> float:
	var camera := get_viewport().get_camera_3d()
	if camera == null or shelter_mask == 0 or not is_physics_processing():
		return 0.0
	var ear := camera.global_position
	var center := Vector2i(floori(ear.x / CELL_SIZE), floori(ear.z / CELL_SIZE))
	var covered := 0
	for j in range(-2, 3):
		for i in range(-2, 3):
			var height := _heights[posmod(center.y + j, CELLS) * CELLS + posmod(center.x + i, CELLS)]
			covered += int(height > ear.y + 0.3)
	return covered / 25.0


func _physics_process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null or Engine.is_editor_hint():
		return
	var space := get_world_3d().direct_space_state
	var from := camera.global_position
	var corner := Vector2i(floori(from.x / CELL_SIZE), floori(from.z / CELL_SIZE)) - Vector2i.ONE * (CELLS / 2)
	var query := PhysicsRayQueryParameters3D.new()
	query.collision_mask = shelter_mask
	# After a jump the whole map is old.
	var jumped := from.distance_squared_to(_seen_from) > 100.0
	_seen_from = from
	for i in CELLS * CELLS if jumped else RAYS_PER_TICK:
		_next = (_next + 1) % (CELLS * CELLS)
		var cell := corner + Vector2i(_next % CELLS, _next / CELLS)
		var x := (cell.x + 0.5) * CELL_SIZE
		var z := (cell.y + 0.5) * CELL_SIZE
		query.from = Vector3(x, from.y + RAY_UP, z)
		query.to = Vector3(x, from.y - RAY_DOWN, z)
		var hit := space.intersect_ray(query)
		_heights[posmod(cell.y, CELLS) * CELLS + posmod(cell.x, CELLS)] = hit.position.y if hit else -1e6
	_changed = true
