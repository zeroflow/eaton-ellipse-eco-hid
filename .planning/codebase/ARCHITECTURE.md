<!-- refreshed: 2026-08-23 -->
# Architecture

**Analysis Date:** 2026-08-23

## System Overview

```text
┌──────────────────────────────────────────────────────────────────────────────┐
│                        ESPHome Firmware Entry Points                          │
│  `eaton-ellipse-eco.yaml` (Ethernet)  │  `nut-ups-hid.yaml` (WiFi)           │
└────────────────────────────┬───────────────────────────────────────────────────┘
                             │
       ┌─────────────────────┼─────────────────────┐
       │                     │                     │
       ▼                     ▼                     ▼
┌──────────────┐      ┌──────────────┐      ┌──────────────────┐
│  ups_hid     │      │  nut_server  │      │ ups_status_led   │
│  Component   │      │  Component   │      │  Component       │
│ (Data Poll)  │      │  (Network)   │      │  (Visual LED)    │
└──────┬───────┘      └────────┬──────┘      └────────┬─────────┘
       │                       │                      │
       │  UPS Data             │                      │
       │  (UpsData struct)      │                      │
       │                       │                      │
       ├─── Sensor/Binary Sensor/Text Sensor Entities
       │
       └─── UPS Control (Buttons, Numbers) ←── Home Assistant
            ├── Beeper Control
            ├── Test Commands
            └── Delay Configuration

                   NUT Protocol
       ┌─────────────────────────┬──────────────────────┐
       │                         │                      │
       ▼                         ▼                      ▼
  List Commands          Get Variables          INSTCMD (Actions)
  (Version, UPS)         (Status, Voltage, etc.)  (Beeper, Tests)


                ┌─────────────────────────────────┐
                │  C++ Implementation Layers      │
                │  (esphome-components/)          │
                └────────────┬────────────────────┘
                             │
        ┌────────────────────┼────────────────────┐
        │                    │                    │
        ▼                    ▼                    ▼
   ┌─────────────┐  ┌──────────────┐  ┌──────────────────┐
   │ Transport   │  │ Protocol     │  │ Sensor/Entity    │
   │ Layer       │  │ Layer        │  │ Mapping          │
   │             │  │              │  │                  │
   │ USB HID I/O │  │ Eaton/APC/   │  │ Numeric/Binary/  │
   │             │  │ CyberPower   │  │ Text Sensors     │
   │             │  │ Generic      │  │                  │
   └─────────────┘  └──────────────┘  └──────────────────┘
        │                    │                    │
        └────────────────────┼────────────────────┘
                             │
                        ┌────▼──────┐
                        │ UpsData    │
                        │ Composite  │
                        │ Structure  │
                        └────────────┘


              USB Hardware Layer
       ┌─────────────────────────────────┐
       │                                 │
       ▼                                 ▼
   ┌──────────────┐          ┌────────────────────┐
   │ UPS Device   │◄────────►│ USB Host Stack     │
   │              │   HID    │ (ESP32-S3)         │
   │ (Eaton 1200) │ Reports  │                    │
   └──────────────┘          └────────────────────┘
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

**Overall:** Multi-layered architecture with clean abstractions (Strategy pattern for protocols and transport, Factory pattern for protocol/transport selection)

**Key Characteristics:**
- **Separation of Concerns:** USB transport, protocol parsing, sensor mapping, and network serving are independent layers
- **Extensibility:** New protocols can be added via the ProtocolFactory without modifying existing code
- **Resilience:** 4-stage USB recovery mechanism (protocol redetect → device reopen → port power cycle → reboot)
- **Asynchronous Communication:** NUT server runs in separate FreeRTOS task; USB recovery stages managed across polling cycles
- **Data Thread Safety:** Mutex-protected access to shared UPS data structure

## Layers

**Configuration/Firmware Layer:**
- Purpose: ESPHome YAML entry points that instantiate and wire components
- Location: `eaton-ellipse-eco.yaml`, `nut-ups-hid.yaml`
- Contains: Device definitions, sensor/binary_sensor/text_sensor entities, button/number controls
- Depends on: Component implementations via external_components
- Used by: Home Assistant integration via ESPHome API

**Component Orchestration Layer:**
- Purpose: Coordinate the three main components and manage data flow
- Location: `ups_hid` component (update/loop cycle)
- Contains: Main polling loop, sensor update dispatch, recovery evaluation
- Depends on: Protocol and Transport layers
- Used by: ESPHome's polling mechanism

**Protocol Layer:**
- Purpose: Device-specific HID report parsing and command execution
- Location: `esphome-components/components/ups_hid/protocol_*.h/.cpp`
- Contains: Eaton, APC, CyberPower, Generic HID protocol implementations
- Depends on: Transport layer (hid_get_report, hid_set_report)
- Used by: ups_hid component for data reading and control commands

**Transport/USB Layer:**
- Purpose: Abstract USB HID I/O and manage recovery from USB failures
- Location: `esphome-components/components/ups_hid/transport_*.h/.cpp`
- Contains: USB host initialization, HID communication, recovery state machines
- Depends on: ESP32 USB host stack (esp-idf)
- Used by: Protocol layer, ups_hid component for recovery coordination

**Data Structure Layer:**
- Purpose: Unified representation of UPS data from all protocols
- Location: `esphome-components/components/ups_hid/data_*.h`
- Contains: UpsCompositeData with battery, power, device, test, config sub-structures
- Depends on: Nothing (pure data structures)
- Used by: Protocol layer (write), ups_hid component (read), sensor mappers (read)

**Sensor/Entity Mapping Layer:**
- Purpose: Map UPS data to ESPHome sensor/binary_sensor/text_sensor entities
- Location: `esphome-components/components/ups_hid/sensor*.py`, `binary_sensor.py`, `text_sensor.py`
- Contains: Python platform definitions that create sensor entities from component data
- Depends on: ups_hid component data getters
- Used by: ESPHome entity registry, Home Assistant

**NUT Server Layer:**
- Purpose: Provide Network UPS Tools protocol interface for network clients
- Location: `esphome-components/components/nut_server/nut_server.h/.cpp`
- Contains: TCP server, client connection management, NUT protocol handlers
- Depends on: ups_hid component for UPS data
- Used by: External NUT clients (apcupsd, Home Assistant, Linux systems)

**Status LED Layer:**
- Purpose: Visual indication of UPS state via RGB LED
- Location: `esphome-components/components/ups_status_led/ups_status_led.h/.cpp`
- Contains: LED pattern logic, night mode, battery thresholds
- Depends on: ups_hid component for state, light component for hardware control
- Used by: Home Assistant for status visibility

## Data Flow

### Primary Request Path (Polling Cycle)

1. **ESPHome Update Cycle** → `UpsHidComponent::update()` (`ups_hid.cpp:~150`)
   - Publishes USB state and diagnostics (always, even on failure)
   - Checks device connection, increments failure counters
   
2. **USB Device Connection Check** → `transport_->is_connected()` 
   - Transport layer checks USB host stack for enumerated device
   - Returns vendor ID, product ID if connected
   
3. **Protocol Detection** (first time only)
   - `ProtocolFactory::create_for_vendor(vendor_id)` → tries vendor-specific first, then fallback (Generic)
   - Calls `protocol_->detect()` to verify device responds to protocol-specific reports
   - Caches protocol name in `last_good_protocol_name_` for recovery
   
4. **Data Read** → `protocol_->read_data(ups_data_)` (`protocol_*.cpp`)
   - Issues sequence of HID Feature/Input Reports (vendor-specific report IDs)
   - Parses each report into UpsData fields (voltage, current, battery %, status flags)
   - Enforces `protocol_timeout_ms_` per report (default 15s, enforced by loop budget)
   
5. **Sensor Update** → `update_sensors()` (`ups_hid.cpp`)
   - Iterates registered sensors, publishes values from `ups_data_` to each
   - Registered via `register_sensor()` calls from Python platform code
   
6. **Recovery Evaluation** → `evaluate_recovery()` (`ups_hid.cpp`)
   - Checks failure counters and timing policies (RECOVERY_POLICY array)
   - Escalates through stages: protocol redetect → device reopen → port power cycle → reboot
   - Each stage runs independently in separate task where possible (USB-specific stages)

### Secondary Flow: NUT Protocol (Network Clients)

1. **Client Connection** (TCP 3493)
   - `NutServerComponent::server_task()` accepts connections in separate FreeRTOS task
   
2. **Authentication**
   - Client sends `USERNAME <user>` / `PASSWORD <pass>`
   - NUT server validates against configured credentials
   
3. **Variable Queries**
   - Client: `LIST VAR eaton` → Server: responds with all published UPS variables
   - Server reads fresh data from `ups_hid_->get_ups_data()` with freshness check
   - Variables mapped from NUT protocol standard names (e.g., `ups.status`, `battery.charge`)
   
4. **Command Execution (INSTCMD)**
   - Client: `INSTCMD eaton beeper.disable` → Server calls protocol's `beeper_disable()`
   - Control actions routed through transport layer's loop budget system

### Tertiary Flow: LED Status Indication

1. **Loop-time Evaluation** → `UpsStatusLedComponent::loop()`
   - Reads current UPS state via `ups_hid_->is_online()`, `is_on_battery()`, battery level
   - Evaluates LED pattern (off, critical, warning, charging, normal, offline)
   
2. **Night Mode Check** → `is_night_time()`
   - Compares current time (via `time_` component) against configured start/end hours
   - Reduces brightness during night hours
   
3. **Hardware Control**
   - Sets RGB values and brightness on WS2812 LED via light component
   - `set_led_color()` updates the light state

**State Management:**
- **Connection State:** Atomic flag `last_successful_read_`, tracked by transport
- **UPS Data:** Mutex-protected `ups_data_` shared between polling and sensor update threads
- **Recovery State:** Per-stage timing tracked in `recovery_[]` array
- **Reboot Budget:** Persisted in NVS (Flash) to survive reboots, protects against infinite restart loops

## Key Abstractions

**UpsProtocolBase:**
- Purpose: Common interface for all UPS protocols
- Examples: `EatonProtocol`, `ApcProtocol`, `CyberpowerProtocol`, `GenericHidProtocol`
- Pattern: Template Method (detect, initialize, read_data) + Strategy

**IUsbTransport:**
- Purpose: Abstract USB HID I/O and recovery operations
- Examples: `Esp32UsbTransport` (real hardware), `SimulationTransport` (testing)
- Pattern: Strategy, abstracts platform-specific USB stack details

**UpsData (UpsCompositeData):**
- Purpose: Unified container for all UPS measurements across protocols
- Contains: BatteryData, PowerData, DeviceInfo, TestStatus, ConfigData
- Pattern: Composite, enables consistent sensor mapping regardless of protocol

**ProtocolFactory:**
- Purpose: Select and instantiate appropriate protocol for connected device
- Pattern: Factory with self-registration via macros (REGISTER_UPS_PROTOCOL_FOR_VENDOR, REGISTER_UPS_FALLBACK_PROTOCOL)

## Entry Points

**Firmware Configuration (YAML):**
- Location: `eaton-ellipse-eco.yaml` (primary), `nut-ups-hid.yaml` (alternative)
- Triggers: ESPHome initialization during firmware setup
- Responsibilities: Instantiate components, configure sensors/entities, wire dependencies

**ESPHome Component Lifecycle:**
- `setup()` → `UpsHidComponent::setup()` (`ups_hid.cpp:34`)
  - Loads reboot budget from NVS (recovery stage 4 self-limiting)
  - Initializes transport layer (USB host stack)
  
- `update()` → `UpsHidComponent::update()` (`ups_hid.cpp:~150`)
  - Called by ESPHome polling loop every 10 seconds (configurable via `update_interval`)
  - Publishes state/diagnostics, reads data, evaluates recovery
  
- `dump_config()` → Log component configuration
  - Called during startup for debugging

**NUT Server Entry Points:**
- `setup()` → `NutServerComponent::setup()` (`nut_server.cpp`)
  - Starts TCP server listening on port 3493 (configurable)
  - Spawns `server_task()` in separate FreeRTOS task
  
- `loop()` → Periodic check for timeouts and cleanup
  - Called by ESPHome main loop

**Status LED Entry Points:**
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

**What happened:** Early versions called `ProtocolFactory::create_for_vendor()` on every failed read, re-searching all protocols despite knowing which one worked before.

**Why it's wrong:** Eaton protocol's `detect()` blocks for up to 120 seconds (4 reports × 2 attempts × 15s timeout), against a 5s watchdog. This moved the detection into the recovery path, exactly where it must never be.

**Do this instead:** Cache successful protocol name in `last_good_protocol_name_`, use it immediately after reconnection. `ProtocolFactory` is only called once at startup. If reconnection reveals a different device (via VID/PID check), explicitly clear the cache via `discard_protocol_on_device_change()`.

### "Unified failure counter"

**What happened:** Single `consecutive_failures_` counter tracked both detection failures ("no protocol found") and read failures ("protocol exists, device won't respond"). On recovery, all failures were reset at once.

**Why it's wrong:** In a sustained outage, reading stalled while detection worked (protocol was fine), so the counter stayed low and never progressed to stage 2. Recovery stages were unreachable.

**Do this instead:** Track failures per category: `detect_failures_` (protocol detection), `read_failures_` (device communication after protocol found). Each is cleared only by its own success path. Provide both counters to published entities so the outage path is visible.

### "Poll-blocking on USB operations"

**What happened:** USB transfer waits (with timeout) blocked the ESPHome polling task during a stalled transfer. A 15s timeout against a 5s watchdog = panic.

**Do this instead:** Arm a loop budget at the start of update(), decrement it as transfers are issued, abort reads before timeout expires. Non-loop tasks (e.g., NUT server INSTCMD handling) get independent budget slots.

## Error Handling

**Strategy:** Escalating recovery stages with rate limiting and evidence preservation.

**Patterns:**
- **Connection Loss:** Transport reports immediately; component waits for `RECOVERY_POLICY[REOPEN_DEVICE].cooldown_ms` (90s) before attempting reopen
- **Protocol Mismatch:** `detect_slice()` returns false; component tries next candidate from factory list or re-runs redetection after cooldown
- **Hung Transfers:** Loop budget timer fires; transfer abandoned before watchdog, protocol reports early termination, component escalates to port power cycle if persistent
- **Reboot Staging:** Reboot budget in NVS tracks attempts within 24h window; automatic reboots limited to 2 per outage, 3 per day (tunable in RebootBudget struct)
- **Evidence Preservation:** Last reboot state (full diagnostic dump) written to NVS before reboot; republished after boot in entity `last_recovery`

## Cross-Cutting Concerns

**Logging:** 
- `ESP_LOGI()`, `ESP_LOGE()`, `ESP_LOGD()` throughout; rate limiting for repeated errors via `ErrorRateLimit` struct (max 3 per 5s, suppressed count logged)
- Component dump_config() at DEBUG log level includes protocol name, vendor/product IDs, timeout settings

**Validation:** 
- Protocol detect() returns false on first unresponsive report (failfast)
- UpsData validation methods (has_core_data(), is_valid()) used before publishing to sensors
- NUT server freshness check: reject UPS data older than 30 seconds OR if transport disconnected

**Authentication:** 
- NUT server uses plaintext username/password (NUT protocol standard); credentials from YAML secrets
- Login attempts limited to 3; connection closed after exceeded
- No per-session permissions; all authenticated clients see all variables and can execute all commands

---

*Architecture analysis: 2026-08-23*
