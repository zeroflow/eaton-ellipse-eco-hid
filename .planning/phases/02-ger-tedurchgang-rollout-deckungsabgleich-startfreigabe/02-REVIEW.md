---
phase: 02-ger-tedurchgang-rollout-deckungsabgleich-startfreigabe
reviewed: 2026-08-26T20:04:01Z
depth: standard
files_reviewed: 18
files_reviewed_list:
  - docs/hid-robustheit/ausfall-2026-08-25-bericht.md
  - docs/hid-robustheit/geraetedurchgang-befund.md
  - docs/nut-variablen-abgleich.md
  - docs/offene-punkte.md
  - docs/soak-01-recorder-nachweis.md
  - esphome-components/components/ups_hid/constants_ups.h
  - esphome-components/components/ups_hid/data_battery.h
  - esphome-components/components/ups_hid/protocol_eaton.cpp
  - esphome-components/components/ups_hid/protocol_eaton.h
  - esphome-components/components/ups_hid/sensor.py
  - esphome-components/components/ups_hid/ups_hid.cpp
  - tests/ausfall_mitschnitt_test.sh
  - tests/entity_inventar_test.sh
  - tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv
  - tests/gegenprobe_0x22_test.sh
  - tools/ausfall-dauerlauf.sh
  - tools/ausfall-mitschnitt.sh
  - tools/entity-inventar.sh
findings:
  critical: 2
  warning: 4
  info: 2
  total: 8
status: issues_found
---

# Phase 02: Code Review Report

**Reviewed:** 2026-08-26T20:04:01Z
**Depth:** standard
**Files Reviewed:** 18
**Status:** issues_found

## Summary

This phase's own code delta (the 0x22 gegenprobe additive read path in `protocol_eaton.cpp`/`ups_hid.cpp`/`sensor.py`/`constants_ups.h`/`data_battery.h`/`protocol_eaton.h`, commit `6b95b8b`) is small, well-guarded (length checks before every byte access, additive-only field writes, no regression risk to the existing `battery_charge_low` entity) and is backed by a passing device-independent regression test (`tests/gegenprobe_0x22_test.sh`, 7/7 green) plus a device-verified doc trail. The three shell tools and their three regression tests are careful about `set -uo pipefail` semantics, credential handling (netrc instead of command-line `-u user:pass`), and pipefail/exit-code propagation; all three test suites pass locally. The five markdown documents are internally consistent, clearly mark speculative vs. measured claims, and self-disclose their own staleness where applicable.

However, reading the full (not just the diff'd) content of `protocol_eaton.cpp` and `ups_hid.cpp` as instructed surfaced two BLOCKER-level, pre-existing correctness defects that are unrelated to this phase's own diff but are squarely inside the files under review: an out-of-bounds heap read via `sizeof(vector)` misuse in two report parsers, and a malformed/undersized HID `SET_REPORT` payload in `set_start_delay()` that is inconsistent with every sibling setter in the same file. Both are concrete, traceable bugs, not speculative concerns. A handful of further inconsistencies and dead-code items are listed as WARNING/INFO.

## Critical Issues

### CR-01: Heap buffer over-read via `sizeof(std::vector)` in two HID report parsers

**File:** `esphome-components/components/ups_hid/protocol_eaton.cpp:985` and `:1010`
**Issue:** Both `parse_delay_shutdown_report()` and `parse_delay_start_report()` call:

```cpp
ESP_LOG_BUFFER_HEXDUMP(EATON_TAG, report.data.data(), sizeof(report.data), ESP_LOG_DEBUG);
```

`report.data` is a `std::vector<uint8_t>` (see `HidReport` in `protocol_eaton.h:170-175`), so `sizeof(report.data)` evaluates to the size of the vector *control block* (typically 12 bytes on a 32-bit ESP-IDF/xtensa target with libstdc++'s 3-pointer layout), not the number of bytes actually stored/allocated for the report payload. Both call sites are guarded only by `report.data.size() < 5`, i.e. the underlying heap allocation backing `report.data.data()` can be as small as 5 bytes (and `HidReport::data.assign(buffer, buffer+buffer_len)` allocates close to exactly `buffer_len` elements). Passing a byte count larger than the actual allocation to `ESP_LOG_BUFFER_HEXDUMP` (which just walks the pointer for that many bytes) is a classic heap buffer over-read (CWE-125): undefined behavior, a potential crash under a hardened allocator/ASan build, and adjacent heap memory being dumped into the DEBUG log. This is exactly the "Laengenpruefung vor jedem Zugriff" discipline the project explicitly aims for elsewhere (see the ASVS V5 comment convention in `tests/gegenprobe_0x22_test.sh`), but the fix here is misapplied — the length check exists, but the *log statement itself* ignores it and substitutes a compile-time constant unrelated to the buffer's real extent.
**Fix:**
```cpp
ESP_LOG_BUFFER_HEXDUMP(EATON_TAG, report.data.data(), report.data.size(), ESP_LOG_DEBUG);
```
Apply at both line 985 (`parse_delay_shutdown_report`) and line 1010 (`parse_delay_start_report`).

### CR-02: `EatonProtocol::set_start_delay()` writes a malformed/undersized HID SET_REPORT payload

**File:** `esphome-components/components/ups_hid/protocol_eaton.cpp:1662-1699`
**Issue:** Every other Eaton control-write path in this file assembles the outgoing buffer as `{REPORT_ID, ...payload_bytes}` and passes its full length to `hid_set_report()`:

```cpp
// set_shutdown_delay(), same file, ~line 1626
uint8_t delay_data[5] = { DELAY_SHUTDOWN_REPORT_ID, seconds & 0xFF, (seconds >> 8) & 0xFF,
                           (seconds >> 16) & 0xFF, (seconds >> 24) & 0xFF };
... hid_set_report(HID_REPORT_TYPE_FEATURE, DELAY_SHUTDOWN_REPORT_ID, delay_data, sizeof(delay_data), ...);
```
This matches `Esp32UsbTransport::hid_set_report()` (`transport_esp32.cpp:479-537`), which `memcpy`s the caller's `data` buffer verbatim into the control-transfer's data stage — i.e. the report-ID byte the parsers read back at `report.data[0]` (see e.g. `parse_battery_runtime_report()`, which reads the real payload starting at `report.data[1]`) must be present as the first byte of the buffer that is written, exactly as `set_shutdown_delay()`, `set_remaining_capacity_limit()` and the three `beeper_*()` methods all do.

`set_start_delay()` breaks this convention:
```cpp
// APC uses report 0x40 for reboot/start delay
// Format: Report ID 0x40, 1 byte seconds value (limited to 255 seconds)
uint8_t delay_data[1];
delay_data[0] = std::min(seconds, 255);  // Limit to 255 for single byte
...
esp_err_t ret = parent_->hid_set_report(HID_REPORT_TYPE_FEATURE, DELAY_START_REPORT_ID,
                                       delay_data, 1, parent_->get_protocol_timeout());
```
The comment is a leftover from a different (APC) protocol module and was never adapted: `DELAY_START_REPORT_ID` is Eaton's report `0x0a` (`UPS.PowerSummary.DelayBeforeStartup`, declared `Size: 32` in the descriptor, i.e. a 4-byte value plus the leading report-ID byte = 5 bytes total, exactly like the sibling `0x09` shutdown-delay report). The buffer sent here is only 1 byte long and does **not** include the report-ID byte at all, so the single byte transmitted on the wire is neither a valid report-ID-prefixed payload nor a full 32-bit value — it silently sends the wrong data (or a byte the device may reject/misinterpret) whenever a user writes to the `number:start` entity. This has apparently never been exercised against real hardware in this phase (the Gerätedurchgang doc only confirms Task 8's *read* path for `number:start`, never the write path).
**Fix:** Match the pattern used for shutdown delay:
```cpp
bool EatonProtocol::set_start_delay(int seconds) {
  if (seconds < -1 || seconds > 600) { ... return false; }
  if (!parent_->is_connected()) { ... return false; }

  uint8_t delay_data[5] = {
    DELAY_START_REPORT_ID,
    static_cast<uint8_t>(seconds & 0xFF),
    static_cast<uint8_t>((seconds >> 8) & 0xFF),
    static_cast<uint8_t>((seconds >> 16) & 0xFF),
    static_cast<uint8_t>((seconds >> 24) & 0xFF)
  };
  esp_err_t ret = parent_->hid_set_report(HID_REPORT_TYPE_FEATURE, DELAY_START_REPORT_ID,
                                           delay_data, sizeof(delay_data), parent_->get_protocol_timeout());
  ...
}
```
and remove the stale "APC uses report 0x40" comment. This should be verified against the real device before shipping, the same way `set_shutdown_delay()`/`set_remaining_capacity_limit()` were device-verified in earlier phases.

## Warnings

### WR-01: `UpsHidComponent::is_charging()` uses a different "charging" definition than the `charging` binary_sensor

**File:** `esphome-components/components/ups_hid/ups_hid.cpp:2719-2726` (compare `:2347-2348`)
**Issue:** The `charging` binary_sensor entity is driven by the device-reported bit:
```cpp
} else if (type == binary_sensor_type::CHARGING) {
  state = ups_data_.battery.status == battery_status::CHARGING;
```
but the public convenience getter meant for YAML lambdas uses an unrelated heuristic:
```cpp
bool UpsHidComponent::is_charging() const {
  ...
  return ups_data_.power.input_voltage_valid() &&
         ups_data_.battery.is_valid() &&
         !std::isnan(ups_data_.battery.level) &&
         ups_data_.battery.level < 100.0f;
}
```
These two can disagree: e.g. AC present with a battery sitting at 97% but the device reporting "Normal" (not actively charging, e.g. trickle/maintenance mode) would show `charging: false` on the entity but `is_charging() == true` via the lambda helper, or a battery pinned at exactly `100.0f` would report `is_charging() == false` even while the device's own `Charging` bit is still set. Any future automation or lambda relying on `id(my_ups).is_charging()` will silently diverge from what the dashboard's `charging` entity shows.
**Fix:** Have `is_charging()` reuse the same source of truth as the binary sensor:
```cpp
bool UpsHidComponent::is_charging() const {
  std::lock_guard<std::mutex> lock(data_mutex_);
  return ups_data_.battery.status == battery_status::CHARGING;
}
```

### WR-02: Dead declaration `parse_battery_static_capacity_report()`

**File:** `esphome-components/components/ups_hid/protocol_eaton.h:200`
**Issue:** `void parse_battery_static_capacity_report(const HidReport &report, UpsData &data);` is declared in the class but has no definition anywhere in `protocol_eaton.cpp`, and no call site exists in the file (confirmed via search). This compiles today only because the method is never referenced; the first caller added would fail to link. This mirrors the project's own audit finding in `docs/nut-variablen-abgleich.md` ("`parse_battery_static_capacity_report()` ist deklariert, aber nirgends definiert") but the declaration itself was not cleaned up in this phase's pass over `protocol_eaton.h`.
**Fix:** Remove the unused declaration until report `0x0C` support is actually implemented, or add a `// TODO(0x0C)` note next to it referencing the tracked open item so it isn't mistaken for a bug when someone next greps the header.

### WR-03: `EatonProtocol::read_missing_dynamic_values()` is unreachable dead code

**File:** `esphome-components/components/ups_hid/protocol_eaton.cpp:1137-1169`, declared `protocol_eaton.h:210`
**Issue:** Unlike `ApcHidProtocol::read_missing_dynamic_values()` and `CyberPowerProtocol::read_missing_dynamic_values()`, which are both invoked from their respective `read_data()` (`protocol_apc.cpp:279`, `protocol_cyberpower.cpp:236`), the Eaton implementation is never called from `EatonProtocol::read_data()` (confirmed by reading the full function body and by `grep -rn read_missing_dynamic_values`). The function sets `data.test.ups_test_result`, `data.test.timer_shutdown/start/reboot`, none of which are ever populated through this path in production. This is consistent with — and already tracked by — `docs/offene-punkte.md`/`docs/nut-variablen-abgleich.md` ("`read_missing_dynamic_values()` bleibt unaufgerufener toter Code"), but it remains present, unmarked, in the reviewed source.
**Fix:** Either delete the dead method (its one non-dead side effect, `data.test.ups_test_result = test::RESULT_NO_TEST`, has no other producer either — check whether `text_sensor_type::UPS_TEST_RESULT` is meant to ever show a value for Eaton devices), or explicitly call it from `read_data()` if the fields are supposed to be live, with a comment explaining why it was previously omitted.

### WR-04: Stale/inaccurate HID path comment block left in the header despite a documented audit

**File:** `esphome-components/components/ups_hid/protocol_eaton.h:88-167`
**Issue:** The large `// Path: UPS.PowerSummary...` comment block claims to be sourced "from NUT debug logs" and documents report sizes/offsets and field lists. `docs/nut-variablen-abgleich.md` ("Deskriptor-Abgleich" → "Reportgrößen: Deskriptor gegen `protocol_eaton.cpp`") explicitly catalogues that this exact comment block is wrong in several ways: it lists reports/fields the actual device descriptor does not declare (e.g. `0xfd UPS.System.USB.Mode`, `iReferenceNumber`, `ConverterType`, `OverallAlarm.Code`), omits five reports the device does declare (`0x0B`, `0x0D`, `0x0F`, `0x11`, `0x16`), and gives wrong byte offsets for `0x07`/`0x0C` relative to what the code actually reads. This phase's documentation work fixed the prose in `docs/`, but did not touch the misleading comment block that lives in the file most likely to be consulted by the next person implementing a new report (e.g. `0x0C`/outlets, tracked as future work). Since the comment cites a specific, wrong source of truth ("Type: Feature, ReportID: 0x0c, Offset: 8" for a field the device puts elsewhere), a future contributor trusting it verbatim will reproduce the same class of off-by-one bug this phase's `battery_runtime_report`/`present_status_report` fixes just corrected.
**Fix:** At minimum add a pointer comment ("see docs/nut-variablen-abgleich.md#deskriptor-abgleich for known discrepancies in this block; verify against the actual descriptor before trusting an offset here") near the top of the block, or replace it with a regenerated block derived from `tests/fixtures/eaton-ellipse-eco.rdesc.hex` via `tools/parse-hid-rdesc.py`.

## Info

### IN-01: Unused import `DEVICE_CLASS_EMPTY` in `sensor.py`

**File:** `esphome-components/components/ups_hid/sensor.py:14`
**Issue:** `DEVICE_CLASS_EMPTY` is imported from `esphome.const` but never referenced anywhere in the file.
**Fix:** Remove the unused import.

### IN-02: `parse_voltage_status_report()` computes a value that is only logged, never stored

**File:** `esphome-components/components/ups_hid/protocol_eaton.cpp:725-746`
**Issue:** The function derives `voltage_status` ("good"/"critical-high"/"critical-low") from report `0x03` but only prints it via `ESP_LOGD`; it never writes anything into the `UpsData &data` output parameter, so callers (and NUT/HA) never see the derived value. This matches the project's own open-item table in `docs/nut-variablen-abgleich.md` ("Statusbytes des Ladegeräts und Wandlers ... nur zwei von fünf Bytes ausgewertet, und auch die nur ins Log"), i.e. it is a known, deliberately-deferred gap rather than a newly discovered defect, but the source itself carries no comment/TODO marking it as intentionally incomplete, which makes it look like dead work to the next reader.
**Fix:** Add a short comment at the top of the function noting the report-0x03 gap is tracked and intentionally deferred, referencing the doc section, so the "computed but discarded" pattern doesn't read as an oversight.

---

_Reviewed: 2026-08-26T20:04:01Z_
_Reviewer: Claude (gsd-code-reviewer)_
_Depth: standard_
