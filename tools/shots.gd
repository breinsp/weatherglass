extends SceneTree
## Takes pictures of the demo, or measures it. See tools/README.md.

const VALLEY := Vector3(0, 450, 5000)
# name: weather, hour, position, look direction
var shots := {
	fair = ["fair", 10.0, VALLEY, Vector3(0.2, 0.10, -1)],
	broken = ["broken", 14.5, Vector3(0, 900, 7000), Vector3(-0.2, -0.05, -1)],
	above = ["broken", 9.0, Vector3(0, 5200, 9000), Vector3(0.3, -0.28, -1)],
	between = ["towering", 15.5, Vector3(2000, 2600, 4000), Vector3(-0.9, 0.05, -0.6)],
	inside = ["broken", 12.0, Vector3(1500, 2000, 3000), Vector3(0.3, 0.0, -1)],
	up = ["fair", 12.0, Vector3(0, 300, 0), Vector3(0.1, 1, -0.4)],
	close = ["broken", 14.0, Vector3(1500, 1300, 3000), Vector3(0.3, 0.25, -1)],
	overcast = ["overcast", 12.0, VALLEY, Vector3(0, 0.08, -1)],
	shadows = ["fair", 12.5, Vector3(0, 9000, 9000), Vector3(0, -0.9, -1)],
	sunset = ["broken", 18.6, VALLEY, Vector3(-1, 0.12, -0.15)],
	rays = ["broken", 16.8, Vector3(0, 700, 7000), Vector3(-1, 0.08, 0.1)],
	rays_street = ["fair", 17.0, Vector3(14, 1.7, 9), Vector3(-1, 0.2, -0.25)],
	rays_up = ["towering", 16.0, Vector3(0, 500, 3000), Vector3(-1, 0.3, 0.25)],
	dusk = ["fair", 19.3, VALLEY, Vector3(-1, 0.15, -0.3)],
	high_noon = ["clear", 12.0, Vector3(0, 9000, 9000), Vector3(0.3, -0.05, -1)],
	twilight = ["clear", 19.0, VALLEY, Vector3(0.3, 0.05, 1)],
	night = ["fair", 23.5, VALLEY, Vector3(0.1, 0.35, 1)],
	fog = ["fog", 8.0, Vector3(0, 130, 1500), Vector3(0.6, -0.05, -1)],
	rain = ["rain", 13.0, Vector3(0, 1.7, 13), Vector3(0.05, 0.06, -1)],
	storm = ["storm", 16.0, Vector3(3, 1.7, 8), Vector3(0.1, 0.1, -1)],
	snow = ["snow", 11.0, Vector3(0, 1.7, 6), Vector3(0.05, 0.06, -1)],
	lightning = ["storm", 21.5, VALLEY, Vector3(0, 0.12, -1)],
}


func _initialize() -> void:
	_go.call_deferred()


func _go() -> void:
	DirAccess.make_dir_absolute("res://artifacts")
	var args := Array(OS.get_cmdline_user_args())
	var bench := args.has("--bench")
	var demo: Node3D = load("res://demo/demo.tscn").instantiate()
	root.add_child(demo)
	await process_frame
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var sky: Weatherglass = demo.get_node("Weatherglass")
	var camera: Camera3D = demo.get_node("Camera")
	demo.get_node("Label").visible = false
	var names := args.filter(func(a: String) -> bool: return shots.has(a))
	var qualities := range(4).filter(func(q: int) -> bool: return args.has("--" + Weatherglass.Quality.keys()[q].to_lower()))
	for arg: String in args:
		if arg.begins_with("--rays="):
			sky.god_rays = arg.trim_prefix("--rays=").to_float()
	if names.is_empty():
		names = ["fair", "above", "inside", "storm", "overcast"] if bench else shots.keys()
	if qualities.is_empty():
		qualities = [0, 1, 2] if bench else [2]
	for name: String in names:
		var shot: Array = shots[name]
		sky.weather = load("res://addons/weatherglass/weather/%s.tres" % shot[0])
		sky.time_of_day = shot[1]
		sky.wetness = 1.0 if shot[0] in ["rain", "storm"] else 0.0
		demo._snow = 1.0 if shot[0] == "snow" else 0.0
		camera.look_at_from_position(shot[2], shot[2] + shot[3])
		for quality: int in qualities:
			sky.quality = quality as Weatherglass.Quality
			for i in 50:
				if name == "lightning" and i == 45:
					sky.strike(Vector3(500, 1500, 500))
				await process_frame
			if bench:
				await _measure(sky, name)
			else:
				await RenderingServer.frame_post_draw
				var file := "artifacts/%s%s.png" % [name, "" if qualities.size() == 1 else "_%d" % quality]
				root.get_texture().get_image().save_png("res://" + file)
				print(file)
	quit()


func _measure(sky: Weatherglass, name: String) -> void:
	var all := {}
	for i in 150:
		await process_frame
		var times := sky.get_effect().get_gpu_times()
		for pass_name: String in times:
			all.get_or_add(pass_name, []).append(times[pass_name])
	var line := "%-9s %-7s" % [name, Weatherglass.Quality.keys()[sky.quality].to_lower()]
	var total := 0.0
	for pass_name: String in all:
		var list: Array = all[pass_name]
		list.sort()
		total += list[list.size() / 2]
		line += "  %s %.3f" % [pass_name, list[list.size() / 2]]
	print(line, "  total %.3f ms" % total)
