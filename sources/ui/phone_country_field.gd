class_name PhoneCountryField
extends FittedOptionButton
## The country a phone number is typed in, next to the number: every country of
## PhoneNumbers.COUNTRIES by its own name and calling code, then "Other", for a
## number typed with its "+" and country code.
##
## Opens on the country of the interface's language ("pt_BR" -> Brasil), which is
## where most numbers typed on this device are from. A FittedOptionButton, so a long
## name shrinks to the field rather than overflowing it.

var _regions: Array[String] = []


func _ready() -> void:
	super()
	clear()
	_regions.clear()
	for country: Array in PhoneNumbers.COUNTRIES:
		add_item(PhoneNumbers.label_for(country))
		_regions.append(country[0] as String)
	add_item(tr("PHONE_COUNTRY_OTHER"))
	_regions.append(PhoneNumbers.OTHER_REGION)
	select_region(PhoneNumbers.default_region_for(UserDataManager.get_language()))


## The ISO 3166 code of the country picked, "" for "Other".
func get_region() -> String:
	if selected < 0 or selected >= _regions.size():
		return PhoneNumbers.OTHER_REGION
	return _regions[selected]


## Picks `region`, or "Other" when it is not on the list.
func select_region(region: String) -> void:
	var index: int = _regions.find(region)
	select(index if index >= 0 else _regions.size() - 1)
