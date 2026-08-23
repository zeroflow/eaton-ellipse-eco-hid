# Codebase Structure

**Analysis Date:** 2026-08-23

## Directory Layout

```
eaton/
├── eaton-ellipse-eco.yaml          # Main firmware entry point (Ethernet + PoE)
├── nut-ups-hid.yaml                # Alternative firmware (WiFi)
├── secrets.yaml                    # Environment secrets (not committed)
├── secrets.yaml.example            # Template for secrets
├── build.sh                        # Docker wrapper for ESPHome build/compile/upload
├── upload.sh                       # OTA flash with rollback verification
├── README.md                       # Project overview
├── ARBEITSSTAND.md                 # German work status / progress tracking
├── variables.md                    # Configuration variables reference
├──
├── .esphome/                       # ESPHome build cache (generated)
├── .esphome-cache/                 # PlatformIO/platformio-core cache (generated)
├── .cache/                         # Python/misc cache (generated)
├── .platformio/                    # PlatformIO config (generated)
├──
├── esphome-components/             # Custom ESPHome components (external dependency)
│   ├── components/
│   │   ├── ups_hid/                # USB HID polling component (C++ + Python)
│   │   │   ├── __init__.py         # ESPHome platform integration (Python)
│   │   │   ├── ups_hid.h/.cpp      # Main component (C++)
│   │   │   ├── protocol_*.h/.cpp   # Protocol implementations (Eaton, APC, CyberPower, Generic)
│   │   │   ├── protocol_factory.h/.cpp  # Factory for protocol selection
│   │   │   ├── transport_*.h/.cpp  # USB I/O abstraction layer
│   │   │   ├── data_*.h            # UPS data structures (battery, power, device, etc.)
│   │   │   ├── sensor*.py          # Sensor platform definitions (numeric, binary, text)
│   │   │   ├── sensor_*.h/.cpp     # C++ sensor value wrappers
│   │   │   ├── constants_*.h       # HID and UPS report constants
│   │   │   ├── control_*.h/.cpp    # Button and number control implementations
│   │   │   └── button.py/.py       # Button/number platform definitions
│   │   │
│   │   ├── nut_server/             # Network UPS Tools protocol server (C++ + Python)
│   │   │   ├── __init__.py         # ESPHome integration
│   │   │   ├── nut_server.h/.cpp   # NUT protocol implementation
│   │   │   └── (no platform .py - registered via __init__.py)
│   │   │
│   │   └── ups_status_led/         # RGB LED status component (C++ + Python)
│   │       ├── __init__.py         # ESPHome integration
│   │       └── ups_status_led.h/.cpp  # LED pattern logic
│   │
│   ├── configs/                    # Reusable YAML config snippets (include fragments)
│   │   ├── base_ups.yaml           # Minimal ups_hid + nut_server config
│   │   ├── base_ups_with_led.yaml  # Adds ups_status_led
│   │   ├── essential_sensors.yaml  # Core sensor entities
│   │   ├── extended_sensors.yaml   # Additional diagnostic sensors
│   │   ├── ups_controls.yaml       # Button/number entities for device control
│   │   ├── ups_status_led.yaml     # LED-specific configuration
│   │   ├── nut_server.yaml         # NUT protocol configuration
│   │   ├── delay_config.yaml       # Shutdown/start delay config
│   │   ├── *_grouped.yaml          # Alternative configs with entity grouping
│   │   ├── device_types/           # Device-specific overrides
│   │   ├── examples/               # Example configurations
│   │   ├── regional/               # Regional voltage/frequency configs
│   │   ├── testing/                # Test/simulation configs
│   │   └── README.md               # Config documentation
│   │
│   └── tools/                      # Build/utility scripts
│       └── (none currently in main repo)
│
├── docs/                           # Project documentation
│   ├── hid-robustheit.md           # USB robustness strategy & recovery stages (German)
│   ├── hid-robustheit/             # Supporting docs for robustness
│   ├── hardware-esp32s3-eth-usb.md # Hardware setup and flashing guide
│   ├── code-review-hid-nut.md      # Code review findings and recommendations
│   ├── nut-variablen-abgleich.md   # NUT variable mapping vs. standard
│   ├── offene-punkte.md            # Open issues and TODOs
│   └── superpowers/                # GSD-driven development docs
│       └── plans/                  # Implementation plans
│
├── tools/                          # Utility scripts
│   └── parse-hid-rdesc.py          # HID report descriptor parser
│
├── tests/                          # Test suites
│   ├── fixtures/                   # Test data
│   │   ├── eaton-ellipse-eco.rdesc.hex        # Raw HID descriptor
│   │   ├── hid-coverage-eaton-ellipse-eco.tsv # Usage coverage table
│   │   └── (other test data)
│   ├── *.sh                        # Bash test scripts
│   ├── *.py                        # Python test utilities
│   └── README                      # Test documentation (if any)
│
├── .planning/                      # GSD planning documents
│   └── codebase/                   # Codebase analysis (this directory)
│       ├── ARCHITECTURE.md         # System architecture and data flow
│       ├── STRUCTURE.md            # Directory layout and file purposes
│       ├── STACK.md                # (if tech focus)
│       ├── INTEGRATIONS.md         # (if tech focus)
│       └── (other analysis docs)
│
├── .git/                           # Git repository
├── .gitignore                      # Ignored files
└── .superpowers/                   # GSD state tracking
```

## Directory Purposes

**eaton/ (Root)**
- Purpose: Project root for ESPHome UPS monitoring firmware
- Contains: Entry point YAML files, build scripts, documentation, tests
- Key files: `eaton-ellipse-eco.yaml` (main), `build.sh`, `upload.sh`

**esphome-components/**
- Purpose: Custom ESPHome components (normally installed separately, included here for local development)
- Contains: Three main components (ups_hid, nut_server, ups_status_led) plus supporting configs
- Note: Checked as submodule or cloned branch (`fix/platform-guards-and-socket-namespace`) per README

**esphome-components/components/ups_hid/**
- Purpose: USB HID data collection and protocol handling
- Contains: 
  - Main component: `ups_hid.h/.cpp` (polling, recovery, sensor dispatch)
  - Protocols: `protocol_*.cpp` (device-specific report parsing)
  - Transport: `transport_*.cpp` (USB I/O abstraction)
  - Sensors: `sensor*.py`, `sensor_*.h/.cpp` (entity mapping)
  - Data: `data_*.h` (structured UPS measurements)
- Key Abstractions: UpsProtocolBase, IUsbTransport, UpsData

**esphome-components/components/nut_server/**
- Purpose: Network UPS Tools protocol server
- Contains: TCP server, NUT protocol handlers, client management
- Integrates with: ups_hid component (reads UpsData)

**esphome-components/components/ups_status_led/**
- Purpose: RGB LED pattern control
- Contains: LED state machine, night mode logic, brightness control
- Integrates with: ups_hid component (reads UPS state), light component (controls hardware)

**esphome-components/configs/**
- Purpose: Reusable YAML configuration fragments (included via `!include`)
- Contains: Modular configs for sensors, controls, NUT server, LED
- Usage: Imported into `eaton-ellipse-eco.yaml` or custom configs
- Benefit: Reduces duplication, enables configuration variants

**docs/**
- Purpose: Technical and operational documentation
- Contains: USB robustness strategy, hardware setup, NUT variable mapping, open issues
- Key: `hid-robustheit.md` is authoritative for recovery mechanism design

**tools/**
- Purpose: Build and analysis utilities
- Contains: `parse-hid-rdesc.py` (HID descriptor parsing)

**tests/**
- Purpose: Automated validation
- Contains: HID coverage tests, NUT protocol tests, build pipeline tests, config validation
- Run: `./tests/hid_coverage_test.sh`, `./tests/validate_configs.sh`, etc.

**.planning/codebase/**
- Purpose: GSD (Getting Stuff Done) codebase analysis
- Contains: ARCHITECTURE.md, STRUCTURE.md, and other analysis docs
- Updated by: `/gsd-map-codebase` skill during incremental remapping

## Key File Locations

**Entry Points:**
- `eaton-ellipse-eco.yaml`: Primary firmware for Eaton Ellipse ECO 1200 with Ethernet
- `nut-ups-hid.yaml`: Alternative firmware for generic ESP32-S3 with WiFi

**Configuration:**
- `secrets.yaml`: Environment variables (API keys, passwords) - generated from `secrets.yaml.example`
- `esphome-components/configs/base_ups.yaml`: Minimal reusable config
- `esphome-components/configs/README.md`: Config options reference

**Core Logic:**
- `esphome-components/components/ups_hid/ups_hid.h`: Main polling component interface
- `esphome-components/components/ups_hid/ups_hid.cpp`: Polling loop, recovery state machine
- `esphome-components/components/ups_hid/protocol_factory.h`: Protocol selection (Factory pattern)
- `esphome-components/components/ups_hid/protocol_eaton.h`: Eaton-specific HID parsing
- `esphome-components/components/ups_hid/transport_esp32.h`: ESP32 USB host integration
- `esphome-components/components/nut_server/nut_server.cpp`: NUT protocol server

**Testing:**
- `tests/hid_coverage_test.sh`: Validate HID descriptor coverage
- `tests/validate_configs.sh`: YAML config validation
- `tests/fixtures/eaton-ellipse-eco.rdesc.hex`: Raw HID descriptor dump

**Documentation:**
- `docs/hid-robustheit.md`: USB recovery mechanism (authoritative)
- `docs/hardware-esp32s3-eth-usb.md`: Hardware setup and flashing

## Naming Conventions

**Files:**
- YAML firmware configs: `{device-name}.yaml` (e.g., `eaton-ellipse-eco.yaml`)
- C++ headers: `{component}_{module}.h` (e.g., `ups_hid.h`, `protocol_eaton.h`)
- C++ implementation: `{component}_{module}.cpp`
- Python platforms: `{entity_type}.py` (e.g., `sensor.py`, `binary_sensor.py`)
- Build scripts: `{verb}.sh` (e.g., `build.sh`, `upload.sh`)
- Test scripts: `{component}_{test_name}_test.sh`

**Directories:**
- C++ components: `components/{name}/` (ESPHome convention)
- Config fragments: `configs/` (no subdirectory nesting)
- Build artifacts: `.esphome/`, `.esphome-cache/`, `.platformio/` (generated, ignored)
- Tests: `tests/` with fixtures in `tests/fixtures/`

## Where to Add New Code

**New Sensor/Measurement:**
1. **Add to UPS data structure** if not already present:
   - `esphome-components/components/ups_hid/data_*.h` (extends BatteryData, PowerData, etc.)
   
2. **Add protocol parsing** for each supported device:
   - `esphome-components/components/ups_hid/protocol_*.cpp` → read_data() method adds extraction from report
   
3. **Add sensor entity**:
   - `esphome-components/components/ups_hid/sensor.py` → new entry in SENSOR_TYPES dict
   - Maps to UpsData field via get_ups_data() getter
   
4. **Wire in YAML**:
   - `eaton-ellipse-eco.yaml` or `esphome-components/configs/extended_sensors.yaml` → add sensor platform block

**New Control Action (Button/Number):**
1. **Add protocol method**:
   - `esphome-components/components/ups_hid/protocol_*.h` → virtual bool method
   - Implement in each protocol subclass (may be no-op for unsupported protocols)
   
2. **Add C++ wrapper**:
   - `esphome-components/components/ups_hid/control_*.h/.cpp` → class for button/number entity
   
3. **Add Python platform**:
   - `esphome-components/components/ups_hid/button.py` or `number.py` → register entity type
   
4. **Wire in YAML**:
   - `eaton-ellipse-eco.yaml` or `esphome-components/configs/ups_controls.yaml` → add button/number platform block

**New Protocol Support:**
1. **Analyze target device HID descriptor** (use `tools/parse-hid-rdesc.py`)
   
2. **Create protocol class**:
   - `esphome-components/components/ups_hid/protocol_newdevice.h` → class extending UpsProtocolBase
   - Implement detect(), initialize(), read_data(), optional command methods
   
3. **Register protocol** (self-registration via macro):
   - Use `REGISTER_UPS_PROTOCOL_FOR_VENDOR(0xVVVV, NewDeviceProtocol, ...)` macro
   - If fallback, use `REGISTER_UPS_FALLBACK_PROTOCOL(...)` instead
   
4. **Test** (use simulation transport):
   - `tests/fixtures/` → add your device's HID descriptor
   - `tests/` → add protocol-specific test

**New Component Feature:**
1. **If isolated** (e.g., new LED controller, USB recovery stage):
   - Create new component in `esphome-components/components/{name}/`
   - Follow ESPHome conventions: `__init__.py`, `{name}.h/.cpp`
   
2. **If depends on ups_hid**:
   - Add to existing component, register via `__init__.py`
   - Wire via component references: `set_ups_hid()` pattern

**Configuration Variant:**
1. Create new `.yaml` in `esphome-components/configs/`
2. Include modular configs via `!include` directives
3. Override specific settings for device/region/variant
4. Test with `./build.sh config yourconfig.yaml`

## Special Directories

**`.esphome/`:**
- Purpose: ESPHome platform-specific build artifacts and platform definitions
- Generated: Yes (by ESPHome build process)
- Committed: No
- Note: Platform definitions loaded from here; remove if corrupted

**`.esphome-cache/` and `.cache/`:**
- Purpose: PlatformIO and Python package caches
- Generated: Yes
- Committed: No
- Safe to delete: Yes (will be regenerated on next build)

**`.platformio/`:**
- Purpose: PlatformIO IDE and toolchain cache
- Generated: Yes (if using PlatformIO directly)
- Committed: No
- Safe to delete: Yes

**`docs/hid-robustheit/`:**
- Purpose: Supporting measurements and evidence for HID robustness strategy
- Generated: Partially (test logs appended during development)
- Committed: Yes (versions of evidence)

**`tests/fixtures/`:**
- Purpose: Test data (HID descriptors, expected outputs)
- Generated: Partially (HID descriptor captured from real device)
- Committed: Yes (these are test data, not generated artifacts)

---

*Structure analysis: 2026-08-23*
