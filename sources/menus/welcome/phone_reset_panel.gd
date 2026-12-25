class_name PhoneResetPanel
extends VBoxContainer
## A forgotten password, for an account that signs in by phone: a 6-digit code sent
## by WhatsApp, or by SMS on request, then the code and a new password.
##
## Shown by the welcome screen in place of its login form. Every answer is worded
## so that it says nothing about whether the number has an account: the server
## answers the same either way, and so does this screen.

## The password was changed; every device of the account was signed out with it.
signal password_changed()
## Back to the login form, nothing changed.
signal cancelled()

enum Stage {
	## Asking for a code.
	REQUEST,
	## A code was asked for: typing it, and the new password.
	CODE,
}

const WHATSAPP: String = "whatsapp"
const SMS: String = "sms"
## The shortest password the server takes, as on the email reset page.
const MIN_PASSWORD_LENGTH: int = 8

var phone: String = ""
var region: String = ""
var stage: Stage = Stage.REQUEST
## The channel the last code went by.
var channel: String = WHATSAPP
## The channels the server said it does not offer for this number's country
## (CHANNEL_NOT_AVAILABLE): their buttons stay off until another number is typed.
var unavailable_channels: PackedStringArray = []
## Seconds until another code may be asked for, counted down on screen.
var resend_wait: float = 0.0
## True while a request is outstanding: ServerManager has one request in flight at
## a time, and a second would read the first one's answer.
var busy: bool = false

@onready var info_label: Label = %ResetInfo
@onready var request_box: VBoxContainer = %RequestBox
@onready var send_button: Button = %SendCodeButton
@onready var sms_button: Button = %SmsButton
@onready var code_box: VBoxContainer = %CodeBox
@onready var code_field: MenuTextField = %CodeField
@onready var new_password_field: MenuTextField = %NewPasswordField
@onready var confirm_password_field: MenuTextField = %ConfirmPasswordField
@onready var change_button: Button = %ChangePasswordButton
@onready var resend_button: Button = %ResendButton
@onready var error_label: Label = %ResetError
@onready var back_button: Button = %BackToLoginButton


func _ready() -> void:
	send_button.pressed.connect(_on_send_pressed.bind(WHATSAPP))
	sms_button.pressed.connect(_on_send_pressed.bind(SMS))
	resend_button.pressed.connect(_on_resend_pressed)
	change_button.pressed.connect(_on_change_pressed)
	back_button.pressed.connect(func() -> void: cancelled.emit())
	set_process(false)


## Starts over for `p_phone`, typed in the country `p_region` ("" when it has its "+").
func open_for(p_phone: String, p_region: String) -> void:
	phone = p_phone.strip_edges()
	region = p_region
	channel = WHATSAPP
	unavailable_channels = []
	send_button.disabled = false
	sms_button.disabled = false
	code_field.text = ""
	new_password_field.text = ""
	confirm_password_field.text = ""
	_show_stage(Stage.REQUEST)
	_show_error("")
	show()


func _show_stage(new_stage: Stage) -> void:
	stage = new_stage
	request_box.visible = stage == Stage.REQUEST
	code_box.visible = stage == Stage.CODE
	info_label.text = "RESET_CODE_REQUEST_INFO" if stage == Stage.REQUEST \
			else tr("RESET_CODE_SENT_INFO_SMS" if channel == SMS else "RESET_CODE_SENT_INFO_WHATSAPP")


func _show_error(message: String) -> void:
	error_label.text = message
	error_label.visible = not message.is_empty()


func _on_send_pressed(by: String) -> void:
	await request_code(by)


func _on_resend_pressed() -> void:
	await request_code(resend_channel())


## "Did not get it?": by SMS the second time, when the first one went by WhatsApp --
## unless SMS is not offered for this country, when it goes the same way again.
func resend_channel() -> String:
	if channel == WHATSAPP and not unavailable_channels.has(SMS):
		return SMS
	return channel


## Asks for a code by `by`, with the platform's attestation where the build has one.
func request_code(by: String) -> void:
	if busy:
		return
	busy = true
	_show_error("")
	var attestation: Dictionary = await _attestation()
	var res: Dictionary = await ServerManager.request_reset_code(phone, region, by, attestation)
	busy = false
	if not is_inside_tree():
		return
	var body: Dictionary = res.body if res.body is Dictionary else {}
	if res.code == 200:
		channel = str(body.get("channel", by))
		_start_resend_wait(float(body.get("retry_after", 60)))
		_show_stage(Stage.CODE)
		return
	_show_error(message_for_request_failure(res.code as int, body, by))
	if str(body.get("error_code", "")) == "CHANNEL_NOT_AVAILABLE":
		for refused: String in channels_not_offered(body, by):
			if not unavailable_channels.has(refused):
				unavailable_channels.append(refused)
		send_button.disabled = unavailable_channels.has(WHATSAPP)
		sms_button.disabled = unavailable_channels.has(SMS)
		_refresh_resend_button()
	if res.code == 429:
		_start_resend_wait(float(body.get("retry_after", 60)))


## The attestation to send, {} when the build has none (see AppAttestation: a stub
## until a native plugin exists, so every request goes without one today).
func _attestation() -> Dictionary:
	if not AppAttestation.is_available():
		return {}
	var challenge_res: Dictionary = await ServerManager.attestation_challenge()
	var challenge: String = str((challenge_res.body as Dictionary).get("challenge", "")) if challenge_res.body is Dictionary else ""
	if challenge_res.code != 200 or challenge.is_empty():
		return {}
	# The proof is bound to the number as the server stores it.
	var checked: Dictionary = await ServerManager.check_identifier(phone, region)
	var e164: String = str((checked.body as Dictionary).get("identifier", "")) if checked.body is Dictionary else ""
	if checked.code != 200 or e164.is_empty():
		return {}
	var token: String = await AppAttestation.request_token(AppAttestation.binding_for(challenge, e164))
	if token.is_empty():
		return {}
	return {"platform": AppAttestation.platform(), "token": token, "challenge": challenge}


## The channels a CHANNEL_NOT_AVAILABLE answer rules out: every one missing from the
## `channels` the server offers for the country, or the one asked for, `requested`,
## from a server that does not list them.
static func channels_not_offered(body: Dictionary, requested: String) -> PackedStringArray:
	var offered: Variant = body.get("channels")
	if not offered is Array:
		return PackedStringArray([requested])
	var refused: PackedStringArray = []
	for known: String in [WHATSAPP, SMS]:
		if not (offered as Array).has(known):
			refused.append(known)
	return refused


## What the screen says when no code could be asked for by `requested`. Never whether
## the number has an account: none of these answers depends on it.
static func message_for_request_failure(code: int, body: Dictionary, requested: String = SMS) -> String:
	match str(body.get("error_code", "")):
		"RATE_LIMITED":
			return TranslationServer.translate("RESET_CODE_RATE_LIMITED").format(
					{"minutes": ServerManagerClass.minutes_to_wait(body)})
		"TRY_LATER":
			return "RESET_CODE_TRY_LATER"
		"CHANNEL_NOT_AVAILABLE":
			var refused: PackedStringArray = channels_not_offered(body, requested)
			if refused.has(WHATSAPP) and refused.has(SMS):
				return "RESET_CODE_NO_CHANNEL"
			return "RESET_CODE_WHATSAPP_NOT_AVAILABLE" if refused.has(WHATSAPP) else "RESET_CODE_SMS_NOT_AVAILABLE"
		"ATTESTATION_FAILED":
			return "RESET_CODE_TRY_AGAIN"
		"INVALID_PHONE":
			return "PHONE_NUMBER_INVALID"
		"PHONE_NOT_MOBILE":
			return "PHONE_NOT_MOBILE"
	if code == 0 or code >= 500:
		return "LOGIN_NETWORK_ERROR" if code == 0 else "LOGIN_SERVER_ERROR"
	return "RESET_CODE_TRY_AGAIN"


func _start_resend_wait(seconds: float) -> void:
	resend_wait = maxf(seconds, 0.0)
	_refresh_resend_button()
	set_process(resend_wait > 0.0)


func _process(delta: float) -> void:
	resend_wait = maxf(resend_wait - delta, 0.0)
	_refresh_resend_button()
	if resend_wait <= 0.0:
		set_process(false)


func _refresh_resend_button() -> void:
	var waiting: bool = resend_wait > 0.0
	resend_button.disabled = waiting or unavailable_channels.has(resend_channel())
	var again: String = "RESEND_CODE_WHATSAPP" if resend_channel() == WHATSAPP else "RESEND_CODE"
	resend_button.text = tr("RESEND_CODE_IN").format({"seconds": ceili(resend_wait)}) if waiting else tr(again)


func _on_change_pressed() -> void:
	if busy:
		return
	var problem: String = check_new_password(code_field.text, new_password_field.text, confirm_password_field.text)
	if not problem.is_empty():
		_show_error(problem)
		return
	busy = true
	_show_error("")
	var res: Dictionary = await ServerManager.reset_with_code(phone, region, code_field.text.strip_edges(),
			new_password_field.text)
	busy = false
	if not is_inside_tree():
		return
	if res.code == 200:
		password_changed.emit()
		return
	var body: Dictionary = res.body if res.body is Dictionary else {}
	_show_error(message_for_reset_failure(res.code as int, body))


## What is wrong with what was typed before anything is sent, "" when nothing.
static func check_new_password(typed_code: String, password: String, confirmation: String) -> String:
	var digits: String = typed_code.strip_edges()
	if digits.length() != 6 or not digits.is_valid_int():
		return "RESET_CODE_SIX_DIGITS"
	if password.length() < MIN_PASSWORD_LENGTH:
		return "PASSWORD_TOO_SHORT"
	if password != confirmation:
		return "IDENTIFIERS_DO_NOT_MATCH"
	return ""


static func message_for_reset_failure(code: int, body: Dictionary) -> String:
	match str(body.get("error_code", "")):
		"INVALID_CODE":
			return "RESET_CODE_INVALID"
		"PASSWORD_TOO_SHORT":
			return "PASSWORD_TOO_SHORT"
		"RATE_LIMITED":
			return TranslationServer.translate("RESET_CODE_RATE_LIMITED").format(
					{"minutes": ServerManagerClass.minutes_to_wait(body)})
		"INVALID_PHONE":
			return "PHONE_NUMBER_INVALID"
		"PHONE_NOT_MOBILE":
			return "PHONE_NOT_MOBILE"
	if code == 0:
		return "LOGIN_NETWORK_ERROR"
	return "LOGIN_SERVER_ERROR"
