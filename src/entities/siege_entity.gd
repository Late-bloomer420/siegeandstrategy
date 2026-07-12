class_name SiegeEntity
extends Node3D

## Gemeinsames Regelwerk fuer NPCs und Spieler-Einheiten - keine Sonderregeln fuer die KI.

@export var faction: GameEnums.Faction = GameEnums.Faction.NEUTRAL
@export var stats: CombatStats = CombatStats.new()
@export var inventory: Inventory = Inventory.new()

var entity_id: int = -1

func _ready() -> void:
	entity_id = GameState.register_entity(self)

func _exit_tree() -> void:
	if entity_id != -1:
		GameState.unregister_entity(entity_id)
