# Game Design Vision: Siege & Strategy Online

## 1. Kern-Philosophie & Asymmetrie

Beide Seiten (Angreifer und Verteidiger) spielen mit denselben physikalischen und taktischen Regeln, verfolgen aber asymmetrische Ziele.

**Ressourcen-Limitierung:** Nichts ist endlos. Mauern kosten Steine, Katapulte brauchen Munition, NPCs benötigen Wasser, Nahrung und Rüstungen. Jede Aktion ist eine Investition.

**Taktik vor Masse:** Die KI verheizt keine Truppen sinnlos. Wenn ein Frontalangriff an einer starken Mauer keinen Sinn ergibt, sucht die KI Schwachstellen, nutzt Deckung oder wartet ab.

## 2. Siegbedingungen (Win Conditions)

Das Spiel endet, wenn eine Seite eines dieser Ziele erreicht:

- **Karten-Dominanz:** Kontrolle über die entscheidenden Outposts und Ressourcen-Knoten.
- **Szenario-Ziele:** Erfüllung spezifischer Aufgaben (z.B. Burgtor durchbrochen, Belagerungswaffen zerstört).
- **Hauptmann-Eliminierung (Captain Kill):** Das Ausschalten des gegnerischen "Hauptmanns". Der Hauptmann ist ein Elite-NPC, dessen primäre Aufgabe es ist, seine Position (z.B. den Bergfried oder das Feldlager) im direkten Kampf zu verteidigen.

## 3. Die Zwei Spielphasen

Der SiegeDirector (Server) steuert den Rhythmus:

### Phase 1: Vorbereitung / Friedenszeit

Fokus auf Logistik: Ressourcen sammeln (Holz, Stein, Wasser), Produktion (Waffen, Rüstung), Zuweisung von Zünften (Training am Übungspfahl) und Sichern von Outposts.

### Phase 2: Invasion / Kampf

Sobald die Invasion startet, wird der Fog of War (Sichtlinien) zur wichtigsten Mechanik. Die Positionierung der Truppen und das Ausnutzen der gegnerischen Schwächen entscheiden über Sieg oder Niederlage.

## 4. Taktische KI & Kampf-Logik (Combat & Stealth)

Die NPC-KI (gesteuert über NPC.gd und TacticalIntelHub) agiert hochgradig taktisch:

- **Schere-Stein-Papier-Prinzip:** Feinde greifen gezielt Schwächen an. Beispiel: Späher (Scouts) werden mit Armbrüsten ausgerüstet, da diese extrem effektiv gegen schwere Rüstung, Kavallerie und Kriegshunde sind.
- **Stealth & Cover (Schleichen & Warten):** Einheiten können den Sichtlinien (VisionSensor) ausweichen. Ein Soldat kann sich im Schatten/in Deckung aufhalten, das Patrouillen-Muster eines gegnerischen Wachmanns analysieren und im toten Winkel ungesehen an ihm vorbeiziehen.
- **Opportunismus:** Große Verluste werden vermieden. Übermacht wird nur eingesetzt, um bestehende Nachteile auszugleichen, wenn keine andere optimale Option (wie Flankieren oder Schwachstellen) verfügbar ist.
