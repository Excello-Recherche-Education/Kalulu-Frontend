class_name RecoveryCodeView
extends PanelContainer
## Shows a recovery code, once: the server keeps only a hash of it, and this device
## keeps nothing. The user writes it down or photographs it, then says so.

## The user says the code is kept somewhere.
signal kept()

@onready var code_label: Label = %RecoveryCodeLabel
@onready var kept_button: Button = %RecoveryCodeKeptButton


func _ready() -> void:
	kept_button.pressed.connect(_on_kept_pressed)


func show_code(code: String) -> void:
	code_label.text = code
	show()


func _on_kept_pressed() -> void:
	code_label.text = ""
	hide()
	kept.emit()
