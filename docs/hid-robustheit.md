# HID-Robustheit: Ergebnis des Review-Zyklus

Stand 2026-08-23.

**Worum es geht.** Die USB-Verbindung zur Eaton Ellipse ECO 1200 ist zweimal dauerhaft
ausgefallen, waehrend die ESPHome-Firmware auf dem Waveshare ESP32-S3-ETH normal weiterlief
(Ethernet, API, Webserver und NUT-Server antworteten). Behoben wurde es einmal durch einen
Neustart des ESP32 — erst im zweiten Anlauf —, einmal durch Abziehen und erneutes Anstecken
des USB-Kabels. Die Charta des Zyklus steht in
`docs/superpowers/plans/2026-08-23-hid-robustheit.md`.

**Wie das Dokument entstanden ist.** Vier Review-Agenten mit getrennten Blickwinkeln
(A: liegengebliebene Ressourcen im Transport · B: Wiederanlauf, Rueckfallebenen,
Beobachtbarkeit · C: Vertrag der ESP-IDF-USB-Host-API · D: Beweislage und Zeitleiste),
danach vier adversarielle Gegenpruefungen der wichtigsten Behauptungen (V1: Watchdog ·
V2: „Device Poisoning" · V3: Port-Power-Zyklus · V4: NUT-Veraltung), danach die Adjudikation
des Kontrolleurs. Die neun Einzelberichte liegen in `docs/hid-robustheit/` (die vier
Blickwinkel, die vier Gegenpruefungen und die Adjudikation des Kontrolleurs); dieses Dokument
ist ohne sie verstaendlich und verweist auf sie nur fuer Einzelheiten.

**Das Ergebnis in zwei Saetzen.** Es gibt zwei verschiedene, beide im Code belegte
Ausfallarten — einen haengenden EP0-Transfer, der laut ausfaellt und sich per Watchdog selbst
neu startet, und ein `DEV_GONE` ohne jeden Wiederanlauf, das still und dauerhaft ist; der
Vorfall des Nutzers ist die zweite Art, belegt durch Ausschluss. Warum der **erste** Neustart
nicht half, erklaert kein Firmware-Mechanismus — die Firmware garantiert nur, dass es ohne
Eingriff nie wieder hochkommt, waehrend die Geraeteseite entschied, ob ein einzelner Neustart
die Enumeration schaffte.

---

## 1. Was passiert ist

Die Aussage des Nutzers ist **Primaerevidenz** und gilt, auch wo das Repo sie nicht belegt.

### Gesichert (Beobachtung)

- Waehrend beider Ausfaelle lief die Firmware weiter: Ethernet, API, Webserver und NUT-Server
  antworteten. Kein Absturz, kein Watchdog-Reboot, kein Log-Sturm
  (`eaton-ellipse-eco.yaml:235-236`).
- Der tatsaechlich gebaute Stand hat den Task-Watchdog mit 5 s Timeout und `PANIC=y`:
  `sdkconfig.eaton-ellipse-eco:1321-1324`. Am Build-Artefakt nachgesehen, nicht aus der Charta
  uebernommen.
- Der ESPHome-Loop-Task ist bei diesem Watchdog **angemeldet** — nicht durch die IDF, sondern
  durch ESPHome selbst: `esp_task_wdt_add(nullptr)` in `esphome/components/esp32/hal.cpp:47-54`,
  gerufen aus `arch_init()` im Loop-Task. Der Aufruf ist im gelinkten Image vorhanden (V1).
- Nur **ein** Vorfall ist mit Reparaturmethode und Begruendung dokumentiert (Vorfall A,
  Neustart-Fix, `eaton-ellipse-eco.yaml:225-241` und Commit-Body `bd16ddd`).
- **Der zweite Vorfall (Kabel-Fix) hat im Repo keine Spur hinterlassen.** Es gibt dazu keine
  eigenstaendige Aufzeichnung — kein Datum, keine Uhrzeit, keinen Firmware-Stand, keine Dauer,
  nur eine Zusammenfassungszeile in der Charta. Das heisst nicht „es gab ihn nicht"; es heisst,
  das Repo haelt ihn nicht fest, und das ist selbst ein Beobachtbarkeitsbefund.
- Fuer keinen der beiden Vorfaelle liegt ein Boot- oder Crash-Log vor. Der YAML-Kommentar haelt
  ausdruecklich fest, dass der Boot-Log „nach einem Neustart weg ist"
  (`eaton-ellipse-eco.yaml:228-229`).
- `usb_state` und der Neustart-Knopf existierten zum Zeitpunkt **beider** Vorfaelle noch nicht —
  sie sind die Reaktion auf Vorfall A (Commit `bd16ddd`).
- Die USV ist ein self-powered Geraet, `USB VCC` und `POE 5V` sind laut Schaltplan direkt
  verbunden (`docs/hardware-esp32s3-eth-usb.md:31-34,67-69`).

### Interpretation, nicht Beobachtung

- „`update()` kehrt endlos frueh zurueck" (Commit-Body `bd16ddd`) gilt nur fuer den Zweig, in
  dem `transport_->is_connected()` dauerhaft false bleibt (`ups_hid.cpp:41-47`). Bleibt
  `connected_` wahr, nimmt `update()` den anderen Zweig und versucht wirkungslos weiter
  (`ups_hid.cpp:60-86`). **Welcher Zweig im Vorfall lief, ist in keiner Quelle festgehalten.**
- „Ein Neustart enumeriert den USB-Bus neu und hat es behoben" ist eine Erklaerung, keine
  Beobachtung. Beobachtet ist nur: Neustart (2. Versuch) → Fehler weg.
- Dass Vorfall A und B **denselben** Mechanismus hatten, ist eine Setzung. Belegt ist nur
  dasselbe aeussere Symptombild.
- Ob der Transferkontext-Fix `d338c7b` waehrend eines der Vorfaelle schon auf dem Geraet lief,
  ist **nicht feststellbar**. Alle sechs Commits des Bursts vom 2026-08-23 liegen innerhalb von
  drei Minuten (09:48:52–09:51:43); die naheliegendste Lesart ist, dass beide Vorfaelle auf
  einem Stand ohne `d338c7b` liefen — eine Lesart, kein Beleg.
- Die aeltere, in `ARBEITSSTAND.md` und `docs/offene-punkte.md` dokumentierte Absturzserie
  (Report-Deskriptorabruf, `GET_REPORT id=0x30`) betrifft **einen anderen Vorgang** und endete
  mit einem Reboot. Sie unbesehen auf diesen Vorfall zu uebertragen ist ein Fehlschluss.

### Was das ausschliesst

1. **Der Loop-Task war nicht laenger als ~5 s am Stueck blockiert.** Direkt beobachtet, weil
   alle Dienste antworteten; unabhaengig davon bestaetigt durch V1: der Loop-Task ist am
   Watchdog angemeldet, `PANIC=y`, und ESPHome fuettert den Watchdog nur **zwischen**
   Komponentenaufrufen (`core/scheduler.cpp:642-649`), nie waehrend eines `update()`.
   Kein Reboot ⇒ kein blockierender Pfad.
2. **Kein Crash, keine Exception.** Damit scheidet jeder Mechanismus aus, der zwingend zu
   Assert oder Fault fuehrt — ausser er hat zusaetzlich einen stillen Pfad.
3. **Der erste Neustart half nicht.** Das schliesst jede Erklaerung aus, die ausschliesslich
   auf einem ESP32-internen Softwarezustand beruht, den ein Neustart restlos loescht.
4. **Der Kabel-Fix engt allein nicht ein.** Neustecken erzwingt Disconnect/Reconnect auf
   beiden Enden gleichzeitig und unterscheidet Host- von Geraeteseite nicht.

---

## 2. Die zwei Ausfallarten

Der Kern dieses Zyklus: es gibt **zwei** verschiedene Ausfallarten, nicht eine. Sie sind beide
real, beide im Code belegt, und sie muessen sauber auseinandergehalten werden, weil sie
verschiedene Gegenmassnahmen brauchen.

### Art I — haengender EP0-Transfer

**Der Mechanismus.** `transfer->timeout_ms` ist in ESP-IDF 5.5.5 **unimplementiert**. Der
Header sagt es woertlich:

```c
uint32_t timeout_ms;   /**< Timeout (in milliseconds) of the packet (currently not supported yet) */
```
(`usb_types_stack.h:175`)

Eine Volltextsuche ueber `components/usb/` findet genau diese eine Zeile — die Deklaration,
keinen Leser. Weder `usb_host.c` noch `usbh.c` noch `hcd_dwc.c` werten das Feld aus. Die
Komponente setzt es dreimal (`transport_esp32.cpp:197`, `:292`, `:383`), folgenlos. Ebenso
wird `USB_TRANSFER_STATUS_TIMED_OUT` (`usb_types_stack.h:103`) von **keiner** Stelle des
Stacks je gesetzt: die einzige Stelle, die bei einem Fehler einen Status vergibt, ist
`_buffer_parse_error()` (`hcd_dwc.c:2506-2529`), und sie kennt nur `CANCELED`, `NO_DEVICE`,
`ERROR`, `OVERFLOW`, `STALL`.

Der Host-Stack bricht einen Control-Transfer also nur ab, wenn die **Hardware** einen Fehler
meldet. Ein Geraet, das antwortet, aber mit NAK — die normale USB-Flusskontrolle —, faellt in
keine der Fehlerklassen von `usb_dwc_hal_chan_error_t`; einen NAK-Zaehler gibt es in der HAL
nicht. Der Transfer bleibt eingereiht, **fuer immer**.

Damit laeuft `xSemaphoreTake()` (`transport_esp32.cpp:224`) in seinen Timeout, waehrend der
Callback nie anlaeuft. Die Referenzzaehlung der Komponente (`transport_esp32.cpp:36-64`) ist
gegen einen *verspaeteten* Callback korrekt — gegen einen *ausbleibenden* ist sie es nicht:
`refs` bleibt bei 1, und `ctx->sem`, `ctx->transfer` und `ctx` sind fuer die Laufzeit des
Geraets verloren. Rund **280 B je GET_REPORT**, rund **470 B je String-Deskriptor** (A hat das
gegen `usb_private.c:27` und die Strukturdefinitionen ausgezaehlt; die ~80 B fuer das
FreeRTOS-Semaphor sind der einzige geschaetzte Posten). Ohne PSRAM kommt alles aus demselben
internen SRAM (`CONFIG_SPIRAM` nicht gesetzt).

Dazu ein Selbstverstaerkungseffekt: `usbh_dev_submit_ctrl_urb()` (`usbh.c:1526`) reiht jeden
weiteren Control-URB in dieselbe Default-Pipe ein und kennt **keine Tiefenbegrenzung**.
`usb_host_transfer_submit_control()` liefert also weiter `ESP_OK`, und jeder folgende Transfer
wartet seine vollen 15 s ab und bleibt ebenfalls liegen. Ein festsitzender Transfer macht aus
jedem folgenden einen weiteren festsitzenden.

**Was danach passiert.** Der Aufrufer wartet `protocol_timeout: 15 s` auf dem Loop-Task, der
Task-Watchdog schlaegt nach 5 s zu, `PANIC=y` → **Panik-Neustart**. Art I ist laut,
hinterlaesst Spuren im Crash-Handler und heilt sich selbst.

*Einschraenkung zur Kostenrechnung.* Bericht A rechnet einen vollstaendigen Lesezyklus mit
26 × 15 s = 390 s durch und kommt auf ~7,3 kB Verlust je Zyklus bzw. ~67 kB/h, mit erschoepftem
Heap nach eineinhalb bis zweieinhalb Stunden. Diese Rechnung setzt A's Annahme voraus, der
Loop-Task haenge an keinem Watchdog — **V1 hat diese Annahme widerlegt**. Ein Zyklus laeuft
nicht 390 s durch; nach ~5 s Blockade gibt es einen Neustart. Der Leckmechanismus je Transfer
bleibt belegt, der langfristige Heapverlauf nicht.

*Offener Widerspruch.* Wie viele Reports `EatonProtocol::read_data()` je Zyklus absetzt, ist
zwischen den Berichten strittig: A hat **13** ausgezaehlt („die restlichen sind
auskommentiert"), B, C und V4 sowie `docs/code-review-hid-nut.md` Befund 4 nennen **19**. Die
Adjudikation entscheidet das nicht. Fuer die Wanduhrzeit eines blockierten Zyklus macht das
den Unterschied zwischen ~6,5 und ~9,5 Minuten; fuer den Mechanismus ist es unerheblich.

**Woran man Art I im Nachhinein erkennt.**
- Ein Panik-Reboot mit `Task watchdog got triggered` und `loopTask` in der Liste.
- Ein Heap, der in Stufen faellt (Messung: `heap_caps_get_free_size(MALLOC_CAP_INTERNAL)` und
  `..._DMA` alle 10 s protokollieren; ein flacher Verlauf widerlegt Art I).
- Kein Callback mehr: den numerischen `t->status` in `control_transfer_done()`
  (`transport_esp32.cpp:59-65`) mitloggen, bevor er zu `ESP_FAIL` eingedampft wird. Bleibt der
  Callback im Ausfall ganz aus, ist Art I am Geraet bestaetigt.

**Erklaert Art I den Vorfall? Nein.** Es gab keinen Selbstneustart. Art I ist ein echter,
offener Befund und ein bekannter Upstream-Fall — teilweise entschaerft durch die
Report-ID-Sperrliste (`transport_esp32.cpp:150-159`), die genau dieses Verhalten fuer fuenf
Eaton-Report-IDs bereits abfaengt („devices hang the control transfer on a handful of report
IDs; the request never completes"). Die Sperrliste deckt fuenf IDs ab; abgefragt werden 18
andere. Die Zahl war zwischen den Berichten strittig (A zaehlte 13, B/C/V4 und
`code-review-hid-nut.md` Befund 4 nennen 19); der Kontrolleur hat sie am Code ausgezaehlt:
`EatonProtocol::read_data()` setzt 18 aktive, nicht auskommentierte `read_hid_report()`-Aufrufe
ab. Keiner der beiden Werte stimmte.

**Und es gibt keinen Ausweg im Vertrag.** `usb_host_endpoint_halt()`, `_flush()` und `_clear()`
(`usb_host.h:540/560/580`) gehen alle durch `usbh_ep_get_handle()` und damit durch
`check_ep_addr()` (`usbh.c:197-207`), das Endpunktadresse 0 ausdruecklich ablehnt: „EP0 is the
owned/managed by USBH, thus must never by directly addressed by users". Sie liefern
`ESP_ERR_INVALID_ARG`, ohne den Bus zu beruehren. **Einen eingereihten EP0-Transfer abzubrechen
ist ueber die oeffentliche API nicht moeglich.** Der einzige Weg zurueck ist ein Ereignis, das
den Stack selbst dazu bringt, EP0 zu spuelen — eine Trennung oder das Abschalten des Root-Ports.

### Art II — `DEV_GONE` ohne Wiederanlauf

**Der Mechanismus.** `connected_` wird an **genau einer** Stelle auf true gesetzt:
`transport_esp32.cpp:829`, im Erfolgszweig von `handle_new_device()`. Diese Funktion ist von
genau zwei Stellen erreichbar — vom Client-Ereignis `USB_HOST_CLIENT_EVENT_NEW_DEV`
(`transport_esp32.cpp:758-761`) und von der **einmaligen** Anfangs-Enumeration in
`find_and_open_device()` (`:587-593`), die ihrerseits nur aus `initialize()` (`:91`) und damit
nur aus `setup()` laeuft.

Nach einem `handle_device_gone()` (`:864-893`) steht der Transport auf `connected_ = false`,
`dev_hdl = nullptr`. Es gibt **keinen zweiten `usb_host_device_addr_list_fill()`-Durchlauf,
keinen Timer, kein Nachfassen.** Der Transport wartet auf ein `NEW_DEV`, das er nie anfordert.

Und ein `NEW_DEV` entsteht nur, wenn der Hub-Treiber am Root-Port eine **neue Verbindung**
sieht (`usbh.c:911-918`). Die API kennt ueberhaupt nur zwei Client-Ereignisse
(`usb_host.h:47-50`); fuer „haengt am Bus, antwortet aber nicht" gibt es keines. Die Ellipse
ECO ist self-powered und `USB VCC` liegt fest an `POE 5V` — sie haelt ihren D+-Pull-Up
durchgehend oben, solange PoE anliegt. Bleibt das Kabel gesteckt, gibt es nie eine neue
Verbindung, also nie ein `NEW_DEV`, also nie wieder `connected_ = true`.

`update()` kehrt ab `ups_hid.cpp:43` unbegrenzt frueh zurueck: **schnell, ohne Blockade, ohne
Watchdog, ohne Log-Sturm**, mit einer `DEBUG`-Zeile alle zehn Sekunden und weiterlaufendem
Ethernet, API und NUT-Server. Das ist das gemeldete Symptom, Wort fuer Wort.

Es erklaert auch, warum eine der beiden Handbehebungen sofort wirkte: Kabel ziehen erzeugt die
Trennung, Kabel stecken die neue Verbindung — und damit genau das `NEW_DEV`, auf das die
Firmware seit Stunden vergeblich wartet.

*Was den `DEV_GONE` ausgeloest hat* — Busfehler, Ueberstrom, ein `HCD_PORT_EVENT_ERROR` — ist
aus dem Code nicht zu klaeren und bleibt Hypothese. Fuer die Senke ist es unerheblich: sie ist
von der Ursache unabhaengig.

**Abgrenzung.** Zwei Senken in der Komponente erzeugen dasselbe aeussere Bild, liegen aber
nicht im Transport: `mark_failed()` (`ups_hid.cpp:62`) stoppt das Poll-Intervall dauerhaft, und
der Protokoll-Reset (`ups_hid.cpp:80-84`) laeuft wirkungslos im Kreis. Beide lassen
`usb_state` auf `Connected (…)` stehen. Genau daran sind sie zu unterscheiden — siehe unten.

**Woran man Art II im Nachhinein erkennt.**
- `usb_state` steht auf `Device disconnected (VID 0x0463, PID 0xffff, was in use)` → Art II,
  die Senke liegt im Transport.
- `usb_state` steht auf `Connected (…)` und alle Sensoren frieren in derselben Sekunde ein →
  eine der Komponenten-Senken, nicht Art II.
- NUT verhaelt sich unterschiedlich: bei Art II faellt `is_connected()` und der Server
  antwortet ehrlich nichts; bei den Komponenten-Senken meldet er `OB ALARM` (Abschnitt 6).
- Als Zahl: die Differenz `usb_dev_gone_total − usb_dev_new_total` beantwortet die Kernfrage
  direkt — hat der Bus je wieder ein Geraet gemeldet?

**Erklaert Art II den Vorfall? Ja — durch Ausschluss.** Es gab keinen Selbstneustart, und V1
hat bewiesen, dass ein blockierender Pfad zwingend einen Neustart erzeugt haette. Damit bleibt
der nicht-blockierende Pfad, und das ist Art II.

---

## 3. Was unerklaert bleibt

**Warum der erste Neustart nicht half, erklaert kein Firmware-Mechanismus.** D und V2 kommen
unabhaengig darauf. V2 fuehrt es am schaerfsten aus: saemtlicher Zustand der geprueften
Firmware-Mechanismen liegt im RAM des ESP32 — die Adress-Bitmap
`client_obj->dynamic.opened_dev_addr_map` (`usb_host.c:166-176`), die `interface_tailq` des
Clients (`usb_host.c:1032`), die Geraeteliste der USBH. Jeder Neustart, Soft-Reset wie
Power-Cycle, loescht das restlos. Ein solcher Mechanismus sagt zwingend voraus, dass **schon
der erste** Neustart hilft. Beobachtet wurde das Gegenteil.

Bericht B nennt als einzige firmwareseitige Erklaerung ein gescheitertes
`usb_host_device_close()` in `handle_device_gone()`, das den Port dauerhaft in `RECOVERY`
haelt und danach auch echtes Neustecken wirkungslos machte. Auch dieser Zustand liegt
vollstaendig im ESP32; die Adjudikation laesst ihn als Erklaerung nicht gelten.

Beide Ebenen gelten damit gleichzeitig: **die Firmware garantiert, dass es ohne Eingriff nie
wieder hochkommt; die Geraeteseite entschied, ob ein einzelner Neustart die Enumeration
schaffte.**

Das wird durch V3 verschaerft. `usb_host_install()` legt die PHY mit `.otg_io_conf = NULL` an
(`usb_host.c:488-495`); nur ueber `otg_io_conf` wuerde das `drvvbus`-Signal ueberhaupt auf einen
GPIO gelegt (`usb_phy.c:129-131`). Ohne das ist `PRTPWR` ein **reines Registerbit ohne jeden
Ausgang**, und im Host-Modus sind die VBUS-Eingaenge des Cores ohnehin fest auf „gueltig"
verdrahtet (`usb_phy.c:168-172`). VBUS faellt also nicht. Der Port-Power-Zyklus bildet damit
nur die **Host-Haelfte** des Neusteckens nach — ein Neustart des ESP32 ebenfalls, denn auch der
laesst `POE 5V` und damit `USB VCC` stehen. Liegt der Fehler geraeteseitig, hilft **keine**
Firmware-Massnahme.

Daraus folgt eine Diagnoseregel (V3, Abschnitt 3.3), die heute noch nicht entschieden ist:
- Hat ein blosser **Geraeteneustart** die Verbindung wiederhergestellt, liegt der Fehler
  host-seitig, und der Port-Power-Zyklus sollte ihn ebenso beheben — schneller und ohne
  Neustart.
- War **nur das Umstecken** wirksam, liegt der Fehler geraeteseitig, und weder Port-Zyklus noch
  Reboot koennen ihn beheben. Dann bliebe nur eine schaltbare VBUS-Leitung in Hardware.

**Dieses Dokument verkauft keine Garantie.** Es sagt bei jeder Massnahme, was sie abdeckt und
was nicht.

Weiter offen, jeweils mangels Aufzeichnung:
- Welchen der beiden `update()`-Zweige der Vorfall genommen hat (die zentrale offene Frage aus
  Bericht D).
- Ob Vorfall B ueberhaupt eine von Vorfall A verschiedene Ursache hatte.
- Welcher Firmware-Stand waehrend der Vorfaelle lief.
- Eine von D ausdruecklich nicht ausschliessbare Alternativlesart: der erste Neustart traf
  einen Zustand, der sich kurz danach wieder einstellte — dann waere die Ursache
  periodisch statt zustandsbehaftet. Aus den Quellen nicht unterscheidbar.

---

## 4. Befunde

Zusammengefasst und entdoppelt: A und C haben mehrere Stellen aus verschiedenen Richtungen
gefunden, sie stehen hier als **eine** Zeile mit beiden Blickwinkeln. Befunde, die bereits in
`docs/code-review-hid-nut.md` stehen, sind als „bekannt" markiert und **nicht** als neu
gefuehrt. Belegstellen sind `transport_esp32.cpp` / `ups_hid.cpp` / `nut_server.cpp` in
`esphome-components/components/`, sofern nicht anders angegeben.

Spalte „Vorfall": erklaert der Befund den beobachteten Ausfall — ja / nein / beitragend.

| Schwere | Stelle | Befund | Vorfall |
|---|---|---|---|
| KRITISCH | `transport_esp32.cpp:197,292,383` gegen `usb_types_stack.h:175` | Ein per NAK gehaltener Control-Transfer hat kein Zeitlimit, sein Callback laeuft nie, und Transfer, DMA-Puffer, Semaphor und Kontext lecken (~280 B je GET_REPORT); der Stack nimmt weitere Transfers unbegrenzt dahinter an (`usbh.c:1526`). Art I. (A: Ressourcen · C: Vertrag) | nein |
| KRITISCH | `transport_esp32.cpp:829` gegen `usb_host.h:47-50` | `connected_` wird nur in `handle_new_device()` true; nach einem `DEV_GONE` fragt niemand den Bus erneut ab, und bei gestecktem self-powered Geraet kommt nie wieder ein `NEW_DEV`. Art II. (B: Zustandsautomat · C: Ereignisschiene) | **ja** |
| KRITISCH | `transport_esp32.cpp:858-860` (A zaehlt `:860-861`) | `handle_new_device()` schliesst das Geraet auf dem Fehlerpfad ohne `usb_host_interface_release()`; `usb_host_device_close()` liefert dann `ESP_ERR_INVALID_STATE` (`usb_host.c:1030-1042`), der Rueckgabewert wird verworfen, das Handle weggeworfen. Blockiert dauerhaft `usb_host_client_deregister()` und damit `teardown_usb_host()` — Vorbedingung jeder Erholungsstufe. (A · V2: TEILWEISE) | nein |
| KRITISCH | `ups_hid.cpp:62` | `mark_failed()` setzt `COMPONENT_STATE_FAILED`; der Scheduler ueberspringt Poll-Intervalle gefallener Komponenten dauerhaft (`core/scheduler.h:381-387`). Danach laeuft `update()` bis zum Neustart nicht mehr — kein Lesen, kein `publish_usb_state()`. Umkehrbar waere es in einer Zeile (`reset_to_construction_state()`), im ganzen Projekt gibt es keinen Aufrufer. (B) | beitragend |
| KRITISCH | `nut_server.cpp:1026-1040`, `:529` | Weder `has_ups_data()` noch `get_ups_status()` pruefen jemals das **Alter** der Daten, nur den USB-Link. Der von B behauptete Mechanismus „eingefrorenes `OL`" ist widerlegt (V4); die Folge bleibt: auf keinem Ausfallpfad faehrt der angeschlossene Rechner herunter. Siehe Abschnitt 6. (B · V4: TEILWEISE; Altbefund 5 gilt weiter fuer den anderen Pfad) | beitragend |
| HOCH | `transport_esp32.cpp:867-885` | `handle_device_gone()` ist die einzige Stelle, die im Betrieb Ressourcen hergibt — und ueberspringt den gesamten Aufraeumblock, sobald `device_.dev_hdl` nicht mehr passt (`:869`), und prueft die Rueckgaben von `interface_release`/`device_close` nicht (`:881-882`). Ein einmaliger Fehler wird hier zum dauerhaften. (A · B) | beitragend |
| HOCH | `transport_esp32.cpp:215,313,401` | `new ControlTransferCtx()` ist die einzige ungepruefte Allokation der drei Transferpfade. Bei `CONFIG_COMPILER_CXX_EXCEPTIONS` aus fuehrt ein fehlschlagendes `new` zu `abort()`, nicht zu `nullptr` — ein Panic-Reboot ohne erkennbaren Bezug zur Ursache. Noetig waere `new (std::nothrow)`. (A) | nein |
| HOCH | `transport_esp32.cpp:141,193,222` gegen `:867-883` | Die drei Transferfunktionen lesen `device_.dev_hdl`, `client_hdl` und `interface_num` roh vom Loop-Task, waehrend der Client-Task dieselben Felder unter `device_mutex_` beschreibt; alle **anderen** Zugriffe der Datei nehmen den Mutex. Fenster fuer ein Submit auf ein freigegebenes Geraeteobjekt (`usbh.c:1056-1063`). Vorbedingung jeder Erholungsstufe — heute selten, mit Automatik der Regelfall. (A · C · V3-R6) | nein |
| HOCH | `transport_esp32.cpp:528-558`, `:920-949` | `teardown_usb_host()` ist nicht vertrauenswuerdig: das Stoppflag erreicht den in `portMAX_DELAY` geparkten `usb_lib_task` nie (`usb_host_lib_unblock()`/`usb_host_client_unblock()` werden nirgends benutzt), die 500-ms-Wartezeit ist eine Schaetzung statt einer Synchronisation, **kein einziger** Rueckgabewert wird geprueft, die Schleifenbedingung `:920` kann `usb_host_device_free_all()` ueberspringen und direkt `uninstall()` rufen, und ein `usb_host_install()` in der Gegenrichtung existiert ausserhalb des Task-Rumpfs nicht. (A · B · C; die 500-ms-Wartezeit selbst ist **bekannt**, `docs/code-review-hid-nut.md` Teil 2, Beobachtungen) | nein |
| HOCH | `ups_hid.cpp:80-84` | Der Wiederholungszweig wirft ein Protokollobjekt weg, dessen einziger Zustand zwei Felder sind, und laesst danach die Factory neu laufen — die auf `GenericHidProtocol` durchfaellt (`protocol_factory.cpp:178-188`), also genau auf das Protokoll, vor dem `eaton-ellipse-eco.yaml:66-67` warnt. Zudem setzt `:83` den Fehlerzaehler zurueck, die Eskalation waechst nie. (B) | beitragend |
| HOCH | `ups_hid.cpp:57,77` | Ein Zaehler `consecutive_failures_` fuer zwei Fehlerarten mit gegensaetzlichen Folgen: Erkennungsfehler enden irreversibel in `mark_failed()`, Lesefehler in einem Reset mit Zaehlerloeschung. Welcher Zweig die Schwelle erreicht, haengt an der Reihenfolge, nicht an der Schwere. (B) | nein |
| HOCH | `transport_esp32.cpp:955-982` | Liefert `usb_host_client_handle_events()` dauerhaft einen Fehler, dreht der Client-Task bis zum Neustart im 100-ms-Takt im Kreis, ohne je ein Ereignis zu liefern — ohne Zaehler, ohne Eskalation, ohne Neuregistrierung. Damit ist Art II endgueltig. (B) | beitragend |
| HOCH | `transport_esp32.cpp:222,320,408` gegen `:592`, `:760` | Die Client-API wird aus drei Tasks bedient; die IDF-Doku verlangt ausdruecklich genau einen (`usb_host.rst:89`). In v5.5.5 haelt die Implementierung die heute genutzten Faelle aus, aber es ist keine zugesicherte Eigenschaft — und **jede** Erholungsstufe, die `close`/`open`/`deregister` anfasst, verlaesst diesen Toleranzbereich. (C) | nein |
| HOCH | `transport_esp32.cpp:61` | `control_transfer_done()` dampft sechs erreichbare Transferstatus auf `ESP_OK`/`ESP_FAIL` ein und wirft damit die einzige Information weg, die eine gezielte Erholung erlauben wuerde: `STALL` („Geraet lebt, mag nur diese Frage nicht") gegen `NO_DEVICE` („Geraet ist fort") gegen ausbleibender Callback (Art I). (C) | nein |
| MITTEL | `transport_esp32.cpp:76` → `:91` → `:592` → `:777` | `initialize()` kann sich auf dem nicht-rekursiven `device_mutex_` selbst verklemmen. Das Zeitfenster ist heute praktisch unerreichbar (`CONFIG_USB_HOST_DEBOUNCE_DELAY_MS=250` gegen ~200 ms Vorlauf), aber es wartet auf jede Aenderung an einer dieser Zahlen. Der Loop-Task staende dann schon in `setup()` still. (A) | nein |
| MITTEL | `usbh.c:1058` gegen `transport_esp32.cpp:547` | `assert(num_ctrl_xfers_inflight == 0)` ist auf diesem Build scharf (`ASSERTION_LEVEL=2`) und feuert, sobald `usb_host_device_close()` aus einem **anderen** Task laeuft, waehrend der Loop-Task noch einen Transfer offen hat. Der heutige `DEV_GONE`-Pfad ist belegbar sicher; jede kuenftige Stufe „schliessen und neu oeffnen" ist es nicht. (C · A) | nein |
| MITTEL | `ups_hid.h:157`, `ups_hid.cpp:72` | `last_successful_read_` wird geschrieben, nie gelesen — die halbfertige Vorstufe der fehlenden Totmann-Schaltung. Was fehlt: ein Leser, ein Scharfschalten (das Feld steht beim Boot auf 0), die Unterscheidung „nie ein Geraet gesehen" von „hatte eins und es verstummte", eine aus `get_update_interval()` abgeleitete Schwelle statt einer Magic Number, und ueberlaufsichere Arithmetik. (B; **bekannt** als Teilaussage, Teil 2, Befund 12) | — |
| MITTEL | `ups_hid.h:156` | `connected_` in der Komponente ist ein totes, nie gelesenes Duplikat des Transportzustands — zwei Wahrheiten ueber eine Verbindung. (B; **bekannt**, Teil 2, Befund 12) | — |
| MITTEL | `ups_hid.cpp:661-671` | Riefe man `cleanup()` heute auf, waere es ein Use-after-free zweier FreeRTOS-Tasks: beide halten den `Esp32UsbTransport*` als Task-Argument und dereferenzieren ihn im 10-ms-Takt, waehrend `transport_.reset()` genau dieses Objekt zerstoert. `vTaskDelay(500)` ist kein Beweis, dass sie beendet sind. (B; dass `cleanup()` keinen Aufrufer hat, ist **bekannt**, Teil 2, Befund 12) | nein |
| MITTEL | `constants_ups.h:240-252`, `ups_hid.cpp:41` | `usb_reason` kennt keinen Wert fuer „verbunden, aber die Lesevorgaenge scheitern" — genau den Zustand, um den es geht. Und weil `publish_usb_state()` die erste Anweisung in `update()` ist, friert die Entity nach `mark_failed()` auf ihrem letzten Wert ein, ohne dass ein Fehlerzustand nach aussen ginge. (B) | beitragend |
| NIEDRIG | `transport_esp32.cpp:963` | `USB_CLIENT_EVENT_TIMEOUT_MS` = 100 wird an einen Parameter `TickType_t timeout_ticks` uebergeben. Ergibt nur deshalb 100 ms, weil dieser Build mit `CONFIG_FREERTOS_HZ=1000` laeuft; bei der IDF-Voreinstellung von 100 Hz waeren es 1000 ms. Richtig waere `pdMS_TO_TICKS()`. (C) | nein |
| NIEDRIG | `transport_esp32.cpp:637-694` | `find_endpoints()` ermittelt `ep_in`/`ep_out` samt Paketgroessen, aber es gibt in der ganzen Komponente kein einziges `usb_host_transfer_submit()` — der gesamte Datenverkehr laeuft ueber EP0. Entwurfsentscheidung, keine Vertragsverletzung; sie loest den Vorfall auch nicht, weil ein NAK auf einer Interrupt-IN-Pipe ebenso wenig einen Callback erzeugt. (C) | nein |
| NIEDRIG | `transport_esp32.cpp:655,661` | `ep_offset` wird in der Endpunktschleife nicht je Index zurueckgesetzt; `usb_parse_endpoint_descriptor_by_index()` startet intern ohnehin bei `intf_desc` und nimmt den Offset nur als Grenzzaehler (`usb_helpers.c:150-170`). Der Offset waechst zu weit und kann den **zweiten** Endpunkt faelschlich als `nullptr` melden — trifft in aller Regel den ohnehin tolerierten OUT-Endpunkt. (V2) | nein |

### Belegte Negativergebnisse

Diese Punkte sind **kein** Befund, und das ist selbst ein Ergebnis — sie sparen der
Implementierung Irrwege:

- **Es gibt keinen EP0-Abbruch.** `usb_host_endpoint_halt/_flush/_clear` lehnen Adresse 0 ab
  (`usbh.c:197-207`). Eine Erholungsleiter kann nicht mit „Transfer abbrechen, Endpoint spuelen"
  beginnen, wie die Charta es skizziert (C).
- **Ein nicht geraeumter STALL auf EP0 ist kein Kandidat.** `ep0_pipe_callback()`
  (`usbh.c:438-482`) setzt bei `HCD_PIPE_EVENT_ERROR_STALL` selbst
  `DEV_ACTION_EP0_DEQUEUE | DEV_ACTION_EP0_CLEAR`, abgearbeitet in fester Reihenfolge
  (`usbh.c:748-756`). Der Stack raeumt EP0 selbsttaetig frei, solange `usb_lib_task` laeuft (C).
- **Ein Bus-Reset ohne Power-Cycle ist nicht oeffentlich.** `hcd_port_command(…, RESET)` liegt in
  `private_include/hcd.h`, und `_port_cmd_reset()` verlangt `num_pipes_queued == 0` — bei einem
  haengenden EP0-URB gerade nicht gegeben (C).
- **Die Referenzzaehlung der drei Transferpfade ist identisch korrekt**, Zeile fuer Zeile
  gegeneinander gehalten, einschliesslich des Zweigs „Submit scheitert selbst" (A).
- **Die Konfigurationsdeskriptoren lecken nicht.** `usb_host_get_active_config_descriptor()`
  reicht nur einen Zeiger auf den zwischengespeicherten Deskriptor durch; ein `free()` waere
  hier sogar falsch (A).
- **„Device Poisoning" derselben Busadresse ist unerreichbar.** Zwar scheitert jedes weitere
  `usb_host_device_open()` auf einer vergifteten Adresse dauerhaft — aber dieselbe Referenz, die
  das Adressbit haelt, verhindert, dass die Adresse je wieder vergeben wird:
  `get_next_free_dev_addr()` (`enum.c:191-207`) ueberspringt sie fuer immer und das Geraet
  bekommt beim Umstecken Adresse 2 (V2).

---

## 5. Empfehlungen

### Vorbedingungen — zuerst, sonst greift alles Weitere ins Leere

Diese drei Punkte sind keine Stufe, sondern die Voraussetzung dafuer, dass ueberhaupt eine
Stufe wirken kann:

1. **Das fehlende `usb_host_interface_release()`** in `handle_new_device()`
   (`transport_esp32.cpp:858-860`) — weil es `usb_host_client_deregister()` und damit
   `teardown_usb_host()` blockiert.
2. **Der Zugriff auf `device_.dev_hdl` ohne `device_mutex_`** (`transport_esp32.cpp:141` gegen
   `:883`) — heute ein seltenes Rennen, mit einem automatischen Erholungszyklus der Regelfall.
3. **Die Kopplung von `ALL_FREE` an `NO_CLIENTS`** (`transport_esp32.cpp:941`) — heute wird das
   `USB_HOST_LIB_EVENT_FLAGS_ALL_FREE`-Flag nur ausgewertet, wenn zuvor `NO_CLIENTS` kam. Ohne
   diese Entkopplung wartet Schritt 6 der Rettungsmassnahme auf ein Ereignis, das verworfen
   wird. `ALL_FREE` feuert, sobald `num_device == 0`, unabhaengig von Clients
   (`usbh.c:607,622-627`, `usb_host.c:347-353`).

### Stufe 0 — Auslöser und Architektur (kein USB-Eingriff)

- **Ausloeser:** `last_successful_read_` als Alter lesen (Befund B7), Zustandsfeld je Stufe mit
  eigenem Zeitstempel und eigenem Versuchszaehler (behebt den gemeinsamen Zaehler).
- **In-Flight-Zaehler** `std::atomic<int> inflight_control_`, hochgezaehlt nach erfolgreichem
  Submit (`:222`, `:320`, `:408`), heruntergezaehlt in `control_transfer_done()` (`:59-65`).
- **`mark_failed()` aus `ups_hid.cpp:62` entfernen** — es ist die einzige Anweisung im ganzen
  Pfad, die alle folgenden Stufen unerreichbar macht. `status_set_error()` meldet den Fehler
  nach aussen, **ohne** den Poller zu stoppen.
- **Timeout-Budget trennen:** der Erkennungspfad darf nicht mit `protocol_timeout: 15s`
  arbeiten; `timing::USB_CONTROL_TRANSFER_TIMEOUT_MS = 1000` liegt ungenutzt herum.
- **Beim Re-Detect das zuletzt erfolgreiche Protokoll festhalten** statt die Factory neu laufen
  zu lassen — schliesst den Generic-HID-Fallback aus.

**Task:** Loop-Task. **Aufwand:** klein, reine Buchfuehrung. **Deckt ab:** nichts fuer sich —
macht die Stufen 1–3 ueberhaupt ausloesbar und beobachtbar. **Deckt nicht ab:** jeden
USB-Zustand.

### Stufe 1 — Protokoll neu erkennen

**Ausloeser:** 3 × `update_interval` (30 s) ohne erfolgreichen Read, Transport meldet
verbunden, kein Transfer in der Schwebe.
**Was sie tut:** `active_protocol_` zuruecksetzen und gezielt das zuletzt erfolgreiche
Protokoll neu erkennen — nicht die Factory.
**Task:** Loop-Task, **in Scheiben**: eine Report-ID je `update()`-Aufruf. Selbst mit
1-s-Budget sind vier IDs × zwei Versuche 8 s und damit ueber dem 5-s-Watchdogfenster.
**Aufwand:** klein.
**Deckt ab:** ein Protokollobjekt in einem unbrauchbaren Zustand.
**Deckt nicht ab:** alles Uebrige. `EatonProtocol` hat praktisch keinen Zustand — fuer die
beobachteten Ausfaelle ist das die unwahrscheinlichste Erklaerung. Die Stufe steht nur deshalb
zuerst, weil sie fast nichts kostet und nichts kaputtmachen kann.

### Stufe 2 — Geraet schliessen und neu oeffnen

**Ausloeser:** 9 × `update_interval` (90 s), oder Stufe 1 zweimal ohne Erfolg — **und**
`inflight_control_ == 0`.
**Was sie tut:** `usb_host_interface_release()` → `usb_host_device_close()` (beide mit
geprueften Rueckgaben) → `usb_host_device_addr_list_fill()` → `handle_new_device(addr)`. Es
wird kein neuer USB-Code erfunden: Schritt 1–2 tut `handle_device_gone()` heute schon,
Schritt 3–4 tut `find_and_open_device()` heute schon einmal beim Start.
**Task:** `usb_client_task`, per Auftragsflagge zwischen zwei
`usb_host_client_handle_events()`-Aufrufen. **Nicht** auf dem Loop-Task —
`usb_host_interface_release()` nimmt `mux_lock` mit `portMAX_DELAY` und legt ggf.
`vTaskDelay(10)` ein.
**Aufwand:** mittel.
**Deckt ab:** den Fall, dass nur der *Client* den Faden verloren hat, das Geraet aber weiter
enumeriert ist. Ob das der Fall ist, sagt `usb_host_lib_info().num_devices`: `num_devices == 1`
bei `connected_ == false` beweist es und beweist zugleich, dass diese Stufe genuegt.
**Deckt nicht ab:** Art I. Ein Close bei eingereihtem EP0-Transfer laeuft **sicher** in
`assert(num_ctrl_xfers_inflight == 0)` (`usbh.c:1058`) — deshalb die harte Vorbedingung. Kommt
der Transfer **nie** zurueck, blockiert die Vorbedingung diese Stufe dauerhaft, und es muss
direkt auf Stufe 3 gesprungen werden. Und: ist der Stack das Geraet ganz los
(`num_devices == 0`), gibt es nichts zu oeffnen.

### Stufe 3 — Root-Port stromlos schalten (die Rettungsmassnahme)

Das ist der eigentliche Ertrag dieses Zyklus. `usb_host_lib_set_root_port_power(false)`
gefolgt von `(true)` ist ein von Espressif ausdruecklich vorgesehener und **in dessen eigener
CI mit geoeffnetem Geraet, beanspruchtem Interface und eingereihten Transfers getesteter** Weg
(`test_apps/usb_host/main/msc_client_async_dconn.c:253-256`).

Er raeumt eingereihte Transfers **sauber** ab: der Disconnect-Interrupt ist ein eigener
Core-Interrupt, den `usb_dwc_hal_port_deinit()` nicht maskiert; USBH setzt daraufhin
`EP0_FLUSH | EP0_DEQUEUE | PROP_GONE_EVT` in genau dieser Reihenfolge (`usbh.c:894-919`,
`:745-760`), die Callbacks laufen mit `USB_TRANSFER_STATUS_NO_DEVICE` an (`hcd_dwc.c:1807`,
`:1820`), und `num_ctrl_xfers_inflight` steht auf 0, **bevor** `DEV_GONE` beim Client ankommt.
Weder `hcd_urb_dequeue():2661` noch `usbh.c:1058` koennen dabei feuern.

Urteil der Gegenpruefung: **traegt mit Vorbehalt** — „wirkt, kann aber panicken, und das
Panicken ist vorhersagbar statt ueberraschend". Es gibt zwei eigene Panik-Pfade
(`hub.c:666`, `hub.c:435`), die genau durch die folgende Abfolge vermieden werden. Die Asserts
sind auf diesem Build scharf (`sdkconfig…:604,609`).

**Die sichere Abfolge.** Die Zustandsmaschine gehoert **vollstaendig in `usb_lib_task`**
(`transport_esp32.cpp:894-951`). Jeder andere Task setzt nur ein Flag.

1. **Beliebiger Task (Loop):** Ausfall erkennen — N aufeinanderfolgende Fehlschlaege oder kein
   erfolgreicher Poll seit T Sekunden. `recovery_requested_` (atomar) setzen, dann
   `usb_host_lib_unblock()` (`usb_host.h:215`). Der Lib-Task haengt in
   `usb_host_lib_handle_events(portMAX_DELAY, …)` (`transport_esp32.cpp:922`) und muss geweckt
   werden.
2. **`usb_lib_task`, direkt nach Rueckkehr aus `handle_events()`:** nur weitermachen, wenn
   `stage == IDLE`. `usb_host_lib_info(&info)` abfragen und **abbrechen, wenn
   `info.num_devices != 1`**. Das verhindert Panik-Pfad 2: `hub_root_stop()` setzt
   `root_port_state` bedingungslos auf `NOT_POWERED` (`hub.c:660`), und der Disconnect-Handler
   leitet daraus „da war ein Geraet" ab (`hub.c:424`) — ohne enumeriertes Geraet liefert
   `dev_tree_node_dev_gone()` `ESP_ERR_NOT_FOUND` in ein `ESP_ERROR_CHECK` (`hub.c:435`).
3. **`usb_lib_task`:** `usb_host_lib_set_root_port_power(false)`, `stage = WAIT_GONE`, Frist von
   2 s notieren. **Vorher nichts schliessen, nichts freigeben** — ein Close vorab traefe
   `usbh.c:1058`, und `usb_host_device_free_all()` loest den eingereihten Transfer nicht auf.
   An dieser Stelle im Ablauf ist die Ereignisschleife gerade geleert, `event_pending` ist mit
   hoher Wahrscheinlichkeit 0, und damit ist Panik-Pfad 1 (`hcd_dwc.c:1457` → `hub.c:666`)
   minimiert. **Nur aus diesem Task, nirgendwo sonst.**
4. **Stack, laeuft von selbst:** DISCONNINT → `hub.c:424` → `usbh_devs_remove()` → EPn
   halt/flush, EP0 flush + dequeue mit `NO_DEVICE`, danach `DEV_GONE` an den Client.
5. **`usb_client_task`:** das bestehende `handle_device_gone()`
   (`transport_esp32.cpp:864-893`) gibt das Interface frei und schliesst das Geraet. **Ohne
   diesen Close kein Free, kein Recycle, kein Wiedereinschalten**
   (`hcd_port_recover()`-Vorbedingungen, `hcd_dwc.c:1553-1555`).
6. **`usb_lib_task`:** auf `USB_HOST_LIB_EVENT_FLAGS_ALL_FREE` warten. Setzt Vorbedingung 3
   voraus.
7. **`usb_lib_task`:** kommt `ALL_FREE` nicht innerhalb der Frist (2 s), **nicht** erneut
   Power-OFF und **nicht** uninstall, sondern direkt `App.safe_reboot()`. Das ist der leise
   Fehlausgang: bleibt der Close aus, kommt es nie zur Port-Recovery, der Port bleibt tot, ohne
   Panik und ohne Log.
8. **`usb_lib_task`:** nach `ALL_FREE` `usb_host_lib_set_root_port_power(true)`. Bei
   `ESP_ERR_INVALID_STATE` in der naechsten Schleifenrunde erneut versuchen, hoechstens
   ~10 × 100 ms. `_port_cmd_power_on()` verlangt `HCD_PORT_STATE_NOT_POWERED`
   (`hcd_dwc.c:1210-1223`); ohne Wiederholung bleibt der Port dauerhaft stromlos — die stille
   Falle des Power-ON.
9. **`usb_client_task`:** erwartet `USB_HOST_CLIENT_EVENT_NEW_DEV` → das bestehende
   `handle_new_device()` oeffnet und claimt neu.
10. **`usb_lib_task`:** kein `NEW_DEV` innerhalb ~10 s → `App.safe_reboot()`. `stage = IDLE`
    erst nach erfolgreichem Claim.
11. **Uebergreifend:** hoechstens **ein** Zyklus je 10 Minuten, Zaehler als Entity
    veroeffentlichen.

**Aufwand:** gross — eine eigene Zustandsmaschine, plus die drei Vorbedingungen.
**Deckt ab:** die Host-Haelfte des Neusteckens, vollstaendig, einschliesslich Art I: der Zyklus
ist der einzige oeffentliche Weg, einen haengenden EP0-Transfer wieder loszuwerden.
**Deckt nicht ab:** die Geraete-Haelfte. `PRTPWR` ist ohne `otg_io_conf` ein reines
Registerbit, VBUS faellt nicht, die USV sieht keine Trennung und setzt ihren eigenen
Zustandsautomaten nicht zurueck (Abschnitt 3). Liegt der Fehler dort, laeuft der Zyklus ins
Leere. **Vor jeder Automatik gehoeren M1–M3 aus Abschnitt 8 gemessen** — ein Recovery-Zyklus,
der ins Leere laeuft, ist schlimmer als keiner.

### Nicht empfohlen: `usb_host_uninstall()` + `usb_host_install()` zur Laufzeit

**Strikt schlechter** als Stufe 3. Uninstall verlangt alles, was der Port-Power-Zyklus
verlangt, **und zusaetzlich** die Abmeldung des Clients — und jede Zwischenstufe ist ein
`abort()` statt eines Fehlercodes: `hub_root_stop()` (`hub.c:666`), `hub_uninstall()`
(`hub.c:618`), `hcd_port_deinit()` (`hcd_dwc.c:1437-1441`). Der eingereihte EP0-Transfer haelt
die Pipe am Leben, also muss derselbe Disconnect-/Close-/Free-Zyklus **vorher** komplett
gelaufen sein — den man aber nur ueber den Port-Power-Zyklus ausloesen kann. Uninstall ist
kein Ersatz, sondern ein Nachfolger mit mehr Panik-Pfaden.

Ebenfalls verworfen: **Client deregistrieren und neu registrieren.** Es setzt Stufe 2 ohnehin
voraus und bietet nichts Neues; und weil nur ein einziger Client registriert ist, loest die
Abmeldung `USB_HOST_LIB_EVENT_FLAGS_NO_CLIENTS` aus, worauf der bestehende `usb_lib_task`
seinen Abbauzweig faehrt und die Bibliothek deinstalliert — es eskaliert sich unbemerkt selbst.

### Stufe 4 — Geraeteneustart

**Ausloeser:** Stufe 3 ohne Erfolg, oder 30 min ohne erfolgreichen Read.
**Was sie tut:** `App.safe_reboot()` — nicht `esp_restart()`, weil nur das die Shutdown-Hooks
faehrt und API-, OTA- und Socket-Verbindungen geordnet schliesst.
**Task:** Loop-Task; der Erholungs-Task setzt nur eine Flagge.
**Aufwand:** klein im Code, gross in den Nebenbedingungen:
- **Sperre gegen den Verlust eines echten `LB`.** Traegt `ups.status` gerade `LB`, laeuft auf
  dem angeschlossenen Rechner wahrscheinlich ein Shutdown. Deshalb muss die NUT-Alterspruefung
  (Abschnitt 6) vorher stehen — sonst liest man den Sperrgrund aus veralteten Daten.
- **Selbstbegrenzung.** Der Vorfall zeigte, dass ein Neustart **erst im zweiten Anlauf** half;
  ein einzelner automatischer Neustart genuegt also nicht, und drei in Folge sind eine
  Bootschleife. Vorschlag: hoechstens zwei automatische Neustarts mit 10 min Abstand,
  hoechstens drei pro 24 h, gezaehlt in einem `global` mit `restore_value: true`; danach
  Zustand „aufgegeben" mit einer Entity, die das sagt.
- **Beweissicherung vorher.** Ein automatischer Neustart loescht die einzige Spur des Ausfalls.
**Deckt ab:** jeden ESP32-seitigen Softwarezustand. **Deckt nicht ab:** die Geraeteseite —
`POE 5V` und damit `USB VCC` bleiben stehen.

### Hardware — die einzige vollstaendige Abdeckung

Eine schaltbare VBUS-Leitung (Lastschalter oder Low-Side-FET zwischen `POE 5V` und `USB VCC`,
angesteuert von einem freien GPIO). Nur damit laesst sich das Neustecken vollstaendig
nachbilden. Der `otg_io_conf.drvvbus_io_num`-Pfad (`usb_phy.c:129`) waere dann sogar der
saubere Weg, den Schalter direkt an `PRTPWR` zu koppeln — setzt aber `skip_phy_setup = true`
und eine eigene PHY-Installation voraus. Ob dieser Aufwand noetig ist, entscheidet Messung M4.

---

## 6. Die NUT-Seite

**Der Mechanismus „eingefrorenes `OL`" ist widerlegt.** V4 hat ihn Pfad fuer Pfad
durchgerechnet: `has_ups_data()` haengt an `is_connected()`, und genau dieses Flag faellt beim
beobachtbaren USB-Verlust auf false — die eingefrorenen Werte werden also gar nicht
ausgeliefert. Diese Behauptung darf nicht weitergetragen werden.

**Die Folge steht trotzdem: auf keinem Ausfallpfad faehrt der angeschlossene Rechner herunter.**

---

**Richtigstellung, 2026-08-29** (Plan `260829-d71`, Aufgabe 6/V7;
`docs/hid-robustheit/ausfall-2026-08-29-bericht.md`, Abschnitt 8.1). Der Absatz oben bleibt
unveraendert stehen — Abschnitt 10 sagt zu, dass die Abschnitte 1 bis 9 den
Untersuchungsstand tragen, nicht den Umsetzungsstand, und ihn zu ueberschreiben loeschte die
Spur, wie der folgende Irrtum entstanden ist. Dieser Block widerspricht ihm deshalb absichtlich
so laut, dass niemand die alte Begruendung mehr fuer gueltig haelt, statt ihn zu ersetzen.

Die Begruendung im Absatz oben ist ueberholt: `has_ups_data()` haengt heute nicht mehr an
`is_connected()` allein, sondern ist ein Einzeiler auf `ups_data_fresh()`
(`nut_server.cpp:1049-1051`), das *in erster Linie* das Alter prueft (drei verpasste
Poll-Zyklen, Untergrenze 30 s) und erst danach die Verbindung. Am 29.08.2026 stand `conn=1`
ueber die gesamten 65 Minuten des Ausfalls durchgehend **true** — das Geraet blieb enumeriert,
ausschliesslich die Control-Transfers liefen in Timeouts
(`docs/hid-robustheit/ausfall-2026-08-29-bericht.md`, Abschnitt 1 und 8.1). Waere der Code noch
wie im Absatz oben beschrieben (Frischepruefung haengt allein an `is_connected()`), haette NUT
in diesem konkreten Fall die eingefrorenen Werte ausgeliefert. Die Schlussfolgerung „die
eingefrorenen Werte werden also gar nicht ausgeliefert" haelt heute — aber allein wegen der
Alterspruefung in `ups_data_fresh()`, nicht aus dem im Absatz oben genannten Grund.

Zeile 299 der Befundtabelle (Abschnitt 4) traegt dieselbe ueberholte Begruendung und verweist
bereits auf diesen Abschnitt ("Siehe Abschnitt 6") — der Verweis stimmt weiterhin, die Zeile
selbst bleibt Untersuchungsstand und wird hier nicht umgeschrieben.

---

| Pfad | Bedingung im Code | `upsc eaton` zeigt | `upsmon` tut |
|---|---|---|---|
| A — `dev_gone` (= Art II) | `connected_=false` (`transport_esp32.cpp:871`) → `has_ups_data()` false | `LIST VAR` → `ERR DATA-STALE` (`nut_server.cpp:477-479`); `GET VAR ups.status` → **`ERR VAR-NOT-SUPPORTED`** (`nut_server.cpp:525-530`); `LIST UPS` listet „eaton" weiter | Poll schlaegt fehl, aber nicht als Veraltung erkannt → „Poll UPS failed", nach `DEADTIME`/`NOCOMMWARNTIME` `NOTIFY_NOCOMM`. **Kein Shutdown.** |
| B — Link da, Lesen scheitert | `ups_data_.reset()` vor dem Lesen (`ups_hid.cpp:250`) | `ups.status: OB ALARM`; alle Messwerte fehlen | `NOTIFY_ONBATT`, Sirene; wartet auf ein `LB`, das aus leeren Daten nie entsteht. **Kein Shutdown.** |
| B′ — Teilerfolg ohne Report `0x01` | `success=true` schon bei einem gelesenen Report (`protocol_eaton.cpp:92-146`) | `ups.status: OB` mit plausiblem `battery.charge` | sieht einen Netzausfall bei voller Batterie. **Kein Shutdown.** |
| B″ — nach `mark_failed()` | `ups_hid.cpp:60-63`, ~120 s nach Beginn von B | `OB ALARM`, dauerhaft eingefroren, auch nach Wiederkehr von USB | Dauer-`ONBATT` ohne Ende. **Kein Shutdown.** |
| C — haengender Transfer (= Art I) | `data_mutex_` ueber den ganzen Lesezyklus (`ups_hid.cpp:244`) | `upsc` blockiert bis zum Timeout | Poll-Timeout wie A. **Kein Shutdown.** |
| — kein Pfad — | | eingefrorenes `OL` | — |

Der Altbefund 5 aus `docs/code-review-hid-nut.md` (`OB` aus frischen Nichtdaten) gilt weiter —
er beschreibt Pfad B, und V4 schaerft ihn sogar: `update_sensors()` zu ueberspringen hilft
nicht, weil `get_ups_status()` an den Sensoren vorbei direkt auf `ups_data_` zugreift.

**Zwei billige Reparaturen:**

1. **Alterspruefung in `has_ups_data()`** (`nut_server.cpp:1026`). Der Zeitstempel existiert
   bereits (`ups_hid.cpp:72`), ihm fehlt nur ein Getter. Das schliesst B, B′ und B″: statt
   `OB ALARM` kaeme korrekt `DATA-STALE`. Ein Getter, eine Bedingung, ein Konfigurationswert —
   unter zehn Zeilen.
2. **`GET VAR` muss `ERR DATA-STALE` senden**, nicht `ERR VAR-NOT-SUPPORTED`
   (`nut_server.cpp:529`). `LIST VAR` macht es richtig (`:477`), aber `upsmon` pollt genau
   `GET VAR <ups> ups.status` — der eine Pfad, auf den es ankommt, gibt den falschen
   Fehlercode. Etwa vier Zeilen.

**Und die Einschraenkung, die dazugehoert.** `upsmon` faehrt ausschliesslich bei `OB`+`LB` oder
`FSD` herunter, **nie** bei Veraltung oder Kommunikationsverlust — das ist Absicht in NUT
(externes Wissen; die `upsmon`-Quellen liegen nicht im Repo). Die beiden Reparaturen machen den
Ausfall damit **ehrlich und alarmierbar, nicht harmlos**. Wer sie fuer einen Schutz haelt,
irrt. Der einzige echte Schutz ist ein Alarm ausserhalb von NUT auf der USB-Zustands-Entity.
NUT kennt zudem keine Variable, aus der ein Client das Alter selbst ableiten koennte —
Veraltung ist ausschliesslich Serverpflicht.

---

## 7. Beobachtbarkeit

Reicht der bestehende `text_sensor: usb_state`? Fuer Art II ja, fuer die Komponenten-Senken
nein: dort steht er auf `Connected (…)` und friert ein. Und alles, was er sagt, verschwindet
bei jedem Neustart aus dem Geraet — es ueberlebt nur, was Home Assistant vorher aufgezeichnet
hat.

**Ohne jede Codeaenderung, sofort:** sicherstellen, dass Home Assistant `usb_state`,
`UPS Status` und mindestens einen Messwert (`Battery Charge`) im Recorder fuehrt und lange
genug aufbewahrt. Der naechste Ausfall ist dann allein aus der Historie zu rekonstruieren:
Zeitpunkt aus dem letzten Wechsel der Messwerte, Senke aus dem `usb_state`-Wert zu diesem
Zeitpunkt.

**Konkret zu ergaenzen, nach Nutzen je Aufwand:**

1. `sensor: seconds_since_last_read` — Sekunden seit `last_successful_read_`, veroeffentlicht
   an derselben **unbedingten** Stelle wie `publish_usb_state()` (`ups_hid.cpp:41`), also auch
   im Fehlerfall. Nicht aus `update_sensors()` heraus, das laeuft nur nach erfolgreichem Read
   und waere genau im interessanten Fall stumm. Normalbetrieb: Saegezahn zwischen 0 und 10.
   Ausfall: eine gerade ansteigende Rampe, auf die Sekunde ablesbar.
2. `binary_sensor: data_stale`, `device_class: problem` — true, wenn
   `seconds_since_last_read > 3 × update_interval`. Ein Textsensor taugt nicht als Ausloeser
   fuer eine HA-Automation, ein Binaersensor mit `problem`-Klasse schon. Das ist die Entity,
   die den Menschen erreicht, **bevor** er es beim Nachsehen merkt.
3. Zaehler als `sensor` mit `state_class: total_increasing`, hinterlegt in `globals` mit
   `restore_value: true`, damit sie einen Neustart ueberleben — auch den, den die Automatik
   selbst ausloest: `usb_read_failures_total` (gedrosselt zurueckschreiben),
   `usb_dev_gone_total`, `usb_dev_new_total`, je Erholungsstufe ein eigener Zaehler,
   `usb_recovery_failed_total`.
4. `usb_reason` um die fehlenden Zustaende erweitern (`constants_ups.h:240-252`) — heute
   beschreibt der Namensraum ausschliesslich den Verbindungsaufbau. Es fehlen `READ_FAILING`
   („verbunden, aber seit N s kein Read"; muss von der **Komponente** gesetzt werden duerfen,
   `set_connection_reason()` ist heute privat, `transport_esp32.h:102`), `PROTOCOL_LOST`,
   je Stufe ein `RECOVERING_*`, `RECOVERY_FAILED` mit angehaengtem `esp_err_to_name()` und
   `GIVEN_UP`. Damit erzaehlt die HA-Historie den ganzen Ablauf.
5. `text_sensor: last_recovery` aus einem `global` mit `restore_value: true`: Zeitstempel,
   Stufe und Ergebnis des letzten Versuchs, geschrieben **vor** `App.safe_reboot()`. Ohne das
   loescht ein automatischer Neustart seine eigene Begruendung.
6. **Firmware-Build-Zeitstempel als exportierter Sensor**, nicht nur im fluechtigen Boot-Log —
   sonst wiederholt sich beim dritten Vorfall dieselbe Luecke „welcher Stand lief eigentlich".
7. `ups_status_led` erweitern: `evaluate_pattern()` (`ups_status_led.cpp:168-194`) fragt nur
   `is_connected()` ab und leuchtet in den Komponenten-Senken gruen, waehrend seit Stunden
   nichts gelesen wird. Ein `stale`-Zweig gehoert **vor** die Batterieprueungen. Die LED ist
   die einzige Anzeige, die auch ohne Netz und ohne Home Assistant funktioniert.
8. `esp32_crash_handler` aktivieren. `arch_init()` liest bei gesetztem
   `USE_ESP32_CRASH_HANDLER` die Absturzdaten des vorigen Boots — genau diese Ausgabe hat den
   frueheren Task-1-Absturz identifiziert. Sollte eine Erholungsstufe die Firmware doch zum
   Absturz bringen, ist das der einzige Weg, es hinterher zu erkennen.

---

## 8. Am Geraet zu klaeren

Checkliste fuer den naechsten Geraetedurchgang. M1–M3 sind ein einziger Durchgang von wenigen
Minuten und gehoeren **vor** jede Automatik.

| # | Was messen | Womit | Was es entscheidet |
|---|---|---|---|
| M1 | Feuert der Disconnect beim Power-OFF ueberhaupt? | Manueller Ausloeser (analog zum Neustart-Knopf), der aus `usb_lib_task` genau Schritt 3 der Abfolge ausfuehrt und anhaelt; `./build.sh logs eaton-ellipse-eco.yaml` mitschneiden. Erwartet innerhalb 2 s: `USB device disconnected`, danach `All devices freed` | Bleibt es aus, feuert DISCONNINT auf dieser Hardware nicht, die Rettungsmassnahme **traegt nicht**, und die Empfehlung reduziert sich auf `safe_reboot()` |
| M2 | Kommt das Geraet nach dem Power-ON zurueck? | Direkt im Anschluss Power-ON ausloesen. Erwartet: `New USB device detected: address=N` innerhalb ~3 s, danach `Eaton HID protocol detected via report 0x06` und ein frischer `ups.load` ueber `tools/nut-vars.py` | Wirksamkeit von Stufe 3. Bleibt es aus, feuert `PRTCONNDET` bei durchgaengig aktivem D+-Pull-Up nicht — dann hilft nur ein echter VBUS-Abfall |
| M3 | Faellt VBUS wirklich nicht? | USB-C-Power-Meter in die Strecke (PoE allein, kein USB-Kabel zum PC); Spannung und Strom vor, waehrend und nach M1/M2 ablesen. Erwartet nach Quelltextlage: 4,75–5,25 V durchgehend unveraendert | Faellt die Spannung wider Erwarten doch, schaltet das Board VBUS mit, die USV wird mit zurueckgesetzt, und das Restrisiko „Fehler liegt geraeteseitig" entfaellt |
| M4 | Behebt der Zyklus den echten Ausfall? | Nur im Fehlerfall beantwortbar. Vor dem Auszug dokumentieren: `ups.status`, letzte erfolgreiche Pollzeit, `get_connection_reason()`; danach dieselben Werte | Entscheidet zwischen host- und geraeteseitigem Fehler und damit ueber die Hardware-Massnahme |
| M5 | Welcher `update()`-Zweig laeuft im Ausfall? | Ein zweiter, bei **jedem** `update()` aktualisierter Sensor, der `connected_`, „`active_protocol_` vorhanden" und `consecutive_failures_` getrennt exportiert | Die zentrale offene Frage aus Bericht D: Art II gegen die Komponenten-Senken |
| M6 | Faellt der Heap in Stufen? | `heap_caps_get_free_size(MALLOC_CAP_INTERNAL)` und `..._DMA` alle 10 s protokollieren (`sensor: platform: debug`) | Stufen von ~300 B je versuchtem Report belegen Art I unmittelbar; ein flacher Verlauf widerlegt sie und weist auf Art II |
| M7 | Welchen Status liefern die Transfer-Callbacks? | `t->status` in `control_transfer_done()` (`transport_esp32.cpp:59-65`) numerisch mitloggen, bevor er zu `ESP_FAIL` eingedampft wird | Kein Callback = Art I bestaetigt; `STALL` bzw. `NO_DEVICE` = die jeweils dort beschriebenen Faelle. Zugleich Voraussetzung dafuer, den Statusverlust ueberhaupt zu beheben |
| M8 | Fuehrt der Stack das Geraet noch? | `usb_host_lib_info().num_devices` und `usb_host_device_addr_list_fill()` in `usb_state` aufnehmen | `num_devices == 1` bei `connected_ == false` beweist Art II **und** beweist, dass Stufe 2 genuegen wuerde; `num_devices == 0` heisst, es hilft nur Stufe 3 oder groesser |
| M9 | Stallen oder haengen die fuenf gesperrten Eaton-Report-IDs? | Die Sperre (`transport_esp32.cpp:150-159`) versuchsweise fuer einen dieser Reports aufheben, mit M7 mitschneiden | Stallen sie, ist die Sperrliste ueberfluessig und durch die Auswertung von `USB_TRANSFER_STATUS_STALL` ersetzbar; haengen sie, ist sie die einzige Abwehr, die es gibt |
| M10 | Wie sieht der Konfigurationsdeskriptor der Ellipse ECO aus? | `lsusb -v -d 0463:ffff` an einem Linux-Host; ersatzweise die vorhandenen `ESP_LOGD`-Zeilen „Interface has %d endpoints" und „Found IN endpoint" auf `DEBUG` mitschneiden | Bei `bNumEndpoints == 1` ist der Fehlerzweig von `find_endpoints()` fuer dieses Geraet toter Code. Unter `tests/fixtures/` liegt heute nur der HID-**Report**-Deskriptor, der darueber nichts sagt |
| M11 | Korreliert der Ausfall mit VBUS oder mit Netzereignissen? | VBUS-Spannungslog (ADC mit Spannungsteiler an einem freien Pin, sonst extern per protokollierendem USB-C-Meter), alle paar Sekunden mit Zeitstempel im Recorder | Prueft die PoE-/VBUS-Einbruchshypothese direkt statt indirekt. `docs/hardware-esp32s3-eth-usb.md:68` haelt fest, die USV ziehe „ueber VBUS praktisch nichts" — das spricht gegen eine *lastbedingte* Ursache, sagt aber nichts ueber Schaltrauschen des PoE-Injektors |

---

## 9. Upstream

### An `bullshit/esphome-components`

Alle Befunde aus Abschnitt 4 betreffen Bestandscode dieses Fremdrepos (Branch
`fix/platform-guards-and-socket-namespace`) und gehoeren dorthin — insbesondere die drei
Vorbedingungen aus Abschnitt 5, der Statusverlust in `control_transfer_done()`, die
Einheitenverwechslung bei `usb_host_client_handle_events()` und der nicht zurueckgesetzte
`ep_offset`. Auch die Erholungsleiter selbst gehoert dorthin und nicht in eine lokale
Abzweigung: `ups_hid` hat fuer den Verlust der USB-Verbindung heute keinerlei Wiederanlauf,
und das betrifft jedes Geraet dieser Komponente, nicht nur diese USV.

### An Espressif (ESP-IDF 5.5.5)

- **Echter Fehler: uninitialisierter Zeiger in `get_next_free_dev_addr()`**
  (`components/usb/enum.c:191-203`). Die Schleife bricht nur bei `ESP_ERR_NOT_FOUND` ab und
  ruft sonst `ESP_ERROR_CHECK(usbh_dev_close(dev_hdl))`. Fuer ein als `is_gone` markiertes
  Geraet liefert `usbh_devs_open()` aber `ESP_ERR_INVALID_STATE` und **schreibt `dev_hdl`
  nicht** — `dev_hdl` ist eine uninitialisierte lokale Variable. Der folgende
  `usbh_dev_close()` dereferenziert einen wilden Zeiger und dekrementiert dort `open_count`.
  Undefiniertes Verhalten mit moeglicher Speicherbeschaedigung oder Panik beim naechsten
  Anstecken. Ausgeloest wird es genau durch einen Client, der ein Geraet nicht sauber
  schliesst — also durch den Befund aus Abschnitt 4, Zeile 3.
- **Vertragsluecke: `usb_host_client_deregister()`** liefert `ESP_ERR_INVALID_STATE`, wenn noch
  Endpunkte anhaengen, Interfaces geclaimt sind oder ein Geraet offen ist (`usb_host.c:872-891`)
  — **der Header dokumentiert diesen Rueckgabewert nicht** (`usb_host.h:270-276` nennt nur
  `ESP_OK` und `ESP_ERR_INVALID_ARG`).
- **Fussangel: `transfer->timeout_ms`** ist ein oeffentliches API-Feld, das nichts tut
  (`usb_types_stack.h:175`), und `USB_TRANSFER_STATUS_TIMED_OUT` (`:103`) ist ein
  oeffentlicher Statuswert, den der Stack nirgends setzt. Beides laedt jeden Anwender ein, sich
  auf ein Zeitlimit zu verlassen, das es nicht gibt.
- **`abort()` statt Fehlercode in oeffentlich erreichbaren Pfaden:** `hub_root_stop()` haelt ein
  fehlgeschlagenes `hcd_port_command()` fuer unmoeglich (`assert(ret == ESP_OK)`, `hub.c:666`,
  Kommentar „This should never happen") — erreichbar ueber ein Rennen mit dem Lib-Task; und
  `dev_tree_node_dev_gone()` landet bei `ESP_ERR_NOT_FOUND` in einem `ESP_ERROR_CHECK`
  (`hub.c:435`). Beide sind ueber die oeffentliche Funktion
  `usb_host_lib_set_root_port_power()` auszuloesen, ohne dass deren Dokumentation
  (`usb_host.h:229-244`) darauf hinweist.

---

## Anmerkung zu den Belegstellen

Die Berichte zitieren teils die Quelldatei in `esphome-components/components/ups_hid/`, teils
die Kopie im Build-Baum unter `.esphome/build/…/src/`, deren Zeilennummern abweichen; V1 zitiert
zusaetzlich den Build `nut-ups-hid` statt `eaton-ellipse-eco` (die betreffenden Dateien sind
laut `diff -q` byte-identisch). Wo zwei Berichte fuer dieselbe Stelle um ein bis zwei Zeilen
abweichende Nummern nennen, ist das oben vermerkt. Die IDF-Belege beziehen sich durchgehend auf
`/home/claude/eaton/.esphome-cache/idf/frameworks/5.5.5/components/`, also auf genau die
Version, gegen die diese Firmware baut (`version.txt` = `v5.5.5`).

---

## 10. Stand der Umsetzung

*Nachgetragen am 2026-08-23 nach dem Umsetzungszyklus
(`docs/superpowers/plans/2026-08-23-hid-robustheit-umsetzung.md`). Die Abschnitte 1 bis 9
bleiben unveraendert — sie sind der Untersuchungsstand, nicht der Umsetzungsstand.*

Die Arbeit lief auf zwei Branches: `fix/hid-robustheit` in `esphome-components/`
(Komponente) und `claude/eaton-nut-ups-bridge` im Elternrepo (Konfiguration und
Dokumentation). Die Kurz-Hashes unten beziehen sich auf den Komponenten-Branch, sofern
nicht anders vermerkt.

### Je Befund aus Abschnitt 4

| Stelle | Stand | Commit(s) |
|---|---|---|
| `transport_esp32.cpp:197,292,383` — EP0-Transfer ohne Zeitlimit, Callback laeuft nie, Leck | **teilweise** — der Use-after-free nach dem Timeout ist weg (Kontext auf dem Heap, geteiltes Eigentum). Das Leck selbst bleibt **bewusst** stehen: freigeben, solange der Stack den Transfer noch fuehrt, waere schlimmer. Der haengende Transfer ist jetzt zaehlbar und wird von Stufe 3 aufgeloest. Ein Zeitbudget im Lesepfad ist **offen** (Task 8) | `d338c7b`, `e85a7bc`, `7ef9dc4`, `f1c5c14`, `af7f9eb` |
| `transport_esp32.cpp:829` — nach `DEV_GONE` fragt niemand den Bus erneut ab (Art II, **der Vorfall**) | **behoben** — die Erholungsleiter fragt nach: Stufe 1 gezielte Neuerkennung, Stufe 2 schliessen und neu oeffnen, Stufe 3 Port-Zyklus, Stufe 4 Neustart; ausgeloest auf **jedem** Zweig von `update()` | `4a61e5f`, `e11130c`, `f868e34`, `af7f9eb`, `72771a5`, `d139ac4`, `d325582` |
| `transport_esp32.cpp:858-860` — Fehlerpfad schliesst ohne `interface_release()` | **behoben** — lokale Variable fuehrt mit, ob der Claim stand; beide Rueckgaben werden geprueft | `619e716` |
| `ups_hid.cpp:62` — `mark_failed()` haelt den Poller bis zum Neustart an | **behoben** — Erkennungsfehler beenden den Poller nicht mehr | `3bcaaaa` |
| `nut_server.cpp:1026-1040`, `:529` — keine Alterspruefung, `OB ALARM` aus Nichtdaten | **behoben** — `ups_data_fresh()` prueft Link **und** Alter, `GET VAR` antwortet `DATA-STALE`; `read_ups_data()` leert `ups_data_` nicht mehr vor dem Lesen | `adfefe7`, `6bdfd9e`, `fbc507e` |
| `transport_esp32.cpp:867-885` — `handle_device_gone()` ueberspringt das Aufraeumen, prueft keine Rueckgaben | **teilweise** — Aufraeumen und Neu-Oeffnen liegen jetzt an einer Stelle, die Rueckgaben werden geprueft. Die Bedingung `dev_hdl == device_.dev_hdl` steht weiter, ist aber keine Sackgasse mehr: die Leiter laeuft unabhaengig davon an | `619e716`, `4e06f5a` |
| `transport_esp32.cpp:215,313,401` — `new ControlTransferCtx()` ohne `std::nothrow` | **offen** — kein Task des Zyklus hat es verlangt, `submit_control_transfer()` blieb ausdruecklich liegen | — |
| `transport_esp32.cpp:141,193,222` — rohe Handle-Lesungen vom Loop-Task | **behoben** — alle drei Transferpfade ziehen eine Kopie unter `device_mutex_` | `96ed9a0` |
| `transport_esp32.cpp:528-558`, `:920-949` — `teardown_usb_host()` ist nicht vertrauenswuerdig | **bewusst ausgelassen** — die Erholungsleiter benutzt `teardown_usb_host()` an keiner Stelle. Der Befund gilt weiter, liegt aber nur noch auf dem Fehlerpfad von `initialize()` und auf `deinitialize()`, das im Betrieb keinen Aufrufer hat. Das Gegenstueck `usb_host_lib_unblock()` gibt es jetzt — es weckt den Lib-Task fuer Stufe 3 | `af7f9eb` |
| `ups_hid.cpp:80-84` — Wiederholungszweig faellt ueber die Factory auf Generic HID durch | **behoben** — gezielte, scheibenweise Neuerkennung des zuletzt bewaehrten Protokolls; der Factory-Zweig ist im laufenden Ausfall gesperrt | `4a61e5f`, `bb0d9e8`, `2856825` |
| `ups_hid.cpp:57,77` — ein Zaehler fuer zwei Fehlerarten | **behoben** — `detect_failures_` und `read_failures_` getrennt, je nur vom eigenen Erfolg geloescht | `c21295f` |
| `transport_esp32.cpp:955-982` — Client-Task dreht bei dauerhaftem Fehler im Kreis | **offen** — der Zweig ist unveraendert. Die **Folge** ist entschaerft: die Stufen 3 und 4 kommen jetzt darueber hinweg, statt dass der Zustand bis zum Neustart von Hand bestehen bleibt | — |
| `transport_esp32.cpp:222,320,408` gegen `:592`, `:760` — Client-API aus drei Tasks | **teilweise** — `close`/`open`/`interface_release` der Erholung laufen ausdruecklich **nur** im `usb_client_task`, nicht auf dem Loop-Task; die bestehenden Transferpfade bleiben, wie sie waren | `e11130c` |
| `transport_esp32.cpp:61` — `control_transfer_done()` dampft sechs Status auf `ESP_OK`/`ESP_FAIL` ein | **behoben** — roher `usb_transfer_status_t` bleibt erhalten, `NO_DEVICE`/`STALL`/`CANCELED` bekommen eigene Fehlercodes | `0217151` |
| `transport_esp32.cpp:76` → `:91` → `:592` → `:777` — `initialize()` kann sich selbst verklemmen | **offen** — der `lock_guard` am Anfang von `initialize()` steht unveraendert. Der Wiedereintritt in `initialize()` ist ausdruecklich Task 8 | — |
| `usbh.c:1058` — `assert(num_ctrl_xfers_inflight == 0)` bei `device_close()` aus fremdem Task | **behoben** — `inflight_control()` ist konservativ (hochgezaehlt vor der Handle-Kopie, heruntergezaehlt im Callback), und Stufe 2 wartet im `usb_client_task` darauf, bevor sie schliesst | `e85a7bc`, `7ef9dc4`, `f1c5c14`, `e11130c`, `7b5e87e` |
| `ups_hid.h:157`, `ups_hid.cpp:72` — `last_successful_read_` wird nie gelesen | **behoben** — `millis_since_last_read()`, `UINT32_MAX` fuer „nie gelesen", atomar; Leser sind der NUT-Server, die Diagnose-Entities und die LB-Sperre der Stufe 4 | `6bdfd9e`, `adfefe7`, `d139ac4` |
| `ups_hid.h:156` — `connected_` ist ein totes Duplikat | **offen** — nur die Begruendung daneben ist richtiggestellt (es ist ein veralteter Altwert von **vor** der Enumeration, kein ungesetztes Feld). Das Feld selbst aufzuraeumen hat kein Task verlangt | `d139ac4` (nur der Kommentar) |
| `ups_hid.cpp:661-671` — `cleanup()` waere ein Use-after-free zweier Tasks | **offen** — `cleanup()` hat weiterhin keinen Aufrufer, und keine Erholungsstufe ruft es | — |
| `constants_ups.h:240-252`, `ups_hid.cpp:41` — kein `usb_reason` fuer „verbunden, aber Lesen scheitert"; Entity friert nach `mark_failed()` ein | **behoben** — jeder Zweig benennt sich selbst, `usb_state` fuehrt zusaetzlich `conn= proto= rd= det= cyc= rec=`, und `mark_failed()` fuer Erkennungsfehler ist weg | `35251da`, `1d0f133`, `3bcaaaa`, `d139ac4` |
| `transport_esp32.cpp:963` — `USB_CLIENT_EVENT_TIMEOUT_MS` an einen `TickType_t` | **offen** — der Aufruf ist unveraendert. Folgenlos, solange `CONFIG_FREERTOS_HZ=1000` gilt, was fuer diesen Build zutrifft | — |
| `transport_esp32.cpp:637-694` — `find_endpoints()` ohne jedes `transfer_submit()` | **bewusst ausgelassen** — Entwurfsentscheidung, kein Vertragsbruch; der ganze Verkehr laeuft ueber EP0 | — |
| `transport_esp32.cpp:655,661` — `ep_offset` nicht je Index zurueckgesetzt | **behoben** | `45476bc` |

### Je Stufe aus Abschnitt 5

| Stufe | Stand | Commit(s) |
|---|---|---|
| Vorbedingungen (Aufraeumen, Handles, `ALL_FREE`, Statuserhalt, `inflight_control()`) | umgesetzt | `619e716`, `96ed9a0`, `2f6f6f3`, `0217151`, `45476bc`, `e85a7bc`, `7ef9dc4` |
| Stufe 0 — Ausloeser und Buchfuehrung | umgesetzt; die Leiter wird auf **jedem** Zweig von `update()` geprueft, nicht nur im Lese-Fehlerzweig | `c21295f`, `e33edd0`, `d325582` |
| Stufe 1 — Protokoll gezielt neu erkennen, in Scheiben | umgesetzt | `4a61e5f`, `2856825`, `bb0d9e8`, `a069c68` |
| Stufe 2 — Geraet schliessen und neu oeffnen (`usb_client_task`) | umgesetzt | `4e06f5a`, `f1c5c14`, `e11130c`, `f868e34`, `7b5e87e`, `596658a` |
| Stufe 3 — Root-Port stromlos schalten (`usb_lib_task`) | umgesetzt, **standardmaessig aus** bis M1–M3 | `af7f9eb`, `72771a5`, `6ffc21d`, `175d7fa` |
| Stufe 4 — selbstbegrenzter Geraeteneustart | umgesetzt, **standardmaessig aus** bis M1–M3; Budget im NVS, LB-Sperre ueber die Alterspruefung, Beweissicherung dreifach | `d139ac4`, `9382f2f` |
| Beobachtbarkeit (Abschnitt 7) | umgesetzt; Entities in der Konfiguration instanziiert | `35251da`, `1d0f133`, `d139ac4`; Elternrepo: die Konfiguration |
| NUT-Seite (Abschnitt 6) | umgesetzt | `fbc507e`, `adfefe7`, `6bdfd9e` |
| Hardware — schaltbare VBUS-Leitung | **nicht umgesetzt** und ohne M4 auch nicht entscheidbar | — |

### Waehrend der Umsetzung neu gefunden

Zwei Befunde, die in Abschnitt 4 nicht stehen, weil sie dort noch niemand gesehen hatte.
Abschnitt 4 bleibt unveraendert — er ist der Untersuchungsstand.

| Stelle | Befund | Stand |
|---|---|---|
| `transport_esp32.cpp`, `device_count()` | **Ein Neustartpfad, den keine Selbstbegrenzung erreicht.** `usb_host_lib_info()` lief bei jedem Poll auf dem **Loop-Task** und nimmt ueber `usbh_devs_num()` `mux_lock` mit `portMAX_DELAY` (`usbh.c:796`). Dieselbe Sperre wird andernorts ueber einen **unbegrenzten Wartepunkt** gehalten: `handle_epn_halt_flush()` (`usbh.c:523-534`) nimmt sie und ruft darunter `hcd_pipe_command(HALT)`; dessen `_pipe_cmd_halt()` wartet in `_internal_pipe_event_wait()` mit `ulTaskNotifyTake(pdTRUE, portMAX_DELAY)` (`hcd_dwc.c:1785` → `:710-723`). Bleibt die Kanalbestaetigung aus — der verkeilte Bus, gegen den die ganze Leiter gebaut ist —, haengt der Loop-Task dort fest, der Task-Watchdog (5 s, `PANIC=y`) feuert, und der daraus folgende Panik-Neustart ist **kein** `safe_reboot()`: er zaehlt in keinem Budget. Das ist die Bootschleife, gegen die Stufe 4 gebaut ist, auf einem Weg an ihr vorbei. Ein Kommentar an der Stelle hat die Sperrlage zweimal falsch beschrieben und den Befund dadurch verdeckt | **behoben** — der Wert wird im `usb_client_task` erhoben, der Loop-Task liest nur ein Atomic; ein Tick-Stempel laesst ihn nach `timing::DEVICE_COUNT_MAX_AGE_MS` ehrlich auf „unbekannt" fallen, statt einen stehengebliebenen Zaehlerstand als Messung auszugeben (`9382f2f`) |
| `components/ups_hid/sensor.py`, `_apply_type_defaults()` | **Injektion am Validator vorbei.** Die Funktion laeuft in `cv.All(schema, …)` **nach** dem Schema; roh eingesetzte Vorgaben kommen an keiner Pruefung mehr vorbei. Bei `state_class` erzeugte das `set_state_class("measurement")` mit einem `const char*` statt `sensor::StateClass` — die generierte `main.cpp` uebersetzt nicht. **Latent**, solange keine YAML einen Typ mit dieser Vorgabe instanziierte; aufgefallen erst beim Verdrahten der Diagnose-Entities | **behoben** — der konkrete Fall in `d139ac4`, das Muster strukturell in `9382f2f`: beide `_apply_type_defaults()` schicken jede Vorgabe durch den Validator der jeweiligen ESPHome-Komponente, und ein Selbsttest beim Laden verweigert einen Vorgabeschluessel ohne Validator |

### Was danach noch offen ist

- **M1 bis M3 am Geraet** (Abschnitt 8). Bis sie gemacht sind, bleibt `usb_recovery: false`,
  und damit schlafen die Stufen 3 und 4. Eingetragen in `docs/offene-punkte.md`.
- **Zeitbudget fuer den normalen Lesezyklus, Ersterkennung nach dem Booten, Wiedereintritt
  in `initialize()`** — bewusst als eigener Task zurueckgestellt. `read_ups_data()` kennt
  weiterhin kein Zeitlimit; mit `protocol_timeout: 15s` gegen ein Watchdogfenster von 5 s
  ist das der letzte Pfad der Komponente, der den Loop-Task ueber den Watchdog hinaus
  anhalten kann — und ein Watchdog-Panik-Reboot geht an der Selbstbegrenzung der Stufe 4
  vorbei, weil er kein `safe_reboot()` ist. Das ist nach dem `device_count()`-Befund oben
  der **einzige** verbliebene Neustartpfad dieser Art.
- Die als **offen** markierten Befunde oben.
- **Upstream** (Abschnitt 9): weder die Meldung an `bullshit/esphome-components` noch die
  an Espressif ist abgesetzt.

---

## 11. Grenzen der Aussagekraft

*Nachgetragen am 2026-08-23 zusammen mit den Diagnose-Entities aus Plan 01-03. Acht Grenzen
dessen, was der Beobachtbarkeitsstrang aus Abschnitt 7 und die neuen Entities aus diesem Plan
belegen — und was sie ausdruecklich nicht belegen. Jeder Punkt traegt seinen Belegstatus:
*gemessen*, *belegt* (durch Codeinspektion oder Betriebshistorie) oder *abgeleitet*
(Vermutung, nicht am Geraet nachgewiesen).

1. **Reset-Ursachen, die nicht sauber getrennt werden** (*abgeleitet*). `esp_reset_reason()`
   unterscheidet zuverlaessig `ESP_RST_SW` — den bewussten `safe_reboot()` der
   Erholungsstufe 4 — von `ESP_RST_TASK_WDT` und `ESP_RST_PANIC`. Die Trennung zwischen
   Task-Watchdog und Interrupt-Watchdog dagegen ist nicht zuverlaessig, wenn der
   Panik-Handler selbst ueberzieht. Das ist aus der Watchdog-Eskalationskette (Watchdog 5 s,
   `PANIC=y`, Abschnitt 10 „Was danach noch offen ist") *abgeleitet*, nicht am Geraet
   gemessen — ein Panik-Reset kann als „Watchdog" erscheinen, obwohl die genauere Ursache
   eine andere war. Fuer die Auswertung heisst das: „Reset Reason" != `ESP_RST_SW` ist ein
   verlaesslicher Beleg fuer „kein geplanter Neustart", die Feinunterscheidung darunter nicht.

2. **Ein stiller Bootloader-Rollback sieht aus wie ein normaler Boot** (*belegt*). Mit
   `CONFIG_BOOTLOADER_APP_ROLLBACK_ENABLE` startet ein abstuerzendes Abbild automatisch auf
   dem alten Slot neu, bevor `esp_ota_mark_app_valid_cancel_rollback()` laeuft (siehe
   Kopfkommentar von `upload.sh`) — die Reset-Grund-Entity sagt dazu nichts, ein Rollback ist
   von einem normalen Boot ueber `esp_reset_reason()` nicht zu unterscheiden. Einziger
   Nachweis ist der Abgleich aus `upload.sh` (Bauzeit gegen das Boot-Banner, ab Plan 01-04
   zusaetzlich die Komponenten-SHA). Das ist *belegt*: in diesem Projekt sind bereits zwei
   Abstuerze genau so unbemerkt geblieben, bis der Bauzeit-Abgleich sie aufdeckte.

3. **Stromausfall und harter Abzug sind von aussen nicht zu unterscheiden.** Fuer Home
   Assistant ist beides schlicht `unavailable`; das Geraet haengt an PoE und kann in diesem
   Fall nichts mehr melden. Keine Entity dieser Phase kann das aufloesen — es gibt keinen
   Kanal, der ausserhalb des Geraets selbst liegt.

4. **text_sensor-Entities landen nicht in der Langzeitstatistik** (*belegt*,
   Codeinspektion + ESPHome-Doku). „Reset Reason", „Letzter Erholungsgrund", „Letzte
   Erholung", „USB State" und die kuenftige Komponenten-SHA sind auf die reguläre
   Recorder-Historie angewiesen und verschwinden mit dem Purge. Die belastbaren Groessen
   ueber 14 Tage sind die numerischen Zaehler mit `state_class`
   (`recovery_errors_stage1/2/4`, `usb_recovery_cycles`, `usb_recovery_reboots`, die fuenf
   `debug:`-Heap-/Loop-Kennzahlen). Die Recorder-Aufbewahrung selbst — ob der Standardwert
   von 10 Tagen ueberhaupt bis zum Purge reicht — gehoert zu Phase 2 (SOAK-01) und ist hier
   ausdruecklich noch nicht erledigt.

5. **Der Zeitstempel des letzten Lesezyklus ist grob gerastert** (*belegt*, aus dem
   ESPHome-Datentyp). Ein ESPHome-Sensorwert ist ein `float`; bei Unix-Zeitstempeln dieser
   Groessenordnung (rund 1,8 Milliarden) betraegt der kleinste darstellbare Abstand rund
   128 Sekunden — ein `float` hat 24 Bit Mantisse, `2^31 / 2^24 ≈ 128`. Sekundengenau bleibt
   deshalb `seconds_since_last_read`; „Letzter erfolgreicher Lesezyklus" beantwortet nur die
   Frage „wann ungefaehr", nicht „auf welche Sekunde genau".

6. **Die Erholungsleiter ist geraeteseitig nicht vorab geprueft** (*belegt*,
   Codeinspektion). Die vorhandene Simulation (`SimulatedTransport`) liefert fuer das
   Neuoeffnen des Geraets und den Port-Zyklus bewusst keinen vorgetaeuschten Erfolg — die
   Stufenabfolge ist deshalb am Rechner nicht durchspielbar. Der Nachweis dieser Phase
   beschraenkt sich auf Uebersetzbarkeit (`./build.sh compile`) und statische
   Quelltextpruefungen (`tests/recovery_entkopplung_test.sh`,
   `tests/diagnose_entities_test.sh`). Ob die Leiter im echten Ausfall so laeuft, wie der
   Quelltext es nahelegt, ist erst am Geraet zu sehen.

7. **Stufe 3 ist nicht deaktiviert, sondern wirkungslos** (*gemessen*, M1). Messung M1
   (`docs/hid-robustheit/pruefung-v3-portpower.md`) hat den USB-Root-Port als nicht stromlos
   schaltbar belegt — VBUS bleibt konstant bei 4,8 V. Die Stufe wird deshalb seit Plan 01-01
   gar nicht mehr gebaut (`UPS_HID_ENABLE_PORT_POWER_CYCLE`, Default 0). Ein Zaehler „USB
   Recovery Cycles" bei 0 belegt hier nichts ueber die Wirksamkeit der Erholung — er zeigt
   nur, dass ein Pfad nie lief, der nie laufen kann.

   **Nachtrag, 2026-08-29** (Plan `260829-d71`, Aufgabe 6/V7): der Satz „nicht deaktiviert,
   sondern wirkungslos" ist selbst ueberholt und wird hier — wie beim Richtigstellungsblock in
   Abschnitt 6 — nicht geloescht, sondern stehen gelassen und widersprochen. M1 gilt
   unveraendert fuer die Wirkung *am USV-Ende* (VBUS bleibt konstant bei 4,8 V). Die Stufe hat
   aber eine zweite, VBUS-unabhaengige Wirkung *am ESP32-Ende* im eigenen Host-Stack, belegt
   in `docs/hid-robustheit/pruefung-stufe3-stackwirkung.md` (siehe Punkt 12 unten) —
   `UPS_HID_ENABLE_PORT_POWER_CYCLE` steht seit Plan `260829-d71`, Aufgabe 5b, wieder auf 1.
   „Wirkungslos" war eine Verwechslung der beiden Wirkungen, keine Messung der zweiten.

8. **Eine stoerungsfreie Frist belegt nicht, dass die Leiter greift.** Ein Ausfall wird
   bewusst nicht provoziert (`.planning/PROJECT.md`, „Out of Scope"). Bleibt die
   Beobachtungsfrist ohne Aussetzer, belegt sie **kein Ausfall aufgetreten** — nicht „die
   Erholungsleiter hat gegriffen". Dieser Satz gehoert woertlich in die spaetere Auswertung:
   eine ruhige HA-Historie ist ein guenstiges Ergebnis, aber kein Nachweis fuer die Wirkung
   der Stufen 1, 2 oder 4.

9. **binary_sensor kennt keinen unbekannten Zustand** (*belegt*, Codeinspektion;
   Plan `260829-d71`, Aufgabe 1/V1). `publish_payload_staleness()` veraltet bei ausbleibendem
   Lesezyklus die Nutz-`sensor`- und Nutz-`text_sensor`-Entities (NAN bzw. eine
   Veraltungsmarke). Die vier Nutz-Binaersensoren (`online`, `on_battery`, `low_battery`,
   `charging`) behalten dabei ihren letzten Wert — die Klasse fuehrt einen bool
   (`binary_sensor.h:33` `StatefulEntityBase<bool>`, `:44` `publish_state(bool)`), es gibt
   keinen Weg, eine Entity dieser Art von der Komponente aus ungueltig zu machen. Das ist die
   Grenze der API, kein Versehen, und kein Ersatz dafuer ist freigegeben.

10. **`on_safe_shutdown()` erreicht nur geordnete Neustarts** (*belegt*, Codeinspektion; Plan
    `260829-d71`, Aufgabe 3/V3). Der Hook, der die aufgelaufene Fensterzeit des
    Neustart-Budgets vor einem Neustart sichert, laeuft ausschliesslich ueber
    `App.safe_reboot()` (`core/application.cpp:270-285`). Das deckt OTA
    (`ota_esphome.cpp:510`) und den Neustart-Knopf (`restart_button.cpp:14`) ab — Stromausfall,
    Reset-Taster und eine Watchdog-Panik gehen weiterhin daran vorbei und verwerfen die
    Fensterlaufzeit. Das ist die Reichweite des Hooks, keine Nachlaessigkeit.

11. **Nichts aus Plan `260829-d71` ist gebaut, geflasht oder am Geraet beobachtet** (V1 bis
    V5, V7). Alle sechs Aenderungen — Nutzdaten-Veraltung, die Frist der Stufe 1, das
    ehrliche Neustart-Fenster, die Restlaufzeit-Entity, die Freischaltung der Stufe 3 fuer
    ihre Stackwirkung und diese Richtigstellung selbst — sind ausschliesslich *belegt*
    (Codeinspektion und, bei Aufgabe 5a, zusaetzlich gegen den lokalen ESP-IDF-Baum
    nachgeprueft). Keine ist *gemessen*. Der Laufzeitbeleg steht als Blocker in
    `.planning/STATE.md`.

    > **Nachtrag 2026-08-29, 11:42 (nach der T8-Durchsicht).** Der Satz oben galt fuer
    > die Laufzeit des Plans und bleibt als dessen Protokoll stehen. Danach hat der
    > Anwender Compile und Upload ausdruecklich freigegeben; beides ist erfolgt.
    > `./build.sh compile` lief fehlerfrei durch — bemerkenswert vor allem, weil die rund
    > 300 Zeilen der Stufe 3 in `transport_esp32.cpp` damit zum ersten Mal ueberhaupt
    > uebersetzt wurden und dabei keine einzige Warnung erzeugten; die verbliebenen
    > Warnungen des Builds sind Altbestand aus `protocol_eaton.cpp`,
    > `protocol_cyberpower.cpp` und `dump_config()`. `./upload.sh` hat mit Exitcode 0
    > belegt, dass das Geraet den neuen Stand faehrt (Bauzeit `2026-08-29 09:39:09 +0000`
    > im Boot-Banner, Komponenten-SHA `0e26297af7ab` aus der Entity gegengeprueft,
    > Bootzaehler zurueckgesetzt) — also kein stiller Rollback.
    >
    > **Was das aendert und was nicht.** Der Code laeuft jetzt; *gemessen* ist damit
    > weiterhin nichts. Belegt ist bisher nur, dass die zwei neuen Entities existieren
    > und veroeffentlichen (`Erholungsfehler Stufe 3` = 0, `Restfenster Neustart-Budget`
    > = 67432 s). Dass V1 im Ausfall greift, dass die Frist der Stufe 1 zieht, dass das
    > Fenster ein OTA ueberlebt und dass Stufe 3 einen verklemmten EP0 raeumt, ist
    > unverandert **unbewiesen** — jede dieser Aussagen braucht einen echten Ausfall
    > bzw. das naechste OTA. Der Blocker in `.planning/STATE.md` bleibt deshalb offen.
    >
    > **Nachtrag, wenige Stunden spaeter — die `Restfenster`-Zahl ist aufgeloest.** Hier
    > stand zunaechst, 67432 s liessen sich ohne NVS-Inhalt nicht mit den 7,5 h seit dem
    > Neustart um 04:09 vereinbaren. Der Anker war falsch: 04:09 war die *Erholung*, die
    > Werte froren bereits um 03:03:36 ein. Bei `uptime=60` meldete das Geraet
    > `rest=67482`, also 18918 s verbraucht, davon 60 s aus diesem Boot — aus dem NVS
    > kamen **18858 s = 5 h 14 min 18 s**. Das ist der Ueberlauf, den Stufe 4 um
    > 04:08:53 beim Fensterwechsel gebucht hat: das 24-h-Fenster war schon am
    > **2026-08-28 um 22:54:35** abgelaufen und wurde erst 5 h 14 min spaeter bemerkt,
    > weil es nur im Ausfall ausgewertet wurde — Defekt V3(b), hier im Betrieb belegt.
    >
    > Daraus folgt die eigentliche Tragweite: der Ausfall begann 4 h 09 min *nach* dem
    > Fensterablauf. Bei einer Auswertung je Poll haette sich das Budget um 22:54
    > zurueckgesetzt, und als die Leiter um 03:07:43 zum ersten Mal Stufe 4 erwog, haette
    > es bei 0/3 gestanden statt bei 3/3. Dass die uebrigen Ausloeser da erfuellt waren,
    > sagt die Logzeile selbst — sie nennt ausschliesslich das Budget als
    > Ablehnungsgrund. **Der Ausfall haette rund 4 Minuten gedauert statt 65.**
    > V3(b) ist damit nicht Buchhaltung, sondern die wirksamste der sechs Aenderungen
    > fuer genau diesen Fall. Gemessen ist auch das nicht: die Rechnung ist aus dem
    > Dauermitschnitt abgeleitet, die Laufzeit-Gegenprobe steht aus.

12. **Verdikt aus Aufgabe 5a (V5), ein Satz** (siehe Punkt 7 oben): der Stack-Effekt der
    Stufe 3 ist strukturell VBUS-unabhaengig (AUSGANG A), mit zwei offenen Resten — ob das
    Loeschen von `HPRT.prtpwr` auf dieser Hardware zuverlaessig den Disconnect-Interrupt
    ausloest und ob die USV danach sauber neu enumeriert, ist *abgeleitet*, nicht *gemessen*;
    Details und Belegstellen in `docs/hid-robustheit/pruefung-stufe3-stackwirkung.md`.

**Was sich spaeter noch schliessen liesse:** Punkt 4 (Recorder-Aufbewahrung) ist Phase 2
(SOAK-01) und laesst sich vor Tag 0 der Beobachtungsfrist beheben. Punkt 6 (Verhalten der
Leiter im echten Ausfall) laesst sich nur durch einen tatsaechlichen Ausfall am Geraet
schliessen — provoziert wird er dafuer trotzdem nicht (Punkt 8). Punkt 12 (Stack-Effekt der
Stufe 3) laesst sich nur durch einen echten Zyklus am Geraet schliessen, ebenfalls ohne
provozierten Ausfall — der naechste ungeplante Ausfall im Dauermitschnitt genuegt und ist in
`docs/offene-punkte.md` als Beobachtungsauftrag vermerkt. Die uebrigen Punkte (1, 3, 5, 7-11)
sind dauerhafte Eigenschaften der Hardware, des Datentyps, des Beobachtungsstands dieses
Plans oder der bewussten Entscheidung gegen einen provozierten Ausfall und bleiben
unabhaengig vom weiteren Projekt bestehen.
