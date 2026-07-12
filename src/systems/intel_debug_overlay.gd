extends Node3D

## Reiner Debug-Layer: zeichnet fuer jeden aktiven Sektor im TacticalIntelHub
## ein farbiges Quad (rot=Live, gelb=Ghost), Deckkraft nach DangerLevel.
## Keine Spiellogik - nur damit man der KI beim "Denken" zusehen kann.

@export var quad_height: float = 0.05

var _markers: Dictionary = {} # Vector2i -> MeshInstance3D

func _process(_delta: float) -> void:
	var active_set: Dictionary = {}
	for sector in TacticalIntelHub.get_active_sectors():
		active_set[sector] = true
		_update_marker(sector)
	for sector in _markers.keys():
		if not active_set.has(sector):
			_markers[sector].queue_free()
			_markers.erase(sector)

func _update_marker(sector: Vector2i) -> void:
	var cell_size: float = TacticalIntelHub.CELL_SIZE
	var marker: MeshInstance3D = _markers.get(sector)
	if marker == null:
		marker = MeshInstance3D.new()
		var mesh := PlaneMesh.new()
		mesh.size = Vector2(cell_size * 0.9, cell_size * 0.9)
		marker.mesh = mesh
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		marker.material_override = material
		add_child(marker)
		_markers[sector] = marker
		marker.position = Vector3((sector.x + 0.5) * cell_size, quad_height, (sector.y + 0.5) * cell_size)

	var status: GameEnums.IntelStatus = TacticalIntelHub.get_intel_status(sector)
	var danger: float = TacticalIntelHub.get_danger_level(sector)
	var material: StandardMaterial3D = marker.material_override
	if status == GameEnums.IntelStatus.LIVE:
		material.albedo_color = Color(1.0, 0.15, 0.1, clampf(0.3 + danger * 0.1, 0.3, 0.85))
	else:
		material.albedo_color = Color(1.0, 0.7, 0.1, clampf(0.2 + danger * 0.05, 0.2, 0.6))
