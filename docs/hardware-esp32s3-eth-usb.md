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

Die Weboberfläche des Geräts (Port 80) ist passwortgeschützt. Die Zugangsdaten stehen in
`secrets.yaml` unter `web_username` und `web_password`; die Authentifizierung nutzt HTTP-Digest.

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
