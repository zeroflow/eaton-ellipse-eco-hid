# eaton-nut-ups-bridge

ESPHome-Firmware, die eine Eaton Ellipse ECO 1200 USV per USB-HID ausliest und ihre Messwerte
über einen eingebetteten NUT-Server (Network UPS Tools) im Netzwerk bereitstellt. Zielhardware
ist ein Waveshare ESP32-S3-ETH mit PoE, das die USV per USB-Host-Anschluss abfragt.

## Externe Komponente

Die ESPHome-Komponenten `ups_hid` und `nut_server` sind nicht Teil dieses Repos und werden
nach `esphome-components/` erwartet:

```bash
git clone https://github.com/bullshit/esphome-components esphome-components
```

Zusätzlich werden Build-Fixes benötigt, ohne die ESPHome 2026.8.0 nicht durchkompiliert
(fehlende Plattform-Guards, eine Namensraumkollision im NUT-Server, entfernte Entity-Setter).
Sie liegen auf dem Branch `fix/platform-guards-and-socket-namespace` und sind noch **nicht**
upstream gemerged — dieser Branch existiert derzeit ausschließlich im lokalen Klon dieses
Rechners. Was er im Einzelnen behebt, steht im Implementierungsplan unter
`docs/superpowers/plans/2026-08-21-eaton-nut-ups-esp32s3-eth.md`, Abschnitt „Ausgangsbefund".

## Secrets einrichten

```bash
cp secrets.yaml.example secrets.yaml
```

Anschließend `secrets.yaml` mit echten Werten ausfüllen (siehe Kommentare in der Datei).

## Build

```bash
./build.sh config   eaton-ellipse-eco.yaml   # Konfiguration validieren
./build.sh compile  eaton-ellipse-eco.yaml   # Firmware bauen
./build.sh run       eaton-ellipse-eco.yaml  # compile + upload + logs
```

`build.sh` ist ein Docker-Wrapper — es muss kein ESPHome lokal installiert sein.

## Inbetriebnahme

Für Verkabelung, Flash-Vorgang und die Checkliste zur Erstinbetriebnahme am echten Gerät siehe
[`docs/hardware-esp32s3-eth-usb.md`](docs/hardware-esp32s3-eth-usb.md).
