# BloodPad · Katalog und macOS-Brücke

Stand der ersten Etappe ab a54a43e. Das Paket ist eine Bibliothek ohne Fenster oder Programmeinstieg.

## Gesamtprüfung

Im Projektordner ausschließlich den freigegebenen Prüfer aufrufen und bis zum Ende warten.

```sh
/Volumes/Predator/Bots/workspace/code-desk/auftraege/bloodpad-v1/pruefe
```

Der Prüfer baut BloodPad.m und tests.m mit Clang, ARC, Foundation und AppKit und führt das Testprogramm aus. Danach folgen `blood check` und `blood test` mit Blood 0.0.27 aus `/Volumes/Predator/Developer/BloodPad/0.0.27`. Das temporäre Verzeichnis `.blood/` ist von Git ausgeschlossen. Jeder Lauf erzeugt frische Fixtures. Exit 0 bedeutet Erfolg, 1 Fehler, 3 belegt, 4 abgelehnt und 5 Stopp.

`native/tests.m` erzeugt unter NSTemporaryDirectory einen eigenen UUID-Ordner mit künstlichen Bundles und nicht lauffähigen Platzhaltern. Geprüft werden leere und fehlende Wurzeln, ungültige Pfade, Unterordner, gemischte Endung, UTF-8, Namenspriorität und Ersatzname, leere und doppelte IDs, symbolische Links, Agenten, Hintergrunddienste, falsche Pakettypen, defekte Executable-Angaben, fehlende Programme und eingebettete Apps. Dazu kommen Puffergrenzen, PNG-Signatur und abgelehnte Startanfragen. Ein Workspace-Testdouble kontrolliert Ziel, Aktivierung, Wiederverwendung einer Instanz und beide Callback-Ergebnisse. Kein gültiger Startauftrag geht an macOS. Der Test scannt keine installierten Apps.

## C-ABI in native/BloodPad.h

Alle Eingabepfade sind absolut und bestehen aus UTF-8-Bytes mit expliziter Länge ohne NUL. Sie müssen nur während des Aufrufs gültig sein.

| Aufruf | Vertrag |
| --- | --- |
| bp_scan | Liest synchron eine Wurzel mit NSFileManager. Auf einem Worker aufrufen. NULL bei ungültiger oder nicht lesbarer Wurzel, ein leerer Snapshot bei null Treffern. Keine garantierte Reihenfolge. |
| bp_count | Anzahl der Zeilen. NULL liefert 0. |
| bp_read | Zeilen ab 0. Feld 0 Bundle-ID, 1 Pfad, 2 Anzeigename. UTF-8 ohne Terminator. Mit NULL und 0 die Bytezahl abfragen, dann in eigenen Puffer kopieren. Zu kleine Puffer bleiben unverändert. 0 bedeutet leeres Feld oder ungültigen Zugriff. |
| bp_icon | Auf dem Hauptthread bei Bedarf NSWorkspace-Systemicon als PNG abrufen. Eigenes Ergebnis mit Zeile 0, Feld 3. NULL bei Fehler. Die angefragten 128 Punkte garantieren keine feste Pixelgröße. |
| bp_release | Jeden erfolgreichen Scan und jedes Icon genau einmal nach dem letzten Zugriff freigeben. NULL erlaubt. |
| bp_open | Auf dem Hauptthread. 0 lehnt ohne Callback ab. Bei 1 den Kontext bis zum einmaligen Callback auf der Hauptqueue gültig halten. Erfolg 1, sonst 0 mit nur im Callback gültiger UTF-8-Fehlermeldung. NSWorkspace soll aktivieren und keine neue Instanz erzwingen. Erfolg bestätigt keine tatsächliche Fokusübernahme. |

Die Erkennung erwartet ein modernes APPL-Bundle mit ausführbarer Datei in Contents/MacOS. Sie prüft weder Binärformat noch Signatur oder Architektur. Der Scan behält die Schreibweise der Wurzel und liefert relative Bestandteile nach Möglichkeit in Unicode-NFC. NSBundle liefert lokalisierte Angaben, danach greifen die plist-Werte und der Dateiname. Versteckte Dateien, Paketinhalt und einzelne unlesbare Unterordner können fehlen. Ein Scan kann deshalb Teilergebnisse liefern. Echte Lokalisierungsvarianten, Berechtigungsfehler, Iconqualität, Start und Fokus sind offen.

Bei Über.app lieferte fileURLWithPath das Ü als U und kombinierendes Trema (NFD). NSURLComponents kodiert den übergebenen Pfad direkt. Scan und Starttest verlangen jeweils denselben vollständigen Pfad einschließlich der UTF-8-Bytes sowie dieselbe Geräte- und Inode-Nummer. Aktivierung und Instanzverhalten werden separat geprüft.

## Blood

`package.blood` bindet für macOS nur die vier Scan- und Speicherfunktionen in Blood ein. `src/macos.blood` sammelt /Applications, /System/Applications und den vom Aufrufer aufgelösten Pfad zu ~/Applications (leer bei fehlendem Ordner). Bei Wurzelfehler liefert discover None, damit der Aufrufer den bisherigen Katalog behalten kann. Icon und Start sind für die spätere UI auf C-Seite verfügbar.

`src/catalog.blood` bildet getrennte Schlüssel für Bundle-ID (einfache Unicode-Faltung) und ersatzweise exakten Pfad. Bei gleichen Schlüsseln gewinnt der lexikografisch kleinste Pfad. Sortiert wird nach gefaltetem Namen und Schlüssel. Die Suche prüft zuerst die Ausblendliste und liefert Präfixe vor Teiltreffern. Sie berücksichtigt häufige lateinische Akzente und kombinierende Zeichen U+0300 bis U+036F. Vollständige Unicode-Normalisierung und sprachabhängige Sortierung fehlen. Ohne ID ändert ein Umzug den Schlüssel.

`src/catalog_tests.blood` beschreibt vier Tests für Reihenfolge und Dubletten, Ersatzschlüssel, Suche und Ausblenden einschließlich fehlender und erneut installierter Apps. Verborgene Schlüssel leben unabhängig vom Katalog im Speicher. Persistenz, Neustarttest, Scan-Steuerung, Icon-Cache, UI und beide eigenen Iconvarianten folgen später.

Der Entwurf orientiert sich an der lokalen Referenz 0.0.19. Maßgeblich für die Prüfung ist die projektlokale Version 0.0.27. Die Logiktests verwenden eigene Daten. Sie führen keinen Scan über die Blood-FFI aus.
