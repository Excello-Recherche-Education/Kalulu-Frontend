extends GutTest
## The log volume tool: it measures what a student stores, and never prints an
## account's email or a folder named after a child.

const TOOL_SCRIPT: GDScript = preload("res://tools/measure_log_volume.gd")
const ROOT: String = "user://test_measure_log_volume"

var _tool: Node


func before_each() -> void:
	_remove(ROOT)
	_tool = TOOL_SCRIPT.new()


func after_each() -> void:
	_tool.free()
	_remove(ROOT)


func _remove(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	for file_name: String in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(file_name))
	for child: String in DirAccess.get_directories_at(path):
		_remove(path.path_join(child))
	DirAccess.remove_absolute(path)


func test_the_account_email_is_replaced_by_a_number() -> void:
	var label: String = _tool.call("_label", ROOT, ROOT.path_join("jean@example.org/2/fr_FR/123"))
	assert_eq(label, "account 1 / device 2 / fr_FR / student 123")


func test_a_folder_named_after_a_child_is_not_shown() -> void:
	var label: String = _tool.call("_label", ROOT, ROOT.path_join("jean@example.org/1/fr_FR/Lou"))
	assert_false("Lou" in label)
	assert_string_contains(label, "student (folder not shown)")


func test_arguments() -> void:
	var options: Dictionary = _tool.call("_parse_arguments",
			PackedStringArray(["--root", "/tmp/x", "--sizes-only", "--days", "3"]))
	assert_eq(options, {"root": "/tmp/x", "sizes_only": true, "days": 3})
	assert_true((_tool.call("_parse_arguments", PackedStringArray(["--days", "x"])) as Dictionary).has("error"))


func test_a_synthetic_student_is_measured() -> void:
	_tool.call("_write_synthetic_student", ROOT, 2, 1, 5)

	var students: PackedStringArray = _tool.call("_find_student_folders", ROOT)
	assert_eq(students.size(), 1)
	var report: Dictionary = _tool.call("_measure_student", ROOT, students[0])
	# 2 days x 1 lesson x 3 minigames, 5 answers each; no boss before lesson 4.
	assert_eq(report["sessions"], 6)
	assert_eq(report["answers"], 30)
	assert_eq(report["lessons"], 2)
	assert_eq(report["speeches"], 4)
	assert_gt(report["logs_raw"], report["logs_gzip"])
	assert_gt(report["jsonl_raw"], report["jsonl_gzip"])
	assert_gt(report["jsonl_gzip"], 0)
	for path: String in LessonLogger.log_resources.keys():
		if path.begins_with(ROOT):
			LessonLogger.log_resources.erase(path)
