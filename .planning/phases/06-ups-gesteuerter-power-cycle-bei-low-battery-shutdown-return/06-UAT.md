---
status: testing
phase: 06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return
source: [06-VERIFICATION.md]
started: 2026-09-17T19:35:00Z
updated: 2026-12-23T11:00:00Z
---

## Current Test

number: 2
name: DelayBeforeStartup im Batteriebetrieb
expected: |
  Der Ausgang kommt nach Ablauf von DelayBeforeStartup zurück, auch wenn das Netz in
  diesem Moment noch weg ist.
awaiting: echter Netzausfall (seit 2026-11-02 keiner im Mitschnitt)

## Tests

### 1. CR-01 — FSD-Aussetzer oder offen scheiternder Cancel-Schutz bei ausgereiztem Loop-Budget
expected: FSD bleibt über den gesamten Countdown durchgehend gesetzt und der Cancel-Schutz scheitert nie offen. Beobachtungskanal: NUT-Status-Mitschnitt während eines aktiven Countdowns auf Lücken in `ups.status="FSD ..."` und auf `ups.timer.shutdown="-1"`-Aussetzer prüfen.
why_human: Die Lücke ist ein Rennen zwischen dem Report-Überspringen von `EatonProtocol::read_data()` bei ausgereiztem Loop-Budget und dem vollständigen Struct-Ersatz in `UpsHidComponent::read_ups_data()` (`ups_hid.cpp:2227-2270`). Sie braucht einen budget-erschöpften USB-Zyklus während eines laufenden Countdowns — eine Zeitbedingung, die kein Host- oder Statiktest reproduziert. Der eine Feldlauf (T3, 13/13 Polls) hat sie nicht getroffen.
result: issue
reported: "Auswertung des Dauermitschnitts 2026-11-02 bis 2026-12-23 (rund 430.000 Lesezyklen): In 50 Zyklen brach das Zeitbudget den Lesezyklus ab, obwohl er als Erfolg galt; in 43 davon (an 29 Tagen) fehlte die Antwort auf Report 0x09. Beispiel 2026-12-17 10:15:46: 0x09 laeuft in den Timeout, der Zyklus gilt trotzdem als Erfolg. read_ups_data() ersetzt ups_data_ dabei vollstaendig, delay_shutdown_valid faellt also auf false. Alle 43 Faelle lagen ausserhalb eines Countdowns; ein FSD-Aussetzer wurde nicht beobachtet, die Voraussetzung tritt aber real auf."
severity: major

### 2. DelayBeforeStartup im Batteriebetrieb
expected: Der Ausgang kommt nach Ablauf von DelayBeforeStartup zurück, auch wenn das Netz in diesem Moment noch weg ist.
why_human: Eigener Risikopunkt aus 06-BRIEF.md. In allen drei protokollierten Wiedereinschaltungen (T1, T3 Lauf 1, T3 Lauf 2) lag das Netz im Moment des Wiedereinschaltens bereits an. Der Projektgrundsatz gegen künstlich provozierte Ausfälle am Produktivgerät bedeutet, dass dies nur ein künftiger echter Netzausfall belegen kann, kein absichtlicher Test.
result: [pending]

### 3. Router-Gesundheit nach einem T3-artigen Power-Cycle
expected: Der Router ist nach dem Zyklus wieder erreichbar und arbeitet normal — unabhängig davon, ob er per NUT-gesteuertem upsmon-Halt oder durch harten Stromverlust runterging (D-20-Revision).
why_human: § T3 in docs/shutdown-return-geraetetests.md belegt den USV-Ausgangszustand und die NUT-Statuswechsel, aber keine ausdrückliche Router-Gesundheitsprüfung nach dem Zyklus. Die Router-Erholung liegt außerhalb des Beobachtungskanals dieser Komponente (D-12: keine Router-Konfiguration und kein Router-Zustand wird gelesen).
result: pass
evidence: "Indirekt, aus der Fehlausloesung am 2026-10-21: Nach dem ungeplanten Power-Cycle (Ausgang aus gegen 23:14) verbindet sich der Router (192.168.4.1) ab 23:17:10 wieder rund alle 40 s als NUT-Client und tut das bis heute (2151 Verbindungen am 2026-12-22). Ob er dabei selbst stromlos war, zeigt der Mitschnitt nicht."

## Summary

total: 3
passed: 1
issues: 1
pending: 1
skipped: 0
blocked: 0

## Gaps

- truth: "FSD bleibt ueber den gesamten Countdown gesetzt und der Cancel-Schutz scheitert nie offen"
  status: failed
  fix: "Komponenten-Commit 08bf4da (2026-12-23), Host- und Verdrahtungstest tests/countdown_uebernahme_test.sh; geflasht 2026-12-23 18:12 (08bf4dad86e6 am Geraet bestaetigt); ein uebersprungenes 0x09 waehrend eines Countdowns am Geraet noch nicht beobachtet"
  reason: "Ein als Erfolg gewerteter, vom Zeitbudget abgebrochener Zyklus ohne Report 0x09/0x0A setzt delay_shutdown_valid/delay_start_valid zurueck (43 Faelle in 51 Tagen)"
  severity: major
  test: 1
  artifacts: ["esphome-components/components/ups_hid/ups_hid.cpp (read_ups_data)"]
  missing: ["Countdown-Readback bei nicht gelesenem 0x09/0x0A aus dem Vorzyklus uebernehmen (Vorschlag in 06-REVIEW.md, CR-01), mit Host-Test"]
