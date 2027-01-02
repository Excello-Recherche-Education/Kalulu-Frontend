@tool
class_name DeviceSettings
extends Resource

## The device's own language: the interface before anyone signs in, and the pack
## the welcome speech is played from. It has no say in which pack a child plays in
## -- that is the child's own locale -- nor in where the saves go, which is per
## student and per language. UserDataManager applies it, to the interface and to the
## database; this resource has no side effects of its own.
@export var language: String:
	set(value):
		Log.trace("DeviceSettings: set language from %s to %s" % [language, value])
		language = value
@export var teacher: String
@export var device_id: int
@export var language_versions: Dictionary = {} # locale: datetime
@export var game_version: String = "0.0.1"
@export var master_volume: float = 0.0:
	set(volume):
		Log.trace("DeviceSettings: set master_volume from %.2f to %.2f" % [master_volume, volume])
		master_volume = volume
		var ind: int = AudioServer.get_bus_index("Master")
		AudioServer.set_bus_volume_db(ind, volume)
@export var music_volume: float = 0.0:
	set(volume):
		Log.trace("DeviceSettings: set music_volume from %.2f to %.2f" % [music_volume, volume])
		music_volume = volume
		var ind: int = AudioServer.get_bus_index("Music")
		AudioServer.set_bus_volume_db(ind, volume)
@export var voice_volume: float = 0.0:
	set(volume):
		Log.trace("DeviceSettings: set voice_volume from %.2f to %.2f" % [voice_volume, volume])
		voice_volume = volume
		var ind: int = AudioServer.get_bus_index("Voice")
		AudioServer.set_bus_volume_db(ind, volume)
@export var effects_volume: float = 0.0:
	set(volume):
		Log.trace("DeviceSettings: set effects_volume from %.2f to %.2f" % [effects_volume, volume])
		effects_volume = volume
		var ind: int = AudioServer.get_bus_index("Effects")
		AudioServer.set_bus_volume_db(ind, volume)
@export var log_level: Log.LogLevel = Log.LogLevel.INFO
# True on a device that cannot afford the decorative artwork -- see HeavyGraphics.
# A device setting rather than a student one: it describes the hardware, so it holds
# for whoever picks up this tablet, and it must be readable before anyone signs in.
@export var light_graphics: bool = false
# The account a guest is being registered as, while its folder has yet to become the
# account's. Set before the move and cleared once the device points at the account,
# so a move interrupted by a crash, or refused by the system, is finished at the
# next launch rather than lost -- see UserDataManager.register_guest.
@export var pending_account: String = ""


func _init() -> void:
	Log.trace("DeviceSettings: Initialization")


func init_os_language() -> void:
	# Gets the OS language and checks if it is supported
	var os_language: String = OS.get_locale();
	Log.trace("DeviceSettings: detected OS locale %s" % os_language)
	if os_language and os_language in Utils.SUPPORTED_LOCALES.keys():
		language = os_language
		Log.trace("DeviceSettings: using OS locale %s" % language)

	if not language:
		language = Utils.SUPPORTED_LOCALES.keys()[0]
		Log.warn("DeviceSettings: OS locale unsupported, fallback to %s" % language)


## Where this device keeps the saves of its students in `locale`: one folder per
## language, each holding one folder per student code.
func get_folder_path(locale: String) -> String:
	var file_path: String = "user://".path_join(teacher).path_join(str(device_id)).path_join(locale)
	Log.trace("DeviceSettings: resolved folder path %s" % file_path)
	return file_path


func validate() -> bool:
	if language not in Utils.SUPPORTED_LOCALES.keys():
		Log.warn("DeviceSettings: language %s is not supported, reinitializing" % language)
		init_os_language()
		return false
	Log.trace("DeviceSettings: language %s validated" % language)
	return true
