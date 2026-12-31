extends GutTest
## A device keeps one pack per language its students play in.
##
## The downloader used to check a single pack, the account's. It now checks that one
## first, then every other language a student of the device plays in, and keeps each
## up to date. A failure on the account's pack is reported as before; one on another
## student's pack is skipped, unless that student is waiting for it.
##
## Built without the scene, like the downloader's other tests: its _ready starts a
## real download.

var downloader: PackageDownloader


func before_each() -> void:
	downloader = PackageDownloader.new()


func after_each() -> void:
	downloader.free()
	PackageDownloader.required_language = ""
	PackageDownloader.return_scene = ""


func _account() -> TeacherSettings:
	var settings: TeacherSettings = TeacherSettings.new()
	settings._language = "fr_FR"
	for code_and_device: Array in [[123, 1], [124, 1], [125, 2], [126, 2]]:
		var student: StudentData = StudentData.new()
		student.code = code_and_device[0]
		var device: int = code_and_device[1]
		if not settings.students.has(device):
			var device_students: Array[StudentData] = []
			settings.students[device] = device_students
		settings.students[device].append(student)
	return settings


func test_an_account_in_one_language_needs_one_pack() -> void:
	assert_eq(PackageDownloader.languages_to_check("fr_FR", _account(), 1),
			["fr_FR"] as Array[String])


func test_the_account_s_pack_comes_first_then_each_student_language_once() -> void:
	var settings: TeacherSettings = _account()
	settings.set_student_locale(124, "es_AR")
	settings.set_student_locale(125, "pt_BR")
	settings.set_student_locale(126, "es_AR")
	assert_eq(PackageDownloader.languages_to_check("fr_FR", settings, 0),
			["fr_FR", "es_AR", "pt_BR"] as Array[String])


func test_a_device_needs_only_its_own_students_packs() -> void:
	var settings: TeacherSettings = _account()
	settings.set_student_locale(125, "pt_BR")
	assert_eq(PackageDownloader.languages_to_check("fr_FR", settings, 1),
			["fr_FR"] as Array[String], "pt_BR is played on device 2 only")
	assert_eq(PackageDownloader.languages_to_check("fr_FR", settings, 2),
			["fr_FR", "pt_BR"] as Array[String])


func test_a_language_kalulu_does_not_have_is_never_fetched() -> void:
	var settings: TeacherSettings = _account()
	(settings.students[1][0] as StudentData).locale = "xx_XX"
	assert_eq(PackageDownloader.languages_to_check("fr_FR", settings, 0),
			["fr_FR"] as Array[String])


func test_no_account_needs_the_device_s_pack_only() -> void:
	assert_eq(PackageDownloader.languages_to_check("es_CO", null, 0),
			["es_CO"] as Array[String])


func test_a_failure_on_the_account_s_pack_is_reported() -> void:
	downloader.primary_language = "fr_FR"
	downloader.language = "fr_FR"
	assert_true(downloader._failure_matters())


func test_a_failure_on_another_student_s_pack_is_skipped() -> void:
	downloader.primary_language = "fr_FR"
	downloader.language = "es_AR"
	assert_false(downloader._failure_matters(),
			"one language that will not update must not hold up the whole device")


func test_unless_a_student_is_waiting_for_that_pack() -> void:
	downloader.primary_language = "fr_FR"
	downloader.language = "es_AR"
	PackageDownloader.required_language = "es_AR"
	assert_true(downloader._failure_matters(),
			"a student who cannot log in without it has to be told why")


func test_the_pack_somebody_asked_for_is_fetched_whoever_plays_on_this_device() -> void:
	# The educator put a student of another device on it: nobody plays in it here.
	var settings: TeacherSettings = TeacherSettings.new()
	settings._language = "fr_FR"
	assert_eq(PackageDownloader.languages_to_check("fr_FR", settings, 1, "es_AR"), ["fr_FR", "es_AR"] as Array[String])
	assert_eq(PackageDownloader.languages_to_check("fr_FR", settings, 1, "fr_FR"), ["fr_FR"] as Array[String])
	assert_eq(PackageDownloader.languages_to_check("fr_FR", settings, 1), ["fr_FR"] as Array[String])
