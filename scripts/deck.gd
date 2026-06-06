extends Node

var deck = []

var colors = ["Red", "Blue", "Green", "Yellow"]
var actions = ["Skip", "Reverse", "Draw"]

func build_classic_deck():
	deck.clear()

	for color in colors:

		# One 0
		add_card(color, "number", 0)

		# Two of 1-9
		for n in range(1, 10):
			add_card(color, "number", n)
			add_card(color, "number", n)

		# Two action cards
		for action in actions:
			add_card(color, "action", action)
			add_card(color, "action", action)

	# Wilds
	for i in range(4):
		add_card("Wild", "wild", "Wild")
		add_card("Wild", "wild", "WildDraw")

	shuffle_deck()

func add_card(color, type, value):

	var texture_path = ""

	if color == "Wild":
		texture_path = "res://assets/cards/%s.png" % value
	else:
		texture_path = "res://assets/cards/%s_%s.png" % [color, value]

	var card = {
		"color": color,
		"type": type,
		"value": value,
		"texture": load(texture_path),
		"texture_path": texture_path
	}

	deck.append(card)

func shuffle_deck():
	deck.shuffle()

func draw_card():
	if deck.is_empty():
		return null

	return deck.pop_back()
