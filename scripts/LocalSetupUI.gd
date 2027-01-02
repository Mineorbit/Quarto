extends Control
# Setup screen for a local game: pick AI opponents, a card pack and the timers
# (the timer panel and card pack list are the same ones the network lobby uses).

const MAX_OPPONENTS = 3

@onready var available_list: ItemList = $Columns/Available/AvailableAIs
@onready var opponent_list: ItemList = $Columns/Opponents/OpponentList
@onready var add_button: Button = $Columns/Available/AddOpponent
@onready var remove_button: Button = $Columns/Opponents/RemoveOpponent
@onready var card_decks: CardDecksArray = $ScrollboxCardDecks/CardDecks
@onready var status_label: Label = $StatusMessage
@onready var start_button: Button = $StartGame

# Chosen opponents as {"type": AI type id, "name": random name}; a type may be picked several times
var opponents: Array = []

func _ready() -> void:
	# This screen works like a lobby hosted by the local player
	NetworkLobby.load_host_settings()

	for ai_type in Game.AI_TYPES:
		var index = available_list.add_item(ai_type["name"])
		available_list.set_item_tooltip(index, ai_type["description"])

	add_button.pressed.connect(_on_add_pressed)
	available_list.item_activated.connect(func(_index): _on_add_pressed())
	remove_button.pressed.connect(_on_remove_pressed)
	opponent_list.item_activated.connect(func(_index): _on_remove_pressed())
	start_button.pressed.connect(_on_start_pressed)
	$Back.pressed.connect(func(): NetworkLobby.leave_to_main_menu())
	card_decks.selection_changed.connect(func(_has_selection): _update_start_button())

	card_decks.show_decks(CardDecksArray.find_local_card_packs().values())

	# Coming back from a local game: keep the previous opponents
	opponents = NetworkLobby.last_local_opponents.duplicate(true)
	_refresh_opponents()

	show_status(NetworkLobby.lobby_message)
	NetworkLobby.lobby_message = ""


func show_status(message: String) -> void:
	status_label.text = message
	status_label.visible = message != ""


func _on_add_pressed() -> void:
	var selected = available_list.get_selected_items()
	if selected.is_empty() or opponents.size() >= MAX_OPPONENTS:
		return
	var taken = opponents.map(func(opponent): return opponent["name"])
	taken.append(NetworkLobby.player_info["name"])
	opponents.append({
		"type": Game.AI_TYPES[selected[0]]["id"],
		"name": NetworkLobby.gen_random_name(taken),
	})
	_refresh_opponents()


func _on_remove_pressed() -> void:
	var selected = opponent_list.get_selected_items()
	if selected.is_empty():
		return
	opponents.remove_at(selected[0])
	_refresh_opponents()


func _refresh_opponents() -> void:
	opponent_list.clear()
	for opponent in opponents:
		opponent_list.add_item("%s (%s)" % [opponent["name"], Game.get_ai_type(opponent["type"])["name"]])
	add_button.disabled = opponents.size() >= MAX_OPPONENTS
	_update_start_button()


func _update_start_button() -> void:
	start_button.disabled = opponents.is_empty() or card_decks.get_selected() == ""


func _on_start_pressed() -> void:
	if opponents.is_empty():
		show_status("Add at least one opponent")
		return
	var cardpack = card_decks.get_selected()
	if cardpack == "":
		show_status("Select a card pack first")
		return
	NetworkLobby.start_local_game(opponents, cardpack)
