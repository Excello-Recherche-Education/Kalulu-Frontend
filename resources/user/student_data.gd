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
## Local only for now. The server has no locale per student yet, so this is never
## sent nor read back by the synchronization -- TeacherSettings.update_from_dict
## carries it over when the server's copy of the students replaces the local one.
@export var locale: String = ""


func to_dict() -> Dictionary:
	return {
		"code": code,
		"name": name,
		"level": level,
		"age": age,
		"last_modified": last_modified,
	}
