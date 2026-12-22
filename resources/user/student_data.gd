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


func to_dict() -> Dictionary:
	return {
		"code": code,
		"name": name,
		"level": level,
		"age": age,
		"last_modified": last_modified,
	}
