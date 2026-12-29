extends Node3D

func _ready():
	setup_sky_and_sun()

	if GameState.selected_map == "Ruin":
		build_ruin_arena()
		add_scenery_trees_and_rocks()
	elif GameState.selected_map == "Iceburz":
		build_iceburz_arena()
	else:
		build_tdm_arena()
		add_scenery_trees_and_rocks()

func setup_sky_and_sun():
	var env = Environment.new()
	var sky_mat = ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.22, 0.55, 0.94)
	sky_mat.sky_horizon_color = Color(0.76, 0.87, 0.98)
	sky_mat.ground_horizon_color = Color(0.70, 0.76, 0.82)
	sky_mat.ground_bottom_color = Color(0.32, 0.36, 0.42)
	sky_mat.sun_angle_max = 32.0
	sky_mat.sun_curve = 0.1

	var sky = Sky.new()
	sky.sky_material = sky_mat
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.9

	var world_env = WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	world_env.environment = env
	add_child(world_env)

	var sun = get_node_or_null("DirectionalLight3D")
	if not sun:
		sun = DirectionalLight3D.new()
		sun.name = "DirectionalLight3D"
		add_child(sun)
	sun.light_color = Color(1.0, 0.96, 0.88)
	sun.light_energy = 1.25
	sun.rotation_degrees = Vector3(-45, 35, 0)
	# Lag fix: LOW/MEDIUM par shadows OFF rahengi
	sun.shadow_enabled = GameState.graphics_quality >= 2

func build_iceburz_arena():
	var map_path = "res://assets/iceburz/scene.gltf"
	if not ResourceLoader.exists(map_path):
		build_tdm_arena()
		return
	var map_instance = load(map_path).instantiate()
	map_instance.name = "IceburzArena"
	add_child(map_instance)
	add_collisions_recursive(map_instance)

func add_collisions_recursive(node: Node):
	if node is MeshInstance3D:
		node.create_trimesh_collision()
	for child in node.get_children():
		add_collisions_recursive(child)

func build_tdm_arena():
	var mat_floor = StandardMaterial3D.new()
	mat_floor.albedo_color = Color("5C646B")
	var mat_wall = StandardMaterial3D.new()
	mat_wall.albedo_color = Color("3E444A")
	var mat_red = StandardMaterial3D.new()
	mat_red.albedo_color = Color("B23A48")
	var mat_blue = StandardMaterial3D.new()
	mat_blue.albedo_color = Color("2A6F97")

	make_box(Vector3(60, 1, 80), Vector3(0, -0.5, 0), mat_floor)
	make_box(Vector3(60, 6, 1), Vector3(0, 3, -40), mat_wall)
	make_box(Vector3(60, 6, 1), Vector3(0, 3, 40), mat_wall)
	make_box(Vector3(1, 6, 80), Vector3(-30, 3, 0), mat_wall)
	make_box(Vector3(1, 6, 80), Vector3(30, 3, 0), mat_wall)
	make_box(Vector3(6, 3, 12), Vector3(-12, 1.5, -14), mat_red)
	make_box(Vector3(6, 3, 12), Vector3(12, 1.5, -14), mat_blue)
	make_box(Vector3(10, 3, 4), Vector3(0, 1.5, 0), mat_red)
	make_box(Vector3(6, 3, 12), Vector3(-12, 1.5, 14), mat_blue)
	make_box(Vector3(6, 3, 12), Vector3(12, 1.5, 14), mat_red)

func build_ruin_arena():
	var mat_sand = StandardMaterial3D.new()
	mat_sand.albedo_color = Color("C8B08A")
	var mat_stone = StandardMaterial3D.new()
	mat_stone.albedo_color = Color("8D7B68")
	make_box(Vector3(60, 1, 80), Vector3(0, -0.5, 0), mat_sand)
	make_box(Vector3(60, 5, 1), Vector3(0, 2.5, -40), mat_stone)
	make_box(Vector3(60, 5, 1), Vector3(0, 2.5, 40), mat_stone)
	make_box(Vector3(1, 5, 80), Vector3(-30, 2.5, 0), mat_stone)
	make_box(Vector3(1, 5, 80), Vector3(30, 2.5, 0), mat_stone)
	for pos in [Vector3(-10, 2.5, -15), Vector3(10, 2.5, -15), Vector3(0, 2.5, 0), Vector3(-10, 2.5, 15), Vector3(10, 2.5, 15)]:
		make_box(Vector3(3, 5, 3), pos, mat_stone)

func add_scenery_trees_and_rocks():
	var mat_trunk = StandardMaterial3D.new()
	mat_trunk.albedo_color = Color("5C4033")
	var mat_leaf = StandardMaterial3D.new()
	mat_leaf.albedo_color = Color("2D6A4F")
	for pos in [Vector3(-24, 0, -24), Vector3(24, 0, -24), Vector3(-24, 0, 24), Vector3(24, 0, 24)]:
		make_box(Vector3(0.8, 3.0, 0.8), pos + Vector3(0, 1.5, 0), mat_trunk)
		make_box(Vector3(3.2, 2.6, 3.2), pos + Vector3(0, 4.0, 0), mat_leaf)

func make_box(size: Vector3, pos: Vector3, mat: Material):
	var b = CSGBox3D.new()
	b.size = size
	b.position = pos
	b.material = mat
	b.use_collision = true
	add_child(b)
