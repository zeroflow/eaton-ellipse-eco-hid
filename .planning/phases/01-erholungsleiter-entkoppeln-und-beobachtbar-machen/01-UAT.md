---
status: testing
phase: 01-erholungsleiter-entkoppeln-und-beobachtbar-machen
source: [01-VERIFICATION.md]
started: 2026-08-25T12:00:00.000Z
updated: 2026-08-25T12:00:00.000Z
---

## Current Test

number: 1
name: Stufe 2 (Gerät schließen/neu öffnen) am echten Gerät zwei Anläufe erschöpfen lassen (rund 3-4 Minuten ohne Lesezyklus) und beobachten, ob Stufe 4 (safe_reboot()) im selben Poll anläuft, ohne auf den 30-Minuten-Auslöser zu warten.
expected: |
  Neustart erfolgt rund 3-4 Minuten nach dem letzten erfolgreichen Lesezyklus, nicht erst nach 30 Minuten.
awaiting: user response

## Tests

### 1. Stufe 2 (Gerät schließen/neu öffnen) am echten Gerät zwei Anläufe erschöpfen lassen (rund 3-4 Minuten ohne Lesezyklus) und beobachten, ob Stufe 4 (safe_reboot()) im selben Poll anläuft, ohne auf den 30-Minuten-Auslöser zu warten.
expected: Neustart erfolgt rund 3-4 Minuten nach dem letzten erfolgreichen Lesezyklus, nicht erst nach 30 Minuten.
why_human: Zeitliches Zusammenspiel von usb_client_task und Loop-Task ist nur am echten Gerät im echten Ausfall zu belegen (RECOV-02, explizit backstop-truth in 01-01-PLAN.md).
result: [pending]

### 2. USV mit frischen Daten in Low-Battery versetzen (z.B. simulierter Netzausfall lange genug); prüfen, dass kein automatischer Neustart ausgelöst wird, solange LB ansteht; danach prüfen, dass reiner Batteriebetrieb ohne LB den Neustart NICHT sperrt.
expected: Automatischer Neustart bleibt aus, solange LB mit frischen Daten gemeldet wird. Reiner Batteriebetrieb ohne LB blockiert Stufe 4 nicht (D-07, bewusste Abweichung von REQUIREMENTS.md-Wortlaut).
why_human: Backstop-truth in 01-01-PLAN.md; erfordert echten Batteriezustand am Gerät.
result: [pending]

### 3. Nach einem ausgelösten automatischen Neustart die Entity 'Letzte Erholung' auslesen.
expected: Stufe, Auslöser und Zustand des letzten Erholungsversuchs stehen nach dem Neustart wieder zur Verfügung (RECOV-04).
why_human: NVS-Persistenz über einen echten Neustart ist nur am Gerät zu prüfen.
result: [pending]

### 4. Mehrere Ausfälle in Folge provozieren (oder über einen längeren Zeitraum beobachten) und die Neustart-Zähler im NVS/HA verfolgen.
expected: Automatische Neustarts bleiben auf 2 je Ausfall und 3 je 24 Stunden begrenzt, auch mit dem schnelleren Auslöser (RECOV-05).
why_human: RebootBudget-Ratenbegrenzung ist nur über echte, wiederholte Ausfälle am Gerät zu belegen.
result: [pending]

### 5. Am Gerät gezielt eine Stufe scheitern lassen (z.B. USB trennen) und beobachten, welcher der drei neuen Zähler (Erholungsfehler Stufe 1/2/4) steigt.
expected: Genau der Zähler der betroffenen Stufe steigt; die anderen bleiben unverändert. Ein erfolgreicher Lesezyklus danach setzt keinen der drei Zähler zurück (DIAG-01).
why_human: Backstop-truth in 01-02-PLAN.md; Verhalten ist nur am echten USB-Gerät beobachtbar.
result: [pending]

### 6. Nach einem beobachteten Abbruch einer Erholungsstufe die Entity 'Letzter Erholungsgrund' mit dem tatsächlichen Log-Grund vergleichen.
expected: Der veröffentlichte Fehlergrund entspricht dem Grund des letzten tatsächlich abgebrochenen Erholungsanlaufs (DIAG-02).
why_human: Backstop-truth in 01-02-PLAN.md; Zuordnung ist nur am Gerät im echten Fehlerfall zu prüfen.
result: [pending]

### 7. Einen bewussten Neustart (safe_reboot() über Stufe 4 oder manuell) auslösen und danach einen Watchdog-/Panik-Neustart provozieren (z.B. über einen bekannten Fehlerpfad); die Entity 'Reset Reason' beider Fälle vergleichen.
expected: Die Reset-Grund-Entity meldet nach einem bewussten safe_reboot() einen anderen Wert als nach einem Watchdog- oder Panik-Neustart (DIAG-04).
why_human: esp_reset_reason()-Verhalten ist nur am echten Chip zu beobachten; docs/hid-robustheit.md § 11 Punkt 1 hält zudem fest, dass die Feinunterscheidung Task-Watchdog/Panik nur *abgeleitet*, nicht belegt ist.
result: [pending]

### 8. Heap Free/Max Block/Min Free/Fragmentation/Loop Time über mehrere Tage in HA beobachten.
expected: Ein Verlauf ist erkennbar, an dem eine schleichende Verschlechterung vor einem Ausfall sichtbar würde (DIAG-05).
why_human: Erfordert Verlaufsdaten über Tage am produktiven Gerät; keine Momentaufnahme kann das belegen.
result: [pending]

### 9. In Home Assistant prüfen, ob die numerischen Diagnose-Entities (recovery_errors_stage1/2/4, usb_recovery_cycles, usb_recovery_reboots, die fünf debug:-Heap-/Loop-Kennzahlen) tatsächlich in die Langzeitstatistik (Recorder/Statistics) aufgenommen werden und den Standard-Purge überdauern.
expected: Alle genannten Entities erscheinen im HA-Statistics-Panel und werden nicht durch den Recorder-Purge gelöscht (DIAG-06). Hinweis: SOAK-01 (Phase 2) muss zusätzlich die Recorder-Aufbewahrung auf ≥14 Tage prüfen.
why_human: HA-seitige Übernahme in die Langzeitstatistik ist von der Firmware-Seite aus nicht prüfbar; nur `state_class` in der YAML ist code-seitig belegbar (bereits durch tests/diagnose_entities_test.sh getan).
result: [pending]

### 10. SNTP absichtlich nicht synchronisieren lassen (z.B. kurz nach dem Boot) und die Entity 'Letzter erfolgreicher Lesezyklus' beobachten; danach erneut prüfen, bevor überhaupt ein erster Lesezyklus stattgefunden hat.
expected: Die Entity bleibt leer (kein erfundener Zeitpunkt), solange SNTP nicht synchron ist oder noch nie erfolgreich gelesen wurde.
why_human: Backstop-truth in 01-03-PLAN.md; Zeitquellen-Zustand ist nur am Gerät zu beobachten.
result: [pending]

### 11. Nach einem echten OTA-Flash das Boot-Log auf die Zeile 'Component SHA: ...' prüfen und mit der SHA vergleichen, die build.sh beim Bauen ermittelt hat.
expected: Das Gerät meldet im Boot-Log dieselbe Komponenten-SHA, die der Build gesetzt hat; upload.sh bestätigt dies mit Exitcode 0 (PROV-01, PROV-02). Ein stiller Rollback würde über zwei unabhängige Merkmale (Bauzeit + SHA) auffallen.
why_human: Backstop-truth in 01-04-PLAN.md; ein echter ./upload.sh-Lauf gegen das Gerät ist ausdrücklich Phase 2 vorbehalten (Plan-<human-check>) und wurde in dieser Phase bewusst nicht durchgeführt.
result: [pending]

### 12. In Home Assistant die Entity 'Komponenten-SHA' aufrufen und mit dem tatsächlich geflashten Codestand vergleichen.
expected: Die laufende Komponenten-SHA ist als HA-Entity sichtbar und lässt den späteren 14-Tage-Nachweis eindeutig einem Codestand zuordnen (PROV-03).
why_human: Backstop-truth in 01-04-PLAN.md; Sichtbarkeit in HA ist nur am laufenden Gerät zu prüfen — kein Gerät wurde in dieser Phase angefasst.
result: [pending]

## Summary

total: 12
passed: 0
issues: 0
pending: 12
skipped: 0
blocked: 0

## Gaps
