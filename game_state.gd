extends Node

const SAVE_PATH = "user://tdm_save.cfg"
const PORT = 7777
const DISCOVERY_PORT = 7778

const SERVER_HOST = "duck-game-server.onrender.com"
const SERVER_HTTP_URL = "https://" + SERVER_HOST + "/health"
const SERVER_WS_URL = "wss://" + SERVER_HOST

signal status_changed(msg: String)
signal players_updated()

var player_name: String = "Player"
var selected_map: String = "Iceburz"
var team_code: String = "152021A"
var previous_team_code: String = ""
var my_kills: int = 0
var enemy_kills: int = 0
var kills_to_win: int = 10
var match_time_limit: float = 300.0
var graphics_quality: int = 0
var master_volume: float = 0.8

var hud_positions = {
	"FireBtn": Vector2(1130, 550),
	"JumpBtn": Vector2(1020, 610),
	"ReloadBtn": Vector2(1010, 540),
	"Joystick": Vector2(40, 530)
}

var peer: ENetMultiplayerPeer
var is_lan_host: bool = false
var connected_players: Dictionary = {} # peer_id -> name

# Online Server & WebSocket Relay
var is_server_ready: bool = false
var _wake_http: HTTPRequest
var ws: WebSocketPeer
var ws_connected: bool = false
var my_online_id: int = 0

# UDP Auto-Discovery (Same Wi-Fi LAN fallback)
var udp_server: PacketPeerUDP
var udp_client: PacketPeerUDP
var is_broadcasting: bool = false
var is_searching: bool = false
var search_code: String = ""
var search_timer: float = 0.0
var retry_timer: float = 0.0

func _ready():
	randomize()
	team_code = generate_room_code()
	load_settings()
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)

func generate_room_code() -> String:
	var nums = str(randi_range(100000, 999999))
	var letters = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
	var letter = letters[randi() % letters.length()]
	return nums + letter

# -------- Render Server Wake-Up Check --------
func check_and_wake_server():
	if _wake_http != null:
		return
	is_server_ready = false
	status_changed.emit("Online server waking up...")

	_wake_http = HTTPRequest.new()
	_wake_http.timeout = 60.0
	add_child(_wake_http)
	_wake_http.request_completed.connect(_on_wake_completed)

	var err = _wake_http.request(SERVER_HTTP_URL)
	if err != OK:
		status_changed.emit("Server offline! Retrying...")
		_retry_wake_later()

func _on_wake_completed(_result: int, response_code: int, _headers: PackedStringArray, _body: PackedByteArray):
	if _wake_http:
		_wake_http.queue_free()
		_wake_http = null

	if response_code == 200:
		is_server_ready = true
		status_changed.emit("Server Ready! Click TEAMCODE")
		connect_ws()
	else:
		status_changed.emit("Online server waking up...")
		_retry_wake_later()

func _retry_wake_later():
	await get_tree().create_timer(3.0).timeout
	if not is_server_ready:
		check_and_wake_server()

func connect_ws():
	if ws != null:
		return
	ws = WebSocketPeer.new()
	var err = ws.connect_to_url(SERVER_WS_URL)
	if err != OK:
		ws = null
		ws_connected = false

func _send_ws(obj: Dictionary):
	if ws and ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		ws.send_text(JSON.stringify(obj))

func _process(delta):
	if ws:
		ws.poll()
		var state = ws.get_ready_state()
		if state == WebSocketPeer.STATE_OPEN:
			if not ws_connected:
				ws_connected = true
			while ws.get_available_packet_count() > 0:
				var txt = ws.get_packet().get_string_from_utf8()
				var parsed = JSON.parse_string(txt)
				if typeof(parsed) == TYPE_DICTIONARY:
					_handle_ws_message(parsed)
		elif state == WebSocketPeer.STATE_CLOSED:
			ws_connected = false
			ws = null

	if is_broadcasting and udp_server:
		while udp_server.get_available_packet_count() > 0:
			var pkt = udp_server.get_packet().get_string_from_utf8()
			var sender_ip = udp_server.get_packet_ip()
			var sender_port = udp_server.get_packet_port()
			if pkt == "FIND_TDM:" + team_code:
				udp_server.set_dest_address(sender_ip, sender_port)
				udp_server.put_packet(("FOUND_TDM:" + team_code).to_utf8_buffer())

	if is_searching and udp_client:
		search_timer += delta
		retry_timer += delta
		while udp_client.get_available_packet_count() > 0:
			var reply = udp_client.get_packet().get_string_from_utf8()
			var host_ip = udp_client.get_packet_ip()
			if reply == "FOUND_TDM:" + search_code:
				stop_discovery()
				status_changed.emit("ROOM FOUND! Connecting...")
				connect_to_host_ip(host_ip)
				return
		if retry_timer >= 0.4:
			retry_timer = 0.0
			send_discovery_packet(udp_client, "FIND_TDM:" + search_code)
		if search_timer >= 5.0:
			stop_discovery()
			status_changed.emit("CODE NOT FOUND! Check Same Wi-Fi / Server")

func _handle_ws_message(msg: Dictionary):
	match msg.get("type", ""):
		"hosted":
			is_lan_host = true
			my_online_id = 1
			connected_players.clear()
			connected_players[1] = player_name
			players_updated.emit()
			if msg.get("isPublic", false):
				status_changed.emit("ONLINE LOBBY (Waiting for players...)")
		"joined":
			is_lan_host = false
			my_online_id = int(msg.get("peerId", 0))
			if msg.get("isPublic", false):
				status_changed.emit("JOINED ONLINE LOBBY! Waiting for Leader...")
			else:
				status_changed.emit("JOINED! Waiting for Leader...")
			_send_ws({
				"type": "relay",
				"to": 1,
				"data": {"kind": "name", "id": my_online_id, "name": player_name}
			})
		"peer_joined":
			var pid = int(msg.get("peerId", 0))
			var pname = String(msg.get("name", "Player"))
			connected_players[pid] = pname
			players_updated.emit()
			_send_ws({
				"type": "relay",
				"to": pid,
				"data": {"kind": "name", "id": 1, "name": player_name}
			})
			_send_ws({
				"type": "relay",
				"to": pid,
				"data": {"kind": "map", "map": selected_map}
			})
		"peer_left":
			connected_players.erase(int(msg.get("peerId", 0)))
			players_updated.emit()
			status_changed.emit("A player left the lobby.")
		"kicked":
			connected_players.clear()
			players_updated.emit()
			status_changed.emit("You were kicked by the Leader!")
		"host_left":
			connected_players.clear()
			players_updated.emit()
			status_changed.emit("Leader closed the lobby.")
		"error":
			status_changed.emit(String(msg.get("message", "Error")))
		"relay":
			var data = msg.get("data", {})
			if typeof(data) != TYPE_DICTIONARY:
				return
			match data.get("kind", ""):
				"name":
					connected_players[int(data.get("id", 0))] = String(data.get("name", "Player"))
					players_updated.emit()
				"map":
					selected_map = String(data.get("map", selected_map))
				"start":
					selected_map = String(data.get("map", selected_map))
					my_kills = 0
					enemy_kills = 0
					update_match_rules()
					get_tree().change_scene_to_file("res://main.tscn")

func stop_discovery():
	is_broadcasting = false
	is_searching = false
	if udp_server:
		udp_server.close()
		udp_server = null
	if udp_client:
		udp_client.close()
		udp_client = null

func get_subnet_broadcast() -> String:
	var ip = get_local_ip()
	var parts = ip.split(".")
	if parts.size() == 4:
		return "%s.%s.%s.255" % [parts[0], parts[1], parts[2]]
	return "255.255.255.255"

func send_discovery_packet(sock: PacketPeerUDP, msg: String):
	var data = msg.to_utf8_buffer()
	var subnet_bc = get_subnet_broadcast()
	for target in [subnet_bc, "255.255.255.255", "127.0.0.1"]:
		sock.set_dest_address(target, DISCOVERY_PORT)
		sock.put_packet(data)

func save_settings():
	var cfg = ConfigFile.new()
	cfg.set_value("profile", "name", player_name)
	cfg.set_value("audio", "volume", master_volume)
	cfg.set_value("gfx", "quality", graphics_quality)
	for key in hud_positions.keys():
		cfg.set_value("hud", key, hud_positions[key])
	cfg.save(SAVE_PATH)

func load_settings():
	var cfg = ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK:
		return
	player_name = cfg.get_value("profile", "name", "Player")
	master_volume = cfg.get_value("audio", "volume", 0.8)
	graphics_quality = cfg.get_value("gfx", "quality", 0)
	for key in hud_positions.keys():
		hud_positions[key] = cfg.get_value("hud", key, hud_positions[key])

func get_local_ip() -> String:
	for addr in IP.get_local_addresses():
		if addr.begins_with("192.168.") or addr.begins_with("10.") or addr.begins_with("172."):
			return addr
	return "127.0.0.1"

func host_game() -> String:
	previous_team_code = team_code
	team_code = generate_room_code()

	if ws and ws_connected:
		_send_ws({"type": "host", "code": team_code})
		return "TEAMCODE: " + team_code

	if is_lan_host and peer != null and multiplayer.has_multiplayer_peer():
		if not is_broadcasting:
			udp_server = PacketPeerUDP.new()
			udp_server.set_broadcast_enabled(true)
			if udp_server.bind(DISCOVERY_PORT, "0.0.0.0") == OK:
				is_broadcasting = true
		players_updated.emit()
		return "TEAMCODE: " + team_code

	stop_discovery()
	peer = ENetMultiplayerPeer.new()
	var err = peer.create_server(PORT, 4)
	if err == OK:
		multiplayer.multiplayer_peer = peer
		is_lan_host = true
		connected_players.clear()
		connected_players[1] = player_name
		udp_server = PacketPeerUDP.new()
		udp_server.set_broadcast_enabled(true)
		if udp_server.bind(DISCOVERY_PORT, "0.0.0.0") == OK:
			is_broadcasting = true
		players_updated.emit()
		return "TEAMCODE: " + team_code
	return "Host failed: " + str(err)

func restore_previous_team_code() -> String:
	if is_lan_host and previous_team_code != "":
		var temp = team_code
		team_code = previous_team_code
		previous_team_code = temp
		if ws and ws_connected:
			_send_ws({"type": "host", "code": team_code})
		return "TEAMCODE: " + team_code
	return ""

func join_game_by_code(code: String) -> String:
	var clean_code = code.strip_edges().to_upper()

	# Bina code ke JOIN -> Online public lobby mein jao
	if clean_code == "":
		if ws and ws_connected:
			_send_ws({"type": "quick_join", "name": player_name})
			return "Joining ONLINE lobby..."
		return "Online server waking up... please wait"

	# Dot wala IP hai to direct LAN connect
	if "." in clean_code:
		connect_to_host_ip(clean_code)
		return "Connecting to " + clean_code + "..."

	# Code daala hai + online ready -> Internet room join
	if ws and ws_connected:
		_send_ws({"type": "join", "code": clean_code, "name": player_name})
		return "Joining online: " + clean_code + "..."

	# Warna LAN UDP broadcast
	stop_discovery()
	search_code = clean_code
	search_timer = 0.0
	retry_timer = 0.0
	is_searching = true
	udp_client = PacketPeerUDP.new()
	udp_client.set_broadcast_enabled(true)
	udp_client.bind(0, "0.0.0.0")
	send_discovery_packet(udp_client, "FIND_TDM:" + search_code)
	return "Searching TEAMCODE: " + search_code + "..."

func connect_to_host_ip(ip: String):
	peer = ENetMultiplayerPeer.new()
	var err = peer.create_client(ip, PORT)
	if err == OK:
		multiplayer.multiplayer_peer = peer
		is_lan_host = false
	else:
		status_changed.emit("Join failed: " + str(err))

func kick_player(target_id: int):
	if target_id == 1:
		return
	if ws and ws_connected and is_lan_host:
		_send_ws({"type": "kick", "targetId": target_id})
		connected_players.erase(target_id)
		players_updated.emit()
		return
	if not multiplayer.has_multiplayer_peer() or not multiplayer.is_server():
		return
	rpc_id(target_id, "on_kicked_from_lobby")
	await get_tree().create_timer(0.1).timeout
	if peer:
		peer.disconnect_peer(target_id)
	connected_players.erase(target_id)
	players_updated.emit()
	status_changed.emit("Player kicked from lobby.")

@rpc("authority", "reliable")
func on_kicked_from_lobby():
	multiplayer.multiplayer_peer = null
	is_lan_host = false
	connected_players.clear()
	players_updated.emit()
	status_changed.emit("You were kicked by the Leader!")

func _on_peer_connected(id: int):
	if multiplayer.is_server():
		rpc_id(id, "sync_lobby_map", selected_map)
	rpc_id(id, "register_player_name", multiplayer.get_unique_id(), player_name)
	status_changed.emit("TEAMCODE: " + team_code)

func _on_peer_disconnected(id: int):
	connected_players.erase(id)
	players_updated.emit()
	status_changed.emit("A player left the lobby.")

func _on_connected_to_server():
	rpc("register_player_name", multiplayer.get_unique_id(), player_name)
	status_changed.emit("JOINED! Waiting for Leader...")

func _on_connection_failed():
	multiplayer.multiplayer_peer = null
	is_lan_host = false
	status_changed.emit("CONNECTION FAILED! Check Same Wi-Fi")

@rpc("any_peer", "reliable")
func register_player_name(id: int, p_name: String):
	connected_players[id] = p_name
	players_updated.emit()

@rpc("authority", "reliable")
func sync_lobby_map(map_name: String):
	selected_map = map_name

func start_lan_match():
	stop_discovery()
	my_kills = 0
	enemy_kills = 0
	update_match_rules()
	if ws and ws_connected and is_lan_host:
		_send_ws({
			"type": "relay",
			"to": 0,
			"data": {"kind": "start", "map": selected_map}
		})
		get_tree().change_scene_to_file("res://main.tscn")
		return
	if multiplayer.has_multiplayer_peer() and multiplayer.get_peers().size() > 0:
		if multiplayer.is_server():
			rpc("enter_match_scene", selected_map)
			enter_match_scene(selected_map)
	else:
		get_tree().change_scene_to_file("res://main.tscn")

@rpc("authority", "reliable")
func enter_match_scene(map_name: String):
	stop_discovery()
	selected_map = map_name
	my_kills = 0
	enemy_kills = 0
	update_match_rules()
	get_tree().change_scene_to_file("res://main.tscn")

func update_match_rules():
	var opponent_count = max(connected_players.size() - 1, 1)
	kills_to_win = opponent_count * 10
	match_time_limit = opponent_count * 300.0
