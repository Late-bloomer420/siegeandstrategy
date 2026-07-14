# Siege & Strategy Online

Godot-4-Prototyp fuer ein serverautoritaeres Belagerungs-Strategiespiel mit God-View.

## Aktueller Stand

- Multiplayer-Grundlage mit serverseitiger Wahrheit
- NPC-Rollen, Sichtsystem und taktische Intel-Daten
- Erweiterte Wirtschaftsketten und Stockpile-Logik
- Belagerungsmaschinen, Munition und Rammbock-Crew
- Dynamisches Terrain-Grid mit Graben und Wall
- God-View-UI mit Objekt-Picking, Detail-Pergament und Ressourcen-HUD

## Starten

Godot 4.7 verwenden:

```powershell
godot --path .
```

Headless-Test:

```powershell
godot --headless --path . --quit
```

## Struktur

- `src/` Spiel- und Netzwerklogik
- `scenes/` Godot-Szenen
- `tests/` lokale Test-/Probe-Szenen
- `docs/` Designnotizen und Arbeitsberichte
