extends GutTest
## A 1-hour access token kept alive by a single-use refresh token, as the server's
## identity contract describes: refreshed shortly before it expires or when a request
## is refused with TOKEN_EXPIRED, a 3.x token exchanged once for a pair, and the
## session ended -- the tokens forgotten, the data kept -- when the server says so.
##
## No request leaves: the requests are lambdas that set ServerManager's answer, and the
## refresh goes through ServerManager.refresh_sender, replaced here.

const FOLDER: String = "session-tokens-test@example.invalid"
const LATER: String = "2099-01-01T00:00:00"

var server: ServerManagerClass
var refresh_bodies: Array[Dictionary] = []
## What the stand-in /refresh answers: [code, body].
var refresh_answer: Array = [200, {}]
var sent: Array[String] = []
var ended: Array[String] = []
var _saved_teacher: String
var _saved_settings: TeacherSettings
var _saved_sender: Callable
var _saved_unavailable: bool


func before_each() -> void:
	server = ServerManager as ServerManagerClass
	_saved_teacher = UserDataManager.get_device_settings().teacher
	_saved_settings = UserDataManager.teacher_settings
	_saved_sender = server.refresh_sender
	_saved_unavailable = server.legacy_exchange_unavailable
	server.legacy_exchange_unavailable = false
	server.refresh_sender = _fake_refresh
	server.session_ended.connect(_on_ended)
	refresh_bodies.clear()
	sent.clear()
	ended.clear()
	refresh_answer = [200, {"token": "new-access", "token_expires_at": LATER,
			"refresh_token": "new-refresh", "refresh_token_expires_at": LATER}]
	# Straight onto the field: saving the settings below writes to this test's folder only.
	UserDataManager.get_device_settings().teacher = FOLDER
	DirAccess.make_dir_recursive_absolute("user://".path_join(FOLDER))
	var settings: TeacherSettings = TeacherSettings.new()
	settings.email = "teacher@example.org"
	settings.token = "old-access"
	settings.token_expires_at = LATER
	settings.refresh_token = "old-refresh"
	settings.refresh_token_expires_at = LATER
	UserDataManager.teacher_settings = settings


func after_each() -> void:
	server.session_ended.disconnect(_on_ended)
	server.refresh_sender = _saved_sender
	server.legacy_exchange_unavailable = _saved_unavailable
	server.reset_result()
	UserDataManager.session_lost = false
	UserDataManager.get_device_settings().teacher = _saved_teacher
	UserDataManager.teacher_settings = _saved_settings
	Utils.delete_directory_recursive("user://".path_join(FOLDER))


func _fake_refresh(uri: String, body: Dictionary) -> void:
	assert_eq(uri, "refresh")
	refresh_bodies.append(body)
	await get_tree().process_frame
	server.code = refresh_answer[0]
	server.json = refresh_answer[1]


func _on_ended(reason: String) -> void:
	ended.append(reason)


## A request whose answers are given in turn: the first time [401, TOKEN_EXPIRED]...
func _request(answers: Array) -> Callable:
	var calls: Array[int] = [0]
	return func() -> void:
		var answer: Array = answers[mini(calls[0], answers.size() - 1)]
		calls[0] += 1
		sent.append(UserDataManager.teacher_settings.token)
		await get_tree().process_frame
		server.code = answer[0]
		server.json = answer[1]


func test_an_expired_token_is_refreshed_and_the_request_sent_again() -> void:
	await server._in_session("pull_timestamps", _request([[401, {"error_code": "TOKEN_EXPIRED"}], [200, {}]]))
	assert_eq(server.code, 200, "the second try went through")
	assert_eq(sent, ["old-access", "new-access"] as Array[String], "with the new token")
	assert_eq(refresh_bodies, [{"refresh_token": "old-refresh"}] as Array[Dictionary])
	var settings: TeacherSettings = UserDataManager.teacher_settings
	assert_eq(settings.refresh_token, "new-refresh", "the next refresh token replaces the old one")
	var saved: TeacherSettings = ResourceLoader.load(UserDataManager.get_teacher_settings_path(), "",
			ResourceLoader.CACHE_MODE_IGNORE) as TeacherSettings
	assert_eq(saved.refresh_token, "new-refresh", "and is on disk before anything else uses it")
	assert_true(ended.is_empty())


func test_a_request_refused_twice_is_not_sent_a_third_time() -> void:
	await server._in_session("pull_timestamps", _request([[401, {"error_code": "TOKEN_EXPIRED"}]]))
	assert_eq(sent.size(), 2, "one refresh, one retry")
	assert_eq(refresh_bodies.size(), 1)


func test_a_revoked_session_ends_and_keeps_the_data() -> void:
	await server._in_session("pull_timestamps", _request([[401, {"error_code": "TOKEN_REVOKED"}]]))
	assert_eq(ended, ["TOKEN_REVOKED"] as Array[String])
	var settings: TeacherSettings = UserDataManager.teacher_settings
	assert_not_null(settings, "still the account on this device")
	assert_eq(settings.token, "", "but no token left to send")
	assert_eq(settings.refresh_token, "")
	assert_true(UserDataManager.session_lost, "so the welcome screen can say why")
	_accept_warnings()


func test_a_refused_version_keeps_the_session_and_says_so() -> void:
	watch_signals(server)
	await server._in_session("pull_timestamps", _request([[426, {"error_code": "APP_UPDATE_REQUIRED"}]]))
	assert_signal_emit_count(server, "update_required", 1)
	assert_true(ended.is_empty(), "the device is not signed out")
	assert_eq(UserDataManager.teacher_settings.token, "old-access")
	assert_eq(UserDatabaseSynchronizer.refusal_text(server._response()), "APP_UPDATE_REQUIRED")
	assert_eq(UserDatabaseSynchronizer.refusal_text({"code": 0, "body": {}}), "SYNCHRONIZATION_ERROR_NO_SERVER")
	assert_true(UserDatabaseSynchronizer.is_to_try_again(426), "what was not sent is kept for after the update")
	_accept_warnings()


func test_a_refused_refresh_ends_the_session() -> void:
	refresh_answer = [401, {"error_code": "REFRESH_TOKEN_INVALID"}]
	await server._in_session("pull_timestamps", _request([[401, {"error_code": "TOKEN_EXPIRED"}]]))
	assert_eq(ended, ["REFRESH_TOKEN_INVALID"] as Array[String])
	assert_eq(sent.size(), 1, "nothing sent again with a token that is gone")
	_accept_warnings()


func test_no_connection_for_the_refresh_keeps_the_session() -> void:
	refresh_answer = [0, {}]
	await server._in_session("pull_timestamps", _request([[401, {"error_code": "TOKEN_EXPIRED"}]]))
	assert_true(ended.is_empty(), "no answer is not a refusal")
	assert_eq(server.code, 0, "and the caller hears no connection, not a rejected account")
	assert_eq(UserDataManager.teacher_settings.refresh_token, "old-refresh")
	_accept_warnings()


func test_a_token_about_to_expire_is_refreshed_first() -> void:
	UserDataManager.teacher_settings.token_expires_at = Time.get_datetime_string_from_unix_time(
			int(Time.get_unix_time_from_system()) + 30)
	await server._in_session("pull_timestamps", _request([[200, {}]]))
	assert_eq(refresh_bodies.size(), 1)
	assert_eq(sent, ["new-access"] as Array[String], "the request never saw the old one")


func test_a_3_x_token_is_exchanged_once_for_a_pair() -> void:
	var settings: TeacherSettings = UserDataManager.teacher_settings
	settings.refresh_token = ""
	settings.token_expires_at = ""
	await server._in_session("pull_timestamps", _request([[200, {}]]))
	assert_eq(refresh_bodies, [{}] as Array[Dictionary], "no body: the 3.x token in Authorization is the credential")
	assert_eq(settings.refresh_token, "new-refresh")
	await server._in_session("pull_timestamps", _request([[200, {}]]))
	assert_eq(refresh_bodies.size(), 1, "once")


func test_a_server_without_refresh_keeps_the_3_x_token() -> void:
	UserDataManager.teacher_settings.refresh_token = ""
	refresh_answer = [404, {}]
	await server._in_session("pull_timestamps", _request([[200, {}]]))
	await server._in_session("pull_timestamps", _request([[200, {}]]))
	assert_eq(refresh_bodies.size(), 1, "not offered again on every request")
	assert_eq(sent, ["old-access", "old-access"] as Array[String])
	assert_true(ended.is_empty())
	_accept_warnings()


func test_two_refreshes_at_once_send_one() -> void:
	var first: Array[bool] = []
	var both: Callable = func() -> void:
		first.append(await server.refresh_session())
	both.call()
	var second: bool = await server.refresh_session()
	assert_true(second)
	assert_eq(refresh_bodies.size(), 1, "a refresh token is good once; a second use would read as stolen")


func test_sign_in_routes_are_never_refreshed_nor_end_the_session() -> void:
	UserDataManager.teacher_settings.token_expires_at = "2000-01-01T00:00:00"
	await server._in_session("login", _request([[401, {"error_code": "INVALID_CREDENTIALS"}]]))
	assert_true(refresh_bodies.is_empty())
	assert_true(ended.is_empty())


func test_the_answer_s_tokens_are_taken_and_forgotten() -> void:
	var settings: TeacherSettings = TeacherSettings.new()
	settings.take_tokens({"token": "a", "token_expires_at": LATER, "refresh_token": "r", "refresh_token_expires_at": LATER})
	assert_eq([settings.token, settings.token_expires_at, settings.refresh_token], ["a", LATER, "r"])
	settings.take_tokens({"token": "legacy"})
	assert_eq(settings.token_expires_at, "", "a 3.x token never expires")
	assert_eq(settings.refresh_token, "r", "and leaves the refresh token alone")
	settings.forget_tokens()
	assert_eq([settings.token, settings.refresh_token, settings.token_expires_at], ["", "", ""])


func test_the_new_strings_are_translated_in_every_language() -> void:
	var was: String = TranslationServer.get_locale()
	for locale: String in ["fr", "es", "pt_BR", "it"]:
		TranslationServer.set_locale(locale)
		for key: String in ["LOGOUT_EVERYWHERE", "LOGOUT_EVERYWHERE_POPUP", "LOGOUT_EVERYWHERE_FAILED", "DISCONNECTED_ERROR"]:
			assert_ne(tr(key), key, "%s in %s" % [key, locale])
	TranslationServer.set_locale(was)


func _accept_warnings() -> void:
	for tracked_error: GutTrackedError in get_errors():
		tracked_error.handled = true
