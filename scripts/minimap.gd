class_name Minimap
extends Control
## Minimapa giratorio con las calles reales de OpenStreetMap.

var segments: Array = []
var player_pos := Vector3.ZERO
var view_yaw := 0.0
var markers: Array = []   # {pos:Vector3, color:Color}
var range_m := 260.0

func _ready() -> void:
	custom_minimum_size = Vector2(190, 190)
	mouse_filter = MOUSE_FILTER_IGNORE

func refresh() -> void:
	queue_redraw()

func _to_map(world: Vector2, center: Vector2, scale_px: float) -> Vector2:
	var rel := world - center
	# Rota el mundo para que la dirección de la cámara quede hacia arriba.
	var c := cos(view_yaw)
	var s := sin(view_yaw)
	var rotated := Vector2(rel.x * c - rel.y * s, rel.x * s + rel.y * c)
	return size * 0.5 + Vector2(rotated.x, rotated.y) * scale_px

func _draw() -> void:
	var center2 := Vector2(player_pos.x, player_pos.z)
	var scale_px := size.x * 0.5 / range_m
	draw_circle(size * 0.5, size.x * 0.5, Color(0.10, 0.13, 0.10, 0.82))
	draw_arc(size * 0.5, size.x * 0.5 - 2.0, 0, TAU, 48, Color(0.9, 0.85, 0.7, 0.9), 2.5)
	for seg in segments:
		var a: Vector2 = seg["a"]
		var b: Vector2 = seg["b"]
		if a.distance_to(center2) > range_m * 1.5 and b.distance_to(center2) > range_m * 1.5:
			continue
		var kind: String = seg["kind"]
		var col := Color(0.75, 0.73, 0.68, 0.9)
		var w := 2.0
		if kind in ["primary", "trunk", "secondary"]:
			col = Color(0.98, 0.78, 0.35, 0.95)
			w = 3.5
		elif kind in ["track", "path", "footway"]:
			col = Color(0.55, 0.52, 0.45, 0.6)
			w = 1.2
		draw_line(_to_map(a, center2, scale_px), _to_map(b, center2, scale_px), col, w)
	for marker in markers:
		var p: Vector3 = marker["pos"]
		var mp := _to_map(Vector2(p.x, p.z), center2, scale_px)
		if mp.distance_to(size * 0.5) < size.x * 0.5 - 6.0:
			draw_circle(mp, 4.5, marker["color"])
	# Norte orbitando el borde.
	var north := _to_map(center2 + Vector2(0, -range_m * 0.92), center2, scale_px)
	draw_circle(north, 10.0, Color(0.12, 0.12, 0.14, 0.9))
	draw_string(get_theme_default_font(), north + Vector2(-4, 5), "N",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color.WHITE)
	# Jugador siempre hacia arriba.
	var c := size * 0.5
	draw_colored_polygon(PackedVector2Array([c + Vector2(0, -11), c + Vector2(7, 8), c + Vector2(-7, 8)]),
		Color(0.35, 0.85, 1.0))
	draw_arc(c, 13.0, -2.2, -0.9, 12, Color(0.35, 0.85, 1.0, 0.7), 2.0)
