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

## Eigener Physik-Layer fuer WorldPicker-Raycasts, getrennt von Layer 1
## (Mauer-Kollision fuer VisionSensor-Sichtlinien) - ein Klick auf eine
## Einheit darf nicht mit der Sichtlinienpruefung kollidieren.
const PICKABLE_LAYER: int = 2
const PICK_CAPSULE_RADIUS: float = 0.6
const PICK_CAPSULE_HEIGHT: float = 2.0

func _ready() -> void:
	if _network_assigned_id != -1:
		entity_id = _network_assigned_id
		GameState.register_entity_with_id(self, entity_id)
	else:
		entity_id = GameState.register_entity(self)
	_setup_pick_area()

## Jede SiegeEntity ist per WorldPicker anklickbar - eine generische Kapsel
## reicht fuer diesen Zweck, exakte Kollisionsgeometrie ist hier nicht noetig.
func _setup_pick_area() -> void:
	var pick_area := Area3D.new()
	pick_area.name = "PickArea"
	pick_area.collision_layer = PICKABLE_LAYER
	pick_area.collision_mask = 0
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = PICK_CAPSULE_RADIUS
	capsule.height = PICK_CAPSULE_HEIGHT
	shape.shape = capsule
	shape.position = Vector3(0, PICK_CAPSULE_HEIGHT * 0.5, 0)
	pick_area.add_child(shape)
	add_child(pick_area)

func _exit_tree() -> void:
	if entity_id != -1:
		# Server informiert Clients IMMER ueber das Verschwinden einer Entity -
		# egal ob vorab platziert oder dynamisch gespawnt. Ohne das blieben
		# clientseitige Kopien toter, vorab platzierter Einheiten (z.B. ein im
		# Kampf gefallener NPC) als eingefrorene "Zombies" liegen, da fuer sie
		# sonst kein Despawn-Signal existiert.
		if NetworkManager.is_server():
			NetworkSpawner.broadcast_despawn(entity_id)
		GameState.unregister_entity(entity_id)

## Vom Server per RPC empfangener Zustand. Basisklasse versteht Position +
## Health; Subklassen (z.B. Structure) erweitern um ihre eigenen Felder.
func apply_network_snapshot(fields: Dictionary) -> void:
	if fields.has("position"):
		apply_network_position(fields["position"])
	if fields.has("current_health"):
		stats.current_health = fields["current_health"]
	if fields.has("inventory"):
		inventory.replace_from_snapshot(fields["inventory"])

func apply_network_position(target: Vector3) -> void:
	_network_target_position = target
	_has_network_target = true

## Von Client-Subklassen in ihrem _process aufzurufen, statt selbst zu simulieren.
func _interpolate_network_position(delta: float) -> void:
	if _has_network_target:
		global_position = global_position.lerp(_network_target_position, clampf(NETWORK_LERP_SPEED * delta, 0.0, 1.0))
