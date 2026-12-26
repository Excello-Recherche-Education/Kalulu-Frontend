class_name RegisterWizard
extends Control
## Drives the registration wizard: builds the list of steps and walks it.
##
## The step list is not fixed. Choosing an account type appends the teacher or
## parent branch, and choosing a device count appends one students step per
## device, so the list grows as the answers come in.
##
## It also runs the two guest journeys, which are the same machinery over fewer
## steps -- see [enum Mode].

## Which journey the wizard is on.
enum Mode {
	## The ordinary sign-up from the welcome screen.
	REGISTER,
	## "Continue as guest": how many students, then their codes. No email, no
	## password, and nothing sent anywhere -- the account is made on this device.
	CREATE_GUEST,
	## Registering the guest signed in here, from the settings. Its students and
	## their codes are kept, so neither the devices nor the students are asked for:
	## only what a guest never had -- account type, email, password, conditions.
	REGISTER_GUEST,
}

const BACK_SCENE_PATH: String = EntryFlow.WELCOME_SCENE_PATH
const SETTINGS_SCENE_PATH: String = "res://sources/menus/settings/teacher_settings.tscn"
const NEXT_SCENE_PATH: String = "res://sources/menus/register/account_created.tscn"
## Where a new guest goes: the pack is checked, and installed if need be, before
## the downloader hands over to the access-code screen.
const GUEST_NEXT_SCENE_PATH: String = "res://sources/menus/language_selection/package_downloader.tscn"
## The device a guest is made with. A guest is one device; more can be added from
## the settings, like any account.
const GUEST_DEVICE: int = 1
## What the server answers a registration whose address is already an account's.
const ADDRESS_TAKEN_CODE: int = 409
## No device step has been built yet. Not a count any answer can produce, so the
## first pass through the device question always builds them.
const NO_DEVICE_STEPS: int = -1
## The heading and the message a failed request deserves, by translation key.
##
## An empty message means the server's own words are shown instead, which is all a 4xx
## has to say. The three above it are ours: nothing came back at all, or nothing
## usable, and the card is the only place in this wizard with room to explain it.
const FAILURE_NOTICES: Dictionary[String, Dictionary] = {
	"blocked": {"title": "KALULU_BLOCKED_TITLE", "message": "REGISTER_KALULU_BLOCKED"},
	"offline": {"title": "NO_LANGUAGE_PACK_TITLE", "message": "LOGIN_NETWORK_ERROR"},
	"dns": {"title": "DNS_FILTERED_TITLE", "message": "REGISTER_DNS_FILTERED"},
	"intercepted": {"title": "TLS_INTERCEPTED_TITLE", "message": "REGISTER_TLS_INTERCEPTED"},
	"clock": {"title": "CLOCK_SKEW_TITLE", "message": "REGISTER_CLOCK_SKEW"},
	"proxy_required": {"title": "PROXY_REQUIRED_TITLE", "message": "REGISTER_PROXY_REQUIRED"},
	"proxy_available": {"title": "PROXY_AVAILABLE_TITLE", "message": "REGISTER_PROXY_AVAILABLE"},
	"server": {"title": "SERVER_UNAVAILABLE_TITLE", "message": "LOGIN_SERVER_ERROR"},
	"other": {"title": "REGISTER_FAILED", "message": ""},
}

## The journey the next wizard opened is to run.
##
## Static because the wizard is reached by a scene change, so there is no instance to
## hand it to. Read once and put back to REGISTER as the wizard opens, so a later
## sign-up from the welcome screen cannot inherit a guest journey.
static var next_mode: Mode = Mode.REGISTER

## Index into current_steps of the step on screen.
##
## This used to be kept in the progress bar's `value`, which made a piece of
## decoration load-bearing: the wizard could not lose the bar without losing its
## place. The redesign has no progress bar, so the index lives here.
var current_step: int = 0
var current_steps: Array[Step] = []
## The device count the students steps were built for.
##
## Read to tell a revisit apart from a change of answer, so passing back through
## the device question without touching it leaves the students, and their codes,
## exactly as they were.
var built_devices_count: int = NO_DEVICE_STEPS
## What the offer to copy would put on the clipboard, for the mail to whoever runs the
## network. Built when the notice is shown, so it is what was read.
var popup_copy_text: String = ""
## The journey this run of the wizard is on, taken from [member next_mode] on entry.
var mode: Mode = Mode.REGISTER
## The registration the server accepted, when the guest's data has yet to be moved to
## it. Set only in REGISTER_GUEST, between the server's answer and a successful move.
var accepted_registration: TeacherSettings = null

@onready var language_step: PackedScene = preload("res://sources/menus/register/steps/language/language_step.tscn")
@onready var teacher_steps: Array[PackedScene] = [
	preload("res://sources/menus/register/steps/teacher/method_step.tscn"),
	preload("res://sources/menus/register/steps/teacher/devices_count_step.tscn")
]
@onready var parent_steps: Array[PackedScene] = [
	preload("res://sources/menus/register/steps/parent/players_count_step.tscn")
]
@onready var last_steps: Array[PackedScene] = [
	preload("res://sources/menus/register/steps/credentials_step.tscn"),
	preload("res://sources/menus/register/steps/password_step.tscn"),
	preload("res://sources/menus/register/steps/general_conditions_step.tscn"),
	preload("res://sources/menus/register/steps/recap_step.tscn")
]
## What a researcher is asked after the account type: the name and institution
## educators will see, then what everyone gives -- identifier, password, conditions --
## and last the researcher terms. No recap: there are no students and no codes.
@onready var researcher_steps: Array[PackedScene] = [
	preload("res://sources/menus/register/steps/researcher/identity_step.tscn"),
	preload("res://sources/menus/register/steps/credentials_step.tscn"),
	preload("res://sources/menus/register/steps/password_step.tscn"),
	preload("res://sources/menus/register/steps/general_conditions_step.tscn"),
	preload("res://sources/menus/register/steps/researcher/terms_step.tscn"),
]
@onready var account_type_step: PackedScene = preload("res://sources/menus/register/steps/account_type_step.tscn")
@onready var students_step: PackedScene = preload("res://sources/menus/register/steps/teacher/students_count_step.tscn")
@onready var player_step: PackedScene = preload("res://sources/menus/register/steps/parent/player_step.tscn")
@onready var register_data: TeacherSettings = TeacherSettings.new()
@onready var steps: Control = %Steps
@onready var popup: TextureRect = %Popup
@onready var popup_info_label: Label = %PopupInfo
@onready var popup_title_label: Label = %Title
@onready var popup_copy_button: Button = %CopyButton
@onready var code_limit_popup: ConfirmPopup = %CodeLimitPopup
@onready var proxy_panel: ProxySettings = %ProxyPanel


func _ready() -> void:
	# A second registration in the same session must not inherit the folder the
	# first one saved its codes to.
	AccountCreated.saved_codes_path = ""
	mode = next_mode
	next_mode = Mode.REGISTER
	match mode:
		Mode.CREATE_GUEST:
			current_steps = _guest_creation_steps()
		Mode.REGISTER_GUEST:
			if not UserDataManager.is_guest():
				# Nothing to register: reached with no guest signed in, which only a
				# stale next_mode could do. The ordinary sign-up is the safe reading.
				Log.error("Register: Asked to register a guest, but no guest is signed in")
				mode = Mode.REGISTER
				current_steps = [language_step.instantiate(), _account_type_step(true)]
			else:
				# A copy, so backing out of the wizard leaves the guest untouched.
				register_data = UserDataManager.teacher_settings.detached_copy()
				register_data.language = UserDataManager.get_language()
				# A guest has students, and a researcher never does.
				current_steps = [_account_type_step(false)]
		_:
			current_steps = [language_step.instantiate(), _account_type_step(true)]
	Log.info("Register: Initialized %s flow with %d steps" % [Mode.keys()[mode], current_steps.size()])
	_go_to_step(current_step)
	OpeningCurtain.open()


func _go_to_step(step_index: int) -> void:
	# Clear the steps
	for step: Node in steps.get_children(false):
		if step is Step:
			(step as Step).back.disconnect(_on_step_back)
			(step as Step).next.disconnect(_on_step_completed)
			(step as Step).request_failed.disconnect(_on_step_request_failed)
			steps.remove_child(step)

	# Instantiate the step
	var next_step: Step = current_steps[step_index]
	if not next_step.data:
		next_step.data = register_data
	steps.add_child(next_step)

	# Connect the step
	next_step.back.connect(_on_step_back)
	next_step.next.connect(_on_step_completed)
	next_step.request_failed.connect(_on_step_request_failed)
	next_step.on_enter()
	Log.trace("Register: Entered step %s (%d/%d)" % [next_step.step_name, step_index + 1, current_steps.size()])

	current_step = step_index


## The account type question, offering a researcher's account or not.
func _account_type_step(offer_researcher: bool) -> Step:
	var step: Step = account_type_step.instantiate() as Step
	step.set("offer_researcher", offer_researcher)
	return step


## The steps of a guest's creation: how many students, then their codes.
func _guest_creation_steps() -> Array[Step]:
	register_data.language = UserDataManager.get_device_settings().language
	var count_step: StudentsCountStep = students_step.instantiate() as StudentsCountStep
	count_step.device_id = GUEST_DEVICE
	count_step.step_name = "guest_students"
	count_step.question = "GUEST_STUDENT_COUNT_PROMPT"
	count_step.infos = "GUEST_STUDENT_COUNT_INFOS"
	var codes_step: RecapStep = last_steps[-1].instantiate() as RecapStep
	codes_step.guest_codes_only = true
	return [count_step, codes_step]


func _on_step_back(_step: Step) -> void:
	if current_step == 0:
		if mode == Mode.REGISTER_GUEST:
			Log.info("Register: Back to the settings, the guest stays a guest")
			get_tree().change_scene_to_file(SETTINGS_SCENE_PATH)
			return
		Log.info("Register: Back to the welcome screen from first step")
		get_tree().change_scene_to_file(BACK_SCENE_PATH)
	else:
		Log.trace("Register: Moving back from step %d" % current_step)
		_go_to_step(current_step - 1)


func _on_step_completed(step: Step) -> void:
	Log.trace("Register: Completed step %s" % step.step_name)
	match step.step_name:
		"type" when mode == Mode.REGISTER_GUEST:
			_remove_future_steps()
			_append_guest_registration_steps()
		"type":
			# Adds teacher, parent or researcher steps
			_remove_future_steps()
			if register_data.is_researcher():
				for scene: PackedScene in researcher_steps:
					current_steps.append(scene.instantiate())
			elif register_data.account_type == TeacherSettings.AccountType.TEACHER:
				for scene: PackedScene in teacher_steps:
					current_steps.append(scene.instantiate())
			elif register_data.account_type == TeacherSettings.AccountType.PARENT:
				for scene: PackedScene in parent_steps:
					current_steps.append(scene.instantiate())
		"devices":
			# Adds students steps for teachers, but only when the number of devices
			# has actually changed. Rebuilding them on every pass would discard the
			# students already entered, and a student's code is drawn at random and
			# cannot be recovered: the teacher may have printed the sheet by then,
			# and the second draw would not match it.
			if built_devices_count == register_data.devices_count:
				Log.trace("Register: %d device steps already match the answer, keeping them"
					% register_data.devices_count)
				await _continue()
				return
			_remove_future_steps()
			built_devices_count = register_data.devices_count
			for device: int in range(register_data.devices_count):
				var students_step_scene: Node = students_step.instantiate()
				if students_step_scene is StudentsCountStep:
					(students_step_scene as StudentsCountStep).question = tr((students_step_scene as StudentsCountStep).question).format({"number": (device + 1)})
					(students_step_scene as StudentsCountStep).device_id = device + 1
					current_steps.append(students_step_scene)
				else:
					students_step_scene.queue_free()
			for scene: PackedScene in last_steps:
				current_steps.append(scene.instantiate())
		"players":
			# Adds students steps for parents
			_remove_future_steps()
			var student_count: int = 1
			for student: StudentData in register_data.students[1]:
				var student_step_scene: Step = player_step.instantiate()
				student_step_scene.question = tr(student_step_scene.question).format({"number": student_count})
				student_step_scene.data = student
				current_steps.append(student_step_scene)
				student_count += 1
			for scene: PackedScene in last_steps:
				current_steps.append(scene.instantiate())
		"language":
			register_data.language = UserDataManager.get_language()
		"researcher_terms":
			# The version shown is the version accepted: the text is this app's own.
			register_data.researcher_terms_version = Research.TERMS_VERSION

	# Both branches allocate codes through the same step script, so both can run
	# the account dry. The notice carries the flow on once it is dismissed.
	var device_step: StudentsCountStep = step as StudentsCountStep
	if device_step and device_step.codes_ran_out:
		_explain_the_code_limit(device_step)
		return

	await _continue()


## Adds what registering a guest asks after the account type.
##
## A teacher is asked the method, a parent each child's name, level and age -- what
## either branch would have asked anyway, minus the counts the guest already has
## answers for. Each child step edits the copy's own StudentData, so the names typed
## here reach the server along with the codes.
func _append_guest_registration_steps() -> void:
	if register_data.account_type == TeacherSettings.AccountType.TEACHER:
		current_steps.append(teacher_steps[0].instantiate())
	else:
		var student_count: int = 1
		for student: StudentData in register_data.get_all_students_data():
			var student_step_scene: Step = player_step.instantiate()
			student_step_scene.question = tr(student_step_scene.question).format({"number": student_count})
			student_step_scene.data = student
			current_steps.append(student_step_scene)
			student_count += 1
	for scene: PackedScene in last_steps:
		current_steps.append(scene.instantiate())
	var recap: RecapStep = current_steps[-1] as RecapStep
	if recap:
		recap.codes_already_given = true


## Moves to the next step, or submits when the last one is done.
func _continue() -> void:
	if current_step == current_steps.size() - 1:
		await _submit()
	else:
		_go_to_step(current_step + 1)


## Explains that the account has run out of student codes.
##
## The devices still to come are dropped first: the codes are one fixed set for
## the whole account, so a device that has not been filled in yet has nothing left
## to fill it with. Registration carries on from here rather than dead-ending,
## with however many students did get a code.
func _explain_the_code_limit(device_step: StudentsCountStep) -> void:
	var dropped: int = _drop_remaining_device_steps()
	var created: int = (register_data.students.get(device_step.device_id, []) as Array).size()
	if created == 0:
		# A device with no students is not a device.
		register_data.students.erase(device_step.device_id)

	Log.info("Register: out of student codes on device %d; dropped %d later device(s)"
		% [device_step.device_id, dropped])
	if dropped > 0:
		code_limit_popup.content_text = tr("STUDENT_CODES_EXHAUSTED_DEVICES_POPUP").format({
			"students": created,
			"device": device_step.device_id,
			"devices": dropped,
		})
	else:
		code_limit_popup.content_text = tr("STUDENT_CODES_EXHAUSTED_POPUP").format({
			"students": created,
		})
	code_limit_popup.show()


## Removes the device steps still to come that have nothing left to fill them.
##
## A device that already holds students is kept: those students have codes that work,
## and the teacher can arrive here from a device they walked back to rather than from
## the end of the queue. Dropping them would delete a device that was already
## finished, for the sake of one code it was never going to give up.
##
## Returns how many devices were dropped, for the message that explains it.
func _drop_remaining_device_steps() -> int:
	var kept: Array[Step] = []
	var dropped: int = 0
	for index: int in range(current_step + 1, current_steps.size()):
		var step: Step = current_steps[index]
		var device_step: StudentsCountStep = step as StudentsCountStep
		if device_step and _device_is_empty(device_step.device_id):
			register_data.students.erase(device_step.device_id)
			step.queue_free()
			dropped += 1
		else:
			kept.append(step)

	current_steps.resize(current_step + 1)
	current_steps.append_array(kept)
	built_devices_count = NO_DEVICE_STEPS
	return dropped


## True for a device with no students yet, which is what makes it droppable.
func _device_is_empty(device_id: int) -> bool:
	return (register_data.students.get(device_id, []) as Array).is_empty()


func _submit() -> void:
	if mode == Mode.CREATE_GUEST:
		_create_guest()
		return
	if accepted_registration:
		# The server accepted this registration already and only the move of the
		# guest's data failed. Registering again would be refused -- the address is
		# taken now, by this very account -- so Confirm retries the move instead.
		Log.info("Register: Account already created, retrying the move of the guest's data")
		await _finish_guest_registration()
		return
	Log.info("Register: Submitting registration for %s" % Log.mask_identifier(register_data.identifier()))
	if mode == Mode.REGISTER_GUEST:
		# Before the request, not after: its answer can be lost once the server has
		# created the account, and this note is what lets the account claim the guest.
		UserDataManager.note_guest_registration(register_data.identifier())
	var res: Dictionary = await ServerManager.register(register_data.to_dict())
	if res.code == ADDRESS_TAKEN_CODE and mode == Mode.REGISTER_GUEST \
			and await _claim_existing_registration():
		return
	if res.code != 200:
		Log.warn("Register: Registration failed with code %d" % res.code)
		var body: Dictionary = res.body as Dictionary if res.get("body") is Dictionary else {}
		var from_the_server: String = ""
		# Documents newer than this app's come first: no other answer can be acted on
		# until the app is updated.
		var refusal: String = LegalDocuments.registration_refusal(body)
		if refusal.is_empty() and register_data.is_researcher():
			refusal = Research.registration_refusal(body)
		if not refusal.is_empty():
			from_the_server = tr(refusal).format({"minutes": ServerManagerClass.minutes_to_wait(body)})
		else:
			from_the_server = registration_refusal(res.code as int, body, not register_data.phone.is_empty()
					and register_data.email.is_empty())
		await _show_failure(res.code as int, from_the_server)
		return

	Log.info("Register: Registration request successful, saving data")
	register_data.last_modified = res.body.last_modified
	# The access token with its expiry and the refresh token, from a server with them.
	register_data.take_tokens(res.body as Dictionary)
	# The account's folder is named after its ID, which the answer gives in its token.
	register_data.account_id = UserDataManagerClass.account_id_of(res.body as Dictionary)
	# As the server normalised them.
	if res.body.get("email") is String:
		register_data.email = res.body.email
	if res.body.get("phone") is String:
		register_data.phone = res.body.phone
	# The role as the server recorded it, with a researcher's name, institution and terms.
	register_data.update_role_from_dict(res.body as Dictionary)
	# The documents just accepted, as the server recorded them.
	register_data.take_consents(res.body as Dictionary)
	if mode == Mode.REGISTER_GUEST:
		# Frozen as the server accepted it, so a retry cannot be steered by an answer
		# changed afterwards: the account exists under this address, with these codes.
		accepted_registration = register_data.detached_copy()
		await _finish_guest_registration()
		return
	var password: String = register_data.password
	if UserDataManager.register(register_data):
		await RecoveryCodeScreen.offer_over(self, password)
		if not is_inside_tree():
			return
		if register_data.is_researcher():
			# No students, no codes to keep, no pack to install: the research home.
			Log.info("Register: Researcher account stored locally, moving to the research home")
			get_tree().change_scene_to_file(Research.HOME_SCENE_PATH)
			return
		Log.info("Register: Registration stored locally, moving to package downloader")
		get_tree().change_scene_to_file(NEXT_SCENE_PATH)
	else:
		Log.error("Register: Failed to persist registration locally")


## The address is taken -- perhaps by this very registration, created on an earlier
## attempt whose answer never came back. The password typed here settles it: when it
## opens the account, and the account holds exactly this guest's codes, the guest
## joins it, as it would have the first time. Returns false when it is someone
## else's account, and the ordinary "already used" failure is shown.
func _claim_existing_registration() -> bool:
	if not UserDataManager.is_guest() \
			or UserDataManager.teacher_settings.registering_as != register_data.identifier():
		return false
	Log.info("Register: %s is taken; checking whether it is this guest's own account" % Log.mask_identifier(register_data.identifier()))
	var signed_in: Dictionary = await ServerManager.login(register_data.identifier(), register_data.password,
			register_data.phone_region)
	if signed_in.code != 200 or not signed_in.body is Dictionary:
		return false
	if not UserDataManager.adopt_guest_for(signed_in.body as Dictionary):
		return false
	Log.info("Register: The account was this guest's; its data has joined it")
	await UserDataManager.user_database_synchronizer.synchronize()
	get_tree().change_scene_to_file(NEXT_SCENE_PATH)
	return true


## Saves the new guest on this device and heads for the child's screens.
func _create_guest() -> void:
	register_data.account_type = TeacherSettings.AccountType.TEACHER
	register_data.education_method = TeacherSettings.EducationMethod.APP_ONLY
	if not UserDataManager.create_guest(register_data):
		Log.error("Register: Failed to save the guest account")
		_show_local_failure("GUEST_SAVE_FAILED")
		return
	Log.info("Register: Guest account created, moving to the package downloader")
	get_tree().change_scene_to_file(GUEST_NEXT_SCENE_PATH)


## Moves the guest's data under the account the server has just created.
##
## The server already has the account at this point. A failure leaves the device a
## guest with every file in place, and the wizard on its last step: Confirm then
## retries the move, without asking the server again.
func _finish_guest_registration() -> void:
	if not UserDataManager.register_guest(accepted_registration):
		Log.error("Register: The account exists, but the guest's data could not be moved to it")
		_show_local_failure("GUEST_MOVE_FAILED")
		return
	Log.info("Register: Guest registered; pushing its progress to the server")
	# The server has none of the guest's progress yet, so every local timestamp is
	# newer and this sends all of it. A failure here loses nothing: the data is in
	# the account's folder now, and the next synchronization sends it.
	await UserDataManager.user_database_synchronizer.synchronize()
	await RecoveryCodeScreen.offer_over(self, accepted_registration.password)
	if not is_inside_tree():
		return
	get_tree().change_scene_to_file(NEXT_SCENE_PATH)


## Removes the steps after the current one, along with the data they collected.
##
## A step only exists because of an answer given above it, so when that answer
## changes the step goes -- and what it collected has to go with it. For a device
## step that is a whole device worth of students: left behind, they would still
## reach the recap and the server as a device the teacher had just removed.
func _remove_future_steps() -> void:
	# Free memory
	for index: int in range(current_step + 1, current_steps.size(), 1):
		var device_step: StudentsCountStep = current_steps[index] as StudentsCountStep
		if device_step and register_data:
			register_data.students.erase(device_step.device_id)
		current_steps[index].queue_free()

	# Resize the array to remove unwanted steps
	current_steps.resize(current_step + 1)
	built_devices_count = NO_DEVICE_STEPS


## Which notice a failed request deserves, given its code and the diagnosed slot.
##
## Extracted so every answer can be checked without a server. The one that used to be
## wrong is `blocked`: a network filtering Kalulu got "Une erreur est survenue" over an
## empty card, after the whole wizard had been filled in.
##
## The slot is only consulted for the codes that carry no answer of their own -- see
## [method ServerManagerClass.needs_diagnosis]. A 4xx has the server's own words and a
## 5xx is the server's own failure; neither is about the network, and running a
## diagnosis over either would describe a connection that plainly worked.
static func notice_for(code: int, slot: String) -> Dictionary:
	if ServerManagerClass.needs_diagnosis(code):
		return FAILURE_NOTICES.get(slot, FAILURE_NOTICES["blocked"])
	if code >= 500:
		return FAILURE_NOTICES["server"]
	return FAILURE_NOTICES["other"]


## True when the failure is somebody else's to act on, and therefore worth forwarding.
##
## A 4xx is this registration's own -- an address already taken, a field the server
## refused -- and mailing it to a technician sends the reader down a corridor for
## nothing.
static func is_reportable(code: int, slot: String = "") -> bool:
	if ServerManagerClass.needs_diagnosis(code):
		# A clock two years out and a proxy Kalulu has already switched on are the
		# reader's own, however much they look like network failures from here.
		return ConnectionNotice.is_reportable(slot)
	return code >= 500


## What the card says when the server refused a registration for a reason any
## account can meet: the email or the phone number (IdentifierCard's words, the same
## wherever one is typed), too many registrations from this network, a role the server
## does not know. `phone_by_default` says which identifier a 409 naming neither is
## about. Translated. The server's own `message` only when nothing here applies, and
## a general refusal when it gives none: the card is never left empty -- the 4.0
## server words its refusals in `error`, which the card used to look past.
static func registration_refusal(code: int, body: Dictionary, phone_by_default: bool) -> String:
	var about_the_identifier: String = IdentifierCard.identifier_refusal(body, phone_by_default)
	if not about_the_identifier.is_empty():
		return about_the_identifier
	match str(body.get("error_code", "")):
		"RATE_LIMITED":
			return TranslationServer.translate("REGISTER_RATE_LIMITED").format({"wait": Research.wait_text(body)})
		"INVALID_ROLE":
			return TranslationServer.translate("REGISTER_INVALID_ROLE")
	if code == 429:
		return TranslationServer.translate("REGISTER_RATE_LIMITED").format({"wait": Research.wait_text(body)})
	# A 3.x server's words: English, but better than nothing.
	if body.get("message") is String and not (body.message as String).is_empty():
		return body.message
	return TranslationServer.translate("REGISTER_REFUSED")


## Puts a failed request in front of the teacher, with something true on the card.
func _show_failure(code: int, from_the_server: String) -> void:
	var slot: String = ""
	if ServerManagerClass.needs_diagnosis(code):
		slot = ConnectionNotice.slot_for(
				await (ServerManager as ServerManagerClass).diagnose_connection_failure(code))
	var notice: Dictionary = notice_for(code, slot)
	var title: String = tr(str(notice["title"]))
	# The server's own words only where we have nothing better: they are the backend's
	# English, and it says nothing at all when the request never reached it.
	var message: String = tr(str(notice["message"])) if str(notice["message"]) != "" \
			else from_the_server

	popup_title_label.text = title
	popup_info_label.text = message
	popup_copy_text = Utils.support_report("%s\n\n%s" % [title, message],
			(ServerManager as ServerManagerClass).last_result_code)
	popup_copy_button.visible = is_reportable(code, slot) \
			and DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD)
	popup_copy_button.text = Utils.COPY_TEXT
	# Only under a network failure: the card also carries "this address is already
	# used" and a server error, and neither is helped by a proxy.
	# A proxy already in use is the exception: one that has started answering with its
	# own pages turns every request into a server error, which is not a network
	# message -- so the one control that could switch it back off would be hidden on
	# exactly the screens where it is needed. There must always be a way out of it.
	var server: ServerManagerClass = ServerManager as ServerManagerClass
	if slot.is_empty() and not server.proxy_enabled:
		proxy_panel.hide()
	else:
		proxy_panel.refresh(server.last_diagnosis)
	popup.show()


## Puts a failure that happened on this device on the card -- no diagnosis, no proxy
## and nothing to copy, since no network was involved.
func _show_local_failure(message_key: String) -> void:
	popup_title_label.text = tr("REGISTER_FAILED")
	popup_info_label.text = tr(message_key)
	popup_copy_button.hide()
	proxy_panel.hide()
	popup.show()


## A step could not finish because a request did not come back usable.
func _on_step_request_failed(code: int) -> void:
	await _show_failure(code, "")


func _on_popup_copy_pressed() -> void:
	await Utils.copy_report(popup_copy_text, popup_copy_button)


func _on_popup_button_pressed() -> void:
	popup.hide()


## Both ways out of the notice carry on: it reports, it does not ask.
func _on_code_limit_popup_dismissed() -> void:
	await _continue()
