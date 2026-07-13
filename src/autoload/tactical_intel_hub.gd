extends Node

## Aggregiert Sichtkontakte zu einem taktischen Lagebild pro Sektor.
## Keine Allwissenheit: die God-View zeigt nur, was aktiv gemeldet wurde,
## und diese Information veraltet mit der Zeit (Live -> Ghost -> vergessen).
##
## _elapsed_time (nicht Time.get_ticks_msec) treibt das Altern an, damit das
## Verhalten mit --fixed-fps deterministisch simulierbar und testbar bleibt.
##
## Netzwerk-Trennung: _sectors ist die serverseitige Wahrheit (gefuellt durch
## echte Sichtkontakte via report_sighting/report_structure_under_attack -
## beide werden ausschliesslich aus server-only-Code aufgerufen). Ein Client
## fuellt _sectors NIE selbst; er bekommt stattdessen periodisch einen
## fertig berechneten Snapshot in _client_intel per RPC und liest nur daraus.
## Dadurch kann ein Client strukturell nie mehr wissen als das, was ihm der
## Server aktiv mitteilt - keine Client-seitige Rekonstruktion aus rohen
## Zeitstempeln (die ohnehin nicht zwischen Prozessen vergleichbar waeren).

const CELL_SIZE: float = 5.0
const LIVE_TIMEOUT: float = 2.0
const GHOST_TIMEOUT: float = 120.0

## Referenzwert fuer "voll ausgelastete" Gefahr (z.B. 2 Belagerungswaffen +
## 2 Infanteristen). Dient nur zur Normalisierung fuer RiskTolerance-Vergleiche.
const MAX_DANGER: float = 8.0

const DANGER_WEIGHTS := {
	GameEnums.UnitClass.INFANTRY: 1.0,
	GameEnums.UnitClass.RANGED: 2.0,
	GameEnums.UnitClass.SIEGE_WEAPON: 4.0,
}

const CRITICAL_STRUCTURE_DANGER: float = 6.0
const CRITICAL_STRUCTURE_DANGER_TIMEOUT: float = 6.0

const INTEL_SYNC_INTERVAL: float = 0.5

var _sectors: Dictionary = {} # Vector2i -> SectorIntel (nur Server)
var _elapsed_time: float = 0.0
var _intel_sync_timer: float = 0.0

# Vector2i -> {"danger": float (normalisiert), "status": GameEnums.IntelStatus}
var _client_intel: Dictionary = {}

func _process(delta: float) -> void:
	if not NetworkManager.is_server():
		return
	_elapsed_time += delta
	_decay_sectors()
	_update_alarm_state()
	_intel_sync_timer -= delta
	if _intel_sync_timer <= 0.0:
		_intel_sync_timer = INTEL_SYNC_INTERVAL
		_broadcast_intel()

func _update_alarm_state() -> void:
	if has_any_live_contact():
		GameState.raise_alarm()
	else:
		GameState.clear_alarm()

func has_any_live_contact() -> bool:
	for sector in _sectors.keys():
		var intel: SectorIntel = _sectors[sector]
		if not intel.known_threats.is_empty() and get_intel_status(sector) == GameEnums.IntelStatus.LIVE:
			return true
	return false

func sector_of(world_position: Vector3) -> Vector2i:
	return Vector2i(floori(world_position.x / CELL_SIZE), floori(world_position.z / CELL_SIZE))

func report_sighting(entity: Variant, observer_faction: GameEnums.Faction) -> void:
	if not GameEnums.is_hostile(entity.faction, observer_faction):
		return
	var sector := sector_of(entity.global_position)
	_report_threat(sector, entity.entity_id, entity.unit_class, entity.faction, entity.global_position)

func report_enemy_spotted(entity: Variant, observer_faction: GameEnums.Faction) -> void:
	report_sighting(entity, observer_faction)

func reportEnemySpotted(entity: Variant, observer_faction: GameEnums.Faction) -> void:
	report_enemy_spotted(entity, observer_faction)

func report_visibility(world_position: Vector3, radius: float, observer_faction: GameEnums.Faction) -> void:
	if observer_faction != GameEnums.Faction.DEFENDER:
		return
	var center := sector_of(world_position)
	var sector_radius := ceili(radius / CELL_SIZE)
	for dx in range(-sector_radius, sector_radius + 1):
		for dz in range(-sector_radius, sector_radius + 1):
			var offset := Vector2(float(dx), float(dz)) * CELL_SIZE
			if offset.length() > radius + CELL_SIZE * 0.5:
				continue
			var sector := Vector2i(center.x + dx, center.y + dz)
			var intel: SectorIntel = _sectors.get(sector)
			if intel == null:
				intel = SectorIntel.new()
				_sectors[sector] = intel
			intel.last_contact_time = _elapsed_time
			intel.recompute_danger(DANGER_WEIGHTS, _elapsed_time)

func report_structure_under_attack(structure: Structure, attacker: SiegeEntity, observer_faction: GameEnums.Faction) -> void:
	if not GameEnums.is_hostile(attacker.faction, observer_faction):
		return
	var sector := sector_of(structure.global_position)
	_report_threat(sector, attacker.entity_id, attacker.unit_class, attacker.faction, attacker.global_position)
	if structure.integrity_ratio() < 0.25:
		var intel: SectorIntel = _sectors.get(sector)
		if intel:
			intel.raise_danger_override(CRITICAL_STRUCTURE_DANGER, _elapsed_time + CRITICAL_STRUCTURE_DANGER_TIMEOUT)
			intel.recompute_danger(DANGER_WEIGHTS, _elapsed_time)

func _report_threat(sector: Vector2i, entity_id: int, unit_class: GameEnums.UnitClass, faction: GameEnums.Faction, position: Vector3) -> void:
	var intel: SectorIntel = _sectors.get(sector)
	if intel == null:
		intel = SectorIntel.new()
		_sectors[sector] = intel

	intel.known_threats[entity_id] = {
		"unit_class": unit_class,
		"faction": faction,
		"position": position,
		"last_seen": _elapsed_time,
	}
	intel.last_contact_time = _elapsed_time
	intel.recompute_danger(DANGER_WEIGHTS, _elapsed_time)

## --- Abfrage-API: liest server-seitige Wahrheit ODER Client-Snapshot -----

func get_intel_status(sector: Vector2i) -> GameEnums.IntelStatus:
	if not NetworkManager.is_server():
		var entry: Dictionary = _client_intel.get(sector, {})
		return entry.get("status", GameEnums.IntelStatus.UNKNOWN)
	var intel: SectorIntel = _sectors.get(sector)
	if intel == null:
		return GameEnums.IntelStatus.UNKNOWN
	if _elapsed_time - intel.last_contact_time <= LIVE_TIMEOUT:
		return GameEnums.IntelStatus.LIVE
	return GameEnums.IntelStatus.GHOST

func get_danger_level(sector: Vector2i) -> float:
	var intel: SectorIntel = _sectors.get(sector)
	return intel.danger_level if intel else 0.0

func get_normalized_danger(sector: Vector2i) -> float:
	if not NetworkManager.is_server():
		var entry: Dictionary = _client_intel.get(sector, {})
		return entry.get("danger", 0.0)
	return clampf(get_danger_level(sector) / MAX_DANGER, 0.0, 1.0)

## Groesster Danger-Wert im 3x3-Sektorblock um eine Weltposition. Vermeidet,
## dass ein Agent direkt an einer Zellgrenze eine Gefahr "uebersieht", nur
## weil er einen halben Meter auf der falschen Seite der Sektorgrenze steht.
func get_normalized_danger_near(world_position: Vector3) -> float:
	var center := sector_of(world_position)
	var max_danger := 0.0
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			var neighbor := Vector2i(center.x + dx, center.y + dz)
			max_danger = maxf(max_danger, get_normalized_danger(neighbor))
	return max_danger

func get_sector_composition(sector: Vector2i) -> Dictionary:
	var intel: SectorIntel = _sectors.get(sector)
	return intel.get_composition() if intel else {}

func get_active_sectors() -> Array:
	if not NetworkManager.is_server():
		return _client_intel.keys()
	return _sectors.keys()

func clear_all_intel() -> void:
	if not NetworkManager.is_server():
		return
	if _sectors.is_empty():
		GameState.clear_alarm()
		return
	_sectors.clear()
	GameState.clear_alarm()
	_broadcast_intel()

func _decay_sectors() -> void:
	for sector in _sectors.keys():
		var intel: SectorIntel = _sectors[sector]
		var stale_ids: Array = []
		for entity_id in intel.known_threats.keys():
			var threat: Dictionary = intel.known_threats[entity_id]
			if GameState.get_entity(entity_id) == null or _elapsed_time - threat.last_seen > GHOST_TIMEOUT:
				stale_ids.append(entity_id)
		for entity_id in stale_ids:
			intel.known_threats.erase(entity_id)
		if intel.known_threats.is_empty() and _elapsed_time - intel.last_contact_time > GHOST_TIMEOUT:
			_sectors.erase(sector)
		else:
			intel.recompute_danger(DANGER_WEIGHTS, _elapsed_time)

## --- Netzwerk-Replikation: Server rechnet, Client spiegelt nur -----------

func _broadcast_intel() -> void:
	_receive_intel_snapshot.rpc(_build_client_payload())

func send_full_intel_to(peer_id: int) -> void:
	_receive_intel_snapshot.rpc_id(peer_id, _build_client_payload())

func _build_client_payload() -> Dictionary:
	var payload := {}
	for sector in _sectors.keys():
		payload[sector] = {
			"danger": get_normalized_danger(sector),
			"status": get_intel_status(sector),
		}
	return payload

@rpc("authority", "call_remote", "unreliable_ordered")
func _receive_intel_snapshot(payload: Dictionary) -> void:
	if NetworkManager.is_server():
		return
	# Voller Ersatz, kein Merge: der Client rechnet nichts selbst weiter,
	# er zeigt exakt das letzte Lagebild, das der Server geschickt hat.
	_client_intel = payload
