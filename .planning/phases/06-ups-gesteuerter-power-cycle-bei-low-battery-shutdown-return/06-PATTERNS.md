# Phase 6: UPS-gesteuerter Power-Cycle bei Low Battery - Pattern Map

**Mapped:** 2026-09-16
**Files analyzed:** 11
**Analogs found:** 11 / 11

## Repo Legend

- **[child]** = `esphome-components/` (eigenes Git-Repo, Branch `fix/hid-robustheit`, gitignored im Elternrepo aber selbst git-tracked)
- **[parent]** = `eaton-ellipse-eco.yaml` / `docs/` / `tests/` im Hauptrepo `eaton/`

All analog paths below were verified tracked via `git ls-files` (run from within the `esphome-components` submodule for `[child]` paths).

## File Classification

| New/Modified File | Repo | Role | Data Flow | Closest Analog | Match Quality |
|---|---|---|---|---|---|
| `components/ups_hid/control_button.h/.cpp` (neuer `BUTTON_TYPE_POWER`) | child | controller (device-command dispatch) | request-response (HID SET_REPORT) | `components/ups_hid/control_button.cpp` (bestehende `BUTTON_TYPE_BEEPER`/`BUTTON_TYPE_TEST`-Zweige) | exact (gleiche Datei, neuer Zweig) |
| `components/ups_hid/button.py` (Schema `power_action`) | child | config/schema | request-response | `components/ups_hid/button.py` (`BEEPER_ACTIONS`/`TEST_ACTIONS`, `validate_button_config`) | exact |
| `components/ups_hid/control_number.h/.cpp` (Umbau auf lokale NVS-Sollwerte) | child | model/state (config value store) | CRUD (lokal, kein Geräteschreibpfad mehr) | `components/ups_hid/control_number.cpp` (`UpsControlNumber::control()`, `setup()`) | exact (gleiche Datei, Verhalten geändert) |
| `components/ups_hid/number.py` (Defaults 60s/30s, restore_value) | child | config/schema | CRUD | `components/ups_hid/number.py` (`NUMBER_TYPES["shutdown"]`/`["start"]`) | exact |
| `components/ups_hid/protocol_eaton.h/.cpp` (`parse_delay_shutdown_report`/`parse_delay_start_report` → Rohwert; R8-Vergleich) | child | service (protocol/parser) | transform (HID-Report → Datenmodell) | `components/ups_hid/protocol_eaton.cpp:979-1028` (bestehende Parser), `:1573-1651` (`set_shutdown_delay`/`set_start_delay`, unverändert wiederverwendbar) | exact |
| `components/ups_hid/ups_hid.h/.cpp` (Flankenlogik `update()`, neue Diagnose-Entities) | child | controller/event-driven | event-driven (Poll-Zyklus, Zustandsübergang) | `components/ups_hid/ups_hid.cpp:1080-1150` (LB-Sperre Stufe 4, gleiche Bausteine `ups_data_fresh()`/`is_low_battery()`) | role-match (gleiche Datei, andere Stelle im selben Muster) |
| `components/ups_hid/sensor.py` / `binary_sensor.py` (neue/angepasste Entities) | child | component/config | request-response (Entity-Registrierung) | `components/ups_hid/binary_sensor.py` (`BINARY_SENSOR_TYPES`) | exact |
| `components/ups_hid/constants_ups.h` (`trigger_on_boot`, ggf. neue Report-Konstanten) | child | config | — | `components/ups_hid/constants_ups.h:259-260` (`EATON_SHUTDOWN_DELAY_SEC`/`EATON_STARTUP_DELAY_SEC`) | exact |
| `components/nut_server/nut_server.cpp` (`handle_fsd()` liest Countdown; `ups.delay.*` Konsistenz) | child | service (protocol server) | request-response (NUT-Client-Kommandos) | `components/nut_server/nut_server.cpp:679-684` (`handle_fsd()`), `:890-894` (`ups.delay.*`), `:1053-1082` (`get_ups_status()`) | exact |
| `eaton-ellipse-eco.yaml` (neue `button:`/`number:`/`sensor:`/`binary_sensor:`-Einträge) | parent | config | request-response | `eaton-ellipse-eco.yaml:520-535` (bestehende `button:`-Sektion inkl. `platform: restart` und `platform: ups_hid`) | exact |
| `tests/shutdown_return_*_test.sh` (neue statische Regressionstests) | parent | test | batch (statische Regex-Prüfung) | `tests/recovery_entkopplung_test.sh` | exact |

## Pattern Assignments

### `components/ups_hid/control_button.h/.cpp` [child] (controller, request-response)

**Analog:** `components/ups_hid/control_button.cpp`

**Imports pattern** (lines 1-9):
```cpp
#include "control_button.h"

#ifdef USE_BUTTON
#include "constants_ups.h"
#include "esphome/core/log.h"

namespace esphome {
namespace ups_hid {

static const char *const BUTTON_TAG = "ups_hid.button";
```

**Watchdog/LoopBudget pattern (Auth-Äquivalent für Geräte-Schreibzugriffe)** (lines 46-53):
```cpp
// Ein Knopfdruck laeuft aus der API-Schleife heraus auf dem Loop-Task, also unter
// demselben Task-Watchdog wie update() (5 s, PANIC=y). Die Aktionen darunter setzen
// bis zu drei Control-Transfer ab ... jeden mit protocol_timeout (konfiguriert 15 s).
// Ohne diese Klammer waere ein stummes Geraet ein Panik-Neustart per Knopfdruck ...
UpsHidComponent::LoopBudget budget(parent_, UpsHidComponent::LoopBudget::Art::EINZELAKTION);

bool success = false;
```

**Core dispatch pattern** (lines 21-45, 55-75):
```cpp
void UpsHidButton::press_action() {
  if (!parent_) { ESP_LOGE(BUTTON_TAG, log_messages::NO_PARENT_COMPONENT); return; }
  if (!parent_->is_connected()) {
    ESP_LOGW(BUTTON_TAG, "UPS not connected, cannot execute %s action: %s", ...);
    return;
  }
  UpsData ups_data = parent_->get_ups_data();
  if (ups_data.device.detected_protocol == DeviceInfo::PROTOCOL_UNKNOWN) { ... return; }
  auto active_protocol = parent_->get_active_protocol();
  if (!active_protocol) { ESP_LOGE(BUTTON_TAG, "No active protocol available"); return; }
  // ... LoopBudget hier ...
  if (button_type_ == BUTTON_TYPE_BEEPER) {
    if (beeper_action_ == beeper::ACTION_ENABLE) { success = active_protocol->beeper_enable(); }
    // ... else if Ketten pro Aktion ...
    if (success) { ESP_LOGI(...); } else { ESP_LOGW(...); }
  }
}
```

**Copy for R1/R6:** neuer Zweig `else if (button_type_ == BUTTON_TYPE_POWER) { ... }` nach demselben Muster — Nullchecks, LoopBudget bereits vor dem `if`-Block vorhanden (nicht duplizieren), feste Reihenfolge `set_start_delay()` vor `set_shutdown_delay()` für `shutdown_return`, beide `-1` für `cancel`.

**dump_config-Erweiterung** (lines 13-19): drittes `else if (button_type_ == BUTTON_TYPE_POWER)`.

---

### `components/ups_hid/button.py` [child] (config/schema)

**Analog:** `components/ups_hid/button.py`

**Full existing schema pattern** (lines 1-40):
```python
CONF_BEEPER_ACTION = "beeper_action"
CONF_TEST_ACTION = "test_action"

BEEPER_ACTIONS = {"enable": "enable", "disable": "disable", "mute": "mute", "test": "test"}
TEST_ACTIONS = {"battery_quick": "battery_quick", ...}

def validate_button_config(config):
    beeper_action = config.get(CONF_BEEPER_ACTION)
    test_action = config.get(CONF_TEST_ACTION)
    if beeper_action is not None and test_action is not None:
        raise cv.Invalid("Cannot specify both 'beeper_action' and 'test_action' on the same button")
    if beeper_action is None and test_action is None:
        raise cv.Invalid("Must specify either 'beeper_action' or 'test_action'")
    return config
```

**Copy for R1/R6 (Pitfall 4 aus RESEARCH.md beachten):** `CONF_POWER_ACTION = "power_action"`, `POWER_ACTIONS = {"shutdown_return": ..., "cancel": ...}`; `validate_button_config` MUSS auf "genau einer von drei" verallgemeinert werden (nicht nur einen neuen Sonderfall danebensetzen), sonst sind `beeper_action` + `power_action` gleichzeitig unbemerkt gültig.

---

### `components/ups_hid/control_number.h/.cpp` [child] (model/state)

**Analog:** `components/ups_hid/control_number.cpp`

**Current (to be replaced) write-through pattern** (lines 20-58):
```cpp
void UpsControlNumber::control(float value) {
  ESP_LOGI(TAG_NUMBER, "Setting %s to %.0f", this->number_type_to_string(), value);
  if (this->parent_ == nullptr) { ESP_LOGW(...); return; }
  UpsHidComponent::LoopBudget budget(this->parent_, UpsHidComponent::LoopBudget::Art::EINZELAKTION);
  bool success = false;
  switch (this->number_type_) {
    case NUMBER_DELAY_SHUTDOWN:
      success = this->parent_->set_shutdown_delay(static_cast<int>(value));
      break;
    // ...
  }
  if (success) { this->publish_state(value); } else { ESP_LOGW(...); this->parent_->request_delay_refresh(); }
}
```

**Copy for D-01/D-02:** `control()` für `NUMBER_DELAY_SHUTDOWN`/`NUMBER_DELAY_START` schreibt künftig NUR noch `this->publish_state(value)` (+ optional NVS via ESPHome `restore_value: true` in number.py, kein manuelles `ESPPreferenceObject` nötig, da der ESPHome-`number`-Platform-Mechanismus das bereits mitbringt) — kein `set_shutdown_delay()`/`set_start_delay()`-Aufruf mehr, kein `LoopBudget` mehr nötig für diese beiden Typen (kein USB-Zugriff). `NUMBER_DELAY_REBOOT`/`NUMBER_BATTERY_CHARGE_LOW` bleiben unverändert (schreiben weiterhin direkt, sind nicht Teil dieser Phase).

**setup() bleibt Logging-Stub** (lines 11-14) — unverändert, bereits R4-konform (kein Schreibzugriff beim Boot).

---

### `components/ups_hid/number.py` [child] (config/schema)

**Analog:** `components/ups_hid/number.py`

**Existing per-type metadata pattern** (lines 27-51):
```python
NUMBER_TYPES = {
    "shutdown": {
        "enum": NumberType.NUMBER_DELAY_SHUTDOWN,
        "unit": UNIT_SECOND,
        "device_class": DEVICE_CLASS_DURATION,
        "min_value": 0,
        "max_value": 600,
        "step": 10,
    },
    "start": { ... "min_value": 0, "max_value": 600, ... },
    ...
}
```

**Copy for D-01:** `min_value`/`max_value`/`step` bleiben (Soll-Wert-Bereich unverändert sinnvoll), Default über `restore_value: True` + einen expliziten Startwert in der YAML-Nutzung (60/30), nicht im Schema selbst hart einprogrammieren (Kommentar in Zeile 32-34 des Originals gilt weiter: "NICHT als Schema-Defaults, sonst kann der YAML-Wert nie greifen").

---

### `components/ups_hid/protocol_eaton.h/.cpp` [child] (service/parser)

**Analog:** `components/ups_hid/protocol_eaton.cpp:979-1028` (Parser), `:1573-1651` (Setter, unverändert wiederverwendbar)

**Current default-substitution pattern (D-03 entfernt genau das)** (lines 979-1000):
```cpp
void EatonProtocol::parse_delay_shutdown_report(const HidReport &report, UpsData &data) {
  if (report.data.size() < 5) { ESP_LOGW(...); return; }
  int32_t delay_raw = static_cast<int32_t>(report.data[1] | (report.data[2] << 8) |
                                            (report.data[3] << 16) | (report.data[4] << 24));
  if (delay_raw == -1) {
    data.config.delay_shutdown = defaults::EATON_SHUTDOWN_DELAY_SEC;  // <- D-03: entfernen
    ESP_LOGD(EATON_TAG, "UPS delay shutdown: %d seconds (default, raw: %d)", ...);
  } else {
    data.config.delay_shutdown = delay_raw;
    ESP_LOGI(EATON_TAG, "UPS delay shutdown: %d seconds (raw: %d)", ...);
  }
}
```

**Copy for D-03:** Zweig `if (delay_raw == -1)` komplett auf `data.config.delay_shutdown = delay_raw; ESP_LOGI(...)` reduzieren (kein Default-Ersatz mehr) — 32-Bit-Extraktion und Größenprüfung bleiben identisch, nur die `-1`-Sonderbehandlung entfällt. Gleiches Muster für `parse_delay_start_report()`.

**Setter — komplett wiederverwendbar, kein Copy nötig** (lines 1573-1651, `set_shutdown_delay`), Bereichsprüfung `seconds < -1 || seconds > 600` MUSS von den neuen Aufrufern (Button-Handler) durchlaufen werden, nicht umgangen werden (Security V5, siehe RESEARCH.md).

**R8 unit-mismatch fix location:** `data.battery.runtime_minutes` wird in `parse_battery_runtime_report()` (~Zeile 619) durch `/ 60.0f` erzeugt — der neue R8-Vergleich muss `runtime_minutes * 60.0f` gegen `delay_shutdown` (Sekunden) rechnen, nicht direkt vergleichen.

---

### `components/ups_hid/ups_hid.h/.cpp` [child] (controller/event-driven)

**Analog:** `components/ups_hid/ups_hid.cpp:1080-1150` (LB-Sperre für Erholungsstufe 4 — nutzt dieselben Bausteine)

**Core freshness-gated condition pattern** (lines 1114-1122):
```cpp
if (ups_data_fresh() && is_low_battery()) {
  const char *grund = "die USV meldet gerade LB, ...";
  if (reboot_blocked_logged_ != grund) {
    reboot_blocked_logged_ = grund;
    ESP_LOGE(TAG, "Erholung Stufe 4 gesperrt (%s): %s", ausloeser, grund);
  }
  return;
}
```

**Copy for D-06/D-07/D-08 (Flankenlogik):** gleiches Gerüst — `ups_data_fresh()` als Torwächter, ein Membervariable für zuletzt gesehenen frischen Zustand (`last_condition_seen_fresh_`, Analog zu `reboot_blocked_logged_` als persistenter Member zwischen `update()`-Aufrufen), Log nur bei Zustandswechsel (Deduplizierung wie `reboot_blocked_logged_ != grund`). Neue Stelle: direkt nach dem bestehenden Lesezyklus in `update()`, gleiche Ebene wie diese LB-Sperre.

**Wiederverwendbare Bausteine, keine Neuimplementierung:** `ups_data_fresh()`, `is_on_battery()`, `is_low_battery()` — Signaturen unverändert übernehmen.

---

### `components/ups_hid/binary_sensor.py` [child] (component/config)

**Analog:** `components/ups_hid/binary_sensor.py`

**Existing type-table pattern** (lines 24-46):
```python
BINARY_SENSOR_TYPES = {
    "online": {"device_class": DEVICE_CLASS_CONNECTIVITY},
    "on_battery": {"device_class": DEVICE_CLASS_BATTERY},
    "low_battery": {"device_class": DEVICE_CLASS_BATTERY},
    "fault": {"device_class": DEVICE_CLASS_PROBLEM},
    "overload": {"device_class": DEVICE_CLASS_POWER},
    "charging": {"device_class": DEVICE_CLASS_BATTERY_CHARGING},
    # Kommentar erklaert Wahl der device_class gegenueber Alternativen
}
```

**Copy for D-14 ("USV-Ausgang an"):** neuer Eintrag z. B. `"output_on": {"device_class": DEVICE_CLASS_POWER}` nach demselben Muster inkl. erklärendem Kommentar zur Quelle (Output Voltage-Schwelle vs. Countdown-Zustand, A2 aus RESEARCH.md als offene Prämisse dokumentieren).

---

### `eaton-ellipse-eco.yaml` [parent] (config)

**Analog:** `eaton-ellipse-eco.yaml:518-535`

**Existing button section pattern**:
```yaml
button:
  # Fernneustart. ... [Begründungskommentar, warum dieser Knopf existiert]
  - platform: restart
    name: "Restart"

  - platform: ups_hid
    ups_hid_id: ups_monitor
    beeper_action: disable
    name: "Beeper Disable"
```

**Diagnostic timestamp sensor pattern** (lines 248-263):
```yaml
  - platform: template
    name: "Letzter erfolgreicher Lesezyklus"
    device_class: timestamp
    entity_category: diagnostic
    # Lambda liefert leeren Wert, solange SNTP nicht synchron/kein Erfolg
```

**Copy for R1/R6/R7/D-13/D-14/D-15:** neue `button:`-Einträge `platform: ups_hid` mit `power_action: shutdown_return` / `power_action: cancel`, klar unterscheidbarer `name:` von "Restart" (Pitfall 5 — z. B. "USV Power-Cycle auslösen" statt "Shutdown"). Neue Diagnose-`sensor:`/`text_sensor:`-Einträge nach dem Zeitstempel-Muster für Trigger-Zeitpunkt (`device_class: timestamp`), Auslöser (text_sensor, analog "Komponenten-SHA"-Muster ohne device_class), R8-Warnung (binary_sensor oder text_sensor).

---

### `tests/*_test.sh` [parent] (test, batch)

**Analog:** `tests/recovery_entkopplung_test.sh`

**Structure** (lines 1-30):
```bash
#!/usr/bin/env bash
# [Docstring: was und warum, mit Verweis auf Requirement/Decision-ID]
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="${ROOT}/esphome-components/components/ups_hid"
if [[ ! -d "$SRC" ]]; then echo "FAIL - Komponentenquellen fehlen: ${SRC}" >&2; exit 1; fi

python3 - "$ROOT" "$SRC" <<'PY'
import re, sys, pathlib
root = pathlib.Path(sys.argv[1]); src = pathlib.Path(sys.argv[2])
failures = 0
def ok(msg): print(f"ok   - {msg}")
def fail(msg):
    global failures
    print(f"FAIL - {msg}"); failures += 1
# ... Regex-Assertions ...
sys.exit(1 if failures else 0)
PY
```

**Copy for:** Regressionstest der Button-Reihenfolge R1 (`set_start_delay` vor `set_shutdown_delay` im Quelltext), Regressionstest D-03 (kein `defaults::EATON_..._DELAY_SEC`-Ersatz mehr im Parser), Regressionstest R8-Einheitenkorrektur (`runtime_minutes * 60`-Muster im Vergleich vorhanden).

## Shared Patterns

### LoopBudget-Klammer für Mehrfach-Transfers
**Source:** `components/ups_hid/control_button.cpp:52`, `components/ups_hid/control_number.cpp:29`
**Apply to:** `control_button.cpp` (neuer `BUTTON_TYPE_POWER`-Zweig), NICHT mehr für die umgebauten Number-Typen `shutdown`/`start` (kein USB-Zugriff mehr).
```cpp
UpsHidComponent::LoopBudget budget(parent_, UpsHidComponent::LoopBudget::Art::EINZELAKTION);
```

### Freshness-gated Zustandsprüfung
**Source:** `components/ups_hid/ups_hid.cpp:1114` (`ups_data_fresh() && is_low_battery()`)
**Apply to:** Flankenlogik in `ups_hid.cpp` (D-06), FSD-Kopplung in `nut_server.cpp` (D-10, analog zu `get_ups_status()`'s eigenem `ups_data_fresh()`-Guard in Zeile 1057-1059).

### Deduplizierte Logs bei Zustandswechsel
**Source:** `components/ups_hid/ups_hid.cpp:1116-1119` (`if (reboot_blocked_logged_ != grund) { ...; ESP_LOGE(...); }`)
**Apply to:** R7-Logging — Trigger/Cancel/Boot-Auslösung sollen nicht bei jedem Poll erneut loggen, sondern nur beim tatsächlichen Übergang.

### Bereichsprüfung vor HID-Schreibzugriff
**Source:** `components/ups_hid/protocol_eaton.cpp:1580-1584` (`seconds < -1 || seconds > 600`)
**Apply to:** Alle neuen Aufrufer von `set_shutdown_delay()`/`set_start_delay()` (Button-Handler) dürfen diese Prüfung nicht durch ungeprüfte Werte umgehen — Security V5 laut RESEARCH.md.

## No Analog Found

Keine — alle Ziel-Dateien haben einen direkten (gleiche Datei, neuer Zweig) oder sehr nahen (gleiche Datei-Familie, gleiches Schema-Muster) Analogpunkt im Codebestand.

## Metadata

**Analog search scope:** `esphome-components/components/ups_hid/`, `esphome-components/components/nut_server/`, `eaton-ellipse-eco.yaml`, `tests/`
**Files scanned:** control_button.{h,cpp}, control_number.{h,cpp}, button.py, number.py, protocol_eaton.{h,cpp}, ups_hid.{h,cpp}, binary_sensor.py, nut_server.cpp, eaton-ellipse-eco.yaml, tests/recovery_entkopplung_test.sh
**Pattern extraction date:** 2026-09-16
**Tracked-source verification:** `git ls-files` run inside `esphome-components/` submodule confirmed all `[child]` analog paths tracked; `eaton-ellipse-eco.yaml` confirmed tracked in parent repo.
