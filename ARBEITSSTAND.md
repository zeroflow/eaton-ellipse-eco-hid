# Arbeitsstand — 2026-08-21

Ziel: Ein Waveshare ESP32-S3-ETH (PoE) liest die Eaton Ellipse ECO 1200 per USB-HID aus und
stellt die Daten über einen NUT-Server auf Port 3493 sowie die ESPHome-API bereit. Netzwerk
ausschließlich über W5500-Ethernet.

Ausgangslage war, dass die externen Komponenten `ups_hid` und `nut_server` aus
`bullshit/esphome-components` mit ESPHome 2026.8.0 nicht mehr kompilierten.

---

## Befunde: warum es nicht kompilierte

Es waren **drei unabhängige Fehlerklassen**, nicht eine. Alle drei reproduziert, nicht vermutet.

### 1. Namensraumkollision im NUT-Server

```
nut_server.cpp:76:26: error: expected primary-expression before '(' token
   76 |   server_socket_ = socket(AF_INET, SOCK_STREAM, 0);
```

`esphome/core/util.h` zieht unter `USE_API` die Datei `api/api_server.h` herein, die wiederum
`socket/socket.h` einbindet — und dort wird `namespace esphome::socket` geöffnet. Innerhalb von
`namespace esphome::nut_server` löst der unqualifizierte Name `socket` deshalb auf den
**Namensraum** auf statt auf die globale lwIP-Funktion.

Behoben durch Qualifizierung mit `::` an 18 Aufrufstellen.

### 2. Ungeschützte Plattform-Dateien in `ups_hid`

ESPHome kompiliert *jede* `.cpp` einer externen Komponente, unabhängig davon, welche Plattformen
die YAML lädt. Fünf Dateien inkludierten ihre Plattform-Header ungeschützt:

```
fatal error: esphome/components/button/button.h: No such file or directory
```

`ups_hid.h`/`.cpp` waren bereits korrekt mit `USE_*` abgesichert — nur die Plattform-Dateien nicht.
In den Upstream-Beispielkonfigurationen fällt das nicht auf, weil dort alle fünf Plattformen
geladen werden.

Behoben durch `#ifdef USE_SENSOR` / `USE_BINARY_SENSOR` / `USE_TEXT_SENSOR` / `USE_BUTTON` /
`USE_NUMBER` in `sensor_numeric`, `sensor_binary`, `sensor_text`, `control_button`,
`control_number` (je `.h` und `.cpp`).

### 3. Entfernte Laufzeit-Setter in der Codegenerierung

```
main.cpp:414:28: error: 'class esphome::ups_hid::UpsHidSensor' has no member named
  'set_unit_of_measurement'
```

`sensor.py` und `binary_sensor.py` setzten Typ-Defaults zur Laufzeit über
`cg.add(var.set_unit_of_measurement(...))`. ESPHome hat diese Setter entfernt; Entity-Metadaten
werden jetzt zur Codegenerierungszeit aus der validierten Konfiguration angewendet.

Behoben durch Verlagerung der Defaults in einen Config-Validator. Die YAML-Oberfläche bleibt
unverändert.

**Nebenbefund:** `accuracy_decimals=1` stand als Schema-Default in `sensor_schema()`, weshalb der
Schlüssel *immer* existierte und die typspezifischen Werte aus `SENSOR_TYPES` nie zum Zug kamen —
alle Sensoren bekamen 1 Nachkommastelle. Der Fix behebt das mit. Am Gerät verifiziert:
`Battery Charge` meldet jetzt `Accuracy Decimals: 0`.

### Korrektur zur ursprünglichen Annahme

Das ist **kein 2026.8.0-Regress**. Ein Vergleichsbuild mit `ghcr.io/esphome/esphome:2026.7.0`
schlägt mit denselben Fehlern fehl; die Include-Kette ist in 2026.7.0, 2026.7.4 und 2026.8.0
identisch.

---

## Was jetzt im Repo ist

| Datei | Zweck |
|-------|-------|
| `build.sh` | Docker-Wrapper für alle ESPHome-Aufrufe. Version über `ESPHOME_VERSION` pinbar (Default 2026.8.0), Artefakte gehören dem aufrufenden Benutzer. |
| `eaton-ellipse-eco.yaml` | Produktivkonfiguration für den Waveshare ESP32-S3-ETH. |
| `nut-ups-hid.yaml` | Ursprüngliche Beispielkonfiguration, dient als Regressionsziel. |
| `secrets.yaml.example` | Vorlage mit allen 11 benötigten Schlüsseln. |
| `README.md` | Einstieg inkl. Beschaffung der externen Komponente. |
| `tests/build_sh_test.sh` | 8 Assertions gegen `build.sh`. |
| `tests/validate_configs.sh` | Validiert beide YAMLs. |
| `docs/hardware-esp32s3-eth-usb.md` | Verkabelung, Messreihenfolge, Flash-Vorgang, erwartete Logausgabe. |
| `docs/superpowers/specs/`, `docs/superpowers/plans/` | Spec und Implementierungsplan. |

`esphome-components/` ist ein eigenständiger Klon und per `.gitignore` ausgeschlossen — bewusst
kein Submodul, damit der Upstream-Branch-Workflow unabhängig bleibt.

---

## Hardware

| Funktion | GPIO | Quelle |
|----------|------|--------|
| W5500 SCLK / MOSI / MISO / CS / RST / INT | 13 / 11 / 12 / 14 / 9 / 10 | Waveshare-Wiki, am Gerät bestätigt |
| WS2812 Status-LED | 21 | Waveshare-Wiki, Demo „RGB_LED" |
| USB D− / D+ | 19 / 20 | ESP32-S3 native USB, fest am USB-C-Port |
| TF-Karte (ungenutzt) | 4 / 6 / 5 / 7 | Waveshare-Wiki |

**USB-Serial-JTAG und USB-OTG teilen sich GPIO19/20.** Deshalb läuft der Logger auf UART0, und
nach dem Flashen gibt es keine USB-Konsole mehr — Logs kommen über die API via Ethernet. Flashen
bleibt möglich, weil der ROM-Bootloader USB-Serial-JTAG unabhängig von der Anwendung nutzt.

**PoE und USB zum Rechner nie gleichzeitig:** `USB VCC` und `POE 5V` sind laut Schaltplan direkt
verbunden. Deshalb: erst flashen, dann abstecken, dann PoE, dann mit dem USB-C-Meter messen.

---

## Gerätestatus

Läuft unter `192.168.4.187`, per OTA aktualisierbar. Am Gerät verifiziert:

```
[C][ethernet]:             W5500 · 192.168.4.187 · 100 Mbit Full Duplex
                           CLK 13 · MISO 12 · MOSI 11 · CS 14 · IRQ 10 · Reset 9 · spi2
[C][esp32_rmt_led_strip]:  Pin 21 · Channel colors GRB · 1 LED
[C][ups_status_led]:       Enabled · 80 % · Nachtmodus 22:00–07:00 @ 30 %
[C][nut_server]:           Port 3493 · UPS Name eaton · Authentication Enabled
[C][ups_hid]:              Status Disconnected · 12 Sensoren, 4 Binary, 8 Text
```

LED leuchtet blau = Muster `OFFLINE`, korrekt für „keine USV angeschlossen".

Firmware: `.esphome/build/eaton-ellipse-eco/build/firmware.factory.bin` (Erstflash, Offset `0x0`)
bzw. `firmware.ota.bin`. Build: RAM 21,0 %, Flash 10,9 % von 16 MB.

---

## Commits

### Projekt-Repo (`claude/eaton-nut-ups-bridge`, 17 Commits)

```
700ff84  chore: ausgangszustand
3a36140  feat: docker-basierter esphome build-wrapper mit tests
dcf8902  fix: klartext-zugangsdaten entfernen
bf688bc  fix: plandokument mit tatsächlicher secret-nutzung in deckung bringen
d1e140f  feat: ethernet-only konfiguration fuer waveshare esp32-s3-eth
2ab101f  fix(security): require auth on web_server
d15b3cb  fix(security): pin web_server auth to digest instead of default basic
7d34661  docs: verkabelung und inbetriebnahme
5c2cbe8  fix: Sensor "Output Frequency" korrekt als "Input Frequency" benennen
b8c8d43  docs: README und secrets.yaml.example für frischen Klon
d4bf6d5  fix: Inbetriebnahme-Doku korrigieren
640f434  fix: irreführende Testbeschreibung korrigieren
c50759b  fix(docs): README auf tatsächlichen Stand korrigieren
9d161c3  fix(docs): gültige Platzhalter-API-Keys
609c3a9  docs: bring-up-reihenfolge korrigieren
e08e7a5  feat: onboard-ws2812 als ups-status-led aktivieren
4cd2050  fix: log-level auf DEBUG, damit dump_config ueberhaupt erscheint
```

### Komponenten-Repo (`fix/platform-guards-and-socket-namespace`, 4 Commits, **nicht gepusht**)

```
c98f397  fix(ups-hid): guard platform files with USE_* macros
2f5e771  fix(nut-server): qualify BSD socket calls with ::
8b4b7af  fix(ups-hid): apply entity defaults via config instead of runtime setters
137740c  fix(nut-server): never log the PASSWORD command's argument
```

---

## Sicherheitsrelevante Korrekturen

Drei davon hat ein Hintergrund-Scan gefunden, nachdem der jeweilige Task-Review bereits sauber war.

1. **Klartext-Zugangsdaten** in `nut-ups-hid.yaml` (`password: "ups123"`) — der Implementierungsplan
   schrieb das Literal wörtlich vor. Gegen den Plantext entschieden, weil die Spec Zugangsdaten in
   `secrets.yaml` verlangt.
2. **Webserver ohne Authentifizierung** — der Plan sah den nackten `web_server`-Block vor. Das
   Gerät exponiert aber Steuerelemente (Batterietest-Button, Abschaltverzögerung), nicht nur
   Messwerte. Jetzt `auth:` mit **`type: digest`**; der Default `basic` überträgt das Passwort bei
   jedem Request im Klartext.
3. **Passwort im Log** — `process_command()` loggte jedes NUT-Kommando samt Argumenten auf DEBUG,
   für `PASSWORD` also die Zugangsdaten des Clients. Das war eine Regression aus der Anhebung des
   Log-Levels und wurde in `137740c` behoben.

**Restrisiko:** `nut_server.cpp:240` loggt den Rohpuffer auf `VERBOSE` (6). Bei `DEBUG` (5)
inaktiv — aber zur Fehlersuche nicht auf `VERBOSE` hochdrehen, solange das nicht behoben ist.

**Zu rotieren:** Der API-Key `RK7+NEgh…` aus der ursprünglichen `nut-ups-hid.yaml` steht in der
lokalen Git-Historie (Commit `700ff84`). Das neue Gerät hat einen frischen Key bekommen; falls das
Altgerät weiterläuft, dessen Key erneuern.

---

## Fehler im eigenen Plan, die der Review gefunden hat

- **`type: frequency` war als „Output Frequency" benannt** und trägt die *Eingangs*frequenz —
  `data_power.h:16` deklariert das Feld als `// Input frequency (Hz)`, `nut_server.cpp:796` mappt
  es auf `input.frequency`. Eine Ausgangsfrequenz kennt die Komponente gar nicht. Nach dem ersten
  Flash hätte der falsche Name in der Home-Assistant-Historie festgestanden.
- **Ein frischer Klon konnte nichts bauen** — kein README, kein `secrets.yaml.example`. Behoben und
  mit einer echten Klon-Probe verifiziert, die dabei prompt ungültige Base64-Platzhalter aufdeckte.
- **`level: INFO` unterdrückte die gesamte Startausgabe.** `dump_config()` loggt auf Stufe `CONFIG`
  (= 4, `core/log.h:39`), `INFO` ist 3. Die Zeilen, auf die die Bring-up-Doku verweist, konnten nie
  erscheinen. `CONFIG` ist kein wählbarer `logger.level`-Wert — `DEBUG` ist die nächste Stufe, die
  ihn einschließt.

---

## Offen

### Task 6 — Inbetriebnahme mit USV
USV per OTG-Adapter anstecken. Erwartet im Log:
`[I][ups_hid.factory]: Successfully created fallback protocol 'Generic HID Protocol' for vendor 0x0463`,
LED wechselt von blau auf grün.

**Die eigentliche offene Frage:** Ob das Generic-HID-Protokoll die Ellipse ECO überhaupt bedient.
Das Upstream-README führt Eaton/MGE als „⚠️ Limited" und nennt nur Vendor `0x06DA` — diese USV
meldet `0x0463`. Für `0x0463` ist kein Vendor-Protokoll registriert, es greift der
Generic-HID-Fallback. Ob und welche Felder er füllt, zeigt erst das Gerät.

### Task 7 — NUT-Variablenabgleich
`upsc`-Ausgabe des ESP32 gegen die Referenzliste des bestehenden NUT-Servers stellen. Der
`nut_server` bedient derzeit rund 20 Variablen. Ohne Protokollerweiterung nicht abbildbar:
`ups.timer.*`, `ups.realpower` (nur `nominal` vorhanden), `output.frequency.nominal` und sämtliche
`outlet.*` — die PowerShare-Ausgänge haben im Datenmodell von `ups_hid` keine Entsprechung.

### Task 8 — Upstream-PR
Vor jeder Veröffentlichung zu klären: Die vier Komponenten-Commits stammen von
`claude-bot <claude-bot@gitea.local>`, einer Adresse, die GitHub keinem Konto zuordnen kann.

**Vierter Upstream-Befund, noch nicht behoben:** `ups_status_led.h:5` inkludiert
`time/real_time_clock.h` ungeschützt, obwohl `time` nicht auto-geladen wird. Ohne `time:`-Komponente
bricht der Build — reproduziert. Dieselbe Fehlerklasse wie Befund 2. `USE_TIME` existiert
(`core/defines.h:188`), der Fix wäre analog: Include, Setter und Member guarden,
`is_night_time()` auf `false` zurückfallen lassen.

---

## Detailprotokoll

Alle Zwischenschritte, Reviews und Entscheidungen inklusive Begründung stehen im SDD-Ledger unter
`.superpowers/sdd/2026-08-21-eaton-nut-ups-esp32s3-eth/progress.md` (gitignored).
