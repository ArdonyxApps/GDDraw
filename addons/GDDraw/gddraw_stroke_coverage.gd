@tool
extends RefCounted
## Lazily allocated float blocks. Ownership follows the suspended stroke.
## A small dab must not allocate a float for every texel of a 4K document.
const BLOCK_SIZE := 1024
class Block:
	var values := PackedFloat32Array()
	func _init() -> void: values.resize(BLOCK_SIZE)

var _size := 0
var blocks := {}
var _last_index := -1
var _last_block: Block

func resize(length: int) -> void:
	_size = length
	blocks.clear()
	_last_index = -1
	_last_block = null

func size() -> int: return _size

func read(index: int) -> float:
	var block_index := index >> 10
	if block_index != _last_index:
		_last_index = block_index
		_last_block = blocks.get(block_index)
	return _last_block.values[index & (BLOCK_SIZE - 1)] if _last_block else 0.0

func write(index: int, value: float) -> void:
	var block_index := index >> 10
	if block_index != _last_index:
		_last_index = block_index
		_last_block = blocks.get(block_index)
	if not _last_block:
		_last_block = Block.new()
		blocks[block_index] = _last_block
	_last_block.values[index & (BLOCK_SIZE - 1)] = value
