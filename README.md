# eaton-nut-ups-bridge

ESPHome-Firmware, die eine Eaton Ellipse ECO 1200 USV per USB-HID ausliest und ihre Messwerte
über einen eingebetteten NUT-Server (Network UPS Tools) im Netzwerk bereitstellt. Zielhardware
ist ein Waveshare ESP32-S3-ETH mit PoE, das die USV per USB-Host-Anschluss abfragt.

## Externe Komponente beschafft

Die USB-HID- und NUT-Server-Logik liegt in einer separaten, nicht getrackten Komponente. Sie
muss vor jedem Build daneben geklont werden:

```bash
git clone https://github.com/bullshit/esphome-components esphome-components
git -C esphome-components checkout fix/platform-guards-and-socket-namespace
```

Der Branch `fix/platform-guards-and-socket-namespace` wird zwingend benötigt — er enthält die
Build-Fixes für ESPHome 2026.8.0, ohne die die Konfiguration nicht kompiliert.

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
