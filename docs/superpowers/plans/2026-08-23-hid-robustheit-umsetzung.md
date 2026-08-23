# Umsetzungsplan: HID-Robustheit

Setzt `docs/hid-robustheit.md` um. Das Ergebnisdokument ist die **Spezifikation**; dieser
Plan ist sein Argument. Bei Widerspruch gewinnt `docs/hid-robustheit.md`, und dort
insbesondere Abschnitt 5 (Empfehlungen) und Abschnitt 6 (NUT-Seite).

Die neun Einzelberichte liegen in `docs/hid-robustheit/`. Sie sind Nachschlagewerk, keine
Pflichtlektuere — was ein Task braucht, steht in seinem Abschnitt.

## Ausgangslage

Die USB-Verbindung zur Eaton Ellipse ECO 1200 ist zweimal dauerhaft ausgefallen, waehrend die
Firmware weiterlief. Ursache ist eine Senke im Zustandsautomaten: `connected_` wird
ausschliesslich in `handle_new_device()` true, und nach einem `DEV_GONE` fragt niemand den
Bus erneut ab. Es gibt heute keinen Wiederanlauf.

## Wo der Code liegt

Alle Codeaenderungen betreffen **`esphome-components/`** — ein eigenstaendiges Git-Repo,
Branch `fix/hid-robustheit` (abgezweigt von `fix/platform-guards-and-socket-namespace`).
Es ist im Elternrepo `.gitignore`-t. Dort wird committet, nicht im Elternrepo.

Ausnahme: `eaton-ellipse-eco.yaml` liegt im Elternrepo `/home/claude/eaton` und wird nur in
Task 7 angefasst.

## Globale Randbedingungen

Diese gelten fuer **jeden** Task. Sie sind aus `docs/hid-robustheit.md` uebernommen.

1. **Der Loop-Task darf nie laenger als 5 s am Stueck blockieren.** Er ist beim
   Task-Watchdog angemeldet (`esphome/components/esp32/hal.cpp:47-54`,
   `esp_task_wdt_add(nullptr)`), Timeout 5 s, `CONFIG_ESP_TASK_WDT_PANIC=y`. Alle
   ESPHome-Feeds liegen **zwischen** Komponentenaufrufen — waehrend eines `update()`
   fuettert niemand. Eine Arbeit, die laenger dauern kann, gehoert in Scheiben zerlegt oder
   auf einen anderen Task.
2. **Kein Blockieren auf dem Loop-Task fuer USB-Aufrufe, die `mux_lock` mit `portMAX_DELAY`
   nehmen.** Dazu gehoeren `usb_host_interface_release()`, `usb_host_device_close()`,
   `usb_host_device_open()`.
3. **Keine Falschmeldung nach aussen.** Ein USB-Ausfall darf dem angeschlossenen Rechner
   weder `OB` noch `LB` vortaeuschen und darf ein echtes `LB` nicht verschlucken.
4. **Kein Geraet zur Hand.** Nichts ist am echten Geraet pruefbar. Verifikation ist
   `./build.sh config` und `./build.sh compile`, dazu die Skripte in `tests/`.
5. **Deutsche Kommentare und Commit-Nachrichten**, im Stil des Bestandscodes dieses Branches
   (siehe `git log` in `esphome-components`: `fix(ups-hid): …`, `feat(ups-hid): …`).
   Kommentare erklaeren das **Warum**, nicht das Was. Keine Umlaute in Commit-Betreffzeilen
   (Bestandskonvention: `haerten`, `raeumt`, `fuer`).
6. **Bestandsstil halten.** 4 Leerzeichen Einrueckung in `transport_esp32.cpp`, 2 in
   `ups_hid.cpp` und `nut_server.cpp` — im Zweifel die umgebenden Zeilen kopieren.
7. **Nichts umbenennen, nichts aufraeumen, was der Task nicht verlangt.** Toter Code aus
   `docs/code-review-hid-nut.md` Teil 2 wird **nicht** nebenbei entfernt; das ist ein eigener
   Vorgang und wuerde den Review-Umfang sprengen.
8. **`ESP_ERROR_CHECK()` ist verboten** in neuem Code — es ist ein `abort()`. Rueckgabewerte
   werden geprueft und geloggt.
9. **Keine `usb_host_*`-Aufrufe aus dem Loop-Task**, ausser den schon bestehenden
   `usb_host_transfer_*`-Aufrufen im Transferpfad.

## Belegte API-Details

Vom Kontrolleur im Build-Baum nachgeschlagen, damit niemand danach raten muss
(`.esphome/build/eaton-ellipse-eco/src/esphome/core/`):

- `App.safe_reboot()` existiert — `application.h:302`.
- `status_set_error()` nimmt **keinen `const char *`**, sondern einen `const LogString *`
  (`component.h:286-287`). Aufruf also `status_set_error(LOG_STR("..."))`. Es gibt
  zusaetzlich eine parameterlose Ueberladung. `status_clear_error()` steht daneben.
- `get_update_interval()` ist `virtual uint32_t ... const` auf `PollingComponent`
  (`component.h:535`) und damit von aussen benutzbar.

## Bauen und pruefen

```bash
cd /home/claude/eaton
./build.sh config  eaton-ellipse-eco.yaml     # schnell, validiert die Konfiguration
./build.sh compile eaton-ellipse-eco.yaml     # langsam (Docker), der eigentliche Beleg
```

`compile` ist die Abnahme. Ein Task gilt erst als fertig, wenn `compile` durchlaeuft.
Zusaetzlich, wo einschlaegig: `./tests/validate_configs.sh`, `./tests/nut_split_args_test.sh`.

---

## Task 1: NUT-Seite ehrlich machen

**Ziel.** Der NUT-Server darf im Ausfall nicht luegen. Heute meldet er auf dem einen
Ausfallpfad `OB ALARM` aus frisch geleerten Nichtdaten und auf dem anderen
`VAR-NOT-SUPPORTED`, wo `upsmon` `DATA-STALE` erwartet.

Belege: `docs/hid-robustheit.md` Abschnitt 6, `docs/hid-robustheit/pruefung-v4-nut-stale.md`.

### 1a — Alter des letzten erfolgreichen Lesevorgangs zugaenglich machen

`ups_hid.h:157` hat `uint32_t last_successful_read_{0}`, gesetzt in `ups_hid.cpp:72`, und
**nie gelesen**. Ergaenze in `UpsHidComponent` einen oeffentlichen Getter:

```cpp
// Millisekunden seit dem letzten erfolgreichen Lesezyklus. UINT32_MAX, solange es
// noch keinen gab -- damit ist "nie gelesen" nicht von "gerade gelesen" zu verwechseln.
uint32_t millis_since_last_read() const;
```

Umsetzung in `ups_hid.cpp`: liefert `UINT32_MAX`, wenn `last_successful_read_ == 0`, sonst
`millis() - last_successful_read_`. Die Subtraktion ist ueberlaufsicher, weil beide
`uint32_t` sind und die Differenz auch ueber den 49-Tage-Umlauf hinweg stimmt — schreib das
als einzeiligen Kommentar dazu, sonst "korrigiert" es der naechste Leser kaputt.

### 1b — Altersgrenze in `has_ups_data()`

`nut_server.cpp:1026`:

```cpp
bool NutServerComponent::has_ups_data() const {
  return ups_hid_ && ups_hid_->is_connected();
}
```

Das prueft nur den Link, nie das Alter. Ergaenze eine Altersgrenze. Die Schwelle ist
**nicht** fest zu verdrahten, sondern aus dem Pollintervall abzuleiten:

```
Schwelle = max(3 * update_interval, 30000 ms)
```

`UpsHidComponent` erbt von `PollingComponent`, `get_update_interval()` liefert das Intervall.
Ist `millis_since_last_read()` groesser als die Schwelle, gilt `has_ups_data()` als false.

Dieselbe Pruefung gehoert an den Anfang von `get_ups_status()` (`nut_server.cpp:1030`) —
sie ruft heute `is_connected()` selbst und wuerde `has_ups_data()` sonst umgehen. Zieh die
Bedingung in eine private Hilfsfunktion `bool ups_data_fresh() const` und ruf sie an beiden
Stellen, statt die Bedingung zu verdoppeln.

### 1c — `GET VAR` antwortet `DATA-STALE`

`nut_server.cpp:529` liefert im Nicht-gefunden-Fall unbedingt `VAR-NOT-SUPPORTED`. Das ist
der Pfad, den `upsmon` pollt; er muss zwischen "diese Variable kenne ich nicht" und "meine
Daten sind veraltet" unterscheiden. Ist `ups_data_fresh()` false, antworte `DATA-STALE`,
sonst weiterhin `VAR-NOT-SUPPORTED`.

`DATA-STALE` ist eine im NUT-Protokoll vorgesehene Fehlerantwort; `LIST VAR` benutzt sie in
dieser Datei bereits — sieh dort nach und halte dich an dieselbe Schreibweise.

### 1d — Lesezyklus nicht mehr vor dem Lesen leeren

`ups_hid.cpp:250` ruft `ups_data_.reset()` **vor** dem Lesen. Scheitert der Zyklus, stehen
die Nichtdaten in `ups_data_`, und `get_ups_status()` liest sie live (Altbefund 5 in
`docs/code-review-hid-nut.md`, von `pruefung-v4-nut-stale.md` bestaetigt und verschaerft).

Lies in eine lokale Kopie und uebernimm sie **nur bei Erfolg** unter `data_mutex_`. Der
bereits vorhandene Erhalt von `detected_protocol` ueber den Reset hinweg muss dabei erhalten
bleiben. Achte darauf, dass `data_mutex_` nicht ueber den ganzen `read_data()`-Aufruf
gehalten wird, wenn du es vermeiden kannst — aber **aendere die Sperrarchitektur nicht
grundlegend**, das ist Task 4. Minimalziel hier: bei Misserfolg bleiben die alten Daten
stehen.

### Abnahme

- `./build.sh compile eaton-ellipse-eco.yaml` laeuft durch.
- `./tests/validate_configs.sh` laeuft durch.
- Kein Verhalten geaendert, solange frisch gelesen wird.

### Wichtige Einordnung fuer den Commit-Text

Das macht den Ausfall **ehrlich, nicht harmlos**: `upsmon` faehrt wegen Veraltung allein
nie herunter. Echter Schutz kommt erst aus Task 7. Schreib das so in die Commit-Nachricht,
damit niemand die Protokollkorrektur spaeter fuer einen Schutz haelt.

---

## Task 2: Vorbedingungen im Transport

**Ziel.** Sechs Korrekturen in `transport_esp32.cpp`, ohne die keine Erholungsstufe wirken
kann. Kein neues Verhalten, nur Korrektheit.

Belege: `docs/hid-robustheit.md` Abschnitt 5 („Vorbedingungen") und Abschnitt 4.

### 2a — Fehlendes `usb_host_interface_release()` im Aufraeumpfad

Am Ende von `handle_new_device()` (`transport_esp32.cpp:858-861`):

```cpp
    // Clean up on failure
    usb_host_device_close(device_.client_hdl, device_.dev_hdl);
    device_.dev_hdl = nullptr;
```

War `claim_interface()` erfolgreich und scheiterte erst `find_endpoints()`, haelt der Client
das Interface noch. `usb_host_device_close()` liefert dann `ESP_ERR_INVALID_STATE`
(`usb_host.c:1039-1041`) und springt **vor** das Aufraeumen — das Geraet bleibt beim Client
geoeffnet, waehrend die Komponente ihr Handle wegwirft. Jedes spaetere
`usb_host_device_open()` auf dieselbe Adresse scheitert dann dauerhaft
(`usb_host.c:1002-1006`), und `usb_host_client_deregister()` ebenfalls
(`usb_host.c:872-891`).

Gib das Interface vor dem Schliessen frei, so wie `handle_device_gone()`
(`transport_esp32.cpp:881-882`) es bereits richtig tut. Fuehr eine lokale Variable mit, ob
der Claim ueberhaupt erfolgreich war, und gib nur dann frei. **Pruefe und logge beide
Rueckgabewerte** — heute werden sie verworfen, und genau das hat den Fehler so lange
verdeckt.

### 2b — `device_.dev_hdl` nur unter `device_mutex_` lesen

`hid_get_report()` liest `device_.dev_hdl` und `device_.client_hdl` ohne Sperre
(`transport_esp32.cpp:141`, `:194`, `:222`), waehrend `handle_device_gone()` sie auf dem
`usb_client_task` unter Sperre auf `nullptr` setzt und das Geraet schliesst (`:881-883`).
Trifft der Submit ein gerade freigegebenes Geraet, feuert `assert()` in `usbh.c:1058`.

Heute ein seltenes Rennen — mit einem automatischen Erholungszyklus (Task 6) der Regelfall.

Nimm in **allen drei** Transferfunktionen (`hid_get_report()`, `hid_set_report()`,
`get_string_descriptor()`) am Anfang eine lokale Kopie der beiden Handles unter
`device_mutex_` und arbeite danach nur mit der Kopie:

```cpp
usb_device_handle_t dev_hdl;
usb_host_client_handle_t client_hdl;
uint8_t interface_num;
{
    std::lock_guard<std::mutex> lock(device_mutex_);
    dev_hdl = device_.dev_hdl;
    client_hdl = device_.client_hdl;
    interface_num = device_.interface_num;
}
if (!dev_hdl) { /* wie bisher */ }
```

**Die Sperre darf nicht ueber `xSemaphoreTake()` gehalten werden** — das wuerde den
`usb_client_task` fuer die Dauer des Transfers aussperren und ist genau die Verklemmung, die
`handle_device_gone()` heute vermeidet. Das schliesst das Rennen nicht vollstaendig (das
kann nur Task 6 ueber `inflight_control_`), aber es beseitigt das Lesen zerrissener Werte.

### 2c — `ALL_FREE` von `NO_CLIENTS` entkoppeln

`usb_lib_task` (`transport_esp32.cpp:930-945`) setzt `has_devices = true` **nur** im
`NO_CLIENTS`-Zweig. Das `USB_HOST_LIB_EVENT_FLAGS_ALL_FREE`-Flag wird also verworfen, wenn
kein `NO_CLIENTS` vorausging. `ALL_FREE` feuert aber, sobald `num_device == 0`, unabhaengig
von Clients (`usbh.c:607,622-627`, `usb_host.c:347-353`).

Task 6 wartet genau auf dieses Flag, ohne dass ein Client abgemeldet wird.

Entkopple beides: werte `ALL_FREE` unabhaengig von `has_devices` aus. **Das Verlassen der
Schleife (`has_clients = false`) darf weiterhin nur ueber den `NO_CLIENTS`-Pfad
geschehen** — sonst deinstalliert der Task die Bibliothek mitten im Erholungszyklus. Das ist
die entscheidende Feinheit dieses Unterpunkts; ein einzelnes `ALL_FREE` darf den Task nicht
beenden.

Ergaenze fuer Task 6 ein Feld, das ein empfangenes `ALL_FREE` festhaelt (z. B.
`std::atomic<bool> all_free_seen_`), damit der Erholungszyklus es abfragen kann. Setzen
reicht hier; abgefragt und zurueckgesetzt wird es in Task 6.

### 2d — Transferstatus nicht mehr einebnen

`control_transfer_done()` (`transport_esp32.cpp:59-65`) macht aus **jedem** Status ausser
`USB_TRANSFER_STATUS_COMPLETED` ein pauschales `ESP_FAIL`. Damit gehen `STALL`,
`NO_DEVICE`, `CANCELED` und `ERROR` verloren — genau die Unterscheidung, die eine Erholung
braucht, und genau die Messung M7 aus `docs/hid-robustheit.md` Abschnitt 8.

Nimm den rohen `t->status` in `ControlTransferCtx` auf (`usb_transfer_status_t status`) und
logge ihn numerisch im Aufrufer. Bilde ihn zusaetzlich auf sprechende `esp_err_t` ab:
`NO_DEVICE` → `ESP_ERR_NOT_FOUND`, `STALL` → `ESP_ERR_INVALID_RESPONSE`, `CANCELED` →
`ESP_ERR_INVALID_STATE`, alles andere weiter `ESP_FAIL`.

Der Callback laeuft im Interrupt-nahen Kontext des USB-Stacks — **kein Logging im
Callback**, nur Felder setzen. Geloggt wird im wartenden Aufrufer.

### 2e — `ep_offset` je Interface zuruecksetzen

`find_endpoints()` (`transport_esp32.cpp:637-694`) setzt `ep_offset` nicht je Index zurueck
(`:655`, `:661`), wodurch der zweite Endpoint faelschlich als fehlend gemeldet werden kann
und das Geraet als „INPUT-ONLY" gilt. Setz den Offset vor jeder Endpoint-Schleife
zurueck, so wie `usb_parse_endpoint_descriptor_by_index()` es erwartet.

Belegt in `docs/hid-robustheit/pruefung-v2-device-poisoning.md`.

### 2f — `inflight_control_`-Zaehler

Fuehr in `Esp32UsbTransport` ein `std::atomic<int> inflight_control_{0}` ein:
- **nach** erfolgreichem `usb_host_transfer_submit_control()` inkrementieren
  (`transport_esp32.cpp:222`, `:320`, `:408` — nur im `ret == ESP_OK`-Zweig),
- in `control_transfer_done()` dekrementieren.

Dazu einen oeffentlichen Getter `int inflight_control() const`. Er wird in Task 5 und 6 als
harte Vorbedingung gebraucht: ein `usb_host_device_close()` bei eingereihtem EP0-Transfer
laeuft **sicher** in `assert(num_ctrl_xfers_inflight == 0)` (`usbh.c:1058`).

Der Zaehler ist hier nur Buchfuehrung; niemand liest ihn in diesem Task.

### Abnahme

- `./build.sh compile eaton-ellipse-eco.yaml` laeuft durch.
- Kein Verhalten geaendert, solange nichts scheitert.
- Alle sechs Unterpunkte umgesetzt, keiner ausgelassen.

---

## Task 3: Beobachtbarkeit

**Ziel.** Der naechste Ausfall muss aus Daten erklaerbar sein, die einen Neustart
ueberleben — heute war er nur aus einem fluechtigen Boot-Log zu rekonstruieren.

Belege: `docs/hid-robustheit.md` Abschnitt 7 und die Messungen M5, M6, M8 aus Abschnitt 8.

Die Komponente hat bereits einen `text_sensor`-Typ `usb_state` mit
`get_connection_reason()`. Halte dich an dessen Muster in `text_sensor.py`,
`sensor_text.cpp/.h` und `ups_hid.cpp` (`publish_usb_state()`).

Neu anzulegen:

0. **`last_successful_read_` auf `std::atomic<uint32_t>` umstellen**
   (`ups_hid.h:161`). Es wird ab diesem Task task-uebergreifend gelesen — heute formal ein
   Data Race, das `std::atomic` kostenlos beseitigt. *Nachgetragen nach dem Review von
   Task 1.*
1. **`sensor` Typ `seconds_since_last_read`** — `millis_since_last_read() / 1000`, aus
   Task 1a. Bei `UINT32_MAX` ist `NAN` zu veroeffentlichen, nicht `4294967`.
   Einheit `s`, `state_class: measurement`, `accuracy_decimals: 0`.
   Wird bei **jedem** `update()` veroeffentlicht, auch im fruehen Rueckkehrzweig
   (`ups_hid.cpp:43`) — genau dort ist er die einzige Information.
2. **`sensor` Typ `usb_devices`** — `usb_host_lib_info()` und daraus `num_devices`.
   Das ist Messung M8 und die entscheidende Unterscheidung: `num_devices == 1` bei
   `connected_ == false` beweist, dass der Stack das Geraet noch fuehrt und die billige
   Stufe 2 genuegen wuerde; `num_devices == 0` heisst, es hilft nur der Port-Zyklus.
   Der Aufruf gehoert **in den Transport** hinter eine neue Methode der `IUsbTransport`-
   Schnittstelle (Vorschlag: `int device_count() const`, `-1` wenn unbekannt), damit
   `transport_simulation.cpp` sie ebenfalls bedienen kann — sonst bricht der Simulationsbau.
   `usb_host_lib_info()` ist aus jedem Task erlaubt.
3. **`sensor` Typ `free_heap_internal`** — `heap_caps_get_free_size(MALLOC_CAP_INTERNAL)`
   in Byte. Messung M6: Stufen von ~300 B je versuchtem Report belegen die haengenden
   Transfer-Art unmittelbar, ein flacher Verlauf widerlegt sie.
4. **Erweiterung des bestehenden `usb_state`-Texts** um die drei heute nicht
   unterscheidbaren Groessen: ob `connected_` gilt, ob ein `active_protocol_` vorliegt, und
   der Stand von `consecutive_failures_`. Das ist Messung M5. Haeng sie an den
   bestehenden Begruendungstext an, in einer stabilen, maschinell lesbaren Form, z. B.
   `… | conn=1 proto=1 fails=0`. **Aendere die bestehende Begruendung nicht** — sie ist
   die Information, die im letzten Ausfall gefehlt hat.

Alle neuen Entities gehoeren in `sensor.py` bzw. `text_sensor.py` nach dem Muster der
vorhandenen Typen, inklusive der Eintragung in die jeweilige Typenliste und der
`CONF_`-Konstanten.

### Abnahme

- `./build.sh config eaton-ellipse-eco.yaml` zeigt die neuen Entities.
- `./build.sh compile eaton-ellipse-eco.yaml` laeuft durch.
- `./tests/validate_configs.sh` laeuft durch.
- Der Simulationstransport baut weiterhin (`transport_simulation.cpp` bedient die neue
  Schnittstellenmethode).

Die Instanziierung in `eaton-ellipse-eco.yaml` macht **Task 7**, nicht dieser Task.

---

## Task 4: Stufe 0 und Stufe 1 — Ausloeser und Protokoll-Neuerkennung

**Ziel.** Die Buchfuehrung, die eine Erholung ueberhaupt ausloesbar macht, plus die
billigste Stufe.

Belege: `docs/hid-robustheit.md` Abschnitt 5, „Stufe 0" und „Stufe 1".

### 4a — `mark_failed()` entfernen

`ups_hid.cpp:60-65`: uebersteigt `consecutive_failures_` die Schwelle im
Erkennungszweig, ruft die Komponente `mark_failed()`. Das laesst den ESPHome-Scheduler das
Pollintervall **dauerhaft** ueberspringen — es ist die einzige Anweisung im ganzen Pfad, die
alle folgenden Stufen unerreichbar macht.

Ersetz es durch `status_set_error()` mit einer sprechenden Meldung. Das meldet den Fehler
nach aussen, **ohne** den Poller zu stoppen. Bei einem spaeteren Erfolg gehoert
`status_clear_error()` gerufen.

### 4b — Getrennte Fehlerzaehler

`consecutive_failures_` zaehlt heute zwei Fehlerarten mit gegensaetzlichen Folgen
(Erkennung gescheitert gegen Lesen gescheitert), und `ups_hid.cpp:83` loescht die
Vorgeschichte. Fuehr zwei getrennte Zaehler mit je eigenem Zeitstempel. Die Namen
waehlst du; sie muessen im Log und im `usb_state`-Text unterscheidbar sein.

### 4c — Erholungszustand

Fuehr in `UpsHidComponent` ein Feld fuer die zuletzt versuchte Erholungsstufe mit
Zeitstempel und Versuchszaehler ein. Jede Stufe hat ihre eigene Sperrfrist; keine Stufe darf
in einer Endlosschleife laufen. Die Stufen 2 bis 4 kommen in den Tasks 5 bis 7 dazu — leg
hier die Struktur an, die sie benutzen, und dokumentier sie mit einem Kommentar am Feld.

### 4c-bis — Erfolgskriterium von `read_data()` schaerfen

*Nachgetragen nach dem Review von Task 1 (Ruling des Kontrolleurs).*

`EatonProtocol::read_data()` (`protocol_eaton.cpp:86-145`) meldet **Erfolg, sobald ein
einziger** der 18 Reports geantwortet hat. Damit gilt ein fast leerer Datensatz als frisch,
die Alterspruefung aus Task 1 greift nicht, und `get_ups_status()` erzeugt weiterhin ein
erfundenes `OB ALARM`. Das haengt Task 1 die Zaehne aus: dessen ganzer Zweck ist, dass im
Ausfall nichts erfunden wird.

Fuehr ein Erfolgskriterium ein, das die **fuer die Statusmeldung noetigen** Reports verlangt,
nicht irgendeinen. Mindestens Report `0x0b` (`PRESENT_STATUS_REPORT_ID`) muss gelesen worden
sein, damit `ACPresent`/`Discharging` ueberhaupt einen Wert haben — ohne ihn ist jede Aussage
ueber `OL`/`OB` erfunden. Fehlt er, liefert `read_data()` false, auch wenn andere Reports
geantwortet haben.

Begruende die Wahl im Kommentar und nenn die anderen Reports, die du bewusst **nicht** zur
Bedingung machst, damit ein einzelner stummer Nebenreport nicht den ganzen Zyklus verwirft.

### 4d — Stufe 1: Protokoll gezielt neu erkennen

**Ausloeser:** 3 × `update_interval` (also 30 s) ohne erfolgreichen Read, Transport meldet
verbunden, `inflight_control() == 0`.

**Was sie tut:** `active_protocol_` zuruecksetzen und **gezielt das zuletzt erfolgreiche
Protokoll** neu erkennen — nicht ueber `ProtocolFactory::create_for_vendor()`. Der heutige
Zweig (`ups_hid.cpp:80-84`) laeuft ueber die Factory und oeffnet damit den in
`eaton-ellipse-eco.yaml:64-67` ausdruecklich ausgeschlossenen Generic-HID-Fallback, der auf
Eaton-Geraeten in den Watchdog laeuft. Merk dir bei der ersten erfolgreichen Erkennung den
Protokollnamen und benutz `create_by_name()` fuer den Wiederanlauf.

**Task und Zeitbudget:** Loop-Task, aber **in Scheiben** — eine Report-ID je
`update()`-Aufruf. Randbedingung 1 ist hier scharf: vier IDs × zwei Versuche × 1 s sind 8 s
und damit ueber dem Watchdogfenster. Der Erkennungspfad darf ausserdem **nicht** mit
`protocol_timeout: 15s` arbeiten; `timing::USB_CONTROL_TRANSFER_TIMEOUT_MS = 1000` liegt in
`constants_ups.h` ungenutzt herum und ist dafuer gedacht.

**Ehrliche Erwartung, die in den Kommentar gehoert:** `EatonProtocol` hat praktisch keinen
Zustand. Fuer die beobachteten Ausfaelle ist das die unwahrscheinlichste Erklaerung. Die
Stufe steht nur deshalb zuerst, weil sie fast nichts kostet und nichts kaputtmachen kann.

### Abnahme

- `./build.sh compile eaton-ellipse-eco.yaml` laeuft durch.
- Ein `update()`-Durchlauf blockiert nachweislich nie laenger als 1 s — begruende das im
  Bericht anhand der Timeouts im geaenderten Pfad.
- Der Generic-HID-Fallback ist auf dem Wiederanlaufpfad nicht mehr erreichbar.

---

## Task 5: Stufe 2 — Geraet schliessen und neu oeffnen

**Ziel.** Der Fall, dass nur der Client den Faden verloren hat, das Geraet aber weiter
enumeriert ist. Erkennbar an `device_count() == 1` bei `connected_ == false`.

Belege: `docs/hid-robustheit.md` Abschnitt 5, „Stufe 2".

**Ausloeser:** 9 × `update_interval` (90 s), oder Stufe 1 zweimal ohne Erfolg —
**und `inflight_control() == 0`**.

**Was sie tut**, in dieser Reihenfolge:
1. `usb_host_interface_release()`
2. `usb_host_device_close()`
3. `usb_host_device_addr_list_fill()`
4. `handle_new_device(addr)`

Es wird **kein neuer USB-Code erfunden**: Schritt 1–2 tut `handle_device_gone()`
(`transport_esp32.cpp:864-893`) heute schon, Schritt 3–4 tut `find_and_open_device()`
(`transport_esp32.cpp:583-…`) heute schon einmal beim Start. Zieh die gemeinsamen Teile
heraus, statt sie zu kopieren. Beide Rueckgabewerte aus Schritt 1–2 werden geprueft und
geloggt.

**Task:** `usb_client_task`, per Auftragsflagge zwischen zwei
`usb_host_client_handle_events()`-Aufrufen abgearbeitet. **Nicht** auf dem Loop-Task —
`usb_host_interface_release()` nimmt `mux_lock` mit `portMAX_DELAY` und legt gegebenenfalls
`vTaskDelay(10)` ein (Randbedingung 2).

**Die harte Vorbedingung.** Ein Close bei eingereihtem EP0-Transfer laeuft **sicher** in
`assert(num_ctrl_xfers_inflight == 0)` (`usbh.c:1058`) und rebootet das Geraet. Pruef
`inflight_control() == 0` unmittelbar vor Schritt 1, im selben Task. Kommt der Transfer
**nie** zurueck, blockiert die Vorbedingung diese Stufe dauerhaft — dann muss direkt auf
Stufe 3 (Task 6) eskaliert werden. Sieh dafuer eine Ausstiegsbedingung vor, die Task 6
abfragen kann.

**Was die Stufe nicht abdeckt:** die haengende Transfer-Art. Und: ist der Stack das Geraet
ganz los (`device_count() == 0`), findet Schritt 3 nichts und die Stufe muss ohne Erfolg
zurueckkehren, statt es zu wiederholen.

### Abnahme

- `./build.sh compile eaton-ellipse-eco.yaml` laeuft durch.
- Kein `usb_host_*`-Aufruf dieser Stufe liegt auf dem Loop-Task — im Bericht benennen,
  auf welchem Task jeder einzelne laeuft.
- Die Vorbedingung `inflight_control() == 0` ist unmittelbar vor Schritt 1 geprueft.

---

## Task 6: Stufe 3 — Root-Port stromlos schalten

**Ziel.** Die eigentliche Rettungsmassnahme. Sie ist der einzige oeffentliche Weg, einen
haengenden EP0-Transfer wieder loszuwerden, und die Software-Entsprechung des Umsteckens.

**Lies vor dem Anfangen `docs/hid-robustheit.md` Abschnitt 5, „Stufe 3" vollstaendig** —
dort steht die elfschrittige Abfolge mit allen Belegstellen. Sie ist verbindlich und in
`docs/hid-robustheit/pruefung-v3-portpower.md` einzeln gegen die IDF-Quellen belegt. Was
hier steht, ist ihre Zusammenfassung, nicht ihr Ersatz.

**Die Zustandsmaschine gehoert vollstaendig in `usb_lib_task`**
(`transport_esp32.cpp:894-951`). Jeder andere Task setzt nur ein Flag. Das ist keine
Stilfrage: die beiden Panik-Pfade (`hub.c:435`, `hub.c:666`) werden ausschliesslich durch
diese Reihenfolge vermieden, und die Asserts sind auf diesem Build scharf.

Die Abfolge in Kurzform — **die Langfassung im Ergebnisdokument gilt**:

1. Loop-Task: Ausfall erkannt → `recovery_requested_` setzen → `usb_host_lib_unblock()`.
2. `usb_lib_task` nach Rueckkehr aus `handle_events()`: nur weiter bei `stage == IDLE`;
   `usb_host_lib_info()` abfragen und **abbrechen, wenn `num_devices != 1`** (verhindert
   Panik-Pfad `hub.c:435`).
3. `usb_host_lib_set_root_port_power(false)`, `stage = WAIT_GONE`, Frist 2 s.
   **Vorher nichts schliessen, nichts freigeben.**
4. Der Stack raeumt selbst ab (DISCONNINT → EP0 flush/dequeue mit `NO_DEVICE` → `DEV_GONE`).
5. `usb_client_task`: das bestehende `handle_device_gone()` gibt frei und schliesst.
   Ohne diesen Close kein Free und kein Wiedereinschalten.
6. `usb_lib_task`: auf `ALL_FREE` warten (braucht Task 2c).
7. Keine `ALL_FREE` in 2 s → **nicht** wiederholen, **nicht** uninstall → `App.safe_reboot()`.
8. Nach `ALL_FREE`: `set_root_port_power(true)`, bei `ESP_ERR_INVALID_STATE` bis ~10 × 100 ms
   erneut versuchen. Ohne Wiederholung bleibt der Port dauerhaft stromlos.
9. `usb_client_task`: `NEW_DEV` → bestehendes `handle_new_device()`.
10. Kein `NEW_DEV` in ~10 s → `App.safe_reboot()`. `stage = IDLE` erst nach erfolgreichem
    Claim.
11. Hoechstens **ein** Zyklus je 10 Minuten; Zaehler als Entity veroeffentlichen.

**Hinter einem Schalter, standardmaessig aus.** Die Messungen M1–M3 aus
`docs/hid-robustheit.md` Abschnitt 8 sind noch nicht gemacht. Faellt `PRTPWR` auf dieser
Hardware nicht durch, laeuft der Zyklus ins Leere — und ein Erholungszyklus, der ins Leere
laeuft, ist schlimmer als keiner. Deshalb bekommt `ups_hid` eine neue Konfigurationsoption:

```yaml
ups_hid:
  usb_recovery: false   # Standard
```

Ist sie false, wird der Zyklus nie ausgeloest; die Zustandsmaschine ist gebaut, aber
schlafend. Dokumentier die Option in `components/ups_hid/README.md` mit dem Hinweis auf
M1–M3.

**`usb_host_uninstall()`/`install()` wird nicht gebaut.** Es ist strikt schlechter und im
Ergebnisdokument ausdruecklich verworfen. Ebenso verworfen: Client abmelden und neu
registrieren — es loest `NO_CLIENTS` aus, worauf der bestehende `usb_lib_task` die
Bibliothek deinstalliert.

### Abnahme

- `./build.sh compile eaton-ellipse-eco.yaml` laeuft durch.
- `./build.sh config eaton-ellipse-eco.yaml` akzeptiert `usb_recovery: true` und `false`.
- Jeder der elf Schritte ist im Code wiederzufinden; im Bericht die Zuordnung
  Schritt → Datei:Zeile angeben.
- Kein Schritt der Zustandsmaschine laeuft auf dem Loop-Task ausser Schritt 1.
- Kein `ESP_ERROR_CHECK` im neuen Code.

---

## Task 7: Stufe 4, Verdrahtung und Dokumentation

**Ziel.** Der letzte Ausweg, die Instanziierung der neuen Entities und die Fortschreibung
der Dokumentation.

### 7a — Stufe 4: selbstbegrenzter Geraeteneustart

Belege: `docs/hid-robustheit.md` Abschnitt 5, „Stufe 4".

**Ausloeser:** Stufe 3 ohne Erfolg, oder 30 min ohne erfolgreichen Read.
**Was sie tut:** `App.safe_reboot()` — **nicht** `esp_restart()`, weil nur das die
Shutdown-Hooks faehrt und API-, OTA- und Socket-Verbindungen geordnet schliesst.
**Task:** Loop-Task; der Erholungspfad setzt nur eine Flagge.

Die Nebenbedingungen sind der eigentliche Aufwand:

- **Sperre gegen den Verlust eines echten `LB`.** Traegt `ups.status` gerade `LB`, laeuft
  auf dem angeschlossenen Rechner wahrscheinlich ein Shutdown; ein Neustart der Bruecke
  waehrenddessen ist gefaehrlich. Die Alterspruefung aus Task 1 muss den Sperrgrund liefern,
  damit er nicht aus veralteten Daten gelesen wird.
- **Selbstbegrenzung.** Der Vorfall zeigte, dass ein Neustart **erst im zweiten Anlauf**
  half; einer genuegt also nicht, und drei in Folge sind eine Bootschleife. Hoechstens zwei
  automatische Neustarts mit 10 min Abstand, hoechstens drei pro 24 h. Die Zaehler
  ueberleben den Neustart — in ESPHome ueber `global` mit `restore_value: true` oder
  aequivalent in der Komponente. Danach Zustand „aufgegeben" mit einer Entity, die das sagt.
- **Beweissicherung vorher.** Ein automatischer Neustart loescht die einzige Spur des
  Ausfalls. Vor dem Neustart gehoert der vollstaendige Zustand einmal ins Log **und** in die
  Entities aus Task 3, damit die Historie in Home Assistant ihn behaelt.

Ebenfalls hinter `usb_recovery` (Task 6), standardmaessig aus.

### 7a-bis — Stufe 4 als Ausweg aus einem festsitzenden Stufe 3

*Nachgetragen nach dem Review von Task 6.* Ist der `usb_lib_task` wirklich tot, bleibt
`port_power_result_` fuer immer auf `PENDING` (`transport_esp32.cpp:1395-1398`), und Stufe 3
ist bis zum Neustart nicht mehr beauftragbar. Das ist bewusst so gebaut — ein Auftrag darf
nicht an einem Task vorbei quittiert werden —, aber es braucht einen Ausweg, und der richtige
Ausweg ist **Stufe 4**, nicht eine weitere Frist in Stufe 3.

Nimm diesen Zustand als eigenen Ausloeser fuer Stufe 4 auf: bleibt Stufe 3 laenger als ihre
eigene Frist auf `PENDING`, ist keine USB-Massnahme mehr moeglich, und nur der Neustart
bleibt. Er faellt damit unter dieselbe Selbstbegrenzung wie die uebrigen Neustarts.

### 7b — Verdrahtung in `eaton-ellipse-eco.yaml`

**Diese Datei liegt im Elternrepo `/home/claude/eaton`, nicht in `esphome-components`.**
Sie bekommt einen eigenen Commit im Elternrepo.

Zu instanziieren: die vier Entities aus Task 3 und der Erholungszaehler aus Task 6.
Halte dich an den Kommentarstil der Datei — jede nicht offensichtliche Entity traegt dort
eine Begruendung, warum sie existiert. Die Begruendung fuer diese lautet: der Ausfall vom
2026-08-23 war nur aus einem Boot-Log zu rekonstruieren, das nach einem Neustart weg ist.

`usb_recovery` bleibt in der YAML **auskommentiert** mit einem Hinweis auf M1–M3.

### 7b-bis — Drei falsche Kommentare aus diesem Zyklus richtigstellen

*Nachgetragen nach dem Review von Task 3 (Ruling des Kontrolleurs).* Alle drei sind in
diesem Zyklus neu entstanden und behaupten eine Tatsache, die nicht stimmt. Ein Kommentar,
der eine falsche Tatsache behauptet, ist schlimmer als keiner — der naechste Leser prueft
sie nach, findet den Widerspruch und haelt danach den Code fuer falsch.

1. `ups_hid.cpp:325` — behauptet, `connected_` werde nirgends auf true gesetzt. Es gibt
   `connected_ = transport_->is_connected();` in `ups_hid.cpp:205`. Richtig ist: die
   Zuweisung laeuft genau einmal, direkt nach `transport_->initialize()`, das **vor** der
   Enumeration zurueckkehrt (`transport_esp32.cpp:129`); `connected_ = true` entsteht im
   Transport erst spaeter aus dem Client-Task (`:978`). `connected_` ist damit ein
   veralteter Altwert, kein ungesetztes Feld. Schreib die Begruendung so um.
2. `transport_esp32.cpp:166-167` — behauptet, `usb_host_lib_info()` nehme keine
   blockierende Sperre. Falsch: es nimmt ueber `usbh_devs_num()` `mux_lock` mit
   `portMAX_DELAY` (`usbh.c:796`). Der Aufruf bleibt richtig — alle Halter dieser Sperre
   machen nur kurze Listenoperationen —, aber die Begruendung muss das sagen, statt eine
   Sperrfreiheit zu behaupten, die es nicht gibt.
3. `ups_hid.cpp:355-356` und gleichlautend `sensor.py:150-151` — „Saegezahn zwischen 0 und
   `update_interval`" trifft nicht zu. Der Publish laeuft **vor** dem Read, im Normalbetrieb
   steht der Wert also als konstante Linie knapp unter 10 s und erreicht nie 0.

### 7c — Dokumentation fortschreiben

- `docs/hid-robustheit.md` bekommt einen kurzen Abschnitt „Stand der Umsetzung" am Ende:
  je Befund aus Abschnitt 4 eine Zeile, ob behoben, offen oder bewusst ausgelassen, mit
  Commit-Kurz-Hash. Die uebrigen Abschnitte bleiben unveraendert — sie sind der
  Untersuchungsstand, nicht der Umsetzungsstand.
- `docs/offene-punkte.md` bekommt die Messungen M1–M3 als naechsten Geraetedurchgang
  eingetragen, im Stil der dortigen Eintraege.
- `components/ups_hid/README.md` beschreibt die neue Option und die neuen Entities.

### Abnahme

- `./build.sh config eaton-ellipse-eco.yaml` und `./build.sh compile eaton-ellipse-eco.yaml`
  laufen durch.
- `./tests/validate_configs.sh` laeuft durch.
- Zwei Commits: einer in `esphome-components`, einer im Elternrepo.

---

## Task 8: Zeitbudget fuer den normalen Lesezyklus

*Nachgetragen nach Task 4 (Ruling des Kontrolleurs). Der Umsetzer von Task 4 hat darauf
hingewiesen, und die Luecke ist echt.*

**Das Problem.** Task 4d hat den **Erkennungspfad** auf 1 s je `update()` begrenzt. Der
**normale Lesepfad** ist weiterhin unbegrenzt: `EatonProtocol::read_data()` setzt 18
`read_hid_report()`-Aufrufe ab, jeder probiert erst FEATURE, dann INPUT, jeder mit
`protocol_timeout` — in `eaton-ellipse-eco.yaml` 15 s. Schlimmstfall 18 × 2 × 15 s = 540 s
auf dem Loop-Task.

Der Task-Watchdog steht auf 5 s mit Panik. Ein Geraet, das Control-Transfers unbeantwortet
laesst, fuehrt also zuverlaessig zum Neustart — das ist die Ausfallart I aus
`docs/hid-robustheit.md`, Abschnitt 2. Heute faengt allein die Report-ID-Sperrliste
(`transport_esp32.cpp:150-159`) die fuenf bekannten haengenden IDs ab; fuer jede andere ID
ist der Weg offen.

`docs/hid-robustheit.md` Abschnitt 5, Stufe 0 nennt „Timeout-Budget trennen", meint dort
aber nur den Erkennungspfad. Diese Luecke ist die Fortsetzung derselben Ueberlegung.

**Was zu tun ist.**

1. **Ein Zeitbudget je `update()`.** `read_data()` bekommt eine Obergrenze fuer den gesamten
   Zyklus — Vorschlag 2500 ms, also die Haelfte des Watchdogfensters, mit Platz fuer den
   Rest des Loops. Vor jedem `read_hid_report()` pruefen, ob das Budget noch reicht; reicht
   es nicht, den Zyklus abbrechen und mit dem zurueckgeben, was bis dahin gelesen wurde.
2. **Der Abbruch ist kein Fehler.** Ein wegen Budget abgebrochener Zyklus, der die
   Pflichtreports aus 4c-bis gelesen hat, gilt als **Erfolg** — sonst loest das Budget
   selbst die Erholungsstufen aus. Fehlen die Pflichtreports, gilt er als Misserfolg, wie
   jeder andere unvollstaendige Zyklus auch.
3. **Reihenfolge nach Wichtigkeit.** Damit ein knappes Budget nicht ausgerechnet die
   Pflichtreports verschluckt, muessen die fuer den Status noetigen Reports **zuerst**
   gelesen werden. Pruef die heutige Reihenfolge in `read_data()` und zieh sie vor, falls
   noetig. Aendere dabei **nichts** an der Auswertung der Reports, nur an der Reihenfolge —
   und pruef, ob eine Auswertung von einer frueheren abhaengt, bevor du umsortierst.
4. **Der einzelne Transfer bleibt bei `protocol_timeout`.** Nicht anfassen: 15 s ist die
   bewusste Einstellung der Zielkonfiguration fuer ein langsames Geraet. Begrenzt wird die
   **Summe**, nicht der einzelne Aufruf.
5. **Sichtbar machen.** Wird ein Zyklus wegen Budget abgebrochen, gehoert das in den
   `usb_state`-Text aus Task 3 (etwa `trunc=1`) und einmal ins Log — sonst ist die
   Ursachensuche beim naechsten Mal wieder blind.

### Zusatz: die Ersterkennung nach dem Booten

*Nachgetragen nach Fix-Runde 2 von Task 4.* Der dortige Umsetzer hat den Factory-Zweig im
laufenden Ausfall gesperrt, weist aber darauf hin, dass die **Ersterkennung nach dem Booten**
weiterhin lange blockieren kann: `EatonProtocol::detect()` arbeitet mit
`get_protocol_timeout()` (15 s) ueber vier Report-IDs und zwei Versuche = bis 120 s, und sie
laeuft nicht in `setup()`, sondern im ersten `update()` (`ups_hid.cpp:37`) — also auf dem
Loop-Task, unter demselben 5-s-Watchdog.

Heute faellt das nicht auf, weil die Ellipse ECO ueber Report `0x06` sofort antwortet. Ein
Geraet, das beim Start stumm ist — genau der Zustand, aus dem dieser ganze Zyklus entstanden
ist —, wuerde die Firmware dagegen in eine Neustartschleife schicken, aus der sie nie
herausfindet.

Begrenz die Ersterkennung mit demselben Budget wie den Lesezyklus. Der kurze Timeout
`timing::USB_CONTROL_TRANSFER_TIMEOUT_MS = 1000` ist auch hier der richtige, nicht
`protocol_timeout`: bei der Erkennung geht es nur um die Frage, ob ueberhaupt jemand
antwortet. Reicht ein Durchgang nicht, darf er ueber mehrere `update()`-Aufrufe laufen —
die Scheibenmaschinerie aus Task 4d gibt es bereits.

**Warum nicht in Task 4:** dort ging es um den Erkennungspfad, der Lesepfad hat andere
Abbruchbedingungen und braucht die Pflichtreport-Logik aus 4c-bis, die Task 4 erst angelegt
hat.

### Zusatz: Wiedereintritt in `initialize()`

*Nachgetragen nach Task 5.* Der dortige Umsetzer hat einen Bestandsdefekt gefunden und
liegengelassen, wie verlangt: `initialize()` haelt `device_mutex_` und kann ueber
`find_and_open_device()` → `handle_new_device()` **dieselbe nicht-rekursive Sperre erneut
nehmen**. Das ist ein Aufhaenger beim Start, wenn binnen der Anlauf-Wartezeit schon ein
Geraet enumeriert ist — auf dem Loop-Task, also mit Watchdog-Panik als Folge.

Bisher faellt es nicht auf, weil beim Start typischerweise noch kein Geraet fertig
enumeriert ist. Es ist damit dieselbe Klasse wie die Ersterkennung oben: harmlos, solange
das Geraet sich normal verhaelt, und toedlich in genau dem Zustand, gegen den dieser Zyklus
gebaut wird.

Loes den Wiedereintritt auf. Die naheliegende Form ist, den gesperrten Abschnitt in
`initialize()` auf das zu beschraenken, was die Sperre wirklich braucht, und
`find_and_open_device()` ausserhalb davon zu rufen — pruef aber selbst, was der Code
hergibt, und begruende deine Wahl. Ein rekursives Mutex ist die schlechtere Antwort: es
verdeckt die Frage, welcher Abschnitt eigentlich geschuetzt gehoert.

### Zusatz: die dritte `_apply_type_defaults()`

*Nachgetragen nach dem Re-Review von Task 7.* Task 7 hat einen latenten Uebersetzungsfehler
in `sensor.py` behoben — eine Vorgabe wurde als roher String am Validator vorbei injiziert,
was zu `set_state_class("measurement")` gefuehrt haette. Er fiel nur deshalb nie auf, weil
keine Konfiguration den betroffenen Typ instanziierte: **unser Bau-Gate faengt so etwas
nicht**, es uebersetzt nur, was auch benutzt wird.

`sensor.py` und `binary_sensor.py` sind seither geschlossen (Vorgaben laufen durch den
Validator der jeweiligen ESPHome-Komponente, plus ein Selbsttest beim Laden). Es gibt aber
eine **dritte** Stelle: `number.py:85-97` injiziert weiterhin roh am Schema vorbei.

Zieh sie auf denselben Stand. Der Selbsttest aus Task 7 ist die Vorlage; wenn er sich auf
alle drei Dateien ausdehnen laesst, ist das die bessere Antwort als eine dritte Kopie.

**Abnahme.** `./build.sh compile eaton-ellipse-eco.yaml` und `./tests/validate_configs.sh`
laufen durch. Im Bericht vorrechnen, dass ein `update()` auf dem **normalen** Lesepfad das
5-s-Watchdogfenster nicht mehr erreichen kann, mit den konkreten Zahlen.
