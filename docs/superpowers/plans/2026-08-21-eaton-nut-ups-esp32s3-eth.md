# NUT-USV-Bridge (Eaton Ellipse ECO 1200 → ESP32-S3-ETH) — Implementierungsplan

> **Für agentische Bearbeiter:** ERFORDERLICHER SUB-SKILL: Nutze `superpowers:subagent-driven-development`
> (empfohlen) oder `superpowers:executing-plans`, um diesen Plan Aufgabe für Aufgabe umzusetzen.
> Schritte verwenden Checkbox-Syntax (`- [ ]`) zur Nachverfolgung.

**Ziel:** Ein Waveshare ESP32-S3-ETH (PoE) liest per USB-HID die Eaton Ellipse ECO 1200 aus und
stellt die Daten über einen NUT-Server auf Port 3493 sowie über die ESPHome-API bereit.

**Architektur:** ESPHome mit ESP-IDF-Framework. Die externe Komponente `ups_hid` betreibt den
ESP32-S3 als USB-Host und spricht die USV über HID-Reports an; `nut_server` legt einen TCP-Server
mit NUT-Protokoll darüber. Netzwerk läuft ausschließlich über den W5500-Ethernet-Controller (SPI),
gespeist per PoE. Gebaut wird ausschließlich in Docker über ein `build.sh` im Projektverzeichnis.

**Tech-Stack:** ESPHome 2026.8.0 (Docker `ghcr.io/esphome/esphome`), ESP-IDF 5.5.5, C++17,
Waveshare ESP32-S3-ETH + PoE Module (B), Network UPS Tools 2.8 Protokoll.

**Spec:** `docs/superpowers/specs/2026-08-21-eaton-nut-ups-esp32s3-eth.md`

---

## Global Constraints

- **ESPHome-Version:** `2026.8.0`. Jede Buildinvocation läuft über `./build.sh`, nie über ein lokal
  installiertes ESPHome.
- **Framework:** `esp-idf` (Pflicht — `arduino` unterstützt weder USB-Host noch W5500 in dieser Form).
- **Projektwurzel:** `/home/claude/eaton`. Alle Pfadangaben in diesem Plan sind relativ dazu, wenn
  nicht anders angegeben.
- **Board-Pins W5500 (fix, aus Waveshare-Wiki):** SCLK=`GPIO13`, MOSI=`GPIO11`, MISO=`GPIO12`,
  CS=`GPIO14`, RST=`GPIO9`, INT=`GPIO10`.
- **USB:** ESP32-S3 native USB auf `GPIO19`/`GPIO20`. Diese Pins niemals anderweitig belegen, und
  der Logger darf **nicht** auf `USB_CDC`/`USB_SERIAL_JTAG` laufen — beide Peripherien teilen sich
  dieselben Pads wie USB-OTG.
- **Netzwerk:** Ethernet only. Kein `wifi:`, kein `captive_portal:` in der Zielkonfiguration.
- **USV-Identität:** VID `0x0463`, PID `0xffff` → `ups_hid` wählt das Fallback-Protokoll
  „Generic HID" (`protocol: auto` reicht, keine Vendor-Registrierung für `0x0463` vorhanden).
- **Keine Produktionsanlage anfassen:** Der bestehende NUT-Server bleibt bis zum erfolgreichen
  Feldtest unverändert in Betrieb.
- **Git:** `esphome-components/` ist ein Klon von `bullshit/esphome-components` (Remote `origin`,
  Branch `main`, HEAD `39fe49e`). Änderungen dort auf einem Feature-Branch, nie direkt auf `main`.

---

## Ausgangsbefund (bereits empirisch ermittelt — nicht erneut untersuchen)

Diese Fehler wurden reproduziert mit `esphome compile` auf `nut-ups-hid.yaml` mit
auskommentiertem-und-wieder-aktiviertem `nut_server`-Block:

| # | Datei | Fehler |
|---|-------|--------|
| 1 | `components/nut_server/nut_server.cpp:76` | `error: expected primary-expression before '(' token` bei `socket(AF_INET, SOCK_STREAM, 0)` |
| 2 | `components/ups_hid/control_button.h:4` | `fatal error: esphome/components/button/button.h: No such file or directory` |
| 3 | `components/ups_hid/control_number.h:4` | `fatal error: esphome/components/number/number.h: No such file or directory` |
| 4 | `components/ups_hid/sensor_numeric.h:4` | `fatal error: esphome/components/sensor/sensor.h: No such file or directory` |
| 5 | `components/ups_hid/sensor_binary.h:4` | `fatal error: esphome/components/binary_sensor/binary_sensor.h: No such file or directory` |
| 6 | `components/ups_hid/sensor_text.h:4` | `fatal error: esphome/components/text_sensor/text_sensor.h: No such file or directory` |

**Achtung, die sechs Fehler erscheinen nicht in einem einzigen Lauf.** `ninja` bricht ab, sobald die
laufende Übersetzungsrunde fehlschlägt. Der erste Lauf zeigt nur `control_number.cpp`,
`control_button.cpp` und `nut_server.cpp`; die drei `sensor_*`-Fehler tauchen erst auf, wenn die
ersten behoben sind. Deshalb wird in Task 2 in einem Zug abgesichert.

**Ursache #1 (Namensraumkollision):** ESPHome definiert `namespace esphome::socket`
(`components/socket/socket.h:25`). `nut_server.cpp` inkludiert `esphome/core/util.h`, das unter
`USE_API` `components/api/api_server.h` zieht, das wiederum `components/socket/socket.h` zieht.
Innerhalb von `namespace esphome { namespace nut_server {` löst der unqualifizierte Name `socket`
damit auf den **Namensraum** `esphome::socket` auf statt auf die globale lwIP-Funktion `::socket()`.

**Ursache #2–6 (fehlende Plattform-Guards):** ESPHome kopiert und kompiliert *alle* `.cpp`-Dateien
einer externen Komponente, unabhängig davon, welche Plattformen die YAML nutzt. Die fünf
Plattform-Dateien inkludieren ihre Plattform-Header ungeschützt. In den Beispielkonfigurationen des
Upstream-Repos fällt das nicht auf, weil dort `sensor:`, `binary_sensor:`, `text_sensor:`, `number:`
und `button:` alle geladen werden. `ups_hid.h`/`ups_hid.cpp` sind bereits korrekt mit
`#ifdef USE_SENSOR` etc. abgesichert — nur die fünf Plattform-Dateien selbst nicht.

**Siebter Fehler, nur bei Konfigurationen mit Sensor-Plattformen:** Sobald eine YAML `sensor:` oder
`binary_sensor:` mit `platform: ups_hid` nutzt, bricht zusätzlich die *Codegenerierung* durch:

```
../src/main.cpp:414:28: error: 'class esphome::ups_hid::UpsHidSensor' has no member named
  'set_unit_of_measurement'; did you mean 'get_unit_of_measurement'?
../src/main.cpp:415:28: error: 'class esphome::ups_hid::UpsHidSensor' has no member named
  'set_device_class'; did you mean 'get_device_class'?
```

Ursache: `components/ups_hid/sensor.py` und `binary_sensor.py` setzen die Typ-Defaults zur Laufzeit
über `cg.add(var.set_unit_of_measurement(...))` bzw. `cg.add(var.set_device_class(...))`. ESPHome hat
diese Laufzeit-Setter aus `sensor::Sensor` und `binary_sensor::BinarySensor` entfernt; Entity-Metadaten
werden jetzt zur Codegenerierungszeit aus der *validierten Konfiguration* angewendet
(`setup_device_class(config)` / `setup_unit_of_measurement(config)` in
`esphome/components/sensor/__init__.py:966`). `set_accuracy_decimals()` existiert weiterhin.
Dieser Fehler taucht in der minimalen `nut-ups-hid.yaml` nicht auf, weil sie keine Sensoren lädt.
Behoben wird er in Task 4.

**Wichtige Korrektur zur Annahme:** Der Fehler ist **kein** 2026.8.0-Regress. Ein Vergleichsbuild mit
`ghcr.io/esphome/esphome:2026.7.0` schlägt mit exakt denselben drei Fehlern fehl
(`control_button.h`, `control_number.h`, `nut_server.cpp:76`). Die Include-Kette
`util.h → api_server.h → socket/socket.h` ist in 2026.7.0, 2026.7.4 und 2026.8.0 identisch.

**Alle Fixes sind verifiziert:**

- Mit Task 2 + Task 3 kompiliert `nut-ups-hid.yaml` unter 2026.8.0 durch —
  `RAM 31.2 % (106783 / 341760 B)`, `Flash 62.9 % (1154211 / 1835008 B)`.
- Mit zusätzlich Task 4 kompiliert die Ethernet-Zielkonfiguration mit allen fünf Plattformen durch —
  `RAM 19.7 % (67195 / 341760 B)`, `Flash 10.2 % (832839 / 8126464 B)`.

---

## Dateistruktur

| Datei | Verantwortung |
|-------|---------------|
| `build.sh` | Einziger Einstiegspunkt für alle ESPHome-Aufrufe. Kapselt Docker, Version-Pinning, UID-Mapping, Cache-Verzeichnis. |
| `tests/build_sh_test.sh` | Assertions für die Argument- und Fehlerbehandlung von `build.sh` (kein Docker-Build nötig). |
| `secrets.yaml` | API-Key, OTA-Passwort, NUT-Zugangsdaten. Nicht ins Git. |
| `.gitignore` | Schließt `secrets.yaml`, `.esphome/`, `.esphome-cache/` aus. |
| `nut-ups-hid.yaml` | Bestehende Entwicklungs-/Referenzkonfiguration (WiFi, generisches S3-Board). Bleibt als Regressionsziel für den Build. |
| `eaton-ellipse-eco.yaml` | Produktivkonfiguration für den Waveshare ESP32-S3-ETH. |
| `docs/hardware-esp32s3-eth-usb.md` | Verkabelung, VBUS-Messung, PoE-Budget, Flash-Vorgang, erwartete Logausgabe. |
| `docs/nut-variablen-abgleich.md` | Ist/Soll-Vergleich der NUT-Variablen gegen die Referenzausgabe. |
| `esphome-components/components/ups_hid/{sensor_numeric,sensor_binary,sensor_text,control_button,control_number}.{h,cpp}` | Plattform-Guards. |
| `esphome-components/components/nut_server/nut_server.cpp` | Qualifizierte Socket-Aufrufe. |

---

### Task 1: `build.sh` — Docker-Buildwrapper

**Files:**
- Create: `build.sh`
- Create: `tests/build_sh_test.sh`
- Create: `secrets.yaml`
- Create: `.gitignore`

**Interfaces:**
- Produces: `./build.sh <befehl> [yaml] [extra-args…]` mit den Befehlen
  `config | compile | clean | upload | logs | run | idedata | version`.
  Exit 2 bei unbekanntem Befehl oder fehlender/nicht existierender YAML-Datei.
  Version über Umgebungsvariable `ESPHOME_VERSION` (Default `2026.8.0`).
- Consumes: nichts.

---

- [ ] **Schritt 1: Test zuerst schreiben**

Datei `tests/build_sh_test.sh`:

```bash
#!/usr/bin/env bash
# Assertions für build.sh. Läuft ohne echten ESPHome-Build (nur "version" startet Docker).
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD="${ROOT}/build.sh"
failures=0

assert_exit() {  # $1=erwarteter Code  $2=Beschreibung  Rest=Kommando
  local expected="$1" desc="$2"; shift 2
  "$@" >/dev/null 2>&1
  local actual=$?
  if [[ "$actual" == "$expected" ]]; then
    echo "ok   - ${desc}"
  else
    echo "FAIL - ${desc} (erwartet Exit ${expected}, war ${actual})"
    failures=$((failures + 1))
  fi
}

assert_contains() {  # $1=Suchtext  $2=Beschreibung  Rest=Kommando
  local needle="$1" desc="$2"; shift 2
  local out
  out="$("$@" 2>&1)"
  if [[ "$out" == *"$needle"* ]]; then
    echo "ok   - ${desc}"
  else
    echo "FAIL - ${desc} (Ausgabe enthielt '${needle}' nicht)"
    echo "       Ausgabe: ${out}"
    failures=$((failures + 1))
  fi
}

assert_exit 0 "build.sh ist ausführbar und zeigt Hilfe" test -x "$BUILD"
assert_exit 0 "--help liefert Exit 0"                    "$BUILD" --help
assert_exit 2 "unbekannter Befehl liefert Exit 2"        "$BUILD" bogus-command
assert_exit 2 "fehlende YAML liefert Exit 2"             "$BUILD" compile
assert_exit 2 "nicht existierende YAML liefert Exit 2"   "$BUILD" compile gibtsnicht.yaml
assert_contains "config"  "Hilfe nennt den Befehl 'config'"  "$BUILD" --help
assert_contains "2026.8.0" "version nutzt die Default-Version" "$BUILD" version
assert_contains "2026.7.4" "ESPHOME_VERSION wird durchgereicht" \
  env ESPHOME_VERSION=2026.7.4 "$BUILD" version

echo
if (( failures == 0 )); then
  echo "Alle Tests bestanden."
else
  echo "${failures} Test(s) fehlgeschlagen."
fi
exit $(( failures > 0 ))
```

- [ ] **Schritt 2: Test ausführen — er muss fehlschlagen**

```bash
cd /home/claude/eaton
chmod +x tests/build_sh_test.sh
./tests/build_sh_test.sh
```

Erwartet: `FAIL - build.sh ist ausführbar` und weitere Fehlschläge, da `build.sh` noch nicht existiert.

- [ ] **Schritt 3: `build.sh` schreiben**

```bash
#!/usr/bin/env bash
# Docker-Wrapper für ESPHome. Es muss kein ESPHome lokal installiert sein.
#
#   ./build.sh config   eaton-ellipse-eco.yaml
#   ./build.sh compile  eaton-ellipse-eco.yaml
#   ./build.sh run      eaton-ellipse-eco.yaml
#   ESPHOME_VERSION=2026.7.4 ./build.sh compile nut-ups-hid.yaml
set -euo pipefail

ESPHOME_VERSION="${ESPHOME_VERSION:-2026.8.0}"
IMAGE="ghcr.io/esphome/esphome:${ESPHOME_VERSION}"
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CACHE_DIR="${ESPHOME_CACHE_DIR:-${PROJECT_DIR}/.esphome-cache}"

usage() {
  cat <<'USAGE'
Verwendung: ./build.sh <befehl> [yaml-datei] [weitere esphome-argumente...]

Befehle:
  config   <yaml>   Konfiguration validieren und expandiert ausgeben
  compile  <yaml>   Firmware bauen
  clean    <yaml>   Buildverzeichnis dieser Konfiguration löschen
  upload   <yaml>   Firmware per OTA flashen
  logs     <yaml>   Logs des laufenden Geräts anzeigen
  run      <yaml>   compile + upload + logs
  idedata  <yaml>   Compiler-/Include-Pfade ausgeben (für IDEs)
  version           ESPHome-Version des verwendeten Images anzeigen

Umgebungsvariablen:
  ESPHOME_VERSION    Image-Tag von ghcr.io/esphome/esphome (Default: 2026.8.0)
  ESPHOME_CACHE_DIR  PlatformIO-Cache (Default: <projekt>/.esphome-cache)
USAGE
}

cmd="${1:-}"
case "$cmd" in
  ""|-h|--help|help) usage; exit 0 ;;
  config|compile|clean|upload|logs|run|idedata|version) shift ;;
  *) echo "Unbekannter Befehl: ${cmd}" >&2; echo >&2; usage >&2; exit 2 ;;
esac

yaml=""
if [[ "$cmd" != "version" ]]; then
  yaml="${1:-}"
  if [[ -z "$yaml" ]]; then
    echo "Fehler: ${cmd} braucht eine YAML-Datei." >&2; exit 2
  fi
  if [[ ! -f "${PROJECT_DIR}/${yaml}" ]]; then
    echo "Fehler: ${PROJECT_DIR}/${yaml} existiert nicht." >&2; exit 2
  fi
  shift
fi

mkdir -p "$CACHE_DIR"

docker_args=(
  --rm
  --user "$(id -u):$(id -g)"
  -e HOME=/config
  -v "${PROJECT_DIR}:/config"
  -v "${CACHE_DIR}:/cache"
)
# OTA-Upload, Logs und run brauchen Zugriff aufs LAN inkl. mDNS-Discovery.
case "$cmd" in
  upload|logs|run) docker_args+=( --network host ) ;;
esac
# Achtung: nicht als "[[ -t 1 ]] && ..." schreiben — unter set -e beendet das
# den Skriptlauf, sobald die Ausgabe kein TTY ist (Pipe, CI, tee).
if [[ -t 1 ]]; then
  docker_args+=( -t )
fi

exec docker run "${docker_args[@]}" "$IMAGE" "$cmd" ${yaml:+"$yaml"} "$@"
```

- [ ] **Schritt 4: `secrets.yaml` und `.gitignore` anlegen**

`secrets.yaml` (Werte ersetzen — der API-Key stammt aus der bestehenden `nut-ups-hid.yaml`):

```yaml
# Nicht ins Git. Wird von .gitignore ausgeschlossen.
wifi_ssid: "unused-ethernet-only"
wifi_password: "unused-ethernet-only"
nut_ups_hid__ota_password: "0123456789abcdef"

eaton_ups_api_key: "<hier einen frischen Key einsetzen: openssl rand -base64 32>"
eaton_ups_ota_password: "0123456789abcdef"
nut_username: "<NUT-Benutzername>"
nut_password: "<NUT-Passwort>"
web_username: "<Webserver-Benutzername>"
web_password: "<Webserver-Passwort>"
```

`.gitignore`:

```gitignore
secrets.yaml
.esphome/
.esphome-cache/
```

- [ ] **Schritt 5: Test ausführen — muss jetzt bestehen**

```bash
cd /home/claude/eaton
chmod +x build.sh
./tests/build_sh_test.sh
```

Erwartet: `Alle Tests bestanden.` (Die beiden `version`-Assertions ziehen `2026.7.4` nach, falls
das Image lokal fehlt — beide Tags sind bereits vorhanden.)

- [ ] **Schritt 6: Ausgangsfehler mit `build.sh` reproduzieren**

Zuerst den `nut_server`-Block in `nut-ups-hid.yaml` aktivieren (die Zeilen 41–48 sind
auskommentiert) und die Komponentenquelle auf den lokalen Klon umstellen:

```yaml
external_components:
  - source:
      type: local
      path: esphome-components/components
    components: [ ups_hid, nut_server ]

ups_hid:
  id: my_ups
  update_interval: 10s

nut_server:
  ups_hid_id: my_ups
  port: 3493
  ups_name: "esphome_ups"
  username: !secret nut_username
  password: !secret nut_password
  max_clients: 5
```

Dann:

```bash
./build.sh config  nut-ups-hid.yaml   # erwartet: "INFO Configuration is valid!"
./build.sh compile nut-ups-hid.yaml 2>&1 | tee /tmp/baseline.log; echo "Exit: ${PIPESTATUS[0]}"
```

Erwartet: Exit ungleich 0. Prüfen mit:

```bash
tr '\r' '\n' < /tmp/baseline.log | grep 'FAILED:'
```

Erwartet: genau diese drei Zeilen (in beliebiger Reihenfolge):

```
FAILED: esp-idf/src/CMakeFiles/__idf_src.dir/esphome/components/ups_hid/control_number.cpp.obj
FAILED: esp-idf/src/CMakeFiles/__idf_src.dir/esphome/components/ups_hid/control_button.cpp.obj
FAILED: esp-idf/src/CMakeFiles/__idf_src.dir/esphome/components/nut_server/nut_server.cpp.obj
```

Die drei `sensor_*`-Fehler aus dem Ausgangsbefund erscheinen hier noch nicht — siehe den
`ninja`-Hinweis dort.

- [ ] **Schritt 7: Commit**

```bash
cd /home/claude/eaton
git init 2>/dev/null || true
git add build.sh tests/build_sh_test.sh .gitignore nut-ups-hid.yaml
git commit -m "feat: docker-basierter esphome build-wrapper mit tests"
```

---

### Task 2: Plattform-Guards in `ups_hid`

Behebt die Fehler 2–6. Ohne diese Guards ist die Komponente nur baubar, wenn die YAML *alle*
fünf Plattformen (`sensor`, `binary_sensor`, `text_sensor`, `button`, `number`) lädt.

**Files:**
- Modify: `esphome-components/components/ups_hid/sensor_numeric.h` und `.cpp`
- Modify: `esphome-components/components/ups_hid/sensor_binary.h` und `.cpp`
- Modify: `esphome-components/components/ups_hid/sensor_text.h` und `.cpp`
- Modify: `esphome-components/components/ups_hid/control_button.h` und `.cpp`
- Modify: `esphome-components/components/ups_hid/control_number.h` und `.cpp`

**Interfaces:**
- Consumes: `build.sh` aus Task 1.
- Produces: keine API-Änderung. `UpsHidComponent::register_delay_number(class UpsDelayNumber *)` in
  `ups_hid.h:142` bleibt unverändert deklariert — der Parameter ist ein Zeiger auf einen
  unvollständigen Typ und wird in `ups_hid.cpp:453` nicht dereferenziert. Deshalb sind an
  `ups_hid.h`/`ups_hid.cpp` **keine** Änderungen nötig.

---

- [ ] **Schritt 1: Branch anlegen**

```bash
cd /home/claude/eaton/esphome-components
git checkout -b fix/platform-guards-and-socket-namespace
```

- [ ] **Schritt 2: Header absichern**

Muster für alle fünf Header: Nach `#pragma once` `esphome/core/defines.h` einbinden (dort werden die
`USE_*`-Makros definiert), dann den kompletten restlichen Inhalt in `#ifdef` klammern.

`sensor_numeric.h` — Kopf ersetzen:

```cpp
#pragma once

#include "esphome/core/defines.h"

#ifdef USE_SENSOR

#include "esphome/core/component.h"
#include "esphome/components/sensor/sensor.h"
#include "ups_hid.h"
```

und ans Dateiende anhängen:

```cpp

#endif  // USE_SENSOR
```

`sensor_binary.h` — Kopf ersetzen:

```cpp
#pragma once

#include "esphome/core/defines.h"

#ifdef USE_BINARY_SENSOR

#include "esphome/core/component.h"
#include "esphome/components/binary_sensor/binary_sensor.h"
#include "ups_hid.h"
```

Dateiende:

```cpp

#endif  // USE_BINARY_SENSOR
```

`sensor_text.h` — Kopf ersetzen:

```cpp
#pragma once

#include "esphome/core/defines.h"

#ifdef USE_TEXT_SENSOR

#include "esphome/core/component.h"
#include "esphome/components/text_sensor/text_sensor.h"
#include "ups_hid.h"
```

Dateiende:

```cpp

#endif  // USE_TEXT_SENSOR
```

`control_button.h` — Kopf ersetzen:

```cpp
#pragma once

#include "esphome/core/defines.h"

#ifdef USE_BUTTON

#include "esphome/core/component.h"
#include "esphome/components/button/button.h"
#include "ups_hid.h"
```

Dateiende:

```cpp

#endif  // USE_BUTTON
```

`control_number.h` — Kopf ersetzen:

```cpp
#pragma once

#include "esphome/core/defines.h"

#ifdef USE_NUMBER

#include "esphome/core/component.h"
#include "esphome/components/number/number.h"
#include "ups_hid.h"
```

Dateiende:

```cpp

#endif  // USE_NUMBER
```

- [ ] **Schritt 3: Implementierungsdateien absichern**

In jeder der fünf `.cpp`-Dateien bleibt die erste Zeile (`#include "<eigener header>.h"`) außerhalb
des Guards stehen — der Header definiert das Makro über `defines.h`. Direkt danach den Guard öffnen,
am Dateiende schließen.

`sensor_numeric.cpp`:

```cpp
#include "sensor_numeric.h"

#ifdef USE_SENSOR
#include "esphome/core/log.h"
```

…Dateiende:

```cpp

#endif  // USE_SENSOR
```

`sensor_binary.cpp`:

```cpp
#include "sensor_binary.h"

#ifdef USE_BINARY_SENSOR
#include "esphome/core/log.h"
```

…Dateiende:

```cpp

#endif  // USE_BINARY_SENSOR
```

`sensor_text.cpp`:

```cpp
#include "sensor_text.h"

#ifdef USE_TEXT_SENSOR
#include "esphome/core/log.h"
```

…Dateiende:

```cpp

#endif  // USE_TEXT_SENSOR
```

`control_button.cpp`:

```cpp
#include "control_button.h"

#ifdef USE_BUTTON
#include "esphome/core/log.h"
```

…Dateiende:

```cpp

#endif  // USE_BUTTON
```

`control_number.cpp`:

```cpp
#include "control_number.h"

#ifdef USE_NUMBER
#include "esphome/core/log.h"
```

…Dateiende:

```cpp

#endif  // USE_NUMBER
```

- [ ] **Schritt 4: Build laufen lassen — es darf nur noch der Socket-Fehler übrig sein**

```bash
cd /home/claude/eaton
./build.sh compile nut-ups-hid.yaml 2>&1 | tee /tmp/after-guards.log
tr '\r' '\n' < /tmp/after-guards.log | grep -E 'FAILED:|fatal error|error:'
```

Erwartet: genau **ein** `FAILED:` für `nut_server.cpp.obj`, dazu die Zeile

```
../src/esphome/components/nut_server/nut_server.cpp:76:26: error: expected primary-expression before '(' token
```

Keine `fatal error: … No such file or directory` mehr.

- [ ] **Schritt 5: Gegenprobe — Vollkonfiguration darf nicht kaputtgehen**

Die Guards dürfen die Plattformen nicht abschalten, wenn sie genutzt werden. Gegenprobe mit einer
Upstream-Beispielkonfiguration, die alle fünf Plattformen lädt:

```bash
cd /home/claude/eaton/esphome-components
grep -c "platform: ups_hid" configs/essential_sensors.yaml configs/ups_controls.yaml
```

Erwartet: beide Dateien > 0. Die eigentliche Gegenprobe erfolgt in Task 4 mit
`eaton-ellipse-eco.yaml`, die alle fünf Plattformen enthält.

- [ ] **Schritt 6: Commit**

```bash
cd /home/claude/eaton/esphome-components
git add components/ups_hid/sensor_numeric.h components/ups_hid/sensor_numeric.cpp \
        components/ups_hid/sensor_binary.h  components/ups_hid/sensor_binary.cpp \
        components/ups_hid/sensor_text.h    components/ups_hid/sensor_text.cpp \
        components/ups_hid/control_button.h components/ups_hid/control_button.cpp \
        components/ups_hid/control_number.h components/ups_hid/control_number.cpp
git commit -m "fix(ups-hid): guard platform files with USE_* macros

ESPHome compiles every .cpp of an external component regardless of which
platforms the YAML pulls in. The five platform files included their platform
headers unconditionally, so any config that did not load all of sensor,
binary_sensor, text_sensor, button and number failed with
'fatal error: ... No such file or directory'.

ups_hid.h/.cpp were already guarded; only the platform files were missing it."
```

---

### Task 3: Socket-Namensraumkollision in `nut_server`

Behebt Fehler 1. `esphome::socket` (Namensraum) verdeckt innerhalb von `esphome::nut_server` die
globale lwIP-Funktion `::socket()`. Nur `socket` kollidiert tatsächlich; die übrigen BSD-Aufrufe
werden zur Robustheit mitqualifiziert, damit künftige ESPHome-Namensräume nicht dasselbe Problem
auslösen.

**Files:**
- Modify: `esphome-components/components/nut_server/nut_server.cpp` (18 Aufrufstellen)

**Interfaces:**
- Consumes: Branch `fix/platform-guards-and-socket-namespace` aus Task 2.
- Produces: keine API-Änderung. `nut_server.h` bleibt unverändert; die benötigten Deklarationen
  kommen bereits über `lwip/sockets.h`, `lwip/netdb.h`, `fcntl.h` und `errno.h`.

---

- [ ] **Schritt 1: Aktuellen Fehler bestätigen**

```bash
cd /home/claude/eaton
./build.sh compile nut-ups-hid.yaml 2>&1 | tr '\r' '\n' | grep -A2 "nut_server.cpp:76"
```

Erwartet:

```
../src/esphome/components/nut_server/nut_server.cpp:76:26: error: expected primary-expression before '(' token
   76 |   server_socket_ = socket(AF_INET, SOCK_STREAM, 0);
```

- [ ] **Schritt 2: Alle 18 Aufrufe qualifizieren**

In `components/nut_server/nut_server.cpp` jeweils den Funktionsnamen mit `::` präfixen:

| Zeile | vorher | nachher |
|-------|--------|---------|
| 76  | `server_socket_ = socket(AF_INET, SOCK_STREAM, 0);` | `server_socket_ = ::socket(AF_INET, SOCK_STREAM, 0);` |
| 84  | `if (setsockopt(server_socket_, SOL_SOCKET, SO_REUSEADDR, &yes, sizeof(yes)) < 0) {` | `if (::setsockopt(server_socket_, SOL_SOCKET, SO_REUSEADDR, &yes, sizeof(yes)) < 0) {` |
| 89  | `int flags = fcntl(server_socket_, F_GETFL, 0);` | `int flags = ::fcntl(server_socket_, F_GETFL, 0);` |
| 90  | `if (fcntl(server_socket_, F_SETFL, flags \| O_NONBLOCK) < 0) {` | `if (::fcntl(server_socket_, F_SETFL, flags \| O_NONBLOCK) < 0) {` |
| 101 | `if (bind(server_socket_, (struct sockaddr *)&server_addr, sizeof(server_addr)) < 0) {` | `if (::bind(server_socket_, (struct sockaddr *)&server_addr, sizeof(server_addr)) < 0) {` |
| 103 | `close(server_socket_);` | `::close(server_socket_);` |
| 109 | `if (listen(server_socket_, max_clients_) < 0) {` | `if (::listen(server_socket_, max_clients_) < 0) {` |
| 111 | `close(server_socket_);` | `::close(server_socket_);` |
| 144 | `close(server_socket_);` | `::close(server_socket_);` |
| 185 | `int client_socket = accept(server_socket_, (struct sockaddr *)&client_addr, &client_len);` | `int client_socket = ::accept(server_socket_, (struct sockaddr *)&client_addr, &client_len);` |
| 194 | `int flags = fcntl(client_socket, F_GETFL, 0);` | `int flags = ::fcntl(client_socket, F_GETFL, 0);` |
| 195 | `fcntl(client_socket, F_SETFL, flags \| O_NONBLOCK);` | `::fcntl(client_socket, F_SETFL, flags \| O_NONBLOCK);` |
| 207 | `client.remote_ip = std::string(inet_ntoa(client_addr.sin_addr));` | `client.remote_ip = std::string(::inet_ntoa(client_addr.sin_addr));` |
| 219 | `send(client_socket, msg, strlen(msg), 0);` | `::send(client_socket, msg, strlen(msg), 0);` |
| 220 | `close(client_socket);` | `::close(client_socket);` |
| 227 | `int bytes_received = recv(client.socket_fd, buffer, sizeof(buffer) - 1, 0);` | `int bytes_received = ::recv(client.socket_fd, buffer, sizeof(buffer) - 1, 0);` |
| 265 | `close(client.socket_fd);` | `::close(client.socket_fd);` |
| 724 | `int bytes_sent = send(client.socket_fd, response.c_str(), response.length(), 0);` | `int bytes_sent = ::send(client.socket_fd, response.c_str(), response.length(), 0);` |

- [ ] **Schritt 3: Prüfen, dass keine unqualifizierte Stelle übrig ist**

```bash
cd /home/claude/eaton/esphome-components/components/nut_server
grep -nE '[^:>.a-zA-Z_](socket|bind|listen|accept|close|recv|send|setsockopt|fcntl|inet_ntoa)\(' nut_server.cpp
```

Erwartet: keine Ausgabe.

```bash
grep -cE '::(socket|bind|listen|accept|close|recv|send|setsockopt|fcntl|inet_ntoa)\(' nut_server.cpp
```

Erwartet: `18`

- [ ] **Schritt 4: Build muss grün sein**

```bash
cd /home/claude/eaton
./build.sh compile nut-ups-hid.yaml 2>&1 | tee /tmp/green.log; echo "Exit: ${PIPESTATUS[0]}"
tr '\r' '\n' < /tmp/green.log | grep -E 'FAILED:|Successfully compiled|RAM:|Flash:'
```

Erwartet: Exit `0` und

```
RAM:   [===       ]  31.2% (used 106783 bytes from 341760 bytes)
Flash: [======    ]  62.9% (used 1154211 bytes from 1835008 bytes)
INFO Successfully compiled program.
```

Kein `FAILED:`.

- [ ] **Schritt 5: Commit**

```bash
cd /home/claude/eaton/esphome-components
git add components/nut_server/nut_server.cpp
git commit -m "fix(nut-server): qualify BSD socket calls with ::

esphome/core/util.h pulls in components/api/api_server.h, which pulls in
components/socket/socket.h. That header opens 'namespace esphome::socket'.
Inside namespace esphome::nut_server the unqualified name 'socket' therefore
resolves to that namespace instead of the global lwIP function, producing
'error: expected primary-expression before ( token' at nut_server.cpp:76.

Qualifying with :: fixes it. The other BSD calls are qualified as well so a
future esphome namespace cannot shadow them the same way."
```

---

### Task 4: Produktivkonfiguration für den Waveshare ESP32-S3-ETH (inkl. Codegen-Fix)

Diese Konfiguration lädt alle fünf Plattformen und ist damit zugleich die Gegenprobe für die Guards
aus Task 2. Sie legt außerdem den siebten Fehler offen (entfernte Laufzeit-Setter), der hier
mitbehoben wird.

**Files:**
- Create: `eaton-ellipse-eco.yaml`
- Create: `tests/validate_configs.sh`
- Modify: `esphome-components/components/ups_hid/sensor.py`
- Modify: `esphome-components/components/ups_hid/binary_sensor.py`

**Interfaces:**
- Consumes: grüner Komponentenstand aus Task 2 + 3; `build.sh` aus Task 1.
- Produces: Firmware-Artefakte unter `.esphome/build/eaton-ellipse-eco/build/`
  (`firmware.factory.bin`, `firmware.ota.bin`, `firmware.elf`).
- Produces: `ups_hid`-Sensorplattformen, deren Typ-Defaults (Einheit, Device-Class,
  Nachkommastellen) über die validierte Konfiguration statt über Laufzeit-Setter gesetzt werden.
  Die YAML-Oberfläche bleibt unverändert — `type:` verhält sich exakt wie vorher.

---

- [ ] **Schritt 1: Validierungstest zuerst schreiben**

Datei `tests/validate_configs.sh`:

```bash
#!/usr/bin/env bash
# Validiert alle Projekt-YAMLs. Schnell (kein Compile).
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIGS=( nut-ups-hid.yaml eaton-ellipse-eco.yaml )
failures=0

for cfg in "${CONFIGS[@]}"; do
  if [[ ! -f "${ROOT}/${cfg}" ]]; then
    echo "FAIL - ${cfg} fehlt"
    failures=$((failures + 1))
    continue
  fi
  if out="$("${ROOT}/build.sh" config "$cfg" 2>&1)" && [[ "$out" == *"Configuration is valid!"* ]]; then
    echo "ok   - ${cfg} validiert"
  else
    echo "FAIL - ${cfg} validiert nicht"
    echo "$out" | tail -20
    failures=$((failures + 1))
  fi
done

echo
(( failures == 0 )) && echo "Alle Konfigurationen gültig." || echo "${failures} Konfiguration(en) ungültig."
exit $(( failures > 0 ))
```

- [ ] **Schritt 2: Test ausführen — muss fehlschlagen**

```bash
cd /home/claude/eaton
chmod +x tests/validate_configs.sh
./tests/validate_configs.sh
```

Erwartet: `ok - nut-ups-hid.yaml validiert` und `FAIL - eaton-ellipse-eco.yaml fehlt`.

- [ ] **Schritt 3: `eaton-ellipse-eco.yaml` schreiben**

Diese Konfiguration ist bereits gegen ESPHome 2026.8.0 validiert worden.

```yaml
substitutions:
  device_name: eaton-ellipse-eco
  friendly_name: "Eaton Ellipse ECO 1200"

esphome:
  name: ${device_name}
  friendly_name: ${friendly_name}
  min_version: 2026.8.0

esp32:
  board: esp32-s3-devkitc-1
  variant: esp32s3
  flash_size: 16MB
  framework:
    type: esp-idf

# WICHTIG: USB-Serial-JTAG und USB-OTG teilen sich GPIO19/20 auf dem ESP32-S3.
# Der Logger MUSS auf UART0 laufen, sonst kollidiert er mit dem USB-Host.
logger:
  level: INFO
  baud_rate: 115200
  hardware_uart: UART0
  logs:
    ups_hid: INFO
    ups_hid.esp32_usb: INFO
    nut_server: INFO

# Waveshare ESP32-S3-ETH: W5500 über SPI, gespeist per PoE Module (B).
ethernet:
  type: W5500
  clk_pin: GPIO13
  mosi_pin: GPIO11
  miso_pin: GPIO12
  cs_pin: GPIO14
  interrupt_pin: GPIO10
  reset_pin: GPIO9
  clock_speed: 26.67MHz

api:
  encryption:
    key: !secret eaton_ups_api_key

ota:
  - platform: esphome
    password: !secret eaton_ups_ota_password

web_server:
  port: 80
  auth:
    type: digest
    username: !secret web_username
    password: !secret web_password

external_components:
  - source:
      type: local
      path: esphome-components/components
    components: [ups_hid, nut_server, ups_status_led]

# Eaton Ellipse ECO 1200: VID 0x0463 (MGE Office Protection Systems), PID 0xffff.
# Für 0x0463 ist kein Vendor-Protokoll registriert -> ProtocolFactory greift auf
# "Generic HID" zurück. protocol: auto ist damit korrekt.
ups_hid:
  id: ups_monitor
  update_interval: 10s
  protocol: auto
  protocol_timeout: 15s
  fallback_nominal_voltage: 230V

nut_server:
  ups_hid_id: ups_monitor
  port: 3493
  ups_name: "eaton"
  username: !secret nut_username
  password: !secret nut_password
  max_clients: 5

# Zeitquelle: ausschliesslich fuer den Nachtmodus der Status-LED.
time:
  - platform: sntp
    id: sntp_time

# Onboard-WS2812 des Waveshare ESP32-S3-ETH (GPIO21, laut Waveshare-Wiki RGB_LED-Demo).
# internal: true -- die LED wird von ups_status_led gesteuert, nicht von Hand.
light:
  - platform: esp32_rmt_led_strip
    chipset: WS2812
    pin: GPIO21
    num_leds: 1
    channel_colors: GRB
    name: "Status LED Hardware"
    id: ups_status_led_hw
    internal: true
    restore_mode: ALWAYS_OFF

ups_status_led:
  id: ups_led_controller
  ups_hid_id: ups_monitor
  light_id: ups_status_led_hw
  time_id: sntp_time
  enabled: true
  brightness: 80%
  battery_color_mode: discrete
  battery_low_threshold: 20
  battery_warning_threshold: 50
  night_mode:
    enabled: true
    brightness: 30%
    start_time: "22:00"
    end_time: "07:00"

sensor:
  - platform: ups_hid
    ups_hid_id: ups_monitor
    type: battery_level
    name: "Battery Charge"
  - platform: ups_hid
    ups_hid_id: ups_monitor
    type: battery_charge_low
    name: "Battery Charge Low"
  - platform: ups_hid
    ups_hid_id: ups_monitor
    type: runtime
    name: "Battery Runtime"
  - platform: ups_hid
    ups_hid_id: ups_monitor
    type: input_voltage
    name: "Input Voltage"
  - platform: ups_hid
    ups_hid_id: ups_monitor
    type: input_transfer_low
    name: "Input Transfer Low"
  - platform: ups_hid
    ups_hid_id: ups_monitor
    type: input_transfer_high
    name: "Input Transfer High"
  - platform: ups_hid
    ups_hid_id: ups_monitor
    type: output_voltage
    name: "Output Voltage"
  - platform: ups_hid
    ups_hid_id: ups_monitor
    type: frequency
    name: "Input Frequency"
  - platform: ups_hid
    ups_hid_id: ups_monitor
    type: load_percent
    name: "UPS Load"
  - platform: ups_hid
    ups_hid_id: ups_monitor
    type: ups_realpower_nominal
    name: "UPS Realpower Nominal"
  - platform: ups_hid
    ups_hid_id: ups_monitor
    type: ups_delay_shutdown
    name: "UPS Delay Shutdown"
  - platform: ups_hid
    ups_hid_id: ups_monitor
    type: ups_delay_start
    name: "UPS Delay Start"

binary_sensor:
  - platform: ups_hid
    ups_hid_id: ups_monitor
    type: online
    name: "UPS Online"
  - platform: ups_hid
    ups_hid_id: ups_monitor
    type: on_battery
    name: "UPS On Battery"
  - platform: ups_hid
    ups_hid_id: ups_monitor
    type: low_battery
    name: "UPS Low Battery"
  - platform: ups_hid
    ups_hid_id: ups_monitor
    type: charging
    name: "UPS Charging"

text_sensor:
  - platform: ups_hid
    ups_hid_id: ups_monitor
    type: manufacturer
    name: "UPS Manufacturer"
  - platform: ups_hid
    ups_hid_id: ups_monitor
    type: model
    name: "UPS Model"
  - platform: ups_hid
    ups_hid_id: ups_monitor
    type: serial_number
    name: "UPS Serial"
  - platform: ups_hid
    ups_hid_id: ups_monitor
    type: firmware_version
    name: "UPS Firmware"
  - platform: ups_hid
    ups_hid_id: ups_monitor
    type: status
    name: "UPS Status"
  - platform: ups_hid
    ups_hid_id: ups_monitor
    type: protocol
    name: "UPS Protocol"
  - platform: ups_hid
    ups_hid_id: ups_monitor
    type: battery_type
    name: "Battery Type"
  - platform: ups_hid
    ups_hid_id: ups_monitor
    type: ups_beeper_status
    name: "UPS Beeper Status"

button:
  - platform: ups_hid
    ups_hid_id: ups_monitor
    beeper_action: disable
    name: "Beeper Disable"
  - platform: ups_hid
    ups_hid_id: ups_monitor
    test_action: battery_quick
    name: "Battery Test Quick"

number:
  - platform: ups_hid
    ups_hid_id: ups_monitor
    delay_type: shutdown
    name: "Shutdown Delay"
```

- [ ] **Schritt 4: Validierungstest muss bestehen**

```bash
cd /home/claude/eaton
./tests/validate_configs.sh
```

Erwartet: `Alle Konfigurationen gültig.`

- [ ] **Schritt 5: Kompilieren — der Build muss jetzt am Codegen-Fehler scheitern**

```bash
./build.sh compile eaton-ellipse-eco.yaml 2>&1 | tee /tmp/eaton.log; echo "Exit: ${PIPESTATUS[0]}"
tr '\r' '\n' < /tmp/eaton.log | grep -E "FAILED:|error:" | head -5
```

Erwartet: Exit ungleich 0, `FAILED: … main.cpp.obj` und mehrfach

```
../src/main.cpp:414:28: error: 'class esphome::ups_hid::UpsHidSensor' has no member named 'set_unit_of_measurement'
../src/main.cpp:415:28: error: 'class esphome::ups_hid::UpsHidSensor' has no member named 'set_device_class'
```

Das ist der siebte Fehler aus dem Ausgangsbefund. Keine `fatal error`-Zeilen mehr — die Guards aus
Task 2 greifen also auch bei aktiven Plattformen.

- [ ] **Schritt 6: `sensor.py` auf Konfigurations-Defaults umstellen**

In `esphome-components/components/ups_hid/sensor.py` den Import erweitern:

```python
from esphome.const import (
    CONF_ACCURACY_DECIMALS,
    CONF_DEVICE_CLASS,
    CONF_TYPE,
    CONF_UNIT_OF_MEASUREMENT,
    DEVICE_CLASS_BATTERY,
    DEVICE_CLASS_VOLTAGE,
    DEVICE_CLASS_POWER_FACTOR,
    DEVICE_CLASS_DURATION,
    DEVICE_CLASS_POWER,
    DEVICE_CLASS_EMPTY,
    UNIT_PERCENT,
    UNIT_VOLT,
    UNIT_MINUTE,
    UNIT_HERTZ,
    UNIT_WATT,
    UNIT_SECOND,
)
```

`CONFIG_SCHEMA` ersetzen. Vorher:

```python
CONFIG_SCHEMA = sensor.sensor_schema(
    UpsHidSensor,
    accuracy_decimals=1,
).extend(
    {
        cv.GenerateID(CONF_UPS_HID_ID): cv.use_id(UpsHidComponent),
        cv.Required(CONF_TYPE): cv.one_of(*SENSOR_TYPES, lower=True),
    }
)
```

Nachher:

```python
def _apply_type_defaults(config):
    """Fill unit/device_class/accuracy from SENSOR_TYPES unless the user set them.

    ESPHome removed the runtime setters set_unit_of_measurement()/set_device_class()
    from sensor::Sensor; entity metadata is applied at code generation time from the
    validated config. The defaults therefore have to land in the config, not in a
    cg.add() call.
    """
    type_defaults = SENSOR_TYPES.get(config[CONF_TYPE], {})

    if CONF_UNIT_OF_MEASUREMENT not in config and "unit" in type_defaults:
        config[CONF_UNIT_OF_MEASUREMENT] = type_defaults["unit"]
    if CONF_DEVICE_CLASS not in config and "device_class" in type_defaults:
        config[CONF_DEVICE_CLASS] = type_defaults["device_class"]
    if CONF_ACCURACY_DECIMALS not in config:
        config[CONF_ACCURACY_DECIMALS] = type_defaults.get("accuracy_decimals", 1)

    return config


CONFIG_SCHEMA = cv.All(
    sensor.sensor_schema(UpsHidSensor).extend(
        {
            cv.GenerateID(CONF_UPS_HID_ID): cv.use_id(UpsHidComponent),
            cv.Required(CONF_TYPE): cv.one_of(*SENSOR_TYPES, lower=True),
        }
    ),
    _apply_type_defaults,
)
```

`accuracy_decimals=1` wandert bewusst aus dem Schema in den Validator: Als Schema-Default hätte der
Schlüssel *immer* existiert, weshalb die typspezifischen Werte aus `SENSOR_TYPES` bisher nie
angewendet wurden. Jetzt greift z. B. `battery_level` korrekt mit 0 Nachkommastellen, und nur ohne
Typangabe bleibt 1 als Rückfallwert.

In `to_code` den kompletten Nachlauf ab `cg.add(parent.register_sensor(...))` entfernen. Vorher:

```python
    cg.add(parent.register_sensor(var, sensor_type))

    # Apply sensor type specific configuration
    if sensor_type in SENSOR_TYPES:
        sensor_config = SENSOR_TYPES[sensor_type]

        # Override config with sensor type defaults if not specified
        if "unit_of_measurement" not in config and "unit" in sensor_config:
            cg.add(var.set_unit_of_measurement(sensor_config["unit"]))

        if "device_class" not in config and "device_class" in sensor_config:
            cg.add(var.set_device_class(sensor_config["device_class"]))

        if "accuracy_decimals" not in config and "accuracy_decimals" in sensor_config:
            cg.add(var.set_accuracy_decimals(sensor_config["accuracy_decimals"]))
```

Nachher:

```python
    cg.add(parent.register_sensor(var, sensor_type))
```

- [ ] **Schritt 7: `binary_sensor.py` auf Konfigurations-Defaults umstellen**

Import erweitern:

```python
from esphome.const import (
    CONF_DEVICE_CLASS,
    CONF_TYPE,
```

`CONFIG_SCHEMA` ersetzen. Vorher:

```python
CONFIG_SCHEMA = binary_sensor.binary_sensor_schema(UpsHidBinarySensor).extend(
    {
        cv.GenerateID(CONF_UPS_HID_ID): cv.use_id(UpsHidComponent),
        cv.Required(CONF_TYPE): cv.one_of(*BINARY_SENSOR_TYPES, lower=True),
    }
)
```

Nachher:

```python
def _apply_type_defaults(config):
    """Fill device_class from BINARY_SENSOR_TYPES unless the user set it.

    ESPHome removed binary_sensor::BinarySensor::set_device_class(); the device class
    is applied at code generation time from the validated config.
    """
    type_defaults = BINARY_SENSOR_TYPES.get(config[CONF_TYPE], {})
    if CONF_DEVICE_CLASS not in config and "device_class" in type_defaults:
        config[CONF_DEVICE_CLASS] = type_defaults["device_class"]
    return config


CONFIG_SCHEMA = cv.All(
    binary_sensor.binary_sensor_schema(UpsHidBinarySensor).extend(
        {
            cv.GenerateID(CONF_UPS_HID_ID): cv.use_id(UpsHidComponent),
            cv.Required(CONF_TYPE): cv.one_of(*BINARY_SENSOR_TYPES, lower=True),
        }
    ),
    _apply_type_defaults,
)
```

In `to_code` den Nachlauf entfernen. Vorher:

```python
    cg.add(parent.register_binary_sensor(var, sensor_type))

    # Apply sensor type specific configuration
    if sensor_type in BINARY_SENSOR_TYPES:
        sensor_config = BINARY_SENSOR_TYPES[sensor_type]

        # Override config with sensor type defaults if not specified
        if "device_class" not in config and "device_class" in sensor_config:
            cg.add(var.set_device_class(sensor_config["device_class"]))
```

Nachher:

```python
    cg.add(parent.register_binary_sensor(var, sensor_type))
```

- [ ] **Schritt 8: Prüfen, dass keine entfernten Setter mehr aufgerufen werden**

```bash
cd /home/claude/eaton/esphome-components
grep -rn "cg.add(var.set_unit_of_measurement\|cg.add(var.set_device_class" components/
```

Erwartet: keine Ausgabe.

- [ ] **Schritt 9: Build muss grün sein**

```bash
cd /home/claude/eaton
./build.sh compile eaton-ellipse-eco.yaml 2>&1 | tee /tmp/eaton2.log; echo "Exit: ${PIPESTATUS[0]}"
tr '\r' '\n' < /tmp/eaton2.log | grep -E "FAILED:|Successfully compiled|RAM:|Flash:"
ls -la .esphome/build/eaton-ellipse-eco/build/firmware.factory.bin
```

Erwartet: Exit `0`, kein `FAILED:`, und

```
RAM:   [==        ]  19.7% (used 67195 bytes from 341760 bytes)
Flash: [=         ]  10.2% (used 832839 bytes from 8126464 bytes)
INFO Successfully compiled program.
```

sowie eine `firmware.factory.bin` von rund 900 kB.

- [ ] **Schritt 10: Alte Konfiguration darf nicht kaputtgegangen sein**

```bash
./build.sh compile nut-ups-hid.yaml 2>&1 | tr '\r' '\n' | grep -E "FAILED:|Successfully compiled"
```

Erwartet: `INFO Successfully compiled program.`, kein `FAILED:`.

- [ ] **Schritt 11: Commits**

Zwei getrennte Commits, damit der Komponenten-Fix sauber in den Upstream-PR aus Task 8 wandert:

```bash
cd /home/claude/eaton/esphome-components
git add components/ups_hid/sensor.py components/ups_hid/binary_sensor.py
git commit -m "fix(ups-hid): apply entity defaults via config instead of runtime setters

ESPHome removed sensor::Sensor::set_unit_of_measurement()/set_device_class() and
binary_sensor::BinarySensor::set_device_class(); entity metadata is now applied at
code generation time from the validated config. The generated main.cpp therefore
failed with 'has no member named set_unit_of_measurement'.

The per-type defaults now land in the config through a validator, so the YAML
surface is unchanged. Moving accuracy_decimals out of sensor_schema() also fixes a
latent bug: as a schema default the key always existed, so the per-type
accuracy_decimals values in SENSOR_TYPES were never applied."

cd /home/claude/eaton
git add eaton-ellipse-eco.yaml tests/validate_configs.sh
git commit -m "feat: ethernet-only konfiguration fuer waveshare esp32-s3-eth"
```

---

### Task 5: Hardware-Dokumentation

**Files:**
- Create: `docs/hardware-esp32s3-eth-usb.md`

**Interfaces:**
- Consumes: nichts (reine Doku).
- Produces: die Referenz, auf die Task 6 beim Bring-up zurückgreift.

---

- [ ] **Schritt 1: Doku schreiben**

````markdown
# Waveshare ESP32-S3-ETH: Verkabelung und Inbetriebnahme

## Pinbelegung (Board fest verdrahtet)

| Funktion | GPIO | Quelle |
|----------|------|--------|
| W5500 SCLK | GPIO13 | Waveshare-Wiki, „Network port control pin description" |
| W5500 MOSI | GPIO11 | dito |
| W5500 MISO | GPIO12 | dito |
| W5500 CS   | GPIO14 | dito |
| W5500 RST  | GPIO9  | dito |
| W5500 INT  | GPIO10 | dito |
| TF-Karte CS/MOSI/MISO/SCK | GPIO4 / GPIO6 / GPIO5 / GPIO7 | Wiki, „TF card control pin description" — ungenutzt |
| USB D− | GPIO19 | ESP32-S3 native USB, fest am USB-C-Port |
| USB D+ | GPIO20 | dito |

## USB-Host

Der ESP32-S3 hat **eine** USB-Peripherie-Padgruppe (GPIO19/20), die entweder als USB-Serial-JTAG
(Flashen, Konsole) **oder** als USB-OTG-Host betrieben wird. Deshalb:

- Der Logger läuft in `eaton-ellipse-eco.yaml` auf `UART0`, nicht über USB.
- Nach dem Flashen der Firmware ist über USB **keine** serielle Konsole mehr verfügbar.
  Logs kommen über `./build.sh logs eaton-ellipse-eco.yaml` (ESPHome-API über Ethernet).
- Flashen ist trotzdem jederzeit möglich: Der ROM-Bootloader nutzt USB-Serial-JTAG unabhängig von
  der Anwendung. BOOT-Taste halten, RESET drücken, loslassen → Download-Modus.

### VBUS

Laut Schaltplan ist das Netz `USB VCC` des USB-C-Ports direkt mit `POE 5V` verbunden. Im
PoE-Betrieb liegen also 5 V am VBUS-Pin des USB-C-Ports an, und das Board kann die USV-Seite
speisen. Das ist Voraussetzung dafür, dass die USV (self-powered USB-Device) ihre D+-Pull-Up
aktiviert und überhaupt enumeriert wird.

**Vor dem ersten Anschluss messen:**

1. Board nur über PoE versorgen (kein USB-Kabel zum PC).
2. Mit dem Multimeter am USB-C-Port zwischen VBUS und GND messen.
3. Erwartet: 4,75–5,25 V. Wird nichts gemessen, ist der USB-Pfad nicht rückspeisefähig — dann
   VBUS separat von einem 5V-Pin des Pico-Headers auf die USB-A-Buchse legen.

**Warnung:** Weil `USB VCC` und `POE 5V` verbunden sind, dürfen PoE-Speisung und ein USB-Kabel zum
PC nicht gleichzeitig anliegen. Beim Flashen also PoE-Kabel ziehen.

### Verkabelung zur USV

```
ESP32-S3-ETH USB-C  ──[USB-C-OTG-Adapter]──  USB-A-Buchse
                                                  │
                                    USB-A ↔ USB-B Kabel
                                                  │
                                      Eaton Ellipse ECO 1200 (USB-B)
```

Der OTG-Adapter muss nur VBUS, D+, D− und GND durchreichen; der ESP32-S3 macht keine
CC-Aushandlung, USB-Host-Mode wird rein per Firmware gesetzt.

## PoE-Budget

PoE Module (B) ist IEEE 802.3af (Class 0, bis 12,95 W am Verbraucher). Verbrauch:
ESP32-S3 + W5500 unter Last ≈ 1,5 W. Die USV ist self-powered und zieht über VBUS praktisch
nichts. Reserve ist damit reichlich.

## Flash-Vorgang (Erstinbetriebnahme)

```bash
cd /home/claude/eaton
./build.sh compile eaton-ellipse-eco.yaml
```

Das Image liegt danach unter `.esphome/build/eaton-ellipse-eco/build/firmware.factory.bin`.
Flashen vom Host (PoE-Kabel abgezogen, USB-C am PC, BOOT+RESET für Download-Modus):

```bash
esptool.py --chip esp32s3 --port /dev/ttyACM0 --baud 921600 \
  write_flash 0x0 .esphome/build/eaton-ellipse-eco/build/firmware.factory.bin
```

Ab dem zweiten Mal per OTA über Ethernet:

```bash
./build.sh run eaton-ellipse-eco.yaml
```

## Erwartete Logausgabe nach dem Start

```
[C][ethernet:xxx]: Ethernet:
[C][ethernet:xxx]:   IP Address: 192.168.x.x
[I][ups_hid.esp32_usb:xxx]: Initializing ESP32 USB transport
[I][ups_hid.esp32_usb:xxx]: USB Host tasks created successfully
[I][ups_hid.protocol_factory:xxx]: Successfully created fallback protocol 'Generic HID' for vendor 0x0463
[C][nut_server:xxx]: NUT Server:
[C][nut_server:xxx]:   Port: 3493
[C][nut_server:xxx]:   UPS Name: eaton
```
````

- [ ] **Schritt 2: Doku gegen die Konfiguration prüfen**

```bash
cd /home/claude/eaton
grep -E "GPIO(9|10|11|12|13|14)" eaton-ellipse-eco.yaml
grep -E "GPIO(9|10|11|12|13|14)" docs/hardware-esp32s3-eth-usb.md
```

Erwartet: Beide Listen nennen dieselben sechs GPIOs mit derselben Funktionszuordnung.

- [ ] **Schritt 3: Commit**

```bash
git add docs/hardware-esp32s3-eth-usb.md
git commit -m "docs: verkabelung und inbetriebnahme des esp32-s3-eth"
```

---

### Task 6: Hardware-Bring-up

Manuelle Aufgabe am Gerät. Nicht überspringen — alle folgenden Aussagen über NUT-Variablen hängen
davon ab, dass die USV überhaupt enumeriert.

**Files:**
- Modify: `docs/hardware-esp32s3-eth-usb.md` (Abschnitt „Messergebnisse" anfügen)

**Interfaces:**
- Consumes: `firmware.factory.bin` aus Task 4, Doku aus Task 5.
- Produces: bestätigte Logausgabe und eine `upsc`-Ausgabe vom Gerät, die Task 7 als Ist-Stand nutzt.

---

Reihenfolge beachten: **erst flashen, dann abstecken, dann PoE, dann messen.** PoE-Speisung und
USB-Kabel zum PC dürfen nie gleichzeitig anliegen — `USB VCC` und `POE 5V` sind laut Schaltplan
direkt verbunden, beide Quellen würden gegeneinander speisen. Deshalb wird nicht vor dem Flashen
gemessen.

- [ ] **Schritt 1: Firmware flashen (nur USB, kein PoE)**

PoE-Kabel abgezogen lassen. Board per USB-C an den Rechner, in den Download-Modus versetzen
(BOOT halten, RESET drücken, BOOT loslassen), dann:

```bash
cd /home/claude/eaton
./build.sh compile eaton-ellipse-eco.yaml
esptool --chip esp32s3 --port /dev/ttyACM0 --baud 921600 \
  write_flash 0x0 .esphome/build/eaton-ellipse-eco/build/firmware.factory.bin
```

`esptool` muss auf dem Rechner installiert sein (`pipx install esptool`); `./build.sh upload` taugt
für den Erstflash nicht, weil der Container kein `--device` durchgereicht bekommt und
`/dev/ttyACM0` deshalb nicht sieht.

- [ ] **Schritt 2: USB abziehen, PoE anschließen, Ausgang mit dem USB-C-Meter prüfen**

USB-Kabel zum Rechner abziehen. Dann PoE-Kabel anschließen. Anschließend ein USB-C-Meter (USB-C
Power Meter / USB-Tester) am USB-C-Port des Boards anschließen und ablesen.

Erwartet: **4,75–5,25 V**. Das belegt, dass das Board im PoE-Betrieb über den USB-C-Port nach außen
speist — Voraussetzung dafür, dass die USV als self-powered USB-Device ihre D+-Pull-Up aktiviert
und überhaupt enumeriert wird.

Zeigt das Meter **keine oder zu geringe Spannung**, hier stoppen und mit dem Nutzer klären: dann
ist der USB-Pfad nicht rückspeisefähig und es braucht eine USB-A-Buchse mit separater
5V-Einspeisung vom Pico-Header. Task 5 ist in dem Fall entsprechend zu ergänzen.

Das Meter bleibt am besten in der Strecke, wenn im nächsten Schritt die USV angesteckt wird — die
angezeigte Stromaufnahme ist der schnellste Hinweis darauf, ob überhaupt eine Last hängt.

Gemessene Werte (Spannung und Strom) notieren, sie gehen in Schritt 6.

- [ ] **Schritt 3: Ethernet prüfen**

Bei angeschlossenem PoE und abgezogenem USB-Kabel zum Rechner:

```bash
./build.sh logs eaton-ellipse-eco.yaml
```

Erwartet: `[C][ethernet:` mit einer IP-Adresse aus dem LAN. Kein `wifi:`-Logeintrag.

- [ ] **Schritt 4: USV anschließen und Enumeration prüfen**

USV per OTG-Adapter + USB-A↔USB-B-Kabel anstecken, Logs weiter beobachten.

Erwartet:

```
[I][ups_hid.esp32_usb:xxx]: USB Host tasks created successfully
[I][ups_hid.protocol_factory:xxx]: Successfully created fallback protocol 'Generic HID' for vendor 0x0463
```

Erscheint stattdessen `[W][ups_hid.protocol_factory]: No suitable protocol found for vendor 0x....`,
Loglevel für die Detailanalyse hochdrehen: in `eaton-ellipse-eco.yaml` unter `logger.logs`
`ups_hid: DEBUG` und `ups_hid.esp32_usb: DEBUG` setzen, neu flashen.

- [ ] **Schritt 5: NUT-Server von einem Client abfragen**

Von einem Rechner im selben LAN:

```bash
upsc eaton@<ip-des-esp32>:3493
```

Ausgabe in Datei sichern:

```bash
upsc eaton@<ip-des-esp32>:3493 > /tmp/esp32-upsc.txt 2>&1
cat /tmp/esp32-upsc.txt
```

Erwartet: eine Variablenliste, mindestens mit `ups.mfr`, `ups.model`, `ups.status`,
`battery.charge`, `battery.runtime`, `input.voltage`, `output.voltage`, `ups.load`.

- [ ] **Schritt 6: Messergebnisse dokumentieren und committen**

An `docs/hardware-esp32s3-eth-usb.md` anhängen:

```markdown
## Messergebnisse (Bring-up am <Datum>)

- USB-C-Meter am Board-Port bei reinem PoE-Betrieb, ohne USV: **<Spannung> V**, **<Strom> mA**
- dasselbe mit angesteckter USV: **<Spannung> V**, **<Strom> mA**
- Ethernet-IP: **<IP>**
- Erkanntes Protokoll: **<aus dem Log>**
- `upsc`-Ausgabe: siehe `docs/nut-variablen-abgleich.md`
```

```bash
git add docs/hardware-esp32s3-eth-usb.md
git commit -m "docs: bring-up messergebnisse"
```

---

### Task 7: NUT-Variablen gegen die Referenz abgleichen

**Files:**
- Create: `docs/nut-variablen-abgleich.md`
- Modify: `esphome-components/components/nut_server/nut_server.cpp` (Funktionen `get_ups_var`,
  `handle_list_var`, `handle_legacy_list_vars`)

**Interfaces:**
- Consumes: `/tmp/esp32-upsc.txt` aus Task 6, Referenzliste aus der Spec.
- Produces: erweiterte Variablenabdeckung im NUT-Server.

**Datenquellen, die `ups_hid` bereits vorhält** (aus `data_*.h` — nur diese können ohne
Protokollerweiterung bedient werden):

| NUT-Variable | Feld in `UpsData` |
|--------------|-------------------|
| `device.mfr` / `ups.mfr` | `device.manufacturer` |
| `device.model` / `ups.model` | `device.model` |
| `device.serial` / `ups.serial` | `device.serial_number` |
| `ups.firmware` | `device.firmware_version` |
| `ups.vendorid` | `device.usb_vendor_id` |
| `ups.productid` | `device.usb_product_id` |
| `battery.charge.low` | `battery.charge_low` |
| `battery.type` | `battery.type` |
| `battery.status` | `battery.status` |
| `ups.beeper.status` | `config.beeper_status` |
| `ups.delay.shutdown` | `config.delay_shutdown` |
| `ups.delay.start` | `config.delay_start` |
| `output.frequency` | `power.frequency` |

**Nicht abbildbar ohne Protokollerweiterung** (kein Feld im Datenmodell):
`device.type` (konstant `ups`), `driver.*` (konstant setzbar), `ups.realpower` (nur `nominal`
vorhanden), `ups.timer.shutdown` / `ups.timer.start`, `outlet.*` (PowerShare-Ausgänge der Ellipse
ECO — im Datenmodell gar nicht vorgesehen), `output.frequency.nominal`.

---

- [ ] **Schritt 1: Ist/Soll-Vergleich schreiben**

```bash
cd /home/claude/eaton
mkdir -p docs
cut -d' ' -f1 /tmp/esp32-upsc.txt | sort > /tmp/ist.txt
cat > /tmp/soll.txt <<'EOF'
battery.charge
battery.charge.low
battery.runtime
battery.type
device.mfr
device.model
device.serial
device.type
input.transfer.high
input.transfer.low
output.frequency.nominal
output.voltage
output.voltage.nominal
ups.beeper.status
ups.delay.shutdown
ups.delay.start
ups.firmware
ups.load
ups.mfr
ups.model
ups.power.nominal
ups.productid
ups.realpower
ups.serial
ups.status
ups.timer.shutdown
ups.timer.start
ups.vendorid
EOF
sort -o /tmp/soll.txt /tmp/soll.txt
echo "=== fehlt auf dem ESP32 ==="; comm -13 /tmp/ist.txt /tmp/soll.txt
echo "=== zusätzlich auf dem ESP32 ==="; comm -23 /tmp/ist.txt /tmp/soll.txt
```

Ergebnis in `docs/nut-variablen-abgleich.md` festhalten: eine Tabelle mit den Spalten
`Variable | Referenzwert | ESP32-Wert | Status (ok / fehlt / abweichend) | Maßnahme`.
Die vollständige `upsc`-Ausgabe des ESP32 als Codeblock anhängen.

- [ ] **Schritt 2: Fehlende, aber vorhandene Variablen im NUT-Server ergänzen**

In `components/nut_server/nut_server.cpp`, Funktion `get_ups_var` (ab Zeile ~758), vor dem
bestehenden `if (var_name == "ups.status")` einfügen. `ups_data` ist dort bereits die lokale
Kopie der UPS-Daten:

```cpp
    // Geräteidentität — device.* spiegelt ups.* (NUT 2.8 Konvention)
    if (var_name == "device.type") return "ups";
    if (var_name == "device.mfr") return get_ups_manufacturer();
    if (var_name == "device.model") return get_ups_model();
    if (var_name == "device.serial" && !ups_data.device.serial_number.empty()) {
      return format_nut_value(ups_data.device.serial_number);
    }
    if (var_name == "ups.vendorid" && ups_data.device.usb_vendor_id != 0) {
      char buf[8];
      snprintf(buf, sizeof(buf), "%04x", ups_data.device.usb_vendor_id);
      return std::string(buf);
    }
    if (var_name == "ups.productid" && ups_data.device.usb_product_id != 0) {
      char buf[8];
      snprintf(buf, sizeof(buf), "%04x", ups_data.device.usb_product_id);
      return std::string(buf);
    }

    // Batterie
    if (var_name == "battery.charge.low" && !std::isnan(ups_data.battery.charge_low)) {
      return format_nut_value(std::to_string(ups_data.battery.charge_low));
    }
    if (var_name == "battery.type" && !ups_data.battery.type.empty()) {
      return format_nut_value(ups_data.battery.type);
    }

    // Ausgang
    if (var_name == "output.frequency" && ups_data.power.frequency_valid()) {
      return format_nut_value(std::to_string(ups_data.power.frequency));
    }

    // Konfiguration
    if (var_name == "ups.beeper.status" && !ups_data.config.beeper_status.empty()) {
      return format_nut_value(ups_data.config.beeper_status);
    }
    if (var_name == "ups.delay.shutdown" && ups_data.config.delay_shutdown >= 0) {
      return std::to_string(ups_data.config.delay_shutdown);
    }
    if (var_name == "ups.delay.start" && ups_data.config.delay_start >= 0) {
      return std::to_string(ups_data.config.delay_start);
    }

    // Treiberkennung — Clients wie NUT-Monitor erwarten diese Felder
    if (var_name == "driver.name") return "esphome-ups-hid";
    if (var_name == "driver.version") return "1.0";
    if (var_name == "driver.version.internal") return ups_data.device.get_protocol_name();
```

- [ ] **Schritt 3: Dieselben Namen in die Variablenlisten aufnehmen**

In `nut_server.cpp` die Liste ab Zeile ~470 (genutzt von `handle_list_var`) um die neuen Namen
erweitern:

```cpp
    "ups.mfr", "ups.model", "ups.status", "ups.serial", "ups.firmware",
    "ups.vendorid", "ups.productid",
    "device.type", "device.mfr", "device.model", "device.serial",
    "driver.name", "driver.version", "driver.version.internal",
    "battery.charge", "battery.voltage", "battery.voltage.nominal", "battery.runtime",
    "battery.charge.low", "battery.type",
    "input.voltage", "input.voltage.nominal", "input.frequency",
    "input.transfer.low", "input.transfer.high",
    "output.voltage", "output.voltage.nominal", "output.frequency",
    "ups.load", "ups.realpower.nominal", "ups.power.nominal",
    "ups.beeper.status", "ups.delay.shutdown", "ups.delay.start"
```

- [ ] **Schritt 4: Bauen und auf dem Gerät prüfen**

```bash
cd /home/claude/eaton
./build.sh compile eaton-ellipse-eco.yaml 2>&1 | tr '\r' '\n' | grep -E 'FAILED:|Successfully compiled'
./build.sh run eaton-ellipse-eco.yaml
```

Erwartet: `INFO Successfully compiled program.`, kein `FAILED:`. Danach vom LAN-Client:

```bash
upsc eaton@<ip-des-esp32>:3493 | sort > /tmp/esp32-upsc-v2.txt
diff <(cut -d' ' -f1 /tmp/esp32-upsc.txt | sort) <(cut -d' ' -f1 /tmp/esp32-upsc-v2.txt)
```

Erwartet: Die in Schritt 2/3 ergänzten Variablennamen erscheinen zusätzlich. Variablen, für die die
USV keine Daten liefert, fehlen weiterhin — das ist korrekt, NUT erwartet keine leeren Werte.

- [ ] **Schritt 5: Abgleichsdokument aktualisieren und committen**

```bash
cd /home/claude/eaton/esphome-components
git add components/nut_server/nut_server.cpp
git commit -m "feat(nut-server): expose device.*, driver.*, battery.type and config vars"

cd /home/claude/eaton
git add docs/nut-variablen-abgleich.md
git commit -m "docs: nut-variablen ist/soll-abgleich gegen bestehenden nut-server"
```

---

### Task 8: Fixes upstream anbieten

**Files:**
- Modify: keine Quelldateien; nur Git-Remote und Branch.

**Interfaces:**
- Consumes: Branch `fix/platform-guards-and-socket-namespace` mit den Komponenten-Commits aus
  Task 2, 3, 4 und 7.
- Produces: einen Fork unter dem GitHub-Account `zeroflow` und einen offenen PR gegen
  `bullshit/esphome-components`.

---

- [ ] **Schritt 1: gh-Authentifizierung prüfen**

```bash
gh auth status
```

Erwartet: `✓ Logged in to github.com as zeroflow` und `Token scopes: gist, read:org, repo, workflow`.
Fehlt `repo`, hier stoppen und den Nutzer um ein Token mit `repo`-Scope bitten.

- [ ] **Schritt 2: Fork anlegen und als Remote eintragen**

```bash
cd /home/claude/eaton/esphome-components
gh repo fork bullshit/esphome-components --remote=true --remote-name=fork --clone=false
git remote -v
```

Erwartet: `fork  https://github.com/zeroflow/esphome-components.git (push)`.

- [ ] **Schritt 3: Branch pushen**

```bash
git push -u fork fix/platform-guards-and-socket-namespace
```

- [ ] **Schritt 4: PR anlegen**

```bash
gh pr create \
  --repo bullshit/esphome-components \
  --base main \
  --head zeroflow:fix/platform-guards-and-socket-namespace \
  --title "fix: build with ESPHome 2026.8 (platform guards, socket namespace, entity defaults)" \
  --body 'Three independent build failures, all reproduced with `esphome compile` against
`ghcr.io/esphome/esphome:2026.8.0`.

**1. `nut_server.cpp` does not compile.**
`esphome/core/util.h` pulls in `components/api/api_server.h`, which pulls in
`components/socket/socket.h`. That header opens `namespace esphome::socket`. Inside
`namespace esphome::nut_server` the unqualified name `socket` therefore resolves to the
namespace rather than the global lwIP function:

```
../src/esphome/components/nut_server/nut_server.cpp:76:26: error: expected primary-expression before ( token
   76 |   server_socket_ = socket(AF_INET, SOCK_STREAM, 0);
```

Fixed by qualifying the BSD socket calls with `::`.

**2. `ups_hid` platform files are not guarded.**
ESPHome compiles every `.cpp` of an external component regardless of which platforms the YAML
loads. `sensor_numeric`, `sensor_binary`, `sensor_text`, `control_button` and `control_number`
include their platform headers unconditionally, so any config that does not load all five
platforms fails with `fatal error: esphome/components/<platform>/<platform>.h: No such file or
directory`. `ups_hid.h`/`.cpp` were already guarded with `USE_*`; only the platform files were
missing it. Fixed by wrapping them in the matching `#ifdef USE_*`.

**3. `sensor.py` / `binary_sensor.py` call setters that no longer exist.**
Both apply their per-type defaults at runtime via `cg.add(var.set_unit_of_measurement(...))` and
`cg.add(var.set_device_class(...))`. ESPHome removed those setters; entity metadata is now applied
at code generation time from the validated config (`setup_device_class()` /
`setup_unit_of_measurement()`). Any config using `platform: ups_hid` sensors fails with:

```
../src/main.cpp:414:28: error: class esphome::ups_hid::UpsHidSensor has no member named set_unit_of_measurement
```

Fixed by moving the defaults into a config validator, so the YAML surface is unchanged. Taking
`accuracy_decimals` out of `sensor_schema()` also fixes a latent bug: as a schema default the key
always existed, so the per-type `accuracy_decimals` values in `SENSOR_TYPES` were never applied.

Verified against `ghcr.io/esphome/esphome:2026.8.0` (ESP-IDF 5.5.5, esp32s3): a minimal
`ups_hid` + `nut_server` config and a full config with all five platforms both compile clean.
Failures 1 and 2 also reproduce on `2026.7.0`, so those are not a 2026.8 regression.

Tested on a Waveshare ESP32-S3-ETH driving an Eaton Ellipse ECO 1200 (VID 0x0463) over USB-HID
with the NUT server on Ethernet.'
```

- [ ] **Schritt 5: PR-Link festhalten**

```bash
gh pr list --repo bullshit/esphome-components --author zeroflow
```

Den Link in `docs/nut-variablen-abgleich.md` unter „Upstream" notieren und committen.

---

## Selbstprüfung

**Spec-Abdeckung:**

| Anforderung | Aufgabe |
|-------------|---------|
| R1 Reproduzierbarer Build | Task 1 |
| R2 Grüner Build mit 2026.8.0 | Task 2 + Task 3 (minimale Config), Task 4 Schritt 6–10 (volle Config) |
| R3 Ethernet-Only-Firmware | Task 4 |
| R4 Hardware-Doku | Task 5 (+ Messwerte in Task 6) |
| R5 NUT-Abgleich | Task 6 Schritt 5, Task 7 |
| R6 Upstream-PR | Task 8 |

**Offene Punkte, die erst am Gerät entschieden werden können:**

1. **VBUS-Messung (Task 6 Schritt 1).** Der Schaltplanbefund (`USB VCC` ↔ `POE 5V`) ist eine
   Nutzerangabe, nicht gemessen. Fällt die Messung negativ aus, braucht es eine USB-A-Buchse mit
   separater 5V-Einspeisung vom Pico-Header — das ändert Task 5 und Task 6, nicht den Rest.
2. **Generic-HID-Abdeckung für die Ellipse ECO.** Das Upstream-README stuft Eaton/MGE als
   „⚠️ Limited" ein und nennt nur `0x06DA`; die USV hier meldet `0x0463`. Welche Felder das
   Generic-HID-Protokoll tatsächlich füllt, zeigt sich erst in Task 6 Schritt 4. Erst danach ist
   entscheidbar, ob eine Protokollerweiterung (analog `protocol_apc.cpp`) nötig ist. Das wäre eine
   eigene Planungsrunde und ist bewusst **nicht** Teil dieses Plans.
3. **`outlet.*`-Variablen.** Die PowerShare-Ausgänge der Ellipse ECO haben im Datenmodell von
   `ups_hid` überhaupt keine Entsprechung. Sie bleiben in diesem Plan außen vor und sind in
   `docs/nut-variablen-abgleich.md` als Lücke zu dokumentieren.
