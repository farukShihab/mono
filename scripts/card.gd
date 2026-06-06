extends Control

@onready var button = $Button
@onready var art = $Button/CardArt
@onready var label = $Button/CardValue

var card_data

var face_up = true

signal card_clicked(card_node, card_data)

func setup(data):
	card_data = data

	label.text = str(data.value)

	if data.has("texture_path"):
		art.texture = load(data.texture_path)
	elif data.has("texture"):
		art.texture = data.texture
	else:
		print("No texture found for card:", data)

func _ready():
	button.pressed.connect(_on_pressed)

func _on_pressed():
	card_clicked.emit(self, card_data)
	print("Played:", card_data)

func set_card_size(new_size: Vector2):
	custom_minimum_size = new_size
	size = new_size

	button.custom_minimum_size = new_size
	button.size = new_size

	art.custom_minimum_size = new_size
	art.size = new_size

func set_face_up(value):
	face_up = value

	if face_up:
		if card_data.has("texture_path"):
			art.texture = load(card_data["texture_path"])
		elif card_data.has("texture"):
			art.texture = card_data["texture"]
	else:
		art.texture = load("res://assets/cards/Deck.png")

func set_lifted(lifted: bool):
	if lifted:
		$Button.position.y = -50
	else:
		$Button.position.y = 0
