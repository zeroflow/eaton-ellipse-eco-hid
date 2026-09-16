---
phase: 06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return
plan: 01
subsystem: firmware-untersuchung
tags: [hid-deskriptor, usb-hid, eaton, nut, shutdown.return, dokumentation]

requires: []
provides:
  - "Geraetefreier Deskriptor-Beleg (tests/shutdown_return_deskriptor_test.sh) fuer Report-IDs, Bitbreiten, Einheiten und Skalierung der Delay-/Status-/Laufzeit-Usages, gegen die Code-Konstanten abgeglichen"
  - "06-UNTERSUCHUNGSBERICHT.md mit Ist-Verhalten (F-01..F-11), Deskriptor-Beleg, NUT-Referenz, Luecken, gewaehltem Implementierungsweg (P-01..P-16) und Risiken"
  - "Entscheidung E-01 (Variante pause) festgehalten -- entsperrt 06-02 fuer den ersten Schreibpfad"
affects: [06-02, 06-03, 06-04, 06-05, 06-06, 06-07]

actuals:
  tokens: 6399
  tasks: 3
  commits: 3
  plan_head_before: e015eeaeacd7c4c65348f1acefe42b2101d8b340

tech-stack:
  added: []
  patterns:
    - "Statischer, geraetefreier Regressionstest gegen eine eingecheckte HID-Deskriptor-Fixture (Muster tests/recovery_entkopplung_test.sh), inkl. Cross-Check gegen Report-ID-Konstanten und Bitmasken im Kind-Repo"

key-files:
  created:
    - tests/shutdown_return_deskriptor_test.sh
    - .planning/phases/06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return/06-UNTERSUCHUNGSBERICHT.md
  modified: []

key-decisions:
  - "E-01 = pause: shutdown_return schreibt 0x0A (DelayBeforeStartup) = Shutdown Delay + Start Delay, danach 0x09 (DelayBeforeShutdown) = Shutdown Delay -- Vorgaben aus D-01 (60/30 s) bleiben unveraendert, eine Fehlkonfiguration 'Start kleiner als Shutdown' wird durch die Formel strukturell unmoeglich."

requirements-completed: [R1, R6, R8]

coverage:
  - id: D1
    description: "Deskriptor-Beleg fuer DelayBeforeShutdown/DelayBeforeStartup/RunTimeToEmpty/PresentStatus-Bits/RemainingCapacityLimit/Output.Voltage samt Cross-Check gegen protocol_eaton.h/.cpp-Konstanten"
    requirement: "R1"
    verification:
      - kind: other
        ref: "tests/shutdown_return_deskriptor_test.sh"
        status: pass
    human_judgment: false
  - id: D2
    description: "Untersuchungsbericht mit Ist-Verhalten, Deskriptor-Beleg, NUT-Referenz, Luecken und gewaehltem Implementierungsweg fuer die Plaene 06-02 bis 06-07"
    verification:
      - kind: manual_procedural
        ref: "grep-Pruefung aller sieben H2-Abschnitte und Marken F-01..F-11/P-01..P-16 gegen 06-UNTERSUCHUNGSBERICHT.md (siehe Task-2-<verify>)"
        status: pass
    human_judgment: true
    rationale: "Die inhaltliche Richtigkeit der Fundstellen und Schlussfolgerungen (Ist-Verhalten, Luecken, gewaehlter Weg) ist eine Bewertungsfrage, keine reine Formatpruefung -- ein grep bestaetigt nur Struktur und Markenvollstaendigkeit, nicht die fachliche Aussage."
  - id: D3
    description: "Entscheidung E-01 (Variante pause) im Bericht festgehalten, entsperrt 06-02 ohne Rueckfrage"
    requirement: "R8"
    verification:
      - kind: other
        ref: "grep -E '^E-01-Variante: pause$' 06-UNTERSUCHUNGSBERICHT.md"
        status: pass
    human_judgment: false

duration: ~11min
completed: 2026-09-16
status: complete
---

# Phase 6 Plan 1: Deskriptor-Untersuchung und E-01-Entscheidung Summary

**Geraetefreier HID-Deskriptor-Beleg fuer die shutdown.return-Usages (Report 0x09/0x0A/0x06/0x01/0x08/0x0E) mit Code-Cross-Check, Untersuchungsbericht und die festgehaltene E-01-Entscheidung (pause).**

## Performance

- **Duration:** ~11 min
- **Started:** 2026-09-16T18:45:00Z (geschaetzt)
- **Completed:** 2026-09-16T18:55:49Z
- **Tasks:** 3
- **Files modified:** 2 (beide neu angelegt)

## Accomplishments
- Neuer Test `tests/shutdown_return_deskriptor_test.sh` belegt aus der eingecheckten Fixture
  (`tests/fixtures/eaton-ellipse-eco.rdesc.hex`) alle geforderten Deskriptor-Fakten: 32-Bit-Felder
  fuer DelayBeforeShutdown/DelayBeforeStartup mit `logical_min=-1`, `logical_max=2147483647`,
  Unit 4097 (Sekunden), Exponent 0; RunTimeToEmpty 32 Bit ab Offset 8; die Statusbits
  ACPresent/BelowRemainingCapacityLimit/Charging/Discharging auf Offset 0/1/2/4 und
  ShutdownImminent als 8-Bit-Feld ab Offset 16; keine Usage `DelayBeforeReboot`/`AutomaticRestart`;
  keine Outlet-eigenen Delays -- 21 `ok`-Zeilen, Exitcode 0, Gegenprobe (manipulierter Sollwert)
  faellt zuverlaessig rot.
- Report-ID-Konstanten (`DELAY_SHUTDOWN_REPORT_ID` u.a.) und die `EATON_PRESENT_*`-Bitmasken in
  `esphome-components/components/ups_hid/protocol_eaton.h/.cpp` gegen den Deskriptor-Beleg
  gegengeprueft -- keine Abweichung gefunden.
- `06-UNTERSUCHUNGSBERICHT.md` mit allen sieben geforderten Abschnitten geschrieben: Ist-Verhalten
  (F-01..F-11 mit Fundstellen), Deskriptor-Beleg-Tabelle, NUT-Referenz (`usbhid-ups.c`,
  `mge-hid.c`, "must be greater than offdelay"), elf nummerierte Luecken plus die drei bereits vor
  Phase 6 roten Vorbefunde der Testsuite, der Implementierungsweg fuer 06-02 bis 06-07 mit den
  Planer-Entscheidungen P-01..P-16, die E-01-Optionen und die Risiken.
- E-01 entschieden: `E-01-Variante: pause` eingetragen (Anwenderentscheidung 2026-09-16,
  06-CONTEXT.md D-19) -- 06-02 kann die shutdown_return-Formel ohne Rueckfrage umsetzen.

## Task Commits

Each task was committed atomically:

1. **Aufgabe 1: Deskriptor-Beleg durchstechen** - `b0da2cd` (test)
2. **Aufgabe 2: Untersuchungsbericht schreiben** - `22a83af` (docs)
3. **Aufgabe 3: E-01 entscheiden** - `c56f3c1` (docs)

_Kein TDD-Plan -- keine Mehrfach-Commits je Aufgabe._

## Files Created/Modified
- `tests/shutdown_return_deskriptor_test.sh` - Zehn Pruefgruppen (21 ok-Zeilen) gegen die
  Deskriptor-Fixture, inkl. Cross-Check gegen `protocol_eaton.h`/`.cpp`
- `.planning/phases/06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return/06-UNTERSUCHUNGSBERICHT.md` -
  Untersuchungsbericht mit Ist-Verhalten, Deskriptor-Beleg, NUT-Referenz, Luecken,
  Implementierungsweg, E-01-Entscheidung und Risiken

## Decisions Made
- E-01 = `pause` (siehe Frontmatter `key-decisions`) -- bereits vom Anwender am 2026-09-16 nach
  der Planung entschieden (06-CONTEXT.md D-19); Aufgabe 3 hat sie nur eingetragen, keine neue
  Entscheidung getroffen.

## Deviations from Plan

None - plan executed exactly as written.

## Issues Encountered

Die drei bestehenden Test-Skripte (`tests/hid_coverage_test.sh`, `tests/recovery_entkopplung_test.sh`,
`tests/diagnose_entities_test.sh`) wurden wie in Aufgabe 2 vorgesehen ausgefuehrt, um den
tatsaechlichen roten Zustand zu dokumentieren. Alle drei liefen mit Exitcode 0 trotz gemeldeter
FAIL-Zeilen (die Skripte zaehlen diese bestimmten Befunde nicht in den Exitcode). Das ist ein
Vorbefund aus vorherigen Phasen, ausdruecklich nicht Gegenstand dieses Plans -- im Bericht unter
"Luecken" mit der tatsaechlich beobachteten Ausgabe dokumentiert, nicht behoben.

## User Setup Required

None - keine externe Dienstkonfiguration erforderlich.

## Next Phase Readiness

- 06-02 kann den ersten Schreibpfad (neuer `power_action`-Button-Typ fuer `shutdown_return`/`cancel`)
  ohne Rueckfrage bauen -- E-01 ist entschieden, die Deskriptor-Fakten sind belegt.
- Keine Blocker fuer 06-02 bis 06-07 aus diesem Plan.

---
*Phase: 06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return*
*Completed: 2026-09-16*

## Self-Check: PASSED

- FOUND: tests/shutdown_return_deskriptor_test.sh
- FOUND: .planning/phases/06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return/06-UNTERSUCHUNGSBERICHT.md
- FOUND: b0da2cd (Aufgabe 1)
- FOUND: 22a83af (Aufgabe 2)
- FOUND: c56f3c1 (Aufgabe 3)
- `plan_head_before: e015eeaeacd7c4c65348f1acefe42b2101d8b340`, `commits: 3` (gemessen via `git rev-list --count`)
