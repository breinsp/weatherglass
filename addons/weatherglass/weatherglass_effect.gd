@tool
class_name WeatherglassEffect
extends CompositorEffect
## Draws clouds, their shadows and fog. [Weatherglass] makes one of these and feeds it; use that node.
##
## Per frame: a shadow map, the march through the clouds at reduced resolution, an average with the
## frames before, the god rays, and one pass at full resolution that puts it all into the picture. The noise textures are baked once, on the GPU.

const _BAKES := {
	shape = [preload("shaders/bake_shape.glsl"), Vector3i(128, 128, 128)],
	detail = [preload("shaders/bake_detail.glsl"), Vector3i(32, 32, 32)],
	weather = [preload("shaders/bake_weather.glsl"), Vector3i(512, 512, 1)],
}
const _PASSES := {
	march = preload("shaders/march.glsl"),
	temporal = preload("shaders/temporal.glsl"),
	shadow = preload("shaders/shadow.glsl"),
	rays = preload("shaders/rays.glsl"),
}
const _COMPOSITE := preload("shaders/composite.glsl")
const _PARAMS_SIZE := 25 * 16
const _SHADOW_TEXELS := 256
const _CONTEXT := &"weatherglass"

## Records the GPU time of each pass, see [method get_gpu_times].
var measure := false

var _rd: RenderingDevice
var _ready := false
var _failed := false
var _shaders := {}
var _pipelines := {}
var _compose_pipelines := {}
var _noise := {}
var _params: RID
var _linear_repeat: RID
var _linear_clamp: RID
var _nearest: RID
# Everything to free at the end.
var _owned: Array[RID] = []
# What the last frame looked like, for every viewport by the id of its buffers.
var _views := {}

# The main thread writes these, the render thread reads them.
var _mutex := Mutex.new()
var _settings := {}
var _times := {}


func _init() -> void:
	# Before transparent objects, so that rain, glass and smoke are drawn over the clouds.
	effect_callback_type = EFFECT_CALLBACK_TYPE_PRE_TRANSPARENT
	access_resolved_depth = true


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and not _owned.is_empty():
		RenderingServer.call_on_render_thread(_free_all.bind(_owned))


static func _free_all(rids: Array[RID]) -> void:
	var rd := RenderingServer.get_rendering_device()
	if rd:
		for rid in rids:
			rd.free_rid(rid)


## Replaces what is drawn from the next frame on.
func set_settings(settings: Dictionary) -> void:
	_mutex.lock()
	_settings = settings
	_mutex.unlock()


## Milliseconds by pass, of a recent frame.
func get_gpu_times() -> Dictionary:
	_mutex.lock()
	var result := _times.duplicate()
	_mutex.unlock()
	return result


func _render_callback(_type: int, render_data: RenderData) -> void:
	_mutex.lock()
	var s := _settings
	_mutex.unlock()
	var buffers := render_data.get_render_scene_buffers() as RenderSceneBuffersRD
	var scene := render_data.get_render_scene_data()
	if s.is_empty() or buffers == null or scene == null or _failed:
		return
	var full := buffers.get_internal_size()
	if full.x < 8 or full.y < 8:
		return
	if not _ready:
		_setup()
		if _failed:
			return
	# An orthogonal camera has no 1 here; it cannot look at a sky.
	if scene.get_cam_projection().z.w == 0.0:
		return

	var small: Vector2i = (full + Vector2i.ONE * (s.divisor - 1)) / int(s.divisor)
	var view := _view_of(buffers, small)
	var size_changed := _make_textures(buffers, small)
	var number: int = view.number
	var history_ok: bool = view.ok and not size_changed
	_rd.buffer_update(_params, 0, _PARAMS_SIZE, _pack(s, scene, view, full, small, history_ok))

	var light := buffers.get_texture(_CONTEXT, &"light")
	var distance := buffers.get_texture(_CONTEXT, &"distance")
	var history := [buffers.get_texture(_CONTEXT, &"history_0"), buffers.get_texture(_CONTEXT, &"history_1")]
	var shadow := buffers.get_texture(_CONTEXT, &"shadow")
	var depth := buffers.get_depth_layer(0)
	var before: RID = history[number % 2]
	var after: RID = history[(number + 1) % 2]

	if measure:
		_read_times()
		_rd.capture_timestamp("weatherglass begin")
	if s.shadow_strength > 0.0 or s.cloud_rays > 0.0:
		_run(&"shadow", Vector2i.ONE * _SHADOW_TEXELS, [
			_texture(1, _noise.shape, _linear_repeat), _texture(2, _noise.detail, _linear_repeat),
			_texture(3, _noise.weather, _linear_repeat), _image(4, shadow)])
	_run(&"march", small, [
		_texture(1, _noise.shape, _linear_repeat), _texture(2, _noise.detail, _linear_repeat),
		_texture(3, _noise.weather, _linear_repeat), _texture(4, depth, _nearest),
		_image(5, light), _image(6, distance)])
	_run(&"temporal", small, [
		_texture(1, light, _nearest), _texture(2, distance, _nearest),
		_texture(3, before, _linear_clamp), _image(4, after)])
	var rays := [buffers.get_texture(_CONTEXT, &"rays_0"), buffers.get_texture(_CONTEXT, &"rays_1")]
	var rays_now: RID = rays[(number + 1) % 2]
	if s.cloud_rays + s.sun_rays > 0.0:
		_run(&"rays", (small + Vector2i.ONE) / 2, [
			_texture(1, depth, _nearest), _texture(2, shadow, _linear_clamp), _texture(3, after, _linear_clamp),
			_texture(4, rays[number % 2], _linear_clamp), _image(5, rays_now)])
	_compose(buffers, [
		_texture(1, after, _nearest), _texture(2, distance, _nearest),
		_texture(3, shadow, _linear_clamp), _texture(4, depth, _nearest),
		_texture(5, rays_now, _nearest)])


# With MSAA this draws into the multisampled picture, which transparent objects come into next.
func _compose(buffers: RenderSceneBuffersRD, uniforms: Array[RDUniform]) -> void:
	var picture := buffers.get_color_layer(0, buffers.get_msaa_3d() != RenderingServer.VIEWPORT_MSAA_DISABLED)
	var frame := FramebufferCacheRD.get_cache_multipass([picture], [], 1)
	var format := _rd.framebuffer_get_format(frame)
	if not _compose_pipelines.has(format):
		var blend := RDPipelineColorBlendStateAttachment.new()
		blend.enable_blend = true
		blend.src_color_blend_factor = RenderingDevice.BLEND_FACTOR_ONE
		blend.dst_color_blend_factor = RenderingDevice.BLEND_FACTOR_SRC_ALPHA
		blend.src_alpha_blend_factor = RenderingDevice.BLEND_FACTOR_ZERO
		blend.dst_alpha_blend_factor = RenderingDevice.BLEND_FACTOR_ONE
		var blends := RDPipelineColorBlendState.new()
		blends.attachments = [blend]
		var samples := RDPipelineMultisampleState.new()
		samples.sample_count = buffers.get_texture_samples()
		_compose_pipelines[format] = _rd.render_pipeline_create(_shaders.composite, format, -1,
			RenderingDevice.RENDER_PRIMITIVE_TRIANGLES, RDPipelineRasterizationState.new(), samples,
			RDPipelineDepthStencilState.new(), blends)
	uniforms.append(_params_uniform())
	var set_rid := UniformSetCacheRD.get_cache(_shaders.composite, 0, uniforms)
	var list := _rd.draw_list_begin(frame)
	_rd.draw_list_bind_render_pipeline(list, _compose_pipelines[format])
	_rd.draw_list_bind_uniform_set(list, set_rid, 0)
	_rd.draw_list_draw(list, false, 1, 3)
	_rd.draw_list_end()
	if measure:
		_rd.capture_timestamp("weatherglass composite")


func _setup() -> void:
	_rd = RenderingServer.get_rendering_device()
	if _rd == null:
		_failed = true
		return
	_linear_repeat = _make_sampler(RenderingDevice.SAMPLER_FILTER_LINEAR, RenderingDevice.SAMPLER_REPEAT_MODE_REPEAT)
	_linear_clamp = _make_sampler(RenderingDevice.SAMPLER_FILTER_LINEAR, RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE)
	_nearest = _make_sampler(RenderingDevice.SAMPLER_FILTER_NEAREST, RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE)
	_params = _rd.uniform_buffer_create(_PARAMS_SIZE)
	_owned.append(_params)
	for name: String in _PASSES:
		if not _make_pipeline(name, _PASSES[name]):
			return
	_shaders.composite = _rd.shader_create_from_spirv(_COMPOSITE.get_spirv(), "Weatherglass composite")
	if not _shaders.composite.is_valid():
		push_error("Weatherglass: the shader 'composite' does not compile.")
		_failed = true
		return
	_owned.append(_shaders.composite)
	for name: String in _BAKES:
		if not _bake(name, _BAKES[name][0], _BAKES[name][1]):
			return
	_ready = true


func _make_sampler(filter: RenderingDevice.SamplerFilter, repeat: RenderingDevice.SamplerRepeatMode) -> RID:
	var state := RDSamplerState.new()
	state.min_filter = filter
	state.mag_filter = filter
	state.repeat_u = repeat
	state.repeat_v = repeat
	state.repeat_w = repeat
	var sampler := _rd.sampler_create(state)
	_owned.append(sampler)
	return sampler


func _make_pipeline(name: String, file: RDShaderFile) -> bool:
	var spirv := file.get_spirv()
	var shader := RID()
	if spirv and spirv.compile_error_compute.is_empty():
		shader = _rd.shader_create_from_spirv(spirv, "Weatherglass " + name)
	if not shader.is_valid():
		push_error("Weatherglass: the shader '%s' does not compile. %s" % [name, spirv.compile_error_compute if spirv else ""])
		_failed = true
		return false
	_shaders[name] = shader
	# Pipelines are freed with their shader.
	_pipelines[name] = _rd.compute_pipeline_create(shader)
	_owned.append(shader)
	return true


func _bake(name: String, file: RDShaderFile, size: Vector3i) -> bool:
	if not _make_pipeline(name, file):
		return false
	var format := RDTextureFormat.new()
	format.format = RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM
	format.texture_type = RenderingDevice.TEXTURE_TYPE_3D if size.z > 1 else RenderingDevice.TEXTURE_TYPE_2D
	format.width = size.x
	format.height = size.y
	format.depth = size.z
	format.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT
	var texture := _rd.texture_create(format, RDTextureView.new())
	_owned.append(texture)
	_noise[name] = texture
	var set_rid := UniformSetCacheRD.get_cache(_shaders[name], 0, [_image(0, texture)])
	var group := Vector3i(4, 4, 4) if size.z > 1 else Vector3i(8, 8, 1)
	var list := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(list, _pipelines[name])
	_rd.compute_list_bind_uniform_set(list, set_rid, 0)
	_rd.compute_list_dispatch(list, size.x / group.x, size.y / group.y, size.z / group.z)
	_rd.compute_list_end()
	return true


# Returns whether the textures are new, so that there is no last frame in them.
func _make_textures(buffers: RenderSceneBuffersRD, size: Vector2i) -> bool:
	if buffers.has_texture(_CONTEXT, &"light"):
		if buffers.get_texture_slice_size(_CONTEXT, &"light", 0) == size:
			return false
		buffers.clear_context(_CONTEXT)
	var usage := RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT
	var half4 := RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
	for name: StringName in [&"light", &"history_0", &"history_1"]:
		buffers.create_texture(_CONTEXT, name, half4, usage, RenderingDevice.TEXTURE_SAMPLES_1, size, 1, 1, true, false)
	for name: StringName in [&"rays_0", &"rays_1"]:
		buffers.create_texture(_CONTEXT, name, half4, usage, RenderingDevice.TEXTURE_SAMPLES_1, (size + Vector2i.ONE) / 2, 1, 1, true, false)
	buffers.create_texture(_CONTEXT, &"distance", RenderingDevice.DATA_FORMAT_R32G32_SFLOAT, usage,
		RenderingDevice.TEXTURE_SAMPLES_1, size, 1, 1, true, false)
	buffers.create_texture(_CONTEXT, &"shadow", RenderingDevice.DATA_FORMAT_R16_SFLOAT, usage,
		RenderingDevice.TEXTURE_SAMPLES_1, Vector2i.ONE * _SHADOW_TEXELS, 1, 1, true, false)
	return true


func _view_of(buffers: RenderSceneBuffersRD, _size: Vector2i) -> Dictionary:
	var id := buffers.get_instance_id()
	if not _views.has(id):
		for old: int in _views.keys():
			if not is_instance_id_valid(old):
				_views.erase(old)
		_views[id] = {ok = false, number = 0}
	return _views[id]


# The uniform buffer, in the order of params.glslinc. Also remembers the camera for the next frame.
func _pack(s: Dictionary, scene: RenderSceneData, view: Dictionary, full: Vector2i, small: Vector2i, history_ok: bool) -> PackedByteArray:
	var camera := scene.get_cam_transform()
	# Comes with the depth reversed and, usually, y pointing down, as in the textures.
	var projection := scene.get_view_projection(0)
	var old_camera: Transform3D = view.get("camera", camera)
	var old_projection: Projection = view.get("projection", projection)
	var wind := Vector2(s.wind_x - view.get("wind_x", s.wind_x), s.wind_z - view.get("wind_z", s.wind_z))
	# After a jump the last frame shows something else.
	if camera.origin.distance_squared_to(old_camera.origin) > 250000.0 or wind.length() > 200.0:
		history_ok = false
	view.camera = camera
	view.projection = projection
	view.wind_x = s.wind_x
	view.wind_z = s.wind_z
	view.number += 1
	view.ok = true

	# Moves in whole texels, so that the shadows' edges stay still while the camera moves.
	var texel: float = s.shadow_width / _SHADOW_TEXELS
	var center := (Vector2(camera.origin.x, camera.origin.z) / texel).round() * texel
	var sun: Vector3 = s.sun_direction
	center += Vector2(sun.x, sun.z) / maxf(sun.y, 0.08) * maxf(s.bottom - camera.origin.y, 0.0)

	var f := PackedFloat32Array()
	_add(f, camera.basis.x, 1.0 / projection.x.x)
	_add(f, camera.basis.y, 1.0 / projection.y.y)
	_add(f, camera.basis.z, projection.z.x)
	_add(f, camera.origin, projection.z.y)
	_add(f, old_camera.basis.x, old_projection.x.x)
	_add(f, old_camera.basis.y, old_projection.y.y)
	_add(f, old_camera.basis.z, old_projection.z.x)
	_add(f, old_camera.origin, old_projection.z.y)
	f.append_array([full.x, full.y, small.x, small.y])
	f.append_array([projection.z.z, projection.w.z, view.number % 1024, 1.0 if history_ok else 0.0])
	_add(f, sun, s.silver_lining)
	_add(f, s.sun_color, 0.0)
	_add(f, s.sky_light, s.density)
	_add(f, s.ground_light, s.coverage)
	f.append_array([s.bottom, s.top, s.planet_radius, s.max_distance])
	f.append_array([_offset(s.wind_x, s.weather_size), _offset(s.wind_z, s.weather_size), 1.0 / s.weather_size, s.tallness])
	f.append_array([_offset(s.wind_x, s.shape_size), 0.0, _offset(s.wind_z, s.shape_size), 1.0 / s.shape_size])
	f.append_array([_offset(s.wind_x, s.detail_size), _offset(s.rise, s.detail_size), _offset(s.wind_z, s.detail_size), 1.0 / s.detail_size])
	f.append_array([s.steps, s.light_steps, 0.92, s.wispiness])
	f.append_array([center.x, center.y, s.shadow_width, s.shadow_strength])
	f.append_array([s.fog_density, 1.0 / s.fog_height, s.sea_level, s.fog_glow])
	_add(f, s.fog_color, s.flash_ground)
	_add(f, s.flash_position, s.flash)
	f.append_array([wind.x, 0.0, wind.y, s.haze_distance])
	f.append_array([s.cloud_rays, s.sun_rays, s.ray_steps, 0.0])
	return f.to_byte_array()


# How far the wind has moved a texture, as a share of its size. Wrapped before it loses its precision.
static func _offset(meters: float, size: float) -> float:
	return fposmod(-meters / size, 1.0)


static func _add(f: PackedFloat32Array, v: Vector3, w: float) -> void:
	f.append_array([v.x, v.y, v.z, w])


func _run(name: StringName, size: Vector2i, uniforms: Array[RDUniform]) -> void:
	uniforms.append(_params_uniform())
	var set_rid := UniformSetCacheRD.get_cache(_shaders[name], 0, uniforms)
	var list := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(list, _pipelines[name])
	_rd.compute_list_bind_uniform_set(list, set_rid, 0)
	_rd.compute_list_dispatch(list, (size.x + 7) / 8, (size.y + 7) / 8, 1)
	_rd.compute_list_end()
	if measure:
		_rd.capture_timestamp("weatherglass " + name)


func _params_uniform() -> RDUniform:
	var uniform := RDUniform.new()
	uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER
	uniform.binding = 0
	uniform.add_id(_params)
	return uniform


func _texture(binding: int, texture: RID, sampler: RID) -> RDUniform:
	var uniform := RDUniform.new()
	uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
	uniform.binding = binding
	uniform.add_id(sampler)
	uniform.add_id(texture)
	return uniform


func _image(binding: int, texture: RID) -> RDUniform:
	var uniform := RDUniform.new()
	uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	uniform.binding = binding
	uniform.add_id(texture)
	return uniform


func _read_times() -> void:
	var result := {}
	var last := 0
	for i in _rd.get_captured_timestamps_count():
		var name := _rd.get_captured_timestamp_name(i)
		var time := _rd.get_captured_timestamp_gpu_time(i)
		if name.begins_with("weatherglass ") and name != "weatherglass begin":
			result[name.trim_prefix("weatherglass ")] = (time - last) / 1000000.0
		last = time
	if not result.is_empty():
		_mutex.lock()
		_times = result
		_mutex.unlock()
