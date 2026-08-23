# Blickwinkel B — Wiederanlauf, Rückfallebenen, Beobachtbarkeit

Stand 2026-08-23. Reines Review, kein Code geändert. Belegstellen sind `datei:zeile` im Stand
des Arbeitszweigs `fix/platform-guards-and-socket-namespace` bzw. im ESPHome-/IDF-Quelltext, den
der Build tatsächlich zieht (`.esphome/build/eaton-ellipse-eco/src/…`,
`.esphome-cache/idf/frameworks/5.5.5/components/usb/…`).

Bekannte Befunde aus `docs/code-review-hid-nut.md` sind zitiert, nicht neu gemeldet.

---

## Zwei Randbedingungen, die alles Weitere bestimmen

Beide sind aus den Quellen belegt und nicht verhandelbar, deshalb stehen sie vor den Befunden.

**(a) Der Task-Watchdog überwacht den ESPHome-Loop-Task, mit Panik, nach 5 Sekunden.**
`esphome/components/esp32/hal.cpp:53-54` meldet den Loop-Task explizit an
(`esp_task_wdt_add(nullptr)`), `arch_feed_wdt()` ist `esp_task_wdt_reset()`
(`components/esp32/hal.h:44`), und `sdkconfig.eaton-ellipse-eco:1324` setzt
`CONFIG_ESP_TASK_WDT_TIMEOUT_S=5` bei `CONFIG_ESP_TASK_WDT_PANIC=y` (:1323).

Daraus folgt zweierlei. Erstens ist **jede** Maßnahme, die den Loop-Task länger als etwa vier
Sekunden anhält, kein Wiederanlauf, sondern ein Neustart — der Auftrag nennt das richtig. Zweitens,
und das ist für die Ursachensuche wichtiger: **der beobachtete Vorfall kann nicht auf dem
blockierenden Pfad gelegen haben.** Ein einziges hängendes `hid_get_report()` blockiert den
Loop-Task 15 s (`eaton-ellipse-eco.yaml:72`, `protocol_timeout: 15s`), also das Dreifache des
Watchdog-Fensters. Es gab aber keinen Neustart. Der Ausfall lag folglich auf einem Pfad, auf dem
`update()` **schnell** zurückkehrt — und das sind genau die zwei Senken B1 und B2 unten.

**(b) Praktisch jede in Frage kommende IDF-Funktion darf blockieren.** `usb_host.h` schreibt
„This function can block" ausdrücklich über `usb_host_device_close` (:336),
`usb_host_endpoint_halt/flush/clear` (:530, :550, :570) und `usb_host_client_handle_events` (:285).
`usb_host_interface_release()` nimmt intern `mux_lock` mit `portMAX_DELAY` und legt bei noch
offenen Endpunkt-Ereignissen zusätzlich `vTaskDelay(10)` ein
(`usb_host.c`, Rumpf von `usb_host_interface_release`). Aus (a) und (b) zusammen folgt der harte
Architektursatz für Teil 2: **keine Stufe ab 2 läuft auf dem Loop-Task.**

---

# Teil 1 — Warum die Firmware sich heute nicht erholt

## Der Zustandsautomat, wie er heute ist

Es gibt zwei getrennte Automaten, die nur über `transport_->is_connected()` verbunden sind.

**Transport** (`transport_esp32.cpp`), zwei unabhängige Flaggen, beide `std::atomic<bool>`:

```
                       initialize()                      handle_new_device()
   [nicht init.] ────────────────────► [init., nicht verb.] ──────────────► [verbunden]
                 setup_usb_host()      connected_=false                     connected_=true
                 find_and_open_device()        ▲                                 │
                                               │                                 │
                                               └───────── handle_device_gone() ◄──┘
                                                          connected_=false
   deinitialize() → initialized_=false     ← hat keinen Aufrufer (Teil 2, Befund 12)
```

`is_connected()` ist `connected_ && initialized_` (`transport_esp32.cpp:124-126`).
`initialized_` wird genau einmal auf true gesetzt (`:97`) und nur in `deinitialize()` (`:114`)
zurückgenommen — und `deinitialize()` hat keinen Aufrufer. `initialized_` ist damit nach dem
Start eine Konstante.

Bleibt `connected_`. Es wird an **genau einer** Stelle auf true gesetzt: `transport_esp32.cpp:829`,
im Erfolgszweig von `handle_new_device()`. Diese Funktion ist von genau zwei Stellen erreichbar:
vom Client-Event `USB_HOST_CLIENT_EVENT_NEW_DEV` (`:758-761`) und von der einmaligen
Anfangs-Enumeration in `find_and_open_device()` (`:587-593`), die ihrerseits nur aus
`initialize()` (`:91`) und damit nur aus `setup()` (`ups_hid.cpp:28`) läuft.

**Komponente** (`ups_hid.cpp`):

```
        setup()                     update(), 10 s
   ──────────────► [Transport da] ─────────────────► (A) !is_connected()  → früher Return :43-48
                                                     (B) kein Protokoll   → detect_protocol()
                                                     (C) Protokoll da     → read_ups_data()
```

Zweig (B) bei Misserfolg: `consecutive_failures_++`, ab >5 `mark_failed()` (`:60-63`).
Zweig (C) bei Misserfolg: `consecutive_failures_++`, ab >5 `active_protocol_.reset()` und
Zähler zurück auf 0 (`:80-84`).

## Die Senken

### B1 — KRITISCH — `transport_esp32.cpp:829` — nach einem `DEV_GONE` gibt es keinen zweiten Blick auf den Bus

`connected_ = true` steht ausschließlich in `handle_new_device()`. Nach einem
`handle_device_gone()` (`:864-893`) steht der Transport auf `connected_ = false`, `dev_hdl =
nullptr`, `vendor_id = 0`, `product_id = 0` — und wartet auf ein `USB_HOST_CLIENT_EVENT_NEW_DEV`,
das er nie anfordert. Es gibt keinen zweiten `usb_host_device_addr_list_fill()`-Durchlauf, keinen
Timer, kein Nachfassen. Die Bus-Abfrage aus `find_and_open_device()` (`:585-597`) ist ein Einmalvorgang
beim Start.

Ein `NEW_DEV` entsteht nur, wenn der Hub-Treiber am Root-Port eine **neue Verbindung** sieht.
Die Ellipse ECO ist ein self-powered Gerät, und `USB VCC` ist auf diesem Board fest mit `POE 5V`
verdrahtet (`docs/hardware-esp32s3-eth-usb.md`, Abschnitt „VBUS"). Das Gerät hält seinen
D+-Pull-Up also durchgehend oben, solange PoE anliegt. Bleibt es gesteckt, gibt es keine neue
Verbindung, also nie ein `NEW_DEV`, also nie wieder `connected_ = true`. `update()` kehrt ab
`ups_hid.cpp:43` unbegrenzt früh zurück — schnell, ohne Watchdog, ohne Log-Sturm, mit
weiterlaufendem Ethernet, API und NUT-Server. **Das ist das gemeldete Symptom, Wort für Wort.**

Und es erklärt, warum genau eine der beiden Handbehebungen sofort wirkte: Kabel ziehen erzeugt die
Trennung, Kabel stecken erzeugt die neue Verbindung — und damit das `NEW_DEV`, auf das die Firmware
seit Stunden vergeblich wartet.

*Hypothese, nicht Code:* Was den `DEV_GONE` überhaupt ausgelöst hat (Bus-Fehler, Overcurrent,
ein `HCD_PORT_EVENT_ERROR`), ist aus dem Code nicht zu klären. Für die Erholung ist es auch egal —
die Senke ist unabhängig von der Ursache.

*Zusatzrisiko auf demselben Pfad:* `handle_device_gone()` verwirft die Rückgabewerte von
`usb_host_interface_release()` und `usb_host_device_close()` (`:881-882`). Laut `usb_host.h:344`
scheitert `usb_host_device_close()` mit `ESP_ERR_INVALID_STATE`, wenn nicht alle Interfaces
freigegeben sind. Scheitert es, bleibt das Geräteobjekt in USBH bestehen; der Hub bekommt sein
`root_port_recycle()` erst, wenn der letzte Client geschlossen hat
(`hub.c:479-500`, `usb_host.h:351-353`). Der Port bliebe dann dauerhaft in `RECOVERY`, und dann
gäbe es **auch nach echtem Neustecken** kein `NEW_DEV` mehr. Das ist die einzige mir sichtbare
Erklärung dafür, dass der Neustart „erst im zweiten Anlauf" half. Ob es so war, ist aus dem
abgelegten Log nicht zu belegen — der Rückgabewert wird ja nicht einmal geloggt.
(Ressourcenseite gehört zu Blickwinkel A; hier zählt nur: es gibt keinen Weg zurück und keine Spur.)

### B2 — KRITISCH — `ups_hid.cpp:62` — `mark_failed()` ist eine Einbahnstraße, aus dem ESPHome-Kern belegt

`Component::mark_failed()` (`esphome/core/component.cpp:203-209`) setzt
`COMPONENT_STATE_FAILED` und ruft `App.disable_component_loop_(this)`.

Der zweite Teil ist hier folgenlos: `UpsHidComponent` überschreibt `loop()` nicht (nur `update()`,
`ups_hid.h:71`), `register_component_()` übergibt deshalb `HasLoopOverride<T>::value == false`
(`core/application.h:419-423`), und `add_looping_components_by_state_()` nimmt nur Komponenten mit
`has_overridden_loop()` auf (`core/application.cpp:386-392`). Die Komponente steht also gar nicht
in `looping_components_`.

Der erste Teil ist der Todesstoß. `update()` läuft als Scheduler-Intervall, das
`PollingComponent::start_poller()` registriert (`core/component.cpp:388-391`), und der Scheduler
überspringt Einträge gefallener Komponenten **dauerhaft**:

```cpp
// core/scheduler.h:381-387
bool is_item_failed_(SchedulerItem *item) const {
  Component *component = item->get_component();
  return component != nullptr && component->is_failed();
}
bool should_skip_item_(SchedulerItem *item) const {
  return is_item_removed_(item) || this->is_item_failed_(item);
}
```

Nach `mark_failed()` läuft `update()` bis zum nächsten Neustart nicht mehr — kein Lesen, keine
Erkennung, und (siehe B10) auch kein `publish_usb_state()` mehr. Eine einzelne `ESP_LOGE`-Zeile
(`core/component.cpp:204`), danach Stille. Auch das passt exakt auf „kein Absturz, kein Log-Sturm".

**Umkehrbar ist es — nur ruft es niemand auf.** `Component::reset_to_construction_state()`
(`core/component.cpp:238-245`) setzt den Zustand auf `CONSTRUCTION` zurück und löscht die
Fehlermarkierung; `is_failed()` ist danach false und das Intervall feuert wieder, weil es nie
gelöscht, sondern nur übersprungen wurde. Weil die Komponente nicht in `looping_components_`
steht, ist `disable_component_loop_()` ein No-op gewesen und muss nicht rückgängig gemacht werden;
`call()` läuft für sie ohnehin nie, `setup()` wird also auch nicht doppelt ausgeführt. Für diese
konkrete Komponente ist `reset_to_construction_state()` damit eine **vollständige
Wiederbelebung in einer Zeile**. Im ganzen Projekt gibt es keinen Aufrufer
(`grep -r reset_to_construction_state esphome-components/` → leer).
*Aus den Quellen hergeleitet, nicht am Gerät gemessen.*

### B3 — HOCH — `ups_hid.cpp:80-84` — `active_protocol_.reset()` behandelt die falsche Ebene und öffnet dabei eine neue Falle

Was der Zweig tut, wenn das Problem eine Ebene tiefer liegt: nichts Nützliches. Er wirft ein
C++-Objekt weg, dessen einziger Zustand `battery_voltage_scale_` und ein Bool sind
(`protocol_eaton.cpp:76-84`) — der USB-Zustand, um den es geht, liegt vollständig im Transport
und in der IDF und wird nicht angefasst.

Was danach passiert, ist schlimmer als wirkungslos. Der nächste `update()` läuft in
`detect_protocol()` (`ups_hid.cpp:204`) → `ProtocolFactory::create_for_vendor()`. Dort wird zuerst
das Eaton-Protokoll probiert (`protocol_factory.cpp:160-170`); scheitert dessen `detect()`,
**fällt die Factory auf die Fallback-Liste durch** (`:178-188`) — und die enthält genau
`GenericHidProtocol`. Das ist das Protokoll, vor dem `eaton-ellipse-eco.yaml:66-67` ausdrücklich
warnt („Generic HID läuft auf Eaton-Geräten in den Task-Watchdog"). Der Re-Detect-Pfad kann das
Gerät also stillschweigend auf ein Protokoll umstellen, das die Konfiguration bewusst ausschließt.

Und er kann ohnehin nicht gelingen, solange USB tot ist, ohne vorher den Watchdog auszulösen:

| Schritt | Aufrufe | Worst case bei `protocol_timeout: 15s` |
|---|---|---|
| `EatonProtocol::detect()` (`protocol_eaton.cpp:44-70`) | 4 Report-IDs × (FEATURE, INPUT) | 8 × 15 s = **120 s** |
| `GenericHidProtocol::detect()` (`protocol_generic.cpp:62-97`) | 8 IDs × 2, davon 5 IDs für Eaton sofort abgewiesen (`transport_esp32.cpp:155-167`) | ≈ 6 × 15 s = **90 s** |

Alles auf dem Loop-Task. Watchdog-Fenster: 5 s. Dieser Zweig kann sich nicht erholen — er kann nur
neu starten. Er verschärft damit den bekannten Befund Teil 1, Befund 4 zusätzlich, statt ihn zu
entschärfen.

Nebenbei: Zeile 83 setzt `consecutive_failures_ = 0` zurück. Die Eskalation wächst also nie; das
System kann beliebig lange im Kreis laufen, ohne je eine härtere Stufe zu erreichen.

### B4 — HOCH — `ups_hid.cpp:57` und `:77` — ein Zähler für zwei unvereinbare Fehlerarten

`consecutive_failures_` wird von zwei Zweigen hochgezählt, die anschließend Gegensätzliches tun:
Erkennungsfehler münden in `mark_failed()` (irreversibel, `:62`), Lesefehler in
`active_protocol_.reset()` mit Zählerreset (`:82-83`). Weil beide denselben Zähler benutzen,
verbraucht eine Serie Lesefehler das Budget, das der Erkennungszweig bräuchte — und umgekehrt
löscht ein einzelner Lesefehlerzweig (`:83`) die Vorgeschichte der Erkennungsfehler. Welcher Zweig
`max_consecutive_failures_` erreicht, hängt an der Reihenfolge des Auftretens, nicht an der
Schwere. Für eine gestufte Erholung braucht jede Stufe ihren eigenen Zähler und ihren eigenen
Zeitstempel.

(`max_consecutive_failures_{5}` ist in `ups_hid.h:159` fest verdrahtet, während
`limits::MAX_CONSECUTIVE_FAILURES = 5` ungenutzt herumliegt — bekannt, Teil 2, Befund 14.)

### B5 — HOCH — `transport_esp32.cpp:528-558` — `teardown_usb_host()` ist heute nicht vertrauenswürdig

Das ist die entscheidende Vorfrage aus dem Auftrag, und die Antwort ist: **nein, man dürfte ihm
heute nicht trauen.** Vier Punkte, jeder einzeln belegbar:

1. **Das Stoppsignal kommt nie an.** `usb_tasks_running_ = false` (`:532`) wird von
   `usb_lib_task` erst nach Rückkehr aus `usb_host_lib_handle_events(portMAX_DELAY, …)`
   (`:922`) gelesen — und da steht der Task unbegrenzt. Die IDF hat dafür genau eine Funktion,
   und sie wird nicht gerufen: `usb_host_lib_unblock()` (`usb_host.h:206-215`, „simply unblocks
   the USB Host Library event handling function"). Für den Client-Task gibt es analog
   `usb_host_client_unblock()` (`usb_host.h:297-309`, ausdrücklich „useful when need to unblock a
   client in order to deregister it"). Der Client-Task kommt heute nur zufällig frei, weil er mit
   100 ms Timeout pollt (`:963`).
2. **Die Wartezeit ist eine Schätzung, keine Synchronisation.** `vTaskDelay(pdMS_TO_TICKS(500))`
   (`:535`), danach werden beide Task-Handles auf `nullptr` gesetzt (`:537-538`) — ohne jeden
   Nachweis, dass die Tasks wirklich beendet sind. Anschließend greift dieselbe Funktion auf
   `device_.client_hdl` und `device_.dev_hdl` zu (`:546-547, :553`), auf die der möglicherweise
   noch laufende `usb_client_task` parallel zugreift (`:961, :963`).
3. **Kein einziger Rückgabewert wird geprüft.** `usb_host_interface_release()`,
   `usb_host_device_close()`, `usb_host_client_deregister()` (`:546, :547, :553`) — alle drei
   ignoriert. Scheitert einer, wird der nächste trotzdem versucht und die Funktion meldet
   `ESP_OK` (`:558`).
4. **Die Gegenrichtung fehlt vollständig.** `usb_host_uninstall()` steht im `usb_lib_task`
   (`:949`), ebenfalls ungeprüft, und danach löscht sich der Task selbst (`:952`). Es gibt keinen
   Code, der jemals wieder `usb_host_install()` ruft — `setup_usb_host()` legt nur Tasks an
   (`:498-526`), und der Install steckt im Task-Rumpf. Ein Ab- ohne Wiederaufbau.

Der vierte Punkt aus den „Beobachtungen" in Teil 2 des bekannten Reviews beschreibt Punkt 2
bereits; neu sind hier die beiden Unblock-Funktionen als konkreter Ausweg, die ungeprüften
Rückgaben und die fehlende Gegenrichtung.

**Folge für Teil 2: keine Rückfallstufe, die den Stack anfasst, darf auf `deinitialize()` in
seiner heutigen Form aufsetzen. Stufe 4 muss `teardown_usb_host()` zuerst reparieren.**

### B6 — HOCH — `transport_esp32.cpp:955-982` — der Client-Task hat keinen Ausweg aus einem defekten Handle

```cpp
} else if (ret != ESP_OK) {
    ESP_LOGW(…, "USB client event handling failed: %s", esp_err_to_name(ret));
    vTaskDelay(pdMS_TO_TICKS(100));      // :967-969
}
```

Liefert `usb_host_client_handle_events()` dauerhaft einen Fehler — etwa `ESP_ERR_INVALID_STATE`,
„USB Host Library is not installed" (`usb_host.h:291`) — dreht diese Schleife bis zum Neustart mit
Priorität 3 im Kreis, ohne je wieder ein Ereignis zu liefern. Damit ist auch B1 endgültig: ohne
Client-Ereignisse gibt es kein `NEW_DEV`. Nichts zählt diese Fehler, nichts eskaliert, nichts
registriert den Client neu.

Derselbe Zweig im Bibliotheks-Task ist noch etwas schärfer: `usb_lib_task` macht bei einem Fehler
`continue` (`:924-927`) — kehrt `usb_host_lib_handle_events()` mit einem Fehler zurück, ohne zu
blockieren, ist das eine enge Warteschleife auf Priorität 2.

(Dass `usb_client_task` `device_.client_hdl` ohne `device_mutex_` liest, ist bekannt —
Teil 2, „Beobachtungen".)

### B7 — MITTEL — `ups_hid.h:157` — `last_successful_read_` ist geschrieben, nie gelesen; für eine Totmann-Erkennung fehlen fünf Kleinigkeiten

Geschrieben in `ups_hid.cpp:72`, gelesen nirgends (bekannt als Teilaussage in Teil 2, Befund 12).
Was konkret fehlt, damit daraus eine Totmann-Schaltung wird:

1. **Ein Leser.** Ein `uint32_t age = millis() - last_successful_read_;` am Anfang von `update()`.
2. **Ein Scharfschalten.** Das Feld steht beim Boot auf 0. `millis() - 0` ist schon nach dem
   ersten Poll „alt" — der Totmann würde losgehen, bevor je ein Read gelaufen ist. Nötig ist ein
   getrennter Zustand: erst wenn der Transport das erste Mal `is_connected()` meldet
   *und* ein Read gelungen ist, wird die Überwachung scharf.
3. **Eine Unterscheidung.** „Nie ein Gerät gesehen" (Normalfall beim Start ohne USV) darf nicht
   dieselben Stufen auslösen wie „hatte eins und es ist verstummt". Der Zustand
   `usb_reason::NO_DEVICE` (`constants_ups.h:242`) unterscheidet das bereits sauber.
4. **Eine abgeleitete Schwelle.** Nicht als Magic Number, sondern als Vielfaches von
   `get_update_interval()` — sonst wandert die Schwelle bei jeder Änderung an
   `update_interval` aus dem Sinnvollen heraus.
5. **Überlaufsichere Arithmetik.** `millis()` ist `uint32_t` und läuft nach 49,7 Tagen über. Die
   Differenz `now - last` ist bei vorzeichenloser Arithmetik korrekt; ein Vergleich
   `now > last + N` wäre es nicht. Bei einem Gerät, das monatelang durchläuft, ist das kein
   akademischer Punkt.

Mit diesen fünf Punkten ist der Auslöser für alle Stufen aus Teil 2 fertig — die Datenhaltung
steht bereits.

### B8 — MITTEL — `ups_hid.h:156` — `connected_` in der Komponente ist ein totes Duplikat

Geschrieben in `ups_hid.cpp:185` und `:668`, nirgends gelesen; jede Prüfung geht über
`transport_->is_connected()` (`ups_hid.cpp:150-152`). Ein zweites, nie aktualisiertes Abbild
desselben Zustands ist genau die Konstruktion, die zu B1 gehört: zwei Wahrheiten über eine
Verbindung. Entweder löschen oder zu dem machen, was fehlt — der Sicht der Komponente auf die
Strecke, die den Transportzustand *und* das Alter der Daten zusammenfasst.

### B9 — MITTEL — `ups_hid.cpp:661-671` — was passierte, wenn man `cleanup()` heute aufriefe

Dass es keine Aufrufer hat, ist bekannt (Teil 2, Befund 12). Die Frage des Auftrags ist, was
passierte, wenn man es aufriefe — und die Antwort ist: ein Use-after-free zweier FreeRTOS-Tasks.

`cleanup()` ruft `transport_->deinitialize()` und danach `transport_.reset()` (`:662-664`).
`deinitialize()` beendet die Tasks nach B5 nicht nachweislich, sondern hofft 500 ms lang. Beide
Tasks halten den `Esp32UsbTransport*` als ihr Task-Argument (`transport_esp32.cpp:504, :515`) und
dereferenzieren ihn im 10-ms-Takt (`:960-963`, `:920`). `transport_.reset()` zerstört genau
dieses Objekt. Läuft einer der Tasks noch — und nach B5 weiß niemand, ob er läuft —, liest er
anschließend aus freigegebenem Speicher.

**Jede Rückfallstufe, die den Transport zerstört und neu aufbaut, muss vorher beweisen, dass beide
Tasks beendet sind.** `vTaskDelay(500)` ist kein Beweis. Praktisch: ein `EventGroup`-Bit, das
jeder Task unmittelbar vor seinem `vTaskDelete(nullptr)` setzt, und ein
`xEventGroupWaitBits()` mit endlichem Timeout auf der Abbauseite.

### B10 — MITTEL — `constants_ups.h:240-252` und `ups_hid.cpp:41` — `usb_state` friert genau im gefährlichsten Fall ein

Der Begründungstext wird ausschließlich vom Transport geschrieben (`transport_esp32.cpp:487-490`),
und `usb_reason` kennt **keinen** Wert für „verbunden, aber die Lesevorgänge scheitern". Bleibt der
Transport auf `connected_ = true`, während jeder Read fehlschlägt, meldet die Entity unverändert
`Connected (VID 0x0463, PID 0xffff)`. Der Zustand, um den es geht, ist also der einzige, den die
neue Entity nicht beschreiben kann.

Zweite Lücke: `publish_usb_state()` ist die erste Anweisung in `update()` (`ups_hid.cpp:41`).
Nach `mark_failed()` (B2) läuft `update()` nicht mehr — also friert auch die Entity ein, auf dem
letzten Wert vor dem Ausfall, ohne dass ein `unavailable` oder ein Fehlerzustand nach außen ginge.
Der Marker müsste *vor* dem `mark_failed()` gesetzt werden, oder `mark_failed()` muss weg.

### B11 — KRITISCH — `nut_server.cpp:1026-1040` — NUT liefert eingefrorene Werte als frische aus

```cpp
bool NutServerComponent::has_ups_data() const {
  return ups_hid_ && ups_hid_->is_connected();          // :1026-1028
}
std::string NutServerComponent::get_ups_status() const {
  if (!ups_hid_ || !ups_hid_->is_connected()) return "";   // :1031-1033
  …
}
```

Das einzige Kriterium ist der USB-Link, nie das Alter der Daten. In den Senken B2 (nach
`mark_failed()`) und B3 (Protokoll weg, Transport meldet weiter „verbunden") bleibt
`is_connected()` **true**, während `ups_data_` nicht mehr angefasst wird — `read_ups_data()`
(`ups_hid.cpp:238-274`) läuft ja gar nicht mehr. NUT beantwortet `LIST VAR` und `GET VAR
ups.status` damit unbegrenzt aus einer Momentaufnahme, die Minuten oder Stunden alt ist:
`OL`, voller Akku, alles gut.

`upsmon` kann das von einer gesunden USV nicht unterscheiden — es hat hier kein eigenes
Staleness-Kriterium, weil der NUT-Server antwortet und antwortet und antwortet. Fällt in diesem
Zustand das Netz aus, kommt weder `OB` noch `LB`, und der angeschlossene Rechner fährt nicht
herunter.

Das ist das Spiegelbild von Teil 1, Befund 5 — und anders als jener ist es **dauerhaft**: dort
löst ein kurzer Aussetzer ein falsches `OB` aus, hier verschluckt ein dauerhafter Aussetzer ein
echtes `LB`. Beide verletzen dieselbe Randbedingung aus entgegengesetzten Richtungen.

Im Fall B1 (`is_connected()` false) verhält sich der NUT-Server dagegen korrekt: `get_ups_var()`
liefert `""` (`:776-779`), `ups.status` ist leer, `upsmon` merkt, dass es nichts bekommt. Die
Senke B1 ist also die *ehrliche* Senke — B2 und B3 sind die stillen.

Die Abhilfe ist genau der Totmann aus B7 als zusätzliches Kriterium in `has_ups_data()`.

---

## Zusammenfassung Teil 1

| # | Schwere | Stelle | Kurz |
|---|---|---|---|
| B1 | KRITISCH | `transport_esp32.cpp:829` | `connected_=true` nur bei `NEW_DEV`; nach `DEV_GONE` schaut niemand mehr auf den Bus |
| B2 | KRITISCH | `ups_hid.cpp:62` | `mark_failed()` stoppt das Poll-Intervall dauerhaft (`scheduler.h:381-387`); Rückweg existiert, wird nie gegangen |
| B11 | KRITISCH | `nut_server.cpp:1026` | Frische wird nie geprüft; NUT meldet dauerhaft `OL` aus eingefrorenen Daten |
| B3 | HOCH | `ups_hid.cpp:80-84` | `active_protocol_.reset()` behandelt die falsche Ebene und öffnet den Generic-HID-Fallback |
| B4 | HOCH | `ups_hid.cpp:57,77` | ein Zähler für zwei Fehlerarten mit gegensätzlichen Folgen |
| B5 | HOCH | `transport_esp32.cpp:528` | `teardown_usb_host()` synchronisiert nicht, prüft nichts, hat keine Gegenrichtung |
| B6 | HOCH | `transport_esp32.cpp:967` | Client-Task hat keinen Ausweg aus einem dauerhaft fehlerhaften Handle |
| B7 | MITTEL | `ups_hid.h:157` | `last_successful_read_` nie gelesen; fünf Kleinigkeiten fehlen für den Totmann |
| B8 | MITTEL | `ups_hid.h:156` | `connected_` totes Duplikat des Transportzustands |
| B9 | MITTEL | `ups_hid.cpp:661` | `cleanup()` wäre heute ein Use-after-free durch zwei laufende Tasks |
| B10 | MITTEL | `constants_ups.h:240` | `usb_state` kennt „verbunden, aber blind" nicht und friert nach `mark_failed()` ein |

**Welche Senke war es?** B1 und B2/B3 sind beide mit allen Symptomen verträglich (kein Absturz,
kein Watchdog, kein Log-Sturm). Unterscheiden lassen sie sich mit der heute schon vorhandenen
Entity, ohne jede Codeänderung:

- `usb_state` steht zum Zeitpunkt des Einfrierens auf
  `Device disconnected (VID 0x0463, PID 0xffff, was in use)` → **B1**, die Senke liegt im Transport.
- `usb_state` steht auf `Connected (VID 0x0463, PID 0xffff)` und alle Sensoren frieren in
  derselben Sekunde ein → **B2/B3**, die Senke liegt in der Komponente, und `nut_server` liefert
  seither Falschmeldungen (B11).

Das ist eine Beobachtung, die Blickwinkel D in der Home-Assistant-Historie prüfen kann, sofern der
Recorder die Entity führt. Ich habe keine Logs ausgewertet — das ist Ds Auftrag.

---

# Teil 2 — Die gestufte Erholung

## Was der Auftrag als Stufe 1 vorschlägt, gibt es für diesen Treiber nicht

Die vorgeschlagene billigste Stufe — „den hängenden Transfer abbrechen und den Endpoint spülen" —
ist für **diesen** Treiber nicht verfügbar, und das ist aus der IDF-Quelle belegbar.

Der gesamte Datenpfad läuft über **EP0**, den Control-Endpunkt: `hid_get_report()`,
`hid_set_report()` und `get_string_descriptor()` setzen alle
`transfer->bEndpointAddress = 0` (`transport_esp32.cpp:195, :290, :381`) und reichen sie an
`usb_host_transfer_submit_control()`. Der in `find_endpoints()` ermittelte Interrupt-IN-Endpunkt
`device_.ep_in` (`:664`) wird **nie für einen Transfer benutzt** — `usb_host_transfer_submit()`
kommt im ganzen Repository nicht vor.

Und `usb_host_endpoint_halt/flush/clear` lehnen EP0 ausdrücklich ab:

```c
// usbh.c:197-207
static inline bool check_ep_addr(uint8_t bEndpointAddress)
{
    /* … EP0 is the owned/managed by USBH, thus must never by directly addressed
       by users (see USB 2.0 section 10.5.1.2) */
    uint8_t addr = bEndpointAddress & USB_B_ENDPOINT_ADDRESS_EP_NUM_MASK;
    return (addr >= EP_NUM_MIN) && (addr <= EP_NUM_MAX);   // EP_NUM_MIN == 1
}
```

`usb_host_endpoint_halt()` ruft `usbh_ep_get_handle()`, das genau diese Prüfung vornimmt und für
Adresse 0 `ESP_ERR_INVALID_ARG` liefert. `usb_host.c:1119` sagt es auch im Klartext: „EP0
halt→flush→clear is managed by USBH and lower layers".

**Folge:** Die Leiter beginnt eine Stufe höher als im Auftrag skizziert. Der billigste Weg, einen
festsitzenden EP0 loszuwerden, ist, das Gerät zu schließen — denn erst das baut EP0 in USBH ab.
Das ist die Stufe 2 des Auftrags, und sie wird hier zur Stufe 2 der Leiter.

*Unsicherheit für C:* Ob USBH bei `usb_host_device_close()` einen noch eingereihten
EP0-Transfer sauber abbricht (Callback mit `status != COMPLETED`, was unser Refcount aus Teil 1,
Befund 2 bereits verträgt) oder ob dabei derselbe `assert(urb->hcd_ptr == pipe && …)` in
`hcd_urb_dequeue()` (`hcd_dwc.c:2661`) zuschlägt wie beim dokumentierten Task-1-Absturz
(`ARBEITSSTAND.md:428-431`), ist **die gefährlichste offene Frage der ganzen Leiter**. Sie
entscheidet, ob Stufe 2 überhaupt gebaut werden darf.

## Stufe 0 — die Architekturvorbedingung (kein USB-Eingriff)

Ohne diese Stufe ist keine der folgenden umsetzbar, denn alle brauchen entweder Zeit auf dem
Loop-Task oder Zugriff auf USB-Ressourcen, die der Loop-Task gerade blockiert.

**Was sie tut:**

1. **Auslöser bauen** — der Totmann aus B7. Zustandsfeld `usb_link_state_` in der Komponente:
   `NIE_VERBUNDEN` / `GESUND` / `VERDÄCHTIG` / `STUFE_n_LÄUFT` / `STUFE_n_GESCHEITERT` /
   `AUFGEGEBEN`, dazu je Stufe ein eigener Zeitstempel und ein eigener Versuchszähler (behebt B4).
2. **In-Flight-Zähler im Transport.** `std::atomic<int> inflight_control_{0}`, hochgezählt nach
   erfolgreichem `usb_host_transfer_submit_control()` (`transport_esp32.cpp:222, :320, :408`),
   heruntergezählt in `control_transfer_done()` (`:59-65`). Er ist die harte Vorbedingung für
   jede Stufe ab 2: **es darf kein Transfer in der Schwebe sein, wenn der Erholungs-Task
   USB-Ressourcen anfasst** — sonst kollidiert er mit einem Completion-Callback, der auf genau
   diesem Task läuft.
3. **Erholungs-Task oder Auftragsflagge.** Der `usb_client_task` (`:955`) läuft ohnehin, besitzt
   den Client-Handle und ist der Task, auf dem die Callbacks laufen. Er ist der natürliche Ort für
   die Stufen 2 und 3. Der `update()`-Aufruf setzt nur eine `std::atomic`-Flagge und kehrt
   zurück; der Client-Task arbeitet sie zwischen zwei `usb_host_client_handle_events()`-Aufrufen ab.
   Für Stufe 4 braucht es einen **dritten**, kurzlebigen Task, weil dort beide bestehenden Tasks
   abgebaut werden.
4. **`mark_failed()` aus `ups_hid.cpp:62` entfernen.** Es ist die einzige Anweisung im ganzen
   Pfad, die alle folgenden Stufen unerreichbar macht (B2). Wenn eine Fehlermarkierung nach außen
   gewünscht ist, tut `status_set_error()` (`core/component.cpp:293`) genau das, **ohne** den
   Poller zu stoppen. Alternativ bleibt `mark_failed()` stehen und bekommt einen Ausweg:
   `reset_to_construction_state()` aus einem Button oder einem `interval:` heraus — für diese
   Komponente nachweislich vollständig (B2).
5. **Timeout-Budget trennen.** Der Erkennungspfad darf nicht mit `protocol_timeout: 15s` arbeiten.
   `timing::USB_CONTROL_TRANSFER_TIMEOUT_MS = 1000` (`constants_ups.h:24`) liegt ungenutzt herum
   und ist für `detect()` die richtige Größenordnung: aus 120 s werden 8 s.
6. **Beim Re-Detect das zuletzt erfolgreiche Protokoll festhalten**, statt die Factory neu laufen
   zu lassen — schließt die Generic-HID-Falle aus B3.

**Task:** Loop-Task. **Blockierdauer:** einige Mikrosekunden. **Kann kaputtmachen:** nichts am
USB; Punkt 4 ändert das Verhalten der Komponente bei dauerhaft erfolgloser Erkennung von „still
sterben" zu „weiter versuchen" — das ist der Zweck.

## Die Leiter

| Stufe | Auslöser | Was sie tut | Task | Blockiert | Kosten | Erfolgssignal |
|---|---|---|---|---|---|---|
| **1** Protokoll neu erkennen | 3 × `update_interval` (30 s) ohne erfolgreichen Read, Transport meldet verbunden, kein Transfer in der Schwebe | `active_protocol_.reset()`, danach gezielt das zuletzt erfolgreiche Protokoll neu `detect()`/`initialize()` — nicht die Factory | Loop-Task, **nur** mit dem 1-s-Detect-Budget aus Stufe 0.5 | ≤ 8 s worst case → **immer noch über dem 5-s-Watchdog**; deshalb in Scheiben über mehrere `update()`-Aufrufe, ein Report je Aufruf | ~0 | `read_ups_data()` liefert wieder true, `last_successful_read_` bewegt sich |
| **2** Gerät schließen und neu öffnen | 9 × `update_interval` (90 s), oder Stufe 1 zweimal ohne Erfolg | `usb_host_interface_release()` → `usb_host_device_close()` → `connected_=false, dev_hdl=nullptr` → `usb_host_device_addr_list_fill()` → `handle_new_device(addr)` | **`usb_client_task`**, per Auftragsflagge | dort mehrere 100 ms erlaubt, Loop-Task 0 ms | ~0 | `handle_new_device()` setzt `connected_=true` und den Grund auf `Connected (…)` |
| **3** Root-Port stromlos schalten („digitales Neustecken") | Stufe 2 dreimal ohne Erfolg, oder 5 min ohne erfolgreichen Read | `usb_host_lib_set_root_port_power(false)` → 1 s → `(true)`; der Rest läuft über die bestehenden Ereignispfade | **`usb_client_task`** oder Erholungs-Task; nicht Loop-Task | ~1–2 s auf dem gewählten Task | ~0 | `DEV_GONE` gefolgt von `NEW_DEV` im Log, danach `Connected (…)` |
| **4** Host-Stack ab- und wieder aufbauen | Stufe 3 zweimal ohne Erfolg, oder 10 min ohne erfolgreichen Read | Tasks entblocken und nachweislich beenden → release/close/deregister mit geprüften Rückgaben → `usb_host_device_free_all()` + `ALL_FREE` abwarten → `usb_host_uninstall()` → `usb_host_install()` → beide Tasks neu | **eigener, kurzlebiger Erholungs-Task** (beide bestehenden werden abgebaut) | 1–3 s dort, Loop-Task 0 ms | ~10 kB Task-Stacks werden frei und neu belegt (`4096` + `6144`, `transport_esp32.cpp:504, :515`) → Fragmentierungsrisiko, harte Versuchsobergrenze | `usb_host_install()` == `ESP_OK` und danach `NEW_DEV` |
| **5** Geräteneustart | Stufe 4 dreimal ohne Erfolg, oder 30 min ohne erfolgreichen Read, **und** `ups.status` trägt kein `LB` | `App.safe_reboot()` (`core/application.cpp:270`) | **Loop-Task** — `safe_reboot()` fährt die Shutdown-Hooks, gehört dorthin | für den Rest des Lebens dieses Boots | vollständiger Datenausfall für ~10 s, offene NUT-Verbindungen brechen | Gerät kommt hoch, `usb_state` wird `Connected (…)` |

### Stufe 1 — Protokoll neu erkennen

Das ist der Zweig, den `ups_hid.cpp:80-84` heute schon halb hat. Was ihm fehlt: ein Zeitauslöser
statt eines Zählers, ein eigenes Timeout-Budget, kein Factory-Durchlauf, und ein Backoff, damit er
nicht alle 60 s wieder anläuft.

Er hilft nur gegen ein Problem: das Protokollobjekt ist in einen Zustand geraten, aus dem heraus es
nicht mehr liest. Für die beobachteten Ausfälle ist das die **unwahrscheinlichste** Erklärung —
`EatonProtocol` hat praktisch keinen Zustand (`protocol_eaton.cpp:76-84`). Die Stufe steht
trotzdem an erster Stelle, weil sie fast nichts kostet und nichts kaputtmachen kann.

**Was sie kaputtmachen kann:** In der heutigen Form (Factory-Durchlauf) könnte sie stillschweigend
auf Generic HID umstellen — B3. Mit dem festgehaltenen Protokoll aus Stufe 0.6 ist das
ausgeschlossen.

**Warum sie in Scheiben laufen muss:** Selbst mit 1-s-Timeout sind vier Report-IDs × zwei
Versuche = 8 s. Das ist mehr als das Watchdog-Fenster. Praktisch: `detect()` bekommt einen
Fortschrittszustand und probiert **eine** Report-ID je `update()`-Aufruf. Vier Poll-Zyklen statt
einer Blockade — 40 s statt 8 s Wanduhrzeit, dafür nie mehr als 2 s Blockade.

*Alternativ und sauberer, aber ein größerer Eingriff:* den gesamten Lesezyklus vom Loop-Task
nehmen und in einen eigenen Task legen, der die Daten in eine geschützte Kopie schreibt, die
`update()` nur noch abholt. Das löst nebenbei den bekannten Teil 1, Befund 4 vollständig und macht
das Scheibchen-Verfahren überflüssig. Es ist die richtige Zielarchitektur; die Stufenleiter ist
ohne sie aber ebenfalls baubar.

### Stufe 2 — Gerät schließen, Interface freigeben, neu öffnen und claimen

Weil EP0 nicht einzeln zu spülen ist (siehe oben), ist das die **billigste Maßnahme, die den
festsitzenden Control-Pfad überhaupt anfassen kann**. `usb_host_device_close()` baut EP0 in USBH
ab; ein anschließendes `usb_host_device_open()` legt ihn neu an.

**Ablauf auf dem `usb_client_task`, zwischen zwei `usb_host_client_handle_events()`-Aufrufen:**

```
1. if (inflight_control_ != 0) → verschieben, nicht erzwingen (Stufe 0.2)
2. device_mutex_ nehmen
3. ret = usb_host_interface_release(client_hdl, dev_hdl, interface_num)   ← PRÜFEN
4. ret = usb_host_device_close(client_hdl, dev_hdl)                       ← PRÜFEN
   bei ESP_ERR_INVALID_STATE: Interface war nicht frei → sofort Stufe 3
5. dev_hdl = nullptr; connected_ = false; set_connection_reason(RECOVERING_L2)
6. device_mutex_ freigeben
7. usb_host_device_addr_list_fill(10, list, &n)
   n == 0 → das Gerät ist wirklich weg; auf NEW_DEV warten, nicht eskalieren
   n  > 0 → handle_new_device(list[i]) für jede Adresse
```

Schritt 3 und 4 sind exakt das, was `handle_device_gone()` (`:880-884`) und
`teardown_usb_host()` (`:544-549`) heute schon tun — nur mit geprüften Rückgaben (B5, B1). Schritt
7 ist das, was `find_and_open_device()` (`:585-597`) heute genau einmal beim Start tut. Es wird also
kein neuer USB-Code erfunden, sondern vorhandener wiederverwendet.

**Kosten:** kein Speicher, keine Tasks. `usb_host_interface_release()` kann laut Quelle einen
`vTaskDelay(10)` einlegen und `mux_lock` mit `portMAX_DELAY` nehmen — deshalb nicht auf dem
Loop-Task.

**Was sie kaputtmachen kann:**
- Die unter „Stufe 1 gibt es nicht" genannte offene Frage: Verhalten von `device_close()` bei einem
  in der Schwebe hängenden EP0-Transfer. Der In-Flight-Zähler aus Stufe 0.2 umgeht das, solange der
  Transfer irgendwann zurückkommt. Kommt er **nie** zurück — und das ist beim beobachteten Ausfall
  denkbar —, blockiert die Vorbedingung aus Schritt 1 die Stufe dauerhaft. Dann braucht es einen
  Härtefallpfad: nach N Minuten wird der Zähler ignoriert und direkt auf Stufe 4 gesprungen, wo der
  ganze Stack ohnehin abgebaut wird. **Nur am Gerät zu klären.** Messung: einen künstlichen Timeout
  provozieren (etwa `protocol_timeout` auf 1 s bei einem Report, der bekanntlich nicht antwortet),
  danach Stufe 2 auslösen und prüfen, ob (a) der Callback nachträglich feuert, (b) `device_close()`
  `ESP_OK` liefert und (c) kein `assert` in `hcd_dwc.c` zuschlägt.
- Nach dem Neu-Öffnen ändern sich `device_.interface_num`, `ep_in`, `max_packet_size_*` neu über
  `claim_interface()`/`find_endpoints()`. Das ist gewollt.
- Wenn das Gerät zwar auf dem Bus, aber im Kern hängengeblieben ist, wird auch das Neu-Öffnen
  nichts ändern. Deshalb Stufe 3.

**Erfolgssignal:** `connection_reason_` springt auf `Connected (VID 0x0463, PID 0xffff)` und
innerhalb eines Poll-Zyklus bewegt sich `last_successful_read_`. Wandert der Grund stattdessen auf
`Open failed: …` / `HID interface claim failed: …`, ist die Stufe gescheitert — und der Grund steht
im Klartext in der Entity, ohne Log.

### Stufe 3 — Root-Port stromlos schalten, statt den Client neu zu registrieren

**Warum die im Auftrag vorgeschlagene Stufe „Client deregistrieren und neu registrieren" hier eine
Falle ist.** `usb_host_client_deregister()` hat zwei Probleme. Erstens verlangt es laut
`usb_host.h:269`, dass alle Geräte vorher geschlossen sind — es setzt Stufe 2 also voraus und
bietet darüber hinaus nichts Neues. Zweitens, und das ist der Killer: Solange nur ein einziger
Client registriert ist, löst sein Abmelden im Bibliotheks-Task die Flagge
`USB_HOST_LIB_EVENT_FLAGS_NO_CLIENTS` aus. Und der bestehende `usb_lib_task` reagiert darauf so:

```cpp
// transport_esp32.cpp:930-939, gefolgt von :947-952
if (event_flags & USB_HOST_LIB_EVENT_FLAGS_NO_CLIENTS) {
    if (usb_host_device_free_all() == ESP_OK) { has_clients = false; }   // Schleife endet
}
…
usb_host_uninstall();
vTaskDelete(nullptr);
```

Ein schlichtes Deregistrieren würde also **den ganzen Host-Stack mitreißen und den
Bibliotheks-Task löschen** — es eskaliert sich unbemerkt selbst auf Stufe 4, und Stufe 4 ist heute
unvollständig (kein `usb_host_install()` in der Gegenrichtung, B5). Die Stufe ist als eigene
Sprosse nicht sinnvoll; sie wird von Stufe 4 mit erledigt.

**Was stattdessen an diese Stelle gehört**, und es ist die interessanteste Entdeckung dieses
Reviews: die IDF kann den Root-Port ein- und ausschalten.

```c
// usb_host.h:229-244
/* Powering ON the root port will allow device connections to occur
   Powering OFF the root port will disconnect all devices downstream off the
   root port and prevent any further device connections. */
esp_err_t usb_host_lib_set_root_port_power(bool enable);
```

Implementiert als `hub_root_start()` / `hub_root_stop()` → `hcd_port_command(POWER_ON/POWER_OFF)`
(`hub.c:634-668`). Beim Ausschalten mit angemeldetem Gerät geht der Hub über
`ROOT_PORT_STATE_ENABLED` in den Zweig „indicate to USBH that the device is gone"
(`hub.c:424-436`) — der Client bekommt also ein reguläres `DEV_GONE`, `handle_device_gone()` läuft
wie beim echten Kabelziehen. Beim Einschalten geht der Port auf `POWERED`, sieht die Verbindung neu
und enumeriert — `NEW_DEV`, `handle_new_device()`, `connected_ = true`.

Das ist **genau der Ablauf, den der Mensch von Hand ausgelöst hat**, und er benutzt ausschließlich
Codepfade, die beim Start ohnehin funktionieren. Kein Task-Abbau, kein `uninstall`, keine
Neuregistrierung, kein neuer Speicher.

**Der Vorbehalt, und er ist wichtig.** Auf diesem Board ist `USB VCC` fest mit `POE 5V` verbunden
(`docs/hardware-esp32s3-eth-usb.md`, „VBUS"). Der ESP32 **kann** der USV die 5 V nicht wegnehmen;
`POWER_OFF` löscht nur `PRTPWR` im DWC-Controller. Die **Host**-Seite macht also einen
vollständigen Port-Reset mit Neu-Enumeration, die **Geräte**-Seite sieht keinen Stromausfall. Ob
das reicht, hängt daran, welche Seite hängengeblieben war. War es der Host — und dafür spricht,
dass die Firmware weiterlief, während die USV am Bus blieb —, reicht es. War es die USV, reicht es
nicht, und man landet auf Stufe 5.

**Nur am Gerät zu klären.** Konkrete Messung: die Stufe zunächst als Button
(`button: platform: template`, Aktion auf eine neue Komponentenmethode) ausliefern und im gesunden
Betrieb auslösen. Erwartet im Log innerhalb von ~2 s:
`USB device disconnected` → `Handling USB device disconnection` → `New USB device detected:
address=N` → `UPS device successfully configured and ready`. Bleibt der zweite Teil aus, ist die
Stufe für dieses Board wertlos und die Leiter geht von 2 direkt auf 4.

**Was sie kaputtmachen kann:** Dasselbe In-Flight-Problem wie bei Stufe 2 — ein zum Zeitpunkt des
`POWER_OFF` noch eingereihter EP0-Transfer. `hub_root_stop()` enthält ein
`assert(ret == ESP_OK)` auf das `hcd_port_command()` (`hub.c:666`); scheitert es, ist das ein
Abort, kein Fehlercode. **Unsicherheit für C:** ob `usb_host_lib_set_root_port_power()` aus einem
beliebigen Task gerufen werden darf, und wie sich ein in der Schwebe hängender URB dabei verhält.
Bis das geklärt ist, gilt die Vorbedingung `inflight_control_ == 0` auch hier.

### Stufe 4 — Host-Stack vollständig ab- und wieder aufbauen

Das ist die Stufe, für die B5 die Vorarbeit ist. Sie ist **nicht** baubar, bevor
`teardown_usb_host()` repariert ist.

**Ablauf, auf einem eigenen kurzlebigen Task** (Priorität ≤ 2, Stack ~4 kB), weil beide
bestehenden Tasks im Verlauf verschwinden:

```
 1. usb_tasks_running_ = false
 2. usb_host_client_unblock(client_hdl)        ← fehlt heute (usb_host.h:309)
 3. usb_host_lib_unblock()                     ← fehlt heute (usb_host.h:215)
 4. auf ein EventGroup-Bit je Task warten, das jeder Task unmittelbar vor
    vTaskDelete(nullptr) setzt; Timeout 2 s. Timeout → Abbruch nach Stufe 5.
    (ersetzt das vTaskDelay(500) aus :535 — B5, B9)
 5. usb_host_interface_release(...)            ← Rückgabe prüfen und melden
 6. usb_host_device_close(...)                 ← Rückgabe prüfen und melden
 7. usb_host_client_deregister(...)            ← Rückgabe prüfen und melden
 8. usb_host_device_free_all(); auf USB_HOST_LIB_EVENT_FLAGS_ALL_FREE warten
    (usb_host.h:348-364 — ohne das scheitert der nächste Schritt)
 9. usb_host_uninstall()                       ← ESP_ERR_INVALID_STATE bedeutet
                                                  „unfinished actions": Abbruch,
                                                  NICHT weitermachen
10. usb_host_install(&host_config)             ← existiert heute nirgends außerhalb
                                                  des usb_lib_task-Rumpfs (:906)
11. beide Tasks neu anlegen, Client neu registrieren, enumerieren
    (= setup_usb_host() + find_and_open_device(), heute schon vorhanden)
```

Schritt 9 und 10 sind der Grund, warum diese Stufe heute nicht nur fehlt, sondern gefährlich wäre,
wenn man sie naiv baute: Scheitert `usb_host_uninstall()` und ruft man trotzdem
`usb_host_install()`, liefert auch das `ESP_ERR_INVALID_STATE` (`usb_host.h:165-166`) — der Stack
ist danach weder installiert noch benutzbar, und heute prüft **keine** dieser Stellen ihren
Rückgabewert (`transport_esp32.cpp:906-912` prüft immerhin `install`, `:949` prüft `uninstall`
nicht).

**Kosten:** 1–3 s auf dem Erholungs-Task; 10 kB Task-Stacks werden frei und wieder belegt.
Wiederholte Zyklen fragmentieren den Heap — deshalb harte Obergrenze (drei Versuche), danach
Stufe 5. Der Loop-Task blockiert dabei null Millisekunden.

**Was sie kaputtmachen kann:**
- `skip_phy_setup = false` (`transport_esp32.cpp:902`) bedeutet, dass `install`/`uninstall`
  auch die USB-PHY auf- und abbauen. Ob wiederholtes PHY-Teardown auf dem S3 sauber ist, ist
  **unbelegt** — *Unsicherheit für C.* Eine Alternative wäre, bei der Wiederinstallation
  `skip_phy_setup = true` zu setzen und die PHY stehenzulassen; ob das zulässig ist, ebenfalls
  ungeprüft.
- Schritt 8 kann hängen, wenn ein Gerät nicht freigegeben wird (siehe B1, Zusatzrisiko). Deshalb
  endlicher Timeout und Abbruch nach Stufe 5, niemals `portMAX_DELAY`.
- Solange der Stack abgebaut ist, meldet `is_connected()` false. Damit meldet der NUT-Server nach
  B11 ehrlich nichts — richtig so, aber `upsmon` sieht in dieser Zeit ein stummes Gerät. Bei 1–3 s
  ist das unkritisch; es ist ein weiterer Grund, die Stufe nicht routinemäßig zu fahren.

**Erfolgssignal:** `usb_host_install()` liefert `ESP_OK`, und innerhalb von ~2 s folgt
`New USB device detected` mit anschließendem `Connected (…)`.

### Stufe 5 — Geräteneustart

Heute der einzige verfügbare Weg, und nur von Hand
(`button: platform: restart`, `eaton-ellipse-eco.yaml:241-242`).

**Was fehlt, damit er automatisch werden darf** — und das ist mehr als der Aufruf selbst:

1. **`App.safe_reboot()`, nicht `esp_restart()`.** `Application::safe_reboot()`
   (`core/application.cpp:270-276`) fährt die Shutdown-Hooks, schließt also API-, OTA- und
   Socket-Verbindungen geordnet. Es gehört auf den **Loop-Task** — der Erholungs-Task setzt nur
   eine Flagge, `update()` löst aus.
2. **Eine Sperre gegen den Verlust eines echten `LB`.** Trägt `ups.status` gerade `LB`, läuft auf
   dem angeschlossenen Rechner wahrscheinlich ein Shutdown. Ein Neustart in diesem Moment reißt
   die NUT-Verbindung mitten im Ablauf ab. Da die Stufe ohnehin erst nach 30 min ohne
   erfolgreichen Read greift, ist ein `LB` in diesem Zustand definitionsgemäß veraltet — genau
   deshalb muss B11 vorher behoben sein: sonst liest man den Sperrgrund aus eingefrorenen Daten.
3. **Eine Selbstbegrenzung.** Der Vorfall zeigte, dass ein Neustart **erst im zweiten Anlauf** half
   (`eaton-ellipse-eco.yaml:238-239`). Ein einzelner automatischer Neustart genügt also nicht — und
   drei automatische Neustarts in Folge sind eine Bootschleife. Vorschlag: maximal zwei
   automatische Neustarts, mit 10 min Abstand, und höchstens drei pro 24 h, gezählt in einem
   `global` mit `restore_value: true`. Wird die Grenze erreicht, geht der Zustand auf `AUFGEGEBEN`,
   und nur noch der Mensch kann etwas tun — dann aber mit einer Entity, die das sagt (Teil 3).
4. **Beweissicherung vor dem Neustart.** Ein automatischer Neustart löscht die einzige Spur des
   Ausfalls. Was den Neustart überleben soll, muss vorher geschrieben sein — siehe Teil 3, Punkt 5.

**Kosten:** ~10 s vollständiger Ausfall, alle NUT-Verbindungen brechen, `upsmon` verliert die USV
kurz. Gegenüber „liefert seit 30 Minuten eingefrorene Werte" ist das der bessere Zustand.

## Der harte Filter: welche Stufe auf welchem Task

| Stufe | Task | Warum dort | Blockade auf dem Loop-Task |
|---|---|---|---|
| 0 | Loop | reine Buchführung | µs |
| 1 | Loop, in Scheiben | braucht `active_protocol_`, das dem Loop-Task gehört; ein Report je `update()` | ≤ 2 s |
| 2 | `usb_client_task` | besitzt den Client-Handle, ist der Task der Completion-Callbacks; `interface_release`/`device_close` dürfen blockieren | 0 |
| 3 | `usb_client_task` oder Erholungs-Task | `hub_root_stop/start` blockieren; Ereignisse müssen danach zugestellt werden | 0 |
| 4 | eigener kurzlebiger Task | beide bestehenden Tasks werden abgebaut, keiner kann sich selbst löschen und danach weiterarbeiten | 0 |
| 5 | Loop | `safe_reboot()` fährt Shutdown-Hooks | endgültig |

Die einzige Stufe, die den Loop-Task überhaupt anfasst, ist Stufe 1 — und die nur, weil sie ohne
größeren Umbau nicht anders geht. Wird der Lesezyklus wie unter Stufe 1 angemerkt in einen eigenen
Task verlegt, blockiert **keine** Stufe den Loop-Task mehr, und der bekannte Teil 1, Befund 4 ist
gleich mit erledigt.

## Zusammenfassung der offenen Fragen an Blickwinkel C

1. **Bricht `usb_host_device_close()` einen noch eingereihten EP0-Transfer sauber ab, oder trifft
   es denselben `assert` in `hcd_urb_dequeue()` (`hcd_dwc.c:2661`) wie der Task-1-Absturz?**
   Entscheidet über Stufe 2.
2. Darf `usb_host_lib_set_root_port_power()` aus einem beliebigen Task gerufen werden, und was
   passiert dabei mit in der Schwebe hängenden URBs? `hub_root_stop()` enthält ein `assert`
   (`hub.c:666`). Entscheidet über Stufe 3.
3. Ist wiederholtes `usb_host_uninstall()`/`usb_host_install()` mit `skip_phy_setup = false` auf
   dem ESP32-S3 zulässig, oder muss die PHY beim zweiten Mal stehenbleiben? Entscheidet über
   Stufe 4.
4. Ist es zulässig, `usb_host_client_deregister()` aus dem Client-Task selbst zu rufen (außerhalb
   des Event-Callbacks), wie es die IDF-Klassentreiber tun?
5. Bestätigt C die Aussage aus `usbh.c:197-207`, dass `usb_host_endpoint_halt/flush/clear` für EP0
   grundsätzlich ausscheiden? Davon hängt ab, ob die Leiter wirklich erst bei Stufe 2 beginnt.

---

# Teil 3 — Beobachtbarkeit

Reicht der bestehende `text_sensor: usb_state`? **Für eine der beiden Senken ja, für die
gefährlichere nein.** Er beschreibt B1 präzise (`Device disconnected (VID 0x0463, PID 0xffff, was
in use)`) und ist damit schon heute die beste Datenquelle für den nächsten Vorfall. Er beschreibt
B2/B3 gar nicht: dort steht er auf `Connected (…)` und friert dann ein (B10). Und alles, was er
sagt, verschwindet bei jedem Neustart aus dem Gerät — es überlebt nur, was Home Assistant vorher
aufgezeichnet hat.

Konkrete Ergänzungen, geordnet nach Nutzen pro Aufwand:

1. **`sensor: seconds_since_last_read`** — Sekunden seit `last_successful_read_`, veröffentlicht
   an derselben unbedingten Stelle wie `publish_usb_state()` (`ups_hid.cpp:41`), also **auch**
   im Fehlerfall. Im Normalbetrieb ein Sägezahn zwischen 0 und 10; beim Ausfall eine gerade
   ansteigende Rampe. Der Ausfallzeitpunkt ist damit auf die Sekunde ablesbar, ohne jedes Log.
   Das Feld existiert bereits (B7), es fehlt nur der Leser.
   *Nicht* aus `update_sensors()` heraus veröffentlichen — das läuft nur nach erfolgreichem Read
   (`ups_hid.cpp:69-70`) und wäre damit genau im interessanten Fall stumm.

2. **`binary_sensor: data_stale`**, `device_class: problem` — true, wenn
   `seconds_since_last_read > 3 × update_interval`. Ein Textsensor taugt nicht als Auslöser für
   eine Home-Assistant-Automation; ein Binärsensor mit `problem`-Klasse taugt dafür und erzeugt in
   HA von selbst eine Benachrichtigung. Dies ist die Entity, die den Menschen erreicht, **bevor**
   er es beim Nachsehen merkt.

3. **Zähler als `sensor` mit `state_class: total_increasing`, hinterlegt in `globals` mit
   `restore_value: true`** — damit sie einen Neustart überleben, auch den, den Stufe 5 selbst
   auslöst:
   - `usb_read_failures_total` (jeder fehlgeschlagene `read_ups_data()`)
   - `usb_dev_gone_total` (jeder `handle_device_gone()`)
   - `usb_dev_new_total` (jeder erfolgreiche `handle_new_device()`)
   - `usb_recovery_l2_total`, `usb_recovery_l3_total`, `usb_recovery_l4_total`,
     `usb_reboot_total` — je Stufe getrennt, sonst ist nachher nicht zu sagen, welche gewirkt hat
   - `usb_recovery_failed_total`

   Die Differenz `dev_gone_total − dev_new_total` beantwortet die Kernfrage von B1 als Zahl: hat
   der Bus je wieder ein Gerät gemeldet?
   *Vorbehalt:* `restore_value` schreibt in den Flash. Diese Zähler ändern sich selten (im
   Normalbetrieb nie), Abnutzung ist also kein Thema — `usb_read_failures_total` sollte aber
   gedrosselt zurückgeschrieben werden, nicht bei jedem Poll.

4. **`usb_reason` um die fehlenden Zustände erweitern** (`constants_ups.h:240-252`). Heute
   beschreibt der Namensraum ausschließlich den Verbindungsaufbau. Es fehlen:
   - `READ_FAILING` — „verbunden, aber seit N s kein Read" (schließt die Lücke aus B10; muss von
     der **Komponente** gesetzt werden dürfen, nicht nur vom Transport — heute ist
     `set_connection_reason()` privat, `transport_esp32.h:102`)
   - `PROTOCOL_LOST` — Protokoll zurückgesetzt, Neuerkennung läuft
   - `RECOVERING_L2` / `RECOVERING_L3` / `RECOVERING_L4` — welche Stufe gerade arbeitet
   - `RECOVERY_FAILED` — Stufe gescheitert, mit dem `esp_err_to_name()` der gescheiterten
     IDF-Funktion angehängt, so wie es `OPEN_FAILED`/`CLAIM_FAILED` heute schon vormachen
     (`transport_esp32.cpp:790, :843`)
   - `GIVEN_UP` — Selbstbegrenzung aus Stufe 5.3 erreicht, nur noch der Mensch kann helfen

   Damit erzählt die HA-Historie der Entity den ganzen Ablauf: `Connected` → `READ_FAILING` →
   `RECOVERING_L2` → `Connected` oder → `RECOVERING_L4` → `GIVEN_UP`.

5. **`text_sensor: last_recovery`**, aus `globals` mit `restore_value: true` gespeist:
   Zeitstempel, Stufe und Ergebnis des letzten Erholungsversuchs. Ohne das löscht ein
   automatischer Neustart (Stufe 5) seine eigene Begründung — man findet nach dem Boot ein
   gesundes Gerät und keinen Hinweis darauf, warum es neu gestartet ist. Geschrieben **vor**
   `App.safe_reboot()`, nicht danach.

6. **`nut_server` gegen das Alter absichern.** `has_ups_data()` (`nut_server.cpp:1026-1028`) und
   `get_ups_status()` (`:1031-1033`) bekommen den Totmann als zweites Kriterium. Wirkung: statt
   eines eingefrorenen `OL` liefert NUT gar nichts, und `upsmon` meldet dem Menschen „data stale"
   — die ehrliche Antwort. Das verletzt die Randbedingung nicht: es kann kein `LB` verschluckt
   werden, weil in diesem Fenster überhaupt keine Batterieinformation existiert. Ohne diese
   Änderung ist B11 offen, und dann ist jede noch so gute Entity wirkungslos — der Rechner am
   anderen Ende glaubt weiter der eingefrorenen Zahl.

7. **`ups_status_led` erweitern.** `evaluate_pattern()` (`ups_status_led.cpp:168-194`) fragt nur
   `is_connected()` ab. In den Senken B2/B3 ist das true, und die LED leuchtet `NORMAL_SOLID`
   grün, während seit Stunden nichts gelesen wird. Ein `stale`-Zweig gehört **vor** die
   Batterieprüfungen, mit einem eigenen, unverwechselbaren Muster. Die LED ist die einzige Anzeige,
   die auch ohne Netz und ohne Home Assistant funktioniert.

8. **`esp32_crash_handler` aktivieren.** `arch_init()` liest bei gesetztem
   `USE_ESP32_CRASH_HANDLER` die Absturzdaten des vorigen Boots
   (`components/esp32/hal.cpp:48-51`). Genau diese Ausgabe hat den Task-1-Absturz identifiziert
   (`ARBEITSSTAND.md:431`: `Fault - Unknown`, PC `0x4037841E`). Sollte eine Rückfallstufe die USV
   doch zum Absturz bringen, ist das der einzige Weg, es hinterher zu erkennen.

**Was ohne jede Codeänderung sofort hilft:** sicherstellen, dass Home Assistant `usb_state`,
`UPS Status` und mindestens einen Messwert (`Battery Charge`) im Recorder führt und die
Aufbewahrung lang genug ist. Der nächste Ausfall ist dann allein aus der Historie
zu rekonstruieren — Zeitpunkt aus dem letzten Wechsel der Messwerte, Senke aus dem
`usb_state`-Wert zu diesem Zeitpunkt (siehe die Unterscheidung am Ende von Teil 1).
