@tool
class_name IdentifierRule
extends ValidatorRule
## What an account signs in with: an email address, a phone number, or either. Only
## the shape: the server normalises it and decides. Empty passes, for RequiredRule
## to report.
##
## With `confirm_control_path` it also checks that the identifier was typed the same
## twice, as a registration asks: nothing is verified once the account exists, so a
## typo would leave it with an address or a number nobody can be reached at. Two
## typings of one phone number match whatever their spaces and dashes.

enum Mode {
	## An email address or a phone number: the sign-in field.
	ANY,
	EMAIL,
	PHONE,
}

@export var mode: Mode = Mode.ANY
## The field the identifier is typed again in, relative to the ControlValidator node
## (as ConfirmRule's), or empty for none.
@export_node_path("Control") var confirm_control_path: NodePath
@export var mismatch_message: String = "IDENTIFIERS_DO_NOT_MATCH"


func _init() -> void:
	fail_message = "IDENTIFIER_INVALID"


func apply(control: Control, value: Variant) -> RuleResult:
	var result: RuleResult = RuleResult.new()
	result.passed = true
	if not (value is String):
		result.passed = false
		result.message = fail_message
		return result
	var text: String = (value as String).strip_edges()
	if text.is_empty():
		return result
	if not is_well_formed(text, mode):
		result.passed = false
		result.message = message_for(mode)
		return result
	if not confirm_control_path.is_empty() and control.get_child_count() > 0:
		var confirm: LineEdit = control.get_child(0).get_node_or_null(confirm_control_path) as LineEdit
		if confirm and not same_identifier(text, confirm.text, mode):
			result.passed = false
			result.message = mismatch_message
	return result


static func is_well_formed(text: String, rule_mode: Mode) -> bool:
	match rule_mode:
		Mode.EMAIL:
			return ValidatorFunctions.email(text)
		Mode.PHONE:
			return PhoneNumbers.is_plausible(text)
	return ValidatorFunctions.email(text) or PhoneNumbers.looks_like_phone(text)


static func message_for(rule_mode: Mode) -> String:
	match rule_mode:
		Mode.EMAIL:
			return "EMAIL_INVALID"
		Mode.PHONE:
			return "PHONE_NUMBER_INVALID"
	return "IDENTIFIER_INVALID"


## Whether two typings name the same identifier: an email whatever its case, a
## phone number whatever its separators.
static func same_identifier(first: String, second: String, rule_mode: Mode) -> bool:
	if rule_mode == Mode.PHONE:
		return PhoneNumbers.same_number(first, second)
	return first.strip_edges().to_lower() == second.strip_edges().to_lower()
