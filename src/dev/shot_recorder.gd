class_name ShotRecorder
extends Node
## Dev tool: saves a screenshot every second into a folder. Added by the match
## when the game is started with `-- --shots=/some/folder`.

var folder := ""
var interval := 1.0

var _time := 0.0
var _next := 0.5


func _process(dt: float) -> void:
	_time += dt
	if folder == "" or _time < _next:
		return
	var path := "%s/shot_%04.1f.png" % [folder, _next]
	_next += interval
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
