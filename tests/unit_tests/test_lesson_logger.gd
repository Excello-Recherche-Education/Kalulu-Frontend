extends GutTest
## The per-answer logs on the device: one JSON line per answer, pack ids only, one
## file per local date and minigame, the old logs converted once, and nothing kept
## once the server has it.
##
## The logs go in a subfolder of their own. The student folder also holds what
## UserDataManager keeps there -- progression.tres, difficulty.tres, boss.tres... --
## and the old logs, named after the minigame beside them, once sent every boss log
## onto boss.tres.

const STUDENT_DATA_FILES: Array[String] = [
	"progression.tres", "difficulty.tres", "speeches.tres",
	"remediation.tres", "confusion_matrix.tres", "boss.tres", "sessions.tres",
]
const AT: String = "2026-12-21T09:14:05.418+01:00"

var _folder: String = ""


func before_each() -> void:
	_folder = "user://test_lesson_logger"
	_remove(_folder)
	DirAccess.make_dir_recursive_absolute(_folder)


func after_each() -> void:
	_remove(_folder)


func _remove(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	for file_name: String in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(file_name))
	for child: String in DirAccess.get_directories_at(path):
		_remove(path.path_join(child))
	DirAccess.remove_absolute(path)


func _line(minigame: String, at: String = AT) -> Dictionary:
	return RawLogFormat.answer_line(at, minigame, 4, {"ID": 12, "Grapheme": "ch", "Phoneme": "S"},
			{"ID": 14, "Grapheme": "j", "Phoneme": "Z"}, false, {"index": 0, "hints": 1, "session": "s-1"})


func _raw_dir() -> String:
	return _folder.path_join(RawLogStore.FOLDER)


func _lines_of(path: String) -> Array[Dictionary]:
	var lines: Array[Dictionary] = []
	for text: String in FileAccess.get_file_as_string(path).split("\n", false):
		lines.append(JSON.parse_string(text) as Dictionary)
	return lines


func _accept_warnings() -> void:
	for tracked_error: GutTrackedError in get_errors():
		tracked_error.handled = true


#region The line

func test_an_answer_is_one_line_in_the_day_s_file() -> void:
	LessonLogger.log_answer(_folder, _line("monkey"))
	LessonLogger.log_answer(_folder, _line("monkey"))
	var path: String = _raw_dir().path_join("2026-12-21-monkey.jsonl")
	assert_true(FileAccess.file_exists(path), "named after the answer's local date and the minigame")
	var lines: Array[Dictionary] = _lines_of(path)
	assert_eq(lines.size(), 2, "appended, one per answer")
	var line: Dictionary = lines[0]
	assert_eq(int(line.v), 1)
	assert_eq(line.at, AT, "the date and time with the device's offset")
	assert_eq(line.minigame, "monkey")
	assert_eq(line.lesson, 4.0)
	assert_eq(line.expected, {"gp": 12.0})
	assert_eq(line.response, {"gp": 14.0})
	assert_eq(line.correct, false)
	assert_eq(line.session, "s-1")
	assert_eq(line.hints, 1.0)


func test_no_text_reaches_a_line() -> void:
	var text: String = JSON.stringify(_line("monkey"))
	for word: String in ["Grapheme", "Phoneme", "\"ch\"", "\"j\""]:
		assert_false(text.contains(word), "pack ids only: %s must not be in the line" % word)
	assert_true(text.contains("\"lesson\":4,"), "integers stay integers, as the server checks")


func test_no_minigame_name_can_land_on_a_student_data_file() -> void:
	for data_file: String in STUDENT_DATA_FILES:
		var minigame: String = data_file.get_basename()
		LessonLogger.log_answer(_folder, _line(minigame))
		assert_false(FileAccess.file_exists(_folder.path_join(data_file)),
				"a minigame called '%s' must not write over %s" % [minigame, data_file])
	assert_eq(DirAccess.get_files_at(_folder).size(), 0, "nothing beside the student's data files")


func test_each_minigame_logs_its_own_kind_of_id() -> void:
	var gp: Dictionary = {"ID": 12, "Grapheme": "ch", "Phoneme": "S"}
	# The syllable minigames hand Syllables rows written like GPs.
	var syllable: Dictionary = {"ID": 40, "Grapheme": "cha", "LessonNb": 3}
	assert_eq(RawLogFormat.answer_ids("crabs", syllable, syllable), [{"syllable": 40}, {"syllable": 40}] as Array[Dictionary])
	assert_eq(RawLogFormat.answer_ids("jellyfish", syllable, {})[1], {}, "an empty stimulus stays empty")
	assert_eq(RawLogFormat.answer_ids("frog", gp, gp)[0], {"gp": 12})
	assert_eq(RawLogFormat.answer_ids("parakeets", {"pair": [gp, {"ID": 14}]}, {"pair": [gp, gp]})[0], {"pair": [12, 14]})
	assert_eq(RawLogFormat.answer_ids("penguin", {"gp": gp, "is_silent": false}, {"gp": gp, "is_silent": true})[1],
			{"gp": 12, "silent": true})
	assert_eq(RawLogFormat.answer_ids("ants", {"Word": {"ID": 1023, "Word": "chapeau"}}, {})[0], {"word": 1023})


func test_a_word_given_as_text_is_left_out_without_its_pack() -> void:
	if Database.is_open:
		pending("a language pack is open here, which would find the word")
		return
	assert_eq(RawLogFormat.answer_ids("ants", {"Word": "chapeau"}, {"Word": "chapeau"}), [{}, {}] as Array[Dictionary],
			"no id to be had, and the text never goes")
	var boss: Array[Dictionary] = RawLogFormat.answer_ids("boss", {"word": "chapo", "is_real_answer": true},
			{"word": "chapo", "is_real_answer": false})
	assert_eq(boss, [{"real": true}, {"real": false}] as Array[Dictionary], "the boss keeps what was said of the word")


func test_a_line_cut_short_is_left_out_and_does_not_eat_the_next() -> void:
	DirAccess.make_dir_recursive_absolute(_raw_dir())
	var path: String = _raw_dir().path_join("2026-12-21-frog.jsonl")
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(_line("frog")) + "\n{\"v\":1,\"at\":\"2026-12-2")
	file.close()
	LessonLogger.log_answer(_folder, _line("frog"))
	var store: RawLogStore = RawLogStore.new(_folder)
	var content: String = store.content("2026-12-21-frog").get_string_from_utf8()
	assert_eq(content.split("\n", false).size(), 2, "the two whole lines, not the broken one")
	_accept_warnings()


func test_the_gzip_is_one_the_server_can_read() -> void:
	var plain: PackedByteArray = RawLogFormat.to_jsonl([_line("frog")] as Array[Dictionary]).to_utf8_buffer()
	var gzipped: PackedByteArray = plain.compress(FileAccess.COMPRESSION_GZIP)
	assert_eq([gzipped[0], gzipped[1]], [0x1f, 0x8b], "a gzip stream, header and all")
	assert_eq(gzipped.decompress_dynamic(-1, FileAccess.COMPRESSION_GZIP), plain)
	var sha: String = Marshalls.raw_to_base64(RawLogStore.sha256(gzipped))
	assert_eq(sha.length(), 44, "base64 of the 32 bytes, as S3 names it")

#endregion

#region The old logs

func _write_old_log(relative: String, entries: Dictionary) -> String:
	var path: String = _folder.path_join(relative)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var log_resource: LogResource = LogResource.new()
	for lesson: int in entries.keys():
		for time: String in (entries[lesson] as Dictionary).keys():
			log_resource.add_log(lesson, entries[lesson][time], time)
	assert_eq(ResourceSaver.save(log_resource, path, ResourceSaver.FLAG_COMPRESS), OK)
	return path


func _old_answer(expected_id: int, given_id: int) -> Dictionary:
	return {
		"reponse": {"ID": given_id, "Grapheme": "x"}, "awaited_response": {"ID": expected_id, "Grapheme": "y"},
		"is_right": expected_id == given_id, "minigame": "crabs", "number_of_hints": 2,
		"current_progression": 1, "max_progression": 8, "current_lives": 3, "max_number_of_lives": 3,
	}


func test_an_old_log_is_converted_once_and_kept_until_uploaded() -> void:
	var path: String = _write_old_log("logs/crabs.tres", {4: {"14:03:22": {"answers": [_old_answer(40, 41), _old_answer(40, 40)]}}})
	var store: RawLogStore = RawLogStore.new(_folder)
	assert_eq(store.convert_legacy(), 1)
	assert_false(FileAccess.file_exists(path), "renamed, so it is never converted twice")
	assert_true(FileAccess.file_exists(path + RawLogStore.CONVERTED_SUFFIX), "and kept until the server has the lines")
	var name: String = RawLogStore.file_name(ClientTime.local_date(FileAccess.get_modified_time(path + RawLogStore.CONVERTED_SUFFIX)), "crabs")
	assert_eq(store.names(), [name] as Array[String], "the day the old log was last written")
	var lines: Array[Dictionary] = _lines_of(_raw_dir().path_join(name + RawLogStore.LEGACY_SUFFIX))
	assert_eq(lines.size(), 2)
	assert_eq(lines[0].legacy, true)
	assert_eq(lines[0].at, null, "no date to give")
	assert_eq(lines[0].time_of_day, "14:03:22")
	assert_eq(lines[0].expected, {"syllable": 40.0})
	assert_eq(lines[1].correct, true)
	assert_eq(lines[1].index, 1.0)
	assert_eq(RawLogStore.new(_folder).convert_legacy(), 0, "nothing the second time")


func test_the_oldest_logs_beside_the_data_files_are_converted_too() -> void:
	_write_old_log("frog.tres", {2: {"10:00:00": {"answers": [_old_answer(3, 3)]}}})
	var boss: UserBossData = UserBossData.new()
	boss.start_session(1766300000, 4)
	ResourceSaver.save(boss, _folder.path_join("boss.tres"))
	assert_eq(RawLogStore.new(_folder).convert_legacy(), 1)
	assert_true(FileAccess.file_exists(_folder.path_join("boss.tres")), "the boss sessions are not a log, and stay")
	assert_false(FileAccess.file_exists(_folder.path_join("frog.tres")))


func test_old_and_new_lines_of_one_day_make_one_file() -> void:
	var path: String = _write_old_log("logs/frog.tres", {2: {"10:00:00": {"answers": [_old_answer(3, 3)]}}})
	var date: String = ClientTime.local_date(FileAccess.get_modified_time(path))
	var store: RawLogStore = RawLogStore.new(_folder)
	store.convert_legacy()
	LessonLogger.log_answer(_folder, _line("frog", date + "T09:00:00.000+01:00"))
	var lines: PackedStringArray = store.content(RawLogStore.file_name(date, "frog")).get_string_from_utf8().split("\n", false)
	assert_eq(lines.size(), 2, "the server keeps one file per day and minigame")
	assert_true(lines[0].contains("\"legacy\":true"), "the old lines first")


func test_a_conversion_stopped_halfway_is_finished_not_repeated() -> void:
	var path: String = _write_old_log("logs/frog.tres", {2: {"10:00:00": {"answers": [_old_answer(3, 3)]}}})
	var store: RawLogStore = RawLogStore.new(_folder)
	store.convert_legacy()
	# As if the app died after writing the day's file, before renaming the old one.
	var converted: String = path + RawLogStore.CONVERTED_SUFFIX
	DirAccess.rename_absolute(converted, path)
	var name: String = store.names()[0]
	var part: String = _raw_dir().path_join(name + RawLogStore.LEGACY_SUFFIX)
	store._state["legacy_pending"] = {"logs/frog.tres": {"name": name, "sha256": RawLogStore.sha256(FileAccess.get_file_as_bytes(part)).hex_encode()}}
	store._save_state()
	assert_eq(RawLogStore.new(_folder).convert_legacy(), 0)
	assert_true(FileAccess.file_exists(converted), "renamed now")
	assert_eq(_lines_of(part).size(), 1, "and not converted a second time")

#endregion

#region Keeping it small

func test_a_day_the_server_has_is_deleted_once_it_is_over() -> void:
	var old_date: String = ClientTime.local_date(Time.get_unix_time_from_system() - 5 * 86400)
	var old_name: String = RawLogStore.file_name(old_date, "frog")
	LessonLogger.log_answer(_folder, _line("frog", old_date + "T09:00:00.000+01:00"))
	LessonLogger.log_answer(_folder, _line("frog", ClientTime.now_with_offset(true)))
	var today_name: String = RawLogStore.file_name(ClientTime.today(), "frog")
	# An old log converted into that day, as convert_legacy records it.
	var converted: String = _folder.path_join("logs/frog.tres" + RawLogStore.CONVERTED_SUFFIX)
	DirAccess.make_dir_recursive_absolute(converted.get_base_dir())
	FileAccess.open(converted, FileAccess.WRITE).close()
	var store: RawLogStore = RawLogStore.new(_folder)
	store._state["legacy_sources"] = {old_name: ["logs/frog.tres" + RawLogStore.CONVERTED_SUFFIX]}
	for name: String in store.names():
		store.set_uploaded(name, store.content(name))

	assert_eq(store.prune(), 1, "the old day only")
	assert_eq(store.names(), [today_name] as Array[String], "today's file can still grow")
	assert_false(FileAccess.file_exists(converted), "the old log goes with its day")
	assert_true(store.is_deleted(old_name), "its name is kept, so a late line never replaces the server's whole day")
	assert_eq(store.prune(Time.get_unix_time_from_system() + 7 * 86400), 1, "a week on, today is over too")
	assert_true(RawLogStore.new(_folder).is_deleted(today_name), "kept on disk")


func test_a_deleted_day_s_name_outlives_a_late_line_of_that_day() -> void:
	var store: RawLogStore = RawLogStore.new(_folder)
	store._state["deleted"] = {"2026-01-05-frog": true, "2026-01-05-crabs": true}
	# The clock set back: a line of a day the server has whole.
	LessonLogger.log_answer(_folder, _line("frog", "2026-01-05T09:00:00.000+01:00"))
	store.prune(ClientTime.to_unix("2026-06-01T09:00:00Z"))
	assert_true(store.is_deleted("2026-01-05-frog"), "it would replace the whole day")
	assert_false(store.is_deleted("2026-01-05-crabs"), "nothing left of this one")


func test_a_day_that_changed_since_its_upload_is_kept() -> void:
	LessonLogger.log_answer(_folder, _line("frog", "2026-01-05T09:00:00.000+01:00"))
	var store: RawLogStore = RawLogStore.new(_folder)
	store.set_uploaded("2026-01-05-frog", store.content("2026-01-05-frog"))
	LessonLogger.log_answer(_folder, _line("frog", "2026-01-05T09:05:00.000+01:00"))
	assert_eq(store.prune(), 0, "the server has only part of it")
	assert_eq(store.names(), ["2026-01-05-frog"] as Array[String])


func test_what_the_server_refused_stays_refused_until_it_changes() -> void:
	var store: RawLogStore = RawLogStore.new(_folder)
	store.set_refused("2026-01-05-frog", "abc", "4.0.0", "FILE_TOO_LARGE")
	assert_false(store.refusal("2026-01-05-frog", "abc", "4.0.0").is_empty())
	assert_true(store.refusal("2026-01-05-frog", "abd", "4.0.0").is_empty(), "another content may go")
	assert_true(store.refusal("2026-01-05-frog", "abc", "4.0.1").is_empty(), "another version of the app may write it right")
	assert_false(RawLogStore.new(_folder).refusal("2026-01-05-frog", "abc", "4.0.0").is_empty(), "kept on disk")

#endregion
