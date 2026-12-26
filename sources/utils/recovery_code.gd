class_name RecoveryCode
extends RefCounted
## The account's recovery code: 16 characters, shown once in groups of four. The
## server reads it whatever its case, spaces and hyphens, and takes O for 0, I and L
## for 1; only its shape is checked here.

const LENGTH: int = 16


## `typed` without what the server ignores.
static func bare(typed: String) -> String:
	var kept: String = ""
	for character: String in typed.to_upper():
		if not character in " -\t\n":
			kept += character
	return kept


static func is_well_formed(typed: String) -> bool:
	var code: String = bare(typed)
	if code.length() != LENGTH:
		return false
	for character: String in code:
		# The alphabet has no U, so that no word is spelt by accident.
		if not character in "0123456789ABCDEFGHIJKLMNOPQRSTVWXYZ":
			return false
	return true
