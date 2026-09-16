---
phase: 06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return
plan: 04
subsystem: firmware-ups_hid
tags: [shutdown.return, diagnose-entities, ha-observability, docs, vorflug, esphome]

requires:
  - phase: 06-03
    provides: "UpsHidComponent::shutdown_return()/shutdown_return_cancel() mit Sperren, Readback, R8-Warnung, Automatik-Zustandsmaschine, nut_server-FSD"
provides:
  - "publish_shutdown_return_state_(): Diagnose-Entities Ausloeser (D-13), Ergebnis inkl. Ablehnungsgrund (R7), Restlaufzeit beim Ausloesen, R8-Warnung -- vor dem ersten SET_REPORT bzw. sofort nach dem Readback veroeffentlicht (P-15)"
  - "binary_sensor:output_on aus power.output_voltage_valid() (D-14) -- 'online' sagt nichts ueber den Ausgang (F-08)"
  - "docs/shutdown-return.md: vollstaendige Betriebsdokumentation (Ablauf, Bedienung, Konfiguration, Automatik-Regeln, Router/NUT, Stufe-4-Zusammenspiel, Outlet-Varianten nur dokumentiert, Grenzen der Beobachtbarkeit)"
  - "docs/shutdown-return-geraetetests.md: Testprotokoll-Geruest T1-T6 mit D-17-Verdikt"
  - "tests/shutdown_return_vorflug.sh: buendelt alle geraetefreien Gates der Phase plus Compile in einem Lauf, prueft sauberen Kind-Repo-Stand"
affects: [06-05, 06-06, 06-07]

actuals:
  tokens: 18892
  tasks: 3
  commits: 3
  plan_head_before: a3bb8e1aac58e8ea8fc8408aa5a33d302fc4d29d

tech-stack:
  added: []
  patterns:
    - "printf-artiger Ergebnis-Puffer (setze_shutdown_return_ergebnis_(), vsnprintf in char[192]) fuer eine text_sensor-Entity, die sowohl Erfolg mit gesendeten Werten/Readback als auch jede Ablehnung mit Grund tragen muss -- Muster fuer kuenftige Diagnose-Freitext-Entities mit mehreren moeglichen Quellen"
    - "Diagnose-Entity-Veroeffentlichung doppelt verdrahtet: unbedingt aus update() (Ruhezustand nach dem Boot) UND unmittelbar aus dem Ereignis selbst, VOR dem eigentlichen Seiteneffekt (P-15) -- Muster fuer jede kuenftige Aktion, die das Geraet ueberleben koennte, ohne dass der naechste Poll mehr laeuft"

key-files:
  created:
    - docs/shutdown-return.md
    - docs/shutdown-return-geraetetests.md
    - tests/shutdown_return_vorflug.sh
  modified:
    - esphome-components/components/ups_hid/constants_ups.h
    - esphome-components/components/ups_hid/ups_hid.h
    - esphome-components/components/ups_hid/ups_hid.cpp
    - esphome-components/components/ups_hid/sensor.py
    - esphome-components/components/ups_hid/binary_sensor.py
    - esphome-components/components/ups_hid/text_sensor.py
    - esphome-components/components/ups_hid/README.md
    - eaton-ellipse-eco.yaml
    - tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv
    - tests/shutdown_return_test.sh

key-decisions:
  - "shutdown_return_seit_start_ (bool) statt der 0-als-Sentinel-Konvention von millis_since_last_read() fuer millis_since_shutdown_return() -- millis() kann frueh im Boot legitim 0 sein, ein Schreibzugriff in genau dieser Millisekunde waere sonst als 'nie geschrieben' missgedeutet worden"
  - "Ergebnis-Text wird erst NACH dem Readback zusammengesetzt (nicht schon beim Schreiben), damit er den tatsaechlichen Readback-Wert traegt, nicht nur die gesendeten Werte -- Pruefung (x) erzwingt das strukturell (setze_shutdown_return_ergebnis_(\"ok muss textuell nach shutdown_return_readback_( stehen)"
  - "tests/shutdown_return_vorflug.sh laesst tests/recovery_entkopplung_test.sh und tests/diagnose_entities_test.sh bewusst aus -- beide tragen je einen Vorbefund, der schon vor Phase 6 rot war (06-UNTERSUCHUNGSBERICHT.md § Luecken); ein rotes Vorflug-Ergebnis wegen eines Alt-Befunds waere irrefuehrend direkt vor dem Flash"

patterns-established:
  - "Doppelte Veroeffentlichungsstelle fuer Diagnose-Entities: unbedingt aus update() (Ruhezustand) + unmittelbar aus der Aktion selbst vor dem seiteneffektbehafteten Schritt (P-15) -- siehe key-files/tech-stack oben"

requirements-completed: [R5, R7, R8]

coverage:
  - id: D1
    description: "Diagnose-Entities fuer Ausloeser, Zeitpunkt, Ergebnis (inkl. gesendeter Werte und Readback), RunTimeToEmpty beim Ausloesen und R8-Warnung stehen vor dem Abschalten in HA (R7, D-13, P-15)"
    requirement: "R7"
    verification:
      - kind: integration
        ref: "tests/shutdown_return_test.sh#(v),(x)"
        status: pass
      - kind: integration
        ref: "tests/hid_coverage_test.sh"
        status: pass
    human_judgment: true
    rationale: "Dass die Entities tatsaechlich VOR dem realen Abschalten in HA ankommen (nicht nur textuell vor dem SET_REPORT im Code stehen) ist nur am Geraet zu pruefen -- T1 in docs/shutdown-return-geraetetests.md"
  - id: D2
    description: "Auch abgelehnte Aufrufe (laufender Countdown, veraltete Daten, E-01-Ablehnung, kein Protokoll) stehen mit Grund im Ergebnis-Text"
    verification:
      - kind: unit
        ref: "tests/shutdown_return_test.sh#(x)"
        status: pass
    human_judgment: false
  - id: D3
    description: "USV-Ausgang an (binary_sensor:output_on) folgt output_voltage_valid() aus Report 0x0E, wird nicht veroeffentlicht solange keine Ausgangsspannung gelesen wurde (D-14, P-12)"
    requirement: "R7"
    verification:
      - kind: unit
        ref: "tests/shutdown_return_test.sh#(w)"
        status: pass
      - kind: integration
        ref: "tests/hid_coverage_test.sh"
        status: pass
    human_judgment: true
    rationale: "Ob Output Voltage tatsaechlich zuverlaessig Ein-/Ausschalten des Ausgangs abbildet (A2) ist nicht gemessen -- Geraetepruefung in T1 (06-06/06-07)"
  - id: D4
    description: "Diagnose-Entities dieser Phase veralten nicht im USB-Ausfall (Gruppe DIAGNOSE); die R8-Warnung wird nicht bei jedem Poll auf false zurueckgeschrieben"
    verification:
      - kind: unit
        ref: "tests/shutdown_return_test.sh#(w)"
        status: pass
    human_judgment: false
  - id: D5
    description: "docs/shutdown-return.md beschreibt Bedienung, Automatik, Router-Kopplung ueber FSD, Zusammenspiel mit Stufe 4, die nur dokumentierte Outlet-Gruppen-Variante und die Grenzen der Beobachtbarkeit"
    verification:
      - kind: other
        ref: "grep der neun H2-Abschnitte + Zeilenzahl (>=80) im Plan-Verify"
        status: pass
    human_judgment: false
  - id: D6
    description: "docs/shutdown-return-geraetetests.md ist das Testprotokoll-Geruest fuer T1-T6 mit Erwartungswerten gemaess E-01 und einer Zeile 'D-17-Verdikt: offen'"
    verification:
      - kind: other
        ref: "grep -q '^D-17-Verdikt: offen$' + grep -c '^Verdikt: offen$' == 6"
        status: pass
    human_judgment: false
  - id: D7
    description: "tests/shutdown_return_vorflug.sh buendelt alle geraetefreien Gates der Phase samt Compile in einem Lauf und endet mit 'VORFLUG OK'"
    verification:
      - kind: integration
        ref: "tests/shutdown_return_vorflug.sh"
        status: pass
    human_judgment: false

duration: ~42min
completed: 2026-09-16
status: complete
---

# Phase 6 Plan 4: Beobachtbarkeit und Betriebsreife Summary

**Diagnose-Entities fuer Ausloeser/Zeitpunkt/Ergebnis/Restlaufzeit/R8-Warnung des Power-Cycles stehen vor dem Abschalten in HA, dazu USV-Ausgang-an aus Output Voltage, Betriebsdokumentation, Testprotokoll-Geruest T1-T6 und ein Vorflug-Skript, das alle geraetefreien Gates der Phase samt Compile in einem Lauf pruest.**

## Performance

- **Duration:** ~42 min
- **Started:** 2026-09-16T19:20:00Z (geschaetzt)
- **Completed:** 2026-09-16T20:02:00Z
- **Tasks:** 3
- **Files modified:** 13 (7 im Kind-Repo, 6 im Eltern-Repo, davon 3 neu)

## Accomplishments

- `UpsHidComponent::millis_since_shutdown_return()`/`publish_shutdown_return_state_()`: Ausloeser
  (`auto`/`boot`/`manuell`/`abbruch`, `keiner` seit dem Start) und Zeitpunkt werden VOR dem ersten
  `SET_REPORT` festgehalten und veroeffentlicht -- unbedingt aus `update()` (Ruhezustand nach dem
  Boot) und zusaetzlich unmittelbar aus `shutdown_return()`/`shutdown_return_cancel()` (D-13, P-15)
- `setze_shutdown_return_ergebnis_()` (printf-artig, `vsnprintf` in `char[192]`): jeder
  Sperr-Ruecksprung (kein Protokoll, nicht unterstuetzt, veraltet, Readback unbekannt, Countdown
  laeuft, E-01-Ablehnung) traegt seinen Grund; Erfolg/Fehlschlag tragen gesendete Werte und
  Readback, gebaut ERST nach `shutdown_return_readback_()` -- Pruefung (x) erzwingt diese
  Reihenfolge strukturell
- Neue Entities: `sensor:shutdown_return_runtime` (RunTimeToEmpty beim Ausloesen, nur bei
  gueltigem Wert veroeffentlicht), `binary_sensor:shutdown_return_warning` (R8, nicht aus
  `update_sensors()` gespeist -- `continue`-Zweig wie `usb_recovery_given_up`),
  `binary_sensor:output_on` (D-14, aus `power.output_voltage_valid()`, Report 0x0E, P-12),
  `text_sensor:shutdown_return_result` (Ergebnis mit Grund/Readback)
- `klassifiziere_sensor()`/`klassifiziere_binary_sensor()`/`klassifiziere_text_sensor()`: alle vier
  neuen Diagnose-Typen in Gruppe DIAGNOSE eingeordnet, `output_on` bleibt bewusst MESSWERT (echter
  Momentanwert aus `ups_data_`, keine Komponenten-Diagnose)
- `eaton-ellipse-eco.yaml`: sechs neue Entities (`Shutdown-Return Ausloeser`, `Shutdown-Return
  Ergebnis`, `Shutdown-Return Restlaufzeit beim Ausloesen`, `Shutdown-Return R8-Warnung`,
  `USV-Ausgang an`, Zeitstempel-Template `Letzter Shutdown-Return` mit 5-s-Takt statt der sonst
  ueblichen 10 s, damit der Zeitpunkt sicher vor dem Abschalten in HA steht)
- `docs/shutdown-return.md` (neu, 200 Zeilen): neun H2-Abschnitte -- Zweck, Ablauf, Bedienung
  (Tabelle mit allen Entity-Namen woertlich aus der YAML), Konfiguration, Regeln der Automatik
  (H1-H13 als Beleg), Router ueber NUT (D-20-Stand: NUT am Router dauerhaft deaktiviert),
  Zusammenspiel mit Erholungsstufe 4 (D-09-Kommentarblock woertlich uebernommen), Outlet-Gruppen
  (nur dokumentiert, nicht umgesetzt), Grenzen der Beobachtbarkeit
- `docs/shutdown-return-geraetetests.md` (neu, 199 Zeilen): T1, T2, T4, D-17-Verdikt, T3, T5, T6 in
  dieser Reihenfolge (D-17: T1 muss vor T3 in echter Topologie feststehen), je sechs
  `Verdikt: offen`-Zeilen, Abschnitt fuer Entities, die vor dem ersten Vorgang ohne Wert bleiben
- `tests/shutdown_return_vorflug.sh` (neu, ausfuehrbar): buendelt zehn Schritte (neun bestehende
  Tests + `./build.sh compile`) ohne beim ersten Fehlschlag abzubrechen, plus Pruefung, dass
  `esphome-components/` sauber committet ist (Vorbedingung von `upload.sh`, Exitcode 6); endet mit
  `VORFLUG OK`/Exitcode 0 oder der Fehlerzahl/Exitcode 1
- `esphome-components/components/ups_hid/README.md`: neue Sektion `shutdown_return:` (power_action-
  Buttons, ESP-lokale Delay-Numbers, Semantik der neuen Sensor-/Binary-/Text-Typen, nur Eaton
  unterstuetzt, P-03), Platform-Types-Uebersicht ergaenzt

## Task Commits

Each task was committed atomically, getrennt nach Repo (Kind-Repo `esphome-components/`, Zweig
`fix/hid-robustheit`; Eltern-Repo dieser Zweig):

1. **Aufgabe 1: Ausloeser und Zeitpunkt des letzten Schreibzugriffs bis in HA durchstechen** (`type: tracer`)
   - Kind-Repo: `05f3744` (feat) -- constants_ups.h, text_sensor.py, ups_hid.h/.cpp
   - Eltern-Repo: `ed4cc3c` (feat) -- eaton-ellipse-eco.yaml, hid-coverage-Tabelle, Pruefung (v)
   - Tracer-Feedback-Gate: `<verify>` re-run nach dem Commit (nur `<automated>`, `human_verify_mode: end-of-phase`), alle drei Kommandos gruen -- Expansion ohne Checkpoint fortgesetzt
2. **Aufgabe 2: Ergebnis, RunTimeToEmpty, R8-Warnung und "USV-Ausgang an" als Entities**
   - Kind-Repo: `1a45849` (feat) -- constants_ups.h, sensor.py, binary_sensor.py, text_sensor.py, ups_hid.h/.cpp
   - Eltern-Repo: `cabc1a5` (feat) -- eaton-ellipse-eco.yaml, hid-coverage-Tabelle, Pruefungen (w)-(y)
3. **Aufgabe 3: Betriebsdoku, Testprotokoll-Geruest und Vorflug-Skript**
   - Kind-Repo: `f0b5c5b` (docs) -- README.md
   - Eltern-Repo: `f70e901` (docs) -- docs/shutdown-return.md, docs/shutdown-return-geraetetests.md, tests/shutdown_return_vorflug.sh (neu)

_Kein TDD-Modus aktiv (`workflow.tdd_mode` nicht gesetzt); alle drei Aufgaben liefen als `type: auto`/`type: tracer`, nicht als RED/GREEN-Zyklus._

## Files Created/Modified

- `docs/shutdown-return.md` - Betriebsdokumentation (neu)
- `docs/shutdown-return-geraetetests.md` - Testprotokoll-Geruest T1-T6 (neu)
- `tests/shutdown_return_vorflug.sh` - Buendel aller geraetefreien Gates plus Compile (neu)
- `esphome-components/components/ups_hid/constants_ups.h` - vier neue Typkonstanten
- `esphome-components/components/ups_hid/ups_hid.h` - `millis_since_shutdown_return()`, `publish_shutdown_return_state_()`, `setze_shutdown_return_ergebnis_()`, neue Member
- `esphome-components/components/ups_hid/ups_hid.cpp` - Diagnose-Veroeffentlichung, Ergebnis-Text je Sperr-/Erfolgs-/Fehlerpfad, `update_sensors()`-Erweiterung, Klassifizierung
- `esphome-components/components/ups_hid/sensor.py`/`binary_sensor.py`/`text_sensor.py` - vier neue Typen
- `esphome-components/components/ups_hid/README.md` - `shutdown_return:`-Sektion, Platform-Types
- `eaton-ellipse-eco.yaml` - sechs neue Entities
- `tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv` - sechs neue Zeilen
- `tests/shutdown_return_test.sh` - Pruefungen (v)-(y)

## Decisions Made

- `shutdown_return_seit_start_` (bool) statt der 0-Sentinel-Konvention aus `millis_since_last_read()`
  fuer `millis_since_shutdown_return()`, weil `millis()` frueh im Boot legitim 0 sein kann
- Ergebnis-Text wird erst nach dem Readback gebaut, nicht beim Schreiben selbst (Pruefung (x))
- `tests/shutdown_return_vorflug.sh` laesst `recovery_entkopplung_test.sh`/`diagnose_entities_test.sh`
  bewusst aus (Vorbefunde vor Phase 6, siehe Kommentarkopf des Skripts und
  `06-UNTERSUCHUNGSBERICHT.md` § Luecken)

## Deviations from Plan

None - plan executed exactly as written.

## Issues Encountered

Beim ersten Anlauf von Aufgabe 2 stand `setze_shutdown_return_ergebnis_(` mit einem Zeilenumbruch
vor dem Formatstring -- Pruefung (x) sucht das literale Substring `setze_shutdown_return_ergebnis_("ok`
ohne Whitespace und schlug deshalb zunaechst fehl. Behoben durch Umformatierung auf eine Zeile,
Pruefung danach gruen. Kein Verhaltensunterschied, rein kosmetisch.

## User Setup Required

None - kein Flash, keine externe Dienstkonfiguration; nur Compile (`./build.sh compile`), kein
Geraetezugriff, wie vom Plan gefordert.

## Next Phase Readiness

- Beobachtbarkeit (Erfolgskriterium 4) ist vollstaendig im Code: Ausloeser, Zeitpunkt, gesendete
  Werte, Readback und RunTimeToEmpty stehen als Entities in HA, ebenso die R8-Warnung
- `docs/shutdown-return.md` und `docs/shutdown-return-geraetetests.md` liegen fuer den
  Geraetetermin (06-07) bereit; `tests/shutdown_return_vorflug.sh` ist das direkt vor dem Flash
  auszufuehrende Gate (06-05 nutzt es)
- Offene Geraetefragen bleiben unveraendert: A2 (Output Voltage als Quelle fuer USV-Ausgang an),
  A3 (Mindestladung fuer Auto-Restart), Zeitgeber-Semantik von DelayBeforeStartup -- alle drei
  klaert T1 (06-07)
- Kein Blocker fuer 06-05 (Router-Checkpoint/Rollout-Vorbereitung)

---
*Phase: 06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return*
*Completed: 2026-09-16*

## Self-Check: PASSED

- FOUND: docs/shutdown-return.md
- FOUND: docs/shutdown-return-geraetetests.md
- FOUND: tests/shutdown_return_vorflug.sh
- FOUND: 05f3744 (Aufgabe 1, Kind-Repo)
- FOUND: ed4cc3c (Aufgabe 1, Eltern-Repo)
- FOUND: 1a45849 (Aufgabe 2, Kind-Repo)
- FOUND: cabc1a5 (Aufgabe 2, Eltern-Repo)
- FOUND: f0b5c5b (Aufgabe 3, Kind-Repo)
- FOUND: f70e901 (Aufgabe 3, Eltern-Repo)
- `plan_head_before: a3bb8e1aac58e8ea8fc8408aa5a33d302fc4d29d`, `commits: 3` (gemessen via `git rev-list --count a3bb8e1..HEAD`, Eltern-Repo)
- Alle Verifikationsbefehle aus `<verification>` erneut ausgefuehrt: `./tests/shutdown_return_vorflug.sh` endet mit `VORFLUG OK`; `./tests/diagnose_entities_test.sh` unveraendert mit genau dem einen Vorbefund; kein Flash, kein Geraetezugriff
