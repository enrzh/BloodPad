# BloodPad – Entwicklungsauftrag für Version 1

Entwickle BloodPad, einen kleinen, schnellen App-Launcher für macOS auf Apple Silicon. Schreibe die Anwendung in [Blood](https://github.com/anomalyco/blood) mit der [UI-Bibliothek von Blood](https://github.com/anomalyco/blood/tree/dev/pkg/ui). Orientiere dich am vertrauten Bediengefühl von Apples früherem Launchpad. [LaunchNext](https://github.com/RoversX/LaunchNext) dient nur als Funktionsreferenz. Entwickle eine eigene Lösung und übernimm weder Code noch Assets.

Das Ziel ist ein kurzer Ablauf. Ich öffne BloodPad, tippe den Anfang eines App-Namens und drücke Enter. Die App startet oder kommt in den Vordergrund. BloodPad verschwindet. Die Maus ist dafür optional.

## 1. Machbarkeit zuerst · 1–2 Arbeitstage

- Prüfe das vorhandene Projekt, die Entwicklungsumgebung und die verfügbare Blood-Version. Dokumentiere die exakte Toolchain und fixiere sie für reproduzierbare Builds. Verwende die APIs dieser Version. Blood ist noch in der Pre-Alpha.
- Zeige in einem echten macOS-Fenster drei installierte Apps mit System-Icons. Starte eine davon und prüfe, ob sie den Fokus erhält. Teste das erneute Öffnen und Schließen per Escape.
- Prüfe, wie Blood globale Tastenkürzel, App-Erkennung und Fokuswechsel unterstützt. Nutze zuerst die vorhandenen Blood-Bibliotheken. Wenn nötig, kapsle fehlende öffentliche macOS-APIs hinter einer kleinen Objective-C- oder Swift-Brücke mit C-Schnittstelle. Halte Oberfläche, Suche, Zustandsverwaltung und Einstellungen in Blood. Dokumentiere jeden nötigen Aufruf über diese Brücke.
- Falls die Fenster- oder Eingabeunterstützung nicht ausreicht, zeige einen reproduzierbaren Minimalfall und die kleinste tragfähige Alternative. Wechsle die Hauptsprache nur nach Rücksprache.

## 2. Apps finden und starten · 2–3 Arbeitstage

- Erfasse startbare App-Bundles aus /Applications, /System/Applications und ~/Applications einschließlich Dienstprogramme-Unterordnern. Steige nicht in App-Bundles hinab. Überspringe Hintergrunddienste und eingebettete Helfer. Behandle unlesbare oder beschädigte Bundles einzeln.
- Verwende lokalisierte Anzeigenamen und die System-Icons. Lade Icons bei Bedarf, halte den Cache begrenzt und blockiere die Oberfläche beim Scannen nicht. Führe doppelte Einträge derselben App deterministisch zusammen.
- Öffne ein bildschirmfüllendes, rahmenloses Raster auf dem aktiven Bildschirm. Nutze gleichmäßige Abstände, gut lesbare Beschriftungen, dezente Hintergründe und einen klaren Tastaturfokus. Passe Spalten und Abstände an die verfügbare Fläche an. Für viele Apps genügt vertikales Scrollen.
- Oben steht ein sofort fokussiertes Suchfeld. Tippen filtert ohne Beachtung von Großschreibung und Akzenten. Namensanfänge kommen vor sonstigen Treffern. Zeige bei null Treffern einen eindeutigen Hinweis.
- Pfeiltasten wählen aus, Enter oder ein Klick startet die App. Nach erfolgreichem Start schließt das Fenster. Bei Fehler bleibt es mit verständlichem Hinweis offen. Escape oder ein Klick auf freie Hintergrundfläche schließt es und gibt den Fokus zurück.
- Öffnen per App-Symbol und konfigurierbarem globalem Tastenkürzel. Belege keine Systemkombination ungefragt. Mehrfaches Öffnen erzeugt keine weiteren Instanzen oder Fenster.

## 3. Ausblenden, Einstellungen und Aktualisieren · 1–2 Arbeitstage

- Rechtsklick auf ein Icon → „Aus BloodPad ausblenden“. Entferne die App sofort aus Raster und Ordnern. Nur eine Suche zeigt sie noch, halb durchsichtig hinter allen anderen Treffern, und öffnet sie wie jede andere App. Die App bleibt auf dem Mac an ihrem Ort. Verändere weder Finder-Sichtbarkeit noch Dock oder App-Dateien.
- Speichere ausgeblendete Apps lokal und dauerhaft, bevorzugt über die Bundle-ID, sonst über einen stabilen Ersatzschlüssel. Speichere getrennt vom erneuerbaren App-Katalog. Eine Änderung am Icon-Cache darf die Liste nie leeren.
- Ausschließlich unter Einstellungen → Ausgeblendete Apps kann ich eine App wieder einblenden. Zeige Name, Icon und „Einblenden“. Fehlende Apps bleiben vorgemerkt. Ein Scan, Neustart, Update oder eine Neuinstallation mit gleicher Bundle-ID darf sie nicht automatisch einblenden. Bei beschädigten Einstellungen keine stille Rücksetzung.
- Oben rechts stehen ein dauerhaft erreichbares Zahnrad und optional ein kompakter Aktualisieren-Button. „Aktualisieren-Button anzeigen“ ist in den Einstellungen schaltbar, standardmäßig an. Die Auswahl gilt sofort und bleibt nach Neustart erhalten. „Apps neu einlesen“ bleibt in den Einstellungen immer verfügbar.
- Aktualisieren liest ausschließlich den lokalen App-Katalog neu ein. Verhindere gleichzeitige Scans, erhalte Suchtext und Auswahl soweit sinnvoll und zeige Fortschritt dezent an. Bei Fehler behalte den letzten brauchbaren Katalog. Auch wenn alle Apps ausgeblendet sind, bleiben die Einstellungen erreichbar.

## 4. Update-Prüfung · 1 Arbeitstag

- Einstellungen → Über BloodPad zeigt die installierte Version, „Nach Updates suchen“, Zeitpunkt und Ergebnis der letzten Prüfung. Optional täglich automatisch prüfen, nur wenn aktiviert und BloodPad läuft. Kein Hintergrunddienst.
- Verwende die bestätigte HTTPS-Releasequelle des Projekts. Vergleiche stabile Versionen numerisch, ignoriere Entwürfe und Vorabversionen. Zeige bei einer neuen Version die Versionsnummer, kurze Versionshinweise und „Release öffnen“. Keine automatische Installation.
- Sende weder App-Liste noch Suchverlauf oder Gerätekennung. Behandle Offlinebetrieb, Zeitüberschreitung und ungültige Antworten ohne Blockade. Ist noch keine Releasequelle eingerichtet, zeige das offen an und teste mit lokalen Beispieldaten. Erfinde keine URL.

## 5. Abnahme und Übergabe · 2–3 Arbeitstage

Teste die Logik automatisiert und die macOS-Integration auf einem echten Mac. Dokumentiere pro Fall erwartet, beobachtet und bestanden oder offen.

| Fall | Abnahmekriterium |
|---|---|
| Tastatur | Öffnen, suchen, auswählen, starten und schließen funktionieren ohne Maus. |
| Verbergen | Verborgene App bleibt nach Scan, Neustart und simuliertem Versionswechsel auch in der Suche unsichtbar. Nur „Einblenden“ stellt sie wieder her. |
| Leeres Raster | Nach Ausblenden aller Apps sind Einstellungen und Wiederherstellung weiterhin erreichbar. |
| App-Änderungen | Neue, entfernte, doppelte und defekte Test-Bundles werden korrekt behandelt. Der Refresh-Schalter überlebt den Neustart. |
| Update-Prüfung | Teste 1.9 gegen 1.10, gleiche und ältere Versionen, Vorabversion, fehlende Quelle, offline und fehlerhafte Antwort. |
| macOS | Prüfe Fokus, erneutes Öffnen, mehrere Bildschirme, helle und dunkle Darstellung, VoiceOver-Beschriftungen sowie reduzierte Bewegung. |
| Tempo | Miss Kaltstart, erneutes Öffnen, Suchlatenz bei 500 Testeinträgen und Speicher nach 30 Öffnungen. Zielwerte auf dem Test-Mac sind unter 200 ms bis zur Eingabe beim erneuten Öffnen und unter 50 ms für die Suche im 95. Perzentil. Berichte die echten Messwerte. |

Nutze isolierte Testdaten. Deinstalliere oder verändere keine echten Apps. Keine privaten System-APIs, Telemetrie oder unnötigen Berechtigungen. Keine zusätzlichen Funktionen wie Ordner, Dock-Integration, Trackpad-Gesten, Layout-Import, Sprachsteuerung, Cloud-Sync oder eigener Updater-Dienst.

Liefere den Quellstand, eine kurze Anleitung für Build und Tests, eine lokale BloodPad.app und eine geprüfte DMG mit Commit im Namen. Dokumentiere Signaturstatus, bekannte Grenzen und offene Tests. Keine Installation auf dem Gerät, keine Veröffentlichung und kein Push ohne separate Freigabe. Melde nach jeder Etappe das prüfbare Ergebnis und konkrete Blockaden. Gehe bei erfolgreicher Abnahme direkt zur nächsten Etappe über.

**Aufwandsschätzung** · 7–11 Arbeitstage für eine erfahrene Person bei funktionierender Blood-Anbindung. Die erste Etappe soll die größte Unsicherheit klären. Aktualisiere die Schätzung danach.

## Ergänzung von Enrico · 30.12.2026

Eigenständiges App-Icon mit dem Charakter des klassischen Launchpad-Rasters. Standard in Rot, dazu eine klassische mehrfarbige Variante. Wechsel in den Einstellungen, Auswahl nach Neustart beibehalten. Keine kopierten Apple-Assets.
