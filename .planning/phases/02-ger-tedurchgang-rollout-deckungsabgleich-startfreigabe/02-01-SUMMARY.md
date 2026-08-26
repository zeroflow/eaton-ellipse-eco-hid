---
phase: 02-ger-tedurchgang-rollout-deckungsabgleich-startfreigabe
plan: 01
subsystem: hid-protocol
tags: [esphome, esp-idf, usb-hid, eaton, ups_hid, nut, home-assistant]

requires:
  - phase: 01-erholungsleiter-entkoppeln-und-beobachtbar-machen
    provides: entkoppelte Erholungsleiter, Diagnose-Entities (DIAG-01..06), Provenienzkette (PROV-01..03)
provides:
  - Additiver Lesezweig für Report 0x22 (RemainingCapacityLimitSetting) als letzter Report des Zyklus (D-07)
  - Zwei neue Diagnose-Entities sensor:battery_charge_low_setting und sensor:battery_charge_low_delta
  - Vollständige Deckungstabelle (132 Zeilen, alle zwölf vorherigen Befunde geschlossen)
  - Geräteferner Regressionstest tests/gegenprobe_0x22_test.sh (RED-vor-GREEN belegt)
affects: [02-02, 02-03, 02-04, 02-05, 02-06]

tech-stack:
  added: []
  patterns:
    - "Additiver Lesezweig ans Ende von read_data(), hinter allen budgetkritischen Pflichtreports (D-07)"
    - "Gegenprobe-Feld neben bestehendem Feld statt Quellenwechsel (D-05/D-12 aus Phase 1)"
    - "read_hid_report() bleibt unverändert; STALL-vs-TIMEOUT-Unterscheidung bleibt im DEBUG-Log, keine _ex-Signatur"

key-files:
  created:
    - tests/gegenprobe_0x22_test.sh
  modified:
    - esphome-components/components/ups_hid/data_battery.h
    - esphome-components/components/ups_hid/protocol_eaton.h
    - esphome-components/components/ups_hid/protocol_eaton.cpp
    - esphome-components/components/ups_hid/constants_ups.h
    - esphome-components/components/ups_hid/sensor.py
    - esphome-components/components/ups_hid/ups_hid.cpp
    - eaton-ellipse-eco.yaml
    - tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv
    - .planning/WINDOWS.md

key-decisions:
  - "read_hid_report() bekommt keine _ex-Variante — tests/hid_coverage.py erhebt Report-IDs per regulärem Ausdruck read_hid_report\\(, ein read_hid_report_ex(...)-Aufruf wäre für den Prüfer unsichtbar geblieben (Planer-Entscheidung aus 02-01-PLAN.md)"
  - "0x22-Verdikt bleibt in der Deckungstabelle ausdrücklich offen formuliert — kein Satz behauptet, dass der Report existiert oder antwortet; das entscheidet erst der Gerätedurchgang in 02-04"

patterns-established:
  - "Ein Rücknahmepaket (D-04) ist an genau zwei Commits gebunden — ein einziger Commit je Repo, revertierbar ohne Nebenwirkungen auf andere Änderungen"

requirements-completed: [HID-03]  # HID-01 bleibt offen -- die Geraeteseite entscheidet 02-04

coverage:
  - id: D1
    description: "Report 0x22 wird als letzter Report des Lesezyklus abgefragt, hinter 0x01/0x06/0x08 und read_frequency_data() (D-07)"
    requirement: HID-01
    verification:
      - kind: unit
        ref: "tests/gegenprobe_0x22_test.sh#Pruefung 1"
        status: pass
      - kind: unit
        ref: "tests/gegenprobe_0x22_test.sh#Pruefung 2"
        status: pass
      - kind: integration
        ref: "./build.sh compile eaton-ellipse-eco.yaml"
        status: pass
    human_judgment: false
  - id: D2
    description: "parse_capacity_limit_setting_report() prüft die Länge vor jedem Bytezugriff und schreibt ausschließlich charge_low_setting, nie charge_low (T-02-01, D-05, D-12)"
    requirement: HID-01
    verification:
      - kind: unit
        ref: "tests/gegenprobe_0x22_test.sh#Pruefung 3"
        status: pass
      - kind: unit
        ref: "tests/gegenprobe_0x22_test.sh#Pruefung 4"
        status: pass
    human_judgment: false
  - id: D3
    description: "set_remaining_capacity_limit() bleibt byte-für-byte unverändert und schreibt weiterhin auf Report 0x22 (D-06)"
    requirement: HID-01
    verification:
      - kind: unit
        ref: "tests/gegenprobe_0x22_test.sh#Pruefung 5"
        status: pass
      - kind: other
        ref: "git -C esphome-components diff --stat HEAD~1 HEAD -- components/ups_hid/protocol_eaton.cpp (nur Insertionen)"
        status: pass
    human_judgment: false
  - id: D4
    description: "Zwei additive Diagnose-Entities sensor:battery_charge_low_setting und sensor:battery_charge_low_delta, beide entity_category: diagnostic, verdrahtet über SENSOR_TYPES/update_sensors()/YAML"
    requirement: HID-01
    verification:
      - kind: unit
        ref: "tests/gegenprobe_0x22_test.sh#Pruefung 6"
        status: pass
      - kind: unit
        ref: "tests/gegenprobe_0x22_test.sh#Pruefung 7"
        status: pass
      - kind: integration
        ref: "./build.sh config eaton-ellipse-eco.yaml | grep battery_charge_low_delta"
        status: pass
    human_judgment: false
  - id: D5
    description: "Deckungstabelle vollständig — alle zwölf Befunde des Prüfers (0x22-Lesebefund plus elf tabellenlose Entities) inhaltlich geschlossen, ohne den Prüfer selbst zu ändern"
    requirement: HID-03
    verification:
      - kind: integration
        ref: "./tests/hid_coverage_test.sh"
        status: pass
      - kind: integration
        ref: "./tests/hid_coverage_selftest.sh"
        status: pass
      - kind: other
        ref: "git diff --stat -- tests/hid_coverage.py tests/hid_coverage_test.sh (leer)"
        status: pass
    human_judgment: false
  - id: D6
    description: "Ob Report 0x22 am produktiven Gerät tatsächlich antwortet (sensor:battery_charge_low_setting zeigt einen Wert 0–100)"
    verification: []
    human_judgment: true
    rationale: "Erfordert Beobachtung am produktiven Gerät (backstop-Wahrheit im Plan); ausdrücklich Aufgabe von Plan 02-04, nicht dieses Plans"

duration: ~50min
completed: 2026-08-26
status: complete
---

# Phase 2 Plan 1: Gegenprobe 0x22 — Lesezweig, Diagnose-Entities, Deckungsabgleich Summary

**Additiver Lesezweig für Report 0x22 (RemainingCapacityLimitSetting) durch alle sechs Schichten, zwei neue Diagnose-Entities, vollständige Deckungstabelle (zwölf Befunde geschlossen) und ein geräteferner Regressionstest — Firmware kompiliert durch, Gerätebeobachtung folgt in 02-04**

## Performance

- **Duration:** ~50 min (inkl. Checkpoint-Pause zur Bestätigung von Task 1)
- **Started:** 2026-08-26T11:24:13Z
- **Completed:** 2026-08-26T12:14:08Z
- **Tasks:** 3/3
- **Files modified:** 10 (6 Kind-Repo, 4 Eltern-Repo, davon 1 neu angelegt)

## Accomplishments
- Report `0x22` wird spekulativ als letzter Report des Zyklus gelesen (D-07), speist ausschließlich das neue Feld `charge_low_setting`; `battery.charge_low` (Report `0x08`) bleibt unverändert führend (D-05/D-12)
- Zwei additive Diagnose-Entities `sensor:battery_charge_low_setting` und `sensor:battery_charge_low_delta` durch Datenmodell, Protokoll, `sensor.py`, `update_sensors()` und YAML durchgestochen, Firmware kompiliert durch (`./build.sh compile` — Exitcode 0, „Successfully compiled program.")
- Deckungstabelle auf 132 Zeilen erweitert; alle zwölf Befunde des Prüfers (der 0x22-Lesebefund plus elf tabellenlose Diagnose-Entities) inhaltlich geschlossen, ohne `tests/hid_coverage.py` oder `tests/hid_coverage_test.sh` anzufassen — `./tests/hid_coverage_test.sh` und `./tests/hid_coverage_selftest.sh` beide grün
- Geräteferner Regressionstest `tests/gegenprobe_0x22_test.sh` (sieben Prüfungen) nachweislich rot vor Task 1 gefahren (Exitcode 1, sechs Verstöße) und grün nach Task 1 (Exitcode 0, sieben `ok`-Zeilen)
- `.planning/WINDOWS.md` Eintrag 1 auf `fixed` gesetzt — `open_count: 0`

## Task Commits

Jede Aufgabe wurde repo-getrennt committet (D-04: ein einziger Commit je Repo, revertierbar):

1. **Aufgabe 1: Gegenprobe 0x22 durch alle Schichten durchstechen**
   - `esphome-components@6b95b8b` (feat) — data_battery.h, protocol_eaton.h/.cpp, constants_ups.h, sensor.py, ups_hid.cpp
   - `eaton@9eb8dea` (feat) — eaton-ellipse-eco.yaml
2. **Aufgabe 2: Deckungstabelle vollständig machen — alle zwölf Befunde schließen**
   - `eaton@6199ff6` (docs) — tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv, .planning/WINDOWS.md
   - (kein Kind-Repo-Commit — Aufgabe 2 ist reine Eltern-Repo-Arbeit)
3. **Aufgabe 3: Geräteferner Regressionstest für die Gegenprobe**
   - `eaton@c1a5a11` (test) — tests/gegenprobe_0x22_test.sh
   - (kein Kind-Repo-Commit)

**Plan metadata:** wird mit diesem Commit ergänzt (docs: complete plan)

_Hinweis: Aufgabe 1 durchlief zusätzlich ein `checkpoint:human-verify` (Tracer-Feedback-Gate, `type="tracer"`), da `workflow.auto_advance` und `workflow._auto_chain_active` beide `false` sind. Der Nutzer hat mit „verified" bestätigt, nachdem der Orchestrator die additiv-only-Eigenschaft, D-05/D-06/D-07/T-02-01 unabhängig nachgeprüft hat._

## Files Created/Modified
- `esphome-components/components/ups_hid/data_battery.h` — neues Feld `charge_low_setting{NAN}`, additiv neben `charge_low`
- `esphome-components/components/ups_hid/protocol_eaton.h` — Deklaration `parse_capacity_limit_setting_report()`
- `esphome-components/components/ups_hid/protocol_eaton.cpp` — Parse-Funktion (Längenprüfung vor jedem Bytezugriff) und Lesezweig als letzter Aufruf in `read_data()`; `set_remaining_capacity_limit()` unangetastet
- `esphome-components/components/ups_hid/constants_ups.h` — `sensor_type::BATTERY_CHARGE_LOW_SETTING`, `sensor_type::BATTERY_CHARGE_LOW_DELTA`
- `esphome-components/components/ups_hid/sensor.py` — zwei neue `SENSOR_TYPES`-Einträge
- `esphome-components/components/ups_hid/ups_hid.cpp` — zwei neue Zweige in `update_sensors()`, beide NAN-sicher
- `eaton-ellipse-eco.yaml` — zwei neue `sensor:`-Entities, `entity_category: diagnostic`
- `tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv` — 13 neue Zeilen, eine Begründung nachgezogen (0x22-Zeile)
- `.planning/WINDOWS.md` — Eintrag 1 auf `fixed`
- `tests/gegenprobe_0x22_test.sh` — neu, sieben Prüfungen, RED-vor-GREEN belegt

## Decisions Made
- **`read_hid_report()` bekommt keine `_ex`-Variante.** `02-PATTERNS.md` hatte diese Option skizziert; `02-01-PLAN.md` widerruft sie ausdrücklich, weil `tests/hid_coverage.py::eaton_report_ids()` Report-IDs per Regex `read_hid_report\(\s*(\w+)` erhebt — ein `read_hid_report_ex(...)`-Aufruf bliebe für HID-03 unsichtbar. Die STALL-vs-TIMEOUT-Unterscheidung bleibt im bestehenden DEBUG-Log (`Feature Report 0x%02X failed: %s` / `Input Report 0x%02X failed: %s`), erreichbar über den Dauermitschnitt aus Plan 02-02.
- **Kein Satz im Repo behauptet, dass Report 0x22 antwortet oder nicht existiert.** Die neue Tabellenzeile zu `sensor:battery_charge_low_setting` formuliert das Verdikt ausdrücklich offen ("ob 0x22 tatsächlich antwortet, entscheidet erst der Gerätedurchgang in Plan 02-04").

## Deviations from Plan

### Auto-fixed Issues

**1. [Rule 1 - Bug] HID-01-Checkbox in REQUIREMENTS.md nicht mit Plan 02-01 abgeschlossen**
- **Found during:** State-Update-Schritt (`requirements.mark-complete`)
- **Issue:** Die Plan-Frontmatter listet `requirements: [HID-01, HID-03]`, aber der Plan selbst (Objective/Purpose) sagt ausdrücklich: „HID-01 lässt sich nur am Gerät entscheiden" — dieser Plan baut nur den Zweig, den Plan 02-04 beobachtet. Ein automatischer Lauf von `requirements mark-complete HID-01 HID-03` hätte HID-01 fälschlich als erledigt markiert, obwohl sein Wahrheitsprädikat („ob Report 0x22 antwortet") erst am Gerät entschieden wird.
- **Fix:** HID-01-Checkbox in `.planning/REQUIREMENTS.md` von `[x]` zurück auf `[ ]` gesetzt; `requirements-completed` in dieser SUMMARY-Frontmatter auf `[HID-03]` korrigiert. HID-01 bleibt offen, bis Plan 02-04 das Geräteverdikt liefert.
- **Files modified:** `.planning/REQUIREMENTS.md`
- **Verification:** `grep -n 'HID-01' .planning/REQUIREMENTS.md` zeigt `[ ]`; `grep -n 'HID-03' .planning/REQUIREMENTS.md` zeigt weiterhin `[x]`
- **Committed in:** Teil dieses Plan-Metadaten-Commits

---

**Total deviations:** 1 auto-fixed (1 Bug — Korrektur der Requirement-Tracking-Automatik)
**Impact on plan:** Reine Buchführungskorrektur, keine Code- oder Testauswirkung. Kein Scope Creep — die eigentlichen Plan-Deliverables (Task 1–3) liefen wie geplant, ohne weitere Autofixes; die einzige sonstige Abweichung vom linearen Ablauf war das planinterne Tracer-Feedback-Gate nach Aufgabe 1 (kein Deviation-Rule-Fall, sondern Teil des Executor-Protokolls für `type="tracer"`-Aufgaben im interaktiven Modus).

## Issues Encountered

**RED-Nachweis für `tests/gegenprobe_0x22_test.sh` (Aufgabe 3).** Da Aufgabe 1 zum Zeitpunkt von Aufgabe 3 bereits committet war, konnte der Rotlauf nicht einfach "vor dem Einbau" im Arbeitsbaum gefahren werden. Gelöst über eine Wegwerf-Kopie: die Vorgängerversionen von `protocol_eaton.cpp`, `sensor.py` und `eaton-ellipse-eco.yaml` wurden per `git show <commit>~1:<pfad>` in ein temporäres Verzeichnis unter dem Scratchpad exportiert und das Testskript dagegen ausgeführt.

```
$ ./tests/gegenprobe_0x22_test.sh   # gegen esphome-components@6b95b8b~1 / eaton@9eb8dea~1
FAIL - Pruefung 1: read_hid_report(CAPACITY_LIMIT_SETTING_REPORT_ID, ...) 0x in read_data() statt 1x
FAIL - Pruefung 2 (D-07): Bezugsstelle fehlt in read_data() -- substring not found
FAIL - Pruefung 3: EatonProtocol::parse_capacity_limit_setting_report() nicht gefunden
ok   - Pruefung 5: set_remaining_capacity_limit() schreibt weiterhin mit hid_set_report und CAPACITY_LIMIT_SETTING_REPORT_ID (D-06)
FAIL - Pruefung 6: SENSOR_TYPES fehlt ['battery_charge_low_setting', 'battery_charge_low_delta']
FAIL - Pruefung 7: battery_charge_low_setting: 0x als sensor: vorhanden statt 1x
FAIL - Pruefung 7: battery_charge_low_delta: 0x als sensor: vorhanden statt 1x

6 Verstoss/Verstoesse gefunden.
Exit: 1
```

Nach dem Kopieren des Skripts nach `tests/gegenprobe_0x22_test.sh` im echten Arbeitsbaum (gegen den aktuellen, bereits durchgestochenen Stand) lief es grün mit Exitcode 0 (sieben `ok`-Zeilen, siehe Accomplishments). Die temporäre Kopie wurde danach gelöscht; sie war nie Teil eines Commits.

## User Setup Required

None - keine externe Dienstkonfiguration nötig.

## Next Phase Readiness

Der Firmware-Stand ist committet, kompiliert durch, und beide Repos stehen sauber (`git status --porcelain` leer in Eltern- und Kind-Repo) — Voraussetzung für den Flash in Plan 02-04 (D-16 aus Phase 1). `./tests/hid_coverage_test.sh`, `./tests/gegenprobe_0x22_test.sh`, `./tests/diagnose_entities_test.sh`, `./tests/recovery_entkopplung_test.sh`, `./tests/provenienz_test.sh`, `./tests/hid_coverage_selftest.sh` und `./tests/static_init_no_logging_test.sh` laufen alle grün.

**Offen für 02-04:** ob Report `0x22` am Gerät tatsächlich antwortet, entscheidet erst die Beobachtung nach dem Flash. Antwortet er nicht, kommt der additive Lesezweig laut D-04 in einem einzigen weiteren Commit je Repo wieder heraus (`git revert esphome-components@6b95b8b` und `git revert eaton@9eb8dea`), die Tabellenzeile zu `sensor:battery_charge_low_setting` bekommt Status `ausgelassen` mit Begründung „Report 0x22 antwortet nicht, nur Schreibpfad", und `tests/gegenprobe_0x22_test.sh` wird im selben Zug entfernt (Teil des Rücknahmepakets).

**Kein Flash in diesem Plan.** `./upload.sh` wurde nicht ausgeführt — das produktive Gerät bleibt unberührt, der Flash ist ausdrücklich Aufgabe von Plan 02-04 mit dem Nutzer anwesend.

---
*Phase: 02-ger-tedurchgang-rollout-deckungsabgleich-startfreigabe*
*Completed: 2026-08-26*

## Self-Check: PASSED

Alle zehn im Plan referenzierten Dateien vorhanden, alle fünf Commit-Hashes
(`6b95b8b`, `9eb8dea`, `6199ff6`, `c1a5a11`, `842e4bd`) in den jeweiligen Repos
nachweisbar.
