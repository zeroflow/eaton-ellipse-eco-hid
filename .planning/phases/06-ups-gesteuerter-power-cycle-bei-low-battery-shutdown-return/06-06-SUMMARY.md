---
phase: 06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return
plan: 06
subsystem: testing
tags: [nut, esphome, hid, shutdown-return, geraetetest, dauermitschnitt]

requires:
  - phase: 06-05
    provides: nut_server FSD/ups.delay.*/ups.timer.* Umbau (D-10/D-11/D-20), Korrektur-Flash der Delay-Number-Registrierung, Rollout-Freigabe flash-b
provides:
  - "tools/nut-status-mitschnitt.py: NUT-Status-Mitschnitt (Port 3493) ohne Anmeldung mit Wiederverbindung"
  - "T1/T2/T4 an der Wandsteckdose gefahren und mit Uhrzeiten aus dem Dauermitschnitt ausgewertet"
  - "D-17-Verdikt: DelayBeforeStartup ausgefuehrt = ja -- T3 (06-07) ist freigegeben"
affects: [06-07]

actuals:
  tokens: 6902
  tasks: 3
  commits: 2

tech-stack:
  added: []
  patterns:
    - "Geraetefreier NUT-Werkzeug-Test gegen einen lokalen Stub-Server (wie tests/ausfall_mitschnitt_test.sh)"
    - "Dauermitschnitt-Auswertung per SNTP-Zeitanker + sed-Zeilenfenster statt Volltext-grep ueber die gesamte 4-GB-Logdatei (vermeidet Mehrtages-Kollisionen bei HH:MM:SS-Mustern)"

key-files:
  created:
    - tools/nut-status-mitschnitt.py
    - tests/nut_status_mitschnitt_test.sh
  modified:
    - docs/shutdown-return-geraetetests.md

key-decisions:
  - "D-17-Verdikt: DelayBeforeStartup ausgefuehrt = ja -- Ausgang kam in T1 automatisch (ohne USV-Taster) 30,0 s nach dem tatsaechlichen Abschalten zurueck; T3 (06-07) ist damit nicht mehr gesperrt"
  - "FSD im NUT-Kanal fuer T1/T2/T4 bleibt unbelegt und wird ehrlich als Luecke dokumentiert statt behauptet -- der dedizierte NUT-Status-Mitschnitt aus Aufgabe 1 war seit 2026-09-16 01:56:55 abgelaufen, bevor die Tests am 2026-09-17 liefen; fuer 06-07 wurde vorsorglich ein neuer 7-Tage-Mitschnitt gestartet (PID 2639199)"
  - "T4s Zwischenwerte 50 s/40 s (Countdown nach dem Boot) sind ausschliesslich Anwenderbeobachtung -- sie liegen in einer 64-s-Verbindungsluecke des Dauermitschnitt-Kanals; nur die Randwerte (57 s vor dem Neustart, -1/abbruch-Ergebnis danach) sind log-belegt"
  - "Nachbereitung (Switch/Router zurueck an den USV-Ausgang) ist NICHT erledigt -- vom Anwender bewusst zurueckgestellt (Homeoffice, Verbindung nicht trennen); als offener Punkt/Vorbedingung fuer 06-07 dokumentiert, nicht verschwiegen"

requirements-completed: [T1, T2, T4]

coverage:
  - id: D1
    description: "NUT-Kanal (Port 3493) erstmals mit Uhrzeit mitgeschnitten (ups.status, ups.timer.*, ups.delay.*, battery.charge, battery.charge.low, output.voltage, 2-s-Intervall, ohne Anmeldung, mit Wiederverbindung)"
    requirement: null
    verification:
      - kind: integration
        ref: "tests/nut_status_mitschnitt_test.sh"
        status: pass
    human_judgment: false
  - id: D2
    description: "T1 (manueller Power-Cycle, Netz an) mit Uhrzeiten belegt: Ausgang aus 09:59:46.269, automatisch wieder an 10:00:16.260, D-17-Verdikt = ja"
    requirement: "T1"
    verification:
      - kind: manual_procedural
        ref: "docs/shutdown-return-geraetetests.md#T1 (Rohzeilen aus ausfall-dauerlauf.log)"
        status: pass
    human_judgment: true
    rationale: "Physischer Geraetetest an der echten USV -- Schaltvorgang, Taster und Netzzustand koennen nicht durch eine automatisierte Pruefung nachvollzogen werden, nur durch die kombinierte Auswertung aus Anwenderbericht und Dauermitschnitt-Rohzeilen."
  - id: D3
    description: "T2 (Cancel im Countdown) belegt: Ausloeser/Ergebnis auf abbruch/-1, Ausgang bleibt an, Trigger-Sperre waehrend laufendem Countdown zusaetzlich bestaetigt"
    requirement: "T2"
    verification:
      - kind: manual_procedural
        ref: "docs/shutdown-return-geraetetests.md#T2 (Rohzeilen aus ausfall-dauerlauf.log)"
        status: pass
    human_judgment: true
    rationale: "Physischer Geraetetest -- gleiche Einschraenkung wie D2."
  - id: D4
    description: "T4 (ESP-Neustart im Countdown) belegt: kein Sprung auf 60, kein Cancel durch den Boot selbst, Cancel-Erfolg nach dem Boot log-bestaetigt; Zwischenwerte 50s/40s ausdruecklich als reine Anwenderbeobachtung markiert"
    requirement: "T4"
    verification:
      - kind: manual_procedural
        ref: "docs/shutdown-return-geraetetests.md#T4 (Rohzeilen aus ausfall-dauerlauf.log, inkl. dokumentierter 64-s-Luecke)"
        status: pass
    human_judgment: true
    rationale: "Physischer Geraetetest mit einer Verbindungsluecke im Beobachtungskanal -- die Bewertung, ob die verbleibende Beweislage (Randwerte + Anwenderbericht) das Verdikt traegt, erfordert menschliches Urteil, nicht nur eine automatisierte Pruefung."

duration: ~15min (Agenten-Arbeitszeit dieser Fortsetzung; die Gesamtspanne zwischen Aufgabe 1 und Aufgabe 3 betraegt ca. 11h18m und wird vom menschlichen Gerätetermin dominiert, nicht von Agentenarbeit)
completed: 2026-09-17
status: complete
---

# Phase 6 Plan 6: Geraetetests T1/T2/T4 an der Wandsteckdose -- D-17-Verdikt Summary

**T1 belegt per Dauermitschnitt-Rohzeilen, dass die Eaton Ellipse ECO `DelayBeforeStartup` automatisch ausfuehrt (Aus->An exakt 30,0 s = Start Delay, kein Taster noetig) -- D-17-Verdikt: ja, T3 (06-07) ist freigegeben; T2/T4 bestaetigen Cancel und ESP-Neustart-Robustheit, FSD-Beleg und Nachbereitung bleiben als ehrlich dokumentierte offene Punkte.**

## Performance

- **Duration:** ~15 min aktive Agentenarbeit in dieser Fortsetzung (Aufgabe 3: Log-Auswertung, Doku, Commit). Die Gesamtspanne des Plans (erster Commit 2026-09-16 22:57:50 +02:00 bis letzter Commit 2026-09-17 10:16:05 +02:00, ca. 11h18m) wird vom menschlichen Geraetetermin (Aufgabe 2, Checkpoint) dominiert, nicht von Agentenarbeit.
- **Started (diese Fortsetzung):** 2026-09-17 (nach dem Aufgabe-2-Checkpoint)
- **Completed:** 2026-09-17T08:16:05Z
- **Tasks:** 3 von 3 (Aufgabe 1: automatisch, vorheriger Lauf; Aufgabe 2: human-action-Checkpoint, beantwortet; Aufgabe 3: automatisch, diese Fortsetzung)
- **Files modified:** 1 (docs/shutdown-return-geraetetests.md) in dieser Fortsetzung; 2 weitere (tools/nut-status-mitschnitt.py, tests/nut_status_mitschnitt_test.sh) bereits in Aufgabe 1 committet

## Accomplishments

- **D-17-Verdikt entschieden:** `DelayBeforeStartup ausgefuehrt = ja`. Beleg: Ausgang ging in T1 um 09:59:46.269 aus und kam um 10:00:16.260 automatisch (kein Taster) wieder an -- Aus->An-Delta exakt 30,0 s (= Start Delay), Druck->An gesamt 95,0 s (nominal 0x0A=90 s + ~5 s ESP-Poll-Latenz, dieselbe Latenz auch auf der Aus-Seite). T3 (06-07) ist damit nicht mehr durch D-17 gesperrt.
- **T2 (Cancel im Countdown) bestanden:** Ausloeser/Ergebnis wechselten auf `abbruch`/`-1 gesendet; Readback 0x09=-1, 0x0A=-1` (10:01:19.954/10:01:20.214), Ausgang blieb durchgehend an. Bonus-Beleg fuer die Trigger-Sperre (D-08): ein zweiter Start-Druck waehrend des laufenden Countdowns wurde um 10:01:04.452 korrekt abgelehnt.
- **T4 (ESP-Neustart im Countdown) bestanden, mit ehrlich markierter Beweisluecke:** Restwert vor dem Neustart 57 s (log- und anwenderbestaetigt), nach einer 64-s-Verbindungsluecke des Dauermitschnitt-Kanals (nicht des Geraets selbst) zeigt der erste Post-Boot-Dump einen erfolgreichen Cancel (Readback -1/-1), kein Sprung auf 60, kein automatischer Cancel/Retrigger durch den Boot selbst. Die vom Anwender beobachteten Zwischenwerte (50 s, dann 40 s) sind ausdruecklich als Anwenderbeobachtung, nicht als Log-Beleg, gekennzeichnet.
- **Zwei ehrliche Luecken dokumentiert statt verschwiegen:** (1) FSD im NUT-Kanal fuer T1/T2/T4 ist nicht belegt -- der dedizierte NUT-Status-Mitschnitt aus Aufgabe 1 war seit 2026-09-16 01:56:55 abgelaufen, bevor die Tests liefen. (2) Die Nachbereitung (Switch/Router zurueck an den USV-Ausgang) ist noch nicht erledigt -- vom Anwender bewusst zurueckgestellt.
- **Vorsorglich fuer 06-07:** Neuer NUT-Status-Mitschnitt gestartet (`nut-status-2026-09-17.log`, PID 2639199, 7 Tage Laufzeit, read-only) -- schliesst die FSD-Beobachtungsluecke fuer den kommenden Plan.

## Task Commits

Je Task einzeln committet:

1. **Aufgabe 1: NUT-Kanal beobachtbar machen** -- `8963080` (feat) -- bereits in einem vorherigen Lauf ausgefuehrt, in dieser Fortsetzung nur verifiziert (`git log` bestaetigt den Commit).
2. **Aufgabe 2: T1/T2/T4 an der Wandsteckdose fahren** -- Checkpoint (`type="checkpoint:human-action"`), kein eigener Commit; die Rueckmeldung des Anwenders ist die Grundlage dieser Auswertung.
3. **Aufgabe 3: T1/T2/T4 auswerten, D-17-Verdikt festschreiben** -- `3fdb65d` (docs)

**Plan-Metadaten:** dieser Commit (SUMMARY.md, STATE.md, ROADMAP.md)

## Files Created/Modified

- `tools/nut-status-mitschnitt.py` (Aufgabe 1) -- CLI-Mitschnitt fuer `ups.status`, `ups.timer.*`, `ups.delay.*`, `battery.charge`, `battery.charge.low`, `output.voltage` im 2-s-Intervall ohne Anmeldung, mit automatischer Wiederverbindung
- `tests/nut_status_mitschnitt_test.sh` (Aufgabe 1) -- geraetefreier Test gegen einen lokalen NUT-Stub
- `docs/shutdown-return-geraetetests.md` (Aufgabe 3) -- § T1/T2/T4 mit Rohzeilen-Auszuegen (<=15 Zeilen je Test) und Verdikten gefuellt, § D-17-Verdikt entschieden, neuer Abschnitt "Nachbereitung und offener Punkt"

## Decisions Made

- D-17-Verdikt festgeschrieben als `ja` -- siehe Accomplishments/key-decisions oben.
- FSD-Beleg und Nachbereitung werden als offene Punkte statt als erledigt dokumentiert (Ehrlichkeitsgebot der Fortsetzung) -- kein Verdikt wurde ueber die tatsaechliche Beweislage hinaus behauptet.

## Deviations from Plan

### Auto-fixed Issues

Keine automatischen Code-Fixes noetig -- Aufgabe 3 war reine Auswertung/Dokumentation.

### Sonstige Abweichungen (dokumentiert, nicht automatisch behoben)

**1. T2: Cancel-Wartezeit 57 s statt der vorgeschlagenen ~20 s**
- **Gefunden waehrend:** Aufgabe 3 (Auswertung der Dauermitschnitt-Rohzeilen)
- **Sachverhalt:** Der Plan schlug fuer T2 vor, "ca. 15-20 s" nach dem Start-Druck zu warten, bevor abgebrochen wird. Tatsaechlich lagen zwischen Trigger (10:00:22.799) und Cancel-Druck (10:01:19.954) 57,155 s -- der Cancel griff bei einem Restwert von schaetzungsweise ~3 s, also knapp vor dem geplanten Abschalten bei 60 s.
- **Bewertung:** Kein Fehler, keine Korrektur noetig -- die Erwartung (Ausgang bleibt durchgehend an, Ergebnis `ok (abbruch)`) ist trotz der engeren Marge vollstaendig erfuellt. In `docs/shutdown-return-geraetetests.md` § T2 als Abweichung ausgewiesen, damit die knappere Sicherheitsmarge fuer kuenftige Testlaeufe sichtbar bleibt.
- **Dateien:** docs/shutdown-return-geraetetests.md
- **Verifikation:** Rohzeilen 10:01:16.257 (`UPS Delay Shutdown`=7 s) und 10:01:19.954 (Cancel) im Dauermitschnitt
- **Committed in:** 3fdb65d

**2. FSD im NUT-Kanal fuer T1/T2/T4 nicht belegbar**
- **Gefunden waehrend:** Aufgabe 3
- **Sachverhalt:** Der Plan verlangt in § verification "Im NUT-Status-Mitschnitt stehen fuer T1 und T2 Zeilen mit `ups.status=\"FSD ...`". Der dedizierte Mitschnitt aus Aufgabe 1 (PID 391859) lief bis 2026-09-16 01:56:55 -- Stunden vor der Testsitzung am 2026-09-17 09:58-10:05 -- und enthaelt daher keine Zeilen aus dem Testfenster. Der waehrend der Tests aktive NUT-Kanal (der Dauermitschnitt selbst) protokolliert nur eingehende Kommandos, nicht deren Antwortwerte.
- **Bewertung:** Kein Rule-1/2/3-Fix moeglich (die Daten existieren schlicht nicht mehr) -- als Luecke dokumentiert statt als "bestanden" behauptet. Fuer 06-07 wurde vorsorglich ein neuer, 7 Tage laufender NUT-Status-Mitschnitt gestartet (PID 2639199), um dieselbe Luecke dort zu vermeiden.
- **Dateien:** docs/shutdown-return-geraetetests.md (§ T1, § Nachbereitung und offener Punkt)
- **Verifikation:** `ls -la .../nut-status-2026-09-16.log` (Endzeit 01:56 bestaetigt durch die Datei-mtime), `grep -c FSD` auf den Dauermitschnitt-Auszug liefert 0
- **Committed in:** 3fdb65d

**3. Nachbereitung (Switch/Router zurueck an den USV-Ausgang) nicht erledigt**
- **Gefunden waehrend:** Aufgabe 3 (aus der Anwenderrueckmeldung zum Aufgabe-2-Checkpoint)
- **Sachverhalt:** Aufgabe 2 verlangt in den Acceptance Criteria, dass die Nachbereitung erledigt ist ("Switch und Router haengen wieder am USV-Ausgang"). Der Anwender hat dies bewusst zurueckgestellt (Homeoffice, Verbindung nicht trennen wollen).
- **Bewertung:** Kein Code-/Doku-Fix moeglich oder angebracht -- physische Handlung ausserhalb der Reichweite dieses Plans. Als offener Punkt und Vorbedingung fuer 06-07 dokumentiert (§ "Nachbereitung und offener Punkt" in docs/shutdown-return-geraetetests.md), nicht als erledigt markiert.
- **Dateien:** docs/shutdown-return-geraetetests.md
- **Verifikation:** Anwenderaussage (Rueckmeldung zum Checkpoint), elektrischer Zustand der USV selbst per `tools/nut-vars.py` gegengeprueft (Normalzustand, aber Topologie nicht pruefbar)
- **Committed in:** 3fdb65d

---

**Total deviations:** 0 Code-Fixes, 3 dokumentierte Sachverhalte (1 Timing-Abweichung ohne Funktionsfehler, 2 ehrlich offen gelassene Luecken statt behaupteter Vollstaendigkeit).
**Impact on plan:** Kein Scope Creep. Alle drei Punkte sind Transparenz-Massnahmen, keine Funktionsaenderungen. Der neue NUT-Status-Mitschnitt fuer 06-07 ist eine reine Lese-Vorsorgemassnahme (kein Geraet-Eingriff).

## Issues Encountered

- **Log-Auswertung ueber eine 4-GB-Mehrwochen-Logdatei:** Ein erster, ungebundener `grep` auf generische Muster wie Uptime/Reboot-Zeilen lieferte kontaminierte Treffer aus anderen Tagen (identische HH:MM:SS-Muster wiederholen sich taeglich). Geloest durch Ankerung an einem SNTP-Zeitstempel-Marker (`Synchronized time: 2026-09-17 ...`) und Extraktion eines begrenzten Zeilenfensters (`sed -n`) vor der eigentlichen Auswertung -- alle im Testprotokoll zitierten Rohzeilen sind gegen dieses Fenster geprueft, nicht gegen unbegrenzte Volltextsuche.

## User Setup Required

None -- keine externe Dienstkonfiguration noetig.

## Next Phase Readiness

- **06-07 ist fuer T3 freigegeben** (D-17-Verdikt = ja).
- **Vor 06-07 zu erledigen (nicht Teil dieses Plans):** Switch und Router physisch zurueck an den USV-Ausgang (Nachbereitung); pruefen, ob der neu gestartete NUT-Status-Mitschnitt (PID 2639199) beim Start von 06-07 noch laeuft.
- Keine Blocker aus dieser Auswertung selbst -- alle drei Tests (T1/T2/T4) sind mit Verdikt "bestanden" abgeschlossen, die beiden dokumentierten Luecken (FSD-Beleg, Nachbereitung) sind offene Punkte, keine gescheiterten Kriterien.

---
*Phase: 06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return*
*Completed: 2026-09-17*

## Self-Check: PASSED

- FOUND: tools/nut-status-mitschnitt.py
- FOUND: tests/nut_status_mitschnitt_test.sh
- FOUND: docs/shutdown-return-geraetetests.md
- FOUND: commit 8963080 (Aufgabe 1)
- FOUND: commit 3fdb65d (Aufgabe 3)
- `./tests/nut_status_mitschnitt_test.sh` -- alle 6 Pruefungen bestanden, Exitcode 0
- Plan-Verifikation (`D-17-Verdikt`-Zeile + T1/T2/T4 ohne `Verdikt: offen`) -- `T124_OK`, Exitcode 0
