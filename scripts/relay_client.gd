extends Node

signal room_created(room_code)
signal room_joined(room_code, player_id)
signal message_from_host(payload)
signal message_from_player(player_id, payload)
signal player_joined(player_id)
signal player_left(player_id)
signal player_list_updated(players)
signal start_game_received(players)

var socket := WebSocketPeer.new()
var connected := false

var player_id := ""
var room_code := ""
var is_host := false
var players := []

func connect_to_relay(url: String):
	var err = socket.connect_to_url(url)
	if err != OK:
		print("WebSocket connect failed:", err)

func _process(_delta):
	socket.poll()

	var state = socket.get_ready_state()

	if state == WebSocketPeer.STATE_OPEN and not connected:
		connected = true
		print("Connected to relay")

	while socket.get_available_packet_count() > 0:
		var text = socket.get_packet().get_string_from_utf8()
		var msg = JSON.parse_string(text)

		if typeof(msg) != TYPE_DICTIONARY:
			continue

		_handle_message(msg)

func _handle_message(msg: Dictionary):
	match msg.get("type", ""):

		"room_created":
			is_host = true
			room_code = msg["room_code"]
			player_id = msg["player_id"]
			room_created.emit(room_code)

		"room_joined":
			is_host = false
			room_code = msg["room_code"]
			player_id = msg["player_id"]
			room_joined.emit(room_code, player_id)

		"player_list":
			players = msg["players"]
			player_list_updated.emit(players)

		"start_game":
			print("Start game received from relay")
			players = msg["players"]
			start_game_received.emit(players)

		"player_joined":
			player_joined.emit(msg["player_id"])

		"player_left":
			player_left.emit(msg["player_id"])

		"from_host":
			message_from_host.emit(msg["payload"])

		"from_player":
			message_from_player.emit(msg["player_id"], msg["payload"])

		"host_left":
			print("Host left room")

		"error":
			print("Relay error:", msg["message"])

func send_json(data: Dictionary):
	if socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
		socket.send_text(JSON.stringify(data))
	else:
		print("Cannot send, WebSocket is not open")

func create_room(player_name := "Host"):
	send_json({
		"type": "create_room",
		"name": player_name
	})

func join_room(code: String, player_name := "Player"):
	send_json({
		"type": "join_room",
		"room_code": code.strip_edges().to_upper(),
		"name": player_name
	})

func start_game():
	print("RelayClient sending start_game")
	send_json({
		"type": "start_game"
	})

func send_to_host(payload: Dictionary):
	send_json({
		"type": "to_host",
		"payload": payload
	})

func send_to_player(target_player_id: String, payload: Dictionary):
	send_json({
		"type": "to_player",
		"player_id": target_player_id,
		"payload": payload
	})

func broadcast_from_host(payload: Dictionary):
	send_json({
		"type": "broadcast",
		"payload": payload
	})
