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

```bash
git clone -b fix/hid-robustheit \
  https://github.com/zeroflow/esphome-components esphome-components
```

`fix/hid-robustheit` setzt auf `fix/platform-guards-and-socket-namespace` auf und bringt
dessen Build-Fixes unveraendert mit, ohne die ESPHome 2026.8.0 nicht durchkompiliert
(fehlende Plattform-Guards, eine Namensraumkollision im NUT-Server, entfernte
Entity-Setter) sowie das Eaton/MGE-Protokoll fuer Vendor `0x0463`. Obendrauf kommt, was in
diesem Projekt seither gebaut wurde: die Erholungsleiter mit selbstbegrenztem Neustart und
Diagnose-Entities, ein NUT-Server, der lesende Kommandos ohne Anmeldung beantwortet und
veraltete Daten meldet statt sie zu erfinden, die Gegenprobe von Report 0x22 gegen 0x08,
und eine Status-LED, die bei voller Batterie gruen statt gelb zeigt.

`eaton-ellipse-eco.yaml` benutzt Schluessel, die es nur auf diesem Branch gibt
(`stage4_auto_reboot`, `recovery_errors_stage1`..`recovery_errors_stage4`,
`battery_full_threshold`) -- mit `fix/platform-guards-and-socket-namespace` allein
validiert diese Konfiguration nicht.

Keiner der beiden Branches ist bislang upstream
([`bullshit/esphome-components`](https://github.com/bullshit/esphome-components)) gemerged.
Was `fix/platform-guards-and-socket-namespace` im Einzelnen behebt, steht im
Implementierungsplan unter
`docs/superpowers/plans/2026-08-21-eaton-nut-ups-esp32s3-eth.md`, Abschnitt „Ausgangsbefund".

`tools/component-sha.sh` ermittelt die Commit-SHA des Checkouts `esphome-components/` --
zwoelf Hexziffern, mit Zusatz `-dirty` bei unsauberem Arbeitsbaum, `unknown` ohne
Checkout. `build.sh` und `upload.sh` nutzen sie, um die geflashte Firmware mit dem
tatsaechlich gebauten Codestand des Kind-Repos zu kennzeichnen.

## HID-Robustheit

Bei einem USB-Ausfall eskaliert die Komponente ueber vier Stufen: Protokoll neu erkennen
→ Geraet schliessen und neu oeffnen → Root-Port-Zyklus → selbstbegrenzter Neustart.
Ausfuehrlich beschrieben und belegt in [`docs/hid-robustheit.md`](docs/hid-robustheit.md).

Der Root-Port-Zyklus (Stufe 3) schaltet auf dieser Platine **kein VBUS ab** -- er wirkt
ausschliesslich im ESP32-eigenen USB-Host-Stack, siehe
[`docs/hid-robustheit/pruefung-stufe3-stackwirkung.md`](docs/hid-robustheit/pruefung-stufe3-stackwirkung.md).
Stufe 4 (selbstbegrenzter Neustart) ist in `eaton-ellipse-eco.yaml` ueber
`stage4_auto_reboot` eingeschaltet.

Zu beobachten: `usb_recovery_given_up` (die Leiter ist zu Ende, der richtige Ort fuer eine
Benachrichtigung), `usb_state` (Zustand und Grund im Klartext) und `last_recovery` (der
Zustand vor dem letzten automatischen Neustart, aus dem NVS). `last_recovery_reason`
traegt denselben Grund als kurze, stabile Marke fuer Automatisierungen.

## Werkzeuge und Tests

| Wo | Was |
|---|---|
| [`tools/ausfall-mitschnitt.sh`](tools/ausfall-mitschnitt.sh) | Mitschnitt eines Ausfalls: Entity-Zustaende und DEBUG-Log im selben Kanal, ueberlebt Geraete-Neustarts |
| [`tools/ausfall-dauerlauf.sh`](tools/ausfall-dauerlauf.sh) | Installiert eine systemd-User-Unit, die den Dauermitschnitt ohne angemeldete Sitzung am Laufen haelt |
| [`tools/entity-inventar.sh`](tools/entity-inventar.sh) | Prueft, ob jede Diagnose-Entity einen Wert liefert (SOAK-02) |
| [`tools/component-sha.sh`](tools/component-sha.sh) | Ermittelt die Commit-SHA des `esphome-components`-Checkouts fuer `build.sh`/`upload.sh` |
| [`tools/collect-hid-rdesc.sh`](tools/collect-hid-rdesc.sh) | Erhebt den HID-Report-Deskriptor einer USV an einem Linux-Rechner |
| [`tools/nut-vars.py`](tools/nut-vars.py) | Liest NUT-Variablen per TCP aus, ohne `upsc` zu benoetigen |

`tests/*.sh` laufen ohne Geraet und ohne Netz -- Ausnahme `build_sh_test.sh`, das fuer
`version` einen Docker-Container startet.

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
