extends Node

const PORT = 9999
const MAX_PLAYERS = 4

var players = {}

signal player_list_changed(players)

func _ready():
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)

func host_game():
	var peer = ENetMultiplayerPeer.new()
	var error = peer.create_server(PORT, MAX_PLAYERS)

	if error != OK:
		print("Failed to host:", error)
		return

	multiplayer.multiplayer_peer = peer

	players[1] = {
		"name": "Host"
	}

	print("Hosting game")

	player_list_changed.emit(players)

func join_game(ip_address):
	var peer = ENetMultiplayerPeer.new()
	var error = peer.create_client(ip_address, PORT)

	if error != OK:
		print("Failed to join:", error)
		return

	multiplayer.multiplayer_peer = peer
	print("Joining game:", ip_address)

func _on_peer_connected(id):
	print("Player connected:", id)

func _on_peer_disconnected(id):
	print("Player disconnected:", id)
	players.erase(id)

	if multiplayer.is_server():
		update_player_list.rpc(players)

func _on_connected_to_server():
	print("Connected to server")
	register_player.rpc_id(1, multiplayer.get_unique_id(), "Player")

func _on_connection_failed():
	print("Connection failed")

func _on_server_disconnected():
	print("Server disconnected")

@rpc("any_peer")
func register_player(id, player_name):
	if !multiplayer.is_server():
		return

	players[id] = {
		"name": player_name
	}

	print("Registered players:", players)

	update_player_list.rpc(players)

@rpc("authority", "call_local")
func update_player_list(new_players):
	players = new_players
	player_list_changed.emit(players)
