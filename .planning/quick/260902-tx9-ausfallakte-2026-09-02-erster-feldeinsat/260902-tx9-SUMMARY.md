---
task: 260902-tx9
title: "Ausfallakte 2026-09-02 — erster Feldeinsatz der Erholungsstufe 3"
status: complete
date: 2026-09-02
commits:
  - "78e57a1 — docs: rohdaten des ausfalls vom 2026-09-02 einfrieren"
  - "6f9214b — docs: ausfallakte 2026-09-02 -- stufe 3 hat erstmals im feld gewirkt"
  - "(dieser) — docs(quick-260902-tx9): plan, summary und STATE.md"
---

# Zusammenfassung

Der Anwender hat gegen 19:20 einen Aussetzer der USV-Entities gemeldet (Status „veraltet"
19:20, „online" 19:22, Messwerte im selben Fenster ohne Wert). Der Dauermitschnitt D-15.3
deckt das Fenster lückenlos ab; daraus ist eine Ausfallakte in der Form der Berichte vom
25.08. und 29.08. entstanden.

## Was gemacht wurde

1. **Rohdaten eingefroren** (`78e57a1`) — Fenster 19:15:03–19:25:59, 24220 Zeilen, als
   `docs/hid-robustheit/ausfall-2026-09-02-mitschnitt.log.gz` (110 KB). Ohne diesen Schnitt
   hinge der Beleg an einer 1,3-GB-Datei außerhalb des Repos, die weiterwächst.
2. **Bericht geschrieben** (`6f9214b`) — `docs/hid-robustheit/ausfall-2026-09-02-bericht.md`,
   neun Abschnitte, jede Aussage mit Belegstatus *gemessen* / *belegt* / *abgeleitet*.
3. **STATE.md nachgezogen** — Abschnitt „Quick Tasks Completed" angelegt (existierte noch
   nicht, beide Quick-Tasks eingetragen), Entscheidungszeile ergänzt, und der offene
   Blocker „Laufzeitbeleg für Plan 260829-d71" um einen datierten Nachtrag erweitert.

## Befunde

**Kernbefund: Erholungsstufe 3 hat erstmals im Feld gewirkt.** Um 19:22:27 ist sie zum
ersten Mal überhaupt gelaufen (scharf seit Commit `1da7663`, geflasht 2026-08-29): Root-Port
stromlos, Disconnect nach 15 ms, alle Geräte freigegeben, wieder bestromt, neues Gerät nach
1,2 s unter neuer Busadresse, neu enumeriert und beansprucht nach 1,43 s. Der Ausfall endete
**ohne Neustart**; das Neustart-Budget im NVS blieb unberührt.

Damit sind **F2 und F4** aus `pruefung-stufe3-stackwirkung.md` von *abgeleitet* auf
*gemessen* gehoben — die Prüfung hatte genau diese Beobachtung als die entscheidende
benannt. Restrisiko **R4** aus `pruefung-v3-portpower.md` ist für diesen Fall widerlegt. Der
VBUS-Befund (konstant 4,8 V) bleibt unberührt; die Wirkung liegt ganz auf der ESP32-Seite.

**Zweiter Erstbeleg: V1 aus Plan 260829-d71.** Nach 37 s gingen die Messwert-Entities auf
`NAN` bzw. auf die Marke `veraltet`, während die Diagnose-Entities durchgehend
weiterschrieben. Genau die Kante, die am 29.08. fehlte — und die der Anwender diesmal
gesehen hat. **Auch V2 ist belegt:** Stufe 1 lief trotz sieben schwebender Control-Transfer(s)
an, weil `STAGE1_INFLIGHT_WAIT_MS` ablief.

**Dauer im Vergleich:** derselbe Fehler (ein eingereihter Feature Report, der nie
zurückkommt) dauerte am 29.08. 65 Minuten und endete mit Selbstneustart; am 02.09. dauerte
er 3 min 39 s und endete von selbst.

## Zwei Beobachtungslücken — benannt, nicht behoben

- **DIAG-02-Marke blieb auf `none`.** `text_sensor/Letzter Erholungsgrund` hat sich den
  ganzen Ausfall über nicht bewegt, obwohl Stufe 2 erkennbar gescheitert ist. Ursache:
  `ReopenResult::BLOCKED_INFLIGHT` geht über `recovery_stage_end()` und nicht über
  `abandon_recovery_stage()`, das als einzige Stelle `last_failure_reason_` setzt. Die
  Information stand stattdessen im `!`-Kennzeichen der Entity `USB State`.
- **„Erholungsfehler Stufe N" zählt Anläufe, nicht Fehler.** Gespeist aus `total_attempts`,
  hochgezählt beim *Start* einer Stufe. Folge: `Erholungsfehler Stufe 3` steht auf 1 — für
  den Lauf, der den Ausfall behoben hat.

## Abweichungen vom Plan

- Der Plan sah für Aufgabe 3 nur die STATE.md-Zeile vor. Tatsächlich wurde zusätzlich der
  bestehende Blocker-Eintrag zum Laufzeitbeleg fortgeschrieben — er benannte wörtlich
  „beim nächsten *echten* Ausfall im Dauermitschnitt prüfen, ob Stufe 3 anläuft", und genau
  das ist eingetreten. Ihn unverändert stehen zu lassen hätte den Projektzustand falsch
  dargestellt.
- Ausgeführt ohne Subagenten (kein `gsd-planner`/`gsd-executor`): die Beweislage — Live-Abzug
  der Entities vom Gerät und die Logauswertung — lag vollständig im Kontext dieser Sitzung.
  Ein frisch gestarteter Executor hätte sie erneut erheben oder aus einer Zusammenfassung
  arbeiten müssen; bei einem forensischen Dokument ist das der falsche Handel. Alle
  GSD-Zusagen (Verzeichnis, PLAN, SUMMARY, STATE, atomare Commits) sind eingehalten.

## Nicht angefasst

Kein Code, kein Build, kein Flash. `pruefung-v3-portpower.md`,
`pruefung-stufe3-stackwirkung.md`, `eaton-ellipse-eco.yaml` und `docs/offene-punkte.md`
bleiben unverändert — was der neue Bericht an ihnen berührt, steht in seinem Abschnitt 7.

## Was daraus folgen könnte (offen, Entscheidung des Anwenders)

- Die zwei Beobachtungslücken schließen (Codeänderung im Kind-Repo).
- Die M-Nummerierung vereinheitlichen: `pruefung-v3-portpower.md` zählt M1 Disconnect,
  M2 Rückkehr, M3 VBUS; spätere Dokumente und `.claude/CLAUDE.md` benutzen M1 für das
  VBUS-Ergebnis.
- Die Aussagen in `pruefung-stufe3-stackwirkung.md`, `pruefung-v3-portpower.md` und
  `.claude/CLAUDE.md`, die Stufe 3 als unbelegt oder wirkungslos führen, mit datiertem
  Nachtrag versehen — nach der Hausregel „nicht löschen, sondern fortschreiben".
- A1/A2 neu bewerten: die beiden Panik-Pfade der Stufe 3 waren an diesem Ausfall zum ersten
  Mal tatsächlich erreichbar und sind **nicht** eingetreten. Das entlastet, beweist aber
  nichts.
