class_name PasswordResetPanel
extends VBoxContainer
## A forgotten password: the ways back into an account, for an email address or a
## phone number, and each one's steps.
##
## - a link by email, for an address;
## - the recovery code, for whoever kept it;
## - WhatsApp, for a number: the user writes to us, and gets a link back on the phone;
## - a code by SMS, where the server offers it.
##
## Shown by the welcome screen in place of its login form. No answer says whether the
## account exists until something proved whose it is: the server answers the same
## either way, and so does this screen.

## The password was changed; every device of the account was signed out with it.
## `message` is what to say on the login form, as a translation key.
signal password_changed(message: String)
## Back to the login form, nothing changed.
signal cancelled()

enum Stage {
	## Choosing a way.
	WAYS,
	## The link to WhatsApp, and its QR code for a phone that is not this device.
	WHATSAPP,
	## The code received by SMS, and the new password.
	SMS_CODE,
	## The recovery code, and the new password.
	RECOVERY_CODE,
	## The right code came, and the server asks for a student's first name.
	STUDENT_NAME,
	## ... or whether the account's email address is the user's.
	EMAIL_CHECK,
	## The recovery code was used: here is the next one.
	NEXT_RECOVERY_CODE,
}

## The shortest password the server takes, as on the email reset page.
const MIN_PASSWORD_LENGTH: int = 8
## Wrong codes after which the server lets a code die.
const CODE_TRIES: int = 5
## Seconds without a code after which the screen says what may be wrong.
const HINT_SECONDS: float = 120.0

## What the login form held: an email address or a phone number.
var identifier: String = ""
## The country of a number typed without its "+", "" otherwise.
var region: String = ""
var stage: Stage = Stage.WAYS
## The link that opens WhatsApp on a message to us, "" where it is not offered.
var whatsapp_url: String = ""
## Where to write when nothing else is left, "" until the server said it.
var contact_email: String = ""
## The code asked for from this device, which works with nothing else. Kept in memory
## only.
var request_id: String = ""
var wrong_codes: int = 0
## Answers to the server's questions, sent with the code.
var answers: Dictionary = {}
## Seconds until another code may be asked for, counted down on screen.
var resend_wait: float = 0.0
## Seconds until the screen says why no code may have come.
var hint_wait: float = 0.0
## True while a request is outstanding: ServerManager has one request in flight at
## a time, and a second would read the first one's answer.
var busy: bool = false
## Counts the openings, so that an answer meant for an earlier one is dropped.
var _opening: int = 0

@onready var info_label: Label = %ResetInfo
@onready var ways_box: VBoxContainer = %WaysBox
@onready var email_button: Button = %EmailWayButton
@onready var recovery_button: Button = %RecoveryWayButton
@onready var whatsapp_button: Button = %WhatsAppWayButton
@onready var sms_button: Button = %SmsWayButton
@onready var contact_label: Label = %ContactLabel
@onready var whatsapp_box: VBoxContainer = %WhatsAppBox
@onready var qr_code: QrCodeView = %WhatsAppQrCode
@onready var open_whatsapp_button: Button = %OpenWhatsAppButton
@onready var code_box: VBoxContainer = %CodeBox
@onready var code_field: MenuTextField = %CodeField
@onready var new_password_field: MenuTextField = %NewPasswordField
@onready var confirm_password_field: MenuTextField = %ConfirmPasswordField
@onready var change_button: Button = %ChangePasswordButton
@onready var resend_button: Button = %ResendButton
@onready var hint_label: Label = %NoCodeHint
@onready var name_box: VBoxContainer = %StudentNameBox
@onready var name_field: MenuTextField = %StudentNameField
@onready var name_button: Button = %StudentNameButton
@onready var email_box: VBoxContainer = %EmailCheckBox
@onready var keep_email_button: Button = %KeepEmailButton
@onready var remove_email_button: Button = %RemoveEmailButton
@onready var next_code_view: RecoveryCodeView = %NextRecoveryCode
@onready var error_label: Label = %ResetError
@onready var other_way_button: Button = %OtherWayButton
@onready var back_button: Button = %BackToLoginButton


func _ready() -> void:
	email_button.pressed.connect(_on_email_pressed)
	recovery_button.pressed.connect(_show_stage.bind(Stage.RECOVERY_CODE))
	whatsapp_button.pressed.connect(_show_stage.bind(Stage.WHATSAPP))
	open_whatsapp_button.pressed.connect(func() -> void: OS.shell_open(whatsapp_url))
	sms_button.pressed.connect(_on_sms_way_pressed)
	resend_button.pressed.connect(request_code)
	change_button.pressed.connect(_on_change_pressed)
	name_button.pressed.connect(_on_name_pressed)
	keep_email_button.pressed.connect(_on_email_answered.bind(true))
	remove_email_button.pressed.connect(_on_email_answered.bind(false))
	next_code_view.kept.connect(func() -> void: password_changed.emit("PASSWORD_CHANGED_SIGN_IN"))
	other_way_button.pressed.connect(_show_stage.bind(Stage.WAYS))
	back_button.pressed.connect(func() -> void: cancelled.emit())
	set_process(false)


func is_phone() -> bool:
	return PhoneNumbers.looks_like_phone(identifier)


## Starts over for `p_identifier`, a phone number typed in the country `p_region` ("" when
## it has its "+") or an email address, and asks the server what it offers a number.
func open_for(p_identifier: String, p_region: String = "") -> void:
	_opening += 1
	busy = false
	identifier = p_identifier.strip_edges()
	region = p_region
	whatsapp_url = ""
	contact_email = ""
	request_id = ""
	wrong_codes = 0
	answers = {}
	resend_wait = 0.0
	hint_wait = 0.0
	for field: MenuTextField in [code_field, new_password_field, confirm_password_field, name_field]:
		field.text = ""
	email_button.visible = not is_phone()
	email_button.disabled = false
	whatsapp_button.hide()
	sms_button.hide()
	sms_button.disabled = false
	name_button.disabled = false
	contact_label.hide()
	_show_stage(Stage.WAYS)
	show()
	if is_phone():
		await _ask_what_is_offered()


func _ask_what_is_offered() -> void:
	var opening: int = _opening
	busy = true
	var res: Dictionary = await AccountApi.api().reset_options(identifier, region, TranslationServer.get_locale())
	if not is_inside_tree() or opening != _opening:
		return
	busy = false
	var body: Dictionary = res.body if res.body is Dictionary else {}
	if res.code != 200:
		_show_error(message_for_request_failure(res.code as int, body))
		return
	take_options(body)


## Offers what the server has for this number's country.
func take_options(body: Dictionary) -> void:
	var whatsapp: Dictionary = body.whatsapp if body.get("whatsapp") is Dictionary else {}
	whatsapp_url = str(whatsapp.get("url", ""))
	# Handed to the system to open: nothing but a web link.
	if not whatsapp_url.begins_with("https://"):
		whatsapp_url = ""
	whatsapp_button.visible = not whatsapp_url.is_empty()
	sms_button.visible = body.get("sms") == true
	_take_contact(body)


func _take_contact(body: Dictionary) -> void:
	if body.get("contact_email") is String:
		contact_email = body.contact_email
	contact_label.text = tr("RESET_CONTACT").format({"email": contact_email})
	contact_label.visible = not contact_email.is_empty()


func _show_stage(new_stage: Stage) -> void:
	stage = new_stage
	# Before anything of the old step is hidden: a field that keeps the focus keeps the
	# keyboard up too.
	get_viewport().gui_release_focus()
	_show_error("")
	ways_box.visible = stage == Stage.WAYS
	whatsapp_box.visible = stage == Stage.WHATSAPP
	code_box.visible = stage in [Stage.SMS_CODE, Stage.RECOVERY_CODE]
	name_box.visible = stage == Stage.STUDENT_NAME
	email_box.visible = stage == Stage.EMAIL_CHECK
	next_code_view.visible = stage == Stage.NEXT_RECOVERY_CODE
	# With the code used up, there is nothing to go back to before it is written down.
	other_way_button.visible = not stage in [Stage.WAYS, Stage.NEXT_RECOVERY_CODE]
	back_button.visible = stage != Stage.NEXT_RECOVERY_CODE
	info_label.show()
	match stage:
		Stage.WAYS:
			info_label.text = "RESET_WAYS_INFO_PHONE" if is_phone() else "RESET_WAYS_INFO_EMAIL"
		Stage.WHATSAPP:
			info_label.text = "RESET_WHATSAPP_INFO"
			qr_code.text = whatsapp_url
		Stage.SMS_CODE:
			info_label.text = "RESET_CODE_SENT_INFO_SMS"
		Stage.RECOVERY_CODE:
			info_label.text = "RESET_RECOVERY_INFO"
		Stage.STUDENT_NAME:
			info_label.text = "RESET_STUDENT_NAME_INFO"
		Stage.NEXT_RECOVERY_CODE:
			info_label.text = "RESET_NEXT_CODE_INFO"
	if code_box.visible:
		var recovery: bool = stage == Stage.RECOVERY_CODE
		code_field.text = ""
		code_field.placeholder = "RECOVERY_CODE" if recovery else "RESET_CODE"
		code_field.keyboard_type = LineEdit.KEYBOARD_TYPE_DEFAULT if recovery else LineEdit.KEYBOARD_TYPE_NUMBER
		resend_button.visible = not recovery
	_refresh_waits()


func _show_error(message: String) -> void:
	error_label.text = message
	error_label.visible = not message.is_empty()
	if error_label.visible:
		_bring_into_view(error_label)


## The error is above the fields, and the button that brought it may be a scroll below.
func _bring_into_view(control: Control) -> void:
	var parent: Node = get_parent()
	while parent and not parent is ScrollContainer:
		parent = parent.get_parent()
	if parent == null:
		return
	# Once the label has its place.
	await get_tree().process_frame
	if control.is_visible_in_tree():
		(parent as ScrollContainer).ensure_control_visible(control)


# --- By email ----------------------------------------------------------------
func _on_email_pressed() -> void:
	if busy:
		return
	var opening: int = _opening
	busy = true
	_show_error("")
	var res: Dictionary = await AccountApi.api().reset_password(identifier)
	if not is_inside_tree() or opening != _opening:
		return
	busy = false
	if res.code != 200:
		Log.warn("PasswordResetPanel: The email reset failed with code %d" % res.code)
		_show_error("RESET_PASSWORD_FAILED")
		return
	# Asking again would only send another one.
	email_button.disabled = true
	info_label.text = "CHECK_YOUR_EMAIL"


# --- By SMS ------------------------------------------------------------------
## Back to the code already asked for, when there is one: asking again is refused for a
## minute, then uses up another of the few messages a number may get. The code's own
## screen has the button for a new one.
func _on_sms_way_pressed() -> void:
	if busy:
		return
	if request_id.is_empty():
		await request_code()
	else:
		_show_stage(Stage.SMS_CODE)


## Asks for a code by SMS, with the platform's attestation where the build has one.
## Asked again, the same code is sent.
func request_code() -> void:
	if busy:
		return
	var opening: int = _opening
	busy = true
	_show_error("")
	var attestation: Dictionary = await _attestation()
	var res: Dictionary = await AccountApi.api().request_reset_code(identifier, region, request_id, attestation)
	if not is_inside_tree() or opening != _opening:
		return
	busy = false
	var body: Dictionary = res.body if res.body is Dictionary else {}
	if res.code == 200:
		var new_id: String = str(body.get("request_id", ""))
		if new_id != request_id:
			# Another code, with all its tries.
			wrong_codes = 0
		request_id = new_id
		# What was answered went with the code before: the questions are asked again.
		answers.clear()
		resend_wait = maxf(float(body.get("retry_after", 60)), 0.0)
		hint_wait = HINT_SECONDS
		_show_stage(Stage.SMS_CODE)
		return
	_show_error(message_for_request_failure(res.code as int, body))
	if str(body.get("error_code", "")) == "SMS_NOT_AVAILABLE":
		sms_button.disabled = true
	if res.code == 429 and str(body.get("scope", "")) == "delay":
		resend_wait = maxf(float(body.get("retry_after", 60)), 0.0)
		_refresh_waits()


## The attestation to send, {} when the build has none (see AppAttestation: a stub
## until a native plugin exists, so every request goes without one today).
func _attestation() -> Dictionary:
	if not AppAttestation.is_available():
		return {}
	var api: Object = AccountApi.api()
	var challenge_res: Dictionary = await api.attestation_challenge()
	var challenge: String = str((challenge_res.body as Dictionary).get("challenge", "")) if challenge_res.body is Dictionary else ""
	if challenge_res.code != 200 or challenge.is_empty():
		return {}
	# The proof is bound to the number as the server stores it.
	var checked: Dictionary = await api.check_identifier(identifier, region)
	var e164: String = str((checked.body as Dictionary).get("identifier", "")) if checked.body is Dictionary else ""
	if checked.code != 200 or e164.is_empty():
		return {}
	var token: String = await AppAttestation.request_token(AppAttestation.binding_for(challenge, e164))
	if token.is_empty():
		return {}
	return {"platform": AppAttestation.platform(), "token": token, "challenge": challenge}


## What the screen says when the server offers nothing or sends no code. Never whether
## the number has an account: none of these answers depends on it.
static func message_for_request_failure(code: int, body: Dictionary) -> String:
	match str(body.get("error_code", "")):
		"RATE_LIMITED":
			if str(body.get("scope", "")) == "number":
				return "RESET_CODE_NUMBER_LIMIT"
			return TranslationServer.translate("RESET_CODE_RATE_LIMITED").format(
					{"minutes": ServerManagerClass.minutes_to_wait(body)})
		"TRY_LATER":
			return "RESET_CODE_TRY_LATER"
		"SMS_NOT_AVAILABLE":
			return "RESET_CODE_SMS_NOT_AVAILABLE"
		"INVALID_PHONE":
			return "PHONE_NUMBER_INVALID"
		"PHONE_NOT_MOBILE":
			return "PHONE_NOT_MOBILE"
	if code == 0:
		return "LOGIN_NETWORK_ERROR"
	return "LOGIN_SERVER_ERROR" if code >= 500 else "RESET_CODE_TRY_AGAIN"


func _process(delta: float) -> void:
	resend_wait = maxf(resend_wait - delta, 0.0)
	hint_wait = maxf(hint_wait - delta, 0.0)
	_refresh_waits()


func _refresh_waits() -> void:
	resend_button.disabled = resend_wait > 0.0
	resend_button.text = tr("RESEND_CODE_IN").format({"seconds": ceili(resend_wait)}) if resend_wait > 0.0 \
			else tr("RESEND_CODE")
	hint_label.visible = stage == Stage.SMS_CODE and hint_wait <= 0.0
	set_process(resend_wait > 0.0 or hint_wait > 0.0)


# --- The new password --------------------------------------------------------
func _on_change_pressed() -> void:
	if busy:
		return
	var problem: String = check_new_password(code_field.text, new_password_field.text,
			confirm_password_field.text, stage == Stage.RECOVERY_CODE)
	if not problem.is_empty():
		_show_error(problem)
		return
	if stage == Stage.RECOVERY_CODE:
		await _reset_with_recovery_code()
	else:
		await _reset_with_sms_code()


## What is wrong with what was typed before anything is sent, "" when nothing.
static func check_new_password(typed_code: String, password: String, confirmation: String,
		recovery: bool = false) -> String:
	if recovery:
		if not RecoveryCode.is_well_formed(typed_code):
			return "RECOVERY_CODE_SIXTEEN"
	else:
		var digits: String = typed_code.strip_edges()
		if digits.length() != 6 or not digits.is_valid_int():
			return "RESET_CODE_SIX_DIGITS"
	if password.length() < MIN_PASSWORD_LENGTH:
		return "PASSWORD_TOO_SHORT"
	if password != confirmation:
		return "IDENTIFIERS_DO_NOT_MATCH"
	return ""


func _reset_with_recovery_code() -> void:
	var opening: int = _opening
	busy = true
	_show_error("")
	var res: Dictionary = await AccountApi.api().reset_with_recovery_code(identifier, region,
			RecoveryCode.bare(code_field.text), new_password_field.text)
	if not is_inside_tree() or opening != _opening:
		return
	busy = false
	var body: Dictionary = res.body if res.body is Dictionary else {}
	if res.code == 200:
		var next_code: String = str(body.get("recovery_code", ""))
		if next_code.is_empty():
			password_changed.emit("PASSWORD_CHANGED_NO_RECOVERY_CODE")
			return
		_show_stage(Stage.NEXT_RECOVERY_CODE)
		next_code_view.show_code(next_code)
		return
	await _after_failure(res.code as int, body)


func _reset_with_sms_code() -> void:
	var opening: int = _opening
	busy = true
	_show_error("")
	var res: Dictionary = await AccountApi.api().reset_with_code(identifier, region, request_id,
			code_field.text.strip_edges(), new_password_field.text, answers)
	if not is_inside_tree() or opening != _opening:
		return
	busy = false
	var body: Dictionary = res.body if res.body is Dictionary else {}
	if res.code == 200:
		password_changed.emit("PASSWORD_CHANGED_NO_RECOVERY_CODE" if body.get("recovery_code_ended") == true
				else "PASSWORD_CHANGED_SIGN_IN")
		return
	if res.code == 403 and _ask_question(body):
		return
	if str(body.get("error_code", "")) == "INVALID_CODE":
		# From a question, back to where a code is typed.
		if stage != Stage.SMS_CODE:
			_show_stage(Stage.SMS_CODE)
		wrong_codes += 1
		if wrong_codes >= CODE_TRIES:
			# That code is dead: the next one asked for has to be a new one.
			request_id = ""
			wrong_codes = 0
	await _after_failure(res.code as int, body)


## An answer lost on the way may hide a password that did change, with the code used
## up: signing in with the new one tells.
func _after_failure(code: int, body: Dictionary) -> void:
	if code == 0 or code >= 500:
		var opening: int = _opening
		busy = true
		var signed_in: Dictionary = await AccountApi.api().login(identifier, new_password_field.text, region)
		if not is_inside_tree() or opening != _opening:
			return
		busy = false
		if signed_in.code == 200:
			Log.info("PasswordResetPanel: The password had changed though the answer was lost")
			password_changed.emit("PASSWORD_CHANGED_NO_RECOVERY_CODE")
			return
	_show_error(message_for_reset_failure(code, body))


static func message_for_reset_failure(code: int, body: Dictionary) -> String:
	match str(body.get("error_code", "")):
		"INVALID_CODE":
			return "RESET_CODE_INVALID"
		"INVALID_RECOVERY_CODE":
			return "RECOVERY_CODE_INVALID"
		"PASSWORD_TOO_SHORT":
			return "PASSWORD_TOO_SHORT"
		"RATE_LIMITED":
			return TranslationServer.translate("RESET_TRIES_LIMITED").format(
					{"minutes": ServerManagerClass.minutes_to_wait(body)})
		"INVALID_PHONE":
			return "PHONE_NUMBER_INVALID"
		"PHONE_NOT_MOBILE":
			return "PHONE_NOT_MOBILE"
		"INVALID_EMAIL":
			return "EMAIL_INVALID"
	return "LOGIN_NETWORK_ERROR" if code == 0 else "LOGIN_SERVER_ERROR"


# --- The server's questions --------------------------------------------------
## Asks what the server wants to know before it changes the password, now that the
## code was right. False when `body` asks nothing this screen knows.
func _ask_question(body: Dictionary) -> bool:
	match str(body.get("error_code", "")):
		"STUDENT_NAME_REQUIRED":
			_show_stage(Stage.STUDENT_NAME)
		"WRONG_STUDENT_NAME":
			# Never sent again by itself: each one sent uses up a try.
			answers.erase("student_name")
			_show_stage(Stage.STUDENT_NAME)
			_show_error(tr("RESET_WRONG_STUDENT_NAME").format({"tries": int(body.get("tries_left", 0))}))
		"STUDENT_NAME_LOCKED":
			answers.erase("student_name")
			_take_contact(body)
			_show_stage(Stage.STUDENT_NAME)
			name_button.disabled = true
			_show_error(tr("RESET_STUDENT_NAME_LOCKED").format({"email": contact_email}))
		"EMAIL_TO_CONFIRM":
			_show_stage(Stage.EMAIL_CHECK)
			info_label.text = tr("RESET_EMAIL_CHECK_INFO").format({"email": str(body.get("email", ""))})
		_:
			return false
	return true


func _on_name_pressed() -> void:
	if busy:
		return
	var typed: String = name_field.text.strip_edges()
	if typed.is_empty():
		_show_error("RESET_STUDENT_NAME_INFO")
		return
	answers["student_name"] = typed
	await _reset_with_sms_code()


func _on_email_answered(keep: bool) -> void:
	if busy:
		return
	answers["keep_email"] = keep
	await _reset_with_sms_code()
