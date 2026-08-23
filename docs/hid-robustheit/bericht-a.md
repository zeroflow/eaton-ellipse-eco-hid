# Bericht A — Liegengebliebene Ressourcen im USB-Transport

Blickwinkel: Welche Ressource bleibt liegen, wenn etwas schiefgeht, und kann ihr
Liegenbleiben den Transport dauerhaft stumm machen, ohne dass die Firmware abstuerzt?

Geprueft: `esphome-components/components/ups_hid/transport_esp32.cpp` (986 Zeilen) und
`transport_esp32.h` (111 Zeilen), jeder Erfolgs-, Fehler-, Timeout- und Geraet-weg-Pfad.
Gegengelesen gegen die ESP-IDF-Quellen des tatsaechlich gebauten Frameworks unter
`/home/claude/eaton/.esphome-cache/idf/frameworks/5.5.5/components/usb/` und gegen die
Build-Konfiguration `/home/claude/eaton/.esphome/build/eaton-ellipse-eco/sdkconfig.eaton-ellipse-eco`.

## Vorbemerkung: fuenf Fakten aus dem gebauten Stand, die alles Weitere tragen

Diese fuenf Punkte sind belegt, nicht vermutet, und jeder einzelne aendert die Bewertung
der Befunde. Ich stelle sie vor die Befunde, weil sie mehrfach gebraucht werden.

**F1 — Ein eingereichter Transfer hat in ESP-IDF 5.5.5 keinerlei Zeitgrenze.**
`components/usb/include/usb/usb_types_stack.h:175` sagt zum Feld, das
`transport_esp32.cpp:197`, `:292` und `:383` setzen, woertlich:
`uint32_t timeout_ms;  /**< Timeout (in milliseconds) of the packet (currently not supported yet) */`.
Eine Suche nach `timeout_ms` ueber `usb_host.c`, `usbh.c` und `hcd_dwc.c` liefert keinen
einzigen Treffer — der Wert wird nirgends gelesen. `hcd_dwc.c` enthaelt auch keinen
NAK-Zaehler und keinen eigenen Ablaufzaehler. Ein Control-Transfer, den das Geraet nicht
beantwortet, bleibt beim Stack, bis ihn jemand aktiv spuelt oder das Geraet verschwindet.

**F2 — Alle Control-Transfers eines Geraets teilen sich eine Warteschlange, und ein
neuer Transfer wird auch dann angenommen, wenn der vorige noch haengt.**
`usbh.c:1526 usbh_dev_submit_ctrl_urb()` reiht jeden Control-URB in
`dev_obj->constant.default_pipe` ein. Der einzige Ablehnungsgrund ist eine Pipe, die
nicht `HCD_PIPE_STATE_ACTIVE` ist. Eine Tiefenbegrenzung der Warteschlange gibt es nicht.
Solange die Pipe aktiv bleibt, liefert `usb_host_transfer_submit_control()` also weiter
`ESP_OK` und die Auftraege stapeln sich hinter dem haengenden.

**F3 — Der ESPHome-Loop-Task haengt an keinem Watchdog.**
`sdkconfig.eaton-ellipse-eco` hat zwar `CONFIG_ESP_TASK_WDT_INIT=y`,
`CONFIG_ESP_TASK_WDT_TIMEOUT_S=5` und `CONFIG_ESP_TASK_WDT_PANIC=y`, aber
`CONFIG_ESP_TASK_WDT_CHECK_IDLE_TASK_CPU0` und `..._CPU1` sind beide *nicht* gesetzt.
ESPHome erzeugt den Loop-Task in `components/esp32/core.cpp:39` mit
`xTaskCreateStaticPinnedToCore` und ruft nirgends `esp_task_wdt_add()`;
`arch_feed_wdt()` ist in `components/esp32/hal.h:44` nur
`inline void arch_feed_wdt() { esp_task_wdt_reset(); }`. Ein Task, der nie angemeldet
wurde, wird auch nie ueberwacht — `esp_task_wdt_reset()` liefert dann nur
`ESP_ERR_NOT_FOUND`. **Der minutenlang blockierende Hauptloop (Teil 1, Befund 4) fuehrt
auf diesem Build also zu keinem Reboot.** Das ist der Grund, warum ein liegengebliebener
Zustand hier ueberhaupt stundenlang bestehen kann, statt sich per Watchdog selbst
aufzuloesen — und es passt zur Beobachtung „kein Absturz, kein Watchdog-Reboot".

**F4 — Kein PSRAM. Der gesamte Heap ist internes SRAM.**
`CONFIG_SPIRAM` und `CONFIG_ESP32S3_SPIRAM_SUPPORT` sind nicht gesetzt. `MALLOC_CAP_DEFAULT`
und `MALLOC_CAP_DMA|MALLOC_CAP_INTERNAL` kommen damit aus demselben knappen Vorrat.

**F5 — C++-Ausnahmen sind aus; eine fehlgeschlagene Allokation bricht ab.**
`CONFIG_COMPILER_CXX_EXCEPTIONS is not set`. Der IDF-eigene Testfall
`components/cxx/test_apps/exception_no_except/` erwartet fuer genau diesen Fall
`abort() was called` und `Rebooting...`.

Zur Mengenlehre, die spaeter gebraucht wird: `EatonProtocol::read_data()` setzt pro
Zyklus **13** `read_hid_report()`-Aufrufe ab (nicht 19 — die restlichen sind
auskommentiert), und jeder davon probiert erst FEATURE, dann INPUT
(`protocol_eaton.cpp:246` und `:263`), also **bis zu 26 Control-Transfers je Zyklus**,
jeder mit `parent_->get_protocol_timeout()` = 15 s. Dazu bis zu **7**
`get_string_descriptor()`-Aufrufe aus `parse_device_information_report()` mit je 1 s.

---

## Befund A1 — KRITISCH: ein Transfer, dessen Callback nie anlaeuft, haelt Transfer, Semaphor und Kontext unbegrenzt fest

**Belegstelle:** `transport_esp32.cpp:36-64` (Referenzzaehlung), `:222-241` (GET_REPORT),
`:320-337` (SET_REPORT), `:408-462` (String-Deskriptor). Gegenbeleg F1, F2.

**Der genaue Ablauf.** Die Referenzzaehlung ist auf allen drei Pfaden korrekt — ich habe
sie Zeile fuer Zeile gegeneinander gehalten (siehe Befund A8, Negativergebnis). Sie hat
aber genau einen Ausgang: `control_transfer_done()` (`:59`). Ausser dem Zweig, auf dem
`usb_host_transfer_submit_control()` selbst scheitert (`:247`, `:338`, `:466` — dort wird
die Callback-Referenz zu Recht von Hand aufgeloest), gibt es keinen zweiten Weg, die
zweite Referenz loszuwerden.

Laeuft der Callback nie an, bleibt `refs` bei 1 und

```
ctx->sem       (xSemaphoreCreateBinary, :208 / :306 / :394)
ctx->transfer  (usb_host_transfer_alloc, :187 / :282 / :373)
ctx            (new ControlTransferCtx, :215 / :313 / :401)
```

sind fuer die Laufzeit des Geraets verloren. Der Kommentar bei `:238-240` beschreibt genau
das und nennt es die Loesung: „Der Transfer bleibt eingereiht. Nicht auf data_buffer
zugreifen und nichts freigeben -- das erledigt der Callback ueber den Refcount." Das
stimmt — **falls** der Callback laeuft. Nach F1 gibt es dafuer keine Garantie: der Stack
kennt keine Zeitgrenze fuer einen Transfer, und die Komponente ruft an keiner Stelle
`usb_host_endpoint_flush()`, `usb_host_endpoint_halt()` oder `usb_host_endpoint_clear()`
(geprueft: `grep -rn "usb_host_endpoint_" esphome-components/components/ups_hid/` findet
nichts). Der einzige Aufruf, der in der ganzen Komponente ueberhaupt spuelen koennte, ist
`usb_host_device_free_all()` in `transport_esp32.cpp:932`, und der steht im
NO_CLIENTS-Zweig von `usb_lib_task`, den es im Betrieb nicht erreicht.

**Der Selbstverstaerkungseffekt.** Nach F2 nimmt der Stack den naechsten Transfer an und
haengt ihn hinter den festsitzenden. Der naechste `hid_get_report()`-Aufruf bekommt also
`ESP_OK` von `usb_host_transfer_submit_control()` (`:222`), wartet dann die vollen 15 s
auf sein Semaphor und laesst ebenfalls alles liegen. Ein festsitzender Transfer macht aus
jedem folgenden einen weiteren festsitzenden.

**Die Kosten pro Fall.** Ausgezaehlt gegen `components/usb/usb_private.c:27 urb_alloc()`
und `private_include/usb_private.h`:

| Block | Herkunft | Groesse |
|---|---|---|
| `urb_t` | `heap_caps_calloc(..., MALLOC_CAP_DEFAULT)` | 72 B Nutzdaten (8 B TAILQ + 4 + 4 + 4 + 4 Kopf, dazu 48 B `usb_transfer_t`) + ~8 B Blockkopf |
| DMA-Datenpuffer | `heap_caps_malloc(..., MALLOC_CAP_DMA\|MALLOC_CAP_CACHE_ALIGNED\|MALLOC_CAP_INTERNAL)` | GET/SET_REPORT: `sizeof(usb_setup_packet_t) + 64` = 72 B, cache-aufgerundet, + ~8 B |
| `ControlTransferCtx` | `new`, `transport_esp32.cpp:215` | 20 B + ~8 B |
| Binaeres Semaphor | `xSemaphoreCreateBinary()` → FreeRTOS `Queue_t`, intern | ~80 B + ~8 B (geschaetzt, siehe unten) |
| **Summe je GET_REPORT** | | **~280 B**, davon ~170 B zwingend internes DMA-faehiges bzw. FreeRTOS-Heap |

Fuer `get_string_descriptor()` ist der Datenpuffer `8 + 255` = 263 B statt 72 B, macht dort
**~470 B je Fall**. Die ~80 B fuer den Semaphor sind die einzige geschaetzte Zahl in dieser
Tabelle (`sizeof(Queue_t)` habe ich nicht aus der Quelle nachgerechnet); alle uebrigen sind
aus den Strukturdefinitionen ausgezaehlt. Nach F4 kommt alles aus demselben internen SRAM.

**Der Verlauf.** Ein Lesezyklus mit festsitzendem EP0 kostet 26 × 15 s = **390 s** — ueber
sechs Minuten, in denen `update()` den Hauptloop nicht freigibt (Teil 1, Befund 4) und die
nach F3 folgenlos bleiben. Verlust pro Zyklus: 26 × 280 B ≈ **7,3 kB**, also rund
**67 kB je Stunde**. Ein ESPHome-Build mit Ethernet, API, Web-Server und NUT-Server hat
groessenordnungsmaessig 100–150 kB freien internen Heap. Rein rechnerisch ist der Heap
damit in **eineinhalb bis zweieinhalb Stunden** aufgebraucht.

**Die Folge.** Zwei Endzustaende, beide ohne Absturz:

1. `usb_host_transfer_alloc()` (`:187`) liefert `ESP_ERR_NO_MEM`, weil der DMA-faehige
   interne Heap leer ist. `hid_get_report()` kehrt dann **sofort** zurueck, statt 15 s zu
   warten. Der Hauptloop blockiert nicht mehr, die Firmware wirkt vollkommen gesund —
   Ethernet, API, Web-Server und NUT-Server antworten normal — und liest trotzdem nie
   wieder ein Byte von der USV. Das ist exakt das beschriebene Symptom.
2. Oder es trifft vorher `new ControlTransferCtx()` — siehe Befund A4, dann gibt es einen
   Reboot statt Stille.

**Zur Beweislage.** Dass die Ellipse ECO Control-Transfers unbeantwortet laesst, ist meine
Hypothese ueber die Hardware, keine Codeaussage. Sie ist allerdings nicht neu erfunden:
`transport_esp32.cpp:150-159` sperrt fuer genau dieses Verhalten bereits die Report-IDs
`0x16`, `0x30`, `0x31`, `0x40`, `0x50` („devices hang the control transfer on a handful of
report IDs; the request never completes"), und `docs/offene-punkte.md` haelt zwei
Geraeteabstuerze beim Deskriptorabruf fest, davon einen unaufgeklaerten. Der Code raeumt
also selbst ein, dass es diesen Zustand gibt — die Sperrliste deckt nur die bekannten IDs ab.

**Nur am Geraet zu klaeren:** ob der Heap tatsaechlich so faellt. Messung: waehrend des
Normalbetriebs alle 10 s `heap_caps_get_free_size(MALLOC_CAP_INTERNAL)` und
`heap_caps_get_free_size(MALLOC_CAP_DMA)` protokollieren (ESPHome bietet dafuer
`sensor: platform: debug` mit `free`/`fragmentation`, oder ein
`text_sensor: platform: template` mit `lambda`). Ein Abfall in Stufen von je ~7 kB im
Abstand von ~6,5 Minuten belegt A1 unmittelbar; ein flacher Verlauf widerlegt ihn.

---

## Befund A2 — KRITISCH: `handle_new_device()` schliesst das Geraet, ohne das Interface freizugeben — der Client behaelt es dauerhaft

**Belegstelle:** `transport_esp32.cpp:627` (Claim), `:860-861` (Aufraeumen).
Gegenbeleg: `components/usb/usb_host.c:1022-1043` und `:988-1005`.

**Der genaue Ablauf.** `handle_new_device()` claimt das HID-Interface ueber
`claim_interface()` (`:825`, darin `usb_host_interface_claim()` bei `:627`) und ruft
danach `find_endpoints()` (`:827`). Scheitert `find_endpoints()`, faellt die Funktion
durch bis zum Block „Clean up on failure":

```cpp
    // Clean up on failure
    usb_host_device_close(device_.client_hdl, device_.dev_hdl);   // :860
    device_.dev_hdl = nullptr;                                    // :861
```

Es fehlt das `usb_host_interface_release()`. Und `usb_host_device_close()` vertraegt das
nicht: `usb_host.c:1030-1042` laeuft zuerst die Interface-Liste des Clients ab und gibt
`ESP_ERR_INVALID_STATE` zurueck, sobald noch ein Interface dieses Geraets geclaimt ist:

```c
    TAILQ_FOREACH(intf_obj, &client_obj->mux_protected.interface_tailq, ...) {
        if (intf_obj->constant.dev_hdl == dev_hdl) { all_released = false; break; }
    }
    if (!all_released) { ret = ESP_ERR_INVALID_STATE; goto exit; }
```

Der Rueckgabewert wird in `:860` nicht ausgewertet. Zeile `:861` wirft danach das einzige
Handle weg, ueber das man die Freigabe je haette nachholen koennen.

**Die Folge — und das ist der Punkt.** Der Client haelt jetzt dauerhaft:
- das Interface im `interface_tailq` samt der dafuer angelegten Endpoint-Wrapper und
  HCD-Pipes (`interface_release()` in `usb_host.c` ist der einzige Weg zu
  `ep_wrapper_free()`/`interface_free()`),
- den Eintrag „Client hat Geraet an Adresse N geoeffnet"
  (`_clear_client_opened_device()` wird nur auf dem Erfolgspfad von
  `usb_host_device_close()` erreicht),
- und damit das Geraeteobjekt selbst, weil `usbh_dev_close()` nie laeuft und
  `open_count` nicht auf 0 faellt.

Und dann greift `usb_host.c:1001-1006`:

```c
    if (_check_client_opened_device(client_obj, dev_addr)) {
        // Client has already opened the device. Close it and return an error
        ret = ESP_ERR_INVALID_STATE;
```

**Jeder weitere `usb_host_device_open()`-Versuch auf derselben Adresse scheitert ab jetzt
mit `ESP_ERR_INVALID_STATE`.** In `handle_new_device()` landet das in `:789-793`:
„Failed to open device at address %d", `connection_reason` wird auf
`OPEN_FAILED: ESP_ERR_INVALID_STATE` gesetzt, die Funktion kehrt zurueck, `connected_`
bleibt false. `UpsHidComponent::update()` (`ups_hid.cpp:43-47`) sieht
`!transport_->is_connected()` und **kehrt fortan bei jedem Poll sofort zurueck** — genau
die Formulierung, die `eaton-ellipse-eco.yaml:236-237` fuer den Vorfall festhaelt:
„die Firmware lief normal weiter, las aber keine Daten mehr, und ups_hid kennt fuer diesen
Fall keinen Wiederanlauf -- update() kehrt endlos frueh zurueck."

**Warum Umstecken half und die Firmware sich nicht selbst erholte.** Weil das
Geraeteobjekt nach dem gescheiterten Close nicht freigegeben wird, bleibt seine
Busadresse belegt. Ein wiederangestecktes Geraet bekommt deshalb eine **andere** Adresse,
`_check_client_opened_device()` liefert dafuer false, `usb_host_device_open()` gelingt,
und der Aufbau laeuft durch. Ein Neustart raeumt ohnehin alles ab. Eine Erholung ohne
beides gibt es nicht — der Zustand ist stabil, still und ueberlebt jede Anzahl von Polls.
Das erklaert beide Behebungen aus dem Vorfallbericht mit demselben Mechanismus.

**Was `find_endpoints()` scheitern laesst,** ist der einzige Teil, den ich nicht aus dem
Code beweisen kann. Der einzige harte Fehlerausgang ist `device_.ep_in == 0` (`:680-681`,
„No IN endpoint found"), erreichbar, wenn
`usb_parse_endpoint_descriptor_by_index()` (`:660`) fuer alle Endpunkte `nullptr` liefert
— dann steht vorher die Warnung „Failed to parse endpoint %d" (`:676`) im Log. Ein
zweiter Weg ist ein leeres `intf_desc` (`:647-651`). Beides setzt einen Konfigurations-
deskriptor voraus, der nicht dem entspricht, was `claim_interface()` kurz zuvor gesehen
hat. **Nur am Geraet zu klaeren.** Messung: `usb_state` beobachten — der Text-Sensor
(`eaton-ellipse-eco.yaml:229-232`) traegt genau diese Unterscheidung. Steht dort im
Fehlerfall `ENDPOINTS_FAILED: No IN endpoint found` und danach dauerhaft
`OPEN_FAILED: ESP_ERR_INVALID_STATE`, ist A2 der Ausfallmechanismus. Steht dort dauerhaft
`NO_DEVICE`, ist es ein anderer.

Unabhaengig davon, ob dieser Ausloeser der richtige ist: die fehlende Freigabe in `:860`
ist ein Fehler, und ihre Folge ist eine dauerhaft blockierte Verbindung ohne Absturz.

---

## Befund A3 — HOCH: `handle_device_gone()` schliesst die Falle, statt sie zu oeffnen

**Belegstelle:** `transport_esp32.cpp:867-885`.

**Der genaue Ablauf.** Zwei Luecken auf engem Raum:

```cpp
    if (device_.dev_hdl == dev_hdl) {          // :869
        ...
        if (device_.dev_hdl) {
            usb_host_interface_release(device_.client_hdl, device_.dev_hdl, device_.interface_num);  // :881
            usb_host_device_close(device_.client_hdl, device_.dev_hdl);                              // :882
            device_.dev_hdl = nullptr;                                                               // :883
        }
```

Erstens: die Bedingung in `:869`. Nach Befund A2 steht `device_.dev_hdl` bereits auf
`nullptr`, waehrend der Client das Geraet noch offen haelt. Ein danach eintreffendes
DEV_GONE fuer genau dieses Geraet trifft die Bedingung nicht — **der gesamte
Aufraeumblock wird uebersprungen**. Auch `connected_` und der Verbindungsgrund bleiben
unangetastet. Die letzte Gelegenheit, das geleakte Interface loszuwerden, verstreicht
stillschweigend.

Zweitens: die Rueckgabewerte von `:881` und `:882` werden nicht geprueft, `:883` wirft das
Handle in jedem Fall weg. `usb_host.c interface_release()` liefert `ESP_ERR_INVALID_STATE`,
solange ein Endpunkt des Interface `num_urb_inflight != 0` oder `flags.pending` hat; wenn
`usb_host_interface_release()` scheitert, scheitert `usb_host_device_close()` aus dem in
A2 zitierten Grund zwangslaeufig mit. Ergebnis: derselbe geleakte Dauerzustand wie in A2,
nur ueber den Abzieh- statt ueber den Aufbaupfad erreicht.

**Wie wahrscheinlich ist der zweite Weg?** Die Komponente reicht auf `ep_in` nie einen
Transfer ein (`usb_host_transfer_submit()` kommt in der ganzen Komponente nicht vor), also
ist `num_urb_inflight` dort immer 0. Bleibt `flags.pending`, das der Stack setzt, wenn er
beim Verschwinden des Geraets die Endpunkte anhaelt und spuelt (`usbh.c:915-918`,
`DEV_ACTION_EPn_HALT_FLUSH`). `usb_host_client_handle_events()` arbeitet innerhalb einer
Runde zuerst `_handle_pending_ep()` ab und erst danach die Ereignisnachrichten, und
`handle_device_gone()` laeuft als eine solche Ereignisnachricht — die Reihenfolge spricht
also dafuer, dass `pending` zu diesem Zeitpunkt schon geloescht ist. Ich halte den zweiten
Weg deshalb fuer den unwahrscheinlicheren; die fehlende Rueckgabewertpruefung bleibt
trotzdem der Punkt, an dem sich ein einmaliger Fehler in einen dauerhaften verwandelt.

**Die Folge.** `handle_device_gone()` ist die einzige Stelle im laufenden Betrieb, die
geclaimte Ressourcen wieder hergibt. Sie tut das ohne jede Erfolgskontrolle und
verweigert die Arbeit ganz, sobald das Handle nicht mehr passt.

---

## Befund A4 — HOCH: `new ControlTransferCtx()` ist die einzige ungepruefte Allokation der drei Pfade

**Belegstelle:** `transport_esp32.cpp:215`, `:313`, `:401`. Gegenbeleg F5.

**Der genaue Ablauf.** Alle drei Funktionen pruefen ihre beiden anderen Allokationen sauber:

```cpp
    esp_err_t ret = usb_host_transfer_alloc(transfer_size, 0, &transfer);   // :187
    if (ret != ESP_OK) { ...; return ret; }
    SemaphoreHandle_t done_sem = xSemaphoreCreateBinary();                  // :208
    if (!done_sem) { usb_host_transfer_free(transfer); return ESP_ERR_NO_MEM; }
    auto *ctx = new ControlTransferCtx();                                   // :215  <-- ungeprueft
```

Nach F5 liefert ein fehlschlagendes `new` in diesem Build keinen `nullptr` und wirft auch
nicht, sondern landet im IDF-Stub und ruft `abort()`. Ein `if (!ctx)` waere hier also gar
kein wirksamer Schutz — die Allokation muesste `new (std::nothrow)` sein, damit die
Pruefung ueberhaupt greifen kann.

**Die Folge.** Genau in dem Zustand, den Befund A1 herbeifuehrt — erschoepfter interner
Heap —, ist das Verhalten davon abhaengig, welche der drei Allokationen zuerst scheitert.
Scheitert `usb_host_transfer_alloc()` oder `xSemaphoreCreateBinary()`, geht es still weiter
(A1, Endzustand 1). Scheitert `new`, gibt es einen Panic-Reboot ohne erkennbaren
Zusammenhang zur eigentlichen Ursache. Der Vorfall meldet keinen Reboot, also ist
vermutlich nicht dieser Zweig gelaufen — der Fall bleibt aber eine offene Falle und
verschleiert im Ernstfall die wahre Ursache.

Nebenbefund derselben Stelle: der Transferpfad allokiert bei jedem einzelnen Report neu.
Bei 26 Transfers alle 10 s sind das rund **9 Allokationspaare pro Sekunde** aus dem
internen Heap, jedes davon DMA-faehig und damit aus dem am staerksten fragmentierenden
Vorrat. Ein einziger, wiederverwendeter Transfer plus ein einziges, dauerhaftes Semaphor
je Transport wuerden dieselbe Arbeit ohne jede Laufzeitallokation erledigen. Das ist keine
Luecke im Sinne dieses Berichts, aber es ist der Grund, warum eine Luecke hier so schnell
teuer wird.

---

## Befund A5 — HOCH: der Transferpfad laeuft ohne `device_mutex_`, waehrend ein anderer Task die Handles schliesst

**Belegstelle:** `transport_esp32.cpp:141`, `:157`, `:173`, `:193-194`, `:222` gegen
`:867-883` und `:777-787`. Gegenbeleg: `components/usb/usbh.c:1058`.

**Der genaue Ablauf.** `hid_get_report()`, `hid_set_report()` und
`get_string_descriptor()` nehmen `device_mutex_` an keiner Stelle. Sie lesen
`device_.dev_hdl` (`:141`, `:193`), `device_.vendor_id` (`:155`), `device_.interface_num`
(`:182`) und `device_.client_hdl` (`:222`) roh vom Loop-Task, waehrend `handle_new_device()`
(`:777`) und `handle_device_gone()` (`:867`) dieselben Felder unter dem Mutex vom
`usb_client_task` aus beschreiben. Der Vergleich ist eindeutig: alle *anderen* Zugriffe
auf `device_` in dieser Datei nehmen das Mutex (`:129`, `:134`, `:700`) — nur die drei
Transferfunktionen nicht.

Zwei Verschraenkungen sind belegbar schaedlich:

1. **Handle wird waehrend eines fliegenden Transfers geschlossen.** Der Loop-Task hat in
   `:222` bereits eingereicht, der Client-Task laeuft in `handle_device_gone()` bis
   `usb_host_device_close()` (`:882`). Faellt dabei `open_count` auf 0, greift in
   `usbh.c:1058`:
   ```c
   assert(dev_obj->dynamic.num_ctrl_xfers_inflight == 0);  // There cannot be any control transfer in-flight
   ```
   Der Build hat `CONFIG_COMPILER_OPTIMIZATION_ASSERTION_LEVEL=2` — die Zusicherung ist
   scharf. Das waere ein Absturz, kein stiller Ausfall, passt also nicht zum Vorfall;
   es ist aber derselbe Riss, aus dem A3 seine zweite Variante bezieht.

2. **Handle wird zwischen Pruefung und Benutzung ungueltig.** `:141` prueft
   `device_.dev_hdl` auf `nullptr`, `:193` liest es erneut in `transfer->device_handle`.
   Zwischen beiden Lesevorgaengen kann `handle_device_gone()` das Geraet geschlossen haben.
   Der guenstige Fall ist `nullptr` und ein sauberes `ESP_ERR_INVALID_ARG` aus
   `usb_host_transfer_submit_control()`; der unguenstige ist ein bereits geschlossenes
   Handle, das an `usbh_dev_submit_ctrl_urb()` weitergereicht wird.

**Die Folge fuer meinen Blickwinkel:** die Zuordnung „welcher Transfer gehoert zu welchem
Geraet" ist nicht synchronisiert. Genau diese Zuordnung entscheidet aber darueber, ob der
Stack beim Verschwinden des Geraets alle liegengebliebenen Transfers findet und ihre
Callbacks abfeuert — der einzige Mechanismus, der die Leaks aus A1 je wieder freigibt.

---

## Befund A6 — MITTEL: `initialize()` kann sich auf `device_mutex_` selbst verklemmen

**Belegstelle:** `transport_esp32.cpp:76`, `:91`, `:592`, `:777`; `transport_esp32.h:70`.

**Der genaue Ablauf.** `device_mutex_` ist ein einfaches, nicht rekursives
`std::mutex` (`transport_esp32.h:70`). Der Aufrufweg:

```
initialize()                                  :75
  std::lock_guard<std::mutex> lock(...)       :76   <-- nimmt device_mutex_
  find_and_open_device()                      :91
    handle_new_device(dev_addr_list[i])       :592
      std::lock_guard<std::mutex> lock(...)   :777  <-- nimmt device_mutex_ erneut
```

Das ist ein Selbstblock. `find_and_open_device()` erreicht `:592` nur, wenn
`usb_host_device_addr_list_fill()` (`:587`) nach 100 ms Wartezeit (`:583`) schon ein
Geraet findet.

**Warum es normalerweise nicht zuschlaegt.** Zwischen dem Start von `usb_lib_task` und
dieser Abfrage liegen 100 ms (`:512`) plus 100 ms (`:583`), also rund 200 ms. Allein
`CONFIG_USB_HOST_DEBOUNCE_DELAY_MS=250` aus dem sdkconfig ist laenger als dieses Fenster,
dazu kommen Reset-Hold, Reset-Recovery und die eigentliche Enumeration. Das Fenster wird
also praktisch nie getroffen — deshalb faellt der Fehler bisher nicht auf. Er ist Bestand
und wartet auf jede Aenderung an einer dieser drei Zahlen.

**Die Folge, wenn er trifft:** der ESPHome-Loop-Task steht schon in `setup()` still. Kein
Ethernet, keine API, kein Log — und nach F3 auch kein Watchdog, der es beendet. Das
Geraet waere per Software nicht mehr erreichbar, nur ueber die Stromzufuhr. Das passt
*nicht* zum beschriebenen Vorfall (dort liefen Ethernet und API), waere aber eine
Erklaerung dafuer, dass der Neustart „erst im zweiten Anlauf" half. Ich fuehre es
ausdruecklich als Moeglichkeit, nicht als Befund zum Vorfall.

---

## Befund A7 — MITTEL: `usb_lib_task` sieht das Stoppflag nie; `teardown_usb_host()` wirft die Handles trotzdem weg

**Belegstelle:** `transport_esp32.cpp:504`, `:515`, `:528-545`, `:920-922`, `:955-981`.

**Der genaue Ablauf.** `usb_lib_task` parkt in
`usb_host_lib_handle_events(portMAX_DELAY, &event_flags)` (`:922`). Das Stoppflag
`usb_tasks_running_` steht in der `while`-Bedingung (`:920`) und wird erst wieder
ausgewertet, wenn `usb_host_lib_handle_events()` zurueckkehrt — was ohne Ereignis nie
passiert. `teardown_usb_host()` (`:528`) setzt das Flag, wartet pauschal 500 ms (`:535`)
und setzt danach **beide** Task-Handles auf `nullptr` (`:537-538`), ohne geprueft zu
haben, ob die Tasks wirklich weg sind:

- `usb_client_task` pollt alle 100 ms (`:963`, `:977`) und beendet sich tatsaechlich.
- `usb_lib_task` bleibt geparkt. Sie endet erst, wenn spaeter der
  NO_CLIENTS-Ereignisfluss (`:930-941`) laeuft — also nach `usb_host_client_deregister()`
  (`:553`), das erst *nach* der Wartezeit kommt. Bis dahin haelt sie 4 kB Stack, ihren TCB
  und die installierte USB-Host-Library, und die einzige Referenz auf sie
  (`usb_lib_task_handle_`) ist bereits verworfen.

**Wo das im Betrieb hinfuehrt.** Zwei erreichbare Verkettungen:

1. Scheitert das zweite `xTaskCreate` in `setup_usb_host()` (`:515`), setzt der Code
   `usb_tasks_running_ = false` und gibt `ESP_FAIL` zurueck — die bereits erzeugte
   `usb_lib_task` (`:504`) laeuft aber weiter, installiert die Host-Library und parkt.
   `initialize()` bricht ab, `UpsHidComponent::initialize_transport()`
   (`ups_hid.cpp:178-182`) ruft `transport_.reset()`, der Destruktor ruft `deinitialize()`,
   das wegen `initialized_ == false` sofort zurueckkehrt (`:107`) — und
   **`usb_lib_task` haelt ab jetzt einen `this`-Zeiger auf ein zerstoertes Objekt**, den
   sie in `:920` bei jedem Schleifendurchlauf dereferenziert.
2. Derselbe Ablauf, wenn `find_and_open_device()` scheitert (`:92`): `teardown_usb_host()`
   laeuft, `initialized_` bleibt false, `transport_.reset()` zerstoert das Objekt unter
   den noch laufenden Tasks weg.

**Die Folge.** Nach dem Verwerfen der Handles kann niemand mehr eine Task aufraeumen; nach
dem Zerstoeren des Transports greift eine noch laufende Task auf freigegebenen Speicher zu.
Beide Pfade sind selten (sie brauchen einen Fehlschlag beim Anlegen einer Task oder beim
Registrieren des Clients), aber beide sind Bestand und beide fuehren zu einem USB-Transport,
der nie wieder funktioniert. `teardown_usb_host()` selbst wird heute ausserdem faktisch
nicht erreicht, weil `UpsHidComponent::cleanup()` keinen Aufrufer hat
(Teil 2, Befund 12) — die zwei Pfade oben gehen an `cleanup()` vorbei.

---

## Befund A8 — Negativergebnis: die drei Kopien sind gleich, und die Deskriptoren lecken nicht

Der Auftrag verlangt ausdruecklich den Vergleich der drei Kopien und die Pruefung der
Konfigurationsdeskriptoren. Beides ergibt **keinen** Befund; ich halte es fest, weil ein
Negativergebnis hier ein Ergebnis ist.

**Die drei Kopien sind in der Referenzzaehlung identisch korrekt.** Zeile fuer Zeile
gegeneinander gehalten:

| Schritt | `hid_get_report` | `hid_set_report` | `get_string_descriptor` |
|---|---|---|---|
| Transfer allozieren, Fehler → return | :187-191 | :282-286 | :373-377 |
| Semaphor, Fehler → `usb_host_transfer_free` + return | :208-212 | :306-310 | :394-398 |
| `new ControlTransferCtx` (refs = 2) | :215 | :313 | :401 |
| Submit | :222 | :320 | :408 |
| Erfolg: Ergebnis lesen, `transfer->data_buffer` benutzen | :225-234 | :323-329 | :411-457 |
| Timeout: nichts anfassen, nichts freigeben | :236-241 | :331-336 | :459-462 |
| Submit gescheitert: Callback-Referenz aufloesen | :247 | :338 | :466 |
| Immer: eigene Referenz aufloesen | :252 | :343 | :471 |

Insbesondere der Zweig, auf den der Auftrag hinweist — `usb_host_transfer_submit_control()`
scheitert selbst — ist in allen dreien vorhanden und korrekt: `release_control_transfer_ctx()`
wird dort zweimal erreicht (einmal fuer den Callback, der nie laeuft, einmal fuer den
Aufrufer), `refs` faellt von 2 ueber 1 auf 0, Semaphor, Transfer und Kontext werden
freigegeben. Auch die Ordnung im Callback stimmt: `control_transfer_done()` (`:59-64`)
schreibt `result` und `actual_bytes`, *dann* `xSemaphoreGive()`, *dann*
`release_control_transfer_ctx()`; das Semaphor stellt die noetige Synchronisation fuer die
beiden nicht-atomaren Felder her. Und der Erfolgspfad greift auf `transfer->data_buffer`
zu, waehrend der Aufrufer seine Referenz noch haelt — kein Use-after-free.

Drei echte, aber harmlose Unterschiede: `get_string_descriptor()` wartet fest
`timing::USB_SEMAPHORE_TIMEOUT_MS` = 1000 ms (`:410`) statt des konfigurierten
`protocol_timeout` (bereits als Beobachtung in Teil 2 vermerkt); `hid_set_report()`
begrenzt `data_len` nicht (`:283`), waehrend `hid_get_report()` auf 64 deckelt (`:174`);
und `get_string_descriptor()` allokiert mit `8 + 255` Byte den mit Abstand groessten
Datenpuffer (`:374`), was den Kostenfaktor aus A1 dort auf ~470 B je Fall hebt.

**Die Konfigurationsdeskriptoren lecken nicht.** `usb_host_get_active_config_descriptor()`
(`transport_esp32.cpp:604` und `:639`) allokiert nichts:
`usb_host.c:1105-1109` reicht direkt an `usbh_dev_get_config_desc()` durch, und das ist
(`usbh.c`) nur

```c
    *config_desc_ret = dev_obj->constant.config_desc;
    return ESP_OK;
```

— ein Zeiger auf den im Geraeteobjekt zwischengespeicherten Deskriptor. Ein `free()` waere
hier sogar falsch. Kein Befund.

---

## Ressourcentabelle

Pflichtteil. Jede Ressource, die `transport_esp32.cpp` anfasst, mit Ort der Belegung, Ort
der Freigabe und der Luecke.

| Ressource | alloziert wo | freigegeben wo | Luecke |
|---|---|---|---|
| `usb_transfer_t` (URB + DMA-Puffer), GET_REPORT | `:187` | `:210` (Semaphor scheitert), sonst `:52` ueber Refcount | **A1** — laeuft der Callback nie, faellt `refs` nie auf 0; ~152 B je Fall dauerhaft weg |
| `usb_transfer_t`, SET_REPORT | `:282` | `:308`, sonst `:52` | **A1**, identisch |
| `usb_transfer_t`, String-Deskriptor | `:373` | `:396`, sonst `:52` | **A1**, ~343 B je Fall (Puffer 263 B) |
| `usb_transfer_t`, `submit_control_transfer()` | `:707` | `:740`, `:750` | Kein Leck, aber Use-after-free ohne Callback — toter Code (Teil 2, Befund 13) |
| Binaeres Semaphor, GET_REPORT | `:208` | `:49` ueber Refcount | **A1** — ~88 B je Fall aus dem FreeRTOS-Heap |
| Binaeres Semaphor, SET_REPORT | `:306` | `:49` | **A1**, identisch |
| Binaeres Semaphor, String-Deskriptor | `:394` | `:49` | **A1**, identisch |
| `ControlTransferCtx` (`new`) | `:215`, `:313`, `:401` | `delete` in `:54` ueber Refcount | **A1** (~28 B je Fall) und **A4** (ungeprueft; `abort()` bei Heapmangel, F5) |
| USB-Client (`usb_host_client_register`) | `:572` | `:553` in `teardown_usb_host()` | Praktisch nie freigegeben, weil `cleanup()` keinen Aufrufer hat (Teil 2, Befund 12) — im Dauerbetrieb ohne Folge |
| Geraetehandle (`usb_host_device_open`) | `:787` | `:802` (Info-Fehler), `:860` (allgemeines Aufraeumen), `:882` (DEV_GONE), `:547` (Teardown) | **A2** — `:860` schliesst mit noch geclaimtem Interface, `usb_host_device_close()` liefert `ESP_ERR_INVALID_STATE`, Ergebnis ignoriert, Handle in `:861` verworfen. **A3** — `:882` ohne Erfolgspruefung, und `:869` ueberspringt alles, sobald das Handle nicht mehr passt |
| HID-Interface (`usb_host_interface_claim`) | `:627` | `:881` (DEV_GONE), `:546` (Teardown) | **A2** — auf dem Fehlerpfad von `handle_new_device()` (`:827` → `:860`) fehlt die Freigabe vollstaendig. Interface, Endpoint-Wrapper und HCD-Pipes bleiben dauerhaft belegt |
| Endpoint-Pipes des Interface | implizit in `usb_host_interface_claim` (`:627`) | implizit in `usb_host_interface_release` | **A2** — teilen das Schicksal des Interface |
| Konfigurationsdeskriptor | `:604`, `:639` | — (keine Allokation) | Keine — **A8**, aus `usbh.c` belegt |
| Geraetedeskriptor (`usb_host_get_device_descriptor`) | `:812` | — (keine Allokation, Zeiger auf Geraeteobjekt) | Keine |
| `usb_lib_task` (4 kB Stack + TCB) | `:504` | `vTaskDelete(nullptr)` in `:910` / `:952` | **A7** — sieht `usb_tasks_running_` wegen `portMAX_DELAY` (`:922`) nicht; `:538` verwirft das Handle nach 500 ms unabhaengig davon |
| `usb_client_task` (6 kB Stack + TCB) | `:515` | `vTaskDelete(nullptr)` in `:981` | Beendet sich korrekt (100-ms-Poll). Aber: `:537` verwirft das Handle ohne Nachweis, und nach `transport_.reset()` dereferenziert sie `this` (**A7**) |
| USB-Host-Library (`usb_host_install`) | `:906` | `:949` | Wird nur ueber den NO_CLIENTS-Weg erreicht; nach einem gescheiterten `setup_usb_host()` bleibt sie installiert (**A7**) |
| `device_mutex_` | — | — | **A6** — rekursiv genommen ueber `:76` → `:91` → `:592` → `:777`; **A5** — vom Transferpfad gar nicht genommen |

---

## Was ich nicht klaeren konnte

- **Ob die Ellipse ECO Control-Transfers unbeantwortet liegen laesst.** Das ist die
  Hypothese, auf der A1 steht. Der Code selbst geht bereits davon aus
  (`transport_esp32.cpp:150-159` sperrt fuenf Report-IDs mit genau dieser Begruendung),
  aber ein Beweis fuer weitere IDs fehlt. *Nur am Geraet zu klaeren:* freien internen und
  DMA-faehigen Heap alle 10 s protokollieren und auf Stufen von ~7 kB im Abstand von
  ~6,5 Minuten pruefen.
- **Was `find_endpoints()` im Vorfall scheitern liess** — der Ausloeser fuer A2. *Nur am
  Geraet zu klaeren:* `usb_state` beobachten; erwartet wird einmalig
  `ENDPOINTS_FAILED: No IN endpoint found` (mit vorangehender „Failed to parse endpoint"-
  Warnung im Log) und danach dauerhaft `OPEN_FAILED: ESP_ERR_INVALID_STATE`.
- **`sizeof(Queue_t)`** habe ich nicht aus der FreeRTOS-Quelle nachgerechnet; die ~80 B
  fuer ein binaeres Semaphor sind die einzige geschaetzte Zahl in der Kostentabelle. Sie
  aendert die Groessenordnung nicht.
- **Die genaue Reihenfolge**, in der der Stack beim Verschwinden eines Geraets EP0 spuelt
  und das DEV_GONE zustellt, habe ich aus `usbh.c:915-918` und
  `usb_host.c usb_host_client_handle_events()` gelesen (erst `_handle_pending_ep()`, dann
  fertige Control-Transfers, dann Ereignisnachrichten). Das spricht dafuer, dass ein
  Abziehen des Kabels alle liegengebliebenen Transfers zurueckgibt — was erklaeren wuerde,
  warum Umstecken half. Ich habe es nicht am Geraet nachgemessen.

---

## Ausserhalb meines Blickwinkels

Aufgefallen, aber nicht ausgearbeitet — gehoert zu B, C oder D:

1. **`mark_failed()` als endgueltige Sackgasse** (`ups_hid.cpp:60-63`): nach sechs
   gescheiterten Protokollerkennungen wird die Komponente als FAILED markiert; ESPHome
   ruft `update()` danach nie wieder auf. Auch ein spaeter wieder gesundes USB-Geraet
   holt die Komponente nicht zurueck. Zweiter, voellig unabhaengiger Weg zu „lebt, liest
   nichts". → B.
2. **`usb_host_client_handle_events(client_hdl, timing::USB_CLIENT_EVENT_TIMEOUT_MS)`**
   (`transport_esp32.cpp:963`): der zweite Parameter ist laut IDF-Signatur `TickType_t`,
   uebergeben wird ein Millisekundenwert. Auf diesem Build ist das folgenlos, weil
   `CONFIG_FREERTOS_HZ=1000` gilt und 100 Ticks zufaellig 100 ms sind. Bei der
   IDF-Voreinstellung von 100 Hz waeren es 1000 ms. → C.
3. **`CONFIG_USB_HOST_CONTROL_TRANSFER_MAX_SIZE=256`** gegen die 263 Byte, die
   `get_string_descriptor()` in `:372` anfordert — ich habe nicht zu Ende verfolgt, ob
   diese Grenze Client-Submits ueberhaupt betrifft. → C.
4. **`assert(num_ctrl_xfers_inflight == 0)` in `usbh.c:1058`** ist auf diesem Build scharf
   (`ASSERTION_LEVEL=2`). Ob und wann sie im Vorfall gefeuert hat, liesse sich aus einem
   Panic-Log entscheiden. → D.
5. **Die Report-ID-Sperrliste** (`transport_esp32.cpp:150-159`) deckt fuenf IDs ab.
   `read_data()` fragt 13 andere ab. Ob eine davon dasselbe Verhalten zeigt, waere aus
   den abgelegten Logs zu belegen. → D.
6. **`get_protocol_timeout()` = 15 s** aus `eaton-ellipse-eco.yaml` ist der Faktor, der
   aus 26 Fehlversuchen 390 Sekunden macht. Die Frage, welcher Wert richtig waere,
   gehoert zur Erholungsstrategie. → B.
