---
phase: 01-erholungsleiter-entkoppeln-und-beobachtbar-machen
plan: 01
subsystem: firmware
tags: [esphome, esp32, usb-hid, recovery, firmware, esp-idf]

# Dependency graph
requires: []
provides:
  - "Compile-Zeit-Guard UPS_HID_ENABLE_PORT_POWER_CYCLE (Default 0) legt Erholungsstufe 3 (Root-Port stromlos schalten) still, ohne den Code zu loeschen"
  - "Eigener Laufzeitschalter stage4_auto_reboot fuer Erholungsstufe 4 (App.safe_reboot()), unabhaengig von Stufe 3"
  - "Neuer Ausloeser by_stage2_exhausted: Stufe 4 laeuft nach rund 3-4 min ohne Lesezyklus an statt nach 30, sobald Stufe 2 ihre Anlaeufe verbraucht hat"
  - "Helferfunktion stage3_reboot_request() als einziger, vollstaendig geschuetzter Uebergang von einem (heute nicht gebauten) Stufe-3-Antrag zu Stufe 4"
  - "tests/recovery_entkopplung_test.sh -- statischer Regressionstest, der die Trennung von Stufe 3 und Stufe 4 gegen den Quelltext festnagelt"
affects: [01-02-diagnose-entities, 01-03-provenienz, phase-2-geraetedurchgang]

# Tech tracking
tech-stack:
  added: []
  patterns:
    - "Compile-Zeit-Guard statt Laufzeitschalter fuer hardwarebedingt wirkungslosen Code (#ifndef/#define/#endif direkt im Header)"
    - "Un-guarded Aufrufstelle + guarded Definition + #else-Inline-Stub: eine Funktion, deren Aufruf in beiden Guard-Zustaenden uebersetzt, waehrend ihre echte Logik vollstaendig hinter dem Guard liegt"

key-files:
  created:
    - tests/recovery_entkopplung_test.sh
  modified:
    - esphome-components/components/ups_hid/ups_hid.h
    - esphome-components/components/ups_hid/ups_hid.cpp
    - esphome-components/components/ups_hid/__init__.py
    - eaton-ellipse-eco.yaml

key-decisions:
  - "D-01/D-03: Stufe 3 bleibt im Repo, wird aber per Compile-Zeit-Guard (kein Config-Key, kein cg.add_define()) gar nicht gebaut -- 'nicht baubar, weil wirkungslos' statt 'deaktiviert'"
  - "D-02: usb_recovery_/usb_recovery umbenannt zu stage4_auto_reboot_/stage4_auto_reboot -- der Schalter sagt seit der Entkopplung nichts mehr ueber Stufe 3 aus"
  - "D-04: by_stage2_exhausted als eigener, von Stufe 3 unabhaengiger Stufe-4-Ausloeser; ~3-4 min statt 30 min, begrenzt durch das unveraenderte RebootBudget im NVS"
  - "D-06: die drei alten stufe-3-gebundenen Ausloeser wandern vollstaendig in die neue, geschuetzte Helferfunktion stage3_reboot_request(); ihr Aufruf in maybe_start_reboot() bleibt bewusst ungeschuetzt (der #else-Rumpf in ups_hid.h liefert nullptr)"
  - "D-07 (Abweichung von REQUIREMENTS.md/RECOV-05, dokumentiert im Code): nur die LB-Sperre, keine Sperre auf reinen Batteriebetrieb -- Wortlautkorrektur folgt beim Phasenuebergang"

patterns-established:
  - "Un-guarded Aufrufstelle mit geschuetzter Definition + #else-Stub, wenn ein Funktionsaufruf guard-unabhaengig uebersetzbar bleiben soll"
  - "Statischer Python-Regressionstest mit Praeprozessor-Regionstracking (verschachtelte #if/#ifdef/#ifndef/#else/#endif), Vorbild fuer kuenftige Compile-Guard-Pruefungen"

requirements-completed: [RECOV-01, RECOV-02, RECOV-03, RECOV-04, RECOV-05]

coverage:
  - id: D1
    description: "Erholungsstufe 3 liegt hinter dem Compile-Zeit-Guard UPS_HID_ENABLE_PORT_POWER_CYCLE (Default 0); kein Config-Weg kann sie scharf schalten"
    requirement: "RECOV-03"
    verification:
      - kind: unit
        ref: "tests/recovery_entkopplung_test.sh#Pruefung 1-3"
        status: pass
      - kind: integration
        ref: "./build.sh compile eaton-ellipse-eco.yaml (Guard 0 und 1)"
        status: pass
    human_judgment: false
  - id: D2
    description: "Stufe 4 (safe_reboot()) ist ueber stage4_auto_reboot scharf, unabhaengig von Stufe 3"
    requirement: "RECOV-01"
    verification:
      - kind: unit
        ref: "tests/recovery_entkopplung_test.sh#Pruefung 5, 7, 8"
        status: pass
    human_judgment: false
  - id: D3
    description: "Stufe 4 hat mit by_stage2_exhausted einen eigenen, von Stufe 3 unabhaengigen Ausloeser (rund 3-4 min statt 30) neben by_age"
    requirement: "RECOV-02"
    verification:
      - kind: unit
        ref: "tests/recovery_entkopplung_test.sh#Pruefung 6-7"
        status: pass
    human_judgment: true
    rationale: "Die Zeitrechnung (~3-4 min bis Stufe 2 erschoepft ist) ist gegen RECOVERY_POLICY im Code verifiziert, aber ob der Ausloeser am echten Geraet im echten Ausfall zeitgerecht anschlaegt, ist nur im Dauerbetrieb zu belegen -- das ist ausdruecklich als backstop-truth in must_haves gefuehrt."
  - id: D4
    description: "RebootBudget im NVS (2 je Ausfall, 3 je 24h) und die LB-Sperre bleiben unveraendert wirksam, auch mit dem schnelleren Ausloeser"
    requirement: "RECOV-04, RECOV-05"
    verification:
      - kind: unit
        ref: "tests/recovery_entkopplung_test.sh#Pruefung 7"
        status: pass
    human_judgment: true
    rationale: "Die Sperren stehen nachweislich unveraendert im Rumpf von maybe_start_reboot(); dass sie im echten Dauerausfall auch tatsaechlich greifen (RECOV-04) und dass die im Code dokumentierte Abweichung von RECOV-05 (D-07, nur LB-Sperre statt LB-oder-Batterie-Sperre) akzeptabel bleibt, ist Ermessenssache mit Beleg im Dauerbetrieb, nicht per Unit-Test entscheidbar."
  - id: D5
    description: "Statischer Regressionstest tests/recovery_entkopplung_test.sh nagelt die Trennung fest und geht gegen eine bekannte Verletzung rot"
    verification:
      - kind: unit
        ref: "tests/recovery_entkopplung_test.sh (9/9 ok-Zeilen)"
        status: pass
      - kind: unit
        ref: "Zaehne-Nachweis: UPS_HID_ENABLE_PORT_POWER_CYCLE=1 -> exit 1, danach exit 0"
        status: pass
    human_judgment: false

duration: 26min
completed: 2026-08-23
status: complete
---

# Phase 1 Plan 01: Erholungsleiter entkoppeln und beobachtbar machen Summary

**Erholungsstufe 3 (Root-Port-Zyklus) hinter einen Compile-Zeit-Guard gelegt, Stufe 4 (`safe_reboot()`) mit eigenem Laufzeitschalter `stage4_auto_reboot` und eigenem Ausloeser `by_stage2_exhausted` (~3-4 min statt 30) produktiv erreichbar gemacht, dazu ein statischer Regressionstest, der die Trennung festnagelt.**

## Performance

- **Duration:** ~26 min gesamt (Aufgabe 1 in einer vorherigen Sitzung bis zum Tracer-Feedback-Gate, Aufgaben 2-3 in dieser fortgesetzten Sitzung nach Nutzerfreigabe)
- **Started:** 2026-08-23T20:27:13Z (Aufgabe 1, Commit esphome-components@edb5a03)
- **Completed:** 2026-08-23T20:53:10Z (Aufgabe 3, Commit eaeb513)
- **Tasks:** 3 (1 Tracer + 2 auto)
- **Files modified:** 5 (4 im Kind-Repo/Eltern-Repo aus Aufgabe 1+2, 1 neu aus Aufgabe 3)

## Accomplishments
- Erholungsstufe 3 ist auf dieser Hardware nicht mehr baubar (`UPS_HID_ENABLE_PORT_POWER_CYCLE`, Default 0) statt nur per Laufzeitschalter deaktiviert
- Erholungsstufe 4 (`App.safe_reboot()`) ist ueber `stage4_auto_reboot: true` in `eaton-ellipse-eco.yaml` scharf, ohne dass Stufe 3 dafuer irgendetwas beitragen muesste
- Stufe 4 hat mit `by_stage2_exhausted` einen eigenen, von Stufe 3 unabhaengigen Ausloeser: laeuft nach rund 3-4 min ohne Lesezyklus an, statt nach 30
- Beide Guard-Zustaende (0 und 1) kompilieren; `tests/recovery_entkopplung_test.sh` prueft das statisch und dauerhaft gegen Regression

## Task Commits

Zwei Repos, drei Aufgaben-Commits (Aufgabe 1 in einer vorherigen Sitzung, Aufgaben 2-3 in dieser fortgesetzten Sitzung):

1. **Aufgabe 1 (Tracer): Stufe 3 hinter den Compile-Guard, Stufe 4 an eigenen Schalter**
   - `esphome-components@edb5a03` (feat) -- Kind-Repo: Guard, `set_stage4_auto_reboot()`, `__init__.py`-Schema, `dump_config()`
   - `eaton@6dd754e` (feat) -- Eltern-Repo: `stage4_auto_reboot: true` in `eaton-ellipse-eco.yaml`
2. **Aufgabe 2: Eigener Stufe-4-Ausloeser aus der erschoepften Stufe 2**
   - `esphome-components@847792f` (feat) -- Kind-Repo: `by_stage2_exhausted`, `stage3_reboot_request()`, Entfernung der transitionellen `#if/#else`-Konstruktion, LB-Sperre-Kommentar ergaenzt, `by_stuck`-Kollision behoben
3. **Aufgabe 3: Statischer Regressionstest fuer die Entkopplung**
   - `eaton@eaeb513` (test) -- Eltern-Repo: `tests/recovery_entkopplung_test.sh`

**Plan metadata:** siehe `Final Commit` unten (docs: complete plan)

## Files Created/Modified
- `esphome-components/components/ups_hid/ups_hid.h` - Compile-Guard, `set_stage4_auto_reboot()`/`stage4_auto_reboot_`, `stage3_reboot_request()`-Deklaration mit geschuetzter/#else-Variante
- `esphome-components/components/ups_hid/ups_hid.cpp` - `maybe_start_port_power_cycle()`/`poll_port_power_cycle()` vollstaendig geschuetzt, `stage3_reboot_request()`-Definition, neu geschriebenes `maybe_start_reboot()` mit `by_stage2_exhausted`/`by_age`, `dump_config()`
- `esphome-components/components/ups_hid/__init__.py` - `CONF_STAGE4_AUTO_REBOOT` statt `CONF_USB_RECOVERY`
- `eaton-ellipse-eco.yaml` - `stage4_auto_reboot: true` statt `usb_recovery: false`, Begruendungskommentar neu gefasst
- `tests/recovery_entkopplung_test.sh` - neuer statischer Regressionstest (9 Pruefungen, Praeprozessor-Regionstracking)

## Decisions Made
- D-02/D-04/D-06 exakt wie in `01-CONTEXT.md` festgelegt umgesetzt; keine Abweichung von den geplanten Bezeichnern (`stage4_auto_reboot`, `by_stage2_exhausted`, `stage3_reboot_request`)
- Der Aufruf von `stage3_reboot_request()` in `maybe_start_reboot()` bleibt bewusst ungeschuetzt (kein `#if` um den Aufruf) -- das ist die einzige Stelle, an der der Rumpf von `maybe_start_reboot()` guard-unabhaengig bleibt; der `#else`-Rumpf in `ups_hid.h` liefert `nullptr`. Diese Interpretation folgt der must_haves-Wahrheit in `01-01-PLAN.md` ("stage3_reboot_request() ist vollstaendig hinter dem Guard definiert und liefert ohne Guard nullptr") und wurde beim Schreiben des Regressionstests entsprechend umgesetzt (siehe Deviation 2 unten)

## Deviations from Plan

### Auto-fixed Issues

**1. [Rule 3 - Blocking] Transitionelle `#if/#else`-Konstruktion aus Aufgabe 1 entfernt**
- **Found during:** Aufgabe 2 (bereits in Aufgabe 1 als bekannte Uebergangsloesung dokumentiert und im Continuation-Prompt ausdruecklich zur Aufloesung markiert)
- **Issue:** Aufgabe 1 hatte `by_stage3 = reboot_requested_` unter `#if UPS_HID_ENABLE_PORT_POWER_CYCLE` und `by_stage3 = false` im `#else`-Zweig belassen, weil `maybe_start_reboot()`s alter `by_stage3`-Ausloeser sonst nicht kompiliert haette
- **Fix:** Vollstaendig durch die neue Helferfunktion `stage3_reboot_request()` ersetzt; die transitionelle Konstruktion existiert nicht mehr
- **Files modified:** `esphome-components/components/ups_hid/ups_hid.cpp`
- **Verification:** `grep -v '^[[:space:]]*//' ups_hid.cpp | grep -c 'by_stage3'` liefert 0; beide Guard-Zustaende kompilieren
- **Committed in:** `esphome-components@847792f`

**2. [Rule 3 - Blocking] Namenskollision bei `by_stuck` behoben**
- **Found during:** Aufgabe 2, beim Verifizieren der Acceptance-Criteria-Greps
- **Issue:** `maybe_start_port_power_cycle()` (bereits vor Phase 1 vorhanden, vollstaendig hinter dem Guard) fuehrt eine eigene, semantisch andere lokale Variable `by_stuck` (prueft, ob *Stufe 2* im Transport feststeckt, als Ausloeser fuer *Stufe 3*). Nach dem Entfernen des alten, gleichnamigen `by_stuck` aus `maybe_start_reboot()` (der pruefte, ob *Stufe 3* feststeckt) blieb dieses zweite, unabhaengige Vorkommen im Quelltext stehen -- das haette sowohl Aufgabe 2s eigenes Acceptance-Kriterium als auch Aufgabe 3s Regressionstest (Suchmuster `by_stuck` file-weit) faelschlich rot laufen lassen, obwohl kein stufe-3-gebundener Ausloeser mehr existiert
- **Fix:** Lokale Variable in `maybe_start_port_power_cycle()` zu `by_stage2_stuck` umbenannt (reine Umbenennung, keine Verhaltensaenderung); Kommentar ergaenzt, der die Namenskollision und ihre Aufloesung erklaert
- **Files modified:** `esphome-components/components/ups_hid/ups_hid.cpp`
- **Verification:** `grep -v '^[[:space:]]*//' ups_hid.cpp | grep -c 'by_stuck'` liefert 0; `./build.sh compile eaton-ellipse-eco.yaml` bleibt gruen
- **Committed in:** `esphome-components@847792f`

---

**Total deviations:** 2 auto-fixed (beide Rule 3 - Blocking, beide notwendig, um Aufgabe 2 abzuschliessen und Aufgabe 3s Regressionstest korrekt zu halten)
**Impact on plan:** Keine Scope-Erweiterung. Beide Fixes waren im Continuation-Prompt bzw. in der Acceptance-Criteria-Verifikation bereits als noetig erkennbar.

## Issues Encountered
- Aufgabe 3s Plantext ("Jede Fundstelle von `stage3_reboot_request` in `ups_hid.cpp` liegt in einer geschuetzten Region") wuerde woertlich genommen mit Aufgabe 2s explizit gefordertem Design kollidieren (`maybe_start_reboot()` ruft `stage3_reboot_request()` *unbedingt*, also ausserhalb des Guards, auf). Aufgeloest zugunsten der must_haves-Wahrheit in `01-01-PLAN.md`, die praezise die Definition (nicht den Aufruf) als geschuetzt verlangt; der Regressionstest prueft entsprechend die *Definition* (`UpsHidComponent::stage3_reboot_request`) auf Schutz und den `#else`-Rumpf in `ups_hid.h` auf `nullptr`-Rueckgabe, ohne den bewusst ungeschuetzten Aufruf in `maybe_start_reboot()` als Verstoss zu werten. Als „Edge-Probe: ungeloeste Klassifizierung" im Plan bereits als Planer-Annahme-Territorium ausgewiesen.

## User Setup Required
None - keine externe Diensteinrichtung erforderlich.

## Next Phase Readiness
- Stufe 4 ist produktiv scharf schaltbar; Plan 01-02 (Diagnose-Entities) kann auf `RecoveryState::total_attempts` und `abandon_recovery_stage()` aufbauen, ohne dass sich an der Erholungsleiter selbst noch etwas aendert
- `tests/recovery_entkopplung_test.sh` ist ein wiederverwendbares Vorbild fuer statische Compile-Guard-Pruefungen in kuenftigen Plaenen dieser Phase
- Kein Blocker fuer Plan 01-02/01-03; das Firmware-Image dieser Phase wurde noch nicht geflasht (Geraeteanfassen ist Phase 2)

---
*Phase: 01-erholungsleiter-entkoppeln-und-beobachtbar-machen*
*Completed: 2026-08-23*

## Self-Check: PASSED

Alle 5 modifizierten/erstellten Dateien und alle 4 Task-Commits (edb5a03, 6dd754e, 847792f, eaeb513) wurden verifiziert vorhanden.
