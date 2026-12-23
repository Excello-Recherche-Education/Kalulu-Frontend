extends Control

const DEVICE_BUTTON_SCENE: PackedScene = preload("res://sources/menus/main/device_button.tscn")
const LOGIN_SCENE_PATH: String = "res://sources/menus/login/login.tscn"

@onready var container: GridContainer = %GridContainer


func _ready() -> void:
	# A researcher has no devices to choose from.
	if Research.send_researcher_home(self):
		return
	_refresh()


func _refresh() -> void:
	if not UserDataManager.teacher_settings:
		return
	
	for child: Node in container.get_children():
		child.queue_free()
	
	for device: int in UserDataManager.teacher_settings.students.keys():
		var button: DeviceButton = DEVICE_BUTTON_SCENE.instantiate()
		button.number = device
		# The cards are white here. Settings still tints its own per device, so
		# DeviceButton keeps background_color; this screen just leaves it alone.
		container.add_child(button)
		button.pressed.connect(_device_button_pressed.bind(device))
	OpeningCurtain.open()


func _device_button_pressed(device: int) -> void:
	Log.trace("DeviceSelection: User selected device %d" % device)
	if UserDataManager.set_device_id(device):
		get_tree().change_scene_to_file(LOGIN_SCENE_PATH)
