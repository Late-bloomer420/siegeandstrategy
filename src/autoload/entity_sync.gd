extends Node

## Server->Client-Zustandsreplikation. Sendet keine vollen Snapshots im Takt,
## sondern nur Felder, die sich seit der letzten Meldung AN DIESEN PEER
## veraendert haben (Delta-State-Sync, pro Peer getrennt verfolgt). Neu
## verbundene Peers bekommen einmalig einen vollen Snapshot (Spawn-Sync)
## ueber NetworkManager._on_peer_connected.
##
## Interessensbereich (einfache Bandbreiten-Bremse statt echter Kompression):
## ein Peer bekommt nur Updates fuer Entities innerhalb INTEREST_RADIUS um
## irgendeine seiner eigenen (Fraktions-)Einheiten. Entities ausserhalb
## frieren fuer diesen Peer visuell ein, bis er wieder in Reichweite kommt -
## dann erzwingt der leere Peer-Cache automatisch einen vollen Re-Sync statt
## eines Diffs gegen laengst veraltete Daten.
##
## Bekannte Grenze: network_id == entity_id fuer vorab platzierte Entities
## (identische Szene, identische Node-Reihenfolge auf Server/Client). Dynamisch
## gespawnte Entities laufen ueber NetworkSpawner, der die network_id explizit
## vergibt.

const SYNC_INTERVAL: float = 0.1
const POSITION_EPSILON: float = 0.05
const INTEREST_RADIUS: float = 40.0

var _last_sent_per_peer: Dictionary = {} # peer_id -> Dictionary(network_id -> snapshot)
var _sync_timer: float = 0.0

func _ready() -> void:
	NetworkManager.player_disconnected.connect(_on_player_disconnected)
	TerrainManager.terrain_cell_changed.connect(_on_terrain_cell_changed)

func _process(delta: float) -> void:
	if not NetworkManager.is_server():
		return
	_sync_timer -= delta
	if _sync_timer > 0.0:
		return
	_sync_timer = SYNC_INTERVAL
	_broadcast_deltas()

func _broadcast_deltas() -> void:
	var peers := multiplayer.get_peers()
	if peers.is_empty():
		return
	for id in GameState.get_all_entity_ids():
		var entity := GameState.get_entity(id)
		if entity == null:
			continue
		var snapshot := _build_snapshot(entity)
		for peer_id in peers:
			if not _is_of_interest_to(peer_id, entity):
				continue
			var peer_cache: Dictionary = _last_sent_per_peer.get(peer_id, {})
			var delta_fields := _diff(peer_cache.get(id, {}), snapshot)
			if delta_fields.is_empty():
				continue
			peer_cache[id] = snapshot
			_last_sent_per_peer[peer_id] = peer_cache
			_receive_entity_update.rpc_id(peer_id, id, delta_fields)

## Ein Peer "interessiert" sich fuer eine Entity, wenn sie nahe an
## irgendeiner Einheit seiner eigenen Fraktion liegt.
func _is_of_interest_to(peer_id: int, entity: SiegeEntity) -> bool:
	var faction := PlayerManager.get_faction_for_peer(peer_id)
	if faction == GameEnums.Faction.NEUTRAL:
		return false
	if entity.faction == faction:
		return true
	for id in GameState.get_all_entity_ids():
		var own := GameState.get_entity(id)
		if own and own.faction == faction and own.global_position.distance_to(entity.global_position) <= INTEREST_RADIUS:
			return true
	return false

func send_full_snapshot_to(peer_id: int) -> void:
	var peer_cache: Dictionary = _last_sent_per_peer.get(peer_id, {})
	for id in GameState.get_all_entity_ids():
		var entity := GameState.get_entity(id)
		if entity == null or not _is_of_interest_to(peer_id, entity):
			continue
		var snapshot := _build_snapshot(entity)
		peer_cache[id] = snapshot
		_receive_entity_update.rpc_id(peer_id, id, snapshot)
	_last_sent_per_peer[peer_id] = peer_cache

func _on_player_disconnected(peer_id: int) -> void:
	_last_sent_per_peer.erase(peer_id)

func _on_terrain_cell_changed(cell: Vector2i, height: int, terrain_type: GameEnums.TerrainCellType) -> void:
	if not NetworkManager.is_server():
		return
	for peer_id in multiplayer.get_peers():
		_receive_terrain_cell_update.rpc_id(peer_id, cell, height, terrain_type)

func _build_snapshot(entity: SiegeEntity) -> Dictionary:
	var snapshot := {
		"position": entity.global_position,
		"current_health": entity.stats.current_health,
	}
	if entity is Structure:
		snapshot["current_integrity"] = entity.current_integrity
		snapshot["structure_state"] = entity.structure_state
	if entity is ProductionFacility:
		snapshot["current_progress"] = entity.current_progress
		snapshot["produces_item_type"] = entity.produces_item_type
	if entity is SiegeEngine:
		snapshot["engine_type"] = entity.engine_type
		snapshot["current_crew"] = entity.current_crew
		snapshot["max_crew"] = entity.max_crew
		snapshot["inventory"] = entity.inventory.to_snapshot()
	if entity is StockpileEntity:
		snapshot["inventory"] = entity.inventory.to_snapshot()
	return snapshot

func _diff(previous: Dictionary, current: Dictionary) -> Dictionary:
	var out := {}
	for key in current.keys():
		var new_value = current[key]
		if not previous.has(key):
			out[key] = new_value
			continue
		var old_value = previous[key]
		if key == "position":
			if (old_value as Vector3).distance_to(new_value) > POSITION_EPSILON:
				out[key] = new_value
		elif old_value != new_value:
			out[key] = new_value
	return out

@rpc("authority", "call_remote", "unreliable_ordered")
func _receive_entity_update(network_id: int, fields: Dictionary) -> void:
	if NetworkManager.is_server():
		return
	var entity := GameState.get_entity(network_id)
	if entity:
		entity.apply_network_snapshot(fields)

@rpc("authority", "call_remote", "unreliable_ordered")
func _receive_terrain_cell_update(cell: Vector2i, height: int, terrain_type: GameEnums.TerrainCellType) -> void:
	if NetworkManager.is_server():
		return
	TerrainManager.apply_remote_cell(cell, height, terrain_type)
