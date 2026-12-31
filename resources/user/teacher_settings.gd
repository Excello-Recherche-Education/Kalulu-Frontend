class_name TeacherSettings
extends Resource

enum AccountType {
	TEACHER,
	PARENT
}
enum EducationMethod {
	APP_ONLY,
	COMPLETE
}
## What the account is to the server (`users.role`). An educator -- a teacher or a
## parent, told apart by account_type -- has students; a researcher has none, never
## plays, and reads educators' data only through the research export, for the
## educators who accepted.
enum Role {
	EDUCATOR,
	RESEARCHER,
}
## What the registration's account type question offers, in this order: the two
## kinds of educator, then a researcher. Not account_type: a researcher has none.
enum AccountKind {
	TEACHER,
	PARENT,
	RESEARCHER,
}

## What get_new_code answers when every code is taken. Not a usable code, so a
## caller must check for it rather than storing it on a student.
const NO_CODE_AVAILABLE: int = -1
## How the server writes each role, in /login, /register and /get_user_data.
const ROLE_NAMES: Dictionary[Role, String] = {
	Role.EDUCATOR: "educator",
	Role.RESEARCHER: "researcher",
}
const AVAILABLE_CODES: Array[int] = [123, 124, 125, 126, 132, 134, 135, 136, 142, 143, 145, 146, 152, 153, 154, 213, 214, 215, 216, 231, 234, 235, 236, 241, 243, 245, 246, 251, 253, 254, 321, 324, 325, 326, 312, 314, 315, 316, 342, 341, 345, 346, 352, 351, 354, 423, 421, 425, 426, 432, 431, 435, 436, 412, 413, 415, 416, 452, 453, 451, 523, 524, 521, 526, 532, 534, 531, 536, 542, 543, 541, 546, 512, 513, 514, 623, 624, 625, 621, 632, 634, 635, 631, 642, 643, 645, 641, 652, 653, 654]

@export var account_type: AccountType
## The server's: read from every answer that carries it, never sent by the
## synchronization. An account saved before roles existed is an educator, which is
## what every one of them is.
@export var role: Role = Role.EDUCATOR
## A researcher's name and institution as they declared them at registration: what
## an educator is shown before accepting or refusing their request. Never verified.
## Empty on an educator.
@export var display_name: String = ""
@export var institution: String = ""
## The version of the researcher terms this researcher accepted, and the version the
## server has in force. When they differ the researcher accepts the current terms
## before anything else (ResearchTerms). Empty on an educator.
@export var researcher_terms_version: String = ""
@export var researcher_terms_current: String = ""
## How many research requests wait for this account's answer, as the server last said
## (/research_shares): the badge on the settings button. Kept on disk so the badge
## shows on the next launch, before anything has been asked.
@export var research_pending_count: int = 0
## The researchers' changes of name or institution (`previous` in /research_shares) this
## educator has seen on this device, as Research.renames() gives them: by share, a
## fingerprint of the values seen, so a second change is new again. The server keeps no
## "seen" flag, so this lives here and nowhere else.
@export var research_renames_seen: Dictionary[int, String] = {}
## How many such changes are not seen yet: counted in the badge with the requests, and
## kept on disk for the same reason.
@export var research_renames_unseen_count: int = 0
## The newest withdrawal (`withdrawals` in /research_shares) this researcher marked as
## read on this device: the ones after it are new. The server keeps no "seen" flag,
## so this lives here and nowhere else. "" before any.
@export var research_withdrawals_seen_at: String = ""
## The account's consent records as the server last gave them (`consents` in /login,
## /register, /get_user_data and /accept_terms): for the terms of use and the privacy
## policy, the version accepted and when, the version in force, whether it is up to
## date; and `required`, true while either is not. {} from a server without them.
@export var consents: Dictionary = {}
@export var education_method: EducationMethod
## A teaching method was chosen here and the server has not been sent it yet: it is
## kept over the one the server's answers carry, until a synchronization has sent it.
@export var education_method_to_send: bool = false
## int (device): Array[StudentData]
@export var students: Dictionary[int, Array] = {}:
	set(value):
		students = value
		# A 3.x app could store a device's list without its type, and every
		# loop on `Array[StudentData]` then stops on it: no student is found any more.
		for device: int in students:
			if students[device].get_typed_script() != StudentData:
				var typed: Array[StudentData] = []
				typed.assign(students[device])
				students[device] = typed
## The account's email address, "" for an account that signs in by phone only.
@export var email: String
## The account's mobile number in international form (E.164, "+33612345678"), as the
## server normalised and stores it; "" for an account with no phone.
@export var phone: String = ""
## The account's ID on the server, which names its folder on this device
## (UserDataManager.account_folder_name). 0 until the server has said it, for an
## account saved by a 3.x version, which named the folder after the email.
@export var account_id: int = 0
## The access token: a 3.x token without expiry on an account signed in before this
## version, a 1-hour one since (see token_expires_at). Kept, like the refresh token,
## in the app's own storage: Godot reaches no platform keystore without a native
## plugin.
@export var token: String
## When the access token expires, ISO 8601 UTC as the server writes it; "" for a 3.x
## token, which never does.
@export var token_expires_at: String = ""
## The single-use token that gets the next access token (/refresh), "" until the
## device has one. Each refresh replaces it.
@export var refresh_token: String = ""
@export var refresh_token_expires_at: String = ""
@export var last_modified: String = ""
@export var _language: String = "" # internal variable exported by the inspector
@export var server_language_validated: bool = false:
	set(value):
		Log.trace("TeacherSettings: set server_language_validated %s" % str(value))
		server_language_validated = value
## A guest account: made on this device without an email or a password, and known
## to no server. It has no token and is never synchronized, so everything it holds
## lives in this device's storage only -- uninstalling the app loses all of it.
## Registering it from the settings turns it into an ordinary account.
@export var is_guest: bool = false
## The address a guest was last sent off to be registered under, written before the
## request leaves. Lets that account claim the guest if the answer never came back
## -- see UserDataManager.adopt_guest_for. Empty on any other account.
@export var registering_as: String = ""
## Set when a guest becomes an account: its students' languages are on this device
## only, since /register takes none, and the server gives each the account's. The
## synchronization sends them (/set_student_language) before it reads the server's
## back, then clears this.
@export var student_languages_to_send: bool = false

var devices_count: int
## The registration's account type question, read and written by its binder: the
## educator's account_type, or a researcher.
var account_kind: int:
	get:
		if role == Role.RESEARCHER:
			return AccountKind.RESEARCHER
		return AccountKind.PARENT if account_type == AccountType.PARENT else AccountKind.TEACHER
	set(value):
		if value == AccountKind.RESEARCHER:
			role = Role.RESEARCHER
			return
		role = Role.EDUCATOR
		account_type = AccountType.PARENT if value == AccountKind.PARENT else AccountType.TEACHER
var password: String
## The versions of the terms of use and of the privacy policy the registration
## showed, sent with it; "" until the conditions step is passed. Not kept: the
## server's record (`consents`) is what the account accepted.
var terms_version: String = ""
var privacy_policy_version: String = ""
## The country picked next to the phone field at registration, an ISO 3166 code
## ("FR"), for a number typed without its "+". Sent with it, never kept.
var phone_region: String = ""
## The phone number as the recap shows it ("+33 6 12 34 56 78"), from /check_identifier.
var phone_display: String = ""
## The account's language: the interface's while this account is signed in, and the
## language a student is given until the educator chooses another one for them.
## Which pack is open is not decided here -- it follows the student who is playing,
## see UserDataManager.open_pack -- and neither is the interface: setting this
## changes nothing but the value. UserDataManager.set_language applies it.
var language: String:
	get:
		return _language if _language != "" else _get_default_language()
	set(value):
		if _language == value:
			return
		Log.trace("TeacherSettings: set language from %s to %s" % [_language, value])
		_language = value


func _get_default_language() -> String:
	Log.warn("TeacherSettings: get_language called but language is empty, returning device language by default. This should not happen.")
	return UserDataManager.get_device_settings().language


## Takes the server's teaching method, unless one chosen here waits to be sent.
func take_education_method(method: EducationMethod) -> void:
	if not education_method_to_send:
		education_method = method


## Takes the time of the account's last change on the server. With a teaching method
## still to send, one second later: at the same time, or earlier, the next
## synchronization would find nothing to send.
func take_server_time(server_time: String) -> void:
	last_modified = ClientTime.utc_string(ClientTime.to_unix(server_time) + 1) if education_method_to_send else server_time


func update_from_dict(dict: Dictionary) -> void:
	# A researcher's answer carries "account_type": null: there is none to keep.
	if dict.get("account_type") is int or dict.get("account_type") is float:
		account_type = int(dict.account_type) as AccountType
	if dict.get("education_method") is int or dict.get("education_method") is float:
		take_education_method(int(dict.education_method) as EducationMethod)
	update_role_from_dict(dict)
	take_consents(dict)
	take_identifiers(dict)
	if dict.has("ID") and (dict.ID is int or dict.ID is float) and int(dict.ID) > 0:
		account_id = int(dict.ID)
	if dict.has("token"):
		token = dict.token
	take_tokens(dict)
	if dict.has("last_modified"):
		take_server_time(dict.last_modified as String)
	if dict.has("language") and not dict.language == null and dict.language is String and dict.language in Utils.SUPPORTED_LOCALES.keys():
		UserDataManager.set_language(dict.language as String, true)
	
	# Each student's language is the server's: only /set_student_language changes it,
	# and every answer that lists the students carries it. A copy without one -- a
	# server from before languages were per student -- leaves each student the one
	# this device had for them.
	var known_locales: Dictionary[int, String] = {}
	# The level's stamp is this device's alone: the profile carries the level, not
	# when or in which language it was set.
	var known_levels: Dictionary[int, StudentData] = {}
	for known: StudentData in get_all_students_data():
		if not known.locale.is_empty():
			known_locales[known.code] = known.locale
		known_levels[known.code] = known
	students.clear()
	var d_students: Dictionary = dict.students if dict.get("students") is Dictionary else {}
	for device: String in d_students.keys():
		var device_students: Array[StudentData] = []
		for student_dico: Dictionary in d_students[device]:
			var student: StudentData = StudentData.new()
			if student_dico.has("code"):
				student.code = student_dico.code
			if student_dico.has("name"):
				student.name = student_dico.name
			if student_dico.has("age"):
				student.age = student_dico.age
			if student_dico.has("level"):
				student.level = student_dico.level
			if student_dico.has("updated_at"):
				student.last_modified = student_dico.updated_at
			var server_locale: String = _valid_locale(student_dico.get("locale"))
			student.locale = server_locale if not server_locale.is_empty() \
					else known_locales.get(student.code, "")
			if student_dico.get("research_shared") is bool:
				student.research_shared = student_dico.research_shared
			elif known_levels.has(student.code):
				student.research_shared = known_levels[student.code].research_shared
			var known_level: StudentData = known_levels.get(student.code)
			if known_level != null and known_level.level == student.level:
				student.level_last_modified = known_level.level_last_modified
				student.level_locale = known_level.level_locale
			device_students.append(student)
		
		students[int(device)] = device_students


## Reads the role and what goes with it from a 4.0 answer (/login, /register,
## /get_user_data). An answer without a role -- a server from before roles -- leaves
## everything as it was: the account is an educator, as every account was then.
func update_role_from_dict(dict: Dictionary) -> void:
	var server_role: Variant = dict.get("role")
	if server_role is String:
		role = role_from_name(server_role as String)
	if role != Role.RESEARCHER:
		return
	for field: String in ["display_name", "institution", "researcher_terms_version", "researcher_terms_current"]:
		if dict.get(field) is String:
			set(field, dict[field])


## Keeps the email and the phone number an answer gives (/login, /get_user_data, a
## synchronization's `user`): they can have been changed on another device. Either can
## be null, for an account without one; a field the answer does not carry is kept.
## Returns whether anything changed.
func take_identifiers(dict: Dictionary) -> bool:
	var email_before: String = email
	var phone_before: String = phone
	if dict.has("email"):
		email = dict.email if dict.email is String else ""
	if dict.has("phone"):
		phone = dict.phone if dict.phone is String else ""
	return email != email_before or phone != phone_before


## take_identifiers for an answer read while signed in (/get_user_data, a
## synchronization), which is how a change made on another device arrives. Not for an
## account a 3.x version saved and that has no ID yet: its folder is named after its
## email (UserDataManager.folder_of), and following the address would lose it.
func refresh_identifiers(dict: Dictionary) -> bool:
	if account_id <= 0:
		return false
	return take_identifiers(dict)


## Keeps the `consents` block of a 4.0 answer. An answer without one -- a 3.x
## server, or a route that does not carry it -- leaves the last one known.
func take_consents(dict: Dictionary) -> void:
	if dict.get("consents") is Dictionary:
		consents = (dict.consents as Dictionary).duplicate(true)


## Whether the server says the account has not accepted the documents in force:
## unknown (an account from before the records) or an older version.
func consents_required() -> bool:
	return consents.get("required") == true


## What the server says about `document` (LegalDocuments.TERMS or PRIVACY_POLICY):
## accepted_version, accepted_at, current_version, up_to_date. {} when it says nothing.
func consent_of(document: String) -> Dictionary:
	return consents[document] if consents.get(document) is Dictionary else {}


## The documents the account has still to accept, in LegalDocuments.DOCUMENTS order.
func outdated_documents() -> Array[String]:
	var outdated: Array[String] = []
	if not consents_required():
		return outdated
	for document: String in LegalDocuments.DOCUMENTS:
		var record: Dictionary = consent_of(document)
		if not record.is_empty() and record.get("up_to_date") != true:
			outdated.append(document)
	return outdated


## The version of `document` the server has in force, "" when it has not said.
func current_version_of(document: String) -> String:
	var current: Variant = consent_of(document).get("current_version")
	return str(current) if current != null else ""


## The role the server writes as `name`. Anything unknown reads as an educator, the
## role every route already expects.
static func role_from_name(name: String) -> Role:
	return Role.RESEARCHER if name == ROLE_NAMES[Role.RESEARCHER] else Role.EDUCATOR


## Whether this is a researcher's account: no students, no game, the research home.
func is_researcher() -> bool:
	return role == Role.RESEARCHER


## Whether the researcher has accepted the terms the server has in force. True for an
## educator, who accepts none, and for a server that names no current version.
func researcher_terms_up_to_date() -> bool:
	if not is_researcher() or researcher_terms_current.is_empty():
		return true
	return researcher_terms_version == researcher_terms_current


func update_student_name(student_code: int, student_name: String) -> void:
	for device_students: Array[StudentData] in students.values():
		for student_data: StudentData in device_students:
			if student_data.code == student_code:
				student_data.name = student_name
				Log.trace("TeacherSettings: Updated the name of student code " + str(student_code))
				student_data.last_modified = Time.get_datetime_string_from_system(true)
				UserDataManager.save_all()
				return
	Log.warn("TeacherSettings: update_student_name: student not found with code " + str(student_code))


## A device's students, in a list made here when it had none: another tablet can
## move a student to a device that is empty, or unknown, on this one.
func _students_of(device: int) -> Array[StudentData]:
	if not students.has(device):
		var device_students: Array[StudentData] = []
		students[device] = device_students
	return students[device]


func update_student_device(student_code: int, new_student_device: int) -> void:
	for current_student_device: int in students.keys():
		var students_data: Array[StudentData] = students[current_student_device]
		for student_data: StudentData in students_data:
			if student_data.code == student_code:
				if current_student_device == new_student_device:
					Log.trace("TeacherSettings: update_student_device: student %d new device is already current student device, no update necessary" % student_code)
					return
				students_data.erase(student_data)
				_students_of(new_student_device).append(student_data)
				UserDataManager.move_user_device_folder(str(current_student_device), str(new_student_device), student_code)
				student_data.last_modified = Time.get_datetime_string_from_system(true)
				UserDataManager.save_all()
				return
	Log.warn("TeacherSettings: update_student_device: student not found with code " + str(student_code))


## An unused student code, or NO_CODE_AVAILABLE when every code is taken.
##
## Decided on what is left of the pool rather than on how many students there
## are. Those two only agree while every stored code is a real one: a single
## student carrying NO_CODE_AVAILABLE -- which is what the caller used to store
## when this ran out -- pushed the count past the pool's size while leaving the
## pool empty, so the guard was skipped and pick_random returned null, which
## cannot come back as an int.
func get_new_code() -> int:
	var codes: Array[int] = AVAILABLE_CODES.duplicate()
	for student_array: Array[StudentData] in students.values():
		for student: StudentData in student_array:
			codes.erase(student.code)

	if codes.is_empty():
		return NO_CODE_AVAILABLE
	return codes.pick_random()


## The registration request: the account's identifier -- its email, its phone with
## the country it was typed in, or both -- and everything /register takes with it.
func to_dict() -> Dictionary:
	if is_researcher():
		return _researcher_registration()
	var dict: Dictionary = {
		"account_type": account_type,
		"password": password,
		"education_method": education_method,
		"last_modified": last_modified,
		"language": language
	}
	_add_consent_versions(dict)
	if not email.is_empty():
		dict["email"] = email
	if not phone.is_empty():
		dict["phone"] = phone
		if not phone_region.is_empty():
			dict["phone_region"] = phone_region
	
	dict["students"] = {}
	for device: int in students.keys():
		dict["students"][device] = []
		var device_students: Array = dict["students"][device]
		for student_data: StudentData in students[device]: 
			device_students.append(student_data.to_dict())
	
	return dict


## A researcher's registration: the identifier and password as an educator's, the
## declared name and institution, and the version of the researcher terms accepted.
## No students, no account type, no education method.
func _researcher_registration() -> Dictionary:
	var dict: Dictionary = {
		"role": ROLE_NAMES[Role.RESEARCHER],
		"password": password,
		"language": language,
		"display_name": display_name.strip_edges(),
		"institution": institution.strip_edges(),
		"researcher_terms_version": researcher_terms_version,
	}
	_add_consent_versions(dict)
	if not email.is_empty():
		dict["email"] = email
	if not phone.is_empty():
		dict["phone"] = phone
		if not phone_region.is_empty():
			dict["phone_region"] = phone_region
	return dict


## The versions of the documents the registration showed, as /register reads them.
## None before the conditions step: the server then refuses with CONSENT_REQUIRED.
func _add_consent_versions(dict: Dictionary) -> void:
	if not terms_version.is_empty():
		dict["terms_version"] = terms_version
	if not privacy_policy_version.is_empty():
		dict["privacy_policy_version"] = privacy_policy_version


## A copy of these settings that shares nothing with them.
##
## Registering a guest walks the wizard over a copy, so a teacher who changes the
## account type and then backs out leaves the guest exactly as it was. A deep
## duplicate, so the StudentData inside the arrays of `students` are copies too --
## and so a field added to either class later comes along without anyone having to
## remember this function.
func detached_copy() -> TeacherSettings:
	return duplicate_deep(Resource.DEEP_DUPLICATE_ALL) as TeacherSettings


## Adds a student with a fresh code to `device`, for an account that allocates its
## own codes. Returns the student, or null when every code is taken.
##
## Only a guest does this: a registered account asks the server, which is the only
## place that can see every device's codes. A guest has no other device to collide
## with, so its own list is the whole truth.
func add_local_student(device: int) -> StudentData:
	var code: int = get_new_code()
	if code == NO_CODE_AVAILABLE:
		return null
	var student_data: StudentData = StudentData.new()
	student_data.code = code
	student_data.locale = language
	student_data.last_modified = Time.get_datetime_string_from_system(true)
	if not students.has(device):
		var device_students: Array[StudentData] = []
		students[device] = device_students
	students[device].append(student_data)
	last_modified = Time.get_datetime_string_from_system(true)
	return student_data


## Stores the token fields of a sign-in or /refresh answer: the access token and its
## expiry, the refresh token and its. Fields the answer does not carry are left as
## they are, so a 3.x answer (a token alone) keeps no stale expiry either.
func take_tokens(dict: Dictionary) -> void:
	if dict.get("token") is String:
		token = dict.token
		token_expires_at = dict.token_expires_at if dict.get("token_expires_at") is String else ""
	if dict.get("refresh_token") is String:
		refresh_token = dict.refresh_token
		refresh_token_expires_at = dict.refresh_token_expires_at if dict.get("refresh_token_expires_at") is String else ""


## Forgets every token: the account is signed out of the server, and only a sign-in
## brings it back.
func forget_tokens() -> void:
	token = ""
	token_expires_at = ""
	refresh_token = ""
	refresh_token_expires_at = ""


## What the account signs in with: its email, or its phone number for an account
## that has none.
func identifier() -> String:
	return email if not email.is_empty() else phone


## Whether the account has what it takes to sign in to a server: an identifier and
## a token.
func is_signed_in_account() -> bool:
	return not identifier().is_empty() and not token.is_empty()


func get_number_of_students() -> int:
	if not students:
		return 0
	var result: int = 0
	for data: Array[StudentData] in students.values():
		result += data.size()
	return result


func get_all_students_data() -> Array[StudentData]:
	var result: Array[StudentData] = []
	for data: Array[StudentData] in students.values():
		result.append_array(data)
	return result


func delete_student(student_code: int) -> void:
	for device: int in students.keys():
		for index: int in range(students[device].size()):
			if students[device][index].code == student_code:
				students[device].remove_at(index)
				if students[device].is_empty():
					students.erase(device)
				return
	Log.warn("TeacherSettings: Trying to delete student, but code %d not found" % student_code)


func get_student_with_code(student_code: int) -> StudentData:
	for student_data: StudentData in get_all_students_data():
		if student_data.code == student_code:
			return student_data
	return null


func get_student_device(student_code: int) -> int:
	for device: int in students.keys():
		for index: int in range(students[device].size()):
			if students[device][index].code == student_code:
				return device
	return -1


## Stores the profile the server sent for `student_code`. `new_locale` is the
## student's language on the server; "" (a server that sends none) keeps the local one.
##
## `research_shared` is the student's "shared with researchers" box as the profile
## carries it; anything but a bool (a server without the box) keeps the local one.
func set_data_student_with_code(student_code: int, new_device_id: int, new_name: String, new_age: int, new_last_modified: String, new_locale: String = "", research_shared: Variant = null) -> void:
	update_student_device(student_code, new_device_id)
	if not students.has(new_device_id):
		students.set(new_device_id, [])
	var found: bool = false
	var locale: String = _valid_locale(new_locale)
	for student_data: StudentData in students[new_device_id]:
		if student_data.code == student_code:
			student_data.name = new_name
			student_data.age = new_age
			student_data.last_modified = new_last_modified
			if not locale.is_empty():
				student_data.locale = locale
			if research_shared is bool:
				student_data.research_shared = research_shared
			return
	if not found:
		Log.warn("TeacherSettings: Student %d not found to set data on it. Creating new student data" % student_code)
		var new_student_data: StudentData = StudentData.new()
		new_student_data.code = student_code
		new_student_data.locale = locale if not locale.is_empty() else language
		new_student_data.name = new_name
		new_student_data.age = new_age
		new_student_data.last_modified = new_last_modified
		if research_shared is bool:
			new_student_data.research_shared = research_shared
		students[new_device_id].append(new_student_data)


## The language `student_code` plays in: their own, or the account's for a student
## who has none of their own yet. "" for a code that is not on the account.
func get_student_locale(student_code: int) -> String:
	var student_data: StudentData = get_student_with_code(student_code)
	if student_data == null:
		return ""
	return locale_of(student_data)


## The language `student_data` plays in, the account's when they have none of their own.
func locale_of(student_data: StudentData) -> String:
	if student_data.locale.is_empty():
		return language
	return student_data.locale


## Every language a student of this account plays in, the account's own first.
##
## `device` limits it to one device's students; 0 takes them all. These are the
## packs a device needs installed.
func get_locales_in_use(device: int = 0) -> Array[String]:
	var locales: Array[String] = [language]
	for student_device: int in students.keys():
		if device != 0 and student_device != device:
			continue
		for student_data: StudentData in students[student_device]:
			var student_locale: String = locale_of(student_data)
			if not locales.has(student_locale):
				locales.append(student_locale)
	return locales


## Puts `student_code` on `locale`. Returns false when the student is not on the
## account or the locale is not one Kalulu has.
##
## Nothing of the student's is moved or erased: each language keeps its own saves,
## so going back to one finds the student where they left it. Not stamped on
## `last_modified`: for a registered account the server has already made the change
## (/set_student_language), and left the student's own timestamp alone; a guest has no
## server.
func set_student_locale(student_code: int, locale: String) -> bool:
	if locale not in Utils.SUPPORTED_LOCALES.keys():
		Log.warn("TeacherSettings: set_student_locale: unsupported locale %s" % locale)
		return false
	var student_data: StudentData = get_student_with_code(student_code)
	if student_data == null:
		Log.warn("TeacherSettings: set_student_locale: student not found with code %d" % student_code)
		return false
	Log.trace("TeacherSettings: Student %d now plays in %s" % [student_code, locale])
	student_data.locale = locale
	return true


## Puts every student of the account on `new_language`, and returns how many
## changed. What the server does when the educator asks /set_language to move every
## student (`apply_to_students`).
##
## Nothing of theirs is erased; their saves in every other language stay in its folder.
func move_all_students_to(new_language: String) -> int:
	var moved: int = 0
	for student_data: StudentData in get_all_students_data():
		if locale_of(student_data) != new_language:
			student_data.locale = new_language
			moved += 1
	return moved


## Gives every student who has no language of their own the account's, so changing
## the account's language does not take them along: only new students start in it.
##
## Run before the account's own language changes, since a student with no locale of
## their own plays in whatever the account's is.
func pin_student_languages() -> void:
	for student_data: StudentData in get_all_students_data():
		if student_data.locale.is_empty():
			student_data.locale = language


## `value` when it is a locale Kalulu has, "" otherwise.
static func _valid_locale(value: Variant) -> String:
	if value is String and (value as String) in Utils.SUPPORTED_LOCALES.keys():
		return value
	return ""
