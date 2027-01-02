extends VBoxContainer
# Game settings in the lobby. Only the host can change them; clients see them read-only.
# Values live in NetworkLobby.game_settings and are synced to every peer.

# Card selection times offered by the slider; the right-most entry (-1) means no time limit.
const SELECTION_TIMES = [5, 10, 15, 20, 30, 45, 60, -1]

var rows = {}
var _refreshing = false

func _ready() -> void:
	var title = Label.new()
	title.text = "Lobby Settings" if multiplayer.is_server() else "Lobby Settings (set by host)"
	add_child(title)

	_add_row("selection_time", 0, SELECTION_TIMES.size() - 1, 1)
	_add_row("reveal_time", 0.5, 5.0, 0.5)
	_add_row("deal_delay", 0.05, 0.5, 0.05)

	NetworkLobby.game_settings_changed.connect(_refresh)
	_refresh()


func _add_row(key: String, min_value: float, max_value: float, step: float) -> void:
	var label = Label.new()
	add_child(label)
	var slider = HSlider.new()
	slider.min_value = min_value
	slider.max_value = max_value
	slider.step = step
	slider.editable = multiplayer.is_server()
	slider.focus_mode = Control.FOCUS_NONE if not multiplayer.is_server() else Control.FOCUS_ALL
	slider.value_changed.connect(func(value): _on_slider_changed(key, value))
	add_child(slider)
	rows[key] = {"label": label, "slider": slider}


func _on_slider_changed(key: String, slider_value: float) -> void:
	if _refreshing or not multiplayer.is_server():
		return
	var value = slider_value
	if key == "selection_time":
		value = SELECTION_TIMES[int(slider_value)]
	NetworkLobby.set_game_setting(key, value)


# Show the current settings (called on start and whenever the host changes something)
func _refresh() -> void:
	_refreshing = true
	var settings = NetworkLobby.game_settings

	var selection_time = settings["selection_time"]
	var index = SELECTION_TIMES.find(selection_time)
	if index == -1:
		index = SELECTION_TIMES.find(NetworkLobby.DEFAULT_GAME_SETTINGS["selection_time"])
	rows["selection_time"]["slider"].value = index
	rows["selection_time"]["label"].text = "Card selection time: " + \
		("∞ (no time limit)" if selection_time < 0 else "%d s" % selection_time)

	rows["reveal_time"]["slider"].value = settings["reveal_time"]
	rows["reveal_time"]["label"].text = "Reveal time: %.1f s" % settings["reveal_time"]

	rows["deal_delay"]["slider"].value = settings["deal_delay"]
	rows["deal_delay"]["label"].text = "Dealing delay: %.2f s per card" % settings["deal_delay"]
	_refreshing = false
