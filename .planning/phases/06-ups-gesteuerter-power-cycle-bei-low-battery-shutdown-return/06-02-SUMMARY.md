---
phase: 06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return
plan: 02
subsystem: firmware-ups_hid
tags: [shutdown.return, usb-hid, eaton, esphome, nvs, power-cycle]

requires:
  - phase: 06-01
    provides: "E-01-Entscheidung (Variante pause) und Deskriptor-Beleg fuer DelayBeforeShutdown/DelayBeforeStartup"
provides:
  - "shutdown_return.h: geraetefreie Berechnung der shutdown_return-Report-Werte (E-01-Variante pause), Host-getestet"
  - "UpsHidComponent::shutdown_return()/shutdown_return_cancel(): manuelle HA-Tasten fuer Power-Cycle starten/abbrechen, mit Sperren (P-02/P-03/D-05) und sofortigem Readback (R7)"
  - "Rohwert-Readback von 0x09/0x0A mit Gueltigkeitsmarken (D-03), kein NUT-Vorgabe-Ersatz mehr"
  - "Delay-Numbers (shutdown/start/reboot) als ESP-lokale NVS-Sollwerte ohne Schreibzugriff auf die USV (D-01/D-02, F-07-Falle geschlossen)"
affects: [06-03, 06-04, 06-05, 06-06, 06-07]

actuals:
  tokens: 17993
  tasks: 3
  commits: 6
  plan_head_before: dd5f910b671e00b8e60a6a41c30907a2e6a1f890

tech-stack:
  added: []
  patterns:
    - "Geraetefreie Berechnungslogik in einem reinen Header ohne ESPHome-Abhaengigkeit (shutdown_return.h), separat host-getestet (tests/shutdown_return_host_test.sh) -- Muster fuer kuenftige reine Logik in ups_hid"
    - "ESP-lokale NVS-Sollwerte ueber make_entity_preference<T>() fuer Number-Entities, die frueher direkt in ein Geraet schrieben (control_number.cpp)"

key-files:
  created:
    - esphome-components/components/ups_hid/shutdown_return.h
    - tests/shutdown_return_host_test.cpp
    - tests/shutdown_return_host_test.sh
    - tests/shutdown_return_test.sh
  modified:
    - esphome-components/components/ups_hid/constants_ups.h
    - esphome-components/components/ups_hid/data_config.h
    - esphome-components/components/ups_hid/protocol_eaton.h
    - esphome-components/components/ups_hid/protocol_eaton.cpp
    - esphome-components/components/ups_hid/ups_hid.h
    - esphome-components/components/ups_hid/ups_hid.cpp
    - esphome-components/components/ups_hid/button.py
    - esphome-components/components/ups_hid/control_button.h
    - esphome-components/components/ups_hid/control_button.cpp
    - esphome-components/components/ups_hid/control_number.h
    - esphome-components/components/ups_hid/control_number.cpp
    - esphome-components/components/ups_hid/number.py
    - eaton-ellipse-eco.yaml

key-decisions:
  - "E-01-Variante 'pause' aus 06-01 in shutdown_return_vorgaben::VARIANTE eingetragen: 0x0A = Shutdown Delay + Start Delay, START_DELAY_SEC = 30 (D-01-Vorgabe unveraendert)"
  - "restore_value-Vorgabe (true) wird in number.py's Validator gesetzt statt als Schema-Default, damit battery_charge_low den Schluessel nicht sieht und der Riegel gegen restore_value/initial_value auf diesem Typ scharf bleibt"
  - "shutdown_return_readback_() klemmt einen ausserhalb des erwarteten Bereichs liegenden Rohwert nicht auf -1, sondern laesst den zuletzt gueltigen Wert stehen -- ein einzelner fehlerhafter Readback soll keinen falschen 'kein Countdown'-Zustand erzeugen"

patterns-established:
  - "Locks vor Berechnung, Schreiben vor Readback, Readback in Erfolgs- UND Fehlerfall: Reihenfolge fuer jede zukuenftige USV-Schreibaktion mit Sperrlogik (06-04 Automatik baut darauf auf)"

requirements-completed: [R1, R6, R7, R8]

coverage:
  - id: D1
    description: "Ein Druck auf 'USV Power-Cycle starten' schreibt DelayBeforeStartup (0x0A) vor DelayBeforeShutdown (0x09) mit den E-01-Werten (Variante pause)"
    requirement: "R1"
    verification:
      - kind: other
        ref: "tests/shutdown_return_host_test.sh (Berechnung), tests/shutdown_return_test.sh Pruefung (b)/(h) (Reihenfolge im Code)"
        status: pass
      - kind: other
        ref: "./build.sh compile eaton-ellipse-eco.yaml -- Successfully compiled program."
        status: pass
    human_judgment: false
  - id: D2
    description: "Ein Druck auf 'USV Power-Cycle abbrechen' schreibt -1 auf 0x09 und 0x0A, lehnt bei ausgeschaltetem Ausgang ab (P-07)"
    requirement: "R6"
    verification:
      - kind: other
        ref: "tests/shutdown_return_test.sh Pruefung (i)"
        status: pass
    human_judgment: false
  - id: D3
    description: "shutdown_return schreibt nur bei frischen Daten, unterstuetztem Protokoll und ohne bereits laufenden Countdown (D-05/P-02/P-03)"
    verification:
      - kind: other
        ref: "tests/shutdown_return_test.sh Pruefung (h)"
        status: pass
    human_judgment: false
  - id: D4
    description: "Readback von 0x09/0x0A ist Rohwert mit Gueltigkeitsmarke, keine NUT-Vorgabe-Ersetzung mehr; Sensoren zeigen den Rohwert inkl. -1 (D-03/P-13)"
    verification:
      - kind: other
        ref: "tests/shutdown_return_test.sh Pruefung (g)"
        status: pass
    human_judgment: false
  - id: D5
    description: "Nach shutdown_return/Cancel steht der sofortige Readback von 0x09/0x0A im Log (R7)"
    requirement: "R7"
    verification: []
    human_judgment: true
    rationale: "shutdown_return_readback_() wird im Code nachweislich nach jedem Schreibversuch aufgerufen und loggt ESP_LOGI; ob die Log-Zeile am echten Geraet tatsaechlich so erscheint, ist erst am Geraet zu pruefen (Plan 06-06/06-07 Geraetetests T1/T2)."
  - id: D6
    description: "Delay-Numbers (shutdown/start/reboot) sind ESP-lokale NVS-Sollwerte, schreiben nicht mehr in die USV; der Readback ueberschreibt sie nicht mehr (D-01/D-02/P-10, F-07-Falle geschlossen)"
    requirement: "R8"
    verification:
      - kind: other
        ref: "tests/shutdown_return_test.sh Pruefung (m)/(n)/(o)"
        status: pass
      - kind: other
        ref: "./build.sh config eaton-ellipse-eco.yaml zeigt restore_value: true, initial_value: 60.0 fuer 'Shutdown Delay'"
        status: pass
    human_judgment: false
  - id: D7
    description: "shutdown_return/Cancel sind nur fuer Protokolle mit supports_shutdown_return() aktiv (heute nur Eaton); APC/CyberPower/Generic HID bleiben aussen vor (P-03)"
    verification:
      - kind: other
        ref: "grep 'supports_shutdown_return() const override' protocol_eaton.h=1, protocol_apc.h/protocol_cyberpower.h/protocol_generic.h=0"
        status: pass
    human_judgment: false

duration: ~20min
completed: 2026-09-16
status: complete
---

# Phase 6 Plan 2: shutdown_return, Cancel und ESP-lokale Delay-Numbers Summary

**Zwei neue HA-Tasten ("USV Power-Cycle starten"/"abbrechen") durchstochen bis zum Eaton-HID-SET_REPORT mit Reihenfolge-Sperren, Rohwert-Readback statt NUT-Vorgabe-Ersatz, und die Delay-Numbers als ESP-lokale NVS-Sollwerte ohne Schreibzugriff auf die USV -- die F-07-Falle ist geschlossen.**

## Performance

- **Duration:** ~20 min
- **Started:** 2026-09-16T18:58:00Z (geschaetzt, kein expliziter Zeitstempel zu Sitzungsbeginn erfasst)
- **Completed:** 2026-09-16T19:18:15Z
- **Tasks:** 3
- **Files modified:** 17 (4 neu im Eltern-Repo, 13 veraendert im Kind-Repo)

## Accomplishments
- `shutdown_return.h` (neu, Kind-Repo): reine, geraetefreie Berechnung der shutdown_return-Report-Werte nach der E-01-Variante "pause" (0x0A = Shutdown Delay + Start Delay), Host-getestet ohne Docker/Geraet
- `UpsHidComponent::shutdown_return()` schreibt DelayBeforeStartup (0x0A) vor DelayBeforeShutdown (0x09) -- R1 belegt durch statischen Test und Compile; Sperren vor der Berechnung: Protokollunterstuetzung (P-03), Datenfrische (P-02), kein bereits laufender Countdown (D-05)
- `UpsHidComponent::shutdown_return_cancel()` schreibt -1 auf beide Reports (0x09 zuerst), lehnt ab, wenn der Ausgang bereits aus ist und auf das Wiedereinschalten wartet (P-07/R6)
- `EatonProtocol::read_delay_countdowns()` plus `shutdown_return_readback_()`: sofortiger Readback und Log nach jeder Aktion (R7), ohne den naechsten 10-s-Poll abzuwarten
- Delay-Parser (`parse_delay_shutdown_report()`/`parse_delay_start_report()`) liefern den Rohwert inkl. -1 statt der frueheren NUT-Treibervorgaben 20/30 s (D-03/F-06); neue Gueltigkeitsmarken `delay_shutdown_valid`/`delay_start_valid` (P-02)
- Zwei neue HA-Tasten in `eaton-ellipse-eco.yaml`: "USV Power-Cycle starten" (`power_action: shutdown_return`) und "USV Power-Cycle abbrechen" (`power_action: cancel`), beide `entity_category: config`
- Die Numbers "Shutdown Delay"/"Start Delay"/`reboot` sind seit dieser Aufgabe ESP-lokale Sollwerte im NVS (`make_entity_preference<float>()`), schreiben bei Aenderung nicht mehr in die USV -- die F-07-Falle (ein blosser HA-Slider-Zug startete frueher einen Countdown) ist geschlossen; nur die beiden neuen Tasten und die Automatik (06-04) schreiben noch
- Neues statisches Testskript `tests/shutdown_return_test.sh` mit 15 Pruefungen (a)-(o) gegen den Quelltext beider Repos, plus `tests/shutdown_return_host_test.{cpp,sh}` fuer die reine Logik

## Task Commits

Each task was committed atomically, getrennt nach Repo (Kind-Repo `esphome-components/`, Zweig `fix/hid-robustheit`; Eltern-Repo dieser Zweig):

1. **Aufgabe 1: Manuelles shutdown_return durchstechen**
   - Kind-Repo: `77f5cd4` (feat) -- shutdown_return.h, constants_ups.h, ups_hid.h/.cpp, button.py, control_button.h/.cpp
   - Eltern-Repo: `7809fce` (feat) -- YAML-Taste "starten", Host-Test, statischer Test (a)-(f)
2. **Aufgabe 2: Readback als Rohwert, Sperren, Cancel-Taste**
   - Kind-Repo: `fc21002` (feat) -- protocol_eaton.h/.cpp, data_config.h, constants_ups.h, ups_hid.h/.cpp, button.py, control_button.cpp
   - Eltern-Repo: `1be4053` (feat) -- YAML-Taste "abbrechen", statischer Test (g)-(l)
3. **Aufgabe 3: Delay-Numbers als ESP-lokale NVS-Sollwerte**
   - Kind-Repo: `3a53317` (feat) -- control_number.h/.cpp, number.py, ups_hid.cpp
   - Eltern-Repo: `ad65dfe` (test) -- YAML-Kommentar, statischer Test (m)-(o)

_Kein TDD-Gate-Modus aktiv (`workflow.tdd_mode` nicht gesetzt) -- Aufgabe 1/2 trugen `tdd="true"`, RED/GREEN wurden im selben Feature-Commit gefuehrt statt als getrennte `test(06):`/`feat(06):`-Commits, wie es die Plan-eigene Commit-Vorgabe fuer diesen Plan vorschreibt._

## Files Created/Modified
- `esphome-components/components/ups_hid/shutdown_return.h` - geraetefreie Berechnung, Ausloeser-Marken, Vorgaben (E-01)
- `esphome-components/components/ups_hid/constants_ups.h` - `namespace power` (Aktionsnamen), alte Eaton-Vorgabekonstanten entfernt
- `esphome-components/components/ups_hid/data_config.h` - `delay_shutdown_valid`/`delay_start_valid`
- `esphome-components/components/ups_hid/protocol_eaton.h/.cpp` - `read_delay_countdowns()`, `supports_shutdown_return()`, Rohwert-Parser
- `esphome-components/components/ups_hid/ups_hid.h/.cpp` - `shutdown_return()`, `shutdown_return_cancel()`, Sollwert-Setter/-Getter, Readback, Sensorklassifizierung
- `esphome-components/components/ups_hid/button.py`, `control_button.h/.cpp` - Aktionstyp `power_action`
- `esphome-components/components/ups_hid/control_number.h/.cpp` - ESP-lokale NVS-Sollwerte
- `esphome-components/components/ups_hid/number.py` - `restore_value`/`initial_value`, Typvorgaben
- `eaton-ellipse-eco.yaml` - zwei neue Tasten, Kommentare bei den Delay-Numbers
- `tests/shutdown_return_test.sh`, `tests/shutdown_return_host_test.{cpp,sh}` - neue Tests

## Decisions Made
- E-01-Variante "pause" (aus 06-01) direkt in `shutdown_return_vorgaben::VARIANTE` eingetragen, START_DELAY_SEC = 30 unveraendert aus D-01
- `restore_value`-Vorgabe (true) wird im `number.py`-Validator gesetzt statt als Schema-Default (siehe key-decisions oben)
- `shutdown_return_readback_()` uebernimmt einen Rohwert nur bei gueltigem Bereich; ein fehlerhafter einzelner Readback laesst den zuletzt bekannten Stand stehen statt ihn auf -1 zu erfinden

## Deviations from Plan

None - plan executed exactly as written (E-01-Variante, Report-Reihenfolge, Sperren, NVS-Sollwerte und Testabdeckung entsprechen den Vorgaben aus `06-02-PLAN.md`).

## Issues Encountered

Die drei bereits vor dieser Phase roten Test-Skripte (`tests/recovery_entkopplung_test.sh`, `tests/diagnose_entities_test.sh`, `tests/hid_coverage_test.sh`) wurden am Ende erneut ausgefuehrt, um die Vorgabe aus `<verification>` ("Bekannte Vorbefunde bleiben unveraendert rot") zu belegen: unveraendert 1, 1 bzw. 2 Verstoss/Verstoesse -- identisch zum in `06-UNTERSUCHUNGSBERICHT.md` dokumentierten Stand vor dieser Phase. Keine Aenderung an diesen Dateien, wie vorgeschrieben.

## User Setup Required

None - kein Flash, keine externe Dienstkonfiguration; die Firmware wurde nur kompiliert, nicht auf das Geraet geladen (wie vom Plan gefordert).

## Next Phase Readiness

- 06-03 (automatische Ausloesung bei Low Battery, R2-R4) kann auf `UpsHidComponent::shutdown_return(ShutdownReturnAusloeser::AUTO)`, `shutdown_return_countdown_running()` und die Sollwert-Getter aufbauen -- alle in diesem Plan geliefert
- 06-05 (NUT/FSD) kann `shutdown_return_supported()`, die Gueltigkeitsmarken und den Rohwert-Readback direkt verwenden
- Geraetebelege (T1/T2 fuer R1/R6/R7) stehen weiterhin aus -- Plan 06-06/06-07, kein Blocker fuer die naechsten Code-Plaene

---
*Phase: 06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return*
*Completed: 2026-09-16*

## Self-Check: PASSED
