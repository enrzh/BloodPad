# BloodPad

BloodPad zeigt Apps in einem rahmenlosen Blood-UI-Panel am Mauszeiger. Direkt tippen, mit Pfeiltasten auswählen und mit Return oder Klick öffnen. Im Hauptgitter blättern horizontale oder vertikale Trackpad-Gesten, das Mausrad und die Punkte unter dem Raster seitenweise. Die Pfeiltasten wechseln am Seitenrand mit der Auswahl weiter. In den Einstellungen bleiben ausgeblendete Apps zeilenweise scrollbar. Ein Klick auf den Hintergrund blendet das Panel aus, ebenso Escape bei leerer Suche. Das Dock-Symbol zeigt und verbirgt dasselbe Fenster. Das gewählte globale Kürzel öffnet es. Beim Wechsel in eine andere App, auch per ⌘Tab, verschwindet BloodPad. Unter ⚙ stehen Aus, ⌃⌥B und ⌃⌥P zur Wahl. Standard ist Aus. Zum vollständigen Beenden in den Einstellungen „BloodPad beenden“ wählen.

Mit ⌘, oder dem Zahnrad öffnest du die Einstellungen über dem gedimmten Raster. Die Seitenleiste führt zu Allgemein, Darstellung, Ausgeblendete Apps sowie Info & Updates. Über ×, Escape oder einen Klick daneben kehrst du aus jeder Kategorie zur bisherigen Seite und Suche zurück. Ein Rechtsklick auf eine App öffnet ein natives Menü mit „Öffnen“, „In Ordner verschieben“ und „Aus BloodPad ausblenden“. Escape beendet zuerst einen laufenden Ziehvorgang, danach die Einstellungen, leert dann die Suche, verlässt den Ordner und blendet zuletzt BloodPad aus. Tippen im geöffneten Ordner sucht sofort in allen Apps.

## Ordner und Reihenfolge

Ziehe bei leerer Suche eine App auf einen Ordner und lasse los. Der Ordner nimmt sie sofort an, seine Trefferfläche reicht über das Symbol hinaus. Rückt er beim Umsortieren gerade erst heran, zählt er ab seiner Ankunft. Für einen neuen Ordner ziehe eine App auf das Symbol einer anderen und halte sie dort 0,25 Sekunden. Leuchtet die Kachel hell mit deutlichem Rahmen und wird das gezogene Symbol kleiner, landet die App beim Loslassen im Ordner. Schnelles Ablegen auf einer App sortiert weiter um. Am linken und rechten Kachelrand rücken die Nachbarn zur Seite, Apps nach 0,12 und Ordner nach 0,3 Sekunden. Solange der Zeiger noch auf die Kachelmitte zuläuft, bleibt alles stehen. Gespeichert wird erst beim Loslassen.

Ohne Ziehen geht es per Rechtsklick auf eine App, auch in einem Ordner oder in der Suche: „In Ordner verschieben“ nennt die vorhandenen Ordner. „Neuer Ordner mit“ legt mit einer zweiten App einen neuen an, denn ein Ordner braucht mindestens zwei Apps. Bei gleichnamigen Ordnern stehen die ersten Apps dabei.

Öffne den Ordner per Klick oder Return. Er wächst aus seiner Kachel über das abgedunkelte Raster. Ein Klick daneben schließt ihn. Klicke zum Umbenennen in den Titel. Die Apps im Ordner lassen sich wie im Raster öffnen, umsortieren und seitenweise durchblättern. Ziehe eine App zum Herausnehmen über die abgerundete Fläche bis an den Fensterrand und lasse innerhalb des Fensters los. Bleibt ein Mitglied übrig, löst sich der Ordner auf.

Die Suche zeigt einzelne Apps auch aus Ordnern. Ausgeblendete oder vorübergehend fehlende Mitglieder behalten ihre Zuordnung. Ohne sichtbare Mitglieder verschwindet die Kachel bis zur Rückkehr einer App. Ordner sind lokale Gruppen. App-Dateien bleiben unverändert.

Bei leerer Suche wechseln ⌘← und ⌘→ ganze Seiten. Zum Sortieren ein Symbol ziehen und auf der gewünschten Rasterposition loslassen. Am linken oder rechten Fensterrand kurz halten, für einen weiteren Seitenwechsel den Rand verlassen und erneut ansteuern. Escape bricht das Ziehen ab. Die Reihenfolge bleibt lokal gespeichert. BloodPad liest ältere Einstellungen weiterhin. Nach dem ersten gespeicherten Sortieren können ältere Versionen die neue Einstellungsdatei nicht lesen.

Rechtsklick auf eine App und „Aus BloodPad ausblenden“ entfernen sie aus Raster und Suche. Unter Einstellungen → Ausgeblendete Apps genügt ein Klick auf „Einblenden“. Die Schaltfläche ↻ kann ausgeblendet werden. Unter Allgemein bleibt „Neu einlesen“ verfügbar.

Unter Einstellungen → Darstellung wählst du das Symbol von BloodPad selbst: „Bubbly“ mit Glanz oder „Solid“ als flache Ausführung, jeweils in Rot oder Bunt. Die Auswahl gilt sofort und bleibt nach einem Neustart erhalten. Die Apps im Raster behalten immer ihre Systemsymbole.

## Lokal bauen und prüfen

macOS auf Apple Silicon, Xcode Command Line Tools, Blood 0.0.27 im PATH und die in package.lock fixierten Pakete im lokalen Blood-Cache vorausgesetzt. Vom Projektstamm aus ausführen.

```sh
mkdir -p .blood/build
xcrun clang -fobjc-arc -framework AppKit -framework Foundation -framework QuartzCore native/BloodPad.m native/tests.m -o .blood/build/native-tests
.blood/build/native-tests
blood check
blood test
blood build --offline -o .blood/build/BloodPad
```

Der letzte Schritt erzeugt eine ausführbare Datei. Die Prüfung startet weder den Launcher noch installierte Apps. Die temporären Ausgaben unter .blood/ sind von Git ausgeschlossen.

`native/tests.m` erzeugt unter .blood/build einen eigenen UUID-Ordner mit künstlichen Bundles und nicht lauffähigen Platzhaltern. Geprüft werden leere und fehlende Wurzeln, ungültige Pfade, Unterordner, gemischte Endung, UTF-8, Namenspriorität und Ersatzname, leere und doppelte IDs, symbolische Links, Agenten, Hintergrunddienste, falsche Pakettypen, defekte Executable-Angaben, fehlende Programme und eingebettete Apps. Dazu kommen Puffergrenzen, PNG-Signatur und abgelehnte Startanfragen. Ein Workspace-Testdouble kontrolliert Ziel, Aktivierung, Wiederverwendung einer Instanz und beide Callback-Ergebnisse. Kein gültiger Startauftrag geht an macOS. Der Test scannt keine installierten Apps.

`scripts/verify.sh` führt alle Prüfungen in einem frischen Ordner aus und verschiebt ihn danach mit `/usr/bin/trash` in den Papierkorb. Fehlt das Werkzeug oder misslingt das Aufräumen, endet das Skript nicht mit 0.

## C-ABI in native/BloodPad.h

Alle Eingabepfade sind absolut und bestehen aus UTF-8-Bytes mit expliziter Länge ohne NUL. Sie müssen nur während des Aufrufs gültig sein.

| Aufruf | Vertrag |
| --- | --- |
| bp_scan | Liest synchron eine Wurzel mit NSFileManager. Auf einem Worker aufrufen. NULL bei ungültiger oder nicht lesbarer Wurzel, ein leerer Snapshot bei null Treffern. Keine garantierte Reihenfolge. |
| bp_count | Anzahl der Zeilen. NULL liefert 0. |
| bp_read | Zeilen ab 0. Feld 0 Bundle-ID, 1 Pfad, 2 lokalisierter Anzeigename, 4 englischer oder ursprünglicher Bundle-Name, 5 Kennung des gelesenen Stands (Inode, Änderungszeit und Größe wichtiger Bundle-Teile). UTF-8 ohne Terminator. Mit NULL und 0 die Bytezahl abfragen, dann in eigenen Puffer kopieren. Zu kleine Puffer bleiben unverändert. 0 bedeutet leeres Feld oder ungültigen Zugriff. |
| bp_digest | Fingerabdruck eines Snapshots, unabhängig von der Reihenfolge. Gleich heißt unverändert, 0 nur bei NULL. |
| bp_forget | Verwirft die gemerkten Bundles. Die nächsten Scans lesen alles neu. |
| bp_tile | Auf dem Hauptthread das Systemicon als RGBA8 in genau der angefragten Kantenlänge, 16 bis 512 Pixel. bp_pixels ist dasselbe mit 128. |
| bp_fade | Auf dem Hauptthread die Deckkraft des Panels von 0 bis 1. Unter 0,05 gehen Klicks hindurch. |
| bp_surfaces | Auf dem Hauptthread. 0 gibt die bildschirmgroßen Zeichenflächen des verborgenen Panels und freie Heap-Seiten zurück, 1 stellt die Größe vor dem nächsten Bild wieder her. |
| bp_icon | Auf dem Hauptthread bei Bedarf NSWorkspace-Systemicon als PNG abrufen. Eigenes Ergebnis mit Zeile 0, Feld 3. NULL bei Fehler. Die angefragten 128 Punkte garantieren keine feste Pixelgröße. |
| bp_release | Jeden erfolgreichen Scan und jedes Icon genau einmal nach dem letzten Zugriff freigeben. NULL erlaubt. |
| bp_open | Auf dem Hauptthread. 0 lehnt ohne Callback ab. Bei 1 den Kontext bis zum einmaligen Callback auf der Hauptqueue gültig halten. Erfolg 1, sonst 0 mit nur im Callback gültiger UTF-8-Fehlermeldung. NSWorkspace soll aktivieren und keine neue Instanz erzwingen. Erfolg bestätigt keine tatsächliche Fokusübernahme. |

Die Erkennung erwartet ein modernes APPL-Bundle mit ausführbarer Datei in Contents/MacOS. Sie prüft weder Binärformat noch Signatur oder Architektur. Der Scan behält die Schreibweise der Wurzel und liefert relative Bestandteile nach Möglichkeit in Unicode-NFC. Ein abweichender Finder-Anzeigename bei System-Apps und die bevorzugten InfoPlist.strings haben Vorrang vor den allgemeinen plist-Werten und dem Dateinamen. Die Suche berücksichtigt auch den englischen Namen und den Dateinamen ohne Endung. BloodPad selbst wird über die Bundle-ID ausgeschlossen. Versteckte Dateien, Paketinhalt und einzelne unlesbare Unterordner können fehlen. Ein Scan kann deshalb Teilergebnisse liefern. Echte Lokalisierungsvarianten, Berechtigungsfehler, Iconqualität, Start und Fokus sind offen.

Bei Über.app lieferte fileURLWithPath das Ü als U und kombinierendes Trema (NFD). NSURLComponents kodiert den übergebenen Pfad direkt. Scan und Starttest verlangen jeweils denselben vollständigen Pfad einschließlich der UTF-8-Bytes sowie dieselbe Geräte- und Inode-Nummer. Aktivierung und Instanzverhalten werden separat geprüft.

## Blood

Die Fenster- und Ereignisschleife in `src/main.blood` startet pro Wurzel (/Applications, /System/Applications und optional ~/Applications) einen asynchronen Scan mit bp_begin. bp_ready signalisiert Abschluss, bp_result liefert einen separat freizugebenden Snapshot oder NULL bei Fehler. Auch der Auftrag wird mit bp_release freigegeben. Blood kombiniert die lesbaren Ergebnisse und meldet unvollständige Scans.

`src/launcher.blood` verwaltet Suchfeld, Auswahl, Scrollposition, Klicks und Meldungen. Für den sichtbaren Ausschnitt lädt `src/icons.blood` auf dem Hauptthread über bp_tile pro App genau die gezeichneten Pixel in sRGB mit geradem Alpha. Bei Fehlschlag erscheint ein Platzhalter. bp_launch startet über bp_open höchstens eine Anfrage gleichzeitig. bp_launch_state meldet 0 während des Starts, 1 bei Erfolg und −1 bei Fehler. Der Launcher bleibt bei Fehler offen. Antwortet macOS fünf Sekunden nicht, wird das Panel ganz ausgeblendet. bp_detach verwirft beim Ausblenden die Zuordnung zum ausstehenden Start. Spätere Rückmeldungen dürfen das erneut geöffnete Fenster nicht schließen.

`src/catalog.blood` bildet getrennte Schlüssel für Bundle-ID (einfache Unicode-Faltung) und ersatzweise exakten Pfad. Bei gleichen Schlüsseln gewinnt der lexikografisch kleinste Pfad. Sortiert wird nach gefaltetem Namen und Schlüssel. Die Suche prüft zuerst die Ausblendliste und liefert Präfixe vor Teiltreffern. Sie berücksichtigt häufige lateinische Akzente und kombinierende Zeichen U+0300 bis U+036F. Vollständige Unicode-Normalisierung und sprachabhängige Sortierung fehlen. Ohne ID ändert ein Umzug den Schlüssel.

`src/catalog_tests.blood` beschreibt vier Tests für Reihenfolge und Dubletten, Ersatzschlüssel, Suche und Ausblenden einschließlich fehlender und erneut installierter Apps. Verborgene Schlüssel leben unabhängig vom Katalog im Speicher. Die Launcher-Tests ergänzen Navigation, leere Ergebnisse und FFI-Ablehnung ungültiger Pfade. Die nativen Fixtures prüfen zusätzlich asynchronen Scan und sichtbare Iconpixel. Fensterdarstellung, Fokus, Eingabemethoden, mehrere Bildschirme, reale Starts und Laufzeiten müssen separat am Mac geprüft werden.

## Index und Speicher

Der erste Scan liest jedes Bundle. Jeder weitere listet nur die Ordner und vergleicht pro Bundle Inode, Änderungszeit und Größe. Gelesen werden nur neue oder geänderte Bundles. Das läuft bei jedem Öffnen im Hintergrund, das Raster steht sofort mit dem letzten Stand. Nur ein anderer bp_digest tauscht den Katalog aus, und nie während Ziehen, Umbenennen, Wischen oder Start. „Neu einlesen“ liest alles erneut, auch Änderungen ohne neue Zeitstempel in den geprüften Teilen.

Der Icon-Cache hält 6 MB bei einfacher und 24 MB bei doppelter Auflösung, zuletzt genutzte Bilder bleiben. Was gerade zu sehen ist, wird nie verdrängt und darf die Grenze überschreiten. Nach einem Seiten- oder Ordnerwechsel prüft BloodPad die Grenze erneut, sobald alles ruht. Nachbarseiten lädt BloodPad einzeln in Ruhephasen, solange die Grenze Platz lässt. Beim Verbergen bleibt nur die erste Seite. 0,5 Sekunden später gibt bp_surfaces die Zeichenflächen frei.

Gemessen am 01.01.2027 auf dem Mac mini (1080p, einfache Auflösung, eigener leerer Benutzerordner, Werte aus Einzelläufen):

| Wert | 1.0 (3efa2b5) | 1.1 |
| --- | --- | --- |
| Speicher sichtbar nach Start | 94 MB | 87–89 MB |
| Speicher verborgen | 68 MB | 43 MB |
| Speicher verborgen nach 12 Öffnungen | 67 MB | 44–45 MB |
| Öffnen bis das Fenster etwas zeigt, Median / Maximum | 166 / 241 ms | 7 / 48 ms |
| Öffnen bis 90 % Deckkraft | 166 / 241 ms | 74 / 85 ms |
| Öffnen bis volle Deckkraft | 166 / 241 ms | 168 / 200 ms |

Speicher ist der physische Footprint. 1.0 erscheint ohne Übergang, 1.1 blendet ein. Gemessen sind Sichtbarkeit und Deckkraft des Fensters, nicht das erste Bild auf dem Schirm. Retina-Bildschirme brauchen mehr.

## Bundle

`./bundle.sh` baut offline für den aktuellen Mac. Es erzeugt alle vier ICNS-Sätze mit sips und iconutil, verpackt die PNGs und das Programm, prüft die Info.plist und signiert und verifiziert `.blood/build/BloodPad.app` ad hoc. Vorgaben sind Version 1.1.0, Build 1 und die lokale Kennung local.bloodpad.launcher. Ein vorhandenes Bundle bleibt im temporären Paketordner als previous.app erhalten. Die reguläre Prüfung enthält diesen Paketierungsschritt nicht. Keine Notarisierung, Installation oder DMG-Erzeugung.

## Einstellungen und Updates

`src/preferences.blood` schreibt Schalter, letzte Prüfung und ausgeblendete Apps unabhängig vom Scan in eine versionierte Liste. bp_records und bp_add bauen Datensätze mit je drei UTF-8-Feldern auf. bp_save schreibt atomar, bp_load liefert die mit bp_release freizugebenden Daten. Der leere Speicherpfad wählt ~/Library/Application Support/BloodPad/settings.plist. Bei Schreibfehlern nimmt BloodPad Änderungen an der Ausblendliste zurück und warnt. Bei Kürzelkonflikten bleibt das Kürzel ausgeschaltet und kann erneut gewählt werden. Bei Lesefehlern sperrt BloodPad das Speichern und zeigt eine Warnung. Vor einer manuellen Reparatur die Datei sichern. Der Katalog wird beim Start neu aufgebaut. Fehler beim erneuten Scan lassen den letzten Katalog bestehen.

Unter Darstellung stehen vier Symbole für BloodPad selbst zur Wahl: Bubbly Rot (Standard), Bubbly Bunt, Solid Rot und Solid Bunt. bp_badge(0 bis 3) setzt das gewählte über NSApplication.applicationIconImage, bp_badge_pixels liefert die Vorschau. Das gilt im Dock und im Programmumschalter, solange BloodPad läuft, und wird beim Start wiederhergestellt. Finder und ein beendetes Dock-Symbol zeigen weiter Bubbly Rot aus dem signierten Bundle. Die flachen Grafiken erzeugt `swift tools/solid_icons.swift Assets`.

bp_menu zeigt das Kontextmenü synchron am Mauszeiger. bp_menu_moves übergibt vorher die Ziele für „In Ordner verschieben“, sie gelten nur für das nächste Menü. Die Auswahl der Zeile n meldet bp_menu als 100 + n. bp_front liefert die Prozess-ID für die Fokusübergabe. bp_info und bp_seconds liefern Version und Zeit. Feld 5 von bp_info meldet über NSWorkspace, ob macOS reduzierte Bewegung vorgibt. bp_check und bp_checked starten und lesen die asynchrone Prüfung. Ohne bestätigte Quelle meldet sie das lokal und erzeugt keinen Netzverkehr. Die tägliche Prüfung ist standardmäßig aus und läuft nur im geöffneten Prozess. Für eine künftige Veröffentlichung ist ein HTTPS-Endpunkt im Info.plist-Schlüssel BloodPadReleaseSource vorgesehen. Er muss ein einzelnes JSON-Objekt mit tag_name, draft, prerelease, html_url und optional body liefern. Nur stabile numerische Versionen mit zwei oder drei Teilen und optionalem v-Präfix zählen. bp_release_page öffnet erst nach Klick eine HTTPS-Seite desselben Hosts. Keine automatische Installation.

## Fenster und Speicherung

Die AppKit-Brücke registriert mit bp_panel den öffentlichen Reopen-Apple-Event, lokale Tastaturereignisse für Escape und ⌘, sowie Benachrichtigungen für App-Wechsel. bp_event liefert die Ereignisse in Reihenfolge. bp_previous und bp_active unterstützen die Fokusübergabe. bp_colors liest Systemfarben für die dunkle Darstellung. Der Fensterhintergrund ist ein NSVisualEffectView hinter dem Raster (Window.set_glass). Ist es nicht verfügbar, erscheint der gezeichnete Farbverlauf. Übergänge beachten „Bewegung reduzieren“. Es werden keine globalen Tastenmonitore installiert.

BloodPad3 speichert Ordner als eigene Schlüssel im Raster und geordnete Mitgliedsschlüssel in der gleichen atomaren Datei. BloodPad1 und BloodPad2 bleiben lesbar. Die Farbe des App-Symbols steht im bisherigen Schalter, die flache Ausführung im Erweiterungseintrag `icon-style / v1 / solid`. Ohne ihn gilt Bubbly. Der frühere Eintrag `tile-style / v1 / blood` für Kacheln im Raster entfällt beim nächsten Speichern. Die Formatversion bleibt dabei gleich. Fehlende Schlüssel und unbekannte Erweiterungsdatensätze bleiben erhalten. Bei widersprüchlicher Gruppierung oder unbekannter Dateiversion bleibt die Datei schreibgeschützt.

## Seitenwechsel

Eine Seite umfasst alle sichtbaren Zeilen und Spalten. Die Suche beginnt auf der ersten Seite. Beim Aktualisieren oder Bildschirmwechsel bleibt der ausgewählte Treffer nach Möglichkeit sichtbar. Bei mehr als 17 Seiten wandert der Ausschnitt der Seitenpunkte mit der Auswahl.

Die stärkere Scrollachse bestimmt die Richtung, bevor der Einzelimpuls auf 40 Punkte begrenzt wird. Das Raster folgt dem Trackpad Punkt für Punkt, an beiden Enden mit Widerstand. Ab 30 Punkten steht höchstens ein Wechsel fest. Zurückziehen vor dem Loslassen hebt ihn auf. Nachlauf zählt nicht zur Bewegung. Ein neuer Gestenbeginn gibt den Wechsel sofort wieder frei, auch wenn dasselbe Ereignis das Ende des Nachlaufs meldet. Ohne Gestenphasen zählt eine Folge von Mausradimpulsen bis zu einer Pause von 180 ms als ein Blättervorgang. Nach dem Loslassen federt die Seite mit der Geschwindigkeit der Hand an ihren Platz, die Punkte wandern mit. Auch Tasten und Punkte starten von der sichtbaren Stelle. Bei reduzierter Bewegung entfällt der Übergang.

`src/paging_tests.blood` speist synthetische `HostEvent`-Werte im Format von Blood 0.0.27 in die Eingabelogik ein. Die Scrolltests durchlaufen `ev.input` mit Gestenphase (Bits 16–18), Nachlaufphase (19–21) und Präzisionsflag (22). Der Tastaturtest prüft die Auswahl beim sofortigen Zurückblättern während des Übergangs. Welche Phasen AppKit auf einem Gerät gemeinsam liefert, bleibt offen.

## Abnahme

| Fall | Erwartung und Prüfumfang |
| --- | --- |
| Navigation | Isolierte Tests für Seitenränder, Punktziele, Suchbeginn, Bildschirmwechsel, Aktualisierung, Nachlauf, Mausrad und reduzierte Bewegung. Physisches Trackpad, Mausrad, Punkt-Hitflächen und Bildfluss bleiben am Mac zu prüfen. Reale Eingabe, Start und Fokuswechsel offen. |
| Verbergen | Tests für alle verborgen, fehlende App, neue Version am anderen Pfad, explizite Rückkehr und erneutes Dekodieren. Dateirundlauf und Defekt mit separater nativer Testdatei. |
| Aktualisieren | Änderungen, leerer Katalog, Auswahl und Rückfall auf letzten Stand bei Fehler werden mit Testeinträgen geprüft. |
| Updates | Lokale Tests für 1.9 und 1.10, Gleichstand, ältere Versionen, Vorabversion, Entwurf, fehlende Quelle, Fehler und Tagesintervall. Keine Live-Abfrage. |
| Suche | bp_ticks misst 100 Suchen über 500 lokale Einträge einschließlich Ergebniskopien. bp_measurement schreibt den 95. sortierten Wert nach .blood/build/search.txt. Grenze 50 ms. |
| Gerät | Offen sind Startzeit, erstes Bild nach dem Öffnen, Speicher nach 30 Öffnungen, Retina, echtes Trackpad-Gefühl, Mehrschirmbetrieb, globales Kürzel, VoiceOver, Hell/Dunkel und reduzierte Bewegung. Das Panel hat eine feste dunkle Gestaltung. |
