# Blickwinkel C — Vertrag der ESP-IDF-USB-Host-API

## Quellenlage

Die IDF-Quellen sind vorhanden und es sind **genau die, gegen die diese Firmware baut**:

- `/home/claude/eaton/.esphome/idedata/eaton-ellipse-eco.json` fuehrt als Include-Pfad
  `/cache/idf/frameworks/5.5.5/components/usb/include`.
- Das entspricht `/home/claude/eaton/.esphome-cache/idf/frameworks/5.5.5/`,
  `version.txt` = **`v5.5.5`**.

Alle API-Aussagen unten sind an dieser Version belegt. Kuerzel im Text:

- `IDF/` = `/home/claude/eaton/.esphome-cache/idf/frameworks/5.5.5/`
- `T/` = `/home/claude/eaton/esphome-components/components/ups_hid/transport_esp32.cpp`

Kein Netzzugriff noetig, keine Aussage aus dem Gedaechtnis. Wo ich etwas nicht belegen
konnte, steht das ausdruecklich dabei.

Relevante Konfiguration dieses Builds
(`/home/claude/eaton/.esphome/build/eaton-ellipse-eco/sdkconfig.eaton-ellipse-eco`):
`CONFIG_USB_HOST_CONTROL_TRANSFER_MAX_SIZE=256` (:2170), `CONFIG_USB_HOST_DEBOUNCE_DELAY_MS=250`
(:2182), `RESET_HOLD_MS=30` (:2183), `RESET_RECOVERY_MS=30` (:2184),
`SET_ADDR_RECOVERY_MS=10` (:2185), `CONFIG_USB_HOST_HUBS_SUPPORTED` aus (:2188),
`CONFIG_FREERTOS_HZ=1000` (:1499).

---

# Teil 1 — Vertragspruefung des Bestandscodes

## C1 — KRITISCH — `transfer->timeout_ms` ist wirkungslos; ein unbeantworteter Control-Transfer bleibt fuer immer eingereiht

**Belegstelle Code:** `T/:197` (GET_REPORT), `T/:292` (SET_REPORT), `T/:383` (String-Deskriptor),
`T/:736` (der tote `submit_control_transfer`).

**Beleg Vertrag:** `IDF/components/usb/include/usb/usb_types_stack.h:175`

```c
uint32_t timeout_ms;   /**< Timeout (in milliseconds) of the packet (currently not supported yet) */
```

Und der Gegenbeweis aus der Quelle: eine Volltextsuche nach `timeout_ms` ueber
`IDF/components/usb/` (ohne `test_apps`/`host_test`) findet **genau diese eine Zeile** — die
Deklaration. Kein Leser. Weder `usb_host.c`, noch `usbh.c`, noch `hcd_dwc.c` werten das Feld
aus. Dasselbe fuer den zugehoerigen Statuswert: `USB_TRANSFER_STATUS_TIMED_OUT`
(`usb_types_stack.h:103`) wird von **keiner** Stelle des Stacks je gesetzt; die einzige Stelle,
die `transfer->status` bei einem Fehler vergibt, ist `_buffer_parse_error()`
(`IDF/components/usb/hcd_dwc.c:2506-2529`) und sie kennt nur `CANCELED`, `NO_DEVICE`, `ERROR`,
`OVERFLOW`, `STALL`.

**Was das heisst.** Der Host-Stack bricht einen Control-Transfer nur ab, wenn die *Hardware*
einen Fehler meldet. Die Fehlerklassen sind abschliessend in
`IDF/components/hal/include/hal/usb_dwc_hal.h` (`usb_dwc_hal_chan_error_t`) aufgezaehlt:
drei aufeinanderfolgende Transaktionsfehler (`XCS_XACT`, z. B. gar keine Antwort oder CRC),
`BNA`, Babble, `STALL`. Ein Geraet, das **antwortet, aber mit NAK** — die normale
Flusskontrolle von USB — faellt in keine davon. Der DWC-Kanal wiederholt den Deskriptor
schlicht weiter; es gibt in der HAL keinen NAK-Zaehler.

Folge fuer diese Firmware: laeuft `xSemaphoreTake()` in `T/:224` in seinen Timeout, bleibt der
Transfer beim Stack eingereiht und der Callback laeuft **nie**. Der Refcount-Entwurf
(`T/:36-65`) ist gegen den *verspaeteten* Callback korrekt — gegen den *ausbleibenden* ist er es
nicht: `ControlTransferCtx`, Semaphor und `usb_transfer_t` (`T/:215-217`) bleiben dauerhaft
belegt. `read_data()` setzt je Poll bis zu 19 Reports mit je zwei Versuchen ab; bei
`update_interval: 10s` sind das im Dauerzustand einige hundert Byte Heap pro Sekunde, die nie
zurueckkommen.

Das ist der Kern des Vorfalls, soweit er aus der API erklaerbar ist: **die API gibt kein
Zeitlimit fuer Control-Transfers her, und der Aufrufer hat kein Mittel, den Transfer
nachtraeglich loszuwerden** (siehe C2).

## C2 — KRITISCH — es gibt keine oeffentliche API, um einen eingereihten Control-Transfer auf EP0 abzubrechen

**Negativergebnis, sauber belegt.**

`usb_host_endpoint_halt()` / `_flush()` / `_clear()`
(`IDF/components/usb/include/usb/usb_host.h:540 / 560 / 580`) gehen in ihrer Implementierung
(`IDF/components/usb/usb_host.c:1520-1576`) allesamt zuerst durch `usbh_ep_get_handle()`, und
diese Funktion prueft (`IDF/components/usb/usbh.c:1486` → `usbh.c:197-207`):

```c
static inline bool check_ep_addr(uint8_t bEndpointAddress)
{
    /*
    Check that the bEndpointAddress is valid
    - Must be <= EP_NUM_MAX (e.g., 16)
    - Must be >= EP_NUM_MIN (e.g., 1).
    - EP0 is the owned/managed by USBH, thus must never by directly addressed by users
      (see USB 2.0 section 10.5.1.2)
    */
    uint8_t addr = bEndpointAddress & USB_B_ENDPOINT_ADDRESS_EP_NUM_MASK;
    return (addr >= EP_NUM_MIN) && (addr <= EP_NUM_MAX);
}
```

`usb_host_endpoint_halt(dev_hdl, 0)` liefert also `ESP_ERR_INVALID_ARG`, ohne den Bus zu
beruehren. Dasselbe fuer `_flush` und `_clear`. **EP0 gehoert dem Stack; der Anwender kann dort
nichts abbrechen, freiraeumen oder zuruecksetzen.**

Der einzige Weg, einen haengenden EP0-Transfer zurueckzubekommen, ist ein Ereignis, das den
Stack selbst dazu bringt, EP0 zu spuelen: ein Geraetefehler, eine Trennung, oder ein
Abschalten des Root-Ports (Teil 2, Massnahme 5).

## C3 — HOCH — die Client-API wird aus drei Tasks bedient; die Doku verlangt genau einen

**Beleg Vertrag:** `IDF/docs/en/api-reference/peripherals/usb_host.rst:89`

> „A client of the Host Library is a software component […] Generally, each client has a
> one-to-one relation with a task. This implies that **all Client API calls pertaining to a
> specific client must originate from the context of the same task.**"

„Client API" ist genau die Teilmenge, die eine `usb_host_client_handle_t` nimmt oder auf ein
vom Client geoeffnetes Geraet wirkt (`usb_host.rst:80-83`).

**Ist-Zustand.** Aufrufe auf `device_.client_hdl` verteilen sich auf:

| Task | Aufrufe |
|---|---|
| ESPHome-Loop (`update()`) | `usb_host_transfer_submit_control` `T/:222`, `T/:320`, `T/:408`, `T/:738` |
| ESPHome-Loop (`setup()` → `initialize()`) | `usb_host_client_register` `T/:572`, `usb_host_device_addr_list_fill` `T/:587`, `handle_new_device()` `T/:592` → `usb_host_device_open` `T/:787`, `usb_host_interface_claim` `T/:627`, `usb_host_device_close` `T/:802`/`:860` |
| ESPHome-Loop (`deinitialize()`) | `usb_host_interface_release` `T/:546`, `usb_host_device_close` `T/:547`, `usb_host_client_deregister` `T/:553` |
| `usb_client_task` | `usb_host_client_handle_events` `T/:963` und alles aus dem Ereignis-Callback: `handle_new_device()` / `handle_device_gone()` `T/:760`/`:765` |
| `usb_lib_task` | `usb_host_install` `T/:906`, `usb_host_lib_handle_events` `T/:922`, `usb_host_device_free_all` `T/:932`, `usb_host_uninstall` `T/:949` (das ist die Library-API und dort korrekt) |

`handle_new_device()` wird also **aus zwei Tasks** gerufen (Loop bei `T/:592`, Client-Task ueber
den Callback bei `T/:760`) und macht dort `device_open` + `interface_claim`.

**Einordnung — wichtig, damit die Synthese das richtig gewichtet.** Die Doku verbietet es, die
Implementierung von v5.5.5 haelt es in den heute genutzten Faellen aber aus:

- `usb_host_transfer_submit_control()` (`usb_host.c:1643-1666`) fasst das Client-Objekt nur
  ueber ein einzelnes Feld (`urb_obj->usb_host_client`) an und reicht sofort an
  `usbh_dev_submit_ctrl_urb()` weiter, das seinerseits kritische Abschnitte benutzt
  (`usbh.c:1526-1559`). Ein Submit vom Loop-Task, waehrend `usb_host_client_handle_events()`
  auf dem Client-Task laeuft, ist damit **in der Praxis nicht die Ursache des Vorfalls**.
- Die IDF selbst rechnet sogar ausdruecklich mit Aufrufen aus fremden Tasks: der Kommentar in
  `usb_host_interface_release()` (`usb_host.c:1486-1494`) spricht wortwoertlich von „in case it
  is handled from low priority task and we are calling this function from a high priority task"
  und legt dafuer ein `vTaskDelay(10)` ein.

Trotzdem HOCH: es ist keine zugesicherte Eigenschaft, es ist an keiner Stelle im Code als
bewusste Entscheidung dokumentiert, und jede Erholungsstufe, die `close`/`open`/`deregister`
anfasst, verlaesst genau diesen Toleranzbereich (C8, Teil 2 Massnahmen 2 und 3). Die saubere
Form waere, alle Client-API-Aufrufe auf `usb_client_task` zu buendeln und dem Loop-Task nur
noch eine Auftragswarteschlange zu geben — was zugleich die Randbedingung „Hauptloop darf nicht
blockieren" erfuellt.

## C4 — HOCH — `device_.dev_hdl` und `device_.client_hdl` werden im Loop-Task ohne `device_mutex_` gelesen; Fenster fuer einen Zugriff auf ein freigegebenes Geraeteobjekt

**Belegstelle Code:** `T/:141` (Nullpruefung), `T/:194` (Zuweisung an den Transfer), `T/:222`
(Submit) — alle drei ohne `device_mutex_`. Dasselbe Muster in `hid_set_report` (`T/:259`,
`:289`, `:320`) und `get_string_descriptor` (`T/:351`, `:380`, `:408`).
Gegenspieler: `handle_device_gone()` nimmt den Mutex (`T/:867`) und nullt `dev_hdl` erst
**nach** `usb_host_device_close()` (`T/:881-883`), auf dem Client-Task.

**Beleg Vertrag:** Schliesst der letzte Halter ein Geraet, das bereits als „gone" markiert ist,
setzt `usbh_dev_close()` die Aktion `DEV_ACTION_FREE` (`IDF/components/usb/usbh.c:1056-1063`);
`handle_free()` (`usbh.c:585ff`) und `device_free()` (`usbh.c:405-432`) geben das
`device_t`-Objekt anschliessend mit `heap_caps_free()` frei.
`usb_host_transfer_submit_control()` dereferenziert `transfer->device_handle` ungeprueft
(`usb_host.c:1651` → `usbh.c:1529-1538`).

**Ablauf des Fensters.** Loop-Task passiert `T/:141` (Handle noch gueltig) → Client-Task
verarbeitet DEV_GONE, schliesst und das Objekt wird freigegeben → Loop-Task submittet bei
`T/:222` mit einem Handle auf freigegebenen Speicher. Das ist ein Use-after-free, das **nicht**
mit dem bereits bekannten und behobenen aus `code-review-hid-nut.md`, Teil 1, Befund 2
identisch ist: dort ging es um den Transferkontext, hier um das Geraeteobjekt selbst.

Nebenbefund derselben Art, in `code-review-hid-nut.md` bereits als Beobachtung vermerkt und
hier nur erwaehnt, weil er dieselbe Wurzel hat: `usb_client_task` liest `device_.client_hdl`
ebenfalls ungeschuetzt (`T/:961`, `T/:963`).

Diese Klasse erklaert einen **Absturz**, nicht das beobachtete stille Verstummen — sie gehoert
trotzdem hierher, weil jede Erholungsstufe, die das Geraet schliesst, das Fenster verbreitert.

## C5 — HOCH — `control_transfer_done()` wirft die einzige Information weg, die eine gezielte Erholung erlauben wuerde

**Belegstelle Code:** `T/:61`

```cpp
c->result = (t->status == USB_TRANSFER_STATUS_COMPLETED) ? ESP_OK : ESP_FAIL;
```

**Beleg Vertrag:** `IDF/components/usb/include/usb/usb_types_stack.h:96-105` definiert acht
Statuswerte; fuer Control-Transfers auf EP0 sind ueber `_buffer_parse_error()`
(`hcd_dwc.c:2506-2529`) und `_pipe_cmd_flush()` (`hcd_dwc.c:1807-1820`) tatsaechlich
erreichbar:

| Status | Bedeutung fuer den Aufrufer | richtige Reaktion |
|---|---|---|
| `COMPLETED` | erfolgreich, ggf. kurz | Daten uebernehmen |
| `ERROR` | drei aufeinanderfolgende Transaktionsfehler (keine Antwort, CRC) | Wiederholung sinnvoll; Verbindung wackelt |
| `STALL` | das Geraet lehnt **genau diese Anfrage** ab; Bus intakt | diesen Report nicht mehr abfragen, sonst weiterarbeiten |
| `OVERFLOW` | Babble, mehr Daten als angefordert | Puffer/`wLength` falsch |
| `CANCELED` | gespuelt bei noch gueltigem Port | Neuversuch nach dem Aufraeumen |
| `NO_DEVICE` | gespuelt, weil der Port weg ist | Geraet ist wirklich fort; auf NEW_DEV warten |

Alle sechs kommen als `ESP_FAIL` beim Aufrufer an. Fuer die Sperrliste in `hid_get_report`
(`T/:155-167`, die fuenf Eaton-Report-IDs) waere `STALL` genau das Signal gewesen, das die
fest verdrahtete Liste ueberfluessig macht: ein Geraet, das einen Report nicht kennt, stallt
ihn — und der Stack raeumt danach von selbst auf (siehe unten). Und `NO_DEVICE` vs. `STALL`
ist genau die Unterscheidung „Geraet ist fort" gegen „Geraet lebt, mag nur diese Frage nicht",
die eine gestufte Erholung braucht.

**Entkraeftete Hypothese — bitte in der Synthese so uebernehmen.** Der Auftrag vermutet, ein
nicht geraeumter STALL auf EP0 sei ein Kandidat fuer „liest nie wieder". **Das ist er nicht.**
`ep0_pipe_callback()` (`IDF/components/usb/usbh.c:438-482`) faengt das selbst ab:

```c
case HCD_PIPE_EVENT_ERROR_STALL:
    // EP0's pipe encountered a "protocol stall". We just need to dequeue URBs then make the pipe active again
    action_flags = DEV_ACTION_EP0_DEQUEUE | DEV_ACTION_EP0_CLEAR;
```

und bei Uebertragungsfehlern zusaetzlich `DEV_ACTION_EP0_FLUSH` (`usbh.c:447-458`). Abgearbeitet
wird das in `usbh_process()` in fester Reihenfolge FLUSH → DEQUEUE → CLEAR
(`usbh.c:748-756`), angestossen ueber `proc_req_cb` aus `usb_host_lib_handle_events()`.
Der Stack raeumt EP0 also **selbsttaetig** frei und macht die Pipe wieder aktiv — solange
`usb_lib_task` weiterlaeuft, was es hier tut. Ein Anwenderaufruf von
`usb_host_endpoint_clear()` waere fuer EP0 ohnehin unmoeglich (C2).

Damit faellt STALL als Erklaerung fuer den Vorfall aus, und C1 (NAK / gar keine Reaktion,
keine Fehlerklasse, kein Callback) bleibt als API-seitige Erklaerung uebrig.

## C6 — HOCH — die API kennt kein Ereignis fuer „haengt am Bus, antwortet aber nicht", und keinen Rueckweg ohne neue Enumeration

**Beleg Vertrag:** `IDF/components/usb/include/usb/usb_host.h:47-50` — es gibt **genau zwei**
Client-Ereignisse:

```c
USB_HOST_CLIENT_EVENT_NEW_DEV,   /**< A new device has been enumerated and added to the USB Host Library */
USB_HOST_CLIENT_EVENT_DEV_GONE,  /**< A device opened by the client is now gone */
```

`usb_client_event_callback()` (`T/:754-772`) behandelt beide; der `default`-Zweig ist reine
Vorsorge und kann in v5.5.5 nicht auslaufen. **Der Code ist hier vollstaendig — der Vertrag
gibt nicht mehr her.**

Daraus folgen zwei Dinge, die zusammen den beobachteten Zustand erklaeren:

1. **Ein Geraet, das Strom zieht, seinen Pullup haelt und SOF beantwortet, aber auf
   Control-Transfers nicht mehr reagiert, erzeugt kein Ereignis.** DEV_GONE entsteht
   ausschliesslich aus einer Trennung am Port (`usbh.c:911-918`, gesetzt vom Hub-Treiber).
   `is_connected()` (`T/:124`) bleibt darum wahr, waehrend nichts mehr gelesen wird — und in
   `ups_hid.cpp:43` faellt der Poll nicht einmal in den „warte auf Geraet"-Zweig.
2. **Faellt `connected_` dagegen einmal** (`T/:871`), fuehrt zurueck **nur** ein neues NEW_DEV.
   NEW_DEV wird aber nur nach einer erfolgreichen Enumeration erzeugt. In `transport_esp32.cpp`
   gibt es keinen einzigen Wiederanlaufpfad: `find_and_open_device()` (`T/:561`) laeuft genau
   einmal aus `initialize()`, `usb_host_device_addr_list_fill()` (`T/:587`) wird genau einmal
   gerufen, und `ups_hid.cpp:43-48` kehrt danach bei jedem Poll still mit einem `ESP_LOGD`
   zurueck.

Punkt 2 passt exakt auf das beobachtete Bild: Firmware laeuft normal weiter, kein Absturz, kein
Log-Sturm, eine `DEBUG`-Zeile alle zehn Sekunden — behoben durch Umstecken (neue Enumeration →
NEW_DEV) oder durch Neustart. Das gehoert der Sache nach zu Blickwinkel B; ich fuehre es hier,
weil die API-Seite die Aussage traegt: **die Ereignisschiene hat fuer diesen Zustand keinen
Rueckweg, und der Vertrag bietet an ihrer Stelle nur das aktive Nachsehen**
(`usb_host_device_addr_list_fill()`, Doku-Lebenszyklus Schritt 3a, `usb_host.rst:349`).

## C7 — MITTEL — die Abbau-Reihenfolge des Vertrags wird nicht eingehalten, und drei Rueckgabewerte werden verworfen

**Beleg Vertrag:** `usb_host.h:171-177` (`usb_host_uninstall`):

> „- All clients must have been deregistered before calling this function
>  - All devices must have been freed by calling usb_host_device_free_all() and receiving the
>    USB_HOST_LIB_EVENT_FLAGS_ALL_FREE event flag"

sowie die Schritte 6-9 in `usb_host.rst:196-207`.

**Ist-Zustand, Punkt fuer Punkt:**

- Die *innere* Reihenfolge in `teardown_usb_host()` ist richtig: `usb_host_interface_release`
  (`T/:546`) → `usb_host_device_close` (`T/:547`) → `usb_host_client_deregister` (`T/:553`).
  Das deckt sich mit `usb_host.h:346` („claimed interfaces must also be released") und
  `usb_host.h:270-273` („must have closed all previously opened devices").
- **Der Rueckgabewert von `usb_host_client_deregister()` wird verworfen** (`T/:553`). Die
  Implementierung liefert `ESP_ERR_INVALID_STATE`, wenn noch Endpunkte anhaengen, noch fertige
  Control-Transfers in der Warteschlange liegen, noch Interfaces geclaimt sind, noch ein Geraet
  offen ist oder der Client gerade Ereignisse verarbeitet (`usb_host.c:872-891`). **Der Header
  dokumentiert diesen Rueckgabewert nicht** (`usb_host.h:270-276` nennt nur `ESP_OK` und
  `ESP_ERR_INVALID_ARG`) — eine Luecke im Vertrag selbst. Scheitert die Abmeldung, bleibt der
  Client stehen, `device_.client_hdl` wird trotzdem genullt (`T/:554`) und niemand merkt es.
- **Die feste Wartezeit von 500 ms (`T/:535`) traegt nicht** — das steht bereits als Beobachtung
  in `docs/code-review-hid-nut.md` und ich melde es nicht neu. Der Vertragsgrund dafuer gehoert
  aber hierher: `usb_lib_task` parkt in `usb_host_lib_handle_events(portMAX_DELAY, …)`
  (`T/:922`) und kann das Stoppflag nicht sehen. Der Vertrag haelt dafuer ausdruecklich zwei
  Funktionen bereit — `usb_host_lib_unblock()` (`usb_host.h:215`) und
  `usb_host_client_unblock()` (`usb_host.h:309`, mit dem Hinweis „useful when need to unblock a
  client in order to deregister it"). **Beide werden in der Komponente nirgends benutzt.**
- **Die Schleifenbedingung reisst die Abbau-Reihenfolge auf.** `T/:920` lautet
  `while (has_clients && transport->usb_tasks_running_.load())`. Faellt das Flag von aussen,
  verlaesst der Task die Schleife, **ohne je `usb_host_device_free_all()` gerufen zu haben**,
  und ruft direkt `usb_host_uninstall()` (`T/:949`). Dessen Vorbedingung
  (`usb_host.c:620-626`: keine ausstehenden Prozessflags, keine Lib-Ereignisflags, keine
  gesetzten Flags) ist dann verletzt → `ESP_ERR_INVALID_STATE`, **ebenfalls verworfen**. Die
  Bibliothek bliebe installiert und die PHY aktiv, waehrend beide Tasks weg sind — ein Zustand,
  aus dem `initialize()` nicht mehr sauber herauskommt.
- **Der Fehlerzweig von `usb_host_device_free_all()` ist zu grob.** `T/:932-938` behandelt jeden
  Nicht-`ESP_OK`-Rueckgabewert als „auf ALL_FREE warten". `usb_host.h:359-363` unterscheidet
  aber `ESP_ERR_NOT_FINISHED` („warten") von `ESP_ERR_INVALID_STATE` („Client must be
  deregistered") — beim zweiten wartet der Code auf ein Ereignis, das nie kommt.

Das alles ist heute unerreichbar, weil `cleanup()` nie laeuft (bekannt aus
`code-review-hid-nut.md`, Teil 2, Befund 12). Ich melde es trotzdem als MITTEL, weil **genau
dieser Pfad jede Erholungsstufe traegt, die den Stack anfasst** (Teil 2, Massnahmen 3 und 4).
Wer den Wiederanlauf baut, ohne C7 vorher zu reparieren, baut ihn auf einem Abbau, der schon
im Bestand nicht vertragsgemaess ist.

## C8 — MITTEL — `usb_host_device_close()` aus dem falschen Task kann eine `assert()`-Abschaltung ausloesen (zweiter assert neben `hcd_urb_dequeue()`)

**Beleg Vertrag:** `IDF/components/usb/usbh.c:1058`

```c
if (dev_obj->dynamic.open_count == 0) {
    // Sanity check.
    assert(dev_obj->dynamic.num_ctrl_xfers_inflight == 0);  // There cannot be any control transfer in-flight
```

Der Zaehler wird beim Submit erhoeht (`usbh.c:1538`) und erst in `handle_ep0_dequeue()`
gesenkt (`usbh.c:562`) — also auf dem Daemon-Task, wenn der Stack die URBs tatsaechlich
zurueckgeholt hat.

**Warum der heutige DEV_GONE-Pfad sicher ist** (das ist die gute Nachricht und sie ist
belegbar): bei einer Trennung setzt usbh in einem Zug
`DEV_ACTION_EP0_FLUSH | DEV_ACTION_EP0_DEQUEUE | DEV_ACTION_PROP_GONE_EVT`
(`usbh.c:916-918`) und arbeitet sie in genau dieser Reihenfolge ab (`usbh.c:748-757`). Die
Transfer-Callbacks werden also **vor** dem DEV_GONE-Ereignis eingereiht, und
`usb_host_client_handle_events()` verarbeitet fertige Control-Transfers (`usb_host.c:938-951`)
**vor** den Ereignisnachrichten (`usb_host.c:953-960`). Wenn `handle_device_gone()` (`T/:864`)
laeuft, ist `num_ctrl_xfers_inflight` bereits null. Solange also alles auf dem Client-Task
passiert, greift der assert nicht.

**Wo er greift:** sobald `usb_host_device_close()` von einem *anderen* Task gerufen wird,
waehrend der Loop-Task noch einen Transfer offen hat. Das ist heute `teardown_usb_host()`
(`T/:547`, toter Pfad) — und es waere jede kuenftige Stufe „Geraet schliessen und neu
oeffnen", wenn sie auf dem Loop-Task oder aus einem Timer heraus gebaut wird.

Das ist der **zweite** `assert()` im Stack, der dieses Geraet abschalten kann. Der erste,
`hcd_urb_dequeue()`, ist in v5.5.5 unveraendert an der aus `docs/offene-punkte.md` bekannten
Stelle: `IDF/components/usb/hcd_dwc.c:2661`

```c
assert(urb->hcd_ptr == (void *)pipe && urb->hcd_var == URB_HCD_STATE_DONE);
```

— er feuert, wenn die reservierten Felder eines URB ueberschrieben wurden, also wenn ein noch
laufender Transfer freigegeben oder wiederverwendet wurde.

**Hypothese, ausdruecklich nicht belegt:** C8 ist ein plausibler Kandidat fuer den in
`docs/offene-punkte.md` als unaufgeklaert vermerkten *zweiten* Geraeteabsturz. Belegen laesst
sich das nur mit dem Backtrace jenes Absturzes; liegt der nicht vor, bleibt es eine Vermutung.

## C9 — NIEDRIG — Einheitenverwechslung bei `usb_host_client_handle_events()`

`T/:963` uebergibt `timing::USB_CLIENT_EVENT_TIMEOUT_MS` = `100`
(`constants_ups.h:26`) an einen Parameter, der `TickType_t timeout_ticks` heisst
(`usb_host.h:295`). Das ergibt nur deshalb die beabsichtigten 100 ms, weil dieser Build mit
`CONFIG_FREERTOS_HZ=1000` laeuft (`sdkconfig.eaton-ellipse-eco:1499`). Bei der IDF-Voreinstellung
von 100 Hz waeren es 1000 ms. Richtig waere `pdMS_TO_TICKS(...)`.
`usb_host_lib_handle_events(portMAX_DELAY, ...)` (`T/:922`) ist dagegen korrekt.

## C10 — NIEDRIG — die gefundenen Endpunkte werden nie benutzt

`find_endpoints()` (`T/:637-694`) ermittelt `ep_in`/`ep_out` samt Paketgroessen, aber es gibt in
der gesamten Komponente keinen einzigen `usb_host_transfer_submit()` (nur
`usb_host_transfer_submit_control()`). Der gesamte Datenverkehr laeuft ueber EP0.

Zwei Folgen, beide vertragsrelevant:

- **Positiv:** Schritt 5a des Doku-Lebenszyklus („Stop any previously submitted transfers to the
  device's endpoints by calling `usb_host_endpoint_halt` and `usb_host_endpoint_flush`",
  `usb_host.rst:359`) ist hier gegenstandslos. Dass `handle_device_gone()` (`T/:864-893`) diese
  beiden Aufrufe nicht macht, ist **kein** Befund — es gibt keine EP-N-Transfers zu stoppen, und
  fuer EP0 waere es nicht einmal moeglich (C2).
- **Negativ:** die HID-Interrupt-IN-Pipe wird nicht genutzt. Ein Geraet, das eine
  Zustandsaenderung von sich aus melden koennte, wird ausschliesslich gepollt. Das ist eine
  Entwurfsentscheidung, keine Vertragsverletzung — und sie loest den Vorfall nicht, weil auch
  auf einer Interrupt-IN-Pipe ein NAK die normale Antwort „keine neuen Daten" ist und ebenso
  wenig einen Callback erzeugt wie auf EP0.

---

# Teil 2 — Machbarkeit der Erholungswege

Legende: **Vorbedingung** = was der Vertrag verlangt, bevor der Aufruf zulaessig ist.
**Fallstrick** = was schiefgeht, wenn man es naiv baut.

| # | Massnahme | API | Vorbedingung | Fallstrick | belegt aus |
|---|---|---|---|---|---|
| 1 | **Eingereichten Control-Transfer auf EP0 abbrechen** | **gibt es nicht** | — | `usb_host_endpoint_halt/_flush/_clear` lehnen `bEndpointAddress == 0` mit `ESP_ERR_INVALID_ARG` ab, bevor sie den Bus beruehren. EP0 gehoert dem Stack. Es fuehrt **kein** oeffentlicher Weg dorthin. | `usbh.c:197-207` (`check_ep_addr`), `usb_host.c:1520-1576`, `usb_host.h:540/560/580` |
| 1b | Endpunkt-Trias auf EP N (der Vollstaendigkeit halber) | `usb_host_endpoint_halt()` → `_flush()` → ggf. `_clear()` | Geraet offen, EP gehoert zu einem geclaimten Interface, und **halt muss vor flush/clear kommen** | `_pipe_cmd_flush()` liefert `ESP_ERR_INVALID_STATE`, wenn die Pipe nicht halted ist; `flush` markiert die haengenden URBs als `CANCELED` bzw. `NO_DEVICE` und ruft dann die Callbacks — der Aufrufer bekommt seine Transfers also zurueck. Hier gegenstandslos, weil es keine EP-N-Transfers gibt (C10). | `usb_host.h:540-580`, `hcd_dwc.c:1771-1845` |
| 2 | **Geraet schliessen und neu oeffnen, ohne den Stack anzufassen** | `usb_host_interface_release()` → `usb_host_device_close()` → `usb_host_device_addr_list_fill()` → `usb_host_device_open()` → `usb_host_interface_claim()` | Reihenfolge zwingend: `close` prueft, dass **alle** Interfaces dieses Clients an diesem Geraet freigegeben sind, sonst `ESP_ERR_INVALID_STATE`. Die Adresse muss noch enumeriert sein — `addr_list_fill` listet nur vollstaendig enumerierte, konfigurierte Geraete. | (a) **`assert(num_ctrl_xfers_inflight == 0)`** beim Schliessen → Absturz, wenn noch ein Transfer offen ist (C8). Vor dem Schliessen muss also sicher sein, dass kein Poll laeuft. (b) `interface_release` nimmt einen `portMAX_DELAY`-Mutex und legt ggf. `vTaskDelay(10)` ein, `device_close` ebenso — **nicht auf dem Loop-Task**. (c) `usbh_dev_get_addr()` steht in `device_close` unter `ESP_ERROR_CHECK` — ein ungueltiges Handle fuehrt zum `abort()`, nicht zu einem Fehlercode. (d) **Das Geraet wird dadurch nicht zurueckgesetzt**: sein eigener USB-Zustandsautomat bleibt, wo er war. Hilft gegen einen verlorenen Client-Zustand, nicht gegen eine haengende USV. | `usb_host.h:327/346/381/502/521`, `usb_host.c:1022-1052`, `usb_host.c:1467-1505`, `usbh.c:1046-1063`, `usbh.c:802-830` |
| 3 | **Client deregistrieren und neu registrieren** | `usb_host_client_unblock()` → `usb_host_client_deregister()` → `usb_host_client_register()` | Alle Geraete des Clients geschlossen, alle Interfaces freigegeben, keine fertigen Control-Transfers mehr in der Warteschlange, und der Client darf gerade **nicht** in `handle_events` stecken. Nicht aus dem eigenen Ereignis-Callback heraus. | (a) `ESP_ERR_INVALID_STATE`, wenn irgendetwas davon nicht stimmt — **im Header nicht dokumentiert**, nur im Code sichtbar (C7). (b) **Killt den Stack als Nebenwirkung:** das Abmelden des *letzten* Clients setzt `USB_HOST_LIB_EVENT_FLAGS_NO_CLIENTS` und weckt den Daemon; der Bestands-`usb_lib_task` faehrt daraufhin seinen Abbauzweig (`T/:930-944`) und deinstalliert die Bibliothek. Wer nur den Client tauschen will, muss diesen Zweig vorher entschaerfen. (c) Nach einem Neu-Registrieren kommt **kein** NEW_DEV fuer bereits enumerierte Geraete — man muss selbst `usb_host_device_addr_list_fill()` fahren (das tut `find_and_open_device()` bereits richtig, `T/:585-593`). | `usb_host.c:861-905`, `usb_host.c:897-901`, `usb_host.h:263/277/309`, `T/:920-944`, `usb_host.rst:349` |
| 4 | **`usb_host_uninstall()` + `usb_host_install()` zur Laufzeit** | vorhanden und laufzeitfaehig | **Alle** Clients abgemeldet **und** alle Geraete ueber `usb_host_device_free_all()` freigegeben, bestaetigt durch `USB_HOST_LIB_EVENT_FLAGS_ALL_FREE` aus `usb_host_lib_handle_events()`. Intern zusaetzlich: keine ausstehenden Prozessflags, keine offenen Lib-Ereignisflags. | (a) Die Vorbedingung wird als `ESP_ERR_INVALID_STATE` **zurueckgegeben, nicht erzwungen** — der Bestandscode verwirft ihn (`T/:949`, C7). (b) `uninstall` stoppt den Root-Hub und loescht die PHY; ein `install` mit `skip_phy_setup = false` (so wie `T/:902`) baut beides neu auf und schaltet den Port wieder ein. **Ein separater Portreset ist nicht noetig** — er steckt in der Enumeration, die der Hub-Treiber danach von selbst faehrt. (c) Teuer und weitreichend: alles zwischen Abbau und neuer Enumeration ist tot, Dauer im Bereich mehrerer hundert ms (Debounce 250 ms + Reset 30 ms + Recovery 30 ms + SetAddr 10 ms). Gehoert auf einen eigenen Task, nicht in `update()`. (d) Ob die USV danach wirklich wieder antwortet: **nur am Geraet zu klaeren** — vom Host-Stack her kommt der Bus neu hoch. | `usb_host.h:169-186`, `usb_host.c:617-660`, `hub.c:634-668`, `sdkconfig…:2182-2185` |
| 5 | **Portreset / erneute Enumeration ohne Umstecken** | **`usb_host_lib_set_root_port_power(false)` gefolgt von `(true)`** — oeffentlich in `usb_host.h` | Bibliothek installiert, Hub-Treiber vorhanden. Aufrufe **strikt paarweise**: `hub_root_start()` liefert `ESP_ERR_INVALID_STATE`, wenn der Port nicht vorher aus war. Alle Clients muessen mit einem DEV_GONE rechnen und danach sauber neu oeffnen. | (a) `hub_root_stop()` deinitialisiert den Port und loescht `HPRT.PRTPWR`; der HCD-Kommentar sagt ausdruecklich: „If a device is currently connected, this function will cause a disconnect event". Der Host-Stack raeumt danach garantiert auf und enumeriert neu. (b) **Ob dabei physisch VBUS faellt, haengt an der Beschaltung des Waveshare-Boards** — faellt es nicht, sieht die netzgespeiste USV keine Trennung und behaelt ihren eigenen Zustandsautomaten. Der Host-seitige Neuanfang kommt in jedem Fall, der geraeteseitige nicht sicher. **Nur am Geraet zu klaeren.** (c) Betrifft *alle* Geraete am Root-Port — hier nur eines, also unkritisch. (d) Dauert einige hundert ms und `hcd_port_command` blockiert; nicht auf dem Loop-Task. | `usb_host.h:230-244`, `usb_host.c:742-752`, `hub.c:634-668`, `hcd_dwc.c:579-587` und `:1210-1239` |
| 5b | Reiner Bus-Reset **ohne** Power-Cycle | **nicht oeffentlich** | — | `hcd_port_command(…, HCD_PORT_CMD_RESET)` liegt in `private_include/hcd.h` und ist aus `usb/usb_host.h` nicht erreichbar. Selbst intern verlangt `_port_cmd_reset()` `num_pipes_queued == 0` — bei einem haengenden EP0-URB ist das gerade nicht gegeben, der Reset wuerde `ESP_ERR_INVALID_STATE` liefern. **Negativergebnis.** | `hcd_dwc.c:1241-1254`, `IDF/components/usb/private_include/hcd.h` |
| 6 | **Billiges Lebenszeichen ohne Busaktion** (Zusatz, nicht im Auftrag gefragt, aber traegt zur Diagnose) | `usb_host_lib_info()`, `usb_host_device_addr_list_fill()` | Bibliothek installiert | Beide sagen nur, ob der **Stack** das Geraet noch fuehrt — nicht, ob es antwortet. Dafuer sind sie reine Leser unter kritischem Abschnitt, also schnell, nicht blockierend und aus jedem Task zulaessig. Genau das Richtige fuer den `usb_state`-Textsensor und fuer einen periodischen Wiederanlaufversuch nach Doku-Lebenszyklus Schritt 3a. | `usb_host.h:227/381`, `usb_host.c:1079-1083`, `usbh.c:802-830`, `usb_host.rst:349` |

## Empfohlene Reihenfolge einer gestuften Erholung, rein aus dem Vertrag abgeleitet

Fuer Blickwinkel B, ohne dessen Entwurf vorwegzunehmen — das ist nur die Aussage, welche Stufen
die API ueberhaupt hergibt, in aufsteigender Eingriffstiefe:

0. **Nachsehen** (Massnahme 6) — kostet nichts, blockiert nicht, und unterscheidet bereits die
   beiden Grundfaelle: fuehrt der Stack das Geraet noch, oder nicht?
1. **Wiederanlauf ohne Busaktion** (Massnahme 2, ausgeloest durch das Ergebnis von 0) — deckt
   den Fall ab, in dem nur der *Client* den Faden verloren hat, das Geraet aber weiter
   enumeriert ist. Das ist nach C6 der wahrscheinlichste Zustand nach dem Vorfall.
2. **Root-Port aus und wieder an** (Massnahme 5) — der einzige oeffentliche Weg zu einer neuen
   Enumeration ohne Umstecken.
3. **Stack neu aufsetzen** (Massnahme 4) — nur, wenn 2 nicht traegt; setzt C7 als repariert
   voraus.
4. **Neustart** — der bereits vorhandene `button: restart`.

Zwei Dinge sind dabei **keine** Optionen, weil die API sie nicht hergibt: einen haengenden
EP0-Transfer abbrechen (1) und einen Bus-Reset ohne Power-Cycle fahren (5b).

---

# Was ich nicht klaeren konnte

1. **Ob im Vorfall tatsaechlich ein Transfer haengenblieb (C1) oder das Geraetehandle verloren
   ging (C6).** Beide Mechanismen sind aus dem Code belegt, beide fuehren zu „liest nicht mehr,
   stuerzt nicht ab". Sie unterscheiden sich messbar:
   - **Messung M1 (Heap):** waehrend eines Ausfalls den freien Heap ueber mehrere Minuten
     mitschreiben. Faellt er um grob 300 Byte je versuchtem Report, sind Transfers eingereiht
     und haengen — C1 ist aktiv. Bleibt er konstant, wird gar nicht mehr submittet — C6.
   - **Messung M2 (Sicht des Stacks):** `usb_host_lib_info().num_devices` und
     `usb_host_device_addr_list_fill()` in den `usb_state`-Textsensor aufnehmen.
     `num_devices == 1` bei `connected_ == false` beweist C6 und beweist zugleich, dass
     Massnahme 2 (schliessen/neu oeffnen) genuegen wuerde. `num_devices == 0` heisst, der Stack
     hat das Geraet verloren — dann hilft nur Massnahme 5 oder groesser.
   - **Messung M3 (Statuswerte):** in `control_transfer_done()` (`T/:59-65`) `t->status`
     numerisch mitloggen, bevor er auf `ESP_FAIL` eingedampft wird. Kommt waehrend eines
     Ausfalls **ueberhaupt kein** Callback mehr, ist C1 am Geraet bestaetigt; kommen `STALL`
     oder `NO_DEVICE`, sind es die jeweils dort beschriebenen Faelle. Diese Messung ist
     ohnehin die Voraussetzung dafuer, C5 zu beheben.
2. **Ob `usb_host_lib_set_root_port_power(false)` auf diesem Board wirklich VBUS abschaltet.**
   Der Stack-seitige Effekt ist belegt (`hcd_dwc.c:1233`), der elektrische nicht. **Messung M4:**
   VBUS am USB-A-Anschluss messen, waehrend der Port abgeschaltet ist. Faellt VBUS nicht, sieht
   die USV keine Trennung, und Massnahme 5 setzt nur den Host zurueck, nicht das Geraet.
3. **Ob C8 den unaufgeklaerten zweiten Geraeteabsturz aus `docs/offene-punkte.md` erklaert.**
   Der `assert` ist belegt, die Erreichbarkeit ueber einen fremden Task ist belegt, aber ohne
   den Backtrace jenes Absturzes bleibt die Zuordnung eine Vermutung.
4. **Ob die fuenf gesperrten Eaton-Report-IDs (`T/:155-167`) stallen oder haengen.** Wenn sie
   stallen, ist die Sperrliste ueberfluessig (C5: der Stack raeumt EP0 selbst frei) und kann
   durch die Auswertung von `USB_TRANSFER_STATUS_STALL` ersetzt werden. Wenn sie haengen, ist
   sie die einzige Abwehr, die es gibt, und muss bleiben. Klaert Messung M3, indem man die
   Sperre versuchsweise fuer einen dieser Reports aufhebt.
