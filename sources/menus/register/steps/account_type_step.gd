@tool
extends Step

## Whether the question offers a researcher's account next to the two kinds of
## educator. Off when a guest is being registered: a guest has students, and a
## researcher never does.
@export var offer_researcher: bool = true

@onready var type: OptionButton = %TypeSelect


func _ready() -> void:
	super()
	type.clear()
	# In the order of TeacherSettings.AccountKind, which the binder reads and writes.
	type.add_item("TEACHER", TeacherSettings.AccountKind.TEACHER)
	type.add_item("PARENT", TeacherSettings.AccountKind.PARENT)
	if offer_researcher:
		type.add_item("RESEARCHER", TeacherSettings.AccountKind.RESEARCHER)
	# add_item selects the first entry it adds, which would replace the
	# placeholder with an answer the user has not given. on_enter picks the
	# saved one straight after, so nothing is lost by clearing it here.
	type.selected = -1
	type.text = "ACCOUNT_TYPE"
	Log.trace("Register/AccountTypeStep: options initialized")


func _on_next() -> bool:
	var register_data: TeacherSettings = data as TeacherSettings
	if register_data:
		if not offer_researcher and register_data.is_researcher():
			# Not on offer, so not an answer the question could have given.
			register_data.account_kind = TeacherSettings.AccountKind.TEACHER
		if register_data.is_researcher():
			Log.info("Register/AccountTypeStep: selected a researcher account")
			return true
		if register_data.account_type == TeacherSettings.AccountType.PARENT:
			register_data.education_method = TeacherSettings.EducationMethod.APP_ONLY
		Log.info("Register/AccountTypeStep: selected account type = %s" % TeacherSettings.AccountType.keys()[register_data.account_type])
	else:
		Log.warn("Register/AccountTypeStep: cannot continue because TeacherSettings data is missing")
		return false
	return true
