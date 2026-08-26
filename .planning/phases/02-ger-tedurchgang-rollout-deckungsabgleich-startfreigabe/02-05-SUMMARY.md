---
phase: 02-ger-tedurchgang-rollout-deckungsabgleich-startfreigabe
plan: 05
subsystem: hid-protocol
tags: [esphome, esp-idf, usb-hid, eaton, ups_hid, nut, home-assistant, recorder, docs]

requires:
  - phase: 02-ger-tedurchgang-rollout-deckungsabgleich-startfreigabe/02-01
    provides: additiver 0x22-Lesezweig, sensor:battery_charge_low_setting/_delta, vollstaendige Deckungstabelle (132 Zeilen)
  - phase: 02-ger-tedurchgang-rollout-deckungsabgleich-startfreigabe/02-03
    provides: docs/soak-01-recorder-nachweis.md (Methode, SQL-Abfrage, Annahmekriterium)
  - phase: 02-ger-tedurchgang-rollout-deckungsabgleich-startfreigabe/02-04
    provides: HID-01-Geraeteverdikt (0x22 antwortet), Ergebnis der sechs zurueckgestellten Tasks, vierte Beobachtbarkeitsgrenze (NUT/Port 3493)
provides:
  - "0x22-Verdikt in der Deckungstabelle umgesetzt: Zeile bleibt exportiert, kein Code-Rueckbau, kein zweiter Flash -- Komponenten-SHA 6b95b8b452ab bleibt der fuer Tag 0 massgebliche Stand"
  - "docs/nut-variablen-abgleich.md und docs/offene-punkte.md auf Schlussstand gebracht (HID-04), keine Zeile geloescht"
  - "docs/soak-01-recorder-nachweis.md Befund-Abschnitt gefuellt: Konfigurationsbeleg erbracht (purge_keep_days=31), Wirkungsbeleg AUSSTEHEND (Pfadfehler beim Erhebungsversuch), Nachpruefung ca. 2026-08-30 vorgesehen"
  - "SOAK-01 bleibt unerfuellt -- Tag 0 zurueckgestellt, Plan 02-06 wird in dieser Session nicht ausgefuehrt"
affects: [02-06]

tech-stack:
  added: []
  patterns:
    - "sqlite3-Pfadfalle dokumentiert: ein nicht existierender Datenbankpfad wird von sqlite3 stillschweigend als neue leere DB angelegt, 'no such table: states' ist dann ein Artefakt der leeren Neuanlage, kein negativer Befund -- als Warnhinweis direkt im Methode-Abschnitt von docs/soak-01-recorder-nachweis.md verankert, damit kuenftige Leser den Fehler nicht als Messergebnis lesen"
    - "Fazit-statt-Streichung-Konvention konsequent auf docs/offene-punkte.md angewandt: sieben inhaltliche Fazit-Ergaenzungen (Wo wir stehen, offener Befund, M1/M2/M3, usb_recovery-Absatz, Task 8b, Task 9, neue Sektion Geraetedurchgang-Ergebnis), keine Zeile entfernt (Diff: 9 Zeilen entfernt gegen 71 hinzugefuegt)"

key-files:
  created: []
  modified:
    - tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv
    - docs/nut-variablen-abgleich.md
    - docs/offene-punkte.md
    - docs/soak-01-recorder-nachweis.md

key-decisions:
  - "0x22-Verdikt Ausgang A umgesetzt: Report antwortet, additiver Lesezweig aus Plan 02-01 bleibt unveraendert im Code, kein git revert, kein zweiter Flash. Tabellenzeile UPS.PowerSummary.RemainingCapacityLimitSetting/sensor:battery_charge_low_setting bleibt exportiert, Begruendung um das Geraeteergebnis (75 Lesezyklen, raw=20%, kein ESP_ERR_*) ergaenzt."
  - "battery.charge.low aus 'Abgedeckt, Wert identisch' in docs/nut-variablen-abgleich.md entfernt und als eigene Zeile in 'Abgedeckt, Wert weicht ab' einsortiert (D-08) -- Referenz liest 0x22, ESP32 liest 0x08, beide melden 20%: die staerkste vorhandene Gegenprobe zur Registerfrage aus D-05, ausdruecklich als Gegenprobe und nicht als Beweis gemeinsamer Herkunft formuliert."
  - "docs/offene-punkte.md (D-09) auf Schlussstand gebracht: M1 als durchgefallen (VBUS 4,8 V) statt anstehend markiert, M2/M3 als gegenstandslos gekennzeichnet, der usb_recovery:true-Absatz mit Fazit zur Phase-1-Entkopplung (Compile-Zeit-Guard fuer Stufe 3, eigener Schalter stage4_auto_reboot fuer Stufe 4) versehen, Task 8b/9 abgeschlossen -- keine Zeile geloescht, sieben Fazit-Ergaenzungen."
  - "Vierte Beobachtbarkeitsgrenze (NUT-Protokollverkehr auf Port 3493 von keinem Kanal erfasst) aus dem 02-04-Befund als offener Punkt in docs/offene-punkte.md aufgenommen, NICHT geschlossen -- weder Code-Aenderung noch neue Beobachtbarkeit ist Teil dieses Plans; die 'Symmetrie'-Lesart des NUT/HA-Timings bleibt ausdruecklich als Lesart, nicht als belegte Tatsache stehen (Uebernahme aus 02-04-SUMMARY wortgetreu, nicht ueberdehnt)."
  - "KORREKTUR waehrend der Ausfuehrung (Nutzer-Entscheidung nach Ruecksprache): der urspruengliche SOAK-01-Erhebungsversuch lief gegen einen nicht existierenden Datenbankpfad (~/home-assistant_v2.db); sqlite3 legte dort stillschweigend eine leere Datenbank an, 'no such table: states' war ein Methodenfehler-Artefakt, kein Messergebnis. Der Wirkungsbeleg wird deshalb ausdruecklich als AUSSTEHEND dokumentiert, nicht als 'gemessen und zu gering ausgefallen' -- diese Unterscheidung ist der ganze Zweck von docs/soak-01-recorder-nachweis.md. Konfigurationsbeleg (purge_keep_days=31, gesetzt 2026-08-26) ist erbracht."
  - "Tag 0 wird NICHT ausgerufen. Plan 02-06 wird in dieser Session nicht ausgefuehrt -- der User hat sich ausdruecklich fuer 'Zwischenstand festhalten, Tag 0 aufschieben' entschieden statt eine unbelegte Tiefe zu raten. Nachpruefung fuer ca. 2026-08-30 vorgesehen (Arbeitsannahme basierend auf dem unbestaetigten vorherigen purge_keep_days-Wert, kein berechneter Termin)."

patterns-established: []

requirements-completed: [HID-04]  # SOAK-01 bleibt bewusst unmarkiert -- Wirkungsbeleg ausstehend, siehe key-decisions. HID-01/HID-03/SOAK-02 waren durch 02-01/02-04 bereits erledigt.

coverage:
  - id: D1
    description: "0x22-Verdikt (Ausgang A, Report antwortet) in tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv umgesetzt: Zeile bleibt exportiert, Begruendung nennt das Geraeteergebnis; kein Code-Rueckbau, kein zweiter Flash"
    requirement: HID-01
    verification:
      - kind: integration
        ref: "./tests/hid_coverage_test.sh -- Exitcode 0"
        status: pass
      - kind: other
        ref: "git diff --stat -- tests/hid_coverage.py tests/hid_coverage_test.sh (leer)"
        status: pass
    human_judgment: false
  - id: D2
    description: "Deckungspruefer laeuft grün, Firmware kompiliert unveraendert durch (config_hash/build_time identisch zum bereits geflashten Stand 6b95b8b452ab)"
    requirement: HID-03
    verification:
      - kind: integration
        ref: "./tests/hid_coverage_test.sh -- Exitcode 0"
        status: pass
      - kind: integration
        ref: "./build.sh compile eaton-ellipse-eco.yaml -- Exitcode 0, config_hash=0x5c4126fd build_time_str=2026-08-26 13:02:49 +0000"
        status: pass
      - kind: other
        ref: "tools/component-sha.sh -- 6b95b8b452ab, kein -dirty/unknown"
        status: pass
    human_judgment: false
  - id: D3
    description: "docs/nut-variablen-abgleich.md und docs/offene-punkte.md auf Schlussstand gebracht (D-08, D-09): battery.charge.low als Zwei-Report-Vergleich, M1 durchgefallen, usb_recovery:true gegenstandslos, Task 8b/9 abgeschlossen, vierte Beobachtbarkeitsgrenze als offener Punkt -- keine Zeile geloescht"
    requirement: HID-04
    verification:
      - kind: other
        ref: "python3-Pruefskript aus PLAN.md (battery.charge.low-Umzug, geraetedurchgang-befund.md-Verweis, usb_recovery: true bleibt vorhanden) -- 'ok'"
        status: pass
      - kind: other
        ref: "git diff -- docs/offene-punkte.md: 9 Zeilen entfernt, 71 hinzugefuegt (Ergaenzung, keine Streichung); docs/nut-variablen-abgleich.md: 1 entfernt, 10 hinzugefuegt"
        status: pass
      - kind: integration
        ref: "./tests/hid_coverage_test.sh -- weiterhin Exitcode 0"
        status: pass
    human_judgment: false
  - id: D4
    description: "docs/soak-01-recorder-nachweis.md Befund-Abschnitt gefuellt: Konfigurationsbeleg erbracht (purge_keep_days=31), Wirkungsbeleg ausdruecklich als AUSSTEHEND dokumentiert (Pfadfehler, keine Messung), Nachpruefungstermin mit Grundlage benannt"
    requirement: SOAK-01
    verification:
      - kind: manual_procedural
        ref: "Nutzerrueckmeldung nach Ruecksprache mit dem Orchestrator -- purge_keep_days=31 gesetzt 2026-08-26, Abfrageversuch gegen nicht existierenden Pfad gescheitert"
        status: fail
    human_judgment: true
    rationale: "Der Wirkungsbeleg (tatsaechlich gespeicherte Aufbewahrungstiefe) ist backstop-truth aus der Home-Assistant-Instanz des Anwenders. Der Erhebungsversuch in diesem Termin ist an einem falschen Datenbankpfad gescheitert (sqlite3 legte stillschweigend eine leere DB an) und lieferte deshalb keinen gueltigen Wert. SOAK-01 bleibt bewusst NICHT erfuellt -- eine unvermessene Tiefe darf nicht als vermessene durchgehen. status: fail spiegelt die Nutzerentscheidung, den Zwischenstand festzuhalten statt zu raten."
  - id: D5
    description: "Tag 0 zurueckgestellt: Plan 02-06 wird in dieser Session nicht ausgefuehrt, weil sein eigenes must_have einen erfuellten SOAK-01-Nachweis voraussetzt. Dauermitschnitt bleibt unabhaengig davon aktiv."
    verification:
      - kind: other
        ref: "tools/ausfall-dauerlauf.sh status -- Aktivzustand: active (unveraendert seit Plan 02-04)"
        status: pass
    human_judgment: true
    rationale: "Die Entscheidung, Tag 0 aufzuschieben statt eine unbelegte Aufbewahrungstiefe anzunehmen, ist eine explizite Nutzerentscheidung (D-13 aus 02-CONTEXT.md: 'belegt, nicht angenommen'), keine automatisierbare Pruefung."

duration: ~20min
completed: 2026-08-26
status: complete
---

# Phase 2 Plan 5: Gerätedurchgang — 0x22-Verdikt, Deckungsdokumente, SOAK-01-Befund Summary

**Das am Gerät gefällte 0x22-Verdikt ("antwortet") ist in der Deckungstabelle umgesetzt und der Deckungsprüfer läuft grün ohne Codeänderung; `docs/nut-variablen-abgleich.md` und `docs/offene-punkte.md` geben den Schlussstand wieder, keine Zeile gelöscht; der SOAK-01-Erhebungsversuch scheiterte an einem falschen Datenbankpfad und wird ausdrücklich als "ausstehend", nicht als "gemessen und zu gering" dokumentiert — Tag 0 bleibt deshalb zurückgestellt, Plan 02-06 wird nicht ausgeführt.**

## Performance

- **Duration:** ~20 min (inkl. Rücksprache mit dem Orchestrator zur Korrektur der SOAK-01-Befundlage)
- **Completed:** 2026-08-26
- **Tasks:** 3/3 (Aufgabe 3 war `checkpoint:human-action`, mit einer Korrektur der ursprünglichen Nutzerrückmeldung durch den Orchestrator abgeschlossen)
- **Files modified:** 4

## Accomplishments

- **HID-01 in der Deckungstabelle umgesetzt (Ausgang A):** `tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv`, Zeile `sensor:battery_charge_low_setting`, bleibt `exportiert`; Begründung um das Geräteergebnis aus Plan 02-04 ergänzt (75 aufeinanderfolgende Lesezyklen, `raw=20%`, kein `ESP_ERR_*`, Delta zu `0x08` konstant `0%`). Kein Code-Rückbau, kein zweiter Flash — die Komponenten-SHA `6b95b8b452ab` bleibt der für Tag 0 maßgebliche Stand.
- `./tests/hid_coverage_test.sh` läuft grün, `./build.sh compile eaton-ellipse-eco.yaml` kompiliert unverändert durch (identischer `config_hash`/`build_time` wie beim bereits geflashten Stand), `tools/component-sha.sh` bestätigt `6b95b8b452ab` ohne `-dirty`/`unknown`.
- **`docs/nut-variablen-abgleich.md` auf Schlussstand (D-08):** `battery.charge.low` aus „Abgedeckt, Wert identisch" entfernt und als eigene Zeile in „Abgedeckt, Wert weicht ab" einsortiert — Referenz liest `0x22`, ESP32 liest `0x08`, beide melden 20 %. Ausdrücklich als Gegenprobe zur Registerfrage aus D-05 formuliert, nicht als Beweis gemeinsamer Herkunft.
- **`docs/offene-punkte.md` auf Schlussstand (D-09):** M1 als durchgefallen (VBUS 4,8 V, Root-Port nicht stromlos schaltbar) statt anstehend markiert; M2/M3 als gegenstandslos gekennzeichnet; der `usb_recovery: true`-Absatz mit einem Fazit zur Phase-1-Entkopplung versehen (Stufe 3 hinter Compile-Zeit-Guard `UPS_HID_ENABLE_PORT_POWER_CYCLE`, Stufe 4 an eigenem Schalter `stage4_auto_reboot`); Task 8b und Task 9 abgeschlossen; neuer Abschnitt mit Verweis auf `docs/hid-robustheit/geraetedurchgang-befund.md` für die sechs zurückgestellten Geräteprüfungen (ohne Wiederholung der Ergebnisse). Keine Zeile gelöscht — Diff zeigt 9 entfernte gegen 71 hinzugefügte Zeilen.
- **Vierte Beobachtbarkeitsgrenze (NUT/Port 3493) als offener Punkt aufgenommen:** aus dem 02-04-Befund übernommen, die "Symmetrie"-Lesart des NUT/HA-Status-Timings ausdrücklich als Lesart und nicht als belegte Tatsache übertragen — nicht überdehnt, nicht geschlossen, kein Code geändert.
- **SOAK-01-Befund erhoben und korrigiert:** Der ursprüngliche Erhebungsversuch berichtete fälschlich eine Tiefe von scheinbar 0/unzureichenden Tagen; der Orchestrator identifizierte, dass die Abfrage gegen einen nicht existierenden Pfad (`~/home-assistant_v2.db`) lief und `sqlite3` dort stillschweigend eine leere Datenbank anlegte — `no such table: states` war ein Artefakt dieser leeren Neuanlage, kein Messergebnis. `docs/soak-01-recorder-nachweis.md` dokumentiert jetzt: Konfigurationsbeleg **erbracht** (`purge_keep_days=31`, gesetzt 2026-08-26), Wirkungsbeleg **ausstehend** (nicht „gemessen und zu gering"), Annahmekriterium **nicht erfüllt** mit expliziter Unterscheidung zum Sonderfall „Einstellung stimmt, Tiefe fehlt noch", Nachprüfung für ca. 2026-08-30 mit benannter Grundlage (Arbeitsannahme, kein berechneter Termin), plus Fundort-Hinweise für die Nachprüfung (HA OS/Docker/venv-Pfade, `find`-Befehl mit Größenfilter) und ein Warnhinweis zur sqlite3-Pfadfalle im Methode-Abschnitt.
- **Tag 0 zurückgestellt:** explizite Nutzerentscheidung, den Zwischenstand festzuhalten statt eine unbelegte Tiefe anzunehmen. Plan 02-06 wird in dieser Session nicht ausgeführt. Der Dauermitschnitt (`tools/ausfall-dauerlauf.sh status` → `active`) läuft unabhängig davon unverändert weiter.

## Task Commits

1. **Aufgabe 1: Das Verdikt zu Report 0x22 umsetzen** — `1ed5868` (docs) — `tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv`
2. **Aufgabe 2: Schlussstand der beiden Deckungsdokumente (HID-04)** — `ab91933` (docs) — `docs/nut-variablen-abgleich.md`, `docs/offene-punkte.md`
3. **Aufgabe 3: SOAK-01-Befund aus Home Assistant erheben und eintragen** — `3038c2f` (docs) — `docs/soak-01-recorder-nachweis.md` (checkpoint:human-action, mit Orchestrator-Korrektur der ursprünglichen Rückmeldung abgeschlossen)

**Plan metadata:** *(nach diesem Dokument, siehe `<final_commit>`)*

## Files Created/Modified

- `tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv` — Zeile zu `sensor:battery_charge_low_setting` bleibt `exportiert`, Begründung um das Geräteergebnis ergänzt
- `docs/nut-variablen-abgleich.md` — `battery.charge.low` von „Wert identisch" nach „Wert weicht ab" umgezogen (D-08), Kopf mit Fortschreibungsdatum
- `docs/offene-punkte.md` — fünf Stellen mit Fazit versehen (Wo wir stehen, offener Befund, M1–M3, `usb_recovery: true`, Task 8b/9), neue Sektion zum Gerätedurchgang-Ergebnis inkl. vierter Beobachtbarkeitsgrenze — keine Zeile gelöscht
- `docs/soak-01-recorder-nachweis.md` — Befund-Abschnitt gefüllt (Konfigurationsbeleg erbracht, Wirkungsbeleg ausstehend), Methode-Abschnitt um Pfadfallen-Warnhinweis ergänzt

## Decisions Made

- **0x22-Verdikt Ausgang A (Report antwortet):** kein Code-Rückbau, kein zweiter Flash — bereits in `docs/hid-robustheit/geraetedurchgang-befund.md` (Plan 02-04) entschieden, hier nur in der Tabelle nachgezogen.
- **`battery.charge.low` als Zwei-Report-Vergleich statt Identisch-Eintrag (D-08)** — ausdrücklich als Gegenprobe formuliert, nicht als Beweis gemeinsamer Herkunft der beiden Register.
- **Fazit-statt-Streichung durchgehend angewandt (D-09)** — überholte Aussagen in `docs/offene-punkte.md` bekommen ein Fazit, keine wird entfernt.
- **KORREKTUR während der Ausführung:** Nach der ersten menschlichen Rückmeldung zu SOAK-01 identifizierte der Orchestrator, dass der Erhebungsversuch methodisch fehlerhaft war (falscher Datenbankpfad, `sqlite3` legte stillschweigend eine leere DB an). Die SUMMARY und `docs/soak-01-recorder-nachweis.md` dokumentieren deshalb explizit „Wirkungsbeleg ausstehend", nicht „gemessen und zu gering" — diese Unterscheidung ist der gesamte Zweck des Dokuments und darf nicht verwischt werden.
- **Tag 0 nicht ausgerufen, Plan 02-06 nicht ausgeführt** — explizite Nutzerentscheidung (Zwischenstand festhalten statt raten), keine Ausführungsentscheidung dieses Agenten.

## Deviations from Plan

### Auto-fixed Issues

**1. [Rule 1 — Bug] Tippfehler beim ersten Schreiben von `docs/offene-punkte.md` korrigiert**
- **Found during:** Aufgabe 2
- **Issue:** In einem neu eingefügten Satz stand versehentlich `eaten-ellipse-eco.yaml` statt `eaton-ellipse-eco.yaml`.
- **Fix:** Vor dem Commit korrigiert.
- **Files modified:** `docs/offene-punkte.md`
- **Verification:** `grep -n "eaten-ellipse-eco" docs/offene-punkte.md` liefert keinen Treffer mehr.
- **Committed in:** `ab91933` (Teil des Task-Commits, kein separater Commit nötig)

### Plan-Abweichung durch Orchestrator-Korrektur (kein Auto-Fix im Sinne der Deviation-Regeln, sondern eine explizite Zwischenmeldung)

Der ursprünglich vom Plan vorgesehene Ablauf für Aufgabe 3 ging davon aus, dass die Abfrage gegen
die echte Recorder-Datenbank läuft und einen validen Zeitstempel liefert (Sonderfall „Einstellung
stimmt, Tiefe fehlt noch" für den Fall einer zu geringen, aber echten Messung). Tatsächlich lief
der erste Erhebungsversuch gegen einen nicht existierenden Pfad; `sqlite3` erzeugte dort
stillschweigend eine leere Datenbank, wodurch `no such table: states` wie ein negativer Befund
aussah, aber keiner war. Der Orchestrator hat das während der Ausführung erkannt, den Nutzer über
die richtigen Datenbankpfade (HA OS/Docker/venv) informiert und angewiesen, den Befund
entsprechend als „ausstehend" statt als „gemessen und unzureichend" einzutragen — mit Nachprüfung
für ca. 2026-08-30 als Arbeitsannahme. Das ist im Text des Dokuments und dieser SUMMARY
vollständig nachvollzogen; kein Wert wurde geschätzt oder gerundet.

---

**Total deviations:** 1 auto-fixed (Rule 1, kosmetisch) + 1 vom Orchestrator korrigierte Zwischenmeldung (SOAK-01-Erhebungsmethode)
**Impact on plan:** Kein Scope-Creep. Die Korrektur bei Aufgabe 3 hat die Sorgfalt des Dokuments erhöht, nicht verringert — genau die Unterscheidung, die `docs/soak-01-recorder-nachweis.md` seit Plan 02-03 als seinen Zweck benennt, wurde hier eingehalten statt umgangen.

## Issues Encountered

Der SOAK-01-Erhebungsversuch scheiterte an einem falschen Datenbankpfad (siehe oben). Kein
technisches Problem in diesem Repo — die Ursache liegt in der Home-Assistant-Instanz des
Anwenders (unklarer Installationstyp/Pfad). Für die Nachprüfung sind die drei üblichen Pfade
(HA OS/Supervised, Docker, venv) sowie ein `find`-Befehl mit Größenfilter in
`docs/soak-01-recorder-nachweis.md` hinterlegt, damit dieselbe Blockade nicht wiederholt wird.

## User Setup Required

**Teilweise erledigt.** `purge_keep_days` wurde vom Nutzer bereits auf `31` gesetzt
(2026-08-26) — das erfüllt die Konfigurationshälfte von SOAK-01. Für die Wirkungshälfte ist beim
nächsten Zugriff auf die Home-Assistant-Instanz (vorgesehen ca. 2026-08-30) Folgendes nötig:

1. Den echten Pfad der Recorder-Datenbank bestätigen (siehe `docs/soak-01-recorder-nachweis.md`,
   Abschnitt „Nachprüfung" — HA OS/Supervised: `/config/home-assistant_v2.db` über das Add-on
   „Terminal & SSH"; Docker: gemapptes Config-Volume; venv: `~/.homeassistant/`).
2. Die SQL-Abfrage aus dem Abschnitt „Methode" gegen diesen Pfad ausführen (`sql:`-Integration
   oder `sqlite3`-CLI) und Rohergebnis + Uhrzeit zurückmelden.

## Next Phase Readiness

- **Plan 02-06 (Tag 0 ausrufen) wird NICHT ausgeführt.** Sein eigenes `must_have` verlangt, dass
  `docs/soak-01-recorder-nachweis.md` als *erfüllte* Vorbedingung referenziert werden kann — das
  ist derzeit nicht der Fall (`Annahmekriterium erfüllt? → Nein`). Phase 2 bleibt mit 02-06
  ausstehend, bis der Wirkungsbeleg nachgereicht ist.
- Der Dauermitschnitt (D-14) läuft unverändert weiter (`tools/ausfall-dauerlauf.sh status` →
  `active`) — er zeichnet unabhängig vom Tag-0-Zeitpunkt kontinuierlich auf, sodass beim
  Nachtragen von Tag 0 keine Lücke entsteht.
- HID-01, HID-03, HID-04 stehen in `.planning/REQUIREMENTS.md` auf `[x]`. SOAK-01 bleibt bewusst
  `[ ]`. SOAK-02 war bereits durch Plan 02-04 erfüllt.
- Sobald der Wirkungsbeleg vorliegt (Annahmekriterium erfüllt), kann Plan 02-06 direkt gegen den
  bereits laufenden Dauermitschnitt und die bereits feststehende Komponenten-SHA `6b95b8b452ab`
  ausgeführt werden — kein weiterer Flash, keine weitere Firmware-Änderung nötig.

---
*Phase: 02-ger-tedurchgang-rollout-deckungsabgleich-startfreigabe*
*Completed: 2026-08-26*

## Self-Check: PASSED

`.planning/phases/02-ger-tedurchgang-rollout-deckungsabgleich-startfreigabe/02-05-SUMMARY.md`
gefunden. Alle drei Task-Commit-Hashes (`1ed5868`, `ab91933`, `3038c2f`) in der Git-Historie
nachweisbar. Dauermitschnitt zum Zeitpunkt dieser Prüfung weiterhin `active`.
