extends Control

@onready var discard_pile = $DiscardPile
@onready var deck=$Deck
@onready var deck_button: TextureButton = $Deck/DeckButton
@onready var players_node = $Players

@onready var wild_color_panel = $WildColorPanel
@onready var red_button = $WildColorPanel/ColorBox/RedButton
@onready var blue_button = $WildColorPanel/ColorBox/BlueButton
@onready var green_button = $WildColorPanel/ColorBox/GreenButton
@onready var yellow_button = $WildColorPanel/ColorBox/YellowButton

@onready var spawn_points = $SpawnPoints

@onready var opponent_top: HBoxContainer = $OpponentTop
@onready var opponent_left: HBoxContainer = $OpponentLeft
@onready var opponent_right: HBoxContainer = $OpponentRight
@onready var player_hand: HBoxContainer = $PlayerHand

@onready var uno_button: Button = $UnoButton
@onready var uno_message: Label = $UnoMessage
@onready var win_message: Label = $WinMessage
@onready var gotcha_button: Button = $GotchaButton

@onready var turn_timer: Timer = $TurnTimer
@onready var turn_timer_label: Label = $TurnTimerLabel

@onready var your_turn_label: Label = $YourTurnLabel


var card_scene = preload("res://scenes/card.tscn")
var deck_script = preload("res://scripts/deck.gd")
var multiplayer_player_scene = preload("res://scenes/multiplayer_player.tscn")

var current_card=null
var current_color = null

var has_drawn_this_turn = false
var waiting_for_wild_color = false
var pending_end_turn = false

var players = []
var current_player_index = 0

var turn_direction = 1
var turn_time_limit = 15.0
var turn_timer_running = false
var turn_time_left = 0
var timer_display_id = 0
var drawn_card_id_this_turn = -1

var said_uno = {}
var uno_window_open = {}
var uno_used_this_turn = {}
var uno_window_time = 3.0 # seconds

const HAND_CARD_SIZE = Vector2(80, 120)
const DISCARD_CARD_SIZE = Vector2(80, 120)

var next_card_id = 1

var draw_stack_amount = 0
var draw_stack_active = false



func _ready():
	print("Game ready")
	add_to_group("game")

	wild_color_panel.visible = false

	red_button.pressed.connect(set_wild_color.bind("Red"))
	blue_button.pressed.connect(set_wild_color.bind("Blue"))
	green_button.pressed.connect(set_wild_color.bind("Green"))
	yellow_button.pressed.connect(set_wild_color.bind("Yellow"))
	uno_button.pressed.connect(_on_uno_button_pressed)
	gotcha_button.pressed.connect(_on_gotcha_button_pressed)
	turn_timer.timeout.connect(_on_turn_timer_timeout)
	
	turn_timer.one_shot = true

	uno_message.visible = false
	win_message.visible = false
	
	turn_timer_label.text = ""
	
	deck_button.pressed.connect(draw_one_card)

	setup_relay_players()
	assign_relay_player_seats()
	spawn_multiplayer_players()

	RelayClient.message_from_player.connect(_on_message_from_player)
	RelayClient.message_from_host.connect(_on_message_from_host)

	if RelayClient.is_host:
		deck.build_classic_deck()
		deck.shuffle_deck()
		deal_starting_cards()
		start_discard_pile()
		start_turn_timer()

func start_turn_timer():
	if !RelayClient.is_host:
		return

	if waiting_for_wild_color:
		return

	turn_timer.stop()
	turn_timer.wait_time = turn_time_limit
	turn_timer.start()
	turn_timer_running = true

	start_timer_display_relay(turn_time_limit)

	print("Turn timer started for:", players[current_player_index]["name"])

func start_timer_display_relay(time_left):
	start_timer_display(time_left)

	RelayClient.broadcast_from_host({
		"action": "start_turn_timer_display",
		"time_left": int(time_left)
	})

func start_timer_display(time_left):
	timer_display_id += 1
	var my_display_id = timer_display_id

	turn_time_left = int(time_left)
	update_timer_label()

	while turn_time_left > 0:
		await get_tree().create_timer(1.0).timeout

		if my_display_id != timer_display_id:
			return

		turn_time_left -= 1
		update_timer_label()


func update_timer_label():
	if players.is_empty():
		return

	var player_name = players[current_player_index]["name"]
	turn_timer_label.text = player_name + "'s turn: " + str(turn_time_left)

func stop_turn_timer():
	if !RelayClient.is_host:
		return

	turn_timer.stop()
	turn_timer_running = false
	timer_display_id += 1

	RelayClient.broadcast_from_host({
		"action": "stop_turn_timer_display"
	})

func reset_turn_timer():
	if !RelayClient.is_host:
		return

	stop_turn_timer()
	start_turn_timer()

func _on_turn_timer_timeout():
	if !RelayClient.is_host:
		return

	if waiting_for_wild_color:
		return

	var current_player = players[current_player_index]

	print(current_player["name"], "ran out of time and draws a card")

	var card_data = deck.draw_card()

	if card_data != null:
		current_player["cards"].append(prepare_card(card_data))

	said_uno[current_player["id"]] = false
	has_drawn_this_turn = false

	end_turn()
	sync_all_hands()

func prepare_card(card_data):
	var new_card = card_data.duplicate(true)

	if !new_card.has("card_id"):
		new_card["card_id"] = next_card_id
		next_card_id += 1

	return new_card

func setup_relay_players():
	players.clear()

	var hand_nodes = [
		player_hand,
		opponent_top,
		opponent_left,
		opponent_right
	]

	for i in range(RelayClient.players.size()):
		var relay_player = RelayClient.players[i]

		players.append({
			"id": relay_player["player_id"],
			"name": relay_player["name"],
			"hand_node": hand_nodes[i],
			"is_human": true,
			"cards": []
		})

func _on_gotcha_button_pressed():
	var my_id = RelayClient.player_id

	if RelayClient.is_host:
		request_gotcha_relay(my_id)
	else:
		RelayClient.send_to_host({
			"action": "gotcha"
		})

func assign_relay_player_seats():
	var my_id = RelayClient.player_id

	var player_ids = []
	for player in RelayClient.players:
		player_ids.append(player["player_id"])

	var my_index = player_ids.find(my_id)

	print("My relay ID:", my_id)
	print("My relay seat index:", my_index)

	match my_index:
		0:
			print("Bottom player")
		1:
			print("Top player")
		2:
			print("Left player")
		3:
			print("Right player")

func show_wild_color_panel():
	wild_color_panel.visible = true
	print("Choose a wild color")

func setup_players(count):
	players.clear()

	var player_ids = []

	for id in NetworkManager.players:
		player_ids.append(id)

	player_ids.sort()

	var hand_nodes = [
		player_hand,
		opponent_top,
		opponent_left,
		opponent_right
	]

	for i in range(count):
		players.append({
			"id": player_ids[i],
			"name": NetworkManager.players[player_ids[i]]["name"],
			"hand_node": hand_nodes[i],
			"is_human": true
		})

func spawn_multiplayer_players():
	var index = 0

	for relay_player in RelayClient.players:
		var player = multiplayer_player_scene.instantiate()
		add_child(player)

		player.setup(relay_player)

		var spawn_point = spawn_points.get_child(index)
		player.position = spawn_point.position

		index += 1

func deal_starting_cards():
	for player in players:
		player["cards"] = []

	for i in range(7):
		for player in players:
			var card_data = deck.draw_card()

			if card_data == null:
				print("Deck empty while dealing")
				return

			player["cards"].append(prepare_card(card_data))

	sync_all_hands()

func sync_all_hands():
	var counts = {}

	for player in players:
		var player_id = player["id"]
		counts[player_id] = player["cards"].size()

		if player_id == RelayClient.player_id:
			show_my_hand(player["cards"])
		else:
			RelayClient.send_to_player(player_id, {
				"action": "sync_my_hand",
				"hand": player["cards"]
			})

	RelayClient.broadcast_from_host({
		"action": "sync_hand_counts",
		"counts": counts,
		"turn_index": current_player_index,
		"draw_stack_active": draw_stack_active,
		"draw_stack_amount": draw_stack_amount,
		"current_color": current_color,
		"has_drawn_this_turn": has_drawn_this_turn,
		"drawn_card_id_this_turn": drawn_card_id_this_turn
	})

	show_opponent_counts(counts)
	update_playable_card_lift()

func show_opponent_counts(counts):
	var my_id = RelayClient.player_id

	var player_ids = []
	for player in RelayClient.players:
		player_ids.append(player["player_id"])

	var my_index = player_ids.find(my_id)

	var seat_nodes = [
		player_hand,
		opponent_top,
		opponent_left,
		opponent_right
	]

	for seat in seat_nodes:
		if seat != player_hand:
			clear_hand(seat)

	for i in range(player_ids.size()):
		var player_id = player_ids[i]

		if player_id == my_id:
			continue

		if !counts.has(player_id):
			continue

		var card_count = counts[player_id]

		var relative_index = (i - my_index + player_ids.size()) % player_ids.size()
		var hand_node = seat_nodes[relative_index]

		for c in range(card_count):
			var card = card_scene.instantiate()
			hand_node.add_child(card)

			card.setup({
				"color": "Back",
				"value": "",
				"type": "back",
				"texture_path": "res://assets/cards/Deck.png"
			})

			card.set_card_size(HAND_CARD_SIZE)
			card.set_face_up(false)

func clear_hand(hand_node):
	for child in hand_node.get_children():
		child.queue_free()

func show_my_hand(hand_data):
	print("Showing my hand:", hand_data.size())

	clear_hand(player_hand)

	for card_data in hand_data:
		print("Adding card:", card_data)

		var card = card_scene.instantiate()
		player_hand.add_child(card)

		card.setup(card_data)
		card.set_face_up(true)
		card.set_card_size(HAND_CARD_SIZE)
		print("Hand card texture path:", card_data.get("texture_path", "NO PATH"))
		
		card.card_clicked.connect(_on_my_card_clicked)

	update_playable_card_lift()

func _on_my_card_clicked(card_node, card_data):
	var card_id = card_data.get("card_id", -1)

	if RelayClient.is_host:
		request_play_card_relay(RelayClient.player_id, card_id)
	else:
		RelayClient.send_to_host({
			"action": "play_card",
			"card_id": card_id
		})

func _on_message_from_player(player_id, payload):
	match payload["action"]:
		"play_card":
			request_play_card_relay(player_id, payload["card_id"])

		"draw_card":
			request_draw_card_relay(player_id)

		"set_wild_color":
			server_set_wild_color_relay(player_id, payload["color"])
		
		"say_uno":
			request_say_uno_relay(player_id)

		"gotcha":
			request_gotcha_relay(player_id)


func _on_message_from_host(payload):
	match payload["action"]:
		"sync_my_hand":
			show_my_hand(payload["hand"])

		"sync_hand_counts":
			if payload.has("turn_index"):
				current_player_index = payload["turn_index"]

			if payload.has("draw_stack_active"):
				draw_stack_active = payload["draw_stack_active"]

			if payload.has("draw_stack_amount"):
				draw_stack_amount = payload["draw_stack_amount"]
			
			if payload.has("current_color"):
				current_color = payload["current_color"]
			
			if payload.has("has_drawn_this_turn"):
				has_drawn_this_turn = payload["has_drawn_this_turn"]

			if payload.has("drawn_card_id_this_turn"):
				drawn_card_id_this_turn = payload["drawn_card_id_this_turn"]
			

			show_opponent_counts(payload["counts"])
			update_playable_card_lift()

		"sync_discard_pile":
			current_card = payload["card"]

			if current_card["color"] != "Wild":
				current_color = current_card["color"]

			if payload.has("draw_stack_active"):
				draw_stack_active = payload["draw_stack_active"]

			if payload.has("draw_stack_amount"):
				draw_stack_amount = payload["draw_stack_amount"]

			show_discard_card(current_card)
			update_playable_card_lift()

		"show_wild_color_panel":
			show_wild_color_panel()

		"show_uno_message":
			show_uno_message(payload["text"])

		"show_win_message":
			win_message.text = payload["text"]
			win_message.visible = true
		
		"start_turn_timer_display":
			start_timer_display(payload["time_left"])

		"stop_turn_timer_display":
			timer_display_id += 1
			turn_timer_label.text = ""

func add_card_to_hand(player, card_data):
	var card = card_scene.instantiate()
	player.hand_node.add_child(card)
	
	card.setup(card_data)
	card.set_card_size(HAND_CARD_SIZE)
	
	card.card_clicked.connect(_on_card_clicked.bind(player))

func _on_card_clicked(card_node, card_data, player):
	if player["id"] != multiplayer.get_unique_id():
		print("This is not your hand")
		return
	
	if waiting_for_wild_color:
		print("Choose a wild color first")
		return
	
	var current_player = players[current_player_index]

	if player != current_player:
		print("Not this player's turn")
		return

	if not can_play(card_data):
		print("Cannot play this card")
		return
	
	play_card(card_node, player)

func start_discard_pile():
	current_card = deck.draw_card()

	while current_card.get("type", "") == "wild":
		deck.deck.insert(0, current_card)
		deck.shuffle_deck()
		current_card = deck.draw_card()

	var card = card_scene.instantiate()

	discard_pile.add_child(card)
	
	current_color = current_card.get("color", "")

	card.setup(current_card)
	card.set_card_size(DISCARD_CARD_SIZE)
	
	card.position = Vector2.ZERO
	
	sync_discard_pile_relay(current_card)

func can_play(card_data):
	if current_card == null:
		return false

	var card_color = str(card_data.get("color", ""))
	var card_value = normalize_card_value(card_data.get("value", ""))

	var top_value = normalize_card_value(current_card.get("value", ""))

	# STACKING RULES
	if draw_stack_active:

		# +2 can only be stacked by +2 or +4
		if top_value == "Draw":
			return card_value == "Draw" or card_value == "WildDraw"

		# +4 can only be stacked by +4
		if top_value == "WildDraw":
			return card_value == "WildDraw"

		return false

	# NORMAL RULES
	if card_color == "Wild":
		return true

	if card_color == current_color:
		return true

	if card_value == top_value:
		return true

	return false

func normalize_card_value(value):
	var text = str(value).strip_edges()

	if text.ends_with(".0"):
		text = text.replace(".0", "")

	return text

func player_has_playable_card(player):
	for card in player["cards"]:
		if can_play(card):
			return true

	return false

func play_card(card_node, player):
	current_card = card_node.card_data

	card_node.reparent(discard_pile)
	card_node.set_card_size(DISCARD_CARD_SIZE)
	card_node.position = Vector2.ZERO

	print(player.name, "played:", current_card)

	if current_card.color == "Wild":
		waiting_for_wild_color = true
		pending_end_turn = true

		if str(current_card.value) == "WildDraw":
			draw_cards_for_next_player(4)
			skip_next_player()

		show_wild_color_panel()
		return

	current_color = current_card.color

	handle_special_card(current_card)

	var cards_left = player.hand_node.get_child_count()

	if cards_left == 1:
		print(player.name, "has UNO!")

	if cards_left == 0:
		print(player.name, "wins!")
		return

	end_turn()

func draw_one_card():
	if !is_my_turn():
		print("Not your turn. You cannot draw.")
		return

	if draw_stack_active:
		print("Draw stack is active. Auto draw handles this.")
		return

	if RelayClient.is_host:
		request_draw_card_relay(RelayClient.player_id)
	else:
		RelayClient.send_to_host({
			"action": "draw_card"
		})

func handle_special_card(card_data):
	print("Special check:", card_data.value)

	match str(card_data.value):

		"Skip":
			print("Skip activated")
			skip_next_player()

		"Reverse":
			print("Reverse activated")
			turn_direction *= -1

		"Draw":
			draw_stack_amount += 2
			draw_stack_active = true

		"WildDraw":
			draw_stack_amount += 4
			draw_stack_active = true

func skip_next_player():
	current_player_index += turn_direction

	if current_player_index >= players.size():
		current_player_index = 0

	if current_player_index < 0:
		current_player_index = players.size() - 1

	print("Skipped player")

func choose_wild_color():
	var colors = ["Red", "Blue", "Green", "Yellow"]
	current_color = colors.pick_random()
	print("Wild color changed to:", current_color)

func set_wild_color(color):
	wild_color_panel.visible = false

	if RelayClient.is_host:
		server_set_wild_color_relay(RelayClient.player_id, color)
	else:
		RelayClient.send_to_host({
			"action": "set_wild_color",
			"color": color
		})

func draw_cards_for_next_player(amount):
	var next_index = current_player_index + turn_direction

	if next_index >= players.size():
		next_index = 0

	if next_index < 0:
		next_index = players.size() - 1

	var target_player = players[next_index]

	for i in range(amount):
		var card_data = deck.draw_card()

		if card_data != null:
			target_player["cards"].append(prepare_card(card_data))

	print(target_player["name"], "draws", amount, "cards")

func update_hand_visibility():
	for i in range(players.size()):

		var player = players[i]
		var hand = player.hand_node

		for card in hand.get_children():

			if i == current_player_index:
				card.set_face_up(true)
			else:
				card.set_face_up(false)

func end_turn():
	stop_turn_timer()

	has_drawn_this_turn = false
	drawn_card_id_this_turn = -1

	current_player_index += turn_direction

	if current_player_index >= players.size():
		current_player_index = 0

	if current_player_index < 0:
		current_player_index = players.size() - 1

	var next_player_id = players[current_player_index]["id"]
	uno_used_this_turn[next_player_id] = false

	print("Turn ended")
	print("Current player:", players[current_player_index]["name"])

	call_deferred("auto_resolve_draw_stack_if_needed")
	call_deferred("start_turn_timer")
	
	your_turn_label.visible = false

func show_discard_card(card_data):
	for child in discard_pile.get_children():
		child.queue_free()

	var card = card_scene.instantiate()
	discard_pile.add_child(card)

	card.setup(card_data)
	card.set_card_size(DISCARD_CARD_SIZE)
	card.position = Vector2.ZERO

func _on_uno_button_pressed():
	var my_id = RelayClient.player_id

	if RelayClient.is_host:
		request_say_uno_relay(my_id)
	else:
		RelayClient.send_to_host({
			"action": "say_uno"
		})

@rpc("authority", "call_local")
func show_uno_message(text):
	uno_message.text = text
	uno_message.visible = true

	await get_tree().create_timer(2.0).timeout
	uno_message.visible = false

func check_uno_status(player_id):
	for player in players:
		if player["id"] == player_id:
			var count = player["cards"].size()

			if count == 1:
				uno_window_open[player_id] = true
				show_uno_message("Player " + str(player_id) + " has UNO! Say UNO now!")

				await get_tree().create_timer(uno_window_time).timeout

				if uno_window_open.has(player_id) and uno_window_open[player_id] == true:
					if not said_uno.has(player_id) or said_uno[player_id] == false:
						show_uno_message("Player " + str(player_id) + " forgot UNO! Gotcha window open!")

			return

func check_win_status(player_id):
	for player in players:
		if player["id"] == player_id:

			if player["cards"].size() == 0:
				show_win_message.rpc(player_id)

			return

func is_my_turn():
	if players.is_empty():
		return false

	return players[current_player_index]["id"] == RelayClient.player_id

func update_playable_card_lift():
	for card in player_hand.get_children():
		var should_lift = false

		if is_my_turn():
			if has_drawn_this_turn:
				should_lift = int(card.card_data.get("card_id", -1)) == int(drawn_card_id_this_turn) and can_play(card.card_data)
			else:
				should_lift = can_play(card.card_data)

		card.set_lifted(should_lift)

func auto_resolve_draw_stack_if_needed():
	if !RelayClient.is_host:
		return

	if !draw_stack_active:
		return

	var current_player = players[current_player_index]

	if player_has_playable_card(current_player):
		print(current_player["name"], "can stack. Waiting for player.")
		return

	print(current_player["name"], "cannot stack. Auto drawing:", draw_stack_amount)

	for i in range(draw_stack_amount):
		var card_data = deck.draw_card()

		if card_data != null:
			current_player["cards"].append(prepare_card(card_data))

	draw_stack_amount = 0
	draw_stack_active = false
	said_uno[current_player["id"]] = false

	end_turn()
	sync_all_hands()


func request_play_card_relay(sender_id, card_id):
	print("REQUEST PLAY CARD RELAY:", sender_id, " card_id:", card_id)

	if !RelayClient.is_host:
		return

	var current_player = players[current_player_index]

	if current_player["id"] != sender_id:
		print("Not your turn")
		return

	var hand = current_player["cards"]
	var found_index = -1
	var card_data = null

	for i in range(hand.size()):
		var hand_card = hand[i]

		if hand_card.has("card_id") and int(hand_card["card_id"]) == int(card_id):
			found_index = i
			card_data = hand_card
			break

	if found_index == -1:
		print("Card not found in player hand. Requested card_id:", card_id)
		print("Current hand ids:")
		for c in hand:
			print(c.get("card_id", "NO_ID"), " ", c.get("color", ""), " ", c.get("value", ""))
		sync_all_hands()
		return

	if !can_play(card_data):
		print("Cannot play this card")
		return

	if has_drawn_this_turn:
		if int(card_id) != int(drawn_card_id_this_turn):
			print("After drawing, you can only play the drawn card")
			sync_all_hands()
			return
	
	
	hand.remove_at(found_index)
	var cards_remaining = hand.size()

	if cards_remaining == 0 and draw_stack_active:
		var played_value = normalize_card_value(card_data.get("value", ""))

		if played_value == "Draw" or played_value == "WildDraw":
			print("Cannot finish game with a stacked draw card")

			hand.append(card_data)
			sync_all_hands()
			return

	if hand.size() > 1:
		said_uno[sender_id] = false

	current_card = card_data

	sync_discard_pile_relay(card_data)

	check_uno_status(sender_id)
	check_win_status(sender_id)

	if card_data["color"] == "Wild":
		sync_all_hands()

		if sender_id == RelayClient.player_id:
			show_wild_color_panel()
		else:
			RelayClient.send_to_player(sender_id, {
				"action": "show_wild_color_panel"
			})

		return

	current_color = card_data["color"]

	handle_special_card(card_data)

	has_drawn_this_turn = false

	end_turn()
	sync_all_hands()

func sync_discard_pile_relay(card_data):
	current_card = card_data

	if card_data["color"] != "Wild":
		current_color = card_data["color"]

	show_discard_card(card_data)
	update_playable_card_lift()

	RelayClient.broadcast_from_host({
		"action": "sync_discard_pile",
		"card": card_data,
		"draw_stack_active": draw_stack_active,
		"draw_stack_amount": draw_stack_amount,
		"current_color": current_color
	})

func request_draw_card_relay(sender_id):
	
	var current_player = players[current_player_index]

	if current_player["id"] != sender_id:
		print("Not your turn")
		return
	
	if !RelayClient.is_host:
		return
	
	
	if current_player["id"] != sender_id:
		print("Not your turn")
		return

	if has_drawn_this_turn:
		print("Player passes")
		has_drawn_this_turn = false
		end_turn()
		sync_all_hands()
		return

	var card_data = deck.draw_card()

	if card_data == null:
		print("Deck empty")
		return

	current_player["cards"].append(prepare_card(card_data))
	var drawn_card = current_player["cards"][-1]

	said_uno[sender_id] = false
	has_drawn_this_turn = true
	drawn_card_id_this_turn = drawn_card["card_id"]

	reset_turn_timer()

	print(current_player["name"], "drew card")

	sync_all_hands()

	if can_play(drawn_card):
		print("Drawn card can be played")
	else:
		print("Drawn card cannot be played. Turn ends automatically.")
		has_drawn_this_turn = false
		drawn_card_id_this_turn = -1
		end_turn()
		sync_all_hands()

func server_set_wild_color_relay(sender_id, color):
	if !RelayClient.is_host:
		return

	var previous_player_index = current_player_index

	if players[previous_player_index]["id"] != sender_id:
		print("Wrong player choosing wild color")
		return

	current_color = color
	waiting_for_wild_color = false

	print("Wild color changed to:", current_color)

	if str(current_card["value"]) == "WildDraw":
		draw_cards_for_next_player(4)
		skip_next_player()

	end_turn()
	sync_all_hands()

func say_uno_relay(player_id):
	said_uno[player_id] = true
	uno_window_open[player_id] = false

	var text = "Player " + str(player_id) + " said UNO!"
	show_uno_message(text)

	RelayClient.broadcast_from_host({
		"action": "show_uno_message",
		"text": text
	})

@rpc("authority", "call_local")
func show_win_message(player_id):
	win_message.text = "Player " + str(player_id) + " wins!"
	win_message.visible = true

func request_say_uno_relay(sender_id):
	if !RelayClient.is_host:
		return

	for player in players:
		if player["id"] == sender_id:
			var card_count = player["cards"].size()

			if uno_used_this_turn.has(sender_id) and uno_used_this_turn[sender_id] == true:
				if sender_id == RelayClient.player_id:
					show_uno_message("You already said UNO this turn!")
				else:
					RelayClient.send_to_player(sender_id, {
						"action": "show_uno_message",
						"text": "You already said UNO this turn!"
					})
				return

			if card_count == 2:
				if player_has_playable_card(player):
					uno_used_this_turn[sender_id] = true
					say_uno_relay(sender_id)
				else:
					if sender_id == RelayClient.player_id:
						show_uno_message("You cannot say UNO because you cannot play any card!")
					else:
						RelayClient.send_to_player(sender_id, {
							"action": "show_uno_message",
							"text": "You cannot say UNO because you cannot play any card!"
						})

			elif card_count == 1:
				if uno_window_open.has(sender_id) and uno_window_open[sender_id] == true:
					uno_used_this_turn[sender_id] = true
					say_uno_relay(sender_id)
				else:
					if sender_id == RelayClient.player_id:
						show_uno_message("UNO window is closed!")
					else:
						RelayClient.send_to_player(sender_id, {
							"action": "show_uno_message",
							"text": "UNO window is closed!"
						})

			else:
				if sender_id == RelayClient.player_id:
					show_uno_message("You can only say UNO at 2 cards or during the UNO window!")
				else:
					RelayClient.send_to_player(sender_id, {
						"action": "show_uno_message",
						"text": "You can only say UNO at 2 cards or during the UNO window!"
					})

			return

func request_gotcha_relay(sender_id):
	if !RelayClient.is_host:
		return

	for player in players:
		var target_id = player["id"]

		if target_id == sender_id:
			continue

		if player["cards"].size() == 1:
			if uno_window_open.has(target_id) and uno_window_open[target_id] == true:
				if not said_uno.has(target_id) or said_uno[target_id] == false:

					for i in range(2):
						var card_data = deck.draw_card()
						if card_data != null:
							player["cards"].append(prepare_card(card_data))

					uno_window_open[target_id] = false
					said_uno[target_id] = false

					var text = "GOTCHA! Player " + str(target_id) + " draws 2 cards!"
					show_uno_message(text)

					RelayClient.broadcast_from_host({
						"action": "show_uno_message",
						"text": text
					})
					
					sync_all_hands()
					return

	if sender_id == RelayClient.player_id:
		show_uno_message("No player can be caught right now!")
	else:
		RelayClient.send_to_player(sender_id, {
			"action": "show_uno_message",
			"text": "No player can be caught right now!"
		})
