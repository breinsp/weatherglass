# Tools

`godot.sh` finds and runs Godot from Git Bash. Set `GODOT_BIN` if it does not find yours.

| | |
|---|---|
| Import first, after cloning or changing a `.glslinc` | `tools/godot.sh --headless --path . --import` |
| Tests that need no graphics card | `tools/godot.sh --headless --path . -s res://test/run.gd` |
| Pictures of every weather, to `artifacts/` | `tools/godot.sh --path . -s res://tools/shots.gd` |
| Some of them, in some quality | `tools/godot.sh --path . -s res://tools/shots.gd -- fair storm --ultra` |
| Every kind of anti-aliasing and upscaling, still and moving | `tools/godot.sh --path . -s res://tools/modes.gd` |
| A picture of a lake at sunset, with as much weather as fits | `tools/godot.sh --path . -s res://tools/thumbnail.gd` |
| Make the sounds of rain and thunder again (Python with numpy, ffmpeg) | `python tools/sounds.py` |
| GPU times | `tools/godot.sh --path . -s res://tools/shots.gd -- --bench` |

Godot does not notice changes in `.glslinc` files. Delete `.godot/imported/*.glsl-*` and import again.
