class_name SiegeEntity
extends Node3D

## Gemeinsames Regelwerk fuer NPCs und Spieler-Einheiten - keine Sonderregeln fuer die KI.
##
## entity_id dient zugleich als network_id. Fuer vorab in main.tscn platzierte
## Entities ergibt sich das automatisch (Server und Client instanzieren
## dieselbe Szene in derselber Reihenfolge). Fuer zur Laufzeit gespawnte
## Entities (Loot, kuenftig Projektile) vergibt NetworkSpawner die ID
## explizit VOR add_child() ueber _network_assigned_id - siehe unten.

@export var faction: GameEnums.Faction = GameEnums.Faction.NEUTRAL
@export var stats: CombatStats = CombatStats.new()
@export var inventory: Inventory = Inventory.new()

var entity_id: int = -1

## Von NetworkSpawner vor add_child() gesetzt, wenn diese Entity eine
## server-vergebene network_id bekommen soll statt selbst eine zu ziehen.
var _network_assigned_id: int = -1

const NETWORK_LERP_SPEED: float = 10.0
var _network_target_position: Vector3 = Vector3.ZERO
var _has_network_target: bool = false

func _ready() -> void:
	if _network_assigned_id != -1:
		entity_id = _network_assigned_id
		GameState.register_entity_with_id(self, entity_id)
	else:
		entity_id = GameState.register_entity(self)

func _exit_tree() -> void:
	if entity_id != -1:
		GameState.unregister_entity(entity_id)

## Vom Server per RPC empfangener Zustand. Basisklasse versteht Position +
## Health; Subklassen (z.B. Structure) erweitern um ihre eigenen Felder.
func apply_network_snapshot(fields: Dictionary) -> void:
	if fields.has("position"):
		apply_network_position(fields["position"])
	if fields.has("current_health"):
		stats.current_health = fields["current_health"]

func apply_network_position(target: Vector3) -> void:
	_network_target_position = target
	_has_network_target = true

## Von Client-Subklassen in ihrem _process aufzurufen, statt selbst zu simulieren.
func _interpolate_network_position(delta: float) -> void:
	if _has_network_target:
		global_position = global_position.lerp(_network_target_position, clampf(NETWORK_LERP_SPEED * delta, 0.0, 1.0))
