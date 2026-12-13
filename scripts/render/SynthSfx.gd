class_name SynthSfx
extends Node
## Multi-Timbral Procedural Arcade & Weapon Synthesizer (`AudioStreamGenerator` v6):
## - 6 Synthesis Engines: Sine (sub-bass), Triangle, Sawtooth (plasma/brass), Square (lightning/retro),
##   Sample-and-Hold Filtered Noise (blade air-whoosh / gunshot crunch / explosion debris),
##   and 2-Operator FM Metallic Synthesis (katana shing, bronze shield clang, anvil ring, coin chime).
## - Delayed Multi-Note Scheduling (`delay`), Stereo Panning (`pan`), Pitch Humanization (`±7%`),
##   and **Weapon Level Scaling (`tier 1..6`)**: higher-level weapons automatically gain harmonic layers,
##   heavier sub-bass punch at Lv.5, and stereo hyper-overtones when Evolved (Lv.6)!

var muted: bool = false:
	set(value):
		muted = value
		if value:
			_active_tones.clear()
		if _player != null:
			_player.volume_db = -80.0 if value else -6.5
var _player: AudioStreamPlayer
var _playback: AudioStreamGeneratorPlayback
var _sample_rate: float = 32000.0
var _active_tones: Array[Dictionary] = []
var _cooldown_ms: Dictionary = {}
var _exp_combo: int = 0
var _last_exp_ms: int = 0
var _jinx_toggle: bool = false
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

# Original candy-arcade motif. Set by presentation only; it cannot change lockstep input.
const _ROOT_NOTES: Array[int] = [48, 53, 45, 55]
const _HOOK: Array[int] = [72, -1, 76, 79, -1, 76, -1, 74, 72, -1, 74, 76, 79, -1, 76, -1]
var _music_state: String = "lobby"
var _music_step: int = 0
var _music_samples_to_next: int = 0


func set_music_state(state: String) -> void:
	if state == _music_state:
		return
	_music_state = state
	_music_step = 0
	_music_samples_to_next = 0


func _note_hz(note: int) -> float:
	return 440.0 * pow(2.0, float(note - 69) / 12.0)


func _sequence_music() -> void:
	var boss: bool = _music_state == "boss"
	var battle: bool = _music_state == "battle"
	var bpm: float = 152.0 if boss else (126.0 if battle else 96.0)
	_music_samples_to_next = roundi(_sample_rate * 15.0 / bpm)
	var beat: int = _music_step % 16
	var bar: int = int(_music_step / 16) % _ROOT_NOTES.size()
	var root: int = _ROOT_NOTES[bar]
	_music_step = (_music_step + 1) % 64
	# Leave room for combat transients when many projectiles hit on this beat.
	if _active_tones.size() > 13:
		return
	if beat % (4 if not boss else 2) == 0:
		var bass := _note_hz(root - 12 + (7 if beat == 12 else 0))
		_voice(bass, bass, 0.20, 0.116 if boss else 0.083, "tri", {"decay_pow": 1.1})
	if beat % 4 == 0 and (battle or boss):
		_voice(85.0, 34.0, 0.10, 0.12 if boss else 0.085, "sine", {"decay_pow": 2.4})
	if beat % 4 == 2 and boss:
		_voice(0.0, 0.0, 0.035, 0.045, "noise", {"n_hold": 2, "pan": 0.12, "decay_pow": 3.0})
	var hook_note: int = _HOOK[beat]
	if hook_note >= 0 and (boss or battle or beat % 4 == 0):
		var melody := _note_hz(hook_note + (2 if bar == 3 else 0))
		_voice(melody, melody * 1.004, 0.15 if boss else 0.23, 0.064 if boss else 0.072,
			"sine" if boss else "tri", {"pan": -0.19, "decay_pow": 2.0})


func _ready() -> void:
	_rng.randomize()
	if DisplayServer.get_name() == "headless":
		return
	var stream := AudioStreamGenerator.new()
	stream.mix_rate = _sample_rate
	stream.buffer_length = 0.10
	_player = AudioStreamPlayer.new()
	_player.stream = stream
	_player.volume_db = -6.5
	add_child(_player)
	_player.play()
	_playback = _player.get_stream_playback() as AudioStreamGeneratorPlayback


func _process(_delta: float) -> void:
	if _playback == null or muted:
		return
	var frames_avail: int = _playback.get_frames_available()
	if frames_avail <= 0:
		return

	var inv_sr: float = 1.0 / _sample_rate
	for _f in range(frames_avail):
		if _music_state != "quiet":
			if _music_samples_to_next <= 0:
				_sequence_music()
			_music_samples_to_next -= 1
		var left_s: float = 0.0
		var right_s: float = 0.0

		for i in range(_active_tones.size() - 1, -1, -1):
			var t: Dictionary = _active_tones[i]
			var delay_rem: float = float(t["delay"])
			if delay_rem > 0.0:
				t["delay"] = delay_rem - inv_sr
				continue

			var age: float = float(t["age"])
			var dur: float = float(t["dur"])
			if age >= dur:
				_active_tones.remove_at(i)
				continue

			var ratio: float = age / dur
			var curve: float = float(t["curve"])
			var shaped_r: float = ratio if is_equal_approx(curve, 1.0) else pow(ratio, curve)
			var freq: float = lerpf(float(t["f0"]), float(t["f1"]), shaped_r)
			var phase: float = float(t["phase"]) + freq * inv_sr
			phase -= floor(phase)
			t["phase"] = phase
			t["age"] = age + inv_sr

			# Fast 3ms attack to eliminate clicks + smooth exponential decay
			var attack: float = minf(1.0, age * 340.0)
			var decay: float = pow(1.0 - ratio, float(t["decay_pow"]))
			var env: float = attack * decay * float(t["amp"])

			var wtype: String = str(t["wave"])
			var sig: float = 0.0
			if wtype == "sine":
				sig = sin(phase * TAU)
			elif wtype == "tri":
				sig = 4.0 * absf(phase - 0.5) - 1.0
			elif wtype == "saw":
				sig = 2.0 * phase - 1.0
			elif wtype == "square":
				sig = 1.0 if phase < 0.5 else -1.0
			elif wtype == "fm_metal":
				var mod_p: float = float(t["mod_phase"]) + freq * float(t["fm_ratio"]) * inv_sr
				mod_p -= floor(mod_p)
				t["mod_phase"] = mod_p
				var fm_env: float = (1.0 - ratio * 0.75) * float(t["fm_idx"])
				sig = sin(phase * TAU + fm_env * sin(mod_p * TAU))
			elif wtype == "noise":
				var step_c: int = int(t["n_cnt"]) - 1
				if step_c <= 0:
					t["n_val"] = _rng.randf_range(-1.0, 1.0)
					t["n_cnt"] = int(t["n_hold"])
				else:
					t["n_cnt"] = step_c
				sig = float(t["n_val"])

			var val: float = sig * env
			var pan: float = float(t["pan"])
			left_s += val * (1.0 - maxf(0.0, pan))
			right_s += val * (1.0 + minf(0.0, pan))

		# Soft saturation limiter so heavy late-game combat sounds punchy without clipping
		left_s = clampf(left_s / (1.0 + absf(left_s) * 0.35), -0.92, 0.92)
		right_s = clampf(right_s / (1.0 + absf(right_s) * 0.35), -0.92, 0.92)
		_playback.push_frame(Vector2(left_s, right_s))


func _throttled(key: String, min_gap_ms: int) -> bool:
	var now_ms: int = Time.get_ticks_msec()
	var prev_ms: int = int(_cooldown_ms.get(key, -9999))
	if now_ms - prev_ms < min_gap_ms:
		return true
	_cooldown_ms[key] = now_ms
	return false


func play_sound(sound_name: String, level: int = 1) -> void:
	if muted or _playback == null:
		return

	var tier: int = clampi(level, 1, 6)
	var lv_gain: float = 0.88 + float(tier - 1) * 0.065
	var jit: float = _rng.randf_range(0.94, 1.06)
	var pan_r: float = _rng.randf_range(-0.22, 0.22)

	match sound_name:
		"combo":
			if _throttled("combo", 320):
				return
			_voice(155.0, 66.0, 0.10, 0.25, "sine", {"decay_pow": 2.2})
			for i in range(3):
				var f: float = [523.25, 659.25, 783.99][i]
				_voice(f, f * 1.025, 0.18, 0.16, "tri", {"delay": i * 0.042, "pan": (i - 1) * 0.3})
		"victory":
			if _throttled("victory", 1200):
				return
			_voice(104.65, 65.4, 0.45, 0.24, "sine", {"decay_pow": 2.0})
			for i in range(6):
				var f: float = [392.0, 493.88, 587.33, 659.25, 783.99, 987.77][i]
				_voice(f, f, 0.43, 0.16, "tri", {"delay": i * 0.076, "pan": (-0.2 if i % 2 == 0 else 0.2), "decay_pow": 1.3})
		# ==================== MELEE WEAPON ARCHETYPES ====================
		"katana_thrust":
			if _throttled("katana", 65):
				return
			# Crisp air-slice + steel katana ring
			_voice(0.0, 0.0, 0.075, 0.15 * lv_gain, "noise", {"n_hold": 2, "pan": pan_r, "decay_pow": 1.8})
			_voice(920.0 * jit, 420.0 * jit, 0.09, 0.16 * lv_gain, "fm_metal", {"fm_ratio": 2.42, "fm_idx": 2.0, "curve": 0.55, "pan": pan_r})
			if tier >= 3:
				_voice(1480.0 * jit, 740.0 * jit, 0.11, 0.11 * lv_gain, "sine", {"delay": 0.015, "pan": -pan_r})
			if tier >= 5:
				_voice(135.0, 46.0, 0.11, 0.18, "sine", {"curve": 0.45})
			if tier == 6:
				_voice(1860.0 * jit, 1240.0 * jit, 0.16, 0.12, "fm_metal", {"delay": 0.03, "fm_ratio": 2.75, "fm_idx": 2.6})

		"wind_tornado":
			if _throttled("tornado", 110):
				return
			_voice(0.0, 0.0, 0.26, 0.18 * lv_gain, "noise", {"n_hold": 5, "decay_pow": 1.1, "pan": -0.18})
			_voice(260.0 * jit, 620.0 * jit, 0.24, 0.17 * lv_gain, "tri", {"pan": 0.18})
			if tier >= 4:
				_voice(390.0 * jit, 930.0 * jit, 0.28, 0.14 * lv_gain, "sine", {"delay": 0.03})

		"iaido_cut":
			if _throttled("iaido", 90):
				return
			# Anime Iaido draw: razor FM *SHING!* + delayed dimensional echo
			_voice(2100.0 * jit, 680.0 * jit, 0.12, 0.24 * lv_gain, "fm_metal", {"fm_ratio": 2.83, "fm_idx": 3.4, "curve": 0.4})
			_voice(0.0, 0.0, 0.06, 0.18 * lv_gain, "noise", {"n_hold": 1, "decay_pow": 2.2})
			if tier >= 3:
				_voice(1320.0 * jit, 1760.0 * jit, 0.14, 0.14 * lv_gain, "fm_metal", {"delay": 0.055, "fm_ratio": 2.0, "fm_idx": 1.8, "pan": 0.25})
			if tier >= 5:
				_voice(150.0, 38.0, 0.16, 0.24, "sine", {"curve": 0.4})
			if tier == 6:
				_voice(1760.0, 2640.0, 0.18, 0.16, "fm_metal", {"delay": 0.10, "fm_ratio": 3.1, "fm_idx": 2.8, "pan": -0.28})

		"phantom_blade":
			if _throttled("phantom", 75):
				return
			_voice(760.0 * jit, 380.0 * jit, 0.08, 0.14 * lv_gain, "saw", {"curve": 0.6, "pan": -0.2})
			_voice(1140.0 * jit, 570.0 * jit, 0.09, 0.12 * lv_gain, "tri", {"delay": 0.02, "pan": 0.2})
			if tier >= 4:
				_voice(1520.0 * jit, 920.0 * jit, 0.10, 0.10 * lv_gain, "fm_metal", {"delay": 0.035, "fm_ratio": 2.1, "fm_idx": 1.6})

		"claw_rend":
			if _throttled("claw", 70):
				return
			# Visceral crimson tear: gritty mid-noise + aggressive descending sawtooth
			_voice(0.0, 0.0, 0.10, 0.20 * lv_gain, "noise", {"n_hold": 4, "decay_pow": 1.5, "pan": pan_r})
			_voice(380.0 * jit, 115.0 * jit, 0.11, 0.19 * lv_gain, "saw", {"curve": 0.55, "pan": pan_r})
			if tier >= 3:
				_voice(540.0 * jit, 165.0 * jit, 0.10, 0.13 * lv_gain, "saw", {"delay": 0.025, "pan": -pan_r})
			if tier >= 5:
				_voice(125.0, 42.0, 0.15, 0.24, "sine", {"curve": 0.45})

		"briar_scream":
			_voice(980.0, 260.0, 0.30, 0.28, "saw", {"curve": 0.65, "pan": -0.15})
			_voice(1040.0, 240.0, 0.32, 0.24, "square", {"curve": 0.65, "pan": 0.15})
			_voice(0.0, 0.0, 0.25, 0.22, "noise", {"n_hold": 3})

		"shark_chomp":
			if _throttled("shark", 95):
				return
			# Two-stage jaw snap: pre-bite whoosh -> heavy bone-crunch!
			_voice(260.0 * jit, 120.0 * jit, 0.06, 0.18 * lv_gain, "tri", {})
			_voice(170.0 * jit, 45.0, 0.15, 0.28 * lv_gain, "saw", {"delay": 0.045, "curve": 0.4})
			_voice(0.0, 0.0, 0.12, 0.24 * lv_gain, "noise", {"delay": 0.045, "n_hold": 6, "decay_pow": 1.6})
			if tier >= 4:
				_voice(95.0, 32.0, 0.18, 0.26, "sine", {"delay": 0.045})

		"bunny_slam":
			if _throttled("bunny", 80):
				return
			# Quick upward hop chirp -> heavy emerald rune ground slam!
			_voice(280.0 * jit, 520.0 * jit, 0.055, 0.14 * lv_gain, "sine", {})
			_voice(165.0 * jit, 44.0, 0.16, 0.26 * lv_gain, "sine", {"delay": 0.035, "curve": 0.42})
			_voice(0.0, 0.0, 0.11, 0.18 * lv_gain, "noise", {"delay": 0.035, "n_hold": 7})
			if tier >= 3:
				_voice(660.0 * jit, 440.0 * jit, 0.12, 0.13 * lv_gain, "fm_metal", {"delay": 0.04, "fm_ratio": 1.5, "fm_idx": 1.8})
			if tier == 6:
				_voice(880.0, 1320.0, 0.16, 0.14, "tri", {"delay": 0.045})

		"shield_bash":
			if _throttled("shield", 90):
				return
			# Resonant golden tower-shield bronze clang + sub push
			_voice(420.0 * jit, 310.0 * jit, 0.18, 0.22 * lv_gain, "fm_metal", {"fm_ratio": 3.14, "fm_idx": 3.2})
			_voice(140.0, 52.0, 0.14, 0.22 * lv_gain, "sine", {"curve": 0.45})
			if tier >= 4:
				_voice(840.0 * jit, 620.0 * jit, 0.22, 0.14 * lv_gain, "sine", {"delay": 0.02})

		"solar_flare":
			_voice(220.0, 440.0, 0.35, 0.24, "saw", {"pan": -0.2})
			_voice(330.0, 660.0, 0.38, 0.22, "tri", {"pan": 0.2})
			_voice(130.0, 36.0, 0.36, 0.32, "sine", {"delay": 0.08, "curve": 0.45})
			_voice(0.0, 0.0, 0.28, 0.22, "noise", {"delay": 0.08, "n_hold": 6})

		"hammer_quake":
			if _throttled("hammer", 95):
				return
			# Seismic anvil smash + rock shatter!
			_voice(155.0 * jit, 34.0, 0.22, 0.32 * lv_gain, "sine", {"curve": 0.38})
			_voice(0.0, 0.0, 0.18, 0.24 * lv_gain, "noise", {"n_hold": 8, "decay_pow": 1.4})
			_voice(510.0 * jit, 240.0 * jit, 0.14, 0.18 * lv_gain, "fm_metal", {"fm_ratio": 2.65, "fm_idx": 3.6})
			if tier >= 4:
				_voice(110.0, 28.0, 0.24, 0.24, "tri", {"delay": 0.07})

		"slicer_whir":
			if _throttled("slicer", 190):
				return
			_voice(480.0 * jit, 640.0 * jit, 0.065, 0.09 * lv_gain, "saw", {"pan": pan_r})
			if tier >= 5:
				_voice(960.0 * jit, 1280.0 * jit, 0.06, 0.07, "sine", {"pan": -pan_r})

		# ==================== RANGED WEAPON ARCHETYPES ====================
		"plasma_pop":
			if _throttled("plasma", 52):
				return
			_jinx_toggle = not _jinx_toggle
			var p_f: float = (740.0 if _jinx_toggle else 620.0) * jit
			_voice(p_f, 190.0 * jit, 0.065, 0.16 * lv_gain, "saw", {"curve": 0.45, "pan": 0.18 if _jinx_toggle else -0.18})
			_voice(0.0, 0.0, 0.03, 0.10 * lv_gain, "noise", {"n_hold": 2, "decay_pow": 2.4})
			if tier >= 4:
				_voice(p_f * 1.5, 320.0, 0.07, 0.10 * lv_gain, "square", {"curve": 0.45})
			if tier == 6:
				_voice(145.0, 52.0, 0.09, 0.18, "sine", {"curve": 0.45})

		"uwu_pew":
			if _throttled("uwu", 48):
				return
			_voice(980.0 * jit, 360.0 * jit, 0.055, 0.14 * lv_gain, "sine", {"curve": 0.5, "pan": pan_r})
			_voice(1320.0 * jit, 680.0 * jit, 0.045, 0.10 * lv_gain, "tri", {"delay": 0.012, "pan": -pan_r})
			if tier >= 5:
				_voice(1560.0 * jit, 920.0 * jit, 0.05, 0.09, "sine", {"delay": 0.024})

		"feather_throw":
			if _throttled("feather", 65):
				return
			_voice(0.0, 0.0, 0.055, 0.15 * lv_gain, "noise", {"n_hold": 1, "decay_pow": 2.0, "pan": pan_r})
			_voice(1180.0 * jit, 590.0 * jit, 0.065, 0.13 * lv_gain, "tri", {"curve": 0.55, "pan": pan_r})
			if tier >= 3:
				_voice(1640.0 * jit, 820.0 * jit, 0.07, 0.10 * lv_gain, "sine", {"delay": 0.015})

		"feather_recall":
			_voice(360.0, 1440.0, 0.18, 0.24, "saw", {"curve": 0.75, "pan": -0.2})
			_voice(540.0, 2160.0, 0.20, 0.20, "fm_metal", {"delay": 0.02, "fm_ratio": 2.0, "fm_idx": 2.2, "pan": 0.2})

		"crossbow_twang":
			if _throttled("xbow", 70):
				return
			# Taut bowstring pluck + crisp bolt whistle
			_voice(310.0 * jit, 165.0 * jit, 0.085, 0.20 * lv_gain, "fm_metal", {"fm_ratio": 1.98, "fm_idx": 2.4})
			_voice(0.0, 0.0, 0.05, 0.14 * lv_gain, "noise", {"n_hold": 2, "decay_pow": 2.0})
			if tier >= 3:
				_voice(880.0 * jit, 440.0 * jit, 0.07, 0.11 * lv_gain, "tri", {"delay": 0.015})
			if tier >= 5:
				_voice(130.0, 48.0, 0.11, 0.20, "sine", {"curve": 0.45})

		"rpg_launch":
			if _throttled("rpg", 90):
				return
			# Hollow tube THOOMP + propellant rocket whoosh!
			_voice(185.0 * jit, 58.0, 0.13, 0.25 * lv_gain, "sine", {"curve": 0.42})
			_voice(0.0, 0.0, 0.18, 0.19 * lv_gain, "noise", {"delay": 0.02, "n_hold": 4, "decay_pow": 1.2})
			if tier >= 4:
				_voice(290.0 * jit, 110.0, 0.14, 0.14 * lv_gain, "saw", {"delay": 0.015})

		"zap_chain":
			if _throttled("zap", 68):
				return
			# High-voltage electric arc crackle!
			_voice(1450.0 * jit, 380.0 * jit, 0.075, 0.16 * lv_gain, "square", {"curve": 0.45, "pan": -0.2})
			_voice(0.0, 0.0, 0.07, 0.16 * lv_gain, "noise", {"n_hold": 2, "decay_pow": 1.8, "pan": 0.2})
			if tier >= 3:
				_voice(1920.0 * jit, 640.0 * jit, 0.08, 0.13 * lv_gain, "square", {"delay": 0.03, "pan": 0.22})
			if tier >= 5:
				_voice(2400.0 * jit, 820.0 * jit, 0.09, 0.12, "fm_metal", {"delay": 0.055, "fm_ratio": 2.7, "fm_idx": 3.0})

		"boomerang_spin":
			if _throttled("boom_spin", 75):
				return
			_voice(460.0 * jit, 780.0 * jit, 0.09, 0.15 * lv_gain, "tri", {"pan": -0.2})
			_voice(780.0 * jit, 460.0 * jit, 0.09, 0.13 * lv_gain, "tri", {"delay": 0.055, "pan": 0.2})
			if tier >= 4:
				_voice(920.0 * jit, 1240.0 * jit, 0.08, 0.10 * lv_gain, "fm_metal", {"fm_ratio": 2.0, "fm_idx": 1.5})

		"fire_lob":
			if _throttled("fire", 85):
				return
			_voice(240.0 * jit, 420.0 * jit, 0.11, 0.16 * lv_gain, "tri", {})
			_voice(0.0, 0.0, 0.16, 0.18 * lv_gain, "noise", {"delay": 0.02, "n_hold": 5, "decay_pow": 1.2})

		"poison_hiss":
			if _throttled("poison", 180):
				return
			_voice(0.0, 0.0, 0.09, 0.11 * lv_gain, "noise", {"n_hold": 3, "decay_pow": 1.6})
			_voice(320.0 * jit, 480.0 * jit, 0.08, 0.08 * lv_gain, "sine", {})

		"mine_drop":
			if _throttled("mine_d", 110):
				return
			_voice(620.0 * jit, 920.0 * jit, 0.06, 0.13 * lv_gain, "sine", {})
			_voice(920.0 * jit, 1240.0 * jit, 0.06, 0.11 * lv_gain, "sine", {"delay": 0.055})

		"orbital_blast":
			if _throttled("orbital", 90):
				return
			_voice(1600.0 * jit, 180.0, 0.22, 0.24 * lv_gain, "saw", {"curve": 0.45})
			_voice(140.0, 32.0, 0.28, 0.32 * lv_gain, "sine", {"delay": 0.03, "curve": 0.4})
			_voice(0.0, 0.0, 0.24, 0.24 * lv_gain, "noise", {"delay": 0.03, "n_hold": 7})

		"train_horn":
			if _throttled("train", 180):
				return
			# Iconic dual-chord metro horn + rail rumble!
			_voice(370.0, 366.0, 0.28, 0.20 * lv_gain, "saw", {"pan": -0.2, "decay_pow": 0.8})
			_voice(466.16, 462.0, 0.28, 0.18 * lv_gain, "saw", {"pan": 0.2, "decay_pow": 0.8})
			if tier >= 4:
				_voice(554.37, 550.0, 0.30, 0.14 * lv_gain, "tri", {"decay_pow": 0.8})

		# ==================== SHARED IMPACTS & UI ====================
		"shoot":
			if _throttled("shoot", 58):
				return
			_voice(540.0 * jit, 210.0 * jit, 0.055, 0.15, "tri", {"curve": 0.5, "pan": pan_r})

		"hit":
			if _throttled("hit", 42):
				return
			_voice(210.0 * jit, 88.0 * jit, 0.042, 0.13, "sine", {"curve": 0.45})
			_voice(0.0, 0.0, 0.025, 0.08, "noise", {"n_hold": 4, "decay_pow": 2.4})

		"crit":
			if _throttled("crit", 45):
				return
			_voice(580.0 * jit, 195.0 * jit, 0.068, 0.20, "fm_metal", {"fm_ratio": 2.15, "fm_idx": 2.2, "curve": 0.45})
			_voice(0.0, 0.0, 0.04, 0.14, "noise", {"n_hold": 2, "decay_pow": 2.0})

		"explosion", "mine_blast":
			if _throttled("boom", 65):
				return
			_voice(150.0 * jit, 34.0, 0.24, 0.32 * lv_gain, "sine", {"curve": 0.38})
			_voice(220.0 * jit, 48.0, 0.18, 0.20 * lv_gain, "saw", {"curve": 0.45})
			_voice(0.0, 0.0, 0.22, 0.26 * lv_gain, "noise", {"n_hold": 7, "decay_pow": 1.3})

		"freeze":
			if _throttled("freeze", 90):
				return
			_voice(1480.0 * jit, 620.0 * jit, 0.16, 0.20, "fm_metal", {"fm_ratio": 3.5, "fm_idx": 2.6})
			_voice(2100.0 * jit, 1050.0 * jit, 0.14, 0.14, "sine", {"delay": 0.03})

		"pickup_exp":
			var now_ms: int = Time.get_ticks_msec()
			if now_ms - _last_exp_ms > 550:
				_exp_combo = 0
			else:
				_exp_combo = mini(12, _exp_combo + 1)
			_last_exp_ms = now_ms
			var base_f: float = 523.25 * pow(1.05946, float(_exp_combo))
			_voice(base_f, base_f * 1.12, 0.055, 0.15, "sine", {})

		"pickup_gold":
			if _throttled("gold", 45):
				return
			_voice(987.77, 987.77, 0.06, 0.16, "fm_metal", {"fm_ratio": 2.0, "fm_idx": 1.4})
			_voice(1318.5, 1318.5, 0.11, 0.18, "fm_metal", {"delay": 0.045, "fm_ratio": 2.0, "fm_idx": 1.2})

		"level_up":
			var notes: Array[float] = [523.25, 659.25, 783.99, 1046.50]
			for ni in range(notes.size()):
				_voice(notes[ni], notes[ni], 0.13, 0.19, "tri", {"delay": float(ni) * 0.055, "pan": float(ni - 1.5) * 0.14})

		"evolve":
			var evo_notes: Array[float] = [440.0, 554.37, 659.25, 880.0, 1108.73, 1318.51]
			for ni in range(evo_notes.size()):
				_voice(evo_notes[ni], evo_notes[ni], 0.22, 0.20, "fm_metal", {"delay": float(ni) * 0.05, "fm_ratio": 2.0, "fm_idx": 1.5, "pan": sin(float(ni)) * 0.25})
			_voice(110.0, 55.0, 0.35, 0.26, "sine", {})

		"skill_e":
			_voice(320.0 * jit, 720.0 * jit, 0.12, 0.22, "saw", {"curve": 0.7})
			_voice(0.0, 0.0, 0.08, 0.14, "noise", {"n_hold": 2})

		"skill_r":
			_voice(180.0, 760.0, 0.24, 0.26, "saw", {"pan": -0.2})
			_voice(270.0, 1140.0, 0.26, 0.22, "fm_metal", {"delay": 0.02, "fm_ratio": 1.5, "fm_idx": 2.4, "pan": 0.2})
			_voice(130.0, 42.0, 0.28, 0.28, "sine", {"delay": 0.04})

		"boss_spawn":
			_voice(98.0, 55.0, 0.55, 0.36, "saw", {"pan": -0.2, "decay_pow": 0.8})
			_voice(146.8, 82.4, 0.55, 0.30, "fm_metal", {"fm_ratio": 1.414, "fm_idx": 3.5, "pan": 0.2, "decay_pow": 0.8})
			_voice(0.0, 0.0, 0.45, 0.25, "noise", {"n_hold": 9})


func _voice(f0: float, f1: float, dur: float, amp: float, wave: String, opts: Dictionary) -> void:
	if _active_tones.size() >= 28:
		_active_tones.pop_front()
	_active_tones.append({
		"f0": f0,
		"f1": f1,
		"dur": dur,
		"amp": amp,
		"wave": wave,
		"delay": float(opts.get("delay", 0.0)),
		"curve": float(opts.get("curve", 1.0)),
		"decay_pow": float(opts.get("decay_pow", 1.25)),
		"pan": float(opts.get("pan", 0.0)),
		"fm_ratio": float(opts.get("fm_ratio", 2.0)),
		"fm_idx": float(opts.get("fm_idx", 2.0)),
		"n_hold": maxi(1, int(opts.get("n_hold", 3))),
		"n_cnt": 0,
		"n_val": 0.0,
		"age": 0.0,
		"phase": 0.0,
		"mod_phase": 0.0,
	})
