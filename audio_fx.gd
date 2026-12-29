extends Node

var shoot_player: AudioStreamPlayer
var music_player: AudioStreamPlayer

func _ready():
	shoot_player = AudioStreamPlayer.new()
	add_child(shoot_player)
	shoot_player.stream = make_gunshot_wav()

	music_player = AudioStreamPlayer.new()
	add_child(music_player)
	music_player.stream = make_intense_beat_wav()
	music_player.volume_db = -14.0
	if GameState.music_enabled:
		music_player.play()

func apply_volume():
	var db = linear_to_db(max(GameState.master_volume, 0.001))
	AudioServer.set_bus_volume_db(0, db)
	if GameState.music_enabled and not music_player.playing:
		music_player.play()
	elif not GameState.music_enabled and music_player.playing:
		music_player.stop()

func play_gunshot():
	shoot_player.pitch_scale = randf_range(0.92, 1.08)
	shoot_player.play()

func make_gunshot_wav() -> AudioStreamWAV:
	var rate = 22050
	var dur = 0.14
	var samples = int(rate * dur)
	var data = PackedByteArray()
	data.resize(samples)
	for i in range(samples):
		var t = float(i) / rate
		var env = exp(-t * 32.0)
		var punch = sin(TAU * (160.0 - t * 600.0) * t) * 0.6
		var noise = (randf() * 2.0 - 1.0) * 0.8
		var val = clamp((punch + noise) * env, -1.0, 1.0)
		data[i] = int((val * 0.5 + 0.5) * 255.0)
	var wav = AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_8_BITS
	wav.mix_rate = rate
	wav.data = data
	return wav

func make_intense_beat_wav() -> AudioStreamWAV:
	var rate = 11025
	var dur = 2.0
	var samples = int(rate * dur)
	var data = PackedByteArray()
	data.resize(samples)
	for i in range(samples):
		var t = float(i) / rate
		var beat = fmod(t, 0.25)
		var kick = sin(TAU * (110.0 - beat * 280.0) * beat) * exp(-beat * 18.0) * 0.5
		var bass_freq = 55.0 if fmod(t, 1.0) < 0.5 else 65.4
		var bass = sin(TAU * bass_freq * t) * 0.25
		var hat = ((randf() * 2.0 - 1.0) * exp(-fmod(t + 0.125, 0.25) * 45.0)) * 0.2
		var val = clamp(kick + bass + hat, -1.0, 1.0)
		data[i] = int((val * 0.5 + 0.5) * 255.0)
	var wav = AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_8_BITS
	wav.mix_rate = rate
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_end = samples
	wav.data = data
	return wav
