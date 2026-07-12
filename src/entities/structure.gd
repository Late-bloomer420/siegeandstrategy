class_name Structure
extends SiegeEntity

## Mauern & Bauwerke verlieren bei jedem zerstoererischen Ereignis dauerhaft
## an maximaler Integritaet (permanent_wear) - Reparatur stellt nie den
## urspruenglichen Zustand wieder her.

@export var max_integrity: float = 500.0
@export var current_integrity: float = 500.0
@export var permanent_wear: float = 0.0

func damage_integrity(amount: float) -> void:
	current_integrity = max(0.0, current_integrity - amount)

func repair(amount: float) -> void:
	var effective_max := max_integrity - permanent_wear
	current_integrity = min(effective_max, current_integrity + amount)

func register_destructive_event(wear_amount: float) -> void:
	permanent_wear += wear_amount

func is_intact() -> bool:
	return current_integrity > 0.0
