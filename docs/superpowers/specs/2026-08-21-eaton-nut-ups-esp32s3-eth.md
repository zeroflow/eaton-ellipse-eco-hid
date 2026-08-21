# Spec: NUT-USV-Bridge für Eaton Ellipse ECO 1200 auf Waveshare ESP32-S3-ETH

**Datum:** 2026-08-21
**Status:** Angenommen

## Ausgangslage

Im Ordner `/home/claude/eaton` liegen:

- `esphome-components/` — Klon von https://github.com/bullshit/esphome-components (Komponenten `ups_hid`, `nut_server`, `ups_status_led`)
- `nut-ups-hid.yaml` — Beispielkonfiguration, deren `nut_server`-Teil nicht mehr kompiliert

Die USV wird heute von einem bestehenden NUT-Server per `usbhid-ups` (Treiber `MGE HID 1.46`) ausgelesen.
Ziel ist, diesen durch ein ESP32-basiertes Gerät zu ersetzen.

## Hardware

| Teil | Wert |
|------|------|
| Board | Waveshare ESP32-S3-ETH (ESP32-S3R8, 16 MB Flash, 8 MB PSRAM) |
| Ethernet | W5500 über SPI: SCLK=GPIO13, MOSI=GPIO11, MISO=GPIO12, CS=GPIO14, RST=GPIO9, INT=GPIO10 |
| Stromversorgung | PoE Module (B), IEEE 802.3af |
| USB | ESP32-S3 native USB-OTG auf GPIO19 (D−) / GPIO20 (D+), am USB-C-Port des Boards |
| USV | Eaton Ellipse ECO 1200, USB VID `0x0463`, PID `0xffff` |

Aus dem Schaltplan (vom Nutzer geprüft): Das Netz `USB VCC` des USB-C-Ports ist direkt mit `POE 5V`
verbunden. Der Port kann also im PoE-Betrieb 5 V nach außen speisen — Voraussetzung dafür, dass die
USV am USB-Host-Port erkannt wird.

## Referenz: Sollzustand der NUT-Variablen

Ausgabe des bestehenden `upsc` (Auszug, entspricht dem Zielumfang):

```
battery.charge 100          battery.charge.low 20       battery.runtime 3000
battery.type PbAc           device.mfr EATON            device.model Ellipse ECO 1200
device.serial 000000000     device.type ups             driver.name usbhid-ups
input.transfer.high 264     input.transfer.low 184      outlet.1.desc PowerShare Outlet 1
outlet.1.id 2               outlet.1.status on          outlet.1.switchable no
outlet.2.desc PowerShare Outlet 2                       outlet.2.id 3
outlet.2.status on          outlet.2.switchable no      outlet.desc Main Outlet
outlet.id 1                 outlet.power 25             outlet.switchable no
output.frequency.nominal 50 output.voltage 230.0        output.voltage.nominal 230
ups.beeper.status disabled  ups.delay.shutdown 20       ups.delay.start 30
ups.firmware 02             ups.load 6                  ups.mfr EATON
ups.model Ellipse ECO 1200  ups.power.nominal 1200      ups.productid ffff
ups.realpower 58            ups.serial 000000000        ups.status OL
ups.timer.shutdown -1       ups.timer.start -1          ups.vendorid 0463
```

## Anforderungen

### R1 — Reproduzierbarer Build
Ein `build.sh` im Projektverzeichnis baut jede YAML-Datei über Docker, ohne dass ESPHome lokal
installiert sein muss. Es unterstützt mindestens `config`, `compile`, `clean`, `upload`, `logs`,
`run`. Die ESPHome-Version ist über eine Variable pinbar (Default `2026.8.0`). Erzeugte Dateien
gehören dem aufrufenden Benutzer, nicht `root`.

### R2 — Build ist grün mit ESPHome 2026.8.0
Die Beispielkonfiguration mit aktiviertem `nut_server` kompiliert fehlerfrei. Bekannte Fehler
(empirisch reproduziert, siehe Plan) sind behoben.

### R3 — Ethernet-Only-Firmware für das Zielboard
Eine Konfiguration `eaton-ellipse-eco.yaml` für den Waveshare ESP32-S3-ETH:
- `ethernet:` mit W5500 und den oben genannten Pins
- **kein** `wifi:`, **kein** `captive_portal:` (Entscheidung des Nutzers: Ethernet only)
- Logger **nicht** über USB (USB-Serial-JTAG und USB-OTG teilen sich GPIO19/20)
- `ups_hid` + `nut_server`, Sensoren passend zum Referenzumfang oben

### R4 — Hardware-Inbetriebnahme dokumentiert
Eine Doku beschreibt USB-Verkabelung, VBUS-Messung, PoE-Budget, Flash-Vorgang und die zu
erwartenden Log-Zeilen.

### R5 — NUT-Ausgabe gegen Referenz geprüft
Die `upsc`-Ausgabe des ESP32 wird gegen die Referenzliste oben verglichen. Fehlende Variablen
werden dokumentiert; die, für die `ups_hid` bereits Daten hält, werden im `nut_server` ergänzt.

### R6 — Fixes upstream angeboten
Fixes werden lokal angewendet und zusätzlich als GitHub-Fork + Branch für einen PR an
`bullshit/esphome-components` vorbereitet (`gh` ist als `zeroflow` authentifiziert).

## Nicht im Umfang

- Produktive Ablösung des bestehenden NUT-Servers (erst nach erfolgreichem Feldtest)
- `ups_status_led`-Komponente
- Kamera-, SD-Karten- oder Pico-Header-Peripherie des Boards
