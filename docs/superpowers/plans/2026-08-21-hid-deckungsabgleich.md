# HID-Deckungsabgleich — Implementierungsplan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Nachweisen und dauerhaft absichern, dass jeder Messwert, den die Eaton Ellipse ECO 1200 per HID anbietet, entweder im NUT-Server und in den ESPHome-Entities ankommt oder mit Begründung als offen markiert ist.

**Architecture:** Der HID-Report-Deskriptor wird einmalig per Wegwerf-Firmware vom Gerät geholt und als Fixture eingecheckt. Ein Werkzeug parst ihn zu einer Usage-Liste; diese Liste wird — um Mapping-Spalten erweitert — zur eingecheckten Deckungstabelle (TSV). Ein gerätefreier Test prüft die Tabelle in beide Richtungen gegen `protocol_eaton.cpp`, `nut_server.cpp`, die Plattformdateien von `ups_hid` und `eaton-ellipse-eco.yaml`.

**Tech Stack:** ESPHome 2026.8.0 / ESP-IDF (C++), Python 3 nur Standardbibliothek, Bash, Docker-Wrapper `build.sh`.

**Spec:** `docs/superpowers/specs/2026-08-21-hid-deckungsabgleich-design.md`

> **Status (2026-08-21, Commit `417f857`):** Tasks 1 bis 4 sind erledigt, Task 5 entfällt.
> Offen: Tasks 6, 7, 8, 8a, 8b, 9 sowie die nachgetragenen 10, 11, 12.
> Der Deckungsprüfer ist rot mit fünf Befunden — das ist der Sollzustand, die Befunde sind die
> Arbeitsliste. Überblick in [`docs/offene-punkte.md`](../../offene-punkte.md).
>
> Task 1 wurde **auf anderem Weg** erledigt: der Deskriptor stammt aus
> `tools/collect-hid-rdesc.sh` am Linux-Rechner, nicht aus `GET_DESCRIPTOR(0x22)` am ESP32.
> Dieser Weg bleibt ungelöst — drei Anläufe, zwei Geräteabstürze, der zweite nicht aufgeklärt.
> **Nicht blind wiederholen**; Einzelheiten in `ARBEITSSTAND.md`.

## Global Constraints

- **Sprache:** Kommentare, Commit-Nachrichten und Dokumentation auf Deutsch, ohne Umlaute in Commit-Betreffzeilen (bestehende Konvention, siehe `git log`).
- **Commit-Präfix:** `feat:` / `fix:` / `docs:` / `test:` — kein `claude: `-Präfix in diesem Repo.
- **Python:** nur Standardbibliothek. Kein PyYAML, kein pytest, keine `requirements.txt`. Grund: die Tests müssen ohne Installationsschritt laufen, und `eaton-ellipse-eco.yaml` enthält `!secret`-Tags, die ein Standard-YAML-Parser ohnehin ablehnt.
- **Tests laufen ohne Gerät, ohne Netz, ohne Docker.** Einzige Ausnahme ist Task 1, der Hardware braucht.
- **Teststil:** ausführbares `tests/<name>_test.sh` mit `set -uo pipefail`, `ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"`, Ausgabe `ok   - …` / `FAIL - …`, Exit 1 bei Fehler. Vorbild: `tests/static_init_no_logging_test.sh`.
- **Komponentenquellen liegen in einem eigenen Git-Repo:** `esphome-components/` ist ein separater Klon auf dem Zweig `fix/platform-guards-and-socket-namespace`. Änderungen dort werden **dort** committet, Änderungen an `eaton/` im Hauptrepo. Nie beides in einem Commit.
- **ESPHome-Version:** 2026.8.0 (Pin in `build.sh`).
- **Nach jedem OTA:** `build_time_str` aus dem Compile-Lauf gegen das Boot-Banner prüfen. `CONFIG_BOOTLOADER_APP_ROLLBACK_ENABLE=y` lässt einen Absturz vor `esp_ota_mark_app_valid_cancel_rollback()` als „OTA successful" erscheinen, während das Gerät auf dem alten Image weiterläuft.

---

## File Structure

| Datei | Verantwortung | Task |
|---|---|---|
| `tests/fixtures/eaton-ellipse-eco.rdesc.hex` | Rohbytes des HID-Report-Deskriptors, Herkunft im Kopfkommentar | 1 |
| `tools/parse-hid-rdesc.py` | HID-Item-Parser: Hexdatei → Usage-Liste. Einmalig, nicht im Testpfad | 2 |
| `tests/parse_hid_rdesc_test.sh` | Prüft den Parser gegen einen synthetischen Deskriptor mit bekanntem Inhalt | 2 |
| `tests/hid_coverage.py` | Der Deckungsprüfer: liest Tabelle + Quellen, meldet Verstöße | 3 |
| `tests/hid_coverage_test.sh` | Hülle: prüft die reale Tabelle gegen das reale Repo | 3 |
| `tests/hid_coverage_selftest.sh` | Prüft den Prüfer gegen synthetische Repos mit bekannten Verstößen | 3 |
| `tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv` | Die Deckungstabelle — das zentrale Artefakt | 4 |
| `docs/nut-variablen-abgleich.md` | Fortschreibung: Deskriptor-Abgleich, Reportgrößen, ausführliche Begründungen | 4, 9 |
| `esphome-components/components/ups_hid/transport_interface.h` | Neue Schnittstellenmethode `get_report_descriptor()` | 1 |
| `esphome-components/components/ups_hid/transport_esp32.{h,cpp}` | Implementierung der Kontrollübertragung | 1 |
| `esphome-components/components/ups_hid/ups_hid.cpp` | Hexdump-Aufruf nach Protokollinitialisierung | 1 |
| `esphome-components/components/ups_hid/protocol_eaton.{h,cpp}` | Reaktivierte/neue Lesezweige | 5, 6 |
| `esphome-components/components/ups_hid/data_power.h` | Neues Feld `output_frequency_nominal` | 6 |
| `esphome-components/components/nut_server/nut_server.cpp` | Whitelist und `get_ups_var()` | 5, 6, 7 |
| `eaton-ellipse-eco.yaml` | Fehlende Entities | 8 |

### Format der Deckungstabelle

Tab-getrennt, sieben Spalten, Kommentarzeilen beginnen mit `#`. Jede Zelle ist entweder ein Wert oder `-` (unbelegt) — **nie leer**, damit ein fehlendes Feld nicht wie ein leerer Wert aussieht.

```
# hid_usage	report_id	ups_hid_field	nut_var	esphome_entity	status	begruendung
UPS.PowerSummary.RemainingCapacity	0x06	battery.level	battery.charge	sensor:battery_level	exportiert	-
UPS.OutletSystem.Outlet.iName	-	-	outlet.desc	-	offen	Outlet-Konzept fehlt im Datenmodell von ups_hid
-	-	-	device.type	-	exportiert	Konstante "ups" in nut_server.cpp
```

Spalten:

1. `hid_usage` — Usage-Pfad in der Schreibweise von NUTs `mge-hid.c`, oder `-` bei abgeleiteten/konstanten Werten
2. `report_id` — Hex mit `0x`-Präfix, oder `-`
3. `ups_hid_field` — Pfad im Datenmodell, z. B. `power.frequency`, oder `-`
4. `nut_var` — NUT-Variablenname, oder `-`
5. `esphome_entity` — `<plattform>:<type>`, z. B. `sensor:battery_level`, oder `-`
6. `status` — genau eines von `exportiert`, `offen`, `ausgelassen`
7. `begruendung` — einzeilig; `-` nur erlaubt bei `status: exportiert`

**Buttons stehen nicht in der Tabelle.** `button.py` kennt kein `type:`, sondern `beeper_action:`/`test_action:`, und Buttons schreiben, statt zu messen — in NUT sind das Instant Commands (`INSTCMD`), keine Variablen. Das ist eine bewusste Präzisierung von Prüfung 3 aus R5 der Spec: geprüft werden `sensor`, `binary_sensor`, `text_sensor` und `number`.

---

## Task 1: Report-Deskriptor vom Gerät holen

Zuerst, weil es der einzige Schritt mit Hardware ist und der einzige, der scheitern kann: antwortet die Ellipse ECO nicht auf `GET_DESCRIPTOR(0x22)`, ändert sich der Rest des Plans.

**Files:**
- Create (Wegwerf-Zweig): —
- Modify: `esphome-components/components/ups_hid/transport_interface.h`
- Modify: `esphome-components/components/ups_hid/transport_esp32.h`
- Modify: `esphome-components/components/ups_hid/transport_esp32.cpp`
- Modify: `esphome-components/components/ups_hid/ups_hid.cpp:222`
- Create: `tests/fixtures/eaton-ellipse-eco.rdesc.hex`

**Interfaces:**
- Produces: `tests/fixtures/eaton-ellipse-eco.rdesc.hex` — Textdatei, `#`-Kommentarzeilen im Kopf, danach Zeilen der Form `0000: 05 84 09 04 A1 01 …` (Offset, Doppelpunkt, Leerzeichen-getrennte Hexbytes). Task 2 und 4 lesen diese Datei.

- [ ] **Step 1: Wegwerf-Zweig anlegen**

```bash
cd /home/claude/eaton/esphome-components
git checkout -b spike/hid-report-descriptor
```

- [ ] **Step 2: Schnittstellenmethode ergänzen**

In `transport_interface.h`, direkt nach dem `get_string_descriptor`-Block: eine **nicht-rein-virtuelle** Methode, damit `transport_simulation.cpp` unverändert bleibt — die Simulation hat keinen Deskriptor herauszugeben.

```cpp
    // HID-Klassen-Deskriptor (Report-Deskriptor, bDescriptorType 0x22).
    // Bewusst nicht rein virtuell: nur der ESP32-Transport kann das liefern,
    // der Simulationstransport hat keinen Deskriptor.
    virtual esp_err_t get_report_descriptor(std::vector<uint8_t> &result) {
        (void) result;
        return ESP_ERR_NOT_SUPPORTED;
    }
```

- [ ] **Step 3: Deklaration im ESP32-Transport**

In `transport_esp32.h` zur öffentlichen Schnittstelle, neben `get_string_descriptor`:

```cpp
    esp_err_t get_report_descriptor(std::vector<uint8_t> &result) override;
```

- [ ] **Step 4: Implementierung**

In `transport_esp32.cpp` unmittelbar hinter `get_string_descriptor()` (endet vor `std::string Esp32UsbTransport::get_last_error()`). Der Aufbau ist bewusst derselbe wie bei `get_string_descriptor` — Control-Pipe, Semaphore, Callback — mit drei Unterschieden: Empfänger ist das Interface statt des Geräts, `wIndex` trägt die Interface-Nummer, und die Länge stammt aus dem HID-Klassen-Deskriptor.

```cpp
namespace {

// Kontext einer laufenden Deskriptor-Abfrage.
//
// WICHTIG: liegt auf dem Heap, nicht auf dem Stack des Aufrufers. Laut
// usb_host.h laeuft der Callback aus usb_host_client_handle_events() -- hier im
// usb_client_task (transport_esp32.cpp:460) -- und kann deshalb *nach* einer
// Zeitueberschreitung des Aufrufers noch feuern. Eine fruehere Fassung hielt
// Kontext und Semaphore auf dem Stack und gab bei Zeitueberschreitung den noch
// laufenden Transfer frei. Ergebnis: assert(urb->hcd_ptr == pipe && ...) in
// hcd_urb_dequeue() (hcd_dwc.c:2661) schlug fehl, das Geraet startete neu und
// der Bootloader rollte still zurueck.
//
// Eigentumsregel: genau eine Seite raeumt auf. Wer das ist, wird unter
// `lock` entschieden -- der Aufrufer, wenn der Callback rechtzeitig fertig war,
// sonst der Callback selbst.
struct RdescRequest {
    SemaphoreHandle_t sem{nullptr};
    esp_err_t result{ESP_ERR_TIMEOUT};
    usb_transfer_status_t status{USB_TRANSFER_STATUS_ERROR};
    size_t actual_bytes{0};
    bool completed{false};
    bool abandoned{false};
    portMUX_TYPE lock = portMUX_INITIALIZER_UNLOCKED;
};

void rdesc_transfer_callback(usb_transfer_t *t) {
    auto *req = static_cast<RdescRequest *>(t->context);

    bool abandoned;
    taskENTER_CRITICAL(&req->lock);
    req->status = t->status;
    req->result = (t->status == USB_TRANSFER_STATUS_COMPLETED) ? ESP_OK : ESP_FAIL;
    req->actual_bytes = t->actual_num_bytes;
    req->completed = true;
    abandoned = req->abandoned;
    taskEXIT_CRITICAL(&req->lock);

    if (abandoned) {
        // Der Aufrufer ist laengst zurueck und hat nichts freigegeben.
        // Wir besitzen Transfer, Semaphore und Kontext und raeumen selbst auf.
        //
        // Diese Zeile ist der eigentliche Diagnosewert: sie sagt, ob der Transfer
        // spaeter doch noch fertig wurde (status=0) oder abgelehnt (status=4 STALL).
        // Ohne sie endet der Timeout-Pfad ohne jede Aussage ueber die Ursache.
        ESP_LOGW(ESP32_USB_TAG,
                 "GET_DESCRIPTOR(0x22) late completion after abandon: usb_transfer_status=%d, %zu bytes",
                 (int) t->status, (size_t) t->actual_num_bytes);
        vSemaphoreDelete(req->sem);
        usb_host_transfer_free(t);
        delete req;
        return;
    }
    xSemaphoreGive(req->sem);
}

}  // namespace

esp_err_t Esp32UsbTransport::get_report_descriptor(std::vector<uint8_t> &result) {
    result.clear();

    if (!device_.dev_hdl) {
        set_last_error("USB device not ready");
        return ESP_ERR_INVALID_STATE;
    }

    // Laenge des Report-Deskriptors steht im HID-Klassen-Deskriptor (0x21),
    // der im Config-Deskriptor direkt hinter dem Interface-Deskriptor liegt.
    const usb_config_desc_t *config_desc;
    esp_err_t ret = usb_host_get_active_config_descriptor(device_.dev_hdl, &config_desc);
    if (ret != ESP_OK) {
        set_last_error("Failed to get config descriptor");
        return ret;
    }

    int offset = 0;
    const usb_intf_desc_t *intf_desc =
        usb_parse_interface_descriptor(config_desc, device_.interface_num, 0, &offset);
    if (!intf_desc) {
        set_last_error("Interface descriptor not found");
        return ESP_ERR_NOT_FOUND;
    }

    int hid_offset = offset;
    const usb_standard_desc_t *hid_desc = usb_parse_next_descriptor_of_type(
        (const usb_standard_desc_t *) intf_desc, config_desc->wTotalLength, 0x21, &hid_offset);
    if (!hid_desc || hid_desc->bLength < 9) {
        set_last_error("HID class descriptor not found");
        return ESP_ERR_NOT_FOUND;
    }

    // bLength(0) bDescriptorType(1) bcdHID(2..3) bCountryCode(4)
    // bNumDescriptors(5) bDescriptorType(6) wDescriptorLength(7..8)
    const uint8_t *hid = (const uint8_t *) hid_desc;
    if (hid[6] != 0x22) {
        set_last_error("First subordinate HID descriptor is not a report descriptor");
        return ESP_ERR_NOT_FOUND;
    }
    const uint16_t report_len = hid[7] | (hid[8] << 8);
    if (report_len == 0 || report_len > 2048) {
        set_last_error("Implausible report descriptor length");
        return ESP_ERR_INVALID_SIZE;
    }

    ESP_LOGI(ESP32_USB_TAG, "HID report descriptor announced as %u bytes on interface %u",
             report_len, device_.interface_num);

    // Datenstufe auf ganze Pakete aufrunden. hcd_dwc.c:2117 programmiert die
    // Datenstufe mit num_bytes - 8 und merkt ausdruecklich an, dass mehr Bytes
    // noetig sein koennen als wLength: der DWC-Kern uebertraegt in ganzen
    // MPS-Paketen. 909 Byte sind kein Vielfaches von 64.
    usb_device_info_t dev_info;
    uint16_t mps0 = 64;
    if (usb_host_device_info(device_.dev_hdl, &dev_info) == ESP_OK && dev_info.bMaxPacketSize0 > 0) {
        mps0 = dev_info.bMaxPacketSize0;
    }
    const size_t data_stage = ((report_len + mps0 - 1) / mps0) * mps0;
    ESP_LOGI(ESP32_USB_TAG, "Data stage padded from %u to %zu bytes (MPS0=%u)",
             report_len, data_stage, mps0);

    usb_transfer_t *transfer = nullptr;
    size_t transfer_size = sizeof(usb_setup_packet_t) + data_stage;
    ret = usb_host_transfer_alloc(transfer_size, 0, &transfer);
    if (ret != ESP_OK) {
        set_last_error("Failed to allocate report descriptor transfer: " + std::string(esp_err_to_name(ret)));
        return ret;
    }

    auto *req = new RdescRequest();
    req->sem = xSemaphoreCreateBinary();
    if (!req->sem) {
        usb_host_transfer_free(transfer);
        delete req;
        return ESP_ERR_NO_MEM;
    }

    transfer->device_handle = device_.dev_hdl;
    transfer->bEndpointAddress = 0;  // Control endpoint
    transfer->num_bytes = transfer_size;
    transfer->timeout_ms = timing::USB_CONTROL_TRANSFER_TIMEOUT_MS;
    transfer->context = req;
    transfer->callback = rdesc_transfer_callback;

    usb_setup_packet_t *setup = (usb_setup_packet_t *) transfer->data_buffer;
    setup->bmRequestType = USB_BM_REQUEST_TYPE_DIR_IN |
                           USB_BM_REQUEST_TYPE_TYPE_STANDARD |
                           USB_BM_REQUEST_TYPE_RECIP_INTERFACE;
    setup->bRequest = USB_B_REQUEST_GET_DESCRIPTOR;
    setup->wValue = (0x22 << 8) | 0;
    setup->wIndex = device_.interface_num;
    setup->wLength = report_len;

    ret = usb_host_transfer_submit_control(device_.client_hdl, transfer);
    if (ret != ESP_OK) {
        // Nicht in Flug -- der Aufrufer raeumt auf.
        set_last_error("Failed to submit report descriptor request: " + std::string(esp_err_to_name(ret)));
        ESP_LOGE(ESP32_USB_TAG, "GET_DESCRIPTOR(0x22) submit failed: %s", esp_err_to_name(ret));
        vSemaphoreDelete(req->sem);
        usb_host_transfer_free(transfer);
        delete req;
        return ret;
    }

    // 5 s statt der ueblichen 1 s: nur fuer diese Diagnose. Wenn das Geraet
    // ueberhaupt antwortet, soll die Wartezeit nicht der Grund sein, warum wir
    // es nicht sehen.
    const uint32_t kRdescWaitMs = 5000;
    const bool signalled = xSemaphoreTake(req->sem, pdMS_TO_TICKS(kRdescWaitMs)) == pdTRUE;

    bool caller_owns;
    taskENTER_CRITICAL(&req->lock);
    if (!signalled && !req->completed) {
        req->abandoned = true;   // ab hier gehoert alles dem Callback
        caller_owns = false;
    } else {
        caller_owns = true;
    }
    taskEXIT_CRITICAL(&req->lock);

    if (!caller_owns) {
        // Den laufenden Transfer NICHT freigeben. Genau das hat zuvor
        // hcd_urb_dequeue() zum Absturz gebracht.
        set_last_error("Report descriptor request timeout");
        ESP_LOGE(ESP32_USB_TAG,
                 "GET_DESCRIPTOR(0x22) timed out after %u ms; transfer abandoned to callback",
                 (unsigned) kRdescWaitMs);
        return ESP_ERR_TIMEOUT;
    }

    ret = req->result;
    const usb_transfer_status_t status = req->status;
    const size_t actual = req->actual_bytes;

    if (ret == ESP_OK && actual > sizeof(usb_setup_packet_t)) {
        const uint8_t *data = transfer->data_buffer + sizeof(usb_setup_packet_t);
        result.assign(data, data + (actual - sizeof(usb_setup_packet_t)));
    } else {
        // Der Transferstatus ist die eigentliche Diagnose: STALL heisst, das
        // Geraet lehnt GET_DESCRIPTOR(0x22) am Interface ab.
        ESP_LOGE(ESP32_USB_TAG, "GET_DESCRIPTOR(0x22) failed: usb_transfer_status=%d, %zu bytes",
                 (int) status, actual);
        set_last_error("Report descriptor request returned no data");
        ret = (ret == ESP_OK) ? ESP_FAIL : ret;
    }

    vSemaphoreDelete(req->sem);
    usb_host_transfer_free(transfer);
    delete req;
    return ret;
}
```

- [ ] **Step 5: Hexdump nach der Protokollinitialisierung**

In `ups_hid.cpp`, in `detect_protocol()` direkt nach dem Log `"Protocol initialized: %s"` (Zeile 222) und **vor** dem `data_mutex_`-Block. Nicht in `dump_config()` — das läuft, bevor das USB-Gerät sicher angemeldet ist.

```cpp
  // WEGWERF-DIAGNOSE (Zweig spike/hid-report-descriptor): Report-Deskriptor
  // einmalig als Hexdump ausgeben, um die Grundwahrheit fuer den
  // Deckungsabgleich zu erheben. Gehoert nicht in den Arbeitszweig.
  {
    std::vector<uint8_t> rdesc;
    esp_err_t rdesc_ret = transport_->get_report_descriptor(rdesc);
    if (rdesc_ret == ESP_OK) {
      ESP_LOGI(TAG, "HID report descriptor: %zu bytes", rdesc.size());
      for (size_t i = 0; i < rdesc.size(); i += 16) {
        char line[64];
        int n = 0;
        for (size_t j = i; j < i + 16 && j < rdesc.size(); j++) {
          n += snprintf(line + n, sizeof(line) - n, "%02X ", rdesc[j]);
        }
        ESP_LOGI(TAG, "RDESC %04X: %s", (unsigned) i, line);
      }
    } else {
      ESP_LOGE(TAG, "HID report descriptor unavailable: %s", esp_err_to_name(rdesc_ret));
    }
  }
```

Falls `#include <vector>` in `ups_hid.cpp` fehlt, ergänzen.

- [ ] **Step 6: Konfiguration validieren**

Run: `./tests/validate_configs.sh`
Expected: `ok   - nut-ups-hid.yaml validiert` und `ok   - eaton-ellipse-eco.yaml validiert`

- [ ] **Step 7: Bauen und flashen**

Run: `./build.sh compile eaton-ellipse-eco.yaml` — die Zeile `INFO Build Info: … build_time_str=<zeit>` notieren.
Dann: `./build.sh upload eaton-ellipse-eco.yaml`

- [ ] **Step 8: Rollback-Gegenprüfung**

Run: `./build.sh logs eaton-ellipse-eco.yaml`
Expected: Das Boot-Banner `[I][app:151]: ESPHome version 2026.8.0 compiled on <zeit>` nennt **dieselbe** Zeit wie `build_time_str` aus Step 7.

Stimmen sie nicht überein, hat der Bootloader still auf das alte Image zurückgerollt. Dann nicht weitermachen — Ursache suchen, nicht erneut flashen.

- [ ] **Step 9: Deskriptor abgreifen**

Aus derselben Logsitzung die Zeilen `HID report descriptor: N bytes` und alle `RDESC ….` Zeilen sichern.

**Wenn stattdessen ein Fehler erscheint:** die genaue Zeile sichern und melden, dann abbrechen. Drei Ausgaben sind zu unterscheiden, sie sagen Verschiedenes:

| Ausgabe | Bedeutung |
|---|---|
| `GET_DESCRIPTOR(0x22) submit failed: …` | Die Anfrage ging gar nicht erst raus — Zustandsproblem im Host-Stack |
| `GET_DESCRIPTOR(0x22) failed: usb_transfer_status=N` | Das Gerät hat geantwortet, aber nicht wie erhofft. Werte aus `usb_types_stack.h`: `0`=COMPLETED, `1`=ERROR, `2`=TIMED_OUT, `3`=CANCELED, **`4`=STALL**, `5`=OVERFLOW, `6`=SKIPPED, `7`=NO_DEVICE. `4` heißt: die USV lehnt GET_DESCRIPTOR(0x22) am Interface ab |
| `GET_DESCRIPTOR(0x22) timed out after 1000 ms` | Keine Antwort binnen einer Sekunde |

Der Rückfall (USV kurz an einen Linux-Host, `/sys/kernel/debug/hid/*/rdesc`) ist laut Spec eine neue Entscheidung, keine automatische Fortsetzung.

- [ ] **Step 10: Fixture anlegen**

`tests/fixtures/eaton-ellipse-eco.rdesc.hex` — Kopfkommentar mit Herkunft, dann die Hexzeilen ohne den Logpräfix:

```
# HID-Report-Deskriptor der Eaton Ellipse ECO 1200 (VID 0x0463, PID 0xffff).
# Erhoben am <datum> vom Waveshare ESP32-S3-ETH, Firmware build_time_str <zeit>,
# ueber GET_DESCRIPTOR(0x22) am HID-Interface. Zweig spike/hid-report-descriptor.
# Format: <offset>: <hexbytes>
0000: 05 84 09 04 A1 01 ...
```

- [ ] **Step 11: Plausibilität prüfen**

Run:
```bash
python3 -c "
import sys,re
b=[]
for l in open('tests/fixtures/eaton-ellipse-eco.rdesc.hex'):
    l=l.strip()
    if not l or l.startswith('#'): continue
    b += [int(x,16) for x in l.split(':',1)[1].split()]
print(len(b),'bytes, first item 0x%02X, last byte 0x%02X'%(b[0],b[-1]))
"
```
Expected: Die Byteanzahl entspricht der geloggten Zahl, das erste Item ist `0x05` (Usage Page) und das letzte Byte `0xC0` (End Collection).

- [ ] **Step 11b: Upstream-Befund festhalten**

`Esp32UsbTransport::get_string_descriptor()` (`transport_esp32.cpp:300`) hat denselben Eigentumsfehler: Kontext und Semaphore liegen auf dem Stack, und bei Zeitüberschreitung gibt die Funktion den noch laufenden Transfer frei. Dort löst es nur deshalb nie aus, weil String-Deskriptoren klein sind und sofort beantwortet werden.

In `ARBEITSSTAND.md` unter den Upstream-Kandidaten ergänzen — mit dem Beleg aus dieser Fehlersuche (`assert` in `hcd_urb_dequeue`, `hcd_dwc.c:2661`). Nicht hier mitfixen: das ist eine eigene Änderung an Bestandscode und gehört in einen eigenen Commit mit eigenem Test.

- [ ] **Step 12: Fixture committen**

```bash
cd /home/claude/eaton
git add tests/fixtures/eaton-ellipse-eco.rdesc.hex
git commit -m "test: hid-report-deskriptor der ellipse eco als fixture

Grundwahrheit fuer den Deckungsabgleich, erhoben ueber GET_DESCRIPTOR(0x22)
auf dem Wegwerf-Zweig spike/hid-report-descriptor in esphome-components."
```

- [ ] **Step 13: Wegwerf-Zweig sichern und verlassen**

```bash
cd /home/claude/eaton/esphome-components
git add -A && git commit -m "spike: report-deskriptor per GET_DESCRIPTOR(0x22) auslesen

Wegwerf-Stand zur einmaligen Erhebung. Nicht fuer den Arbeitszweig gedacht;
bleibt als Zweig fuer einen spaeteren Upstream-PR erhalten."
git checkout fix/platform-guards-and-socket-namespace
```

- [ ] **Step 14: Alten Firmwarestand wiederherstellen**

Run: `cd /home/claude/eaton && ./build.sh run eaton-ellipse-eco.yaml`
Expected: Boot-Banner und `build_time_str` stimmen überein; `upsc eaton@192.168.4.187` liefert wieder die 25 Variablen. Damit läuft auf dem Gerät kein Wegwerf-Image mehr.

---

## Task 2: Parser für den Report-Deskriptor

**Files:**
- Create: `tools/parse-hid-rdesc.py`
- Create: `tests/parse_hid_rdesc_test.sh`

**Interfaces:**
- Consumes: das Hexformat aus Task 1.
- Produces:
  - `read_hex(path: str) -> bytes`
  - `parse(data: bytes) -> list[Usage]` mit `Usage = namedtuple("Usage", "report_id report_type path bit_size bit_offset logical_min logical_max unit unit_exponent")`; `report_type` ∈ `{"input", "output", "feature"}`, `path` z. B. `UPS.PowerSummary.RemainingCapacity`.
  - `usage_name(page: int, usage: int) -> str` — Name aus der Tabelle, sonst `0xPP:0xUU`.
  - CLI: `python3 tools/parse-hid-rdesc.py <hexdatei> [--format report|tsv]`. `report` schreibt eine ausgerichtete Textliste, `tsv` das Tabellenskelett für Task 4 (Spalten 1–2 gefüllt, 3–5 auf `-`, 6 auf `offen`, 7 auf den Platzhalter `noch nicht zugeordnet`).

  Spalte 7 darf hier **nicht** `-` sein: Prüfung 1 des Deckungsprüfers aus Task 3 verlangt eine nichtleere `begruendung`, sobald `status` nicht `exportiert` ist. Ein Skelett mit `-` in Spalte 7 wäre schon beim Erzeugen rot.

- [ ] **Step 1: Den fehlschlagenden Test schreiben**

`tests/parse_hid_rdesc_test.sh`. Der synthetische Deskriptor ist von Hand konstruiert und sein Inhalt bekannt:

```
05 84        Usage Page (Power Device)
09 04        Usage (UPS)
A1 01        Collection (Application)
  85 06        Report ID (6)
  05 85        Usage Page (Battery System)
  09 66        Usage (RemainingCapacity)
  75 08        Report Size (8)
  95 01        Report Count (1)
  15 00        Logical Minimum (0)
  26 FF 00     Logical Maximum (255)
  B1 02        Feature (Data,Var,Abs)
  09 68        Usage (RunTimeToEmpty)
  75 20        Report Size (32)
  B1 02        Feature (Data,Var,Abs)
C0           End Collection
```

```bash
#!/usr/bin/env bash
# Prueft tools/parse-hid-rdesc.py gegen einen von Hand konstruierten
# HID-Report-Deskriptor mit bekanntem Inhalt.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TOOL="${ROOT}/tools/parse-hid-rdesc.py"

if [[ ! -f "$TOOL" ]]; then
  echo "FAIL - Werkzeug fehlt: ${TOOL}"
  exit 1
fi

python3 - "$TOOL" <<'PY'
import importlib.util, pathlib, sys, tempfile

spec = importlib.util.spec_from_file_location("rdesc", sys.argv[1])
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)

failures = 0
def check(name, got, want):
    global failures
    if got == want:
        print(f"ok   - {name}")
    else:
        print(f"FAIL - {name}: {got!r} statt {want!r}")
        failures += 1

SYNTH = bytes([
    0x05, 0x84,              # Usage Page (Power Device)
    0x09, 0x04,              # Usage (UPS)
    0xA1, 0x01,              # Collection (Application)
    0x85, 0x06,              #   Report ID (6)
    0x05, 0x85,              #   Usage Page (Battery System)
    0x09, 0x66,              #   Usage (RemainingCapacity)
    0x75, 0x08,              #   Report Size (8)
    0x95, 0x01,              #   Report Count (1)
    0x15, 0x00,              #   Logical Minimum (0)
    0x26, 0xFF, 0x00,        #   Logical Maximum (255)
    0xB1, 0x02,              #   Feature (Data,Var,Abs)
    0x09, 0x68,              #   Usage (RunTimeToEmpty)
    0x75, 0x20,              #   Report Size (32)
    0xB1, 0x02,              #   Feature (Data,Var,Abs)
    0xC0,                    # End Collection
])

usages = mod.parse(SYNTH)
check("zwei Usages erkannt", len(usages), 2)

if len(usages) == 2:
    a, b = usages
    check("a.report_id", a.report_id, 6)
    check("a.report_type", a.report_type, "feature")
    check("a.path", a.path, "UPS.RemainingCapacity")
    check("a.bit_size", a.bit_size, 8)
    check("a.bit_offset", a.bit_offset, 0)
    check("a.logical_max", a.logical_max, 255)
    check("b.path", b.path, "UPS.RunTimeToEmpty")
    check("b.bit_size", b.bit_size, 32)
    check("b.bit_offset", b.bit_offset, 8)

# Verschachtelte Collections: der aeusserste Name muss im Pfad bleiben.
# UPS (Application) -> PowerSummary (Logical) -> RemainingCapacity
NESTED = bytes([
    0x05, 0x84,              # Usage Page (Power Device)
    0x09, 0x04,              # Usage (UPS)
    0xA1, 0x01,              # Collection (Application)
    0x09, 0x24,              #   Usage (PowerSummary)
    0xA1, 0x02,              #   Collection (Logical)
    0x85, 0x06,              #     Report ID (6)
    0x05, 0x85,              #     Usage Page (Battery System)
    0x09, 0x66,              #     Usage (RemainingCapacity)
    0x75, 0x08,              #     Report Size (8)
    0x95, 0x01,              #     Report Count (1)
    0xB1, 0x02,              #     Feature (Data,Var,Abs)
    0xC0,                    #   End Collection
    0xC0,                    # End Collection
])

nested = mod.parse(NESTED)
check("verschachtelt: eine Usage", len(nested), 1)
if nested:
    check("verschachtelt: voller Pfad", nested[0].path, "UPS.PowerSummary.RemainingCapacity")
    check("verschachtelt: report_id", nested[0].report_id, 6)

# Constant-Feld MIT Usage wird trotzdem ausgegeben. Hersteller markieren
# lesbare Felder in HID-PDC-Deskriptoren routinemaessig als Constant (Beleg:
# Offset 0x362 im echten Deskriptor der Ellipse ECO, "09 66" gefolgt von
# "81 83" -- genau das kommt live als battery.charge an). Das Constant-Bit
# allein darf ein Feld also nicht aus der Ausgabe werfen.
CONST_WITH_USAGE = bytes([
    0x05, 0x84,              # Usage Page (Power Device)
    0x09, 0x04,              # Usage (UPS)
    0xA1, 0x01,              # Collection (Application)
    0x85, 0x07,              #   Report ID (7)
    0x05, 0x85,              #   Usage Page (Battery System)
    0x09, 0x66,              #   Usage (RemainingCapacity)
    0x75, 0x08,              #   Report Size (8)
    0x95, 0x01,              #   Report Count (1)
    0x15, 0x00,              #   Logical Minimum (0)
    0x26, 0xFF, 0x00,        #   Logical Maximum (255)
    0xB1, 0x83,              #   Feature (Constant,Variable,Volatile)
    0xC0,                    # End Collection
])

const_with_usage = mod.parse(CONST_WITH_USAGE)
check("constant mit usage: eine Usage", len(const_with_usage), 1)
if const_with_usage:
    c = const_with_usage[0]
    check("constant mit usage: path", c.path, "UPS.RemainingCapacity")
    check("constant mit usage: report_id", c.report_id, 7)
    check("constant mit usage: report_type", c.report_type, "feature")
    check("constant mit usage: bit_size", c.bit_size, 8)
    check("constant mit usage: bit_offset", c.bit_offset, 0)

# Padding OHNE Usage wird uebersprungen -- und zwar so, dass der Bitoffset
# des naechsten Feldes das uebersprungene Padding trotzdem mitzaehlt. Ein
# Feld ohne vorangehendes Usage-Item (hier das zweite Feature, 8 Bit) ist
# echtes Padding: erstes Feld 8 Bit (Offset 0), Padding 8 Bit, drittes Feld
# beginnt deshalb bei Offset 16 statt 8.
PADDING = bytes([
    0x05, 0x84,              # Usage Page (Power Device)
    0x09, 0x04,              # Usage (UPS)
    0xA1, 0x01,              # Collection (Application)
    0x85, 0x08,              #   Report ID (8)
    0x05, 0x85,              #   Usage Page (Battery System)
    0x09, 0x66,              #   Usage (RemainingCapacity)
    0x75, 0x08,              #   Report Size (8)
    0x95, 0x01,              #   Report Count (1)
    0xB1, 0x02,              #   Feature (Data,Var,Abs)
    0x75, 0x08,              #   Report Size (8)      -- Padding, kein Usage davor
    0x95, 0x01,              #   Report Count (1)
    0xB1, 0x01,              #   Feature (Constant)
    0x09, 0x68,              #   Usage (RunTimeToEmpty)
    0x75, 0x10,              #   Report Size (16)
    0xB1, 0x02,              #   Feature (Data,Var,Abs)
    0xC0,                    # End Collection
])

padding = mod.parse(PADDING)
check("padding: zwei Usages", len(padding), 2)
if len(padding) == 2:
    p, q = padding
    check("padding: p.path", p.path, "UPS.RemainingCapacity")
    check("padding: p.bit_offset", p.bit_offset, 0)
    check("padding: q.path", q.path, "UPS.RunTimeToEmpty")
    check("padding: q.bit_size", q.bit_size, 16)
    check("padding: q.bit_offset (Padding mitgezaehlt)", q.bit_offset, 16)

# Zwei gleichnamige Collections auf derselben Ebene, je eine Usage darin --
# muessen einen Instanzindex bekommen (NUT-Schreibweise, siehe mge-hid.c:
# "UPS.OutletSystem.Outlet.[2].OutletID"). Herleitung von Hand, nicht aus der
# Ausgabe des Werkzeugs abgeschrieben: zwei "Outlet"-Collections (Power Device
# Page 0x20) direkt unter "UPS", jede mit einer "OutletID"-Usage (0x21) und
# Report-ID 6 -- erwartet werden die Pfade "UPS.Outlet.[1].OutletID" und
# "UPS.Outlet.[2].OutletID".
REPEATED_SIBLINGS = bytes([
    0x05, 0x84,              # Usage Page (Power Device)
    0x09, 0x04,              # Usage (UPS)
    0xA1, 0x01,              # Collection (Application)
    0x85, 0x06,              #   Report ID (6)
    0x09, 0x20,              #   Usage (Outlet)               -- erste Instanz
    0xA1, 0x00,              #   Collection (Physical)
    0x09, 0x21,              #     Usage (OutletID)
    0x75, 0x08,              #     Report Size (8)
    0x95, 0x01,              #     Report Count (1)
    0xB1, 0x02,              #     Feature (Data,Var,Abs)
    0xC0,                    #   End Collection
    0x09, 0x20,              #   Usage (Outlet)               -- zweite Instanz
    0xA1, 0x00,              #   Collection (Physical)
    0x09, 0x21,              #     Usage (OutletID)
    0x75, 0x08,              #     Report Size (8)
    0x95, 0x01,              #     Report Count (1)
    0xB1, 0x02,              #     Feature (Data,Var,Abs)
    0xC0,                    #   End Collection
    0xC0,                    # End Collection
])

repeated = mod.parse(REPEATED_SIBLINGS)
check("wiederholte collections: zwei Usages", len(repeated), 2)
if len(repeated) == 2:
    r1, r2 = repeated
    check("wiederholte collections: erste instanz", r1.path, "UPS.Outlet.[1].OutletID")
    check("wiederholte collections: zweite instanz", r2.path, "UPS.Outlet.[2].OutletID")

# Nicht wiederholte, aber verschachtelte Collections bleiben ohne Index --
# dieselbe NESTED-Struktur wie oben, nur zur Klarheit hier erneut als
# Gegenprobe: "PowerSummary" kommt nur einmal vor.
check("nicht wiederholt: kein index im pfad", nested[0].path, "UPS.PowerSummary.RemainingCapacity")

# Unbekannte Usage faellt auf Hexdarstellung zurueck, statt zu raten.
check("unbekannte Usage", mod.usage_name(0x84, 0x7E), "0x84:0x7E")
check("bekannte Usage", mod.usage_name(0x84, 0x35), "PercentLoad")

# Eaton/MGE-Vendor-Page (0xFFFF) und der nachgetragene Battery-System-Eintrag.
check("vendor page: ECOControl", mod.usage_name(0xFFFF, 0x85), "ECOControl")
check("battery system: ACPresent", mod.usage_name(0x85, 0xD0), "ACPresent")
# Unbelegte Vendor-Usage bleibt Hexdarstellung -- der Rueckfall gilt auch fuer
# die neue Tabelle, sonst koennte spaeter jemand unbemerkt einen Namen raten.
check("vendor page: unbekannt", mod.usage_name(0xFFFF, 0x03), "0xFFFF:0x03")

# Hexdatei einlesen: Kommentare und Offsets werden ignoriert.
with tempfile.NamedTemporaryFile("w", suffix=".hex", delete=False) as fh:
    fh.write("# Kommentar\n\n0000: 05 84 09 04\n0004: A1 01 C0\n")
    tmp = fh.name
check("read_hex", mod.read_hex(tmp), bytes([0x05, 0x84, 0x09, 0x04, 0xA1, 0x01, 0xC0]))
pathlib.Path(tmp).unlink()

if failures:
    print(f"\n{failures} Fehler.")
    sys.exit(1)
print("\nok   - Parser verhaelt sich wie erwartet")
PY
```

```bash
chmod +x tests/parse_hid_rdesc_test.sh
```

- [ ] **Step 2: Test laufen lassen, Fehlschlag bestätigen**

Run: `./tests/parse_hid_rdesc_test.sh`
Expected: FAIL mit `FAIL - Werkzeug fehlt: /home/claude/eaton/tools/parse-hid-rdesc.py`

- [ ] **Step 3: Parser implementieren**

`tools/parse-hid-rdesc.py`:

```python
#!/usr/bin/env python3
"""Parst einen HID-Report-Deskriptor zu einer Usage-Liste.

Grundwahrheit fuer den Deckungsabgleich (siehe
docs/superpowers/specs/2026-08-21-hid-deckungsabgleich-design.md).

Laeuft einmalig von Hand, nicht im Testpfad -- das geprueft eingecheckte
Ergebnis ist tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv.

    python3 tools/parse-hid-rdesc.py tests/fixtures/eaton-ellipse-eco.rdesc.hex
    python3 tools/parse-hid-rdesc.py <hexdatei> --format tsv
"""
import argparse
from collections import Counter, namedtuple

Usage = namedtuple(
    "Usage",
    "report_id report_type path bit_size bit_offset logical_min logical_max unit unit_exponent",
)

# HID Power Device Page (0x84) und Battery System Page (0x85), HID PDC 1.0.
# Bewusst nur die gesicherten Eintraege -- unbekannte Usages erscheinen als
# "0xPP:0xUU" statt geraten zu werden. Taucht so ein Eintrag im Deskriptor der
# Ellipse ECO auf, wird sein Name aus der Spezifikation hier nachgetragen.
POWER_DEVICE_PAGE = {
    0x01: "iName", 0x02: "PresentStatus", 0x03: "ChangedStatus", 0x04: "UPS",
    0x05: "PowerSupply",
    0x10: "BatterySystem", 0x11: "BatterySystemID", 0x12: "Battery", 0x13: "BatteryID",
    0x14: "Charger", 0x15: "ChargerID", 0x16: "PowerConverter", 0x17: "PowerConverterID",
    0x18: "OutletSystem", 0x19: "OutletSystemID", 0x1A: "Input", 0x1B: "InputID",
    0x1C: "Output", 0x1D: "OutputID", 0x1E: "Flow", 0x1F: "FlowID",
    0x20: "Outlet", 0x21: "OutletID", 0x22: "Gang", 0x23: "GangID",
    0x24: "PowerSummary", 0x25: "PowerSummaryID",
    0x30: "Voltage", 0x31: "Current", 0x32: "Frequency", 0x33: "ApparentPower",
    0x34: "ActivePower", 0x35: "PercentLoad", 0x36: "Temperature", 0x37: "Humidity",
    0x38: "BadCount",
    0x40: "ConfigVoltage", 0x41: "ConfigCurrent", 0x42: "ConfigFrequency",
    0x43: "ConfigApparentPower", 0x44: "ConfigActivePower", 0x45: "ConfigPercentLoad",
    0x46: "ConfigTemperature", 0x47: "ConfigHumidity",
    0x50: "SwitchOnControl", 0x51: "SwitchOffControl", 0x52: "ToggleControl",
    0x53: "LowVoltageTransfer", 0x54: "HighVoltageTransfer", 0x55: "DelayBeforeReboot",
    0x56: "DelayBeforeStartup", 0x57: "DelayBeforeShutdown", 0x58: "Test",
    0x59: "ModuleReset", 0x5A: "AudibleAlarmControl",
    0x60: "Present", 0x61: "Good", 0x62: "InternalFailure", 0x63: "VoltageOutOfRange",
    0x64: "FrequencyOutOfRange", 0x65: "Overload", 0x66: "OverCharged",
    0x67: "OverTemperature", 0x68: "ShutdownRequested", 0x69: "ShutdownImminent",
    0x6B: "SwitchOnOff", 0x6C: "Switchable", 0x6D: "Used", 0x6E: "Boost", 0x6F: "Buck",
    0x70: "Initialized", 0x71: "Tested", 0x72: "AwaitingPower", 0x73: "CommunicationLost",
    0xFD: "iManufacturer", 0xFE: "iProduct", 0xFF: "iSerialNumber",
}

BATTERY_SYSTEM_PAGE = {
    0x29: "RemainingCapacityLimit", 0x2A: "RemainingTimeLimit", 0x2C: "CapacityMode",
    0x40: "TerminateCharge", 0x41: "TerminateDischarge",
    0x42: "BelowRemainingCapacityLimit", 0x43: "RemainingTimeLimitExpired",
    0x44: "Charging", 0x45: "Discharging", 0x46: "FullyCharged", 0x47: "FullyDischarged",
    0x48: "ConditioningFlag", 0x4B: "NeedReplacement",
    0x61: "AtRateTimeToEmpty", 0x63: "Maxerror", 0x64: "RelativeStateOfCharge",
    0x65: "AbsoluteStateOfCharge", 0x66: "RemainingCapacity",
    0x67: "FullChargeCapacity", 0x68: "RunTimeToEmpty", 0x6B: "CycleCount",
    0x83: "DesignCapacity", 0x85: "ManufacturerDate", 0x86: "SerialNumber",
    0x87: "iManufacturerName", 0x88: "iDeviceName", 0x89: "iDeviceChemistry",
    0x8B: "Rechargeable", 0x8C: "WarningCapacityLimit",
    0x8D: "CapacityGranularity1", 0x8E: "CapacityGranularity2", 0x8F: "iOEMInformation",
    0xC0: "InhibitCharge", 0xC1: "EnablePolling", 0xC2: "ResetToZero",
    # Beleg: esphome-components/components/ups_hid/protocol_eaton.cpp:416 --
    # aus einem echten NUT-Debuglog uebernommener Pfad
    # "UPS.PowerSummary.PresentStatus.ACPresent, ReportID: 0x01, Offset: 0,
    # Size: 1". Der Parser hier findet exakt dieselbe Stelle.
    0xD0: "ACPresent",
}

# Eaton/MGE-eigene Usage-Page (der Deskriptor setzt sie per "06 FF FF").
# Namen aus NUTs eigener Zuordnungstabelle mge_usage_lkp (mge-hid.c), damit die
# Pfade sich mit der usbhid-ups-Referenz vergleichen lassen. Nicht geraten.
EATON_VENDOR_PAGE = {
    0x14: "Inverter",
    0x16: "Rectifier",
    0x1C: "HistorySystem",
    0x1E: "Event",
    0x1F: "EventID",
    0x4A: "ShortCircuit",
    0x4D: "RemainingCapacityLimitSetting",
    0x74: "VoltageTooHigh",
    0x75: "VoltageTooLow",
    0x76: "DCBusUnbalanced",
    0x85: "ECOControl",
    0x95: "Country",
    0x98: "Code",
    0xF0: "iModel",
    0xF1: "iVersion",
}

PAGES = {0x84: POWER_DEVICE_PAGE, 0x85: BATTERY_SYSTEM_PAGE, 0xFFFF: EATON_VENDOR_PAGE}

MAIN_TYPES = {0x80: "input", 0x90: "output", 0xB0: "feature"}


def usage_name(page, usage):
    """Name der Usage, oder '0xPP:0xUU' wenn sie nicht in den Tabellen steht."""
    return PAGES.get(page, {}).get(usage) or f"0x{page:02X}:0x{usage:02X}"


def read_hex(path):
    """Liest die Fixture: '#'-Kommentare und der 'offset:'-Praefix entfallen."""
    out = bytearray()
    with open(path, encoding="utf-8") as fh:
        for line in fh:
            line = line.split("#", 1)[0].strip()
            if not line:
                continue
            if ":" in line:
                line = line.split(":", 1)[1]
            out += bytes(int(tok, 16) for tok in line.split())
    return bytes(out)


def _signed(value, nbytes):
    bits = nbytes * 8
    return value - (1 << bits) if value & (1 << (bits - 1)) else value


def _collect_collection_events(data):
    """Erste Abtastung: sammelt (Elternknoten, Name) je geoeffneter Collection,
    in Auftrittsreihenfolge -- der Index in dieser Liste ist der Knoten-ID
    dieser Collection.

    Gebraucht, um Instanzindizes zu vergeben (NUT-Schreibweise
    "Outlet.[2]", siehe mge-hid.c): ob ein Name unter EINEM BESTIMMTEN
    Elternknoten mehrfach vorkommt, weiss man erst, wenn der ganze
    Deskriptor gesehen ist -- ein einzelner Durchlauf kann das beim ersten
    Auftreten noch nicht wissen.

    Der Elternknoten wird ueber eine Knoten-ID identifiziert (die wievielte
    Collection insgesamt geoeffnet wurde), nicht ueber den Namen des
    Elternpfads. Das ist absichtlich strenger als "gleicher Name auf
    gleicher Tiefe": drei "Outlet"-Collections unter EINER "OutletSystem"
    sind echte Geschwister und werden [1]/[2]/[3]. Eine "PresentStatus"-
    Collection, die in jedem der drei Outlets je einmal vorkommt, ist dagegen
    NICHT wiederholt -- sie hat in jedem Outlet einen eigenen, nur einmal
    besetzten Elternknoten. Ueber den Namen "Outlet" als Elternschluessel
    (statt ueber die Knoten-ID) wuerden diese drei unabhaengigen
    PresentStatus-Collections faelschlich als eine dreifach wiederholte
    Gruppe gezaehlt und bekaemen einen sinnlosen Index.
    """
    events = []            # (parent_node_id, name) je Collection, Index = Knoten-ID
    page = 0
    pending = []
    stack = []              # Knoten-IDs der offenen Collections
    i = 0
    n = len(data)
    while i < n:
        prefix = data[i]
        if prefix == 0xFE:
            size = data[i + 1] if i + 1 < n else 0
            i += 3 + size
            continue
        size = prefix & 0x03
        size = 4 if size == 3 else size
        tag = prefix & 0xFC
        raw = data[i + 1 : i + 1 + size]
        value = int.from_bytes(raw, "little") if raw else 0
        i += 1 + size

        if tag == 0x04:                      # Usage Page (global)
            page = value
        elif tag == 0x08:                    # Usage (local)
            if size == 4:
                pending.append((value >> 16, value & 0xFFFF))
            else:
                pending.append((page, value))
        elif tag == 0xA0:                    # Collection
            name = usage_name(*pending[-1]) if pending else f"Collection{value:02X}"
            parent = stack[-1] if stack else None
            events.append((parent, name))
            stack.append(len(events) - 1)
            pending.clear()
        elif tag == 0xC0:                    # End Collection
            if stack:
                stack.pop()
            pending.clear()
    return events


def parse(data):
    """Laeuft die Items ab und gibt eine Usage je deklariertem Feld zurueck."""
    usages = []
    page = 0
    report_id = 0
    report_size = 0
    report_count = 0
    logical_min = 0
    logical_max = 0
    unit = 0
    unit_exponent = 0
    pending = []          # Usages, die auf das naechste Main-Item warten
    collection = []       # Anzeigenamen der offenen Collections, ggf. mit
                           # "[n]"-Instanzindex fuer wiederholte Namen
    collection_ids = []   # Knoten-IDs derselben offenen Collections, parallel
                           # zu collection -- der Elternschluessel fuer den
                           # Index-Zaehler (siehe _collect_collection_events)
    collection_counts = Counter(_collect_collection_events(data))
    collection_seen = Counter()
    next_node_id = 0
    bit_offset = {}       # (report_id, report_type) -> naechster freier Bitoffset

    i = 0
    n = len(data)
    while i < n:
        prefix = data[i]
        if prefix == 0xFE:  # Long item -- kommt bei USVs nicht vor, wird uebersprungen
            size = data[i + 1] if i + 1 < n else 0
            i += 3 + size
            continue
        size = prefix & 0x03
        size = 4 if size == 3 else size
        tag = prefix & 0xFC
        raw = data[i + 1 : i + 1 + size]
        value = int.from_bytes(raw, "little") if raw else 0
        i += 1 + size

        if tag == 0x04:                      # Usage Page (global)
            page = value
        elif tag == 0x14:                    # Logical Minimum
            logical_min = _signed(value, size) if size else 0
        elif tag == 0x24:                    # Logical Maximum
            logical_max = _signed(value, size) if size else 0
        elif tag == 0x54:                    # Unit Exponent
            unit_exponent = _signed(value, size) if size else 0
        elif tag == 0x64:                    # Unit
            unit = value
        elif tag == 0x74:                    # Report Size
            report_size = value
        elif tag == 0x84:                    # Report ID
            report_id = value
        elif tag == 0x94:                    # Report Count
            report_count = value
        elif tag == 0x08:                    # Usage (local)
            # Bei 4 Byte steckt die Page im oberen Halbwort.
            if size == 4:
                pending.append((value >> 16, value & 0xFFFF))
            else:
                pending.append((page, value))
        elif tag == 0xA0:                    # Collection
            name = usage_name(*pending[-1]) if pending else f"Collection{value:02X}"
            # Instanzindex nur, wenn derselbe Name unter demselben Elternknoten
            # mehrfach vorkommt (Beleg fuer die Schreibweise: mge-hid.c,
            # "UPS.OutletSystem.Outlet.[2].OutletID" fuer den zweiten von drei
            # gleichnamigen Outlet-Collections unter EINER OutletSystem). Sonst
            # bleibt der Pfad unveraendert, damit bestehende Zuordnungen nicht
            # brechen. Knoten-ID statt Elternname als Schluessel: siehe
            # Docstring von _collect_collection_events fuer den Unterschied.
            parent_id = collection_ids[-1] if collection_ids else None
            key = (parent_id, name)
            collection_seen[key] += 1
            display_name = (f"{name}.[{collection_seen[key]}]"
                             if collection_counts[key] > 1 else name)
            node_id = next_node_id
            next_node_id += 1
            collection.append(display_name)
            collection_ids.append(node_id)
            pending.clear()
        elif tag == 0xC0:                    # End Collection
            if collection:
                collection.pop()
            if collection_ids:
                collection_ids.pop()
            pending.clear()
        elif tag in MAIN_TYPES:              # Input / Output / Feature
            report_type = MAIN_TYPES[tag]
            key = (report_id, report_type)
            offset = bit_offset.get(key, 0)
            count = report_count or len(pending)
            for slot in range(count):
                # Das Constant-Bit (Bit 0) filtert NICHT: USV-Hersteller
                # markieren lesbare Felder in HID-PDC-Deskriptoren routine-
                # maessig als Constant, und Linux-HID/usbhid-ups werten sie
                # trotzdem aus. Beleg im echten Deskriptor der Ellipse ECO,
                # Offset 0x362: "09 66" (Usage RemainingCapacity, Battery
                # System Page) gefolgt von "81 83" (Input, Constant) --
                # genau dieser Wert kommt live als battery.charge an. Nur
                # das Fehlen einer Usage kennzeichnet echtes Padding.
                if not pending:
                    offset += report_size
                    continue
                pg, us = pending[min(slot, len(pending) - 1)]
                # Voller Pfad einschliesslich der aeussersten Collection. HID-PDC-
                # Deskriptoren verschachteln PowerSummary/Battery/Input/Output
                # innerhalb der UPS-Application-Collection; ein verkuerzter Pfad
                # wuerde die Zuordnung zur NUT-Variablen systematisch verfehlen.
                path = ".".join(collection + [usage_name(pg, us)])
                usages.append(Usage(
                    report_id=report_id, report_type=report_type, path=path,
                    bit_size=report_size, bit_offset=offset,
                    logical_min=logical_min, logical_max=logical_max,
                    unit=unit, unit_exponent=unit_exponent))
                offset += report_size
            bit_offset[key] = offset
            pending.clear()

    return usages


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("hexfile")
    ap.add_argument("--format", choices=("report", "tsv"), default="report")
    args = ap.parse_args()

    usages = parse(read_hex(args.hexfile))

    if args.format == "tsv":
        print("# hid_usage\treport_id\tups_hid_field\tnut_var\tesphome_entity\tstatus\tbegruendung")
        for u in usages:
            # Gehoert zu tests/hid_coverage.py (SKELETON_PLACEHOLDER): der
            # Pruefer lehnt genau diesen Platzhaltertext als Begruendung ab,
            # damit eine nie zugeordnete Skelettzeile nicht fuer immer gruen
            # bleibt.
            print(f"{u.path}\t0x{u.report_id:02X}\t-\t-\t-\toffen\tnoch nicht zugeordnet")
        return

    print(f"{len(usages)} Usages\n")
    print(f"{'Report':<8}{'Typ':<9}{'Bits':<6}{'Off':<5}{'LogMax':<9}Usage")
    for u in usages:
        print(f"0x{u.report_id:02X}    {u.report_type:<9}{u.bit_size:<6}"
              f"{u.bit_offset:<5}{u.logical_max:<9}{u.path}")


if __name__ == "__main__":
    main()
```

```bash
chmod +x tools/parse-hid-rdesc.py
```

- [ ] **Step 4: Test laufen lassen, Erfolg bestätigen**

Run: `./tests/parse_hid_rdesc_test.sh`
Expected: alle Zeilen `ok   - …`, Schlusszeile `ok   - Parser verhaelt sich wie erwartet`, Exit 0

- [ ] **Step 5: Am echten Deskriptor ausführen**

Run: `python3 tools/parse-hid-rdesc.py tests/fixtures/eaton-ellipse-eco.rdesc.hex`
Expected: Eine Liste mit Report-IDs, die die bekannten Werte aus `protocol_eaton.h` enthält — mindestens `0x01`, `0x06`, `0x07`, `0x08`, `0x0E`, `0x10`, `0x12`, `0x13`, `0x14`, `0x1F`.

Erscheinen Usages in Hexdarstellung (`0x84:0x…`), deren Namen in der HID-PDC-Spezifikation stehen, diese Namen in `POWER_DEVICE_PAGE` bzw. `BATTERY_SYSTEM_PAGE` nachtragen und Step 4 wiederholen.

- [ ] **Step 6: Committen**

```bash
git add tools/parse-hid-rdesc.py tests/parse_hid_rdesc_test.sh
git commit -m "feat: werkzeug zum parsen des hid-report-deskriptors

Item-Parser mit den Usage-Tabellen der Power Device Page (0x84) und der
Battery System Page (0x85). Unbekannte Usages erscheinen als Hexdarstellung,
statt geraten zu werden. Test gegen einen von Hand konstruierten Deskriptor."
```

### Nachtrag (Nacharbeit nach Task 4): Instanzindex für wiederholte Geschwister-Collections

Befund bei der Nacharbeit: der Parser flachte den Pfad ab und verlor dabei, die wievielte von
mehreren gleichnamigen Collections eine Usage stammt — bei der Ellipse ECO betraf das die drei
`Outlet`-Collections unter `OutletSystem` und die fünf `Event`-Collections unter
`HistorySystem`. NUT selbst braucht genau diese Unterscheidung: `mge-hid.c` adressiert
wiederholte Collections über einen Klammerindex am Collection-Namen, z. B.
`UPS.OutletSystem.Outlet.[2].OutletID` für den zweiten von drei gleichnamigen
`Outlet`-Collections (Quelle: `drivers/mge-hid.c` im NUT-Repository, `mge2nut`-Tabelle;
dieselbe Schreibweise nutzt NUT auch für `Phase.[1].ApparentPower` und ähnliche wiederholte
Strukturen). Ohne diese Information lässt sich `outlet.desc`/`outlet.1.desc`/`outlet.2.desc`
& Co. nicht von den generischen `Outlet`-Feldern in der Deckungstabelle unterscheiden — die
Mehrdeutigkeit lag im Parser, nicht im Gerät.

`parse()` erhielt dafür eine Vorabtastung (`_collect_collection_events()`), die jeder
Collection eine Knoten-ID gibt (die wievielte Collection insgesamt geöffnet wurde) und darüber
zählt, wie oft ein Name unter demselben Elternknoten vorkommt. Bewusst über die Knoten-ID und
nicht über den Namen des Elternpfads: drei `Outlet`-Collections unter einer `OutletSystem` sind
echte Geschwister und werden `[1]`/`[2]`/`[3]`, aber eine `PresentStatus`-Collection, die in
jedem der drei Outlets je einmal vorkommt, ist *nicht* wiederholt — sie hat in jedem Outlet
einen eigenen, nur einmal besetzten Elternknoten und bleibt ohne Index. Der Index erscheint nur,
wenn derselbe Name unter demselben Elternknoten tatsächlich mehrfach vorkommt; sonst bleibt der
Pfad unverändert, damit bestehende Tabellenzeilen nicht brechen.

Gegenprobe am echten Deskriptor: die drei `OutletID`-Zeilen tragen jetzt `[1]`, `[2]`, `[3]` und
decken sich damit mit der Referenzausgabe `outlet.id 1` / `outlet.1.id 2` / `outlet.2.id 3`.
94 Usages bleiben unverändert, nur die 30 Zeilen unter `HistorySystem.Event` (10) und
`OutletSystem.Outlet` (20) ändern ihren Pfad — beide Gruppen enthalten wiederholte Collections,
sonst keine.

Test: `tests/parse_hid_rdesc_test.sh`, Fall „wiederholte collections" (zwei gleichnamige
Collections nacheinander, je eine Usage darin, von Hand konstruiert und hergeleitet statt aus
der Werkzeugausgabe abgeschrieben) plus Gegenprobe „nicht wiederholt: kein index im pfad" an der
bestehenden `NESTED`-Struktur.

```bash
cd /home/claude/eaton
git add tools/parse-hid-rdesc.py tests/parse_hid_rdesc_test.sh
git commit -m "feat: collection-index fuer wiederholte geschwister-collections

NUT adressiert wiederholte HID-Collections ueber einen Klammerindex am
Collection-Namen (mge-hid.c: 'UPS.OutletSystem.Outlet.[2].OutletID'). Der
Parser flachte den Pfad bisher ab und verlor diese Information -- bei der
Ellipse ECO betraf das die drei Outlet- und fuenf Event-Collections. Index
nur bei tatsaechlicher Wiederholung unter demselben Elternknoten, sonst
bleibt der Pfad unveraendert."
```

---

## Task 3: Der Deckungsprüfer

Vor der realen Tabelle, damit diese von Anfang an gegen einen laufenden Prüfer gefüllt wird.

**Files:**
- Create: `tests/hid_coverage.py`
- Create: `tests/hid_coverage_test.sh`
- Create: `tests/hid_coverage_selftest.sh`

**Interfaces:**
- Consumes: das TSV-Format aus dem Abschnitt „File Structure".
- Produces:
  - `load_table(path) -> tuple[list[Row], list[str]]` — Zeilen und Formfehler; `Row = namedtuple("Row", "lineno hid_usage report_id ups_hid_field nut_var esphome_entity status begruendung")`
  - `check(root: Path, table_path: Path) -> list[str]` — Liste der Verstöße, leer wenn alles stimmt
  - CLI: `python3 tests/hid_coverage.py [--root DIR] [--table PATH]`, Exit 1 bei Verstößen

- [ ] **Step 1: Den fehlschlagenden Selbsttest schreiben**

`tests/hid_coverage_selftest.sh` — baut synthetische Repos mit je einem bekannten Verstoß und prüft, dass der Prüfer genau diesen meldet.

```bash
#!/usr/bin/env bash
# Prueft den Deckungspruefer selbst: jeder synthetische Baum enthaelt genau
# einen bekannten Verstoss, und der Pruefer muss genau den melden.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CHECKER="${ROOT}/tests/hid_coverage.py"

if [[ ! -f "$CHECKER" ]]; then
  echo "FAIL - Pruefer fehlt: ${CHECKER}"
  exit 1
fi

python3 - "$CHECKER" <<'PY'
import importlib.util, pathlib, sys, tempfile

spec = importlib.util.spec_from_file_location("cov", sys.argv[1])
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)

failures = 0
def check(name, ok, detail=""):
    global failures
    if ok:
        print(f"ok   - {name}")
    else:
        print(f"FAIL - {name}{': ' + detail if detail else ''}")
        failures += 1

HEADER = "# hid_usage\treport_id\tups_hid_field\tnut_var\tesphome_entity\tstatus\tbegruendung\n"

NUT_CPP = '''
void NutServerComponent::handle_list_var(NutClient &client, const std::string &args) {
  std::vector<std::string> variables = {
    "battery.charge", "input.voltage"
  };
}
std::string NutServerComponent::get_ups_var(const std::string &var_name) {
  if (var_name == "battery.charge") return "100";
  if (var_name == "input.voltage") return "230.0";
  return "";
}
'''

SENSOR_PY = '''
SENSOR_TYPES = {
    "battery_level": {},
    "input_voltage": {},
    "output_voltage": {},
}
'''
# "output_voltage" steht bewusst NICHT in YAML weiter unten: nur so laesst sich
# der Zweig "Typ existiert, ist aber nicht instanziiert" ueberhaupt ausloesen.

EATON_CPP = '''
bool EatonProtocol::read_data(UpsData &data) {
  HidReport a;
  if (read_hid_report(BATTERY_RUNTIME_REPORT_ID, a)) { }
  /* auskommentiert, zaehlt nicht:
  if (read_hid_report(REALPOWER_NOMINAL_REPORT_ID, b)) { }
  */
  return true;
}
'''

EATON_H = '''
  static const uint8_t BATTERY_RUNTIME_REPORT_ID = 0x06;
  static const uint8_t REALPOWER_NOMINAL_REPORT_ID = 0x18;
'''

YAML = '''sensor:
  - platform: ups_hid
    ups_hid_id: ups_monitor
    type: battery_level
    name: "Battery Charge"
  - platform: ups_hid
    ups_hid_id: ups_monitor
    type: input_voltage
    name: "Input Voltage"
'''

def build(tmp, table_body, yaml=YAML, nut=NUT_CPP, sensor=SENSOR_PY,
          eaton_cpp=EATON_CPP, eaton_h=EATON_H):
    root = pathlib.Path(tmp)
    ups = root / "esphome-components" / "components" / "ups_hid"
    nut_dir = root / "esphome-components" / "components" / "nut_server"
    ups.mkdir(parents=True); nut_dir.mkdir(parents=True)
    (nut_dir / "nut_server.cpp").write_text(nut)
    (ups / "sensor.py").write_text(sensor)
    (ups / "binary_sensor.py").write_text("BINARY_SENSOR_TYPES = {\n    \"online\": {},\n}\n")
    (ups / "text_sensor.py").write_text("TEXT_SENSOR_TYPES = [\n    \"model\",\n]\n")
    (ups / "number.py").write_text("NUMBER_TYPES = {\n    \"shutdown\": {},\n}\n")
    (ups / "protocol_eaton.cpp").write_text(eaton_cpp)
    (ups / "protocol_eaton.h").write_text(eaton_h)
    (root / "eaton-ellipse-eco.yaml").write_text(yaml)
    table = root / "table.tsv"
    table.write_text(HEADER + table_body)
    return root, table

GOOD = (
    "UPS.PowerSummary.RemainingCapacity\t0x06\tbattery.level\tbattery.charge\tsensor:battery_level\texportiert\t-\n"
    "UPS.Input.Voltage\t0x06\tpower.input_voltage\tinput.voltage\tsensor:input_voltage\texportiert\t-\n"
)

cases = [
    ("saubere Tabelle meldet nichts", GOOD, None),
    ("unbekannter status",
     GOOD + "UPS.X\t0x06\t-\t-\t-\tvielleicht\tirgendwas\n", "status"),
    ("fehlende Begruendung",
     GOOD + "UPS.X\t0x06\t-\t-\t-\toffen\t-\n", "begruendung"),
    ("falsche Spaltenzahl",
     GOOD + "UPS.X\t0x06\t-\t-\toffen\tzu wenig Spalten\n", "Spalten"),
    ("nut_var nicht in der Whitelist",
     GOOD + "UPS.X\t0x06\t-\tups.erfunden\t-\texportiert\t-\n", "ups.erfunden"),
    # Ruling zu Task 4 (Nacharbeit): die Whitelist-/get_ups_var-Pflicht fuer
    # nut_var gilt nur noch bei status "exportiert" (siehe Kommentar in
    # hid_coverage.py:check()). Zwei Faelle, die genau diese Bedingung an
    # derselben Variable in beide Richtungen pruefen.
    ("nut_var bei 'ausgelassen' ohne Whitelist-Eintrag meldet nichts",
     GOOD + "UPS.Z\t0x06\t-\tups.erfunden.z\t-\tausgelassen\tnur dokumentiert, nie exportiert\n", None),
    ("nut_var bei 'exportiert' ohne Whitelist-Eintrag meldet weiterhin",
     GOOD + "UPS.Z\t0x06\t-\tups.erfunden.z\t-\texportiert\t-\n", "ups.erfunden.z"),
    # Zwei getrennte Faelle. Vorher stand hier einer mit einem Typ, den die
    # synthetische sensor.py gar nicht kennt: dann greift die frueherer elif-Stufe
    # "Typ fehlt in sensor.py", deren Meldung denselben Namen enthaelt -- der Fall
    # war gruen, ohne den Zweig zu pruefen, den sein Name versprach. Die Erwartung
    # ist jetzt an die Meldung gebunden, nicht an einen Typnamen.
    ("esphome_entity-Typ fehlt in sensor.py",
     GOOD + "UPS.X\t0x06\t-\t-\tsensor:battery_voltage\texportiert\t-\n", "fehlt in sensor.py"),
    ("esphome_entity nicht in der YAML instanziiert",
     GOOD + "UPS.X\t0x06\t-\t-\tsensor:output_voltage\texportiert\t-\n", "nicht instanziiert"),
    ("report_id wird nicht gelesen",
     GOOD + "UPS.X\t0x18\t-\t-\t-\texportiert\t-\n", "0x18"),
    ("exportiert ohne Ausgabeflaeche",
     GOOD + "UPS.X\t0x06\t-\t-\t-\texportiert\t-\n", "Ausgabeflaeche"),
    ("doppelte nut_var",
     GOOD + "UPS.Y\t0x06\t-\tbattery.charge\t-\texportiert\t-\n", "mehrfach"),
    # Ruling M: Spec schrieb frueher den Geviertstrich als Fuellzeichen vor,
    # der Pruefer erwartet ASCII '-'. Ein unlesbarer report_id-Wert darf nicht
    # in int(..., 16) krachen, sondern muss ein sauberes FAIL erzeugen.
    ("unlesbare report_id erzeugt FAIL statt Absturz",
     GOOD + "UPS.X\t—\t-\t-\t-\toffen\tunlesbare report_id\n", "report_id"),
    # Ruling N: das Skelett aus tools/parse-hid-rdesc.py schreibt den
    # Platzhalter "noch nicht zugeordnet" als Begruendung. Bleibt er stehen,
    # war die Zeile nie von Hand angefasst -- muss also durchfallen.
    ("platzhalter-begruendung aus dem skelett wird abgelehnt",
     GOOD + "UPS.X\t0x06\t-\t-\t-\toffen\tnoch nicht zugeordnet\n", "nie zugeordnet"),
]

for name, body, expect in cases:
    with tempfile.TemporaryDirectory() as tmp:
        root, table = build(tmp, body)
        problems = mod.check(root, table)
        if expect is None:
            check(name, not problems, "; ".join(problems))
        else:
            check(name, any(expect in p for p in problems),
                  f"erwartet '{expect}' in {problems}")

# Rueckrichtung: Whitelist-Eintrag ohne Zeile in der Tabelle
with tempfile.TemporaryDirectory() as tmp:
    body = ("UPS.PowerSummary.RemainingCapacity\t0x06\tbattery.level\tbattery.charge\t"
            "sensor:battery_level\texportiert\t-\n")
    root, table = build(tmp, body)
    problems = mod.check(root, table)
    check("Whitelist-Eintrag ohne Tabellenzeile",
          any("input.voltage" in p for p in problems), str(problems))

# Selbstschutz: verrottetes Muster darf nicht still durchlaufen
with tempfile.TemporaryDirectory() as tmp:
    root, table = build(tmp, GOOD, nut="void nichts() {}\n")
    problems = mod.check(root, table)
    check("leere Extraktion schlaegt fehl",
          any("keine" in p.lower() for p in problems), str(problems))

if failures:
    print(f"\n{failures} Fehler.")
    sys.exit(1)
print("\nok   - Pruefer meldet genau die eingebauten Verstoesse")
PY
```

```bash
chmod +x tests/hid_coverage_selftest.sh
```

- [ ] **Step 2: Selbsttest laufen lassen, Fehlschlag bestätigen**

Run: `./tests/hid_coverage_selftest.sh`
Expected: FAIL mit `FAIL - Pruefer fehlt: /home/claude/eaton/tests/hid_coverage.py`

- [ ] **Step 3: Prüfer implementieren**

`tests/hid_coverage.py`:

```python
#!/usr/bin/env python3
"""Prueft die HID-Deckungstabelle gegen den Quellcode.

Laeuft ohne Geraet, ohne Netz und ohne ESPHome. Geprueft wird in beide
Richtungen: hat jede Tabellenzeile ihr Ziel im Code, und hat jeder
Whitelist-Eintrag bzw. jede Entity ihre Zeile in der Tabelle.

Spec: docs/superpowers/specs/2026-08-21-hid-deckungsabgleich-design.md
"""
import argparse
import pathlib
import re
import sys
from collections import Counter, namedtuple

Row = namedtuple(
    "Row",
    "lineno hid_usage report_id ups_hid_field nut_var esphome_entity status begruendung",
)

STATUS_VALUES = {"exportiert", "offen", "ausgelassen"}
EMPTY = "-"
COLUMNS = 7
REPORT_ID_RE = re.compile(r"^0x[0-9a-fA-F]+$")
# Gehoert zu tools/parse-hid-rdesc.py: das Skelett schreibt exakt diesen Text
# als Platzhalter-Begruendung (Zeile "noch nicht zugeordnet" bei der
# TSV-Ausgabe). Bleibt er stehen, wurde die Zeile nie von Hand zugeordnet --
# genau der stille Ausfallmodus, gegen den dieser Pruefer geschrieben wurde.
SKELETON_PLACEHOLDER = "noch nicht zugeordnet"

PLATFORM_TABLES = {
    "sensor": ("sensor.py", "SENSOR_TYPES"),
    "binary_sensor": ("binary_sensor.py", "BINARY_SENSOR_TYPES"),
    "text_sensor": ("text_sensor.py", "TEXT_SENSOR_TYPES"),
    "number": ("number.py", "NUMBER_TYPES"),
}


def strip_block_comments(text):
    """Blockkommentare durch Leerzeichen ersetzen, Zeilenumbrueche erhalten.

    Anders als beim Test der statischen Initialisierung bleiben String-Literale
    stehen -- die Whitelist besteht ja gerade aus ihnen.
    """
    out, i, n = [], 0, len(text)
    while i < n:
        if text[i] == "/" and i + 1 < n and text[i + 1] == "*":
            j = text.find("*/", i + 2)
            j = n if j < 0 else j + 2
            out.append("".join(c if c == "\n" else " " for c in text[i:j]))
            i = j
        elif text[i] == "/" and i + 1 < n and text[i + 1] == "/":
            j = text.find("\n", i)
            j = n if j < 0 else j
            out.append(" " * (j - i))
            i = j
        else:
            out.append(text[i])
            i += 1
    return "".join(out)


def load_table(path):
    """Liest die TSV-Tabelle. Formfehler werden als Verstoss zurueckgegeben."""
    rows, problems = [], []
    for lineno, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        fields = line.split("\t")
        if len(fields) != COLUMNS:
            problems.append(f"Zeile {lineno}: {len(fields)} Spalten statt {COLUMNS}")
            continue
        if any(f == "" for f in fields):
            problems.append(f"Zeile {lineno}: leere Zelle -- '{EMPTY}' verwenden")
            continue
        rows.append(Row(lineno, *fields))
    return rows, problems


def _read(root, *parts):
    path = root.joinpath(*parts)
    if not path.exists():
        return None
    return path.read_text(encoding="utf-8", errors="replace")


def nut_whitelist(root):
    text = _read(root, "esphome-components", "components", "nut_server", "nut_server.cpp")
    if text is None:
        return None
    text = strip_block_comments(text)
    m = re.search(r"std::vector<std::string>\s+variables\s*=\s*\{(.*?)\}", text, re.S)
    if not m:
        return set()
    return set(re.findall(r'"([^"]+)"', m.group(1)))


def nut_handled(root):
    text = _read(root, "esphome-components", "components", "nut_server", "nut_server.cpp")
    if text is None:
        return None
    text = strip_block_comments(text)
    return set(re.findall(r'var_name\s*==\s*"([^"]+)"', text))


def platform_types(root, platform):
    filename, symbol = PLATFORM_TABLES[platform]
    text = _read(root, "esphome-components", "components", "ups_hid", filename)
    if text is None:
        return None
    m = re.search(re.escape(symbol) + r"\s*=\s*[\{\[](.*?)^[\}\]]", text, re.S | re.M)
    if not m:
        return set()
    # Genau vier Leerzeichen Einrueckung: die Schluessel der obersten Ebene.
    # Mit r"^\s*" wuerden die verschachtelten Schluessel der Typ-Dicts
    # ("device_class", "unit", "max_value", ...) als Typen mitgezaehlt.
    return set(re.findall(r'^    "(\w+)"', m.group(1), re.M))


def yaml_entities(root):
    """Instanziierte ups_hid-Entities aus der Geraete-YAML.

    Zeilenbasiert statt per YAML-Parser: die Datei enthaelt !secret-Tags, an
    denen ein Standardparser scheitert, und PyYAML ist keine Voraussetzung
    dieses Repos. Faellt das Muster aus, meldet check() eine leere Extraktion.
    """
    text = _read(root, "eaton-ellipse-eco.yaml")
    if text is None:
        return None
    found, platform, in_item, is_ups_hid = set(), None, False, False
    for line in text.splitlines():
        if re.match(r"^[a-z_]+:\s*$", line):
            platform = line.split(":", 1)[0]
            in_item = False
            continue
        if platform not in PLATFORM_TABLES:
            continue
        if re.match(r"^\s+-\s", line):
            in_item = True
            is_ups_hid = "platform: ups_hid" in line
            continue
        if in_item and "platform: ups_hid" in line:
            is_ups_hid = True
        m = re.match(r"^\s+type:\s*(\w+)\s*$", line)
        if m and in_item and is_ups_hid:
            found.add(f"{platform}:{m.group(1)}")
    return found


def eaton_report_ids(root):
    """Report-IDs, die protocol_eaton.cpp tatsaechlich liest (ohne Kommentare)."""
    cpp = _read(root, "esphome-components", "components", "ups_hid", "protocol_eaton.cpp")
    hdr = _read(root, "esphome-components", "components", "ups_hid", "protocol_eaton.h")
    if cpp is None or hdr is None:
        return None
    constants = {
        name: int(val, 16)
        for name, val in re.findall(
            r"static\s+const\s+uint8_t\s+(\w+)\s*=\s*(0x[0-9a-fA-F]+)\s*;", hdr)
    }
    used = re.findall(r"read_hid_report\(\s*(\w+)", strip_block_comments(cpp))
    return {constants[name] for name in used if name in constants}


def check(root, table_path):
    root = pathlib.Path(root)
    problems = []
    rows, form_problems = load_table(pathlib.Path(table_path))
    problems += form_problems

    bad_report_id_lines = set()
    for r in rows:
        if r.status not in STATUS_VALUES:
            problems.append(f"Zeile {r.lineno}: unbekannter status '{r.status}'")
        if r.status != "exportiert" and r.begruendung == EMPTY:
            problems.append(f"Zeile {r.lineno}: status '{r.status}' ohne begruendung")
        if r.begruendung == SKELETON_PLACEHOLDER:
            problems.append(
                f"Zeile {r.lineno}: Platzhalter-Begruendung aus dem Skelett -- "
                f"Zeile wurde nie zugeordnet")
        if r.status == "exportiert" and r.nut_var == EMPTY and r.esphome_entity == EMPTY:
            problems.append(
                f"Zeile {r.lineno}: status 'exportiert', aber keine Ausgabeflaeche")
        if r.report_id != EMPTY and not REPORT_ID_RE.match(r.report_id):
            problems.append(
                f"Zeile {r.lineno}: report_id '{r.report_id}' ist weder '{EMPTY}' noch "
                f"0x gefolgt von Hexziffern")
            bad_report_id_lines.add(r.lineno)

    for column, getter in (("nut_var", lambda r: r.nut_var),
                           ("esphome_entity", lambda r: r.esphome_entity)):
        counts = Counter(getter(r) for r in rows if getter(r) != EMPTY)
        for value, count in counts.items():
            if count > 1:
                problems.append(f"{column} '{value}' steht mehrfach in der Tabelle ({count}x)")

    sources = {
        "NUT-Whitelist": nut_whitelist(root),
        "get_ups_var": nut_handled(root),
        "YAML-Entities": yaml_entities(root),
        "Eaton-Report-IDs": eaton_report_ids(root),
    }
    for platform in PLATFORM_TABLES:
        sources[f"{platform}-Typen"] = platform_types(root, platform)

    # Selbstschutz: ein verrottetes Muster darf nicht still durchlaufen.
    for name, value in sources.items():
        if value is None:
            problems.append(f"Quelle '{name}': Datei fehlt")
        elif not value:
            problems.append(f"Quelle '{name}': keine Eintraege gefunden -- Muster pruefen")
    if any(v is None or not v for v in sources.values()):
        return problems

    whitelist = sources["NUT-Whitelist"]
    handled = sources["get_ups_var"]
    entities = sources["YAML-Entities"]
    report_ids = sources["Eaton-Report-IDs"]

    for r in rows:
        # Die Whitelist- und get_ups_var-Pflicht gilt nur bei status
        # "exportiert". Bei "offen"/"ausgelassen" dokumentiert nut_var, welcher
        # NUT-Variable die Usage entspraeche -- ohne zu verlangen, dass sie
        # tatsaechlich exportiert wird. Sonst erzeugen bewusst nie exportierte
        # Variablen (z.B. ups.timer.shutdown, die zwoelf outlet.*) dauerhafte
        # Falschmeldungen, und die Zuordnung Usage -> NUT-Variable landet in
        # Prosa statt in der Spalte. Wer diese Bedingung entfernt, um die
        # Pruefung zu "verschaerfen", baut genau diesen Ausfallmodus wieder
        # ein. Die Rueckrichtung -- jeder Whitelist-Eintrag braucht eine
        # Zeile -- bleibt unten unveraendert in Kraft.
        if r.nut_var != EMPTY and r.status == "exportiert":
            if r.nut_var not in whitelist:
                problems.append(
                    f"Zeile {r.lineno}: nut_var '{r.nut_var}' fehlt in der Whitelist "
                    f"in nut_server.cpp")
            if r.nut_var not in handled:
                problems.append(
                    f"Zeile {r.lineno}: nut_var '{r.nut_var}' wird in get_ups_var() "
                    f"nicht behandelt")
        if r.esphome_entity != EMPTY:
            platform, _, entity_type = r.esphome_entity.partition(":")
            if platform not in PLATFORM_TABLES:
                problems.append(
                    f"Zeile {r.lineno}: unbekannte Plattform '{platform}'")
            elif entity_type not in sources[f"{platform}-Typen"]:
                problems.append(
                    f"Zeile {r.lineno}: Typ '{entity_type}' fehlt in "
                    f"{PLATFORM_TABLES[platform][0]}")
            elif r.esphome_entity not in entities:
                problems.append(
                    f"Zeile {r.lineno}: '{r.esphome_entity}' ist in "
                    f"eaton-ellipse-eco.yaml nicht instanziiert")
        if (r.status == "exportiert" and r.report_id != EMPTY
                and r.lineno not in bad_report_id_lines):
            if int(r.report_id, 16) not in report_ids:
                problems.append(
                    f"Zeile {r.lineno}: Report {r.report_id} wird in "
                    f"protocol_eaton.cpp nicht gelesen")

    table_vars = {r.nut_var for r in rows}
    for var in sorted(whitelist - table_vars):
        problems.append(
            f"Whitelist-Eintrag '{var}' hat keine Zeile in der Deckungstabelle")

    table_entities = {r.esphome_entity for r in rows}
    for entity in sorted(entities - table_entities):
        problems.append(
            f"Entity '{entity}' aus eaton-ellipse-eco.yaml hat keine Zeile in "
            f"der Deckungstabelle")

    return problems


def main():
    here = pathlib.Path(__file__).resolve().parent
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--root", default=str(here.parent))
    ap.add_argument("--table",
                    default=str(here / "fixtures" / "hid-coverage-eaton-ellipse-eco.tsv"))
    args = ap.parse_args()

    problems = check(args.root, args.table)
    for p in problems:
        print(f"FAIL - {p}")
    if problems:
        print(f"\n{len(problems)} Verstoss/Verstoesse gefunden.")
        return 1
    print("ok   - Deckungstabelle und Quellcode stimmen ueberein")
    return 0


if __name__ == "__main__":
    sys.exit(main())
```

- [ ] **Step 4: Selbsttest laufen lassen, Erfolg bestätigen**

Run: `./tests/hid_coverage_selftest.sh`
Expected: alle Zeilen `ok   - …`, Schlusszeile `ok   - Pruefer meldet genau die eingebauten Verstoesse`, Exit 0

- [ ] **Step 5: Die Hülle für das reale Repo schreiben**

`tests/hid_coverage_test.sh`:

```bash
#!/usr/bin/env bash
# Deckungsabgleich: jede Usage der Ellipse ECO erreicht NUT-Server und
# ESPHome-Entities -- oder ist mit Begruendung als offen markiert.
#
# Laeuft ohne Geraet. Grundwahrheit ist der eingecheckte Report-Deskriptor
# (tests/fixtures/eaton-ellipse-eco.rdesc.hex), ausgewertet zur Tabelle
# tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TABLE="${ROOT}/tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv"

if [[ ! -f "$TABLE" ]]; then
  echo "FAIL - Deckungstabelle fehlt: ${TABLE}"
  exit 1
fi
if [[ ! -d "${ROOT}/esphome-components/components" ]]; then
  echo "FAIL - Komponentenquellen fehlen: ${ROOT}/esphome-components/components"
  exit 1
fi

exec python3 "${ROOT}/tests/hid_coverage.py" --root "$ROOT" --table "$TABLE"
```

```bash
chmod +x tests/hid_coverage_test.sh
```

- [ ] **Step 6: Hülle laufen lassen, erwarteten Fehlschlag bestätigen**

Run: `./tests/hid_coverage_test.sh`
Expected: FAIL mit `FAIL - Deckungstabelle fehlt: …` — die Tabelle entsteht erst in Task 4.

- [ ] **Step 7: Committen**

```bash
git add tests/hid_coverage.py tests/hid_coverage_test.sh tests/hid_coverage_selftest.sh
git commit -m "test: deckungspruefer fuer hid-usages, nut-variablen und entities

Prueft in beide Richtungen: jede Tabellenzeile hat ihr Ziel im Code, und
jeder Whitelist-Eintrag bzw. jede YAML-Entity hat ihre Zeile. Extraktionen,
die null Treffer liefern, brechen ab, statt still durchzulaufen."
```

---

## Task 4: Die Deckungstabelle erstellen

**Files:**
- Create: `tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv`
- Modify: `docs/nut-variablen-abgleich.md`

**Interfaces:**
- Consumes: `parse-hid-rdesc.py` (Task 2), `hid_coverage.py` (Task 3), die Fixture (Task 1).
- Produces: die Deckungstabelle und eine **Befundliste** — die Zeilen mit `status: offen`, geordnet nach Aufwand. Die Tasks 5–8 arbeiten sie ab.

- [ ] **Step 1: Skelett erzeugen**

```bash
cd /home/claude/eaton
mkdir -p tests/fixtures
python3 tools/parse-hid-rdesc.py tests/fixtures/eaton-ellipse-eco.rdesc.hex --format tsv \
  > tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv
```

- [ ] **Step 2: Kopfkommentar ergänzen**

Vor die Kopfzeile setzen:

```
# Deckungstabelle Eaton Ellipse ECO 1200.
#
# Eine Zeile je Usage, die der Geraete-Deskriptor deklariert, plus Zeilen fuer
# abgeleitete oder konstante Werte (hid_usage "-"). Jede Zelle ist ein Wert
# oder "-"; nie leer.
#
# status: exportiert | offen | ausgelassen. begruendung ist Pflicht, sobald
# status nicht "exportiert" ist.
#
# Quelle: tests/fixtures/eaton-ellipse-eco.rdesc.hex
# Geprueft von: tests/hid_coverage_test.sh
```

- [ ] **Step 3: Zeilen für abgeleitete und konstante Werte ergänzen**

Für jeden Eintrag der Whitelist in `nut_server.cpp:475`, der aus keiner Usage stammt, eine Zeile mit `hid_usage` = `-`. Nach heutigem Stand mindestens:

```
-	-	-	device.type	-	exportiert	Konstante "ups" in nut_server.cpp get_ups_var()
-	-	device.detected_protocol	-	text_sensor:protocol	exportiert	Name des erkannten Protokolls, keine Geraetegroesse
-	-	device.usb_vendor_id	ups.vendorid	-	exportiert	Aus dem USB-Device-Deskriptor, nicht aus dem Report-Deskriptor
-	-	device.usb_product_id	ups.productid	-	exportiert	Aus dem USB-Device-Deskriptor, nicht aus dem Report-Deskriptor
```

`ups.status` wird aus den PresentStatus-Bits zusammengesetzt und bekommt eine Zeile mit `hid_usage` = `UPS.PowerSummary.PresentStatus` und der Report-ID von Report `0x01`.

- [ ] **Step 4: Mapping-Spalten füllen**

Je Zeile die Spalten 3–7 setzen. Quellen:
- `ups_hid_field`: `data_battery.h`, `data_power.h`, `data_config.h`, `data_device.h`
- `nut_var`: `nut_server.cpp:475` und `get_ups_var()` ab `:764`
- `esphome_entity`: `SENSOR_TYPES` in `sensor.py:30`, `BINARY_SENSOR_TYPES` in `binary_sensor.py:21`, `TEXT_SENSOR_TYPES` in `text_sensor.py:16`, `NUMBER_TYPES` in `number.py:29` — und ob die Entity in `eaton-ellipse-eco.yaml` steht

Bekannte Ausgangspunkte, die als `ausgelassen` mit Begründung eingetragen werden:

```
UPS.OutletSystem.Outlet.iName	0xNN	-	outlet.desc	-	offen	Outlet-Konzept fehlt im Datenmodell von ups_hid
UPS.PowerSummary.DelayBeforeShutdown	0x09	config.delay_shutdown	ups.timer.shutdown	-	ausgelassen	Eaton-Protokoll leitet -delay_shutdown ab, liefert -20 statt NUT-Konvention -1
```

`0xNN` steht hier für die Report-ID, die der Deskriptor für diese Usage nennt — sie kommt aus dem Skelett aus Step 1 und wird nicht geraten.

`driver.name` bekommt **keine** Zeile: es beschreibt den NUT-Treiber, nicht die USV, und steht nicht in der Whitelist.

- [ ] **Step 5: Prüfer laufen lassen**

Run: `./tests/hid_coverage_test.sh`
Expected: Eine Liste von `FAIL - …` Zeilen. Das ist der Sollzustand dieses Schritts — die Meldungen **sind** die Befundliste.

- [ ] **Step 6: Formfehler beheben, bis nur noch echte Befunde übrig sind**

Wiederholt Step 5 laufen lassen und alle Meldungen beheben, die Tabellenfehler sind (Spaltenzahl, leere Zellen, unbekannter Status, fehlende Begründung, doppelte `nut_var`/`esphome_entity`, Zeile fehlt für einen Whitelist-Eintrag oder eine YAML-Entity).

Stehenbleiben dürfen nur Meldungen, die auf fehlenden Code zeigen:
- `nut_var '…' fehlt in der Whitelist` / `wird in get_ups_var() nicht behandelt`
- `Typ '…' fehlt in …py` / `ist in eaton-ellipse-eco.yaml nicht instanziiert`
- `Report 0x… wird in protocol_eaton.cpp nicht gelesen`

- [ ] **Step 7: Reportgrößen gegenüberstellen (R4)**

Run:
```bash
python3 tools/parse-hid-rdesc.py tests/fixtures/eaton-ellipse-eco.rdesc.hex \
  | awk 'NR>3 {print $1, $3, $NF}' | sort -u
```

Die Spalte `Bits` je Report-ID gegen die Annahmen in `protocol_eaton.cpp` halten (`parse_*_report`-Funktionen, jeweils die Prüfung `report.data.size() < N` und die Byte-Indizes). Jede Abweichung notieren.

- [ ] **Step 8: Befundliste und Reportgrößen dokumentieren**

In `docs/nut-variablen-abgleich.md` einen Abschnitt `## Deskriptor-Abgleich` anlegen mit: Herkunft der Fixture, Anzahl der deklarierten Usages, Anzahl `exportiert` / `offen` / `ausgelassen`, die Reportgrößen-Abweichungen aus Step 7, und die Befundliste aus Step 6.

- [ ] **Step 9: Diesen Plan um die gefundenen Lücken ergänzen**

Die Befunde aus Step 6 gegen die Tasks 5–8 halten. Für jeden Befund, der von keinem dieser Tasks abgedeckt ist und ohne neue Struktur im Datenmodell zu schließen ist, hier einen weiteren Task nach demselben Aufbau anhängen: Test zuerst, dann Änderung, dann `./tests/hid_coverage_test.sh`, dann Commit.

Befunde, die eine neue Struktur brauchen (Outlets, Momentanwirkleistung), bleiben `offen` mit Begründung — sie sind laut Spec nicht im Umfang.

- [ ] **Step 10: Committen**

```bash
git add tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv docs/nut-variablen-abgleich.md
git commit -m "docs: deckungstabelle aus dem report-deskriptor der ellipse eco

Eine Zeile je deklarierter Usage, verfolgt bis in NUT-Server und
ESPHome-Entities. Offene und bewusst ausgelassene Punkte tragen je eine
Begruendung. Befundliste und Reportgroessen-Abweichungen im Abgleichdokument."
```

---

## Task 5: `ups.realpower.nominal` — Lesezweig reaktivieren

**ENTFÄLLT (festgestellt bei der Nacharbeit nach Task 4).** Der Deskriptor der Ellipse ECO
(`tests/fixtures/eaton-ellipse-eco.rdesc.hex`, ausgewertet über `tools/parse-hid-rdesc.py`)
deklariert keine `ConfigActivePower`-Usage — die eigene Vorbedingung dieses Tasks ist damit
nie erfüllt. Der auskommentierte Lesezweig in `protocol_eaton.cpp:185-188` liest laut
Kommentar `ConfigActivePower` über Report `0x18`; dieser Report existiert im Deskriptor der
Ellipse ECO gar nicht (das Gerät nutzt `0x18` für den Ereignisspeicher, siehe `docs/nut-variablen-abgleich.md`,
Abschnitt „Deskriptor-Abgleich"). Der Kommentar stammt, wie in Task 5 selbst schon vermutet,
erkennbar aus der CyberPower-Vorlage. Die Scheinleistung (nicht die Wirkleistung, die NUT für
`ups.power.nominal` verlangt) steht stattdessen in `UPS.Flow.ConfigApparentPower`, Report
`0x0D`, Byte 1–2 — das deckt Task 7 als Whitelist-Karteileiche ab, nicht dieser Task.
Die Tabellenzeile trägt bereits `ausgelassen` mit dieser Begründung (`ups.realpower.nominal`,
letzte Zeile der TSV). Der Rest dieses Tasks bleibt unten stehen als Protokoll dessen, was
geplant war, bevor der Deskriptor vorlag — nicht zur Ausführung.

Der Zweig liegt auskommentiert in `protocol_eaton.cpp:185-188`, der Parser bei `:791`. Die Kommentare darin (`NUT debug shows: Report 0x18 … (ConfigActivePower)`) stammen erkennbar aus dem CyberPower-Protokoll — ob die Ellipse ECO Report `0x18` überhaupt hat, sagt erst der Deskriptor.

**Vorbedingung:** Die Tabelle aus Task 4 enthält eine Zeile mit `nut_var` `ups.realpower.nominal` und einer Report-ID. Ist das nicht der Fall, diesen Task überspringen und die Zeile — falls vorhanden — auf `ausgelassen` mit Begründung `Report im Deskriptor der Ellipse ECO nicht deklariert` setzen.

**Files:**
- Modify: `esphome-components/components/ups_hid/protocol_eaton.h`
- Modify: `esphome-components/components/ups_hid/protocol_eaton.cpp:185-188, 791-802`
- Modify: `tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv`

**Interfaces:**
- Consumes: `data.power.realpower_nominal` (`data_power.h:24`), `nut_server.cpp` behandelt `ups.realpower.nominal` bereits (`:876`) und listet es in der Whitelist.
- Produces: keine neuen Signaturen.

- [ ] **Step 1: Tabellenzeile auf `exportiert` setzen — Test schlägt fehl**

In `tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv` die Zeile ändern auf:

```
UPS.Output.ConfigActivePower	<report_id aus dem Deskriptor>	power.realpower_nominal	ups.realpower.nominal	sensor:ups_realpower_nominal	exportiert	-
```

- [ ] **Step 2: Test laufen lassen, Fehlschlag bestätigen**

Run: `./tests/hid_coverage_test.sh`
Expected: FAIL mit `Report 0x… wird in protocol_eaton.cpp nicht gelesen`

- [ ] **Step 3: Report-ID-Konstante ergänzen**

In `protocol_eaton.h`, in den Block der Report-IDs (Zeilen 52–66), einsortiert nach Wert:

```cpp
  static const uint8_t REALPOWER_NOMINAL_REPORT_ID = 0x18;      // Nominale Wirkleistung
```

Den Wert aus dem Deskriptor nehmen, nicht aus dem CyberPower-Kommentar.

- [ ] **Step 4: Parser reaktivieren**

In `protocol_eaton.cpp` ab `:791` das öffnende `/*` vor `void EatonProtocol::parse_realpower_nominal_report` entfernen und die Funktion mit `}` schließen; das bisherige Blockende bei `:882` so setzen, dass `parse_input_sensitivity_report` und `parse_overload_report` weiterhin auskommentiert bleiben. Die Bytebreite nach dem Deskriptor richten:

```cpp
void EatonProtocol::parse_realpower_nominal_report(const HidReport &report, UpsData &data) {
  if (report.data.size() < 3) {
    ESP_LOGW(EATON_TAG, "Real power nominal report too short: %zu bytes", report.data.size());
    return;
  }

  // Breite laut Report-Deskriptor der Ellipse ECO, nicht laut der aus dem
  // CyberPower-Protokoll uebernommenen Vorlage.
  uint16_t power_raw = report.data[1] | (report.data[2] << 8);
  data.power.realpower_nominal = static_cast<float>(power_raw);

  ESP_LOGD(EATON_TAG, "UPS nominal real power: %.0fW", data.power.realpower_nominal);
}
```

Die Deklaration in `protocol_eaton.h` prüfen: steht sie ebenfalls in einem Kommentarblock, dort freistellen.

- [ ] **Step 5: Lesezweig reaktivieren**

In `read_data()` das `/*` bei `:186` so verschieben, dass nur noch `input_sensitivity` und `overload` auskommentiert sind:

```cpp
  // Read nominal power
  HidReport realpower_nominal_report;
  if (read_hid_report(REALPOWER_NOMINAL_REPORT_ID, realpower_nominal_report)) {
    parse_realpower_nominal_report(realpower_nominal_report, data);
  }

  /*
  // Read input sensitivity (Report 0x1a)
  HidReport input_sensitivity_report;
  if (read_hid_report(INPUT_SENSITIVITY_REPORT_ID, input_sensitivity_report)) {
    parse_input_sensitivity_report(input_sensitivity_report, data);
  }

  // Read overload status (Report 0x17)
  HidReport overload_report;
  if (read_hid_report(OVERLOAD_REPORT_ID, overload_report)) {
    parse_overload_report(overload_report, data);
  }
*/
```

- [ ] **Step 6: Entity in der YAML sicherstellen**

`sensor:ups_realpower_nominal` steht bereits in `eaton-ellipse-eco.yaml` als `"UPS Realpower Nominal"`. Nichts zu tun — nur prüfen.

- [ ] **Step 7: Tests laufen lassen**

Run: `./tests/hid_coverage_test.sh && ./tests/static_init_no_logging_test.sh && ./tests/validate_configs.sh`
Expected: alle grün

- [ ] **Step 8: Am Gerät prüfen**

Run: `./build.sh run eaton-ellipse-eco.yaml`, danach `upsc eaton@192.168.4.187 ups.realpower.nominal`
Expected: ein Wert statt einer Fehlermeldung. Vorher die Rollback-Gegenprüfung aus den Global Constraints.

Liefert das Gerät keinen plausiblen Wert, die Änderung zurücknehmen und die Zeile auf `ausgelassen` mit dem beobachteten Rohwert als Begründung setzen — ein falscher Wert ist schlechter als keiner.

- [ ] **Step 9: Committen**

```bash
cd /home/claude/eaton/esphome-components
git add components/ups_hid/protocol_eaton.h components/ups_hid/protocol_eaton.cpp
git commit -m "feat(ups-hid): nominale wirkleistung der ellipse eco lesen

Der Lesezweig lag auskommentiert in der uebernommenen Vorlage. Report-ID und
Bytebreite stammen jetzt aus dem Report-Deskriptor des Geraets, nicht aus dem
CyberPower-Kommentar der Vorlage."
cd /home/claude/eaton
git add tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv
git commit -m "test: ups.realpower.nominal als exportiert eintragen"
```

---

## Task 6: `output.frequency.nominal` — Richtigstellung der Benennung

**Umformuliert (festgestellt bei der Nacharbeit nach Task 4).** Ursprünglich als „neues Feld
im Datenmodell" geplant — als gäbe es noch keinen Lesezweig. Der Deskriptor-Abgleich zeigt:
den Lesezweig gibt es bereits. `read_frequency_data()` liest Report `0x0D` (Literal `0x0d`,
kein Name) über `parse_frequency_from_report()` und schreibt das Ergebnis nach
`data.power.frequency` — dieselbe Stelle, aus der `nut_server.cpp` `input.frequency` bildet.
Der Deskriptor führt diese Usage aber als `UPS.Flow.ConfigFrequency`: eine Nennfrequenz, kein
Eingangsmesswert. `usbhid-ups` (`mge-hid.c`) bildet dieselbe Art Usage auf
`output.frequency.nominal` ab, nicht auf `input.frequency`.

Dieselbe Fehlerklasse wie Commit `5c2cbe8` („Sensor 'Output Frequency' korrekt als 'Input
Frequency' benennen") — nur ist `5c2cbe8` diesmal selbst das Beispiel für einen unvollständigen
Fix: er benannte das **Label** in der YAML um, auf Basis der damaligen Annahme, `power.frequency`
sei tatsächlich eine Eingangsmessung. Der Deskriptor widerlegt genau diese Annahme. Die
**NUT-Variable** blieb `input.frequency` — der eigentliche Fehler stand nie im Label, sondern
in der Zuordnung Usage → NUT-Variable, und dahin gehört die Korrektur jetzt.

Kein zusätzlicher Lesezweig also, sondern: der bestehende Wert bekommt sein eigenes Feld statt
das der (echten) Eingangsfrequenz mitzubenutzen, damit andere Protokolle, die `power.frequency`
für eine tatsächliche Messung schreiben (`protocol_apc.cpp`, `protocol_cyberpower.cpp`,
`protocol_generic.cpp` — alle drei befüllen dasselbe Feld aus eigenen Reports), von der
Umbenennung unberührt bleiben. Ein einzelnes `float` ist keine neue Struktur und bleibt damit
laut Spec im Umfang.

**Vorbedingung (unverändert gültig):** Die Tabelle enthält eine Usage `…ConfigFrequency` mit
einer Report-ID — Zeile 19, `UPS.Flow.ConfigFrequency`, Report `0x0D`.

**Files:**
- Modify: `esphome-components/components/ups_hid/data_power.h`
- Modify: `esphome-components/components/ups_hid/protocol_eaton.h`
- Modify: `esphome-components/components/ups_hid/protocol_eaton.cpp`
- Modify: `esphome-components/components/nut_server/nut_server.cpp`
- Modify: `eaton-ellipse-eco.yaml`
- Modify: `tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv`

**Interfaces:**
- Produces: `PowerData::output_frequency_nominal` (float, NAN wenn ungelesen); NUT-Variable
  `output.frequency.nominal`.
- Ändert Verhalten von: `EatonProtocol::read_frequency_data()` /
  `parse_frequency_from_report()` — schreibt danach `output_frequency_nominal` statt
  `power.frequency`; `power.frequency` bleibt für die Ellipse ECO NAN, weil das Gerät keine
  echte Eingangsfrequenz misst.
- Entfernt: `sensor:frequency` aus `eaton-ellipse-eco.yaml` (zeigt sonst dauerhaft NA, siehe
  Step 5).

- [ ] **Step 1: Tabellenzeile auf den Zielzustand setzen — Test schlägt fehl**

Zeile 19 ändern (bisher `nut_var` `input.frequency`, `esphome_entity` `sensor:frequency`):

```
UPS.Flow.ConfigFrequency	0x0D	power.output_frequency_nominal	output.frequency.nominal	-	exportiert	Nennfrequenz des Flows, kein Eingangsmesswert; usbhid-ups bildet dieselbe Usage auf output.frequency.nominal ab
```

- [ ] **Step 2: Test laufen lassen, Fehlschlag bestätigen**

Run: `./tests/hid_coverage_test.sh`
Expected: FAIL mit `nut_var 'output.frequency.nominal' fehlt in der Whitelist in nut_server.cpp` und `wird in get_ups_var() nicht behandelt`. Die Meldung zum Literal `0x0d` (Zeile 19, „Report 0x0D wird in protocol_eaton.cpp nicht gelesen") bleibt vorerst stehen — sie verschwindet erst mit der benannten Konstante in Step 4.

- [ ] **Step 3: Feld ergänzen**

In `data_power.h`, im Block „Output power metrics" hinter `output_voltage_nominal`:

```cpp
  float output_frequency_nominal{NAN};  // Nominal frequency of the output flow (Hz); NOT a
                                         // measured input frequency, see UPS.Flow.ConfigFrequency
```

- [ ] **Step 4: Literal durch benannte Konstante ersetzen, Schreibziel umbiegen**

In `protocol_eaton.h` bei den Report-IDs, eingereiht nach Wert:

```cpp
  static const uint8_t CONFIG_FREQUENCY_REPORT_ID = 0x0d;       // UPS.Flow.ConfigFrequency (Nennfrequenz)
```

In `protocol_eaton.cpp`, `read_frequency_data()`: die Liste `frequency_report_ids = {0x0d, ...}`
durch die Konstante ersetzen und das Ziel der Zuweisung von `data.power.frequency` auf
`data.power.output_frequency_nominal` ändern. Der Deskriptor kennt Byte 3 als einzige Quelle für
diesen Wert (Beleg: bestehender Kommentar „Byte 3 von Report 0x0D" aus der Deckungstabelle) —
die spekulative Suche über mehrere Byte-Positionen und Skalierungsfaktoren in
`parse_frequency_from_report()` (Methoden 1–4, `0.1x`/`0.01x`-Skalierung) kann entfallen und
durch einen direkten Lesezugriff nach dem Muster der übrigen `parse_*_report()`-Funktionen
ersetzt werden. Vorsicht: das ist eine Verhaltensänderung zusätzlich zur Umbenennung — vor dem
Commit an Step 6 gegen den realen Rohwert prüfen, nicht nur gegen die Tabelle.

- [ ] **Step 5: YAML-Entity entfernen, NUT-Variable ergänzen**

`eaton-ellipse-eco.yaml` liest heute `type: frequency, name: "Input Frequency"` aus
`data.power.frequency`. Nach Step 4 bleibt dieses Feld für die Ellipse ECO dauerhaft NAN — die
Entity zeigt sonst dauerhaft `NA`. Den Eintrag aus der YAML entfernen; laut Vorbedingung ist für
`output.frequency.nominal` keine ESPHome-Entity vorgesehen (Zeile 19 trägt `esphome_entity` `-`),
nur der NUT-Export.

In `nut_server.cpp` in der Liste `variables` hinter `"output.voltage.nominal"`:

```cpp
    "output.frequency.nominal",
```

`"input.frequency"` bleibt in der Liste stehen — andere Protokolle befüllen `power.frequency`
weiterhin aus eigenen, echten Messungen.

Und in `get_ups_var()` bei den Output-Variablen:

```cpp
    if (var_name == "output.frequency.nominal" &&
        !std::isnan(ups_data.power.output_frequency_nominal)) {
      return format_nut_value(std::to_string(ups_data.power.output_frequency_nominal));
    }
```

- [ ] **Step 6: Tests laufen lassen**

Run: `./tests/hid_coverage_test.sh && ./tests/validate_configs.sh`
Expected: beide grün

- [ ] **Step 7: Am Gerät prüfen**

Run: `./build.sh run eaton-ellipse-eco.yaml`, danach `upsc eaton@192.168.4.187 output.frequency.nominal`
und `upsc eaton@192.168.4.187 input.frequency`
Expected: `output.frequency.nominal` liefert `50.0` (die Referenz meldet `output.frequency.nominal 50`;
die Nachkommastelle ist die bekannte, dokumentierte Formatierungsabweichung von
`format_nut_value()`). `input.frequency` fehlt in der Ausgabe — genau wie in der Referenz.

Weicht der Wert von `50.0` ab, zurücknehmen und die Zeile als `ausgelassen` mit dem beobachteten
Rohwert als Begründung führen.

- [ ] **Step 8: Committen**

```bash
cd /home/claude/eaton/esphome-components
git add components/ups_hid/data_power.h components/ups_hid/protocol_eaton.h \
        components/ups_hid/protocol_eaton.cpp components/nut_server/nut_server.cpp
git commit -m "fix: nennfrequenz des flows als output.frequency.nominal statt input.frequency

Report 0x0D (UPS.Flow.ConfigFrequency) ist die Nennfrequenz des Ausgangsflusses,
kein Eingangsmesswert. Die bisherige Zuordnung auf input.frequency war falsch --
dieselbe Fehlerklasse wie 5c2cbe8, diesmal in der NUT-Variable statt im Label.
Eigenes Feld statt Mitbenutzung von power.frequency, damit andere Protokolle mit
echter Eingangsfrequenzmessung unberuehrt bleiben."
cd /home/claude/eaton
git add eaton-ellipse-eco.yaml tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv
git commit -m "test: output.frequency.nominal statt input.frequency eintragen"
```

---

## Task 7: Whitelist-Karteileichen auflösen

`battery.voltage`, `battery.voltage.nominal`, `input.voltage.nominal`, `battery.runtime.low`, `battery.mfr.date`, `input.sensitivity` und `ups.power.nominal` stehen in der Whitelist (`nut_server.cpp:475`), erscheinen aber nicht in der `upsc`-Ausgabe. Nach Prüfung 5 des Prüfers braucht jeder von ihnen eine Tabellenzeile — dieser Task entscheidet je Eintrag, welche.

**Files:**
- Modify: `tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv`
- Modify (nur bei Befund „liest niemand"): `esphome-components/components/ups_hid/protocol_eaton.{h,cpp}`
- Modify (nur bei Befund „gehört nicht hierher"): `esphome-components/components/nut_server/nut_server.cpp:475`

- [ ] **Step 1: Ist-Zustand erheben**

Run:
```bash
upsc eaton@192.168.4.187 2>/dev/null | cut -d: -f1 | sort > /tmp/ist.txt
python3 - <<'PY'
import re, pathlib
src = pathlib.Path("esphome-components/components/nut_server/nut_server.cpp").read_text()
m = re.search(r"std::vector<std::string>\s+variables\s*=\s*\{(.*?)\}", src, re.S)
print("\n".join(sorted(re.findall(r'"([^"]+)"', m.group(1)))))
PY
```
Die Differenz beider Listen ist die Menge der Karteileichen.

- [ ] **Step 2: Je Eintrag entscheiden**

Für jeden Eintrag aus Step 1 in der Tabelle aus Task 4 nachsehen, ob der Deskriptor eine passende Usage deklariert:

- **Usage deklariert, Lesezweig fehlt** → billige Lücke. Zeile auf `exportiert` setzen, Lesezweig nach dem Muster aus Task 6 ergänzen, am Gerät prüfen.
- **Usage nicht deklariert** → Zeile mit `hid_usage` = `-`, `status` = `ausgelassen`, Begründung `Im Report-Deskriptor der Ellipse ECO nicht deklariert`. Zusätzlich den Eintrag aus der Whitelist in `nut_server.cpp:475` entfernen — er kann bei diesem Gerät nie einen Wert liefern.
- **Usage deklariert, Wert unplausibel** (wie seinerzeit `battery.runtime.low`) → `ausgelassen` mit dem beobachteten Rohwert als Begründung.

**Vorsicht bei `nut_server.cpp`:** Die Whitelist gilt für alle Geräte, nicht nur für die Ellipse ECO. Einen Eintrag nur dann entfernen, wenn er auch für die anderen Protokolle (`protocol_apc.cpp`, `protocol_cyberpower.cpp`, `protocol_generic.cpp`) nirgends befüllt wird. Prüfen mit:

```bash
grep -rn "realpower_nominal\|apparent_power_nominal\|battery.voltage_nominal" \
  esphome-components/components/ups_hid/protocol_*.cpp
```

Wird der Eintrag von einem anderen Protokoll befüllt, bleibt er in der Whitelist und bekommt lediglich eine Tabellenzeile mit `ausgelassen` und der Begründung `Von protocol_<name>.cpp befuellt, nicht vom Eaton-Protokoll`.

- [ ] **Step 3: Tests laufen lassen**

Run: `./tests/hid_coverage_test.sh && ./tests/validate_configs.sh`
Expected: beide grün

- [ ] **Step 4: Am Gerät gegenprüfen**

Run: `./build.sh run eaton-ellipse-eco.yaml`, danach `upsc eaton@192.168.4.187`
Expected: Die Variablenliste enthält genau die Einträge, die in der Tabelle `exportiert` sind und eine `nut_var` tragen.

- [ ] **Step 5: Committen**

```bash
cd /home/claude/eaton/esphome-components
git add -A && git commit -m "fix(nut-server): whitelist-eintraege ohne quelle aufloesen

Je Eintrag entschieden: Lesezweig ergaenzt, oder aus der Whitelist entfernt,
weil der Report-Deskriptor der Ellipse ECO die Usage nicht deklariert."
cd /home/claude/eaton
git add tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv
git commit -m "test: karteileichen der nut-whitelist in der deckungstabelle entscheiden"
```

Enthält einer der beiden Bäume keine Änderung, den zugehörigen Commit weglassen.

---

## Task 8: Fehlende Entities in der Geräte-YAML

`sensor.py` kennt 22 Typen, `eaton-ellipse-eco.yaml` instanziiert 12 davon. Was das Gerät laut Deskriptor liefert, gehört in die YAML.

**Files:**
- Modify: `eaton-ellipse-eco.yaml`
- Modify: `tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv`

- [ ] **Step 1: Differenz bilden**

Run:
```bash
python3 - <<'PY'
import re, pathlib
types = set(re.findall(r'^    "(\w+)"', re.search(
    r"SENSOR_TYPES = \{(.*?)^\}",
    pathlib.Path("esphome-components/components/ups_hid/sensor.py").read_text(),
    re.S | re.M).group(1), re.M))
used = set(re.findall(r"^\s+type:\s*(\w+)\s*$",
    pathlib.Path("eaton-ellipse-eco.yaml").read_text(), re.M))
print("nicht instanziiert:", sorted(types - used))
PY
```

- [ ] **Step 2: Je Typ entscheiden**

Für jeden nicht instanziierten Typ in der Tabelle nachsehen:
- Zeile mit `status: exportiert` und `esphome_entity` gesetzt → Entity in die YAML aufnehmen.
- Keine Zeile oder `status: offen`/`ausgelassen` → nichts tun; die Begründung deckt es ab.

Neue Einträge nach dem bestehenden Muster, alphabetisch dort einsortiert, wo der fachlich verwandte Sensor steht:

```yaml
  - platform: ups_hid
    ups_hid_id: ups_monitor
    type: battery_voltage
    name: "Battery Voltage"
```

Für `binary_sensor`, `text_sensor` und `number` denselben Schritt mit den jeweiligen Typtabellen (`BINARY_SENSOR_TYPES`, `TEXT_SENSOR_TYPES`, `NUMBER_TYPES`).

- [ ] **Step 3: Konfiguration validieren**

Run: `./tests/validate_configs.sh`
Expected: `ok   - eaton-ellipse-eco.yaml validiert`

- [ ] **Step 4: Deckungstest laufen lassen**

Run: `./tests/hid_coverage_test.sh`
Expected: `ok   - Deckungstabelle und Quellcode stimmen ueberein`

- [ ] **Step 5: Am Gerät prüfen**

Run: `./build.sh run eaton-ellipse-eco.yaml`
Expected: Die neuen Entities erscheinen im Log und in der Weboberfläche mit einem Wert, nicht mit `NA`.

Bleibt eine Entity auf `NA`, zeigt das eine Lücke zwischen Datenmodell und `update_sensors()` — dieselbe Klasse wie seinerzeit bei `battery_charge_low`. Dann den fehlenden Zweig in `ups_hid.cpp` ergänzen und den Befund in `docs/nut-variablen-abgleich.md` festhalten.

- [ ] **Step 6: Committen**

```bash
git add eaton-ellipse-eco.yaml tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv
git commit -m "feat: entities fuer alle vom geraet gelieferten messwerte anlegen

Die YAML instanziierte nur einen Teil der Typen, die ups_hid kennt und die
Ellipse ECO laut Report-Deskriptor liefert."
```

---

## Task 8a: Längenprüfungen an den Deskriptor angleichen

Nachgetragen aus Task 4, Step 7. Der Deskriptor nennt für jeden Report eine Sollgröße; zwei
`parse_*_report`-Funktionen prüfen weniger, als sie anschließend lesen. Dieselbe Fehlerklasse
wie die vier Defekte aus `8dabc47` — nur diesmal vor dem Schaden gefunden.

**Files:**
- Modify: `esphome-components/components/ups_hid/protocol_eaton.cpp`

**Interfaces:** keine neuen Signaturen, keine neuen Felder.

- [ ] **Step 1: Sollgrößen erheben**

Run:
```bash
cd /home/claude/eaton
python3 tools/parse-hid-rdesc.py tests/fixtures/eaton-ellipse-eco.rdesc.hex \
  | awk 'NR>3 && $2=="feature" {b[$1]=($4+$3>b[$1]?$4+$3:b[$1])} END {for (r in b) print r, b[r]/8+1 " Byte mit ID"}' | sort
```
Expected: `0x01 4`, `0x06 6` — die beiden Reports dieses Tasks.

- [ ] **Step 2: Report `0x01` — Prüfung auf 4 Byte**

`parse_present_status_report()` prüft `report.data.size() < 3`, liest aber `report.data[3]`
(`ShutdownImminent`, Offset 16 laut Deskriptor). Bei genau 3 Byte ist das ein Lesezugriff
hinter dem Puffer. Die Prüfung auf `< 4` setzen und im Kommentar die Herkunft nennen:

```cpp
  // Report 0x01 fuehrt laut Deskriptor 3 Nutzbytes: 8 Statusbits, Overload,
  // ShutdownImminent. Mit Report-ID sind das 4 Byte -- data[3] wird gelesen,
  // also muss die Pruefung 4 verlangen.
  if (report.data.size() < 4) {
```

- [ ] **Step 3: Report `0x06` — Prüfung auf 6 Byte**

`RunTimeToEmpty` ist 32 Bit ab Offset 8, der Report also 6 Byte lang. `parse_battery_runtime_report()`
prüft `< 5`; bei genau 5 Byte fehlt das oberste Laufzeitbyte und der Wert wird still
abgeschnitten. Die Prüfung auf `< 6` setzen und den bestehenden Rückfallzweig für die
Kurzform (`size() >= 6`) entsprechend vereinfachen — er kann dann nicht mehr greifen.

Vorsicht: die Ellipse ECO hat die Kurzform bisher nicht gezeigt. Liefert das Gerät nach der
Änderung keine Laufzeit mehr, war die Annahme falsch; dann zurück auf `< 5` und den
beobachteten Rohwert hier festhalten.

- [ ] **Step 4: Tests laufen lassen**

Run: `./tests/hid_coverage_test.sh && ./tests/static_init_no_logging_test.sh`
Expected: keine neuen Meldungen

- [ ] **Step 5: Am Gerät prüfen**

Run: `./build.sh run eaton-ellipse-eco.yaml`, danach `upsc eaton@192.168.4.187 battery.runtime`
und `upsc eaton@192.168.4.187 ups.status`
Expected: unveränderte Werte gegenüber vorher — dieser Task korrigiert Prüfungen, keine Werte.

- [ ] **Step 6: Committen**

```bash
cd /home/claude/eaton/esphome-components
git add components/ups_hid/protocol_eaton.cpp
git commit -m "fix(ups-hid): laengenpruefungen der eaton-reports an den deskriptor angleichen

Report 0x01 wurde mit drei Byte akzeptiert, obwohl der Parser das vierte liest.
Report 0x06 fuehrt 32 Bit Laufzeit und ist damit sechs Byte lang."
```

---

## Task 8b: Report `0x22` zurücklesen

Nachgetragen aus Task 4, Step 6 (Befund 5). `RemainingCapacityLimitSetting` ist heute reiner
Schreibpfad: `set_remaining_capacity_limit()` schreibt Report `0x22`, gelesen wird die
Schwelle aber aus Report `0x08`. Solange beide denselben Wert führen, fällt das nicht auf —
weichen sie ab, zeigt das Bedienelement etwas anderes, als es geschrieben hat.

**Vorbedingung:** Report `0x22` antwortet am Gerät. Tut er es nicht, diesen Task abbrechen und
die Tabellenzeile mit der Begründung `Report 0x22 antwortet nicht, nur Schreibpfad` auf
`ausgelassen` setzen.

**Files:**
- Modify: `esphome-components/components/ups_hid/protocol_eaton.h`, `protocol_eaton.cpp`
- Modify: `tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv`

- [ ] **Step 1: Am Gerät nachsehen, ob `0x22` antwortet**

Vor jeder Codeänderung: im Log von `./build.sh run eaton-ellipse-eco.yaml` nach
`READ SUCCESS: Report 0x22` suchen, nachdem das Bedienelement einmal betätigt wurde.
Antwortet der Report nicht, greift die Vorbedingung.

- [ ] **Step 2: Lesezweig ergänzen**

In `read_data()` neben dem Zweig für `BATTERY_CAPACITY_REPORT_ID`:

```cpp
  // Die Ellipse ECO fuehrt die Abschaltschwelle in zwei Reports: 0x08 liest sie,
  // 0x22 schreibt sie. Beide lesen und bei Abweichung warnen, statt dem
  // Bedienelement einen Wert zu zeigen, den das Geraet nicht haelt.
  HidReport capacity_limit_setting_report;
  if (read_hid_report(CAPACITY_LIMIT_SETTING_REPORT_ID, capacity_limit_setting_report)) {
    parse_capacity_limit_setting_report(capacity_limit_setting_report, data);
  }
```

Der Parser prüft `size() < 2` (Deskriptor: 8 Bit, also 2 Byte mit ID), vergleicht mit
`data.battery.charge_low` und loggt eine Warnung bei Abweichung.

- [ ] **Step 3: Tabellenzeile anpassen**

Die Begründung der Zeile `UPS.PowerSummary.RemainingCapacityLimitSetting` auf den neuen
Stand bringen — der Schreibpfad ist dann keiner mehr allein.

- [ ] **Step 4: Tests und Gerät**

Run: `./tests/hid_coverage_test.sh`
Expected: die Meldung `Report 0x22 wird in protocol_eaton.cpp nicht gelesen` ist weg

Run: `./build.sh run eaton-ellipse-eco.yaml`, Schwelle im Bedienelement ändern, Log prüfen.
Expected: keine Abweichungswarnung, `battery.charge.low` folgt der Änderung.

- [ ] **Step 5: Committen**

```bash
cd /home/claude/eaton/esphome-components
git add components/ups_hid/protocol_eaton.h components/ups_hid/protocol_eaton.cpp
git commit -m "feat(ups-hid): abschaltschwelle aus report 0x22 zuruecklesen"
cd /home/claude/eaton
git add tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv
git commit -m "test: report 0x22 als gelesen eintragen"
```

---

## Task 9: Abschluss

**Files:**
- Modify: `docs/nut-variablen-abgleich.md`
- Modify: `ARBEITSSTAND.md`
- Modify: `README.md`

- [ ] **Step 1: Alle Tests laufen lassen**

Run:
```bash
./tests/parse_hid_rdesc_test.sh && \
./tests/hid_coverage_selftest.sh && \
./tests/hid_coverage_test.sh && \
./tests/static_init_no_logging_test.sh && \
./tests/build_sh_test.sh && \
./tests/validate_configs.sh
```
Expected: alle grün, Exit 0

- [ ] **Step 2: Schlussstand am Gerät erheben**

Run: `upsc eaton@192.168.4.187 > /tmp/upsc-nachher.txt && wc -l /tmp/upsc-nachher.txt`

- [ ] **Step 3: Abgleichdokument abschließen**

In `docs/nut-variablen-abgleich.md`: die Zähltabelle ganz oben um eine Spalte „nach Deskriptor-Abgleich" erweitern, den Abschnitt `## Deskriptor-Abgleich` aus Task 4 mit dem Schlussstand vervollständigen, und die Rohausgabe am Ende durch `/tmp/upsc-nachher.txt` ersetzen.

- [ ] **Step 4: Arbeitsstand fortschreiben**

In `ARBEITSSTAND.md` einen Abschnitt zum Deckungsabgleich: was die Grundwahrheit ist, wo sie liegt, welcher Test sie absichert, und welche Punkte mit welcher Begründung offen bleiben.

- [ ] **Step 5: README um den Testlauf ergänzen**

In `README.md` hinter dem Abschnitt „Build":

````markdown
## Tests

```bash
./tests/hid_coverage_test.sh          # Deckung: Geraet -> NUT-Server + Entities
./tests/hid_coverage_selftest.sh      # prueft den Deckungspruefer selbst
./tests/parse_hid_rdesc_test.sh       # prueft den Deskriptor-Parser
./tests/static_init_no_logging_test.sh
./tests/validate_configs.sh           # braucht Docker
```

Bis auf `validate_configs.sh` laufen alle ohne Docker, ohne Netz und ohne Gerät.
````

- [ ] **Step 6: Committen**

```bash
git add docs/nut-variablen-abgleich.md ARBEITSSTAND.md README.md
git commit -m "docs: deckungsabgleich abgeschlossen und dokumentiert"
```

- [ ] **Step 7: Offene Upstream-Punkte notieren**

In `ARBEITSSTAND.md` unter Task 8 (Upstream-PR) ergänzen, was aus diesem Durchgang upstream gehört: die Deskriptor-Abfrage aus dem Zweig `spike/hid-report-descriptor`, die reaktivierten bzw. neuen Lesezweige, und die Whitelist-Korrekturen in `nut_server`.

```bash
git add ARBEITSSTAND.md
git commit -m "docs: upstream-kandidaten aus dem deckungsabgleich notieren"
```

---

## Task 10: `binary_sensor:on_battery` — Zweig setzt nie `true`

Nachgetragen aus der Nacharbeit nach Task 4 (Nebenbefund, am Quelltext geprüft:
`ups_hid.cpp:352-356`). `update_sensors()` behandelt `on_battery` so:

```cpp
} else if (type == binary_sensor_type::ON_BATTERY && ups_data_.power.input_voltage_valid()) {
  state = false; // Opposite of online
}
```

Der Zweig feuert nur, wenn die Eingangsspannung gültig ist — und setzt dann `false`. Ist sie
*nicht* gültig (der Fall, in dem `on_battery` eigentlich `true` werden müsste), greift kein
Zweig, und der Anfangswert `state = false` bleibt stehen. Die Entity kann `true` also nie
erreichen. `ups.status` ist davon nicht betroffen — `OB` kommt in `nut_server.cpp` aus einem
eigenen, unabhängigen Prädikat.

**Files:**
- Modify: `esphome-components/components/ups_hid/ups_hid.cpp`
- Modify: `tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv`

**Interfaces:** keine neuen Signaturen, keine neuen Felder.

- [ ] **Step 1: Tabellenzeile auf `exportiert` setzen — Test schlägt fehl**

Zeile 90 (`UPS.PowerSummary.PresentStatus.ACPresent` → `binary_sensor:on_battery`) von `offen`
auf `exportiert` setzen, Begründung durch `-` ersetzen:

```
UPS.PowerSummary.PresentStatus.ACPresent	0x01	power.status	-	binary_sensor:on_battery	exportiert	-
```

- [ ] **Step 2: Test laufen lassen, Fehlschlag bestätigen**

Run: `./tests/hid_coverage_test.sh`
Expected: unverändert grün bei dieser Zeile — der Prüfer kennt nur Report-IDs, Whitelist und
YAML-Instanziierung, keine Laufzeitwerte. Der eigentliche Fehlschlag zeigt sich erst am Gerät
(Step 4). Diese Änderung macht die Tabelle ehrlich, bevor der Code es ist; das ist hier die
Reihenfolge „Test zuerst", die dieser Fehlerklasse entspricht — vergleichbar mit
`battery_charge_low`, wo der fehlende Zweig ebenfalls nicht am Prüfer, sondern am Gerät auffiel.

- [ ] **Step 3: Zweig korrigieren**

In `ups_hid.cpp`, `update_sensors()`, den Zweig von der Bedingung lösen — er ist bereits das
Gegenteil von `ONLINE`, muss es also nur noch direkt ausdrücken statt nur unter einer
Bedingung, unter der er ohnehin nichts Neues sagt:

```cpp
} else if (type == binary_sensor_type::ON_BATTERY) {
  state = !ups_data_.power.input_voltage_valid();
}
```

- [ ] **Step 4: Am Gerät prüfen**

Run: `./build.sh run eaton-ellipse-eco.yaml`
Expected: bei Netzbetrieb `on_battery` = `false` (unverändert). Netzstecker ziehen (oder
Simulation, falls verfügbar) und im Log/der Weboberfläche prüfen: `on_battery` wird `true`,
gleichzeitig meldet `ups.status` `OB`. Beide Anzeigen müssen übereinstimmen.

- [ ] **Step 5: Committen**

```bash
cd /home/claude/eaton/esphome-components
git add components/ups_hid/ups_hid.cpp
git commit -m "fix(ups-hid): on_battery kann jetzt true werden

Der Zweig in update_sensors() griff nur bei gueltiger Eingangsspannung und setzte
dort false -- das Gegenteil des Falls, den die Entity anzeigen soll. Ohne
Eingangsspannung griff kein Zweig, der Anfangswert false blieb also fuer immer
stehen."
cd /home/claude/eaton
git add tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv
git commit -m "test: binary_sensor:on_battery als exportiert eintragen"
```

---

## Task 11: `binary_sensor:charging` — kein Zweig in `update_sensors()`

Nachgetragen aus der Nacharbeit nach Task 4 (Nebenbefund, am Quelltext geprüft:
`binary_sensor.py:37` deklariert den Typ `charging`, `constants_ups.h:210` kennt
`binary_sensor_type::CHARGING`, aber `update_sensors()` in `ups_hid.cpp` hat keinen
`else if`-Zweig dafür — dieselbe Fehlerklasse wie seinerzeit `battery_charge_low`
(`sensor.py` bot den Typ an, `update_sensors()` hatte keinen Zweig, die Entity blieb auf
`NA`; siehe Kommentar in `ups_hid.cpp` bei `BATTERY_CHARGE_LOW`). Bei `charging` bleibt die
Entity nicht auf `NA`, sondern auf ihrem Anfangswert `false` stehen — der Ladezustand steht
dem Protokoll zur Verfügung (`parse_present_status_report()` liest `EATON_PRESENT_CHARGING`
und setzt daraus `data.battery.status`), erreicht die Entity aber nie.

**Files:**
- Modify: `esphome-components/components/ups_hid/ups_hid.cpp`
- Modify: `tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv`

**Interfaces:** keine neuen Signaturen, keine neuen Felder. `UpsData` hat kein eigenes
`bool charging`-Feld — der Zweig liest wie bei `battery.status` aus dem Textwert.

- [ ] **Step 1: Tabellenzeile auf `exportiert` setzen — Test schlägt fehl**

Zeile 94 (`UPS.PowerSummary.PresentStatus.Charging` → `binary_sensor:charging`) von `offen`
auf `exportiert` setzen:

```
UPS.PowerSummary.PresentStatus.Charging	0x01	battery.status	-	binary_sensor:charging	exportiert	-
```

- [ ] **Step 2: Test laufen lassen, Fehlschlag bestätigen**

Run: `./tests/hid_coverage_test.sh`
Expected: unverändert grün — wie bei Task 10 prüft der Prüfer keine Laufzeitwerte. Der
Fehlschlag zeigt sich am Gerät (Step 4): `charging` bleibt `false`, auch wenn geladen wird.

- [ ] **Step 3: Zweig ergänzen**

In `ups_hid.cpp`, `update_sensors()`, neben dem Zweig für `LOW_BATTERY`:

```cpp
} else if (type == binary_sensor_type::CHARGING) {
  state = ups_data_.battery.status == battery_status::CHARGING;
}
```

`battery_status::CHARGING` ist derselbe String, den `parse_present_status_report()` bereits in
`data.battery.status` schreibt (`protocol_eaton.cpp:454`) — kein neuer Vergleichswert.

- [ ] **Step 4: Am Gerät prüfen**

Run: `./build.sh run eaton-ellipse-eco.yaml`
Expected: bei ladender Batterie (z. B. kurz nach Netzwiederkehr, `battery.status` zeigt
`Charging`) wird `charging` `true`; sonst `false`.

- [ ] **Step 5: Committen**

```bash
cd /home/claude/eaton/esphome-components
git add components/ups_hid/ups_hid.cpp
git commit -m "fix(ups-hid): zweig fuer binary_sensor charging ergaenzen

sensor.py bot den Typ seit jeher an, update_sensors() hatte keinen Zweig dafuer --
dieselbe Fehlerklasse wie seinerzeit battery_charge_low. Die Entity blieb auf
ihrem Anfangswert false stehen, unabhaengig vom tatsaechlichen Ladezustand."
cd /home/claude/eaton
git add tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv
git commit -m "test: binary_sensor:charging als exportiert eintragen"
```

---

## Task 12: `read_missing_dynamic_values()` — tote Begründung für die ausgelassenen Timer prüfen

Nachgetragen aus der Nacharbeit nach Task 4 (Nebenbefund, am Quelltext geprüft:
`EatonProtocol::read_data()` in `protocol_eaton.cpp` ruft `read_missing_dynamic_values()` an
keiner Stelle auf; `grep -rn read_missing_dynamic_values` im ganzen Repo findet nur die
Deklaration in `protocol_eaton.h:181` und die Definition in `protocol_eaton.cpp:898` — keinen
Aufrufer). Die Tabellenzeilen für `ups.timer.shutdown` und `ups.timer.start`
(`tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv`, Zeilen 70 und 73) und
`docs/nut-variablen-abgleich.md` begründen das Auslassen damit, dass die Ableitung
`-delay_shutdown` bzw. `-delay_start` in genau dieser Funktion steht — einer Funktion, die nie
läuft. Als Begründung fürs Auslassen ist das potenziell irreführend: es liest sich, als würde
ein einfaches Verdrahten (die Funktion aufrufen) reichen, um die Timer zu exportieren.

Das stimmt nicht. Die Begründung selbst (Ruling zur Nacharbeit nach Task 4) hält denselben
Ableitungsfehler fest, den sie beschreibt: `data.test.timer_shutdown = -data.config.delay_shutdown`
liefert bei 20 s konfigurierter Verzögerung `-20`, während die NUT-Konvention `-1` für „kein
Countdown aktiv" verlangt (siehe `docs/nut-variablen-abgleich.md`, Abschnitt „Bewusst nicht
exportiert"). Der Ausschluss ist also *unabhängig* von der toten Aufrufkette gerechtfertigt —
selbst mit funktionierendem Aufruf wäre der gelieferte Wert falsch. Dieser Task korrigiert die
Begründung, damit sie das sagt, statt nur den toten Code zu nennen.

**Files:**
- Modify: `tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv`
- Modify: `docs/nut-variablen-abgleich.md`

**Interfaces:** keine. Reine Dokumentationskorrektur — `read_missing_dynamic_values()` bleibt
unangetastet; sie neu zu verdrahten wäre ein eigener Task mit eigener Geräteprüfung, nicht
Teil dieses Befundes.

- [ ] **Step 1: Toten Aufruf erneut belegen — Test zuerst**

Run:
```bash
cd /home/claude/eaton
grep -rn "read_missing_dynamic_values" esphome-components/components/ups_hid/
```
Expected: genau zwei Treffer (Deklaration `protocol_eaton.h:181`, Definition
`protocol_eaton.cpp:898`), kein Aufruf in `read_data()` oder anderswo. Bleibt es dabei, gilt
der Befund; taucht ein dritter Treffer als Aufruf auf, ist die Prämisse dieses Tasks widerlegt
und er entfällt — dann stattdessen prüfen, ob die Ableitung mit dem jetzt laufenden Aufruf
einen falschen Wert liefert, und das getrennt behandeln.

- [ ] **Step 2: Begründung in der Tabelle korrigieren**

Zeilen 70 und 73 so ändern, dass die Begründung den Ableitungsfehler nennt, nicht nur die tote
Aufrufkette:

```
UPS.PowerSummary.DelayBeforeShutdown	0x09	test.timer_shutdown	ups.timer.shutdown	-	ausgelassen	Ableitung -delay_shutdown liefert -20 statt der NUT-Konvention -1 fuer "kein Countdown aktiv"; die Ableitung steht zudem in read_missing_dynamic_values(), das vom Eaton-Protokoll nie aufgerufen wird -- der Ausschluss bleibt auch bei funktionierendem Aufruf richtig
UPS.PowerSummary.DelayBeforeStartup	0x0A	test.timer_start	ups.timer.start	-	ausgelassen	Ableitung -delay_start liefert -30 statt der NUT-Konvention -1 fuer "kein Countdown aktiv"; die Ableitung steht zudem in read_missing_dynamic_values(), das vom Eaton-Protokoll nie aufgerufen wird -- der Ausschluss bleibt auch bei funktionierendem Aufruf richtig
```

- [ ] **Step 3: Dokument korrigieren**

In `docs/nut-variablen-abgleich.md`, Abschnitt „Bewusst nicht exportiert", dieselbe Präzisierung
nachziehen: der Ausschluss folgt aus dem falschen Wert, nicht (nur) aus der toten Aufrufkette.
Im Abschnitt „Deskriptor-Abgleich" den bestehenden Nachtrag zu `read_timer_data()` entsprechend
ergänzen.

- [ ] **Step 4: Tests laufen lassen**

Run: `./tests/hid_coverage_test.sh`
Expected: unverändert grün bei diesen beiden Zeilen — reine Begründungsänderung, `status` bleibt
`ausgelassen`.

- [ ] **Step 5: Committen**

```bash
git add tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv docs/nut-variablen-abgleich.md
git commit -m "docs: begruendung fuer ausgelassene timer-variablen praezisieren

Der Ausschluss von ups.timer.shutdown und ups.timer.start folgt aus einem
Ableitungsfehler (-20/-30 statt der NUT-Konvention -1), nicht nur aus der toten
Aufrufkette von read_missing_dynamic_values(). Die alte Begruendung liess sich
als 'einfach verdrahten reicht' lesen -- das stimmt nicht."
```
