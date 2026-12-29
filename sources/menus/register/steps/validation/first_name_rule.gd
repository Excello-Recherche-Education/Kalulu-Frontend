@tool
class_name FirstNameRule
extends ValidatorRule
## A child's first name: letters of any alphabet, accents included, with the spaces,
## hyphens and apostrophes a name may hold ("Zoé", "Jean-Luc", "D'Angelo"). Empty
## passes, for RequiredRule to refuse.
##
## Not the add-on's AlphaRule, which knows a to z only and refused every one of these.

const PATTERN: String = "^[\\p{L}\\p{M}][\\p{L}\\p{M} '’-]*$"


func _init() -> void:
	fail_message = "PLAYER_NAME_LETTERS"


func apply(_control: Control, value: Variant) -> RuleResult:
	var result: RuleResult = RuleResult.new()
	result.passed = value is String and is_first_name(value as String)
	if not result.passed:
		result.message = fail_message
	return result


static func is_first_name(text: String) -> bool:
	var typed: String = text.strip_edges()
	return typed.is_empty() or RegEx.create_from_string(PATTERN).search(typed) != null
