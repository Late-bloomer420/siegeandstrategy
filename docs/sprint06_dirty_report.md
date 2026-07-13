# Sprint 06 Dirty-Worktree-Bericht

Stand: 2026-07-13

## Godot PATH

Godot wurde gefunden unter:

```text
F:\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe
```

Erledigt:

- `F:\Steam\steamapps\common\Godot Engine` wurde in den User-`PATH` eingetragen.
- Für die aktuelle Shell-Session wurde derselbe Ordner ebenfalls an `PATH` angehängt.
- Zusätzlich wurde ein Wrapper angelegt:

```text
F:\Steam\steamapps\common\Godot Engine\godot.cmd
```

Der Wrapper ruft intern `godot.windows.opt.tools.64.exe` auf, damit künftig der kurze Befehl funktioniert:

```powershell
godot --version
```

Verifiziert:

```text
where godot
F:\Steam\steamapps\common\Godot Engine\godot.cmd

godot --version
4.7.stable.steam.5b4e0cb0f
```

## Godot Projektcheck

Headless-Start wurde ausgeführt:

```powershell
& "F:\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe" --headless --path . --quit
```

Ergebnis:

- Exit-Code `0`
- Godot-Version: `4.7.stable.steam.5b4e0cb0f`
- Projekt startet bis zur Dev-Sandbox.
- Kein GDScript-Parse- oder Szenenladefehler im Headless-Start.

Auszug:

```text
Server gestartet auf Port 7777
=== Siege & Strategy Online - Dev Sandbox (Server) ===
Registrierte Entities: 9
GameUI.setup() erhalten, Weltkamera: Camera3D
```

## Dirty Worktree Übersicht

`git status --short` meldet aktuell:

- 18 geänderte, getrackte Dateien
- 8 ungetrackte Dateien

Die zusätzliche ungetrackte Datei gegenüber dem ersten Bericht ist:

- `src/systems/terrain_visualizer.gd.uid`

`git diff --stat` meldet für getrackte Dateien:

- 18 Dateien geändert
- 1186 Einfügungen
- 59 Löschungen

Zusätzlich meldet Git für viele Dateien:

- `LF will be replaced by CRLF the next time Git touches it`

Das ist eine Zeilenenden-Warnung und kein inhaltlicher Diff, kann aber beim nächsten Git-Schreibvorgang zusätzlichen Rauschen erzeugen.

## Sprint-06-Frontend-Änderungen

Diese Änderungen gehören zu meiner Frontend-Arbeit:

- `scenes/main.tscn`
  - `TerrainGrid` als `GridMap` ergänzt.
  - `terrain_visualizer.gd` als Script angebunden.

- `scenes/ui/game_ui.tscn`
  - Ressourcen-HUD oben ergänzt.

- `src/ui/game_ui.gd`
  - God-View-Klicks auf eigene `Structure`, `ProductionFacility`, `Outpost`, `SiegeEngine` erweitert.
  - Detail-Pergament zeigt Name, HP, Integrität, Zustand, Crew, Munition und Produktionsfortschritt.
  - Ressourcen-HUD für Rohstoffe, Verpflegung und Rüstkammer ergänzt.

- `src/systems/terrain_visualizer.gd`
  - Neu: reaktive `GridMap`-Visualisierung für Terrain-Zellen.
  - Runtime-`MeshLibrary` mit Wiese, Graben und Wall/Hügel.

- `src/autoload/command_bridge.gd`
  - Detailantworten um Name, Produktionsdaten und Belagerungsgerät-Daten ergänzt.

- `src/autoload/entity_sync.gd`
  - Inventar-Snapshot-Sync für `StockpileEntity` und `SiegeEngine`.
  - Terrain-Zellupdates werden an Clients weitergereicht.

- `src/data/inventory.gd`
  - `replace_from_snapshot()` ergänzt, damit clientseitige Inventare aus Sync-Daten aktualisiert werden können.

- `src/entities/siege_entity.gd`
  - Basisklasse übernimmt synchronisierte Inventar-Snapshots.

Kurzstat für diesen Bereich:

- 7 getrackte Dateien geändert
- 202 Einfügungen
- 15 Löschungen
- plus neue ungetrackte Dateien:
  - `src/systems/terrain_visualizer.gd`
  - `src/systems/terrain_visualizer.gd.uid`

## Bereits vorhandene oder backendlastige Dirty-Stellen

Diese Dateien wirken wie vorherige Backend-/Simulationsarbeit und liegen außerhalb des reinen Frontend-Catch-ups:

- `project.godot`
  - Neue Autoloads:
    - `TerrainManager`
    - `SiegeDirector`

- `src/autoload/terrain_manager.gd` und `.uid`
  - Ungetrackt.
  - Logisches Terrain-Raster mit `terrain_cell_changed`, `dig()`, `build_mound()`, `apply_remote_cell()`.

- `src/autoload/siege_director.gd` und `.uid`
  - Ungetrackt.
  - Serverautoritativer Phasenmanager für Vorbereitung, Angriff und Rückzug.
  - Spawnt Angriffswellen via `NetworkSpawner`.

- `src/entities/production_facility.gd` und `.uid`
  - Ungetrackt.
  - Werkstatt/Küche mit Rezepten, Zutatenreservierung und Crafting-Fortschritt.

- `src/data/game_enums.gd`
  - Stark erweitert:
    - neue Items wie Wasser, Rohkost, Eisenerz, Weizen, Mehl, Brot, Speer, Rüstungen, Erde.
    - neue Rollen wie Captain, Logistics, Craftsman, Cook, Spearman, Sapper.
    - neue AI-States für Logistik, Crafting, Siege-Crew und Terrainarbeiten.
    - `PRODUCTION_RECIPES`.

- `src/entities/npc.gd`
  - Größter Diff.
  - Neue Rollenlogik für Logistik, Produktion, Sapper, Spearman und Rammbock-Besatzung.
  - Terrain-Arbeiten über `TerrainManager`.
  - Produktionsketten zwischen Stockpile und `ProductionFacility`.
  - Vorsicht-/Cover-Verhalten erweitert.

- `src/entities/siege_engine.gd`
  - Stark erweitert.
  - Belagerungsgerät-Typen: Katapult, Trebuchet, Rammbock.
  - Munition, Crew, Projektil-Impact, AoE-Schaden, Rammbock-Angriff.

- `src/entities/stockpile_entity.gd`
  - Startbestände für neue Wirtschaftsgüter ergänzt.

- `src/entities/structure.gd`
  - `is_operational`, Sicht-Scan und Integritätszustand erweitert.

- `src/autoload/network_spawner.gd`
  - NPC-Spawning und Spawn-Properties ergänzt.

- `src/autoload/tactical_intel_hub.gd`
  - Sichtbarkeitsmeldung, Intel-Clearing und Decay-Regeln erweitert.

- `src/data/combat_stats.gd`
  - Waffen-/Rüstungstypen, Armorpenetration und Speerbonus ergänzt.

- `src/entities/loot_container.gd`
  - `is_empty()` prüft jetzt alle Inventar-Slots statt nur Stein.

- `src/systems/vision_sensor.gd`
  - Meldet Sichtbereich an den TacticalIntelHub.

## Aktuelle Risiken / offene Punkte

- Godot ist jetzt über `godot.cmd` erreichbar und der Headless-Start ist grün.
- Der Worktree bleibt bewusst dirty; nichts wurde gestaged oder zurückgesetzt.
- Die Frontend-Arbeit hängt an Backend-Datenmodellen, die ebenfalls uncommitted sind.
- Vor einem Commit sollte entschieden werden, ob Backend- und Frontend-Diffs zusammen oder getrennt versioniert werden.
- Die CRLF-Warnungen sollten vor größeren Git-Operationen bewusst behandelt werden, damit Zeilenenden-Konvertierungen nicht echte Änderungen überdecken.
