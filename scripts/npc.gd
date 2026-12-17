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
##
## Pulido bloque B:
## - Anti-atasco: si quiere moverse y en ~3 s no se acerca a su destino,
##   primero rodea (punto lateral), luego cambia de objetivo/punto de
##   ruta y por último se recoloca discretamente SOLO fuera de vista
##   (lejos del jugador o detrás de la cámara); si está a la vista sigue
##   rodeando, nunca desaparece delante del jugador.
## - Esquiva suavizada (sin vibración 8 Hz) y también entre peatones;
##   un NPC parado se aparta solo si un coche se le echa encima.
## - LOD de animación Kenney: lejos se pausa el AnimationPlayer y se
##   deja de llamar a CharacterFactory.animate (los de otros pueblos no
##   cuestan animación); al acercarse se reactiva con histéresis.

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

var _avoid := Vector3.ZERO        # empuje suavizado que se aplica
var _avoid_target := Vector3.ZERO # empuje recién calculado (8 Hz)
var _avoid_timer := 0.0
var _greet_cooldown := 0.0
var _face_point := Vector3.ZERO
var _face_time := 0.0
var _base_speed := 1.6
# Anti-atasco / LOD
var _stuck_timer := 0.0
var _stuck_stage := 0
var _last_dest_dist := -1.0
var _detour := Vector3.ZERO
var _detour_time := 0.0
var _anim_tier := 0  # 0 cerca, 1 media (1 de 3 frames), 2 lejos (pausado)
var _anim_frame := 0
var _lod_timer := 0.0
var _player_ref: Node3D = null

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
	npc.floor_snap_length = 0.4  # bordillos/cuestas sin flotar
	npc._avoid_timer = npc.rng.randf_range(0.0, 0.15)  # escalonar el coste
	npc._lod_timer = npc.rng.randf_range(0.0, 0.5)
	npc._anim_frame = npc.rng.randi() % 3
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
	_set_anim_tier(0)
	CharacterFactory.set_gesture(body_root, "hero" if hero_pose else "wave", 1.8)
	if target_node != null and is_instance_valid(target_node):
		face_point(target_node.global_position, 2.2)
	_greet_cooldown = 14.0

func face_point(pos: Vector3, seconds: float = 2.0) -> void:
	_face_point = pos
	_face_time = seconds

func sit_at(pos: Vector3, yaw: float) -> void:
	seated = true
	_set_anim_tier(0)
	global_position = pos
	if body_root:
		body_root.rotation.y = yaw
	velocity = Vector3.ZERO

func stand_up() -> void:
	seated = false
	wait_time = 0.5

func _physics_process(delta: float) -> void:
	_greet_cooldown = maxf(_greet_cooldown - delta, 0.0)
	_update_anim_lod(delta)
	if seated:
		velocity = Vector3.ZERO
		_animate_lod(0.0, delta, "sit")
		return
	var wish := Vector3.ZERO
	var speed := route_speed
	var dest := Vector3.ZERO
	var has_dest := false
	if follow_target != null and is_instance_valid(follow_target):
		dest = follow_target.global_position
		has_dest = true
		var to := dest - global_position
		to.y = 0
		if to.length() > follow_distance:
			wish = to.normalized()
			speed = 3.4
	elif not route.is_empty():
		dest = route[route_index]
		has_dest = true
		var to := dest - global_position
		to.y = 0
		if to.length() < 1.2:
			route_index = (route_index + 1) % route.size()
			_reset_stuck()
		else:
			wish = to.normalized()
	elif wander_radius > 0.5:
		dest = target
		has_dest = true
		if wait_time > 0.0:
			wait_time -= delta
		else:
			var to := target - global_position
			to.y = 0
			if to.length() < 1.0:
				wait_time = rng.randf_range(1.5, 5.0)
				target = home + Vector3(rng.randf_range(-wander_radius, wander_radius), 0,
					rng.randf_range(-wander_radius, wander_radius))
				_reset_stuck()
			else:
				wish = to.normalized()
				speed = 1.5

	# Desvío anti-atasco en curso: manda sobre el destino un rato.
	if _detour_time > 0.0:
		_detour_time -= delta
		var to_detour := _detour - global_position
		to_detour.y = 0
		if to_detour.length() > 0.6:
			wish = to_detour.normalized()
			speed = maxf(speed, 1.7)
		else:
			_detour_time = 0.0
	elif wish.length() > 0.05 and has_dest:
		_check_stuck(delta, dest, wish)

	# Esquiva barata: se recalcula a ~8 Hz escalonado y se suaviza al
	# aplicarla, para que el empuje no vibre a cada recálculo.
	_avoid_timer -= delta
	if _avoid_timer <= 0.0:
		_avoid_timer = 0.12
		_avoid_target = _compute_avoidance(wish)
	_avoid = _avoid.lerp(_avoid_target, clampf(delta * 7.0, 0.0, 1.0))
	if _avoid.length() < 0.03:
		_avoid = Vector3.ZERO
	if wish.length() > 0.05 and _avoid.length() > 0.01:
		# No dejar que la esquiva invierta la marcha (coche de frente):
		# se recorta la componente contraria al destino.
		var push := _avoid
		var against := push.dot(wish)
		if against < -0.35:
			push -= wish * (against + 0.35)
		wish = (wish + push).normalized()
		speed *= clampf(1.0 - _avoid.length() * 0.25, 0.55, 1.0)
	elif wish.length() <= 0.05 and _avoid.length() > 0.75:
		# Parado y algo se le echa encima (coche): apartarse de verdad.
		wish = _avoid.normalized()
		speed = 1.6

	# Velocidad con rampa: arrancar/parar/girar sin tirones.
	var target_h := Vector2(wish.x, wish.z) * speed
	var current_h := Vector2(velocity.x, velocity.z)
	current_h = current_h.move_toward(target_h, 7.0 * delta)
	velocity.x = current_h.x
	velocity.z = current_h.y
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
	_animate_lod(h_speed, delta, state)

	# Saludo ocasional al jugador si está cerca y el NPC está tranquilo.
	if display_name != "" and _greet_cooldown <= 0.0 and h_speed < 0.4 \
			and is_inside_tree():
		var p := _get_player()
		if p != null and global_position.distance_to(p.global_position) < 4.5:
			greet(p)
	if global_position.y < -8.0:
		global_position = home + Vector3(0, 1, 0)
		velocity = Vector3.ZERO
		_reset_stuck()


# ------------------------------------------------------------ anti-atasco
func _reset_stuck() -> void:
	_stuck_timer = 0.0
	_stuck_stage = 0
	_last_dest_dist = -1.0


## Cada 3 s comprueba si se ha acercado a su destino. Si no, escala:
## rodeo lateral -> cambio de objetivo -> recolocación fuera de vista.
func _check_stuck(delta: float, dest: Vector3, wish: Vector3) -> void:
	var flat_dest := Vector3(dest.x, global_position.y, dest.z)
	var dist := global_position.distance_to(flat_dest)
	if dist < 2.0:
		_reset_stuck()
		return
	if _last_dest_dist < 0.0:
		_last_dest_dist = dist
		_stuck_timer = 0.0
		return
	_stuck_timer += delta
	if _stuck_timer < 2.2:
		return
	_stuck_timer = 0.0
	var progressed := _last_dest_dist - dist
	_last_dest_dist = dist
	if progressed > 0.6:
		_stuck_stage = 0
		return
	_stuck_stage += 1
	var side := Vector3(-wish.z, 0, wish.x)
	if rng.randf() < 0.5:
		side = -side
	match _stuck_stage:
		1:
			_detour = global_position + side * 3.0 + wish * 1.5
			_detour_time = 2.2
		2:
			# Rodeo mayor (puede encontrar la esquina); cambiar de punto
			# de ruta aquí creaba un ciclo de ida y vuelta eterno.
			_detour = global_position + side * 5.5 + wish * 1.0
			_detour_time = 3.0
		_:
			if _out_of_view():
				# Recolocar junto a su destino/home sin que se vea.
				var spot := home
				if not route.is_empty() and follow_target == null:
					spot = route[route_index]
				global_position = Vector3(spot.x, spot.y + 0.6, spot.z)
				velocity = Vector3.ZERO
				_reset_stuck()
			elif not route.is_empty() and follow_target == null:
				# A la vista: dar media vuelta, como una persona. La
				# fase no se resetea del todo para no ciclar eternamente.
				route_index = (route_index + 1) % route.size()
				_stuck_stage = 1
				_last_dest_dist = -1.0
			elif wander_radius > 0.5 and follow_target == null:
				target = home + Vector3(
					rng.randf_range(-wander_radius, wander_radius), 0,
					rng.randf_range(-wander_radius, wander_radius))
				_stuck_stage = 1
				_last_dest_dist = -1.0
			else:
				_stuck_stage = 2
				_detour = global_position + side * 4.0 + wish * 1.0
				_detour_time = 2.5


## Lejos del jugador o detrás de la cámara: se puede recolocar sin que
## se note. Con el jugador encima, jamás.
func _out_of_view() -> bool:
	var p := _get_player()
	if p == null:
		return true
	var dist := global_position.distance_to(p.global_position)
	if dist > 30.0:
		return true
	if dist < 9.0 or not is_inside_tree():
		return false
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return false
	var to_npc := (global_position - cam.global_position).normalized()
	var cam_fwd := -cam.global_transform.basis.z
	return cam_fwd.dot(to_npc) < 0.05


func _get_player() -> Node3D:
	if _player_ref != null and is_instance_valid(_player_ref):
		return _player_ref
	_player_ref = null
	if is_inside_tree():
		_player_ref = get_tree().get_first_node_in_group("player") as Node3D
	return _player_ref


# ------------------------------------------------------------ LOD animación
## Distancia al jugador -> nivel de animación, con histéresis y chequeo
## escalonado a 2 Hz. Lejos (>70 m) el AnimationPlayer Kenney se pausa y
## no se llama a animate: los NPC de los otros pueblos cuestan ~0.
func _update_anim_lod(delta: float) -> void:
	_lod_timer -= delta
	if _lod_timer > 0.0:
		return
	_lod_timer = 0.5
	var p := _get_player()
	if p == null:
		_set_anim_tier(0)
		return
	var dist := global_position.distance_to(p.global_position)
	var tier := _anim_tier
	match _anim_tier:
		0:
			if dist > 75.0:
				tier = 2
			elif dist > 38.0:
				tier = 1
		1:
			if dist > 75.0:
				tier = 2
			elif dist < 32.0:
				tier = 0
		_:
			if dist < 60.0:
				tier = 1
			if dist < 32.0:
				tier = 0
	_set_anim_tier(tier)


func _set_anim_tier(tier: int) -> void:
	if tier == _anim_tier and tier != 2:
		return
	_anim_tier = tier
	if body_root != null and body_root.has_meta("kenney_anim"):
		var anim := body_root.get_meta("kenney_anim") as AnimationPlayer
		if anim != null and is_instance_valid(anim):
			anim.active = tier < 2


func _animate_lod(h_speed: float, delta: float, state: String) -> void:
	if body_root == null:
		return
	if _anim_tier >= 2:
		return  # pausado; walk_phase se queda como estaba
	if _anim_tier == 1:
		# A media distancia, animar 1 de cada 3 frames con el delta
		# acumulado: el gesto/fase avanza igual, cuesta un tercio.
		_anim_frame = (_anim_frame + 1) % 3
		if _anim_frame != 0:
			return
		delta *= 3.0
	CharacterFactory.animate(body_root, h_speed, delta, state)
	walk_phase = body_root.get_meta("anim_phase", 0.0)


## Empuje lateral para no chocar con el jugador, coches ni otros
## peatones (con predicción para los coches en marcha).
func _compute_avoidance(wish: Vector3) -> Vector3:
	if not is_inside_tree():
		return Vector3.ZERO
	# Sin destino (parado en su puesto) se usa hacia donde mira: solo un
	# empuje fuerte lo moverá (ver _physics_process).
	var facing := wish
	if facing.length() < 0.05:
		# El nodo no gira, gira body_root: mirar ahí.
		facing = -body_root.global_transform.basis.z if body_root \
			else -global_transform.basis.z
		facing.y = 0
		if facing.length() < 0.05:
			facing = Vector3.FORWARD
		facing = facing.normalized()
	var push := Vector3.ZERO
	# [nodo, radio, predicción s, fuerza]
	var obstacles: Array = []
	var p := _get_player()
	if p != null:
		obstacles.append([p, 1.4, 0.0, 1.0])
	for n in get_tree().get_nodes_in_group("vehicles"):
		obstacles.append([n, 2.6, 0.7, 1.0])
	for n in get_tree().get_nodes_in_group("npcs"):
		if n != self:
			obstacles.append([n, 0.85, 0.0, 0.55])
	for entry in obstacles:
		var node := entry[0] as Node3D
		if node == null or not is_instance_valid(node):
			continue
		var radius: float = entry[1]
		var ahead: float = entry[2]
		var weight: float = entry[3]
		var pos := node.global_position
		if ahead > 0.0 and node is RigidBody3D:
			var vel := (node as RigidBody3D).linear_velocity
			if vel.length() < 0.5:
				continue  # coche aparcado: ya lo rodea la ruta/colisión
			pos += vel * ahead
		var to := pos - global_position
		to.y = 0
		var dist_sq := to.length_squared()
		var range_m := radius + 2.2
		if dist_sq < 0.0025 or dist_sq > range_m * range_m:
			continue
		var dist := sqrt(dist_sq)
		var to_dir := to / dist
		if facing.dot(to_dir) < 0.15 and dist > radius:
			continue  # está detrás o muy de lado: no estorba
		var side := Vector3(-to_dir.z, 0, to_dir.x)
		if side.dot(facing) < 0.0:
			side = -side
		var strength := (1.0 - dist / range_m) * 1.6 * weight
		push += side * strength - to_dir * strength * 0.35
	return push.limit_length(1.4)
