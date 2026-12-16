extends SceneTree
func _init() -> void:
	var root_node := Node3D.new()
	root.add_child(root_node)
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(200, 1, 200)
	shape.shape = box
	shape.position.y = -0.55
	body.add_child(shape)
	root_node.add_child(body)
	var car = load("res://scripts/vehicle.gd").create(Color.RED, false, "Test")
	root_node.add_child(car)
	car.global_position = Vector3(0, 1.6, 0)
	for i in range(240):
		if i > 60:
			car.drive(1.0/60.0, 1.0, 0.0, false)
		await physics_frame
		if i % 30 == 0:
			print("frame ", i, " pos=", car.global_position, " vel=", car.linear_velocity)
	print("FINAL ", car.global_position, " ", car.linear_velocity)
	quit()
