---
phase: 02-ger-tedurchgang-rollout-deckungsabgleich-startfreigabe
fixed_at: 2026-08-27T00:00:00Z
review_path: .planning/phases/02-ger-tedurchgang-rollout-deckungsabgleich-startfreigabe/02-REVIEW.md
iteration: 1
findings_in_scope: 6
fixed: 6
skipped: 0
status: all_fixed
---

# Phase 02: Code Review Fix Report

**Fixed at:** 2026-08-27T00:00:00Z
**Source review:** .planning/phases/02-ger-tedurchgang-rollout-deckungsabgleich-startfreigabe/02-REVIEW.md
**Iteration:** 1

**Summary:**
- Findings in scope (critical + warning): 6
- Fixed: 6
- Skipped: 0

**Repo layout note:** All fix scope findings (CR-01, CR-02, WR-01..WR-04) live under
`esphome-components/components/ups_hid/`, which is a **separate git repository**
(gitignored by this `eaton` repo, branch `fix/hid-robustheit`). All fix commits below
were made directly inside that repository, not the `eaton` repo. This report file
itself is written to the `eaton` repo and is intentionally left uncommitted — the
orchestrator handles that commit.

**Verification method:** No ESPHome/ESP-IDF compiler toolchain was invoked (no
`esphome` binary on PATH; a full Docker-based build was out of scope for a quick
per-fix syntax check and was not run). Verification for every fix below consists of:
(1) careful re-read of the modified region against the review's cited context, (2) a
brace-balance sanity check across all three touched files (`protocol_eaton.cpp`,
`protocol_eaton.h`, `ups_hid.cpp` — all balanced), and (3) actually running the three
existing regression tests whose source-inspection assertions touch the modified files:
`tests/gegenprobe_0x22_test.sh` (7/7 green), `tests/hid_coverage_selftest.sh` (all
green), `tests/recovery_entkopplung_test.sh` (all green) — all three still pass after
the fixes. **Compilation against the real ESP-IDF toolchain was not verified in this
pass.**

## Fixed Issues

### CR-01: Heap buffer over-read via `sizeof(std::vector)` in two HID report parsers

**Files modified:** `esphome-components/components/ups_hid/protocol_eaton.cpp`
**Commit:** `447c017` (esphome-components repo)
**Applied fix:** Both `parse_delay_shutdown_report()` (line 985) and
`parse_delay_start_report()` (line 1010) now call
`ESP_LOG_BUFFER_HEXDUMP(EATON_TAG, report.data.data(), report.data.size(), ESP_LOG_DEBUG);`
instead of passing `sizeof(report.data)` (the vector control-block size, not the
payload length). Applied exactly as suggested by the review; source matched the
review's cited context verbatim.

### CR-02: `EatonProtocol::set_start_delay()` writes a malformed/undersized HID SET_REPORT payload

**Files modified:** `esphome-components/components/ups_hid/protocol_eaton.cpp`
**Commit:** `c52bb58` (esphome-components repo)
**Applied fix:** Rebuilt `set_start_delay()`'s payload to match the sibling
`set_shutdown_delay()` pattern exactly: `uint8_t delay_data[5] = {DELAY_START_REPORT_ID,
byte0..byte3}` (report-ID-prefixed, full 32-bit little-endian value), sent with
`sizeof(delay_data)` instead of the previous single unprefixed byte. Removed the stale
"APC uses report 0x40" comment. Confirmed before applying: `DELAY_START_REPORT_ID ==
0x0a` (matches the descriptor's `DelayBeforeStartup, Size: 32`), and the same
`{REPORT_ID, ...4 bytes}` shape is used consistently by `set_shutdown_delay()` and all
three `beeper_*()` setters in the same file — high confidence the fix mirrors an
already-established, working pattern rather than being a guess.
**Requires human/device verification:** This is a live production HID SET_REPORT write
path on the single production UPS (Eaton Ellipse ECO 1200). Per the task's explicit
guidance, the command semantics and report ID were left untouched — only the payload
construction/length were corrected to match the sibling setter. The write path itself
has apparently never been exercised against real hardware (per the review: only the
*read* path for `number:start` was device-verified in this phase). Verify against the
real device (e.g. via the `number:start` entity) before considering this closed, the
same way `set_shutdown_delay()`/`set_remaining_capacity_limit()` were device-verified
in earlier phases.

### WR-01: `UpsHidComponent::is_charging()` uses a different "charging" definition than the `charging` binary_sensor

**Files modified:** `esphome-components/components/ups_hid/ups_hid.cpp`
**Commit:** `eaf0584` (esphome-components repo)
**Applied fix:** `is_charging()` now returns `ups_data_.battery.status ==
battery_status::CHARGING`, the same expression already used by the `charging`
binary_sensor branch in `update()` (`ups_hid.cpp:2347-2348`), replacing the old
voltage/level heuristic. `battery_status::CHARGING` was already in scope/used
elsewhere in the same file, so no new include or namespace qualification was needed.

### WR-02: Dead declaration `parse_battery_static_capacity_report()`

**Files modified:** `esphome-components/components/ups_hid/protocol_eaton.h`
**Commit:** `82ab971` (esphome-components repo)
**Applied fix:** Confirmed via repo-wide grep that the declaration had zero
definitions and zero call sites anywhere in the codebase. Removed the declaration and
replaced it with a `// TODO(0x0C)` comment pointing at
`docs/nut-variablen-abgleich.md`, per the review's first fix option (cleaner than
leaving a link-error-in-waiting for the first future caller).

### WR-03: `EatonProtocol::read_missing_dynamic_values()` is unreachable dead code

**Files modified:** `esphome-components/components/ups_hid/protocol_eaton.cpp`,
`esphome-components/components/ups_hid/protocol_eaton.h`
**Commit:** `b5f4f8a` (esphome-components repo)
**Applied fix:** Deleted the function body and its header declaration, rather than
wiring it into `read_data()`. Investigation before fixing: `docs/nut-variablen-abgleich.md`
(section on `ups.timer.shutdown`/`ups.timer.start`) explicitly documents that even with
a working call, this function's timer derivation (`-delay_shutdown`/`-delay_start`)
would produce the **wrong value** for the currently configured delays (-20/-30 instead
of the NUT convention -1 for "no active countdown"). The review's own fix text offered
two options — delete, or wire it up with an explanatory comment — but wiring it up
would have reintroduced a documented, known-incorrect value onto a live production
device's diagnostic entities. Deletion is the option consistent with the project's own
prior audit finding, not just the more conservative one. Left an explanatory comment in
both files pointing at the doc so a future contributor doesn't reintroduce this without
first reading the reasoning. The function's only other write (`ups_test_result =
RESULT_NO_TEST`) provided no independent value: the "real" Eaton test-result parser
(`parse_test_result_report()`) is itself fully commented out and never called, so no
production behavior was disabled by this deletion that wasn't already effectively
dormant.

### WR-04: Stale/inaccurate HID path comment block left in the header despite a documented audit

**Files modified:** `esphome-components/components/ups_hid/protocol_eaton.h`
**Commit:** `4a95ad6` (esphome-components repo)
**Applied fix:** Applied the review's "at minimum" option: added an 8-line warning
comment immediately before the `// Path: UPS...` block, summarizing the specific,
documented discrepancies (missing reports 0x0B/0x0D/0x0F/0x11/0x16; fabricated fields
0xfd/iReferenceNumber/ConverterType/OverallAlarm.Code; wrong offsets for 0x07/0x0c) and
pointing at `docs/nut-variablen-abgleich.md`'s "Deskriptor-Abgleich" section for the
full detail. Did not attempt to regenerate the block from
`tools/parse-hid-rdesc.py` / the descriptor fixture in this pass — that is a larger,
separate change better suited to its own reviewed commit rather than an automated
fix-pass edit to a large reference comment block.

## Skipped Issues

None — all six in-scope findings (CR-01, CR-02, WR-01, WR-02, WR-03, WR-04) were fixed.
Info-tier findings (IN-01, IN-02) were out of scope for this run (`fix_scope:
critical_warning`) and were left untouched.

---

_Fixed: 2026-08-27T00:00:00Z_
_Fixer: Claude (gsd-code-fixer)_
_Iteration: 1_
