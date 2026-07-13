extends Node

## Rein logisches Terrain-Raster. Der Server mutiert Zellen autoritativ,
## Clients halten nur die zuletzt gesendeten Zellwerte fuer spaetere Darstellung.

signal terrain_cell_changed(cell: Vector2i, height: int, terrain_type: GameEnums.TerrainCellType)

const CELL_SIZE: float = 2.0

var _cells: Dictionary = {} # Vector2i -> {height: int, terrain_type: TerrainCellType}

func world_to_cell(position: Vector3) -> Vector2i:
	return Vector2i(floori(position.x / CELL_SIZE), floori(position.z / CELL_SIZE))

func cell_to_world(cell: Vector2i) -> Vector3:
	return Vector3((float(cell.x) + 0.5) * CELL_SIZE, 0.0, (float(cell.y) + 0.5) * CELL_SIZE)

func get_cell(cell: Vector2i) -> Dictionary:
	if not _cells.has(cell):
		_cells[cell] = {
			"height": 0,
			"terrain_type": GameEnums.TerrainCellType.DIRT,
		}
	return _cells[cell].duplicate()

func get_height(cell: Vector2i) -> int:
	return int(get_cell(cell)["height"])

func get_terrain_type(cell: Vector2i) -> GameEnums.TerrainCellType:
	return get_cell(cell)["terrain_type"]

func dig(cell: Vector2i, amount: int = 1) -> Dictionary:
	if not NetworkManager.is_server() or amount <= 0:
		return get_cell(cell)
	return adjust_height(cell, -amount)

func build_mound(cell: Vector2i, amount: int = 1) -> Dictionary:
	if not NetworkManager.is_server() or amount <= 0:
		return get_cell(cell)
	return adjust_height(cell, amount)

func adjust_height(cell: Vector2i, delta: int) -> Dictionary:
	if not NetworkManager.is_server() or delta == 0:
		return get_cell(cell)
	var data := get_cell(cell)
	data["height"] = int(data["height"]) + delta
	data["terrain_type"] = _terrain_type_for_height(int(data["height"]))
	_cells[cell] = data
	terrain_cell_changed.emit(cell, data["height"], data["terrain_type"])
	return data.duplicate()

func set_cell(cell: Vector2i, height: int, terrain_type: GameEnums.TerrainCellType = GameEnums.TerrainCellType.DIRT) -> void:
	if not NetworkManager.is_server():
		return
	_cells[cell] = {
		"height": height,
		"terrain_type": terrain_type,
	}
	terrain_cell_changed.emit(cell, height, terrain_type)

func apply_remote_cell(cell: Vector2i, height: int, terrain_type: GameEnums.TerrainCellType) -> void:
	if NetworkManager.is_server():
		return
	_cells[cell] = {
		"height": height,
		"terrain_type": terrain_type,
	}
	terrain_cell_changed.emit(cell, height, terrain_type)

func snapshot() -> Dictionary:
	return _cells.duplicate(true)

func _terrain_type_for_height(height: int) -> GameEnums.TerrainCellType:
	if height < 0:
		return GameEnums.TerrainCellType.TRENCH
	if height > 2:
		return GameEnums.TerrainCellType.ROCK
	return GameEnums.TerrainCellType.DIRT
