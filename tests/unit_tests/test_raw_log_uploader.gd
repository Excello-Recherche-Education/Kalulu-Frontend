extends GutTest
## The per-answer logs reach the server's bucket the server's way, and never at the
## cost of a log: a file leaves the device only once the server confirmed it, and
## whatever stops an upload keeps every file for a later pass.
##
## No server is called: a fake transport answers as the server's contract
## (sync-v3-more-data in the backend) says it would, and records every request.

const API: String = "https://api.test.invalid/"
const BUCKET_URL: String = "https://bucket.test.invalid/raw/817/7407/zz_AA/2026-12-21-frog.jsonl.gz?X-Amz-Signature=abc"
const DAY: String = "2026-12-21"

var uploader: RawLogUploader
var requests: Array[Dictionary] = []
## Answers to give, in order: {"code", "json"} for the API, {"code"} for the bucket,
## or {"result"} for a request that never got an answer.
var answers: Array[Dictionary] = []
var _folders: Array[Dictionary] = []


func before_each() -> void:
	requests.clear()
	answers.clear()
	_folders = [{"code": 125, "locale": "zz_AA", "folder": "user://test_raw_log_uploader/125"},
			{"code": 126, "locale": "zz_AA", "folder": "user://test_raw_log_uploader/126"}]
	_remove("user://test_raw_log_uploader")
	uploader = RawLogUploader.new()
	uploader.transport = _fake_send
	uploader.api_url = func() -> String: return API
	uploader.api_headers = func() -> PackedStringArray: return PackedStringArray(["X-Kalulu-App-Version: 4.0.0", "Authorization: Bearer t", "Content-Type: application/json"])
	uploader.student_folders = func() -> Array: return _folders
	add_child_autofree(uploader)


func after_each() -> void:
	_remove("user://test_raw_log_uploader")


func _remove(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	for file_name: String in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(file_name))
	for child: String in DirAccess.get_directories_at(path):
		_remove(path.path_join(child))
	DirAccess.remove_absolute(path)


func _fake_send(method: int, url: String, headers: PackedStringArray, body: PackedByteArray) -> Dictionary:
	requests.append({"method": method, "url": url, "headers": headers, "body": body})
	var answer: Dictionary = answers.pop_front() if not answers.is_empty() else {"result": HTTPRequest.RESULT_CANT_CONNECT}
	if answer.has("result"):
		return {"result": answer.result, "code": 0, "body": PackedByteArray()}
	var text: String = JSON.stringify(answer.get("json", {}))
	return {"result": HTTPRequest.RESULT_SUCCESS, "code": answer.code, "body": text.to_utf8_buffer()}


func _log(code: int, date: String = DAY, minigame: String = "frog") -> void:
	var folder: String = "user://test_raw_log_uploader/%d" % code
	LessonLogger.log_answer(folder, RawLogFormat.answer_line(date + "T09:14:05.418+01:00", minigame, 4,
			{"ID": 12}, {"ID": 14}, false))


func _pending() -> Dictionary:
	return {"code": 200, "json": {"status": "pending", "upload": {"method": "PUT", "url": BUCKET_URL,
			"headers": {"Content-Type": "application/gzip", "x-amz-checksum-sha256": "<from the request>"}, "expires_in": 900}}}


func _confirmed() -> Dictionary:
	return {"code": 200, "json": {"status": "uploaded", "file": {"lines": 1}}}


func _body(request: Dictionary) -> Dictionary:
	return JSON.parse_string((request.body as PackedByteArray).get_string_from_utf8()) as Dictionary


func _accept_warnings() -> void:
	for tracked_error: GutTrackedError in get_errors():
		tracked_error.handled = true


func test_a_day_s_file_goes_announced_put_and_confirmed() -> void:
	_log(125)
	answers = [_pending(), {"code": 200}, _confirmed()]
	var uploaded: int = await uploader.run_pass()
	assert_eq(uploaded, 1)
	assert_eq(requests.size(), 3)

	var asked: Dictionary = _body(requests[0])
	assert_eq(requests[0].url, API + "raw_log_upload_url")
	assert_eq(requests[0].method, HTTPClient.METHOD_POST)
	assert_eq(asked.code, 125.0)
	assert_eq(asked.locale, "zz_AA")
	assert_eq(asked.date, DAY)
	assert_eq(asked.minigame, "frog")

	var put: Dictionary = requests[1]
	assert_eq(put.method, HTTPClient.METHOD_PUT)
	assert_eq(put.url, BUCKET_URL, "the presigned URL, as given")
	assert_eq(put.headers, PackedStringArray(["Content-Type: application/gzip", "x-amz-checksum-sha256: <from the request>"]),
			"exactly the headers the server named, nothing of the API's: no token goes to the bucket")
	var gzipped: PackedByteArray = put.body
	assert_eq(int(asked.size), gzipped.size(), "the size announced is the size sent")
	assert_eq(asked.sha256, Marshalls.raw_to_base64(RawLogStore.sha256(gzipped)), "and the SHA-256 is the bytes'")
	var plain: String = gzipped.decompress_dynamic(-1, FileAccess.COMPRESSION_GZIP).get_string_from_utf8()
	assert_true(plain.begins_with("{") and plain.ends_with("}\n"), "JSON Lines")

	assert_eq(requests[2].url, API + "confirm_raw_log_upload")
	assert_eq(_body(requests[2]), {"code": 125.0, "locale": "zz_AA", "date": DAY, "minigame": "frog", "part": asked.part})
	assert_eq(asked.part, RawLogStore.new("user://test_raw_log_uploader/125").part(), "drawn once, and kept")

	requests.clear()
	assert_eq(await uploader.run_pass(), 0)
	assert_eq(requests.size(), 0, "the server has it as it stands: nothing asked again")


func test_each_student_and_device_has_its_own_part() -> void:
	var parts: Dictionary = {}
	for folder: String in ["125", "126", "another_device/125"]:
		var part: String = RawLogStore.new("user://test_raw_log_uploader/" + folder).part()
		assert_eq(part.length(), 8)
		assert_true(part.is_valid_hex_number() and part == part.to_lower(), "as the server checks it")
		parts[part] = true
	assert_eq(parts.size(), 3)


func test_a_pass_stops_when_the_account_changes() -> void:
	# Signed out, or another account in, while the first, second or third request was
	# on its way: its token must not carry this account's logs.
	for changes_at: int in [1, 2, 3]:
		_remove("user://test_raw_log_uploader")
		_log(125)
		_log(126)
		requests.clear()
		answers = [_pending(), {"code": 200}, _confirmed(), _pending(), {"code": 200}, _confirmed()]
		uploader.account = func() -> String: return "one" if requests.size() < changes_at else "another"
		assert_eq(await uploader.run_pass(), 0)
		assert_eq(requests.size(), changes_at, "nothing more is sent")
		var store: RawLogStore = RawLogStore.new("user://test_raw_log_uploader/125")
		assert_eq(store.uploaded_sha(store.names()[0]), "", "nor written")


func test_the_same_file_already_there_needs_no_upload() -> void:
	_log(125)
	answers = [{"code": 200, "json": {"status": "uploaded", "file": {}}}]
	assert_eq(await uploader.run_pass(), 1)
	assert_eq(requests.size(), 1, "no PUT, no confirmation")


func test_no_connection_keeps_everything_and_waits() -> void:
	_log(125)
	_log(126)
	answers = [{"result": HTTPRequest.RESULT_CANT_CONNECT}]
	assert_eq(await uploader.run_pass(), 0)
	assert_eq(requests.size(), 1, "the pass stops at the first failure")
	assert_eq(RawLogStore.new("user://test_raw_log_uploader/125").names().size(), 1, "the file is kept")
	requests.clear()
	assert_eq(await uploader.run_pass(), 0)
	assert_eq(requests.size(), 0, "the next pass waits a minute")
	_accept_warnings()


func test_the_server_s_wait_is_respected() -> void:
	_log(125)
	answers = [{"code": 429, "json": {"error_code": "RATE_LIMITED", "retry_after": 3600}}]
	await uploader.run_pass()
	assert_gt(uploader._retry_at - Time.get_ticks_msec(), 3500 * 1000, "an hour, as the server said")
	_accept_warnings()


func test_a_server_that_takes_no_logs_is_asked_again_a_day_later() -> void:
	_log(125)
	answers = [{"code": 503, "json": {"error_code": "RAW_LOGS_DISABLED"}}]
	await uploader.run_pass()
	assert_gt(uploader._retry_at - Time.get_ticks_msec(), 86000 * 1000)
	assert_eq(RawLogStore.new("user://test_raw_log_uploader/125").names().size(), 1)
	_accept_warnings()


func test_a_file_refused_as_it_is_is_kept_and_not_sent_again() -> void:
	_log(125)
	answers = [{"code": 413, "json": {"error_code": "FILE_TOO_LARGE", "max": 1048576}}]
	assert_eq(await uploader.run_pass(), 0)
	requests.clear()
	assert_eq(await uploader.run_pass(), 0)
	assert_eq(requests.size(), 0, "not asked again while it is the same")
	assert_eq(RawLogStore.new("user://test_raw_log_uploader/125").names().size(), 1, "and never deleted")
	_log(125)
	uploader._last_upload.clear()
	answers = [{"code": 200, "json": {"status": "uploaded"}}]
	assert_eq(await uploader.run_pass(), 1, "a changed file is another file")
	_accept_warnings()


func test_a_file_the_server_finds_malformed_is_kept() -> void:
	_log(125)
	answers = [_pending(), {"code": 200}, {"code": 422, "json": {"error_code": "INVALID_LOG_FILE", "details": "a line has no lesson"}}]
	assert_eq(await uploader.run_pass(), 0)
	var store: RawLogStore = RawLogStore.new("user://test_raw_log_uploader/125")
	assert_eq(store.uploaded_sha(store.names()[0]), "", "not marked as uploaded")
	assert_eq(store.names().size(), 1)
	_accept_warnings()


func test_an_upload_that_went_astray_starts_again_next_pass() -> void:
	_log(125)
	answers = [_pending(), {"code": 200}, {"code": 409, "json": {"error_code": "CHECKSUM_MISMATCH"}}]
	assert_eq(await uploader.run_pass(), 0)
	requests.clear()
	answers = [_pending(), {"code": 200}, _confirmed()]
	assert_eq(await uploader.run_pass(), 1, "from the URL again")
	_accept_warnings()


func test_an_expired_url_is_asked_for_again() -> void:
	_log(125)
	answers = [_pending(), {"code": 403}]
	assert_eq(await uploader.run_pass(), 0)
	assert_eq(requests.size(), 2, "no confirmation of an upload the bucket refused")
	_accept_warnings()


func test_a_student_the_server_does_not_know_does_not_stop_the_others() -> void:
	_log(125, DAY, "frog")
	_log(125, DAY, "crabs")
	_log(126)
	answers = [{"code": 404, "json": {"error_code": "STUDENT_NOT_FOUND"}}, {"code": 200, "json": {"status": "uploaded"}}]
	assert_eq(await uploader.run_pass(), 1)
	assert_eq(requests.size(), 2, "125's second file is not tried; 126's is")
	assert_eq(_body(requests[1]).code, 126.0)


func test_part_of_a_day_already_deleted_is_never_uploaded() -> void:
	_log(125)
	var store: RawLogStore = RawLogStore.new("user://test_raw_log_uploader/125")
	store._state["deleted"] = {"%s-frog" % DAY: true}
	store._save_state()
	assert_eq(await uploader.run_pass(), 0)
	assert_eq(requests.size(), 0, "it would replace the server's whole day with a part of it")
	_accept_warnings()


func test_today_s_file_is_not_uploaded_at_every_pass() -> void:
	var today: String = ClientTime.today()
	_log(125, today)
	answers = [{"code": 200, "json": {"status": "uploaded"}}]
	assert_eq(await uploader.run_pass(), 1)
	_log(125, today)
	requests.clear()
	assert_eq(await uploader.run_pass(), 0)
	assert_eq(requests.size(), 0, "it grew, but was uploaded minutes ago: the server counts the URLs it hands out")


func test_a_classmate_s_file_of_the_same_minigame_does_not_wait() -> void:
	var today: String = ClientTime.today()
	_log(125, today)
	_log(126, today)
	answers = [{"code": 200, "json": {"status": "uploaded"}}, {"code": 200, "json": {"status": "uploaded"}}]
	assert_eq(await uploader.run_pass(), 2, "each student has their own file of the day")
