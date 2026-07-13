extends Node3D

## Spielsichtbarer Fog of War: Rasterfeld ueber dem Schlachtfeld, ein Tile
## pro TacticalIntelHub-Sektor (liest ausschliesslich den Client-Spiegel
## TacticalIntelHub.get_intel_status()/get_normalized_danger() - nie eigene
## Berechnung, damit ein Client strukturell nie mehr weiss als der Server
## ihm mitteilt). UNKNOWN-Sektoren bleiben dunkel abgedeckt; LIVE/GHOST
## werden aufgedeckt und nach Gefahrenlage eingefaerbt.
##
## Ersetzt den reinen Debug-Layer IntelDebugOverlay: gleiches Grundprinzip
## (ein Quad pro Sektor), aber volle Feldabdeckung statt nur aktiver
## Sektoren, plus tatsaechliche Verdunkelung statt reiner Gefahren-Anzeige.
##
## Bewusst Tile-Raster statt Shader/Textur-Maske: in dieser Umgebung laesst
## sich ein Shader-Ergebnis nicht visuell verifizieren (kein Zugriff auf den
## Godot-Editor), daher die pruefbare, bereits bewaehrte Variante (siehe
## vormals IntelDebugOverlay) - fuer Feldgroessen in dieser Groessenordnung
## kein Performance-Thema.

@export var field_center: Vector2 = Vector2.ZERO
@export var field_size: Vector2 = Vector2(70.0, 70.0)
@export var fog_height: float = 0.1
@export var fog_color: Color = Color(0.02, 0.02, 0.03, 0.88)
@export var update_interval: float = 0.2

var _tiles: Dictionary = {} # Vector2i -> MeshInstance3D
var _update_timer: float = 0.0

func _ready() -> void:
	_build_grid()
	_refresh_fog()

func _build_grid() -> void:
	var cell_size: float = TacticalIntelHub.CELL_SIZE
	var start_sector := TacticalIntelHub.sector_of(Vector3(
		field_center.x - field_size.x * 0.5, 0.0, field_center.y - field_size.y * 0.5
	))
	var end_sector := TacticalIntelHub.sector_of(Vector3(
		field_center.x + field_size.x * 0.5, 0.0, field_center.y + field_size.y * 0.5
	))
	for x in range(start_sector.x, end_sector.x + 1):
		for z in range(start_sector.y, end_sector.y + 1):
			_tiles[Vector2i(x, z)] = _create_tile(Vector2i(x, z), cell_size)

func _create_tile(sector: Vector2i, cell_size: float) -> MeshInstance3D:
	var mesh := PlaneMesh.new()
	mesh.size = Vector2(cell_size, cell_size)
	var mesh_instance := MeshInstance3D.new()
	mesh_instance.mesh = mesh
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mesh_instance.material_override = material
	mesh_instance.position = Vector3((sector.x + 0.5) * cell_size, fog_height, (sector.y + 0.5) * cell_size)
	add_child(mesh_instance)
	return mesh_instance

func _process(delta: float) -> void:
	_update_timer -= delta
	if _update_timer <= 0.0:
		_update_timer = update_interval
		_refresh_fog()
		_update_entity_visibility()

func _refresh_fog() -> void:
	for sector in _tiles.keys():
		var material: StandardMaterial3D = _tiles[sector].material_override
		material.albedo_color = _tile_color(sector)

## UNKNOWN = voll abgedunkelt. LIVE/GHOST ohne Gefahr = aufgedeckt (kaum/
## keine Verdunkelung). LIVE/GHOST mit Gefahr = zusaetzlich rot/gelb
## eingefaerbt, Deckkraft nach DangerLevel - kombiniert FoW-Aufdeckung und
## die bisherige Gefahren-Anzeige von IntelDebugOverlay in einem Layer.
func _tile_color(sector: Vector2i) -> Color:
	var status: GameEnums.IntelStatus = TacticalIntelHub.get_intel_status(sector)
	if status == GameEnums.IntelStatus.UNKNOWN:
		return fog_color
	var danger: float = TacticalIntelHub.get_normalized_danger(sector)
	if status == GameEnums.IntelStatus.LIVE:
		if danger <= 0.0:
			return Color(0.0, 0.0, 0.0, 0.0)
		return Color(1.0, 0.15, 0.1, clampf(0.15 + danger * 0.5, 0.15, 0.75))
	# GHOST: veraltete Information - leicht abgedunkelt statt voll aufgedeckt.
	if danger <= 0.0:
		return Color(0.02, 0.02, 0.03, 0.2)
	return Color(1.0, 0.7, 0.1, clampf(0.1 + danger * 0.35, 0.1, 0.55))

## EntityProxy-Nodes (dynamisch gespawnte Entities wie Loot) werden lokal
## ausgeblendet, sobald ihr Sektor UNKNOWN ist - unabhaengig davon, ob
## EntitySync sie ueberhaupt (Interest-Radius) uebertragen hat. Reine
## Sichtbarkeits-Maskierung, keine Zustandsaenderung.
func _update_entity_visibility() -> void:
	for id in GameState.get_all_entity_ids():
		var entity: Variant = GameState.get_entity(id)
		if entity == null or not (entity is EntityProxy):
			continue
		var sector := TacticalIntelHub.sector_of(entity.global_position)
		entity.visible = TacticalIntelHub.get_intel_status(sector) != GameEnums.IntelStatus.UNKNOWN
