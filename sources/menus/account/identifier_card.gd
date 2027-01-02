class_name IdentifierCard
extends PanelContainer
## What the account signs in with -- its email address, its mobile number, or both --
## and the form that changes one of them (/change_identifier): the right of
## rectification for the identifier.
##
## The new email or number is typed twice, as at registration: nothing is verified, so
## a typo would leave the account with an address nobody can be reached at. The
## password is asked again, so whoever holds a signed-in device cannot take the
## account over. The server normalises the value and alone decides; the form checks
## its shape only. On success the account on this device takes the server's values.
##
## A phone number is offered only while the server lets accounts take one (/health):
## until it says so, the card speaks of the email alone. The number an account already
## has is always shown.

## The account's identifier changed, and this device has the new one.
signal identifier_changed()

enum Kind {
	EMAIL,
	PHONE,
}

var _busy: bool = false
## Whether the server lets accounts take a phone number, as it last said. No until it
## does.
var _phone_open: bool = false
## The number as people write it, from the server's last answer, for the number it
## was given for.
var _display_phone: String = ""
var _display_phone_of: String = ""

@onready var email_label: Label = %CurrentEmailLabel
@onready var phone_label: Label = %CurrentPhoneLabel
@onready var change_button: Button = %ChangeIdentifierButton
@onready var result_label: Label = %IdentifierResultLabel
@onready var form: Control = %IdentifierForm
@onready var form_info_label: Label = %IdentifierFormInfo
@onready var kind_toggle: SegmentedToggle = %IdentifierKindToggle
@onready var country_field: PhoneCountryField = %IdentifierCountryField
@onready var new_field: LineEdit = %NewIdentifierField
@onready var confirm_field: LineEdit = %ConfirmIdentifierField
@onready var password_field: LineEdit = %IdentifierPasswordField
@onready var error_label: Label = %IdentifierErrorLabel
@onready var save_button: Button = %SaveIdentifierButton


func _ready() -> void:
	kind_toggle.selection_changed.connect(_on_kind_changed)
	form.hide()
	result_label.hide()
	error_label.hide()
	show_identifiers(UserDataManager.teacher_settings)
	visibility_changed.connect(_ask_whether_phone_is_open)
	_ask_whether_phone_is_open()


## Asked each time the page the card is on opens.
func _ask_whether_phone_is_open() -> void:
	if not is_visible_in_tree():
		return
	_phone_open = await AccountApi.api().phone_accounts_open()
	if is_inside_tree():
		show_identifiers(UserDataManager.teacher_settings)


## Offers the choice between an email and a phone number, or speaks of the email alone.
## Never changes the kind chosen: the answer can come while something is being typed,
## and a phone number already chosen keeps the choice on screen, so it can be left.
func _offer_kinds() -> void:
	kind_toggle.visible = _phone_open or current_kind() == Kind.PHONE
	change_button.text = "IDENTIFIER_CHANGE" if _phone_open else "IDENTIFIER_CHANGE_EMAIL"
	form_info_label.text = "IDENTIFIER_CHANGE_INFO" if kind_toggle.visible else "IDENTIFIER_CHANGE_EMAIL_INFO"


## Writes what `settings` signs in with. `display_phone` is the number as people
## write it, when the server gave it; the stored form (E.164) otherwise.
func show_identifiers(settings: TeacherSettings, display_phone: String = "") -> void:
	var email: String = settings.email if settings else ""
	var phone: String = settings.phone if settings else ""
	if not display_phone.is_empty():
		_display_phone = display_phone
		_display_phone_of = phone
	elif phone == _display_phone_of:
		display_phone = _display_phone
	email_label.text = TranslationServer.translate("IDENTIFIER_NO_EMAIL") if email.is_empty() \
			else TranslationServer.translate("IDENTIFIER_CURRENT_EMAIL").format({"email": email})
	phone_label.text = TranslationServer.translate("IDENTIFIER_NO_PHONE") if phone.is_empty() \
			else TranslationServer.translate("IDENTIFIER_CURRENT_PHONE").format(
					{"phone": display_phone if not display_phone.is_empty() else phone})
	phone_label.visible = _phone_open or not phone.is_empty()
	_offer_kinds()


func current_kind() -> Kind:
	return Kind.PHONE if kind_toggle.selected == Kind.PHONE else Kind.EMAIL


func _on_change_identifier_button_pressed() -> void:
	result_label.hide()
	error_label.hide()
	var settings: TeacherSettings = UserDataManager.teacher_settings
	# The one the account signs in with by default: its email, unless it has none.
	var kind: Kind = Kind.PHONE if _phone_open and settings and settings.email.is_empty() else Kind.EMAIL
	kind_toggle.set_selected_silently(kind)
	_show_kind(kind)
	_offer_kinds()
	password_field.text = ""
	change_button.hide()
	form.show()


func _on_cancel_identifier_button_pressed() -> void:
	_close_form()


func _close_form() -> void:
	form.hide()
	new_field.text = ""
	confirm_field.text = ""
	password_field.text = ""
	change_button.show()


func _on_kind_changed(index: int) -> void:
	_show_kind(index as Kind)


## Turns the two fields into an email's or a phone number's.
func _show_kind(kind: Kind) -> void:
	var phone: bool = kind == Kind.PHONE
	country_field.visible = phone
	new_field.text = ""
	confirm_field.text = ""
	new_field.placeholder_text = "IDENTIFIER_NEW_PHONE" if phone else "IDENTIFIER_NEW_EMAIL"
	confirm_field.placeholder_text = "CONFIRM_PHONE_NUMBER" if phone else "CONFIRM_EMAIL"
	for field: LineEdit in [new_field, confirm_field]:
		field.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_PHONE if phone else LineEdit.KEYBOARD_TYPE_EMAIL_ADDRESS
	error_label.hide()


## What is wrong with the form before anything is sent, as a translation key; "" for
## nothing. The shape only: the server decides the rest.
func form_problem() -> String:
	var kind: Kind = current_kind()
	var mode: IdentifierRule.Mode = IdentifierRule.Mode.PHONE if kind == Kind.PHONE else IdentifierRule.Mode.EMAIL
	var typed: String = new_field.text.strip_edges()
	if typed.is_empty():
		return "IDENTIFIER_NEW_REQUIRED" if kind_toggle.visible else "IDENTIFIER_NEW_EMAIL_REQUIRED"
	if not IdentifierRule.is_well_formed(typed, mode):
		return IdentifierRule.message_for(mode)
	if not IdentifierRule.same_identifier(typed, confirm_field.text, mode):
		return "IDENTIFIERS_DO_NOT_MATCH"
	if kind == Kind.PHONE and PhoneNumbers.needs_region(typed) and country_field.get_region() == PhoneNumbers.OTHER_REGION:
		return "PHONE_NEEDS_COUNTRY_CODE"
	if password_field.text.is_empty():
		return "IDENTIFIER_PASSWORD_REQUIRED"
	return ""


## The body /change_identifier reads for what the form holds.
func request_body() -> Dictionary:
	var typed: String = new_field.text.strip_edges()
	var body: Dictionary = {"password": password_field.text}
	if current_kind() == Kind.PHONE:
		body["phone"] = typed
		if PhoneNumbers.needs_region(typed):
			body["phone_region"] = country_field.get_region()
	else:
		body["email"] = typed
	return body


func _on_save_identifier_button_pressed() -> void:
	if _busy:
		return
	var problem: String = form_problem()
	if not problem.is_empty():
		_show_error(tr(problem))
		return
	_busy = true
	save_button.disabled = true
	error_label.hide()
	var res: Dictionary = await AccountApi.api().change_identifier(request_body())
	if not is_inside_tree():
		return
	_busy = false
	save_button.disabled = false
	password_field.text = ""
	var code: int = int(res.get("code", 0))
	var body: Dictionary = res.body if res.get("body") is Dictionary else {}
	if code == 200:
		_take_identifiers(body)
		return
	Log.info("IdentifierCard: The identifier was not changed (code %d, %s)" % [code, str(body.get("error_code", ""))])
	_show_error(refusal(code, body, current_kind()))


## Keeps the server's answer as the account's identity on this device, and says so.
func _take_identifiers(body: Dictionary) -> void:
	var settings: TeacherSettings = UserDataManager.teacher_settings
	if settings:
		settings.email = body.email if body.get("email") is String else ""
		settings.phone = body.phone if body.get("phone") is String else ""
		if body.get("last_modified") is String:
			settings.take_server_time(body.last_modified as String)
		UserDataManager.save_teacher_settings()
	Log.info("IdentifierCard: The account's identifier was changed")
	_close_form()
	show_identifiers(settings, str(body.get("display_phone", "")) if body.get("display_phone") is String else "")
	result_label.text = tr("IDENTIFIER_CHANGED")
	result_label.show()
	identifier_changed.emit()


## What to say when the server did not change the identifier. Translated already,
## since some carry a number of minutes.
static func refusal(code: int, body: Dictionary, kind: Kind) -> String:
	var about_the_identifier: String = identifier_refusal(body, kind == Kind.PHONE)
	if not about_the_identifier.is_empty():
		return about_the_identifier
	match str(body.get("error_code", "")):
		"WRONG_PASSWORD":
			return TranslationServer.translate("IDENTIFIER_WRONG_PASSWORD")
		"MISSING_PASSWORD":
			return TranslationServer.translate("IDENTIFIER_PASSWORD_REQUIRED")
		"TOO_MANY_ATTEMPTS":
			return TranslationServer.translate("LOGIN_TOO_MANY_ATTEMPTS").format(
					{"minutes": ServerManagerClass.minutes_to_wait(body)})
		"RATE_LIMITED":
			return TranslationServer.translate("IDENTIFIER_CHANGE_LIMIT").format({"wait": Research.wait_text(body)})
		"APP_VERSION_REQUIRED":
			return TranslationServer.translate("IDENTIFIER_UPDATE_REQUIRED")
	return TranslationServer.translate(Research.failure_message(code, body))


## What to say when the server refused an email or a phone number -- invalid, not a
## mobile, a phone number while accounts cannot have one, or another account's, by the `field` it names (`phone_by_default` when it
## names none) -- wherever one is typed: here, and at registration. Translated; ""
## for a refusal about something else.
static func identifier_refusal(body: Dictionary, phone_by_default: bool) -> String:
	match str(body.get("error_code", "")):
		"INVALID_EMAIL":
			return TranslationServer.translate("EMAIL_INVALID")
		"INVALID_PHONE":
			return TranslationServer.translate("PHONE_NUMBER_INVALID")
		"PHONE_NOT_MOBILE":
			return TranslationServer.translate("PHONE_NOT_MOBILE")
		"PHONE_ACCOUNTS_CLOSED":
			return TranslationServer.translate("PHONE_ACCOUNTS_CLOSED")
		"IDENTIFIER_TAKEN":
			var phone: bool = str(body.get("field", "")) == "phone" if body.has("field") else phone_by_default
			return TranslationServer.translate("USED_PHONE_NUMBER" if phone else "USED_EMAIL_ADDRESS")
	return ""


func _show_error(text: String) -> void:
	error_label.text = text
	error_label.show()
