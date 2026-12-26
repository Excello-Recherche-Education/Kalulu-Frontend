@tool
class_name CredentialsStep
extends Step
## What the account will sign in with: an email address or a mobile phone number,
## typed twice against typos -- nothing is verified at registration. The password
## has a step of its own after this one.
##
## The server normalises the identifier and alone says whether it will do
## (/check_identifier): this step checks its shape, then shows the server's answer
## under the field. A phone number typed without its "+" is read in the country
## picked above it.
##
## A phone number is offered only while the server lets accounts be made with one
## (/health): the step starts on the email alone and adds the choice when the answer
## comes, without touching what is being typed.

enum Kind {
	EMAIL,
	PHONE,
}

## Whether the server lets accounts be made with a phone number, as it last said. No
## until it does.
var _phone_open: bool = false

@onready var kind_toggle: SegmentedToggle = %KindToggle
@onready var country_field: PhoneCountryField = %CountryField
@onready var identifier_field: LineEdit = %IdentifierField
@onready var identifier_confirm_field: LineEdit = %IdentifierConfirmField
@onready var identifier_field_error: Label = %IdentifierFieldError
@onready var api_identifier_field_error: Label = %APIIdentifierFieldError


func _ready() -> void:
	super()
	if Engine.is_editor_hint():
		return
	kind_toggle.selection_changed.connect(_on_kind_changed)


func on_enter() -> void:
	super()
	var settings: TeacherSettings = data as TeacherSettings
	# Back on this step: what was typed is still there, in both fields.
	var kind: Kind = Kind.PHONE if not settings.phone.is_empty() and settings.email.is_empty() else Kind.EMAIL
	kind_toggle.set_selected_silently(kind)
	_show_kind(kind)
	identifier_field.text = settings.phone if kind == Kind.PHONE else settings.email
	identifier_confirm_field.text = identifier_field.text
	if kind == Kind.PHONE:
		country_field.select_region(settings.phone_region)
	_offer_kinds()
	_ask_whether_phone_is_open()


func _ask_whether_phone_is_open() -> void:
	_phone_open = await AccountApi.api().phone_accounts_open()
	if is_inside_tree():
		_offer_kinds()


## Shows the choice between an email and a phone number, or the email alone. A phone
## number already chosen keeps the choice on screen, so it can be left.
func _offer_kinds() -> void:
	kind_toggle.visible = _phone_open or current_kind() == Kind.PHONE


func current_kind() -> Kind:
	return Kind.PHONE if kind_toggle.selected == Kind.PHONE else Kind.EMAIL


func _on_kind_changed(index: int) -> void:
	identifier_field.text = ""
	identifier_confirm_field.text = ""
	_show_kind(index as Kind)


## Turns the two fields into an email's or a phone number's.
func _show_kind(kind: Kind) -> void:
	var phone: bool = kind == Kind.PHONE
	country_field.visible = phone
	identifier_field.placeholder_text = "PHONE_NUMBER" if phone else "EMAIL"
	identifier_confirm_field.placeholder_text = "CONFIRM_PHONE_NUMBER" if phone else "CONFIRM_EMAIL"
	for field: LineEdit in [identifier_field, identifier_confirm_field]:
		field.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_PHONE if phone else LineEdit.KEYBOARD_TYPE_EMAIL_ADDRESS
	var rule: IdentifierRule = _identifier_rule()
	if rule:
		rule.mode = IdentifierRule.Mode.PHONE if phone else IdentifierRule.Mode.EMAIL
	identifier_field_error.hide()
	api_identifier_field_error.hide()


func _identifier_rule() -> IdentifierRule:
	for child: Node in identifier_field.get_children():
		if child is ControlValidator:
			for rule: ValidatorRule in (child as ControlValidator).validator.rules:
				if rule is IdentifierRule:
					return rule as IdentifierRule
	return null


## Whether the server's answer is about this identifier, or about getting to the server.
##
## 400 is the only one the backend uses for the identifier itself -- malformed, or,
## for a phone, not a mobile. Every other answer, and every non-answer, says nothing
## about it, and they all used to end up under the field as "already used": a blocked
## network sent teachers off to invent a second address, and a third, each failing the
## same way. That an identifier is taken comes in a 200 (`available: false`).
static func is_about_the_address(code: int) -> bool:
	return code == 400


## The message under the field for a 400 from /check_identifier, by its error_code.
static func message_for_refusal(body: Dictionary, kind: Kind) -> String:
	match str(body.get("error_code", "")):
		"PHONE_NOT_MOBILE":
			return "PHONE_NOT_MOBILE"
		"INVALID_PHONE":
			return "PHONE_NUMBER_INVALID"
		"INVALID_EMAIL":
			return "EMAIL_INVALID"
	return "PHONE_NUMBER_INVALID" if kind == Kind.PHONE else "EMAIL_INVALID"


## The region sent with a number: the country picked, unless the number carries its own.
func region_for(typed: String) -> String:
	if current_kind() != Kind.PHONE or not PhoneNumbers.needs_region(typed):
		return ""
	return country_field.get_region()


func _on_validate_button_pressed() -> void:
	api_identifier_field_error.hide()
	var kind: Kind = current_kind()

	if not form_validator.validate():
		Log.warn("CredentialsStep: Validation failed (" + str(self) + "). Validator messages = %s" % form_validator.get_messages())
		return
	var typed: String = identifier_field.text.strip_edges()
	if kind == Kind.PHONE and PhoneNumbers.needs_region(typed) and country_field.get_region() == PhoneNumbers.OTHER_REGION:
		# "Other country" can only be read from the number itself.
		_show_api_error("PHONE_NEEDS_COUNTRY_CODE")
		return

	var region: String = region_for(typed)
	var res: Dictionary = await ServerManager.check_identifier(typed, region)
	var body: Dictionary = res.body if res.body is Dictionary else {}
	if is_about_the_address(res.code as int):
		# Malformed, or not a mobile: the field's own problem.
		_show_api_error(message_for_refusal(body, kind))
		return
	if res.code == 429:
		_show_api_error(tr("IDENTIFIER_CHECK_RATE_LIMITED").format({"minutes": ServerManagerClass.minutes_to_wait(body)}))
		return
	if res.code != 200 or not (body.get("identifier") is String):
		# Anything else is the network or the server, and neither says a word about
		# this identifier. Claiming it was already used -- which is what every non-200
		# used to do here -- sends the teacher off to invent a second one, and a third,
		# each failing the same way.
		Log.warn("CredentialsStep: Could not check the identifier, code %d" % res.code)
		request_failed.emit(res.code as int)
		return

	var normalized: String = body.identifier
	if body.get("available") == false:
		if _is_this_guests_own(normalized):
			# Taken by this guest's own registration, whose answer was lost: let it
			# through, so the submit can sign in to it and join the guest to it.
			Log.info("CredentialsStep: %s is the identifier this guest was being registered under" % Log.mask_identifier(normalized))
		else:
			_show_api_error("USED_EMAIL_ADDRESS" if kind == Kind.EMAIL else "USED_PHONE_NUMBER")
			return

	# What the server will store, and what the recap shows.
	var settings: TeacherSettings = data as TeacherSettings
	if kind == Kind.EMAIL:
		settings.email = normalized
		settings.phone = ""
		settings.phone_region = ""
		settings.phone_display = ""
	else:
		settings.email = ""
		settings.phone = normalized
		settings.phone_region = region
		settings.phone_display = str(body.get("display", normalized))

	if _on_next():
		next.emit(self)


func _show_api_error(message: String) -> void:
	api_identifier_field_error.text = message
	api_identifier_field_error.show()


## Whether `identifier` is the one the guest signed in here was last sent off under.
static func _is_this_guests_own(identifier: String) -> bool:
	return UserDataManager.is_guest() and not identifier.is_empty() \
			and UserDataManager.teacher_settings.registering_as == identifier
