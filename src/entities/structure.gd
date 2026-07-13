class_name Structure
extends SiegeEntity

## Mauern & Bauwerke verlieren bei jedem zerstoererischen Ereignis dauerhaft
## an maximaler Integritaet (permanent_wear) - Reparatur stellt nie den
## urspruenglichen Zustand wieder her.

@export var max_integrity: float = 500.0
@export var current_integrity: float = 500.0
@export var permanent_wear: float = 0.0
@export var breach_grace_seconds: float = 15.0
@export var is_operational: bool = true
@export var vision_range: float = 20.0
@export var scan_interval: float = 1.0

var structure_state: GameEnums.StructureState = GameEnums.StructureState.INTACT
var breach_countdown: float = 0.0
var _scan_timer: float = 0.0

@onready var _static_body: StaticBody3D = get_node_or_null("StaticBody3D")

func _ready() -> void:
	super._ready()
	is_operational = current_integrity > 0.0
	_update_state_after_integrity_change()

func _process(delta: float) -> void:
	if not NetworkManager.is_server():
		# Der Client wartet nicht selbst die Breach-Gnadenfrist ab - er
		# uebernimmt structure_state 1:1 aus dem Server-Snapshot.
		return
	if structure_state == GameEnums.StructureState.COLLAPSED:
		breach_countdown -= delta
		if breach_countdown <= 0.0:
			structure_state = GameEnums.StructureState.BREACHED
			_update_collision_for_state()
	if is_operational and faction == GameEnums.Faction.DEFENDER:
		_scan_timer -= delta
		if _scan_timer <= 0.0:
			_scan_timer = scan_interval
			VisionSensor.scan_and_report(self, vision_range)

func damage_integrity(amount: float) -> void:
	current_integrity = max(0.0, current_integrity - amount)
	_update_state_after_integrity_change()

func repair(amount: float) -> void:
	var effective_max := max_integrity - permanent_wear
	var was_collapsed := structure_state == GameEnums.StructureState.COLLAPSED
	current_integrity = min(effective_max, current_integrity + amount)
	if was_collapsed and current_integrity > 0.0:
		breach_countdown = 0.0
	if current_integrity > 0.0:
		is_operational = true
	_update_state_after_integrity_change()

func register_destructive_event(wear_amount: float) -> void:
	permanent_wear = min(max_integrity, permanent_wear + wear_amount)
	current_integrity = min(current_integrity, max_integrity - permanent_wear)
	_update_state_after_integrity_change()

func is_intact() -> bool:
	return structure_state != GameEnums.StructureState.BREACHED

func integrity_ratio() -> float:
	var effective_max := maxf(1.0, max_integrity - permanent_wear)
	return clampf(current_integrity / effective_max, 0.0, 1.0)

func is_passable_for_attackers() -> bool:
	return structure_state == GameEnums.StructureState.BREACHED

func _update_state_after_integrity_change() -> void:
	if structure_state == GameEnums.StructureState.BREACHED:
		return
	if current_integrity <= 0.0:
		if structure_state != GameEnums.StructureState.COLLAPSED:
			breach_countdown = breach_grace_seconds
		structure_state = GameEnums.StructureState.COLLAPSED
		is_operational = false
	elif current_integrity < max_integrity - permanent_wear:
		structure_state = GameEnums.StructureState.DAMAGED
		is_operational = true
	else:
		structure_state = GameEnums.StructureState.INTACT
		is_operational = true
	_update_collision_for_state()

## Eine durchbrochene Mauer blockiert weder Angreifer-Wege noch Sichtlinien mehr.
func _update_collision_for_state() -> void:
	if _static_body == null:
		return
	_static_body.collision_layer = 0 if structure_state == GameEnums.StructureState.BREACHED else 1

func apply_network_snapshot(fields: Dictionary) -> void:
	super.apply_network_snapshot(fields)
	if fields.has("current_integrity"):
		current_integrity = fields["current_integrity"]
	if fields.has("structure_state"):
		structure_state = fields["structure_state"]
		_update_collision_for_state()
