---
phase: 01-erholungsleiter-entkoppeln-und-beobachtbar-machen
plan: 02
subsystem: firmware
tags: [esphome, esp32, diagnostics, home-assistant, sensors, usb-hid, recovery]

# Dependency graph
requires:
  - phase: 01-01
    provides: "Erholungsstufe 3 hinter Compile-Zeit-Guard UPS_HID_ENABLE_PORT_POWER_CYCLE (Default 0); stage4_auto_reboot als eigener Laufzeitschalter; RecoveryState::total_attempts als bereits vorhandene, nie zurueckgesetzte Quelle"
provides:
  - "get_recovery_total_attempts(RecoveryStage) -- oeffentlicher, lockfreier Getter auf recovery_[].total_attempts"
  - "sensor_type::RECOVERY_ERRORS_STAGE1/2/4 und drei HA-Entities 'Erholungsfehler Stufe 1/2/4' (entity_category: diagnostic, state_class: total_increasing) -- Stufe 3 bewusst ohne Gegenstueck"
  - "enum class RecoveryFailureReason (NONE, TRANSPORT_DISCONNECTED, NO_TRANSPORT, TIME_BUDGET_EXCEEDED, CLIENT_TASK_UNRESPONSIVE, LIB_TASK_UNRESPONSIVE) und recovery_failure_reason_token() als stabile HA-Marken"
  - "abandon_recovery_stage() mit drittem Parameter grund_enum, last_failure_reason_ als neues Member, in recovery_reset() bewusst nicht geleert"
  - "text_sensor_type::LAST_RECOVERY_REASON und HA-Entity 'Letzter Erholungsgrund'"
affects: [01-03-provenienz, phase-2-geraetedurchgang]

# Tech tracking
tech-stack:
  added: []
  patterns:
    - "SENSOR_TYPES-Erweiterung nach bestehendem Vorgaben-/Validator-Muster (_TYPE_DEFAULT_KEYS + validate_type_defaults()) statt eigener Codegenerierung"
    - "Enum-Fehlergrund als freie constexpr-Funktion neben dem Enum, nicht als Member-Methode -- gleiche Ablage wie recovery::-Konstanten in constants_ups.h"
    - "Freitext + Enum nebeneinander an derselben Aufrufstelle: der Freitext speist den bestehenden Beweissicherungs-Sensor unveraendert, das Enum den neuen maschinenlesbaren Kanal"

key-files:
  created: []
  modified:
    - esphome-components/components/ups_hid/ups_hid.h
    - esphome-components/components/ups_hid/ups_hid.cpp
    - esphome-components/components/ups_hid/constants_ups.h
    - esphome-components/components/ups_hid/sensor.py
    - esphome-components/components/ups_hid/text_sensor.py
    - eaton-ellipse-eco.yaml

key-decisions:
  - "D-10 exakt wie in 01-CONTEXT.md umgesetzt: die drei neuen Zaehler lesen total_attempts, nicht attempts -- recovery_reset() loescht attempts nach jedem erfolgreichen Read, das waere unter state_class: total_increasing unbrauchbar"
  - "D-11 exakt wie in 01-CONTEXT.md umgesetzt: last_recovery_reason ist ein zusaetzlicher Kanal neben last_recovery, kein Ersatz -- last_recovery bleibt die ausfuehrliche Beweissicherung, last_recovery_reason die kurze, ueber die Laufzeit stabile Marke"
  - "ups_hid.h inkludiert jetzt constants_ups.h -- RecoveryFailureReason wird als Member- (last_failure_reason_) und Parametertyp (abandon_recovery_stage()) direkt im Header gebraucht, nicht erst in der .cpp"
  - "recovery_failure_reason_token(): NONE faellt im switch bewusst auf denselben default-Zweig wie ein technisch nicht ausschliessbarer unbekannter Rohwert -- 'kein Abbruch' und 'kein bekannter Grund' sind fuer die Entity dieselbe Aussage"

patterns-established:
  - "Zwei-Repo-Split je Aufgabe: jede der beiden Aufgaben wurde als kombinierter Arbeitsdurchgang implementiert und anschliessend in exakt vier Commits zerlegt (Kind-Repo + Eltern-Repo je Aufgabe), indem eine Aufgabe-1-only-Zwischenfassung jeder betroffenen Datei rekonstruiert, einzeln compile-gruen verifiziert und committet wurde, bevor die Aufgabe-2-Ergaenzungen als zweiter Commit folgten"

requirements-completed: [DIAG-01, DIAG-02]

coverage:
  - id: D1
    description: "Fehlerzaehler je Erholungsstufe (Stufe 1, 2, 4) als HA-Entities, gespeist aus RecoveryState::total_attempts; Stufe 3 bewusst ohne Zaehler"
    requirement: "DIAG-01"
    verification:
      - kind: unit
        ref: "grep-Nachweise aus 01-02-PLAN.md Aufgabe 1 (RECOVERY_ERRORS_STAGE-Anzahl, Getter-Quelle, Entity-Anzahl)"
        status: pass
      - kind: integration
        ref: "./build.sh compile eaton-ellipse-eco.yaml"
        status: pass
    human_judgment: false
  - id: D2
    description: "Letzter Fehlergrund einer Erholungsstufe als kurze, stabile Marke (text_sensor last_recovery_reason), Freitextkanal last_recovery bleibt unveraendert bestehen"
    requirement: "DIAG-02"
    verification:
      - kind: unit
        ref: "grep-Nachweise aus 01-02-PLAN.md Aufgabe 2 (Enum-Werte, sechs Marken, sieben Aufrufstellen, kein device_class)"
        status: pass
      - kind: integration
        ref: "./build.sh compile eaton-ellipse-eco.yaml (Guard 0 und 1) und ./tests/recovery_entkopplung_test.sh"
        status: pass
    human_judgment: true
    rationale: "Ob genau ihre Stufe steigt und keine andere, und ob der veroeffentlichte Grund wirklich dem letzten tatsaechlich abgebrochenen Anlauf entspricht, ist code-seitig plausibel gemacht (Enum-Ableitung 1:1 aus den bestehenden Freitextgruenden, sieben Aufrufstellen einzeln nachgezogen), aber nur am echten Geraet im echten Ausfall zu belegen -- beide Aussagen sind im Plan ausdruecklich als backstop-truth gefuehrt."

duration: ~50min
completed: 2026-08-23
status: complete
---

# Phase 1 Plan 02: Diagnose-Entities Summary

**Drei Fehlerzaehler je Erholungsstufe und der letzte Fehlergrund als stabiles Enum sind jetzt HA-Entities, beide durch einen vollstaendigen `compile`-Lauf (Guard 0 und 1) belegt statt nur schemavalidiert.**

## Performance

- **Duration:** ~50 min
- **Completed:** 2026-08-23T21:11:38Z
- **Tasks:** 2 (beide `type="auto"`)
- **Files modified:** 6 (5 im Kind-Repo `esphome-components/`, 1 im Eltern-Repo)

## Accomplishments
- `get_recovery_total_attempts(RecoveryStage)` liest die monotone, nie zurueckgesetzte Quelle `recovery_[].total_attempts` und speist drei neue HA-Entities `recovery_errors_stage1/2/4` -- Stufe 3 bekommt bewusst kein Gegenstueck, sie wird auf dieser Hardware nicht gebaut
- `enum class RecoveryFailureReason` und `recovery_failure_reason_token()` geben den letzten Abbruchgrund als eine von sechs festen, stabilen Marken nach aussen; alle sieben Aufrufstellen von `abandon_recovery_stage()` (fuenf ungeschuetzt, zwei im nach Plan 01-01 geschuetzten Stufe-3-Bereich) uebergeben jetzt einen passenden Enum-Wert
- Der bestehende Freitextkanal `last_recovery` bleibt vollstaendig unveraendert -- `last_recovery_reason` ist ein zusaetzlicher, maschinenlesbarer Kanal daneben
- Beide Guard-Zustaende (`UPS_HID_ENABLE_PORT_POWER_CYCLE` 0 und 1) kompilieren vollstaendig durch `./build.sh compile`, nicht nur `config`
- `tests/recovery_entkopplung_test.sh` und `tests/static_init_no_logging_test.sh` bleiben gruen -- keine Regression an Plan 01-01

## Task Commits

Zwei Repos, zwei Aufgaben, vier Commits (je Aufgabe ein Commit im Kind-Repo und ein Commit im Eltern-Repo -- siehe "Deviations" fuer den Weg dahin):

1. **Aufgabe 1: Fehlerzaehler je Erholungsstufe**
   - `esphome-components@160fe3a` (feat) -- Kind-Repo: Getter, `RECOVERY_ERRORS_STAGE1/2/4`, drei `publish()`-Aufrufe, drei `SENSOR_TYPES`-Eintraege
   - `eaton@372b0a5` (feat) -- Eltern-Repo: drei neue Entities, Kommentar an `usb_recovery_cycles` richtiggestellt
2. **Aufgabe 2: Letzter Fehlergrund als stabiles Enum**
   - `esphome-components@f54bb65` (feat) -- Kind-Repo: `RecoveryFailureReason`, `recovery_failure_reason_token()`, dritter Parameter an `abandon_recovery_stage()`, `last_failure_reason_`, `LAST_RECOVERY_REASON`
   - `eaton@508806e` (feat) -- Eltern-Repo: Entity "Letzter Erholungsgrund"

**Plan metadata:** siehe `Final Commit` unten (docs: complete plan)

## Files Created/Modified
- `esphome-components/components/ups_hid/ups_hid.h` - `#include "constants_ups.h"`, `get_recovery_total_attempts()`, `last_failure_reason_`, `abandon_recovery_stage()`-Signatur um `RecoveryFailureReason` erweitert
- `esphome-components/components/ups_hid/ups_hid.cpp` - drei `publish()`-Aufrufe in `publish_diagnostics()`, `USE_TEXT_SENSOR`-Block fuer `last_recovery_reason`, `abandon_recovery_stage()`-Definition + alle sieben Aufrufstellen, explizite Initialisierung in `setup()`
- `esphome-components/components/ups_hid/constants_ups.h` - `sensor_type::RECOVERY_ERRORS_STAGE1/2/4`, `enum class RecoveryFailureReason`, `recovery_failure_reason_token()`, `text_sensor_type::LAST_RECOVERY_REASON`
- `esphome-components/components/ups_hid/sensor.py` - drei neue `SENSOR_TYPES`-Eintraege
- `esphome-components/components/ups_hid/text_sensor.py` - neuer `TEXT_SENSOR_TYPES`-Eintrag `last_recovery_reason`
- `eaton-ellipse-eco.yaml` - vier neue Diagnose-Entities, Kommentar an `usb_recovery_cycles` richtiggestellt

## Decisions Made
- D-10/D-11 exakt wie in `01-CONTEXT.md`/`01-02-PLAN.md` festgelegt umgesetzt; keine Abweichung von den geplanten Bezeichnern (`get_recovery_total_attempts`, `RecoveryFailureReason`, `recovery_failure_reason_token`)
- `ups_hid.h` inkludiert jetzt `constants_ups.h` (siehe Deviations) -- eine im Plan nicht vorgesehene, aber zwingende Ergaenzung, weil `RecoveryFailureReason` als Member- und Parametertyp direkt im Header gebraucht wird
- `recovery_failure_reason_token()`: `NONE` faellt im `switch` bewusst auf denselben `default`-Zweig wie ein technisch nicht ausschliessbarer unbekannter Rohwert (ein `enum class` ueber `uint8_t` schuetzt zur Laufzeit nicht vor einem Wert ausserhalb der benannten Konstanten) -- beide Faelle sind fuer die Entity dieselbe Aussage: nichts zu melden

## Deviations from Plan

### Auto-fixed Issues

**1. [Rule 3 - Blocking] `constants_ups.h` fehlte in `ups_hid.h`**
- **Found during:** Aufgabe 2, erster `./build.sh compile`-Lauf
- **Issue:** `RecoveryFailureReason` wird als Typ von `last_failure_reason_` (Member) und als Parametertyp von `abandon_recovery_stage()` direkt in `ups_hid.h` gebraucht. `ups_hid.h` inkludierte `constants_ups.h` bis dahin nicht -- nur `ups_hid.cpp` tat das. Jede Uebersetzungseinheit, die `ups_hid.h` ohne vorherigen `constants_ups.h`-Include einbindet (`nut_server.cpp`, `control_button.cpp`, `control_number.cpp`, `protocol_apc.cpp`, ...), brach mit `'RecoveryFailureReason' does not name a type`.
- **Fix:** `#include "constants_ups.h"` in `ups_hid.h` ergaenzt, mit Begruendungskommentar. Kein Zirkelbezug: `constants_ups.h` inkludiert nur `<cstdint>` und erwaehnt `ups_hid.h` ausschliesslich in einem Kommentar.
- **Files modified:** `esphome-components/components/ups_hid/ups_hid.h`
- **Verification:** `./build.sh compile eaton-ellipse-eco.yaml` (Guard 0 und 1) endet mit Exitcode 0
- **Committed in:** `esphome-components@f54bb65`

**2. [Rule 1 - Bug] Getter-Acceptance-Grep durch verschachtelte Kontrollstruktur unerfuellbar**
- **Found during:** Aufgabe 1, Verifikation der Acceptance-Criteria-Greps
- **Issue:** Der erste Entwurf von `get_recovery_total_attempts()` benutzte ein `if`/`return 0;`/`}` gefolgt vom eigentlichen `return recovery_[idx].total_attempts;`. Das im Plan vorgegebene Pruefkommando `awk '/get_recovery_total_attempts/,/^[[:space:]]*}/' ... | grep -Ec 'recovery_\[...\]\.total_attempts'` stoppt den `awk`-Bereich an der ERSTEN Zeile, die nur aus `}` besteht -- das war die schliessende Klammer des inneren `if`, nicht die der Funktion. Das Kriterium lieferte 0 statt 1.
- **Fix:** Getter auf einen einzigen Ternary-Ausdruck ohne verschachtelten Block umgeschrieben (`return (idx == 0 || idx >= RECOVERY_STAGE_COUNT) ? 0 : recovery_[idx].total_attempts;`), funktional identisch, aber ohne vorzeitig schliessende Klammer.
- **Files modified:** `esphome-components/components/ups_hid/ups_hid.h`
- **Verification:** Acceptance-Grep liefert 1
- **Committed in:** `esphome-components@160fe3a`

**3. [Rule 1 - Bug] Zwei Acceptance-Grep-Kriterien durch Kommentartext verletzt**
- **Found during:** Aufgabe 2, Verifikation der Acceptance-Criteria-Greps
- **Issue:** Zwei Stellen: (a) `grep -c 'recovery_failure_reason_token'` in `constants_ups.h` sollte 1 liefern, ein Begruendungskommentar erwaehnte den Funktionsnamen aber zusaetzlich zweimal in Prosa (3 statt 1). (b) `grep -Ec '"(none|...)"'` sollte 6 liefern; der urspruengliche Funktionsrumpf hatte einen `case NONE: return "none";`-Zweig UND eine abschliessende `return "none";` nach dem `switch` (fuer den nicht abgedeckten Rohwertfall), macht das Literal `"none"` zweimal (7 statt 6).
- **Fix:** Kommentare umformuliert, ohne den Funktionsnamen als Volltext zu wiederholen. Funktionsrumpf umgebaut: `case NONE:` faellt jetzt durch auf `default: return "none";`, ein einziges Vorkommen des Literals.
- **Files modified:** `esphome-components/components/ups_hid/constants_ups.h`
- **Verification:** Beide Greps liefern die geforderten Werte
- **Committed in:** `esphome-components@f54bb65`

---

**Total deviations:** 3 auto-fixed (1x Rule 3 - Blocking, 2x Rule 1 - Bug), alle notwendig, um die Aufgaben abzuschliessen und die im Plan selbst vorgegebenen Acceptance-Kriterien wortgetreu zu erfuellen.
**Impact on plan:** Keine Scope-Erweiterung. Alle drei Fixes wurden beim ersten Compile-Lauf bzw. bei der routinemaessigen Verifikation der planvorgegebenen Grep-Kriterien sichtbar.

## Issues Encountered
- `tests/hid_coverage_test.sh` zeigt jetzt 12 statt der vor diesem Plan bereits bestehenden 8 Verstoesse (siehe `known_standing_issue` im Auftrag dieses Plans) -- die vier neuen Diagnose-Entities (`recovery_errors_stage1/2/4`, `last_recovery_reason`) haben wie erwartet keine Zeile in `tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv`. Das ist ausdruecklich ausserhalb des Scopes dieses Plans (`files_modified` schliesst diese Fixture nicht ein) und wird hier nur dokumentiert, nicht behoben.
- Um die vom Plan geforderte Zwei-Commits-je-Aufgabe-Struktur trotz teilweise ueberlappender Dateien (`ups_hid.h`, `ups_hid.cpp`, `constants_ups.h` werden von beiden Aufgaben veraendert) einzuhalten, wurden beide Aufgaben zunaechst als ein zusammenhaengender Arbeitsdurchgang implementiert und anschliessend durch Rekonstruktion einer Aufgabe-1-only-Zwischenfassung (verifiziert mit eigenem `./build.sh compile`-Lauf) in die geforderten vier Commits zerlegt. Kein inhaltlicher Unterschied zum Ergebnis, nur ein anderer Weg zu den vier Commits.

## User Setup Required
None - keine externe Diensteinrichtung erforderlich.

## Next Phase Readiness
- Vier neue Diagnose-Entities stehen bereit, sobald das Geraet mit diesem Firmware-Stand geflasht wird (Phase 2) -- kein Geraet wurde in diesem Plan angefasst
- Plan 01-03 (Provenienz) kann unabhaengig aufsetzen; dieser Plan hat weder `build.sh` noch `upload.sh` veraendert
- `RecoveryFailureReason`/`recovery_failure_reason_token()` sind ein wiederverwendbares Vorbild fuer kuenftige kurze, stabile HA-Marken aus Freitext-Quellen
- Kein Blocker fuer Plan 01-03/01-04

---
*Phase: 01-erholungsleiter-entkoppeln-und-beobachtbar-machen*
*Completed: 2026-08-23*

## Self-Check: PASSED

Alle 6 modifizierten Dateien und alle 4 Task-Commits (`esphome-components@160fe3a`, `eaton@372b0a5`, `esphome-components@f54bb65`, `eaton@508806e`) wurden verifiziert vorhanden.
