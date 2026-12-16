class_name Player
extends CharacterBody3D
## Personaje en tercera persona con CharacterBody3D y cámara orbital con colisión.
## Animación procedural según velocidad/salto (CharacterFactory.animate).
## API extra: play_gesture("wave"|"point"|"hero"|"punch", duración).
## Táctil (TouchControls): external_move (joystick, arriba=(0,-1)),
## touch_sprint, camera_drag(relative), camera_zoom_by(factor), jump().
## Nado: swim_mode + swim_vertical (+1 subir, -1 bajar; también Espacio/Shift).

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

func _ready() -> void:
	add_to_group("player")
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
	spring.spring_length = 7.5
	spring.margin = 0.4
	pivot.add_child(spring)
	camera = Camera3D.new()
	camera.fov = 62.0
	camera.far = 2600.0
	spring.add_child(camera)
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
	yaw -= relative.x * 0.0026 * sensitivity
	pitch = clampf(pitch - relative.y * 0.0026 * sensitivity, -1.15, 0.65)
	_update_camera_rotation()

## Pinch-zoom: factor > 1 acerca (dedos separándose), < 1 aleja.
func camera_zoom_by(factor: float) -> void:
	if spring and factor > 0.001:
		# Limitar el factor por evento: un pinch brusco no pega un salto.
		spring.spring_length = clampf(
			spring.spring_length / clampf(factor, 0.2, 5.0), 3.0, 14.0)

## Salto pedido por botón táctil: se guarda un instante por si el toque
## llega justo antes de tocar suelo (buffer), como en los plataformas.
func jump() -> void:
	_jump_buffer = 0.18

func _unhandled_input(event: InputEvent) -> void:
	if not control_enabled:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		yaw -= event.relative.x * 0.0026
		pitch = clampf(pitch - event.relative.y * 0.0026, -1.15, 0.65)
		_update_camera_rotation()
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			spring.spring_length = clampf(spring.spring_length - 0.8, 3.0, 14.0)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			spring.spring_length = clampf(spring.spring_length + 0.8, 3.0, 14.0)
	if event is InputEventKey and event.pressed and not event.echo:
		# El puñetazo (F) lo resuelve main; aquí solo el gesto visual.
		if event.physical_keycode == KEY_F:
			play_gesture("punch", 0.45)
		elif event.physical_keycode == KEY_V:
			play_gesture("wave", 1.6)

func _update_camera_rotation() -> void:
	var pivot := get_node_or_null("CameraPivot") as Node3D
	if pivot:
		pivot.rotation = Vector3(pitch, yaw, 0)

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
	var running := Input.is_physical_key_pressed(KEY_SHIFT) or touch_sprint \
		or external_move.length() > 0.92 or touch_move.length() > 0.92
	var speed := speed_run if running else speed_walk
	var basis_yaw := Basis(Vector3.UP, yaw)
	var wish := (basis_yaw * Vector3(input_dir.x, 0, input_dir.y))
	if wish.length() > 0.01:
		wish = wish.normalized()
		# Giro suave, algo más rápido corriendo para no sentirse barco.
		CharacterFactory.turn_towards(body_root, wish, delta, 13.0 if running else 11.0)
	velocity.x = wish.x * speed * input_dir.length()
	velocity.z = wish.z * speed * input_dir.length()
	_jump_buffer = maxf(0.0, _jump_buffer - delta)
	if is_on_floor():
		if Input.is_physical_key_pressed(KEY_SPACE) or _jump_buffer > 0.0:
			velocity.y = jump_velocity
			_jump_buffer = 0.0
		else:
			velocity.y = -0.5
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
