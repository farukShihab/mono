extends Control

@onready var host_button = $VBoxContainer/Host
@onready var join_button = $VBoxContainer/HBoxContainer/Join
@onready var start_button = $VBoxContainer/StartGame

@onready var room_code: LineEdit = $VBoxContainer/HBoxContainer/RoomCode
@onready var player_list = $VBoxContainer/PlayerList

func _ready():
	print("Lobby ready")

	#RelayClient.connect_to_relay("ws://127.0.0.1:8080")
	RelayClient.connect_to_relay("wss://mono-relay-server.onrender.com")

	host_button.pressed.connect(_on_host_button_pressed)
	join_button.pressed.connect(_on_join_button_pressed)
	start_button.pressed.connect(_on_start_game_button_pressed)

	RelayClient.room_created.connect(_on_room_created)
	RelayClient.room_joined.connect(_on_room_joined)
	RelayClient.player_list_updated.connect(update_relay_players)
	RelayClient.start_game_received.connect(_on_start_game_received)


func _on_host_button_pressed():
	RelayClient.create_room("Host")


func _on_join_button_pressed():
	RelayClient.join_room(room_code.text, "Player")

func update_players(players):
	var text = ""

	for id in players:
		text += players[id]["name"] + "\n"

	player_list.text = text

func _on_start_game_button_pressed():
	print("Start button pressed")
	print("Relay is host:", RelayClient.is_host)

	if RelayClient.is_host:
		print("Sending start_game to relay")
		RelayClient.start_game()
	else:
		print("Only host can start game")

func _on_room_created(code):
	room_code.text = code
	print("Room created:", code)

func _on_room_joined(code, id):
	print("Joined room:", code, " ID:", id)

func update_relay_players(players):
	var text = ""

	for player in players:
		var host_tag = ""
		if player["is_host"]:
			host_tag = " (Host)"

		text += player["name"] + host_tag + "\n"

	player_list.text = text

func _on_start_game_received(players):
	get_tree().change_scene_to_file("res://scenes/game.tscn")
