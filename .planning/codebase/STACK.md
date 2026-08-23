# Technology Stack

**Analysis Date:** 2026-08-23

## Languages

**Primary:**
- YAML (ESPHome) - All device firmware configurations

**Secondary:**
- C++ - Custom ESPHome components (`esphome-components/components/ups_hid/`, `nut_server/`, `ups_status_led/`)
- Python 3 - Build and test tooling, HID parsing utilities

## Runtime

**Environment:**
- ESP-IDF (Espressif IoT Development Framework) v5.5.5 - Primary framework for ESP32-S3
- ESPHome 2026.8.0 - Firmware orchestration and build system
- Arduino framework - Available but ESP-IDF used for this project

**Package Manager:**
- ESPHome (Docker-containerized)
  - Lockfile: `.esphome/` (generated cache, not source-controlled)
  - Build container: `ghcr.io/esphome/esphome:${ESPHOME_VERSION}`

## Frameworks

**Core:**
- ESPHome 2026.8.0 - Device firmware framework and native API
- ESP-IDF 5.5.5 - Low-level hardware abstraction and USB HID stack
- PlatformIO (via ESPHome) - Build toolchain for compilation and linking

**Testing:**
- pytest 7.4.0+ - Configuration validation and integration testing
- pytest-html 3.2.0 - Test reporting
- pytest-xdist 3.3.0 - Parallel test execution

**Build/Dev:**
- Docker - Containerized ESPHome builds (see `build.sh`)
- Bash scripting - Build orchestration (`build.sh`, `upload.sh`)

## Key Dependencies

**Critical:**
- Custom `ups_hid` component - Handles USB HID communication with Eaton UPS devices, protocol negotiation (Eaton/APC/CyberPower/Generic)
- Custom `nut_server` component - NUT protocol server for network-based UPS monitoring
- Custom `ups_status_led` component - WS2812 RGB LED status indication with time-based night mode

**Infrastructure:**
- pyyaml 6.0+ - YAML parsing (ESPHome and test fixtures)
- openssl (system) - Encryption key generation for API tokens (manual: `openssl rand -base64 32`)

## Configuration

**Environment:**
- `secrets.yaml` - Encrypted credentials and API keys (not version-controlled)
  - Template: `secrets.yaml.example` (checked in with placeholder format)
  - Keys: `eaton_ups_api_key`, `nut_ups_hid__api_key`, `eaton_ups_ota_password`, `nut_ups_hid__ota_password`, `nut_ups_hid__ap_password`, `web_username`, `web_password`, `nut_username`, `nut_password`, `wifi_ssid`, `wifi_password`

**Build:**
- `eaton-ellipse-eco.yaml` - Primary Ethernet-only Waveshare ESP32-S3-ETH + Eaton UPS configuration
  - ESPHome min_version: 2026.8.0
  - Board: esp32-s3-devkitc-1 (Waveshare variant)
  - Flash: 16MB
  - Framework: ESP-IDF

- `nut-ups-hid.yaml` - Alternative WiFi-based configuration
  - Generic ESP32-S3 board
  - WiFi + Fallback AP with Captive Portal
  - NUT Server only (no LED/web server)

**Build Tool Configuration:**
- `.esphome/` - ESPHome configuration cache (generated, not committed)
- `.esphome-cache/` - PlatformIO and ESP-IDF framework caches (generated, not committed)
- `.platformio/` - PlatformIO integration directory (present but minimal)

## Platform Requirements

**Development:**
- Docker (for containerized ESPHome builds)
- Python 3.10+ (for test scripts and HID parsing tools)
- Bash shell (for build.sh and upload.sh orchestration)
- USB device access (for OTA updates and device logs via serial)
- Network access (for OTA, mDNS discovery, SNTP)

**Hardware:**
- Target: ESP32-S3 with USB Host capability
  - Tested: Waveshare ESP32-S3-ETH (W5500 Ethernet, GPIO-based USB-A host connector)
  - Minimal: Generic ESP32-S3-DEVKITC-1
- External: Eaton Ellipse ECO 1200 UPS (USB HID device)
- Optional: W5500 Ethernet module (SPI) for eaton-ellipse-eco.yaml
- Optional: PoE power module for Waveshare board

**Production:**
- Deployment target: ESP32-S3 running ESPHome 2026.8.0 firmware
- OTA update surface: ESPHome native OTA protocol (HTTPS with password)
- Integration target: Home Assistant (native API) or NUT clients (port 3493)

## Dependency Constraints

**Version Pinning:**
- ESPHome: Pinned to 2026.8.0 in `build.sh` (overridable via `ESPHOME_VERSION` env var)
- ESP-IDF: Locked by ESPHome version (currently 5.5.5)
- Custom components: Branch-pinned at `fix/platform-guards-and-socket-namespace` (see README.md)
  - Clone command: `git clone -b fix/platform-guards-and-socket-namespace https://github.com/zeroflow/esphome-components esphome-components`

**Known Build Fixes Applied:**
- Platform guards for proper architecture detection in custom components
- Namespace resolution for NUT server socket implementation
- Entity setter compatibility (removed in later ESPHome versions)
- Eaton/MGE protocol support (vendor ID 0x0463)

---

*Stack analysis: 2026-08-23*
