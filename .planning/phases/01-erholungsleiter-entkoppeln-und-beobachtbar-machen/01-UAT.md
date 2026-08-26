---
status: partial
phase: 01-erholungsleiter-entkoppeln-und-beobachtbar-machen
source: [01-VERIFICATION.md, 01-01..01-04-SUMMARY.md]
started: 2026-08-25T12:00:00.000Z
updated: 2026-08-26T14:48:01+02:00
---

## Current Test

[testing paused — 9 items outstanding]

## Tests

### 1. Stufe 2 (Gerät schließen/neu öffnen) am echten Gerät zwei Anläufe erschöpfen lassen (rund 3-4 Minuten ohne Lesezyklus) und beobachten, ob Stufe 4 (safe_reboot()) im selben Poll anläuft, ohne auf den 30-Minuten-Auslöser zu warten.
expected: Neustart erfolgt rund 3-4 Minuten nach dem letzten erfolgreichen Lesezyklus, nicht erst nach 30 Minuten.
why_human: Zeitliches Zusammenspiel von usb_client_task und Loop-Task ist nur am echten Gerät im echten Ausfall zu belegen (RECOV-02, explizit backstop-truth in 01-01-PLAN.md).
result: pass
reported: "Am 2026-08-25 gegen 14:05 hat ein echter, nicht provozierter Ausfall am Gerät Stufe 4 über den Auslöser `Stufe 2 erschoepft, kein Lesezyklus` gestartet, statt auf den 30-Minuten-Auslauf zu warten. Das gemessene Alter des letzten erfolgreichen Lesezyklus lag bei 247 Sekunden — rund vier statt dreißig Minuten. Einzelheiten in docs/hid-robustheit/ausfall-2026-08-25-bericht.md."

### 2. USV mit frischen Daten in Low-Battery versetzen (z.B. simulierter Netzausfall lange genug); prüfen, dass kein automatischer Neustart ausgelöst wird, solange LB ansteht; danach prüfen, dass reiner Batteriebetrieb ohne LB den Neustart NICHT sperrt.
expected: Automatischer Neustart bleibt aus, solange LB mit frischen Daten gemeldet wird. Reiner Batteriebetrieb ohne LB blockiert Stufe 4 nicht (D-07, bewusste Abweichung von REQUIREMENTS.md-Wortlaut).
why_human: Backstop-truth in 01-01-PLAN.md; erfordert echten Batteriezustand am Gerät.
result: blocked
blocked_by: physical-device
reason: "Erfordert echten Netzausfall am Geraet. Grundlinie: UPS Low Battery = OFF, UPS On Battery = OFF, Battery Charge = 100 %."

### 3. Nach einem ausgelösten automatischen Neustart die Entity 'Letzte Erholung' auslesen.
expected: Stufe, Auslöser und Zustand des letzten Erholungsversuchs stehen nach dem Neustart wieder zur Verfügung (RECOV-04).
why_human: NVS-Persistenz über einen echten Neustart ist nur am Gerät zu prüfen.
result: pass
reported: "Stufe, Auslöser und Zustand des Erholungsversuchs vom 2026-08-25 standen nach dem automatischen Neustart wieder zur Verfügung — Einzelheiten in Abschnitt 2 von docs/hid-robustheit/ausfall-2026-08-25-bericht.md. Der Beleg im Gerät selbst ist seit dem Abend des 25.08. durch zwei provozierte Neustarts überschrieben (siehe Bericht Abschnitt 5); er existiert nur noch im Rohmitschnitt und in dieser Grundlinie."

### 4. Mehrere Ausfälle in Folge provozieren (oder über einen längeren Zeitraum beobachten) und die Neustart-Zähler im NVS/HA verfolgen.
expected: Automatische Neustarts bleiben auf 2 je Ausfall und 3 je 24 Stunden begrenzt, auch mit dem schnelleren Auslöser (RECOV-05).
why_human: RebootBudget-Ratenbegrenzung ist nur über echte, wiederholte Ausfälle am Gerät zu belegen.
result: blocked
blocked_by: physical-device
reason: "Erfordert wiederholte echte Ausfaelle ueber 24 h. Grundlinie: USB Recovery Reboots = 0, USB Recovery Cycles = 0."

### 5. Am Gerät gezielt eine Stufe scheitern lassen (z.B. USB trennen) und beobachten, welcher der drei neuen Zähler (Erholungsfehler Stufe 1/2/4) steigt.
expected: Genau der Zähler der betroffenen Stufe steigt; die anderen bleiben unverändert. Ein erfolgreicher Lesezyklus danach setzt keinen der drei Zähler zurück (DIAG-01).
why_human: Backstop-truth in 01-02-PLAN.md; Verhalten ist nur am echten USB-Gerät beobachtbar.
result: blocked
blocked_by: physical-device
reason: "Teilbeleg erbracht: der Erholungsvorgang vom 2026-08-25 hat stattgefunden und die Zähler haben ihn geführt (docs/hid-robustheit/ausfall-2026-08-25-bericht.md Abschnitt 2). Nicht belegt ist die Trennschärfe — welcher der drei Zähler einzeln steigt —, weil der Stufe-4-Neustart die Laufzeitzähler auf 0 zurücksetzt; das ist so gewollt und im Bericht unter den Grenzen der Aussagekraft aufgeführt."

### 6. Nach einem beobachteten Abbruch einer Erholungsstufe die Entity 'Letzter Erholungsgrund' mit dem tatsächlichen Log-Grund vergleichen.
expected: Der veröffentlichte Fehlergrund entspricht dem Grund des letzten tatsächlich abgebrochenen Erholungsanlaufs (DIAG-02).
why_human: Backstop-truth in 01-02-PLAN.md; Zuordnung ist nur am Gerät im echten Fehlerfall zu prüfen.
result: blocked
blocked_by: physical-device
reason: "Teilbeleg erbracht: der Auslösegrund des Erholungsversuchs vom 2026-08-25 ist über den NVS-String `Letzte Erholung` belegt (docs/hid-robustheit/ausfall-2026-08-25-bericht.md Abschnitt 2). Nicht belegt ist der Abgleich gegen die Log-Zeile des Abbruchs, weil `Letzter Erholungsgrund` nach dem Neustart auf `none` steht — die Entity ist eigens dafür da, den *nächsten* Abbruch zu tragen, nicht diesen bereits erledigten Neustart."

### 7. Einen bewussten Neustart (safe_reboot() über Stufe 4 oder manuell) auslösen und danach einen Watchdog-/Panik-Neustart provozieren (z.B. über einen bekannten Fehlerpfad); die Entity 'Reset Reason' beider Fälle vergleichen.
expected: Die Reset-Grund-Entity meldet nach einem bewussten safe_reboot() einen anderen Wert als nach einem Watchdog- oder Panik-Neustart (DIAG-04).
why_human: esp_reset_reason()-Verhalten ist nur am echten Chip zu beobachten; docs/hid-robustheit.md § 11 Punkt 1 hält zudem fest, dass die Feinunterscheidung Task-Watchdog/Panik nur *abgeleitet*, nicht belegt ist.
result: blocked
blocked_by: release-build
reason: "Teilbeleg erbracht: die Entity unterscheidet zwei verschiedene bewusste Neustartursachen -- nach dem OTA-Flash 'software via esp_restart', nach dem Restart-Knopf 'Reboot request from web_server'. Die Watchdog-/Panik-Seite laesst sich ohne einen Build mit gezieltem Fehlerpfad nicht provozieren; die Feinunterscheidung bleibt damit wie in docs/hid-robustheit.md § 11 Punkt 1 vermerkt abgeleitet, nicht belegt."

### 8. Heap Free/Max Block/Min Free/Fragmentation/Loop Time über mehrere Tage in HA beobachten.
expected: Ein Verlauf ist erkennbar, an dem eine schleichende Verschlechterung vor einem Ausfall sichtbar würde (DIAG-05).
why_human: Erfordert Verlaufsdaten über Tage am produktiven Gerät; keine Momentaufnahme kann das belegen.
result: blocked
blocked_by: prior-phase
reason: "Braucht Verlaufsdaten ueber Tage, gehoert fachlich zu SOAK-01 in Phase 2. Grundlinie am 2026-08-25 erhoben: Loop Time schwankt zwischen 986 und 1838 ms ohne Trend (Watchdog 5 s), Heap Free 294876 B, Heap Min Free 285608 B, Heap Max Block 253952 B, Heap Fragmentation 15,3 %. Alle fuenf Kennzahlen werden bedient."

### 9. In Home Assistant prüfen, ob die numerischen Diagnose-Entities (recovery_errors_stage1/2/4, usb_recovery_cycles, usb_recovery_reboots, die fünf debug:-Heap-/Loop-Kennzahlen) tatsächlich in die Langzeitstatistik (Recorder/Statistics) aufgenommen werden und den Standard-Purge überdauern.
expected: Alle genannten Entities erscheinen im HA-Statistics-Panel und werden nicht durch den Recorder-Purge gelöscht (DIAG-06). Hinweis: SOAK-01 (Phase 2) muss zusätzlich die Recorder-Aufbewahrung auf ≥14 Tage prüfen.
why_human: HA-seitige Übernahme in die Langzeitstatistik ist von der Firmware-Seite aus nicht prüfbar; nur `state_class` in der YAML ist code-seitig belegbar (bereits durch tests/diagnose_entities_test.sh getan).
result: skipped
reason: "Ausserhalb des Projektumfangs -- der Anwender ueberwacht laufend selbst; die HA-Langzeitstatistik ist ausdruecklich nicht Teil dieses Projekts (Entscheidung 2026-08-25). Kein Gap, kein Fixplan."

### 10. SNTP absichtlich nicht synchronisieren lassen (z.B. kurz nach dem Boot) und die Entity 'Letzter erfolgreicher Lesezyklus' beobachten; danach erneut prüfen, bevor überhaupt ein erster Lesezyklus stattgefunden hat.
expected: Die Entity bleibt leer (kein erfundener Zeitpunkt), solange SNTP nicht synchron ist oder noch nie erfolgreich gelesen wurde.
why_human: Backstop-truth in 01-03-PLAN.md; Zeitquellen-Zustand ist nur am Gerät zu beobachten.
result: blocked
blocked_by: physical-device
reason: "Nur die Positivhaelfte belegt: die Entity meldet einen echten, aus einem tatsaechlichen Lesezyklus abgeleiteten Zeitpunkt, keinen erfundenen (13:20:32 bei Boot 13:20:19). Die Negativhaelfte (bleibt leer, solange SNTP nicht synchron ist) ist per Warmstart nicht erreichbar: der ESP32 haelt die RTC ueber esp_restart, SNTP ist sofort gueltig. Sie braucht einen Kaltstart, also ein echtes Trennen der Stromversorgung. Hinweis: die beobachteten Zeitstempel liegen scheinbar in der Zukunft -- das ist die bereits dokumentierte float32-Quantisierung von 128 s (docs/hid-robustheit.md § 11), kein Fehler."

### 11. Nach einem echten OTA-Flash das Boot-Log auf die Zeile 'Component SHA: ...' prüfen und mit der SHA vergleichen, die build.sh beim Bauen ermittelt hat.
expected: Das Gerät meldet im Boot-Log dieselbe Komponenten-SHA, die der Build gesetzt hat; upload.sh bestätigt dies mit Exitcode 0 (PROV-01, PROV-02). Ein stiller Rollback würde über zwei unabhängige Merkmale (Bauzeit + SHA) auffallen.
why_human: Backstop-truth in 01-04-PLAN.md; ein echter ./upload.sh-Lauf gegen das Gerät ist ausdrücklich Phase 2 vorbehalten (Plan-<human-check>) und wurde in dieser Phase bewusst nicht durchgeführt.
result: pass
reported: "Erstlauf scheiterte mit Exitcode 4 (UNENTSCHIEDEN) statt 0 -- die 'Component SHA:'-Zeile kann auf dem API-Logweg strukturell nie ankommen. Nach dem Fix in a9f2223 (SHA-Beleg ueber die Entity 'Komponenten-SHA') endet ./upload.sh eaton-ellipse-eco.yaml am echten Geraet mit Exitcode 0: 'OK: Das Geraet faehrt den soeben gebauten Stand (2026-08-25 11:19:46 +0000, f54bb6535670). SHA-Beleg aus: Entity Komponenten-SHA. Zusaetzlich bestaetigt: Boot seems successful.' Beide Merkmale (Bauzeit + SHA) greifen damit wieder."

### 12. In Home Assistant die Entity 'Komponenten-SHA' aufrufen und mit dem tatsächlich geflashten Codestand vergleichen.
expected: Die laufende Komponenten-SHA ist als HA-Entity sichtbar und lässt den späteren 14-Tage-Nachweis eindeutig einem Codestand zuordnen (PROV-03).
why_human: Backstop-truth in 01-04-PLAN.md; Sichtbarkeit in HA ist nur am laufenden Gerät zu prüfen — kein Gerät wurde in dieser Phase angefasst.
result: pass
reported: "text_sensor/Komponenten-SHA meldet f54bb6535670, identisch mit der von build.sh gesetzten Komponenten-SHA f54bb6535670 des geflashten Builds (Bauzeit 2026-08-25 11:19:46 +0000). Ueber /events als Entity sichtbar."

## Summary

total: 12
passed: 4
issues: 0
pending: 0
skipped: 1
blocked: 7

## Gaps

- gap_id: G-01-11
  truth: "Das Geraet meldet im Boot-Log dieselbe Komponenten-SHA, die der Build gesetzt hat; upload.sh bestaetigt dies mit Exitcode 0 (PROV-01, PROV-02)."
  status: resolved
  resolved_by: "a9f2223 (Direktfix statt Gap-Plan, auf Wunsch des Anwenders)"
  resolved_at: 2026-08-25
  reason: "User reported: ./upload.sh endete mit Exitcode 4 (UNENTSCHIEDEN) statt 0 -- Bauzeit stimmt, aber keine 'Component SHA:'-Zeile im Zeitfenster."
  severity: major
  test: 11
  root_cause: "upload.sh sucht die 'Component SHA:'-Zeile im Log, das es per './build.sh logs' ueber die ESPHome-API holt. Diese Zeile ist aber eine on_boot-Automation (logger.log, priority 600) und feuert, bevor Ethernet und API oben sind -- zum Bootzeitpunkt existiert noch kein API-Log-Client. Was der Client stattdessen sieht, ist ein bei jedem Verbindungsaufbau neu ausgefuehrtes dump_config(); belegt am 2026-08-25: './build.sh logs' OHNE jeden Neustart lieferte um 11:28:10 UTC erneut das vollstaendige Banner samt [C]-Konfigzeilen, obwohl das Geraet seit 11:20 UTC durchlief. dump_config() enthaelt keine on_boot-Aktionen. Die SHA-Zeile kann auf diesem Weg also grundsaetzlich nie ankommen -- Exitcode 0 ist strukturell unerreichbar, LOG_SECONDS zu erhoehen hilft nicht. Die Bauzeit-Haelfte des Rollback-Schutzes bleibt gueltig: dump_config() meldet die Bauzeit des TATSAECHLICH laufenden Images, ein still zurueckgerolltes Image wuerde seine eigene aeltere Bauzeit nennen."
  artifacts:
    - path: "upload.sh"
      issue: "Prueft die Komponenten-SHA gegen ein API-Log, das die on_boot-Zeile prinzipiell nicht enthalten kann; meldet den Fehlschlag als 'Fenster zu kurz' und legt damit eine falsche Faehrte."
    - path: "eaton-ellipse-eco.yaml"
      issue: "on_boot/priority 600 logger.log 'Component SHA: ...' laeuft vor dem Netzwerk -- die Zeile erreicht nur die serielle Konsole, nicht die API."
  missing:
    - "SHA-Gegenpruefung auf die bereits vorhandene und belegt korrekte Entity 'Komponenten-SHA' umstellen (text_sensor, ueber API/web_server abfragbar, meldete f54bb6535670 == Build-SHA) statt auf die Boot-Log-Zeile."
    - "Alternativ die SHA zusaetzlich in dump_config() ausgeben, damit sie bei jedem Log-Verbindungsaufbau erscheint."
    - "Die irrefuehrende Diagnose in der UNENTSCHIEDEN-Meldung korrigieren: 'Fenster zu kurz (LOG_SECONDS erhoehen)' trifft hier nicht zu."
  debug_session: ""

## Deferred Follow-Ups

- test: 9
  idea: "HA-Langzeitstatistik/Recorder-Aufnahme der Diagnose-Entities -- ausserhalb des Projektumfangs, Anwender ueberwacht laufend selbst."
  deferred_at: 2026-08-25
