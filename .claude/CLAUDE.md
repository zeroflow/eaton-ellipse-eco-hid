<!-- GSD:project-start source:PROJECT.md -->

## Project

**eaton-ellipse-eco-hid — funktionaler Fork für Eaton-USVs**

Ein gepflegter Fork von `esphome-components`, der Eaton-USVs per USB-HID ausliest und ihre
Messwerte über einen eingebetteten NUT-Server im Netz bereitstellt — dazu die ESPHome-Firmware
für die Zielhardware (Waveshare ESP32-S3-ETH mit PoE) und die Grundlagenarbeit am
HID-Report-Deskriptor. Der Durchstich am eigenen Gerät (Eaton Ellipse ECO 1200) ist gelungen;
dieser Meilenstein macht daraus etwas, auf das sich Produktivinfrastruktur verlassen kann,
gibt die tragfähigen Teile an Upstream zurück und hinterlässt einen begehbaren Weg für andere
USV-Modelle.

**Core Value:** Die USV-Daten stehen dauerhaft und ohne manuelles Zutun im Netz — ein Aussetzer darf passieren,
ein Hänger bis zum Neustart oder Umstecken nicht.

### Constraints

- **Hardware**: Der USB-Root-Port des Waveshare ESP32-S3-ETH ist nicht stromlos schaltbar (M1 durchgefallen, VBUS konstant 4,8 V) — jede Erholung, die einen echten VBUS-Abfall braucht, ist auf dieser Hardware unmöglich
- **Betrieb**: Ein einziges produktives Gerät, drei abhängige Verbraucher — Experimente am laufenden Gerät sind teuer, Änderungen gehen per OTA
- **Dependencies**: Der Code liegt in einem separaten, hier gitignoreten Repo (`esphome-components/`) — Planung und Commits müssen beide Repos sauber auseinanderhalten
- **Compatibility**: ESPHome 2026.8.0 auf ESP-IDF 5.5.5; ohne die Build-Fixes kompiliert der Upstream-Stand gar nicht durch
- **Upstream**: `bullshit/esphome-components` hat bereits eigene offene PRs — Doppeleinreichungen sind zu vermeiden
- **Beobachtbarkeit**: Nur ein Kanal (HA-Diagnose-Entities); alles, was nicht als Entity sichtbar ist, ist im Fehlerfall verloren

<!-- GSD:project-end -->

<!-- GSD:stack-start source:codebase/STACK.md -->

## Technology Stack

## Languages

- YAML (ESPHome) - All device firmware configurations
- C++ - Custom ESPHome components (`esphome-components/components/ups_hid/`, `nut_server/`, `ups_status_led/`)
- Python 3 - Build and test tooling, HID parsing utilities

## Runtime

- ESP-IDF (Espressif IoT Development Framework) v5.5.5 - Primary framework for ESP32-S3
- ESPHome 2026.8.0 - Firmware orchestration and build system
- Arduino framework - Available but ESP-IDF used for this project
- ESPHome (Docker-containerized)

## Frameworks

- ESPHome 2026.8.0 - Device firmware framework and native API
- ESP-IDF 5.5.5 - Low-level hardware abstraction and USB HID stack
- PlatformIO (via ESPHome) - Build toolchain for compilation and linking
- pytest 7.4.0+ - Configuration validation and integration testing
- pytest-html 3.2.0 - Test reporting
- pytest-xdist 3.3.0 - Parallel test execution
- Docker - Containerized ESPHome builds (see `build.sh`)
- Bash scripting - Build orchestration (`build.sh`, `upload.sh`)

## Key Dependencies

- Custom `ups_hid` component - Handles USB HID communication with Eaton UPS devices, protocol negotiation (Eaton/APC/CyberPower/Generic)
- Custom `nut_server` component - NUT protocol server for network-based UPS monitoring
- Custom `ups_status_led` component - WS2812 RGB LED status indication with time-based night mode
- pyyaml 6.0+ - YAML parsing (ESPHome and test fixtures)
- openssl (system) - Encryption key generation for API tokens (manual: `openssl rand -base64 32`)

## Configuration

- `secrets.yaml` - Encrypted credentials and API keys (not version-controlled)
- `eaton-ellipse-eco.yaml` - Primary Ethernet-only Waveshare ESP32-S3-ETH + Eaton UPS configuration
- `nut-ups-hid.yaml` - Alternative WiFi-based configuration
- `.esphome/` - ESPHome configuration cache (generated, not committed)
- `.esphome-cache/` - PlatformIO and ESP-IDF framework caches (generated, not committed)
- `.platformio/` - PlatformIO integration directory (present but minimal)

## Platform Requirements

- Docker (for containerized ESPHome builds)
- Python 3.10+ (for test scripts and HID parsing tools)
- Bash shell (for build.sh and upload.sh orchestration)
- USB device access (for OTA updates and device logs via serial)
- Network access (for OTA, mDNS discovery, SNTP)
- Target: ESP32-S3 with USB Host capability
- External: Eaton Ellipse ECO 1200 UPS (USB HID device)
- Optional: W5500 Ethernet module (SPI) for eaton-ellipse-eco.yaml
- Optional: PoE power module for Waveshare board
- Deployment target: ESP32-S3 running ESPHome 2026.8.0 firmware
- OTA update surface: ESPHome native OTA protocol (HTTPS with password)
- Integration target: Home Assistant (native API) or NUT clients (port 3493)

## Dependency Constraints

- ESPHome: Pinned to 2026.8.0 in `build.sh` (overridable via `ESPHOME_VERSION` env var)
- ESP-IDF: Locked by ESPHome version (currently 5.5.5)
- Custom components: Branch-pinned at `fix/platform-guards-and-socket-namespace` (see README.md)
- Platform guards for proper architecture detection in custom components
- Namespace resolution for NUT server socket implementation
- Entity setter compatibility (removed in later ESPHome versions)
- Eaton/MGE protocol support (vendor ID 0x0463)

<!-- GSD:stack-end -->

<!-- GSD:conventions-start source:CONVENTIONS.md -->

## Conventions

## Naming Patterns

- C++ headers: `component_name.h` (e.g., `ups_hid.h`, `protocol_eaton.h`)
- C++ source: `component_name.cpp`
- YAML configs: `kebab-case.yaml` (e.g., `eaton-ellipse-eco.yaml`, `nut-ups-hid.yaml`)
- Shell scripts: `kebab-case.sh` (e.g., `build.sh`, `upload.sh`)
- Python scripts: `snake_case.py` (e.g., `hid_coverage.py`, `split_args_test.sh`)
- PascalCase with descriptive names (e.g., `UpsHidComponent`, `EatonProtocol`, `UpsProtocolBase`, `IUsbTransport`)
- Base/interface classes often use suffix convention: `Protocol*`, `Component`, `*Base`
- Sensor wrapper classes: `UpsHidSensor`, `UpsHidBinarySensor`
- Private members: `snake_case_` with trailing underscore (e.g., `active_protocol_`, `protocol_timeout_ms_`, `ups_data_`, `data_mutex_`)
- Prefix indicates type hints: `*_ms` for milliseconds, `*_id` for identifiers
- Boolean flags: `*_enabled_`, `*_done_`, `*_armed_`, `*_connected_`
- Atomic types wrapped with `std::atomic<>` and explicitly named (e.g., `std::atomic<uint32_t> last_successful_read_`)
- Function names: `snake_case` (e.g., `initialize_transport()`, `read_ups_data()`, `detect_protocol()`)
- ESPHome lifecycle: `setup()`, `update()`, `dump_config()`, `get_setup_priority()`
- Getters: `get_*()` or bare name (e.g., `get_protocol_name()`, `is_connected()`, `is_online()`)
- Setters: `set_*()` (e.g., `set_simulation_mode()`, `set_protocol_timeout()`)
- Checks: `*_due()`, `*_exhausted()`, `*_fresh()` (e.g., `recovery_stage_due()`, `detect_exhausted()`, `ups_data_fresh()`)
- Internal/private helpers: prefixed `_` (e.g., `loop_budget_slot_()`, `loop_budget_rest_ms_()`)
- Global constants: `UPPER_SNAKE_CASE` (e.g., `RECOVERY_STAGE_COUNT`, `REBOOT_BUDGET_MAGIC`)
- Static const members: `UPPER_SNAKE_CASE` (e.g., `PRESENT_STATUS_REPORT_ID`, `FAST_POLL_INTERVAL_MS`)
- Report IDs: `*_REPORT_ID` (e.g., `BATTERY_RUNTIME_REPORT_ID`, `BEEPER_STATUS_REPORT_ID`)
- Log tag per component: `static const char *const TAG = "component_name"` at namespace level (e.g., `TAG = "ups_hid"`)
- All logging through `ESP_LOG*` macros with TAG: `ESP_LOGD(TAG, ...)`, `ESP_LOGE(TAG, ...)`, `ESP_LOGCONFIG(TAG, ...)`
- Message placeholders in `log_messages::` namespace (e.g., `log_messages::SETTING_UP`, `log_messages::PROTOCOL_DETECTED`)
- Enum classes: `PascalCase` (e.g., `RecoveryStage`, `DeviceInfo::DetectedProtocol`)
- Enum values: `UPPER_SNAKE_CASE` (e.g., `RecoveryStage::REDETECT_PROTOCOL`, `RecoveryStage::REBOOT`)
- Struct names: `PascalCase` (e.g., `RecoveryPolicy`, `RecoveryState`, `RebootBudget`)
- Struct members: `snake_case_` (e.g., `cooldown_ms`, `max_attempts`, `last_attempt_ms`)
- Top-level blocks: lowercase (e.g., `esphome:`, `esp32:`, `wifi:`, `logger:`, `ups_hid:`, `nut_server:`)
- Substitution variables: `snake_case` (e.g., `device_name`, `friendly_name`)
- Secret placeholders: `!secret variable_name` using snake_case
- Config IDs: `snake_case` (e.g., `id: my_ups`, `ups_hid_id: ups_monitor`, `light_id: ups_status_led_hw`)

## Code Style

- No centralized formatter configuration (no `.clang-format`, `.prettier`, `black` config present)
- Indentation: 2 spaces in YAML, 2 spaces in shell scripts
- C++: Google-style indentation (2-space for blocks, 4-space for methods)
- Line breaks: No enforced limit visible, but long lines in comments suggest ~100-120 character practical limit
- No static analysis configuration files present (no `.eslintrc`, `.clang-tidy`, `pylintrc`)
- Tests include sanitizers: UBSan (undefined behavior), Address Sanitizer checks in compile steps
- Python tests use basic type checking and error handling
- Header guards: `#pragma once` (no traditional `#ifndef` guards)
- System includes: `<cstdint>`, `<string>`, `<vector>`, `<mutex>`, `<memory>`, etc.
- Third-party: `<freertos/...>`, `<driver/gpio.h>`, `<esp_*.h>`
- ESPHome core: `"esphome/core/component.h"`, `"esphome/core/log.h"`, etc.
- Local component: `"ups_hid.h"`, `"protocol_factory.h"`, etc.
- Order: System → Third-party → ESPHome → Local
- Conditional includes: `#ifdef USE_SENSOR`, `#ifdef USE_ESP32`, etc.
- Namespace-qualified literals: `std::string`, `std::vector<uint8_t>`, `std::unique_ptr<>`
- Byte arrays: `std::vector<uint8_t>` (e.g., in protocol data exchange)
- Atomic operations: `std::atomic<T>` with explicit memory ordering (e.g., `.load(std::memory_order_relaxed)`)
- Thread safety: `std::lock_guard<std::mutex>` for critical sections

## Error Handling

- Return `bool` for success/failure (e.g., `bool initialize()`, `bool detect()`)
- Return `esp_err_t` for low-level USB operations (e.g., `esp_err_t hid_get_report(...)`)
- Logging on error: Always use `ESP_LOGE(TAG, "message")` with context
- Status tracking: Separate counters for different failure types (e.g., `detect_failures_`, `read_failures_`)
- Recovery stages: Escalating strategies (REDETECT_PROTOCOL → REOPEN_DEVICE → PORT_POWER_CYCLE → REBOOT)
- Error rate limiting: Suppress log spam with `ErrorRateLimit` struct (RATE_LIMIT_MS, MAX_BURST)
- Separate tracking for detection vs. read failures (not mixed into one counter)
- Timestamps: `*_since_ms` marks start of failure series
- Series duration: Tracked separately from counts for diagnostics
- Total attempts: Preserved across recoveries for historical analysis

## Logging

- `ESP_LOGD(TAG, "message")` for debug (polling, detailed protocol handshake)
- `ESP_LOGE(TAG, "message")` for errors (failures, timeouts)
- `ESP_LOGI(TAG, "message")` for info (startup, protocol detected)
- `ESP_LOGCONFIG(TAG, "message")` for configuration (setup_priority, dump_config)
- All debug output includes unit context: `%u ms`, `%u cycles`, `%u attempts`
- **No logging in static initialization**: Tests verify this (`static_init_no_logging_test.sh`)
- Constructor bodies must not call `ESP_LOG*`
- File-level anonymous namespace constructors checked at compile time
- Logging only safe after `App.setup()` completes

## Comments

- Complex algorithms (e.g., recovery stage escalation logic, bit-field unpacking)
- Non-obvious design decisions (e.g., why struct fields aren't cleared on error)
- German language preferred for detailed explanations (especially in `esphome-components/`)
- English acceptable for shorter inline notes
- Used sparingly; `@brief` in class headers (e.g., protocol implementations)
- Method documentation in headers for public interfaces
- Parameter documentation: in header comments, not always in body
- Line comments: `// Single line`
- Block comments: `/* Multi-line\n * explanations */`
- Section dividers: `// ==================== Section Name ====================`
- Comments often in German with substantial technical detail

## Function Design

- Small methods preferred (typically 10-50 lines)
- Recovery functions and recovery_stage_* methods exception: 20-100 lines for clarity
- Helper methods extracted into private functions
- Pass by const reference for large types: `const std::string &protocol`
- Pass by value for small types: `uint32_t timeout_ms`
- Output via non-const reference: `std::string& result`
- Thread-safe access: Methods lock `std::mutex` internally
- No mutable global state outside of member variables
- `bool` for success/failure of operations
- `uint32_t` for time/counts/IDs
- `std::string` for names, descriptions
- `esp_err_t` for low-level USB operations (returning ESP_OK, ESP_FAIL, etc.)

## Module Design

- Public header `ups_hid.h` defines main component interface
- Separate headers per subsystem: `protocol_*.h`, `sensor_*.h`, `transport_*.h`
- Forward declarations to minimize include dependencies
- Conditional exports via `#ifdef USE_SENSOR`, `#ifdef USE_NUMBER`
- None used; explicit includes per subsystem
- ESPHome component registration in YAML
- Platform-specific sensor registration (`register_sensor()`, `register_binary_sensor()`, `register_text_sensor()`)
- Protocol access via `get_active_protocol()` for control buttons

## YAML Conventions

- Device-identifying vars at top: `device_name`, `friendly_name`
- Configuration values: `fallback_nominal_voltage: 230V` for defaults
- Repeated strings: Not used for sensor platform names (prefer inline)
- Stored as `!secret key_name` in config
- Expected env vars: `nut_ups_hid__api_key`, `eaton_ups_ota_password`, `wifi_ssid`, `wifi_password`
- Naming: `component__variable` (double underscore separator)
- Explain non-obvious settings (e.g., why logger level must be DEBUG)
- Note hardware requirements (e.g., USB pin conflicts)
- Link to documentation: `docs/hid-robustheit.md`
- Language: German for technical detail, English section headers OK
- ESP32 variant specification: Explicit `variant: esp32s3`, `flash_size: 16MB`
- External components via `external_components` with local path reference
- Component IDs: Used for cross-references (e.g., `ups_hid_id: my_ups`)
- Grouped sensor definitions under single platform block

## Shell Script Conventions

- `#!/usr/bin/env bash` (portable across systems)
- `set -euo pipefail` (fail fast on errors, undefined vars, pipe failures)
- Explicit error messages to stderr: `>&2`
- Exit codes: 0 success, 1 logic failure, 2 usage error
- Usage/help function first
- Variable definitions next
- Main logic after setup
- Cleanup traps for temporary resources
- Wrapper scripts use Docker for containerized builds (`build.sh` pattern)
- Container naming: `esphome-${cmd}-$$` for process-specific cleanup
- Signal handling: `trap cleanup EXIT INT TERM`
- No `exec docker run` (allows proper signal handling)
- Variables: `UPPER_CASE` for constants, `lowercase` for locals
- Functions: `snake_case`
- Comments in German

## Documentation Language

- Commit messages: German (e.g., `feat: diagnose-entities verdrahten`, `docs: hid-robustheit ablegen`)
- Code comments: German for substantial explanations; English for short notes
- README/docs: German-language documentation (`docs/hid-robustheit.md` etc.)
- Issue tracking: German language in comments
- Pattern: `<type>: <german description>`
- Types: `feat`, `fix`, `docs`, `test`, `refactor`, `style`
- Lowercase after type prefix
- No period at end
- Example: `feat: usb_recovery in der eaton-konfiguration benennen`

<!-- GSD:conventions-end -->

<!-- GSD:architecture-start source:ARCHITECTURE.md -->

## Architecture

## System Overview

```text

```

## Component Responsibilities

| Component | Responsibility | File |
|-----------|----------------|------|
| ups_hid | USB HID communication, protocol detection, data parsing | `esphome-components/components/ups_hid/ups_hid.h/.cpp` |
| nut_server | Network UPS Tools (NUT) protocol server, client management | `esphome-components/components/nut_server/nut_server.h/.cpp` |
| ups_status_led | RGB LED pattern control based on UPS state | `esphome-components/components/ups_status_led/ups_status_led.h/.cpp` |
| Protocol Layer | Device-specific HID parsing (Eaton, APC, CyberPower, Generic) | `esphome-components/components/ups_hid/protocol_*.h/.cpp` |
| Transport Layer | USB I/O abstraction and recovery mechanism | `esphome-components/components/ups_hid/transport_*.h/.cpp` |

## Pattern Overview

- **Separation of Concerns:** USB transport, protocol parsing, sensor mapping, and network serving are independent layers
- **Extensibility:** New protocols can be added via the ProtocolFactory without modifying existing code
- **Resilience:** 4-stage USB recovery mechanism (protocol redetect → device reopen → port power cycle → reboot)
- **Asynchronous Communication:** NUT server runs in separate FreeRTOS task; USB recovery stages managed across polling cycles
- **Data Thread Safety:** Mutex-protected access to shared UPS data structure

## Layers

- Purpose: ESPHome YAML entry points that instantiate and wire components
- Location: `eaton-ellipse-eco.yaml`, `nut-ups-hid.yaml`
- Contains: Device definitions, sensor/binary_sensor/text_sensor entities, button/number controls
- Depends on: Component implementations via external_components
- Used by: Home Assistant integration via ESPHome API
- Purpose: Coordinate the three main components and manage data flow
- Location: `ups_hid` component (update/loop cycle)
- Contains: Main polling loop, sensor update dispatch, recovery evaluation
- Depends on: Protocol and Transport layers
- Used by: ESPHome's polling mechanism
- Purpose: Device-specific HID report parsing and command execution
- Location: `esphome-components/components/ups_hid/protocol_*.h/.cpp`
- Contains: Eaton, APC, CyberPower, Generic HID protocol implementations
- Depends on: Transport layer (hid_get_report, hid_set_report)
- Used by: ups_hid component for data reading and control commands
- Purpose: Abstract USB HID I/O and manage recovery from USB failures
- Location: `esphome-components/components/ups_hid/transport_*.h/.cpp`
- Contains: USB host initialization, HID communication, recovery state machines
- Depends on: ESP32 USB host stack (esp-idf)
- Used by: Protocol layer, ups_hid component for recovery coordination
- Purpose: Unified representation of UPS data from all protocols
- Location: `esphome-components/components/ups_hid/data_*.h`
- Contains: UpsCompositeData with battery, power, device, test, config sub-structures
- Depends on: Nothing (pure data structures)
- Used by: Protocol layer (write), ups_hid component (read), sensor mappers (read)
- Purpose: Map UPS data to ESPHome sensor/binary_sensor/text_sensor entities
- Location: `esphome-components/components/ups_hid/sensor*.py`, `binary_sensor.py`, `text_sensor.py`
- Contains: Python platform definitions that create sensor entities from component data
- Depends on: ups_hid component data getters
- Used by: ESPHome entity registry, Home Assistant
- Purpose: Provide Network UPS Tools protocol interface for network clients
- Location: `esphome-components/components/nut_server/nut_server.h/.cpp`
- Contains: TCP server, client connection management, NUT protocol handlers
- Depends on: ups_hid component for UPS data
- Used by: External NUT clients (apcupsd, Home Assistant, Linux systems)
- Purpose: Visual indication of UPS state via RGB LED
- Location: `esphome-components/components/ups_status_led/ups_status_led.h/.cpp`
- Contains: LED pattern logic, night mode, battery thresholds
- Depends on: ups_hid component for state, light component for hardware control
- Used by: Home Assistant for status visibility

## Data Flow

### Primary Request Path (Polling Cycle)

### Secondary Flow: NUT Protocol (Network Clients)

### Tertiary Flow: LED Status Indication

- **Connection State:** Atomic flag `last_successful_read_`, tracked by transport
- **UPS Data:** Mutex-protected `ups_data_` shared between polling and sensor update threads
- **Recovery State:** Per-stage timing tracked in `recovery_[]` array
- **Reboot Budget:** Persisted in NVS (Flash) to survive reboots, protects against infinite restart loops

## Key Abstractions

- Purpose: Common interface for all UPS protocols
- Examples: `EatonProtocol`, `ApcProtocol`, `CyberpowerProtocol`, `GenericHidProtocol`
- Pattern: Template Method (detect, initialize, read_data) + Strategy
- Purpose: Abstract USB HID I/O and recovery operations
- Examples: `Esp32UsbTransport` (real hardware), `SimulationTransport` (testing)
- Pattern: Strategy, abstracts platform-specific USB stack details
- Purpose: Unified container for all UPS measurements across protocols
- Contains: BatteryData, PowerData, DeviceInfo, TestStatus, ConfigData
- Pattern: Composite, enables consistent sensor mapping regardless of protocol
- Purpose: Select and instantiate appropriate protocol for connected device
- Pattern: Factory with self-registration via macros (REGISTER_UPS_PROTOCOL_FOR_VENDOR, REGISTER_UPS_FALLBACK_PROTOCOL)

## Entry Points

- Location: `eaton-ellipse-eco.yaml` (primary), `nut-ups-hid.yaml` (alternative)
- Triggers: ESPHome initialization during firmware setup
- Responsibilities: Instantiate components, configure sensors/entities, wire dependencies
- `setup()` → `UpsHidComponent::setup()` (`ups_hid.cpp:34`)
- `update()` → `UpsHidComponent::update()` (`ups_hid.cpp:~150`)
- `dump_config()` → Log component configuration
- `setup()` → `NutServerComponent::setup()` (`nut_server.cpp`)
- `loop()` → Periodic check for timeouts and cleanup
- `setup()` → Initialize LED hardware reference
- `loop()` → Evaluate LED pattern and update hardware each ~50ms

## Architectural Constraints

- **Threading:** Single-threaded event loop (ESPHome main task, polling interval 10s) + dedicated USB tasks (usb_host_task, usb_client_task, usb_lib_task) + NUT server task. USB recovery stages coordinate via atomic flags across tasks.
- **Global State:** `UpsHidComponent` singleton instantiated by YAML (component ownership managed by ESPHome). Protocol and transport instances created per component instance. NUT server holds reference to UpsHidComponent.
- **Circular Imports:** Protocol headers (#include "ups_hid.h") know about parent UpsHidComponent to access transport methods; this is intentional (Dependency Inversion via interface, not circular at compile-time).
- **Timing:** Loop task has 5s watchdog (PANIC=y). USB recovery stages operate within timing budgets: protocol redetect max 60s between attempts, device reopen 90s, port cycle 600s, reboot 600s.
- **USB Enumeration:** Asynchronous; device may not be connected at startup. Factory detection deferred to first `update()` call.
- **Loop Budget:** Protects loop task from stalling on hung USB transfers; all protocols limited by `protocol_timeout_ms_` (default 15s per report).

## Anti-Patterns

### "Protocol was searching the Factory every boot"

### "Unified failure counter"

### "Poll-blocking on USB operations"

## Error Handling

- **Connection Loss:** Transport reports immediately; component waits for `RECOVERY_POLICY[REOPEN_DEVICE].cooldown_ms` (90s) before attempting reopen
- **Protocol Mismatch:** `detect_slice()` returns false; component tries next candidate from factory list or re-runs redetection after cooldown
- **Hung Transfers:** Loop budget timer fires; transfer abandoned before watchdog, protocol reports early termination, component escalates to port power cycle if persistent
- **Reboot Staging:** Reboot budget in NVS tracks attempts within 24h window; automatic reboots limited to 2 per outage, 3 per day (tunable in RebootBudget struct)
- **Evidence Preservation:** Last reboot state (full diagnostic dump) written to NVS before reboot; republished after boot in entity `last_recovery`

## Cross-Cutting Concerns

- `ESP_LOGI()`, `ESP_LOGE()`, `ESP_LOGD()` throughout; rate limiting for repeated errors via `ErrorRateLimit` struct (max 3 per 5s, suppressed count logged)
- Component dump_config() at DEBUG log level includes protocol name, vendor/product IDs, timeout settings
- Protocol detect() returns false on first unresponsive report (failfast)
- UpsData validation methods (has_core_data(), is_valid()) used before publishing to sensors
- NUT server freshness check: reject UPS data older than 30 seconds OR if transport disconnected
- NUT server uses plaintext username/password (NUT protocol standard); credentials from YAML secrets
- Login attempts limited to 3; connection closed after exceeded
- No per-session permissions; all authenticated clients see all variables and can execute all commands

<!-- GSD:architecture-end -->

<!-- GSD:skills-start source:skills/ -->

## Project Skills

No project skills found. Add skills to any of: `.claude/skills/`, `.agents/skills/`, `.cursor/skills/`, `.github/skills/`, or `.codex/skills/` with a `SKILL.md` index file.
<!-- GSD:skills-end -->

<!-- GSD:workflow-start source:GSD defaults -->

## GSD Workflow Enforcement

Before using Edit, Write, or other file-changing tools, start work through a GSD command so planning artifacts and execution context stay in sync.

Use these entry points:

- `/gsd-quick` for small fixes, doc updates, and ad-hoc tasks
- `/gsd-debug` for investigation and bug fixing
- `/gsd-execute-phase` for planned phase work

Do not make direct repo edits outside a GSD workflow unless the user explicitly asks to bypass it.
<!-- GSD:workflow-end -->

<!-- GSD:profile-start -->

## Developer Profile

> Profile not yet configured. Run `/gsd-profile-user` to generate your developer profile.
> This section is managed by `generate-claude-profile` -- do not edit manually.
<!-- GSD:profile-end -->
