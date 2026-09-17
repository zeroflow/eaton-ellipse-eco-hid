---
phase: 06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return
verified: 2026-09-17T21:30:00Z
status: human_needed
score: 5/5 roadmap success criteria verified (2 with documented open sub-items); 0 failed
covered_files: [".planning/REQUIREMENTS.md", ".planning/ROADMAP.md", ".planning/phases/06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return/06-01-PLAN.md", ".planning/phases/06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return/06-01-SUMMARY.md", ".planning/phases/06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return/06-02-PLAN.md", ".planning/phases/06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return/06-02-SUMMARY.md", ".planning/phases/06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return/06-03-PLAN.md", ".planning/phases/06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return/06-03-SUMMARY.md", ".planning/phases/06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return/06-04-PLAN.md", ".planning/phases/06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return/06-04-SUMMARY.md", ".planning/phases/06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return/06-05-PLAN.md", ".planning/phases/06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return/06-05-SUMMARY.md", ".planning/phases/06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return/06-06-PLAN.md", ".planning/phases/06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return/06-06-SUMMARY.md", ".planning/phases/06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return/06-07-PLAN.md", ".planning/phases/06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return/06-07-SUMMARY.md", ".planning/phases/06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return/06-BRIEF.md", ".planning/phases/06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return/06-CONTEXT.md", ".planning/phases/06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return/06-REVIEW.md", ".planning/phases/06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return/06-UNTERSUCHUNGSBERICHT.md", "docs/nut-variablen-abgleich.md", "docs/shutdown-return-geraetetests.md", "docs/shutdown-return.md", "eaton-ellipse-eco.yaml", "esphome-components/components/nut_server/README.md", "esphome-components/components/nut_server/nut_server.cpp", "esphome-components/components/ups_hid/__init__.py", "esphome-components/components/ups_hid/binary_sensor.py", "esphome-components/components/ups_hid/button.py", "esphome-components/components/ups_hid/constants_ups.h", "esphome-components/components/ups_hid/control_button.cpp", "esphome-components/components/ups_hid/control_button.h", "esphome-components/components/ups_hid/control_number.cpp", "esphome-components/components/ups_hid/control_number.h", "esphome-components/components/ups_hid/data_config.h", "esphome-components/components/ups_hid/number.py", "esphome-components/components/ups_hid/protocol_eaton.cpp", "esphome-components/components/ups_hid/protocol_eaton.h", "esphome-components/components/ups_hid/sensor.py", "esphome-components/components/ups_hid/shutdown_return.h", "esphome-components/components/ups_hid/text_sensor.py", "esphome-components/components/ups_hid/ups_hid.cpp", "esphome-components/components/ups_hid/ups_hid.h", "tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv", "tests/nut_fsd_test.sh", "tests/nut_status_mitschnitt_test.sh", "tests/shutdown_return_deskriptor_test.sh", "tests/shutdown_return_host_test.cpp", "tests/shutdown_return_host_test.sh", "tests/shutdown_return_test.sh", "tests/shutdown_return_vorflug.sh", "tools/nut-status-mitschnitt.py"]
covered_digest: "v1:sha256:b6bd1ded6207c7f8a15e92270cb2230c0ed466878a601c9b0650e4391d74f32f"
behavior_unverified: 0
overrides_applied: 0
behavior_unverified_items: []
coincidental_reliance_items: []
human_verification:
  - test: "Under sustained USB read latency, watch whether a periodic 10 s poll ever drops FSD in ups.status or lets shutdown_return_cancel() proceed while ups_data_ is stale, mid-countdown"
    expected: "FSD stays set continuously for the whole countdown and the cancel guard never fails open; if either happens, CR-01 (06-REVIEW.md) has manifested"
    why_human: "The gap is a race between EatonProtocol::read_data()'s loop-budget report skip and UpsHidComponent::read_ups_data()'s wholesale struct replace -- it needs a loop-budget-exhausted USB cycle during an active countdown, a timing condition no static or host test reproduces, and the one field run (T3, 13/13 polls) did not hit it"
  - test: "Trigger shutdown_return while the battery is genuinely still discharging (mains absent) at the moment DelayBeforeStartup would restore the output, and confirm the output still comes back"
    expected: "Output returns once DelayBeforeStartup elapses even though mains is still absent at that instant"
    why_human: "06-BRIEF.md's own risk point 'DelayBeforeStartup im Batteriebetrieb' -- every one of the three logged runs (T1, T3 Lauf 1, T3 Lauf 2) had mains already present at the restart instant; the project's own constraint against artificially provoked outages means this can only be confirmed by a future real outage, not a deliberate test"
  - test: "Confirm the router itself completed a clean reboot and resumed normal operation after a T3-style power cycle (not just that the UPS output voltage returned)"
    expected: "Router is reachable/healthy again after the cycle, independent of the D-20 reversal (NUT-driven upsmon halt vs. hard power loss)"
    why_human: "docs/shutdown-return-geraetetests.md's T3 observation confirms UPS output state and NUT status transitions but does not log an explicit router-health check after the cycle; router recovery itself is outside this component's observability channel (06-CONTEXT.md D-12: no router configuration/state is read)"
---

# Phase 6: UPS-gesteuerter Power-Cycle bei Low Battery (shutdown.return) Verification Report

**Phase Goal:** Bei Netzausfall mit Low Battery schaltet die USV ihren Ausgang selbst ab und bei
vorhandenem Netz wieder ein — auch wenn das Netz zwischen LB und Batterieende zurückkehrt. Das ESP
setzt den Countdown nur ab (es stirbt am USV-Ausgang mit); der Countdown läuft vollständig in der
USV. Heute fährt der Router in diesem Fall herunter und bleibt aus.

**Verified:** 2026-09-17T21:30:00Z
**Status:** human_needed
**Re-verification:** No — initial verification

## Summary

All five ROADMAP success criteria have codebase and/or device evidence supporting them, and every
static/host-level automated gate this phase added is green, including a real firmware compile
(`./build.sh compile eaton-ellipse-eco.yaml`). The core mechanism the phase exists to build — a
USV-internal countdown that survives an ESP reboot and is immune to a mains blip between LB and
battery-empty — is proven twice over: once structurally (13 exhaustive host tests of the pure
`ShutdownReturnFlanke` state machine, H1–H13, all green) and once at the real device (`T3` Lauf 2:
four consecutive `FSD OL LB CHRG` NUT-mitschnitt lines while mains was present, output still went
off and came back). Nothing in this phase's own scope is FAILED.

Three things keep this out of a clean `passed`, all correctly self-reported by the phase's own
artifacts rather than discovered by this verification:

1. A code-review Critical (CR-01, confirmed structurally by this verification, not observed in the
   field) where a loop-budget-truncated read cycle can transiently wipe the `delay_shutdown_valid`
   marker that FSD and the cancel safety guard depend on — present and wired, but its specific
   failure window is not exercised by any test.
2. `06-BRIEF.md`'s own risk point "DelayBeforeStartup im Batteriebetrieb" is honestly left open —
   in all three logged restart events, mains was already present at the restart instant.
3. The T3 success-criterion clause about the router's NUT-client status is explicitly *not* met
   (a deliberate, documented user decision reversing D-20), and no artifact confirms the router
   itself came back up healthy after the cycle — only that the UPS output voltage did.

None of these are code that is missing, stubbed, or unwired; they are honestly-flagged residual
risk and one user-driven deviation. That is exactly the shape `human_needed` (not `gaps_found`) is
for.

## Goal Achievement

### Observable Truths (ROADMAP Success Criteria)

| # | Truth (ROADMAP SC) | Status | Evidence |
|---|---|---|---|
| 1 | Kurzer Untersuchungsbericht benennt Ist-Verhalten, Lücken, gewählten Weg; Report-IDs/Einheiten/Skalierung aus dem Deskriptor belegt, nicht hartcodiert | ✓ VERIFIED | `06-UNTERSUCHUNGSBERICHT.md` has all required sections (Ist-Verhalten, Deskriptor-Beleg, NUT-Referenz, Lücken, Gewählter Implementierungsweg, Entscheidung E-01, Risiken); `tests/shutdown_return_deskriptor_test.sh` reads `tests/fixtures/eaton-ellipse-eco.rdesc.hex` and cross-checks report IDs/bit offsets/units against `protocol_eaton.h`/`.cpp` constants — ran clean, 20/20 checks pass (exit 0) |
| 2 | `shutdown_return` schreibt DelayBeforeStartup vor DelayBeforeShutdown; Cancel-Button schreibt -1 auf beide (T1, T2) | ✓ VERIFIED | Code: `ups_hid.cpp:3109` (`set_start_delay(werte.wert_0x0a)`) called before `ups_hid.cpp:3115` (`set_shutdown_delay(werte.wert_0x09)`) — read directly, not just grepped. Device: T1 (65.0 s to off, 30.0 s off→on = exact Start Delay, 95.0 s total, "Verdikt: bestanden"); T2 (cancel at 10:01:19.954, readback 0x09=-1/0x0A=-1 260 ms later, output stayed on, "Verdikt: bestanden") |
| 3 | Automatischer Trigger feuert genau einmal an der steigenden Flanke (on_battery AND low_battery) — nicht bei LB allein, nicht erneut solange die Bedingung anhält; ESP-Reboot im Countdown bricht weder ab noch triggert neu (T3, T4, T5) | ✓ VERIFIED | `tests/shutdown_return_host_test.sh` H1–H13 exhaustively cover exactly these rules against the pure `ShutdownReturnFlanke` state machine (edge-only trigger, LB-alone never fires — H3/T5, no re-trigger while armed — H2, reboot mid-countdown neither cancels nor re-fires because the state lives only in `0x09`'s readback, D-05 — H6). Device: T3 Lauf 2 (auto-trigger logged once, FSD held over 4 consecutive polls despite mains return, output cycled once); T4 (ESP restart mid-countdown at 57 s, no jump to 60, no re-trigger, cancel only after an explicit post-boot user action); T5 (5 min 01 s, zero state changes, zero FSD/LB lines post-recovery). See CR-01 caveat below (human-verification item 1) — the trigger logic itself is proven correct; the risk is in a downstream readback-validity race that could make FSD/cancel briefly disagree with a live countdown, not in the edge-detection rules verified here |
| 4 | Trigger-Zeitpunkt, gesendete Werte, Readback der Delay-Reports und RunTimeToEmpty werden geloggt; Default Shutdown Delay 60 s; Shutdown Delay ≥ RunTimeToEmpty erzeugt eine Warnung | ✓ VERIFIED | `shutdown_return_vorgaben::SHUTDOWN_DELAY_SEC = 60` (`shutdown_return.h:55`); `shutdown_return_r8_warnung()` host-tested (H13, 4/4 cases incl. NaN); `ups_hid.cpp:3082-3097` logs trigger marker/values/RunTimeToEmpty before the first write; device logs show it live (e.g. `RunTimeToEmpty=2700 s`, `RunTimeToEmpty=2550 s`, readback lines after every trigger/cancel in T1/T2/T3/T4) |
| 5 | Low Threshold steht nach den Tests wieder auf dem Produktivwert (T6) | ✓ VERIFIED | `docs/shutdown-return-geraetetests.md` § T6: live NUT readback 2026-09-17 21:00:11 CEST shows `battery.charge.low 20`, matching the recorded production value from § Ausgangslage (`Produktivwert Low Threshold: 20 %`), no FSD, no running countdown. "Verdikt: bestanden" |

**Score:** 5/5 roadmap success criteria verified. Criteria 3 and (transitively) the phase goal carry
one code-confirmed residual risk (CR-01) and one honestly-open device sub-case (battery-mode
restart) that route to human verification rather than affecting the score.

### Phase Goal (narrative, beyond the five numbered criteria)

- "Auch wenn das Netz zwischen LB und Batterieende zurückkehrt" — the phase's headline property —
  is directly and specifically proven by T3 Lauf 2's four consecutive `FSD OL LB CHRG` lines: mains
  returned at `20:48:53`, the countdown kept running, the output still went off at `20:49:28.712`
  and came back on its own at `20:51:57.265`.
- "Das ESP setzt den Countdown nur ab; der Countdown läuft vollständig in der USV" — confirmed by
  T4 (ESP physically restarts mid-countdown, countdown continues on the device, RAM-only trigger
  state is gone but the readback of `0x09` is unaffected — no NVS marker exists, D-05) and by T3
  (ESP itself goes dark with the output, per the dauermitschnitt gap, while the UPS-side countdown
  and eventual power-cycle proceed regardless).
- "Heute fährt der Router in diesem Fall herunter und bleibt aus" (the problem being fixed) — the
  output-side half is proven (output demonstrably comes back automatically in T1/T3, no manual
  intervention needed). The router's own successful reboot back into a healthy state is not
  separately confirmed by any artifact in this phase (see human-verification item 3) — only the
  UPS output voltage recovering is logged, and the router path is further complicated by the
  D-20 reversal below.

## Required Artifacts

| Artifact | Expected | Status | Details |
|---|---|---|---|
| `.planning/phases/.../06-UNTERSUCHUNGSBERICHT.md` | Investigation report, E-01 decision | ✓ VERIFIED | All required sections present; `E-01-Variante: pause` recorded |
| `tests/shutdown_return_deskriptor_test.sh` | Device-free descriptor proof | ✓ VERIFIED | Ran clean against the checked-in `.rdesc.hex` fixture, 20/20 checks |
| `esphome-components/components/ups_hid/shutdown_return.h` | Pure calc + edge-detection state machine | ✓ VERIFIED | 272 lines, no ESPHome dependency, no logging (required for `static_init_no_logging_test.sh`), read in full |
| `esphome-components/components/ups_hid/ups_hid.cpp` shutdown_return()/cancel()/trigger evaluation | Manual + automatic write paths, readback, guards | ✓ VERIFIED | Read directly; order, guards, logging, R8 warning, rollback-on-failure all present (WR-01 notes a cosmetic mislabel in the rollback-failure branch, not a missing guard) |
| `esphome-components/components/nut_server/nut_server.cpp` FSD/ups.timer/ups.delay | R5/D-10 via NUT, no client write path | ✓ VERIFIED | `tests/nut_fsd_test.sh` passes 6/6 checks incl. "no set_shutdown_delay/set_start_delay call outside comments" |
| `tests/shutdown_return_host_test.cpp`/`.sh` | H1–H13 pure-logic coverage | ✓ VERIFIED | Executed directly by this verification, 37/37 assertions pass |
| `docs/shutdown-return.md` | Operating documentation | ✓ VERIFIED | 200 lines, all required sections present (Zweck, Ablauf, Bedienung, Konfiguration, Regeln der Automatik, Router über NUT, Zusammenspiel Stufe 4, Outlet-Gruppen nur dokumentiert, Grenzen der Beobachtbarkeit) |
| `docs/shutdown-return-geraetetests.md` | T1–T6 device test protocol with verdicts | ✓ VERIFIED | All six tests carry "Verdikt: bestanden" (T3/T4 with explicitly documented caveats), abschlusszeile present |
| `tests/shutdown_return_vorflug.sh` | Bundled device-free gate + compile | ✓ VERIFIED | Executed directly, 10/10 steps pass including `./build.sh compile eaton-ellipse-eco.yaml`, ends "VORFLUG OK" |

## Key Link Verification

| From | To | Via | Status | Details |
|---|---|---|---|---|
| `control_button.cpp` (HA button `power_action: shutdown_return`) | `UpsHidComponent::shutdown_return()` | direct call with `ShutdownReturnAusloeser::MANUELL` | ✓ WIRED | Confirmed by `tests/shutdown_return_test.sh` check + direct code read |
| `UpsHidComponent::update()` | `evaluate_shutdown_return_trigger_()` | called after `read_ups_data()` each cycle, `defer()` for the actual write | ✓ WIRED | Confirmed by static test and code read (`ups_hid.cpp:3327` area) |
| `evaluate_shutdown_return_trigger_()` | `ShutdownReturnFlanke::bewerte()` | passes `ShutdownReturnBeobachtung` built from `ups_data_fresh()`/`is_on_battery()`/`is_low_battery()`/`delay_shutdown_valid` | ✓ WIRED | Device-confirmed: T3 Lauf 2 shows the trigger firing exactly at the LB edge (`20:48:23.633`), 2 s after `ups.status="OB LB"` |
| `shutdown_return_countdown_running()` | `nut_server.cpp` `ups.status` FSD | `nut_server.cpp:1090-1096` reads `delay_shutdown_valid && delay_shutdown != -1` | ✓ WIRED, ⚠️ intermittent-validity risk | Wired and device-confirmed working during T3 (4/4 consecutive FSD lines); CR-01 (06-REVIEW.md) shows the validity flag can be transiently cleared by an unrelated loop-budget-truncated poll — not disproven, not observed in the one field run |

## Behavioral Spot-Checks (executed directly by this verification, not taken from SUMMARY claims)

| Behavior | Command | Result | Status |
|---|---|---|---|
| Pure edge-detection state machine (H1–H13) | `bash tests/shutdown_return_host_test.sh` | "Alle Pruefungen bestanden" (37 `ok` lines) | ✓ PASS |
| HID descriptor facts not hardcoded | `bash tests/shutdown_return_deskriptor_test.sh` | 20/20 `ok`, exit 0 | ✓ PASS |
| Static regression gate (R1/R4/R6/R7/R8/D-01..D-15 code shape) | `bash tests/shutdown_return_test.sh` | 27/27 `ok`, exit 0 | ✓ PASS |
| NUT FSD/timer/delay derivation, no client write path | `bash tests/nut_fsd_test.sh` | 6/6 `ok`, exit 0 | ✓ PASS |
| NUT status mitschnitt tool (device-free stub) | `bash tests/nut_status_mitschnitt_test.sh` | 6/6 `ok`, exit 0 | ✓ PASS |
| Full phase gate bundle + firmware compile | `bash tests/shutdown_return_vorflug.sh` | 10/10 `ok` incl. compile, both repos clean, "VORFLUG OK" | ✓ PASS |
| Two pre-existing (pre-phase-06) test failures traced to before phase start | `bash tests/diagnose_entities_test.sh`; `bash tests/recovery_entkopplung_test.sh`; `git show -s --format=%ci <blamed commits>` | Both fail identically to orchestrator's report; blamed commits dated 2026-08-29, phase 6 started 2026-09-16 | ✓ PASS (confirmed stale, not phase-06 regressions) |
| `set_start_delay()` precedes `set_shutdown_delay()` in the real write path (R1) | direct read of `ups_hid.cpp:3109-3116` | `set_start_delay(werte.wert_0x0a)` on the `if`, `set_shutdown_delay(werte.wert_0x09)` on the `else if` | ✓ PASS |
| Both repos clean after all commits | `git -C esphome-components status --porcelain`; `git status --porcelain` (parent) | Child repo clean; parent repo shows only unrelated untracked GSD state files (`.gsd/`, `.planning/milestone.lock`, `.planning/state.json`, phase `.gitkeep`), no phase-06 source left uncommitted | ✓ PASS |

## Requirements Coverage

**Traceability finding (WARNING, not a blocker):** `.planning/REQUIREMENTS.md` contains no `R1`–`R8`
or `T1`–`T6` entries for this phase. `.planning/ROADMAP.md` § Phase 6 explicitly records this as
`Requirements: TBD — Entwurf R1–R8 und T1–T6 im Phasenauftrag` and points at `06-BRIEF.md` as the
authoritative source — this is a deliberate, self-documented scoping choice by the phase's own
planning artifacts, not a silent gap discovered here. Checked against that source:

| Requirement (06-BRIEF.md) | Description | Claimed complete in | Status | Evidence |
|---|---|---|---|---|
| R1 | shutdown_return schreibt DelayBeforeStartup vor DelayBeforeShutdown | 06-01, 06-02 | ✓ SATISFIED | Code read + `shutdown_return_test.sh` |
| R2 | Automatischer Trigger nur an steigender Flanke, nicht bei LB allein | 06-03 | ✓ SATISFIED | Host tests H2/H3 |
| R3 | Genau ein Trigger pro Ereignis | 06-03 | ✓ SATISFIED | Host test H2 |
| R4 | Kein Boot-Cancel/-Trigger ohne explizite Konfiguration (D-07 Abweichung) | 06-03, 06-05 | ✓ SATISFIED | Host tests H5/H10/H12; device T4/06-05 flash-restart evidence |
| R5 | Router-Einbindung optional, über NUT/FSD | 06-03, 06-04 | ✓ SATISFIED | `nut_fsd_test.sh`; device T3 FSD lines |
| R6 | Cancel-Button schreibt -1 auf beide Delays | 06-01, 06-02 | ✓ SATISFIED | Code read + device T2 |
| R7 | Logging: Zeitpunkt, Werte, Readback, RunTimeToEmpty | 06-02, 06-03, 06-04 | ✓ SATISFIED | Code read + device logs |
| R8 | Default Shutdown Delay 60 s, Warnung bei Delay ≥ RunTimeToEmpty | 06-01, 06-02, 06-03, 06-04 | ✓ SATISFIED | `shutdown_return.h` constant + host test H13 |
| T1 | Manueller Test, Netz an | 06-06 | ✓ SATISFIED | Device test, "Verdikt: bestanden" |
| T2 | Cancel-Test | 06-06 | ✓ SATISFIED | Device test, "Verdikt: bestanden" |
| T3 | Hauptfall, echte Topologie | 06-07 | ✓ SATISFIED (with documented D-20 clause exception, see below) | Device test, "Verdikt: bestanden" with caveat |
| T4 | ESP-Reboot im Countdown | 06-06 | ✓ SATISFIED | Device test, "Verdikt: bestanden" (intermediate values user-observed only) |
| T5 | Kein erneuter Trigger nach Rückkehr | 06-03 (host), 06-07 (device) | ✓ SATISFIED | Host test H7 + device test, "Verdikt: bestanden" |
| T6 | Low Threshold zurück auf Produktivwert | 06-07 | ✓ SATISFIED | Device test, "Verdikt: bestanden" |

All 14 phase-drafted requirement IDs are accounted for across the seven plans' `requirements-completed`
fields with no orphans and no double-claims left unexplained (06-05's informational note about `T6`
being blocked at that point and completed later in 06-07 is consistent with the timeline).

## Anti-Patterns Found

No `TBD`/`FIXME`/`XXX`/`TODO`/`HACK`/`PLACEHOLDER` markers found in the phase's modified files. No
stub return patterns (`return null`/`return {}`/empty handlers) found in the reviewed code paths —
`shutdown_return()`, `shutdown_return_cancel()`, `evaluate_shutdown_return_trigger_()`, and the NUT
FSD derivation are all substantive, non-trivial implementations with real branching and logging.

| File | Line | Pattern | Severity | Impact |
|---|---|---|---|---|
| `ups_hid.cpp` | 3119-3128 | WR-01 (06-REVIEW.md): rollback-failure log message is unconditionally worded as success even when the rollback itself failed | ⚠️ Warning | Misleading diagnostic text only; the readback line immediately after shows the true state |
| `ups_hid.cpp` | 3197-3216 | WR-02 (06-REVIEW.md): cancel's P-07 "don't leave output off forever" guard is skipped entirely (fails open) when data is stale | ⚠️ Warning | Narrow window; only matters if a cancel is issued while `ups_data_fresh()` is false |
| `ups_hid.cpp` | 3298-3320 | WR-03 (06-REVIEW.md): out-of-range countdown readback silently discarded, no log, stale validity flag not cleared | ⚠️ Warning | Diagnostic-trail gap, not a functional failure |
| `ups_hid.cpp`/`.h` | 3459-3520 / 630-633 | WR-04 (06-REVIEW.md): dead "fast polling" code path could mislead a future maintainer into thinking CR-01's exposure window is already mitigated | ⚠️ Warning | Documentation/maintenance risk, not a runtime defect |
| `ups_hid.cpp` | 2227-2270 (`read_ups_data()`) + `protocol_eaton.cpp` 345-354 | CR-01 (06-REVIEW.md), independently confirmed by this verification by reading both sites directly | 🛑 Critical (code-confirmed, not field-observed) | A loop-budget-truncated but otherwise-"successful" read cycle wholesale-replaces `ups_data_`, resetting `delay_shutdown_valid`/`delay_start_valid` to false even if the previous cycle had a genuinely running countdown — this can drop FSD mid-countdown and make the cancel P-07 guard fail open. Field evidence (13/13 consecutive T3 polls carried FSD cleanly) did not exercise this window. Not fixed in this phase; not covered by any regression or host test |
| `sensor.py` | 105-114 | IN-01 (06-REVIEW.md): `-1` sentinel under `device_class: duration` may look like an error in HA history | ℹ️ Info | Cosmetic only |

The CR-01 finding is the one item in this table that materially affects confidence in Success
Criterion 3/4's robustness under sustained USB latency; it is carried into `human_verification`
above rather than being treated as a FAIL, because the code paths it concerns are present, wired,
and correct along the path actually exercised by every logged device test — the gap is a specific,
narrow race window that no test (static, host, or device) in this phase's evidence base reaches
either way.

## Deviations From the ROADMAP/BRIEF Success Set (documented by the phase itself, verified here)

- **D-20 reversal (T3 clause):** `06-CONTEXT.md` D-20 said the router stays permanently off NUT so
  it doesn't shut down via FSD before the output goes dark. The user deliberately re-enabled NUT on
  the router before T3 and keeps it enabled permanently (preferring an ordered upsmon halt to a hard
  power loss). Confirmed in `docs/shutdown-return-geraetetests.md` § T3 Beobachtung and
  `06-07-SUMMARY.md`: this makes the literal words of that one clause in the ROADMAP's SC3 phrasing
  ("...und ein ESP-Reboot im Countdown bricht weder ab noch triggert er neu") unaffected, but the
  BRIEF/CONTEXT-level sub-clause about the router's own NUT-client status is explicitly not met —
  correctly self-reported as a deviation, not silently rounded up.
- **Battery-mode restart untested:** `06-BRIEF.md`'s own risk point is honestly left open across all
  three logged restore events (T1, T3 Lauf 1, T3 Lauf 2) — mains was present at every observed
  restart. This is consistent with the project's constraint against artificially provoked outages
  (`.planning/REQUIREMENTS.md` § Nicht im Umfang).
- **No self-healing of the Low Threshold** (T-06-71-relevant, per `06-07-SUMMARY.md`): the value is
  restored from NVS/flash (last persisted setpoint), not reset to a production default — confirmed
  by the Lauf 1 vs. Lauf 2 comparison in the device test doc. Operationally relevant beyond this
  phase, not a phase-06 defect.

## Human Verification Required

### 1. CR-01 loop-budget race under sustained USB latency

**Test:** Force (or wait for) a read cycle where `EatonProtocol::read_data()` reports overall
success (Report 0x01 answered) but the loop budget expires before Reports 0x09/0x0A are re-read,
while a `shutdown_return` countdown is actively running.
**Expected:** `ups.status` FSD and `shutdown_return_cancel()`'s P-07 guard should both continue to
reflect the true, still-running countdown — not drop out because of an unrelated budget-truncated
poll.
**Why human:** This is a timing race between two code paths (`ups_hid.cpp:2227-2270` and
`protocol_eaton.cpp:345-354`) that no static or host test exercises; the one field run available
(T3, 13/13 clean polls) did not hit the failure window either way.

### 2. DelayBeforeStartup while mains is still absent at restart time

**Test:** Confirm the output still returns via `DelayBeforeStartup` when mains has *not* yet
returned at the moment the countdown would restore power.
**Expected:** Output returns once the delay elapses regardless of mains state at that instant.
**Why human:** Honestly documented as open in `06-07-SUMMARY.md`; not testable without either an
artificially provoked outage (against project constraint) or waiting for a real one.

### 3. Router health after a real power cycle

**Test:** After a T3-style event, confirm from the router's own side (not just UPS output voltage)
that it rebooted cleanly and resumed normal operation.
**Expected:** Router reachable and functioning normally post-cycle.
**Why human:** Outside this component's observability channel by design (D-12: no router
configuration/state reading); no artifact in this phase logs router-side confirmation, only UPS
output voltage recovery.

## Gaps Summary

No must-have truth, artifact, or key link is FAILED. All automated gates this phase added
(deskriptor test, host test H1–H13, static regression test, NUT FSD test, NUT mitschnitt test,
vorflug bundle including a real firmware compile) pass when executed directly by this verification,
not merely quoted from SUMMARY.md. All five ROADMAP success criteria have direct evidence, split
between host-tested pure logic and real device observation with raw timestamped log lines. The
`human_needed` status is driven entirely by three items the phase's own artifacts already flagged
honestly (a code-review Critical not yet fixed, one open device risk point, and one un-instrumented
router-health check) plus one requirements-traceability process note (BRIEF-only IDs, explicitly
marked TBD in the ROADMAP) — none of which indicate missing, stubbed, or unwired work.

---

_Verified: 2026-09-17T21:30:00Z_
_Verifier: Claude (gsd-verifier)_
