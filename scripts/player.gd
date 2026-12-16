class_name Player
extends CharacterBody3D
## Personaje en tercera persona con CharacterBody3D y cámara orbital con colisión.

var speed_walk := 5.2
var speed_run := 9.0
var jump_velocity := 5.6
var gravity := 18.0
var yaw := 0.0
var pitch := -0.32
var control_enabled := true
var touch_move := Vector2.ZERO
var body_root: Node3D
var camera: Camera3D
var spring: SpringArm3D
var walk_phase := 0.0
var arm_l: MeshInstance3D
var arm_r: MeshInstance3D
var leg_l: MeshInstance3D
var leg_r: MeshInstance3D

func _ready() -> void:
	var shape := CollisionShape3D.new()
	shape.name = "Collision"
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.38
	capsule.height = 1.75
	shape.shape = capsule
	shape.position.y = 0.92
	add_child(shape)
	body_root = CharacterFactory.build_person(Color(0.16, 0.32, 0.55), Color(0.22, 0.22, 0.26),
		Color(0.85, 0.62, 0.45), Color(0.16, 0.10, 0.07), {})
	add_child(body_root)
	arm_l = body_root.get_node_or_null("ArmL")
	arm_r = body_root.get_node_or_null("ArmR")
	leg_l = body_root.get_node_or_null("LegL")
	leg_r = body_root.get_node_or_null("LegR")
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
	input_dir += touch_move
	input_dir = input_dir.limit_length(1.0)
	var running := Input.is_physical_key_pressed(KEY_SHIFT)
	var speed := speed_run if running else speed_walk
	var basis_yaw := Basis(Vector3.UP, yaw)
	var wish := (basis_yaw * Vector3(input_dir.x, 0, input_dir.y))
	if wish.length() > 0.01:
		wish = wish.normalized()
		var target_yaw := atan2(-wish.x, -wish.z)
		body_root.rotation.y = lerp_angle(body_root.rotation.y, target_yaw, delta * 12.0)
		walk_phase += delta * (11.0 if running else 8.0)
	else:
		walk_phase = lerpf(walk_phase, roundf(walk_phase / PI) * PI, delta * 10.0)
	velocity.x = wish.x * speed * input_dir.length()
	velocity.z = wish.z * speed * input_dir.length()
	if is_on_floor():
		if Input.is_physical_key_pressed(KEY_SPACE):
			velocity.y = jump_velocity
		else:
			velocity.y = -0.5
	else:
		velocity.y -= gravity * delta
	move_and_slide()
	var swing := sin(walk_phase) * 0.65
	if arm_l: arm_l.rotation.x = swing
	if arm_r: arm_r.rotation.x = -swing
	if leg_l: leg_l.rotation.x = -swing
	if leg_r: leg_r.rotation.x = swing
	if global_position.y < -8.0:
		global_position.y = 2.0
		velocity = Vector3.ZERO
