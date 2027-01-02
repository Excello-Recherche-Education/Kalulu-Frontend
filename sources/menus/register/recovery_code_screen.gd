class_name RecoveryCodeScreen
extends Control
## The last thing registration shows before it hands over: the recovery code of the
## account just made, once. It is what gives an account back to a teacher whose number
## or address no longer works, and nobody goes looking for it on the day they need it.

const SCENE_PATH: String = "res://sources/menus/register/recovery_code_screen.tscn"

@onready var code_view: RecoveryCodeView = %RecoveryCodeView


## Asks for the new account's first code with the `password` it was made with, shows it
## over `screen`, and returns once the user kept it. Without a code nothing is shown:
## the account is made, and the settings can give one later.
static func offer_over(screen: Control, password: String) -> void:
	var res: Dictionary = await AccountApi.api().make_recovery_code(password)
	if not is_instance_valid(screen) or not screen.is_inside_tree():
		return
	var body: Dictionary = res.body if res.get("body") is Dictionary else {}
	if int(res.get("code", 0)) != 200 or not body.get("recovery_code") is String:
		Log.info("RecoveryCodeScreen: No recovery code for the new account (code %d)" % int(res.get("code", 0)))
		return
	var shown: RecoveryCodeScreen = (load(SCENE_PATH) as PackedScene).instantiate()
	screen.add_child(shown)
	shown.code_view.show_code(str(body.recovery_code))
	await shown.code_view.kept
	shown.queue_free()
