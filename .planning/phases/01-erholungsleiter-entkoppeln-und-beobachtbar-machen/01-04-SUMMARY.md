---
phase: 01-erholungsleiter-entkoppeln-und-beobachtbar-machen
plan: 04
subsystem: build-tooling
tags: [build-tooling, provenance, esphome, bash, home-assistant]

# Dependency graph
requires:
  - phase: 01-03
    provides: "Vollstaendiger Beobachtbarkeitsstrang (DIAG-01..07); build.sh und upload.sh von 01-03 unveraendert, damit dieser Plan unabhaengig aufsetzen konnte"
provides:
  - "tools/component-sha.sh -- eigenstaendiges Werkzeug, das die Commit-SHA des Checkouts esphome-components ermittelt (12 Hexziffern, -dirty-Suffix, unknown ohne Checkout, Exitcode 2 bei explizit nicht existierendem Pfad)"
  - "build.sh reicht component_sha als ESPHome-Substitution VOR dem Subcommand an die Docker-esphome-CLI weiter (strukturelle Korrektur der Argumentreihenfolge, nicht nur ein Anhaengen)"
  - "eaton-ellipse-eco.yaml: Substitution component_sha (Default unknown), on_boot/logger.log-Zeile 'Component SHA: ...' (priority 600), text_sensor 'Komponenten-SHA' (entity_category: diagnostic, PROV-03)"
  - "upload.sh verweigert den Flash vor dem OTA-Upload bei -dirty oder unknown (Exitcode 6, D-16); vergleicht nach dem Bauzeit-Treffer zusaetzlich die Komponenten-SHA gegen das Boot-Banner (Exitcode 5 bei Abweichung, PROV-02); bestehende Exitcode-Systematik 0-4 unveraendert, Kopfkommentar dokumentiert 5 und 6 (D-17)"
  - "tests/provenienz_test.sh -- neun Aussagen ueber die ganze Kette ohne Geraet, mit Zaehne-Nachweis gegen eine praeparierte Kopie von upload.sh"
affects: [phase-2-geraetedurchgang, phase-3-upstream-rueckgabe]

# Tech tracking
tech-stack:
  added: []
  patterns:
    - "Eigenstaendiges Shell-Werkzeug (tools/) statt Logik-Duplikation zwischen build.sh und upload.sh -- beide brauchen dieselbe Antwort ueber den Codestand"
    - "Globales ESPHome-CLI-Flag (-s/--substitution) muss strukturell vor dem Subcommand stehen -- Array-basierter Argumentaufbau (sub_args=()) statt Anhaengen an \"$@\""
    - "Zweistufiger Provenienznachweis in upload.sh: Verweigerung vor dem Flash (Checkout-Zustand) + Vergleich nach dem Flash (Boot-Banner) -- zwei unabhaengige Fehlerklassen, zwei unabhaengige Exitcodes"

key-files:
  created:
    - tools/component-sha.sh
    - tests/provenienz_test.sh
  modified:
    - build.sh
    - eaton-ellipse-eco.yaml
    - upload.sh

key-decisions:
  - "D-15 exakt wie in 01-CONTEXT.md umgesetzt: git rev-parse in build.sh -> Substitution -> upload.sh vergleicht gegen das Boot-Banner -> text_sensor in HA. Eine Abweichung ist ein Fehler mit eigenem Exitcode, kein Hinweis"
  - "D-16 umgesetzt: schmutziger Checkout haengt -dirty an, build.sh laeuft trotzdem durch (bauen ja), upload.sh verweigert den Flash (flashen nein) mit Exitcode 6"
  - "D-17 umgesetzt: die bestehende Exitcode-Systematik 0-4 von upload.sh ist wortwoertlich erhalten; die zwei neuen Faelle (5, 6) haben eigene Codes, kein bestehender Code wurde umgedeutet"
  - "upload.sh: die Verweigerung wegen unklaren Checkouts (exit 6) wurde bewusst als einzelne if-Bedingung mit case-Zuweisung eines Verweigerungsgrund-Strings implementiert statt als zwei case-Zweige mit je eigenem exit 6 -- Acceptance-Kriterium verlangt genau EIN 'exit 6' im gesamten Skript"
  - "Der neue text_sensor 'Komponenten-SHA' traegt bewusst kein device_class (text_sensor kennt nur timestamp/date) und kein update_interval (der Wert aendert sich zur Laufzeit nicht) -- exakt wie in RESEARCH.md Pattern 5 vorgezeichnet"

patterns-established:
  - "assert-freier Aggregat-Test mit eigenen temporaeren Git-Repos (tests/provenienz_test.sh) statt Abhaengigkeit vom echten, gitignoreten Kind-Repo-Zustand -- reproduzierbar auch neben laufender Arbeit an esphome-components/"
  - "Optionaler erster Parameter fuer den zu pruefenden Skriptpfad (hier: upload.sh) ermoeglicht den 'Zaehne-Nachweis' gegen eine praeparierte Kopie, ohne das eigentliche Skript anzufassen"

requirements-completed: [PROV-01, PROV-02, PROV-03]

coverage:
  - id: D1
    description: "tools/component-sha.sh ermittelt die Commit-SHA des Kind-Repo-Checkouts als 12 Hexziffern, mit -dirty-Suffix bei unsauberem Arbeitsstand und unknown ohne Git-Checkout"
    requirement: "PROV-01"
    verification:
      - kind: unit
        ref: "tests/provenienz_test.sh#Pruefung 1-4 (eigene temporaere Git-Repos)"
        status: pass
      - kind: unit
        ref: "manuelle grep-/Exitcode-Nachweise aus 01-04-PLAN.md Aufgabe 1 (Muster, wc -l, unknown, -dirty, Exitcode 2)"
        status: pass
    human_judgment: false
  - id: D2
    description: "build.sh reicht component_sha strukturell VOR dem Subcommand an die ESPHome-CLI weiter; ein config-Lauf belegt, dass die Substitution wirklich ankommt und nicht mehr unknown lautet"
    requirement: "PROV-01"
    verification:
      - kind: unit
        ref: "tests/provenienz_test.sh#Pruefung 5-6"
        status: pass
      - kind: integration
        ref: "./build.sh config eaton-ellipse-eco.yaml | grep -qF \"$(tools/component-sha.sh)\" -- Ausgabe enthaelt component_sha: f54bb6535670, nicht component_sha: unknown"
        status: pass
      - kind: integration
        ref: "./build.sh config nut-ups-hid.yaml (fuehrt component_sha nicht -- muss unberuehrt bleiben)"
        status: pass
      - kind: integration
        ref: "./build.sh compile eaton-ellipse-eco.yaml"
        status: pass
    human_judgment: false
  - id: D3
    description: "Komponenten-SHA im Boot-Log (Praefix 'Component SHA:', priority 600) und als HA-Entity 'Komponenten-SHA' (entity_category: diagnostic) sichtbar"
    requirement: "PROV-01, PROV-03"
    verification:
      - kind: unit
        ref: "grep-Nachweise aus 01-04-PLAN.md Aufgabe 2 (component_sha-Default, on_boot, logger.log, Praefix, text_sensor-Name, kein device_class)"
        status: pass
      - kind: unit
        ref: "tests/diagnose_entities_test.sh (weiterhin 8/8 ok, keine Regression durch die neue Entity)"
        status: pass
      - kind: integration
        ref: "./build.sh compile eaton-ellipse-eco.yaml"
        status: pass
    human_judgment: false
  - id: D4
    description: "upload.sh verweigert den Flash vor dem Upload bei -dirty oder unknown (Exitcode 6), das Bauen bleibt erlaubt"
    requirement: "D-16"
    verification:
      - kind: unit
        ref: "tests/provenienz_test.sh#Pruefung 8 (Zeilennummer exit 6 < Zeilennummer build.sh upload)"
        status: pass
      - kind: unit
        ref: "Zaehne-Nachweis: Kopie von upload.sh mit entfernter exit-6-Zeile faellt bei einem Lauf von tests/provenienz_test.sh gegen diese Kopie auf Exitcode 1 zurueck (Pruefung 7 und 8 schlagen fehl)"
        status: pass
    human_judgment: false
  - id: D5
    description: "upload.sh vergleicht nach dem Bauzeit-Treffer zusaetzlich die Komponenten-SHA gegen das Boot-Banner; Abweichung ist Exitcode 5, fehlende Zeile bleibt unentschieden mit Exitcode 4; die bestehende Exitcode-Systematik 0-4 bleibt Wort fuer Wort erhalten"
    requirement: "PROV-02, D-17"
    verification:
      - kind: unit
        ref: "tests/provenienz_test.sh#Pruefung 7 (Kopfkommentar 0-6 lueckenlos, genau ein exit 5 und ein exit 6 im Skript)"
        status: pass
      - kind: unit
        ref: "grep-Nachweise aus 01-04-PLAN.md Aufgabe 3 (exit 0 mindestens 2x, exit 1 genau 1x, exit 4 mindestens 1x -- bestehende Ausgaenge unangetastet)"
        status: pass
      - kind: manual_procedural
        ref: "kein echter ./upload.sh-Lauf gegen das produktive Geraet in dieser Phase -- ausdruecklich Phase 2 vorbehalten (Plan-<human-check>)"
        status: unknown
    human_judgment: true
    rationale: "Der Boot-Banner-Vergleich selbst laesst sich ohne echtes Geraet nur statisch pruefen (Kopfkommentar, Exitcode-Zaehlung, Zeilenreihenfolge); ob die Laufzeitlogik am realen Geraet tatsaechlich einen Rollback erkennt, ist explizit Aufgabe des Gerätedurchgangs in Phase 2 und wird hier bewusst nicht behauptet"

duration: ~20min
completed: 2026-08-23
status: complete
---

# Phase 1 Plan 04: Provenienzkette Summary

**Die Commit-SHA des Kind-Repo-Checkouts esphome-components wird jetzt strukturell (nicht angehaengt) vor dem ESPHome-Subcommand an den Build weitergereicht, erscheint im Boot-Log und als HA-Entity, und `upload.sh` verweigert den Flash bei unklarem Checkout (Exitcode 6) bzw. meldet eine abweichende SHA nach dem Flash als eigenen Fehler (Exitcode 5) — ein neuer Test prueft die ganze Kette ohne Geraet und geht gegen eine praeparierte Verletzung nachweislich rot.**

## Performance

- **Duration:** ~20 min
- **Completed:** 2026-08-23T21:34:16Z
- **Tasks:** 3 (alle `type="auto"`)
- **Files modified:** 5 (3 im Eltern-Repo geaendert, 2 neu; Kind-Repo unangetastet)

## Accomplishments
- `tools/component-sha.sh` (neu, ausfuehrbar) ermittelt die Commit-SHA von `esphome-components/` als zwoelf Hexziffern, haengt bei unsauberem Arbeitsstand `-dirty` an und liefert `unknown`/Exitcode 0 ohne Git-Checkout — ein frischer Klon ohne Kind-Repo bricht den Build nicht hart; ein explizit angegebener, nicht existierender Pfad ist ein Aufruffehler mit Exitcode 2
- `build.sh` baut die `docker run`-Zeile strukturell um: die Substitutionsargumente (`-s component_sha "$sha"`) stehen jetzt **vor** dem Subcommand, nicht dahinter — der eigentliche Befund der Recherche (`-s/--substitution` ist ein globales ESPHome-CLI-Flag). Belegt durch `./build.sh config eaton-ellipse-eco.yaml`, dessen Ausgabe die echte SHA (`f54bb6535670`) enthaelt statt `unknown`
- `eaton-ellipse-eco.yaml` fuehrt `component_sha` (Default `unknown`), eine `on_boot`-Aktion (`priority: 600`) mit `logger.log: "Component SHA: ${component_sha}"` und den neuen `text_sensor` „Komponenten-SHA" (`entity_category: diagnostic`, kein `device_class`, kein `update_interval`) — erster `platform: template`-`text_sensor` im Projekt
- `upload.sh` verweigert den OTA-Upload vor dem Flash, wenn die Komponenten-SHA `-dirty` oder `unknown` ist (Exitcode 6) — das Bauen selbst bleibt jederzeit erlaubt. Nach einem Bauzeit-Treffer folgt ein zweiter, unabhaengiger Vergleich der Komponenten-SHA gegen das Boot-Banner: Abweichung ist ein ALARM mit Exitcode 5, eine fehlende Boot-Log-Zeile bleibt „unentschieden" mit Exitcode 4. Die bestehende Exitcode-Systematik 0-4 ist wortwoertlich erhalten, der Kopfkommentar dokumentiert 5 und 6
- `tests/provenienz_test.sh` (neu) prueft neun Aussagen ueber die ganze Kette in eigenen temporaeren Git-Repos, unabhaengig vom Zustand des echten Kind-Repos; Zaehne-Nachweis: eine Kopie von `upload.sh` mit entfernter `exit 6`-Zeile faellt beim Testlauf gegen diese Kopie auf Exitcode 1 zurueck
- Beide Guard-unabhaengigen Builds (`./build.sh config`/`compile eaton-ellipse-eco.yaml`, `./build.sh config nut-ups-hid.yaml`) bleiben gruen; `tests/build_sh_test.sh`, `tests/build_sh_no_orphan_test.sh`, `tests/recovery_entkopplung_test.sh` und `tests/diagnose_entities_test.sh` zeigen keine Regression

## Task Commits

Drei Aufgaben, drei Commits, ausschliesslich im Eltern-Repo (Kind-Repo `esphome-components/` unangetastet, `git -C esphome-components status --porcelain` leer):

1. **Aufgabe 1: SHA-Ermittlung als eigenes Werkzeug und die Argumentreihenfolge in build.sh**
   - `655447c` (feat) — `tools/component-sha.sh` neu, `build.sh`: `sub_args`-Array vor `docker run`
2. **Aufgabe 2: Substitution, Boot-Logzeile und HA-Entity fuer die Komponenten-SHA**
   - `d56334f` (feat) — `eaton-ellipse-eco.yaml`: Substitution, `on_boot`/`logger.log`, `text_sensor` „Komponenten-SHA"
3. **Aufgabe 3: upload.sh prueft die SHA, verweigert den unklaren Stand, und ein Test haelt die Kette fest**
   - `99cf0e0` (feat) — `upload.sh`: Verweigerung vor dem Flash (Exitcode 6), SHA-Vergleich nach dem Flash (Exitcode 5), Kopfkommentar; `tests/provenienz_test.sh` neu

**Plan metadata:** siehe `Final Commit` unten (docs: complete plan)

## Files Created/Modified
- `tools/component-sha.sh` — neues, ausfuehrbares Werkzeug zur SHA-Ermittlung, gemeinsam genutzt von `build.sh` und `upload.sh`
- `build.sh` — `sub_args`-Argumentaufbau vor dem `docker run`-Subcommand, deutscher Begruendungskommentar
- `eaton-ellipse-eco.yaml` — Substitution `component_sha`, `on_boot`/`logger.log`-Zeile, `text_sensor` „Komponenten-SHA"
- `upload.sh` — Verweigerung vor dem Upload (Exitcode 6), SHA-Vergleich nach dem Boot-Banner (Exitcode 5), erweiterter Kopfkommentar (Codes 5, 6)
- `tests/provenienz_test.sh` — neuer Test, neun Aussagen ueber die Kette ohne Geraet, mit Zaehne-Nachweis

## Decisions Made
- D-15/D-16/D-17 exakt wie in `01-CONTEXT.md` festgelegt umgesetzt; keine Abweichung von der geplanten Kette
- Die Verweigerung wegen unklaren Checkouts in `upload.sh` wurde als eine `if`-Bedingung mit vorgeschalteter `case`-Zuweisung eines Verweigerungsgrund-Strings implementiert (nicht als zwei `case`-Zweige mit je eigenem `exit 6`) — das Acceptance-Kriterium „`grep -c 'exit 6' upload.sh` liefert 1" verlangt genau ein Vorkommen im gesamten Skript, nicht je Fehlerursache eins
- `tools/component-sha.sh` bekommt eine eigene `-h`/`--help`-Kurzhilfe nach dem Projektmuster „Usage/help function first", obwohl das im Plan nicht explizit verlangt war — konsistent mit den Shell-Skript-Konventionen aus `CLAUDE.md`

## Deviations from Plan

None — Plan exakt wie geschrieben umgesetzt. Ein einziger Selbstkorrektur-Zyklus innerhalb Aufgabe 3: der erste Entwurf von `upload.sh`s Verweigerungslogik hatte zwei `case`-Zweige mit je eigenem `exit 6` (einen fuer `-dirty`, einen fuer `unknown`), was das Acceptance-Kriterium „`grep -c 'exit 6' upload.sh` liefert 1" verletzte (2 Treffer statt 1). Vor dem Commit auf eine gemeinsame `if`-Bedingung mit vorgeschaltetem Verweigerungsgrund-String umgestellt — kein Rule-1/2/3-Fix im Nachhinein, sondern waehrend der Umsetzung selbst korrigiert, keine separate Commit-Historie dafuer noetig.

## Issues Encountered
- `tests/hid_coverage_test.sh` zeigt weiterhin 12 Verstoesse (unveraendert gegenueber dem Stand nach Plan 01-03, siehe `known_standing_issue` im Auftrag dieses Plans) — der neue `text_sensor` „Komponenten-SHA" hat wie „Letzter erfolgreicher Lesezyklus" aus 01-03 kein `type:`-Feld und ist fuer `hid_coverage.py` (zeilenbasiertes Regex auf `type:`) unsichtbar. Der Zaehlerstand hat sich dadurch nicht veraendert; der bestehende `.planning/WINDOWS.md`-Eintrag (id 1, weiterhin 12 Verstoesse dokumentiert) bleibt unveraendert korrekt und wird **nicht** aktualisiert oder dupliziert.
- Keine weiteren Abweichungen oder unerwarteten Befunde.

## User Setup Required
None — keine externe Diensteinrichtung erforderlich.

## Next Phase Readiness
- Die Provenienzkette (PROV-01 bis PROV-03) ist damit vollstaendig: SHA-Ermittlung, korrekte Argumentreihenfolge in `build.sh`, Boot-Log-Zeile, HA-Entity, Verweigerung bei unklarem Checkout, Abweichungserkennung nach dem Flash — alles ohne ein einziges echtes `upload.sh`-Gerätetermin.
- **Phase 1 (erholungsleiter-entkoppeln-und-beobachtbar-machen) ist damit vollstaendig**: alle vier Plaene (01-01 Entkopplung, 01-02 Fehlerzaehler/-gruende, 01-03 debug:-Komponente/Zeitstempel, 01-04 Provenienzkette) sind abgeschlossen.
- Kein Geraet wurde in dieser Phase angefasst — der erste echte `./upload.sh`-Lauf gegen das produktive Geraet bleibt Phase 2 vorbehalten, wo er die hier gebaute Provenienzkette zum ersten Mal am realen Boot-Banner belegt.
- Offene Punkte fuer Phase 2/spaeter (unveraendert aus vorherigen Plaenen): A0 (HA-Recorder-Purge vor dem 14-Tage-Nachweis pruefen), A1/A2 (USB-Host-Client-API-Audit), `.planning/WINDOWS.md`-Eintrag 1 (hid_coverage.py sieht `type:`-lose Entities nicht) bleibt offen und unveraendert.
- Kein Blocker fuer den Phasenuebergang.

---
*Phase: 01-erholungsleiter-entkoppeln-und-beobachtbar-machen*
*Completed: 2026-08-23*

## Self-Check: PASSED

Alle 5 modifizierten/erstellten Dateien (`tools/component-sha.sh`, `tests/provenienz_test.sh`, `build.sh`, `upload.sh`, `eaton-ellipse-eco.yaml`) und alle 3 Task-Commits (`655447c`, `d56334f`, `99cf0e0`) wurden verifiziert vorhanden.
