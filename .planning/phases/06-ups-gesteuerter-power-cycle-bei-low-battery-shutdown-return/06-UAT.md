---
status: testing
phase: 06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return
source: [06-VERIFICATION.md]
started: 2026-09-17T19:35:00Z
updated: 2026-09-17T19:35:00Z
---

## Current Test

number: 1
name: CR-01 — FSD-Aussetzer oder offen scheiternder Cancel-Schutz bei ausgereiztem Loop-Budget
expected: |
  FSD bleibt über den gesamten Countdown durchgehend in ups.status gesetzt, und
  shutdown_return_cancel() scheitert nie offen, während ups_data_ veraltet ist.
  Tritt eines von beidem auf, hat sich CR-01 (06-REVIEW.md) manifestiert.
awaiting: user response

## Tests

### 1. CR-01 — FSD-Aussetzer oder offen scheiternder Cancel-Schutz bei ausgereiztem Loop-Budget
expected: FSD bleibt über den gesamten Countdown durchgehend gesetzt und der Cancel-Schutz scheitert nie offen. Beobachtungskanal: NUT-Status-Mitschnitt während eines aktiven Countdowns auf Lücken in `ups.status="FSD ..."` und auf `ups.timer.shutdown="-1"`-Aussetzer prüfen.
why_human: Die Lücke ist ein Rennen zwischen dem Report-Überspringen von `EatonProtocol::read_data()` bei ausgereiztem Loop-Budget und dem vollständigen Struct-Ersatz in `UpsHidComponent::read_ups_data()` (`ups_hid.cpp:2227-2270`). Sie braucht einen budget-erschöpften USB-Zyklus während eines laufenden Countdowns — eine Zeitbedingung, die kein Host- oder Statiktest reproduziert. Der eine Feldlauf (T3, 13/13 Polls) hat sie nicht getroffen.
result: [pending]

### 2. DelayBeforeStartup im Batteriebetrieb
expected: Der Ausgang kommt nach Ablauf von DelayBeforeStartup zurück, auch wenn das Netz in diesem Moment noch weg ist.
why_human: Eigener Risikopunkt aus 06-BRIEF.md. In allen drei protokollierten Wiedereinschaltungen (T1, T3 Lauf 1, T3 Lauf 2) lag das Netz im Moment des Wiedereinschaltens bereits an. Der Projektgrundsatz gegen künstlich provozierte Ausfälle am Produktivgerät bedeutet, dass dies nur ein künftiger echter Netzausfall belegen kann, kein absichtlicher Test.
result: [pending]

### 3. Router-Gesundheit nach einem T3-artigen Power-Cycle
expected: Der Router ist nach dem Zyklus wieder erreichbar und arbeitet normal — unabhängig davon, ob er per NUT-gesteuertem upsmon-Halt oder durch harten Stromverlust runterging (D-20-Revision).
why_human: § T3 in docs/shutdown-return-geraetetests.md belegt den USV-Ausgangszustand und die NUT-Statuswechsel, aber keine ausdrückliche Router-Gesundheitsprüfung nach dem Zyklus. Die Router-Erholung liegt außerhalb des Beobachtungskanals dieser Komponente (D-12: keine Router-Konfiguration und kein Router-Zustand wird gelesen).
result: [pending]

## Summary

total: 3
passed: 0
issues: 0
pending: 3
skipped: 0
blocked: 0

## Gaps
