extends GridMap

const ITEM_GRASS: int = 0
const ITEM_TRENCH: int = 1
const ITEM_MOUND: int = 2
var _painted_cells: Dictionary = {} # Vector2i -> Vector3i

func _ready() -> void:
	cell_size = Vector3(TerrainManager.CELL_SIZE, TerrainManager.CELL_SIZE, TerrainManager.CELL_SIZE)
	mesh_library = _build_mesh_library()
	TerrainManager.terrain_cell_changed.connect(_on_terrain_cell_changed)
	for cell in TerrainManager.snapshot().keys():
		var data: Dictionary = TerrainManager.get_cell(cell)
		_paint_cell(cell, int(data["height"]), data["terrain_type"])

func _on_terrain_cell_changed(cell: Vector2i, height: int, terrain_type: GameEnums.TerrainCellType) -> void:
	_paint_cell(cell, height, terrain_type)

func _paint_cell(cell: Vector2i, height: int, terrain_type: GameEnums.TerrainCellType) -> void:
	if _painted_cells.has(cell):
		set_cell_item(_painted_cells[cell], -1)
	var grid_position := Vector3i(cell.x, clampi(height, -1, 1), cell.y)
	set_cell_item(grid_position, _item_for(height, terrain_type))
	_painted_cells[cell] = grid_position

func _item_for(height: int, terrain_type: GameEnums.TerrainCellType) -> int:
	if height < 0 or terrain_type == GameEnums.TerrainCellType.TRENCH:
		return ITEM_TRENCH
	if height > 0:
		return ITEM_MOUND
	return ITEM_GRASS

func _build_mesh_library() -> MeshLibrary:
	var library := MeshLibrary.new()
	_add_cube_item(library, ITEM_GRASS, "Wiese", Color(0.22, 0.48, 0.22, 1))
	_add_cube_item(library, ITEM_TRENCH, "Graben", Color(0.42, 0.25, 0.12, 1))
	_add_cube_item(library, ITEM_MOUND, "Wall", Color(0.24, 0.13, 0.06, 1))
	return library

func _add_cube_item(library: MeshLibrary, id: int, item_name: String, color: Color) -> void:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(TerrainManager.CELL_SIZE, TerrainManager.CELL_SIZE * 0.2, TerrainManager.CELL_SIZE)
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	mesh.material = material
	library.create_item(id)
	library.set_item_name(id, item_name)
	library.set_item_mesh(id, mesh)
