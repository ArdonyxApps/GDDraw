@tool
extends RefCounted
## Bounded statistics cache. CPU image owners seed this after uploads so live
## painting never needs a GPU readback just to update the neutral height.
const GRID := 64
const LIMIT := 128
static var _cache := {}

static func estimate(image: Image) -> float:
	if not image or image.is_empty(): return 0.5
	if image.is_compressed():
		image = image.duplicate()
		if image.decompress() != OK: return 0.5
	var width := image.get_width()
	var height := image.get_height()
	var nx := mini(width, GRID)
	var ny := mini(height, GRID)
	var total := 0.0
	# Deterministic stratified samples avoid locking onto regularly repeated
	# texels. Small maps are sampled exhaustively, including non-square maps.
	for y in range(ny):
		for x in range(nx):
			var jx := float((x * 73 + y * 151) % 257 + 0.5) / 257.0
			var jy := float((x * 199 + y * 97) % 263 + 0.5) / 263.0
			var px := mini(width - 1, int((x + jx) * width / nx))
			var py := mini(height - 1, int((y + jy) * height / ny))
			var value := image.get_pixel(px, py).r
			total += clampf(value, 0.0, 1.0) if is_finite(value) else 0.5
	return total / (nx * ny)

static func remember(texture: Texture2D, image: Image) -> float:
	if not texture: return 0.5
	var mean := estimate(image)
	if _cache.size() >= LIMIT: _cache.erase(_cache.keys()[0])
	var id := texture.get_instance_id()
	_cache[id] = {"texture": weakref(texture), "mean": mean}
	var invalidate := forget.bind(id)
	if not texture.changed.is_connected(invalidate): texture.changed.connect(invalidate)
	return mean

static func mean_height(texture: Texture2D) -> float:
	if not texture: return 0.5
	var cached: Dictionary = _cache.get(texture.get_instance_id(), {})
	if cached.get("texture") and cached.texture.get_ref() == texture: return cached.mean
	return remember(texture, texture.get_image())

static func forget(id: int) -> void:
	_cache.erase(id)
