extends Node
## Writes the per-answer minigame logs, one line per answer as it is given.
##
## Into `raw_logs/` in the student's folder (RawLogStore): a subfolder, so no
## minigame name can land on one of the student's data files, which once sent every
## boss log onto boss.tres. The logs of earlier versions, LogResource files under
## `logs/`, are converted once per student and language, when the student logs in.

## The student folders whose old logs are being converted, or have been this run.
var _converted: Dictionary[String, bool] = {}


## Adds the answer `line` (RawLogFormat.answer_line) to the logs of the student whose
## folder is `student_folder`.
func log_answer(student_folder: String, line: Dictionary) -> void:
	if student_folder.is_empty():
		return
	if not RawLogStore.new(student_folder).append(line):
		Log.error("LessonLogger: An answer of %s could not be logged" % str(line.get("minigame", "?")))


## Converts the old logs of the student whose folder is `student_folder`, once per
## run, after a frame so the login is not held up.
func convert_legacy_logs(student_folder: String) -> void:
	if student_folder.is_empty() or _converted.has(student_folder):
		return
	_converted[student_folder] = true
	if not _has_legacy_logs(student_folder):
		return
	if is_inside_tree():
		await get_tree().process_frame
	var converted: int = RawLogStore.new(student_folder).convert_legacy()
	if converted > 0:
		Log.info("LessonLogger: %d old log file(s) converted" % converted)


static func _has_legacy_logs(student_folder: String) -> bool:
	for minigame: String in MinigameTypes.NAMES:
		if FileAccess.file_exists(student_folder.path_join("logs").path_join(minigame + ".tres")):
			return true
		if minigame != "boss" and FileAccess.file_exists(student_folder.path_join(minigame + ".tres")):
			return true
	return false
