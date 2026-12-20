class_name Pond
extends RefCounted
## A place to play: its name, the light and weather, the colour of its ice and
## how it sounds. What stands on the shore is built by Scenery, which has one
## `_dress_...` function per pond.
##
## Every pond has the same rink, so the hockey plays the same on all of them.

enum Id { NOKOMIS, ISLES, GULL, BEMIDJI, DULUTH, GUNFLINT }

const COUNT := 6

var id := Id.NOKOMIS
var name := ""
var town := ""
## One line for the menu.
var blurb := ""
## Broadcast outdoor weather/ice telemetry strip shown during the opening shot.
var weather_line := ""

var sky_top := Color(0.2, 0.38, 0.66)
var sky_horizon := Color(0.98, 0.8, 0.66)
var sky_curve := 0.12
## The half of the sky below the horizon, which mostly tints reflections.
var ground := Color(0.75, 0.8, 0.88)
var sky_energy := 1.0
## 0 for a day sky. Above that, how bright the stars are.
var stars := 0.0

## Which way the main light travels, and what it looks like. At night this is
## the moon or the floodlights.
var sun_dir := Vector3(0.75, -0.3, 0.45)
var sun_color := Color(1.0, 0.81, 0.60)
var sun_energy := 1.85
## Size of the disc drawn in the sky, in degrees.
var sun_disc := 12.0
## How strongly the main light glints off the ice. Lower it for a low sun
## that would otherwise white out a strip of the rink.
var sun_gloss := 1.0
var shadow_blur := 1.35
## A second, weaker light from the other side. It stands in for light bounced
## off the snow by day and for a second bank of floodlights at night.
var fill_dir := Vector3(-0.65, -0.45, -0.8)
var fill_color := Color("d1e6ff")
var fill_energy := 0.38
var ambient := 0.78
## Floodlights for a night game, each [where it hangs, where it points,
## brightness, width of its beam in degrees, whether it casts shadows].
## Unlike the sun they light the rink and leave the shore dark.
var floods: Array = []
var flood_color := Color(0.93, 0.97, 1.0)
## At night the sky is too dark to light anything, so the ambient light gets
## a colour of its own. Left clear by day, when the sky does the job.
var ambient_color := Color(0, 0, 0, 0)

var fog_color := Color(0.86, 0.88, 0.95)
var fog_begin := 6.0
var fog_end := 155.0
var fog_density := 0.65
## Above 1 the fog holds off until the distance; below 1 it closes in early.
var fog_curve := 1.7
var fog_sky := 0.1
var glow := 0.5
var exposure := 1.0
var saturation := 1.06
var contrast := 1.05

## Winter sky clouds, scattering halo and night atmosphere.
var cloud_lit := Color(1.0, 0.86, 0.70)
var cloud_shadow := Color(0.36, 0.44, 0.58)
var cloud_cover := 0.48
var cirrus := 0.44
var cloud_speed := 0.011
var sun_halo_color := Color(1.0, 0.78, 0.52)
var sun_halo := 0.65
var milky_way := 0.0
var city_glow := 0.0
var aurora_glow := 0.0

## Volumetric winter air (Balanced and Cinematic presets).
var vfog_density := 0.0048
var vfog_albedo := Color(0.95, 0.90, 0.86)
var vfog_emission := Color(0.0, 0.0, 0.0)
var vfog_anisotropy := 0.62
var vfog_length := 94.0
var vfog_sky := 0.16
var snow_sparkle := 0.55

## Falling snow: how many flakes, how big, how fast, and which way it blows.
var snowfall := 260
var flake := 0.05
var flake_speed := 2.1
var snow_wind := Vector3(0.3, -0.15, 0.0)

var ice_deep := Color(0.27, 0.47, 0.59)
var ice_milky := Color(0.64, 0.79, 0.85)

## Loudness of the wind loop and of the crowd after a goal.
var wind := 0.095
var crowd := 1.0
## A sound that carries across the lake now and then: "" for none.
var distant := ""


static func named(which: int) -> Pond:
	var pond := Pond.new()
	pond.id = posmod(which, COUNT) as Id
	match pond.id:
		Id.NOKOMIS:
			pond.name = "LAKE NOKOMIS"
			pond.town = "Minneapolis"
			pond.blurb = "Golden hour at the pond hockey festival"
			pond.weather_line = "14°F  •  GOLDEN HOUR  •  LIGHT FLURRIES"
			pond.ice_deep = Color("426880")
			pond.ice_milky = Color("95b1c5")
			pond.sun_dir = Vector3(0.56, -0.38, 0.73)
			pond.sun_color = Color("ffc688")
			pond.sun_energy = 2.15
			pond.sun_gloss = 0.13
			pond.sun_disc = 3.0
			pond.sky_top = Color("1b4478")
			pond.sky_horizon = Color("ffbc7c")
			pond.sky_curve = 0.11
			pond.ground = Color("76869c")
			pond.cloud_lit = Color("ffd5a0")
			pond.cloud_shadow = Color("3b4d6e")
			pond.cloud_cover = 0.54
			pond.cirrus = 0.58
			pond.cloud_speed = 0.010
			pond.sun_halo_color = Color("ffa652")
			pond.sun_halo = 0.58
			pond.ambient_color = Color("b6cde8")
			pond.ambient = 0.56
			pond.fill_color = Color("a9ccf5")
			pond.fill_energy = 0.46
			pond.fog_begin = 24.0
			pond.fog_curve = 1.35
			pond.fog_density = 0.68
			pond.fog_color = Color("f6d4b8")
			pond.fog_sky = 0.03
			pond.vfog_density = 0.0028
			pond.vfog_albedo = Color("ffe0c0")
			pond.vfog_anisotropy = 0.66
			pond.vfog_length = 96.0
			pond.vfog_sky = 0.05
			pond.shadow_blur = 1.7
			pond.glow = 0.42
			pond.exposure = 1.03
			pond.saturation = 1.09
			pond.contrast = 1.07
			pond.snow_sparkle = 0.62
		Id.ISLES:
			pond.name = "LAKE OF THE ISLES"
			pond.town = "Minneapolis"
			pond.blurb = "Night hockey under the floodlights"
			pond.weather_line = "8°F  •  CLEAR NIGHT  •  FLOODLIGHTS"
			pond.sky_top = Color(0.007, 0.015, 0.044)
			pond.sky_horizon = Color(0.065, 0.072, 0.13)
			pond.sky_curve = 0.16
			pond.ground = Color(0.03, 0.042, 0.08)
			pond.stars = 0.96
			pond.cloud_lit = Color(0.18, 0.22, 0.34)
			pond.cloud_shadow = Color(0.025, 0.038, 0.08)
			pond.cloud_cover = 0.24
			pond.cirrus = 0.22
			pond.cloud_speed = 0.008
			pond.sun_halo_color = Color(0.42, 0.56, 0.88)
			pond.sun_halo = 0.26
			pond.city_glow = 0.34
			# A little moonlight for the shore. The rink has floodlights: a bank
			# behind each shoulder of the camera, and the two towers on the far bank.
			pond.sun_dir = Vector3(0.6, -0.5, 0.62)
			pond.sun_color = Color(0.58, 0.70, 1.0)
			pond.sun_energy = 0.34
			pond.sun_disc = 2.4
			pond.shadow_blur = 2.0
			pond.fill_energy = 0.0
			pond.floods = [
				[Vector3(-18.0, 17.0, 27.0), Vector3(-5.0, 0.0, -2.0), 3.1, 46.0, true],
				[Vector3(18.0, 17.0, 27.0), Vector3(5.0, 0.0, -2.0), 3.1, 46.0, true],
				[Vector3(-13.5, 5.2, -13.0), Vector3(-4.0, 0.0, 3.0), 1.8, 62.0, false],
				[Vector3(13.5, 5.2, -13.0), Vector3(4.0, 0.0, 3.0), 1.8, 62.0, false],
			]
			pond.ambient = 0.95
			pond.ambient_color = Color(0.16, 0.22, 0.36)
			pond.fog_color = Color(0.03, 0.042, 0.085)
			pond.fog_begin = 26.0
			pond.fog_end = 175.0
			pond.fog_curve = 0.95
			pond.fog_density = 0.82
			pond.fog_sky = 0.0
			pond.vfog_density = 0.0022
			pond.vfog_albedo = Color(0.24, 0.32, 0.48)
			pond.vfog_anisotropy = 0.68
			pond.vfog_length = 82.0
			pond.vfog_sky = 0.01
			pond.glow = 0.76
			pond.exposure = 1.06
			pond.saturation = 1.06
			pond.contrast = 1.08
			pond.snow_sparkle = 0.48
			pond.snowfall = 170
			pond.snow_wind = Vector3(0.12, -0.1, 0.0)
			pond.ice_deep = Color(0.17, 0.33, 0.47)
			pond.ice_milky = Color(0.55, 0.72, 0.82)
			pond.wind = 0.05
			pond.crowd = 0.85
		Id.GULL:
			pond.name = "GULL LAKE"
			pond.town = "Brainerd"
			pond.blurb = "A bluebird noon in an ice fishing village"
			pond.weather_line = "18°F  •  BLUEBIRD NOON  •  CRISP ICE"
			pond.sky_top = Color(0.038, 0.20, 0.60)
			pond.sky_horizon = Color(0.60, 0.80, 0.97)
			pond.sky_curve = 0.11
			pond.ground = Color(0.80, 0.88, 0.96)
			pond.cloud_lit = Color(1.0, 0.99, 0.97)
			pond.cloud_shadow = Color(0.42, 0.58, 0.78)
			pond.cloud_cover = 0.42
			pond.cirrus = 0.54
			pond.cloud_speed = 0.009
			pond.sun_halo_color = Color(1.0, 0.95, 0.84)
			pond.sun_halo = 0.42
			pond.sun_dir = Vector3(-0.46, -0.58, 0.58)
			pond.sun_color = Color(1.0, 0.96, 0.89)
			pond.sun_energy = 1.95
			pond.sun_gloss = 0.32
			pond.sun_disc = 5.0
			pond.shadow_blur = 0.95
			pond.fill_color = Color("b6d8ff")
			pond.fill_energy = 0.46
			pond.ambient = 0.78
			pond.fog_color = Color(0.76, 0.86, 0.97)
			pond.fog_begin = 46.0
			pond.fog_end = 420.0
			pond.fog_density = 0.44
			pond.fog_sky = 0.04
			pond.vfog_density = 0.0014
			pond.vfog_albedo = Color(0.86, 0.92, 1.0)
			pond.vfog_anisotropy = 0.52
			pond.vfog_length = 120.0
			pond.vfog_sky = 0.02
			pond.glow = 0.38
			pond.exposure = 1.03
			pond.saturation = 1.08
			pond.contrast = 1.07
			pond.snow_sparkle = 0.85
			pond.snowfall = 0
			pond.ice_deep = Color(0.2, 0.44, 0.62)
			pond.ice_milky = Color(0.66, 0.82, 0.9)
			pond.wind = 0.07
			pond.crowd = 0.9
			pond.distant = "ice"
		Id.BEMIDJI:
			pond.name = "LAKE BEMIDJI"
			pond.town = "Bemidji"
			pond.blurb = "Heavy snow, with Paul and Babe looking on"
			pond.weather_line = "4°F  •  HEAVY SNOW  •  18 MPH WIND"
			pond.sky_top = Color(0.30, 0.36, 0.44)
			pond.sky_horizon = Color(0.75, 0.80, 0.86)
			pond.sky_curve = 0.24
			pond.ground = Color(0.72, 0.77, 0.83)
			pond.cloud_lit = Color(0.84, 0.88, 0.92)
			pond.cloud_shadow = Color(0.32, 0.38, 0.46)
			pond.cloud_cover = 0.92
			pond.cirrus = 0.18
			pond.cloud_speed = 0.032
			pond.sun_halo_color = Color(0.88, 0.92, 0.98)
			pond.sun_halo = 0.24
			pond.sun_dir = Vector3(0.34, -0.74, 0.52)
			pond.sun_color = Color(0.90, 0.94, 1.0)
			pond.sun_energy = 0.94
			pond.sun_disc = 0.0
			pond.shadow_blur = 3.8
			pond.fill_color = Color("d8e5f5")
			pond.fill_energy = 0.56
			pond.ambient = 1.04
			pond.fog_color = Color(0.80, 0.84, 0.89)
			pond.fog_begin = 5.0
			pond.fog_end = 82.0
			pond.fog_density = 0.88
			pond.fog_sky = 0.22
			pond.vfog_density = 0.0135
			pond.vfog_albedo = Color(0.84, 0.89, 0.94)
			pond.vfog_anisotropy = 0.35
			pond.vfog_length = 68.0
			pond.vfog_sky = 0.24
			pond.glow = 0.48
			pond.exposure = 1.03
			pond.saturation = 1.05
			pond.contrast = 1.08
			pond.snow_sparkle = 0.18
			pond.snowfall = 3000
			pond.flake = 0.085
			pond.flake_speed = 3.0
			pond.snow_wind = Vector3(1.7, -0.5, 0.25)
			pond.ice_deep = Color(0.36, 0.52, 0.62)
			pond.ice_milky = Color(0.78, 0.86, 0.9)
			pond.wind = 0.2
			pond.crowd = 0.9
		Id.DULUTH:
			pond.name = "DULUTH HARBOR"
			pond.town = "Duluth"
			pond.blurb = "First light by the Aerial Lift Bridge"
			pond.weather_line = "6°F  •  FIRST LIGHT  •  LAKE BREEZE"
			pond.sky_top = Color(0.08, 0.14, 0.34)
			pond.sky_horizon = Color(1.0, 0.54, 0.36)
			pond.sky_curve = 0.09
			pond.ground = Color(0.45, 0.48, 0.62)
			pond.cloud_lit = Color(1.0, 0.68, 0.44)
			pond.cloud_shadow = Color(0.20, 0.24, 0.42)
			pond.cloud_cover = 0.64
			pond.cirrus = 0.60
			pond.cloud_speed = 0.016
			pond.sun_halo_color = Color(1.0, 0.46, 0.24)
			pond.sun_halo = 0.68
			# The sun is just up over the open lake, on the far side of the rink.
			pond.sun_dir = Vector3(-0.60, -0.21, 0.62)
			pond.sun_color = Color(1.0, 0.62, 0.42)
			pond.sun_energy = 2.05
			pond.sun_disc = 6.5
			pond.sun_gloss = 0.16
			pond.shadow_blur = 1.6
			pond.fill_dir = Vector3(0.6, -0.5, -0.7)
			pond.fill_color = Color("9ab8f5")
			pond.fill_energy = 0.54
			pond.ambient = 0.72
			pond.fog_color = Color(0.90, 0.66, 0.62)
			pond.fog_begin = 15.0
			pond.fog_end = 240.0
			pond.fog_density = 0.72
			pond.fog_sky = 0.06
			pond.vfog_density = 0.0038
			pond.vfog_albedo = Color(0.95, 0.74, 0.66)
			pond.vfog_anisotropy = 0.70
			pond.vfog_length = 108.0
			pond.vfog_sky = 0.08
			pond.glow = 0.56
			pond.exposure = 1.06
			pond.saturation = 1.10
			pond.contrast = 1.07
			pond.snow_sparkle = 0.55
			pond.snowfall = 90
			pond.snow_wind = Vector3(1.1, -0.1, 0.4)
			pond.ice_deep = Color(0.19, 0.35, 0.5)
			pond.ice_milky = Color(0.62, 0.74, 0.84)
			pond.wind = 0.16
			pond.crowd = 0.8
			pond.distant = "ship"
		Id.GUNFLINT:
			pond.name = "GUNFLINT LAKE"
			pond.town = "Gunflint Trail"
			pond.blurb = "Black ice under the northern lights"
			pond.weather_line = "-6°F  •  BLACK ICE  •  NORTHERN LIGHTS"
			pond.sky_top = Color(0.004, 0.011, 0.032)
			pond.sky_horizon = Color(0.018, 0.075, 0.088)
			pond.sky_curve = 0.15
			pond.ground = Color(0.02, 0.048, 0.068)
			pond.stars = 1.25
			pond.milky_way = 0.90
			pond.aurora_glow = 0.22
			pond.cloud_lit = Color(0.16, 0.30, 0.34)
			pond.cloud_shadow = Color(0.02, 0.05, 0.08)
			pond.cloud_cover = 0.14
			pond.cirrus = 0.18
			pond.cloud_speed = 0.007
			pond.sun_halo_color = Color(0.52, 0.72, 0.96)
			pond.sun_halo = 0.45
			# A full moon, high over the camera's left shoulder.
			pond.sun_dir = Vector3(0.48, -0.62, -0.52)
			pond.sun_color = Color(0.72, 0.84, 1.0)
			pond.sun_energy = 1.15
			pond.sun_disc = 3.0
			pond.shadow_blur = 1.45
			# A faint green wash from the lights over the far shore.
			pond.fill_dir = Vector3(-0.3, -0.5, 0.8)
			pond.fill_color = Color(0.32, 1.0, 0.68)
			pond.fill_energy = 0.24
			pond.ambient = 0.95
			pond.ambient_color = Color(0.11, 0.21, 0.31)
			pond.fog_color = Color(0.015, 0.05, 0.065)
			pond.fog_begin = 26.0
			pond.fog_end = 200.0
			pond.fog_curve = 0.92
			pond.fog_density = 0.80
			pond.fog_sky = 0.0
			pond.vfog_density = 0.0016
			pond.vfog_albedo = Color(0.14, 0.28, 0.30)
			pond.vfog_anisotropy = 0.55
			pond.vfog_length = 96.0
			pond.vfog_sky = 0.01
			pond.glow = 0.82
			pond.exposure = 1.08
			pond.saturation = 1.08
			pond.contrast = 1.08
			pond.snow_sparkle = 0.60
			pond.snowfall = 0
			pond.ice_deep = Color(0.07, 0.2, 0.3)
			pond.ice_milky = Color(0.42, 0.62, 0.72)
			pond.wind = 0.06
			pond.crowd = 0.45
			pond.distant = "ice"
	return pond


static func title(which: int) -> String:
	return named(which).name
