extends HBoxContainer
class_name CardDecksArray
# Selectable list of card packs, used by the network lobby and the local game setup.

signal selection_changed(has_selection: bool)

@export var visible_items_target: int = 6
@export var card_deck_template: PackedScene

# All card packs in user://card_packs as {hash: directory name}
static func find_local_card_packs() -> Dictionary:
	var packs = {}
	for deck_path in DirAccess.get_directories_at("user://card_packs"):
		packs[Game.compute_cardpack_hash(deck_path)] = deck_path
	return packs


# Replace the shown card packs (directory names in user://card_packs)
func show_decks(deck_paths: Array) -> void:
	for child in get_children():
		child.free()
	selection_changed.emit(false)
	for deck_path in deck_paths:
		var new_card_deck_ui = card_deck_template.instantiate()
		new_card_deck_ui.name = deck_path
		new_card_deck_ui.load(deck_path)
		new_card_deck_ui.get_node("CheckButton").toggled.connect(func(_state): selection_changed.emit(get_selected() != ""))
		add_child(new_card_deck_ui, true)


# Directory name of the selected card pack, or ""
func get_selected() -> String:
	for card_deck in get_children():
		if card_deck.get_node("CheckButton").button_pressed:
			return card_deck.name
	return ""


func _ready() -> void:
	# Ensure parent ScrollContainer handles horizontal scrolling
	var scroll_container = get_parent() as ScrollContainer
	if scroll_container:
		scroll_container.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		scroll_container.resized.connect(_update_layout)

	# Connect signals to react when items are added, removed, or resized
	resized.connect(_update_layout)
	child_entered_tree.connect(func(_c): call_deferred("_update_layout"))
	child_exiting_tree.connect(func(_c): call_deferred("_update_layout"))

	call_deferred("_update_layout")

func _update_layout() -> void:
	var scroll_container = get_parent() as ScrollContainer
	if not scroll_container:
		return

	var available_width = scroll_container.size.x
	if available_width <= 0:
		return

	var sep = get_theme_constant("separation")
	var count = get_child_count()
	if count == 0:
		return

	var total_separation = sep * (visible_items_target - 1)
	var item_width = (available_width - total_separation) / float(visible_items_target)

	for child in get_children():
		if child is Control:
			child.custom_minimum_size.x = item_width

	var total_width = (item_width * count) + (sep * max(0, count - 1))
	custom_minimum_size.x = total_width
