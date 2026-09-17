---
phase: 06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return
reviewed: 2026-09-17T00:00:00Z
depth: standard
files_reviewed: 32
files_reviewed_list:
  - .planning/phases/06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return/06-UNTERSUCHUNGSBERICHT.md
  - docs/nut-variablen-abgleich.md
  - docs/shutdown-return-geraetetests.md
  - docs/shutdown-return.md
  - eaton-ellipse-eco.yaml
  - esphome-components/components/nut_server/README.md
  - esphome-components/components/nut_server/nut_server.cpp
  - esphome-components/components/ups_hid/README.md
  - esphome-components/components/ups_hid/__init__.py
  - esphome-components/components/ups_hid/binary_sensor.py
  - esphome-components/components/ups_hid/button.py
  - esphome-components/components/ups_hid/constants_ups.h
  - esphome-components/components/ups_hid/control_button.cpp
  - esphome-components/components/ups_hid/control_button.h
  - esphome-components/components/ups_hid/control_number.cpp
  - esphome-components/components/ups_hid/control_number.h
  - esphome-components/components/ups_hid/data_config.h
  - esphome-components/components/ups_hid/number.py
  - esphome-components/components/ups_hid/protocol_eaton.cpp
  - esphome-components/components/ups_hid/protocol_eaton.h
  - esphome-components/components/ups_hid/sensor.py
  - esphome-components/components/ups_hid/shutdown_return.h
  - esphome-components/components/ups_hid/text_sensor.py
  - esphome-components/components/ups_hid/ups_hid.cpp
  - esphome-components/components/ups_hid/ups_hid.h
  - tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv
  - tests/nut_fsd_test.sh
  - tests/nut_status_mitschnitt_test.sh
  - tests/shutdown_return_deskriptor_test.sh
  - tests/shutdown_return_host_test.cpp
  - tests/shutdown_return_host_test.sh
  - tests/shutdown_return_test.sh
  - tests/shutdown_return_vorflug.sh
  - tools/nut-status-mitschnitt.py
findings:
  critical: 1
  warning: 4
  info: 1
  total: 6
status: issues_found
---

# Phase 6: Code Review Report

**Reviewed:** 2026-09-17T00:00:00Z
**Depth:** standard
**Files Reviewed:** 32
**Status:** issues_found

## Summary

The shutdown.return implementation (`shutdown_return.h`'s pure state machine, the button/number
wiring, and the NUT-server FSD derivation) is careful and well-documented, and the pure
`ShutdownReturnFlanke` edge-detection logic in `shutdown_return.h` is thoroughly covered by the
host test (`tests/shutdown_return_host_test.cpp`, H1-H13). However, tracing the *integration*
between the periodic USB read cycle (`EatonProtocol::read_data()` / `UpsHidComponent::read_ups_data()`)
and the safety-critical consumers of `ConfigData::delay_shutdown_valid` (FSD in `nut_server`'s
`ups.status`, and the P-07 cancel guard) surfaces a real correctness gap: the validity marker that
Plan 06-03 added specifically to close the "Report 0x09 skipped by the loop budget" gap (documented
as "Lücke 6" in `06-UNTERSUCHUNGSBERICHT.md`) does not actually survive the way `read_ups_data()`
merges data back in, because the whole `UpsData` struct — not just the fields that were actually
re-read this cycle — gets replaced from a freshly-defaulted local copy whenever the cycle is
considered a "success" (which is decided by Report 0x01 alone, read long before 0x09/0x0A in the
sequence). This means the `FSD` flag that a NUT client (the router, per the `06-07` device-test
D-20 reversal) depends on to start its own graceful shutdown can drop out mid-countdown, and the
same gap lets the `shutdown_return_cancel()` "output is off, don't leave it off forever" guard
fail open. Neither the static regression tests nor the host test exercise this interaction, since
they either check source-text patterns or the pure state machine in isolation. Several smaller
issues (a misleading diagnostic message on a failed rollback, a silent-discard path with no log,
and one now-dead "fast polling" code path left over from before this phase) round out the findings.

## Critical Issues

### CR-01: `delay_shutdown_valid`/`delay_start_valid` are wiped by loop-budget report skips on an otherwise "successful" cycle, causing FSD to drop mid-countdown and the cancel safety guard to fail open

**File:** `esphome-components/components/ups_hid/ups_hid.cpp:2227-2270` (`read_ups_data()`),
`esphome-components/components/ups_hid/protocol_eaton.cpp:176-449` (`EatonProtocol::read_data()`,
especially the `budget_reicht()`-gated reads of Report `0x09`/`0x0A` at lines 345-354, which sit
9th/10th in a ~14-report sequence), `esphome-components/components/ups_hid/data_config.h:20-21`
(defaults), and the safety-critical consumers at `esphome-components/components/ups_hid/ups_hid.cpp:3199-3216`
(`shutdown_return_cancel()` P-07 guard) and `:3276-3283` (`shutdown_return_countdown_running()`,
consumed by `nut_server.cpp:1096` for FSD in `ups.status`).

**Issue:** `read_ups_data()` reads into a **freshly default-constructed** `UpsData fresh_data`
each cycle (line 2246), and only on overall success does it wholesale-replace the shared
`ups_data_` with it (`ups_data_ = fresh_data;`, line 2268). "Overall success" (`status_ok`,
returned by `EatonProtocol::read_data()`) is decided solely by whether Report `0x01` (Present
Status) was read — by design, so that a budget-truncated cycle that still got the mains/battery
status still counts as a success (see the long comment at `protocol_eaton.cpp:176-233`). Reports
`0x09`/`0x0A` (`DELAY_SHUTDOWN_REPORT_ID`/`DELAY_START_REPORT_ID`), which carry the countdown
readback that both FSD and the shutdown_return safety locks depend on, are read near the *end* of
the sequence and are individually skipped once `loop_budget_expired()` trips
(`protocol_eaton.cpp:345-354`). `06-UNTERSUCHUNGSBERICHT.md` (§ Lücke 6) explicitly calls out that
`LOOP_BUDGET_MS` (2500 ms) is "nach dem Lesezyklus weitgehend verbraucht" by the time report 0x09
comes up, and Plan 06-03 added `delay_shutdown_valid`/`delay_start_valid` (`data_config.h:15-21`,
P-02) specifically to make a skipped read distinguishable from a genuine "-1" readback.

That marker is defeated by the merge strategy: because `fresh_data` starts every cycle with
`delay_shutdown_valid{false}` (data_config.h default) and only Reports actually read *this* cycle
flip it back to `true` (`protocol_eaton.cpp:998`), a cycle that is a "success" overall (Report 0x01
answered) but happens to run out of budget before reaching Report 0x09 will replace `ups_data_`
with `delay_shutdown_valid = false` — even if the *previous* cycle had a perfectly valid, currently
still-running countdown. The marker doesn't distinguish "not read this cycle, previous value still
likely accurate" from "read this cycle and found genuinely invalid"; both collapse to `false` after
the wholesale copy.

Concretely, this breaks two safety-relevant call sites that read `ups_data_.config.delay_shutdown_valid`
live, under `data_mutex_`, rather than going through the HA sensor's "only publish if not NaN"
insulation (`ups_hid.cpp:2700`, which happens to mask the same gap from casual HA observation):

1. `nut_server.cpp:1096` → `shutdown_return_countdown_running()` (`ups_hid.cpp:3276-3283`) returns
   `false` whenever `delay_shutdown_valid` is `false`, which flips `FSD` off in `ups.status`
   (`nut_server.cpp:1120-1122`) even while the UPS is genuinely mid-countdown. `06-07`'s own T1
   device test explicitly notes "FSD im NUT-Mitschnitt: nicht geprüft, Lücke ehrlich dokumentiert" —
   this exact interaction was never verified against real timing, and the D-20 reversal in T3
   (router re-enabled as a NUT client, "geordneter Halt auf FSD ist ihm lieber") means a transient
   FSD drop during a live countdown is no longer a cosmetic gap but a correctness regression against
   the very reason the router depends on `ups.status` again.
2. `shutdown_return_cancel()`'s P-07 guard (`ups_hid.cpp:3199-3216`) is an `&&`-chain that requires
   `delay_shutdown_valid && delay_start_valid && ...` to reject a cancel that would leave the
   output permanently off. If either flag is transiently `false` due to a budget skip on an
   otherwise-fresh cycle, `ablehnen` evaluates to `false` and the guard **fails open** — exactly in
   the window (uncertain read state) where failing closed matters most.

Neither `tests/shutdown_return_host_test.cpp` (pure `ShutdownReturnFlanke` logic only, no
`UpsData`/`read_ups_data()` involved) nor the static regression scripts
(`tests/nut_fsd_test.sh`, `tests/shutdown_return_test.sh`, source-text pattern checks) exercise this
interaction, so nothing in the test suite would catch a regression here.

**Fix:** Don't replace the whole struct from a blank default each cycle. Either seed `fresh_data`
from a copy of the current `ups_data_` (so fields not re-read this cycle keep their last known
value/validity instead of resetting to default), or track `delay_shutdown_valid`/`delay_start_valid`
outside the wholesale-replaced struct (e.g. merge just those two fields explicitly after the copy,
the same way `usb_vendor_id`/`usb_product_id` are already restored post-reset at
`ups_hid.cpp:2255-2258`), or move Reports `0x09`/`0x0A` ahead of the budget-elastic tail so they are
read whenever `status_ok` is true. Example (merge-after-copy):
```cpp
bool success = active_protocol_->read_data(fresh_data);
if (success) {
  std::lock_guard<std::mutex> lock(data_mutex_);
  // Countdown-Readback ueberlebt einen budgetbedingten Ueberspring-Zyklus:
  // nur uebernehmen, was DIESEN Zyklus tatsaechlich gelesen wurde.
  if (!fresh_data.config.delay_shutdown_valid) {
    fresh_data.config.delay_shutdown = ups_data_.config.delay_shutdown;
    fresh_data.config.delay_shutdown_valid = ups_data_.config.delay_shutdown_valid;
  }
  if (!fresh_data.config.delay_start_valid) {
    fresh_data.config.delay_start = ups_data_.config.delay_start;
    fresh_data.config.delay_start_valid = ups_data_.config.delay_start_valid;
  }
  ups_data_ = fresh_data;
}
```

## Warnings

### WR-01: `shutdown_return()` claims a failed 0x0A write was "rolled back" even when the rollback itself fails

**File:** `esphome-components/components/ups_hid/ups_hid.cpp:3119-3128`

**Issue:** When `set_shutdown_delay()` (0x09) fails after `set_start_delay()` (0x0A) already
succeeded, the code attempts a rollback (`set_start_delay(KEIN_COUNTDOWN)`) and logs a warning if
*that* also fails (line 3123-3126), but `fehlerschritt` is unconditionally set to
`"...DelayBeforeStartup 0x0A zurueckgenommen"` regardless of whether the rollback call returned
`true` or `false`. The published `Shutdown-Return Ergebnis` text sensor (`setze_shutdown_return_ergebnis_`,
line 3172) therefore always claims the rollback succeeded, even in the case it explicitly detected
and logged as a rollback failure two lines above. The immediately-following readback (`Readback %s`
in the same message) does show the true numeric state, so a careful reader can cross-check it, but
the prose itself is wrong exactly in the failure case where an operator needs an accurate signal
most (a stray live `DelayBeforeStartup` countdown left on the device with no accurate diagnostic
trail, per the "Grenzen der Beobachtbarkeit" design goal in `docs/shutdown-return.md`).

**Fix:**
```cpp
} else if (!active_protocol_->set_shutdown_delay(werte.wert_0x09)) {
  ESP_LOGE(TAG, "...");
  bool rollback_ok = active_protocol_->set_start_delay(shutdown_return_vorgaben::KEIN_COUNTDOWN);
  if (!rollback_ok) {
    ESP_LOGW(TAG, "shutdown_return (%s): Ruecknahme von DelayBeforeStartup 0x0A ebenfalls fehlgeschlagen", marke);
    fehlerschritt = "Schreiben von DelayBeforeShutdown 0x09 fehlgeschlagen, Ruecknahme von DelayBeforeStartup 0x0A ebenfalls fehlgeschlagen";
  } else {
    fehlerschritt = "Schreiben von DelayBeforeShutdown 0x09 fehlgeschlagen, DelayBeforeStartup 0x0A zurueckgenommen";
  }
  erfolg = false;
}
```

### WR-02: `shutdown_return_cancel()`'s P-07 "don't leave the output off forever" guard is skipped entirely when data is stale

**File:** `esphome-components/components/ups_hid/ups_hid.cpp:3197-3216`

**Issue:** The guard that rejects `cancel` while the output is off and waiting for
`DelayBeforeStartup` to elapse only runs `if (ups_data_fresh())`. When data is *not* fresh, the
function falls straight through to writing `-1` to both 0x09 and 0x0A unconditionally. The comment
justifies this as "ohne frische Daten wäre die Ablehnung selbst unbegründet" — but the same
argument cuts both ways: without fresh data there is equally no basis for *allowing* the write.
Given the stated purpose of the guard (never leave the output permanently off), failing open when
the data is least trustworthy is the wrong default, and it compounds with CR-01: even when
`ups_data_fresh()` is `true`, a budget-skipped 0x09/0x0A read on the very same cycle sets
`delay_shutdown_valid`/`delay_start_valid` to `false`, which also makes `ablehnen` evaluate to
`false` via the same `&&`-chain.

**Fix:** Reject (or at least log a clearly distinguishable "unknown, proceeding by policy" state)
when the pre-check cannot be evaluated, instead of silently treating "unknown" as "safe to
proceed":
```cpp
if (!ups_data_fresh()) {
  ESP_LOGW(TAG, "shutdown_return_cancel: Daten veraltet -- Ausgangszustand unbekannt, Abbruch dennoch zugelassen (siehe WR-02)");
  // ... or reject outright if the operational risk is judged to outweigh the inconvenience.
}
```

### WR-03: Out-of-range countdown readback is silently discarded with no log and no invalidation

**File:** `esphome-components/components/ups_hid/ups_hid.cpp:3298-3320` (`shutdown_return_readback_()`)

**Issue:** `shutdown_valid`/`start_valid` are computed from the raw 32-bit value returned by
`read_delay_countdowns()` (`-1..32767`, matching the `int16_t` storage in `ConfigData`). If the
device or bus returns something outside that range, the corresponding field in `ups_data_` is
simply left untouched — no log line records the discard, and the previously-stored
`delay_shutdown_valid`/`delay_start_valid` flag is not cleared either, so a stale (and now
unverified) prior value continues to be reported as valid indefinitely, with zero diagnostic trace
of the anomaly (unlike the equivalent parser in `protocol_eaton.cpp:1004-1006`, which at least logs
a `ESP_LOGW` on discard).

**Fix:** Log the discard and consider invalidating the field rather than silently keeping the old
value:
```cpp
if (!shutdown_valid) {
  ESP_LOGW(TAG, "shutdown_return_readback_ (%s): DelayBeforeShutdown 0x09 ausserhalb des erwarteten Bereichs (raw: %d), verworfen", anlass, shutdown_s);
}
```

### WR-04: `check_and_update_timers()`/`fast_polling_mode_` is dead code that could be mistaken for a mitigation of the loop-budget skip risk

**File:** `esphome-components/components/ups_hid/ups_hid.cpp:3459-3520`, `ups_hid.h:630-633`

**Issue:** `FAST_POLL_INTERVAL_MS` ("2 seconds during countdown") and `check_and_update_timers()`
are called from `update()` (line 249) and read `active_protocol_->read_timer_data(timer_data)` —
but `EatonProtocol::read_timer_data()` is fully commented out in `protocol_eaton.cpp` (the block
ending at line 1578, `*/`), so this call always fails via the base-class default and the whole
"fast polling" path is a no-op today. It also operates on the unrelated legacy
`ups_data_.test.timer_shutdown` field, not the `config.delay_shutdown` field that `shutdown_return`
and FSD actually use. A maintainer investigating CR-01 could easily (and wrongly) conclude that
"fast polling" already re-reads the countdown more often during an active shutdown and therefore
closes the gap; it does not.

**Fix:** Either remove the dead machinery, or wire it to the actual `config.delay_shutdown` read
path if a genuinely faster poll cadence during an active countdown is desired (which would also
directly reduce the exposure window for CR-01).

## Info

### IN-01: `ups_delay_shutdown`/`ups_delay_start` sensors use `device_class: duration` while legitimately displaying `-1`

**File:** `esphome-components/components/ups_hid/sensor.py:105-114`

**Issue:** `-1` is the documented, deliberate "no countdown" sentinel (per the descriptor, D-03),
but Home Assistant's `duration` device class is conventionally non-negative; a `-1 s` reading is
functionally harmless but may look like an error to an operator glancing at the entity history.

**Fix:** Purely cosmetic — consider a short note in the entity's `icon`/`name` or in
`docs/shutdown-return.md`'s HA table clarifying that `-1` is a valid, expected value for these two
sensors (the table already exists; a one-line callout next to `UPS Delay Shutdown`/`UPS Delay
Start` would suffice), no code change required.

---

_Reviewed: 2026-09-17T00:00:00Z_
_Reviewer: Claude (gsd-code-reviewer)_
_Depth: standard_
