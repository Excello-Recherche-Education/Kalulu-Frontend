class_name RawLogUploader
extends Node
## Uploads the per-answer logs of every student of this device, in the background.
##
## Each day's file of a minigame goes straight to the server's private bucket, the
## server's way: gzipped, its size and SHA-256 announced to /raw_log_upload_url, the
## bytes PUT to the presigned URL it answers with exactly the headers it names, then
## /confirm_raw_log_upload. A file stays on the device until the server confirms it
## (RawLogStore), and a file already uploaded as it stands is not asked for again.
##
## Never in the way of play: a pass runs after a synchronization that worked, on its
## own HTTPRequest so no request of the game waits on it, one file at a time with a
## frame between two. Whatever stops it -- no connection, the server busy or saying
## to wait, logs switched off on that server -- keeps every file and leaves the next
## pass for later: a minute, doubling up to an hour, or what the server's
## `retry_after` says, or a day when the server takes no logs at all.

signal pass_finished(uploaded: int)

enum Outcome {
	## The server has this file as it stands.
	DONE,
	## Nothing uploaded: nothing new, refused as it stands, or to try again next pass.
	LATER,
	## Not this student, this pass.
	SKIP_STUDENT,
	## Stop the pass; `_retry_at` says when the next may run.
	STOP,
}

const URL_ROUTE: String = "raw_log_upload_url"
const CONFIRM_ROUTE: String = "confirm_raw_log_upload"
const API_TIMEOUT_SECONDS: float = 30.0
const PUT_TIMEOUT_SECONDS: float = 120.0
## The most files one pass uploads; the rest wait for the next.
const MAX_FILES_PER_PASS: int = 50
## A day's file that is still growing is uploaded again at most this often: the
## server counts the upload URLs it hands out per student and day.
const TODAY_INTERVAL_SECONDS: int = 900
const FIRST_DELAY_SECONDS: int = 60
const MAX_DELAY_SECONDS: int = 3600
const DISABLED_DELAY_SECONDS: int = 86400
## What the server answers when a file can never be taken as it is: kept here, and
## not asked for again until it changes or the app does.
const REFUSALS: PackedStringArray = ["FILE_TOO_LARGE", "DAY_QUOTA_EXCEEDED", "INVALID_LOG_FILE",
		"INVALID_STUDENT", "INVALID_LOCALE", "INVALID_DATE", "INVALID_MINIGAME", "INVALID_PART", "INVALID_SIZE", "INVALID_SHA256"]

## Sends one request: (method: int, url: String, headers: PackedStringArray, body:
## PackedByteArray) -> {"result": int, "code": int, "body": PackedByteArray}. Its own
## HTTPRequest unless a test puts something else here.
var transport: Callable = Callable()
## The server's base URL and the request headers of the account; ServerManager's
## unless a test puts something else here.
var api_url: Callable = Callable()
var api_headers: Callable = Callable()
## The student folders to upload: [{"code": int, "locale": String, "folder": String}].
## Every student of the account on this device unless a test says otherwise.
var student_folders: Callable = Callable()
## Which account is signed in, as a text that changes with it; its folder unless a
## test puts something else here.
var account: Callable = Callable()
var running: bool = false
## The account the running pass is for.
var _pass_account: String = ""
var _retry_at: int = 0
var _failures: int = 0
## path of a day's file, without its suffix -> ticks it was last uploaded at, for today's.
var _last_upload: Dictionary[String, int] = {}
var _http: HTTPRequest


func _ready() -> void:
	_http = HTTPRequest.new()
	# Never let the HTTP client ask for a compressed answer: S3 has none to give, and
	# a browser forbids the header anyway.
	_http.accept_gzip = false
	add_child(_http)


## Uploads what is waiting, unless a pass is running or the last one said to wait.
## Returns how many files the server now has.
func run_pass() -> int:
	if running or Time.get_ticks_msec() < _retry_at:
		return 0
	running = true
	_pass_account = _account()
	var uploaded: int = 0
	var files_left: int = MAX_FILES_PER_PASS
	var stopped: bool = false
	for student_entry: Dictionary in _student_folders():
		if stopped or files_left <= 0:
			break
		var store: RawLogStore = RawLogStore.new(str(student_entry.folder))
		store.prune()
		for name: String in store.names():
			if files_left <= 0:
				break
			var outcome: Outcome = await _upload(store, int(student_entry.code), str(student_entry.locale), name)
			if outcome == Outcome.STOP:
				stopped = true
				break
			if outcome == Outcome.SKIP_STUDENT:
				break
			if outcome == Outcome.DONE:
				uploaded += 1
				files_left -= 1
			if is_inside_tree():
				await get_tree().process_frame
			if _account_changed():
				stopped = true
				break
		if not stopped:
			store.prune()
	if not stopped:
		_failures = 0
	running = false
	pass_finished.emit(uploaded)
	return uploaded


## One day's file, the whole way. DONE when the server has it as it stands.
func _upload(store: RawLogStore, code: int, locale: String, name: String) -> Outcome:
	var parts: Array[String] = RawLogStore.split_name(name)
	if store.is_deleted(name):
		# The server has the whole of that day, and this is only what came after.
		Log.warn("RawLogUploader: Not uploading part of a day already uploaded and deleted (%s)" % parts[1])
		return Outcome.LATER
	var plain: PackedByteArray = store.content(name)
	if plain.is_empty():
		return Outcome.LATER
	var plain_sha: String = RawLogStore.sha256(plain).hex_encode()
	if plain_sha == store.uploaded_sha(name):
		return Outcome.LATER
	var app_version: String = _app_version()
	if not store.refusal(name, plain_sha, app_version).is_empty():
		return Outcome.LATER
	var is_today: bool = parts[0] >= ClientTime.today()
	if is_today and _last_upload.has(store.dir.path_join(name)) \
			and Time.get_ticks_msec() - _last_upload[store.dir.path_join(name)] < TODAY_INTERVAL_SECONDS * 1000:
		return Outcome.LATER

	var part: String = store.part()
	if part.is_empty():
		return Outcome.LATER

	var gzipped: PackedByteArray = plain.compress(FileAccess.COMPRESSION_GZIP)
	var file: Dictionary = {"code": code, "locale": locale, "date": parts[0], "minigame": parts[1], "part": part}
	var request: Dictionary = file.duplicate()
	request["size"] = gzipped.size()
	request["sha256"] = Marshalls.raw_to_base64(RawLogStore.sha256(gzipped))
	var answer: Dictionary = await _api(URL_ROUTE, request)
	if _account_changed():
		return Outcome.STOP
	if int(answer.code) != 200:
		return _refused(store, name, plain_sha, app_version, answer)
	var body: Dictionary = answer.json
	if str(body.get("status", "")) == "uploaded":
		store.set_uploaded(name, plain)
		_last_upload[store.dir.path_join(name)] = Time.get_ticks_msec()
		return Outcome.DONE
	var upload: Variant = body.get("upload")
	if not (upload is Dictionary) or not ((upload as Dictionary).get("url") is String):
		Log.warn("RawLogUploader: The server's answer has no upload URL")
		return _stop_for_a_while({})

	var put: Dictionary = await _put(upload as Dictionary, gzipped)
	if _account_changed():
		return Outcome.STOP
	if int(put.result) != HTTPRequest.RESULT_SUCCESS:
		Log.warn("RawLogUploader: The upload did not reach the bucket (result %d)" % int(put.result))
		return _stop_for_a_while({})
	if int(put.code) < 200 or int(put.code) >= 300:
		# Expired, or not what was signed: asked for again next pass.
		Log.warn("RawLogUploader: The bucket refused the upload (code %d)" % int(put.code))
		return Outcome.LATER

	var confirmed: Dictionary = await _api(CONFIRM_ROUTE, file)
	if _account_changed():
		return Outcome.STOP
	if int(confirmed.code) != 200:
		return _refused(store, name, plain_sha, app_version, confirmed)
	store.set_uploaded(name, plain)
	_last_upload[store.dir.path_join(name)] = Time.get_ticks_msec()
	Log.info("RawLogUploader: Uploaded a day's %s log" % parts[1])
	return Outcome.DONE


## What a refusal of the server means for this file and this pass.
func _refused(store: RawLogStore, name: String, plain_sha: String, app_version: String, answer: Dictionary) -> Outcome:
	var status: int = int(answer.code)
	var error_code: String = str((answer.json as Dictionary).get("error_code", ""))
	if status == 0 or status == 401 or status == 429 or (status >= 500 and error_code != "RAW_LOGS_DISABLED"):
		if status == 401:
			Log.warn("RawLogUploader: The server did not take this device's session")
		return _stop_for_a_while(answer.json as Dictionary)
	match error_code:
		"RAW_LOGS_DISABLED":
			Log.info("RawLogUploader: This server takes no logs; keeping them and trying again tomorrow")
			_retry_at = Time.get_ticks_msec() + DISABLED_DELAY_SECONDS * 1000
			return Outcome.STOP
		"STUDENT_NOT_FOUND":
			return Outcome.SKIP_STUDENT
		"NOT_UPLOADED", "CHECKSUM_MISMATCH", "NOT_REQUESTED":
			# The upload went astray: from the URL again, next pass.
			return Outcome.LATER
		"APP_VERSION_REQUIRED":
			Log.error("RawLogUploader: The server did not see this app's version")
			return _stop_for_a_while({})
	if error_code in REFUSALS:
		Log.warn("RawLogUploader: The server refused a day's file (%s); it stays on this device" % error_code)
		store.set_refused(name, plain_sha, app_version, error_code)
		return Outcome.LATER
	Log.warn("RawLogUploader: Unexpected answer %d (%s)" % [status, error_code.left(32)])
	return _stop_for_a_while({})


## Stops the pass and sets when the next one may run: what `retry_after` says, or a
## delay doubling from a minute up to an hour.
func _stop_for_a_while(body: Dictionary) -> Outcome:
	var seconds: int = mini(MAX_DELAY_SECONDS, FIRST_DELAY_SECONDS * int(pow(2, _failures)))
	var retry_after: Variant = body.get("retry_after")
	if retry_after is int or retry_after is float:
		seconds = maxi(1, int(retry_after))
	_failures = mini(_failures + 1, 10)
	_retry_at = Time.get_ticks_msec() + seconds * 1000
	return Outcome.STOP


## A JSON request to the API: {"code", "json"}. An expired access token is refreshed
## and the request sent again, once.
func _api(route: String, data: Dictionary) -> Dictionary:
	var answer: Dictionary = await _api_once(route, data)
	if int(answer.code) == 401 and str((answer.json as Dictionary).get("error_code", "")) == "TOKEN_EXPIRED" \
			and await (ServerManager as ServerManagerClass).refresh_session() and not _account_changed():
		answer = await _api_once(route, data)
	return answer


func _api_once(route: String, data: Dictionary) -> Dictionary:
	var url: String = (api_url.call() as String) if api_url.is_valid() else (ServerManager as ServerManagerClass).environment_url
	var headers: PackedStringArray = (api_headers.call() as PackedStringArray) if api_headers.is_valid() \
			else (ServerManager as ServerManagerClass)._create_request_headers(true)
	var sent: Dictionary = await _send(HTTPClient.METHOD_POST, url + route, headers, JSON.stringify(data).to_utf8_buffer())
	var json: Variant = null
	if int(sent.result) == HTTPRequest.RESULT_SUCCESS and not (sent.body as PackedByteArray).is_empty():
		var parser: JSON = JSON.new()
		if parser.parse((sent.body as PackedByteArray).get_string_from_utf8()) == OK:
			json = parser.data
	var status: int = int(sent.code) if int(sent.result) == HTTPRequest.RESULT_SUCCESS else 0
	return {"code": status, "json": json if json is Dictionary else {}}


## The PUT to the presigned URL, with exactly the headers the server named: they are
## in the signature. The length is set from the body.
func _put(upload: Dictionary, gzipped: PackedByteArray) -> Dictionary:
	var headers: PackedStringArray = []
	var named: Variant = upload.get("headers", {})
	if named is Dictionary:
		for header: Variant in (named as Dictionary).keys():
			headers.append("%s: %s" % [str(header), str((named as Dictionary)[header])])
	return await _send(HTTPClient.METHOD_PUT, str(upload.url), headers, gzipped)


func _send(method: int, url: String, headers: PackedStringArray, body: PackedByteArray) -> Dictionary:
	if transport.is_valid():
		return await transport.call(method, url, headers, body)
	if _http == null:
		return {"result": HTTPRequest.RESULT_CANT_CONNECT, "code": 0, "body": PackedByteArray()}
	(ServerManager as ServerManagerClass).apply_proxy_to(_http)
	_http.timeout = PUT_TIMEOUT_SECONDS if method == HTTPClient.METHOD_PUT else API_TIMEOUT_SECONDS
	var error: Error = _http.request_raw(url, headers, method, body)
	if error != OK:
		Log.warn("RawLogUploader: Cannot send the request. Error: %s" % error_string(error))
		return {"result": HTTPRequest.RESULT_CANT_CONNECT, "code": 0, "body": PackedByteArray()}
	var completed: Array = await _http.request_completed
	return {"result": completed[0], "code": completed[1], "body": completed[3]}


## Whether another account signed in, or this one out, since the pass started. The
## requests carry the token of whoever is signed in: another account's could have a
## student of the same code, who would be given these logs. And the folder may be gone,
## so nothing is written in it either.
func _account_changed() -> bool:
	return _account() != _pass_account


func _account() -> String:
	if account.is_valid():
		return str(account.call())
	return UserDataManager.get_teacher_folder() if UserDataManager.teacher_settings else ""


func _app_version() -> String:
	return str(ProjectSettings.get_setting("application/config/version", "")).strip_edges()


## Every student of the account with a folder on this device, in every language.
func _student_folders() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if student_folders.is_valid():
		for entry: Variant in student_folders.call() as Array:
			result.append(entry as Dictionary)
		return result
	var settings: TeacherSettings = UserDataManager.teacher_settings
	if settings == null or settings.is_guest or settings.token.is_empty():
		return result
	for student_data: StudentData in settings.get_all_students_data():
		for locale: String in UserDataManager.get_student_locales_on_disk(student_data.code):
			var folder: String = UserDataManager.find_student_dir(student_data.code, locale)
			if not folder.is_empty() and DirAccess.dir_exists_absolute(folder.path_join(RawLogStore.FOLDER)):
				result.append({"code": student_data.code, "locale": locale, "folder": folder})
	return result
