extends GutTest
## No personal data or secret in the app's logs: emails are masked, tokens replaced,
## and request and response bodies are described rather than written out.


func test_mask_email_keeps_only_first_letters_and_top_level_domain() -> void:
	assert_eq(Log.mask_email("jean.dupont@example.org"), "j***@e***.org")
	assert_eq(Log.mask_email("a@b.fr"), "a***@b***.fr")


func test_mask_email_on_something_that_is_not_an_address() -> void:
	assert_eq(Log.mask_email(""), "")
	assert_eq(Log.mask_email("not an address"), "***")
	assert_eq(Log.mask_email("@nothing.before"), "***")


func test_redact_masks_an_address_in_free_text() -> void:
	var line: String = Log.redact("Login successful for teacher jean.dupont@example.org today")
	assert_eq(line, "Login successful for teacher j***@e***.org today")


func test_redact_masks_an_address_inside_an_account_path() -> void:
	var line: String = Log.redact("Loaded from user://marie+test@ecole.edu.fr/1/fr_FR/abc/progression.tres")
	assert_eq(line, "Loaded from user://m***@e***.fr/1/fr_FR/abc/progression.tres")


func test_redact_masks_every_address_in_a_line() -> void:
	var line: String = Log.redact("from a@one.com to b@two.org")
	assert_eq(line, "from a***@o***.com to b***@t***.org")


func test_redact_replaces_a_jwt() -> void:
	var token: String = "eyJhbGciOiJIUzI1NiJ9.eyJJRCI6MSwiZW1haWwiOiJ4In0.c2lnbmF0dXJl"
	var line: String = Log.redact("token = %s" % token)
	assert_false(token in line)
	assert_string_contains(line, Log.REDACTED_TOKEN)


func test_redact_replaces_any_bearer_header() -> void:
	var line: String = Log.redact("[Authorization: Bearer opaque-secret-value, Content-Type: x]")
	assert_false("opaque-secret-value" in line)
	assert_string_contains(line, "Bearer " + Log.REDACTED_TOKEN)


func test_mask_phone_keeps_two_digits_at_each_end() -> void:
	assert_eq(Log.mask_phone("+33612345678"), "+33***78")
	assert_eq(Log.mask_phone("06 12 34 56 78"), "06***78", "a number typed by hand too")
	assert_eq(Log.mask_phone("12"), "***")
	assert_eq(Log.mask_phone(""), "")


func test_mask_identifier_picks_the_mask_by_shape() -> void:
	assert_eq(Log.mask_identifier("jane@example.org"), "j***@e***.org")
	assert_eq(Log.mask_identifier("+5491123456789"), "+54***89")


func test_redact_masks_a_phone_number_in_international_form() -> void:
	var line: String = Log.redact("Register: phone +33612345678 accepted, then +5491123456789")
	assert_false("612345678" in line)
	assert_false("1123456789" in line)
	assert_string_contains(line, "+33***78")
	assert_string_contains(line, "+54***89")
	assert_eq(Log.redact(line), line, "masking twice changes nothing")


func test_redact_is_idempotent() -> void:
	var once: String = Log.redact("j@example.org Bearer abc")
	assert_eq(Log.redact(once), once)


func test_redact_leaves_ordinary_lines_alone() -> void:
	var line: String = "BaseMinigame: Start minigame=frog lesson=12 difficulty=2"
	assert_eq(Log.redact(line), line)


func test_logged_lines_are_redacted_before_they_are_kept() -> void:
	Log.info("TestLogRedaction: probe someone@example.org")
	var last: String = Log.all_logs[Log.all_logs.size() - 1]
	assert_false("someone@example.org" in last)
	assert_string_contains(last, "s***@e***.org")


func test_request_headers_are_described_by_name_only() -> void:
	var described: String = ServerManagerClass.describe_headers(
			PackedStringArray(["Authorization: Bearer secret", "Content-Type: application/json"]))
	assert_eq(described, "[Authorization, Content-Type]")


func test_request_data_is_described_by_keys_only() -> void:
	var described: String = ServerManagerClass.describe_keys(
			{"email": "x@example.org", "password": "hunter2", "students": [{"name": "Lou"}]})
	assert_eq(described, "[email, password, students]")


func test_response_body_is_described_without_its_content() -> void:
	var body: String = JSON.stringify({"email": "x@example.org", "token": "abc", "students": {"1": {"name": "Lou"}}})
	var described: String = ServerManagerClass.describe_body(body, JSON.parse_string(body))
	assert_false("Lou" in described)
	assert_false("x@example.org" in described)
	assert_false("abc\"" in described)
	assert_string_contains(described, "bytes")


func test_error_body_keeps_the_server_error_text() -> void:
	var body: String = JSON.stringify({"error": "Student limit reached"})
	var described: String = ServerManagerClass.describe_body(body, JSON.parse_string(body))
	assert_string_contains(described, "error = \"Student limit reached\"")


func test_body_that_is_not_json_is_not_written_out() -> void:
	var described: String = ServerManagerClass.describe_body("<html>secret</html>", null)
	assert_false("secret" in described)
	assert_string_contains(described, "not JSON")
