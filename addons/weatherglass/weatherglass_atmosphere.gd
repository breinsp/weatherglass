class_name WeatherglassAtmosphere
## What air does to sunlight. The same model as sky.gdshader, for the few colors that the script needs:
## the light of the sun, of the sky and of the haze. Lengths are in kilometers.

const PLANET := 6360.0
const TOP := 60.0
const RAYLEIGH_HEIGHT := 8.0
const MIE_HEIGHT := 1.2
const RAYLEIGH := Vector3(5.8e-3, 13.5e-3, 33.1e-3)
const MIE := 4.0e-3
## Ozone takes orange out of low light and keeps the twilight blue. Counted as if it lay like the air.
const OZONE := Vector3(1.2e-3, 3.5e-3, 0.16e-3)


## Air between a point and space, in kilometers of air as dense as on the ground (Schüler's approximation).
static func air_mass(altitude: float, up: float, scale: float) -> float:
	var x := PLANET / scale
	var h := altitude / scale
	var c := sqrt(x + h)
	if up >= 0.0:
		return scale * c / (c * up + 1.0) * exp(-h)
	var x0 := sqrt(1.0 - up * up) * (x + h)
	return scale * (2.0 * sqrt(x0) * exp(minf(x - x0, 60.0)) - c / (1.0 - c * up) * exp(-h))


## Share of the light that arrives from space at an altitude.
static func sunlight(altitude: float, up: float) -> Vector3:
	var r := minf(air_mass(altitude, up, RAYLEIGH_HEIGHT), 1e5)
	var m := minf(air_mass(altitude, up, MIE_HEIGHT), 1e5)
	var depth := (RAYLEIGH + OZONE) * r + Vector3.ONE * (MIE * 1.1 * m)
	return Vector3(exp(-depth.x), exp(-depth.y), exp(-depth.z))


## Color of the clear sky, for a sun that lights a white wall with 1.
static func sky(direction: Vector3, sun: Vector3) -> Vector3:
	const STEPS := 8
	var up := maxf(direction.y, 0.0)
	var length := -PLANET * up + sqrt(PLANET * PLANET * up * up + 2.0 * PLANET * TOP + TOP * TOP)
	var c := direction.dot(sun)
	var rayleigh_phase := 3.0 / (16.0 * PI) * (1.0 + c * c) + 0.035
	var mie_phase := _henyey_greenstein(c, 0.76) + 0.035
	var light := Vector3.ZERO
	var depth := Vector3.ZERO
	var from := 0.0
	for i in STEPS:
		var share := (i + 1.0) / STEPS
		var to := length * share * share
		var t := (from + to) * 0.5
		var part := to - from
		from = to
		var altitude := t * up + t * t * (1.0 - up * up) / (2.0 * PLANET)
		var sun_up := (sun.y * PLANET + t * c) / (PLANET + altitude)
		var r := exp(-altitude / RAYLEIGH_HEIGHT) * part
		var m := exp(-altitude / MIE_HEIGHT) * part
		var here := (RAYLEIGH + OZONE) * r + Vector3.ONE * (MIE * 1.1 * m)
		var middle := depth + here * 0.5
		var through := Vector3(exp(-middle.x), exp(-middle.y), exp(-middle.z))
		var lit := sunlight(altitude, clampf(sun_up, -1.0, 1.0))
		lit += (Vector3.ONE - lit) * (0.45 * smoothstep(0.05, 0.4, sun_up))
		light += lit * through * (RAYLEIGH * (r * rayleigh_phase) + Vector3.ONE * (MIE * m * mie_phase))
		depth += here
	return light * PI


static func _henyey_greenstein(c: float, g: float) -> float:
	return (1.0 - g * g) / (4.0 * PI * pow(1.0 + g * g - 2.0 * g * c, 1.5))
