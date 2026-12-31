class_name QrCode
extends RefCounted
## Turns a short text into a QR code (ISO/IEC 18004): byte mode, error correction M,
## versions 1 to 10 -- up to 213 bytes, enough for a link.
##
## Made here rather than fetched: the links it carries are a user's own, and are
## nobody else's business.

const MAX_VERSION: int = 10
## Error correction codewords in each block, and number of blocks, by version.
const EC_PER_BLOCK: PackedInt32Array = [0, 10, 16, 26, 18, 24, 16, 18, 22, 22, 26]
const BLOCKS: PackedInt32Array = [0, 1, 1, 1, 2, 2, 4, 4, 4, 5, 5]
## Data and error correction codewords together, by version.
const CODEWORDS: PackedInt32Array = [0, 26, 44, 70, 100, 134, 172, 196, 242, 292, 346]
## Error correction level M, as the format bits write it.
const LEVEL_M_BITS: int = 0

## Modules along a side.
var size: int = 0
## Row after row, 1 for a dark module.
var modules: PackedByteArray = []
## 1 for the modules that are not data: patterns, format, version.
var _reserved: PackedByteArray = []


## The code of `text`, null when it is too long.
static func encode(text: String) -> QrCode:
	var data: PackedByteArray = text.to_utf8_buffer()
	for version: int in range(1, MAX_VERSION + 1):
		var capacity: int = CODEWORDS[version] - EC_PER_BLOCK[version] * BLOCKS[version]
		var length_bits: int = 8 if version < 10 else 16
		if 4 + length_bits + data.size() * 8 <= capacity * 8:
			var qr: QrCode = QrCode.new()
			qr._build(version, _codewords(data, version, capacity, length_bits))
			return qr
	return null


func is_dark(column: int, row: int) -> bool:
	return modules[row * size + column] == 1


# --- Data --------------------------------------------------------------------
static func _codewords(data: PackedByteArray, version: int, capacity: int, length_bits: int) -> PackedByteArray:
	var bits: PackedByteArray = []
	_append_bits(bits, 0b0100, 4)
	_append_bits(bits, data.size(), length_bits)
	for byte: int in data:
		_append_bits(bits, byte, 8)
	_append_bits(bits, 0, mini(4, capacity * 8 - bits.size()))
	while bits.size() % 8 != 0:
		bits.append(0)
	var bytes: PackedByteArray = []
	for at: int in range(0, bits.size(), 8):
		var byte: int = 0
		for bit: int in 8:
			byte = (byte << 1) | bits[at + bit]
		bytes.append(byte)
	var pad: int = 0xEC
	while bytes.size() < capacity:
		bytes.append(pad)
		pad = 0xEC ^ 0x11 ^ pad
	return _interleave(bytes, version)


static func _append_bits(bits: PackedByteArray, value: int, count: int) -> void:
	for shift: int in range(count - 1, -1, -1):
		bits.append((value >> shift) & 1)


## Splits the data into the version's blocks, the shorter ones first, adds each one's
## error correction, and takes a codeword from each in turn.
static func _interleave(data: PackedByteArray, version: int) -> PackedByteArray:
	var count: int = BLOCKS[version]
	var ec_length: int = EC_PER_BLOCK[version]
	var short_length: int = data.size() / count
	var long_blocks: int = data.size() % count
	var divisor: PackedByteArray = _divisor(ec_length)
	var blocks: Array[PackedByteArray] = []
	var corrections: Array[PackedByteArray] = []
	var at: int = 0
	for index: int in count:
		var length: int = short_length + (1 if index >= count - long_blocks else 0)
		var block: PackedByteArray = data.slice(at, at + length)
		at += length
		blocks.append(block)
		corrections.append(_remainder(block, divisor))
	var result: PackedByteArray = []
	for column: int in short_length + 1:
		for block: PackedByteArray in blocks:
			if column < block.size():
				result.append(block[column])
	for column: int in ec_length:
		for correction: PackedByteArray in corrections:
			result.append(correction[column])
	return result


## Product in GF(2^8) modulo 0x11D.
static func _multiply(a: int, b: int) -> int:
	var product: int = 0
	for shift: int in range(7, -1, -1):
		product = (product << 1) ^ ((product >> 7) * 0x11D)
		product ^= ((b >> shift) & 1) * a
	return product


static func _divisor(degree: int) -> PackedByteArray:
	var result: PackedByteArray = []
	result.resize(degree)
	result[degree - 1] = 1
	var root: int = 1
	for _step: int in degree:
		for at: int in degree:
			result[at] = _multiply(result[at], root)
			if at + 1 < degree:
				result[at] ^= result[at + 1]
		root = _multiply(root, 0x02)
	return result


static func _remainder(data: PackedByteArray, divisor: PackedByteArray) -> PackedByteArray:
	var result: PackedByteArray = []
	result.resize(divisor.size())
	for byte: int in data:
		var factor: int = byte ^ result[0]
		result.remove_at(0)
		result.append(0)
		for at: int in result.size():
			result[at] ^= _multiply(divisor[at], factor)
	return result


# --- Drawing -----------------------------------------------------------------
func _build(version: int, codewords: PackedByteArray) -> void:
	size = version * 4 + 17
	modules.resize(size * size)
	_reserved.resize(size * size)
	_draw_patterns(version)
	_draw_format(0)
	_draw_codewords(codewords)
	var best_mask: int = 0
	var lowest: int = -1
	for mask: int in 8:
		_apply_mask(mask)
		_draw_format(mask)
		var penalty: int = _penalty()
		if lowest < 0 or penalty < lowest:
			lowest = penalty
			best_mask = mask
		_apply_mask(mask)
	_apply_mask(best_mask)
	_draw_format(best_mask)


func _set_pattern(column: int, row: int, dark: bool) -> void:
	modules[row * size + column] = 1 if dark else 0
	_reserved[row * size + column] = 1


func _draw_patterns(version: int) -> void:
	for at: int in size:
		_set_pattern(6, at, at % 2 == 0)
		_set_pattern(at, 6, at % 2 == 0)
	for corner: Vector2i in [Vector2i(3, 3), Vector2i(size - 4, 3), Vector2i(3, size - 4)]:
		for dy: int in range(-4, 5):
			for dx: int in range(-4, 5):
				var column: int = corner.x + dx
				var row: int = corner.y + dy
				if column >= 0 and column < size and row >= 0 and row < size:
					var ring: int = maxi(absi(dx), absi(dy))
					_set_pattern(column, row, ring != 2 and ring != 4)
	# Alignment patterns: none in version 1, then on two lines, on three from version 7.
	var centres: PackedInt32Array = []
	if version >= 7:
		centres = [6, (size - 1) / 2, size - 7]
	elif version >= 2:
		centres = [6, size - 7]
	var last: int = centres.size() - 1
	for across: int in centres.size():
		for down: int in centres.size():
			# Three corners hold a finder pattern instead.
			if (across == 0 and down == 0) or (across == 0 and down == last) or (across == last and down == 0):
				continue
			for dy: int in range(-2, 3):
				for dx: int in range(-2, 3):
					_set_pattern(centres[across] + dx, centres[down] + dy, maxi(absi(dx), absi(dy)) != 1)
	if version >= 7:
		var remainder: int = version
		for _step: int in 12:
			remainder = (remainder << 1) ^ ((remainder >> 11) * 0x1F25)
		var bits: int = version << 12 | remainder
		for at: int in 18:
			var dark: bool = (bits >> at) & 1 == 1
			_set_pattern(size - 11 + at % 3, at / 3, dark)
			_set_pattern(at / 3, size - 11 + at % 3, dark)


func _draw_format(mask: int) -> void:
	var data: int = LEVEL_M_BITS << 3 | mask
	var remainder: int = data
	for _step: int in 10:
		remainder = (remainder << 1) ^ ((remainder >> 9) * 0x537)
	var bits: int = (data << 10 | remainder) ^ 0x5412
	for at: int in 15:
		var dark: bool = (bits >> at) & 1 == 1
		# Around the top left finder pattern, then along the two others.
		if at < 6:
			_set_pattern(8, at, dark)
		elif at < 8:
			_set_pattern(8, at + 1, dark)
		elif at == 8:
			_set_pattern(7, 8, dark)
		else:
			_set_pattern(14 - at, 8, dark)
		if at < 8:
			_set_pattern(size - 1 - at, 8, dark)
		else:
			_set_pattern(8, size - 15 + at, dark)
	_set_pattern(8, size - 8, true)


## Fills the free modules in two-column strips, from the right, up then down.
func _draw_codewords(codewords: PackedByteArray) -> void:
	var at: int = 0
	var right: int = size - 1
	while right >= 1:
		# The vertical timing pattern takes a whole column.
		if right == 6:
			right = 5
		for step: int in size:
			for side: int in 2:
				var column: int = right - side
				var upward: bool = (right + 1) & 2 == 0
				var row: int = size - 1 - step if upward else step
				if _reserved[row * size + column] == 0 and at < codewords.size() * 8:
					modules[row * size + column] = (codewords[at >> 3] >> (7 - (at & 7))) & 1
					at += 1
		right -= 2


func _apply_mask(mask: int) -> void:
	for row: int in size:
		for column: int in size:
			if _reserved[row * size + column] == 0 and _is_masked(mask, column, row):
				modules[row * size + column] ^= 1


static func _is_masked(mask: int, column: int, row: int) -> bool:
	match mask:
		0:
			return (column + row) % 2 == 0
		1:
			return row % 2 == 0
		2:
			return column % 3 == 0
		3:
			return (column + row) % 3 == 0
		4:
			return (column / 3 + row / 2) % 2 == 0
		5:
			return column * row % 2 + column * row % 3 == 0
		6:
			return (column * row % 2 + column * row % 3) % 2 == 0
	return ((column + row) % 2 + column * row % 3) % 2 == 0


## How hard the code would be to read: long runs, blocks of one colour, shapes like
## a finder pattern, too many dark modules. The lowest of the eight masks is kept.
func _penalty() -> int:
	var penalty: int = 0
	var dark_count: int = 0
	for line: int in size:
		penalty += _line_penalty(line * size, 1) + _line_penalty(line, size)
	for row: int in size:
		for column: int in size:
			var here: int = modules[row * size + column]
			dark_count += here
			if column + 1 < size and row + 1 < size and here == modules[row * size + column + 1] \
					and here == modules[(row + 1) * size + column] and here == modules[(row + 1) * size + column + 1]:
				penalty += 3
	return penalty + int(absf(dark_count * 20.0 - size * size * 10.0) / (size * size)) * 10


func _line_penalty(start: int, stride: int) -> int:
	var penalty: int = 0
	var run: int = 0
	var previous: int = -1
	var window: int = 0
	for at: int in size:
		var here: int = modules[start + at * stride]
		run = run + 1 if here == previous else 1
		previous = here
		if run == 5:
			penalty += 3
		elif run > 5:
			penalty += 1
		window = ((window << 1) | here) & 0x7FF
		# 1011101 with four light modules on one side.
		if at >= 10 and (window == 0b10111010000 or window == 0b00001011101):
			penalty += 40
	return penalty
