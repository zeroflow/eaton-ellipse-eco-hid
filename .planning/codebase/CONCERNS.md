# Codebase Concerns

**Analysis Date:** 2026-08-23

## Security Vulnerabilities

### Critical: Live Credentials Committed and Pushed to GitHub

**Issue:** Real credential *values* from `secrets.yaml` were pasted into tracked
Markdown documents and pushed to `github.com/zeroflow/eaton-ellipse-eco-hid`,
which is a **public** repository (verified via `gh repo view`: `isPrivate: false`,
last pushed 2026-08-21).

**Files (at HEAD):**
- `docs/superpowers/plans/2026-08-21-eaton-nut-ups-esp32s3-eth.md` — contains the
  live values of `wifi_ssid`, `wifi_password`, `nut_ups_hid__ota_password`,
  `eaton_ups_ota_password`
- `ARBEITSSTAND.md` — contains the live value of `nut_password`

**Exposure status (verified 2026-08-23):**
- The plan document is present in commits `54ea5a7` and `79aa933`, both of which
  are **contained in `origin/main`** — i.e. already pushed to GitHub. WiFi and OTA
  passwords must be treated as compromised.
- `ARBEITSSTAND.md` (`nut_password`) is currently **local-only** — the branch is
  ahead of `origin/main` and this value has not been pushed yet. It will be pushed
  by the next `git push` unless scrubbed first.
- An earlier ESPHome API key value also appears in history via `nut-ups-hid.yaml`
  at `700ff84` and in older revisions of the plan doc. It is no longer at HEAD,
  but remains reachable in history.

**NOT an issue:** `secrets.yaml` itself is correctly listed in `.gitignore`
(line 4) and has **never** been committed — `git log --all -- secrets.yaml`
returns nothing and the path is untracked. The leak vector is the documentation,
not the secrets file.

**Impact:** WiFi network credentials and ESPHome OTA passwords are readable by
anyone on the internet. OTA passwords permit firmware
replacement on the devices.

**Recommendation:**
1. Rotate `wifi_password` and both OTA passwords now — assume disclosed.
2. Scrub the values from `ARBEITSSTAND.md` and the plan doc, replacing them with
   `!secret` key *names*, before the next push.
3. Purge history on the remote (`git filter-repo` / BFG) and force-push, or make
   the repository private if history rewriting is not acceptable.
4. Rotate the historical API key if the device provisioned from `700ff84` is
   still in service.
5. Add a pre-commit secret scan so documentation cannot reintroduce values.

---

### Note: `esphome-components/` Is a Separate, Unpinned Repository

**Issue:** `esphome-components/` is not part of this repository. It is an
independent git checkout (a fork of `bullshit/esphome-components`, with
additional remotes `mikn`, `mundschenk`, `zeroflow`) that is excluded from the
parent via `.gitignore` line 1. There is no `.gitmodules` and no gitlink entry in
the index.

**Files:** `.gitignore:1`, `eaton-ellipse-eco.yaml:56-60` (`external_components`
→ `type: local`, `path: esphome-components/components`)

**Consequences:**
- The firmware build resolves components from a local path, so **no component
  revision is recorded** alongside a given firmware commit. A build is not
  reproducible from this repository alone.
- A fresh clone of this repository has no components at all and cannot build.
- The component work is on branch `fix/hid-robustheit`, currently **58 commits
  ahead of its `origin/main` with no upstream configured and not contained in any
  remote branch** — that work exists only on this machine until pushed.

**Impact:** Build reproducibility and backup, not correctness. The repository is
the user's own fork and can be pushed to.

**Recommendation:** Push `fix/hid-robustheit` to the fork, then either register
the checkout as a real submodule (pins an exact commit) or switch
`external_components` to a `github://` source with an explicit ref.

---

### High: Password Logging Risk (Partially Fixed)

**Issue:** NUT server `process_command()` logs all commands including password arguments, violating confidentiality.

**Files:** `esphome-components/components/nut_server/nut_server.cpp:240`

**Current state:**
- PASSWORD argument logging fixed in commit `137740c` — no longer logged at DEBUG level
- **Remaining risk:** Logging still active at VERBOSE level (6) per `ARBEITSSTAND.md:200`

**Impact:** If debugging requires `VERBOSE` log level, NUT credentials expose in logs sent over the network (ESPHome API is unencrypted without TLS setup).

**Recommendation:** Guard password logging with an additional check; never log PASSWORD argument even at VERBOSE.

---

## USB HID Robustness Issues

### Critical: Device Disconnect Without Recovery (Art II — Confirmed Issue)

**Issue:** USB device (`DEV_GONE`) stops responding. Transport sets `connected_=false` but never re-enumerates. Component remains stuck waiting for `NEW_DEV` event that never arrives.

**Files:** 
- `esphome-components/components/ups_hid/transport_esp32.cpp:829` (no re-enumeration after `DEV_GONE`)
- `esphome-components/components/ups_hid/ups_hid.cpp:41-47` (early return when disconnected)

**Evidence:**
- Documented in `ARBEITSSTAND.md:223-320` and `docs/hid-robustheit.md`
- Two confirmed user incidents: one fixed by device reboot (didn't work first time), one by USB cable replug
- No automatic recovery exists
- Symptom: `update()` exits early every cycle, Ethernet/API/NUT continue, device is stuck with no logs

**Current mitigation:** 
- Manual restart or USB replug
- Some recovery stages (1-4) implemented but stages 3-4 **disabled by default** until hardware validation (M1-M3)

**Impact:** Production device can lose USB connection to UPS indefinitely without recovery. Monitoring continues but UPS data is stale. No automatic failover.

**Recommendation:**
- Complete hardware validation (M1-M3 measurements in `docs/offene-punkte.md`)
- Enable stage 3 (Root-Port power cycle) only after M1-M3 pass
- Implement stage 0 instrumentation (section 7 of `hid-robustheit.md`) for observability

---

### Critical: Hanging EP0 Transfer Causes Cascading Failures (Art I)

**Issue:** ESP-IDF USB Host Controller fails to timeout Control-Endpoint transfers. Device responds with NAK (valid USB flow control), but transfer is never aborted.

**Files:** `esphome-components/components/ups_hid/transport_esp32.cpp:197,292,383` (timeout_ms field set but ignored by IDF)

**Root cause:** 
- `usb_types_stack.h:175`: `timeout_ms` field marked "currently not supported yet"
- `hcd_dwc.c` never reads this field
- NAK is not treated as an error — transfer remains queued indefinitely
- Control transfer callback never runs → `xSemaphoreTake()` times out

**Resource leak:**
- ~280 B per GET_REPORT lost permanently (transfer context, semaphore, DMA buffer)
- ~470 B per string descriptor request
- Internal SRAM on ESP32-S3 is only ~512 KB; repeated offending reports exhaust heap

**Cascading effect:** Each subsequent transfer waits in a queue behind the hung transfer, timing out and also leaking resources.

**Mitigation:**
- Report ID blocklist in `transport_esp32.cpp:150-159` blocks five known-problematic Eaton report IDs
- 18 other report IDs are still being requested and can hang if device decides to NAK

**Current state:** 
- Upstream ESP-IDF issue (5.5.5) — not fixable in ESPHome components
- Can only be recovered by port power cycle (stage 3) or device restart

**Impact:** First-read latency commonly 1200+ ms; if multiple reports hang, heap exhaustion and eventual watchdog reboot.

**Recommendation:**
- Identify all report IDs that trigger hangs; expand blocklist
- Implement transfer timeout in userspace wrapper (not relying on IDF)
- See section 4 of `hid-robustheit.md` for complete trap list

---

### High: Resource Management in Device Open/Close Path

**Issue:** Multiple unchecked resource cleanup paths in USB device enumeration.

**Files:** `esphome-components/components/ups_hid/transport_esp32.cpp:858-860,867-885`

**Specific problems:**
1. `handle_new_device()` closes device without calling `usb_host_interface_release()` on error path (`:858-860`)
   - Blocks subsequent `usb_host_client_deregister()` indefinitely
   - Makes recovery stages unreachable

2. `handle_device_gone()` skips cleanup if `device_.dev_hdl` check fails (`:869`)
   - Both `interface_release()` and `device_close()` return values ignored (`:881-882`)
   - Transient errors become permanent

**Impact:** Device cannot be properly closed and reopened. Recovery stages 2-3 cannot run. Stuck state requires full restart.

**Status:** Partially fixed in `619e716` and `4e06f5a`, but conditions remain.

**Recommendation:** Unconditionally execute cleanup; check all return values from IDF; don't skip resources based on handle validity.

---

### High: Thread-Safety Issues in Transport Layer

**Issue:** Handle state read without mutex protection while cleanup task writes it.

**Files:** `esphome-components/components/ups_hid/transport_esp32.cpp:141,193,222` (USB transfers read handles) vs `:883` (cleanup writes handles)

**Pattern:** Loop task calls `usb_host_transfer_submit_control()` using `device_.dev_hdl`, `client_hdl`, `interface_num` read without `device_mutex_`, while `usb_client_task` modifies these fields under mutex.

**Race window:** Submit can target a freed device object.

**Status:** Fixed in `96ed9a0` by taking mutex before submitting, but only for this specific issue. Other tasks call the public API.

**Recommendation:** 
- Audit all three `transfer_submit_*()` functions for mutex protection
- Add pre-submit validation that handle is still valid

---

## NUT Server Issues

### High: Unexplained Client Disconnections

**Issue:** NUT server occasionally drops client connections mid-session, rejecting login credentials for no apparent reason.

**Files:** `esphome-components/components/nut_server/nut_server.cpp:632-661,216-220`

**Evidence:** 
- Documented in `ARBEITSSTAND.md:439-458` (sixth upstream-befund)
- 4 of 6 connection attempts ended with "connection reset by peer"
- Device health unchanged: 25 correct variables, load changed between attempts
- Not slot exhaustion (server would send `ERR MAX-CLIENTS`)
- Not password rejection (server would send `ERR ACCESS-DENIED`, with 2 more retries before disconnect)

**Root cause:** Unresolved; two hypotheses ruled out by code inspection.

**Current mitigation:** `tools/nut-vars.py` retries up to 3 times, but doesn't explain or prevent issue.

**Impact:** NUT client (e.g., external `upsmon`) may fail to connect at arbitrary times. Monitoring becomes unreliable without human retry.

**Recommendation:**
- Add detailed logging of connection state machine in server
- Monitor `hasConnected()` success rate as a separate entity
- Consider rate-limit handling or buffer management

---

### High: NUT Server Does Not Check Data Staleness

**Issue:** Server reports last-known UPS state indefinitely even after USB connection is lost.

**Files:** 
- `esphome-components/components/nut_server/nut_server.cpp:1026-1040` (has_ups_data only checks link)
- `:529` (`GET VAR` returns `ERR VAR-NOT-SUPPORTED` instead of `ERR DATA-STALE`)

**Behavior:**
- When USB is disconnected, `connected_=false` (detected correctly)
- `has_ups_data()` only checks `is_connected()`, not data age
- `GET VAR ups.status` reports `VAR-NOT-SUPPORTED` (wrong error code)
- Client (`upsmon`) polls and fails, but doesn't recognize it as "data stale"

**Expected behavior:** After data-age timeout, report `ERR DATA-STALE` so client knows not to trust values.

**Status:** Partially fixed in `adfefe7`, `6bdfd9e`, `fbc507e` (age check added), but not yet verified on hardware.

**Impact:** 
- External monitoring (e.g., Home Assistant `upsmon` integration) doesn't know UPS data is stale
- May mask extended outages
- Can't trigger automatic shutdown based on age
- No automatic remediation exists

**Recommendation:** Implement data age check (`millis_since_last_read()`) in `has_ups_data()` before reporting stale data.

---

## Performance & Memory Issues

### High: First Read Cycle Blocks Long

**Issue:** First USB HID read after boot is very slow.

**Symptom:** `ups_hid took a long time for an operation (1207 ms), max is 50 ms` on first read, then ~140 ms normally.

**Files:** `esphome-components/components/ups_hid/ups_hid.cpp:250-280` (read_data)

**Suspected cause:** 
- Protocol detection and report descriptor parsing
- Multiple report ID probing

**Impact:** Boot sequence is delayed. Loop task doesn't feed watchdog during this time.

**Status:** Documented in `ARBEITSSTAND.md:376` as "unkritisch, aber im Blick behalten" (uncritical but watch it).

**Risk:** If latency increases further (more report IDs added, slower device), watchdog timeout becomes real risk.

**Recommendation:**
- Measure and log read timing separately for each report ID
- Parallelize independent reads where possible
- Add timing budget to protocol (section 8 of `hid-robustheit.md`)

---

### High: Loop Task Can Block Beyond Watchdog Timeout

**Issue:** Read cycle can take >5 seconds (watchdog timeout) without protection.

**Files:** `esphome-components/components/ups_hid/ups_hid.cpp` (read_data with protocol_timeout: 15s)

**Problem:** 
- Each failed GET_REPORT waits up to 15 seconds
- Loop task is registered on watchdog with 5s timeout
- ESPHome only feeds watchdog between component update() calls, not during them
- Long read means 5s+ without watchdog feed → panic reboot

**Status:** Known issue; timing budget is open task (section 10.6 of `hid-robustheit.md`).

**Impact:** Single read failure can cause unplanned device restart. Happens during normal initialization.

**Recommendation:** 
- Implement per-report timeout (1s) instead of whole-cycle timeout (15s)
- Slice long operations into 50ms chunks to feed watchdog
- Monitor watchdog statistics as entity

---

### Medium: Device Count Query Can Deadlock Loop Task

**Issue:** Polling `usb_host_lib_info()` on Loop task can deadlock waiting for USB library mutex.

**Files:** `esphome-components/components/ups_hid/transport_esp32.cpp` (device_count access pattern)

**Root cause:** 
- `usb_host_lib_info()` takes internal `mux_lock` with `portMAX_DELAY`
- USB library can hold same lock for unbounded time during device state changes
- Loop task waiting on USB lock cannot feed watchdog
- After 5s, watchdog fires (PANIC=y) → restart, bypassing any staged recovery

**Status:** Fixed in `9382f2f` (moved to `usb_client_task`), but **outtake marked as only partial fix** — the underlying IDF issue remains.

**Impact:** Automatic recovery (stage 3-4) can trigger unexpected panic restarts.

**Recommendation:**
- Move all blocking IDF calls off loop task (confirmed fix)
- Verify watchdog is not involved in recovery path
- Consider disabling panic on watchdog timeout during recovery attempts

---

## Testing & Observability Gaps

### High: HID Report Descriptor Cannot Be Retrieved

**Issue:** Attempt to read HID report descriptor from device via `GET_DESCRIPTOR(0x22)` crashes the device. Two different crash modes observed, third attempt also crashed.

**Files:** 
- Spike branch `esphome-components/spike/hid-report-descriptor` (commits `936fba7`, `b7bd6d3`, `f0851fb`)
- Documentation: `docs/offene-punkte.md:495-526` (warnings section)

**Crashes observed:**
1. **Absturz 1:** Callback context and semaphore on stack, freed during timeout. USB assertion in `hcd_urb_dequeue()` → Fault - IllegalInstruction
2. **Absturz 2:** Context moved to heap, transfer not freed during timeout. Timeout after 1000ms, no descriptor. Device resets.
3. **Absturz 3:** MPS rounding + status logging added. Different crash (per PC/backtrace analysis), silent bootloader rollback.

**Current state:** Task 1 (retrieve descriptor) is **parked**. Alternative: use Linux host to read from `/sys/kernel/debug/hid/*/rdesc` (already done in `tools/collect-hid-rdesc.sh`).

**Impact:** 
- Cannot create device-specific fixture for regression testing
- HID coverage verification incomplete
- Fixture added via host kernel debugfs, less reliable than device-provided source

**Risk:** Fourth retry attempt not recommended without architectural review. Device is in production.

**Recommendation:** 
- Use Linux-side descriptor collection (already implemented)
- Only retry device-side collection if architectural review determines safety
- Document blockers and decision for future maintainers

---

### High: No Preserved Crash Logs

**Issue:** When device crashes and reboots via bootloader rollback, crash data is not preserved.

**Files:** `eaton-ellipse-eco.yaml:228-229` (comment: boot log disappears after restart)

**Problem:**
- Bootloader rollback (from `CONFIG_BOOTLOADER_APP_ROLLBACK_ENABLE=y`) silently reverts to old firmware
- No log of why the new firmware crashed
- Only indication is a silent failure: old firmware boots instead

**Evidence:** During HID descriptor retrieval, device crashed, rolled back, but `esphome upload` reported `OTA successful`. Two geräte restarts before issue was noticed.

**Status:** Crash handler exists but not enabled (`USE_ESP32_CRASH_HANDLER` in esphome config).

**Impact:** 
- Difficult to diagnose firmware bugs after OTA update
- Automatic recovery may trigger silent crashes that go unnoticed
- Debugging production issues requires manual log collection

**Recommendation:**
- Enable `USE_ESP32_CRASH_HANDLER` in `eaton-ellipse-eco.yaml`
- Export crash data as sensor entities
- Add "build timestamp" sensor to detect rollbacks

---

### Medium: Incomplete HID Coverage Verification

**Issue:** HID report descriptor coverage testing (tasks 4-9 of HID design cycle) blocked on task 1 (descriptor retrieval).

**Files:** `docs/offene-punkte.md:34-79`

**Status:** 
- Task 1: Parked (descriptor retrieval crashes)
- Tasks 2-3: Complete (parser and coverage checker tools)
- Tasks 4-9: Blocked awaiting task 1

**Outstanding:**
- Report `0x22` (`RemainingCapacityLimitSetting`) read path validation
- Full end-to-end coverage audit
- Upstream PR suitability of fixed protocols

**Impact:** Cannot guarantee all 94 HID usages are correctly translated to NUT variables and ESPHome entities.

**Recommendation:** Document decision on whether to:
1. Retry device-side descriptor retrieval after architectural review
2. Accept Linux-side collection as definitive source
3. Proceed without full verification (increased risk)

---

## Component & Upstream Issues

### High: Five Upstream Bugs in esphome-components Identified But Not Fixed

**Files:** `esphome-components/components/ups_hid/` and `esphome-components/components/nut_server/`

**Issues (from ARBEITSSTAND.md:416-437):**

1. **Include guard missing on `ups_status_led.h:5`**
   - `time/real_time_clock.h` included unconditionally but `time:` component not auto-loaded
   - Build fails without `time:` component
   - Fix: Guard with `USE_TIME`

2. **`get_string_descriptor()` resource ownership bug (transport_esp32.cpp:300)**
   - Same pattern as fixed `get_report_descriptor()`: context on stack, freed during timeout
   - Only doesn't crash because string descriptors are small and answer quickly
   - Race window rarely opens but is exploitable
   - Needs same fix as `get_report_descriptor()` (context to heap)

3. **Uninitialized pointer in ESP-IDF `enum.c:191-203`**
   - `get_next_free_dev_addr()` writes uninitialized `dev_hdl` to `usbh_dev_close()`
   - Triggered when device not properly closed
   - Belongs to IDF, not components

4. **Documentation gap: `usb_host_client_deregister()` return values**
   - Returns `ESP_ERR_INVALID_STATE` on error
   - Header doesn't document this return
   - Belongs to IDF

5. **API trap: timeout_ms field ignored**
   - Public field in transfer structure that does nothing
   - Loads to data leaks via hanging transfers
   - Belongs to IDF

**Status:** Documented in `ARBEITSSTAND.md`, not yet pushed to upstream. Five commits on `fix/platform-guards-and-socket-namespace` branch (9 commits total, not pushed).

**Recommendation:**
- Coordinate with upstream before PR submission (Claude bot identity issue for GitHub)
- Priority order: #1 (blocker for builds), #2 (memory safety), #3-5 (IDF issues)

---

## Test Coverage & Known Issues

### High: Multiple Open Tasks on HID Coverage Testing

**Issue:** HID deckungsabgleich (coverage matching) has 12 planned tasks; several blocked or pending verification.

**Files:** `docs/offene-punkte.md` and `docs/superpowers/plans/2026-08-21-hid-deckungsabgleich.md`

**Blocked:**
- Tasks 4-9 depend on Task 1 (descriptor retrieval — parked)
- Task 8b (Report 0x22 read test) — blocked on vorbedingung check
- Task 9 (closure) — depends on 8b

**Pending:**
- M1-M3 measurements (hardware validation) — described in `docs/offene-punkte.md:41-66`
- Bundled device test pass (must not reboot device per-task)
- Geräteverifikation of all coverage changes

**Impact:** 
- Cannot prove all UPS data reaches monitoring systems
- Recovery stages 3-4 remain disabled until M1-M3 pass
- Production device may have undetected data gaps

**Recommendation:** Schedule hardware validation session to complete M1-M3 and bundled device tests.

---

## Known Workarounds & Workarounds

### Medium: NUT Client Retry Workaround

**Issue:** NUT server occasionally drops connections without explanation (see "Unexplained Client Disconnections" above).

**Workaround:** `tools/nut-vars.py` retries up to 3 times on login failure.

**Files:** `tools/nut-vars.py` (retry loop)

**Limitation:** Workaround does not fix root cause; it merely masks the symptom. External clients (e.g., `upsmon` from NUT upstream) do not have this retry logic.

**Recommendation:** Find and fix root cause instead of relying on workarounds.

---

### Medium: Generic HID Protocol Fallback Explicitly Disabled

**Issue:** Generic HID protocol causes watchdog timeout on Eaton devices.

**Current state:** Deliberately blocked at protocol factory level (`eaton-ellipse-eco.yaml:66-67`) to prevent fallback.

**Files:** `eaton-ellipse-eco.yaml:66-67` (warning comment)

**Risk:** If Eaton-specific protocol detection fails, component defaults to Generic HID, which hangs.

**Mitigation:** Recovery stage 1 now holds "last successful protocol" instead of re-running factory. But if protocol object is corrupted, fallback can still occur.

**Recommendation:** Add explicit protocol registry check so Generic fallback is impossible.

---

## Technical Debt

### Medium: Magic Numbers in Recovery Timeouts

**Issue:** Recovery stages use hardcoded timeouts without clear justification.

**Files:** `esphome-components/components/ups_hid/` (constants and sleeps throughout)

**Examples:**
- 30s before stage 1 triggers (should be `3 × update_interval`)
- 90s before stage 2 triggers
- 2s timeout for stage 3 port cycle
- 10s timeout for NEW_DEV after power ON

**Status:** Some documented in `docs/hid-robustheit.md:5`, others not.

**Recommendation:** 
- Centralize all timing constants
- Document rationale for each value
- Make configurable or at least clearly marked as tunable

---

### Medium: Dead Code and Marked-Up Functions

**Issue:** Several functions marked for future removal are still compiled in.

**Files:**
- `esphome-components/components/ups_hid/ups_hid.cpp:80-84` (protocol reset with no-op cleanup)
- `esphome-components/components/ups_hid/protocol_eaton.cpp:1523` (TODO for shutdown countdown)
- `esphome-components/components/ups_hid/protocol_eaton.cpp:603` (commented-out `remaining_capacity_limit`)

**Status:** Documented in code but not removed.

**Recommendation:** 
- Decide keep-or-delete for each marked function
- Remove if not needed (simpler to re-add later if needed)
- Document rationale if keeping

---

### Medium: Configuration Defaults May Be Wrong

**Issue:** Several ESPHome configuration values have unclear defaults or no documented source.

**Files:** `eaton-ellipse-eco.yaml` (whole file)

**Examples:**
- `usb_recovery: false` — enabled by default after M1-M3 validation
- Abschaltschwelle (battery charge low) — 20% (settable via entity)
- NUT server auth type — `digest` (not the default `basic`)

**Recommendation:** 
- Document each default with rationale
- Add comments linking to upstream configuration docs
- Audit for drift from upstream examples

---

## Risk Summary

**Critical (blocks production):**
1. Live WiFi/OTA credentials pushed to GitHub via docs (immediate: rotate, scrub, purge history)
2. Art II USB disconnect without recovery (needs M1-M3 validation)
3. Resource leaks in transfer handling (needs monitoring)
4. NUT data staleness not checked (needs implementation)

**High (impacts reliability):**
1. Hanging EP0 transfers (known upstream issue, unresolvable without timeout)
2. Resource cleanup race conditions (partially fixed)
3. First-read cycle too slow (performance, not functional)
4. Crash logs not preserved (observability)
5. Client connection drops (root cause unknown)

**Medium (workarounds exist):**
1. HID descriptor retrieval crashes (use Linux-side collection)
2. HID coverage testing incomplete (blocked on descriptor)
3. Magic numbers & dead code (technical debt)
4. Recovery stages disabled pending validation (acceptable while testing)

---

*Concerns audit: 2026-08-23*
