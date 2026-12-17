class_name TouchControls
extends CanvasLayer
## HUD táctil completo para móvil (Godot 4.8): joystick virtual flotante,
## cámara orbital por arrastre con inercia, pinch-zoom y botones grandes
## multitáctiles por índice de toque (joystick + cámara + botones a la vez,
## sin robarse toques entre sí).
##
## Uso típico desde main:
##   var touch := TouchControls.new()
##   add_child(touch)
##   touch.apply_settings({...})            # opcional
##   touch.set_mode("foot")                 # "foot"|"vehicle"|"boat"|"swim"|"hidden"
##   touch.set_action_label("Subir al coche")
##   # cada frame / physics:
##   player.external_move = touch.move_vector
##   player.touch_sprint = touch.sprinting
##   player.swim_vertical = touch.swim_vertical
##   vehicle.touch_throttle = touch.vehicle_throttle
##   vehicle.touch_steer = touch.vehicle_steer
##   vehicle.touch_handbrake = touch.handbrake
##   # señales: action_pressed, jump_pressed, punch_pressed, map_pressed,
##   # pause_pressed, diary_pressed, camera_pressed, honk_pressed,
##   # siren_pressed, exit_vehicle_pressed,
##   # camera_dragged(relative) -> player.camera_drag(relative)
##   # camera_zoom(factor)      -> player.camera_zoom_by(factor)
##
## Convenciones (las mismas que ya usa main con teclado):
##   move_vector: pantalla, arriba = (0,-1) = avanzar (como W). Magnitud 0..1.
##   vehicle_throttle: +1 acelerar/remar, -1 freno/marcha atrás/remar atrás.
##   vehicle_steer: +1 izquierda (como A), -1 derecha (como D).
##   swim_vertical: +1 subir, -1 bajar.
##   camera_dragged ya lleva aplicada la sensibilidad de los ajustes.
##
## Detección: activo si hay pantalla táctil o tras el primer toque real;
## en PC queda oculto y no captura el ratón salvo force=true (para probar
## el layout en escritorio, el ratón actúa como un dedo). El modo por
## defecto es "hidden": main debe poner "foot" al empezar y "hidden" en
## menús/diálogos/pausa/mapa para que esos paneles reciban los toques.

signal action_pressed
signal punch_pressed
signal jump_pressed
signal map_pressed
signal pause_pressed
signal diary_pressed
signal camera_pressed
signal honk_pressed
signal siren_pressed
signal exit_vehicle_pressed
signal camera_dragged(relative: Vector2)
signal camera_zoom(factor: float)

const MODES := ["foot", "vehicle", "boat", "swim", "hidden"]
const DEADZONE := 0.12
const SPRINT_MAGNITUDE := 0.92
const NO_POINTER := -10000
const MOUSE_POINTER := -1
## Signo de la inclinación para girar. Si en el móvil real gira al revés
## de lo esperado, basta cambiarlo a -1.0 (ver nota en el informe).
const TILT_SIGN := 1.0

# --- Salidas públicas (leer cada frame) ---
var move_vector := Vector2.ZERO
var sprinting := false
var vehicle_throttle := 0.0
var vehicle_steer := 0.0
var swim_vertical := 0.0
var handbrake := false

var _settings := {
	"enabled": true,        # true = automático (táctil o primer toque)
	"force": false,         # true = mostrar también en PC (ratón = dedo)
	"left_handed": false,   # joystick a la derecha, botones a la izquierda
	"sensitivity": 1.0,     # cámara
	"button_scale": 1.0,
	"tilt_steering": false, # girar inclinando el móvil (vehicle/boat)
	"reduce_motion": false, # accesibilidad: sin inercia de cámara
	"haptics": true,        # vibración al pulsar
}
var _mode := "hidden"
var _seen_touch := false
var _built := false
var _scale := 1.0
var _action_label := ""
var _sprint_toggle := false
var _joy_sprint := false

var _root: Control
var _joy_view: JoystickView
var _buttons: Dictionary = {}       # id -> TouchButton
var _button_modes: Dictionary = {}  # id -> Array[String]
var _pointers: Dictionary = {}      # índice -> {role, id, pos, last}
var _joy_index := NO_POINTER
var _joy_origin := Vector2.ZERO
var _joy_knob := Vector2.ZERO
var _camera_velocity := Vector2.ZERO
var _pinch_prev_dist := 0.0
var _tilt_steer := 0.0
var _test_counts: Dictionary = {}


# ---------------------------------------------------------------- dibujo
class TouchButton:
	extends Control
	var label_text := ""
	var accent := Color(0.98, 0.72, 0.35)
	var is_pressed := false
	var toggled := false
	var dimmed := false
	var font_px := 19.0
	var _style := StyleBoxFlat.new()

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_style.set_border_width_all(2)
		_style.anti_aliasing = true

	func refresh() -> void:
		queue_redraw()

	func _draw() -> void:
		var rect := Rect2(Vector2.ZERO, size)
		var radius := int(minf(size.x, size.y) * 0.32)
		_style.set_corner_radius_all(radius)
		var alpha := 0.30 if dimmed and not is_pressed else 0.46
		_style.bg_color = Color(0.10, 0.13, 0.20, alpha)
		if is_pressed:
			_style.bg_color = Color(accent.r, accent.g, accent.b, 0.55)
		elif toggled:
			_style.bg_color = Color(accent.r, accent.g, accent.b, 0.38)
		_style.border_color = Color(accent.r, accent.g, accent.b,
			0.95 if is_pressed or toggled else 0.55)
		_style.set_border_width_all(3 if is_pressed or toggled else 2)
		draw_style_box(_style, rect)
		if label_text == "":
			return
		var font := get_theme_default_font()
		if font == null:
			return
		var lines := label_text.split("\n")
		var px := font_px
		# Encoger la fuente hasta que la línea más larga quepa.
		for line in lines:
			var w := font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, int(px)).x
			if w > size.x - 10.0 and w > 0.0:
				px = maxf(11.0, px * (size.x - 10.0) / w)
		var line_h := px * 1.12
		var y := size.y * 0.5 - line_h * float(lines.size() - 1) * 0.5 + px * 0.36
		var color := Color(1, 1, 1, 0.55 if dimmed and not is_pressed else 0.96)
		for line in lines:
			draw_string(font, Vector2(0, y), line, HORIZONTAL_ALIGNMENT_CENTER,
				size.x, int(px), color)
			y += line_h


class JoystickView:
	extends Control
	var active := false
	var origin := Vector2.ZERO
	var knob := Vector2.ZERO
	var radius := 78.0
	var hint_pos := Vector2.ZERO
	var hint_visible := false
	var sprint_visual := false

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		if hint_visible and not active:
			draw_circle(hint_pos, radius * 0.92, Color(0.10, 0.13, 0.20, 0.20))
			draw_arc(hint_pos, radius * 0.92, 0, TAU, 48,
				Color(1, 1, 1, 0.28), 2.0, true)
			draw_circle(hint_pos, radius * 0.40, Color(1, 1, 1, 0.20))
		if not active:
			return
		var ring := Color(0.98, 0.72, 0.35, 0.95) if sprint_visual \
			else Color(1, 1, 1, 0.55)
		draw_circle(origin, radius, Color(0.10, 0.13, 0.20, 0.34))
		draw_arc(origin, radius, 0, TAU, 56, ring, 3.0 if sprint_visual else 2.0, true)
		# Marcas cardinales.
		for dir in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
			draw_circle(origin + dir * radius * 0.80, 3.5, Color(1, 1, 1, 0.5))
		draw_line(origin, knob, Color(1, 1, 1, 0.35), 3.0, true)
		draw_circle(knob, radius * 0.42, Color(0.95, 0.97, 1.0, 0.55))
		draw_arc(knob, radius * 0.42, 0, TAU, 40, ring, 2.5, true)


# ---------------------------------------------------------------- ciclo
func _init() -> void:
	layer = 8  # sobre el HUD de main (capa 1), bajo nada más
	process_mode = Node.PROCESS_MODE_ALWAYS  # pausa/inercia aunque el árbol pause
	_build()


func _ready() -> void:
	if get_tree() and get_tree().root:
		get_tree().root.size_changed.connect(_relayout)
	_relayout()
	_refresh_visibility()


func _build() -> void:
	if _built:
		return
	_built = true
	_root = Control.new()
	_root.name = "TouchRoot"
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE  # nunca bloquea el centro
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_root)
	_joy_view = JoystickView.new()
	_joy_view.name = "Joystick"
	_joy_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(_joy_view)
	# id, etiqueta, modos en los que se ve
	var defs := [
		["action", "Acción", ["foot", "swim"]],
		["jump", "Saltar", ["foot"]],
		["punch", "Puño", ["foot"]],
		["sprint", "Correr", ["foot", "swim"]],
		["swim_up", "▲\nSubir", ["swim"]],
		["swim_down", "▼\nBajar", ["swim"]],
		["steer_left", "◀", ["vehicle", "boat"]],
		["steer_right", "▶", ["vehicle", "boat"]],
		["gas", "▲\nGas", ["vehicle", "boat"]],
		["brake", "▼\nFreno", ["vehicle", "boat"]],
		["handbrake", "Derrape", ["vehicle"]],
		["honk", "Claxon", ["vehicle"]],
		["siren", "Sirena", ["vehicle"]],
		["exit", "Salir", ["vehicle", "boat"]],
		["camera", "Cámara", ["foot", "vehicle", "boat", "swim"]],
		["diary", "Diario", ["foot", "vehicle", "boat", "swim"]],
		["map", "Mapa", ["foot", "vehicle", "boat", "swim"]],
		["pause", "Pausa", ["foot", "vehicle", "boat", "swim"]],
	]
	for def in defs:
		var b := TouchButton.new()
		b.name = "Btn_" + String(def[0])
		b.label_text = String(def[1])
		_root.add_child(b)
		_buttons[def[0]] = b
		_button_modes[def[0]] = def[2]
	_relayout()


# ---------------------------------------------------------------- API
func set_mode(mode: String) -> void:
	if not MODES.has(mode):
		push_warning("TouchControls: modo desconocido '%s'" % mode)
		return
	if mode == _mode:
		_relayout()
		_refresh_visibility()
		return
	_mode = mode
	_release_all_pointers()
	_camera_velocity = Vector2.ZERO
	_pinch_prev_dist = 0.0
	if mode in ["hidden", "vehicle", "boat"]:
		_sprint_toggle = false  # que no siga corriendo al bajar del coche
	if mode == "hidden":
		_reset_outputs()
	_relayout()
	_refresh_visibility()


func get_mode() -> String:
	return _mode


## Etiqueta contextual del botón grande de acción. Acepta el formato de
## main ("Acción: subir al coche") y le quita el prefijo. "" = sin acción
## cercana: el botón se atenúa pero sigue visible.
func set_action_label(text: String) -> void:
	var clean := text.strip_edges()
	for prefix in ["[E] ", "Acción: ", "Accion: ", "Acción:", "Accion:"]:
		if clean.begins_with(prefix):
			clean = clean.trim_prefix(prefix).strip_edges()
			break
	if clean == _action_label:
		return
	_action_label = clean
	_update_action_button()


func apply_settings(s: Dictionary) -> void:
	for key in _settings.keys():
		if s.has(key):
			_settings[key] = s[key]
	_settings["sensitivity"] = clampf(float(_settings["sensitivity"]), 0.3, 3.0)
	_settings["button_scale"] = clampf(float(_settings["button_scale"]), 0.7, 1.6)
	if not _touch_allowed():
		_release_all_pointers()
		_reset_outputs()
	_relayout()
	_refresh_visibility()


func get_settings() -> Dictionary:
	return _settings.duplicate()


## true si el HUD está visible y aceptando toques ahora mismo.
func is_active() -> bool:
	return _touch_allowed() and _mode != "hidden"


## true si el dispositivo/ajustes permiten controles táctiles, aunque el
## modo sea "hidden" (útil para que main recoloque minimapa/HUD al arrancar).
func touch_available() -> bool:
	return _touch_allowed()


func vibrate(ms: int) -> void:
	if ms <= 0 or not bool(_settings.get("haptics", true)):
		return
	if DisplayServer.is_touchscreen_available() or _seen_touch:
		Input.vibrate_handheld(clampi(ms, 1, 200))


# ---------------------------------------------------------------- estado
func _touch_allowed() -> bool:
	if bool(_settings["force"]):
		return true
	if not bool(_settings["enabled"]):
		return false
	return DisplayServer.is_touchscreen_available() or _seen_touch


func _reset_outputs() -> void:
	move_vector = Vector2.ZERO
	sprinting = false
	vehicle_throttle = 0.0
	vehicle_steer = 0.0
	swim_vertical = 0.0
	handbrake = false
	_joy_sprint = false


func _refresh_visibility() -> void:
	if not _built:
		return
	var active := is_active()
	_root.visible = active
	if not active:
		return
	for id in _buttons.keys():
		(_buttons[id] as TouchButton).visible = _button_modes[id].has(_mode)
	_joy_view.hint_visible = _mode in ["foot", "swim"]
	_joy_view.queue_redraw()
	_update_action_button()
	_sync_button_visuals()


func _update_action_button() -> void:
	if not _built:
		return
	var b := _buttons["action"] as TouchButton
	if _action_label == "":
		b.label_text = "Acción"
		b.dimmed = true
	else:
		b.label_text = _wrap_label(_action_label)
		b.dimmed = false
	b.refresh()


## Parte la etiqueta en líneas cortas para que no salga diminuta.
static func _wrap_label(text: String) -> String:
	var lines: Array[String] = []
	var current := ""
	for word in text.split(" ", false):
		if current == "":
			current = word
		elif (current + " " + word).length() <= 15:
			current += " " + word
		else:
			lines.append(current)
			current = word
	if current != "":
		lines.append(current)
	if lines.size() > 3:
		lines = lines.slice(0, 3)
		lines[2] = lines[2].left(14) + "…"
	return "\n".join(lines)


func _viewport_size() -> Vector2:
	if is_inside_tree() and get_viewport():
		var s := get_viewport().get_visible_rect().size
		if s.x > 10.0 and s.y > 10.0:
			return s
	return Vector2(1600, 900)


## Márgenes (izq, arr, der, abj) en píxeles lógicos según el área segura
## (notch / barra de gestos), convertidos desde píxeles de ventana.
func _safe_margins(vp: Vector2) -> Vector4:
	var base := 16.0
	var margins := Vector4(base, base, base, base)
	var win := DisplayServer.window_get_size()
	var safe := DisplayServer.get_display_safe_area()
	if win.x <= 0 or win.y <= 0 or safe.size.x <= 0 or safe.size.y <= 0:
		return margins
	var sx := vp.x / float(win.x)
	var sy := vp.y / float(win.y)
	margins.x += clampf(float(safe.position.x) * sx, 0.0, 140.0)
	margins.y += clampf(float(safe.position.y) * sy, 0.0, 100.0)
	margins.z += clampf(float(win.x - safe.end.x) * sx, 0.0, 140.0)
	margins.w += clampf(float(win.y - safe.end.y) * sy, 0.0, 100.0)
	return margins


func _compute_scale() -> float:
	var factor := 1.0
	if DisplayServer.is_touchscreen_available() or _seen_touch:
		var dpi := DisplayServer.screen_get_dpi()
		if dpi > 0:
			# El viewport lógico es 1600x900: en un móvil eso deja los
			# botones pequeños en mm reales; compensar un poco por DPI.
			factor = clampf(float(dpi) / 220.0, 0.95, 1.35)
	return clampf(float(_settings["button_scale"]) * factor, 0.65, 2.0)


func _button_size(id: String) -> Vector2:
	match id:
		"action":
			return Vector2(142, 110)
		"jump", "swim_up", "swim_down":
			return Vector2(90, 90)
		"punch", "sprint":
			return Vector2(80, 80)
		"steer_left", "steer_right":
			return Vector2(98, 98)
		"gas":
			return Vector2(102, 158)
		"brake":
			return Vector2(102, 126)
		"handbrake", "exit":
			return Vector2(92, 74)
		"honk", "siren":
			return Vector2(78, 72)
		_:  # camera, diary, map, pause
			return Vector2(70, 64)


func _relayout() -> void:
	if not _built:
		return
	var vp := _viewport_size()
	_scale = _compute_scale()
	var s := _scale
	var mg := _safe_margins(vp)
	var ml := mg.x
	var mt := mg.y
	var mr := mg.z
	var mb := mg.w
	# _root y _joy_view van a pantalla completa por anclas; no fijar size.
	_joy_view.radius = 80.0 * s
	var left_handed := bool(_settings["left_handed"])
	# Posiciones suponiendo joystick a la izquierda y botones a la derecha;
	# si es zurdo se espeja todo en X al final.
	var pos: Dictionary = {}
	# Fila superior (derecha): cámara, diario, mapa, pausa.
	var top_ids := ["camera", "diary", "map", "pause"]
	for i in range(top_ids.size()):
		var sz := _button_size(top_ids[i]) * s
		pos[top_ids[i]] = Vector2(vp.x - mr - sz.x - float(top_ids.size() - 1 - i) * 76.0 * s, mt)
	# Racimo a pie / nado (abajo a la derecha).
	var action_sz := _button_size("action") * s
	var action_pos := Vector2(vp.x - mr - action_sz.x, vp.y - mb - action_sz.y)
	pos["action"] = action_pos
	var jump_sz := _button_size("jump") * s
	pos["jump"] = Vector2(action_pos.x - 10.0 * s - jump_sz.x, vp.y - mb - jump_sz.y)
	pos["swim_down"] = pos["jump"]
	var punch_sz := _button_size("punch") * s
	pos["punch"] = Vector2(pos["jump"].x + 5.0 * s, pos["jump"].y - 10.0 * s - punch_sz.y)
	pos["sprint"] = Vector2(pos["punch"].x, pos["punch"].y - 10.0 * s - punch_sz.y) \
		if _mode == "swim" else Vector2(vp.x - mr - punch_sz.x, action_pos.y - 10.0 * s - punch_sz.y)
	var up_sz := _button_size("swim_up") * s
	pos["swim_up"] = Vector2(vp.x - mr - up_sz.x, action_pos.y - 10.0 * s - up_sz.y)
	# Vehículo / barca: dirección abajo a la izquierda, pedales a la derecha.
	var steer_sz := _button_size("steer_left") * s
	pos["steer_left"] = Vector2(ml, vp.y - mb - steer_sz.y)
	pos["steer_right"] = Vector2(ml + steer_sz.x + 12.0 * s, vp.y - mb - steer_sz.y)
	var gas_sz := _button_size("gas") * s
	var gas_pos := Vector2(vp.x - mr - gas_sz.x, vp.y - mb - gas_sz.y)
	pos["gas"] = gas_pos
	var brake_sz := _button_size("brake") * s
	var brake_pos := Vector2(gas_pos.x - 12.0 * s - brake_sz.x, vp.y - mb - brake_sz.y)
	pos["brake"] = brake_pos
	var hb_sz := _button_size("handbrake") * s
	# A la izquierda del freno, abajo: encima chocaba con sirena/claxon.
	pos["handbrake"] = Vector2(brake_pos.x - 10.0 * s - hb_sz.x,
		vp.y - mb - hb_sz.y)
	var honk_sz := _button_size("honk") * s
	pos["honk"] = Vector2(vp.x - mr - honk_sz.x, gas_pos.y - 10.0 * s - honk_sz.y)
	pos["siren"] = Vector2(pos["honk"].x - 10.0 * s - honk_sz.x, pos["honk"].y)
	var exit_sz := _button_size("exit") * s
	pos["exit"] = Vector2(ml, pos["steer_left"].y - 10.0 * s - exit_sz.y)
	# Etiquetas según modo (barca reutiliza throttle/steer).
	(_buttons["gas"] as TouchButton).label_text = "▲\nRemar" if _mode == "boat" else "▲\nGas"
	(_buttons["brake"] as TouchButton).label_text = "▼\nAtrás" if _mode == "boat" else "▼\nFreno"
	for id in _buttons.keys():
		var b := _buttons[id] as TouchButton
		var sz := _button_size(id) * s
		var p: Vector2 = pos.get(id, Vector2.ZERO)
		if left_handed:
			p.x = vp.x - p.x - sz.x
			if top_ids.has(id):
				p.y += 62.0 * s  # no tapar el HUD de salud/dinero de main
		# Ningún botón fuera del área segura (notch/barra de gestos),
		# ni con button_scale y DPI al máximo.
		p.x = clampf(p.x, ml, maxf(ml, vp.x - mr - sz.x))
		p.y = clampf(p.y, mt, maxf(mt, vp.y - mb - sz.y))
		b.size = sz
		b.position = p
		b.font_px = (21.0 if id == "action" else 17.0) * s
		if id in ["steer_left", "steer_right"]:
			b.font_px = 34.0 * s
		b.refresh()
	_joy_view.hint_pos = Vector2(vp.x - mr - 125.0 * s, vp.y - mb - 125.0 * s) \
		if left_handed else Vector2(ml + 125.0 * s, vp.y - mb - 125.0 * s)
	_joy_view.queue_redraw()


# ---------------------------------------------------------------- entrada
func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var was_allowed := _touch_allowed()
		if event.pressed and not _seen_touch:
			_seen_touch = true
			_relayout()  # el factor DPI ya puede aplicar
			_refresh_visibility()
			if not was_allowed:
				# Primer toque real en un dispositivo que no anunciaba
				# pantalla táctil: activa el HUD pero no se lo roba a la
				# interfaz que lo recibió (p. ej. el botón Jugar).
				return
		if event.pressed:
			if _pointer_down(event.index, event.position):
				get_viewport().set_input_as_handled()
		else:
			if _pointers.has(event.index):
				_pointer_up(event.index)
				get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		if _pointers.has(event.index):
			_pointer_drag(event.index, event.position, event.relative, event.velocity)
			get_viewport().set_input_as_handled()
	elif bool(_settings["force"]):
		# Solo con force=true el ratón hace de dedo (pruebas en PC).
		# Sin force, en escritorio no se captura ni se bloquea nada.
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				if _pointer_down(MOUSE_POINTER, event.position):
					get_viewport().set_input_as_handled()
			elif _pointers.has(MOUSE_POINTER):
				_pointer_up(MOUSE_POINTER)
				get_viewport().set_input_as_handled()
		elif event is InputEventMouseMotion and _pointers.has(MOUSE_POINTER):
			_pointer_drag(MOUSE_POINTER, event.position, event.relative, event.velocity)
			get_viewport().set_input_as_handled()


func _button_at(point: Vector2) -> String:
	var best := ""
	var best_area := INF
	for id in _buttons.keys():
		var b := _buttons[id] as TouchButton
		if not b.visible:
			continue
		if Rect2(b.position, b.size).grow(6.0).has_point(point):
			var area := b.size.x * b.size.y
			if area < best_area:
				best_area = area
				best = id
	return best


func _pointer_down(index: int, point: Vector2) -> bool:
	if not is_active() or _pointers.has(index):
		return false
	var id := _button_at(point)
	if id != "":
		# Un botón, un dedo: un segundo toque sobre el mismo se ignora
		# como botón (puede seguir siendo cámara si cae fuera... aquí no,
		# cae dentro: se reclama como "dead" para no mover la cámara).
		for p in _pointers.values():
			if p["role"] == "button" and p["id"] == id:
				_pointers[index] = {"role": "dead", "id": id, "pos": point, "last": point}
				return true
		_pointers[index] = {"role": "button", "id": id, "pos": point, "last": point}
		_on_button_down(id)
		_sync_button_visuals()
		return true
	var vp := _viewport_size()
	var left_handed := bool(_settings["left_handed"])
	var in_joy_half := point.x >= vp.x * 0.5 if left_handed else point.x < vp.x * 0.5
	if _mode in ["foot", "swim"] and in_joy_half and _joy_index == NO_POINTER:
		var r := _joy_view.radius
		var mg := _safe_margins(vp)
		_joy_index = index
		_joy_origin = Vector2(
			clampf(point.x, mg.x + r * 0.55, vp.x - mg.z - r * 0.55),
			clampf(point.y, mg.y + r * 0.55, vp.y - mg.w - r * 0.55))
		_joy_knob = _joy_origin
		_pointers[index] = {"role": "joystick", "id": "", "pos": point, "last": point}
		_update_joystick(point)
		return true
	# Resto: cámara orbital (en vehículo/barca, todo lo que no es botón).
	_pointers[index] = {"role": "camera", "id": "", "pos": point, "last": point}
	_camera_velocity = Vector2.ZERO
	var cams := _camera_pointers()
	if cams.size() == 2:
		_pinch_prev_dist = (cams[0]["pos"] as Vector2).distance_to(cams[1]["pos"])
	return true


func _pointer_drag(index: int, point: Vector2, relative: Vector2, velocity: Vector2) -> void:
	if not _pointers.has(index):
		return
	var p: Dictionary = _pointers[index]
	p["last"] = p["pos"]
	p["pos"] = point
	match String(p["role"]):
		"button":
			var b := _buttons[p["id"]] as TouchButton
			if not Rect2(b.position, b.size).grow(30.0).has_point(point):
				# Deslizar de un pedal a otro (gas->freno, ◀->▶) transfiere
				# el dedo al botón continuo de destino; deslizar a la nada
				# o a un botón de acción lo suelta sin dispararlo.
				var continuous := ["gas", "brake", "steer_left", "steer_right",
					"swim_up", "swim_down", "handbrake"]
				var dest := _button_at(point)
				if continuous.has(String(p["id"])) and continuous.has(dest) \
						and not _held(dest):
					p["id"] = dest
				else:
					p["role"] = "dead"
				_sync_button_visuals()
		"joystick":
			_update_joystick(point)
		"camera":
			var cams := _camera_pointers()
			if cams.size() >= 2:
				var dist := (cams[0]["pos"] as Vector2).distance_to(cams[1]["pos"])
				if _pinch_prev_dist > 1.0 and dist > 1.0:
					_emit_zoom(dist / _pinch_prev_dist)
				_pinch_prev_dist = dist
				_camera_velocity = Vector2.ZERO
			else:
				_emit_drag(relative * float(_settings["sensitivity"]))
				var vel := velocity if velocity.length() > 1.0 else relative * 60.0
				_camera_velocity = _camera_velocity.lerp(vel, 0.55)


func _pointer_up(index: int) -> void:
	if not _pointers.has(index):
		return
	var p: Dictionary = _pointers[index]
	var was_camera := String(p["role"]) == "camera"
	var cam_count := _camera_pointers().size()
	_pointers.erase(index)
	if index == _joy_index:
		_joy_index = NO_POINTER
		move_vector = Vector2.ZERO
		_joy_sprint = false
		sprinting = _sprint_toggle
		_joy_view.active = false
		_joy_view.sprint_visual = false
		_joy_view.queue_redraw()
	if was_camera:
		if cam_count >= 2:
			# Queda un dedo de cámara: reanclar para que no pegue un salto.
			_pinch_prev_dist = 0.0
			for other in _pointers.values():
				if other["role"] == "camera":
					other["last"] = other["pos"]
			_camera_velocity = Vector2.ZERO
		elif _camera_velocity.length() < 140.0 \
				or bool(_settings.get("reduce_motion", false)):
			_camera_velocity = Vector2.ZERO
		# Si iba rápido, _process sigue emitiendo con inercia decreciente.
	_sync_button_visuals()


func _release_all_pointers() -> void:
	_pointers.clear()
	_joy_index = NO_POINTER
	_joy_view.active = false
	_joy_view.sprint_visual = false
	_joy_view.queue_redraw()
	_sync_button_visuals()


func _camera_pointers() -> Array:
	var out: Array = []
	for p in _pointers.values():
		if p["role"] == "camera":
			out.append(p)
	return out


func _update_joystick(point: Vector2) -> void:
	var max_r := _joy_view.radius
	# Joystick flotante que sigue al dedo: si te pasas de largo, el origen
	# se desplaza para poder invertir la dirección sin levantar el dedo.
	var offset := point - _joy_origin
	if offset.length() > max_r * 1.45:
		_joy_origin = point - offset.normalized() * max_r * 1.45
		var vp := _viewport_size()
		var mg := _safe_margins(vp)
		_joy_origin.x = clampf(_joy_origin.x, mg.x + max_r * 0.4,
			vp.x - mg.z - max_r * 0.4)
		_joy_origin.y = clampf(_joy_origin.y, mg.y + max_r * 0.4,
			vp.y - mg.w - max_r * 0.4)
		offset = point - _joy_origin
	var raw_mag := clampf(offset.length() / max_r, 0.0, 1.0)
	var dir := offset.normalized() if offset.length() > 0.5 else Vector2.ZERO
	_joy_knob = _joy_origin + dir * raw_mag * max_r
	_joy_sprint = raw_mag > SPRINT_MAGNITUDE
	if raw_mag <= DEADZONE:
		move_vector = Vector2.ZERO
	else:
		# Zona muerta reescalada: el recorrido útil sigue llegando a 1.
		move_vector = dir * ((raw_mag - DEADZONE) / (1.0 - DEADZONE))
	_joy_view.active = true
	_joy_view.origin = _joy_origin
	_joy_view.knob = _joy_knob
	_joy_view.sprint_visual = _joy_sprint
	_joy_view.queue_redraw()
	sprinting = _sprint_toggle or _joy_sprint


func _held(id: String) -> bool:
	for p in _pointers.values():
		if p["role"] == "button" and p["id"] == id:
			return true
	return false


func _sync_button_visuals() -> void:
	if not _built:
		return
	for id in _buttons.keys():
		var b := _buttons[id] as TouchButton
		b.is_pressed = _held(id)
		b.toggled = id == "sprint" and _sprint_toggle
		b.refresh()
	handbrake = _held("handbrake")
	sprinting = _sprint_toggle or _joy_sprint


func _on_button_down(id: String) -> void:
	match id:
		"action":
			vibrate(12)
			_emit("action_pressed")
		"jump":
			vibrate(10)
			_emit("jump_pressed")
		"punch":
			vibrate(14)
			_emit("punch_pressed")
		"sprint":
			_sprint_toggle = not _sprint_toggle
			vibrate(8)
		"camera":
			_emit("camera_pressed")
		"map":
			_emit("map_pressed")
		"pause":
			_emit("pause_pressed")
		"diary":
			_emit("diary_pressed")
		"honk":
			vibrate(18)
			_emit("honk_pressed")
		"siren":
			vibrate(12)
			_emit("siren_pressed")
		"exit":
			vibrate(12)
			_emit("exit_vehicle_pressed")
		# gas/brake/steer/swim_up/swim_down/handbrake: estado continuo,
		# lo resuelve _process leyendo _held().


# ---------------------------------------------------------------- proceso
func _process(delta: float) -> void:
	if not _built or delta <= 0.0:
		return
	if not is_active():
		return
	# Inercia de cámara tras soltar un arrastre rápido.
	if bool(_settings.get("reduce_motion", false)):
		_camera_velocity = Vector2.ZERO
	if _camera_pointers().is_empty() and _camera_velocity.length() > 25.0:
		_emit_drag(_camera_velocity * delta * float(_settings["sensitivity"]))
		_camera_velocity *= exp(-delta * 4.2)
		if _camera_velocity.length() <= 25.0:
			_camera_velocity = Vector2.ZERO
	sprinting = _sprint_toggle or _joy_sprint
	handbrake = _held("handbrake")
	# Pedales / remo: rampa suave para que no sea todo o nada de golpe.
	var throttle_target := 0.0
	if _mode in ["vehicle", "boat"]:
		throttle_target = (1.0 if _held("gas") else 0.0) \
			- (1.0 if _held("brake") else 0.0)
	# El freno entra más rápido que el gas (seguridad) y soltar, rápido.
	var throttle_rate := 5.0
	if throttle_target < vehicle_throttle:
		throttle_rate = 7.0  # hacia freno/marcha atrás
	elif throttle_target > 0.0:
		throttle_rate = 3.6  # gas progresivo
	vehicle_throttle = move_toward(vehicle_throttle, throttle_target,
		throttle_rate * delta)
	# Dirección: botones (izquierda +1, como la A de main) o inclinación.
	var steer_target := 0.0
	if _mode in ["vehicle", "boat"]:
		steer_target = (1.0 if _held("steer_left") else 0.0) \
			- (1.0 if _held("steer_right") else 0.0)
		if steer_target == 0.0 and bool(_settings["tilt_steering"]):
			var accel := Input.get_accelerometer()
			if accel.length() > 1.0:
				var raw := clampf(accel.x * TILT_SIGN / 4.2, -1.0, 1.0)
				if absf(raw) < 0.14:
					raw = 0.0
				else:
					raw = signf(raw) * (absf(raw) - 0.14) / 0.86
				_tilt_steer = lerpf(_tilt_steer, raw, clampf(delta * 7.0, 0.0, 1.0))
				steer_target = _tilt_steer
			else:
				_tilt_steer = 0.0
	# La progresividad fina la pone vehicle.gd según velocidad; aquí solo
	# quitar el escalón del botón sin añadir lag de doble suavizado.
	var steer_rate := 6.0 if steer_target != 0.0 else 8.0
	vehicle_steer = move_toward(vehicle_steer, steer_target, steer_rate * delta)
	# Nado vertical.
	var swim_target := 0.0
	if _mode == "swim":
		swim_target = (1.0 if _held("swim_up") else 0.0) \
			- (1.0 if _held("swim_down") else 0.0)
	swim_vertical = move_toward(swim_vertical, swim_target, 4.0 * delta)


# ---------------------------------------------------------------- señales
func _emit(sig: String) -> void:
	_test_counts[sig] = int(_test_counts.get(sig, 0)) + 1
	match sig:
		"action_pressed": action_pressed.emit()
		"punch_pressed": punch_pressed.emit()
		"jump_pressed": jump_pressed.emit()
		"map_pressed": map_pressed.emit()
		"pause_pressed": pause_pressed.emit()
		"diary_pressed": diary_pressed.emit()
		"camera_pressed": camera_pressed.emit()
		"honk_pressed": honk_pressed.emit()
		"siren_pressed": siren_pressed.emit()
		"exit_vehicle_pressed": exit_vehicle_pressed.emit()


func _emit_drag(relative: Vector2) -> void:
	_test_counts["camera_dragged"] = int(_test_counts.get("camera_dragged", 0)) + 1
	var total: Vector2 = _test_counts.get("camera_drag_total", Vector2.ZERO)
	_test_counts["camera_drag_total"] = total + relative
	camera_dragged.emit(relative)


func _emit_zoom(factor: float) -> void:
	_test_counts["camera_zoom"] = int(_test_counts.get("camera_zoom", 0)) + 1
	_test_counts["camera_zoom_factor"] = \
		float(_test_counts.get("camera_zoom_factor", 1.0)) * factor
	camera_zoom.emit(factor)


# ---------------------------------------------------------------- test
## Ejercita joystick, cámara, pinch, acción, pedales/dirección y nado por
## código (sin pantalla táctil) y devuelve los resultados. Pensado para un
## smoke test headless: emite las señales de verdad, así que conviene
## llamarlo antes de conectar las señales a la lógica del juego o en una
## escena de prueba. Restaura modo y ajustes al terminar.
func simulate_for_test() -> Dictionary:
	var saved_mode := _mode
	var saved_settings := get_settings()
	var saved_label := _action_label
	_test_counts = {}
	apply_settings({"enabled": true, "force": true, "left_handed": false,
		"sensitivity": 1.0, "button_scale": 1.0, "tilt_steering": false})
	set_mode("foot")
	set_action_label("Acción: probar")
	var vp := _viewport_size()
	var result := {"viewport": vp, "action_label": _action_label}
	# Joystick: tocar, arrastrar en diagonal y luego a fondo (esprint).
	var joy_start := Vector2(vp.x * 0.18, vp.y * 0.72)
	_pointer_down(11, joy_start)
	_pointer_drag(11, joy_start + Vector2(34, -34), Vector2(34, -34), Vector2.ZERO)
	result["move_vector"] = move_vector
	result["move_magnitude"] = move_vector.length()
	_pointer_drag(11, joy_start + Vector2(0, -_joy_view.radius),
		Vector2(-34, -60), Vector2.ZERO)
	_process(1.0 / 60.0)
	result["sprint_at_full"] = sprinting
	result["move_at_full"] = move_vector
	_pointer_up(11)
	result["move_after_release"] = move_vector
	# Cámara: arrastre en la mitad derecha + pinch con dos dedos.
	var cam_start := Vector2(vp.x * 0.72, vp.y * 0.40)
	_pointer_down(12, cam_start)
	_pointer_drag(12, cam_start + Vector2(50, -20), Vector2(50, -20),
		Vector2(300, -120))
	_pointer_up(12)
	_camera_velocity = Vector2.ZERO  # no contar la inercia en el test
	result["camera_drag_total"] = _test_counts.get("camera_drag_total", Vector2.ZERO)
	_pointer_down(13, Vector2(vp.x * 0.62, vp.y * 0.40))
	_pointer_down(14, Vector2(vp.x * 0.82, vp.y * 0.40))
	_pointer_drag(14, Vector2(vp.x * 0.92, vp.y * 0.40),
		Vector2(vp.x * 0.10, 0), Vector2.ZERO)
	result["camera_zoom_factor"] = float(_test_counts.get("camera_zoom_factor", 1.0))
	_pointer_up(13)
	_pointer_up(14)
	# Botón de acción por su centro real.
	var action_b := _buttons["action"] as TouchButton
	var action_center := action_b.position + action_b.size * 0.5
	_pointer_down(15, action_center)
	_pointer_up(15)
	result["action_count"] = int(_test_counts.get("action_pressed", 0))
	# Vehículo: gas + giro a la izquierda mantenidos.
	set_mode("vehicle")
	var gas_b := _buttons["gas"] as TouchButton
	var left_b := _buttons["steer_left"] as TouchButton
	_pointer_down(16, gas_b.position + gas_b.size * 0.5)
	_pointer_down(17, left_b.position + left_b.size * 0.5)
	_process(0.5)
	result["vehicle_throttle"] = vehicle_throttle
	result["vehicle_steer"] = vehicle_steer
	_pointer_up(16)
	_pointer_up(17)
	_process(0.5)
	result["vehicle_throttle_released"] = vehicle_throttle
	result["vehicle_steer_released"] = vehicle_steer
	# Nado: subir mantenido.
	set_mode("swim")
	var up_b := _buttons["swim_up"] as TouchButton
	_pointer_down(18, up_b.position + up_b.size * 0.5)
	_process(0.5)
	result["swim_vertical"] = swim_vertical
	_pointer_up(18)
	# Deslizar gas -> freno transfiere el dedo sin levantarlo.
	set_mode("vehicle")
	var brake_b := _buttons["brake"] as TouchButton
	_pointer_down(19, gas_b.position + gas_b.size * 0.5)
	_pointer_drag(19, brake_b.position + brake_b.size * 0.5,
		Vector2(-160, 0), Vector2.ZERO)
	_process(0.5)
	result["pedal_transfer_brake"] = vehicle_throttle < -0.9
	_pointer_up(19)
	_process(0.5)
	# Joystick que sigue al dedo: arrastrar muy lejos e invertir.
	set_mode("foot")
	var joy2 := Vector2(vp.x * 0.18, vp.y * 0.72)
	_pointer_down(20, joy2)
	_pointer_drag(20, joy2 + Vector2(0, -_joy_view.radius * 3.0),
		Vector2(0, -200), Vector2.ZERO)
	var origin_followed := _joy_origin.y < joy2.y - _joy_view.radius
	_pointer_drag(20, _joy_origin + Vector2(0, _joy_view.radius),
		Vector2(0, 200), Vector2.ZERO)
	result["joystick_follow_reverse"] = origin_followed and move_vector.y > 0.5
	_pointer_up(20)
	# reduce_motion: soltar un arrastre rápido no deja inercia.
	apply_settings({"reduce_motion": true})
	_pointer_down(21, cam_start)
	_pointer_drag(21, cam_start + Vector2(60, 0), Vector2(60, 0),
		Vector2(900, 0))
	_pointer_up(21)
	result["reduce_motion_no_inertia"] = _camera_velocity == Vector2.ZERO
	apply_settings({"reduce_motion": false})
	# Todos los botones dentro del viewport con escala máxima.
	apply_settings({"button_scale": 1.6})
	set_mode("vehicle")
	var layout_inside := true
	for id in _buttons.keys():
		var bb := _buttons[id] as TouchButton
		if bb.position.x < 0.0 or bb.position.y < 0.0 \
				or bb.position.x + bb.size.x > vp.x + 0.5 \
				or bb.position.y + bb.size.y > vp.y + 0.5:
			layout_inside = false
	result["layout_inside"] = layout_inside
	# Restaurar.
	_release_all_pointers()
	_reset_outputs()
	apply_settings(saved_settings)
	set_mode(saved_mode)
	set_action_label(saved_label)
	result["mode_restored"] = _mode
	result["settings_restored"] = get_settings() == saved_settings
	result["ok"] = result["move_magnitude"] > 0.3 \
		and bool(result["sprint_at_full"]) \
		and (result["move_after_release"] as Vector2).length() < 0.01 \
		and (result["camera_drag_total"] as Vector2).x > 40.0 \
		and float(result["camera_zoom_factor"]) > 1.2 \
		and int(result["action_count"]) == 1 \
		and float(result["vehicle_throttle"]) > 0.9 \
		and float(result["vehicle_steer"]) > 0.9 \
		and float(result["swim_vertical"]) > 0.9 \
		and bool(result["pedal_transfer_brake"]) \
		and bool(result["joystick_follow_reverse"]) \
		and bool(result["reduce_motion_no_inertia"]) \
		and bool(result["layout_inside"]) \
		and bool(result["settings_restored"])
	return result
