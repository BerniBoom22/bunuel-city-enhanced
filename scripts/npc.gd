class_name Npc
extends CharacterBody3D
## Peatón / personaje con nombre: pasea, sigue rutas, se queda en su puesto,
## esquiva al jugador y a los coches cercanos, saluda y puede sentarse.
##
## API extra para main/content:
##   greet(target = null)          # saluda (wave; hero si hero_pose) mirando al objetivo
##   sit_at(pos, yaw) / stand_up() # sentarse en un banco/punto conocido
##   face_point(pos, seconds)      # mirar hacia un punto un rato
## Grupos: "npcs" (todos), "pedestrians" (sin nombre).

var display_name := ""
var lines: Array = []
var home := Vector3.ZERO
var wander_radius := 0.0
var route: Array = []          # Array[Vector3]
var route_index := 0
var route_speed := 1.6
var follow_target: Node3D = null
var follow_distance := 3.2
var gravity := 18.0
var body_root: Node3D
var walk_phase := 0.0  # compatibilidad; la fase real vive en CharacterFactory
var target := Vector3.ZERO
var wait_time := 0.0
var rng := RandomNumberGenerator.new()
var arm_l: Node3D
var arm_r: Node3D
var leg_l: Node3D
var leg_r: Node3D
var hero_pose := false
var seated := false

var _avoid := Vector3.ZERO
var _avoid_timer := 0.0
var _greet_cooldown := 0.0
var _face_point := Vector3.ZERO
var _face_time := 0.0
var _base_speed := 1.6

static func create(npc_name: String, shirt: Color, pants: Color, skin: Color, hair: Color,
		opts: Dictionary, dialog_lines: Array) -> Npc:
	var npc := Npc.new()
	npc.display_name = npc_name
	npc.lines = dialog_lines
	npc.rng.randomize()
	# Aspecto emblemático por nombre; las opts explícitas de main/content mandan.
	var o := CharacterFactory.preset_opts(npc_name)
	for k in opts:
		o[k] = opts[k]
	if npc_name == "":
		npc._randomize_pedestrian(o)
	if npc_name != "":
		o["name_label"] = npc_name
	var scale_f: float = o.get("scale", 0.62 if o.get("child", false) else 1.0)
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.36 * scale_f
	capsule.height = 1.72 * scale_f
	shape.shape = capsule
	shape.position.y = 0.9 * scale_f
	npc.add_child(shape)
	npc.body_root = CharacterFactory.build_person(shirt, pants, skin, hair, o)
	npc.add_child(npc.body_root)
	npc.arm_l = npc.body_root.get_node_or_null("Body/Torso/ArmL")
	npc.arm_r = npc.body_root.get_node_or_null("Body/Torso/ArmR")
	npc.leg_l = npc.body_root.get_node_or_null("Body/LegL")
	npc.leg_r = npc.body_root.get_node_or_null("Body/LegR")
	npc.add_to_group("npcs")
	if npc_name == "":
		npc.add_to_group("pedestrians")
	npc._avoid_timer = npc.rng.randf_range(0.0, 0.15)  # escalonar el coste
	npc._greet_cooldown = npc.rng.randf_range(2.0, 8.0)
	return npc

## Variedad barata para peatones anónimos: niños, abuelos, faldas, barbas…
func _randomize_pedestrian(o: Dictionary) -> void:
	if o.has("child") or o.has("old") or o.has("skirt"):
		return
	var roll := rng.randf()
	if roll < 0.10:
		o["child"] = true
		o["hat"] = rng.randf() < 0.4
		o["cap_color"] = Color.from_hsv(rng.randf(), 0.65, 0.9)
	elif roll < 0.26:
		o["old"] = true
		o["stoop"] = true
		o["cane"] = rng.randf() < 0.7
		o["hair_style"] = "bun" if rng.randf() < 0.5 else "bald"
		o["hair_color"] = Color(0.82, 0.82, 0.84)
		route_speed = rng.randf_range(0.8, 1.1)
	else:
		if rng.randf() < 0.35:
			o["skirt"] = true
			o["hair_style"] = ["long", "bun", "ponytail"][rng.randi() % 3]
		elif rng.randf() < 0.30:
			o["beard"] = true
		if rng.randf() < 0.22:
			o["hat"] = true
			o["hat_style"] = "beanie" if rng.randf() < 0.35 else "cap"
			o["cap_color"] = Color.from_hsv(rng.randf(), 0.6, 0.85)
		if rng.randf() < 0.18:
			o["backpack"] = true
			o["backpack_color"] = Color.from_hsv(rng.randf(), 0.55, 0.8)
		if rng.randf() < 0.12:
			o["glasses"] = true

func setup_home(pos: Vector3, radius: float) -> void:
	home = pos
	target = pos
	wander_radius = radius
	global_position = pos

func greet(target_node: Node3D = null) -> void:
	if body_root == null:
		return
	CharacterFactory.set_gesture(body_root, "hero" if hero_pose else "wave", 1.8)
	if target_node != null and is_instance_valid(target_node):
		face_point(target_node.global_position, 2.2)
	_greet_cooldown = 14.0

func face_point(pos: Vector3, seconds: float = 2.0) -> void:
	_face_point = pos
	_face_time = seconds

func sit_at(pos: Vector3, yaw: float) -> void:
	seated = true
	global_position = pos
	if body_root:
		body_root.rotation.y = yaw
	velocity = Vector3.ZERO

func stand_up() -> void:
	seated = false
	wait_time = 0.5

func _physics_process(delta: float) -> void:
	_greet_cooldown = maxf(_greet_cooldown - delta, 0.0)
	if seated:
		velocity = Vector3.ZERO
		CharacterFactory.animate(body_root, 0.0, delta, "sit")
		return
	var wish := Vector3.ZERO
	var speed := route_speed
	if follow_target != null and is_instance_valid(follow_target):
		var to := follow_target.global_position - global_position
		to.y = 0
		if to.length() > follow_distance:
			wish = to.normalized()
			speed = 3.4
	elif not route.is_empty():
		var dest: Vector3 = route[route_index]
		var to := dest - global_position
		to.y = 0
		if to.length() < 1.2:
			route_index = (route_index + 1) % route.size()
		else:
			wish = to.normalized()
	elif wander_radius > 0.5:
		if wait_time > 0.0:
			wait_time -= delta
		else:
			var to := target - global_position
			to.y = 0
			if to.length() < 1.0:
				wait_time = rng.randf_range(1.5, 5.0)
				target = home + Vector3(rng.randf_range(-wander_radius, wander_radius), 0,
					rng.randf_range(-wander_radius, wander_radius))
			else:
				wish = to.normalized()
				speed = 1.5

	# Esquiva barata: se recalcula a ~8 Hz escalonado entre peatones.
	_avoid_timer -= delta
	if _avoid_timer <= 0.0:
		_avoid_timer = 0.12
		_avoid = _compute_avoidance(wish)
	if wish.length() > 0.05 and _avoid.length() > 0.01:
		wish = (wish + _avoid).normalized()
		speed *= clampf(1.0 - _avoid.length() * 0.25, 0.55, 1.0)

	velocity.x = wish.x * speed
	velocity.z = wish.z * speed
	if is_on_floor():
		velocity.y = -0.5
	else:
		velocity.y -= gravity * delta
	move_and_slide()

	var h_speed := Vector2(velocity.x, velocity.z).length()
	if _face_time > 0.0:
		_face_time -= delta
		var to_face := _face_point - global_position
		to_face.y = 0
		if to_face.length() > 0.2:
			CharacterFactory.turn_towards(body_root, to_face, delta, 7.0)
	elif wish.length() > 0.05:
		CharacterFactory.turn_towards(body_root, wish, delta, 8.0)
	var state := ""
	if not is_on_floor():
		state = "jump" if velocity.y > 0.5 else "fall"
	elif hero_pose and h_speed < 0.3:
		state = "hero"
	CharacterFactory.animate(body_root, h_speed, delta, state)
	walk_phase = body_root.get_meta("anim_phase", 0.0)

	# Saludo ocasional al jugador si está cerca y el NPC está tranquilo.
	if display_name != "" and _greet_cooldown <= 0.0 and h_speed < 0.4 \
			and is_inside_tree():
		var players := get_tree().get_nodes_in_group("player")
		if not players.is_empty():
			var p := players[0] as Node3D
			if p != null and global_position.distance_to(p.global_position) < 4.5:
				greet(p)
	if global_position.y < -8.0:
		global_position = home + Vector3(0, 1, 0)
		velocity = Vector3.ZERO

## Empuje lateral para no chocar con el jugador ni con coches (con predicción).
func _compute_avoidance(wish: Vector3) -> Vector3:
	if not is_inside_tree() or wish.length() < 0.05:
		return Vector3.ZERO
	var push := Vector3.ZERO
	var obstacles: Array = []
	for n in get_tree().get_nodes_in_group("player"):
		obstacles.append([n, 1.4, 0.0])
	for n in get_tree().get_nodes_in_group("vehicles"):
		obstacles.append([n, 2.6, 0.7])
	for entry in obstacles:
		var node := entry[0] as Node3D
		if node == null or not is_instance_valid(node):
			continue
		var radius: float = entry[1]
		var ahead: float = entry[2]
		var pos := node.global_position
		if ahead > 0.0 and node is RigidBody3D:
			pos += (node as RigidBody3D).linear_velocity * ahead
		var to := pos - global_position
		to.y = 0
		var dist := to.length()
		var range_m := radius + 2.2
		if dist < 0.05 or dist > range_m:
			continue
		if wish.dot(to.normalized()) < 0.15 and dist > radius:
			continue  # está detrás o muy de lado: no estorba
		var side := Vector3(-to.z, 0, to.x).normalized()
		if side.dot(wish) < 0.0:
			side = -side
		var strength := (1.0 - dist / range_m) * 1.6
		push += side * strength - to.normalized() * strength * 0.35
	return push.limit_length(1.4)
