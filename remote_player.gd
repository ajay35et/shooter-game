extends Node3D

var peer_id: int = 0
var display_name: String = "Opponent"
var local_player_ref: Node3D
var gun_muzzle: Node3D
var sfx_walk_3d: AudioStreamPlayer3D

var target_pos: Vector3 = Vector3.ZERO
var target_rot_y: float = 0.0
var is_moving_remote: bool = false

func _ready():
	target_pos = global_position
	build_visuals()
	setup_walk_sound()

func build_visuals():
	var char_path = "res://assets/thief/scene.gltf"
	if ResourceLoader.exists(char_path):
		var model = load(char_path).instantiate()
		model.scale = Vector3(0.5, 0.5, 0.5)
		model.position = Vector3(0, 0.55, 0)
		model.rotation.y = PI
		add_child(model)
	else:
		var box = CSGBox3D.new()
		box.size = Vector3(0.5, 1.0, 0.4)
		box.position = Vector3(0, 0.5, 0)
		add_child(box)

	var gun_mesh = CSGBox3D.new()
	gun_mesh.size = Vector3(0.08, 0.11, 0.52)
	gun_mesh.position = Vector3(0.34, 0.72, -0.35)
	var gmat = StandardMaterial3D.new()
	gmat.albedo_color = Color("1F2421")
	gun_mesh.material = gmat
	add_child(gun_mesh)

	gun_muzzle = Node3D.new()
	gun_muzzle.position = Vector3(0.34, 0.72, -0.65)
	add_child(gun_muzzle)

	# Head Hitbox (1-Tap = 100 Damage)
	var head_area = Area3D.new()
	head_area.name = "RemoteHeadHitbox"
	head_area.collision_layer = 1
	head_area.set_meta("peer_id", peer_id)
	var head_col = CollisionShape3D.new()
	var head_shape = SphereShape3D.new()
	head_shape.radius = 0.36
	head_col.shape = head_shape
	head_col.position = Vector3(0, 1.15, 0)
	head_area.add_child(head_col)
	add_child(head_area)

	# Body Hitbox (2-Tap = 50 Damage)
	var body_area = Area3D.new()
	body_area.name = "RemoteBodyHitbox"
	body_area.collision_layer = 1
	body_area.set_meta("peer_id", peer_id)
	var body_col = CollisionShape3D.new()
	var body_shape = BoxShape3D.new()
	body_shape.size = Vector3(0.75, 0.85, 0.65)
	body_col.shape = body_shape
	body_col.position = Vector3(0, 0.55, 0)
	body_area.add_child(body_col)
	add_child(body_area)

func setup_walk_sound():
	sfx_walk_3d = AudioStreamPlayer3D.new()
	var path = "res://assets/sounds/walk.mp3"
	if ResourceLoader.exists(path):
		var stream = load(path)
		if stream is AudioStreamMP3:
			stream.loop = true
		sfx_walk_3d.stream = stream
	sfx_walk_3d.volume_db = -4.4
	sfx_walk_3d.unit_size = 6.0
	sfx_walk_3d.max_distance = 28.0
	add_child(sfx_walk_3d)

func update_transform(pos: Vector3, rot_y: float, moving: bool):
	target_pos = pos
	target_rot_y = rot_y
	is_moving_remote = moving

func _process(delta):
	global_position = global_position.lerp(target_pos, 18.0 * delta)
	rotation.y = lerp_angle(rotation.y, target_rot_y, 18.0 * delta)

	if sfx_walk_3d and sfx_walk_3d.stream:
		if visible and is_moving_remote:
			if not sfx_walk_3d.playing:
				sfx_walk_3d.play()
		else:
			if sfx_walk_3d.playing:
				sfx_walk_3d.stop()
