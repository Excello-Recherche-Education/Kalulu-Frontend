class_name ClientTime
extends RefCounted
## Times the app records while a child plays, as the server takes them.
##
## Sessions, boss sessions and the per-answer logs are stamped by the device, possibly
## offline, with the device's offset: "2026-12-21T14:03:22+01:00". The offset is what
## tells a researcher the local time of day; the server stores UTC beside it. The
## state the synchronization compares (difficulty, speeches, level) keeps the format
## of every other timestamp of the app instead: UTC, no offset.


## The device's offset from UTC now, in minutes.
static func offset_minutes() -> int:
	return int(Time.get_time_zone_from_system().get("bias", 0))


## "+01:00" for 60 minutes, "-03:30" for -210, "+00:00" for UTC.
static func offset_string(minutes: int) -> String:
	var sign_text: String = "+" if minutes >= 0 else "-"
	var magnitude: int = absi(minutes)
	return "%s%02d:%02d" % [sign_text, floori(magnitude / 60.0), magnitude % 60]


## `unix_time` (seconds, UTC) as the local date and time with its offset, to the
## second, or to the millisecond with `with_milliseconds`.
static func iso_with_offset(unix_time: float, minutes: int = offset_minutes(), with_milliseconds: bool = false) -> String:
	var whole: int = floori(unix_time)
	var text: String = Time.get_datetime_string_from_unix_time(whole + minutes * 60)
	if with_milliseconds:
		var milliseconds: int = clampi(roundi((unix_time - whole) * 1000.0), 0, 999)
		text += ".%03d" % milliseconds
	return text + offset_string(minutes)


## Now, as iso_with_offset writes it.
static func now_with_offset(with_milliseconds: bool = false) -> String:
	return iso_with_offset(Time.get_unix_time_from_system(), offset_minutes(), with_milliseconds)


## The local date of `unix_time`, "YYYY-MM-DD".
static func local_date(unix_time: float, minutes: int = offset_minutes()) -> String:
	return Time.get_date_string_from_unix_time(floori(unix_time) + minutes * 60)


## Today's local date.
static func today() -> String:
	return local_date(Time.get_unix_time_from_system())


## Now in UTC with no offset, the format of every last_modified of the app.
static func now_utc() -> String:
	return Time.get_datetime_string_from_system(true)


## `unix_time` in UTC with no offset.
static func utc_string(unix_time: int) -> String:
	return Time.get_datetime_string_from_unix_time(unix_time)


## The unix time of a timestamp written either way: with an offset, "Z", or none (UTC).
## 0 for an empty or unreadable one.
static func to_unix(text: String) -> int:
	var value: String = text.strip_edges()
	if value.length() < 19:
		return 0
	var base: String = value.substr(0, 19)
	var rest: String = value.substr(19)
	# Fractions of a second carry nothing the comparisons need.
	if rest.begins_with("."):
		var index: int = 1
		while index < rest.length() and rest[index].is_valid_int():
			index += 1
		rest = rest.substr(index)
	var minutes: int = 0
	if rest.length() == 6 and (rest[0] == "+" or rest[0] == "-") and rest[3] == ":":
		var hours_text: String = rest.substr(1, 2)
		var minutes_text: String = rest.substr(4, 2)
		if not hours_text.is_valid_int() or not minutes_text.is_valid_int():
			return 0
		minutes = int(hours_text) * 60 + int(minutes_text)
		if rest[0] == "-":
			minutes = -minutes
	elif not (rest.is_empty() or rest == "Z" or rest == "z"):
		return 0
	if not _datetime_pattern().search(base):
		return 0
	return Time.get_unix_time_from_datetime_string(base) - minutes * 60


static var _pattern: RegEx


## What Time.get_unix_time_from_datetime_string reads without an engine error.
static func _datetime_pattern() -> RegEx:
	if _pattern == null:
		_pattern = RegEx.create_from_string("^\\d{4}-\\d{2}-\\d{2}[T ]\\d{2}:\\d{2}:\\d{2}$")
	return _pattern
