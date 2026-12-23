#!/usr/bin/env bash
# Runs Godot. Set GODOT_BIN, or have it installed with GodotEnv.
GODOT_BIN="${GODOT_BIN:-$(find "$HOME/AppData/Roaming/godotenv/godot/versions" -name '*_console.exe' 2>/dev/null | sort | tail -n1)}"
exec "${GODOT_BIN:-godot}" "$@"
