@tool
class_name WeatherglassWeather
extends Resource
## One kind of weather: its clouds, haze, wind and what falls from it.
##
## Give one to [member Weatherglass.weather], or let the sky change to it with [method Weatherglass.change_weather].

@export_group("Clouds")
## Share of the sky that has clouds.
@export_range(0.0, 1.0, 0.01) var coverage := 0.35
## How much light a meter of cloud takes away.
@export_range(0.002, 0.2, 0.001) var density := 0.045
## 0 gives flat sheets, 1 towers that fill the whole layer.
@export_range(0.0, 1.0, 0.01) var tallness := 0.45
## Height of the flat underside, in meters.
@export_range(100.0, 8000.0, 10.0, "or_greater", "suffix:m") var bottom := 1400.0
## Greatest height a cloud can reach, in meters.
@export_range(200.0, 14000.0, 10.0, "or_greater", "suffix:m") var top := 3400.0
## How much the edges are torn.
@export_range(0.0, 1.0, 0.01) var wispiness := 0.75

@export_group("Air")
## How far one can see at the ground, in meters.
@export_range(20.0, 200000.0, 1.0, "exp", "suffix:m") var visibility := 60000.0
## How high the haze or fog reaches, in meters.
@export_range(5.0, 5000.0, 1.0, "exp", "suffix:m") var fog_height := 1000.0
@export_range(0.0, 60.0, 0.1, "or_greater", "suffix:m/s") var wind_speed := 8.0

@export_group("Rain and snow")
## How hard it rains or snows.
@export_range(0.0, 1.0, 0.01) var precipitation := 0.0
## 0 is rain, 1 is snow.
@export_range(0.0, 1.0, 0.01) var snow := 0.0
## Lightning strikes per minute.
@export_range(0.0, 60.0, 0.1) var lightning := 0.0

const NUMBERS: Array[StringName] = [
	&"coverage", &"density", &"tallness", &"bottom", &"top", &"wispiness", &"visibility", &"fog_height",
	&"wind_speed", &"precipitation", &"snow", &"lightning",
]
# These are felt as ratios: half way from 100 m to 10 km of visibility is 1 km.
const _RATIOS: Array[StringName] = [&"visibility", &"fog_height"]


## A weather between this one and [param other].
func blended(other: WeatherglassWeather, amount: float) -> WeatherglassWeather:
	var result := WeatherglassWeather.new()
	for key in NUMBERS:
		var a: float = get(key)
		var b: float = other.get(key)
		result.set(key, a * pow(b / a, amount) if key in _RATIOS else lerpf(a, b, amount))
	# What falls keeps its kind while it fades in or out.
	if precipitation <= 0.0:
		result.snow = other.snow
	elif other.precipitation <= 0.0:
		result.snow = snow
	return result


## All values as numbers, to send or to save. See [method unpacked].
func packed() -> PackedFloat32Array:
	var result := PackedFloat32Array()
	for key in NUMBERS:
		result.append(get(key))
	return result


## The weather that [method packed] made these numbers from.
static func unpacked(numbers: PackedFloat32Array) -> WeatherglassWeather:
	var result := WeatherglassWeather.new()
	for i in mini(NUMBERS.size(), numbers.size()):
		result.set(NUMBERS[i], numbers[i])
	return result
