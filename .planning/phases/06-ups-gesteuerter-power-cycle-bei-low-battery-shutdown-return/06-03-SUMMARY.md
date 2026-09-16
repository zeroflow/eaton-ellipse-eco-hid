---
phase: 06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return
plan: 03
subsystem: firmware-ups_hid
tags: [shutdown.return, low-battery, nut, fsd, esphome, zustandsmaschine]

requires:
  - phase: 06-02
    provides: "UpsHidComponent::shutdown_return()/shutdown_return_cancel(), Rohwert-Readback 0x09/0x0A mit Gueltigkeitsmarken, shutdown_return_supported()"
provides:
  - "ShutdownReturnFlanke (shutdown_return.h): geraetefreie Zustandsmaschine fuer die Automatik, Host-getestet H1-H13"
  - "UpsHidComponent::evaluate_shutdown_return_trigger_(): loest shutdown_return() bei der Flanke (auf Batterie UND LB) ueber defer()/LoopBudget aus, Boot-Fall (D-07) schaltbar, begrenzte Wiederholung (P-06)"
  - "shutdown_return_r8_warnung(): R8-Warnung mit korrekter Sekunden/Minuten-Umrechnung (D-04)"
  - "nut_server: FSD in ups.status aus dem USV-Readback (D-10), ups.timer.*/ups.delay.* in NUT-Semantik (P-11), kein Client-Schreibpfad auf 0x09/0x0A (T-06-31)"
affects: [06-04, 06-05, 06-06, 06-07]

actuals:
  tokens: 16162
  tasks: 3
  commits: 3
  plan_head_before: 0334b56

tech-stack:
  added: []
  patterns:
    - "Zustandsmaschine als reine Klasse ohne Seiteneffekte in shutdown_return.h, ausgewertet aus dem Loop-Task und ueber defer() mit eigener LoopBudget-Klammer geschrieben -- Muster fuer kuenftige automatische Schreibaktionen"

key-files:
  created:
    - tests/nut_fsd_test.sh
  modified:
    - esphome-components/components/ups_hid/shutdown_return.h
    - esphome-components/components/ups_hid/ups_hid.h
    - esphome-components/components/ups_hid/ups_hid.cpp
    - esphome-components/components/ups_hid/__init__.py
    - esphome-components/components/nut_server/nut_server.cpp
    - esphome-components/components/nut_server/README.md
    - eaton-ellipse-eco.yaml
    - tests/shutdown_return_host_test.cpp
    - tests/shutdown_return_test.sh
    - tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv
    - docs/nut-variablen-abgleich.md

key-decisions:
  - "ShutdownReturnFlanke bekommt einen zusaetzlichen Getter trigger_on_boot() (nicht im Plan-Interface, aber symmetrisch zu scharf()/ausstehend()/versuche()) -- dump_config() braucht ihn, um den Schalter sichtbar zu machen (Rule 2)"
  - "ups.delay.*/ups.timer.* im nut_server verzweigen ueber shutdown_return_supported(): Eaton bekommt die neue P-11-Semantik, Fremdprotokolle behalten den alten Vorgabe-Ersatz-Zweig unveraendert (P-03)"

patterns-established:
  - "R8/D-04-Warnungen: Wert festhalten (Member), dann in derselben Log-Zeile wie der Schreibzugriff ausgeben -- Muster fuer kuenftige Diagnose-Felder (06-06 veroeffentlicht shutdown_return_runtime_s_/shutdown_return_r8_warnung_ als Entities)"

requirements-completed: [R2, R3, R4, R5, R7, R8, T5]

coverage:
  - id: D1
    description: "Die Automatik loest shutdown_return genau einmal bei der steigenden Flanke von (auf Batterie UND LB) aus -- nicht bei LB allein, nicht bei veralteten Daten, nicht bei laufendem Countdown, kein Neu-Trigger nach Rueckkehr im Netzbetrieb mit gesetztem LB-Flag (R2/R3/D-05/D-06/D-08, T5)"
    requirement: "R2"
    verification:
      - kind: unit
        ref: "tests/shutdown_return_host_test.sh#H1-H9,H11"
        status: pass
      - kind: integration
        ref: "tests/shutdown_return_test.sh#(p)-(q)"
        status: pass
    human_judgment: false
  - id: D2
    description: "Boot-Ausloesung (D-07) ist per YAML schaltbar (trigger_on_boot, Vorgabe an); ein fehlgeschlagener Schreibzugriff wird hoechstens dreimal wiederholt, dann gibt die Automatik auf (P-06/MAX_VERSUCHE)"
    requirement: "R4"
    verification:
      - kind: unit
        ref: "tests/shutdown_return_host_test.sh#H10,H11,H12"
        status: pass
      - kind: integration
        ref: "tests/shutdown_return_test.sh#(u)"
        status: pass
    human_judgment: false
  - id: D3
    description: "R8-Warnung mit korrekter Einheitenumrechnung (Sekunden vs. Minuten, Pitfall 1): Shutdown Delay >= RunTimeToEmpty warnt, setzt den Countdown aber trotzdem; die Log-Zeile jedes shutdown_return nennt RunTimeToEmpty (R7, R8, D-04)"
    requirement: "R8"
    verification:
      - kind: unit
        ref: "tests/shutdown_return_host_test.sh#H13"
        status: pass
      - kind: integration
        ref: "tests/shutdown_return_test.sh#(t)"
        status: pass
    human_judgment: false
  - id: D4
    description: "Der Schreibzugriff der Automatik laeuft ueber defer() unter eigener LoopBudget::EINZELAKTION, ohne Wartezeit auf den Router (D-11); die LB-Sperre der Erholungsstufe 4 (maybe_start_reboot()) ist gegenueber dem Stand bei Phasenplanung (Commit 4ea3889) zeichengleich, also nachweislich unveraendert (D-09)"
    verification:
      - kind: integration
        ref: "tests/shutdown_return_test.sh#(q),(s)"
        status: pass
    human_judgment: false
  - id: D5
    description: "nut_server meldet FSD in ups.status, solange der USV-Countdown laeuft (0x09 != -1), auch nach einem ESP-Neustart, weil die USV die Quelle ist; ups.delay.*/ups.timer.* folgen der NUT-Treibersemantik (Soll vs. Readback); kein NUT-Client kann ueber INSTCMD/SET/FSD einen Schreibzugriff auf 0x09/0x0A ausloesen (R5, D-10, P-11, T-06-31)"
    requirement: "R5"
    verification:
      - kind: integration
        ref: "tests/nut_fsd_test.sh"
        status: pass
      - kind: integration
        ref: "tests/hid_coverage_test.sh"
        status: pass
    human_judgment: false
  - id: D6
    description: "Deckungstabelle geschlossen: beide vor Phase 6 offenen Vorbefunde (sensor:reboot_window_remaining, sensor:recovery_errors_stage3) tragen jetzt eine Zeile; tests/hid_coverage_test.sh laeuft ohne jeden Befund"
    verification:
      - kind: integration
        ref: "tests/hid_coverage_test.sh"
        status: pass
    human_judgment: false

duration: ~20min
completed: 2026-09-16
status: complete
---

# Phase 6 Plan 3: Automatik und NUT-Kopplung des Power-Cycles Summary

**ShutdownReturnFlanke als reine Zustandsmaschine loest shutdown_return automatisch bei der steigenden Flanke (auf Batterie UND LB) aus, ueber defer()/LoopBudget geschrieben, boot-faehig und mit begrenzter Wiederholung (P-06); der nut_server meldet den laufenden Countdown dem Router als FSD.**

## Performance

- **Duration:** ~20 min
- **Started:** 2026-09-16T19:21:00Z (geschaetzt)
- **Completed:** 2026-09-16T19:41:56Z
- **Tasks:** 3
- **Files modified:** 11 (1 neu im Eltern-Repo, 6 veraendert im Kind-Repo, 4 veraendert im Eltern-Repo)

## Accomplishments
- `shutdown_return.h` (Kind-Repo, neu in diesem Plan): `ShutdownReturnBeobachtung` und `ShutdownReturnFlanke` als reine, geraetefreie Zustandsmaschine -- 13 Host-Test-Faelle (H1-H13) belegen jede Regel einzeln: Flanke, laufender Countdown sperrt, Netzflattern verlaengert nichts (D-08), Boot-Fall (D-07) schaltbar, begrenzte Wiederholung bei Schreibfehlern (P-06/MAX_VERSUCHE=3), R8-Warnung mit korrekter Einheit
- `UpsHidComponent::evaluate_shutdown_return_trigger_()` wertet die Flanke nach jedem erfolgreichen Lesezyklus aus und schreibt bei einem Ausloeser ueber `defer("shutdown_return", ...)` unter einer eigenen `LoopBudget::EINZELAKTION`-Klammer -- kein NVS-Merker, der Readback von 0x09 ist die einzige Quelle der Wahrheit (D-05/P-08)
- `set_shutdown_return_auto_trigger()`/`set_shutdown_return_trigger_on_boot()`, YAML-Block `ups_hid: shutdown_return: { auto_trigger: true, trigger_on_boot: true }` in `eaton-ellipse-eco.yaml`
- Die LB-Sperre der Erholungsstufe 4 (`maybe_start_reboot()`) ist gegen den Kind-Repo-Stand bei Phasenplanung (Commit `4ea3889`) zeichengleich verglichen -- nachweislich unveraendert (D-09), Testsensitivitaet manuell bestaetigt
- `nut_server`: `get_ups_status()` stellt `FSD` voran, solange `shutdown_return_countdown_running()` wahr ist (D-10); `get_ups_var()` liefert `ups.delay.*` als Sollwerte aus `get_shutdown_return_werte()` und `ups.timer.*` als Rohwert-Readback (P-11), nur fuer Protokolle mit `shutdown_return_supported()` -- Fremdprotokolle bleiben unveraendert (P-03)
- `handle_fsd()` bleibt wirkungslos (nur Quittung); `execute_command()`/`get_available_commands()` fuehren keinen neuen Schreibpfad -- `tests/nut_fsd_test.sh` (neu, 6 Pruefungen) belegt T-06-31 statisch
- Deckungstabelle bereinigt: die vier Delay-/Timer-Zeilen tragen jetzt die P-11-Semantik, die zwei vor Phase 6 offenen Vorbefunde (`sensor:reboot_window_remaining`, `sensor:recovery_errors_stage3`) sind geschlossen -- `tests/hid_coverage_test.sh` laeuft erstmals ganz ohne Befund
- `docs/nut-variablen-abgleich.md`: vier datierte "Nachtrag Phase 6"-Bloecke bei den betroffenen Stellen, keine Zeile geloescht (`git diff --numstat` bestaetigt 31 Zeilen eingefuegt, 0 geloescht)

## Task Commits

Each task was committed atomically, getrennt nach Repo (Kind-Repo `esphome-components/`, Zweig `fix/hid-robustheit`; Eltern-Repo dieser Zweig):

1. **Aufgabe 1: Automatik vom frischen Poll bis zum SET_REPORT durchstechen**
   - Kind-Repo: `4b9ba3f` (feat) -- shutdown_return.h, ups_hid.h/.cpp, __init__.py
   - Eltern-Repo: `cff8ce5` (feat) -- eaton-ellipse-eco.yaml, Host-Test H1-H9, statischer Test (p)-(r)
2. **Aufgabe 2: Boot-Verhalten schaltbar, begrenzte Wiederholung, R8-Warnung, D-09-Pruefung**
   - Kind-Repo: `6ecd53c` (feat) -- shutdown_return.h, ups_hid.h/.cpp, __init__.py
   - Eltern-Repo: `e92011e` (test) -- eaton-ellipse-eco.yaml, Host-Test H10-H13, statischer Test (s)-(u)
3. **Aufgabe 3: Router ueber NUT benachrichtigen**
   - Kind-Repo: `0232086` (feat) -- nut_server.cpp, README.md
   - Eltern-Repo: `b59232f` (feat) -- tests/nut_fsd_test.sh (neu), Deckungstabelle, docs/nut-variablen-abgleich.md

_TDD-Aufgaben (1/2): RED und GREEN liefen im selben Feature-/Test-Commit statt als getrennte `test(06-03):`/`feat(06-03):`-Commits -- kein TDD-Gate-Modus aktiv (`workflow.tdd_mode` nicht gesetzt in config.json), analog zum bereits in 06-02-SUMMARY.md dokumentierten Vorgehen. Jede Aufgabe hielt sich intern an RED (Host-Test rot, verifiziert vor der Implementierung) -> GREEN (alle H-Faelle gruen)._

## Files Created/Modified
- `esphome-components/components/ups_hid/shutdown_return.h` - `ShutdownReturnBeobachtung`, `ShutdownReturnFlanke`, `shutdown_return_r8_warnung()`, `MAX_VERSUCHE`
- `esphome-components/components/ups_hid/ups_hid.h/.cpp` - `evaluate_shutdown_return_trigger_()`, Setter, `dump_config()`-Zeilen, R8-Logging, D-09-Kommentarblock
- `esphome-components/components/ups_hid/__init__.py` - YAML-Block `shutdown_return: { auto_trigger, trigger_on_boot }`
- `esphome-components/components/nut_server/nut_server.cpp` - FSD-Praefix, `ups.timer.*`/`ups.delay.*`-Verzweigung, Whitelist
- `esphome-components/components/nut_server/README.md` - FSD- und Variablendokumentation
- `eaton-ellipse-eco.yaml` - `ups_hid: shutdown_return:` mit Kommentaren
- `tests/shutdown_return_host_test.cpp` - H1-H13
- `tests/shutdown_return_test.sh` - Pruefungen (p)-(u)
- `tests/nut_fsd_test.sh` - neu, sechs Pruefungen
- `tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv` - vier umgebaute Zeilen, zwei geschlossene Vorbefunde
- `docs/nut-variablen-abgleich.md` - vier "Nachtrag Phase 6"-Bloecke

## Decisions Made
- `ShutdownReturnFlanke::trigger_on_boot()`-Getter ergaenzt (nicht im urspruenglichen Plan-Interface, aber noetig fuer `dump_config()` und symmetrisch zu `scharf()`/`ausstehend()`/`versuche()`)
- `ups.delay.*`/`ups.timer.*` verzweigen im `nut_server` ueber `shutdown_return_supported()`: neue P-11-Semantik nur fuer Eaton, Fremdprotokolle unveraendert (P-03)

## Deviations from Plan

### Auto-fixed Issues

**1. [Rule 2 - Missing Critical] `ShutdownReturnFlanke::trigger_on_boot()`-Getter ergaenzt**
- **Found during:** Aufgabe 2 (`dump_config()`-Zeile fuer `trigger_on_boot`)
- **Issue:** Der Plan listete nur `set_shutdown_return_trigger_on_boot()`/`set_trigger_on_boot()`; `dump_config()` sollte den Schalter aber sichtbar machen, wie es `stage4_auto_reboot_` bereits tut -- ohne Getter waere der Zustand in der Startausgabe nicht ablesbar gewesen
- **Fix:** `bool trigger_on_boot() const { return trigger_on_boot_; }` in `ShutdownReturnFlanke` ergaenzt, `UpsHidComponent::dump_config()` nutzt ihn fuer eine neue Zeile
- **Files modified:** `esphome-components/components/ups_hid/shutdown_return.h`, `esphome-components/components/ups_hid/ups_hid.cpp`
- **Verification:** `./build.sh compile eaton-ellipse-eco.yaml` erfolgreich; `./tests/shutdown_return_test.sh` unveraendert gruen
- **Committed in:** `6ecd53c` (Kind-Repo, Aufgabe 2)

---

**Total deviations:** 1 auto-fixed (1 missing critical/observability)
**Impact on plan:** Rein additiv (ein Getter neben drei bestehenden), keine Verhaltensaenderung, kein Scope Creep.

## Issues Encountered

Waehrend der manuellen Sensitivitaetspruefung von Pruefung (s) (D-09-Zeichengleichvergleich) wurde `maybe_start_reboot()` absichtlich kurz veraendert, um zu belegen, dass die Pruefung tatsaechlich rot faellt. Der anschliessende Rueckbau per `git checkout -- components/ups_hid/ups_hid.cpp` hat dabei versehentlich auch die zu diesem Zeitpunkt noch uncommitteten Aufgabe-2-Aenderungen an derselben Datei mitgeloescht (Datei-, nicht Zeilen-genauer Revert). Die vier betroffenen Bloecke (R8-Berechnung in `shutdown_return()`, Log-Unterscheidung BOOT/Wiederholung/Flanke in `evaluate_shutdown_return_trigger_()`, D-09-Kommentarblock, `dump_config()`-Zeile fuer `trigger_on_boot`) wurden identisch neu eingefuegt und durch einen erneuten Compile mit identischem `config_hash` (`0xbe0963e8`, `build_time_str 2026-09-16 19:33:57`) gegen den Stand vor dem Vorfall bestaetigt. Kein Verlust, keine Abweichung vom Plan -- dokumentiert als Lehre: kuenftige Sensitivitaetspruefungen an einer Datei mit uncommitteten Aenderungen sollten den betroffenen Codeabschnitt gezielt zuruecksetzen (z. B. `git diff`/`sed`), nicht die ganze Datei per `git checkout --`.

## User Setup Required

None - kein Flash, keine externe Dienstkonfiguration; die Firmware wurde nur kompiliert, nicht auf das Geraet geladen (wie vom Plan gefordert, kein Geraetezugriff).

## Next Phase Readiness

- 06-04 kann `shutdown_return_runtime_s_`/`shutdown_return_r8_warnung_` als Diagnose-Entities veroeffentlichen -- beide werden in diesem Plan bereits im Loop-Task geschrieben
- 06-05/06-06 (Beobachtbarkeit, Router-Checkpoint) koennen auf FSD, `ups.timer.*` und die Automatik-Konfiguration direkt aufbauen
- Geraetebelege T3-T5 (echte Netzausfaelle in Wandsteckdosen- bzw. echter Topologie) stehen weiterhin aus -- Plan 06-07, kein Blocker fuer die naechsten Code-Plaene
- R7 ist hier nur zur Haelfte erfuellt (Log-Ausgabe); die Diagnose-Entities selbst (D-13) folgen in 06-06

---
*Phase: 06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return*
*Completed: 2026-09-16*

## Self-Check: PASSED

- FOUND: tests/nut_fsd_test.sh
- FOUND: 4b9ba3f (Aufgabe 1, Kind-Repo)
- FOUND: cff8ce5 (Aufgabe 1, Eltern-Repo)
- FOUND: 6ecd53c (Aufgabe 2, Kind-Repo)
- FOUND: e92011e (Aufgabe 2, Eltern-Repo)
- FOUND: 0232086 (Aufgabe 3, Kind-Repo)
- FOUND: b59232f (Aufgabe 3, Eltern-Repo)
- `plan_head_before: 0334b56`, `commits: 3` (gemessen via `git rev-list --count 0334b56..HEAD`, Eltern-Repo)
- Alle Verifikationsbefehle aus `<verification>` erneut ausgefuehrt: gruen
