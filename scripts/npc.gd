class_name Npc
extends CharacterBody3D
## Peatón / personaje con nombre: pasea, sigue rutas o se queda en su puesto.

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
var walk_phase := 0.0
var target := Vector3.ZERO
var wait_time := 0.0
var rng := RandomNumberGenerator.new()
var arm_l: MeshInstance3D
var arm_r: MeshInstance3D
var leg_l: MeshInstance3D
var leg_r: MeshInstance3D
var hero_pose := false

static func create(npc_name: String, shirt: Color, pants: Color, skin: Color, hair: Color,
		opts: Dictionary, dialog_lines: Array) -> Npc:
	var npc := Npc.new()
	npc.display_name = npc_name
	npc.lines = dialog_lines
	npc.rng.randomize()
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.36
	capsule.height = 1.72
	shape.shape = capsule
	shape.position.y = 0.9
	npc.add_child(shape)
	var o := opts.duplicate()
	if npc_name != "":
		o["name_label"] = npc_name
	npc.body_root = CharacterFactory.build_person(shirt, pants, skin, hair, o)
	npc.add_child(npc.body_root)
	npc.arm_l = npc.body_root.get_node_or_null("ArmL")
	npc.arm_r = npc.body_root.get_node_or_null("ArmR")
	npc.leg_l = npc.body_root.get_node_or_null("LegL")
	npc.leg_r = npc.body_root.get_node_or_null("LegR")
	return npc

func setup_home(pos: Vector3, radius: float) -> void:
	home = pos
	target = pos
	wander_radius = radius
	global_position = pos

func _physics_process(delta: float) -> void:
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
	velocity.x = wish.x * speed
	velocity.z = wish.z * speed
	if is_on_floor():
		velocity.y = -0.5
	else:
		velocity.y -= gravity * delta
	move_and_slide()
	if wish.length() > 0.05:
		var target_yaw := atan2(-wish.x, -wish.z)
		body_root.rotation.y = lerp_angle(body_root.rotation.y, target_yaw, delta * 8.0)
		walk_phase += delta * 8.5
	else:
		walk_phase = lerpf(walk_phase, roundf(walk_phase / PI) * PI, delta * 8.0)
	var swing := sin(walk_phase) * 0.55
	if hero_pose and wish.length() < 0.05:
		if arm_l: arm_l.rotation.z = 0.85
		if arm_r: arm_r.rotation.z = -0.85
		if arm_l: arm_l.rotation.x = 0.0
		if arm_r: arm_r.rotation.x = 0.0
	else:
		if arm_l: arm_l.rotation.z = 0.08
		if arm_r: arm_r.rotation.z = -0.08
		if arm_l: arm_l.rotation.x = swing
		if arm_r: arm_r.rotation.x = -swing
	if leg_l: leg_l.rotation.x = -swing
	if leg_r: leg_r.rotation.x = swing
	var cape := body_root.get_node_or_null("Cape") as MeshInstance3D
	if cape:
		cape.rotation.x = 0.16 + sin(Time.get_ticks_msec() * 0.004) * 0.07
	if global_position.y < -8.0:
		global_position = home + Vector3(0, 1, 0)
		velocity = Vector3.ZERO
