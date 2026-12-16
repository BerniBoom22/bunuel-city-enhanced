class_name GameVehicle
extends VehicleBody3D
## Coche con física VehicleBody3D de Godot (suspensión, tracción, derrape).

var display_name := "Coche"
var is_police := false
var occupied := false
var siren_on := false
var max_engine := 460.0
var wheel_fl: VehicleWheel3D
var wheel_fr: VehicleWheel3D
var beacon_r: MeshInstance3D
var beacon_b: MeshInstance3D
var brake_lights: Array = []
var time_acc := 0.0

static func create(color: Color, police: bool = false, vehicle_name: String = "Coche") -> GameVehicle:
	var v := GameVehicle.new()
	v.display_name = vehicle_name
	v.is_police = police
	v.mass = 140.0
	v.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	v.center_of_mass = Vector3(0, -0.25, 0)
	var paint := MaterialsFactory.solid(color, 0.32, 0.65)
	paint.metallic_specular = 0.9
	var glass := MaterialsFactory.solid(Color(0.10, 0.18, 0.26), 0.08, 0.8)
	var trim := MaterialsFactory.solid(Color(0.10, 0.10, 0.11), 0.7)
	var body_shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.85, 0.85, 4.35)
	body_shape.shape = box
	body_shape.position.y = 0.82
	v.add_child(body_shape)
	var lower := MeshInstance3D.new()
	var lower_mesh := BoxMesh.new()
	lower_mesh.size = Vector3(1.85, 0.62, 4.35)
	lower.mesh = lower_mesh
	lower.material_override = paint
	lower.position.y = 0.80
	lower.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	v.add_child(lower)
	var hood := MeshInstance3D.new()
	var hood_mesh := BoxMesh.new()
	hood_mesh.size = Vector3(1.70, 0.30, 1.05)
	hood.mesh = hood_mesh
	hood.material_override = paint
	hood.position = Vector3(0, 1.04, -1.62)
	hood.rotation.x = 0.10
	hood.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	v.add_child(hood)
	var cabin := MeshInstance3D.new()
	var cabin_mesh := BoxMesh.new()
	cabin_mesh.size = Vector3(1.62, 0.62, 2.05)
	cabin.mesh = cabin_mesh
	cabin.material_override = glass
	cabin.position = Vector3(0, 1.40, 0.12)
	cabin.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	v.add_child(cabin)
	var roof := MeshInstance3D.new()
	var roof_mesh := BoxMesh.new()
	roof_mesh.size = Vector3(1.66, 0.09, 1.95)
	roof.mesh = roof_mesh
	roof.material_override = paint
	roof.position = Vector3(0, 1.74, 0.12)
	v.add_child(roof)
	for sx in [-1.0, 1.0]:
		var head := MeshInstance3D.new()
		var hm := BoxMesh.new()
		hm.size = Vector3(0.42, 0.16, 0.06)
		head.mesh = hm
		head.material_override = MaterialsFactory.solid(Color(1, 0.95, 0.78), 0.25, 0.2, 1.2)
		head.position = Vector3(sx * 0.58, 0.94, -2.19)
		v.add_child(head)
		var tail := MeshInstance3D.new()
		var tm := BoxMesh.new()
		tm.size = Vector3(0.42, 0.15, 0.06)
		tail.mesh = tm
		tail.material_override = MaterialsFactory.solid(Color(0.65, 0.06, 0.08), 0.3, 0.2, 0.7)
		tail.position = Vector3(sx * 0.58, 0.96, 2.19)
		v.add_child(tail)
		v.brake_lights.append(tail)
		var mirror := MeshInstance3D.new()
		var mm := BoxMesh.new()
		mm.size = Vector3(0.10, 0.16, 0.24)
		mirror.mesh = mm
		mirror.material_override = trim
		mirror.position = Vector3(sx * 1.0, 1.44, -0.78)
		v.add_child(mirror)
	if police:
		var stripe := MeshInstance3D.new()
		var sm := BoxMesh.new()
		sm.size = Vector3(1.87, 0.30, 4.37)
		stripe.mesh = sm
		stripe.material_override = MaterialsFactory.solid(Color(0.08, 0.16, 0.42), 0.45, 0.3)
		stripe.position.y = 0.84
		v.add_child(stripe)
		var label := Label3D.new()
		label.text = "GUARDIA CIVIL"
		label.font_size = 64
		label.pixel_size = 0.004
		label.modulate = Color.WHITE
		label.position = Vector3(0.95, 1.0, 0)
		label.rotation.y = PI * 0.5
		v.add_child(label)
		for i in range(2):
			var beacon := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(0.34, 0.16, 0.30)
			beacon.mesh = bm
			beacon.material_override = MaterialsFactory.solid(
				Color(0.9, 0.1, 0.1) if i == 0 else Color(0.1, 0.25, 0.95), 0.3, 0.2, 1.5)
			beacon.position = Vector3(-0.22 if i == 0 else 0.22, 1.88, 0.12)
			v.add_child(beacon)
			if i == 0:
				v.beacon_r = beacon
			else:
				v.beacon_b = beacon
	var wheel_positions := [Vector3(-0.82, 0.58, -1.42), Vector3(0.82, 0.58, -1.42),
		Vector3(-0.82, 0.58, 1.42), Vector3(0.82, 0.58, 1.42)]
	for i in range(4):
		var wheel := VehicleWheel3D.new()
		wheel.position = wheel_positions[i]
		wheel.wheel_radius = 0.36
		wheel.wheel_rest_length = 0.30
		wheel.suspension_travel = 0.28
		wheel.suspension_stiffness = 14.0
		wheel.suspension_max_force = 8000.0
		wheel.damping_compression = 1.4
		wheel.damping_relaxation = 1.8
		wheel.wheel_friction_slip = 2.4
		wheel.use_as_steering = i < 2
		wheel.use_as_traction = i >= 2
		v.add_child(wheel)
		var tire := MeshInstance3D.new()
		var tire_mesh := CylinderMesh.new()
		tire_mesh.top_radius = 0.36
		tire_mesh.bottom_radius = 0.36
		tire_mesh.height = 0.26
		tire_mesh.radial_segments = 18
		tire.mesh = tire_mesh
		tire.material_override = trim
		tire.rotation.z = PI * 0.5
		wheel.add_child(tire)
		var hub := MeshInstance3D.new()
		var hub_mesh := CylinderMesh.new()
		hub_mesh.top_radius = 0.19
		hub_mesh.bottom_radius = 0.19
		hub_mesh.height = 0.28
		hub_mesh.radial_segments = 10
		hub.mesh = hub_mesh
		hub.material_override = MaterialsFactory.solid(Color(0.75, 0.77, 0.80), 0.3, 0.85)
		hub.rotation.z = PI * 0.5
		wheel.add_child(hub)
		if i == 0:
			v.wheel_fl = wheel
		elif i == 1:
			v.wheel_fr = wheel
	return v

func speed_kmh() -> float:
	return linear_velocity.length() * 3.6

func drive(delta: float, throttle: float, steer_input: float, handbrake: bool) -> void:
	var forward_speed := -global_transform.basis.z.dot(linear_velocity)
	steering = move_toward(steering, steer_input * 0.52, delta * 3.2)
	if throttle > 0.05:
		engine_force = -max_engine * throttle
		brake = 0.0
	elif throttle < -0.05:
		if forward_speed > 1.0:
			engine_force = 0.0
			brake = 14.0
		else:
			engine_force = max_engine * 0.55 * -throttle
			brake = 0.0
	else:
		engine_force = 0.0
		brake = 2.0
	if handbrake:
		brake = 18.0
		if wheel_fl:
			wheel_fl.wheel_friction_slip = 1.1
		if wheel_fr:
			wheel_fr.wheel_friction_slip = 1.1
	else:
		if wheel_fl:
			wheel_fl.wheel_friction_slip = 2.4
		if wheel_fr:
			wheel_fr.wheel_friction_slip = 2.4
	for tail in brake_lights:
		var m := (tail as MeshInstance3D).material_override as StandardMaterial3D
		if m:
			m.emission_energy_multiplier = 2.2 if throttle < -0.05 or handbrake else 0.7

func stop() -> void:
	engine_force = 0.0
	brake = 16.0

func _process(delta: float) -> void:
	if is_police and (siren_on or occupied):
		time_acc += delta * 9.0
		var phase := sin(time_acc) > 0.0
		if beacon_r:
			(beacon_r.material_override as StandardMaterial3D).emission_energy_multiplier = 4.0 if phase else 0.3
		if beacon_b:
			(beacon_b.material_override as StandardMaterial3D).emission_energy_multiplier = 0.3 if phase else 4.0
