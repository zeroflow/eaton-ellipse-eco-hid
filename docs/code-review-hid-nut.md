# Code-Review: HID- und NUT-Pfad

Stand 2026-08-22. Review des Codes, den `eaton-ellipse-eco.yaml` auf dem Gerät tatsächlich
ausführt. Gefiltert auf Dealbreaker: Abstürze, Speicherfehler, blockierter Hauptloop und
Fehlmeldungen, die einen angeschlossenen Rechner falsch herunterfahren oder einen nötigen
Shutdown verhindern. Stil-, Namens- und Testfragen sind ausgeklammert.

Stand der Bearbeitung: **Befunde 1 und 2 sind behoben** (siehe Abschnitt „Behoben" am jeweiligen
Befund). Befunde 3 bis 6 sind offen.

## Reviewter Umfang

Aktiv sind `ups_hid.cpp`, `transport_esp32.cpp`, `protocol_factory.cpp`, `protocol_eaton.cpp`
und `nut_server.cpp`. Nicht reviewt, weil auf diesem Gerät nicht geladen: `protocol_apc.cpp`,
`protocol_cyberpower.cpp`, `transport_simulation.cpp`.

Für VID `0x0463` gewinnt **`EatonProtocol`**, nicht der Generic-Fallback:
`protocol_factory.cpp:73-75` registriert es für `VENDOR_ID_EATON` (`constants_ups.h:256` =
`0x0463`), und `create_for_vendor()` probiert Vendor-Protokolle vor jedem Fallback
(`protocol_factory.cpp:152-172`). Am Gerät bestätigt durch `ARBEITSSTAND.md:346-348`.

## Befunde

### 1. Kritisch — die LB-Meldung wird genau dann unterdrückt, wenn die USV sie setzt · BEHOBEN

`protocol_eaton.cpp:468`

`parse_battery_capacity_report()` liest die echte Abschaltschwelle des Geräts aus Report `0x08`
nach `battery.charge_low` (`protocol_eaton.cpp:944`, ab Werk 20 %). Im selben Lesezyklus
überschreibt `parse_present_status_report()` sie mit der fest verdrahteten Konstante
`battery::LOW_THRESHOLD_PERCENT` = 10.0f — und zwar genau dann, wenn `BelowRemainingCapacityLimit`
oder `ShutdownImminent` gesetzt ist. Die Reihenfolge in `read_data()` ist eindeutig: Report `0x08`
wird vor Report `0x0b` geparst, das Überschreiben gewinnt.

`BatteryData::is_low()` ist `level <= charge_low` (`data_battery.h:31-33`), und
`nut_server.cpp:1036-1039` leitet `LB` allein daraus ab.

Ablauf: Ladung fällt auf 20 %, die USV setzt `BelowRemainingCapacityLimit` → `charge_low` wird
von 20 auf 10 umgeschrieben → `20 <= 10` ist falsch → NUT meldet `OB` **ohne** `LB`. upsmon
fährt das angeschlossene System nicht herunter. Die vom Anwender eingestellte Reserve halbiert
sich still auf 10 %.

Die neue Entity „Battery Charge Low Threshold" verschärft das: eine Schwelle von 50 % führt
dazu, dass bis 10 % gar kein `LB` mehr kommt.

Zusätzlich erreicht `shutdown_imminent` (`protocol_eaton.cpp:441`) — das härteste Signal des
Geräts — `LB` überhaupt nie; es hängt nur ein Suffix an den `battery.status`-Text.

**Behoben.** `BatteryData` bekommt ein eigenes Feld `low_battery_flag` (`data_battery.h`), das
`parse_present_status_report()` aus `BelowRemainingCapacityLimit || ShutdownImminent` setzt.
`charge_low` bleibt unangetastet auf dem vom Gerät gemeldeten Wert aus Report `0x08` und wird
weiterhin als `battery.charge.low` exportiert. `is_low()` liefert jetzt true, sobald entweder das
Flag gesetzt ist oder `level <= charge_low` gilt. Damit meldet NUT `LB`, wenn die USV warnt, und
zusätzlich bei Erreichen der eingestellten Schwelle; `ShutdownImminent` führt nun ebenfalls zu
`LB`. Andere Protokolle setzen das Flag nicht, ihr Verhalten ändert sich also nicht.

### 2. Kritisch — Use-after-free eines laufenden USB-Transfers beim Timeout · BEHOBEN

`transport_esp32.cpp:182-205`, identisch `:280-296` und `:370-426`

`ctx` ist eine Stack-Variable von `hid_get_report()`, `transfer->context = &ctx`, und der
Completion-Callback schreibt `c->result` und gibt `c->sem`. Auf dem Zweig
`xSemaphoreTake(...) != pdTRUE` (Zeile 182) ist der Transfer weiterhin beim USB-Host-Stack
eingereicht — es folgt kein Abbruch, kein Halt, kein Flush. Der Ablauf fällt direkt durch auf
`vSemaphoreDelete(done_sem)` (204) und `usb_host_transfer_free(transfer)` (205).

Antwortet das Gerät verspätet, oder bricht der Stack den Transfer beim Abziehen ab, läuft der
Callback auf dem `usb_client_task`, dereferenziert einen toten Stackframe und gibt ein
gelöschtes Semaphor. `usb_host_transfer_free()` auf einem noch eingereihten Transfer bricht in
ESP-IDF ab.

Das ist der wahrscheinliche Mechanismus hinter dem in `ARBEITSSTAND.md:253` beschriebenen
Watchdog-Reboot direkt nach `HID GET_REPORT: type=0x01, id=0x30`. Die Report-ID-Sperre deckt nur
einzelne IDs ab, während `EatonProtocol::read_data()` alle 10 s 19 Reports abfragt, die
jeweils denselben Timeout-Pfad erreichen können.

Bestandscode, nicht aus diesem Branch — liegt aber mitten im genutzten Pfad.

**Behoben.** Der Transferkontext liegt nicht mehr auf dem Stack, sondern als
`ControlTransferCtx` auf dem Heap und gehört zwei Parteien: dem wartenden Aufrufer und dem
Completion-Callback, gezählt über ein `std::atomic<int> refs`. Wer zuletzt loslässt, gibt
Semaphor, Transfer und Kontext frei — das Freigeben eines Transfers aus seinem eigenen Callback
ist von der USB-Host-Library ausdrücklich erlaubt. Nach einem Timeout gibt der Aufrufer nur seine
Referenz zurück und rührt `transfer->data_buffer` nicht an; läuft der Callback später an, findet
er einen gültigen Kontext und ein gültiges Semaphor vor und räumt selbst auf. Scheitert bereits
`usb_host_transfer_submit_control()`, löst der Aufrufer zusätzlich die Referenz des Callbacks auf,
der in diesem Fall nie anläuft. Alle drei betroffenen Stellen sind umgestellt.

### 3. Hoch — Lesezugriff über das Pufferende bei jedem Poll

`protocol_eaton.cpp:750` und `:775`

```cpp
ESP_LOG_BUFFER_HEXDUMP(EATON_TAG, report.data.data(), sizeof(report.data), ESP_LOG_DEBUG);
```

`sizeof(report.data)` ist die Größe des `std::vector<uint8_t>`-Objekts (12 Byte auf ESP32), nicht
die Nutzlast. `read_hid_report()` setzt die Länge aus dem tatsächlichen Transfer
(`transport_esp32.cpp:186-187`); für die Reports `0x09`/`0x0a` hält der Vektor genau 5 Byte. Der
Hexdump liest 12 Byte aus einem 5-Byte-Heapblock.

Die Ziel-Konfiguration läuft mit `logger: level: DEBUG` — das feuert zweimal pro 10-s-Poll.
Richtig wäre `report.data.size()`.

### 4. Hoch — der ESPHome-Hauptloop kann minutenlang blockieren

`protocol_eaton.cpp:86` (`read_data`), `ups_hid.cpp:64`, `ups_hid.cpp:239`

`update()` ist ein `PollingComponent`-Callback auf dem Hauptloop-Task, und `read_ups_data()`
hält `data_mutex_` über den gesamten `read_data()`-Aufruf. `read_data()` setzt 19
`read_hid_report()`-Aufrufe ab; jeder probiert erst FEATURE, dann INPUT
(`protocol_eaton.cpp:246ff`), jeder mit `protocol_timeout` — in `eaton-ellipse-eco.yaml` 15 s —
über ein blockierendes `xSemaphoreTake`.

Hängt die USV, blockiert ein einziger Poll den Hauptloop im Extremfall über neun Minuten.
Ethernet, API, OTA, `web_server` und `nut_server::loop()` stehen so lange still, der
Task-Watchdog startet das Gerät neu. `detect()` fügt weitere solche Proben plus `vTaskDelay` auf
demselben Task hinzu.

Das macht Befund 2 nicht nur gelegentlich, sondern gehäuft erreichbar.

### 5. Hoch — ein fehlgeschlagener USB-Zugriff wird als Netzausfall gemeldet

`ups_hid.cpp:245`

`read_ups_data()` ruft `ups_data_.reset()` **vor** dem Lesen auf, `power.input_voltage` ist also
NaN, bis Report `0x01` durchkommt. Für dieses Gerät ist `input.voltage` ohnehin kein Messwert,
sondern wird aus dem `ACPresent`-Bit synthetisiert (`protocol_eaton.cpp:445-452`).

Scheitert der Lesezyklus, bleibt `input_voltage_valid()` falsch. `update_sensors()` wird zwar
übersprungen — `ups_data_` ist aber bereits geleert, und `NutServerComponent::get_ups_status()`
liest über `is_on_battery()` (`ups_hid.cpp:723-727`) live auf denselben Zustand und liefert `OB`.

Ein kurzer USB-Aussetzer meldet dem angeschlossenen System also einen Batteriebetrieb und startet
dessen Shutdown-Timer. Sauber wäre, in eine Kopie zu lesen und erst bei Erfolg zu übernehmen,
oder diese Getter gegen die Gültigkeit des letzten Lesevorgangs zu sperren.

### 6. Mittel — `set_start_delay()` schreibt einen fehlerhaften Report

`protocol_eaton.cpp:1400-1408`

```cpp
uint8_t delay_data[1];
delay_data[0] = std::min(seconds, 255);
```

Jeder andere Schreibzugriff dieser Datei stellt die Report-ID als Nutzbyte 0 voran — etwa
`set_shutdown_delay()` (`protocol_eaton.cpp:1347-1353`) mit `{REPORT_ID, b0, b1, b2, b3}`. Der
zugehörige Parser erwartet mindestens 5 Byte (`protocol_eaton.cpp:770-771`), das Feld
`UPS.PowerSummary.DelayBeforeStartup` ist 32 Bit breit.

Die Entity „Start Delay" schickt also ein einzelnes Byte ohne Report-ID-Präfix in ein 4-Byte-Feld.
Der darüberstehende Kommentar („APC uses report 0x40") stammt sichtbar aus dem APC-Protokoll.
`std::min(seconds, 255)` lässt zudem −1 als 0xFF durch. Der Schreibvorgang meldet `ESP_OK`, und
`publish_state()` zeigt anschließend einen Wert an, den das Gerät nie übernommen hat.

## Einordnung

Befunde 1 und 5 betreffen beide die Korrektheit dessen, was der NUT-Server nach außen meldet, und
zeigen in entgegengesetzte Richtungen: 1 verhindert einen nötigen Shutdown, 5 löst einen
unnötigen aus. Beide liegen im Zusammenspiel zwischen `ups_hid` und `nut_server`, nicht in einer
einzelnen Funktion.

Befunde 2 und 4 hängen zusammen: 4 sorgt dafür, dass der Timeout-Pfad aus 2 regelmäßig erreicht
wird.

---

# Teil 2: unterhalb der Dealbreaker-Schwelle

Zweiter Durchgang über denselben Codepfad, 2026-08-22. Gesucht war ausdrücklich das, was der
erste Durchgang wegfilterte: Copy-Paste-Reste, toter Code, verschluckte Fehler, irreführende
Kommentare, Magic Numbers. Die sechs Befunde aus Teil 1 sind ausgeschlossen.

Stand der Bearbeitung: **Befund 1 ist behoben.** Der Rest ist offen. Stichprobenartig am Code
gegengeprüft sind die Befunde 1, 5, 6, 13.

## NUT-Server

**1. `nut_server.cpp:1004` — `back()` auf leerem String, ohne Anmeldung erreichbar · BEHOBEN**
In `split_args()` ergibt ein Token, das nur aus `"` besteht, über `token.substr(1)` einen leeren
String; `quoted.back()` ist dann undefiniert. Da lesende Kommandos seit Kurzem ohne Login
beantwortet werden, genügt ein `GET VAR "` von irgendeinem Rechner im LAN. Abhilfe: `empty()`
prüfen, bevor `back()` gerufen wird.

**Behoben.** Die Bedingung lautet jetzt `quoted.empty() || quoted.back() != '"'`. Ein Token, das
nur aus dem öffnenden Anführungszeichen besteht, landet damit im selben Zweig wie ein noch nicht
geschlossenes Zitat und liest bis zum nächsten Anführungszeichen weiter, notfalls bis zum
Zeilenende — dasselbe Verhalten, das `"abc` schon vorher hatte.

Abgesichert durch `tests/nut_split_args_test.sh`. Der Test greift nicht in der Quelle nach dem
Fix, sondern schneidet den Rumpf von `split_args()` heraus, baut ihn nativ mit
`-D_GLIBCXX_ASSERTIONS -fsanitize=undefined` und lässt die kritischen Eingaben wirklich
durchlaufen. Gegen den unkorrigierten Stand bricht er mit
`basic_string::back(): Assertion '!empty()' failed` ab, gegen den korrigierten läuft er durch.

Am Gerät gegengeprüft (2026-08-22, Build `05:05:39`): `GET VAR "`, `LIST VAR "`,
`GET VAR eaton "` und `SET VAR "` werden mit regulären NUT-Fehlern beantwortet
(`ERR INVALID-ARGUMENT`, `ERR UNKNOWN-UPS`, `ERR VAR-NOT-SUPPORTED`). 24 solcher Anfragen
in Folge: kein Neustart im Log, keine Panic-, Watchdog- oder Reset-Meldung, danach
unveränderter Normalbetrieb.

**2. `nut_server.cpp:748` — `send_response()` ignoriert Teilschreibvorgänge.**
Client-Sockets stehen auf `O_NONBLOCK` (Zeile 195). Ein einzelnes `::send()` darf weniger
schreiben als verlangt oder mit `EWOULDBLOCK` scheitern; der Code prüft nur
`bytes_sent == length` und verwirft den Rest. Eine Sendeschleife fehlt; die dafür deklarierte
Konstante `MAX_RESPONSE_LENGTH` (`nut_server.h:33`) wird nirgends benutzt.
*Am Gerät nicht reproduziert:* ein `LIST VAR eaton` mit 26 Variablen (~1,3 kB) kam vollständig
samt `END` zurück.

**3. `nut_server.cpp:227` — ein Kommando pro `recv()`, der Rest fällt weg.**
`handle_client()` liest bis 255 Byte, schneidet am ersten `\n` ab und verwirft den Rest. Zwei
Kommandos in einem Segment verlieren das zweite; ein über zwei Segmente geteiltes Kommando wird
mit `ERR UNKNOWN-COMMAND` beantwortet. Ein Zeilenpuffer pro Client fehlt.

**4. `nut_server.cpp:377` — `cmd == get_ups_name()` kann nie zutreffen.**
`cmd` wurde in Zeile 300 auf Großbuchstaben gezogen, `ups_name_` ist `"eaton"`. Damit ist
`handle_legacy_list_vars()` (Zeile 724) für jeden nicht durchgängig großgeschriebenen UPS-Namen
toter Code. Zusätzlich wird `::toupper` auf rohe `char` angewandt (Zeilen 300, 343, 370, 397) —
für Bytes ≥ 0x80 aus dem Netz undefiniert.

**15. `nut_server.cpp:415` — `LOGIN` weicht vom Protokoll ab und bestraft Wiederanmeldung.**
NUT übergibt `LOGIN` genau ein Argument, den UPS-Namen; Zugangsdaten laufen über
`USERNAME`/`PASSWORD`, was diese Datei korrekt umsetzt (Zeilen 632-672). Hier führt
`parts.size() != 2` zu `ERR INVALID-ARGUMENT`, ein Standard-`LOGIN eaton` von `upsmon` wird also
abgewiesen. Davon unabhängig zählt Zeile 420 `login_attempts` auf dem **Erfolgspfad** hoch — nach
dem dritten `LOGIN` fliegt ein bereits authentifizierter Client raus, ohne je falsch angemeldet
gewesen zu sein.

## ups_hid / Eaton-Protokoll

**5. `ups_hid.cpp:335` — `std::isnan()` auf einem Ganzzahlfeld.**
`ConfigData::delay_shutdown/delay_start/delay_reboot` sind `int16_t` mit `-1` als „nicht
gesetzt" (`data_config.h:11-13`). `std::isnan` hat eine Ganzzahl-Überladung, die immer `false`
liefert — die Prüfung ist wirkungslos und der Platzhalter wird als Messwert veröffentlicht. Bei
nicht lesbarem Report `0x09`/`0x0a` zeigen „UPS Delay Shutdown"/„UPS Delay Start" also `-1 s`,
und `update_value()` schiebt `-1` in Number-Entities mit `min_value: 0`. `nut_server.cpp:885`
macht es mit `>= 0` richtig — die beiden Verbraucher widersprechen sich.

**6. `protocol_eaton.h:34` — Testkommandos sind auskommentiert, werden aber angeboten.**
`start_battery_test_quick/deep`, `stop_battery_test`, `start/stop_ups_test` sind in Header und
Rumpf auskommentiert (`protocol_eaton.cpp:1073-1182`), es greifen die Basisstubs mit `false`.
Folge: der in `eaton-ellipse-eco.yaml` konfigurierte Button `test_action: battery_quick` meldet
immer „Failed to execute test action" (`control_button.cpp:78`), und `nut_server.cpp:932-940`
führt `test.battery.start.quick`, `test.battery.start.deep`, `test.battery.stop`, `test.panel.*`
und `test.ups.*` unbedingt in `LIST CMD` auf — alle antworten `ERR CMD-NOT-SUPPORTED`.

**7. `protocol_eaton.cpp:497` — `parse_voltage_status_report()` verwirft sein Ergebnis.**
`voltage_status` wird berechnet und nur geloggt, `data` nie beschrieben. Report `0x03` wird also
alle 10 s über USB geholt, um eine Debug-Zeile zu erzeugen. Die Logzeile in 517 benutzt zudem
`%zu` für zwei `uint8_t` und hat eine unbalancierte Klammer im Formatstring.

**8. `protocol_eaton.cpp:644` — Beeper-Status uneinheitlich und nicht NUT-konform.**
`CONTROL_DISABLE` → `"disable"`, `CONTROL_MUTE` → `"mute"`, `CONTROL_ENABLE` → hartes Literal
`"enabled"`, und der Default-Zweig greift auf `sensitivity::UNKNOWN` aus einem fremden Namensraum
zurück. `ups.beeper.status` meldet damit die Befehlsformen `"disable"`/`"mute"`, wo NUT die
Zustände `"disabled"`/`"muted"` erwartet, und der Tempus kippt je nach Zweig.
`ConfigData::parse_beeper_status()` (`data_config.h:93`) existiert genau dafür und wird nie
gerufen — `beeper_state` bleibt `BEEPER_UNKNOWN`, `is_beeper_enabled()` dauerhaft falsch.

**9. `protocol_eaton.cpp:350` — Modellname aus zwei möglicherweise gescheiterten Lesevorgängen.**
`data.device.model = product + " " + model;` — `read_usb_descriptor()` leert den String im
Fehlerfall. Scheitern beide, ist das Modell ein einzelnes Leerzeichen, das nicht leer ist und
darum die Prüfung `!model.empty()` (`ups_hid.cpp:385`, `nut_server.cpp:1067`) passiert:
`ups.model` wird `" "` statt `"Unknown UPS"`. Der Rückgabewert von `read_usb_descriptor()` wird
in den Zeilen 339, 345, 348, 359 und 363 ignoriert.

**10. `protocol_eaton.cpp:909` — toter Code in Menge.**
`read_missing_dynamic_values()` wird nirgends gerufen, also bleiben `test.ups_test_result` und
drei `timer_*`-Felder ungesetzt. `check_battery_voltage_scaling()` (593) wird nie gerufen,
`battery_voltage_scale_`/`battery_scale_checked_` sind damit nur beschreibbar.
`parse_battery_static_capacity_report()` ist deklariert, aber nie definiert oder gerufen, ebenso
`BATTERY_STATIC_CAPACITY_REPORT_ID`. Dazu rund 500 Zeilen auskommentierter APC-/CyberPower-Code
(149-160, 186-202, 614-631, 802-908, 958-962, 1073-1182, 1215-1328, 1348-1370), ein
`// Restore default FIXME` bei 1362 und Leerzeilenkrater bei 549-561 und 574-592.
`protocol_eaton.h:175` hat einen Tippfehler im Parameter: `const HidReport &repor`.

**11. `protocol_eaton.cpp:215` — irreführende Kommentare aus der Vorlage.**
„not available for Eaton CP1500 model" — CP1500 ist ein CyberPower-Modell. Zeile 1405: „APC uses
report 0x40 for reboot/start delay" mitten in `EatonProtocol::set_start_delay()`. Die Zeilen 640,
968 und 987 sprechen von Report `0x0c`, während der Code `BEEPER_STATUS_REPORT_ID` = `0x1f`
benutzt. Die Zeilen 763 und 788 kündigen „16-bit signed little endian" über einem 32-Bit-Lesen an.
Zeile 39 trägt „(same as APC)".

**12. `ups_hid.cpp:611` — die Ratenbegrenzung für Fehlermeldungen ist vollständig tot.**
`should_log_error()` und `log_suppressed_errors()` werden nie gerufen,
`usb_error_limiter_`/`protocol_error_limiter_` nie referenziert — den dokumentierten Schutz vor
Log-Fluten gibt es nicht, `update()` loggt bei jedem Fehlversuch. Ebenfalls tot: `cleanup()`
(639), womit `transport_->deinitialize()` nie läuft; `last_successful_read_` und `connected_`
werden geschrieben, aber nie gelesen; `UpsProtocolBase::send_command`/`bytes_to_string` sind ohne
Definition deklariert; `ProtocolFactory::get_protocols_for_vendor()`, `get_all_protocols()` und
`has_vendor_support()` haben keine Aufrufer.

**13. `transport_esp32.cpp:684` — `submit_control_transfer()` ist tot *und* kaputt.**
Keine Aufrufer. Die Funktion setzt `transfer->callback = nullptr` und liest direkt nach
`usb_host_transfer_submit_control()` den `data_buffer` zurück (735) und gibt den Transfer frei
(738), ohne je auf die Fertigstellung zu warten — dasselbe Use-after-free wie in Teil 1, Befund 2,
nur ohne Semaphor. Sie sollte gelöscht werden, statt als Falle neben den drei nun korrekten
Aufrufstellen stehenzubleiben.

**14. `transport_esp32.cpp:172` — unbenutzter Puffer, Magic Numbers neben vorhandenen Konstanten.**
`uint8_t buffer[64] = {0};` wird nie gelesen oder beschrieben, nur `sizeof(buffer)` — 64 Byte
Stack werden bei jedem GET_REPORT umsonst genullt, und die `64` dupliziert
`limits::MAX_HID_REPORT_SIZE`. Ebenso: Zeile 358 `max_string_len = 255` gegen das ungenutzte
`limits::USB_STRING_DESCRIPTOR_MAX_LENGTH`; die Zeilen 574-575 wiederholen die `10`;
`ups_hid.h:159` verdrahtet `max_consecutive_failures_{5}`, während
`limits::MAX_CONSECUTIVE_FAILURES = 5` ungenutzt herumliegt.

## Beobachtungen unterhalb der Meldeschwelle

- `nut_server.cpp:776` `get_ups_var()` zieht eine vollständige `UpsData`-Kopie unter Mutex und
  dazu bis zu fünf einzeln sperrende Getter; `handle_list_var()` ruft es 34-mal pro `LIST VAR`.
- `get_ups_status()` leitet `CHRG` heuristisch ab (`online && level < 100`, `ups_hid.cpp:735`),
  während der `charging`-Binärsensor das Charging-Bit des Geräts nimmt (`ups_hid.cpp:370`) — beide
  können sich widersprechen.
- `get_string_descriptor()` verdrahtet 1 s Timeout statt des konfigurierten `protocol_timeout`.
- `teardown_usb_host()` (517) räumt nach fester 500-ms-Wartezeit ab, obwohl `usb_lib_task` in
  `portMAX_DELAY` parkt und das Stoppflag nicht sehen kann; `usb_client_task` liest
  `device_.client_hdl` ohne `device_mutex_`. Heute unerreichbar, weil `cleanup()` nie läuft.
- `check_and_update_timers()` kopiert `ups_data_` bei jedem Poll **außerhalb** des Mutex, nur um
  es an `read_timer_data()` zu geben, das das Eaton-Protokoll nicht implementiert.
