extends Control

@onready var label = $Label

var player_id = 0

func setup(player_data):
	if player_data["is_host"]:
		label.text = "Host"
	else:
		label.text = player_data["name"]
