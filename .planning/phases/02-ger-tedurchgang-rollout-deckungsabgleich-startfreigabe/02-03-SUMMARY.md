---
phase: 02-ger-tedurchgang-rollout-deckungsabgleich-startfreigabe
plan: 03
subsystem: documentation
tags: [markdown, ha-recorder, sqlite, uat, docs-only]

requires:
  - phase: 02-ger-tedurchgang-rollout-deckungsabgleich-startfreigabe/02-01
    provides: vollstaendige HID-Deckungstabelle, 0x22-Verdikt noch offen
  - phase: 02-ger-tedurchgang-rollout-deckungsabgleich-startfreigabe/02-02
    provides: ausfall-mitschnitt.sh mit curl-Exitcode-Auswertung (D-15.1), Dauerlauf-Waechter
provides:
  - "docs/hid-robustheit/ausfall-2026-08-25-bericht.md: einzige Analysestelle des 14:05-Ernstfalls, mit sauberer Trennung 'belegt' vs. 'nicht belegt' und allen drei D-16-Beobachtbarkeitsgrenzen"
  - "docs/soak-01-recorder-nachweis.md: Methode, SQL-Abfrage und Annahmekriterium fuer den SOAK-01-Beleg, Befund-Tabelle fuer Plan 02-05"
  - "01-UAT.md: Pruefpunkte 1 und 3 bestanden, 5 und 6 als Teilbeleg, Zaehlblock stimmig"
affects: [02-05, 02-06]

tech-stack:
  added: []
  patterns:
    - "Ein Dokument traegt die Analyse, alle anderen verweisen nur darauf (D-03) -- verhindert Auseinanderlaufen bei spaeteren Korrekturen"
    - "Belegstatus je Aussage (gemessen/belegt/abgeleitet), uebernommen aus docs/hid-robustheit.md Abschnitt 11"

key-files:
  created:
    - docs/hid-robustheit/ausfall-2026-08-25-bericht.md
    - docs/soak-01-recorder-nachweis.md
  modified:
    - .planning/phases/01-erholungsleiter-entkoppeln-und-beobachtbar-machen/01-UAT.md

key-decisions:
  - "Der Ausfallbericht trennt 'was der String belegt' von 'was er nicht belegt' in zwei eigenen Abschnitten und benennt die frueher korrigierte Fehldeutung ('Haenger bei stehender Verbindung') explizit, statt sie zu verschweigen -- Wiederholung waere sonst wieder moeglich"
  - "Der Auswertebefehl im Bericht beschreibt den aktuellen (Plan-02-02-) Stand von tools/ausfall-mitschnitt.sh: die vier Abbruchmarken im Ernstfall-Mitschnitt tragen kein curl_rc (Mitschnitt entstand vor D-15.1) und werden deshalb korrekt als 'unbekannt', nicht als Neustart klassifiziert -- gegen den echten Mitschnitt verifiziert"
  - "SOAK-01 bleibt in REQUIREMENTS.md unmarkiert -- dieser Plan liefert nur Methode und Annahmekriterium, der tatsaechliche Befund (SQL-Ergebnis aus der HA-Instanz des Anwenders) entsteht erst in Plan 02-05"
  - "01-UAT.md-Eintraege 5 und 6 folgen dem Teilbeleg-Muster von Eintrag 7 ('Teilbeleg erbracht:'), bleiben blocked_by: physical-device -- nur die Trennschaerfe der drei Stufenzaehler und der Log-Abgleich sind unbelegt, nicht der gesamte Pruefpunkt"

patterns-established:
  - "Teilbeleg-Reason-Praefix 'Teilbeleg erbracht:' fuer UAT-Eintraege, die durch einen Ernstfall teilweise, aber nicht vollstaendig eingeloest sind"

requirements-completed: []  # SOAK-01 bewusst NICHT markiert -- Befund folgt in Plan 02-05 (siehe key-decisions)

coverage:
  - id: D1
    description: "Ausfallbericht dokumentiert den 14:05-Ernstfall als einzige Analysestelle, zitiert den NVS-String vollstaendig, trennt Beleg von Deutung, listet alle drei D-16-Grenzen mit Codeverweis"
    requirement: SOAK-01
    verification:
      - kind: other
        ref: "grep-Pruefungen aus 02-03-PLAN.md Aufgabe 1 (NVS-String woertlich, Reboot-Grund, belegt/nicht-belegt-Ueberschriften, window_ms, usb_recovery_given_up, Mitschnittverweis) -- alle bestanden"
        status: pass
    human_judgment: false
  - id: D2
    description: "01-UAT.md fortgeschrieben: Pruefpunkte 1/3 pass, 5/6 Teilbeleg, Zaehlblock passed:4/blocked:7 stimmt mit den Eintraegen ueberein, kein expected:-Feld geaendert, Gaps/Deferred Follow-Ups unangetastet"
    requirement: SOAK-01
    verification:
      - kind: unit
        ref: "python3-Pruefausdruck aus 02-03-PLAN.md Aufgabe 2 (result:pass==4, result:blocked==7, Zaehlblock, >=4 Verweise auf den Bericht) -- 'ok'"
        status: pass
    human_judgment: false
  - id: D3
    description: "soak-01-recorder-nachweis.md legt Methode (Konfigurationsauszug + SQL-Wirkungsbeleg gegen states/states_meta), beide Ausfuehrungswege und ein eindeutiges Annahmekriterium samt Sonderfall fest; Befund-Tabelle mit sechs leeren Zeilen fuer Plan 02-05"
    requirement: SOAK-01
    verification:
      - kind: other
        ref: "grep-Pruefungen aus 02-03-PLAN.md Aufgabe 3 (vier Ueberschriften, SQL mit MIN(/last_updated_ts/states_meta/WHERE entity_id, beide Ausfuehrungswege, Zehn-Tage-Standardwert, Berichtsverweis, Befund-Tabelle) -- alle bestanden"
        status: pass
    human_judgment: true
    rationale: "Das eigentliche SOAK-01-Ergebnis (ob die HA-Instanz tatsaechlich >=20 Tage Historie haelt) ist backstop-truth aus der Home-Assistant-Instanz des Anwenders und kann von diesem Repo aus nicht automatisiert geprueft werden; dieser Plan liefert nur die Methode dafuer (siehe requirements-completed)."

duration: ~40min
completed: 2026-08-26
status: complete
---

# Phase 2 Plan 3: Ausfallbericht, Phase-01-UAT-Fortschreibung, SOAK-01-Belegmethode Summary

**Der Ernstfall vom 2026-08-25 ist an genau einer Stelle mit sauberer Trennung von Beleg und Deutung aktenkundig, vier Phase-01-UAT-Prüfpunkte sind damit eingelöst, und für SOAK-01 steht eine Methode mit SQL-Abfrage und Annahmekriterium bereit.**

## Performance

- **Duration:** ~40 min
- **Tasks:** 3
- **Files modified:** 3 (2 neu, 1 geändert)

## Accomplishments

- `docs/hid-robustheit/ausfall-2026-08-25-bericht.md` zitiert den NVS-String `Letzte Erholung` vollständig, trennt in eigenen Abschnitten "Was der String belegt" von "Was der String nicht belegt" und benennt ausdrücklich, dass `conn=1 proto=1 dev=1` eine Momentaufnahme am Ende der 247-Sekunden-Fehlerserie ist, kein Verbindungsverlauf — genau die Deutung, die in Commit `9317ee5` bereits einmal korrigiert werden musste, taucht hier nicht wieder auf.
- Alle drei D-16-Beobachtbarkeitsgrenzen stehen einzeln mit Codeverweis im Bericht: NVS trägt nur das jüngste Ereignis (`ups_hid.cpp:36-41`), der Beweis-String ist Momentaufnahme statt Verlauf (`build_recovery_evidence()`, `ups_hid.cpp:929-956`), die Restlaufzeit des 24-h-Neustartfensters ist nirgends ablesbar (`reboot_window_elapsed_ms()`, `ups_hid.cpp:849-875`; `constants_ups.h:152`; `dump_config()` gibt nur `window_count`, nie `window_ms`).
- Der Auswertebefehl `tools/ausfall-mitschnitt.sh --auswerten` wird im Bericht so beschrieben, wie er nach Plan 02-02 tatsächlich läuft: gegen den echten Mitschnitt verifiziert, klassifiziert er die vier Abbruchmarken (ohne `curl_rc`, weil der Mitschnitt vor D-15.1 entstand) korrekt als `unbekannt (Mitschnitt vor D-15.1)` und meldet `keine moeglichen Geraeteneustarts` — keine falsche Fährte zu einer inzwischen veralteten Skriptversion.
- `01-UAT.md`: Prüfpunkte 1 und 3 auf `pass` mit knappem `reported:`-Verweis auf den Bericht; Prüfpunkte 5 und 6 als Teilbeleg im Muster von Eintrag 7 (`reason: "Teilbeleg erbracht: ..."`), weiterhin `blocked_by: physical-device`. Zählblock auf `passed: 4` / `blocked: 7` nachgezogen, `total: 12` unverändert; kein `expected:`-Feld geändert, `## Gaps` und `## Deferred Follow-Ups` unangetastet.
- `docs/soak-01-recorder-nachweis.md`: vier Abschnitte (Warum nicht bloß Formalie, Methode, Annahmekriterium, Befund). Methode verlangt zwei Belege — Konfigurationsauszug (`purge_keep_days >= 20`, D-13) und Wirkungsbeleg (`SELECT MIN(states.last_updated_ts) ... LEFT JOIN states_meta ... WHERE states_meta.entity_id = ...`), beide Ausführungswege (`sql:`-Integration, `sqlite3`-CLI gegen `home-assistant_v2.db`) beschrieben. Annahmekriterium nennt den Sonderfall "Einstellung stimmt, Tiefe fehlt noch" als eigenen, gültigen Ausgang. Befund-Abschnitt trägt eine sechszeilige Tabelle mit leerer Wertespalte für Plan 02-05.

## Task Commits

Each task was committed atomically:

1. **Aufgabe 1: Ausfallbericht zum Ernstfall vom 2026-08-25** - `73aa1a6` (docs)
2. **Aufgabe 2: Phase-01-UAT fortschreiben** - `f4f3d57` (docs)
3. **Aufgabe 3: Belegdokument für die HA-Aufbewahrung anlegen (SOAK-01)** - `2b53de3` (docs)

**Plan metadata:** siehe unten (dieser Commit)

## Files Created/Modified

- `docs/hid-robustheit/ausfall-2026-08-25-bericht.md` - einzige Analysestelle des 14:05-Ernstfalls (D-03)
- `docs/soak-01-recorder-nachweis.md` - Methode, SQL-Abfrage, Annahmekriterium für SOAK-01
- `.planning/phases/01-erholungsleiter-entkoppeln-und-beobachtbar-machen/01-UAT.md` - vier Prüfpunkte fortgeschrieben, Zählblock aktualisiert

## Decisions Made

- Ausfallbericht: die überdehnte frühere Lesart ("Hänger bei stehender Verbindung, kein Abriss") wird im Bericht selbst benannt statt verschwiegen, damit sie nicht erneut auftreten kann — nachvollziehbar aus der Prohibition der Phase (verbindlich, `verification: judgment`).
- Der Auswertebefehl-Hinweis im Bericht wurde bewusst um einen Absatz erweitert, der erklärt, warum der Ernstfall-Mitschnitt trotz aktueller Skriptlogik als `unbekannt` statt als Neustart erscheint (Mitschnitt entstand vor der D-15.1-Nachrüstung) — ohne diesen Hinweis läse sich die Ausgabe wie eine Lücke im Skript, ist aber ein Alter-des-Mitschnitts-Effekt.
- SOAK-01 bleibt in `REQUIREMENTS.md` unmarkiert (`requirements-completed: []`), obwohl es im Plan-Frontmatter steht — der wörtliche Anforderungstext verlangt den tatsächlichen HA-Befund, den erst Plan 02-05 am Gerät liefert. Dieselbe Linie wie Plan 02-02.

## Deviations from Plan

None - plan executed exactly as written.

## Issues Encountered

None.

## User Setup Required

None - keine externe Dienstkonfiguration nötig. Der eigentliche SOAK-01-Beleg (SQL-Abfrage gegen die HA-Recorder-Datenbank) ist ausdrücklich Aufgabe von Plan 02-05, nicht dieses Plans.

## Next Phase Readiness

- `docs/hid-robustheit/ausfall-2026-08-25-bericht.md` ist bereit als alleinige Analysestelle; künftige Änderungen an der Deutung des Ernstfalls gehören ausschließlich hierher.
- `docs/soak-01-recorder-nachweis.md` ist bereit für Plan 02-05 — nur noch der Befund-Abschnitt ist auszufüllen.
- Kein Blocker für 02-04/02-05/02-06 aus diesem Plan.

---
*Phase: 02-ger-tedurchgang-rollout-deckungsabgleich-startfreigabe*
*Completed: 2026-08-26*

## Self-Check: PASSED

- FOUND: docs/hid-robustheit/ausfall-2026-08-25-bericht.md
- FOUND: docs/soak-01-recorder-nachweis.md
- FOUND: .planning/phases/01-erholungsleiter-entkoppeln-und-beobachtbar-machen/01-UAT.md
- FOUND: 73aa1a6 (Aufgabe 1)
- FOUND: f4f3d57 (Aufgabe 2)
- FOUND: 2b53de3 (Aufgabe 3)
