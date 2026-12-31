extends GutTest
## The QR codes of links. The encoder was checked against a real reader (22 texts, over
## versions 1 to 10); what is pinned here is the code of one text, module for module.

## SHA-256 of the modules, as hexadecimal text.
const MODULES_HASH: String = "3d3335c6a2b52fbd8d7304d87e9bf6bb124c571a7ce49076fed2060cfb1afc02"


func test_the_size_follows_the_text() -> void:
	assert_eq(QrCode.encode("A").size, 21, "version 1")
	assert_eq(QrCode.encode("x".repeat(14)).size, 21)
	assert_eq(QrCode.encode("x".repeat(15)).size, 25, "version 2")
	assert_eq(QrCode.encode("x".repeat(213)).size, 57, "version 10")
	assert_null(QrCode.encode("x".repeat(214)), "too long is said, not cut")


func test_the_code_a_real_reader_read_does_not_change() -> void:
	var code: QrCode = QrCode.encode("https://wa.me/33123456789?text=Mot%20de%20passe%20Kalulu%20oubli%C3%A9")
	assert_eq(code.modules.hex_encode().sha256_text(), MODULES_HASH)


func test_a_view_of_nothing_draws_nothing() -> void:
	var view: QrCodeView = QrCodeView.new()
	autofree(view)
	view.text = "https://example.org"
	assert_not_null(view._code)
	view.text = ""
	assert_null(view._code)
