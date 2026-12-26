class_name RecoveryCodeCard
extends PanelContainer
## The account's recovery code, on its page: whether it has one, and a new one, shown
## once. The password is asked again, so whoever holds a signed-in device cannot make
## a way into the account. The code never reaches this device's storage or its log.

var has_code: bool = false
var _busy: bool = false
## Counts the closings of the page: a code that arrives after one is not shown.
var _closings: int = 0

@onready var info_label: Label = %RecoveryCodeInfoLabel
@onready var status_label: Label = %RecoveryCodeStatusLabel
@onready var create_button: Button = %CreateRecoveryCodeButton
@onready var form: Control = %RecoveryCodeForm
@onready var password_field: LineEdit = %RecoveryCodePasswordField
@onready var confirm_button: Button = %ConfirmRecoveryCodeButton
@onready var cancel_button: Button = %CancelRecoveryCodeButton
@onready var error_label: Label = %RecoveryCodeErrorLabel
@onready var code_view: RecoveryCodeView = %NewRecoveryCode


func _ready() -> void:
	create_button.pressed.connect(_on_create_pressed)
	confirm_button.pressed.connect(_on_confirm_pressed)
	cancel_button.pressed.connect(_show_resting)
	password_field.text_submitted.connect(func(_text: String) -> void: _on_confirm_pressed())
	code_view.kept.connect(_on_code_kept)
	status_label.hide()
	_show_resting()


## Asks the server whether the account has a code.
func refresh() -> void:
	var res: Dictionary = await AccountApi.api().recovery_code_status()
	if not is_inside_tree():
		return
	if int(res.get("code", 0)) != 200 or not res.get("body") is Dictionary:
		Log.info("RecoveryCodeCard: The recovery code's status could not be read (code %d)" % int(res.get("code", 0)))
		status_label.hide()
		return
	show_status(res.body as Dictionary)


func show_status(body: Dictionary) -> void:
	has_code = body.get("exists") == true
	status_label.text = tr("RECOVERY_CODE_EXISTS").format({"date": Research.format_date(body.get("created_at"))}) \
			if has_code else tr("RECOVERY_CODE_NONE")
	status_label.show()
	create_button.text = "RECOVERY_CODE_REPLACE" if has_code else "RECOVERY_CODE_CREATE"


## Puts the card away with its page: neither a password nor a code stays behind.
func close() -> void:
	_closings += 1
	code_view.clear()
	_show_resting()


func _show_resting() -> void:
	password_field.text = ""
	form.hide()
	error_label.hide()
	create_button.show()


func _on_code_kept() -> void:
	status_label.show()
	_show_resting()


func _on_create_pressed() -> void:
	code_view.clear()
	create_button.hide()
	form.show()
	password_field.grab_focus()


func _on_confirm_pressed() -> void:
	if _busy:
		return
	if password_field.text.is_empty():
		_show_error(tr("IDENTIFIER_PASSWORD_REQUIRED"))
		return
	var closings: int = _closings
	_busy = true
	confirm_button.disabled = true
	error_label.hide()
	var res: Dictionary = await AccountApi.api().make_recovery_code(password_field.text)
	if not is_inside_tree():
		return
	_busy = false
	confirm_button.disabled = false
	var code: int = int(res.get("code", 0))
	var body: Dictionary = res.body if res.get("body") is Dictionary else {}
	if code == 200 and body.get("recovery_code") is String:
		show_status({"exists": true, "created_at": Time.get_datetime_string_from_system(true)})
		if closings != _closings:
			return
		form.hide()
		password_field.text = ""
		# "If it is lost, make a new one" is not for the one being shown.
		status_label.hide()
		code_view.show_code(str(body.recovery_code))
		return
	if closings == _closings:
		password_field.text = ""
		_show_error(refusal(code, body))


## Why no code was made, from the server's answer.
static func refusal(code: int, body: Dictionary) -> String:
	match str(body.get("error_code", "")):
		"WRONG_PASSWORD":
			return TranslationServer.translate("IDENTIFIER_WRONG_PASSWORD")
		"MISSING_PASSWORD":
			return TranslationServer.translate("IDENTIFIER_PASSWORD_REQUIRED")
		"TOO_MANY_ATTEMPTS":
			return TranslationServer.translate("LOGIN_TOO_MANY_ATTEMPTS").format(
					{"minutes": ServerManagerClass.minutes_to_wait(body)})
	return TranslationServer.translate(Research.failure_message(code, body))


func _show_error(text: String) -> void:
	error_label.text = text
	error_label.show()
