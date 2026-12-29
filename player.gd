extends CharacterBody3D

const SPEED = 7.0
const JUMP_VELOCITY = 5.5
const MOUSE_SENSITIVITY = 0.003
const TOUCH_SENSITIVITY = 0.006
const MAX_AMMO = 30
const RELOAD_TIME = 1.4
const MAX_HP = 100

var gravity = ProjectSettings.get_setting("physics/3d/default_gravity")

@onready var camera = $Camera3D
@onready var old_gun = get_node_or_null("Camera3D/Gun")
@onready var aim_ray = $Camera3D/AimRay
@onready var canvas = get_node_or_null("../CanvasLayer")

@onready var fire_btn = get_node_or_null("../CanvasLayer/FireBtn")
@onready var jump_btn = get_node_or_null("../CanvasLayer/JumpBtn")
@onready var joystick = get_node_or_null("../CanvasLayer/Joystick")

var fps_gun_holder: Node3D
var gun_default_pos = Vector3(0.0, -0.32, -0.62)
var gun_default_rot = Vector3(0.0, PI, 0.0)

var player_hp: int = MAX_HP
var ammo: int = MAX_AMMO
var is_reloading: bool = false
var reload_timer: float = 0.0
var match_time_left: float = 300.0
var respawn_timer: float = 0.0
var is_dead: bool = false
var heart_time: float = 0.0
var heart_base_y: float = 1.4

var fire_cooldown = 0.0
var aim_touch_id = -1
var move_touch_id = -1
var move_input = Vector2.ZERO
var is_firing_mobile = false
var match_ended: bool = false

# Multiplayer
var remote_players: Dictionary = {} # peer_id -> Node3D
var net_sync_timer: float = 0.0

# HUD & Menus
var score_label: Label
var timer_label: Label
var ammo_label: Label
var health_bar: ProgressBar
var health_text: Label
var kill_feed_label: Label
var respawn_countdown_label: Label
var back_dmg_indicator: ColorRect
var fade_overlay: ColorRect
var reload_btn: Button
var settings_panel: Panel
var winner_panel: Panel
var winner_label: Label
var leaderboard_label: Label

# Loadout Edit Mode
var is_editing_loadout: bool = false
var dragging_control: Control = null
var save_loadout_btn: Button

var heart_pickup: Area3D
var player_body_model: Node3D
var char_anim: AnimationPlayer
var walk_anim_name: String = ""

var sfx_jump: AudioStreamPlayer
var sfx_fire: AudioStreamPlayer
var sfx_walk: AudioStreamPlayer
var sfx_killed: AudioStreamPlayer
var sfx_yee: AudioStreamPlayer
var sfx_hurt: AudioStreamPlayer
var sfx_heal: AudioStreamPlayer
var sfx_win: AudioStreamPlayer
var sfx_lose: AudioStreamPlayer

func _ready():
	GameState.update_match_rules()
	match_time_left = GameState.match_time_limit

	if GameState.selected_map == "Iceburz":
		global_position = Vector3(0, 3.0, 0)

	camera.fov = 78.0
	camera.near = 0.05
	aim_ray.collide_with_areas = true
	aim_ray.collide_with_bodies = true

	if not OS.has_feature("mobile"):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	if fire_btn:
		fire_btn.button_down.connect(func(): if not is_editing_loadout and not is_dead: is_firing_mobile = true)
		fire_btn.button_up.connect(func(): is_firing_mobile = false)
	if jump_btn:
		jump_btn.pressed.connect(func(): if not is_editing_loadout and not is_dead: do_jump())

	setup_audio()
	apply_master_volume(GameState.master_volume)
	load_fps_gun_model()
	load_player_character_model()
	build_hud_and_menus()
	apply_saved_loadout()
	spawn_enemy_bot()
	spawn_remote_players()
	spawn_heart_pickup()

func is_match_over() -> bool:
	return match_ended

func setup_audio():
	sfx_jump = make_audio_player("res://assets/sounds/jump.mp3", false)
	sfx_fire = make_audio_player("res://assets/sounds/fire.mp3", false)
	sfx_walk = make_audio_player("res://assets/sounds/walk.mp3", true)
	sfx_killed = make_audio_player("res://assets/sounds/killed.mp3", false)
	sfx_yee = make_audio_player("res://assets/sounds/yee.mp3", false)
	sfx_hurt = make_audio_player("res://assets/sounds/huu.mp3", false)
	sfx_heal = make_audio_player("res://assets/sounds/heal.mp3", false)
	sfx_win = make_audio_player("res://assets/sounds/win.mp3", false)
	sfx_lose = make_audio_player("res://assets/sounds/lose.mp3", false)

func make_audio_player(path: String, should_loop: bool) -> AudioStreamPlayer:
	var p = AudioStreamPlayer.new()
	if ResourceLoader.exists(path):
		var stream = load(path)
		if should_loop:
			if stream is AudioStreamWAV: stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
			elif stream is AudioStreamMP3: stream.loop = true
			elif stream is AudioStreamOggVorbis: stream.loop = true
		p.stream = stream
	add_child(p)
	return p

func apply_master_volume(val: float):
	GameState.master_volume = val
	var bus_idx = AudioServer.get_bus_index("Master")
	if val <= 0.01:
		AudioServer.set_bus_mute(bus_idx, true)
	else:
		AudioServer.set_bus_mute(bus_idx, false)
		AudioServer.set_bus_volume_db(bus_idx, linear_to_db(val))

func stop_end_sounds():
	if sfx_win and sfx_win.playing: sfx_win.stop()
	if sfx_lose and sfx_lose.playing: sfx_lose.stop()
	if sfx_walk and sfx_walk.playing: sfx_walk.stop()
	if sfx_killed and sfx_killed.playing: sfx_killed.stop()
	if sfx_yee and sfx_yee.playing: sfx_yee.stop()
	if sfx_hurt and sfx_hurt.playing: sfx_hurt.stop()
	if sfx_heal and sfx_heal.playing: sfx_heal.stop()

func do_jump():
	if is_on_floor() and not match_ended and not is_dead:
		velocity.y = JUMP_VELOCITY
		if sfx_jump and sfx_jump.stream:
			sfx_jump.play()

func load_fps_gun_model():
	if old_gun: old_gun.visible = false
	fps_gun_holder = Node3D.new()
	fps_gun_holder.position = gun_default_pos
	fps_gun_holder.rotation = gun_default_rot
	camera.add_child(fps_gun_holder)

	var gun_path = "res://assets/gun/scene.gltf"
	if ResourceLoader.exists(gun_path):
		var gun_model = load(gun_path).instantiate()
		gun_model.scale = Vector3(0.85, 0.85, 0.85)
		fps_gun_holder.add_child(gun_model)
	else:
		var box = CSGBox3D.new()
		box.size = Vector3(0.12, 0.16, 0.65)
		fps_gun_holder.add_child(box)

func load_player_character_model():
	var char_path = "res://assets/thief/scene.gltf"
	if not ResourceLoader.exists(char_path): return
	player_body_model = load(char_path).instantiate()
	player_body_model.visible = false
	player_body_model.scale = Vector3(0.5, 0.5, 0.5)
	player_body_model.position = Vector3(0, -1.0, 0.55)
	player_body_model.rotation.y = PI
	add_child(player_body_model)
	char_anim = find_animation_player(player_body_model)
	if char_anim:
		var anims = char_anim.get_animation_list()
		if anims.size() > 0: walk_anim_name = anims[0]

func spawn_enemy_bot():
	if multiplayer.has_multiplayer_peer() and multiplayer.get_peers().size() > 0: return
	var bot_script = load("res://enemy_bot.gd")
	var bot = CharacterBody3D.new()
	bot.set_script(bot_script)
	bot.position = Vector3(0, 2.5, -20)
	bot.player_ref = self
	get_parent().add_child.call_deferred(bot)

func spawn_remote_players():
	if not multiplayer.has_multiplayer_peer():
		return
	var script = load("res://remote_player.gd")
	for id in multiplayer.get_peers():
		if remote_players.has(id):
			continue
		var rp = Node3D.new()
		rp.name = "RemotePlayer_" + str(id)
		rp.set_script(script)
		rp.peer_id = id
		rp.display_name = GameState.connected_players.get(id, "Player " + str(id))
		rp.local_player_ref = self
		rp.position = Vector3(0, 1.5, -18 if multiplayer.is_server() else 18)
		get_parent().add_child.call_deferred(rp)
		remote_players[id] = rp

func spawn_heart_pickup():
	heart_pickup = Area3D.new()
	heart_pickup.name = "HeartPickup"

	var col = CollisionShape3D.new()
	var shape = SphereShape3D.new()
	shape.radius = 0.9
	col.shape = shape
	heart_pickup.add_child(col)

	var heart_mat = StandardMaterial3D.new()
	heart_mat.albedo_color = Color(1.0, 0.12, 0.25)
	heart_mat.emission_enabled = true
	heart_mat.emission = Color(1.0, 0.08, 0.2)
	heart_mat.emission_energy_multiplier = 3.0

	var left_lobe = CSGSphere3D.new()
	left_lobe.radius = 0.28
	left_lobe.position = Vector3(-0.2, 0.2, 0)
	left_lobe.material = heart_mat
	heart_pickup.add_child(left_lobe)

	var right_lobe = CSGSphere3D.new()
	right_lobe.radius = 0.28
	right_lobe.position = Vector3(0.2, 0.2, 0)
	right_lobe.material = heart_mat
	heart_pickup.add_child(right_lobe)

	var tip = CSGBox3D.new()
	tip.size = Vector3(0.45, 0.45, 0.35)
	tip.position = Vector3(0, -0.02, 0)
	tip.rotation_degrees = Vector3(0, 0, 45)
	tip.material = heart_mat
	heart_pickup.add_child(tip)

	var aura = OmniLight3D.new()
	aura.light_color = Color(1.0, 0.15, 0.3)
	aura.light_energy = 2.5
	aura.omni_range = 4.5
	heart_pickup.add_child(aura)

	heart_pickup.body_entered.connect(func(body):
		if body == self and not match_ended and not is_dead:
			player_hp = MAX_HP
			update_health_ui()
			if sfx_heal and sfx_heal.stream:
				sfx_heal.play()
			relocate_heart_pickup()
	)
	get_parent().add_child.call_deferred(heart_pickup)
	call_deferred("relocate_heart_pickup")

func relocate_heart_pickup():
	if heart_pickup:
		heart_pickup.global_position = Vector3(randf_range(-18, 18), heart_base_y, randf_range(-24, 18))

func find_animation_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer: return node
	for child in node.get_children():
		var found = find_animation_player(child)
		if found: return found
	return null

func build_hud_and_menus():
	if not canvas: return

	kill_feed_label = Label.new()
	kill_feed_label.position = Vector2(20, 20)
	kill_feed_label.add_theme_font_size_override("font_size", 20)
	kill_feed_label.add_theme_color_override("font_color", Color(1.0, 0.9, 0.25))
	kill_feed_label.text = ""
	canvas.add_child(kill_feed_label)

	respawn_countdown_label = Label.new()
	respawn_countdown_label.visible = false
	respawn_countdown_label.position = Vector2(340, 260)
	respawn_countdown_label.size = Vector2(600, 120)
	respawn_countdown_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	respawn_countdown_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	respawn_countdown_label.add_theme_font_size_override("font_size", 58)
	respawn_countdown_label.add_theme_color_override("font_color", Color(0.18, 0.95, 0.35))
	canvas.add_child(respawn_countdown_label)

	back_dmg_indicator = ColorRect.new()
	back_dmg_indicator.color = Color(1.0, 0.08, 0.08, 0.0)
	back_dmg_indicator.position = Vector2(340, 620)
	back_dmg_indicator.size = Vector2(600, 100)
	back_dmg_indicator.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(back_dmg_indicator)

	score_label = Label.new()
	score_label.position = Vector2(490, 14)
	score_label.add_theme_font_size_override("font_size", 24)
	score_label.text = "YOU: 0 / %d  |  ENEMY: 0 / %d" % [GameState.kills_to_win, GameState.kills_to_win]
	canvas.add_child(score_label)

	timer_label = Label.new()
	timer_label.position = Vector2(590, 44)
	timer_label.add_theme_font_size_override("font_size", 22)
	timer_label.text = "05:00"
	canvas.add_child(timer_label)

	health_bar = ProgressBar.new()
	health_bar.min_value = 0
	health_bar.max_value = MAX_HP
	health_bar.value = player_hp
	health_bar.show_percentage = false
	health_bar.position = Vector2(490, 675)
	health_bar.size = Vector2(300, 24)
	var fill_style = StyleBoxFlat.new()
	fill_style.bg_color = Color(0.18, 0.85, 0.35)
	fill_style.corner_radius_top_left = 6
	fill_style.corner_radius_top_right = 6
	fill_style.corner_radius_bottom_left = 6
	fill_style.corner_radius_bottom_right = 6
	health_bar.add_theme_stylebox_override("fill", fill_style)
	canvas.add_child(health_bar)

	health_text = Label.new()
	health_text.position = Vector2(490, 674)
	health_text.size = Vector2(300, 24)
	health_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	health_text.text = "HP: 100 / 100"
	canvas.add_child(health_text)

	ammo_label = Label.new()
	ammo_label.position = Vector2(560, 638)
	ammo_label.add_theme_font_size_override("font_size", 24)
	ammo_label.text = "AMMO: 30 / 30"
	canvas.add_child(ammo_label)

	reload_btn = Button.new()
	reload_btn.text = "RELOAD"
	reload_btn.position = Vector2(1010, 540)
	reload_btn.size = Vector2(110, 50)
	reload_btn.focus_mode = Control.FOCUS_NONE
	reload_btn.pressed.connect(func(): if not is_editing_loadout and not is_dead: start_reload())
	canvas.add_child(reload_btn)

	save_loadout_btn = Button.new()
	save_loadout_btn.text = "SAVE LAYOUT"
	save_loadout_btn.visible = false
	save_loadout_btn.position = Vector2(540, 200)
	save_loadout_btn.size = Vector2(200, 50)
	save_loadout_btn.pressed.connect(finish_loadout_edit)
	canvas.add_child(save_loadout_btn)

	var set_btn = Button.new()
	set_btn.text = "SETTINGS"
	set_btn.position = Vector2(1130, 15)
	set_btn.size = Vector2(130, 42)
	set_btn.focus_mode = Control.FOCUS_NONE
	set_btn.pressed.connect(func():
		settings_panel.visible = not settings_panel.visible
		if not OS.has_feature("mobile"):
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if settings_panel.visible else Input.MOUSE_MODE_CAPTURED
	)
	canvas.add_child(set_btn)

	settings_panel = Panel.new()
	settings_panel.visible = false
	settings_panel.position = Vector2(440, 110)
	settings_panel.size = Vector2(400, 460)
	canvas.add_child(settings_panel)

	var gfx_names = ["LOW", "MEDIUM", "HIGH"]
	var gfx_btn = Button.new()
	gfx_btn.text = "GRAPHICS: " + gfx_names[GameState.graphics_quality]
	gfx_btn.position = Vector2(40, 25)
	gfx_btn.size = Vector2(320, 42)
	gfx_btn.pressed.connect(func():
		GameState.graphics_quality = (GameState.graphics_quality + 1) % 3
		gfx_btn.text = "GRAPHICS: " + gfx_names[GameState.graphics_quality]
		GameState.save_settings()
		var dl = get_node_or_null("../DirectionalLight3D")
		if dl: dl.shadow_enabled = GameState.graphics_quality >= 2
	)
	settings_panel.add_child(gfx_btn)

	var vol_lbl = Label.new()
	vol_lbl.position = Vector2(40, 82)
	vol_lbl.text = "INGAME SOUND: %d%%" % int(GameState.master_volume * 100)
	settings_panel.add_child(vol_lbl)

	var vol_slider = HSlider.new()
	vol_slider.min_value = 0.0
	vol_slider.max_value = 1.0
	vol_slider.step = 0.05
	vol_slider.value = GameState.master_volume
	vol_slider.position = Vector2(40, 112)
	vol_slider.size = Vector2(320, 24)
	vol_slider.value_changed.connect(func(v):
		apply_master_volume(v)
		GameState.save_settings()
		vol_lbl.text = "INGAME SOUND: %d%%" % int(v * 100)
	)
	settings_panel.add_child(vol_slider)

	var loadout_btn = Button.new()
	loadout_btn.text = "EDIT LOADOUT (MOVE BUTTONS)"
	loadout_btn.position = Vector2(40, 155)
	loadout_btn.size = Vector2(320, 44)
	loadout_btn.pressed.connect(func():
		settings_panel.visible = false
		is_editing_loadout = true
		save_loadout_btn.visible = true
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	)
	settings_panel.add_child(loadout_btn)

	var inv_btn = Button.new()
	inv_btn.text = "INVITE CODE: " + GameState.team_code
	inv_btn.position = Vector2(40, 215)
	inv_btn.size = Vector2(320, 42)
	inv_btn.pressed.connect(func(): inv_btn.text = "IP: " + GameState.get_local_ip())
	settings_panel.add_child(inv_btn)

	var leave_btn = Button.new()
	leave_btn.text = "LEAVE TO LOBBY"
	leave_btn.position = Vector2(40, 275)
	leave_btn.size = Vector2(320, 42)
	leave_btn.pressed.connect(func():
		stop_end_sounds()
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		get_tree().change_scene_to_file("res://lobby.tscn")
	)
	settings_panel.add_child(leave_btn)

	var close_btn = Button.new()
	close_btn.text = "RESUME"
	close_btn.position = Vector2(120, 355)
	close_btn.size = Vector2(160, 42)
	close_btn.pressed.connect(func():
		settings_panel.visible = false
		if not OS.has_feature("mobile"):
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	)
	settings_panel.add_child(close_btn)

	fade_overlay = ColorRect.new()
	fade_overlay.color = Color(0, 0, 0, 0)
	fade_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	fade_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(fade_overlay)

	winner_panel = Panel.new()
	winner_panel.visible = false
	winner_panel.position = Vector2(380, 150)
	winner_panel.size = Vector2(520, 360)
	canvas.add_child(winner_panel)

	winner_label = Label.new()
	winner_label.position = Vector2(20, 25)
	winner_label.size = Vector2(480, 45)
	winner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	winner_label.add_theme_font_size_override("font_size", 28)
	winner_panel.add_child(winner_label)

	leaderboard_label = Label.new()
	leaderboard_label.position = Vector2(40, 85)
	leaderboard_label.size = Vector2(440, 170)
	leaderboard_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	leaderboard_label.add_theme_font_size_override("font_size", 22)
	winner_panel.add_child(leaderboard_label)

	var back_lob = Button.new()
	back_lob.text = "BACK TO LOBBY"
	back_lob.position = Vector2(160, 280)
	back_lob.size = Vector2(200, 50)
	back_lob.pressed.connect(func():
		stop_end_sounds()
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		get_tree().change_scene_to_file("res://lobby.tscn")
	)
	winner_panel.add_child(back_lob)

func apply_saved_loadout():
	if fire_btn: fire_btn.position = GameState.hud_positions["FireBtn"]
	if jump_btn: jump_btn.position = GameState.hud_positions["JumpBtn"]
	if reload_btn: reload_btn.position = GameState.hud_positions["ReloadBtn"]
	if joystick: joystick.position = GameState.hud_positions["Joystick"]

func finish_loadout_edit():
	is_editing_loadout = false
	dragging_control = null
	save_loadout_btn.visible = false
	if fire_btn: GameState.hud_positions["FireBtn"] = fire_btn.position
	if jump_btn: GameState.hud_positions["JumpBtn"] = jump_btn.position
	if reload_btn: GameState.hud_positions["ReloadBtn"] = reload_btn.position
	if joystick: GameState.hud_positions["Joystick"] = joystick.position
	GameState.save_settings()
	if not OS.has_feature("mobile"):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func show_kill_feed(killer: String, victim: String):
	if kill_feed_label:
		kill_feed_label.text = killer + " eliminated " + victim
		get_tree().create_timer(3.0).timeout.connect(func():
			if kill_feed_label.text == killer + " eliminated " + victim:
				kill_feed_label.text = ""
		)

func set_player_invisible(state: bool):
	if fps_gun_holder:
		fps_gun_holder.visible = not state
	if player_body_model:
		player_body_model.visible = false
	var col = get_node_or_null("CollisionShape3D")
	if col:
		col.disabled = state
	if multiplayer.has_multiplayer_peer() and multiplayer.get_peers().size() > 0:
		rpc("sync_player_visibility", multiplayer.get_unique_id(), not state)

func start_self_respawn_sequence():
	is_dead = true
	is_firing_mobile = false
	respawn_timer = 3.0
	if sfx_walk and sfx_walk.playing:
		sfx_walk.stop()
	set_player_invisible(true)
	if respawn_countdown_label:
		respawn_countdown_label.visible = true
		respawn_countdown_label.text = "RESPAWN IN 3"

func finish_self_respawn():
	is_dead = false
	player_hp = MAX_HP
	update_health_ui()
	global_position = find_safe_player_spawn()
	velocity = Vector3.ZERO
	set_player_invisible(false)
	if respawn_countdown_label:
		respawn_countdown_label.visible = false

func find_safe_player_spawn() -> Vector3:
	var space_state = get_world_3d().direct_space_state
	var sphere = SphereShape3D.new()
	sphere.radius = 0.85
	for i in range(25):
		var tx = randf_range(-18, 18)
		var tz = randf_range(-20, 22)
		var rq = PhysicsRayQueryParameters3D.create(Vector3(tx, 12.0, tz), Vector3(tx, -2.0, tz))
		rq.exclude = [self]
		rq.collide_with_areas = false
		rq.collide_with_bodies = true
		var hit = space_state.intersect_ray(rq)
		if hit and hit.position.y < 3.5:
			var pos = hit.position + Vector3(0, 1.2, 0)
			var sq = PhysicsShapeQueryParameters3D.new()
			sq.shape = sphere
			sq.transform = Transform3D(Basis.IDENTITY, pos)
			sq.exclude = [self]
			sq.collide_with_areas = false
			sq.collide_with_bodies = true
			if space_state.intersect_shape(sq, 1).is_empty():
				return pos
	return Vector3(0, 3.0, 20)

func update_health_ui():
	health_bar.value = player_hp
	health_text.text = "HP: %d / %d" % [player_hp, MAX_HP]

func apply_player_damage(amount: int, attacker_pos: Vector3 = Vector3.ZERO):
	if match_ended or is_dead: return

	if sfx_hurt and sfx_hurt.stream:
		sfx_hurt.play()

	if attacker_pos != Vector3.ZERO:
		var to_attacker = (attacker_pos - global_position).normalized()
		var forward = -global_transform.basis.z
		if forward.dot(to_attacker) < -0.2:
			back_dmg_indicator.color.a = 0.7

	player_hp -= amount
	if player_hp <= 0:
		player_hp = 0
		update_health_ui()
		GameState.enemy_kills += 1
		if sfx_killed and sfx_killed.stream:
			sfx_killed.play()
		show_kill_feed("Opponent", GameState.player_name)
		update_score_and_check_end()
		if not match_ended:
			start_self_respawn_sequence()
	else:
		update_health_ui()

func _input(event):
	if is_editing_loadout:
		if event is InputEventMouseButton or event is InputEventScreenTouch:
			if event.pressed:
				var p = event.position
				for ctrl in [fire_btn, jump_btn, reload_btn, joystick]:
					if ctrl and Rect2(ctrl.global_position, ctrl.size).has_point(p):
						dragging_control = ctrl
						break
			else:
				dragging_control = null
		elif (event is InputEventMouseMotion or event is InputEventScreenDrag) and dragging_control:
			dragging_control.position += event.relative
		return

	if settings_panel and settings_panel.visible: return
	if match_ended: return

	if not is_dead and event is InputEventKey and event.pressed and event.keycode == KEY_R:
		start_reload()

	if not OS.has_feature("mobile"):
		if event is InputEventMouseButton and event.pressed:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			rotate_y(-event.relative.x * MOUSE_SENSITIVITY)
			camera.rotate_x(-event.relative.y * MOUSE_SENSITIVITY)
			camera.rotation.x = clamp(camera.rotation.x, deg_to_rad(-80), deg_to_rad(80))
		if event.is_action_pressed("ui_cancel"):
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	if event is InputEventScreenTouch:
		if event.pressed:
			if event.position.x < get_viewport().get_visible_rect().size.x * 0.45 and move_touch_id == -1:
				move_touch_id = event.index
			elif event.position.x >= get_viewport().get_visible_rect().size.x * 0.45 and aim_touch_id == -1:
				aim_touch_id = event.index
		else:
			if event.index == move_touch_id:
				move_touch_id = -1
				move_input = Vector2.ZERO
			if event.index == aim_touch_id:
				aim_touch_id = -1

	if event is InputEventScreenDrag:
		if event.index == aim_touch_id:
			rotate_y(-event.relative.x * TOUCH_SENSITIVITY)
			camera.rotate_x(-event.relative.y * TOUCH_SENSITIVITY)
			camera.rotation.x = clamp(camera.rotation.x, deg_to_rad(-80), deg_to_rad(80))
		elif event.index == move_touch_id and joystick:
			var center = joystick.global_position + (joystick.size / 2.0)
			move_input = ((event.position - center) / (joystick.size.x / 2.0)).limit_length(1.0)

func start_reload():
	if is_reloading or ammo == MAX_AMMO or match_ended or is_dead: return
	is_reloading = true
	reload_timer = RELOAD_TIME
	ammo_label.text = "RELOADING..."

func update_reload_animation(delta):
	if not is_reloading:
		fps_gun_holder.position = fps_gun_holder.position.lerp(gun_default_pos, 12.0 * delta)
		fps_gun_holder.rotation = fps_gun_holder.rotation.lerp(gun_default_rot, 12.0 * delta)
		return
	reload_timer -= delta
	var progress = 1.0 - clamp(reload_timer / RELOAD_TIME, 0.0, 1.0)
	var dip = sin(progress * PI) * 0.28
	var tilt = sin(progress * PI) * 0.55
	fps_gun_holder.position = gun_default_pos + Vector3(0.0, -dip, 0.08 * sin(progress * PI))
	fps_gun_holder.rotation = gun_default_rot + Vector3(tilt, 0.0, 0.25 * sin(progress * PI))
	if reload_timer <= 0.0:
		is_reloading = false
		ammo = MAX_AMMO
		ammo_label.text = "AMMO: %d / %d" % [ammo, MAX_AMMO]

func _physics_process(delta):
	if heart_pickup:
		heart_time += delta
		heart_pickup.rotate_y(2.4 * delta)
		heart_pickup.global_position.y = heart_base_y + sin(heart_time * 3.0) * 0.25

	if back_dmg_indicator and back_dmg_indicator.color.a > 0.0:
		back_dmg_indicator.color.a = max(0.0, back_dmg_indicator.color.a - 1.5 * delta)

	if is_dead:
		respawn_timer -= delta
		if respawn_countdown_label:
			respawn_countdown_label.visible = true
			respawn_countdown_label.text = "RESPAWN IN %d" % max(1, int(ceil(respawn_timer)))
		if respawn_timer <= 0.0 and not match_ended:
			finish_self_respawn()

	if is_editing_loadout or (settings_panel and settings_panel.visible) or match_ended:
		if sfx_walk and sfx_walk.playing: sfx_walk.stop()
		return

	match_time_left -= delta
	if match_time_left <= 0:
		match_time_left = 0
		end_match_by_time()
	timer_label.text = "%02d:%02d" % [int(match_time_left) / 60, int(match_time_left) % 60]

	if is_dead:
		if sfx_walk and sfx_walk.playing: sfx_walk.stop()
		return

	if not is_on_floor(): velocity.y -= gravity * delta
	if Input.is_action_just_pressed("ui_accept"): do_jump()

	var input_dir = move_input
	if Input.is_key_pressed(KEY_W): input_dir.y -= 1
	if Input.is_key_pressed(KEY_S): input_dir.y += 1
	if Input.is_key_pressed(KEY_A): input_dir.x -= 1
	if Input.is_key_pressed(KEY_D): input_dir.x += 1
	if input_dir.length() > 1.0: input_dir = input_dir.normalized()

	var direction = (transform.basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()
	if direction:
		velocity.x = direction.x * SPEED
		velocity.z = direction.z * SPEED
	else:
		velocity.x = move_toward(velocity.x, 0, SPEED)
		velocity.z = move_toward(velocity.z, 0, SPEED)

	move_and_slide()

	var is_moving = Vector2(velocity.x, velocity.z).length() > 0.2 and is_on_floor()
	if sfx_walk and sfx_walk.stream:
		if is_moving:
			if not sfx_walk.playing: sfx_walk.play()
		else:
			if sfx_walk.playing: sfx_walk.stop()

	fire_cooldown -= delta
	var want_to_shoot = is_firing_mobile or (not OS.has_feature("mobile") and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT))
	if want_to_shoot and fire_cooldown <= 0.0 and not is_reloading:
		if ammo > 0:
			shoot()
			fire_cooldown = 0.14
		else:
			start_reload()

	update_reload_animation(delta)

	if multiplayer.has_multiplayer_peer() and multiplayer.get_peers().size() > 0:
		net_sync_timer -= delta
		if net_sync_timer <= 0.0:
			net_sync_timer = 0.05
			rpc("sync_player_transform", multiplayer.get_unique_id(), global_position, rotation.y, is_moving)

func shoot():
	ammo -= 1
	ammo_label.text = "AMMO: %d / %d" % [ammo, MAX_AMMO]
	if sfx_fire and sfx_fire.stream: sfx_fire.play()
	fps_gun_holder.position.z += 0.08
	fps_gun_holder.rotation.x -= 0.06

	var start_pos = fps_gun_holder.global_position
	aim_ray.force_raycast_update()
	var end_pos = aim_ray.global_transform * aim_ray.target_position

	if aim_ray.is_colliding():
		end_pos = aim_ray.get_collision_point()
		var hit_obj = aim_ray.get_collider()
		if hit_obj and hit_obj.name == "HeadHitbox":
			var bot = hit_obj.get_meta("bot_ref")
			if bot and bot.take_damage(100): register_kill()
		elif hit_obj and hit_obj.name == "BodyHitbox":
			var bot = hit_obj.get_meta("bot_ref")
			if bot and bot.take_damage(50): register_kill()
		elif hit_obj and hit_obj.name == "EnemyBot":
			if hit_obj.has_method("take_damage") and hit_obj.take_damage(50): register_kill()
		elif hit_obj and hit_obj.name == "RemoteHeadHitbox":
			var target_id = hit_obj.get_meta("peer_id")
			rpc_id(target_id, "receive_remote_damage", 100, global_position, multiplayer.get_unique_id())
		elif hit_obj and hit_obj.name == "RemoteBodyHitbox":
			var target_id = hit_obj.get_meta("peer_id")
			rpc_id(target_id, "receive_remote_damage", 50, global_position, multiplayer.get_unique_id())

	spawn_bullet_tracer(start_pos, end_pos)
	if multiplayer.has_multiplayer_peer() and multiplayer.get_peers().size() > 0:
		rpc("sync_bullet_tracer", start_pos, end_pos)

func spawn_bullet_tracer(from_pos: Vector3, to_pos: Vector3):
	var dist = from_pos.distance_to(to_pos)
	var tracer = CSGBox3D.new()
	tracer.size = Vector3(0.05, 0.05, dist)
	var mat = StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.85, 0.2)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.75, 0.1)
	mat.emission_energy_multiplier = 3.0
	tracer.material = mat
	get_parent().add_child(tracer)
	tracer.global_position = (from_pos + to_pos) / 2.0
	tracer.look_at(to_pos, Vector3.UP)
	get_tree().create_timer(0.07).timeout.connect(tracer.queue_free)

func register_kill():
	GameState.my_kills += 1
	player_hp = MAX_HP
	update_health_ui()
	if sfx_yee and sfx_yee.stream:
		sfx_yee.play()
	show_kill_feed(GameState.player_name, "EnemyBot")
	update_score_and_check_end()

# --- MULTIPLAYER RPCs ---
@rpc("any_peer", "unreliable")
func sync_player_transform(id: int, pos: Vector3, rot_y: float, moving: bool):
	if remote_players.has(id):
		remote_players[id].update_transform(pos, rot_y, moving)

@rpc("any_peer", "reliable")
func sync_player_visibility(id: int, is_vis: bool):
	if remote_players.has(id):
		remote_players[id].visible = is_vis

@rpc("any_peer", "unreliable")
func sync_bullet_tracer(from_pos: Vector3, to_pos: Vector3):
	spawn_bullet_tracer(from_pos, to_pos)

@rpc("any_peer", "reliable")
func receive_remote_damage(amount: int, attacker_pos: Vector3, attacker_id: int):
	if match_ended or is_dead:
		return
	var was_alive = not is_dead
	apply_player_damage(amount, attacker_pos)
	if was_alive and is_dead:
		rpc_id(attacker_id, "confirm_remote_kill", GameState.player_name)

@rpc("any_peer", "reliable")
func confirm_remote_kill(victim_name: String):
	GameState.my_kills += 1
	player_hp = MAX_HP
	update_health_ui()
	if sfx_yee and sfx_yee.stream:
		sfx_yee.play()
	show_kill_feed(GameState.player_name, victim_name)
	update_score_and_check_end()

func show_leaderboard():
	var board = [
		{"name": GameState.player_name, "kills": GameState.my_kills},
		{"name": "Opponent", "kills": GameState.enemy_kills}
	]
	board.sort_custom(func(a, b): return a["kills"] > b["kills"])
	var txt = "LEADERBOARD\n--------------------\n"
	for i in range(board.size()):
		txt += "%d. %s  —  %d Kills\n" % [i + 1, board[i]["name"], board[i]["kills"]]
	leaderboard_label.text = txt

func trigger_end_fade_and_show(result_text: String, result_sound: AudioStreamPlayer):
	if match_ended: return
	match_ended = true
	is_dead = false
	if respawn_countdown_label: respawn_countdown_label.visible = false
	if sfx_walk and sfx_walk.playing: sfx_walk.stop()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	var tw = create_tween()
	tw.tween_property(fade_overlay, "color:a", 1.0, 0.5)
	tw.tween_property(fade_overlay, "color:a", 0.0, 0.5)
	tw.finished.connect(func():
		winner_label.text = result_text
		show_leaderboard()
		winner_panel.visible = true
		if result_sound and result_sound.stream:
			result_sound.play()
	)

func end_match_by_time():
	if GameState.my_kills > GameState.enemy_kills:
		trigger_end_fade_and_show("TIME UP! WINNER: " + GameState.player_name + "!", sfx_win)
	elif GameState.enemy_kills > GameState.my_kills:
		trigger_end_fade_and_show("TIME UP! YOU LOST!", sfx_lose)
	else:
		trigger_end_fade_and_show("TIME UP! MATCH DRAW!", null)

func update_score_and_check_end():
	score_label.text = "YOU: %d / %d  |  ENEMY: %d / %d" % [GameState.my_kills, GameState.kills_to_win, GameState.enemy_kills, GameState.kills_to_win]
	if GameState.my_kills >= GameState.kills_to_win:
		trigger_end_fade_and_show("WINNER: " + GameState.player_name + "!", sfx_win)
	elif GameState.enemy_kills >= GameState.kills_to_win:
		trigger_end_fade_and_show("YOU LOST!", sfx_lose)
