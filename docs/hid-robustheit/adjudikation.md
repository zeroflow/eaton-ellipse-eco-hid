# Adjudikation des Kontrolleurs — verbindlich fuer die Synthese

Das sind die Entscheidungen, die der Kontrolleur nach allen acht Berichten getroffen hat.
Die Synthese **setzt sie um und liegt sie nicht neu auf**. Wo ein Einzelbericht ihnen
widerspricht, gilt dieses Dokument.

## 1. Es gibt zwei verschiedene Ausfallarten, nicht eine

**Art I — haengender EP0-Transfer.** `transfer->timeout_ms` ist in IDF 5.5.5
unimplementiert (C, belegt: `usb_types_stack.h:175`). Ein per NAK gehaltener
Control-Transfer bleibt fuer immer eingereiht, sein Callback laeuft nie, Transfer, DMA-Puffer,
Semaphor und Kontext lecken (A: ~280 B je Fall). Der Aufrufer wartet 15 s auf dem
Loop-Task → Task-Watchdog nach 5 s → **Panik-Neustart**.
Laut, hinterlaesst Spuren, heilt sich selbst. Bekannter Upstream-Fall, teilweise durch die
Report-ID-Sperre entschaerft.

**Art II — DEV_GONE ohne Wiederanlauf.** `connected_` wird ausschliesslich in
`handle_new_device()` true (B: `transport_esp32.cpp:829`). Nach einem DEV_GONE fragt niemand
den Bus erneut ab; bei einem gesteckten self-powered Geraet kommt nie wieder ein NEW_DEV.
`update()` kehrt sofort frueh zurueck — **kein** Blockieren, **kein** Watchdog, dauerhaft
still.

**Der Vorfall des Nutzers ist Art II.** Belegt durch Ausschluss: es gab keinen
Selbstneustart, und V1 hat bewiesen, dass der Loop-Task beim Watchdog angemeldet ist
(`esp32/hal.cpp:47-54`, 5 s, PANIC=y) — ein blockierender Pfad haette also neu gestartet.
Art I ist ein echter, offener Befund, erklaert aber **diesen** Vorfall nicht. Die Synthese
muss beide fuehren und sauber auseinanderhalten.

## 2. Was nicht als Ursache gefuehrt wird

Der Befund „`handle_new_device()` schliesst ohne `interface_release()`" (A, `:858-860`) ist
ein **realer Fehler mit belegten API-Folgen**, aber **keine Erklaerung des Vorfalls** (V2):
der Zustand liegt vollstaendig im ESP32-RAM, der Befund saehe damit zwingend voraus, dass
schon der erste Neustart hilft — genau das war nicht so. Er wird als eigenstaendiger Fehler
gefuehrt, mit dem Hinweis, dass er zugleich **`usb_host_client_deregister()` und damit
`teardown_usb_host()` blockiert** und deshalb Vorbedingung jeder Erholungsstufe ist.

## 3. Was unerklaert bleibt — und so dastehen muss

Warum der **erste** Neustart nicht half, erklaert kein Firmware-Mechanismus. D und V2 kommen
unabhaengig darauf. Das deutet auf die Geraete- oder Bus-Seite. Beide Ebenen gelten
gleichzeitig: die Firmware garantiert, dass es ohne Eingriff nie wieder hochkommt; die
Geraeteseite entschied, ob ein einzelner Neustart die Enumeration schaffte.
Verstaerkt durch V3/R4: `PRTPWR` ist ohne `otg_io_conf` ein reines Registerbit, VBUS faellt
nicht — der Port-Zyklus bildet nur die **Host-Haelfte** des Neusteckens nach, ein Neustart
ebenfalls. Liegt der Fehler geraeteseitig, hilft keine Firmware-Massnahme.
**Die Synthese verkauft keine Garantie.** Sie sagt, was die Massnahme abdeckt und was nicht.

## 4. Die empfohlene Rettungsmassnahme

`usb_host_lib_set_root_port_power(false/true)`, in der von V3 belegten Abfolge, vollstaendig
im `usb_lib_task`. `usb_host_uninstall()`/`install()` wird **nicht** empfohlen: strikt
schlechter (V3). Ein EP0-Abbruch existiert nicht (C, belegt: `usbh.c:197-207`).
Vorbedingungen, die vorher behoben sein muessen, sonst greift die Massnahme ins Leere:
- der fehlende `interface_release()` (A `:858-860`), weil er das Deregister blockiert
- der Zugriff auf `device_.dev_hdl` ohne `device_mutex_` (A/C/V3-R6, `:141` gegen `:883`)
- die Kopplung von `ALL_FREE` an `NO_CLIENTS` (`transport_esp32.cpp:941`), sonst wird das
  Ereignis verworfen, auf das die Abfolge wartet

## 5. Die NUT-Seite

Der Mechanismus „eingefrorenes `OL`" ist **widerlegt** (V4). Nicht behaupten.
Die Folge steht: auf **keinem** Ausfallpfad faehrt der angeschlossene Rechner herunter.
Zwei billige Reparaturen (Altersgrenze ueber `last_successful_read_`; `DATA-STALE` statt
`VAR-NOT-SUPPORTED` in `GET VAR`, `nut_server.cpp:529`) machen den Ausfall **ehrlich, nicht
harmlos** — `upsmon` faehrt wegen Veraltung allein nie herunter. Diese Einschraenkung gehoert
ausdruecklich ins Ergebnis, sonst haelt der Leser eine Protokollkorrektur fuer einen Schutz.
Der Altbefund 5 (`OB` aus frischen Nichtdaten) gilt weiter, fuer den anderen Ausfallpfad.

## 6. Beweislage

Die Aussage des Nutzers — zweimal ausgefallen, einmal per Neustart behoben (erst im zweiten
Anlauf), einmal per Umstecken — ist **Primaerevidenz** und gilt, auch wo das Repo sie nicht
belegt. D's Befund heisst nicht „Vorfall B gab es nicht", sondern „das Repo haelt ihn nicht
fest". Dass es ihn nicht festhaelt, ist selbst ein Beobachtbarkeitsbefund.
