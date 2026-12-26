class_name PhoneConfirmationCard
extends PanelContainer
## Confirms that the account's phone number is really the user's: a message sent to us
## on WhatsApp from that number, with a code the server wrote. Never required; it tells
## of a mistyped number before the day the password is forgotten.
##
## The card is there only for an account with a number, on a server that can confirm it.

## Seconds between two looks at whether the message arrived, while the link is shown.
const POLL_SECONDS: float = 10.0

## The link that opens WhatsApp on the message, "" when none is shown.
var url: String = ""
## Seconds the link still works.
var link_left: float = 0.0
var _busy: bool = false

@onready var info_label: Label = %ConfirmPhoneInfoLabel
@onready var confirm_button: Button = %ConfirmPhoneButton
@onready var link_box: Control = %ConfirmPhoneLinkBox
@onready var qr_code: QrCodeView = %ConfirmPhoneQrCode
@onready var open_button: Button = %ConfirmPhoneOpenButton
@onready var message_label: Label = %ConfirmPhoneMessageLabel
@onready var poll_timer: Timer = %ConfirmPhonePollTimer


func _ready() -> void:
	confirm_button.pressed.connect(_on_confirm_phone_pressed)
	open_button.pressed.connect(func() -> void: OS.shell_open(url))
	poll_timer.wait_time = POLL_SECONDS
	poll_timer.timeout.connect(_on_poll_timeout)
	hide()


func _notification(what: int) -> void:
	# Back from WhatsApp, on the phone itself.
	if what == NOTIFICATION_APPLICATION_FOCUS_IN and is_node_ready() and not url.is_empty():
		_look_again()


## Asks the server whether the number is confirmed, and shows the card if it is of use.
func refresh() -> void:
	close()
	var settings: TeacherSettings = UserDataManager.teacher_settings
	if settings == null or settings.phone.is_empty():
		hide()
		return
	var res: Dictionary = await AccountApi.api().phone_confirmation_status()
	if not is_inside_tree():
		return
	var body: Dictionary = res.body if res.get("body") is Dictionary else {}
	if int(res.get("code", 0)) != 200:
		Log.info("PhoneConfirmationCard: Could not tell whether the number is confirmed (code %d)" % int(res.get("code", 0)))
		hide()
		return
	_show_confirmed(body.get("confirmed") == true)
	show()


## Takes the link away with the page.
func close() -> void:
	url = ""
	link_left = 0.0
	poll_timer.stop()
	link_box.hide()
	message_label.hide()


func _show_confirmed(confirmed: bool) -> void:
	info_label.text = "CONFIRM_PHONE_DONE" if confirmed else "CONFIRM_PHONE_INFO"
	confirm_button.visible = not confirmed
	if confirmed:
		close()


func _on_confirm_phone_pressed() -> void:
	if _busy:
		return
	_busy = true
	confirm_button.disabled = true
	message_label.hide()
	var res: Dictionary = await AccountApi.api().confirm_phone(TranslationServer.get_locale())
	if not is_inside_tree():
		return
	_busy = false
	confirm_button.disabled = false
	var code: int = int(res.get("code", 0))
	var body: Dictionary = res.body if res.get("body") is Dictionary else {}
	if code != 200:
		Log.info("PhoneConfirmationCard: No link to confirm the number (code %d)" % code)
		_say(TranslationServer.translate("CONFIRM_PHONE_LATER") if code in [409, 503]
				else TranslationServer.translate(Research.failure_message(code, body)))
		return
	if body.get("confirmed") == true:
		_show_confirmed(true)
		return
	show_link(str(body.get("url", "")), float(body.get("expires_in", 900)))


## Shows the message to send, as a button and as a QR code for the phone.
func show_link(link: String, seconds: float) -> void:
	# Handed to the system to open: nothing but a web link. And a page closed while
	# the answer was on its way has no use for it.
	if not link.begins_with("https://") or not is_visible_in_tree():
		return
	url = link
	link_left = seconds
	qr_code.text = link
	confirm_button.hide()
	link_box.show()
	poll_timer.start()


func _on_poll_timeout() -> void:
	link_left -= POLL_SECONDS
	if link_left <= 0.0 or not is_visible_in_tree():
		close()
		confirm_button.show()
		return
	await _look_again()


func _look_again() -> void:
	if _busy:
		return
	_busy = true
	var res: Dictionary = await AccountApi.api().phone_confirmation_status()
	if not is_inside_tree():
		return
	_busy = false
	if int(res.get("code", 0)) == 200 and res.get("body") is Dictionary and (res.body as Dictionary).get("confirmed") == true:
		Log.info("PhoneConfirmationCard: The number is confirmed")
		_show_confirmed(true)


func _say(text: String) -> void:
	message_label.text = text
	message_label.show()
