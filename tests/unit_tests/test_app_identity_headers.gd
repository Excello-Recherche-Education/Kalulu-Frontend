extends GutTest
## Every request to the API says which app is calling, so the server can tell the 3.x
## apps already installed from newer ones. The names are the ones the backend reads.


func _header_value(headers: PackedStringArray, header_name: String) -> String:
	for header: String in headers:
		if header.get_slice(":", 0).strip_edges().to_lower() == header_name.to_lower():
			return header.substr(header.find(":") + 1).strip_edges()
	return "<missing>"


func test_header_names_are_the_ones_the_backend_reads() -> void:
	assert_eq(ServerManagerClass.APP_VERSION_HEADER, "X-Kalulu-App-Version")
	assert_eq(ServerManagerClass.PLATFORM_HEADER, "X-Kalulu-Platform")


func test_identity_headers_carry_the_app_version_and_platform() -> void:
	var headers: PackedStringArray = ServerManagerClass.app_identity_headers()
	assert_eq(headers.size(), 2)
	assert_eq(_header_value(headers, "X-Kalulu-App-Version"),
			str(ProjectSettings.get_setting("application/config/version")))
	assert_eq(_header_value(headers, "X-Kalulu-Platform"), OS.get_name())


func test_the_version_is_a_dotted_number() -> void:
	var version: String = _header_value(ServerManagerClass.app_identity_headers(), "X-Kalulu-App-Version")
	assert_true(RegEx.create_from_string("^\\d+\\.\\d+\\.\\d+$").search(version) != null,
			"config/version should look like 3.1.7, got '%s'" % version)


func test_every_api_request_sends_them() -> void:
	for json_body: bool in [false, true]:
		var headers: PackedStringArray = ServerManager.call("_create_request_headers", json_body)
		assert_ne(_header_value(headers, "X-Kalulu-App-Version"), "<missing>")
		assert_eq(_header_value(headers, "X-Kalulu-Platform"), OS.get_name())


func test_the_json_content_type_is_still_sent() -> void:
	var headers: PackedStringArray = ServerManager.call("_create_request_headers", true)
	assert_eq(_header_value(headers, "Content-Type"), "application/json")


func test_the_language_pack_download_adds_no_header() -> void:
	# The pack is a presigned S3 GET: nothing of ours may ride on it.
	var source: String = FileAccess.get_file_as_string(
			"res://sources/menus/language_selection/package_downloader.gd")
	assert_false("app_identity_headers" in source)
	assert_false("_create_request_headers" in source)
