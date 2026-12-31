class_name StudentData
extends Resource

enum Level {
	BEGINNER,
	REVIEWER,
	ADULT
}

@export var code: int = 0
@export var name: String = ""
@export var level: Level = Level.BEGINNER
@export var age: int = 0
@export var last_modified: String = ""
## The language pack this student plays in, a key of Utils.SUPPORTED_LOCALES. Empty on
## a student saved before languages were per student: that one plays in the
## account's language, which is what TeacherSettings.get_student_locale answers.
##
## The server's: it is changed through /set_student_language only, never pushed by
## the synchronization, and read back from every answer that lists the students
## (TeacherSettings.update_from_dict, set_data_student_with_code).
@export var locale: String = ""
## When `level` was last set, UTC, and in which language: the server keeps a level per
## language, and `level` is the current language's. A stamp for another language than
## the current one stands for nothing, and the synchronization reads it so. "" until
## the synchronization first exchanges the level with the server.
@export var level_last_modified: String = ""
@export var level_locale: String = ""
## The "shared with researchers" box, ticked unless the educator unticked it -- for a
## student whose parents refused. An unticked student never appears in a research
## export. The server's: changed through /set_student_research_sharing only, never
## by the synchronization, and read back from every answer that lists the students.
@export var research_shared: bool = true


func to_dict() -> Dictionary:
	return {
		"code": code,
		"name": name,
		"level": level,
		"age": age,
		"last_modified": last_modified,
	}
