---
phase: 01-erholungsleiter-entkoppeln-und-beobachtbar-machen
verified: 2026-08-25T12:00:00Z
status: human_needed
score: 33/33 code-verifiable must-haves verified
behavior_unverified: 0
overrides_applied: 0
re_verification: null
behavior_unverified_items: []
human_verification:
  - test: "Stufe 2 (Gerät schließen/neu öffnen) am echten Gerät zwei Anläufe erschöpfen lassen (rund 3-4 Minuten ohne Lesezyklus) und beobachten, ob Stufe 4 (safe_reboot()) im selben Poll anläuft, ohne auf den 30-Minuten-Auslöser zu warten."
    expected: "Neustart erfolgt rund 3-4 Minuten nach dem letzten erfolgreichen Lesezyklus, nicht erst nach 30 Minuten."
    why_human: "Zeitliches Zusammenspiel von usb_client_task und Loop-Task ist nur am echten Gerät im echten Ausfall zu belegen (RECOV-02, explizit backstop-truth in 01-01-PLAN.md)."
  - test: "USV mit frischen Daten in Low-Battery versetzen (z.B. simulierter Netzausfall lange genug); prüfen, dass kein automatischer Neustart ausgelöst wird, solange LB ansteht; danach prüfen, dass reiner Batteriebetrieb ohne LB den Neustart NICHT sperrt."
    expected: "Automatischer Neustart bleibt aus, solange LB mit frischen Daten gemeldet wird. Reiner Batteriebetrieb ohne LB blockiert Stufe 4 nicht (D-07, bewusste Abweichung von REQUIREMENTS.md-Wortlaut)."
    why_human: "Backstop-truth in 01-01-PLAN.md; erfordert echten Batteriezustand am Gerät."
  - test: "Nach einem ausgelösten automatischen Neustart die Entity 'Letzte Erholung' auslesen."
    expected: "Stufe, Auslöser und Zustand des letzten Erholungsversuchs stehen nach dem Neustart wieder zur Verfügung (RECOV-04)."
    why_human: "NVS-Persistenz über einen echten Neustart ist nur am Gerät zu prüfen."
  - test: "Mehrere Ausfälle in Folge provozieren (oder über einen längeren Zeitraum beobachten) und die Neustart-Zähler im NVS/HA verfolgen."
    expected: "Automatische Neustarts bleiben auf 2 je Ausfall und 3 je 24 Stunden begrenzt, auch mit dem schnelleren Auslöser (RECOV-05)."
    why_human: "RebootBudget-Ratenbegrenzung ist nur über echte, wiederholte Ausfälle am Gerät zu belegen."
  - test: "Am Gerät gezielt eine Stufe scheitern lassen (z.B. USB trennen) und beobachten, welcher der drei neuen Zähler (Erholungsfehler Stufe 1/2/4) steigt."
    expected: "Genau der Zähler der betroffenen Stufe steigt; die anderen bleiben unverändert. Ein erfolgreicher Lesezyklus danach setzt keinen der drei Zähler zurück (DIAG-01)."
    why_human: "Backstop-truth in 01-02-PLAN.md; Verhalten ist nur am echten USB-Gerät beobachtbar."
  - test: "Nach einem beobachteten Abbruch einer Erholungsstufe die Entity 'Letzter Erholungsgrund' mit dem tatsächlichen Log-Grund vergleichen."
    expected: "Der veröffentlichte Fehlergrund entspricht dem Grund des letzten tatsächlich abgebrochenen Erholungsanlaufs (DIAG-02)."
    why_human: "Backstop-truth in 01-02-PLAN.md; Zuordnung ist nur am Gerät im echten Fehlerfall zu prüfen."
  - test: "Einen bewussten Neustart (safe_reboot() über Stufe 4 oder manuell) auslösen und danach einen Watchdog-/Panik-Neustart provozieren (z.B. über einen bekannten Fehlerpfad); die Entity 'Reset Reason' beider Fälle vergleichen."
    expected: "Die Reset-Grund-Entity meldet nach einem bewussten safe_reboot() einen anderen Wert als nach einem Watchdog- oder Panik-Neustart (DIAG-04)."
    why_human: "esp_reset_reason()-Verhalten ist nur am echten Chip zu beobachten; docs/hid-robustheit.md § 11 Punkt 1 hält zudem fest, dass die Feinunterscheidung Task-Watchdog/Panik nur *abgeleitet*, nicht belegt ist."
  - test: "Heap Free/Max Block/Min Free/Fragmentation/Loop Time über mehrere Tage in HA beobachten."
    expected: "Ein Verlauf ist erkennbar, an dem eine schleichende Verschlechterung vor einem Ausfall sichtbar würde (DIAG-05)."
    why_human: "Erfordert Verlaufsdaten über Tage am produktiven Gerät; keine Momentaufnahme kann das belegen."
  - test: "In Home Assistant prüfen, ob die numerischen Diagnose-Entities (recovery_errors_stage1/2/4, usb_recovery_cycles, usb_recovery_reboots, die fünf debug:-Heap-/Loop-Kennzahlen) tatsächlich in die Langzeitstatistik (Recorder/Statistics) aufgenommen werden und den Standard-Purge überdauern."
    expected: "Alle genannten Entities erscheinen im HA-Statistics-Panel und werden nicht durch den Recorder-Purge gelöscht (DIAG-06). Hinweis: SOAK-01 (Phase 2) muss zusätzlich die Recorder-Aufbewahrung auf ≥14 Tage prüfen."
    why_human: "HA-seitige Übernahme in die Langzeitstatistik ist von der Firmware-Seite aus nicht prüfbar; nur `state_class` in der YAML ist code-seitig belegbar (bereits durch tests/diagnose_entities_test.sh getan)."
  - test: "SNTP absichtlich nicht synchronisieren lassen (z.B. kurz nach dem Boot) und die Entity 'Letzter erfolgreicher Lesezyklus' beobachten; danach erneut prüfen, bevor überhaupt ein erster Lesezyklus stattgefunden hat."
    expected: "Die Entity bleibt leer (kein erfundener Zeitpunkt), solange SNTP nicht synchron ist oder noch nie erfolgreich gelesen wurde."
    why_human: "Backstop-truth in 01-03-PLAN.md; Zeitquellen-Zustand ist nur am Gerät zu beobachten."
  - test: "Nach einem echten OTA-Flash das Boot-Log auf die Zeile 'Component SHA: ...' prüfen und mit der SHA vergleichen, die build.sh beim Bauen ermittelt hat."
    expected: "Das Gerät meldet im Boot-Log dieselbe Komponenten-SHA, die der Build gesetzt hat; upload.sh bestätigt dies mit Exitcode 0 (PROV-01, PROV-02). Ein stiller Rollback würde über zwei unabhängige Merkmale (Bauzeit + SHA) auffallen."
    why_human: "Backstop-truth in 01-04-PLAN.md; ein echter ./upload.sh-Lauf gegen das Gerät ist ausdrücklich Phase 2 vorbehalten (Plan-<human-check>) und wurde in dieser Phase bewusst nicht durchgeführt."
  - test: "In Home Assistant die Entity 'Komponenten-SHA' aufrufen und mit dem tatsächlich geflashten Codestand vergleichen."
    expected: "Die laufende Komponenten-SHA ist als HA-Entity sichtbar und lässt den späteren 14-Tage-Nachweis eindeutig einem Codestand zuordnen (PROV-03)."
    why_human: "Backstop-truth in 01-04-PLAN.md; Sichtbarkeit in HA ist nur am laufenden Gerät zu prüfen — kein Gerät wurde in dieser Phase angefasst."
---

# Phase 1: Erholungsleiter entkoppeln und beobachtbar machen — Verification Report

**Phase Goal:** Der Firmware-Stand kann sich selbst aus einem Aussetzer holen, und jeder Aussetzer
hinterlässt eine Spur, die Tage später noch lesbar ist — beides als Vorbedingung dafür, dass die
Beobachtungsfrist überhaupt etwas belegen kann.
**Verified:** 2026-08-25
**Status:** human_needed
**Re-verification:** No — initial verification

## Goal Achievement

This phase is explicitly a code-only phase (no device touched, per PROJECT.md/CONTEXT.md — "erst
ausrollen und beobachten, dann härten"). Every plan tags a defined set of "backstop" truths whose
correctness can only be observed on the real device in a real outage. Per the verification brief,
these are neither marked satisfied from code alone nor failed — they are routed to human
verification below. All other (code-level) must-haves were independently re-derived from the
actual codebase, not from SUMMARY.md claims.

### Observable Truths (Roadmap Success Criteria)

| # | Truth (from ROADMAP.md Success Criteria) | Status | Evidence |
|---|---|---|---|
| 1 | Firmware hat Stufe 4 (`safe_reboot()`) scharf, Stufe 3 bleibt aus derselben Bedingung entkoppelt und ist nicht versehentlich scharf schaltbar (RECOV-01, RECOV-03) | ✓ VERIFIED | `ups_hid.h:82-83` `#ifndef/#define UPS_HID_ENABLE_PORT_POWER_CYCLE 0`; `__init__.py` contains 0 occurrences of the guard name (no config path can set it); `stage4_auto_reboot_` gates `maybe_start_reboot()` (`ups_hid.cpp:1001`) independently; `usb_recovery_` no longer occurs in non-comment code in `ups_hid.h`/`ups_hid.cpp`/`__init__.py`; both guard states (0 and 1) independently recompiled clean by this verifier |
| 2 | Erschöpft sich Stufe 2, führt ein eigener Auslöser nach Stufe 4, ohne Umweg über Stufe 3 und ohne den 30-Minuten-Auslöser abzuwarten (RECOV-02) | ✓ VERIFIED (code) / see human_verification | `ups_hid.cpp:1019-1021` `by_stage2_exhausted` reads `recovery_[REOPEN_DEVICE].attempts >= RECOVERY_POLICY[REOPEN_DEVICE].max_attempts`, independent of any Stage-3 state; `by_age` (30-min) is a separate, unrelated condition (line 1029-1030). Plan explicitly tags the *timing behavior* itself as `verification: backstop` — routed to human_verification |
| 3 | Stufe/Ergebnis des letzten Erholungsversuchs übersteht den Neustart, Neustart ist ratenbegrenzt und unterbleibt bei LB (RECOV-04, RECOV-05) | ✓ VERIFIED (code) / see human_verification | `maybe_start_reboot()` (`ups_hid.cpp:997-1196`) contains unmodified LB-lock (`ups_data_fresh() && is_low_battery()`, line 1082), unmodified `reboot_budget_allows()` gate (line 1094), `build_recovery_evidence()`→NVS before `App.safe_reboot()` (lines 1133, 1141-1156). D-07 deviation (LB-only, not battery-only lock) explicitly documented in code comment (lines 1078-1081) and in `01-CONTEXT.md`. Runtime persistence/rate-limiting behavior routed to human_verification |
| 4 | Je Erholungsstufe, letzter Fehlergrund, Zeitpunkt letzter Read, Reset-Grund, Heap/Loop-Zeit als korrekt klassifizierte Diagnose-Entity; Grenzen dokumentiert (DIAG-01..07) | ✓ VERIFIED (code) / see human_verification | `constants_ups.h:393-399` three new sensor_type constants (stage1/2/4, no stage3); `get_recovery_total_attempts()` reads `total_attempts` not `attempts` (`ups_hid.h:240-242`); `RecoveryFailureReason` enum + `recovery_failure_reason_token()` (`constants_ups.h:177-192`); `abandon_recovery_stage()` threads enum through all 7 call sites; `eaton-ellipse-eco.yaml` `debug:` block (line 154) with 6 classified entities (lines 325-346, 454-457), template timestamp sensor (lines 237-250, no state_class, empty-on-invalid); `docs/hid-robustheit.md` § 11 (line 783) documents 8 limits with belegstatus. `tests/diagnose_entities_test.sh` (8/8 ok) and `tests/recovery_entkopplung_test.sh` (9/9 ok) both pass. HA-side statistics ingestion and multi-day trend visibility routed to human_verification |
| 5 | Build, Upload-Nachweis, HA-Entity tragen dieselbe Komponenten-SHA; `upload.sh` meldet Abweichung als Fehler (PROV-01, PROV-02, PROV-03) | ✓ VERIFIED (code) / see human_verification | `tools/component-sha.sh` produces 12-hex/`-dirty`/`unknown` correctly (independently tested); `build.sh` places `sub_args` structurally before `"$cmd"` (verified: `./build.sh config eaton-ellipse-eco.yaml` output contains the real SHA `f54bb6535670`, not `unknown`); `upload.sh` refuses flash (exit 6) before the OTA-upload call (line 114 < line 119) on dirty/unknown/failed-lookup; post-flash SHA comparison (exit 5) implemented at line 172-180; exit codes 0-4 semantics unchanged (verified via grep counts); `tests/provenienz_test.sh` (10/10 ok, including the CR-01 regression check). Real device flash/boot-banner confirmation routed to human_verification |

**Score:** 33/33 code-verifiable must-haves (plan-level `must_haves.truths` excluding `verification:
backstop` entries) verified across all 4 plans. 12 backstop truths (device-only) routed to human
verification below; 0 truths FAILED.

### Required Artifacts

| Artifact | Expected | Status | Details |
|---|---|---|---|
| `esphome-components/components/ups_hid/ups_hid.h` | Compile guard, `stage4_auto_reboot_`/setter, `stage3_reboot_request()` decl + `#else` stub | ✓ VERIFIED | Present, substantive, wired (see evidence above) |
| `esphome-components/components/ups_hid/ups_hid.cpp` | Guard applied symmetrically, `maybe_start_reboot()` rewritten, `dump_config()` updated | ✓ VERIFIED | Present, substantive, wired |
| `esphome-components/components/ups_hid/__init__.py` | `CONF_STAGE4_AUTO_REBOOT`, no guard exposure | ✓ VERIFIED | Present, substantive, wired |
| `eaton-ellipse-eco.yaml` | `stage4_auto_reboot: true`, `debug:` block, timestamp sensor, `component_sha`, 4+6+2 new entities | ✓ VERIFIED | Present, substantive, wired; `./build.sh compile` succeeds |
| `esphome-components/components/ups_hid/constants_ups.h` | `RECOVERY_ERRORS_STAGE{1,2,4}`, `RecoveryFailureReason`, token fn, `LAST_RECOVERY_REASON` | ✓ VERIFIED | Present, substantive, wired |
| `esphome-components/components/ups_hid/sensor.py` | 3 new `SENSOR_TYPES` entries w/ `STATE_CLASS_TOTAL_INCREASING` | ✓ VERIFIED | Present, substantive, wired |
| `esphome-components/components/ups_hid/text_sensor.py` | `last_recovery_reason` entry | ✓ VERIFIED | Present, substantive, wired |
| `tests/recovery_entkopplung_test.sh` | 9-check regression test, executable, red/green proof | ✓ VERIFIED | Present, substantive, wired — 9/9 ok, exit 0 |
| `tests/diagnose_entities_test.sh` | 8-check classification test, executable, red/green proof | ✓ VERIFIED | Present, substantive, wired — 8/8 ok, exit 0 |
| `docs/hid-robustheit.md` | `## 11. Grenzen der Aussagekraft`, 8 documented limits | ✓ VERIFIED | Present, substantive; read in full, judged honest (see below) |
| `tools/component-sha.sh` | 12-hex/-dirty/unknown, exit 2/3 on error paths | ✓ VERIFIED | Present, substantive, wired; independently invoked, output confirmed |
| `build.sh` | `sub_args` before `$cmd`, graceful degradation on tool failure (WR-02 fix) | ✓ VERIFIED | Present, substantive, wired |
| `upload.sh` | Pre-flash refusal (exit 6), post-flash SHA compare (exit 5), CR-01 fix | ✓ VERIFIED | Present, substantive, wired |
| `tests/provenienz_test.sh` | 9(+1 CR-01 regression)-check test, red/green proof | ✓ VERIFIED | Present, substantive, wired — 10/10 ok, exit 0 |

### Key Link Verification

| From | To | Via | Status | Details |
|---|---|---|---|---|
| `eaton-ellipse-eco.yaml stage4_auto_reboot` | `maybe_start_reboot()` | `CONF_STAGE4_AUTO_REBOOT` → `set_stage4_auto_reboot()` → `stage4_auto_reboot_` → gate at line 1001 | ✓ WIRED | Traced end-to-end in code |
| `recovery_[REOPEN_DEVICE].attempts` | `maybe_start_reboot()` | `by_stage2_exhausted` local at line 1020 | ✓ WIRED | Traced in code |
| `UPS_HID_ENABLE_PORT_POWER_CYCLE` | `maybe_start_port_power_cycle()`/`poll_port_power_cycle()`/`stage3_reboot_request()` | `#if` guards | ✓ WIRED | Definitions fully within guard (lines 648-839, 958-995); confirmed via independent guard=1 recompile |
| `recovery_[stage].total_attempts` | YAML entity | `get_recovery_total_attempts()` → `publish_diagnostics()` → `sensor_type::RECOVERY_ERRORS_STAGE{1,2,4}` → YAML | ✓ WIRED | Traced in code; `./build.sh compile` (real codegen path, not just schema) succeeded |
| `abandon_recovery_stage(stage, grund, grund_enum)` | YAML entity | `last_failure_reason_` → `recovery_failure_reason_token()` → `publish_diagnostics()` → `text_sensor_type::LAST_RECOVERY_REASON` → YAML | ✓ WIRED | Traced in code; 7 call sites confirmed, all pass an enum value |
| `debug:` | HA diagnostic area | `platform: debug` sub-keys → `entity_category: diagnostic` | ✓ WIRED | All 6 sub-entities carry `entity_category: diagnostic` explicitly |
| `id(sntp_time).now()` + `millis_since_last_read()` | template sensor | `device_class: timestamp` | ✓ WIRED | Lambda reads both, returns `{}` on invalid SNTP or never-read |
| `git -C esphome-components rev-parse` | `eaton-ellipse-eco.yaml` substitution | `tools/component-sha.sh` → `build.sh -s component_sha` (before subcommand) | ✓ WIRED | `./build.sh config` output confirmed to contain the real SHA, not the `unknown` default |
| `component_sha` substitution | `upload.sh` boot-banner check | `on_boot`/`logger.log` "Component SHA:" → `grep -a -m1` in `upload.sh` | ✓ WIRED | Traced in code; `tests/provenienz_test.sh` confirms both the log line and the grep pattern exist |

### Requirements Coverage

All 15 requirement IDs assigned to Phase 1 in `.planning/REQUIREMENTS.md` are declared in exactly
one plan's `requirements:` frontmatter field each — no orphans, no double-claims.

| Requirement | Source Plan | Description | Status | Evidence |
|---|---|---|---|---|
| RECOV-01 | 01-01 | Stufe 4 erreichbar ohne Stufe-3-Schalter | ✓ SATISFIED | Code-level: verified. Backstop portion: none (this is a wiring fact, fully code-verifiable) |
| RECOV-02 | 01-01 | Stufe 4 über eigenen Auslöser | ✓ SATISFIED (code); timing behavior → human | `by_stage2_exhausted` traced; timing itself is plan's own backstop-truth |
| RECOV-03 | 01-01 | Stufe 3 nicht versehentlich scharf schaltbar | ✓ SATISFIED | Compile-time guard, no config path; verified via grep + independent guard=1/0 recompile |
| RECOV-04 | 01-01 | Stufe/Ergebnis übersteht Neustart | ✓ SATISFIED (code); persistence-on-real-reboot → human | NVS write path traced; backstop-truth in plan |
| RECOV-05 | 01-01 | Ratenbegrenzt, unterbleibt bei LB | ✓ SATISFIED (code, with documented D-07 deviation); rate-limiting-on-device → human | LB-lock and budget-lock unchanged in code; REQUIREMENTS.md wording still says "oder Batterie", not corrected — see Gaps/Notes below |
| DIAG-01 | 01-02 | Fehlerzähler je Stufe | ✓ SATISFIED (code); per-stage isolation-on-device → human | Getter reads `total_attempts`; 3 entities wired |
| DIAG-02 | 01-02 | Letzter Fehlergrund als Enum | ✓ SATISFIED (code); grund-matches-actual-abort → human | Enum + token fn + 7 call sites verified |
| DIAG-03 | 01-03 | Zeitpunkt letzter Read als `device_class: timestamp` | ✓ SATISFIED | Template sensor verified; `seconds_since_last_read` unchanged |
| DIAG-04 | 01-03 | Reset-Grund unterscheidet Watchdog/Panik von `safe_reboot()` | ✓ SATISFIED (code); actual-distinction-on-device → human | `debug: reset_reason` entity wired; distinction itself is backstop-truth, and doc § 11 pt. 1 flags the finer distinction as *abgeleitet* |
| DIAG-05 | 01-03 | Heap/Loop-Zeit als Diagnose-Entity | ✓ SATISFIED (code); multi-day-trend-visibility → human | 5 `debug:` numeric entities wired with `state_class: measurement` |
| DIAG-06 | 01-03 | Korrekte Klassifizierung für Langzeitstatistik | ✓ SATISFIED (code); HA-side ingestion → human | `tests/diagnose_entities_test.sh` 8/8; HA statistics ingestion is plan's own backstop-truth |
| DIAG-07 | 01-03 | Grenzen der Aussagekraft dokumentiert | ✓ SATISFIED | § 11 read in full; 8 limits, each with belegstatus, judged honest (no overclaiming found) |
| PROV-01 | 01-04 | Build bindet Commit-SHA ein | ✓ SATISFIED | `./build.sh config` output confirmed to carry the real SHA |
| PROV-02 | 01-04 | `upload.sh` prüft SHA nach Flash | ✓ SATISFIED (code); real-flash-comparison → human | Exit-5 path traced; no real device flash performed (by design, Phase 2) |
| PROV-03 | 01-04 | SHA als HA-Entity sichtbar | ✓ SATISFIED (code); visibility-in-HA → human | `text_sensor` "Komponenten-SHA" wired; no device to confirm actual HA visibility |

No orphaned requirements — the `.planning/REQUIREMENTS.md` traceability table maps exactly these
15 IDs to Phase 1, and all 15 appear in plan frontmatter `requirements:` fields.

### Test Suite Results (independently re-run by this verifier, not trusted from SUMMARY)

| Test | Result |
|---|---|
| `tests/recovery_entkopplung_test.sh` | PASS (9/9 ok), exit 0 |
| `tests/diagnose_entities_test.sh` | PASS (8/8 ok), exit 0 |
| `tests/provenienz_test.sh` | PASS (10/10 ok, incl. CR-01 regression check), exit 0 |
| `tests/build_sh_test.sh` | PASS (8/8), exit 0 |
| `tests/build_sh_no_orphan_test.sh` | PASS (2/2), exit 0 |
| `tests/static_init_no_logging_test.sh` | PASS, exit 0 |
| `./build.sh config eaton-ellipse-eco.yaml` | PASS, exit 0; output contains real SHA `f54bb6535670`, not `unknown` |
| `./build.sh config nut-ups-hid.yaml` | PASS, exit 0 (unaffected by the substitution, as designed) |
| `./build.sh compile eaton-ellipse-eco.yaml` (guard=0, real config) | PASS, exit 0 — full ESP-IDF compile, "Successfully compiled program." (independently run by this verifier, ~4 min) |
| `./build.sh compile eaton-ellipse-eco.yaml` (guard=1, temporarily set by this verifier) | PASS, exit 0 — confirms Stage-3 path still compiles when re-enabled; guard reverted to 0 afterward, `git -C esphome-components status --porcelain` confirmed clean |
| `tests/hid_coverage_test.sh` | FAIL — 12 violations (see "Known Standing Issue" below) |

### Known Standing Issue: `tests/hid_coverage_test.sh` (not a phase regression)

Independently confirmed by re-running the same tool against the pre-phase tree (parent commit
`275f6d0`, child commit `90e972b`, reconstructed in a throwaway worktree): the pre-phase state
already had **exactly 8** violations (report `0x22` unread + 7 pre-existing entities without a
fixture row). This phase's changes bring the total to **exactly 12** — the 4 new violations are
precisely the 4 new diagnostic entities (`recovery_errors_stage1/2/4`, `last_recovery_reason`)
that lack a row in `tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv`. No plan in this phase lists
that fixture file in `files_modified`, and the gap is already tracked as an open item in
`.planning/WINDOWS.md` (id 1).

**Judgment on whether this should block phase completion:** No. `HID-03` ("`./tests/hid_coverage_test.sh`
läuft grün") is explicitly a Phase 2 requirement, not a Phase 1 requirement — Phase 1's own
requirement list (RECOV/DIAG/PROV) never claims this test must be green. The 4 new violations are
a table-completeness gap in a fixture unrelated to Phase 1's recovery-ladder/observability/provenance
goal, correctly filed as an open `unrun-verify` item for the phase that does own it. Blocking
Phase 1 on this would conflate two different requirement tracks.

### Code Review Findings

`01-REVIEW.md` found 1 critical (CR-01: `upload.sh` silently treats a failed SHA lookup as a
match, defeating both provenance guards) and 2 warnings (WR-01: `component-sha.sh` doesn't guard
`git status` failure; WR-02: `build.sh` hard-aborts the whole build on any tool failure). `01-REVIEW-FIX.md`
documents all three fixed with red/green regression proof (CR-01 got a new, dedicated check in
`tests/provenienz_test.sh`, now 10/10). This verifier independently re-read the fixed code in
`upload.sh` (lines 82-116), `tools/component-sha.sh`, and `build.sh` (lines 90-104) and confirms
the fixes are present, correct, and match the review's suggested remediation. IN-01 (worktree/.git-file
edge case) was explicitly and correctly scoped out as low-priority/fail-safe.

### Anti-Patterns Found

None. Scanned all 14 files modified across the 4 plans for `TBD`/`FIXME`/`XXX`/`TODO`/`HACK`/`PLACEHOLDER`
and stub patterns (`return null`/empty bodies/hardcoded empties). No debt markers found. The one
`PLACEHOLDER` hit (`tests/diagnose_entities_test.sh:45`, `"SECRET_PLACEHOLDER"`) is a deliberate
stand-in string for the `!secret` YAML-loader stub, not a debt marker.

### Notes / Non-blocking Observations

1. **RECOV-05 wording in `.planning/REQUIREMENTS.md` not yet corrected.** `01-CONTEXT.md` D-07
   explicitly states "Diese CONTEXT.md ist maßgeblich; der Wortlaut von RECOV-05 ist beim
   Phasenübergang entsprechend zu korrigieren" — but `.planning/REQUIREMENTS.md` line 14 still
   reads "unterbleibt, solange die USV auf Batterie läuft **oder** Low-Battery meldet" (the
   stronger guarantee), while the shipped code only implements the LB-only lock (the weaker,
   deliberately-chosen guarantee). No plan in this phase lists `.planning/REQUIREMENTS.md` in its
   `files_modified`, so this correction was never this phase's job — it is explicitly deferred to
   the phase-transition step. Flagging here so it is not silently dropped: the phase-transition
   workflow (`/gsd-transition` or equivalent) should update the RECOV-05 wording before this phase
   is considered fully closed out administratively. This is a documentation-only item; it does not
   affect the actual (correctly implemented and code-commented) runtime behavior.
2. Both repos are clean after this verifier's probing (`git status --porcelain` in parent shows
   only the pre-existing, unrelated `.planning/config.json` change from before this verification
   session started; `git -C esphome-components status --porcelain` is empty).

## Human Verification Required

12 items — all are runtime/device-only behaviors explicitly tagged `verification: backstop` in the
plan frontmatter (plus the HA long-term-statistics ingestion checks), consistent with this
project's own recorded decision ("erst ausrollen und beobachten, dann härten" — Phase 1 is
deliberately a code-only phase; Phase 2 is the single device rollout). See the YAML frontmatter
`human_verification` list above for the full, itemized test/expected/why_human breakdown (12
items, one per backstop truth across all 4 plans).

## Gaps Summary

No code-level gaps found. Every plan-level `must_haves` truth, artifact, and key link that can be
verified from the codebase alone was independently re-derived and confirmed — not merely accepted
from SUMMARY.md's claims. All test suites owned by this phase pass (recovery_entkopplung_test.sh,
diagnose_entities_test.sh, provenienz_test.sh, plus the unaffected build_sh/static_init suites).
Both a real `./build.sh compile` (guard=0, the shipped state) and an independently-triggered
guard=1 recompile succeeded, proving both code paths are genuinely buildable, not just schema-valid.
The one CI-adjacent red test (`hid_coverage_test.sh`) is confirmed pre-existing plus an
already-tracked, out-of-scope gap, not a regression.

What remains is exactly what the phase's own design predicted: a set of runtime behaviors that no
static check can prove and that the project's own strategy defers to the observation period.
Nothing here blocks proceeding to Phase 2.

---

*Verified: 2026-08-25*
*Verifier: Claude (gsd-verifier)*
