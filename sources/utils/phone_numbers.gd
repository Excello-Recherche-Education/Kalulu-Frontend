class_name PhoneNumbers
extends RefCounted
## The countries offered next to a phone field, and the light checks the app makes on
## a number before the server decides.
##
## The server parses every number with libphonenumber and alone says whether it is
## a mobile that can receive a code. Here only the shape is checked, so a typo is
## caught before a request, and the country picked goes along for a number typed
## without its "+". Any country works: a number typed with its "+" and country code
## needs no country from this list, which is what OTHER_REGION is for.

## The country "Other": the number must then be typed with its "+".
const OTHER_REGION: String = ""
## The fewest and the most digits a phone number can have, country code included.
const MIN_DIGITS: int = 6
const MAX_DIGITS: int = 15
## The characters a number may be typed with besides its digits.
const SEPARATORS: String = " .-()/"
## ISO 3166 code, the country's own name for itself, and its calling code. Names
## are endonyms, like the language picker's "Español (Argentina)", so they read the
## same whatever the interface's language. Where Kalulu is used: the French-speaking
## world, Latin America, southern Europe, and their neighbours.
const COUNTRIES: Array[Array] = [
	["DZ", "Algérie", "213"],
	["AD", "Andorra", "376"],
	["AO", "Angola", "244"],
	["AR", "Argentina", "54"],
	["BE", "Belgique", "32"],
	["BJ", "Bénin", "229"],
	["BO", "Bolivia", "591"],
	["BR", "Brasil", "55"],
	["BF", "Burkina Faso", "226"],
	["CV", "Cabo Verde", "238"],
	["CM", "Cameroun", "237"],
	["CA", "Canada", "1"],
	["CL", "Chile", "56"],
	["CO", "Colombia", "57"],
	["CG", "Congo", "242"],
	["CR", "Costa Rica", "506"],
	["CI", "Côte d'Ivoire", "225"],
	["CU", "Cuba", "53"],
	["DE", "Deutschland", "49"],
	["EC", "Ecuador", "593"],
	["SV", "El Salvador", "503"],
	["ES", "España", "34"],
	["FR", "France", "33"],
	["GA", "Gabon", "241"],
	["GP", "Guadeloupe", "590"],
	["GT", "Guatemala", "502"],
	["GF", "Guyane", "594"],
	["HT", "Haïti", "509"],
	["HN", "Honduras", "504"],
	["IT", "Italia", "39"],
	["RE", "La Réunion", "262"],
	["LU", "Luxembourg", "352"],
	["MG", "Madagascar", "261"],
	["ML", "Mali", "223"],
	["MA", "Maroc", "212"],
	["MQ", "Martinique", "596"],
	["MU", "Maurice", "230"],
	["YT", "Mayotte", "262"],
	["MX", "México", "52"],
	["MZ", "Moçambique", "258"],
	["MC", "Monaco", "377"],
	["NI", "Nicaragua", "505"],
	["NE", "Niger", "227"],
	["NC", "Nouvelle-Calédonie", "687"],
	["PA", "Panamá", "507"],
	["PY", "Paraguay", "595"],
	["PE", "Perú", "51"],
	["PF", "Polynésie française", "689"],
	["PT", "Portugal", "351"],
	["PR", "Puerto Rico", "1"],
	["CD", "RD Congo", "243"],
	["DO", "República Dominicana", "1"],
	["PM", "Saint-Pierre-et-Miquelon", "508"],
	["SN", "Sénégal", "221"],
	["CH", "Suisse", "41"],
	["TG", "Togo", "228"],
	["TN", "Tunisie", "216"],
	["GB", "United Kingdom", "44"],
	["US", "United States", "1"],
	["UY", "Uruguay", "598"],
	["VE", "Venezuela", "58"],
]


## The country a phone field starts on for `locale` ("fr_FR" -> "FR"), or "" (Other)
## when the locale names no country on the list.
static func default_region_for(locale: String) -> String:
	var parts: PackedStringArray = locale.split("_")
	if parts.size() < 2:
		return OTHER_REGION
	var region: String = parts[1].to_upper()
	return region if has_region(region) else OTHER_REGION


static func has_region(region: String) -> bool:
	for country: Array in COUNTRIES:
		if country[0] == region:
			return true
	return false


## "France +33", what the country list shows.
static func label_for(country: Array) -> String:
	return "%s +%s" % [country[1], country[2]]


## The digits of `text`, without its "+" and its separators.
static func digits_of(text: String) -> String:
	var digits: String = ""
	for character: String in text:
		if character >= "0" and character <= "9":
			digits += character
	return digits


## Whether `text` is written like a phone number: digits, an optional leading "+",
## the usual separators, and between MIN_DIGITS and MAX_DIGITS digits.
static func is_plausible(text: String) -> bool:
	var trimmed: String = text.strip_edges()
	if trimmed.is_empty():
		return false
	for index: int in trimmed.length():
		var character: String = trimmed[index]
		if character >= "0" and character <= "9":
			continue
		if character == "+" and index == 0:
			continue
		if character in SEPARATORS:
			continue
		return false
	var count: int = digits_of(trimmed).length()
	return count >= MIN_DIGITS and count <= MAX_DIGITS


## Whether a number typed in `text` needs a country to be read: it has no "+".
static func needs_region(text: String) -> bool:
	return not text.strip_edges().begins_with("+")


## Whether what was typed in a sign-in field is a phone number rather than an
## email: no "@", and written like a number.
static func looks_like_phone(text: String) -> bool:
	return not "@" in text and is_plausible(text)


## Whether two typings of one number are the same number: separators aside.
static func same_number(first: String, second: String) -> bool:
	var first_trimmed: String = first.strip_edges()
	var second_trimmed: String = second.strip_edges()
	return first_trimmed.begins_with("+") == second_trimmed.begins_with("+") \
			and digits_of(first_trimmed) == digits_of(second_trimmed)
