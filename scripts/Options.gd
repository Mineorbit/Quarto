extends Node


const SETTINGS_PATH = "user://settings.cfg"
var master_bus_index: int

func _ready() -> void:
	master_bus_index = AudioServer.get_bus_index("Master")
	load_volume()
	master_bus_index = AudioServer.get_bus_index("Master")
	
	# Load saved volume (defaults to 1.0 / 100% if no save file exists yet)
	var saved_volume = Options.load_volume()
	apply_volume(saved_volume)
	load_camera_settings()


func save_volume(value: float) -> void:
	var config = ConfigFile.new()
	config.load(SETTINGS_PATH) 
	config.set_value("Audio", "master_volume", value)
	config.save(SETTINGS_PATH)
	apply_volume(value)

func load_volume() -> float:
	var config = ConfigFile.new()
	var err = config.load(SETTINGS_PATH)
	
	if err != OK:
		return 1.0
		
	return config.get_value("Audio", "master_volume", 1.0)


# Camera distance to the own top card (see CameraHinge.gd)
const DEFAULT_CAMERA_DISTANCE = 0.9
const DEFAULT_CAMERA_HEIGHT = 0.9
var camera_distance: float = DEFAULT_CAMERA_DISTANCE
var camera_height: float = DEFAULT_CAMERA_HEIGHT

func load_camera_settings() -> void:
	var config = ConfigFile.new()
	if config.load(SETTINGS_PATH) != OK:
		return
	camera_distance = config.get_value("Camera", "distance", DEFAULT_CAMERA_DISTANCE)
	camera_height = config.get_value("Camera", "height", DEFAULT_CAMERA_HEIGHT)

func save_camera_settings(distance: float, height: float) -> void:
	camera_distance = distance
	camera_height = height
	var config = ConfigFile.new()
	config.load(SETTINGS_PATH)
	config.set_value("Camera", "distance", distance)
	config.set_value("Camera", "height", height)
	config.save(SETTINGS_PATH)


# The host's last used lobby settings (see NetworkLobby.game_settings)
func save_lobby_settings(settings: Dictionary) -> void:
	var config = ConfigFile.new()
	config.load(SETTINGS_PATH)
	for key in settings:
		config.set_value("Lobby", key, settings[key])
	config.save(SETTINGS_PATH)

func load_lobby_settings() -> Dictionary:
	var config = ConfigFile.new()
	var result = {}
	if config.load(SETTINGS_PATH) != OK or not config.has_section("Lobby"):
		return result
	for key in config.get_section_keys("Lobby"):
		result[key] = config.get_value("Lobby", key)
	return result


var modifier = 0.05
func apply_volume(value: float) -> void:
	var overriden_value = modifier*value
	AudioServer.set_bus_volume_db(master_bus_index, linear_to_db(overriden_value))
	AudioServer.set_bus_mute(master_bus_index, overriden_value == 0.0)
