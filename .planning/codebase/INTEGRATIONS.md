# External Integrations

**Analysis Date:** 2026-08-23

## APIs & External Services

**Home Assistant (Native):**
- ESPHome native API for device discovery and entity management
  - SDK/Client: Built into ESPHome firmware
  - Auth: Encrypted API key (base64-encoded, 32 bytes)
    - Config key: `eaton_ups_api_key` (eaton-ellipse-eco.yaml)
    - Config key: `nut_ups_hid__api_key` (nut-ups-hid.yaml)
  - Protocol: Native ESPHome encryption over TCP
  - Use case: Real-time UPS metrics, battery status, control buttons, LED state

**NUT Server (Network UPS Tools):**
- Custom embedded NUT protocol server
  - Component: `esphome-components/components/nut_server/`
  - Port: 3493 (standard NUT port)
  - Auth: Username/password (plaintext over TCP - network isolation recommended)
    - Config key: `nut_username`
    - Config key: `nut_password`
  - Clients: apcupsd, nut-client, monitoring systems
  - Config values in eaton-ellipse-eco.yaml: `ups_name: "eaton"`, `max_clients: 5`
  - Config values in nut-ups-hid.yaml: `ups_name: "esphome_ups"`, `max_clients: 5`

**OTA Updates (ESPHome):**
- ESPHome-native Over-The-Air firmware update
  - Protocol: ESPHome OTA over HTTPS
  - Auth: Password-based
    - Config key: `eaton_ups_ota_password` (eaton-ellipse-eco.yaml)
    - Config key: `nut_ups_hid__ota_password` (nut-ups-hid.yaml)
  - Upload tool: `./upload.sh` with rollback verification

**Web Server (HTTP):**
- Minimal web dashboard on eaton-ellipse-eco.yaml
  - Port: 80 (HTTP)
  - Auth: HTTP Digest authentication
    - Config keys: `web_username`, `web_password`
  - Serves: ESPHome default web interface, sensor readings
  - Not present in nut-ups-hid.yaml (minimal WiFi configuration)

**SNTP (Time Synchronization):**
- Network Time Protocol for accurate timestamps
  - Config in eaton-ellipse-eco.yaml: `time: platform: sntp`
  - Used by: `ups_status_led` night mode scheduling
  - Server: System default (usually ntp.ubuntu.com or similar via DNS)

## Hardware Integrations

**USB HID Device:**
- Eaton Ellipse ECO 1200 UPS
  - USB Vendor ID (VID): 0x0463 (MGE Office Protection Systems)
  - USB Product ID (PID): 0xFFFF
  - Protocol: USB HID (Human Interface Device)
  - Component: `esphome-components/components/ups_hid/`
  - Supported protocols: Eaton (vendor-specific), Generic HID, APC, CyberPower (fallback)
  - Read interval: 10 seconds (configurable via `update_interval`)
  - Protocol timeout: 15 seconds (configurable via `protocol_timeout`)
  - Reports: Battery status, input/output voltage, load, runtime, temperature, etc.

**Ethernet Interface (W5500):**
- Waveshare ESP32-S3-ETH module
  - Hardware: W5500 SPI-based Ethernet controller
  - GPIO pins: CLK=GPIO13, MOSI=GPIO11, MISO=GPIO12, CS=GPIO14, INT=GPIO10, RST=GPIO9
  - Clock speed: 26.67 MHz
  - Power: PoE Module (B) or USB
  - Config in eaton-ellipse-eco.yaml: `ethernet: type: W5500`
  - Used by: eaton-ellipse-eco.yaml (primary network interface)

**WiFi (ESP32-S3):**
- Onboard WiFi for nut-ups-hid.yaml
  - Config keys: `wifi_ssid`, `wifi_password`
  - Fallback: Captive portal AP (password: `nut_ups_hid__ap_password`)
  - Not used in eaton-ellipse-eco.yaml (Ethernet-only)

**RGB Status LED:**
- WS2812 addressable LED
  - Hardware: Onboard Waveshare ESP32-S3-ETH
  - GPIO: GPIO21
  - Controller: ESP32-RMT LED driver
  - Component: `esphome-components/components/ups_status_led/`
  - Config in eaton-ellipse-eco.yaml:
    - Brightness: 80% (daytime), 30% (night mode)
    - Night mode: 22:00 - 07:00 (requires SNTP time sync)
    - Colors: Battery state, online status, charging, low battery warnings

## Data Storage

**Databases:**
- None (stateless device)

**File Storage:**
- Local firmware image storage only (no persistent user data)

**Caching:**
- ESPHome build cache (`.esphome-cache/`) - PlatformIO artifacts
- No application-level caching (real-time UPS data)

## Authentication & Identity

**API Authentication:**
- ESPHome native API encryption (symmetric, pre-shared key)
  - Keys: `eaton_ups_api_key`, `nut_ups_hid__api_key`
  - Format: Base64-encoded 32-byte random data
  - Generation: `openssl rand -base64 32`

**NUT Server Authentication:**
- Username/password (plaintext transmission)
  - Credentials: `nut_username`, `nut_password`
  - Scope: Max 5 concurrent clients per config

**Web Server Authentication:**
- HTTP Digest authentication
  - Credentials: `web_username`, `web_password`
  - Scope: eaton-ellipse-eco.yaml only

**WiFi (nut-ups-hid.yaml only):**
- Pre-shared WiFi credentials
  - Credentials: `wifi_ssid`, `wifi_password`
  - Fallback AP: `nut-ups-hid Fallback Hotspot` (password: `nut_ups_hid__ap_password`)
  - Captive portal: Enabled for configuration

## Monitoring & Observability

**Error Tracking:**
- None (device logs only via serial/network)

**Logs:**
- UART0 (serial) at 115200 baud
  - eaton-ellipse-eco.yaml: DEBUG level (verbose startup and protocol diagnostics)
  - nut-ups-hid.yaml: Default level
- ESPHome native logs (available via network in Home Assistant)
- Boot banner: Includes firmware build timestamp (used for OTA rollback verification)

**Metrics & Diagnostics:**
- USB diagnostics sensors (eaton-ellipse-eco.yaml):
  - `seconds_since_last_read` - Time since last successful USB read cycle
  - `usb_devices` - Active USB device count
  - `free_heap_internal` - Available heap memory
  - `usb_recovery_cycles` - Port power recovery attempts
  - `usb_recovery_reboots` - Automatic restart count (NVS-backed)
  - `usb_state` - USB connection state and error reason
  - `last_recovery` - Pre-recovery state capture

## CI/CD & Deployment

**Hosting:**
- Local deployment to ESP32-S3 device via OTA
- No cloud hosting required

**OTA Deployment:**
- ESPHome native OTA protocol
- Upload tool: `./upload.sh` with build-time verification
- Rollback protection: CONFIG_BOOTLOADER_APP_ROLLBACK_ENABLE (enabled)
  - Build timestamp matching prevents silent rollback failures
  - Exit codes: 0 (success), 1 (silent rollback), 2 (config error), 3 (build/upload error), 4 (unconfirmed)

**Build Pipeline:**
- Docker-based: `./build.sh compile eaton-ellipse-eco.yaml`
- Validation: `./build.sh config eaton-ellipse-eco.yaml`
- Test suite: `pytest` (esphome-components/tests/)

## Environment Configuration

**Required Environment Variables:**
- `ESPHOME_VERSION` - ESPHome image tag (default: 2026.8.0)
- `ESPHOME_CACHE_DIR` - PlatformIO cache directory (default: `.esphome-cache/`)
- `LOG_SECONDS` - Boot banner wait timeout for upload.sh (default: 90)

**Secrets File (secrets.yaml):**
- API keys:
  - `eaton_ups_api_key` (base64, 32 bytes)
  - `nut_ups_hid__api_key` (base64, 32 bytes)
- OTA passwords:
  - `eaton_ups_ota_password` (freeform, should be strong)
  - `nut_ups_hid__ota_password` (freeform, should be strong)
- Network credentials (nut-ups-hid.yaml):
  - `wifi_ssid`
  - `wifi_password`
  - `nut_ups_hid__ap_password` (min. 8 chars)
- Service credentials:
  - `web_username`, `web_password` (web server digest auth)
  - `nut_username`, `nut_password` (NUT server access)
- Template: `secrets.yaml.example` (checked in, never commit actual `secrets.yaml`)

**Secrets Location:**
- File: `secrets.yaml` (git-ignored)
- Format: ESPHome YAML secrets (loaded via `!secret` tag)
- Generation: Copy from `secrets.yaml.example` and fill placeholders

## Webhooks & Callbacks

**Incoming:**
- NUT Server commands (port 3493)
  - Clients: Query UPS status, set parameters
  - Commands: LIST, INSTCMD, SET commands per NUT protocol

**Outgoing:**
- None (device is stateless server)
- Home Assistant integration via native API (push-based discovery)

## Protocol Support

**Supported UPS Protocols:**
- Eaton/MGE (vendor-specific HID protocol for VID 0x0463)
- Generic HID (fallback for unknown devices)
- APC (common UPS manufacturer protocol)
- CyberPower (common UPS manufacturer protocol)
- Protocol auto-detection on startup

**Known Vendor IDs (ups_hid component):**
- 0x0463: MGE Office Protection Systems (Eaton - primary)
- 0x047C: Dell
- 0x051D: APC
- 0x0764: CyberPower
- 0x09AE: Tripp Lite
- Others supported via fallback

---

*Integration audit: 2026-08-23*
