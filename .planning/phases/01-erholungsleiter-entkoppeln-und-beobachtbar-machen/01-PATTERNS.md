# Phase 1: Erholungsleiter entkoppeln und beobachtbar machen - Pattern Map

**Mapped:** 2026-08-23
**Files analyzed:** 12
**Analogs found:** 12 / 12 (alle Analoga stammen aus derselben Datei bzw. demselben Dreiergespann — diese Phase erweitert überwiegend Bestehendes, statt neue Strukturen einzuführen)

**Zwei Repos:** Kind-Repo `esphome-components/` (C++/Python, gitignored, Zweig `fix/hid-robustheit`) und Eltern-Repo (YAML/Bash). Beide Tabellen unten sind entsprechend getrennt zu lesen; Commits gehen getrennt.

## File Classification

| New/Modified File | Role | Data Flow | Closest Analog | Match Quality |
|---|---|---|---|---|
| `esphome-components/components/ups_hid/ups_hid.h` | model/service (Zustandsmaschine + Header) | event-driven | dieselbe Datei — `RecoveryStage`/`RecoveryPolicy`/`RecoveryState`/`RebootBudget` (Z. 66–160), `set_usb_recovery()` (Z. 188) | exact (Erweiterung derselben Strukturen) |
| `esphome-components/components/ups_hid/ups_hid.cpp` | service (Polling-Loop, Zustandsmaschine) | event-driven | dieselbe Datei — `maybe_start_port_power_cycle()`/`poll_port_power_cycle()` (Z. 612–743) als Vorlage für den Guard, `maybe_start_reboot()` (Z. 918–1116) als Ort des neuen Auslösers, `abandon_recovery_stage()` (Z. 318–392) als Ort des Enum-Fehlergrunds, `load_reboot_budget()`/`persist_reboot_budget()` (Z. 1119–1193) als NVS-Vorlage | exact |
| `esphome-components/components/ups_hid/constants_ups.h` | config (Konstanten-Header) | — | dieselbe Datei, `namespace recovery { ... }` (Z. 55 ff.) | exact |
| `esphome-components/components/ups_hid/sensor.py` | route/config (ESPHome-Plattform-Schema) | request-response (Config → Codegen) | dieselbe Datei — `SENSOR_TYPES["usb_recovery_cycles"]`/`["seconds_since_last_read"]` (Z. 161–194), Validator-Muster (Z. 198–247) | exact |
| `esphome-components/components/ups_hid/text_sensor.py` | route/config | request-response | dieselbe Datei — `TEXT_SENSOR_TYPES` Eintrag `"last_recovery"`/`"usb_state"` (Z. 32–39) | exact |
| `esphome-components/components/ups_hid/binary_sensor.py` | route/config | request-response | dieselbe Datei — `BINARY_SENSOR_TYPES["usb_recovery_given_up"]` (Z. 46–53) | role-match (nur falls ein neuer binary_sensor-Typ nötig wird) |
| `esphome-components/components/ups_hid/__init__.py` | config (CONFIG_SCHEMA + Codegen) | request-response | dieselbe Datei — `CONF_USB_RECOVERY`-Schema-Eintrag (Z. 174–186), `to_code()` (Z. 206–221), `validate_type_defaults()`/`apply_type_defaults()` (Z. 64–98) | exact |
| `/home/claude/eaton/eaton-ellipse-eco.yaml` | config (YAML-Wiring) | request-response | dieselbe Datei — `ups_hid:`-Block (Z. 68–87), Diagnose-`sensor:`-Block (Z. 181–234), `text_sensor:`-Block `usb_state`/`last_recovery` (Z. 304–324) | exact |
| `/home/claude/eaton/build.sh` | utility (Build-Wrapper) | batch/CLI | dieselbe Datei — `docker run`-Argumentaufbau (Z. 56–92) | exact |
| `/home/claude/eaton/upload.sh` | utility (Deploy-/Verify-Skript) | batch/CLI | dieselbe Datei — `build_time`-Ermittlung (Z. 70–78) und Banner-Vergleich (Z. 88–134) | exact |
| `docs/hid-robustheit.md` | doc | — | bestehende Abschnittsstruktur (§ 5, § 7, § 8, § 10.6) — kein Code-Analog nötig, Format ist Prosa mit Codeverweisen | role-match |
| `esphome-components/components/ups_hid/transport_simulation.h/.cpp` | (nur zur Kenntnis — NICHT ändern) | — | — | n/a — Pitfall 5: liefert kein Erfolgs-Vortäuschen für Stufe 2/3, Recovery-Leiter bleibt gerätefern nicht behavioral testbar |

## Pattern Assignments

### `esphome-components/components/ups_hid/ups_hid.h` (model, event-driven)

**Analog:** dieselbe Datei, Abschnitt „Erholung nach einem USB-Ausfall" (Z. 66–239) und `RebootBudget` (Z. 133–160)

**Compile-Guard-Konvention** (Projektkonvention aus CLAUDE.md, nicht aus dieser Datei, aber hier anzuwenden):
```cpp
// Conditional includes: #ifdef USE_SENSOR, #ifdef USE_ESP32 (bereits im Header verwendet, Z. 9-22)
```
→ Für den neuen Stufe-3-Guard folgt die Recherche (Pattern 1 in RESEARCH.md) demselben Stil: reines `#ifndef`/`#define` direkt im Header, analog zu bestehenden `#ifdef USE_*`-Blöcken.

**RecoveryState / total_attempts** (Z. 128–132) — Quelle für DIAG-01:
```cpp
struct RecoveryState {
  uint32_t last_attempt_ms{0};
  uint32_t attempts{0};
  uint32_t total_attempts{0};   // ueber die gesamte Laufzeit; reine Historie, wird nie geloescht
};
```
Neuer Getter folgt exakt dem Muster von `millis_since_last_read()` (öffentlicher, thread-sicherer Read-Only-Getter ohne Lock, da `recovery_[]` nur im Loop-Task geschrieben wird) — siehe Code-Beispiel in RESEARCH.md „Neuer Getter für DIAG-01":
```cpp
uint32_t get_recovery_total_attempts(RecoveryStage stage) const {
  const uint8_t idx = static_cast<uint8_t>(stage);
  if (idx == 0 || idx >= RECOVERY_STAGE_COUNT) {
    return 0;
  }
  return recovery_[idx].total_attempts;
}
```

**NVS-Struct-Muster für RECOV-04** (`RebootBudget`, Z. 133–160) — falls das Enum aus DIAG-02 den Neustart überleben soll, folgt es demselben Aufbau: `magic`-Erkennungsmarke zuerst, dann die eigentlichen Felder, mit ausführlichem deutschen Kommentar zur Begründung „warum NVS und nicht RAM":
```cpp
struct RebootBudget {
  uint32_t magic;         // Erkennungsmarke; unbeschriebenes NVS darf kein Budget vortaeuschen
  uint32_t consecutive;
  uint32_t window_ms;
  uint32_t window_count;
  uint32_t total;
  uint32_t given_up;
  char reason[128];       // Beweissicherung: Zustand unmittelbar vor dem letzten Neustart
};
static constexpr uint32_t REBOOT_BUDGET_MAGIC = 0x52425534;  // "RBU4"
```

**Kommentar-Pflicht (D-01/D-03):** Der bestehende Kommentar an `set_usb_recovery()` (Z. 173–188) beschreibt heute die gekoppelte Stufe-3/4-Logik und muss mit der Entkopplung inhaltlich neu geschrieben werden — nicht nur der Code, auch die Begründung im Kommentar ist "lebender Code" in diesem Projekt (CLAUDE.md: „Non-obvious design decisions ... German language preferred").

---

### `esphome-components/components/ups_hid/ups_hid.cpp` (service, event-driven)

**Analog:** dieselbe Datei — drei Stellen sind die direkten Vorlagen.

**1. Compile-Guard-Anwendungsmuster** (Vorlage: der bestehende `usb_recovery_`-Gate an `ups_hid.cpp:625`):
```cpp
// ups_hid.cpp:625 (maybe_start_port_power_cycle())
if (!usb_recovery_) {
  return;
}
```
wird nach RESEARCH.md Pattern 1 zu einem Compile-Zeit-Guard um die ganze Funktion samt Aufrufstelle in `update()`:
```cpp
#if UPS_HID_ENABLE_PORT_POWER_CYCLE
  if (recovery_stage_ == RecoveryStage::PORT_POWER_CYCLE) {
    // ... bestehende Logik unveraendert ...
  }
#endif
  maybe_start_protocol_redetect();
  maybe_start_device_reopen();
#if UPS_HID_ENABLE_PORT_POWER_CYCLE
  maybe_start_port_power_cycle();
#endif
  maybe_start_reboot();
```

**2. Neuer Auslöser in `maybe_start_reboot()`** (Z. 918–1116) — Ersatz für den bestehenden Vier-Auslöser-Block:
```cpp
// ups_hid.cpp:933-964 -- ZU ERSETZENDE Auslöser (by_stage3, by_stuck, by_stage3_done):
const bool by_stage3 = reboot_requested_;
...
const bool by_stuck = transport_ && transport_->port_power_result() == PortPowerResult::PENDING;
...
const bool by_stage3_done = recovery_[stage3].attempts >= RECOVERY_POLICY[stage3].max_attempts;

if (!by_stage3 && !by_age && !by_stuck && !by_stage3_done) {
  return;
}
```
Neu (D-04, RESEARCH.md Pattern 2), Zeitrechnung gegen `RECOVERY_POLICY[REOPEN_DEVICE]` verifiziert (~3–4 min):
```cpp
const uint8_t stage2 = static_cast<uint8_t>(RecoveryStage::REOPEN_DEVICE);
const bool by_stage2_exhausted =
    recovery_[stage2].attempts >= RECOVERY_POLICY[stage2].max_attempts;

const uint32_t age_ms = millis_since_last_read();
const uint32_t ohne_read_ms = (age_ms == UINT32_MAX) ? millis() : age_ms;
const bool by_age = cycles_since_read_ >= recovery::STAGE4_TRIGGER_INTERVALS &&
                    ohne_read_ms >= recovery::STAGE4_TRIGGER_MS;

if (!by_stage2_exhausted && !by_age) {
  return;
}
```
**LB-Sperre unverändert übernehmen** (D-07/D-08, bereits korrekt implementiert, Z. 985–1011):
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
**Budget-Sperre und Buchung unverändert übernehmen** (Z. 1013–1116) — nur `ausloeser`-Text (Z. 980–983) an die neuen Auslösernamen anpassen.

**3. Enum-Fehlergrund in `abandon_recovery_stage()`** (Z. 318–392) — heutiger Freitext-Parameter `grund` bleibt für `last_recovery` bestehen (D-11); Enum wird zusätzlich gesetzt:
```cpp
void UpsHidComponent::abandon_recovery_stage(RecoveryStage stage, const char *grund) {
  switch (stage) {
    case RecoveryStage::REDETECT_PROTOCOL:
      redetect_protocol_.reset();
      redetect_slice_ = 0;
      break;
    case RecoveryStage::REOPEN_DEVICE:
      if (transport_ != nullptr) {
        transport_->abandon_device_reopen();
      }
      reopen_blocked_inflight_ = false;
      break;
    ...
  }
}
```
Aufrufstellen mit Freitext-Gründen als Quelle für die Enum-Werte (Z. 392, 403, 420, 541, 580, 708, 733):
```cpp
abandon_recovery_stage(stage, "Transport meldet getrennt, es kommt keine Scheibe mehr");
abandon_recovery_stage(stage, "kein Transport mehr, der den Zyklus beantworten koennte");
abandon_recovery_stage(stage, "Zeitdeckel ueberschritten, die Stufe kommt nicht zum Ende");
abandon_recovery_stage(RecoveryStage::REOPEN_DEVICE, "kein Transport mehr");
abandon_recovery_stage(RecoveryStage::REOPEN_DEVICE, "der usb_client_task antwortet nicht");
```

**4. NVS-Persistenzmuster (RECOV-04)** — Vorlage `load_reboot_budget()`/`persist_reboot_budget()`/`save_reboot_budget()` (Z. 1119–1193), exakter Ablauf:
```cpp
void UpsHidComponent::load_reboot_budget() {
  reboot_budget_pref_ = global_preferences->make_preference<RebootBudget>(fnv1_hash("ups_hid_reboot_budget"));
  RebootBudget gelesen{};
  if (!reboot_budget_pref_.load(&gelesen) || gelesen.magic != REBOOT_BUDGET_MAGIC) {
    reboot_budget_ = RebootBudget{};
    reboot_budget_.magic = REBOOT_BUDGET_MAGIC;
    ESP_LOGD(TAG, "Erholung Stufe 4: kein abgelegtes Neustart-Budget, es faengt bei null an");
    return;
  }
  gelesen.reason[sizeof(gelesen.reason) - 1] = '\0';   // Fremde Daten nie ungeprueft als String
  reboot_budget_ = gelesen;
  ...
}

bool UpsHidComponent::persist_reboot_budget(const RebootBudget &budget, bool sofort_schreiben) {
  RebootBudget ablage = budget;
  ablage.magic = REBOOT_BUDGET_MAGIC;
  if (!reboot_budget_pref_.save(&ablage)) {
    ESP_LOGE(TAG, "... liess sich nicht ablegen ...");
    return false;
  }
  if (!sofort_schreiben) {
    return true;
  }
  if (!global_preferences->sync()) {   // sync() erzwungen VOR dem Neustart, sonst verloren
    ESP_LOGE(TAG, "... liess sich nicht ins NVS schreiben");
    return false;
  }
  return true;
}
```
**Fazit für RECOV-04:** Kein neuer Mechanismus nötig — falls „Stufe + Ergebnis überlebt Neustart" über `RebootBudget.reason` hinausgeht (z. B. das Enum selbst), erweitert man **dasselbe** `RebootBudget`-Struct um ein Feld (z. B. `uint8_t last_stage`) und folgt exakt `load_reboot_budget()`/`persist_reboot_budget()` — kein zweiter Preference-Key, keine zweite Sync-Logik.

**Aufrufkette in `update()`** — Reihenfolge der `maybe_start_*()`-Aufrufe (Z. 463–480) bleibt der Fixpunkt, an dem der Guard aus Pattern 1 eingefügt wird.

---

### `esphome-components/components/ups_hid/constants_ups.h` (config)

**Analog:** dieselbe Datei, `namespace recovery { ... }` (ab Z. 55)

Bestehende Konstanten als Zeitrechnungs-Referenz:
```cpp
static constexpr uint32_t STAGE2_TRIGGER_INTERVALS = 9;   // 90s bei update_interval 10s
static constexpr uint32_t STAGE3_TRIGGER_INTERVALS = 15;  // entfaellt mit dem Guard
static constexpr uint32_t STAGE4_TRIGGER_MS = 1800000;    // 30 min, by_age bleibt
static constexpr uint32_t STAGE4_TRIGGER_INTERVALS = 4;
static constexpr uint32_t REBOOT_MAX_CONSECUTIVE = 2;      // je Ausfall
static constexpr uint32_t REBOOT_MAX_PER_WINDOW = 3;       // je 24h
```
Kandidatenort für `enum class RecoveryFailureReason` (Claude's Discretion, siehe D-Ermessen in CONTEXT.md): direkt in dieser Datei, außerhalb von `namespace recovery`, mit demselben Kommentarstil (deutsch, Begründung vor der Deklaration) wie die übrigen Konstantenblöcke.

---

### `esphome-components/components/ups_hid/sensor.py` (config, request-response)

**Analog:** dieselbe Datei — `usb_recovery_cycles`/`usb_recovery_reboots`/`seconds_since_last_read` (Z. 161–194) sind das direkte Muster für die drei neuen DIAG-01-Zähler je Stufe.

**Core-Pattern (SENSOR_TYPES-Eintrag)**:
```python
"usb_recovery_cycles": {
    "state_class": STATE_CLASS_TOTAL_INCREASING,
    "accuracy_decimals": 0,
},
```
Neue Einträge (DIAG-01, aus RESEARCH.md Code-Beispiel übernehmbar):
```python
"recovery_errors_stage1": {
    "state_class": STATE_CLASS_TOTAL_INCREASING,
    "accuracy_decimals": 0,
},
"recovery_errors_stage2": {
    "state_class": STATE_CLASS_TOTAL_INCREASING,
    "accuracy_decimals": 0,
},
# Stufe 3 entfaellt (D-01) -- kein Sensor-Typ dafuer auf dieser Hardware.
"recovery_errors_stage4": {
    "state_class": STATE_CLASS_TOTAL_INCREASING,
    "accuracy_decimals": 0,
},
```
**Validator-Pflicht (kritisch, D-Ermessen betrifft NICHT diese Regel):**
```python
_TYPE_DEFAULT_KEYS = {
    "unit": (CONF_UNIT_OF_MEASUREMENT, sensor.validate_unit_of_measurement),
    "device_class": (CONF_DEVICE_CLASS, sensor.validate_device_class),
    "state_class": (CONF_STATE_CLASS, sensor.validate_state_class),
    "accuracy_decimals": (CONF_ACCURACY_DECIMALS, sensor.validate_accuracy_decimals),
}
validate_type_defaults("sensor.py", "SENSOR_TYPES", SENSOR_TYPES, _TYPE_DEFAULT_KEYS)
```
Jeder neue Schlüssel in einem `SENSOR_TYPES`-Eintrag MUSS in `_TYPE_DEFAULT_KEYS` vorkommen, sonst bricht `validate_type_defaults()` beim Laden hart (das ist beabsichtigt — reproduziert sonst den historischen `accuracy_decimals`-Bug aus ARBEITSSTAND.md).

**to_code()-Muster** (Z. 250–257), unverändert zu übernehmen — kein neuer Code nötig, nur neue `type:`-Werte:
```python
async def to_code(config):
    parent = await cg.get_variable(config[CONF_UPS_HID_ID])
    var = await sensor.new_sensor(config)
    await cg.register_component(var, config)
    sensor_type = config[CONF_TYPE]
    cg.add(var.set_sensor_type(sensor_type))
    cg.add(parent.register_sensor(var, sensor_type))
```

---

### `esphome-components/components/ups_hid/text_sensor.py` (config, request-response)

**Analog:** dieselbe Datei — `"last_recovery"`/`"usb_state"` (Z. 32–39)

```python
TEXT_SENSOR_TYPES = [
    ...
    "usb_state",
    "last_recovery",
]
```
Neuer Eintrag für DIAG-02 (`last_recovery_reason`) folgt exakt demselben Listen-Muster — `TEXT_SENSOR_TYPES` ist hier bewusst eine flache Liste ohne Vorgaben-Dict (kein `device_class` zulässig laut Pitfall 3 aus RESEARCH.md — `text_sensor` kennt nur `timestamp`/`date` als `device_class`, DIAG-02 braucht keinen). `entity_category: diagnostic` wird ausschließlich in der YAML gesetzt (siehe Eltern-Repo-Pattern unten), nicht hier in Python.

`CONFIG_SCHEMA`/`to_code()` (Z. 42–57) bleiben unverändert — reine Listenerweiterung.

---

### `esphome-components/components/ups_hid/binary_sensor.py` (config, request-response)

**Analog:** dieselbe Datei — `"usb_recovery_given_up"` (Z. 46–53), einziger Typ ohne Bezug zu den USV-Reportdaten, direkte Blaupause für einen weiteren reinen-Zustandsflag-Typ, falls die Phase einen braucht:
```python
"usb_recovery_given_up": {
    "device_class": DEVICE_CLASS_PROBLEM,
},
```
`_TYPE_DEFAULT_KEYS = {"device_class": (CONF_DEVICE_CLASS, binary_sensor.validate_device_class)}` — dieselbe Validator-Pflicht wie bei `sensor.py`.

---

### `esphome-components/components/ups_hid/__init__.py` (config, request-response)

**Analog:** dieselbe Datei — `CONF_USB_RECOVERY`-Handling (Z. 21, 174–186, 210–211)

**Config-Key-Konstante:**
```python
CONF_USB_RECOVERY = "usb_recovery"
```
**Schema-Eintrag mit ausführlichem Begründungskommentar (D-02: Umbenennung nötig, Doppelbedeutung entfällt):**
```python
cv.Optional(CONF_USB_RECOVERY, default=False): cv.boolean,
```
**to_code()-Verdrahtung:**
```python
cg.add(var.set_usb_recovery(config[CONF_USB_RECOVERY]))
```
Für die Entkopplung (D-02) wird dieser Key umbenannt bzw. bekommt einen neuen, präziseren Namen (z. B. `usb_recovery_stage4` o. ä. — Claude's Discretion für den genauen Namen), mit demselben Schema-Kommentarstil wie das Original.

**Wiederverwendbare Selbsttest-Infrastruktur** (Z. 64–98), gemeinsam von `sensor.py`/`binary_sensor.py` genutzt:
```python
def validate_type_defaults(quelle, tabellenname, typen, vorgabe_schluessel): ...
def apply_type_defaults(config, typen, vorgabe_schluessel): ...
```
Kein neuer Code hier nötig, außer falls der Compile-Guard über `cg.add_define()` statt reinem `#define` realisiert wird (RESEARCH.md empfiehlt reines `#define`, siehe „Open Questions" Punkt 2) — dann wäre der Ansatzpunkt hier in `to_code()`.

---

### `/home/claude/eaton/eaton-ellipse-eco.yaml` (config, request-response)

**Analog:** dieselbe Datei — bestehender Diagnose-Sensor-Block (Z. 181–234) und `ups_hid:`-Block (Z. 68–87)

**Vollständiges Drei-Teile-Muster (Python-Typ → C++-Setter → YAML-Instanz) am Beispiel `usb_recovery_cycles`:**
1. Python (`sensor.py:183-186`): `"usb_recovery_cycles": {"state_class": STATE_CLASS_TOTAL_INCREASING, "accuracy_decimals": 0}`
2. C++ (`ups_hid.cpp`, `register_sensor()` + interner Setter — via `type:`-String verdrahtet, kein eigener C++-Setter pro Typ nötig)
3. YAML:
```yaml
  - platform: ups_hid
    ups_hid_id: ups_monitor
    type: usb_recovery_cycles
    name: "USB Recovery Cycles"
    entity_category: diagnostic
```

**Bereits vorhandene `entity_category: diagnostic`-Beispiele** (für DIAG-06, Muster fortzuschreiben):
```yaml
  - platform: ups_hid
    ups_hid_id: ups_monitor
    type: seconds_since_last_read
    name: "Sekunden seit letztem Lesezyklus"
    entity_category: diagnostic
```
Mit `filters:` bei verrauschten Werten (Muster für `free_heap_internal`, Z. 210–216):
```yaml
    filters:
      - delta: 256
```

**`ups_hid:`-Block, umzuschreibender Schalter (D-02/D-03):**
```yaml
ups_hid:
  id: ups_monitor
  update_interval: 10s
  protocol: auto
  protocol_timeout: 15s
  fallback_nominal_voltage: 230V
  usb_recovery: false
```
Der ausführliche Begründungskommentar davor (Z. 74–86) muss inhaltlich neu geschrieben werden, da er die alte Kopplung Stufe3+4 beschreibt.

**Fehlende Template-Sensor/Lambda-Analoga:** Diese YAML enthält **keinen** bestehenden `platform: template` mit Lambda auf `ups_hid`-Getter — DIAG-03 (Timestamp) und PROV-03 (SHA-Anzeige) sind laut RESEARCH.md die ersten Template-Sensoren dieser Art in diesem Projekt. Es gibt kein internes Vorbild; RESEARCH.md Pattern 4 (Timestamp-Lambda mit `id(sntp_time)` + `id(ups_monitor)->millis_since_last_read()`) und Pattern 5 (`logger.log`/Substitutions-`text_sensor`) sind die zu verwendende Vorlage — siehe „No Analog Found" unten.

**Substitutions-Block-Konvention** (Z. 1–3), Vorlage für den neuen `component_sha`-Default:
```yaml
substitutions:
  device_name: eaton-ellipse-eco
  friendly_name: "Eaton Ellipse ECO 1200"
```

---

### `/home/claude/eaton/build.sh` (utility, batch)

**Analog:** dieselbe Datei, `docker run`-Aufbau (Z. 56–92)

**Aktuelle Argumentreihenfolge (kritischer Befund aus RESEARCH.md — muss geändert werden, nicht nur angehängt):**
```bash
docker run "${docker_args[@]}" "$IMAGE" "$cmd" ${yaml:+"$yaml"} "$@"
```
`-s/--substitution` ist ein **globales** ESPHome-CLI-Flag und muss **vor** `$cmd` stehen. Neue Struktur (aus RESEARCH.md Pattern 5, dort bereits vollständig ausformuliert):
```bash
sub_args=()
if [[ "$cmd" =~ ^(compile|upload|run)$ ]] && [[ -d "${PROJECT_DIR}/esphome-components/.git" ]]; then
  sha="$(git -C "${PROJECT_DIR}/esphome-components" rev-parse --short=12 HEAD)"
  if ! git -C "${PROJECT_DIR}/esphome-components" diff --quiet HEAD 2>/dev/null || \
     ! git -C "${PROJECT_DIR}/esphome-components" diff --cached --quiet HEAD 2>/dev/null; then
    sha="${sha}-dirty"
  fi
  sub_args=( -s component_sha "$sha" )
fi
...
docker run "${docker_args[@]}" "$IMAGE" "${sub_args[@]}" "$cmd" ${yaml:+"$yaml"} "$@"
```
**Bestehende Konventionen zu übernehmen** (bereits in dieser Datei etabliert, nicht neu zu erfinden):
- `set -euo pipefail` bereits gesetzt (Z. 8)
- `cmd`-Whitelist-`case`-Prüfung (Z. 36–40) als Vorlage für die neue `[[ "$cmd" =~ ^(compile|upload|run)$ ]]`-Prüfung
- Fehlermeldungen nach stderr, `usage`-Funktion zuerst (bereits vorhandenes Skript-Muster laut CLAUDE.md-Konvention „Usage/help function first")

---

### `/home/claude/eaton/upload.sh` (utility, batch)

**Analog:** dieselbe Datei, `build_time_str`-Ermittlung und -Vergleich (Z. 70–134) — direkte Vorlage für den SHA-Vergleich (PROV-02)

**Ermittlungsmuster (Z. 70–78):**
```bash
build_time="$(grep -o 'build_time_str=.*' "$compile_log" | tail -1 | cut -d= -f2- | sed 's/[[:space:]]*$//')"
if [[ -z "$build_time" ]]; then
  echo "Fehler: keine build_time_str in der Bauausgabe gefunden -- ..." >&2
  exit 3
fi
```
**Vergleichsmuster gegen das Boot-Banner (Z. 91, 109–134):**
```bash
banner="$(grep -a -m1 'compiled on' "$boot_log" || true)"
...
if [[ -z "$banner" ]]; then
  echo "UNENTSCHIEDEN: im Zeitfenster kein Boot-Banner gesehen." >&2
  ...
  exit 4
fi

echo "    Banner: ${banner#*: }"
if [[ "$banner" == *"$build_time"* ]]; then
  echo "OK: Das Geraet faehrt den soeben gebauten Stand (${build_time})."
  exit 0
fi

echo "ALARM: STILLER ROLLBACK." >&2
...
exit 1
```
Der SHA-Vergleich (PROV-02) dupliziert exakt diese Struktur mit einem zweiten `grep`-Muster (z. B. `grep -a -m1 'Component SHA:' "$boot_log"`) und einem eigenen Exitcode gemäß D-17 (bestehende Codes 0–4 bleiben unangetastet; RESEARCH.md „Open Questions" Punkt 1 schlägt zwei neue Codes vor: 5 = SHA-Mismatch, 6 = Flash wegen Dirty-Checkout verweigert).

**Exitcode-Kommentarblock am Dateikopf (Z. 27–32)** ist die Stelle, an der neue Codes dokumentiert werden müssen — bestehende Systematik:
```
#   0  Neuer Stand belegt auf dem Geraet
#   1  Banner gefunden, aber mit anderer Bauzeit -> stiller Rollback, ALARM
#   2  Aufruffehler (Datei fehlt o. ae.)
#   3  Bauen oder Upload fehlgeschlagen
#   4  Kein Banner im Zeitfenster -- unentschieden, von Hand nachsehen
```

**Dirty-Checkout-Verweigerung (D-16):** eigene Prüfung, am ehesten direkt nach dem Kompilieren (analog zur `build_time`-Prüfung Z. 73–77) via erneutem `git status --porcelain -C esphome-components` oder `grep -a 'Component SHA:.*-dirty' "$compile_log"` — Platzierung **vor** dem OTA-Upload-Schritt (Z. 80), damit ein schmutziger Checkout gar nicht erst geflasht wird.

---

## Shared Patterns

### Deutschsprachige Begründungskommentare mit Codeverweisen
**Quelle:** durchgängig in `ups_hid.cpp`/`ups_hid.h` (z. B. Z. 592–597, 617–627, 985–1011)
**Anwenden auf:** jede neue/geänderte Funktion im Kind-Repo — jede nicht offensichtliche Entscheidung bekommt einen ausführlichen Kommentar mit Begründung, oft mit Verweis auf `docs/hid-robustheit.md` oder Messungen (M1–M8).

### Validator-Pflicht für Typ-Tabellen (`_TYPE_DEFAULT_KEYS` + `validate_type_defaults()`)
**Quelle:** `esphome-components/components/ups_hid/__init__.py:64-98`, angewendet in `sensor.py:209-218` und `binary_sensor.py:63-71`
**Anwenden auf:** jeden neuen Eintrag in `SENSOR_TYPES`/`BINARY_SENSOR_TYPES` — reproduziert sonst den historischen `accuracy_decimals`-Übersetzungsfehler (ARBEITSSTAND.md).

### NVS-Persistenz über `global_preferences->make_preference<T>()`
**Quelle:** `ups_hid.cpp:1119-1193` (`RebootBudget`)
**Anwenden auf:** RECOV-04, falls über `RebootBudget.reason` hinaus strukturierter Zustand (z. B. das Enum selbst) den Neustart überleben soll — kein neuer Mechanismus, dasselbe Struct erweitern.

### `entity_category: diagnostic` explizit je YAML-Instanz
**Quelle:** `eaton-ellipse-eco.yaml:196,205,214,225,234,264,314,324`
**Anwenden auf:** alle neuen DIAG-Entities inkl. der `debug:`-Komponenten-Sensoren (Pitfall 2 aus RESEARCH.md: `debug:` setzt das NICHT automatisch).

### Bash-Fehlerbehandlung mit distinktem Exitcode je Fehlerursache
**Quelle:** `upload.sh:27-32` (Exitcode-Kommentarblock), durchgängig angewendet
**Anwenden auf:** neue PROV-02-Fehlerfälle (D-17: eigene Codes statt bestehende umzudeuten).

## No Analog Found

| File/Pattern | Role | Data Flow | Reason |
|---|---|---|---|
| Template-`sensor`/`text_sensor` mit `lambda:` auf `ups_hid`-Getter (DIAG-03 Timestamp, PROV-03 SHA-Anzeige) | route/config | request-response (Lambda liest Getter bei jedem Poll) | `eaton-ellipse-eco.yaml` enthält aktuell **keinen** `platform: template`-Eintrag — dies wäre der erste. Vorlage ist ausschließlich extern: RESEARCH.md Pattern 4 (Timestamp-Lambda) und Pattern 5 (`logger.log`/`on_boot`), beide [CITED] aus esphome.io. Planer sollte diese Research-Beispiele direkt übernehmen, keine In-Repo-Analogie verfügbar. |
| `debug:`-Komponente in YAML (DIAG-04/05) | config | request-response | Neue ESPHome-Core-Komponente, bisher nicht in `eaton-ellipse-eco.yaml` eingebunden — Vorlage ist RESEARCH.md Pattern 3, direkt aus offizieller Doku übernehmbar, kein In-Repo-Vorbild nötig oder vorhanden. |
| `enum class RecoveryFailureReason` (DIAG-02) | model (Enum) | — | Kein bestehendes Enum dieser Art im Kind-Repo (die vorhandenen Enums wie `RecoveryStage`, `ReopenResult`, `PortPowerResult` sind alle Zustands-Enums, keine Fehlergrund-Enums) — nächstliegende Struktur ist `RecoveryStage` selbst als Stilvorbild (`enum class ... : uint8_t`, `constants_ups.h` oder `ups_hid.h` als Ablageort). |

## Metadata

**Analog search scope:** `esphome-components/components/ups_hid/` (vollständig, gitignored Kind-Repo explizit durchsucht), `/home/claude/eaton/eaton-ellipse-eco.yaml`, `/home/claude/eaton/build.sh`, `/home/claude/eaton/upload.sh`
**Files scanned:** `ups_hid.h` (Teilbereiche Z. 1–260), `ups_hid.cpp` (Z. 300–1200 gezielt via Grep+Read), `constants_ups.h` (Z. 55–90), `sensor.py`, `text_sensor.py`, `binary_sensor.py`, `__init__.py` (vollständig, je < 260 Zeilen), `eaton-ellipse-eco.yaml` (vollständig, 361 Zeilen), `build.sh` (vollständig, 97 Zeilen), `upload.sh` (vollständig, 134 Zeilen)
**Pattern extraction date:** 2026-08-23
