# Coding Conventions

**Analysis Date:** 2026-08-23

## Naming Patterns

**Files:**
- C++ headers: `component_name.h` (e.g., `ups_hid.h`, `protocol_eaton.h`)
- C++ source: `component_name.cpp`
- YAML configs: `kebab-case.yaml` (e.g., `eaton-ellipse-eco.yaml`, `nut-ups-hid.yaml`)
- Shell scripts: `kebab-case.sh` (e.g., `build.sh`, `upload.sh`)
- Python scripts: `snake_case.py` (e.g., `hid_coverage.py`, `split_args_test.sh`)

**C++ Classes:**
- PascalCase with descriptive names (e.g., `UpsHidComponent`, `EatonProtocol`, `UpsProtocolBase`, `IUsbTransport`)
- Base/interface classes often use suffix convention: `Protocol*`, `Component`, `*Base`
- Sensor wrapper classes: `UpsHidSensor`, `UpsHidBinarySensor`

**C++ Member Variables:**
- Private members: `snake_case_` with trailing underscore (e.g., `active_protocol_`, `protocol_timeout_ms_`, `ups_data_`, `data_mutex_`)
- Prefix indicates type hints: `*_ms` for milliseconds, `*_id` for identifiers
- Boolean flags: `*_enabled_`, `*_done_`, `*_armed_`, `*_connected_`
- Atomic types wrapped with `std::atomic<>` and explicitly named (e.g., `std::atomic<uint32_t> last_successful_read_`)

**C++ Methods:**
- Function names: `snake_case` (e.g., `initialize_transport()`, `read_ups_data()`, `detect_protocol()`)
- ESPHome lifecycle: `setup()`, `update()`, `dump_config()`, `get_setup_priority()`
- Getters: `get_*()` or bare name (e.g., `get_protocol_name()`, `is_connected()`, `is_online()`)
- Setters: `set_*()` (e.g., `set_simulation_mode()`, `set_protocol_timeout()`)
- Checks: `*_due()`, `*_exhausted()`, `*_fresh()` (e.g., `recovery_stage_due()`, `detect_exhausted()`, `ups_data_fresh()`)
- Internal/private helpers: prefixed `_` (e.g., `loop_budget_slot_()`, `loop_budget_rest_ms_()`)

**C++ Constants:**
- Global constants: `UPPER_SNAKE_CASE` (e.g., `RECOVERY_STAGE_COUNT`, `REBOOT_BUDGET_MAGIC`)
- Static const members: `UPPER_SNAKE_CASE` (e.g., `PRESENT_STATUS_REPORT_ID`, `FAST_POLL_INTERVAL_MS`)
- Report IDs: `*_REPORT_ID` (e.g., `BATTERY_RUNTIME_REPORT_ID`, `BEEPER_STATUS_REPORT_ID`)

**Logging:**
- Log tag per component: `static const char *const TAG = "component_name"` at namespace level (e.g., `TAG = "ups_hid"`)
- All logging through `ESP_LOG*` macros with TAG: `ESP_LOGD(TAG, ...)`, `ESP_LOGE(TAG, ...)`, `ESP_LOGCONFIG(TAG, ...)`
- Message placeholders in `log_messages::` namespace (e.g., `log_messages::SETTING_UP`, `log_messages::PROTOCOL_DETECTED`)

**Variables/Enums:**
- Enum classes: `PascalCase` (e.g., `RecoveryStage`, `DeviceInfo::DetectedProtocol`)
- Enum values: `UPPER_SNAKE_CASE` (e.g., `RecoveryStage::REDETECT_PROTOCOL`, `RecoveryStage::REBOOT`)
- Struct names: `PascalCase` (e.g., `RecoveryPolicy`, `RecoveryState`, `RebootBudget`)
- Struct members: `snake_case_` (e.g., `cooldown_ms`, `max_attempts`, `last_attempt_ms`)

**YAML Configuration:**
- Top-level blocks: lowercase (e.g., `esphome:`, `esp32:`, `wifi:`, `logger:`, `ups_hid:`, `nut_server:`)
- Substitution variables: `snake_case` (e.g., `device_name`, `friendly_name`)
- Secret placeholders: `!secret variable_name` using snake_case
- Config IDs: `snake_case` (e.g., `id: my_ups`, `ups_hid_id: ups_monitor`, `light_id: ups_status_led_hw`)

## Code Style

**Formatting:**
- No centralized formatter configuration (no `.clang-format`, `.prettier`, `black` config present)
- Indentation: 2 spaces in YAML, 2 spaces in shell scripts
- C++: Google-style indentation (2-space for blocks, 4-space for methods)
- Line breaks: No enforced limit visible, but long lines in comments suggest ~100-120 character practical limit

**Linting:**
- No static analysis configuration files present (no `.eslintrc`, `.clang-tidy`, `pylintrc`)
- Tests include sanitizers: UBSan (undefined behavior), Address Sanitizer checks in compile steps
- Python tests use basic type checking and error handling

**Include Organization (C++):**
- Header guards: `#pragma once` (no traditional `#ifndef` guards)
- System includes: `<cstdint>`, `<string>`, `<vector>`, `<mutex>`, `<memory>`, etc.
- Third-party: `<freertos/...>`, `<driver/gpio.h>`, `<esp_*.h>`
- ESPHome core: `"esphome/core/component.h"`, `"esphome/core/log.h"`, etc.
- Local component: `"ups_hid.h"`, `"protocol_factory.h"`, etc.
- Order: System → Third-party → ESPHome → Local
- Conditional includes: `#ifdef USE_SENSOR`, `#ifdef USE_ESP32`, etc.

**String and Type Handling:**
- Namespace-qualified literals: `std::string`, `std::vector<uint8_t>`, `std::unique_ptr<>`
- Byte arrays: `std::vector<uint8_t>` (e.g., in protocol data exchange)
- Atomic operations: `std::atomic<T>` with explicit memory ordering (e.g., `.load(std::memory_order_relaxed)`)
- Thread safety: `std::lock_guard<std::mutex>` for critical sections

## Error Handling

**Patterns:**
- Return `bool` for success/failure (e.g., `bool initialize()`, `bool detect()`)
- Return `esp_err_t` for low-level USB operations (e.g., `esp_err_t hid_get_report(...)`)
- Logging on error: Always use `ESP_LOGE(TAG, "message")` with context
- Status tracking: Separate counters for different failure types (e.g., `detect_failures_`, `read_failures_`)
- Recovery stages: Escalating strategies (REDETECT_PROTOCOL → REOPEN_DEVICE → PORT_POWER_CYCLE → REBOOT)
- Error rate limiting: Suppress log spam with `ErrorRateLimit` struct (RATE_LIMIT_MS, MAX_BURST)

**Failure Accounting:**
- Separate tracking for detection vs. read failures (not mixed into one counter)
- Timestamps: `*_since_ms` marks start of failure series
- Series duration: Tracked separately from counts for diagnostics
- Total attempts: Preserved across recoveries for historical analysis

## Logging

**Framework:** ESPHome logging system with `ESP_LOG*` macros

**Patterns:**
- `ESP_LOGD(TAG, "message")` for debug (polling, detailed protocol handshake)
- `ESP_LOGE(TAG, "message")` for errors (failures, timeouts)
- `ESP_LOGI(TAG, "message")` for info (startup, protocol detected)
- `ESP_LOGCONFIG(TAG, "message")` for configuration (setup_priority, dump_config)
- All debug output includes unit context: `%u ms`, `%u cycles`, `%u attempts`

**Special Logging Rules:**
- **No logging in static initialization**: Tests verify this (`static_init_no_logging_test.sh`)
- Constructor bodies must not call `ESP_LOG*`
- File-level anonymous namespace constructors checked at compile time
- Logging only safe after `App.setup()` completes

## Comments

**When to Comment:**
- Complex algorithms (e.g., recovery stage escalation logic, bit-field unpacking)
- Non-obvious design decisions (e.g., why struct fields aren't cleared on error)
- German language preferred for detailed explanations (especially in `esphome-components/`)
- English acceptable for shorter inline notes

**JSDoc/Doxygen:**
- Used sparingly; `@brief` in class headers (e.g., protocol implementations)
- Method documentation in headers for public interfaces
- Parameter documentation: in header comments, not always in body

**Comment Style:**
- Line comments: `// Single line`
- Block comments: `/* Multi-line\n * explanations */`
- Section dividers: `// ==================== Section Name ====================`
- Comments often in German with substantial technical detail

## Function Design

**Size:** 
- Small methods preferred (typically 10-50 lines)
- Recovery functions and recovery_stage_* methods exception: 20-100 lines for clarity
- Helper methods extracted into private functions

**Parameters:**
- Pass by const reference for large types: `const std::string &protocol`
- Pass by value for small types: `uint32_t timeout_ms`
- Output via non-const reference: `std::string& result`
- Thread-safe access: Methods lock `std::mutex` internally
- No mutable global state outside of member variables

**Return Values:**
- `bool` for success/failure of operations
- `uint32_t` for time/counts/IDs
- `std::string` for names, descriptions
- `esp_err_t` for low-level USB operations (returning ESP_OK, ESP_FAIL, etc.)

## Module Design

**Exports:**
- Public header `ups_hid.h` defines main component interface
- Separate headers per subsystem: `protocol_*.h`, `sensor_*.h`, `transport_*.h`
- Forward declarations to minimize include dependencies
- Conditional exports via `#ifdef USE_SENSOR`, `#ifdef USE_NUMBER`

**Barrel Files:**
- None used; explicit includes per subsystem

**Component Interface:**
- ESPHome component registration in YAML
- Platform-specific sensor registration (`register_sensor()`, `register_binary_sensor()`, `register_text_sensor()`)
- Protocol access via `get_active_protocol()` for control buttons

## YAML Conventions

**Substitutions:**
- Device-identifying vars at top: `device_name`, `friendly_name`
- Configuration values: `fallback_nominal_voltage: 230V` for defaults
- Repeated strings: Not used for sensor platform names (prefer inline)

**Secret References:**
- Stored as `!secret key_name` in config
- Expected env vars: `nut_ups_hid__api_key`, `eaton_ups_ota_password`, `wifi_ssid`, `wifi_password`
- Naming: `component__variable` (double underscore separator)

**Comments in YAML:**
- Explain non-obvious settings (e.g., why logger level must be DEBUG)
- Note hardware requirements (e.g., USB pin conflicts)
- Link to documentation: `docs/hid-robustheit.md`
- Language: German for technical detail, English section headers OK

**Configuration Patterns:**
- ESP32 variant specification: Explicit `variant: esp32s3`, `flash_size: 16MB`
- External components via `external_components` with local path reference
- Component IDs: Used for cross-references (e.g., `ups_hid_id: my_ups`)
- Grouped sensor definitions under single platform block

## Shell Script Conventions

**Shebang:**
- `#!/usr/bin/env bash` (portable across systems)

**Error Handling:**
- `set -euo pipefail` (fail fast on errors, undefined vars, pipe failures)
- Explicit error messages to stderr: `>&2`
- Exit codes: 0 success, 1 logic failure, 2 usage error

**Script Structure:**
- Usage/help function first
- Variable definitions next
- Main logic after setup
- Cleanup traps for temporary resources

**Docker Integration:**
- Wrapper scripts use Docker for containerized builds (`build.sh` pattern)
- Container naming: `esphome-${cmd}-$$` for process-specific cleanup
- Signal handling: `trap cleanup EXIT INT TERM`
- No `exec docker run` (allows proper signal handling)

**Naming/Style:**
- Variables: `UPPER_CASE` for constants, `lowercase` for locals
- Functions: `snake_case`
- Comments in German

## Documentation Language

**Overall Language:** German (Deutsch)

- Commit messages: German (e.g., `feat: diagnose-entities verdrahten`, `docs: hid-robustheit ablegen`)
- Code comments: German for substantial explanations; English for short notes
- README/docs: German-language documentation (`docs/hid-robustheit.md` etc.)
- Issue tracking: German language in comments

**Commit Message Format:**
- Pattern: `<type>: <german description>`
- Types: `feat`, `fix`, `docs`, `test`, `refactor`, `style`
- Lowercase after type prefix
- No period at end
- Example: `feat: usb_recovery in der eaton-konfiguration benennen`

---

*Convention analysis: 2026-08-23*
