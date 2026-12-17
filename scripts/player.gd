class_name Player
extends CharacterBody3D
## Personaje en tercera persona con CharacterBody3D y cámara orbital con colisión.
## Animación procedural según velocidad/salto (CharacterFactory.animate).
## API extra: play_gesture("wave"|"point"|"hero"|"punch", duración).
## Táctil (TouchControls): external_move (joystick, arriba=(0,-1)),
## touch_sprint, camera_drag(relative), camera_zoom_by(factor), jump().
## Nado: swim_mode + swim_vertical (+1 subir, -1 bajar; también Espacio/Shift).
##
## Cámara (pulido bloque B): yaw/pitch son el OBJETIVO; la cámara real los
## persigue con amortiguación exponencial en _process (también en coche/
## barca, donde main apaga el physics del jugador). El SpringArm lleva una
## esfera de colisión (antes un rayo fino dejaba la cámara pegada a la
## pared y el near-plane atravesaba esquinas) y su longitud se suaviza:
## entra al instante si hay pared (sin atravesarla) y sale despacio al
## liberarse (sin el salto típico del SpringArm). spring.spring_length es
## la distancia aplicada; si main la escribe directamente (botón Cámara,
## captura) se interpreta como nuevo objetivo de zoom y se llega suave.
## Señal camera_orbited: main debería conectarla para pausar el
## auto-seguimiento de cámara del coche/barca unos segundos (como ya hace
## con el arrastre táctil), si no la órbita con ratón pelea con él.

signal camera_orbited

const CAM_ZOOM_MIN := 3.0
const CAM_ZOOM_MAX := 14.0
const CAM_PITCH_MIN := -1.15
const CAM_PITCH_MAX := 0.65

var speed_walk := 5.2
var speed_run := 9.0
var jump_velocity := 5.6
var gravity := 18.0
var yaw := 0.0
var pitch := -0.32
var control_enabled := true
var touch_move := Vector2.ZERO  # compatibilidad (botones táctiles antiguos)
var external_move := Vector2.ZERO  # joystick táctil; se suma a touch_move
var touch_sprint := false
var swim_mode := false
var swim_vertical := 0.0  # +1 subir, -1 bajar
var body_root: Node3D
var camera: Camera3D
var spring: SpringArm3D
var walk_phase := 0.0  # compatibilidad; la fase real vive en CharacterFactory
var arm_l: Node3D
var arm_r: Node3D
var leg_l: Node3D
var leg_r: Node3D
var _was_on_floor := true
var _land_timer := 0.0
var _jump_buffer := 0.0
var _swim_anim_state := ""  # "" sin comprobar, luego "swim" o "fall"
# --- Cámara suavizada ---
var reduce_motion := false  # accesibilidad: sin lag de cámara ni FOV dinámico
var fov_target := 62.0      # main puede subirlo con la velocidad en coche
var _cam_yaw := 0.0
var _cam_pitch := -0.32
var _cam_ready := false
var _zoom_target := 7.5
var _zoom_applied := 7.5  # último spring_length escrito por nosotros
var _cam_blocked := 0.0   # tiempo desde que una pared acortó el brazo
var _pivot_smooth := Vector3.ZERO
var _pivot_ready := false
var _coyote := 0.0
var _run_fov := false

func _ready() -> void:
	add_to_group("player")
	floor_snap_length = 0.45  # bajar escalones/cuestas sin flotar ni rebotar
	floor_block_on_wall = true
	var shape := CollisionShape3D.new()
	shape.name = "Collision"
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.38
	capsule.height = 1.75
	shape.shape = capsule
	shape.position.y = 0.92
	add_child(shape)
	body_root = CharacterFactory.build_person(Color(0.16, 0.32, 0.55), Color(0.22, 0.22, 0.26),
		Color(0.85, 0.62, 0.45), Color(0.16, 0.10, 0.07),
		{"backpack": true, "backpack_color": Color(0.85, 0.45, 0.15), "boots": true})
	add_child(body_root)
	arm_l = body_root.get_node_or_null("Body/Torso/ArmL")
	arm_r = body_root.get_node_or_null("Body/Torso/ArmR")
	leg_l = body_root.get_node_or_null("Body/LegL")
	leg_r = body_root.get_node_or_null("Body/LegR")
	var pivot := Node3D.new()
	pivot.name = "CameraPivot"
	pivot.position.y = 1.7
	add_child(pivot)
	spring = SpringArm3D.new()
	spring.spring_length = _zoom_target
	spring.margin = 0.08
	# Esfera de colisión: la cámara guarda ~0,32 m de las paredes en vez
	# de rozarlas con un rayo. SpringArm excluye el cuerpo padre, así que
	# no colapsa contra la propia cápsula (verificado en headless).
	var cam_sphere := SphereShape3D.new()
	cam_sphere.radius = 0.32
	spring.shape = cam_sphere
	pivot.add_child(spring)
	camera = Camera3D.new()
	camera.fov = fov_target
	camera.near = 0.08
	camera.far = 2600.0
	spring.add_child(camera)
	_cam_yaw = yaw
	_cam_pitch = pitch
	_cam_ready = true
	_update_camera_rotation()

func play_gesture(gesture: String, duration: float = 1.4) -> void:
	if body_root:
		CharacterFactory.set_gesture(body_root, gesture, duration)

## Cámara orbital por arrastre táctil. `relative` en píxeles de pantalla;
## TouchControls ya aplica su sensibilidad, por eso el defecto es 1.0.
## Sin guard de control_enabled a propósito: en coche el jugador va
## desactivado y aun así main puede querer orbitar la cámara; quien
## llama decide (con el HUD en modo "hidden" no llegan arrastres).
func camera_drag(relative: Vector2, sensitivity: float = 1.0) -> void:
	# Limitar el paso por evento: un tirón del sensor no gira media vuelta.
	var step := relative.limit_length(240.0)
	yaw -= step.x * 0.0026 * sensitivity
	pitch = clampf(pitch - step.y * 0.0026 * sensitivity,
		CAM_PITCH_MIN, CAM_PITCH_MAX)
	camera_orbited.emit()

## Pinch-zoom: factor > 1 acerca (dedos separándose), < 1 aleja. Solo
## mueve el objetivo; _process llega hasta él sin saltos.
func camera_zoom_by(factor: float) -> void:
	if factor > 0.001:
		_zoom_target = clampf(
			_zoom_target / clampf(factor, 0.82, 1.22),
			CAM_ZOOM_MIN, CAM_ZOOM_MAX)

## Zoom objetivo actual (el que main debería leer para su toast, en vez
## de spring.spring_length, que puede venir acortado por una pared).
func camera_zoom_target() -> float:
	return _zoom_target

## Salto de cámara sin suavizado (teleport, entrar/salir de vehículo):
## main puede llamarlo tras fijar yaw/pitch a mano si no quiere el giro.
func snap_camera() -> void:
	_cam_yaw = yaw
	_cam_pitch = pitch
	_pivot_ready = false
	_update_camera_rotation()

## Salto pedido por botón táctil: se guarda un instante por si el toque
## llega justo antes de tocar suelo (buffer), como en los plataformas.
func jump() -> void:
	_jump_buffer = 0.18

func _unhandled_input(event: InputEvent) -> void:
	# La cámara con ratón funciona también en coche/barca (control_enabled
	# apagado): si el ratón está capturado estamos en partida, porque main
	# lo libera en menús/diálogos/pausa. Antes orbitar/zoom con ratón
	# moría al subir al coche.
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		camera_drag(event.relative)
	if event is InputEventMouseButton and event.pressed \
			and (control_enabled or Input.mouse_mode == Input.MOUSE_MODE_CAPTURED):
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom_target = clampf(_zoom_target * 0.88, CAM_ZOOM_MIN, CAM_ZOOM_MAX)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom_target = clampf(_zoom_target * 1.14, CAM_ZOOM_MIN, CAM_ZOOM_MAX)
	if not control_enabled:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		# El puñetazo (F) lo resuelve main; aquí solo el gesto visual.
		if event.physical_keycode == KEY_F:
			play_gesture("punch", 0.45)
		elif event.physical_keycode == KEY_V:
			play_gesture("wave", 1.6)

## Aplica la cámara REAL (suavizada), no el objetivo. main la sigue
## llamando tras fijar yaw a mano (seguimiento del coche): eso solo
## actualiza el objetivo y _process hace el resto, sin tirones.
func _update_camera_rotation() -> void:
	var pivot := get_node_or_null("CameraPivot") as Node3D
	if pivot:
		pivot.rotation = Vector3(_cam_pitch, _cam_yaw, 0)

## Suavizado de cámara: rotación, zoom/distancia con colisión, posición
## del pivote (quita el tembleque de la suspensión en coche y el bobbing
## nadando) y FOV. Corre en _process porque en coche/barca main apaga
## el _physics_process del jugador.
func _process(delta: float) -> void:
	if not _cam_ready or delta <= 0.0:
		return
	# Escritura externa de spring_length (botón Cámara / captura de main):
	# es un nuevo objetivo de zoom, no un salto.
	if spring and absf(spring.spring_length - _zoom_applied) > 0.01:
		_zoom_target = clampf(spring.spring_length, CAM_ZOOM_MIN, CAM_ZOOM_MAX)
		spring.spring_length = _zoom_applied
	# Rotación: salto grande = teleport/entrar en vehículo, sin barrido.
	var yaw_diff := wrapf(yaw - _cam_yaw, -PI, PI)
	if reduce_motion or absf(yaw_diff) > 1.35 or absf(pitch - _cam_pitch) > 1.0:
		_cam_yaw = yaw
		_cam_pitch = pitch
	else:
		var k := 1.0 - exp(-delta * 16.0)
		_cam_yaw += yaw_diff * k
		_cam_pitch = lerpf(_cam_pitch, pitch, k)
	_update_camera_rotation()
	# Distancia: si la pared acorta el brazo, seguirla al instante (no
	# atravesar); al liberarse, salir despacio (no saltar). El zoom
	# pedido por el jugador va más rápido que la salida tras pared.
	if spring:
		_cam_blocked = maxf(0.0, _cam_blocked - delta)
		var hit := spring.get_hit_length()
		if hit < _zoom_applied - 0.02:
			_zoom_applied = maxf(hit, 0.55)
			_cam_blocked = 0.30
		else:
			var rate := 1.7 if _cam_blocked > 0.0 \
				and _zoom_target > _zoom_applied else 6.0
			_zoom_applied = lerpf(_zoom_applied, _zoom_target,
				1.0 - exp(-delta * rate))
			if absf(_zoom_applied - _zoom_target) < 0.01:
				_zoom_applied = _zoom_target
		spring.spring_length = _zoom_applied
	# Pivote con lag corto; salto grande = teleport, pegar sin barrido.
	var pivot := get_node_or_null("CameraPivot") as Node3D
	if pivot:
		var desired := global_position + Vector3(0, 1.7, 0)
		if reduce_motion or not _pivot_ready \
				or _pivot_smooth.distance_to(desired) > 6.0:
			_pivot_smooth = desired
			_pivot_ready = true
		else:
			_pivot_smooth = _pivot_smooth.lerp(desired,
				1.0 - exp(-delta * 14.0))
		pivot.global_position = _pivot_smooth
	if camera:
		var fov_goal := 62.0 if reduce_motion else clampf(fov_target, 55.0, 78.0) \
			+ (4.0 if _run_fov and control_enabled else 0.0)
		camera.fov = lerpf(camera.fov, fov_goal, 1.0 - exp(-delta * 3.5))

func set_collision_enabled(enabled: bool) -> void:
	var shape := get_node_or_null("Collision") as CollisionShape3D
	if shape:
		shape.disabled = not enabled

func camera_yaw() -> float:
	return yaw

func _physics_process(delta: float) -> void:
	if not control_enabled:
		if body_root:
			CharacterFactory.animate(body_root, 0.0, delta, "idle")
		return
	var input_dir := Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
		input_dir.y -= 1.0
	if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN):
		input_dir.y += 1.0
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
		input_dir.x -= 1.0
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
		input_dir.x += 1.0
	input_dir += touch_move + external_move
	input_dir = input_dir.limit_length(1.0)
	if swim_mode:
		_swim_physics(delta, input_dir)
		return
	# Al salir del agua, enderezar el cuerpo poco a poco.
	if body_root and absf(body_root.rotation.x) > 0.001:
		body_root.rotation.x = lerpf(body_root.rotation.x, 0.0,
			clampf(delta * 8.0, 0.0, 1.0))
	var analog_mag := maxf(external_move.length(), touch_move.length())
	var running := Input.is_physical_key_pressed(KEY_SHIFT) or touch_sprint \
		or analog_mag > 0.92
	# Velocidad progresiva con el joystick: antes cruzar 0,92 de magnitud
	# saltaba de ~4,8 a ~8,3 m/s de golpe.
	var speed := speed_run if running else speed_walk
	if not running and analog_mag > 0.55:
		speed = lerpf(speed_walk, speed_run, (analog_mag - 0.55) / 0.45)
	_run_fov = running and input_dir.length() > 0.5
	var basis_yaw := Basis(Vector3.UP, yaw)
	var wish := (basis_yaw * Vector3(input_dir.x, 0, input_dir.y))
	if wish.length() > 0.01:
		wish = wish.normalized()
		# Giro suave, algo más rápido corriendo para no sentirse barco.
		CharacterFactory.turn_towards(body_root, wish, delta, 13.0 if running else 11.0)
	# Aceleración/frenada con rampa corta (antes velocidad instantánea:
	# arrancar, parar y girar 180° era un tirón). En el aire, poco control
	# para conservar el impulso del salto.
	var target_h := Vector2(wish.x, wish.z) * speed * input_dir.length()
	var current_h := Vector2(velocity.x, velocity.z)
	var accel := 7.0
	if is_on_floor():
		accel = 30.0 if input_dir.length() > 0.05 else 38.0
	current_h = current_h.move_toward(target_h, accel * delta)
	velocity.x = current_h.x
	velocity.z = current_h.y
	_jump_buffer = maxf(0.0, _jump_buffer - delta)
	_coyote = 0.12 if is_on_floor() else maxf(0.0, _coyote - delta)
	if is_on_floor() or _coyote > 0.0:
		if Input.is_physical_key_pressed(KEY_SPACE) or _jump_buffer > 0.0:
			velocity.y = jump_velocity
			_jump_buffer = 0.0
			_coyote = 0.0
		elif is_on_floor():
			velocity.y = -0.5
		else:
			velocity.y -= gravity * delta
	else:
		velocity.y -= gravity * delta
	move_and_slide()
	# Aterrizaje: pequeño gesto de flexión vía escala del cuerpo.
	if is_on_floor() and not _was_on_floor:
		_land_timer = 0.16
	_was_on_floor = is_on_floor()
	if body_root:
		var body := body_root.get_node_or_null("Body") as Node3D
		if body:
			if _land_timer > 0.0:
				_land_timer -= delta
				var squash := 1.0 - 0.10 * sin(clampf(_land_timer / 0.16, 0.0, 1.0) * PI)
				body.scale = Vector3(1.0 + (1.0 - squash) * 0.6, squash, 1.0)
			else:
				body.scale = Vector3.ONE
	var h_speed := Vector2(velocity.x, velocity.z).length()
	var state := ""
	if not is_on_floor():
		state = "jump" if velocity.y > 0.5 else "fall"
	CharacterFactory.animate(body_root, h_speed, delta, state)
	walk_phase = body_root.get_meta("anim_phase", 0.0)
	if global_position.y < -8.0:
		global_position.y = 2.0
		velocity = Vector3.ZERO

## Nado: sin gravedad normal, flotación suave y movimiento 3D hacia donde
## mira la cámara (incluido el pitch: mirar abajo y avanzar = bucear).
## main decide cuándo entra/sale de swim_mode según el nivel del agua.
func _swim_physics(delta: float, input_dir: Vector2) -> void:
	_run_fov = false
	var fast := touch_sprint or external_move.length() > 0.92
	var speed := speed_run * 0.78 if fast else speed_walk * 0.82
	var cam_basis := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)
	var wish := cam_basis * Vector3(input_dir.x, 0, input_dir.y)
	# Pitch amortiguado: la cámara por defecto mira algo hacia abajo y
	# nadar en superficie no debe convertirse en buceo constante.
	wish.y *= 0.6
	if wish.length() > 0.01:
		wish = wish.normalized() * input_dir.length()
	var vertical := clampf(swim_vertical, -1.0, 1.0)
	if Input.is_physical_key_pressed(KEY_SPACE):
		vertical += 1.0
	if Input.is_physical_key_pressed(KEY_SHIFT):
		vertical -= 1.0  # en el agua Shift baja; esprint es touch_sprint
	vertical = clampf(vertical, -1.0, 1.0)
	var target := wish * speed
	target.y += vertical * 2.7
	if absf(vertical) < 0.05 and absf(input_dir.y) < 0.05:
		target.y += 0.32  # flotación: tiende a subir despacio a superficie
	# Agua = inercia: la velocidad persigue al objetivo sin tirones.
	velocity = velocity.lerp(target, clampf(delta * 3.2, 0.0, 1.0))
	var flat_wish := Vector3(wish.x, 0, wish.z)
	if flat_wish.length() > 0.05:
		CharacterFactory.turn_towards(body_root, flat_wish.normalized(), delta, 7.0)
	if body_root:
		# Cuerpo tendido al nadar, cabeceando según suba o baje.
		var lean := clampf(0.55 - velocity.y * 0.16, 0.05, 1.0) \
			if Vector2(velocity.x, velocity.z).length() > 0.6 else 0.12
		body_root.rotation.x = lerpf(body_root.rotation.x, lean,
			clampf(delta * 4.0, 0.0, 1.0))
	move_and_slide()
	_was_on_floor = is_on_floor()
	CharacterFactory.animate(body_root, velocity.length(), delta, _get_swim_anim_state())
	if body_root:
		walk_phase = body_root.get_meta("anim_phase", 0.0)
	if global_position.y < -8.0:
		global_position.y = 2.0
		velocity = Vector3.ZERO

## "swim" si CharacterFactory lo soporta; si no, "fall" (brazos abiertos).
## Se detecta una vez mirando el código de la factory, así si otro bloque
## añade el estado swim se usa solo, sin tocar este archivo.
func _get_swim_anim_state() -> String:
	if _swim_anim_state != "":
		return _swim_anim_state
	_swim_anim_state = "fall"
	var scr = CharacterFactory
	if scr is GDScript and scr.source_code.contains("\"swim\""):
		_swim_anim_state = "swim"
	return _swim_anim_state
