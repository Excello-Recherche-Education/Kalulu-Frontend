class_name UserDataManagerClass
extends Node

## What the research badge counts has changed (get_research_badge_count()): the
## badge on the settings button follows it.
signal research_badge_count_changed(count: int)

const MASTER_VOLUME_PROPERTY_NAME: String = "master_volume"
const MUSIC_VOLUME_PROPERTY_NAME: String = "music_volume"
const VOICE_VOLUME_PROPERTY_NAME: String = "voice_volume"
const EFFECTS_VOLUME_PROPERTY_NAME: String = "effects_volume"
## The folder a guest account keeps its data in, under user://, where a registered
## account uses account_folder_name(). Cannot clash with one.
const GUEST_FOLDER: String = "guest"
## How a registered account's folder starts: "account_817" for the account whose ID
## is 817. Versions 3.x named it after the email instead, which an account by phone
## does not have; such a folder is moved on the first launch or sign-in with this one.
const ACCOUNT_FOLDER_PREFIX: String = "account_"
## Left in a folder while a copy into it is under way, and removed once every file is
## in place. Only a folder carrying it is ever deleted to start a copy again: any other
## folder in the way holds somebody's data.
const INCOMPLETE_COPY_MARKER: String = ".incomplete_copy"
## Left in the guest folder when it was copied to its account but could not then be
## deleted. Such a folder is no longer an account of any kind, and is never resumed.
const MOVED_MARKER: String = ".moved"
## Coming back after a pause longer than this, in seconds, is another play session.
const SESSION_MAX_PAUSE_S: float = 1800.0

var student: String = "":
	set(student_name):
		student = student_name
		student_progression = null
		if student and student_locale.is_empty():
			# Set without login_student: the student's own language, as it would have.
			student_locale = _locale_of_student(student)
		if student:
			_load_student_progression()
			_load_student_remediation()
			_load_student_confusion_matrix()
			_load_student_boss_data()
			_load_student_difficulty()
			_load_student_speeches()
		else:
			student_locale = ""
			student_progression = null
			_student_sessions = null
			_student_difficulty = null
			_student_remediation = null
			_student_confusion_matrix = null
			_student_boss_data = null
			_student_speeches = null
## The language the student who is playing plays in, "" when nobody is. Set before
## `student`, whose setter loads the saves from this language's folder.
var student_locale: String = ""
## The session being played, "" when no student is: its id is generated here, and
## the server keeps one session per student and id (UserSessions).
var student_session_id: String = ""
var _student_sessions: UserSessions
## Play time of the session so far, pauses excluded, in milliseconds: what has been
## counted, and the ticks the running stretch started at.
var _session_played_ms: int = 0
var _session_resumed_at: int = 0
var _session_paused: bool = false
## When the pause began, by the clock: the ticks may stand still while the device sleeps.
var _session_paused_at: float = 0.0
var _device_settings: DeviceSettings
var teacher_settings: TeacherSettings
var student_progression: StudentProgression
var _student_remediation: UserRemediation
var _student_confusion_matrix: UserConfusionMatrix
var _student_boss_data: UserBossData
var _student_difficulty: UserDifficulty
var _student_speeches: UserSpeeches
var synchronization_timer: int = 0
var synchronization_timer_running: bool = false
var synchronization_time_limit: int = 300000 # 5 minutes in milliseconds
var now: int
var last_time: int = 0
var real_delta: int
var user_database_synchronizer: UserDatabaseSynchronizer = UserDatabaseSynchronizer.new()
## Uploads the per-answer logs after each synchronization that worked.
var raw_log_uploader: RawLogUploader = RawLogUploader.new()
## Set when the server ended this device's session (end_server_session), so the
## welcome screen says why it is asking to sign in again. Cleared once said.
var session_lost: bool = false


func _ready() -> void:
	Log.info("UserDataManager initialization")
	raw_log_uploader.name = "RawLogUploader"
	add_child(raw_log_uploader)
	(ServerManager as ServerManagerClass).session_ended.connect(end_server_session)
	# Before the account is loaded, so it is loaded from where it now lives.
	_complete_pending_registration()
	_move_signed_in_account_folder()
	if get_device_settings().teacher:
		_load_teacher_settings()
	apply_account_language()
	
	purge_user_folders_if_needed()


func purge_user_folders_if_needed() -> void:
	var current_version: String = Utils.get_application_config_version()
	var previous_version: String = _device_settings.game_version
	
	if previous_version == "" or Utils.compare_versions(previous_version, "2.1.3") < 0:
		Log.trace("UserDataManager: Version difference detected, need to purge user folder to avoid data incompatibility")
		# Close the language database before deleting its folder. On Windows the
		# OS locks open files, so an open language.db would make the deletion of
		# language_resources fail and leave a half-emptied, corrupted pack behind.
		Database.close()

		var dir: DirAccess = DirAccess.open("user://")
		var error: Error = DirAccess.get_open_error()
		if error != OK:
			Log.error("UserDataManager: Could not open user:// directory for cleanup. Error: %s" % error_string(error))
			return
		if not dir:
			Log.warn("UserDataManager: Could not open user:// directory for cleanup.")
			return
		var purge_error: Error = OK
		dir.list_dir_begin()
		var file_name: String = dir.get_next()
		while file_name != "":
			if dir.current_is_dir() and file_name != "." and file_name != ".." and file_name.to_lower() != "logs":
				var delete_error: Error = Utils.delete_directory_recursive("user://".path_join(file_name))
				if delete_error != OK and purge_error == OK:
					purge_error = delete_error
			file_name = dir.get_next()
		dir.list_dir_end()

		if purge_error != OK:
			# Keep the previous version untouched so the purge runs again on the
			# next launch instead of leaving incompatible or corrupted data in
			# place. This avoids the app booting on a partially deleted pack.
			Log.error("UserDataManager: Purge failed (%s), it will be retried on next launch" % error_string(purge_error))
			return

		Log.trace("UserDataManager: Purge completed")
		_device_settings.game_version = current_version
		ResourceSaver.save(_device_settings, "user://device_settings.tres")


func clear_all_local_data() -> void:
	var error: Error = Utils.clean_dir("user://")
	if error != OK:
		Log.error("UserDataManager: Could not clean user:// directory. Error: %s" % error_string(error))
		return
	Log.warn("UserDataManager: All local user data cleared from user://")


func _process(_delta: float) -> void:
	if Engine.is_editor_hint():
		return # Do nothing in editor mode
	if synchronization_timer_running:
		now = Time.get_ticks_msec()
		real_delta = now - last_time
		last_time = now
		synchronization_timer += real_delta
		if synchronization_timer >= synchronization_time_limit:
			synchronization_timer = 0
			Log.info("UserDataManager: Synchronization timer reached, launching synchronization")
			user_database_synchronizer.synchronize()

#region synchronization

## Uploads the per-answer logs waiting on this device, in the background. Nothing for
## a guest, which no server knows.
func upload_raw_logs() -> void:
	if teacher_settings == null or is_guest() or is_researcher() or not raw_log_uploader.is_inside_tree():
		return
	raw_log_uploader.run_pass()


## Asks the server how many research requests wait for this account's answer, and which
## researchers changed name, and keeps the counts for the settings button's badge. Nothing for a guest, which no
## server knows; nothing changes when the server cannot be reached.
func refresh_research_requests() -> void:
	if teacher_settings == null or is_guest() or teacher_settings.token.is_empty():
		return
	var res: Dictionary = await Research.api().research_shares()
	if teacher_settings == null or res.get("code", 0) != 200 or not res.get("body") is Dictionary:
		return
	take_research_shares(res.body as Dictionary)


## Keeps what `body`, a /research_shares answer, changes in the badge: the requests
## waiting for an answer, and the researchers' changes of name not seen on this device.
func take_research_shares(body: Dictionary) -> void:
	if teacher_settings == null:
		return
	_keep_research_counts(int(body.get("pending_incoming_count", 0)),
			Research.unseen_renames(body, teacher_settings.research_renames_seen).size())


## The educator has seen every change of name in `body`, a /research_shares answer.
## Only these are remembered: a change the server no longer sends is forgotten.
func mark_research_renames_seen(body: Dictionary) -> void:
	if teacher_settings == null:
		return
	var renames: Dictionary[int, String] = Research.renames(body)
	if teacher_settings.research_renames_seen != renames:
		teacher_settings.research_renames_seen = renames
		save_teacher_settings()
	_keep_research_counts(teacher_settings.research_pending_count, 0)


func _keep_research_counts(pending: int, unseen_renames: int) -> void:
	pending = maxi(pending, 0)
	if teacher_settings.research_pending_count == pending \
			and teacher_settings.research_renames_unseen_count == unseen_renames:
		return
	teacher_settings.research_pending_count = pending
	teacher_settings.research_renames_unseen_count = unseen_renames
	save_teacher_settings()
	research_badge_count_changed.emit(get_research_badge_count())


## How many research requests wait for this account's answer, as the server last said.
func get_research_pending_count() -> int:
	return teacher_settings.research_pending_count if teacher_settings else 0


## What the badge on the way to the research screen shows: the requests to answer, and
## the researchers' changes of name not seen yet.
func get_research_badge_count() -> int:
	return get_research_pending_count() + (teacher_settings.research_renames_unseen_count if teacher_settings else 0)


func start_synchronization_timer() -> void:
	if not synchronization_timer_running:
		synchronization_timer = 0
		synchronization_timer_running = true
		Log.trace("UserDataManager: Synchronization timer started")


func stop_synchronization_timer() -> void:
	synchronization_timer_running = false
	Log.trace("UserDataManager: Synchronization timer stopped")

#endregion

#region Registering and logging in

func register(register_settings: TeacherSettings) -> bool:
	if not register_settings:
		Log.warn("UserDataManager: Register: Function called with invalid register_settings")
		return false
	
	var folder: String = folder_of(register_settings)
	if folder.is_empty():
		Log.error("UserDataManager: Register: the account has neither an ID nor an email to name its folder")
		return false
	# Handles device settings
	var device_settings: DeviceSettings = get_device_settings()
	device_settings.teacher = folder
	# A researcher has no devices: nothing on this one is ever played.
	device_settings.device_id = 0 if register_settings.is_researcher() else 1
	_save_device_settings()
	
	# Save the teacher settings on disk
	DirAccess.make_dir_recursive_absolute(get_teacher_folder())
	teacher_settings = register_settings
	save_teacher_settings()
	Log.info("UserDataManager: Register successful for user %s" % Log.mask_identifier(register_settings.identifier()))
	return true


# Allow the user to log-in from the server
func login(infos: Dictionary) -> bool:
	if not _device_settings:
		Log.error("UserDataManager: User cannot login because they have no _device_settings.")
		return false
		
	if not infos:
		Log.error("UserDataManager: User cannot login because they have no _device_settings.")
		return false
	
	var email: String = infos.email if infos.get("email") is String else ""
	var phone: String = infos.phone if infos.get("phone") is String else ""
	if email.is_empty() and phone.is_empty():
		Log.error("UserDataManager: User cannot login because the server sent neither an email nor a phone.")
		return false
	
	# A researcher has no account type ("account_type": null); an educator always has one.
	var researcher: bool = TeacherSettings.role_from_name(str(infos.get("role", ""))) == TeacherSettings.Role.RESEARCHER
	if not researcher and not infos.has("account_type"):
		Log.error("UserDataManager: User cannot login because they have no account_type.")
		return false
	
	if not researcher and (not (infos.account_type is int or infos.account_type is float) \
			or infos.account_type < 0 or infos.account_type > 1):
		Log.error("UserDataManager: User cannot login because they have invalid account_type: " + str(infos.account_type))
		return false
	
	if not infos.has("token") or not infos.token:
		Log.error("UserDataManager: User cannot login because they have no token.")
		return false

	var account_id: int = account_id_of(infos)
	if account_id <= 0:
		Log.error("UserDataManager: User cannot login because the server's answer names no account.")
		return false
	var folder: String = account_folder_name(account_id)
	
	# A guest on this device registered as this account, whose answer was lost --
	# or registered and not yet moved -- becomes the account's data here, rather than
	# being left behind beside an empty folder.
	var adopted: bool = adopt_guest_for(infos)
	# Where the system refused the move, the account still lives in the guest folder
	# until a later launch moves it; pointing the device at an empty folder instead
	# would hide all of it.
	var unmoved: bool = adopted and _guest_folder_holds_account(folder)
	if not adopted:
		# Signed in here before by a 3.x version, the account's data is in a folder
		# named after its email. It moves to its ID's now, or stays where it is until
		# a later sign-in when the system refuses the move.
		folder = _move_legacy_account_folder(email, account_id)

	# Handles device settings
	_device_settings.teacher = GUEST_FOLDER if unmoved else folder
	_save_device_settings()
	
	var path: String = get_teacher_settings_path()
	
	# Create the folder locally if it does not exist.
	if not FileAccess.file_exists(path):
		DirAccess.make_dir_recursive_absolute(get_teacher_folder())
		teacher_settings = TeacherSettings.new()
	else:
		teacher_settings = safe_load_and_fix_resource(path, 
				["res://resources/user/children_data.gd"],
				["res://resources/user/student_data.gd"]) as TeacherSettings
	
	_update_teacher_settings(infos)
	# Not in update_from_dict for an answer without it: /login names the account in
	# its token only.
	teacher_settings.account_id = account_id
	save_teacher_settings()
	
	if teacher_settings.is_researcher():
		# No devices: a researcher's app shows the research home and nothing to play.
		_device_settings.device_id = 0
		_save_device_settings()
	elif teacher_settings.students.keys().size() == 1:
		set_device_id(teacher_settings.students.keys()[0] as int)
	apply_account_language()
	
	Log.info("UserDataManager: Login successful for teacher %s" % Log.mask_identifier(email if not email.is_empty() else phone))
	return true


## The folder of the account whose ID on the server is `account_id`, under user://.
static func account_folder_name(account_id: int) -> String:
	return "%s%d" % [ACCOUNT_FOLDER_PREFIX, account_id]


## The folder `settings` keeps its data in: its ID's, or its email's for an account
## a 3.x version saved and that has no ID yet. "" when it has neither.
static func folder_of(settings: TeacherSettings) -> String:
	if settings.account_id > 0:
		return account_folder_name(settings.account_id)
	return settings.email


## The account a sign-in answer is about: its "ID" when it gives one, otherwise the
## one its token names (/login and /register name it nowhere else). 0 when neither does.
static func account_id_of(infos: Dictionary) -> int:
	var id: Variant = infos.get("ID")
	if (id is int or id is float) and int(id) > 0:
		return int(id)
	return account_id_from_token(str(infos.get("token", "")))


## The account ID a server token carries, 0 when it is not one.
##
## Read, not verified: the token is the server's to check, and this only tells the
## device which folder is the account's. Every token the server issues, a 3.x one
## included, carries the account's "ID" in its payload.
static func account_id_from_token(token: String) -> int:
	var parts: PackedStringArray = token.split(".")
	if parts.size() != 3 or parts[1].is_empty():
		return 0
	var payload: String = parts[1].replace("-", "+").replace("_", "/")
	while payload.length() % 4 != 0:
		payload += "="
	var parsed: Variant = JSON.parse_string(Marshalls.base64_to_raw(payload).get_string_from_utf8())
	if not (parsed is Dictionary):
		return 0
	var id: Variant = (parsed as Dictionary).get("ID")
	if (id is int or id is float) and int(id) > 0:
		return int(id)
	return 0


## Moves the folder a 3.x version kept the account `account_id` in, named after its
## `email`, to the account's own, and returns the folder the account is in now.
##
## Never loses or mixes anything: the folder is renamed, or copied where renaming is
## refused (see _move_directory), and the email's is only deleted once the copy is
## whole. When the account's folder exists already -- signed in by this version
## before, while a 3.x copy stayed behind -- the account keeps its own and the old one
## is left untouched. When the move fails the account stays in the old folder, and
## the next launch or sign-in tries again.
func _move_legacy_account_folder(email: String, account_id: int) -> String:
	var target: String = account_folder_name(account_id)
	if email.is_empty():
		return target
	var legacy_path: String = "user://".path_join(email)
	var target_path: String = "user://".path_join(target)
	if not DirAccess.dir_exists_absolute(legacy_path) \
			or FileAccess.file_exists(legacy_path.path_join(MOVED_MARKER)):
		return target
	if DirAccess.dir_exists_absolute(target_path) \
			and not FileAccess.file_exists(target_path.path_join(INCOMPLETE_COPY_MARKER)):
		Log.warn("UserDataManager: %s and %s both exist; the account keeps %s, the other is left as it is"
				% [legacy_path, target_path, target_path])
		return target
	var move_error: Error = _move_directory(legacy_path, target_path)
	if move_error != OK:
		Log.warn("UserDataManager: Cannot move %s to %s yet: %s" % [legacy_path, target_path, error_string(move_error)])
		return email
	Log.info("UserDataManager: The account's data moved from %s to %s" % [legacy_path, target_path])
	return target


## Moves the signed-in account's folder to its ID's at launch, for a device a 3.x
## version signed in -- the device stays signed in through the update, so no sign-in
## would ever do it. The ID comes from the token kept in the account's settings.
func _move_signed_in_account_folder() -> void:
	var folder: String = get_device_settings().teacher
	if folder.is_empty() or folder == GUEST_FOLDER or folder.begins_with(ACCOUNT_FOLDER_PREFIX):
		return
	var path: String = _get_teacher_settings_path(folder)
	if not FileAccess.file_exists(path):
		return
	var held: TeacherSettings = safe_load_and_fix_resource(path,
			["res://resources/user/children_data.gd"],
			["res://resources/user/student_data.gd"], true) as TeacherSettings
	if not held:
		return
	var account_id: int = held.account_id if held.account_id > 0 else account_id_from_token(held.token)
	if account_id <= 0:
		Log.warn("UserDataManager: The account in %s names no ID; its folder stays where it is" % folder)
		return
	var moved_to: String = _move_legacy_account_folder(folder, account_id)
	if moved_to == folder:
		return
	_device_settings.teacher = moved_to
	_save_device_settings()


## Safely loads a resource from the given path.  
## If the file contains outdated text patterns (old_texts), they are replaced with new ones before loading.  
##
## `from_disk` skips the resource cache. A path read once stays cached as that first
## instance, so a file rewritten since -- the guest's settings replaced by the
## account's during a registration -- would otherwise be read back as it was.
func safe_load_and_fix_resource(path: String, old_texts: Array[String], new_texts: Array[String],
		from_disk: bool = false) -> Resource:
	if not FileAccess.file_exists(path):
		Log.error("UserDataManager: File not found: " + path)
		return null
	var cache_mode: ResourceLoader.CacheMode = ResourceLoader.CACHE_MODE_IGNORE if from_disk \
			else ResourceLoader.CACHE_MODE_REUSE
	if old_texts.size() != new_texts.size():
		Log.error(
				"UserDataManager: Safe load and fix resource: Mismatching text arrays for %s (old: %d, new: %d)" % [
						path, old_texts.size(), new_texts.size(),
				]
		)
		return ResourceLoader.load(path, "", cache_mode)
	var content: String = FileAccess.get_file_as_string(path)
	var replacement_made: bool = false
	for index: int in range(old_texts.size()):
		if content.find(old_texts[index]) != -1:
			Log.trace("UserDataManager: Fix resource:" + path)
			content = content.replace(old_texts[index], new_texts[index])
			replacement_made = true
	if replacement_made:
		var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
		var error: Error = FileAccess.get_open_error()
		if error != OK:
			Log.error("UserDataManager: Safe load and fix resource: Cannot open file %s. Error: %s" % [path, error_string(error)])
		elif file == null:
			Log.error("UserDataManager: Safe load and fix resource: Cannot open file %s. File is null" % path)
		else:
			file.store_string(content)
			file.close()
	var resource: Resource = ResourceLoader.load(path, "", cache_mode)
	if resource == null:
		Log.error("UserDataManager: Loading failed after correction: " + path)
	else:
		Log.trace("UserDataManager: Loading success: " + path)
	return resource


func set_device_id(device: int) -> bool:
	if not _device_settings:
		Log.warn("UserDataManager: SetDeviceID: Function called with no device settings loaded")
		return false
	
	if not device:
		Log.warn("UserDataManager: SetDeviceID: Function called with invalid device ID")
		return false
	
	_device_settings.device_id = device
	_save_device_settings()
	Log.trace("UserDataManager: Device ID set to %d" % device)
	return true


func logout() -> void:
	if student:
		# Closed while the account is still here to tell the server.
		_end_student_session()
	_device_settings.teacher = ""
	_device_settings.device_id = 0
	_save_device_settings()
	teacher_settings = null
	if student:
		student = ""
	student_locale = ""
	# Back to the device's own language, which is what a signed-out device speaks.
	apply_account_language()
	Log.info("UserDataManager: Logout complete - device, teacher, and student data cleared")


## Signs the device out of the server, which no longer takes its tokens: revoked by a
## password reset or "sign out everywhere", the account deleted, or a refresh refused.
##
## Only the tokens go: the account's folder stays, every save in it, and the next
## sign-in to the account finds them. The device stays on the account for now, so a
## child playing carries on as if offline; the next launch, and the settings, ask for
## the sign-in (EntryFlow: no token, no session).
func end_server_session(reason: String) -> void:
	if not teacher_settings or teacher_settings.is_guest or teacher_settings.token.is_empty():
		return
	Log.warn("UserDataManager: Signed out of the server (%s); the account's data stays on this device" % reason)
	teacher_settings.forget_tokens()
	save_teacher_settings()
	stop_synchronization_timer()
	session_lost = true


## Signs the account out of this device for good: its tokens are forgotten on disk
## too, so nothing left in its folder can reach the server. The data stays for the
## next sign-in.
func sign_out() -> void:
	if teacher_settings and not teacher_settings.is_guest:
		teacher_settings.forget_tokens()
		save_teacher_settings()
	logout()


func delete_teacher_data() -> void:
	if DirAccess.dir_exists_absolute(get_teacher_folder()):
		Utils.delete_directory_recursive(get_teacher_folder())
		Log.info("UserDataManager: Teacher data deleted from %s" % get_teacher_folder())
	else:
		Log.warn("UserDataManager: No teacher data folder found at %s" % get_teacher_folder())


func student_exists(code: String) -> bool:
	if not _device_settings:
		Log.trace("UserDataManager: StudentExists: Function failed because of invalid _device_settings")
		return false
	if not teacher_settings:
		Log.trace("UserDataManager: StudentExists: Function failed because of invalid teacher_settings")
		return false
	if not teacher_settings.students.has(_device_settings.device_id):
		Log.warn("UserDataManager: StudentExists: Function failed because of device ID %d not in students dictionary" % _device_settings.device_id)
		return false
	var students: Array[StudentData] = teacher_settings.students[_device_settings.device_id] as Array[StudentData]
	if students:
		for stud: StudentData in students:
			if int(stud.code) == int(code):
				return true
	return false


func login_student(code: String) -> bool:
	if is_researcher():
		# A researcher's account has no students, so no code is ever one of theirs.
		Log.warn("UserDataManager: LoginStudent: refused on a researcher's account")
		return false
	if not _device_settings:
		Log.warn("UserDataManager: LoginStudent: Function failed because of invalid _device_settings")
		return false
	if not teacher_settings:
		Log.warn("UserDataManager: LoginStudent: Function failed because of invalid teacher_settings")
		return false
	if not teacher_settings.students.has(_device_settings.device_id):
		Log.warn("UserDataManager: LoginStudent: Function failed because of device ID %d not in students dictionary" % _device_settings.device_id)
		return false
	
	var students: Array[StudentData] = teacher_settings.students[_device_settings.device_id] as Array[StudentData]
	if students:
		for stud: StudentData in students:
			if int(stud.code) == int(code):
				var locale: String = teacher_settings.locale_of(stud)
				if not is_pack_installed(locale):
					Log.warn("UserDataManager: LoginStudent: the %s pack student %s plays in is not installed" % [locale, code])
					return false
				# The pack first: the saves are read against it as they load.
				open_pack(locale)
				student_locale = locale
				student = code
				_start_student_session()
				# With the student's pack open: the old logs name words by their text,
				# which only that pack turns into ids.
				LessonLogger.convert_legacy_logs(get_student_folder())
				Log.info("UserDataManager: Student %s logged in" % code)
				return true
	
	Log.warn("UserDataManager: LoginStudent: Code not found: " + code)
	return false


func logout_student() -> bool:
	if not _device_settings:
		Log.warn("UserDataManager: LogoutStudent: Function failed because of invalid _device_settings")
		return false
	if not teacher_settings:
		Log.warn("UserDataManager: LogoutStudent: Function failed because of invalid teacher_settings")
		return false
	
	_end_student_session()
	student = ""
	student_locale = ""
	# The screens between two children speak the account's pack.
	open_pack(get_language())
	Log.info("UserDataManager: Student logged out")
	return true


func get_student_session_id() -> String:
	return student_session_id


## Opens a session for the student who has just logged in, and tells the server it
## started. Whatever the server does not take now, the synchronization sends.
func _start_student_session() -> void:
	student_session_id = new_session_id()
	_session_played_ms = 0
	_session_resumed_at = Time.get_ticks_msec()
	_session_paused = false
	_student_sessions = _load_student_sessions()
	_student_sessions.start(student_session_id, ClientTime.now_with_offset())
	Log.trace("UserDataManager: New student session %s" % student_session_id)
	_send_session(int(student), student_locale, student_session_id)


## Closes the session being played, at its end and with the time played, and tells
## the server.
func _end_student_session() -> void:
	if student_session_id.is_empty() or _student_sessions == null:
		student_session_id = ""
		return
	_checkpoint_student_session()
	var ended_id: String = student_session_id
	student_session_id = ""
	_send_session(int(student), student_locale, ended_id)


## Records where the session stands, as if it ended now: the app may never come back
## from a pause, and the session then keeps this end.
func _checkpoint_student_session() -> void:
	if student_session_id.is_empty() or _student_sessions == null:
		return
	var played_ms: int = _session_played_ms
	if not _session_paused:
		played_ms += Time.get_ticks_msec() - _session_resumed_at
	_student_sessions.checkpoint(student_session_id, ClientTime.now_with_offset(), floori(played_ms / 1000.0))


## Whether coming back at `now_unix` from the pause is another sitting: the pause was
## long, or the day changed, or the clock was set back.
func _is_another_sitting(now_unix: float) -> bool:
	var away: float = now_unix - _session_paused_at
	return away < 0.0 or away > SESSION_MAX_PAUSE_S \
			or ClientTime.local_date(now_unix) != ClientTime.local_date(_session_paused_at)


## The student comes back to a session left at its last checkpoint: it stays there,
## and another one starts. A tablet put down without a logout would otherwise have
## one session of several days, which the server refuses.
func _start_another_sitting() -> void:
	var ended_id: String = student_session_id
	student_session_id = ""
	_send_session(int(student), student_locale, ended_id)
	_start_student_session()


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_CLOSE_REQUEST:
			if student_session_id.is_empty() or _session_paused:
				return
			_session_played_ms += Time.get_ticks_msec() - _session_resumed_at
			_session_paused = true
			_session_paused_at = Time.get_unix_time_from_system()
			_checkpoint_student_session()
		NOTIFICATION_APPLICATION_RESUMED, NOTIFICATION_APPLICATION_FOCUS_IN:
			if student_session_id.is_empty() or not _session_paused:
				return
			if _is_another_sitting(Time.get_unix_time_from_system()):
				_start_another_sitting()
				return
			_session_paused = false
			_session_resumed_at = Time.get_ticks_msec()


## Sends `session_id` of `code` in `locale` as it stands, and records what the server
## took. A guest is unknown to the server, which would only refuse it: its sessions
## wait for the account it may become.
func _send_session(code: int, locale: String, session_id: String) -> void:
	if is_guest() or teacher_settings == null:
		return
	var sessions: UserSessions = get_student_sessions(code, locale)
	if sessions == null:
		return
	var session: Dictionary = sessions.find(session_id)
	if session.is_empty():
		return
	var item: Dictionary = UserSessions.payload(session)
	var res: Dictionary = await (ServerManager as ServerManagerClass).submit_student_session(code, item, locale)
	if res.code != 200 or teacher_settings == null:
		# Offline, or refused, or the account signed out since: the next
		# synchronization of the account carries it.
		return
	# Read again: the student may have logged out while the request was out.
	sessions = get_student_sessions(code, locale)
	if sessions != null:
		sessions.mark_synced([item], student_session_id)
		save_student_sessions(code, locale, sessions)


## A new session id: a random UUID, which the server takes as is.
static func new_session_id() -> String:
	var bytes: PackedByteArray = Crypto.new().generate_random_bytes(16)
	bytes[6] = (bytes[6] & 0x0f) | 0x40
	bytes[8] = (bytes[8] & 0x3f) | 0x80
	var hex: String = bytes.hex_encode()
	return "%s-%s-%s-%s-%s" % [hex.substr(0, 8), hex.substr(8, 4), hex.substr(12, 4), hex.substr(16, 4), hex.substr(20, 12)]

#endregion

#region Guest account

## Whether the account signed in here is a researcher's: no students, no game, no
## synchronization. See Research.
func is_researcher() -> bool:
	return teacher_settings != null and teacher_settings.is_researcher()


## True when the account signed in on this device is a guest.
func is_guest() -> bool:
	return teacher_settings != null and teacher_settings.is_guest


## True when this device holds a guest account, signed in or not.
func guest_exists() -> bool:
	return FileAccess.file_exists(_get_teacher_settings_path(GUEST_FOLDER)) \
			and not FileAccess.file_exists("user://".path_join(GUEST_FOLDER).path_join(MOVED_MARKER))


## Makes `settings` this device's guest account and signs it in.
##
## Whatever is in the guest folder already is set aside, never deleted: this is only
## reached when there was no guest to resume, so anything there is a guest that could
## not be opened -- a settings file that would not load, while every student's
## progress beside it may be intact. It stays on the device, renamed, where it can
## still be recovered by hand. A folder already copied to its account is the one
## exception: its copy exists, so it is deleted.
##
## The device only points at the guest once the guest is on disk: pointing it first
## would leave a device signed in to nothing if the save failed.
func create_guest(settings: TeacherSettings) -> bool:
	if not settings:
		Log.warn("UserDataManager: CreateGuest: called without settings")
		return false
	var folder: String = "user://".path_join(GUEST_FOLDER)
	if FileAccess.file_exists(folder.path_join(MOVED_MARKER)):
		Utils.delete_directory_recursive(folder)
	if DirAccess.dir_exists_absolute(folder):
		var aside: String = "user://%s_unreadable_%d" % [GUEST_FOLDER, int(Time.get_unix_time_from_system())]
		var aside_error: Error = DirAccess.rename_absolute(folder, aside)
		if aside_error != OK:
			Log.error("UserDataManager: CreateGuest: cannot set the old guest aside: %s" % error_string(aside_error))
			return false
		Log.warn("UserDataManager: CreateGuest: an unreadable guest was set aside at %s" % aside)

	settings.is_guest = true
	settings.email = ""
	settings.phone = ""
	settings.account_id = 0
	settings.forget_tokens()
	settings.registering_as = ""
	settings.last_modified = Time.get_datetime_string_from_system(true)

	var error: Error = DirAccess.make_dir_recursive_absolute(folder)
	if error != OK:
		Log.error("UserDataManager: CreateGuest: cannot create %s: %s" % [folder, error_string(error)])
		return false
	var save_error: Error = ResourceSaver.save(settings, _get_teacher_settings_path(GUEST_FOLDER))
	if save_error != OK:
		Log.error("UserDataManager: CreateGuest: cannot save the guest: %s" % error_string(save_error))
		return false
	teacher_settings = settings
	_device_settings.teacher = GUEST_FOLDER
	_device_settings.device_id = _only_device_of(settings)
	_save_device_settings()
	Log.info("UserDataManager: Guest account created with %d students" % settings.get_number_of_students())
	return true


## Signs this device back into what its guest folder holds.
##
## Usually the guest. But a registration whose move could not be finished leaves the
## account itself in that folder, and that is resumed as the account -- signed in,
## synchronizing -- never as a guest, so there is never a second copy of it drifting
## apart from the first.
func resume_guest() -> bool:
	if not guest_exists():
		Log.warn("UserDataManager: ResumeGuest: no guest account on this device")
		return false
	# A registration whose move was refused earlier is tried again first.
	_complete_pending_registration()
	if not guest_exists():
		return false
	_device_settings.teacher = GUEST_FOLDER
	teacher_settings = null
	_load_teacher_settings()
	if not teacher_settings:
		# _load_teacher_settings has already signed the device out and said why.
		return false
	if not teacher_settings.is_guest and not teacher_settings.is_signed_in_account():
		Log.error("UserDataManager: ResumeGuest: the guest folder holds neither a guest nor an account")
		teacher_settings = null
		_device_settings.teacher = ""
		_save_device_settings()
		return false
	if not teacher_settings.students.has(_device_settings.device_id):
		_device_settings.device_id = _only_device_of(teacher_settings)
	_save_device_settings()
	if teacher_settings.is_guest:
		Log.info("UserDataManager: Guest account resumed")
	else:
		Log.info("UserDataManager: Account %s resumed from the guest folder it has not left yet"
				% Log.mask_identifier(teacher_settings.identifier()))
	return true


## Notes, on the guest, the identifier it is about to be registered under: the email
## or the phone number in international form, as the server normalised it.
##
## Written before the request goes out, because its answer can be lost -- a timeout,
## the app killed in the background -- after the server has created the account. The
## note is what lets that account claim this guest later; see adopt_guest_for.
func note_guest_registration(identifier: String) -> void:
	if not is_guest():
		return
	teacher_settings.registering_as = identifier
	save_teacher_settings()


## Joins this device's guest to the account just signed in, when the guest is that
## account's. Returns true when it did.
##
## The guest is the account's when it was being registered under this account's email
## or phone -- the answer lost, the account created anyway -- or was registered as
## this account and not yet moved. Its codes must also be exactly the account's: the
## registration sent them, so a different set means a different account, whatever
## the identifier says.
##
## Never on a matching set of codes alone. They are drawn from 90, so on a shared
## tablet another teacher's account could hold the same ones, and would quietly
## take this guest's children's progress with it.
func adopt_guest_for(infos: Dictionary) -> bool:
	var email: String = infos.email if infos.get("email") is String else ""
	var phone: String = infos.phone if infos.get("phone") is String else ""
	var account_id: int = account_id_of(infos)
	var path: String = _get_teacher_settings_path(GUEST_FOLDER)
	if (email.is_empty() and phone.is_empty()) or account_id <= 0 or not guest_exists():
		return false
	var guest: TeacherSettings = safe_load_and_fix_resource(path,
			["res://resources/user/children_data.gd"],
			["res://resources/user/student_data.gd"], true) as TeacherSettings
	if not guest:
		return false
	var claimed: bool = false
	if guest.is_guest:
		claimed = not guest.registering_as.is_empty() and guest.registering_as in [email, phone]
	else:
		claimed = guest.account_id == account_id or (guest.account_id <= 0 and not email.is_empty() and guest.email == email)
	if not claimed:
		return false
	var identifier: String = email if not email.is_empty() else phone
	if not same_codes(guest, infos.get("students", {})):
		Log.warn("UserDataManager: AdoptGuest: %s does not hold the guest's codes; the guest stays" % Log.mask_identifier(identifier))
		return false
	var registered: TeacherSettings = guest.detached_copy()
	registered.email = email
	registered.phone = phone
	registered.account_id = account_id
	registered.take_tokens(infos)
	registered.take_consents(infos)
	if infos.has("last_modified") and infos.last_modified is String:
		registered.last_modified = infos.last_modified
	Log.info("UserDataManager: The guest on this device belongs to %s; joining it" % Log.mask_identifier(identifier))
	return register_guest(registered)


## Whether `students`, as the server sends them (device -> list of students), holds
## exactly the codes of `settings`.
static func same_codes(settings: TeacherSettings, students: Variant) -> bool:
	if not students is Dictionary:
		return false
	var server_codes: Array[int] = []
	for device: Variant in (students as Dictionary).keys():
		var device_students: Variant = (students as Dictionary)[device]
		if not device_students is Array:
			return false
		for student_dict: Variant in device_students:
			if not student_dict is Dictionary or not (student_dict as Dictionary).has("code"):
				return false
			server_codes.append(int(str((student_dict as Dictionary)["code"])))
	var local_codes: Array[int] = []
	for student_data: StudentData in settings.get_all_students_data():
		local_codes.append(student_data.code)
	server_codes.sort()
	local_codes.sort()
	return not local_codes.is_empty() and server_codes == local_codes


## Turns the guest account into the account the server has just registered.
##
## In steps, each of which leaves a device that works if the app stops there:
##
## 0. The account's address is noted on the device.
## 1. The account's settings replace the guest's, in the guest folder. From here the
##    device is signed in to the account -- with its token, synchronizing -- only
##    from a folder still called "guest". Nothing has moved, so nothing can be lost.
## 2. The folder is renamed to the account's, or copied where renaming is refused.
## 3. The device points at the account's folder and the note is cleared.
##
## An interrupted or refused step 2 or 3 is finished at the next launch, from the
## note -- see _complete_pending_registration. A note left without step 1 is simply
## dropped there: the guest is still a guest, and the address it was being registered
## under is on it, for adopt_guest_for.
##
## Every student's progress, remediation and boss data comes along untouched, and the
## guest folder is gone afterwards, so "Continue as guest" starts a brand-new guest.
## The synchronization that follows pushes the progress up: the server has none for
## these students yet, so every local timestamp is newer than its.
##
## `registered` must carry the account's ID, its email or phone, the token and the
## server's last_modified.
func register_guest(registered: TeacherSettings) -> bool:
	if not registered or not registered.is_signed_in_account() or registered.account_id <= 0:
		Log.error("UserDataManager: RegisterGuest: the registration is incomplete")
		return false
	var folder: String = folder_of(registered)
	registered.is_guest = false
	registered.registering_as = ""
	registered.student_languages_to_send = true
	var guest_folder: String = "user://".path_join(GUEST_FOLDER)

	if not DirAccess.dir_exists_absolute(guest_folder) \
			or FileAccess.file_exists(guest_folder.path_join(MOVED_MARKER)):
		# Nothing left to move: an earlier attempt moved it and stopped before the
		# device followed, or there was no guest data at all. Never delete anything
		# here -- the account's folder may hold the guest's progress already.
		var account_folder: String = "user://".path_join(folder)
		DirAccess.make_dir_recursive_absolute(account_folder)
		var late_error: Error = ResourceSaver.save(registered, _get_teacher_settings_path(folder))
		if late_error != OK:
			Log.error("UserDataManager: RegisterGuest: cannot save the account: %s" % error_string(late_error))
			return false
		teacher_settings = registered
		_point_device_at(folder)
		return true

	# Step 0.
	_device_settings.pending_account = folder
	_save_device_settings()

	# Step 1.
	var save_error: Error = ResourceSaver.save(registered, _get_teacher_settings_path(GUEST_FOLDER))
	if save_error != OK:
		Log.error("UserDataManager: RegisterGuest: cannot save the account over the guest: %s"
				% error_string(save_error))
		_device_settings.pending_account = ""
		_save_device_settings()
		return false
	teacher_settings = registered
	Log.info("UserDataManager: Guest account registered as %s" % Log.mask_identifier(registered.identifier()))

	# Steps 2 and 3.
	_complete_pending_registration()
	return true


## Finishes moving a registered guest into its account's folder, if one is pending.
##
## Called at launch, before the account is loaded, and by register_guest and
## resume_guest. Safe to call any number of times, and after a crash at any point:
##
## - Nothing moves unless the guest folder already holds the account (step 1 done).
## - A folder in the way is deleted only when it is an unfinished copy of our own,
##   carrying INCOMPLETE_COPY_MARKER. Any other is set aside, renamed, never deleted:
##   it can be the account's own folder, made by signing in to it meanwhile.
## - The guest folder is only deleted once a full copy of it exists.
func _complete_pending_registration() -> void:
	# The account's folder name: account_<ID>, or an email for a registration a 3.x
	# version left pending.
	var folder: String = get_device_settings().pending_account
	if folder.is_empty():
		return
	var guest_folder: String = "user://".path_join(GUEST_FOLDER)
	var account_folder: String = "user://".path_join(folder)
	var already_moved: bool = not DirAccess.dir_exists_absolute(guest_folder) \
			or FileAccess.file_exists(guest_folder.path_join(MOVED_MARKER))
	if not already_moved:
		if not _guest_folder_holds_account(folder):
			# Step 1 never happened: there is no account here to move. The guest keeps
			# the identifier on it, for adopt_guest_for.
			Log.info("UserDataManager: Registration as %s never reached this device; dropping the note" % folder)
			_device_settings.pending_account = ""
			_save_device_settings()
			return
		if DirAccess.dir_exists_absolute(account_folder):
			if FileAccess.file_exists(account_folder.path_join(INCOMPLETE_COPY_MARKER)):
				Utils.delete_directory_recursive(account_folder)
			else:
				var aside: String = "%s_previous_%d" % [account_folder, int(Time.get_unix_time_from_system())]
				var aside_error: Error = DirAccess.rename_absolute(account_folder, aside)
				if aside_error != OK:
					Log.warn("UserDataManager: Cannot set %s aside yet: %s" % [account_folder, error_string(aside_error)])
					return
				Log.warn("UserDataManager: %s was in the way of the registered guest; set aside at %s"
						% [account_folder, aside])
		var move_error: Error = _move_directory(guest_folder, account_folder)
		if move_error != OK:
			# The account works from the guest folder meanwhile; the next launch tries again.
			Log.warn("UserDataManager: Cannot move the registered guest to %s yet: %s"
					% [account_folder, error_string(move_error)])
			if _device_settings.teacher == folder:
				_device_settings.teacher = GUEST_FOLDER
				_save_device_settings()
			return
	if not FileAccess.file_exists(_get_teacher_settings_path(folder)):
		Log.error("UserDataManager: Pending registration for %s, but its folder holds no account" % folder)
		_device_settings.pending_account = ""
		_save_device_settings()
		return
	_point_device_at(folder)


## Whether the guest folder holds the account whose folder is `folder`: step 1 done.
func _guest_folder_holds_account(folder: String) -> bool:
	var path: String = _get_teacher_settings_path(GUEST_FOLDER)
	if not FileAccess.file_exists(path):
		return false
	var held: TeacherSettings = safe_load_and_fix_resource(path,
			["res://resources/user/children_data.gd"],
			["res://resources/user/student_data.gd"], true) as TeacherSettings
	return held != null and not held.is_guest and folder_of(held) == folder and not held.token.is_empty()


## Points the device at an account's folder and clears any pending registration.
func _point_device_at(folder: String) -> void:
	if _device_settings.teacher == GUEST_FOLDER or _device_settings.teacher == folder:
		_device_settings.teacher = folder
	_device_settings.pending_account = ""
	_save_device_settings()
	Log.info("UserDataManager: Registered guest now lives at %s" % "user://".path_join(folder))


## Moves a folder, by renaming it where the system allows and by copying it where it
## does not -- a file held open on Windows refuses the rename, not the copy.
##
## Never copies into a folder that is not an unfinished copy of its own: it would mix
## somebody's data into the account. The copy is marked unfinished until its last file
## is in place, and the source is only deleted after that -- or, where deleting is
## refused, marked as moved so that nothing resumes it.
static func _move_directory(from: String, to: String) -> Error:
	if DirAccess.rename_absolute(from, to) == OK:
		return OK
	var marker: String = to.path_join(INCOMPLETE_COPY_MARKER)
	if DirAccess.dir_exists_absolute(to) and not FileAccess.file_exists(marker):
		Log.warn("UserDataManager: Cannot move %s: %s is in the way" % [from, to])
		return ERR_ALREADY_EXISTS
	Log.warn("UserDataManager: Cannot rename %s, copying it instead" % from)
	var make_error: Error = DirAccess.make_dir_recursive_absolute(to)
	if make_error != OK:
		return make_error
	var marker_file: FileAccess = FileAccess.open(marker, FileAccess.WRITE)
	if not marker_file:
		return FileAccess.get_open_error()
	marker_file.close()
	var copy_error: Error = _copy_directory(from, to)
	if copy_error != OK:
		return copy_error
	DirAccess.remove_absolute(marker)
	if Utils.delete_directory_recursive(from) != OK:
		var moved_file: FileAccess = FileAccess.open(from.path_join(MOVED_MARKER), FileAccess.WRITE)
		if moved_file:
			moved_file.close()
	return OK


static func _copy_directory(from: String, to: String) -> Error:
	var make_error: Error = DirAccess.make_dir_recursive_absolute(to)
	if make_error != OK:
		return make_error
	for file_name: String in DirAccess.get_files_at(from):
		var file_error: Error = DirAccess.copy_absolute(from.path_join(file_name), to.path_join(file_name))
		if file_error != OK:
			return file_error
	for folder_name: String in DirAccess.get_directories_at(from):
		var folder_error: Error = _copy_directory(from.path_join(folder_name), to.path_join(folder_name))
		if folder_error != OK:
			return folder_error
	return OK


## Adds a student to the guest account, on `device`. Null when the codes have run out.
func add_guest_student(device: int) -> StudentData:
	if not is_guest():
		Log.error("UserDataManager: AddGuestStudent: only a guest adds students locally")
		return null
	var student_data: StudentData = teacher_settings.add_local_student(device)
	if student_data:
		save_teacher_settings()
		Log.info("UserDataManager: Guest student %d added on device %d" % [student_data.code, device])
	return student_data


## Removes a student from the guest account, along with everything saved for them.
## Returns false, and removes nothing, for the last student.
##
## What update_configuration does once the server has removed a student, done here
## because there is no server to ask: the saves go, and a device left with no
## students stops being this tablet's device.
##
## The last student stays because an account with none is a dead end: the tablet has
## no device to sign in on, and the server refuses to register an account without
## students, so the guest could never be registered either.
func remove_guest_student(code: int) -> bool:
	if not is_guest():
		Log.error("UserDataManager: RemoveGuestStudent: only a guest removes students locally")
		return false
	if teacher_settings.get_number_of_students() <= 1:
		Log.info("UserDataManager: RemoveGuestStudent: %d is the guest's last student, kept" % code)
		return false
	teacher_settings.delete_student(code)
	teacher_settings.last_modified = Time.get_datetime_string_from_system(true)
	save_teacher_settings()
	if not _device_settings.device_id in teacher_settings.students.keys():
		_device_settings.device_id = 0
		_save_device_settings()
	_delete_inexistants_students_saves()
	Log.info("UserDataManager: Guest student %d removed" % code)
	return true


## The device to sign in on, when the account has exactly one; 0 otherwise, which
## sends the device through device selection first.
static func _only_device_of(settings: TeacherSettings) -> int:
	if settings.students.size() == 1:
		return settings.students.keys()[0] as int
	return 0

#endregion

#region Device settings

func get_device_settings_path() -> String:
	return "user://device_settings.tres"


func get_device_settings() -> DeviceSettings:
	if not _device_settings:
		_load_device_settings()
	return _device_settings


## Returns the display name of the currently logged-in student, or an empty
## string if no student is logged in or the student has no name set.
func get_current_student_name() -> String:
	if not student or not teacher_settings or not _device_settings:
		return ""
	if not teacher_settings.students.has(_device_settings.device_id):
		return ""
	var students: Array[StudentData] = teacher_settings.students[_device_settings.device_id] as Array[StudentData]
	for stud: StudentData in students:
		if stud.code == int(student):
			return stud.name
	return ""


func _load_device_settings() -> void:
	Log.info("UserDataManager: Load device settings")
	var settings_path: String = get_device_settings_path()
	if FileAccess.file_exists(settings_path):
		_device_settings = load(settings_path)
		if _device_settings:
			Log.current_level = _device_settings.log_level
			if not _device_settings.validate():
				Log.error("UserDataManager: Device settings at %s failed validation. Regenerating saved data." % ProjectSettings.globalize_path(settings_path))
				_save_device_settings()
		else:
			Log.error("UserDataManager: Failed to load device settings from %s. Recreating defaults." % ProjectSettings.globalize_path(settings_path))
	else:
		Log.warn("UserDataManager: Device settings file not found at %s. Creating defaults." % ProjectSettings.globalize_path(settings_path))
	if not _device_settings:
		_device_settings = DeviceSettings.new()
		_device_settings.init_os_language()
		_save_device_settings()


func _save_device_settings() -> void:
	var path: String = get_device_settings_path()
	Log.trace("UserDataManager: Save device settings in " + ProjectSettings.globalize_path(path))
	var error: Error = ResourceSaver.save(_device_settings, path)
	if error != OK:
		Log.error("UserDataManager: Failed to save device settings to %s. Error: %s" % [path, error_string(error)])
	else:
		Log.trace("UserDataManager: Device settings saved successfully at " + ProjectSettings.globalize_path(path))


func set_language(language: String, server_validated: bool = false) -> void:
	Log.trace("UserDataManager: Set language %s, %s" % [language, str(server_validated)] )
	if _device_settings:
		_device_settings.language = language
		_save_device_settings()
	if teacher_settings and not teacher_settings.server_language_validated:
		teacher_settings.language = language
		if server_validated:
			teacher_settings.server_language_validated = true
	apply_account_language()


## The account's language when one is signed in, the device's otherwise. It is the
## interface's language and the default pack; it is not the pack a child plays in,
## which is their own (TeacherSettings.get_student_locale).
func get_language() -> String:
	if teacher_settings and teacher_settings.language:
		return teacher_settings.language
	elif _device_settings and _device_settings.language:
		return _device_settings.language
	return OS.get_locale()


## Puts the interface in the account's language, or the device's when nobody is
## signed in, and opens that language's pack unless a child is playing in their own.
##
## The one place the interface locale is set: it follows the educator, never the pack
## of the child holding the tablet.
func apply_account_language() -> void:
	var language: String = get_language()
	TranslationServer.set_locale(language)
	if not student:
		open_pack(language)


## Gives `student_code` the language `locale`, and saves it. Every language the
## student has played in keeps its saves, so going back to one finds them where they
## left it. False when the student or the language is unknown.
##
## For a registered account the server has made the change already
## (/set_student_language), and the other devices learn it at their next
## synchronization, which carries every student's language.
func set_student_language(student_code: int, locale: String) -> bool:
	if not teacher_settings or not teacher_settings.set_student_locale(student_code, locale):
		return false
	save_teacher_settings()
	Log.info("UserDataManager: Student %d now plays in %s" % [student_code, locale])
	return true


## Changes the account's own language: the interface's, and the one new students
## start in. Nothing local is erased: every language keeps its saves, on this device.
##
## `move_students` puts every student on the new language too, what the educator
## asks for with /set_language's `apply_to_students`. Without it each student keeps
## the language they play in, including those who had none of their own and played
## in the account's.
func change_account_language(new_language: String, move_students: bool, server_validated: bool = false) -> void:
	if teacher_settings:
		if move_students:
			var moved: int = teacher_settings.move_all_students_to(new_language)
			Log.info("UserDataManager: %d students move to %s with the account" % [moved, new_language])
		else:
			teacher_settings.pin_student_languages()
		# Applied even when the server had already confirmed a language: this one replaces it.
		teacher_settings.server_language_validated = false
	set_language(new_language, server_validated)
	save_all()


## Opens the pack of `locale`, unless it is already the open one.
func open_pack(locale: String) -> void:
	if locale.is_empty():
		return
	if Database.language == locale and Database.is_open:
		return
	Log.trace("UserDataManager: Opening the %s pack" % locale)
	Database.language = locale


## The language `code` plays in, the account's when the account does not know them.
func _locale_of_student(code: String) -> String:
	var locale: String = ""
	if teacher_settings and code.is_valid_int():
		locale = teacher_settings.get_student_locale(int(code))
	return locale if not locale.is_empty() else get_language()


## Whether `text` is written as a pack locale, `ll_CC`: what the server files a
## student's data under, and what each language's save folder is called.
static func is_locale_code(text: String) -> bool:
	if text.length() != 5 or text[2] != "_":
		return false
	for index: int in [0, 1]:
		if text[index] < "a" or text[index] > "z":
			return false
	for index: int in [3, 4]:
		if text[index] < "A" or text[index] > "Z":
			return false
	return true


## Whether the pack of `locale` is on this device.
static func is_pack_installed(locale: String) -> bool:
	if locale.is_empty():
		return false
	return FileAccess.file_exists(Database.BASE_PATH.path_join(locale).path_join("language.db"))


func set_language_version(language: String, version: Dictionary) -> void:
	if _device_settings:
		_device_settings.language_versions[language] = version
		_save_device_settings()
	else:
		Log.warn("UserDataManager: Cannot set language version because device settings not found")


func _set_volume(property_name: String, value: float) -> void:
	if not _device_settings:
		return
	var volume: float = denormalize_volume(value)
	_device_settings.set(property_name, volume)
	_save_device_settings()


func _get_volume(property_name: String) -> float:
	if not _device_settings:
		return 0.0
	var volume: float = _device_settings.get(property_name)
	if volume == null:
		return 0.0
	return normalize_slider(volume)


func set_master_volume(value: float) -> void:
	_set_volume(MASTER_VOLUME_PROPERTY_NAME, value)


func set_music_volume(value: float) -> void:
	_set_volume(MUSIC_VOLUME_PROPERTY_NAME, value)


func set_voice_volume(value: float) -> void:
	_set_volume(VOICE_VOLUME_PROPERTY_NAME, value)


func set_effects_volume(value: float) -> void:
	_set_volume(EFFECTS_VOLUME_PROPERTY_NAME, value)


func get_master_volume() -> float:
	return _get_volume(MASTER_VOLUME_PROPERTY_NAME)


func get_music_volume() -> float:
	return _get_volume(MUSIC_VOLUME_PROPERTY_NAME)


func get_voice_volume() -> float:
	return _get_volume(VOICE_VOLUME_PROPERTY_NAME)


func get_effects_volume() -> float:
	return _get_volume(EFFECTS_VOLUME_PROPERTY_NAME)


func set_light_graphics(value: bool) -> void:
	if not _device_settings:
		Log.warn("UserDataManager: Cannot set light graphics because device settings not found")
		return
	if _device_settings.light_graphics == value:
		return
	_device_settings.light_graphics = value
	_save_device_settings()
	Log.info("UserDataManager: Light graphics %s" % ("enabled" if value else "disabled"))


func get_light_graphics() -> bool:
	if not _device_settings:
		# Before the device settings are read -- the splash screen, mainly -- the
		# safe answer is the full artwork, which is what every screen expects.
		return false
	return _device_settings.light_graphics


# Convert the volume from [-80, 6]db to [0, 100] and back
func normalize_slider(volume: float) -> float:
	var value: float = pow((volume + 80.0) / 86, 5.0) * 100.0
	return value


func denormalize_volume(value: float) -> float:
	var volume: float = pow(float(value) / 100.0, 0.2) * 86 - 80
	return volume

#endregion

#region Teacher settings

func get_teacher_folder() -> String:
	return "user://".path_join(_device_settings.teacher)


func _get_teacher_settings_path(teacher: String) -> String:
	return "user://".path_join(teacher).path_join("teacher_settings.tres")


func get_teacher_settings_path() -> String:
	return _get_teacher_settings_path(_device_settings.teacher)


func _load_teacher_settings() -> void:
	if FileAccess.file_exists(get_teacher_settings_path()):
		Log.info("UserDataManager: Loading teacher settings from %s" % ProjectSettings.globalize_path(get_teacher_settings_path()))
		teacher_settings = safe_load_and_fix_resource(get_teacher_settings_path(),
				["res://resources/user/children_data.gd"],
				["res://resources/user/student_data.gd"]) as TeacherSettings
		if teacher_settings and teacher_settings.account_id <= 0 and not teacher_settings.is_guest:
			# Saved by a 3.x version, which kept no ID: its token has it.
			teacher_settings.account_id = account_id_from_token(teacher_settings.token)
	else:
		Log.warn("UserDataManager: Teacher settings file not found at %s" % ProjectSettings.globalize_path(get_teacher_settings_path()))
	if not teacher_settings:
		_device_settings.teacher = ""
		_device_settings.device_id = 0
		_save_device_settings()


func save_teacher_settings() -> void:
	if not teacher_settings:
		Log.warn("UserDataManager: Cannot save teacher settings because teacher_settings is null")
		return
	var path: String = get_teacher_settings_path()
	Log.trace("UserDataManager: Saving teacher settings in " + ProjectSettings.globalize_path(path))
	var error: Error = ResourceSaver.save(teacher_settings, path)
	if error != OK:
		Log.error("UserDataManager: Failed to save teacher settings to %s. Error: %s" % [ProjectSettings.globalize_path(path), error_string(error)])
	else:
		Log.trace("UserDataManager: Teacher settings saved successfully at " + ProjectSettings.globalize_path(path))


## Takes the server's answer about the account. A student the educator moved to
## another device since, from another tablet, takes their saves along: left in the old
## device's folder, they would be deleted with what was not sent yet.
func _update_teacher_settings(answer: Dictionary) -> void:
	var devices: Dictionary[int, int] = {}
	for device: int in teacher_settings.students.keys():
		for student_data: StudentData in teacher_settings.students[device]:
			devices[student_data.code] = device
	teacher_settings.update_from_dict(answer)
	for device: int in teacher_settings.students.keys():
		for student_data: StudentData in teacher_settings.students[device]:
			var previous: int = devices.get(student_data.code, device)
			if previous != device and _has_saves_in_device(previous, student_data.code):
				move_user_device_folder(str(previous), str(device), student_data.code)


func _has_saves_in_device(device: int, student_code: int) -> bool:
	var device_path: String = get_teacher_folder().path_join(str(device))
	for locale: String in DirAccess.get_directories_at(device_path):
		if DirAccess.dir_exists_absolute(device_path.path_join(locale).path_join(str(student_code))):
			return true
	return false


func _delete_inexistants_students_saves() -> void:
	if not teacher_settings:
		return
	
	var path: String = get_teacher_folder()
	var dirc: DirAccess = DirAccess.open(path)
	if dirc:
		var directories: PackedStringArray = dirc.get_directories()
		# Go through each device folder of the teacher
		for device: String in directories:
			# If the device does not exists, delete it
			if int(device) not in teacher_settings.students.keys():
				Utils.delete_directory_recursive(path.path_join(device))
				continue
			
			# Go through each language folder
			var device_dir: DirAccess = DirAccess.open(path.path_join(device))
			for language: String in device_dir.get_directories():
				# Go through each student folder
				var language_dir: DirAccess = DirAccess.open(path.path_join(device).path_join(language))
				for p_student: String in language_dir.get_directories():
					# Check if the folder is associated with an existing student
					var exists: bool = false
					for s_data: StudentData in teacher_settings.students[int(device)]:
						if str(s_data.code) == p_student:
							exists = true
							break
					# If the code does not exist in the configuration, delete the folder.
					if not exists:
						Utils.delete_directory_recursive(path.path_join(device).path_join(language).path_join(p_student))


func update_configuration(configuration: Dictionary) -> bool:
	if not teacher_settings:
		Log.warn("UserDataManager: Cannot update configuration because teacher_settings is null")
		return false
	
	if not configuration or not configuration.students or not configuration.last_modified:
		Log.warn("UserDataManager: Configuration update skipped because payload is invalid or incomplete")
		return false
	
	if teacher_settings.last_modified != configuration.last_modified:
		Log.trace("UserDataManager: Updating teacher configuration (last_modified=%s)" % str(configuration.last_modified))
		# Update the teacher resource
		_update_teacher_settings(configuration)
		save_teacher_settings()
		
		# Check if the device still exists
		if not _device_settings.device_id in teacher_settings.students.keys():
			_device_settings.device_id = 0
			_save_device_settings()
			Log.warn("UserDataManager: Device ID not found in updated configuration; device ID reset to 0")
		
		# Cleanup the saves
		_delete_inexistants_students_saves()
	else:
		Log.trace("UserDataManager: Configuration already up to date")
	
	return true


func get_number_of_students() -> int:
	if not teacher_settings:
		return 0
	return teacher_settings.get_number_of_students()

#endregion

#region Student settings

## The folder of the student who is playing, in the language they play in.
func get_student_folder() -> String:
	return _device_settings.get_folder_path(student_locale).path_join(student)


## Where `student_code` keeps their saves in `locale` on `device`. Each language has
## its own folder, so a student who changes language keeps the saves of every one.
func get_student_dir(device: int, student_code: int, locale: String) -> String:
	return "user://".path_join(_device_settings.teacher).path_join(str(device)) \
			.path_join(locale).path_join(str(student_code))


## The path of `file_name` in the saves of `student_code` in `locale`, on `device`,
## or on whichever device the account puts them when `device` is 0. "" when the
## student cannot be found.
func _student_file_path(file_name: String, device: int, student_code: int, locale: String) -> String:
	if locale.is_empty():
		Log.error("UserDataManager: No language given for the saves of student %d" % student_code)
		return ""
	if device == 0 and teacher_settings:
		device = teacher_settings.get_student_device(student_code)
	if device > 0:
		return get_student_dir(device, student_code, locale).path_join(file_name)
	var found: String = find_student_dir(student_code, locale)
	if found.is_empty():
		Log.warn("UserDataManager: No folder found for student %d in %s" % [student_code, locale])
		return ""
	return found.path_join(file_name)


func delete_student(student_code: int) -> void:
	teacher_settings.delete_student(student_code)

#endregion

#region Student progression

## Where `student_code` keeps their progression in `locale`; see _student_file_path.
func get_student_progression_path(device: int, student_code: int, locale: String) -> String:
	return _student_file_path("progression.tres", device, student_code, locale)


func _get_current_student_progression_path() -> String:
	return get_student_folder().path_join("progression.tres")


func _load_student_progression() -> void:
	var progression_path: String = _get_current_student_progression_path()
	Log.trace("UserDataManager: Loading student progression from " + ProjectSettings.globalize_path(progression_path))
	if FileAccess.file_exists(progression_path):
		student_progression = safe_load_and_fix_resource(progression_path,
			["res://resources/user/user_progression.gd", "UserProgression"],
			["res://resources/user/student_progression.gd", "StudentProgression"])
	
	if student_progression and student_progression.locale.is_empty():
		# Saved before progressions knew their language: it is this folder's.
		student_progression.locale = student_locale
		student_progression.to_merge = true
	if not student_progression:
		student_progression = StudentProgression.new(student_locale)
		DirAccess.make_dir_recursive_absolute(get_student_folder())
		_save_student_progression()
		Log.info("UserDataManager: Created new student progression at " + ProjectSettings.globalize_path(progression_path))
	else:
		Log.trace("UserDataManager: Loaded student progression from " + ProjectSettings.globalize_path(progression_path))
	
	student_progression.init_unlocks()
	student_progression.progression_changed.connect(_on_user_progression_changed)


func _save_student_progression() -> void:
	var progression_path: String = _get_current_student_progression_path()
	Log.trace("UserDataManager: Saving student progression in " + ProjectSettings.globalize_path(progression_path))
	var error: Error = ResourceSaver.save(student_progression, progression_path)
	if error != OK:
		Log.error("UserDataManager: Failed to save student progression to %s. Error: %s" % [progression_path, error_string(error)])
	else:
		Log.trace("UserDataManager: Student progression saved successfully at " + ProjectSettings.globalize_path(progression_path))


func _on_user_progression_changed() -> void:
	_save_student_progression()


## The progression of `code` in `locale`, created empty when they have none in it yet.
func get_student_progression_for_code(device: int, code: int, locale: String) -> StudentProgression:
	if locale.is_empty():
		Log.error("UserDataManager: No language given for the progression of student %d" % code)
		return null
	if device == 0:
		if teacher_settings:
			device = teacher_settings.get_student_device(code)
		if device <= 0:
			var device_path: String = find_device_dir_for_student(code)
			var device_name: String = device_path.get_file()
			if device_name.is_valid_int():
				device = int(device_name)
			else:
				return null
	if not teacher_settings or not teacher_settings.students.has(device):
		return
	
	var student_path: String = get_student_dir(device, code, locale)
	var progression_path: String = student_path.path_join("progression.tres")
	
	var progression: StudentProgression
	
	if FileAccess.file_exists(progression_path):
		progression = safe_load_and_fix_resource(progression_path,
				["res://resources/user/user_progression.gd", "UserProgression"],
				["res://resources/user/student_progression.gd", "StudentProgression"])
		if progression and progression.locale.is_empty():
			# Saved before progressions knew their language: it is this folder's, and it
			# is checked only now, and only if that pack is the open one.
			progression.locale = locale
			progression.to_merge = true
			progression.init_unlocks()

	else:
		Log.info("UserDataManager: Creating student progression for device %s code %s at %s" % [str(device), str(code), ProjectSettings.globalize_path(progression_path)])
		progression = StudentProgression.new(locale)
		progression.last_modified = ""
		DirAccess.make_dir_recursive_absolute(student_path)
		ResourceSaver.save(progression, progression_path)
	
	return progression


func save_student_progression_for_code(device: int, code: int, locale: String, progression: StudentProgression) -> void:
	if locale.is_empty():
		Log.error("UserDataManager: No language given to save the progression of student %d" % code)
		return
	var progression_path: String = get_student_dir(device, code, locale).path_join("progression.tres")
	Log.trace("UserDataManager: Saving progression for device %s code %s in %s" % [str(device), str(code), ProjectSettings.globalize_path(progression_path)])
	var error: Error = ResourceSaver.save(progression, progression_path)
	if error != OK:
		Log.error("UserDataManager: SaveStudentProgressionForCode: Device = %s, Code = %s: error %s" % [str(device), str(code), error_string(error)])
	else:
		Log.trace("UserDataManager: Saved progression for device %s code %s" % [str(device), str(code)])


## Stores the progression the server sent for `student_code` in `locale`.
##
## Checked against `locale`'s own pack: it is opened for the time of the check when
## it is not the open one, and the open pack is put back before returning. Nothing
## awaits in between, so nothing else ever sees the other pack open. A language
## whose pack is not on this device is stored as received: the integrity check runs
## when that pack is opened for the student (StudentProgression.init_unlocks).
func set_student_progression_data(student_code: int, locale: String, version: String, new_data: Dictionary[int, Dictionary], updated_at: String, highest_boss_defeated: int = -1) -> void:
	Log.trace("UserDataManager: Setting student progression data for code %s in %s, version %s" % [str(student_code), locale, version])
	if locale.is_empty():
		Log.error("UserDataManager: No language given for the progression of student %d" % student_code)
		return
	var previous_pack: String = Database.language
	var previous_open: bool = Database.is_open
	var checked: bool = is_pack_installed(locale)
	if checked and (Database.language != locale or not Database.is_open):
		Database.language = locale
	_store_student_progression(student_code, locale, checked, version, new_data, updated_at, highest_boss_defeated)
	if Database.language != previous_pack or Database.is_open != previous_open:
		Database.language = previous_pack
		if not previous_open:
			Database.close()


func _store_student_progression(student_code: int, locale: String, checked: bool, version: String, new_data: Dictionary[int, Dictionary], updated_at: String, highest_boss_defeated: int) -> void:
	var lessons_in_pack: int = Database.get_lessons_count() if checked else 0
	if checked and lessons_in_pack <= 0:
		# Without the lesson count nothing can be validated, and saving would
		# stamp the server timestamp on data we cannot interpret. Leave the file
		# alone so the next synchronization pulls the server copy again.
		Log.error("UserDataManager: Refusing to save progression for code %s: the %s lesson database is unavailable" % [str(student_code), locale])
		return
	var current_data: StudentProgression = get_student_progression_for_code(0, student_code, locale)
	if current_data == null:
		current_data = StudentProgression.new(locale)
	current_data.version = version
	current_data.unlocks = new_data
	if checked:
		# Assigning `unlocks` runs ensure_data_integrity() against the pack opened
		# above. Dropping lessons beyond the pack's range is legitimate -- the server
		# may still hold rows from a larger, older pack -- so only the lessons the pack
		# actually has must survive. Anything less means the integrity check destroyed
		# data we were asked to store, and persisting it would push the loss back.
		var received_in_range: int = 0
		for lesson_number: int in new_data.keys():
			if lesson_number >= 1 and lesson_number <= lessons_in_pack:
				received_in_range += 1
		if current_data.unlocks.size() < received_in_range:
			Log.error("UserDataManager: Refusing to save progression for code %s: %d lessons in range received from server, %d survived the integrity check" % [str(student_code), received_in_range, current_data.unlocks.size()])
			return
	if highest_boss_defeated >= 0:
		current_data.highest_boss_defeated = highest_boss_defeated
	current_data.last_modified = updated_at
	current_data.to_merge = false
	var err: Error = ResourceSaver.save(current_data, get_student_progression_path(0, student_code, locale))
	if err != OK:
		Log.error("UserDataManager: Error while saving student progression: %s" % error_string(err))
	else:
		Log.trace("UserDataManager: Student progression updated for code %s in %s" % [str(student_code), locale])


func add_level_time(lesson_number: int, game_number: int, time_spent: int) -> void:
	if not student_progression:
		Log.warn("UserDataManager: Cannot save time spent in level because data of student progression cannot be found")
		return
	student_progression.add_level_time(lesson_number, game_number, time_spent)

#endregion

#region Student remediation

func _get_student_remediation_path(device: int = 0, student_code: int = 0, locale: String = "") -> String:
	if student_code == 0:
		return get_student_folder().path_join("remediation.tres")
	return _student_file_path("remediation.tres", device, student_code, locale)


func _load_student_remediation() -> void:
	var remediation_path: String = _get_student_remediation_path()
	Log.trace("UserDataManager: Loading student remediation from " + ProjectSettings.globalize_path(remediation_path))
	if FileAccess.file_exists(remediation_path):
		_student_remediation = load(remediation_path)
	
	if not _student_remediation:
		_student_remediation = UserRemediation.new()
		DirAccess.make_dir_recursive_absolute(get_student_folder())
		_save_student_remediation()
		Log.info("UserDataManager: Created new student remediation at " + ProjectSettings.globalize_path(remediation_path))
	else:
		Log.trace("UserDataManager: Loaded student remediation from " + ProjectSettings.globalize_path(remediation_path))
	_student_remediation.score_changed.connect(_save_student_remediation)


func get_student_remediation_data(student_code: int, locale: String) -> UserRemediation:
	var remediation_data_path: String = _get_student_remediation_path(0, student_code, locale)
	if not remediation_data_path.is_empty() and FileAccess.file_exists(remediation_data_path):
		var student_remediation: UserRemediation
		student_remediation = load(remediation_data_path)
		return student_remediation
	Log.trace("UserDataManager: Remediation data of student code %d not found" % student_code)
	return null


func set_student_remediation_gp_data(student_code: int, locale: String, new_scores: Dictionary[int, int], updated_at: String) -> void:
	var remediation_data_path: String = _get_student_remediation_path(0, student_code, locale)
	if remediation_data_path.is_empty():
		return
	DirAccess.make_dir_recursive_absolute(remediation_data_path.get_base_dir())
	var student_remediation: UserRemediation
	if FileAccess.file_exists(remediation_data_path):
		student_remediation = load(remediation_data_path)
	else:
		student_remediation = UserRemediation.new()
	student_remediation.set_gp_scores(new_scores)
	student_remediation.set_gp_last_modified(updated_at)
	var error: Error = ResourceSaver.save(student_remediation, remediation_data_path)
	if error != OK:
		Log.error("UserDataManager: Failed to save remediation GP data to %s. Error: %s" % [remediation_data_path, error_string(error)])


func set_student_remediation_syllables_data(student_code: int, locale: String, new_scores: Dictionary[int, int], updated_at: String) -> void:
	var remediation_data_path: String = _get_student_remediation_path(0, student_code, locale)
	if remediation_data_path.is_empty():
		return
	DirAccess.make_dir_recursive_absolute(remediation_data_path.get_base_dir())
	var student_remediation: UserRemediation
	if FileAccess.file_exists(remediation_data_path):
		student_remediation = load(remediation_data_path)
	else:
		student_remediation = UserRemediation.new()
	student_remediation.set_syllables_scores(new_scores)
	student_remediation.set_syllables_last_modified(updated_at)
	var error: Error = ResourceSaver.save(student_remediation, remediation_data_path)
	if error != OK:
		Log.error("UserDataManager: Failed to save remediation syllables data to %s. Error: %s" % [remediation_data_path, error_string(error)])


func set_student_remediation_words_data(student_code: int, locale: String, new_scores: Dictionary[int, int], updated_at: String) -> void:
	var remediation_data_path: String = _get_student_remediation_path(0, student_code, locale)
	if remediation_data_path.is_empty():
		return
	DirAccess.make_dir_recursive_absolute(remediation_data_path.get_base_dir())
	var student_remediation: UserRemediation
	if FileAccess.file_exists(remediation_data_path):
		student_remediation = load(remediation_data_path)
	else:
		student_remediation = UserRemediation.new()
	student_remediation.set_words_scores(new_scores)
	student_remediation.set_words_last_modified(updated_at)
	var error: Error = ResourceSaver.save(student_remediation, remediation_data_path)
	if error != OK:
		Log.error("UserDataManager: Failed to save remediation words data to %s. Error: %s" % [remediation_data_path, error_string(error)])


func _save_student_remediation() -> void:
	var remediation_path: String = _get_student_remediation_path()
	Log.trace("UserDataManager: Saving student remediation in " + ProjectSettings.globalize_path(remediation_path))
	var error: Error = ResourceSaver.save(_student_remediation, remediation_path)
	if error != OK:
		Log.error("UserDataManager: Failed to save student remediation to %s. Error: %s" % [remediation_path, error_string(error)])
	else:
		Log.trace("UserDataManager: Student remediation saved successfully at " + ProjectSettings.globalize_path(remediation_path))


func get_gp_remediation_score(gp_id: int) -> int:
	if not _student_remediation:
		return 0
	return _student_remediation.get_gp_score(gp_id)


func update_remediation_gp_scores(remediation_gp_scores: Dictionary) -> void:
	if not _student_remediation:
		Log.warn("UserDataManager: No student remediation data for " + str(student))
		return
	if remediation_gp_scores:
		_student_remediation.update_gp_scores(remediation_gp_scores)


func update_remediation_syllables_scores(remediation_syllables_scores: Dictionary) -> void:
	if not _student_remediation:
		Log.warn("UserDataManager: No student remediation data for " + str(student))
		return
	if remediation_syllables_scores:
		_student_remediation.update_syllables_scores(remediation_syllables_scores)


func update_remediation_words_scores(remediation_words_scores: Dictionary) -> void:
	if not _student_remediation:
		Log.warn("UserDataManager: No student remediation data for " + str(student))
		return
	if remediation_words_scores:
		_student_remediation.update_words_scores(remediation_words_scores)

#endregion

#region Student Confusion Matrix

func _get_student_confusion_matrix_path(device: int = 0, student_code: int = 0, locale: String = "") -> String:
	if student_code == 0:
		return get_student_folder().path_join("confusion_matrix.tres")
	return _student_file_path("confusion_matrix.tres", device, student_code, locale)


func _load_student_confusion_matrix() -> void:
	var confusion_path: String = _get_student_confusion_matrix_path()
	Log.trace("UserDataManager: Loading student confusion matrix from " + ProjectSettings.globalize_path(confusion_path))
	if FileAccess.file_exists(confusion_path):
		_student_confusion_matrix = load(confusion_path)
	
	if not _student_confusion_matrix:
		_student_confusion_matrix = UserConfusionMatrix.new()
		DirAccess.make_dir_recursive_absolute(get_student_folder())
		_save_student_confusion_matrix()
		Log.info("UserDataManager: Created new student confusion matrix at " + ProjectSettings.globalize_path(confusion_path))
	else:
		Log.trace("UserDataManager: Loaded student confusion matrix from " + ProjectSettings.globalize_path(confusion_path))
	_student_confusion_matrix.score_changed.connect(_save_student_confusion_matrix)


func get_student_confusion_matrix_data(student_code: int, locale: String) -> UserConfusionMatrix:
	var confusion_matrix_data_path: String = _get_student_confusion_matrix_path(0, student_code, locale)
	if not confusion_matrix_data_path.is_empty() and FileAccess.file_exists(confusion_matrix_data_path):
		var student_confusion_matrix: UserConfusionMatrix
		student_confusion_matrix = load(confusion_matrix_data_path)
		return student_confusion_matrix
	Log.trace("UserDataManager: Confusion matrix data of student code %d not found" % student_code)
	return null


func set_student_confusion_matrix_gp_data(student_code: int, locale: String, new_scores: Dictionary[int, PackedInt32Array], updated_at: String) -> void:
	var confusion_matrix_data_path: String = _get_student_confusion_matrix_path(0, student_code, locale)
	if confusion_matrix_data_path.is_empty():
		return
	DirAccess.make_dir_recursive_absolute(confusion_matrix_data_path.get_base_dir())
	var student_confusion_matrix: UserConfusionMatrix
	if FileAccess.file_exists(confusion_matrix_data_path):
		student_confusion_matrix = load(confusion_matrix_data_path)
	else:
		student_confusion_matrix = UserConfusionMatrix.new()
	student_confusion_matrix.set_gp_scores(new_scores)
	student_confusion_matrix.set_gp_last_modified(updated_at)
	var error: Error = ResourceSaver.save(student_confusion_matrix, confusion_matrix_data_path)
	if error != OK:
		Log.error("UserDataManager: Failed to save confusion matrix GP data to %s. Error: %s" % [confusion_matrix_data_path, error_string(error)])


func _save_student_confusion_matrix() -> void:
	var confusion_matrix_path: String = _get_student_confusion_matrix_path()
	Log.trace("UserDataManager: Saving student confusion_matrix in " + ProjectSettings.globalize_path(confusion_matrix_path))
	var error: Error = ResourceSaver.save(_student_confusion_matrix, confusion_matrix_path)
	if error != OK:
		Log.error("UserDataManager: Failed to save student confusion matrix to %s. Error: %s" % [confusion_matrix_path, error_string(error)])
	else:
		Log.trace("UserDataManager: Student confusion matrix saved successfully at " + ProjectSettings.globalize_path(confusion_matrix_path))


func get_gp_confusion_matrix_score(gp_id: int) -> PackedInt32Array:
	if not _student_confusion_matrix:
		return []
	return _student_confusion_matrix.get_gp_scores(gp_id)


func update_confusion_matrix_gp_scores(confusion_matrix_gp_scores: Dictionary) -> void:
	if not _student_confusion_matrix:
		Log.warn("UserDataManager: No student confusion matrix data for " + str(student))
		return
	if confusion_matrix_gp_scores:
		_student_confusion_matrix.update_gp_scores(confusion_matrix_gp_scores)

#endregion

#region Saves of any student

## Whether `code` in `locale` is the student playing, whose saves are held in memory.
func _is_current_student(code: int, locale: String) -> bool:
	return not student.is_empty() and int(student) == code and student_locale == locale


## `file_name` of `code` in `locale` as saved, null when there is none. The student
## playing gets the copy in memory, which is the one that will be saved next.
func _student_resource(code: int, locale: String, file_name: String) -> Resource:
	if _is_current_student(code, locale):
		match file_name:
			"sessions.tres":
				return _student_sessions
			"boss.tres":
				return _student_boss_data
			"difficulty.tres":
				return _student_difficulty
			"speeches.tres":
				return _student_speeches
	var path: String = _student_file_path(file_name, 0, code, locale)
	if path.is_empty() or not FileAccess.file_exists(path):
		return null
	# Not from the cache, nor into it: the student who logs in next loads their own.
	return ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)


func _save_student_resource(code: int, locale: String, file_name: String, resource: Resource) -> void:
	var path: String = _student_file_path(file_name, 0, code, locale)
	if path.is_empty():
		return
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var error: Error = ResourceSaver.save(resource, path)
	if error != OK:
		Log.error("UserDataManager: Failed to save %s of student %d in %s. Error: %s" % [file_name, code, locale, error_string(error)])


## The unix time `file_name` of `code` in `locale` was last written, 0 without one.
func _student_file_time(code: int, locale: String, file_name: String) -> int:
	var path: String = _student_file_path(file_name, 0, code, locale)
	if path.is_empty() or not FileAccess.file_exists(path):
		return 0
	return FileAccess.get_modified_time(path)

#endregion

#region Student sessions

func _load_student_sessions() -> UserSessions:
	var path: String = get_student_folder().path_join("sessions.tres")
	var sessions: UserSessions = null
	if FileAccess.file_exists(path):
		sessions = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as UserSessions
	if sessions == null:
		sessions = UserSessions.new()
	sessions.sessions_changed.connect(_save_student_sessions)
	return sessions


func _save_student_sessions() -> void:
	if _student_sessions == null or student.is_empty():
		return
	DirAccess.make_dir_recursive_absolute(get_student_folder())
	var path: String = get_student_folder().path_join("sessions.tres")
	var error: Error = ResourceSaver.save(_student_sessions, path)
	if error != OK:
		Log.error("UserDataManager: Failed to save the sessions to %s. Error: %s" % [path, error_string(error)])


func get_student_sessions(code: int, locale: String) -> UserSessions:
	return _student_resource(code, locale, "sessions.tres") as UserSessions


func save_student_sessions(code: int, locale: String, sessions: UserSessions) -> void:
	_save_student_resource(code, locale, "sessions.tres", sessions)

#endregion

#region Student Boss Data

func _get_student_boss_data_path(device: int = 0, student_code: int = 0, locale: String = "") -> String:
	if student_code == 0:
		return get_student_folder().path_join("boss.tres")
	return _student_file_path("boss.tres", device, student_code, locale)


func _load_student_boss_data() -> void:
	var boss_path: String = _get_student_boss_data_path()
	Log.trace("UserDataManager: Loading student boss data from " + ProjectSettings.globalize_path(boss_path))
	if FileAccess.file_exists(boss_path):
		_student_boss_data = load(boss_path)
	
	if not _student_boss_data:
		_student_boss_data = UserBossData.new()
		DirAccess.make_dir_recursive_absolute(get_student_folder())
		_save_student_boss_data()
		Log.info("UserDataManager: Created new student boss data at " + ProjectSettings.globalize_path(boss_path))
	else:
		Log.trace("UserDataManager: Loaded student boss data from " + ProjectSettings.globalize_path(boss_path))
	_student_boss_data.boss_data_changed.connect(_save_student_boss_data)


func _save_student_boss_data() -> void:
	var boss_path: String = _get_student_boss_data_path()
	Log.trace("UserDataManager: Saving student boss data in " + ProjectSettings.globalize_path(boss_path))
	var error: Error = ResourceSaver.save(_student_boss_data, boss_path)
	if error != OK:
		Log.error("UserDataManager: Failed to save student boss data to %s. Error: %s" % [boss_path, error_string(error)])
	else:
		Log.trace("UserDataManager: Student boss data saved successfully at " + ProjectSettings.globalize_path(boss_path))


func get_student_boss_data(student_code: int, locale: String) -> UserBossData:
	var boss_data: UserBossData = _student_resource(student_code, locale, "boss.tres") as UserBossData
	if boss_data == null:
		Log.trace("UserDataManager: Boss data of student code %d not found" % student_code)
	return boss_data


func save_student_boss_data_for(student_code: int, locale: String, boss_data: UserBossData) -> void:
	_save_student_resource(student_code, locale, "boss.tres", boss_data)


## Opens a boss session at `timestamp` (Unix seconds) for the boss guarding `lesson`.
func start_boss_session(timestamp: int, lesson: int = -1) -> int:
	if not _student_boss_data:
		Log.warn("UserDataManager: No student boss data for " + str(student))
		return -1
	return _student_boss_data.start_session(timestamp, lesson)


func record_boss_answer(session_index: int, is_real_word: bool, word_length: int, response_time_ms: int, is_correct: bool) -> void:
	if not _student_boss_data:
		Log.warn("UserDataManager: No student boss data for " + str(student))
		return
	_student_boss_data.add_answer(session_index, is_real_word, word_length, response_time_ms, is_correct)


func finish_boss_session(session_index: int, victory: bool) -> void:
	if not _student_boss_data:
		Log.warn("UserDataManager: No student boss data for " + str(student))
		return
	_student_boss_data.finish_session(session_index, victory)

#endregion

#region Student Difficulty

func _get_student_difficulty_path() -> String:
	return get_student_folder().path_join("difficulty.tres")


func _load_student_difficulty() -> void:
	var difficulty_path: String = _get_student_difficulty_path()
	Log.trace("UserDataManager: Loading student difficulty from " + ProjectSettings.globalize_path(difficulty_path))
	if FileAccess.file_exists(difficulty_path):
		_student_difficulty = load(difficulty_path)
	
	if not _student_difficulty:
		_student_difficulty = UserDifficulty.new()
		DirAccess.make_dir_recursive_absolute(get_student_folder())
		_save_student_difficulty()
		Log.info("UserDataManager: Created new student difficulty at " + ProjectSettings.globalize_path(difficulty_path))
	else:
		Log.trace("UserDataManager: Loaded student difficulty from " + ProjectSettings.globalize_path(difficulty_path))
	_student_difficulty.difficulty_changed.connect(_save_student_difficulty)


func _save_student_difficulty() -> void:
	var difficulty_path: String = _get_student_difficulty_path()
	Log.trace("UserDataManager: Saving student difficulty in " + ProjectSettings.globalize_path(difficulty_path))
	var error: Error = ResourceSaver.save(_student_difficulty, difficulty_path)
	if error != OK:
		Log.error("UserDataManager: Failed to save student difficulty to %s. Error: %s" % [difficulty_path, error_string(error)])
	else:
		Log.trace("UserDataManager: Student difficulty saved successfully at " + ProjectSettings.globalize_path(difficulty_path))


## The difficulty of `code` in `locale`, null without one. A file from before the
## time was kept gets its last write as that time, so the server can tell which side
## is newer.
func get_student_difficulty_data(code: int, locale: String) -> UserDifficulty:
	var difficulty: UserDifficulty = _student_resource(code, locale, "difficulty.tres") as UserDifficulty
	if difficulty != null and difficulty.last_modified.is_empty() and not difficulty.minigames_histories.is_empty():
		difficulty.last_modified = ClientTime.utc_string(_student_file_time(code, locale, "difficulty.tres"))
	return difficulty


func save_student_difficulty_for(code: int, locale: String, difficulty: UserDifficulty) -> void:
	_save_student_resource(code, locale, "difficulty.tres", difficulty)


func get_difficulty_for_minigame(minigame_name: String) -> int:
	if not _student_difficulty:
		Log.warn("UserDataManager: No student difficulty data for " + str(student))
		return 0
	return _student_difficulty.get_difficulty(minigame_name)


func update_difficulty_for_minigame(minigame_name: String, minigame_won: bool) -> void:
	if not _student_difficulty:
		Log.warn("UserDataManager: No student difficulty data for " + str(student))
		return
	_student_difficulty.add_game(minigame_name, minigame_won)

#endregion

#region Speeches

func _get_student_speeches_path() -> String:
	return get_student_folder().path_join("speeches.tres")


func _load_student_speeches() -> void:
	var speeches_path: String = _get_student_speeches_path()
	Log.trace("UserDataManager: Loading student speeches from " + ProjectSettings.globalize_path(speeches_path))
	if FileAccess.file_exists(speeches_path):
		_student_speeches = load(speeches_path)
	
	if not _student_speeches:
		_student_speeches = UserSpeeches.new()
		DirAccess.make_dir_recursive_absolute(get_student_folder())
		_save_student_speeches()
		Log.info("UserDataManager: Created new student speeches at " + ProjectSettings.globalize_path(speeches_path))
	else:
		Log.trace("UserDataManager: Loaded student speeches from " + ProjectSettings.globalize_path(speeches_path))
	_student_speeches.speeches_changed.connect(_save_student_speeches)


func _save_student_speeches() -> void:
	var speeches_path: String = _get_student_speeches_path()
	Log.trace("UserDataManager: Saving student speeches in " + ProjectSettings.globalize_path(speeches_path))
	var error: Error = ResourceSaver.save(_student_speeches, speeches_path)
	if error != OK:
		Log.error("UserDataManager: Failed to save student speeches to %s. Error: %s" % [speeches_path, error_string(error)])
	else:
		Log.trace("UserDataManager: Student speeches saved successfully at " + ProjectSettings.globalize_path(speeches_path))


## The speeches heard by `code` in `locale`, null without them; stamped as
## get_student_difficulty_data does a file from before the time was kept.
func get_student_speeches_data(code: int, locale: String) -> UserSpeeches:
	var speeches: UserSpeeches = _student_resource(code, locale, "speeches.tres") as UserSpeeches
	if speeches != null and speeches.last_modified.is_empty() and not speeches.speeches_played.is_empty():
		speeches.last_modified = ClientTime.utc_string(_student_file_time(code, locale, "speeches.tres"))
	return speeches


func save_student_speeches_for(code: int, locale: String, speeches: UserSpeeches) -> void:
	_save_student_resource(code, locale, "speeches.tres", speeches)


func mark_speech_as_played(speech: String) -> void:
	if not _student_speeches:
		if not Engine.is_editor_hint():
			Log.warn("UserDataManager: No student speeches data for " + str(student))
		return
	_student_speeches.add_speech(speech)


func is_speech_played(speech: String) -> bool:
	if not _student_speeches:
		if not Engine.is_editor_hint():
			Log.warn("UserDataManager: No student speeches data for " + str(student))
		return false
	return _student_speeches.is_speech_played(speech)
	
#endregion

#region utils

## Moves the saves of `student_code` from one device's folder to another's, in every
## language they have saves in.
func move_user_device_folder(old_device: String, new_device: String, student_code: int) -> void:
	var parent_dir_path: String = "user://".path_join(_device_settings.teacher)
	var parent_dir: DirAccess = DirAccess.open(parent_dir_path)
	if not parent_dir:
		Log.error("UserDataManager: Cannot open %s to move a student's folder" % parent_dir_path)
		return
	var moved: int = 0
	var old_device_path: String = parent_dir_path.path_join(old_device)
	for locale: String in DirAccess.get_directories_at(old_device_path):
		var old_child_dir: String = old_device.path_join(locale).path_join(str(student_code))
		if not parent_dir.dir_exists(old_child_dir):
			continue
		var new_child_dir: String = new_device.path_join(locale).path_join(str(student_code))
		var new_parent_dir: String = new_child_dir.get_base_dir()
		if not parent_dir.dir_exists(new_parent_dir):
			var make_error: Error = parent_dir.make_dir_recursive(new_parent_dir)
			if make_error != OK:
				Log.error("UserDataManager: Cannot create parent folder: %s" % error_string(make_error))
				continue
		var err: Error = parent_dir.rename(old_child_dir, new_child_dir)
		if err != OK:
			Log.error("UserDataManager: Error while renaming folder: %s" % error_string(err))
		else:
			moved += 1
			Log.trace("UserDataManager: Student folder moved successfully to %s" % new_child_dir)
	if moved == 0:
		Log.error("UserDataManager: No folder of student %d to move in device %s of %s." % [student_code, old_device, parent_dir_path])
		return
	save_teacher_settings()


## The folder of `student_code` in `locale`, found on disk whichever device it is in.
func find_student_dir(student_code: int, locale: String) -> String:
	return _scan_teacher_devices([locale], func(_device_dir: String, lang_dir: String, sub_file: String) -> String:
		if sub_file == str(student_code):
			return lang_dir.path_join(sub_file)
		return "")


## Every language `student_code` has a save folder in, on any device of this account.
## These are the languages the synchronization compares, besides the ones the server
## lists; a folder whose name is not written as a locale is left out.
func get_student_locales_on_disk(student_code: int) -> Array[String]:
	var locales: Array[String] = []
	if not _device_settings or _device_settings.teacher.is_empty():
		return locales
	var teacher_path: String = "user://".path_join(_device_settings.teacher)
	for device: String in DirAccess.get_directories_at(teacher_path):
		if not device.is_valid_int():
			continue
		var device_path: String = teacher_path.path_join(device)
		for locale: String in DirAccess.get_directories_at(device_path):
			if locale in locales or not is_locale_code(locale):
				continue
			if DirAccess.dir_exists_absolute(device_path.path_join(locale).path_join(str(student_code))):
				locales.append(locale)
	locales.sort()
	return locales


## The device folder `student_code` has saves in, in any language.
func find_device_dir_for_student(student_code: int) -> String:
	var teacher_path: String = "user://".path_join(_device_settings.teacher)
	var locales: Array[String] = []
	for device: String in DirAccess.get_directories_at(teacher_path):
		for locale: String in DirAccess.get_directories_at(teacher_path.path_join(device)):
			if not locales.has(locale):
				locales.append(locale)
	return _scan_teacher_devices(locales, func(device_dir: String, _lang_dir: String, sub_file: String) -> String:
		if sub_file == str(student_code):
			return device_dir
		return "")


func _scan_teacher_devices(locales: Array[String], match_callback: Callable) -> String:
	var teacher_path: String = "user://".path_join(_device_settings.teacher)
	var dir: DirAccess = DirAccess.open(teacher_path)
	if not dir:
		Log.error("UserDataManager: Impossible to open teacher folder: %s" % teacher_path)
		return ""

	dir.list_dir_begin()
	var file_name: String = dir.get_next()
	while file_name != "":
		if dir.current_is_dir() and file_name.is_valid_int():
			var device_dir: String = teacher_path.path_join(file_name)
			for language: String in locales:
				var result: String = _scan_language_dir(device_dir, language, match_callback)
				if result != "":
					dir.list_dir_end()
					return result

		file_name = dir.get_next()
	dir.list_dir_end()
	return ""


func _scan_language_dir(device_dir: String, language: String, match_callback: Callable) -> String:
	var lang_dir: String = device_dir.path_join(language)
	if not DirAccess.dir_exists_absolute(lang_dir):
		return ""
	for sub_file: String in DirAccess.get_directories_at(lang_dir):
		var result: Variant = match_callback.call(device_dir, lang_dir, sub_file)
		if result != "":
			return result
	return ""


func save_all() -> void:
	Log.info("UserDataManager: Saving all user data - Started")
	_save_device_settings()
	save_teacher_settings()
	if student_progression != null:
		_save_student_progression()
	if _student_remediation != null:
		_save_student_remediation()
	if _student_confusion_matrix != null:
		_save_student_confusion_matrix()
	if _student_difficulty != null:
		_save_student_difficulty()
	if _student_speeches != null:
		_save_student_speeches()
	Log.info("UserDataManager: Saving all user data - Finished")

#endregion
