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
		Id.ISLES:
			pond.name = "LAKE OF THE ISLES"
			pond.town = "Minneapolis"
			pond.blurb = "Night hockey under the floodlights"
			pond.sky_top = Color(0.012, 0.022, 0.06)
			pond.sky_horizon = Color(0.13, 0.11, 0.17)
			pond.sky_curve = 0.2
			pond.ground = Color(0.05, 0.06, 0.1)
			pond.stars = 0.75
			# A little moonlight for the shore. The rink has floodlights: a bank
			# behind each shoulder of the camera, and the two towers on the far bank.
			pond.sun_dir = Vector3(0.6, -0.5, 0.62)
			pond.sun_color = Color(0.55, 0.66, 1.0)
			pond.sun_energy = 0.3
			pond.sun_disc = 2.4
			pond.shadow_blur = 2.2
			pond.fill_energy = 0.0
			pond.floods = [
				[Vector3(-18.0, 17.0, 27.0), Vector3(-5.0, 0.0, -2.0), 2.7, 46.0, true],
				[Vector3(18.0, 17.0, 27.0), Vector3(5.0, 0.0, -2.0), 2.7, 46.0, true],
				[Vector3(-13.5, 5.2, -13.0), Vector3(-4.0, 0.0, 3.0), 1.5, 62.0, false],
				[Vector3(13.5, 5.2, -13.0), Vector3(4.0, 0.0, 3.0), 1.5, 62.0, false],
			]
			pond.ambient = 1.0
			pond.ambient_color = Color(0.17, 0.22, 0.36)
			pond.fog_color = Color(0.03, 0.04, 0.08)
			pond.fog_begin = 24.0
			pond.fog_end = 170.0
			pond.fog_curve = 0.9
			pond.fog_density = 0.9
			pond.fog_sky = 0.0
			pond.glow = 0.85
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
			pond.sky_top = Color(0.09, 0.3, 0.72)
			pond.sky_horizon = Color(0.66, 0.82, 0.96)
			pond.sky_curve = 0.1
			pond.ground = Color(0.8, 0.86, 0.95)
			pond.sun_dir = Vector3(-0.42, -0.62, 0.52)
			pond.sun_color = Color(1.0, 0.96, 0.88)
			pond.sun_energy = 1.6
			pond.sun_disc = 6.0
			pond.shadow_blur = 0.9
			pond.fill_color = Color("cfe4ff")
			pond.fill_energy = 0.42
			pond.ambient = 0.86
			pond.fog_color = Color(0.8, 0.88, 0.98)
			pond.fog_begin = 40.0
			pond.fog_end = 420.0
			pond.fog_density = 0.5
			pond.glow = 0.35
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
			pond.sky_top = Color(0.62, 0.66, 0.72)
			pond.sky_horizon = Color(0.86, 0.88, 0.91)
			pond.sky_curve = 0.3
			pond.ground = Color(0.8, 0.83, 0.88)
			pond.sun_dir = Vector3(0.3, -0.8, 0.5)
			pond.sun_color = Color(0.93, 0.95, 1.0)
			pond.sun_energy = 0.78
			pond.sun_disc = 0.0
			pond.shadow_blur = 4.0
			pond.fill_color = Color("e4ecf7")
			pond.fill_energy = 0.5
			pond.ambient = 1.25
			pond.fog_color = Color(0.86, 0.88, 0.92)
			pond.fog_begin = 3.0
			pond.fog_end = 78.0
			pond.fog_density = 0.95
			pond.fog_sky = 0.85
			pond.glow = 0.4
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
			pond.sky_top = Color(0.2, 0.3, 0.5)
			pond.sky_horizon = Color(1.0, 0.66, 0.52)
			pond.sky_curve = 0.07
			pond.ground = Color(0.55, 0.58, 0.7)
			# The sun is just up over the open lake, on the far side of the rink.
			pond.sun_dir = Vector3(-0.56, -0.2, 0.62)
			pond.sun_color = Color(1.0, 0.66, 0.5)
			pond.sun_energy = 1.7
			pond.sun_disc = 9.0
			pond.sun_gloss = 0.12
			pond.shadow_blur = 1.6
			pond.fill_dir = Vector3(0.6, -0.5, -0.7)
			pond.fill_color = Color("bcd0ff")
			pond.fill_energy = 0.5
			pond.ambient = 0.9
			pond.fog_color = Color(0.9, 0.74, 0.74)
			pond.fog_begin = 12.0
			pond.fog_end = 240.0
			pond.fog_density = 0.8
			pond.fog_sky = 0.25
			pond.glow = 0.6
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
			pond.sky_top = Color(0.006, 0.02, 0.05)
			pond.sky_horizon = Color(0.03, 0.13, 0.13)
			pond.sky_curve = 0.16
			pond.ground = Color(0.03, 0.07, 0.09)
			pond.stars = 1.0
			# A full moon, high over the camera's left shoulder.
			pond.sun_dir = Vector3(0.48, -0.66, -0.5)
			pond.sun_color = Color(0.72, 0.84, 1.0)
			pond.sun_energy = 1.0
			pond.sun_disc = 3.2
			pond.shadow_blur = 1.5
			# A faint green wash from the lights over the far shore.
			pond.fill_dir = Vector3(-0.3, -0.5, 0.8)
			pond.fill_color = Color(0.5, 1.0, 0.78)
			pond.fill_energy = 0.14
			pond.ambient = 1.0
			pond.ambient_color = Color(0.12, 0.22, 0.32)
			pond.fog_color = Color(0.015, 0.05, 0.065)
			pond.fog_begin = 26.0
			pond.fog_end = 200.0
			pond.fog_curve = 0.9
			pond.fog_density = 0.85
			pond.fog_sky = 0.0
			pond.glow = 0.9
			pond.snowfall = 0
			pond.ice_deep = Color(0.07, 0.2, 0.3)
			pond.ice_milky = Color(0.42, 0.62, 0.72)
			pond.wind = 0.06
			pond.crowd = 0.45
			pond.distant = "ice"
	return pond


static func title(which: int) -> String:
	return named(which).name
