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


func apply_volume(value: float) -> void:
	AudioServer.set_bus_volume_db(master_bus_index, linear_to_db(value))
	AudioServer.set_bus_mute(master_bus_index, value == 0.0)
