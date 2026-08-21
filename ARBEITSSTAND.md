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
| `tests/static_init_no_logging_test.sh` | Verhindert `ESP_LOG*` auf dem Pfad der statischen Initialisierung. |
| `tests/validate_configs.sh` | Validiert beide YAMLs. |
| `docs/nut-variablen-abgleich.md` | Task 7: `upsc`-Ausgabe des ESP32 gegen den bestehenden NUT-Server. |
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
[C][ups_hid]:              Status Connected · 0x0463:0xFFFF · 12 Sensoren, 4 Binary, 8 Text
[I][ups_hid.eaton_hid]:    Eaton HID protocol detected via report 0x06 (6 bytes)
```

Die Ellipse ECO 1200 haengt am OTG-Adapter und wird ausgelesen: `EATON` · `Ellipse ECO 1200` ·
Seriennummer `000000000` · Firmware `02` · Input 230,0 V · 50,0 Hz · Output 230,0 V ·
Batterie 100 % (`PbAcid`) · Laufzeit 50 min · Last 6–7 % · `Online`. Der NUT-Server liefert
25 Variablen, siehe `docs/nut-variablen-abgleich.md`. Abschaltschwelle 20 %, ueber das
Number-Entity `Battery Charge Low Threshold` einstellbar.

Firmware: `.esphome/build/eaton-ellipse-eco/build/firmware.factory.bin` (Erstflash, Offset `0x0`)
bzw. `firmware.ota.bin`. Build: RAM 21,2 %, Flash 12,1 % von 8 MB App-Partition.

---

## Commits

### Projekt-Repo (`claude/eaton-nut-ups-bridge`, 44 Commits, Stand f149873)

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
1f40172  docs: arbeitsstand dokumentieren
6b099d9  docs: upstream-pr-abgleich und eaton-protokoll dokumentieren
35366a9  test: logging in statischer initialisierung verhindern
```

Dazu kommen Commits, die dieses Dokument fortschreiben, und die Commits der HID-Deckungsabgleich-
Sitzung (Tasks 2 und 3, siehe Abschnitt „HID-Deckungsabgleich" weiter unten). Insgesamt ergibt `git rev-list --count HEAD` auf Stand f149873 genau 44 Commits — die Differenz zu den 37 in der Tabelle oben sind diese Begleit- und Dokumentationskommits.

### Komponenten-Repo (`fix/platform-guards-and-socket-namespace`, 9 Commits auf diesem Zweig, **nicht gepusht**)

```
c98f397  fix(ups-hid): guard platform files with USE_* macros
2f5e771  fix(nut-server): qualify BSD socket calls with ::
8b4b7af  fix(ups-hid): apply entity defaults via config instead of runtime setters
137740c  fix(nut-server): never log the PASSWORD command's argument
6493b38  fix(ups_hid): register protocols so they survive linking  (Upstream-PR #31, cherry-pick)
74ebc11  feat(ups-hid): Eaton/MGE-Protokoll fuer Vendor 0x0463 uebernehmen
a14721f  fix(ups-hid): never log while registering the Eaton protocol
8dabc47  fix(ups-hid): read the Ellipse ECO's short reports, stop writing in read_data
a85827b  feat(ups-hid): make the low battery threshold a settable number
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

## Nachtrag 2026-08-21: Abgleich mit den Upstream-PRs

### Was doppelt war

| Unser Commit | Upstream | Ergebnis |
|---|---|---|
| `2f5e771` socket-Namensraum | PR #25 (1 Aufrufstelle), Issue #23 | unsere Fassung ist Superset, nichts zu holen |
| `c98f397` `USE_*`-Guards | PR #30 (`AUTO_LOAD` statt Guards) | anderer Weg, gleiches Ziel; beides vertraeglich |
| `8b4b7af` Entity-Defaults | PR #29, Issue #15 | doppelt — **aber PR #29 laesst `accuracy_decimals=1` im `sensor_schema()` stehen, sein Default-Zweig ist damit toter Code.** Unsere Fassung behebt das mit |
| `137740c` PASSWORD-Logging | — | nur bei uns |

### Vierte Fehlerklasse, von uns uebersehen: PR #31

`REGISTER_UPS_PROTOCOL_FOR_VENDOR` registriert aus einem statischen Objekt im anonymen
Namensraum. ESPHome linkt ohne `WHOLE_ARCHIVE`, der Linker zieht eine Objektdatei nur bei
einem ungeloesten Symbol aus dem Archiv — also nie. **Am eigenen Image nachgewiesen:** in
`firmware.elf` vom 11:44 fehlten die Strings aller drei Protokolle (`Detecting Generic HID
Protocol`, `Detecting APC HID Protocol`, `ups_hid.cyberpower_hid`) vollstaendig, waehrend die
Factory selbst drin war. Die Registries waren zur Laufzeit leer; Task 6 haette
`Trying 0 fallback protocols` geliefert und nicht die erwartete Erfolgsmeldung.

PR #31 registriert die mitgelieferten Protokolle zusaetzlich explizit aus
`register_builtin_protocols()` und entfernt jedes Logging vom Registrierungspfad — dort laeuft
statische Initialisierung, `esp_log_printf_()` prueft `global_logger` nur unter `ESPHOME_DEBUG`
auf null. PR #18 ist die Teilmenge davon und wird mit abgedeckt.

### Eaton-Protokoll aus Issue #6

Issue #6 ist unser Geraet (`Ellipse ECO`, Vendor `0x0463`). Zwei Erkenntnisse daraus:

1. Das **Generic-HID-Protokoll crasht** auf Eaton-Geraeten — Task-Watchdog, weil einzelne
   Report-IDs nie antworten (Log bricht nach `HID GET_REPORT: type=0x01, id=0x30` ab).
2. Es gibt ein fertiges Vendor-Protokoll, das nie als PR eingereicht wurde:
   `mundschenk-at/ups-esphome-components@eaton2` (getestet an einer Eaton 3S 850),
   weitergefuehrt in `MikN313/ups-esphome-components@eaton3ellipseOK` (Stand 2026-08-06,
   Ellipse ECO inkl. Load Percentage).

Uebernommen wurde daraus nur das Substanzielle: `protocol_eaton.cpp/.h`, die Registrierung, die
Konstanten/Enums, `output_voltage_nominal` und die Report-Sperre in `hid_get_report()` — letztere
anders als in der Vorlage auf Vendor `0x0463` begrenzt, damit andere Hersteller diese Reports
weiter abfragen. Die Allman-Reformatierung der Vorlage (ca. 1700 Zeilen Rauschen in
`transport_esp32.cpp`, `nut_server.cpp` u.a.) wurde nicht uebernommen; ein Diff mit `-w` zeigt,
dass dort ausser der Report-Sperre nichts Funktionales steckt.

**Verifiziert:** Nach dem Rebuild enthaelt `firmware.elf` alle vier Protokolle. Das Image liegt
per OTA auf dem Geraet, `192.168.4.187` ist stabil (`Boot seems successful; resetting boot loop
counter`, kein Rollback), Ethernet und NUT-Server laufen, `ups_hid` wartet auf die USV.

---

## Nachtrag 2026-08-21: Task 6 abgeschlossen — fuenfte Fehlerklasse

Die USV lief, das Protokoll wurde nicht erkannt:

```
[D][ups_hid.factory:099]  Trying 0 fallback protocols for vendor 0x0463
[W][ups_hid.factory:114]  No suitable protocol found for vendor 0x0463
```

Das sah nach dem Linker-Befund aus PR #31 aus, der laut Abschnitt oben bereits behoben und
per OTA ausgeliefert war. Er war es auch — nur lief die Korrektur gar nicht auf dem Geraet.

### Der eigentliche Defekt

`protocol_eaton.cpp` registrierte sich ueber einen handgeschriebenen Registrar, dessen
Konstruktor **loggt**:

```cpp
static EatonProtocolRegistration eaton_protocol_registration;   // laeuft vor main()
  -> ESP_LOGI("ups_hid.factory", "Registering Eaton protocol");
```

`esp_log_printf_()` (`esphome/core/log.cpp:34`) dereferenziert `logger::global_logger`
ungeprueft; die Null-Pruefung steht in `#ifdef ESPHOME_DEBUG`, und `ESPHOME_DEBUG` ist in
`core/defines.h` von Release-Builds nicht definiert — nachgesehen, nicht vermutet. Statische
Initialisierung laeuft vor `App.setup()`, der Logger existiert dort noch nicht. Das Geraet
stirbt beim Boot, bevor Logger und Ethernet stehen.

Es ist exakt die Falle, die `6493b38` an allen anderen Stellen entschaerft und im Quelltext
kommentiert hatte. `74ebc11` hat sie mit dem uebernommenen Fremd-Protokoll wieder hereingeholt —
die drei Makro-Registrare (`REGISTER_UPS_PROTOCOL_FOR_VENDOR`) loggen nicht, der Eaton-Registrar
war der einzige Ausreisser.

Behoben in `a14721f` durch Verwendung desselben Makros. Nebeneffekt: Name und Beschreibung decken
sich jetzt mit `register_builtin_protocols()`, sodass die Dedup in `register_protocol_for_vendor()`
greift — der Name `"eaton"` haette sonst zwei Eintraege fuer `0x0463` erzeugt.

### Warum das unsichtbar war — und der Pruefschritt daraus

`CONFIG_BOOTLOADER_APP_ROLLBACK_ENABLE=y` (aus `sdkconfig.eaton-ellipse-eco`). Ein Image, das
vor `esp_ota_mark_app_valid_cancel_rollback()` stirbt, wird vom Bootloader auf den vorigen Slot
zurueckgenommen — **und `esphome upload` meldet trotzdem `OTA successful`.** Der Absturz selbst
ist per Netz-Log nicht zu sehen, weil er vor dem Logger passiert.

Das Geraet lief deshalb weiter auf dem 11:44-Build, also dem Stand *vor* `6493b38`, dessen
Registries wegen des Linker-Fehlers leer sind. Daher `Trying 0 fallback protocols`.

**Nach jedem OTA gegenpruefen:**

```
[I][app:151]: ESPHome version 2026.8.0 compiled on <zeit>   # aus dem Boot-Banner
INFO Build Info: ... build_time_str=<zeit>                   # aus dem compile-Lauf
```

Stimmen die beiden nicht ueberein, hat ein stiller Rollback stattgefunden. Ein zweiter,
unabhaengiger Indikator sind die Zeilennummern im Log: `[ups_hid:043]` gegen `[ups_hid:044]`
unterscheidet die beiden Staende zuverlaessig, weil `6493b38` eine Zeile eingefuegt hat.

Diese Gegenpruefung fehlte, weshalb der Abschnitt „Vierte Fehlerklasse" oben den Rollback fuer
einen Erfolg hielt („Das Image liegt per OTA auf dem Geraet"). Der `firmware.elf`-Beleg dort war
korrekt — das Image enthielt alle vier Protokolle. Es lief nur nie.

### Regressionsschutz

`tests/static_init_no_logging_test.sh` (`35366a9`) findet `ESP_LOG*` in Konstruktoren von Typen
mit statischer Speicherdauer. Vor dem Fix rot auf genau `protocol_eaton.cpp:1472`, danach gruen.
Reine Hilfsklassen in anonymen Namensraeumen sind ausgenommen — ihre Methoden laufen erst zur
Laufzeit; die erste, groebere Fassung meldete sonst APCs `ApcReportParser` mit.

### Ergebnis am Geraet

```
[I][ups_hid.factory:148]  Protocol registry: 3 vendor-specific, 1 fallback
[D][ups_hid.factory:157]  Found 1 vendor-specific protocols for 0x0463
[I][ups_hid.eaton_hid:062] Eaton HID protocol detected via report 0x06 (6 bytes)
[I][ups_hid.factory:166]  Successfully created protocol 'Eaton HID Protocol' for vendor 0x0463
```

`upsc`-Gegenprobe am NUT-Server (11 Variablen):

```
ups.status "OL"            battery.charge "100"      battery.runtime "3000"
input.voltage "230.0"      input.frequency "50.0"    ups.load "7"
input.transfer.low "184.0" input.transfer.high "264.0"
output.voltage.nominal "230.0"
ups.mfr "Unknown"          ups.model "Unknown UPS"
```

---

## Offen

### Task 6 — erledigt
Siehe Nachtrag oben. Die Erwartung „Modell- und Herstellerangabe fehlen" aus Issue #6 hat sich
an der Ellipse ECO 1200 bestaetigt.

### Beobachtungen aus Task 6

Die ersten beiden sind in Task 7 abgearbeitet (siehe oben). Zur zweiten war die Vermutung
„zu klaeren, ob das Absicht der Vorlage war" falsch herum gestellt: der Aufruf stand in der
Vorlage ausdruecklich als `// FIXME` markiert.

**Offen:** Erster Lesezyklus blockiert lang — `ups_hid took a long time for an operation
(1207 ms), max is 50 ms`, danach rund 140 ms. Unkritisch, aber im Blick behalten.

**Erledigt:** Die Abschaltschwelle steht wieder auf 20 %. Statt eines einmaligen
Schreibvorgangs hat `ups_hid` ein regulaeres Bedienelement bekommen (`type: battery_charge_low`
in der `number`-Plattform), ueber das der Wert gesetzt wurde. Details in
`docs/nut-variablen-abgleich.md`.

### Task 7 — erledigt
Vollstaendig in `docs/nut-variablen-abgleich.md`. Kurzfassung: Referenz 41 Variablen, ESP32
jetzt 25 (vorher 11), davon 23 aus der Referenz. Die Vermutung aus der Planung hat sich
bestaetigt — `outlet.*`, `ups.realpower`, `output.frequency.nominal` und `ups.power.nominal`
haben im Datenmodell von `ups_hid` keine Entsprechung. `ups.timer.*` waere abbildbar, wird aber
bewusst nicht exportiert: das Eaton-Protokoll leitet die Werte als `-delay_*` ab und liefert
−20/−30, wo NUT −1 fuer „kein Countdown aktiv" vorsieht.

Der Abgleich hat vier Defekte im uebernommenen Eaton-Protokoll aufgedeckt (`8dabc47`), darunter
die beiden Warnungen aus dem Log. Beide waren echte Datenverluste, keine Kosmetik:

- **Report `0x10` „too short: 7 bytes"** — die Ellipse ECO laesst `iReferenceNumber` weg,
  wodurch Seriennummer und Version um eine Position rutschen. Der Parser verlangte 8 Bytes und
  verwarf sonst den ganzen Report; daher `ups.mfr "Unknown"`. Die Feldreihenfolge wurde nicht
  geraten, sondern per Deskriptor-Dump am Geraet ermittelt.
- **Report `0x0e` „too short: 2 bytes"** — Ausgangsspannung 8- statt 16-bittig (`[0E:E6]`,
  `0xE6` = 230 V).
- **`RunTimeToEmpty`** wurde als drei Bytes in einem `uint16_t` gelesen statt als die
  deklarierten 32 Bit; oberhalb von 18 h haette das abgeschnitten.
- **`battery.runtime.low`** war erfunden: die Ableitung las Byte 4–5, also die oberen Bytes der
  Laufzeit selbst, und ergab fuer jede realistische Laufzeit 0. Entfernt.

Dazu in `ups_hid`: `device.usb_vendor_id` / `usb_product_id` wurden nie befuellt, obwohl der
Transport die Werte kennt — deshalb fehlten `ups.vendorid` und `ups.productid`.

### Task 8 — Upstream-PR
Vor jeder Veröffentlichung zu klären: Die vier Komponenten-Commits stammen von
`claude-bot <claude-bot@gitea.local>`, einer Adresse, die GitHub keinem Konto zuordnen kann.

Fuer die drei doppelten Fixes lohnt kein Konkurrenz-PR — sinnvoller ist ein Kommentar an PR #29
mit dem `accuracy_decimals`-Befund. Eigenstaendig bleiben das PASSWORD-Logging, die vier Protokoll-Korrekturen aus `8dabc47`,
die nicht befuellten USB-IDs und der folgende Punkt. Das Eaton-Protokoll gehoert eigentlich als PR von seinen Autoren eingereicht.

**Vierter Upstream-Befund, noch nicht behoben:** `ups_status_led.h:5` inkludiert
`time/real_time_clock.h` ungeschützt, obwohl `time` nicht auto-geladen wird. Ohne `time:`-Komponente
bricht der Build — reproduziert. Dieselbe Fehlerklasse wie Befund 2. `USE_TIME` existiert
(`core/defines.h:188`), der Fix wäre analog: Include, Setter und Member guarden,
`is_night_time()` auf `false` zurückfallen lassen.

**Fünfter Upstream-Befund, noch nicht behoben:** `Esp32UsbTransport::get_string_descriptor()`
(`transport_esp32.cpp:300`) hat denselben Eigentumsfehler wie die urspruengliche (inzwischen
korrigierte) Fassung von `get_report_descriptor()`: Callback-Kontext und Semaphore liegen auf
dem Stack des Aufrufers, und bei Zeitueberschreitung gibt die Funktion den noch laufenden USB-
Transfer frei, obwohl der Callback laut `usb_host.h` erst spaeter aus dem `usb_client_task`
feuert. Beim ersten Versuch, den HID-Report-Deskriptor per `GET_DESCRIPTOR(0x22)` zu erheben
(Task 1 des HID-Deckungsabgleichs, Zweig `spike/hid-report-descriptor`, Commit `936fba7`), loeste
genau dieses Muster einen `assert(urb->hcd_ptr == pipe && ...)` in `hcd_urb_dequeue()`
(`hcd_dwc.c:2661`) aus: Geraeteabsturz, stiller Bootloader-Rollback auf das vorherige Abbild.
Belegt ueber `esp32.crash`-Ausgabe nach dem naechsten Boot (`Fault - Unknown`, PC `0x4037841E`).
`get_string_descriptor()` loest es nur deshalb nie aus, weil String-Deskriptoren klein sind und
im Normalfall sofort beantwortet werden — das Zeitfenster fuer eine Zeitueberschreitung ist
praktisch nie offen. Der Fix ist derselbe wie fuer `get_report_descriptor()`: Kontext auf den
Heap, Eigentum unter `portMUX` entscheiden, Transfer bei Zeitueberschreitung nicht freigeben.
Nicht hier mitgefixt — eigene Aenderung an Bestandscode, gehoert in einen eigenen Commit mit
eigenem Test.

**Sechster Upstream-Befund, Ursache ungeklaert:** `nut_server` trennt anmeldende Clients
gelegentlich unerklaert. Gemessen ueber zwei getrennte Messreihen zu je sechs Laeufen: 4 von 6
Anmeldeversuchen endeten mit zurueckgesetzter Verbindung, waehrend das Geraet gesund war und
25 korrekte Variablen lieferte (`ups.status "OL"`, `ups.load` aenderte sich zwischen den
Laeufen — also Live-Daten, keine eingefrorene Kopie). Zwei naheliegende Erklaerungen sind am
Quelltext widerlegt, nicht nur vermutet:

1. **Keine Slot-Erschoepfung.** Ist die Client-Tabelle voll, sendet `nut_server.cpp:216-220`
   die lesbare Meldung `ERR MAX-CLIENTS ...` und schliesst erst danach — ein voller Server
   saehe wie eine Fehlermeldung aus, nicht wie ein Verbindungsabbruch. Die fehlgeschlagenen
   Laeufe bekamen auf `USERNAME` ein `OK` zurueck, hielten also einen Slot.
2. **Kein abgelehntes Passwort.** `nut_server.cpp:632-661` zaehlt bei falschem Passwort nur
   `login_attempts` hoch und antwortet `ERR ACCESS-DENIED`; getrennt wird erst beim dritten
   Fehlversuch, und der Zaehler steht bei Verbindungsaufbau auf 0 (Zeile 206).

Die tatsaechliche Ursache ist **nicht ermittelt**. Ebenfalls nicht ermittelt — weder belegt noch
ausgeschlossen — ist, ob wiederholte Verbindungen von diesem Arbeitsplatz zu einem USB-Ausfall
der USV beigetragen haben, den der Mensch durch Neustecken beheben musste. Die beiden
widerlegten Erklaerungen stehen hier absichtlich mit, damit niemand sie erneut durchprobiert.
`tools/nut-vars.py` begegnet dem Symptom nur mit einem Neuversuch, ohne es zu erklaeren.

**Siebter Upstream-Befund, reiner Dokumentationsfehler:** Die beiden READMEs der Komponente
widersprechen sich bei der Client-Obergrenze. `esphome-components/README.md` nennt „Up to 4
simultaneous monitoring connections", `esphome-components/components/nut_server/README.md`
nennt bis zu 10, konfigurierbar. Der Code entscheidet: `__init__.py:34` erlaubt `1..10` mit
Default `4`, `nut_server.h:33` setzt `DEFAULT_MAX_CLIENTS = 4`. Richtig ist also „bis zu 10,
konfigurierbar, Default 4" — das Top-Level-README untertreibt. Keine Laufzeitwirkung, nur ein
Dokumentationsfehler; nicht hier behoben, die Komponentenquellen liegen in einem eigenen Repo.

---

## Nachtrag 2026-08-21: HID-Deckungsabgleich

Eigene Planungssitzung, eigene Spec und eigener Plan:
`docs/superpowers/specs/2026-08-21-hid-deckungsabgleich-design.md` und
`docs/superpowers/plans/2026-08-21-hid-deckungsabgleich.md`. Ziel: nachweisen, dass jeder
Messwert, den die Ellipse ECO per HID hergibt, entweder im NUT-Server und in den
ESPHome-Entities ankommt oder mit Begründung als offen markiert ist. Neunteiliger Plan,
Tasks 4–9 hängen an Task 1.

### Was fertig ist

- **Task 2 — `tools/parse-hid-rdesc.py`** (Test: `tests/parse_hid_rdesc_test.sh`). HID-Item-Parser:
  liest einen Report-Deskriptor (Hexdatei) und erzeugt eine Usage-Liste mit Report-ID, Bitgröße,
  -offset und Pfad, unter Verwendung der Usage-Tabellen der Power Device Page (`0x84`) und der
  Battery System Page (`0x85`). Läuft einmalig von Hand, nicht im Testpfad. `--format tsv` erzeugt
  das Tabellenskelett für Task 4.
- **Task 3 — `tests/hid_coverage.py`** (Tests: `tests/hid_coverage_selftest.sh`,
  `tests/hid_coverage_test.sh`). Der Deckungsprüfer: liest die Deckungstabelle und prüft sie in
  beide Richtungen gegen `nut_server.cpp` (Whitelist und `get_ups_var()`), die Plattformdateien von
  `ups_hid` (`sensor.py`, `binary_sensor.py`, `text_sensor.py`, `number.py`), `protocol_eaton.cpp`
  und `eaton-ellipse-eco.yaml`. Läuft ohne Gerät, ohne Netz, ohne ESPHome.
- **`tools/nut-vars.py`** — Ersatz für das nicht installierte `upsc`: liest NUT-Zugangsdaten aus
  `secrets.yaml`, meldet sich am NUT-Server an (`USERNAME`/`PASSWORD`) und gibt `LIST VAR` aus,
  schließt die Verbindung immer.

### Warum Task 1 geparkt ist

Task 1 sollte den HID-Report-Deskriptor per `GET_DESCRIPTOR(0x22)` vom Gerät holen und als
Fixture `tests/fixtures/eaton-ellipse-eco.rdesc.hex` einchecken — die Grundwahrheit für den
gesamten Abgleich. Das Gerät **deklariert** auf Interface 0 einen 909-Byte-Report-Deskriptor,
**liefert ihn aber nicht aus**. Drei Anläufe, zwei Geräteabstürze:

1. **Erstfassung → Absturz.** `get_report_descriptor()` hielt Callback-Kontext und Semaphore auf
   dem Stack und gab bei Zeitüberschreitung den noch laufenden USB-Transfer frei, obwohl der
   Callback laut `usb_host.h` erst später aus dem `usb_client_task` feuert. Ursache per lokal
   nachgebauter Spike-ELF belegt, nicht vermutet: `assert(urb->hcd_ptr == pipe && ...)` in
   `hcd_urb_dequeue()`, `hcd_dwc.c:2661`, gemeldet als `Fault - IllegalInstruction`.
2. **Eigentumsfix → kein Absturz, aber Zeitüberschreitung.** Kontext auf den Heap verlegt, Transfer
   bei Zeitüberschreitung nicht mehr freigegeben. Ergebnis: „HID report descriptor announced as
   909 bytes on interface 0", danach `GET_DESCRIPTOR(0x22)` nach 1000 ms Zeitüberschreitung. Kein
   Fixture.
3. **MPS-Aufrundung + Statusprotokollierung → erneut Absturz.** Datenstufe auf ganze
   USB-Pakete (MPS) aufgerundet und der Callback-Status auch nach Zeitüberschreitung protokolliert,
   um zwischen „Puffergröße falsch" und „Gerät lehnt den Pfad ab" zu unterscheiden. Ergebnis: ein
   neuer, unabhängiger Absturz (per PC/Backtrace-Vergleich von einem RTC-Rest aus Lauf 1
   unterschieden), stiller Bootloader-Rollback. Rollback danach zweimal gegengeprüft, Gerät gesund.

### Die Warnung

**Vor einem vierten Versuch ist die Architekturfrage zu klären, nicht blind nachzuflashen.** Der
Abruf hängt in `detect_protocol()`, mitten im Erkennungspfad während `setup()` — ob der
USB-Host-Stack dort überhaupt eine zweite Control-Übertragung verträgt, ist ungeprüft. Ein Abruf
aus der Update-Schleife statt aus `setup()` wäre ein anderer Ansatz, kein weiterer Patch auf
demselben Muster. `superpowers:systematic-debugging` Phase 4.5 verlangt ab dem dritten Fehlschlag
genau das: Architektur infrage stellen und mit dem Menschen sprechen, statt einen vierten Fix zu
versuchen. Das Gerät überwacht produktiv eine laufende USV — jeder weitere Blindversuch riskiert
einen weiteren Absturz während des Betriebs.

### Der Wegwerf-Zweig

`spike/hid-report-descriptor` in `esphome-components`, drei Commits (`936fba7`, `b7bd6d3`,
`f0851fb`), **bewusst nicht in den Arbeitszweig gemerged** — er bleibt als Zweig bestehen, falls
die Funktion später für einen Upstream-PR wiederbelebt wird.

### Was offen ist

Tasks 4–9 brauchen `tests/fixtures/eaton-ellipse-eco.rdesc.hex` aus Task 1 und sind deshalb
**nicht dispatched**. Die Rückfalloption steht bereits in der Spec-Risikotabelle, ist aber eine
neue Entscheidung: die USV kurz an einen Linux-Host stecken und den Deskriptor dort per
`/sys/kernel/debug/hid/*/rdesc` lesen, einen anderen Erhebungsansatz verfolgen (z. B. Abruf aus der
Update-Schleife), oder den Maßstab von „Grundwahrheit Deskriptor" auf „Parität mit der
Referenzimplementierung" zurückstufen. **Diese Entscheidung liegt beim Menschen.**

---

## Detailprotokoll

Alle Zwischenschritte, Reviews und Entscheidungen inklusive Begründung stehen im SDD-Ledger unter
`.superpowers/sdd/2026-08-21-eaton-nut-ups-esp32s3-eth/progress.md` (gitignored).

Die Sitzung zum HID-Deckungsabgleich (Tasks 1–3, Rulings, Abschlussreview) hat ihr eigenes
Ledger: `.superpowers/sdd/2026-08-21-hid-deckungsabgleich/progress.md` (ebenfalls gitignored).


### Offene Punkte

Was am Deckungsabgleich noch aussteht, steht gesammelt in
[`docs/offene-punkte.md`](docs/offene-punkte.md) — die fuenf Pruefer-Befunde, die offenen
Tasks, und was bewusst zurueckgestellt wurde.

### Erhebung am Linux-Rechner

`tools/collect-hid-rdesc.sh` holt den Deskriptor direkt vom Kernel, ohne Firmware-Aenderung
und ohne Flash-Runde:

```bash
sudo ./tools/collect-hid-rdesc.sh                    # Eaton Ellipse ECO (Default 0463:ffff)
python3 tools/parse-hid-rdesc.py tests/fixtures/eaton-ellipse-eco.rdesc.hex
```

Das Skript probiert drei Quellen in dieser Reihenfolge: `/sys/kernel/debug/hid/*/rdesc`
(funktioniert auch, wenn `usbhid-ups` das Geraet beansprucht), `usbhid-dump` aus `usbutils`,
und `lsusb -v`. Es prueft die Plausibilitaet (erstes Item `0x05`, letztes Byte `0xC0`) und
schreibt unmittelbar das Fixture-Format, das `tools/parse-hid-rdesc.py` liest.

Getestet ist bisher nur der debugfs-Zweig, gegen einen nachgebauten `rdesc`. Die beiden
anderen Zweige sind ungeprueft -- auf diesem Rechner sind weder `lsusb` noch `usbhid-dump`
installiert.
