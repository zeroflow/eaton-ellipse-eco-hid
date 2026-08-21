# eaton-ellipse-eco-hid

ESPHome-Firmware, die eine Eaton Ellipse ECO 1200 USV per USB-HID ausliest und ihre Messwerte
über einen eingebetteten NUT-Server (Network UPS Tools) im Netzwerk bereitstellt. Zielhardware
ist ein Waveshare ESP32-S3-ETH mit PoE, das die USV per USB-Host-Anschluss abfragt.

Dazu die Grundlagenarbeit, die dabei entstanden ist: der ausgelesene HID-Report-Deskriptor des
Geräts, ein Parser dafür und eine Deckungstabelle, die für jeden der 94 angebotenen Usages
festhält, ob er exportiert wird — und wenn nicht, warum nicht.

| Wo | Was |
|---|---|
| [`tests/fixtures/eaton-ellipse-eco.rdesc.hex`](tests/fixtures/eaton-ellipse-eco.rdesc.hex) | Der Report-Deskriptor der Ellipse ECO 1200, 909 Byte, am Gerät erhoben |
| [`tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv`](tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv) | Deckungstabelle: Usage → NUT-Variable → ESPHome-Entity, je Zeile begründet |
| [`tools/parse-hid-rdesc.py`](tools/parse-hid-rdesc.py) | HID-Deskriptor-Parser, nur Standardbibliothek, Pfade in NUT-Schreibweise |
| [`docs/nut-variablen-abgleich.md`](docs/nut-variablen-abgleich.md) | Abgleich gegen die `usbhid-ups`-Referenz |

Der Deckungstest läuft ohne Gerät: `./tests/hid_coverage_test.sh`

## Externe Komponente

Die ESPHome-Komponenten `ups_hid` und `nut_server` sind nicht Teil dieses Repos und werden
nach `esphome-components/` erwartet.

Es werden Build-Fixes benötigt, ohne die ESPHome 2026.8.0 nicht durchkompiliert (fehlende
Plattform-Guards, eine Namensraumkollision im NUT-Server, entfernte Entity-Setter) sowie das
Eaton/MGE-Protokoll für Vendor `0x0463`. Beides liegt auf dem Branch
`fix/platform-guards-and-socket-namespace`:

```bash
git clone -b fix/platform-guards-and-socket-namespace \
  https://github.com/zeroflow/esphome-components esphome-components
```

Dieser Branch ist noch **nicht** upstream ([`bullshit/esphome-components`](https://github.com/bullshit/esphome-components))
gemerged. Was er im Einzelnen behebt, steht im Implementierungsplan unter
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
./upload.sh         eaton-ellipse-eco.yaml   # bauen, per OTA flashen, Erfolg belegen
```

`build.sh` ist ein Docker-Wrapper — es muss kein ESPHome lokal installiert sein.

`upload.sh` statt `build.sh run`: Bei aktivem Rollback meldet ESPHome „OTA successful" auch
dann, wenn das neue Image beim Start abstürzt und der Bootloader still auf das alte
zurückrollt. `upload.sh` vergleicht deshalb die `build_time_str` des Builds mit dem
`compiled on` des Boot-Banners und meldet einen stillen Rollback als eigenen Exitcode.

## Inbetriebnahme

Für Verkabelung, Flash-Vorgang und die Checkliste zur Erstinbetriebnahme am echten Gerät siehe
[`docs/hardware-esp32s3-eth-usb.md`](docs/hardware-esp32s3-eth-usb.md).
