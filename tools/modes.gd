extends SceneTree
## Clouds with every kind of anti-aliasing and upscaling. See tools/README.md.
## Prints how much the picture flickers while nothing moves, and how far a moving camera's picture is from
## what a still one sees at the same place. Pictures of the moving camera go to artifacts/.

const MODES := {
	none = [Viewport.MSAA_DISABLED, false, Viewport.SCALING_3D_MODE_BILINEAR, 1.0],
	msaa = [Viewport.MSAA_4X, false, Viewport.SCALING_3D_MODE_BILINEAR, 1.0],
	taa = [Viewport.MSAA_DISABLED, true, Viewport.SCALING_3D_MODE_BILINEAR, 1.0],
	taa_msaa = [Viewport.MSAA_2X, true, Viewport.SCALING_3D_MODE_BILINEAR, 1.0],
	bilinear = [Viewport.MSAA_DISABLED, false, Viewport.SCALING_3D_MODE_BILINEAR, 0.67],
	fsr1 = [Viewport.MSAA_DISABLED, false, Viewport.SCALING_3D_MODE_FSR, 0.67],
	fsr2 = [Viewport.MSAA_DISABLED, false, Viewport.SCALING_3D_MODE_FSR2, 0.67],
	fsr2_native = [Viewport.MSAA_DISABLED, false, Viewport.SCALING_3D_MODE_FSR2, 1.0],
}
# Place, look direction, and per frame: meters and radians.
const MOVES := {
	turn = [Vector3(0, 1.7, 13), Vector3(0.05, 0.12, -1), Vector3.ZERO, 0.012],
	sun = [Vector3(14, 1.7, 9), Vector3(-0.85, 0.3, 0.5), Vector3.ZERO, 0.008],
	fly = [Vector3(0, 4200, 9000), Vector3(0.3, -0.22, -1), Vector3(1.5, 0.0, -4.0), 0.0],
}

var _camera: Camera3D


func _initialize() -> void:
	_go.call_deferred()


func _go() -> void:
	DirAccess.make_dir_absolute("res://artifacts")
	var demo: Node3D = load("res://demo/demo.tscn").instantiate()
	root.add_child(demo)
	await process_frame
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	demo.get_node("Label").visible = false
	demo.set_process(false)
	# Nothing but the camera moves.
	Engine.time_scale = 0.0
	_camera = demo.get_node("Camera")
	var sky: Weatherglass = demo.get_node("Weatherglass")
	sky.weather = load("res://addons/weatherglass/weather/broken.tres")
	sky.time_of_day = 14.0
	var args := Array(OS.get_cmdline_user_args())
	for mode: String in MODES:
		if not args.is_empty() and not args.has(mode):
			continue
		var set_up: Array = MODES[mode]
		root.msaa_3d = set_up[0]
		root.use_taa = set_up[1]
		root.scaling_3d_mode = set_up[2]
		root.scaling_3d_scale = set_up[3]
		var line := "%-12s" % mode
		for move: String in MOVES:
			for i in 60:
				_place(move, i - 60)
				await process_frame
			var moving := await _picture()
			moving.save_png("res://artifacts/mode_%s_%s.png" % [mode, move])
			for i in 60:
				await process_frame
			var still := await _picture()
			await process_frame
			line += "  %s: flicker %.2f, off by %.2f" % [move, _apart(still, await _picture()), _apart(still, moving)]
			still.save_png("res://artifacts/mode_%s_%s_still.png" % [mode, move])
		print(line)
	quit()


func _place(move: String, i: int) -> void:
	var direction: Vector3 = MOVES[move][1].rotated(Vector3.UP, MOVES[move][3] * (i + 1))
	var at: Vector3 = MOVES[move][0] + MOVES[move][2] * (i + 1)
	_camera.look_at_from_position(at, at + direction)


func _picture() -> Image:
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	image.convert(Image.FORMAT_RGB8)
	return image


# Mean difference of two pictures, in steps of 1/255.
func _apart(a: Image, b: Image) -> float:
	var one := a.get_data()
	var two := b.get_data()
	var sum := 0
	for i in range(0, one.size(), 31):
		sum += absi(one[i] - two[i])
	return sum / (one.size() / 31.0)
