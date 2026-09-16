---
phase: 02-ger-tedurchgang-rollout-deckungsabgleich-startfreigabe
plan: 06
subsystem: docs
tags: [soak-testing, home-assistant, recorder, tag0, project-planning, requirements-traceability]

requires:
  - phase: 02-ger-tedurchgang-rollout-deckungsabgleich-startfreigabe/02-04
    provides: geraetedurchgang-befund.md (Flash/Provenienz, SOAK-02-Nachweis, HID-01-Verdikt)
  - phase: 02-ger-tedurchgang-rollout-deckungsabgleich-startfreigabe/02-05
    provides: docs/soak-01-recorder-nachweis.md Befund-Abschnitt (Konfigurationsbeleg erbracht, Wirkungsbeleg ausstehend), 0x22-Verdikt in der Deckungstabelle umgesetzt
provides:
  - "Alle sechs Tag-0-Vorbedingungen einzeln erneut geprueft (keine neue Blockade gegenueber 02-05 gefunden): fuenf erfuellt, SOAK-01 weiterhin unerfuellt"
  - ".planning/PROJECT.md nachgezogen: die drei durch Phase 2 ueberholten Out-of-Scope-Eintraege verweisen jetzt auf D-01/D-02/D-14 statt als gesperrt dazustehen"
  - ".planning/REQUIREMENTS.md nachgezogen: RECOV-05 gibt die tatsaechlich ausgelieferte Low-Battery-Sperre wieder, als bewusste Abweichung mit Verweis auf D-07 der Vorphase ausgewiesen"
  - "Tag 0 NICHT ausgerufen -- docs/dauerbetrieb-tag0.md wurde nicht angelegt, Aufgabe 2 dieses Plans nicht ausgefuehrt"
affects: [02-06-retry, phase-05-soak-auswertung]

tech-stack:
  added: []
  patterns:
    - "Fazit-statt-Streichung-Konvention auf PROJECT.md angewandt: zwei Out-of-Scope-Eintraege und ein Key-Decision-Eintrag bekommen ein Fazit mit Entscheidungsverweis, keine Zeile geloescht (Diff: 1 entfernt gegen 16 hinzugefuegt)"
    - "Abweichungen werden im Anforderungstext selbst benannt statt stillschweigend an den Code angepasst: RECOV-05 nennt jetzt sowohl die ausgelieferte Zusicherung als auch die urspruengliche, staerkere Forderung, mit Verweis auf D-07 und die Kommentarstelle in ups_hid.cpp"

key-files:
  created: []
  modified:
    - .planning/PROJECT.md
    - .planning/REQUIREMENTS.md

key-decisions:
  - "Tag 0 bleibt zurueckgestellt -- explizite, bereits in 02-05 getroffene Nutzerentscheidung, hier nur erneut gegen alle sechs Vorbedingungen geprueft und bestaetigt. Keine der fuenf zuvor erfuellten Vorbedingungen ist inzwischen gekippt; nur SOAK-01 blockiert weiterhin. Aufgabe 2 (Tag 0 festschreiben) wurde entsprechend nicht ausgefuehrt."
  - "Aufgabe 3 (PROJECT.md/REQUIREMENTS.md nachziehen) WURDE ausgefuehrt, obwohl Tag 0 nicht ausgerufen wurde -- der Plan gated nur Aufgabe 2 hinter der tag-0-jetzt-Entscheidung (siehe <precondition> von Aufgabe 2), Aufgabe 3 traegt keine solche Bedingung und ist ein von Tag 0 unabhaengiges Deliverable."
  - "RECOV-05-Korrektur benennt die Abweichung ausdruecklich als bewusste, begruendete Entscheidung (D-07 der Vorphase: die Bridge muss sich bei einem mehrstuendigen Netzausfall noch selbst heilen koennen, nicht erst bei LB) statt den Wortlaut kommentarlos an den Code anzupassen -- Verweis auf D-07 und die Kommentarstelle 'Abweichungsvermerk' in ups_hid.cpp::maybe_start_reboot() ist Teil des neuen Textes."
  - "PROJECT.md-Konstraint-Abschnitt nennt jetzt den zweiten Beobachtungskanal (Dauermitschnitt, D-14) -- die vorherige Aussage 'nur ein Kanal' stand unwidersprochen neben einer bereits getroffenen Umkehrentscheidung."
  - "Ruckverfolgbarkeitstabelle in REQUIREMENTS.md fuer SOAK-01/SOAK-02/HID-01..04 auf tatsaechlichen Stand gebracht (zuvor pauschal 'Offen' fuer alle sechs, obwohl fuenf laengst erledigt waren) -- Scope bewusst auf die sechs Phase-2-Anforderungen begrenzt, die ebenso veralteten Phase-1-Zeilen bleiben ausserhalb dieses Plans unangetastet."

patterns-established: []

requirements-completed: []  # SOAK-01 bleibt bewusst unmarkiert -- Wirkungsbeleg weiterhin ausstehend (siehe docs/soak-01-recorder-nachweis.md). SOAK-02 war bereits durch Plan 02-04 erfuellt; dieser Plan hat es nur in der Rueckverfolgbarkeitstabelle nachgetragen, nicht neu erbracht.

coverage:
  - id: D1
    description: "Alle sechs Tag-0-Vorbedingungen aus Aufgabe 1 einzeln mit eigenem Beleg geprueft: letzter Flash liegt hinter uns, Komponenten-SHA stimmt (Datei gegen live Entity), SOAK-02 belegt, SOAK-01 unbelegt, Deckungspruefer gruen + beide Repos sauber, Dauermitschnitt aktiv"
    verification:
      - kind: other
        ref: "tools/component-sha.sh -> 6b95b8b452ab; live text_sensor/Komponenten-SHA -> 6b95b8b452ab (aus tools/entity-inventar.sh --sekunden 30)"
        status: pass
      - kind: integration
        ref: "tools/entity-inventar.sh --sekunden 15 -- Exitcode 0, ok=49 SKIP=1 FAIL=0"
        status: pass
      - kind: integration
        ref: "./tests/hid_coverage_test.sh, tests/diagnose_entities_test.sh, tests/provenienz_test.sh, tests/ausfall_mitschnitt_test.sh, tests/entity_inventar_test.sh -- alle Exitcode 0"
        status: pass
      - kind: other
        ref: "git status --porcelain und git -C esphome-components status --porcelain -- beide leer"
        status: pass
      - kind: other
        ref: "tools/ausfall-dauerlauf.sh status -- Aktivzustand: active, Protokoll waechst (8.5 MiB -> 8.8 MiB waehrend der Pruefung)"
        status: pass
      - kind: manual_procedural
        ref: "docs/soak-01-recorder-nachweis.md, Abschnitt Befund -- Annahmekriterium erfuellt? Nein"
        status: fail
    human_judgment: true
    rationale: "Die Entscheidung, Tag 0 trotz fuenf erfuellter und einer unerfuellten Vorbedingung weiterhin zurueckzustellen, ist eine bereits getroffene Nutzerentscheidung (02-05), keine automatisierbare Pruefung -- SOAK-01 alleine blockiert, und D-13 verlangt einen belegten, nicht angenommenen Nachweis."
  - id: D2
    description: ".planning/PROJECT.md nachgezogen: zwei Out-of-Scope-Eintraege und ein Key-Decision-Eintrag verweisen auf D-01/D-02/D-14 statt gesperrt dazustehen; Constraint-Abschnitt nennt den zweiten Beobachtungskanal"
    requirement: null
    verification:
      - kind: other
        ref: "python3-Pruefausdruck aus PLAN.md Aufgabe 3 -- 'ok' (D-01/D-02/D-14 und ausfall-2026-08-25-bericht.md-Verweis in PROJECT.md gefunden)"
        status: pass
      - kind: other
        ref: "git diff -- .planning/PROJECT.md: 1 Zeile entfernt gegen 16 hinzugefuegt (Ergaenzung, keine Streichung)"
        status: pass
    human_judgment: false
  - id: D3
    description: ".planning/REQUIREMENTS.md nachgezogen: RECOV-05 nennt die tatsaechlich ausgelieferte Low-Battery-Sperre als bewusste Abweichung mit Verweis auf D-07 der Vorphase; Rueckverfolgbarkeitstabelle fuer SOAK-01/SOAK-02/HID-01..04 auf Stand gebracht"
    requirement: null
    verification:
      - kind: other
        ref: "python3-Pruefausdruck aus PLAN.md Aufgabe 3 -- 'ok' (RECOV-05-Zeile enthaelt 'Low-Battery', 'D-07' im Dokument gefunden)"
        status: pass
      - kind: other
        ref: "git diff --stat -- .planning/ROADMAP.md -- leer (ROADMAP.md unveraendert, wie gefordert)"
        status: pass
    human_judgment: false

duration: ~35min
completed: 2026-08-26
status: complete  # bis 2026-09-16: blocked (Tag 0 zurueckgestellt) — per Anwenderabnahme geschlossen, siehe Nachtrag am Ende
---

# Phase 2 Plan 6: Tag-0-Vorbedingungen erneut geprueft, PROJECT.md/REQUIREMENTS.md nachgezogen — Tag 0 bleibt zurückgestellt Summary

**Alle sechs Tag-0-Vorbedingungen wurden einzeln gegen frische Belege geprüft — fünf sind erfüllt, SOAK-01 weiterhin nicht; Tag 0 wurde entsprechend NICHT ausgerufen. Unabhängig davon wurden die drei durch Phase 2 überholten PROJECT.md-Einträge und der RECOV-05-Wortlaut in REQUIREMENTS.md nachgezogen.**

## Performance

- **Duration:** ~35 min
- **Completed:** 2026-08-26
- **Tasks:** 2 von 3 durchgeführt (Aufgabe 1: Entscheidungs-Checkpoint mit Vorbedingungsprüfung — Ergebnis "verschieben" bestätigt sich; Aufgabe 2: **nicht ausgeführt**, siehe unten; Aufgabe 3: durchgeführt und committet)
- **Files modified:** 2

## Die sechs Vorbedingungen — Einzelprüfung mit Beleg

| # | Vorbedingung | Ergebnis | Beleg |
|---|---|---|---|
| 1 | Letzter Flash liegt hinter uns (D-10) | **erfüllt** | `docs/hid-robustheit/geraetedurchgang-befund.md` (Flash am 2026-08-26, Exitcode 0, `6b95b8b452ab`) und `02-05-SUMMARY.md` (0x22-Verdikt Ausgang A: additiver Lesezweig bleibt, kein Rücknahmepaket, kein zweiter Flash nötig). Keine offene Codeänderung wartet auf einen Flash. |
| 2 | Komponenten-SHA steht fest und ist die des laufenden Geräts | **erfüllt** | `tools/component-sha.sh` → `6b95b8b452ab`; live abgefragt über `tools/entity-inventar.sh --sekunden 30`: `text_sensor/Komponenten-SHA = 6b95b8b452ab`. Beide Werte stimmen überein. |
| 3 | SOAK-02 ist belegt | **erfüllt** | `tools/entity-inventar.sh --sekunden 15` → Exitcode 0, `ok=49 SKIP=1 FAIL=0` (die eine SKIP-Zeile ist die begründete Ausnahme `sensor:ups_realpower_nominal`). |
| 4 | SOAK-01 ist belegt (D-13) | **NICHT erfüllt** | `docs/soak-01-recorder-nachweis.md`, Abschnitt „Befund": Konfigurationsbeleg erbracht (`purge_keep_days=31`, gesetzt 2026-08-26), Wirkungsbeleg **ausstehend** — der Erhebungsversuch lief gegen einen nicht existierenden Datenbankpfad. „Annahmekriterium erfüllt? → Nein." Das ist eine bewusste Abwägung (Sonderfall in der Methode ausdrücklich vorgesehen), keine Automatik — und genau deshalb gehört sie in diese Entscheidung. |
| 5 | Deckungsprüfer läuft grün, beide Repos sauber committet | **erfüllt** | `./tests/hid_coverage_test.sh`, `tests/diagnose_entities_test.sh`, `tests/provenienz_test.sh`, `tests/ausfall_mitschnitt_test.sh`, `tests/entity_inventar_test.sh` — alle Exitcode 0. `git status --porcelain` und `git -C esphome-components status --porcelain` beide leer (vor dieser Session geprüft). |
| 6 | Dauermitschnitt läuft, 14 Tage scharf (D-14) | **erfüllt** | `tools/ausfall-dauerlauf.sh status` → `Aktivzustand: active`, Protokoll wuchs während dieser Session von 8,5 MiB auf 8,8 MiB (207.038 → 215.496 Zeilen). |

**Ergebnis: 5 von 6 erfüllt, blockiert durch #4 (SOAK-01).** Dies ist dieselbe Blockade wie in `02-05-SUMMARY.md` festgehalten — keine der fünf zuvor erfüllten Vorbedingungen ist inzwischen gekippt, und es wurde **keine neue, bisher unbekannte Blockade** gefunden. Die getroffene Wahl bleibt **`tag-0-verschieben`**: Tag 0 wird nicht auf jetzt gesetzt. Nachprüfung weiterhin für ca. 2026-08-30 vorgesehen (Arbeitsannahme, siehe `docs/soak-01-recorder-nachweis.md`).

Entsprechend wurde **Aufgabe 2** dieses Plans (`docs/dauerbetrieb-tag0.md` anlegen, Tag 0 festschreiben) **nicht ausgeführt** — ihre eigene `<precondition>` verlangt ausdrücklich `tag-0-jetzt`. Es wurde **nicht geflasht**, der Dauermitschnitt läuft unverändert weiter, und die Komponenten-SHA `6b95b8b452ab` bleibt der für einen späteren Tag-0-Anlauf maßgebliche Stand — kein weiterer Flash nötig, sobald der SOAK-01-Wirkungsbeleg nachgereicht ist.

## Accomplishments

- **Sechs Vorbedingungen einzeln mit frischem Beleg geprüft** (siehe Tabelle oben) — die Prüfung war der eigentliche Zweck des Entscheidungs-Checkpoints in Aufgabe 1, unabhängig vom (bereits feststehenden) Ausgang.
- **`.planning/PROJECT.md` auf Phase-2-Stand gebracht (Aufgabe 3):**
  - Der Out-of-Scope-Eintrag „Künstlich provozierter Ausfall vor der Beobachtungsfrist" ist jetzt geteilt: für den **Netzausfall** durch D-01 aufgehoben (hat am 2026-08-26 stattgefunden, einzige Vorbedingung der HID-Tasks 10/11), für den **USB-Abriss** durch D-02 bestätigt (hat ausdrücklich nicht stattgefunden; Ratenbegrenzung und `usb_recovery_given_up` bleiben unbelegt).
  - Der Out-of-Scope-Eintrag „Syslog, NVS-Ablage, Dauer-Logmitschnitt" hebt jetzt nur den **Dauermitschnitt** auf (D-14) — mit der Begründung, dass der Entity-Kanal im Ernstfall zwar `dass` es hing und `dass` die Leiter es fing lieferte, aber nicht `warum`. Syslog und NVS-Ablage bleiben ausgeschlossen.
  - Der Key-Decision-Eintrag „Kein künstlich provozierter Ausfall zum Beweis der Erholungsleiter" ist auf ✓ erledigt gesetzt, mit Verweis auf `docs/hid-robustheit/ausfall-2026-08-25-bericht.md` — der Preis ist am 2026-08-25 hinfällig geworden, weil die Leiter im echten Ernstfall gegriffen hat.
  - Der Constraint-Abschnitt nennt jetzt den zweiten Beobachtungskanal statt „nur ein Kanal" unwidersprochen neben D-14 stehen zu lassen.
  - Keine Zeile gelöscht — Diff zeigt 1 entfernte gegen 16 hinzugefügte Zeilen.
- **`.planning/REQUIREMENTS.md` auf Phase-2-Stand gebracht (Aufgabe 3):**
  - RECOV-05 nennt jetzt die tatsächlich ausgelieferte **Low-Battery-Sperre** als die Zusicherung, **explizit als bewusste Abweichung** vom ursprünglichen, stärkeren Wortlaut ausgewiesen — mit Verweis auf D-07 aus `01-CONTEXT.md` und die Kommentarstelle „Abweichungsvermerk" in `ups_hid.cpp::maybe_start_reboot()`. Die Begründung (Bridge muss sich bei einem mehrstündigen Netzausfall noch selbst heilen können) ist Teil des Texts, nicht nachträglich zurechtgelegt.
  - Die Rückverfolgbarkeitstabelle führt SOAK-01 (offen, mit Verweis auf den ausstehenden Wirkungsbeleg), SOAK-02 und HID-01 bis HID-04 (alle erledigt) jetzt auf ihrem tatsächlichen Stand statt pauschal „Offen".

## Task Commits

Aufgabe 1 (checkpoint:decision) hat keinen eigenen Commit — sie ist die Prüfung selbst, dokumentiert in diesem SUMMARY. Aufgabe 2 wurde nicht ausgeführt, kein Commit.

1. **Aufgabe 3: PROJECT.md und REQUIREMENTS.md nachziehen** — `b2100e5` (docs) — `.planning/PROJECT.md`, `.planning/REQUIREMENTS.md`

**Plan metadata:** *(nach diesem Dokument, siehe `<final_commit>`)*

## Files Created/Modified

- `.planning/PROJECT.md` — drei überholte Out-of-Scope-/Key-Decision-Einträge mit Fazit versehen (D-01/D-02/D-14-Verweise), Constraint-Abschnitt um zweiten Beobachtungskanal ergänzt
- `.planning/REQUIREMENTS.md` — RECOV-05-Wortlaut auf die ausgelieferte Low-Battery-Sperre gebracht (D-07-Verweis), Rückverfolgbarkeitstabelle für die sechs Phase-2-Anforderungen auf Stand gebracht

## Decisions Made

- **Tag 0 bleibt zurückgestellt** — bereits in `02-05-SUMMARY.md` getroffene Nutzerentscheidung; hier erneut gegen alle sechs Vorbedingungen geprüft, keine neue Blockade gefunden, Entscheidung bestätigt sich.
- **Aufgabe 3 unabhängig von der Tag-0-Entscheidung ausgeführt** — der Plan gated nur Aufgabe 2 hinter `tag-0-jetzt` (siehe deren `<precondition>`); Aufgabe 3 trägt keine solche Bedingung und die beiden nachgezogenen Dokumente wären sonst unnötig lange in einem widersprüchlichen Zustand gegenüber dem tatsächlich ausgelieferten Code geblieben.
- **RECOV-05-Korrektur benennt die Abweichung ausdrücklich statt sie stillschweigend zu übernehmen** — der Text nennt sowohl die ausgelieferte Zusicherung als auch die ursprünglich stärker formulierte Anforderung, mit Verweis auf D-07 und die Codestelle.

## Deviations from Plan

None — plan executed exactly as written für die durchgeführten Teile. Aufgabe 2 wurde plangemäß **nicht** ausgeführt, weil ihre eigene `<precondition>` (`tag-0-jetzt`) nicht erfüllt ist; das ist kein Abweichen vom Plan, sondern die im Plan selbst vorgesehene Verzweigung.

## Issues Encountered

Keine neuen. Die bereits aus `02-05-SUMMARY.md` bekannte Blockade (SOAK-01-Wirkungsbeleg ausstehend) besteht unverändert fort; sie wurde hier lediglich erneut gegen frische Belege bestätigt, nicht neu entdeckt.

## User Setup Required

Unverändert gegenüber `02-05-SUMMARY.md`: Für die Wirkungshälfte von SOAK-01 ist beim nächsten Zugriff auf die Home-Assistant-Instanz (vorgesehen ca. 2026-08-30) nötig:

1. Den echten Pfad der Recorder-Datenbank bestätigen (siehe `docs/soak-01-recorder-nachweis.md`, Abschnitt „Nachprüfung").
2. Die SQL-Abfrage aus dem Abschnitt „Methode" gegen diesen Pfad ausführen und Rohergebnis + Uhrzeit zurückmelden.

## Next Phase Readiness

- **Plan 02-06 ist NICHT abgeschlossen.** Aufgabe 2 (Tag 0 festschreiben) steht weiterhin aus, blockiert allein durch SOAK-01. Phase 2 bleibt offen, bis entweder der Wirkungsbeleg nachgereicht wird oder — sollte die Vorbedingung genau so ausgehen — ein zweiter Anlauf dieses Plans stattfindet.
- **Kein Flash in dieser Session.** `git -C esphome-components log --oneline -1` unverändert (`6b95b8b`), Komponenten-SHA `6b95b8b452ab` bleibt der für einen späteren Tag-0-Anlauf maßgebliche Stand.
- **Dauermitschnitt läuft unverändert weiter** (`tools/ausfall-dauerlauf.sh status` → `active`) — er zeichnet unabhängig vom Tag-0-Zeitpunkt kontinuierlich auf, sodass beim späteren Nachtragen von Tag 0 keine Lücke entsteht.
- **PROJECT.md und REQUIREMENTS.md sind jetzt konsistent mit dem ausgelieferten Code** — dieser Teil der Phase ist unabhängig vom SOAK-01-Ausgang abgeschlossen und muss beim nächsten Anlauf von Plan 02-06 nicht wiederholt werden.
- **Diese Phase gilt NICHT als abgeschlossen.** SOAK-01 bleibt in `.planning/REQUIREMENTS.md` bewusst `[ ]`. Ob und wann Phase 2 als abgeschlossen gilt, ist die Entscheidung des Orchestrators, nicht dieses Plans.

---
*Phase: 02-ger-tedurchgang-rollout-deckungsabgleich-startfreigabe*
*Completed: 2026-08-26*

## Self-Check: PASSED

`.planning/phases/02-ger-tedurchgang-rollout-deckungsabgleich-startfreigabe/02-06-SUMMARY.md`
gefunden. Task-Commit-Hash `b2100e5` in der Git-Historie nachweisbar. Dauermitschnitt zum
Zeitpunkt dieser Prüfung weiterhin `active`.

## Nachtrag 2026-09-16 — Abschluss per Anwenderabnahme (Quick 260916-ov0)

Aufgabe 2 dieses Plans wurde nie ausgeführt und ist gegenstandslos — `docs/dauerbetrieb-tag0.md`
wird nicht angelegt. Die Aussagen unter „Next Phase Readiness" oben galten bis heute und bleiben
als historischer Stand stehen. SOAK-01 ist per Anwenderabnahme geschlossen, nicht durch diesen
Plan erbracht. Grundlage und Grenzen der Abnahme: `docs/dauerbetrieb-abnahme.md`.
