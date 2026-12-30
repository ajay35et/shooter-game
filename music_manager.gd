extends Node

const MUSIC_DIRS := [
	"res://assets/music/",
	"res://assets/sounds/",
	"res://assets/",
]

const MAP_MUSIC := {
	"Lobby": "lobby.mp3",
	"Warehouse": "container.mp3",
	"Container": "container.mp3",
	"Jungle": "jungle.mp3",
	"Ruin": "ruin.mp3",
	"Iceburz": "iceburz.mp3",
}

const FADE_TIME := 0.8
var music_volume: float = 0.40 # Default 40%

var _player_a: AudioStreamPlayer
var _player_b: AudioStreamPlayer
var _active: AudioStreamPlayer
var _inactive: AudioStreamPlayer
var _current_track: String = ""
var _fade_tween: Tween
var _loop_fading: bool = false

func _ready():
	_player_a = AudioStreamPlayer.new()
	_player_b = AudioStreamPlayer.new()
	add_child(_player_a)
	add_child(_player_b)
	_active = _player_a
	_inactive = _player_b

	_player_a.volume_db = -80.0
	_player_b.volume_db = -80.0

	if "music_volume" in GameState:
		music_volume = clamp(float(GameState.music_volume), 0.0, 1.0)
	else:
		music_volume = 0.40

func _process(_delta: float):
	if _active and _active.playing and _active.stream != null and not _loop_fading:
		var len_sec: float = _active.stream.get_length()
		if len_sec > FADE_TIME * 2.5 and _active.get_playback_position() >= len_sec - FADE_TIME:
			_loop_fading = true
			_fade_restart_current()

func _target_db() -> float:
	if music_volume <= 0.001:
		return -80.0
	return linear_to_db(music_volume)

func set_music_volume(val: float):
	music_volume = clamp(val, 0.0, 1.0)
	if "music_volume" in GameState:
		GameState.music_volume = music_volume
		if GameState.has_method("save_settings"):
			GameState.save_settings()
	if _active and _active.playing and not _loop_fading:
		_active.volume_db = _target_db()

func _find_music_stream(filename: String) -> AudioStream:
	for dir in MUSIC_DIRS:
		var path: String = dir + filename
		if ResourceLoader.exists(path):
			var stream = load(path)
			if stream is AudioStream:
				return stream
	return null

func play_for_map(map_name: String):
	var fname: String = MAP_MUSIC.get(map_name, "container.mp3")
	if fname == _current_track and _active and _active.playing:
		# Ensure the other channel is completely stopped
		if _inactive and _inactive.playing:
			_inactive.stop()
		_active.volume_db = _target_db()
		return

	var stream := _find_music_stream(fname)
	if stream == null:
		stop_music()
		return

	_current_track = fname
	_crossfade_to(stream)

func _crossfade_to(stream: AudioStream):
	if _fade_tween and _fade_tween.is_valid():
		_fade_tween.kill()
	_loop_fading = false

	var old_player := _active
	var new_player := _inactive
	_active = new_player
	_inactive = old_player

	# Make sure the non-active player isn't double-playing anything stale
	if _inactive.playing and _inactive == old_player:
		pass
	elif _inactive.playing:
		_inactive.stop()

	new_player.stop()
	new_player.stream = stream
	new_player.volume_db = -80.0
	new_player.play()

	_fade_tween = create_tween().set_parallel(true)
	_fade_tween.tween_property(new_player, "volume_db", _target_db(), FADE_TIME)
	if old_player.playing:
		_fade_tween.tween_property(old_player, "volume_db", -80.0, FADE_TIME)
		_fade_tween.chain().tween_callback(func():
			if old_player != _active:
				old_player.stop()
		)

func _fade_restart_current():
	if _fade_tween and _fade_tween.is_valid():
		_fade_tween.kill()
	_fade_tween = create_tween()
	_fade_tween.tween_property(_active, "volume_db", -80.0, FADE_TIME)
	_fade_tween.tween_callback(func():
		if _active.stream != null:
			_active.play(0.0)
	)
	_fade_tween.tween_property(_active, "volume_db", _target_db(), FADE_TIME)
	_fade_tween.tween_callback(func(): _loop_fading = false)

func stop_music():
	if _fade_tween and _fade_tween.is_valid():
		_fade_tween.kill()
	_loop_fading = false
	_current_track = ""
	if _player_a:
		_player_a.stop()
		_player_a.volume_db = -80.0
	if _player_b:
		_player_b.stop()
		_player_b.volume_db = -80.0
