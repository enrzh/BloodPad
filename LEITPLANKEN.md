# Leitplanken für BloodPad

Gilt für alle, die an diesem Repo arbeiten, Menschen und Agents. Der aktuelle Stand steht in der [README.md](README.md). [PLAN.md](PLAN.md) ist der ursprüngliche Auftrag; Ordner und Gesten kamen danach dazu.

## Ziel

BloodPad ist ein kleiner, schneller App-Launcher für macOS auf Apple Silicon: öffnen, tippen, Return, die App ist vorn und BloodPad weg. Dieser Ablauf geht ganz ohne Maus. Daten bleiben lokal: kein Konto, kein Hintergrunddienst, keine Telemetrie. Ins Netz geht nur die Update-Prüfung mit Sparkle 2 gegen `docs/appcast.xml` auf GitHub Pages.

## Aufbau

- **Blood zuerst.** Oberfläche, Suche, Zustand und Einstellungen liegen in `src/`. `native/` ist nur die schmale Brücke zu öffentlichen macOS-APIs; jeder Aufruf steht in `BloodPad.h`, `package.blood` und README.
- **Toolchain fest:** Blood 0.0.27 und die Pakete aus `package.lock`. Ein Wechsel ist eine eigene Änderung.
- **Gespeicherte Formate nur erweitern.** Ältere Dateien bleiben lesbar, Unbekanntes bleibt erhalten, Widersprüchliches wird nicht überschrieben.

## Gestaltung

- **Erst das System.** Natives Kontextmenü, Fenstermaterial von macOS, Systemfarben, bekannte Kürzel (⌘, Escape, Pfeiltasten) vor eigenen Lösungen.
- **Ruhig und sofort.** Kurze Übergänge, bei „Bewegung reduzieren“ keine. Zielwerte: unter 200 ms bis zur Eingabe beim erneuten Öffnen, unter 50 ms für die Suche (p95, 500 Apps). Aussagen zum Tempo brauchen eine Messung.
- **Fokus ist Teil der Gestaltung.** Beim Schließen geht er zurück, beim App-Wechsel verschwindet das Panel, Eingabemethoden wie Pinyin behalten ihr Escape.

## App-Icon und Kacheln

- **App-Icon von BloodPad:** vier Varianten, „Bubbly“ oder „Solid“, jeweils Rot oder Bunt. Standard ist Bubbly Rot. Die Wahl ändert nur das Symbol von BloodPad im Dock und Programmumschalter.
- **Kacheln im Raster:** zeigen immer die unveränderten Systemsymbole der Apps. Kein Umfärben, kein Kachelstil, keine Kopplung an das App-Icon.
- Eigene Grafiken, keine kopierten Apple-Assets.

## No-Gos

- **Keine Tests löschen, überspringen oder abschwächen**, damit etwas grün wird.
- **Keine echten Apps verändern, starten oder deinstallieren** und keine echten Einstellungen in Tests. Nur erfundene Bundles und Daten. Ein laufendes BloodPad nicht beenden.
- **Keine privaten System-APIs**, globalen Tastenmonitore oder zusätzlichen Berechtigungen. Kein Systemkürzel ungefragt belegen.
- **Ausgeblendete Apps nie von selbst einblenden**, kein stilles Zurücksetzen beschädigter Einstellungen.
- **Keine erfundene Update-Quelle**, keine automatische Installation: Sparkle lädt und installiert erst nach Zustimmung. Der private EdDSA-Schlüssel bleibt im Schlüsselbund.
- **Keine Zugangsdaten oder privaten Daten** in Code, Logs, Bildern oder Commits.
- **Kein Push, Merge, Release oder Installieren** ohne Enricos Ja für genau diesen Stand.

## Fertig heißt

1. Ein gezielter Test deckt die Änderung ab.
2. `./scripts/verify.sh` endet auf dem sauberen Commit mit 0: native Tests, `blood check`, alle Blood-Tests, Offline-Build.
3. Was nur am Gerät prüfbar ist (Fokus, Trackpad, Dock, VoiceOver, mehrere Bildschirme), steht im Bericht als geprüft oder offen.
