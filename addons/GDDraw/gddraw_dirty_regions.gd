@tool
extends RefCounted
## Sparse document-space tiles. An empty set means the whole supplied region.
const TILE := 128

static func regions(size: Vector2i, region: Rect2i, tiles: Dictionary = {}) -> Array[Rect2i]:
	var result: Array[Rect2i] = []
	var bounds := region.intersection(Rect2i(Vector2i.ZERO, size))
	if not bounds.has_area(): return result
	if not tiles.is_empty():
		for tile in tiles:
			var area := Rect2i(tile * TILE, Vector2i.ONE * TILE).intersection(bounds)
			if area.has_area(): result.append(area)
	else:
		for y in range(bounds.position.y, bounds.end.y, TILE):
			for x in range(bounds.position.x, bounds.end.x, TILE):
				result.append(Rect2i(x, y, mini(TILE, bounds.end.x - x), mini(TILE, bounds.end.y - y)))
	return result
