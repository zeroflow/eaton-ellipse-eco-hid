---
phase: 01-erholungsleiter-entkoppeln-und-beobachtbar-machen
plan: 03
subsystem: firmware
tags: [esphome, esp32, diagnostics, home-assistant, debug-component, timestamp, documentation]

# Dependency graph
requires:
  - phase: 01-02
    provides: "Vier Diagnose-Entities (recovery_errors_stage1/2/4, last_recovery_reason) im Eltern-Repo, deren Klassifizierung dieser Plan mitprueft"
provides:
  - "debug:-Block (update_interval 60s) mit sechs Diagnose-Entities: reset_reason, free, block, min_free, fragmentation, loop_time -- vollstaendig als YAML, kein Kind-Repo-Code (DIAG-04, DIAG-05)"
  - "template-Sensor 'Letzter erfolgreicher Lesezyklus' mit device_class: timestamp, gespeist aus id(sntp_time).now() und id(ups_monitor)->millis_since_last_read() (DIAG-03)"
  - "tests/diagnose_entities_test.sh -- statischer Test ueber acht Klassifizierungsaussagen (entity_category/state_class/device_class) gegen alle Diagnose-Entities, mit Zaehne-Nachweis"
  - "docs/hid-robustheit.md § 11 'Grenzen der Aussagekraft' -- acht dokumentierte Grenzen, je mit Belegstatus gemessen/belegt/abgeleitet (DIAG-07)"
affects: [phase-2-geraetedurchgang, 01-04-provenienz]

# Tech tracking
tech-stack:
  added: []
  patterns:
    - "ESPHomes eingebaute debug:-Komponente statt eigener C++-Sensoren fuer Reset-Grund/Heap/Loop-Zeit -- erster Einsatz dieser Komponente im Projekt"
    - "Erster platform: template-Sensor im Projekt (Lambda auf zwei bestehende oeffentliche ups_hid-Getter/Zeitquelle, kein neuer C++-Code)"
    - "Aggregierender Struktur-Test: acht Pruefungen aus einer einzigen yaml.safe_load()-Ladung, je Pruefung eine ok/FAIL-Zeile (nicht je Entity), Zaehne-Nachweis gegen eine praeparierte Kopie der YAML"

key-files:
  created:
    - tests/diagnose_entities_test.sh
  modified:
    - eaton-ellipse-eco.yaml
    - docs/hid-robustheit.md

key-decisions:
  - "D-09 exakt wie in 01-CONTEXT.md umgesetzt: Reset-Grund, Heap-Kennzahlen und Loop-Zeit kommen vollstaendig ueber die debug:-Komponente, ohne eine Zeile im Kind-Repo zu aendern"
  - "D-12 exakt wie in 01-CONTEXT.md umgesetzt: der Zeitstempel-Sensor tritt neben seconds_since_last_read, nicht an dessen Stelle -- beide Entities bestehen unveraendert nebeneinander"
  - "D-13 umgesetzt: alle sechs neuen debug:-Entities tragen entity_category: diagnostic explizit in der YAML (nicht von der Plattform automatisch gesetzt, Pitfall 2 aus 01-RESEARCH.md), die fuenf numerischen zusaetzlich state_class: measurement direkt in der YAML statt sich auf eine Python-Typtabelle zu verlassen"
  - "Zeitstempel-Sensor traegt bewusst kein state_class -- ein Zeitstempel ist kein Messwert im Sinne der HA-Langzeitstatistik, das haelt tests/diagnose_entities_test.sh Pruefung 5 fest"
  - "unit_of_measurement bleibt in allen sechs neuen debug:-Entities bewusst weg -- die Plattform bringt die Einheiten mit, ein eigener abweichender Wert waere eine Fehlerquelle ohne Nutzen"

patterns-established:
  - "Aggregierender YAML-Struktur-Test mit yaml.safe_load() + !secret-Platzhalter-Konstruktor statt zeilenbasiertem Grep -- Vorbild fuer kuenftige Klassifizierungspruefungen, die echte YAML-Semantik (verschachtelte Unterschluessel bei platform: debug) statt nur Zeilenmuster brauchen"

requirements-completed: [DIAG-03, DIAG-04, DIAG-05, DIAG-06, DIAG-07]

coverage:
  - id: D1
    description: "Reset-Grund, vier Heap-Kennzahlen und Schleifenlaufzeit als korrekt klassifizierte Diagnose-Entities ueber die debug:-Komponente, ohne Kind-Repo-Code"
    requirement: "DIAG-04, DIAG-05"
    verification:
      - kind: unit
        ref: "grep-Nachweise aus 01-03-PLAN.md Aufgabe 1 (debug:-Block, sechs Felder, fuenf state_class, sechs entity_category, kein unit_of_measurement)"
        status: pass
      - kind: integration
        ref: "./build.sh config eaton-ellipse-eco.yaml && ./build.sh compile eaton-ellipse-eco.yaml"
        status: pass
    human_judgment: false
  - id: D2
    description: "Zeitpunkt des letzten erfolgreichen Lesezyklus als device_class: timestamp sichtbar, seconds_since_last_read bleibt unveraendert bestehen"
    requirement: "DIAG-03"
    verification:
      - kind: unit
        ref: "grep-Nachweise aus 01-03-PLAN.md Aufgabe 2 (platform: template, device_class: timestamp, millis_since_last_read, sntp_time, seconds_since_last_read weiterhin 1x)"
        status: pass
      - kind: unit
        ref: "tests/diagnose_entities_test.sh#Pruefung 5"
        status: pass
      - kind: integration
        ref: "./build.sh compile eaton-ellipse-eco.yaml"
        status: pass
    human_judgment: false
  - id: D3
    description: "Klassifizierung aller Diagnose-Entities (entity_category, state_class, device_class) durch einen Test festgenagelt, mit Zaehne-Nachweis gegen eine bekannte Verletzung"
    requirement: "DIAG-06"
    verification:
      - kind: unit
        ref: "tests/diagnose_entities_test.sh (8/8 ok-Zeilen, Exitcode 0 gegen eaton-ellipse-eco.yaml)"
        status: pass
      - kind: unit
        ref: "Zaehne-Nachweis: entity_category an 'Loop Time' entfernt -> Pruefung 1 und 3 schlagen fehl, Exitcode 1; Original-Datei danach unveraendert wieder Exitcode 0"
        status: pass
    human_judgment: false
  - id: D4
    description: "Grenzen der Aussagekraft in docs/hid-robustheit.md § 11 benannt, mit Belegstatus je Punkt"
    requirement: "DIAG-07"
    verification:
      - kind: unit
        ref: "grep-Nachweise aus 01-03-PLAN.md Aufgabe 3 (Abschnittskopf, acht Punkte, esp_reset_reason, seconds_since_last_read, M1, 'kein Ausfall aufgetreten', 'abgeleitet', keine neue Datei unter docs/)"
        status: pass
    human_judgment: true
    rationale: "Ob der Abschnitt tatsaechlich 'als ehrliche Selbstauskunft' liest und nirgends mehr Gewissheit behauptet als gemessen ist, ist wie im Plan explizit vorgesehen (<human-check>) Ermessenssache, nicht per Grep entscheidbar -- die Watchdog-Nuance (Punkt 1) ist bewusst als *abgeleitet* markiert, nicht als Befund."

duration: ~25min
completed: 2026-08-23
status: complete
---

# Phase 1 Plan 03: Beobachtbarkeitsstrang fertigstellen Summary

**Reset-Grund, vier Heap-Kennzahlen und die Schleifenlaufzeit stehen jetzt ueber ESPHomes eingebaute `debug:`-Komponente als Diagnose-Entities, ergaenzt um einen `device_class: timestamp`-Sensor fuer den letzten erfolgreichen Lesezyklus -- alles ohne eine Zeile Kind-Repo-Code, mit einem neuen Test, der die Klassifizierung aller Diagnose-Entities festnagelt, und einem dokumentierten Abschnitt ueber die Grenzen dieser Aussagekraft.**

## Performance

- **Duration:** ~25 min
- **Completed:** 2026-08-23T21:22:27Z
- **Tasks:** 3 (alle `type="auto"`)
- **Files modified:** 3 (2 im Eltern-Repo veraendert, 1 neu; Kind-Repo unangetastet)

## Accomplishments
- `debug:`-Block (`update_interval: 60s`, bewusst groeber als `ups_hid: update_interval: 10s`) speist sechs neue Entities: „Reset Reason" (`text_sensor`), „Heap Free", „Heap Max Block", „Heap Min Free", „Heap Fragmentation", „Loop Time" (`sensor`) -- alle mit explizitem `entity_category: diagnostic`, die fuenf numerischen zusaetzlich mit `state_class: measurement`
- `platform: template`-Sensor „Letzter erfolgreicher Lesezyklus" (`device_class: timestamp`) liest `id(sntp_time).now()` und `id(ups_monitor)->millis_since_last_read()`; liefert einen leeren Wert statt eines erfundenen Zeitpunkts, solange SNTP nicht synchron ist oder noch nie gelesen wurde -- `seconds_since_last_read` bleibt unveraendert daneben bestehen (D-12)
- `tests/diagnose_entities_test.sh` prueft acht Aussagen (Vollstaendigkeit der `entity_category`, `state_class`-Herkunft, `debug:`-Klassifizierung, `text_sensor`-`device_class`-Beschraenkung, Zeitstempel-Sonderfall, Bestandswahrung dreier Typen) gegen die geladene YAML; Zaehne-Nachweis gegen eine praeparierte Kopie mit entfernter `entity_category` bestaetigt Exitcode 1
- `docs/hid-robustheit.md` § 11 „Grenzen der Aussagekraft" benennt acht Grenzen mit Belegstatus (*gemessen*/*belegt*/*abgeleitet*) -- insbesondere: die Watchdog-Feinunterscheidung ist *abgeleitet*, nicht gemessen, und eine stoerungsfreie Beobachtungsfrist belegt „kein Ausfall aufgetreten", nicht „die Erholungsleiter hat gegriffen"
- Beide Guard-unabhaengigen Builds (`./build.sh config`/`compile eaton-ellipse-eco.yaml`, `./build.sh config nut-ups-hid.yaml`) bleiben gruen; `tests/recovery_entkopplung_test.sh` zeigt keine Regression

## Task Commits

Drei Aufgaben, drei Commits, ausschliesslich im Eltern-Repo (Kind-Repo `esphome-components/` unangetastet, wie von diesem Plan vorgesehen):

1. **Aufgabe 1: Reset-Grund, Heap und Schleifenlaufzeit ueber die debug:-Komponente**
   - `eaton@c023e41` (feat) -- `debug:`-Block, sechs klassifizierte Entities, Kommentar an `free_heap_internal` ergaenzt
2. **Aufgabe 2: Zeitstempel des letzten Lesezyklus und Klassifizierungstest**
   - `eaton@65e21ec` (feat) -- template-Sensor „Letzter erfolgreicher Lesezyklus", neuer `tests/diagnose_entities_test.sh`
3. **Aufgabe 3: Grenzen der Aussagekraft dokumentieren**
   - `eaton@e7fd816` (docs) -- `docs/hid-robustheit.md` § 11

**Plan metadata:** siehe `Final Commit` unten (docs: complete plan)

## Files Created/Modified
- `eaton-ellipse-eco.yaml` - `debug:`-Block, sechs neue Diagnose-Entities (`reset_reason`, `free`, `block`, `min_free`, `fragmentation`, `loop_time`), template-Sensor „Letzter erfolgreicher Lesezyklus", Kommentar an `free_heap_internal` (Abgrenzung zu „Heap Free")
- `tests/diagnose_entities_test.sh` - neuer statischer Test, acht Pruefungen gegen `yaml.safe_load()` der Konfiguration, `!secret`-Platzhalter-Konstruktor, optionaler erster Parameter fuer den YAML-Pfad
- `docs/hid-robustheit.md` - neuer Abschnitt `## 11. Grenzen der Aussagekraft`

## Decisions Made
- D-09/D-12/D-13 exakt wie in `01-CONTEXT.md` festgelegt umgesetzt; keine Abweichung von den geplanten Entity-Namen oder der geplanten Lambda-Form
- `state_class: measurement` und `entity_category: diagnostic` fuer die sechs `debug:`-Entities direkt in der YAML gesetzt statt sich auf eine Python-Typtabelle zu verlassen (bei `platform: debug` gibt es keine solche Tabelle wie bei `platform: ups_hid` -- die YAML-Instanz ist hier die einzige Stelle, an der diese Werte ueberhaupt gesetzt werden koennen)
- `tests/diagnose_entities_test.sh` aggregiert je Pruefung ueber alle betroffenen Entities zu einer ok/FAIL-Zeile (nicht eine Zeile je Entity) -- das erfuellt sowohl „acht Aussagen pruefen" als auch die Acceptance-Vorgabe „acht `ok`-Zeilen bei vollem Durchlauf"

## Deviations from Plan

None - Plan exakt wie geschrieben umgesetzt. Alle Acceptance-Kriterien beider YAML-Aufgaben und der Doku-Aufgabe wurden beim ersten Anlauf erfuellt, keine Rule-1/2/3-Fixes noetig.

## Issues Encountered
- `tests/hid_coverage_test.sh` zeigt weiterhin 12 Verstoesse (unveraendert gegenueber dem Stand nach Plan 01-02, siehe `known_standing_issue` im Auftrag dieses Plans) -- **nicht** gestiegen, obwohl dieser Plan sieben neue Entities hinzufuegt. Grund: `tests/hid_coverage.py` erkennt Entities ausschliesslich ueber ein `type:`-Feld (`yaml_entities()`, zeilenbasiertes Regex `^\s+type:\s*(\w+)\s*$`); `platform: debug`-Unterschluessel und der `platform: template`-Sensor haben kein `type:`-Feld und sind fuer dieses Werkzeug schlicht unsichtbar. Der bestehende `.planning/WINDOWS.md`-Eintrag (id 1) bleibt unveraendert korrekt und wird nicht dupliziert -- der Zaehlerstand, den er nennt (12), stimmt weiterhin.
- Keine weiteren Abweichungen oder unerwarteten Befunde.

## User Setup Required
None - keine externe Diensteinrichtung erforderlich.

## Next Phase Readiness
- Der Beobachtbarkeitsstrang (DIAG-01 bis DIAG-07) ist damit vollstaendig: Fehlerzaehler je Stufe und letzter Fehlergrund aus Plan 01-02, Reset-Grund/Heap/Loop-Zeit/Zeitstempel aus diesem Plan, Klassifizierung durch einen Test festgenagelt, Grenzen dokumentiert
- Plan 01-04 (Provenienz) kann unabhaengig aufsetzen; dieser Plan hat weder `build.sh` noch `upload.sh` veraendert
- Kein Geraet wurde in diesem Plan angefasst (Phase 2 bleibt der einzige Gerätetermin)
- `tests/diagnose_entities_test.sh` ist ein wiederverwendbares Vorbild fuer kuenftige YAML-Struktur-Tests, die echte Semantik statt Zeilenmuster brauchen
- Kein Blocker fuer Plan 01-04

---
*Phase: 01-erholungsleiter-entkoppeln-und-beobachtbar-machen*
*Completed: 2026-08-23*

## Self-Check: PASSED

Alle 3 modifizierten/erstellten Dateien (`eaton-ellipse-eco.yaml`, `tests/diagnose_entities_test.sh`, `docs/hid-robustheit.md`) und alle 3 Task-Commits (`c023e41`, `65e21ec`, `e7fd816`) wurden verifiziert vorhanden.
