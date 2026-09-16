---
phase: 06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return
plan: 05
subsystem: infra
tags: [esphome, ota, nut, rollout, eaton-ellipse-eco]

# Dependency graph
requires:
  - phase: 06-04
    provides: Diagnose-Entities und Automatik/NUT-Kopplung des Power-Cycles, betriebsbereit zum Ausrollen
provides:
  - Phase-6-Stand (SHA f0b5c5b6989c) laeuft belegt auf dem einzigen Produktivgeraet
  - R4 am Geraet nachgewiesen (Flash-Neustart setzt/bricht keinen Countdown)
  - Ausgangslage und Nach-dem-Flash-Befund im Testprotokoll fuer 06-06/06-07
affects: [06-06, 06-07]

# Actuals (#2632)
actuals:
  tokens: 1800
  tasks: 3
  commits: 3
  plan_head_before: 8f58bf28618291163e3c99f347715e7ff8b78ac5

tech-stack:
  added: []
  patterns:
    - "Rollout-Checkpoint mit Anwenderentscheidung vor jedem OTA auf das einzige Produktivgeraet, gefolgt von einem Sicherheitsnetz aus 24 Lesungen im 5-s-Abstand direkt nach dem Neustart"

key-files:
  created: []
  modified:
    - docs/shutdown-return-geraetetests.md

key-decisions:
  - "Rollout-Freigabe: flash-b (Anwender, 2026-09-16) -- Router bleibt kein NUT-Client (D-20), kein Router-Ausfall in den Wandtests"
  - "Genau ein Flashversuch, kein zweiter ohne Ruecksprache -- eingehalten (upload_rc=0 im ersten Anlauf)"

patterns-established: []

requirements-completed: [R4]  # T6 blockiert (gemeinsame ID mit 06-06/06-07, siehe Deviations) -- REQUIREMENTS.md fuehrt R4/T6 nicht als Traceability-Zeile (wie bereits in 06-04-SUMMARY), rein informativ hier gefuehrt.

coverage:
  - id: D1
    description: "Vorflug und Ist-Aufnahme am laufenden Geraet ohne Eingriff (Aufgabe 1, bereits vor dieser Fortsetzung abgeschlossen und committet)"
    verification:
      - kind: manual_procedural
        ref: "tests/shutdown_return_vorflug.sh -> VORFLUG OK; Commit 27d1aa8"
        status: pass
    human_judgment: false
  - id: D2
    description: "Rollout- und Router-Umgang-Entscheidung des Anwenders im Testprotokoll festgehalten (Aufgabe 2, flash-b)"
    verification:
      - kind: manual_procedural
        ref: "grep 'Router-Umgang Wandtests: flash-b' docs/shutdown-return-geraetetests.md; Commit 13f78c7"
        status: pass
    human_judgment: false
  - id: D3
    description: "Flash auf das Produktivgeraet (SHA f0b5c5b6989c, upload_rc=0) und Nachweis, dass der Neustart keinen Countdown gesetzt/abgebrochen hat (R4)"
    requirement: "R4"
    verification:
      - kind: manual_procedural
        ref: "./upload.sh eaton-ellipse-eco.yaml -> upload_rc=0; 24x python3 tools/nut-vars.py im 5-s-Abstand -> durchgehend ups.timer.shutdown/-start=-1, kein FSD; Commit ce33afa"
        status: pass
    human_judgment: false
  - id: D4
    description: "HA-Weboberflaeche: Tasten 'USV Power-Cycle starten/abbrechen' unter Konfiguration sichtbar, Diagnose-Entities und 'USV-Ausgang an' korrekt, 'Restart' unveraendert vorhanden"
    verification: []
    human_judgment: true
    rationale: "Visuelle HA-UI-Pruefung (human-check im Aufgabe-3-<verify>) -- gemaess workflow.human_verify_mode=end-of-phase fuer die Phase-6-UAT-Konsolidierung vorgesehen, nicht in diesem Plan mid-flight geprueft."
  - id: D5
    description: "HA-Number-Entities 'Shutdown Delay'/'Start Delay' zeigen den Vorgabewert 60/30 s an"
    verification:
      - kind: manual_procedural
        ref: "/events-Strom: number/Shutdown Delay value=0, number/Start Delay value=0 (Ist), statt 60/30 (Soll)"
        status: fail
    human_judgment: true
    rationale: "Ungeklaerte Diskrepanz zwischen Entity-Anzeige (0 s) und internem Sollwert (60/90, korrekt fuer NUT/shutdown_return()) -- nicht auto-behoben, siehe Deviations. Braucht eine Entscheidung/Untersuchung vor T1 (06-06)."

# Metrics
duration: ~35min (diese Fortsetzung; Aufgabe 1 bereits zuvor abgeschlossen)
completed: 2026-09-16
status: complete
---

# Phase 6 Plan 5: Rollout auf das Produktivgeraet Summary

**Phase-6-Stand (SHA f0b5c5b6989c) laeuft auf dem einzigen Produktivgeraet; R4 ist mit 24 Lesungen im 5-s-Abstand belegt (kein Countdown durch den Flash-Neustart gesetzt oder abgebrochen), aber die HA-Number-Anzeigen "Shutdown Delay"/"Start Delay" zeigen 0 s statt der erwarteten 60/30 s -- ein dokumentierter, nicht behobener Befund fuer 06-06.**

## Performance

- **Duration:** ~35 min (diese Fortsetzung ab Aufgabe 2; Aufgabe 1 lief in einer fruehreren Sitzung und ist bereits committet)
- **Completed:** 2026-09-16T20:30:15Z
- **Tasks:** 3 (Aufgabe 1 vor dieser Fortsetzung abgeschlossen, Aufgabe 2 und 3 in dieser Fortsetzung)
- **Files modified:** 1 (`docs/shutdown-return-geraetetests.md`, ueber alle drei Aufgaben)

## Accomplishments
- Anwender hat den Rollout mit `flash-b` freigegeben (Router bleibt kein NUT-Client, D-20) und das im Testprotokoll festgehalten
- `./upload.sh eaton-ellipse-eco.yaml` lief im ersten und einzigen Anlauf mit `upload_rc=0` durch -- Bauzeit und Komponenten-SHA (`f0b5c5b6989c`) decken sich mit dem in Aufgabe 1 abgelesenen Stand, kein stiller Rollback (T-06-52)
- Sicherheitsnetz (24 Lesungen, 5 s Abstand) zeigt durchgehend `ups.timer.shutdown -1`, `ups.timer.start -1`, kein `FSD` -- R4 ist damit belegt, die Notfall-Taste war nicht noetig
- Dauermitschnitt lief unterbrechungsfrei weiter; Entity-Inventar (`inventar_rc=1`) faellt ausschliesslich auf die beiden vorab als "erst nach dem ersten Vorgang belegt" dokumentierten Entities
- NUT meldet die korrekten Sollwerte `ups.delay.shutdown 60` / `ups.delay.start 90` (E-01 "pause")
- Eine echte Diskrepanz gefunden und dokumentiert statt verschwiegen: die HA-Number-Entities zeigen 0 s statt 60/30 s (siehe Deviations)

## Task Commits

1. **Aufgabe 1: Vorflug und Ist-Aufnahme** - `27d1aa8` (docs) -- bereits vor dieser Fortsetzung abgeschlossen
2. **Aufgabe 2: Rollout freigeben** - `13f78c7` (docs)
3. **Aufgabe 3: Flashen und Nachweis fuehren** - `ce33afa` (docs)

**Plan metadata:** folgt mit diesem Commit (docs: complete plan)

## Files Created/Modified
- `docs/shutdown-return-geraetetests.md` - Ausgangslage (Aufgabe 1), Rollout-Freigabe (Aufgabe 2), Nach-dem-Flash-Befund inkl. Abweichung (Aufgabe 3)

## Decisions Made
- Rollout-Freigabe `flash-b`: Anwender entscheidet am Checkpoint dieses Plans, gestuetzt auf D-20 (Router dauerhaft kein NUT-Client) -- kein Router-Ausfall in den kommenden Wandtests
- Genau ein Flashversuch ohne Ruecksprache-Bedarf: `upload_rc=0` im ersten Anlauf, daher kein zweiter Versuch noetig

## Deviations from Plan

### Nicht auto-behobene Abweichung

**1. [Rule 4 -- Architektur/Untersuchung noetig] HA-Number-Entities "Shutdown Delay"/"Start Delay" zeigen 0 s statt 60/30 s**
- **Found during:** Aufgabe 3, Schritt 5 (Zustaende nach dem Flash)
- **Befund:** Der rohe `/events`-Strom des Geraets zeigt `{"id":"number/Shutdown Delay",...,"value":"0","state":"0 s"}` und dieselbe 0 fuer "Start Delay" -- nicht die laut D-01/E-01 erwarteten 60/30 s. Der fuer `shutdown_return()` und `ups.delay.*` tatsaechlich verwendete interne Sollwert ist dagegen korrekt: NUT meldet `ups.delay.shutdown 60`, `ups.delay.start 90`.
- **Warum nicht auto-behoben:** Beide moeglichen Abhilfen sind fuer diesen Plan ausdruecklich untersagt -- (a) den Wert ueber die HA-Number selbst auf 60 setzen waere eine Number-Bedienung, die die `must_haves.prohibitions`/`acceptance_criteria` dieses Plans ausdruecklich verbieten ("Kein Schaltvorgang, keine Number-Aenderung ... in diesem Plan"), und (b) ein Code-Fix mit erneutem OTA-Flash ist ohne Ruecksprache verboten ("kein zweiter Flashversuch ohne Ruecksprache"). Root-Cause-Hypothese (nicht abschliessend am Geraet verifizierbar, ohne genau diese verbotenen Schritte zu gehen): `UpsControlNumber::setup()` (`control_number.cpp:16-41`) laedt per `pref_.load()` einen unter demselben object_id-Hash gespeicherten alten NVS-Wert (0) und veroeffentlicht ihn per `publish_state()`, waehrend der interne atomare Sollwert (`shutdown_delay_setpoint_s_`/`start_delay_setpoint_s_`, `ups_hid.h:650-651`) aus einem ungeklaerten Grund beim Konstruktions-Default (`shutdown_return_vorgaben::SHUTDOWN_DELAY_SEC`/`START_DELAY_SEC` = 60/30) verblieben ist, statt durch `uebergebe_sollwert_()` auf denselben geladenen Wert gezogen zu werden -- Entity-Anzeige und interner Sollwert sind auseinandergelaufen.
- **Funktionale Einordnung:** Unkritisch fuer R4 und fuer die Automatik/den manuellen Trigger -- diese nutzen den korrekten internen Sollwert (60/90). Kritisch fuer die HA-Bedienbarkeit: ein Anwender, der "Shutdown Delay" in HA anschaut, sieht einen irrefuehrenden Wert.
- **Dokumentiert in:** `docs/shutdown-return-geraetetests.md` § Ausgangslage, Abschnitt "Nach dem Flash (Aufgabe 3)"
- **Committed in:** `ce33afa` (Aufgabe-3-Commit, Dokumentation der Abweichung)
- **Offen fuer:** Untersuchung/Entscheidung vor T1 (Plan 06-06) -- siehe STATE.md-Blocker

---

**Total deviations:** 1 dokumentiert, nicht auto-behoben (Root-Cause-Untersuchung erfordert Schritte, die dieser Plan ausdruecklich untersagt).
**Impact on plan:** Der sicherheitskritische Zweck des Plans (R4-Nachweis, kein stiller Rollback) ist vollstaendig erreicht. Die Abweichung betrifft die Bedienbarkeit der ESP-lokalen Sollwert-Numbers, nicht die Automatik oder den manuellen Trigger selbst.

## Issues Encountered
Keine ueber die oben dokumentierte Abweichung hinaus. Das automatisierte `<verify>` aus dem Plantext geht von einem gequoteten NUT-Ausgabeformat (`ups.delay.shutdown "60"`) aus; `tools/nut-vars.py` liefert tatsaechlich unquotiertes `ups.delay.shutdown 60` (Werkzeug-Output-Format, bereits in Aufgabe 1 als aktueller Stand dokumentiert). Die Pruefung wurde mit dem tatsaechlichen Ausgabeformat wiederholt und besteht (`ROLLOUT_OK`); die zugrundeliegenden Fakten (R4, kein FSD, Nach-dem-Flash-Abschnitt vorhanden) sind unveraendert erfuellt.

## User Setup Required
None - keine externe Diensteinrichtung noetig.

## Next Phase Readiness
- Der Phase-6-Stand laeuft belegt auf dem Produktivgeraet; 06-06 (T1/T2/T4, Wandsteckdosen-Tests) und 06-07 (T3/T5, echte Topologie) koennen anschliessen.
- **Blocker fuer 06-06:** Die Number-Entity-Diskrepanz (0 s statt 60/30 s) sollte vor T1 geklaert sein -- T1 nutzt den manuellen Trigger-Button, nicht die Numbers direkt, ist also funktional nicht blockiert, aber die HA-Anzeige der Sollwerte fuer T1/T2/T4 bleibt irrefuehrend, bis geklaert.
- T6 (Produktivwert-Wiederherstellung) bleibt offen -- der Produktivwert (20 %) ist in Aufgabe 1 festgehalten, die eigentliche Wiederherstellung ist Teil von 06-06/06-07 nach T3/T5.

---
*Phase: 06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return*
*Completed: 2026-09-16*

## Self-Check: PASSED

- `docs/shutdown-return-geraetetests.md` -- FOUND
- `.planning/phases/06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return/06-05-SUMMARY.md` -- FOUND
- Commits `27d1aa8`, `13f78c7`, `ce33afa`, `c992be9` -- FOUND in `git log --oneline --all`
- `git rev-list --count 8f58bf2..HEAD` = 4 (3 Aufgaben-Commits + SUMMARY-Commit)

## Nachtrag: Number-Registrierung

**Anwenderfreigabe:** 2026-09-16, Gap-Closure-Auftrag angehaengt an diesen Plan (vor Plan 06-06).

**Ursache:** `esphome-components/components/ups_hid/number.py`s `to_code()` rief nie
`cg.register_component(var, config)`, obwohl `UpsControlNumber` von `Component` erbt
(`control_number.h:24`). ESPHome hat `setup()`/`dump_config()` deshalb nie fuer die drei
`UpsControlNumber`-Instanzen (Shutdown/Start/Reboot Delay) aufgerufen -- kein NVS-Restore
(`pref_.load()`), kein `publish_state()`; der interne atomare Sollwert blieb beim
Konstruktions-Default (60/30) stehen, waehrend die HA-Number-Entities den nie gesetzten
Ausgangszustand `0 s` zeigten. Alle anderen ups_hid-Plattformen (`sensor.py`, `button.py`,
`binary_sensor.py`, `text_sensor.py`) registrieren bereits ordnungsgemaess -- `number.py` war die
einzige Plattform ohne diesen Aufruf.

**Fix-Commits:**
- Kind-Repo `esphome-components/` (Zweig `fix/hid-robustheit`), `60d504e`:
  `fix(06-05): delay-numbers als komponente registrieren`
- Eltern-Repo, `42e476a`: `test(06-05): registrierung der delay-numbers pruefen`
  (Regressionspruefung (z) in `tests/shutdown_return_test.sh`, Sensitivitaet gegen eine
  Vorfix-Kopie in der Scratchpad-Umgebung belegt)
- Eltern-Repo, `docs(06-05): korrektur-flash der delay-numbers belegen` (dieser Commit):
  Testprotokoll-Nachtrag und dieser SUMMARY-Abschnitt

**Vorflug vor dem Korrektur-Flash:** `VORFLUG OK` (alle Schritte gruen, inkl. Compile).

**Flash:** `./upload.sh eaton-ellipse-eco.yaml` -- `upload_rc=0` im ersten und einzigen Anlauf.
Bauzeit `2026-09-16 20:40:06 +0000`, Komponenten-SHA `60d504ec82fc`.

**Sicherheitsnetz (24 Lesungen, 5 s Abstand, 20:42:51Z-20:46:22Z):** 23 von 24 Lesungen zeigen
durchgehend `ups.timer.shutdown -1`, kein `FSD`. Eine einmalige Verbindungsluecke bei Lesung 4
(kein Wert erfasst, kein Countdown gemeldet) -- kein Wert `>= 0` an irgendeinem Zeitpunkt. R4
bleibt belegt. Details: `docs/shutdown-return-geraetetests.md` § "Nach dem Korrektur-Flash
(Number-Registrierung)".

**Beweis der Korrektur:** Entity-Inventar (`inventar_rc=1`, FAIL ausschliesslich fuer die beiden
vorab dokumentierten Ausnahmen) zeigt `number:shutdown = 60 s` und `number:start = 30 s` (vorher
`0 s`) -- deckungsgleich mit dem bereits vorher korrekten internen Sollwert
(`ups.delay.shutdown 60`, `ups.delay.start 90`).

**Ergebnis:** Die urspruengliche ABWEICHUNG dieses Plans (HA-Number-Entities zeigten 0 s statt
60/30 s) ist behoben. Der zugehoerige STATE.md-Blocker ist aufgeloest. Der 06-05-Blocker fuer
06-06 ("Number-Entity-Diskrepanz sollte vor T1 geklaert sein") ist damit erledigt.
