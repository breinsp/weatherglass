<div align="center">

# Weatherglass

**Dynamic weather for Godot 4: volumetric clouds, day and night, fog, rain, snow, lightning and thunder. One node, no textures.**

[Quick start](#quick-start) · [How fast is it?](#how-fast-is-it) · [How it works](docs/how-it-works.md) · [What it cannot do](#what-it-cannot-do)

<img src="docs/images/lake.jpg" alt="A village by a misty lake at sunset, with god rays between glowing clouds" width="900">

</div>

> [!NOTE]
> **This repository was built by Claude**, Anthropic's AI model, under the direction of
> [breinsp](https://github.com/breinsp). That covers the code, the tests and the documentation.
> It is a first version. Expect mistakes, and check anything you want to rely on.

| | |
|---|---|
| ![Low sun behind broken clouds with glowing edges, over a hazy valley](docs/images/sunset.jpg) | ![Shafts of light falling from gaps in the clouds onto hills](docs/images/rays.jpg) |
| ![White clouds and their shadows on green hills](docs/images/fair.jpg) | ![Cloud tops seen from an aircraft's height, with shadows on the ground](docs/images/above.jpg) |
| ![Moon, stars and moonlit clouds](docs/images/night.jpg) | ![Rain falling between houses under a dark sky](docs/images/storm.jpg) |
| ![Snow falling on a gray day](docs/images/snow.jpg) | ![Between towering clouds, with small billows on their sides](docs/images/between.jpg) |

## What it does

- **Clouds** that are really there: ray-marched on the GPU, lit by the sun or the moon, and you can fly
  over, under and through them.
- **Shadows** of these clouds on the ground, moving with the wind.
- **God rays**: shafts of light between the shadows of clouds, and around houses and trees in front of the sun.
- **Day and night**: a sky worked out from what air does to sunlight, with sunsets, a moon, stars, and a sun
  that follows latitude and season. It drives your `DirectionalLight3D`.
- **Fog and haze** that lie in valleys and glow towards the sun.
- **Rain and snow** in one draw call, which stay out from under roofs.
- **Lightning** inside the clouds, and **thunder** that follows as late as sound is slow: a crack from close by, a long
  rumble from far away.
- **The sound of rain**, from single drops to a roar, which drums on the roof when you step under one.
- **Change**: blend from any weather to any other, or let a forecast do it.
- **Multiplayer**: the whole sky fits in a small dictionary that a server can send.

## Quick start

You need Godot 4.7 with the Forward+ renderer. Other versions have not been tried.

1. Copy `addons/weatherglass` into your project's `addons` folder. There is no plugin to turn on.
2. Add a `Weatherglass` node to your scene.
3. Give its `weather` one of the files in `addons/weatherglass/weather`.

It uses the first `WorldEnvironment` and `DirectionalLight3D` it finds, or the ones you give it, and makes its own where
there is none. To get its sky in an environment of yours, use a `ShaderMaterial` with `shaders/sky.gdshader` as the
sky's material.
Turn off the environment's own fog, or you will have both.

```gdscript
@onready var sky: Weatherglass = $Weatherglass

func _ready() -> void:
	sky.day_minutes = 24.0  # a day and a night in 24 minutes
	sky.change_weather(preload("res://addons/weatherglass/weather/storm.tres"), 60.0)
	sky.sound_bus = &"World"  # rain and thunder play on this audio bus of yours
```

From C#, use it like any GDScript node: `node.Call("change_weather", storm, 60.0)`.

Nine kinds of weather come with it: clear, fair, broken, towering, overcast, rain, storm, snow and fog. Make your
own as a `WeatherglassWeather` resource.

**In multiplayer**, send `sky.get_state()` from the server now and then, and call `sky.set_state(state)` on the
clients. Forecast and lightning are random, so leave `forecast` empty on clients, and send strikes yourself if
they matter to the game.

**Sound**: `rain_volume` and `thunder_volume` set how loud it is, and 0 turns it off. To play thunder of your own, connect
to `lightning_struck`. Every file in `addons/weatherglass/sounds` can be replaced or left out.

**Wet ground**: `sky.wetness` rises in the rain and falls afterwards. Hand it to your materials, as the demo does.

### The demo

```
git clone https://github.com/breinsp/weatherglass
```

Open the folder in Godot and press play. Keys 1 to 9 change the weather, left and right the time.

## How fast is it?

GPU time per frame for clouds, their shadows, fog and god rays, at 1920 × 1080 on a GeForce RTX 5060 Ti, in milliseconds
(median of 150 frames):

| View | Low | Medium | High |
|---|---|---|---|
| Fair weather, from the ground | 0.25 | 0.42 | 0.61 |
| Low sun behind broken clouds, with god rays | 0.37 | 0.75 | 1.09 |
| Above broken clouds | 0.28 | 0.54 | 0.77 |
| Inside the cloud layer | 0.34 | 0.83 | 1.38 |
| Storm | 0.21 | 0.32 | 0.43 |
| Overcast | 0.29 | 0.52 | 0.80 |

The shadows are 0.02 to 0.03 ms of that. The god rays are 0.03 to 0.05 ms, and up to 0.11 ms while the camera looks
into a low sun; `god_rays = 0` saves all of it. The script takes about 0.05 ms per frame on the CPU, and 0.14 ms while
the weather changes. Sky, rain and snow are drawn by Godot and are not in the table. It has only been measured on
this one card. Measure on yours:

```
godot --path . -s res://tools/shots.gd -- --bench
```

## What it cannot do

- Only Forward+, one view (no VR), and perspective cameras.
- The clouds are not in reflections. Their light on the scene is: under a closed cover the world turns gray.
- Cloud shadows darken the finished picture. In a cloud's shadow, lamps and glowing things get darker too.
- Glass, water and particles are drawn over clouds and fog, and get neither their fog nor their shadow.
- Houses, trees and mountains only throw god rays while the sun is in the picture or just outside it. Clouds always do,
  until the sun is about to set.
- No puddles or splashes, and no sound of wind. Every roof sounds the same, whatever it is made of.
- The sounds are worked out, not recorded, and were made by looking at measurements, not by listening.
- One layer of clouds. No high cirrus above it.
- Tried with MSAA, TAA, FSR 1 and FSR 2, with Vulkan and Direct3D 12, in the editor, and packed as for an exported
  game. Not tried: other graphics cards, other systems than Windows, and a finished export with its own executable.

## License

[0BSD](LICENSE): do what you want, no need to name anyone.
