extends Node
## Autoload `NetworkManager` (v5 Private 4-Digit Room Code + 30Hz Lockstep Relay Client):
## - Singleplayer (`LOCAL`): zero-latency direct input buffer with instant pause support.
## - Co-op (`HOST` / `CLIENT`): connects via standard RFC-6455 `WebSocketPeer` to `server/relay_server.py`
##   (works identically against `ws://127.0.0.1:9080` locally or `ws://relay.example.com:9080` in production).

signal peer_roster_changed(roster: Array[Dictionary])
signal room_state_updated(state: Dictionary)
signal connection_status_changed(status_text: String)
signal match_start_received(payload: Dictionary)
signal return_lobby_received

enum NetMode {
	LOCAL,
	HOST,
	CLIENT,
}

var mode: NetMode = NetMode.LOCAL
var local_player_id: String = "p1"
var host_player_id: String = "p1"
var room_code: String = ""
var room_map: String = "warehouse"
var room_diff: String = "hard"
var room_dur: float = 240.0
var ping_ms: int = 0

var roster: Array[Dictionary] = [
	{"id": "p1", "name": "幻灵特工", "champion_id": "yasuo", "upgrades": {}}
]

var frame_queue: Array[Dictionary] = []
var anchor_queue: Array[Dictionary] = []

var _ws: WebSocketPeer = null
var _pending_handshake_msg: Dictionary = {}
var _was_open: bool = false
var _ping_timer: float = 1.5
var _net_send_accum: float = 0.0
var _last_sent_move_x: float = 0.0
var _last_sent_move_z: float = 0.0
var _last_sent_aim_mode: String = "auto"
var _last_sent_aim_x: float = 0.0
var _last_sent_aim_z: float = 0.0
var _has_sent_input: bool = false

# Singleplayer local input buffer
var _buffered_inputs: Dictionary = {}
var _pending_cast_e: bool = false
var _pending_cast_r: bool = false


func is_online() -> bool:
	return mode != NetMode.LOCAL and _ws != null


func is_room_host() -> bool:
	return mode == NetMode.LOCAL or local_player_id == host_player_id


func reset_to_local(champion_id: String) -> void:
	close_network()
	mode = NetMode.LOCAL
	local_player_id = "p1"
	host_player_id = "p1"
	room_code = ""
	ping_ms = 0
	roster = [{
		"id": "p1",
		"name": MetaProgression.player_nickname,
		"champion_id": champion_id,
		"upgrades": MetaProgression.upgrades.duplicate(true),
	}]
	_buffered_inputs.clear()
	frame_queue.clear()
	anchor_queue.clear()
	peer_roster_changed.emit(roster)


func close_network() -> void:
	if _ws != null:
		_ws.close()
		_ws = null
	_was_open = false
	_pending_handshake_msg.clear()
	frame_queue.clear()
	anchor_queue.clear()
	_has_sent_input = false
	_net_send_accum = 0.0
	room_code = ""
	mode = NetMode.LOCAL


func create_private_room(
	url: String,
	nickname: String,
	champion_id: String,
	map_id: String,
	diff_id: String,
	dur: float
) -> Error:
	var err := _connect_ws(url)
	if err != OK:
		return err
	mode = NetMode.HOST
	_pending_handshake_msg = {
		"t": "create_room",
		"name": nickname,
		"champion": champion_id,
		"map": map_id,
		"diff": diff_id,
		"dur": dur,
		"upgrades": MetaProgression.upgrades.duplicate(true),
	}
	connection_status_changed.emit("正在连接服务器 %s 创建私密房间..." % url)
	return OK


func join_private_room(
	url: String,
	code: String,
	nickname: String,
	champion_id: String
) -> Error:
	var clean_code := code.strip_edges()
	if clean_code.length() != 4 or not clean_code.is_valid_int():
		connection_status_changed.emit("❌ 请输入 4 位纯数字房间码（如 3819）")
		return ERR_INVALID_PARAMETER

	var err := _connect_ws(url)
	if err != OK:
		return err
	mode = NetMode.CLIENT
	_pending_handshake_msg = {
		"t": "join_room",
		"code": clean_code,
		"name": nickname,
		"champion": champion_id,
		"upgrades": MetaProgression.upgrades.duplicate(true),
	}
	connection_status_changed.emit("正在加入房间 #%s (%s)..." % [clean_code, url])
	return OK


func _connect_ws(url: String) -> Error:
	close_network()
	var clean_url := url.strip_edges()
	if not clean_url.begins_with("ws://") and not clean_url.begins_with("wss://"):
		clean_url = "ws://" + clean_url
	_ws = WebSocketPeer.new()
	_ws.outbound_buffer_size = 262144
	_ws.inbound_buffer_size = 262144
	var err := _ws.connect_to_url(clean_url)
	if err != OK:
		_ws = null
		connection_status_changed.emit("❌ WebSocket 地址无效或连接失败: %s" % clean_url)
		return err
	return OK


func send_lobby_update(champion_id: String, map_id: String = "", diff_id: String = "", dur: float = 0.0) -> void:
	if not is_online() or room_code == "":
		return
	var payload: Dictionary = {
		"t": "update_lobby",
		"champion": champion_id,
		"name": MetaProgression.player_nickname,
		"upgrades": MetaProgression.upgrades.duplicate(true),
	}
	if is_room_host():
		if map_id != "":
			payload["map"] = map_id
		if diff_id != "":
			payload["diff"] = diff_id
		if dur > 0.0:
			payload["dur"] = dur
	_send_json(payload)


func request_start_match() -> void:
	if is_online() and is_room_host():
		_send_json({"t": "start_match"})


func request_return_lobby() -> void:
	if is_online() and is_room_host():
		_send_json({"t": "return_lobby"})


func send_modal_action(action_dict: Dictionary) -> void:
	if is_online():
		_send_json({"t": "modal_action", "act": action_dict})


func send_anchor_snapshot(snap: Dictionary) -> void:
	if is_online() and is_room_host():
		_send_json({"t": "anchor", "snap": snap})


func submit_local_input(
	move_dir: Vector2,
	aim_mode: String,
	aim_world: Vector2,
	cast_e: bool,
	cast_r: bool,
	dt: float = 0.016
) -> void:
	if cast_e:
		_pending_cast_e = true
	if cast_r:
		_pending_cast_r = true

	var cmd := {
		"move_x": snappedf(move_dir.x, 0.01),
		"move_z": snappedf(move_dir.y, 0.01),
		"aim_mode": aim_mode,
		"aim_x": snappedf(aim_world.x, 0.05),
		"aim_z": snappedf(aim_world.y, 0.05),
		"cast_e": _pending_cast_e,
		"cast_r": _pending_cast_r,
	}

	if mode == NetMode.LOCAL:
		_buffered_inputs[local_player_id] = cmd
		return

	# Online mode: send immediately on any movement/aim-mode/skill change,
	# otherwise pace steady-state updates (30Hz while manual aiming, 10Hz heartbeat while steady)
	_net_send_accum += dt
	var mx: float = float(cmd["move_x"])
	var mz: float = float(cmd["move_z"])
	var ax: float = float(cmd["aim_x"])
	var az: float = float(cmd["aim_z"])
	var dir_changed: bool = (not _has_sent_input) or (mx != _last_sent_move_x) or (mz != _last_sent_move_z) or (aim_mode != _last_sent_aim_mode)
	var aim_changed: bool = (aim_mode == "manual") and (absf(ax - _last_sent_aim_x) >= 0.15 or absf(az - _last_sent_aim_z) >= 0.15)
	var should_send: bool = _pending_cast_e or _pending_cast_r or dir_changed or (aim_changed and _net_send_accum >= 0.032) or (_net_send_accum >= 0.10)
	if should_send:
		_net_send_accum = 0.0
		_has_sent_input = true
		_last_sent_move_x = mx
		_last_sent_move_z = mz
		_last_sent_aim_mode = aim_mode
		_last_sent_aim_x = ax
		_last_sent_aim_z = az
		_send_json({"t": "input", "cmd": cmd})
		_pending_cast_e = false
		_pending_cast_r = false


func consume_tick_inputs() -> Dictionary:
	var snapshot := _buffered_inputs.duplicate(true)
	_pending_cast_e = false
	_pending_cast_r = false
	if _buffered_inputs.has(local_player_id):
		_buffered_inputs[local_player_id]["cast_e"] = false
		_buffered_inputs[local_player_id]["cast_r"] = false
	return snapshot


func _send_json(payload: Dictionary) -> void:
	if _ws != null and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_ws.send_text(JSON.stringify(payload))
		# Flush outbound WebSocket buffer in the same frame instead of waiting for next _process()!
		_ws.poll()


func poll_now() -> void:
	if _ws == null:
		return
	_ws.poll()
	var st := _ws.get_ready_state()
	if st == WebSocketPeer.STATE_OPEN:
		if not _was_open:
			_was_open = true
			if not _pending_handshake_msg.is_empty():
				_send_json(_pending_handshake_msg)
				_pending_handshake_msg.clear()
		# Handling a rejected room can close and clear the peer in this loop.
		while _ws != null and _ws.get_available_packet_count() > 0:
			var raw_str := _ws.get_packet().get_string_from_utf8()
			var parsed: Variant = JSON.parse_string(raw_str)
			if typeof(parsed) == TYPE_DICTIONARY:
				_handle_server_msg(parsed)
	elif st == WebSocketPeer.STATE_CLOSED:
		var reason := _ws.get_close_reason()
		_ws = null
		_was_open = false
		mode = NetMode.LOCAL
		room_code = ""
		connection_status_changed.emit("⚠️ 与服务器连接已断开%s（已切回单机模式）" % (("：" + reason) if reason != "" else ""))
		peer_roster_changed.emit(roster)


func _process(delta: float) -> void:
	if _ws == null:
		return

	poll_now()
	if _ws == null or _ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return

	_ping_timer -= delta
	if _ping_timer <= 0.0:
		_ping_timer = 2.5
		_send_json({"t": "ping", "ts": Time.get_ticks_msec()})


func _handle_server_msg(msg: Dictionary) -> void:
	var mtype := str(msg.get("t", ""))
	match mtype:
		"pong":
			var sent_ts := int(msg.get("ts", 0))
			if sent_ts > 0:
				ping_ms = maxi(1, Time.get_ticks_msec() - sent_ts)

		"error":
			var err_txt := str(msg.get("msg", "房间操作失败"))
			connection_status_changed.emit("❌ " + err_txt)
			close_network()

		"room_state":
			room_code = str(msg.get("code", ""))
			local_player_id = str(msg.get("you", "p1"))
			host_player_id = str(msg.get("host", "p1"))
			room_map = str(msg.get("map", "warehouse"))
			room_diff = str(msg.get("diff", "hard"))
			room_dur = float(msg.get("dur", 240.0))
			mode = NetMode.HOST if (local_player_id == host_player_id) else NetMode.CLIENT

			roster.clear()
			var raw_r: Variant = msg.get("roster", [])
			if typeof(raw_r) == TYPE_ARRAY:
				for item in raw_r:
					if typeof(item) == TYPE_DICTIONARY:
						roster.append(item)

			var role_str := "你是房主 1P" if is_room_host() else ("你是队员 " + local_player_id.to_upper())
			connection_status_changed.emit("✅ 已进入私密房间 #%s（%s · 当前 %d/4 人）" % [room_code, role_str, roster.size()])
			peer_roster_changed.emit(roster)
			room_state_updated.emit(msg)

		"match_start":
			frame_queue.clear()
			anchor_queue.clear()
			_has_sent_input = false
			_net_send_accum = 0.0
			var raw_r2: Variant = msg.get("roster", [])
			if typeof(raw_r2) == TYPE_ARRAY:
				roster.clear()
				for item in raw_r2:
					if typeof(item) == TYPE_DICTIONARY:
						roster.append(item)
			match_start_received.emit(msg)

		"frame":
			frame_queue.append(msg)

		"anchor":
			var snap: Variant = msg.get("snap", {})
			if typeof(snap) == TYPE_DICTIONARY:
				anchor_queue.append(snap)

		"return_lobby":
			return_lobby_received.emit()
