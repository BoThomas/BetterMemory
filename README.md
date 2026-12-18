# BetterMemory

Eine native macOS-App für Filme aus lokalen Fotos, Videos und Musik. SwiftUI, Image I/O, Core Image und AVFoundation übernehmen die gesamte Verarbeitung auf dem Mac. Die App hat keine Serverkomponente, keine Telemetrie und benötigt keine zusätzlichen Programme.

## Vom Ordner zum Film

1. **Ordner wählen** öffnet auch Unterordner. BetterMemory sortiert die Pfade mit natürlicher Nummerierung und erstellt sofort Slides. Weitere Ordner oder einzelne Dateien lassen sich über **+** anhängen.
2. **Musik hinzufügen** lädt einen oder mehrere Titel. Im Bereich **Musik** lässt sich die Reihenfolge ändern. Nach dem letzten Titel beginnt die Liste von vorn. Die Musik blendet am Filmende aus. Die Tonspuren der Videos bleiben stumm.
3. Mit der Leertaste die Vorschau starten oder pausieren. **Film exportieren** (⌘E) schreibt eine MP4 mit H.264, 30 Bildern pro Sekunde und bei gewählter Musik einer AAC-Tonspur. Zur Wahl stehen Full HD (1920 × 1080) und 4K UHD (3840 × 2160).

## Feinschliff

- **Film** bestimmt die Mindest- und Höchstzahl der Medien pro Slide. Zwei gleiche Werte ergeben eine feste Belegung. Die letzte Slide kann weniger Medien enthalten. Eine Änderung gruppiert das Projekt neu. **Neu anordnen** probiert eine andere Variante mit derselben Medienreihenfolge.
- Die Automatik berücksichtigt die Bildformate benachbarter Dateien und bevorzugt einzelne Slides für Videos. Die Bilder werden mittig zugeschnitten. Bei sehr unterschiedlichen Seitenverhältnissen erhält das Motiv einen weichgezeichneten Hintergrund. Zoom, Abstände und Überblendungszeit sind einstellbar. Bei kurzen Clips wird die Überblendung automatisch verkürzt.
- Ein Klick auf ein Bild öffnet **Slide**. Dort lassen sich das Layout wechseln und einzelne Medien entfernen. Zum Tauschen auf das Doppelpfeil-Symbol und dann auf das Zielbild klicken. Dazwischen lässt sich auch eine andere Slide im Filmstreifen wählen. Ganze Slides lassen sich im Filmstreifen aufeinander ziehen oder mit **Slide tauschen** austauschen.
- Ein Klick auf ein Video zeigt den Startpunkt in Sekunden und **Eigene Länge**. Ohne eigene Länge gilt die globale Videodauer, höchstens bis zum Ende der Datei. Bei mehreren Videos bestimmt das längste die Slide-Dauer. Kürzere Clips halten ihr letztes Bild.
- ⌘Z und ⇧⌘Z machen Änderungen rückgängig oder wiederholen sie. Entfernen ändert nur den Film. Die Originaldateien bleiben erhalten.

## Projekte

⌘S sichert eine kompakte `.bettermemory`-Datei. Mit ⌘O oder per Doppelklick lässt sie sich wieder öffnen. Die Datei enthält Einstellungen, Schnittdaten und absolute lokale Dateipfade. Die referenzierten Originale müssen am selben Ort verfügbar bleiben. Bei Änderungen wird zusätzlich ein letzter Entwurf unter `~/Library/Application Support/BetterMemory/Entwurf.bettermemory` abgelegt. Er lässt sich über das Ablage-Menü laden. Für mehrere Projekte jeweils eigene Dateien sichern.

Die Vorschau arbeitet in reduzierter Auflösung. Der Export berechnet alle Bilder in der Zielauflösung und ersetzt eine vorhandene Zieldatei erst nach erfolgreichem Abschluss. Lesbare Formate hängen von den auf dem Mac verfügbaren Decodern ab, zum Beispiel JPEG, HEIC, PNG, MOV, MP4, M4A, WAV und MP3. Geschützte Streaming-Titel sind ungeeignet.

## Lokal bauen und testen

Apple Silicon ab macOS 14 mit aktuellen Xcode Command Line Tools.

```sh
./build-app.sh
open outputs/BetterMemory.app
```

Die lokal signierte App lässt sich in den Programme-Ordner verschieben. Das Skript erstellt außerdem `outputs/BetterMemory.zip`.

`./test.sh` benötigt zusätzlich FFmpeg für synthetische Testdateien und eine angemeldete grafische Sitzung. Die Tests verwenden 1.000 Dateieinträge mit wiederverwendeten Bildmustern, prüfen Layout, Bearbeitung, Projektdateien und Vorschau und rendern kurze Testfilme mit und ohne Musik. Alle Testausgaben liegen unter `.build/`.
