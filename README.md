# BetterMemory

Eine native macOS-App für Filme aus lokalen Fotos, Videos und Musik. SwiftUI, Image I/O, Core Image und AVFoundation übernehmen die gesamte Verarbeitung auf dem Mac. Die App hat keine Serverkomponente, keine Telemetrie und benötigt keine zusätzlichen Programme.

## Vom Ordner zum Film

1. Ziehe Fotos, Videos oder ganze Ordner aus dem Finder auf den Startbildschirm. Alternativ nutze **Ordner wählen** oder **Dateien wählen**. Beim Ordnerimport werden auch Unterordner durchsucht. BetterMemory beginnt mit der ältesten Aufnahme und erstellt sofort Slides. Weitere Ordner oder einzelne Dateien lassen sich über **+** hinzufügen.
2. Ziehe einen oder mehrere Musiktitel aus dem Finder ins Fenster oder wähle **Musik hinzufügen**. Die Wiedergabeliste wiederholt sich bis zum Filmende.
3. Mit der Leertaste die Vorschau starten oder pausieren. Die Tasten ← und → wechseln zur vorherigen oder nächsten Slide. In Textfeldern bleibt die Cursorsteuerung erhalten. **Film exportieren** (⌘E) schreibt eine MP4 mit H.264, 30 Bildern pro Sekunde und bei vorhandenem Ton einer AAC-Tonspur. Zur Wahl stehen Full HD (1920 × 1080) und 4K UHD (3840 × 2160).

## Reihenfolge und Titelfolie

Unter **Film → Reihenfolge** kannst du nach Aufnahmezeit oder Dateiname in beide Richtungen sortieren, die Medien mischen oder manuell anordnen. Die App liest bei Fotos EXIF- und TIFF-Daten und bei Videos das Aufnahmedatum aus der Datei. Ohne diese Angaben gilt das Erstellungsdatum der Datei, ersatzweise das Änderungsdatum.

Eine neue Sortierung gruppiert alle Medien neu. Dasselbe passiert beim Hinzufügen von Dateien mit aktiver Sortierung. Tauschen oder Verschieben wechselt auf **Manuell**. Dann werden neue Medien hinten angehängt. Ältere Projekte öffnen in manueller Reihenfolge.

**Film → Titelfolie** fügt am Anfang eine eigene Slide ein. Im Textbereich fügt die Eingabetaste einen Zeilenumbruch ein. Du kannst Hintergrund und Dauer einstellen. Als Hintergrund dient wahlweise ein dunkler Fond oder das erste Foto. Bei reinen Videoprojekten wird das Startbild des ersten Clips verwendet. Die Titelfolie bleibt beim Sortieren vorn.

**Film → Monatswechsel einblenden** zeigt oben rechts in Vorschau und Export den ersten Monat und danach jeden Monatswechsel mit Jahr. Die Anzeige bleibt bis zu drei Sekunden sichtbar. Treffen mehrere neue Monate auf einer Slide zusammen, stehen sie untereinander. Die Slide-Aufteilung bleibt unverändert.

## Tauschen und Verschieben per Drag & Drop

- **Innerhalb einer Slide** ein Bild oder Video in der pausierten Vorschau auf ein anderes ziehen. Das geht auch in der Medienliste unter **Slide**.
- **Eigene Slide erstellen** geht ohne Zusatztaste. Ziehe ein Foto oder Video aus der Vorschau oder der Medienliste auf das Plus zwischen zwei Miniaturen. Die grüne Linie zeigt die Einfügeposition. Auch vor der ersten Medien-Slide und am Ende gibt es eine Lücke. Eine bereits einzeln belegte Slide kannst du direkt im Filmstreifen in eine andere Lücke ziehen. Der Videoausschnitt bleibt erhalten. ⌘Z nimmt den gesamten Schritt zurück.
- **Zum Tauschen zwischen Slides** das Bild aus der Vorschau oder Medienliste auf das gewünschte Teilbild einer Miniatur unten im Filmstreifen ziehen.
- **Hinzufügen** geht mit ⌃ Ctrl. Beginne das Bild zu ziehen und halte dann Ctrl bis zum Loslassen auf der Ziel-Slide im Filmstreifen. Der grüne Rahmen markiert die Ziel-Slide. Bei einer einzeln belegten Slide kannst du auch die Miniatur direkt aus dem Filmstreifen ziehen. Das Foto oder Video zieht auf die Ziel-Slide um. Die leere Slide entfällt automatisch. Manuell sind bis zu vier Medien erlaubt, auch wenn die Automatik auf weniger eingestellt ist. Bei „Slide voll“ bleibt der Film unverändert.
- **Ganze Slides** im Filmstreifen aufeinanderziehen. Die Titelfolie bleibt am Anfang.

Ein gestrichelter Rahmen zeigt die Quelle. Der goldene Rahmen mit Doppelpfeil markiert das Tauschziel. Erst beim Loslassen wechseln die beiden Elemente ihre Plätze. ⌘Z macht den Tausch rückgängig.

## Musik und Videoton

Im Bereich **Musik** lässt sich die Reihenfolge der Titel ändern. Unter **Titel kürzen** gibst du pro Lied an, wie viele Sekunden am Anfang und Ende entfallen. Der Zuschnitt gilt auch für alle Wiederholungen.
Unter **Musik → Titel überblenden** stellst du die Überlappung in Sekunden ein (0 bis 60, Standard 3). Die beiden Titel werden mit einer Sinus- und Kosinuskurve gemischt. Das gilt auch beim Sprung vom letzten Titel zum ersten. Die Überblendung dauert höchstens die Hälfte des kürzeren zugeschnittenen Titels. 0 bedeutet einen direkten Wechsel.

Bei neuen Projekten ist der Videoton eingeschaltet. Er wird je Ausschnitt sanft ein- und ausgeblendet. Solange Videoton zu hören ist, sinkt die Musik standardmäßig auf 25 Prozent. Der Regler **Musik bei Videoton** passt die verbleibende Lautstärke an. 100 Prozent lässt die Musik unverändert. **Lautstärke angleichen** passt den Pegel anhand des Effektivwerts und der Spitzen des Ausschnitts an. Die Verstärkung ist auf das Achtfache begrenzt. Bei sehr leisen Ausschnitten entstehen dafür vorübergehend lokale Audiodateien. Projekte aus Version 1.0 behalten ihren stummen Videoton, bis du ihn unter **Musik** aktivierst.

## Filmende

Unter **Ende** stellst du mit **Bild ausblenden** die Dauer des Übergangs zu Schwarz ein (Standard 1,5 Sekunden). Mit **Musiknachlauf** bestimmst du, wie lange die Musik auf schwarzem Bild ausklingt (Standard 0,4 Sekunden). Der Videoton endet spätestens mit dem Bild. **Filmende ansehen** spielt den Schluss direkt ab.

Du kannst die Regler ziehen oder die Zeiten auf Hundertstelsekunden genau eingeben. Wenn die letzte Foto-Slide zu kurz ist, verlängert BetterMemory sie automatisch um die fehlende Zeit. Frühere Schnitte und die Eingangsüberblendung bleiben erhalten. Bei einem Video oder einer Titelfolie am Schluss begrenzt die Länge der Slide die Blende und den Musiknachlauf. Unter den Reglern siehst du die tatsächlichen Zeiten. Bei 0 Sekunden Bildausblendung entfällt die Schlussblende. Ältere Projekte ohne gespeicherte Werte verwenden die neuen Standardzeiten.

## Feinschliff

- **Film** bestimmt die Mindest- und Höchstzahl der Medien pro Slide. Zwei gleiche Werte ergeben eine feste Belegung. Die letzte Slide kann weniger Medien enthalten. Eine Änderung gruppiert das Projekt neu. **Neu anordnen** probiert eine andere Variante mit derselben Medienreihenfolge. Jede Änderung der Belegung und jede Neuanordnung lässt sich mit einem ⌘Z vollständig zurücknehmen.
- Die Automatik berücksichtigt die Bildformate benachbarter Dateien und bevorzugt einzelne Slides für Videos. Die Bilder werden mittig zugeschnitten. Bei sehr unterschiedlichen Seitenverhältnissen erhält das Motiv einen weichgezeichneten Hintergrund. Zoom, Abstände und Überblendungszeit sind einstellbar. Bei kurzen Clips wird die Überblendung automatisch verkürzt.
- Ein Klick auf ein Bild öffnet **Slide**. Dort lassen sich das Layout wechseln und einzelne Medien entfernen. Nach einem Tausch, einer Entfernung oder einem Umzug berechnet BetterMemory die Layouts der betroffenen Slides neu. Mit **Autolayout** wählst du jederzeit die Aufteilung mit dem geringsten Bildbeschnitt für die aktuelle Slide.
- Ein Klick auf ein Video zeigt den Startpunkt in Sekunden und **Eigene Länge**. Ohne eigene Länge gilt die globale Videodauer, höchstens bis zum Ende der Datei. Bei mehreren Videos bestimmt das längste die Slide-Dauer. Kürzere Clips halten ihr letztes Bild.
- ⌘Z und ⇧⌘Z machen Änderungen rückgängig oder wiederholen sie. Entfernen ändert nur den Film. Die Originaldateien bleiben erhalten.

## Projekte

Beim Schließen des Fensters und beim Beenden mit ⌘Q fragt BetterMemory bei ungesicherten Änderungen nach. Mit **Abbrechen** bleibt das Projekt geöffnet.

⌘S sichert eine kompakte `.bettermemory`-Datei. Ziehe eine einzelne Projektdatei auf den Startbildschirm oder ins geöffnete Fenster, um sie zu laden. Auch ⌘O und Doppelklick öffnen die Datei. Die Datei enthält Einstellungen, Schnittdaten und absolute lokale Dateipfade. Die referenzierten Originale müssen am selben Ort verfügbar bleiben. Bei Änderungen wird zusätzlich ein letzter Entwurf unter `~/Library/Application Support/BetterMemory/Entwurf.bettermemory` abgelegt. Er lässt sich über das Ablage-Menü laden. Für mehrere Projekte jeweils eigene Dateien sichern.

Die Vorschau arbeitet in reduzierter Auflösung. Der Export berechnet alle Bilder in der Zielauflösung und ersetzt eine vorhandene Zieldatei erst nach erfolgreichem Abschluss. Lesbare Formate hängen von den auf dem Mac verfügbaren Decodern ab, zum Beispiel JPEG, HEIC, PNG, MOV, MP4, M4A, WAV und MP3. Geschützte Streaming-Titel sind ungeeignet.

## Lokal bauen und testen

Apple Silicon ab macOS 14 mit aktuellen Xcode Command Line Tools.

```sh
./build-app.sh
open outputs/BetterMemory.app
```

Die lokal signierte App lässt sich in den Programme-Ordner verschieben. Das Skript erstellt außerdem `outputs/BetterMemory.zip`.

`./test.sh` benötigt zusätzlich FFmpeg und Python 3 für synthetische Testdateien und Pegelmessungen und eine angemeldete grafische Sitzung. Die Tests verwenden 1.000 Dateieinträge mit wiederverwendeten Bildmustern, prüfen Layout, Bearbeitung, Projektdateien und Vorschau und rendern kurze Testfilme mit und ohne Musik. Alle Testausgaben liegen unter `.build/`.
