# Pruefung Stufe 3 — traegt die Annahme zur Stack-Wirkung ohne VBUS-Abfall?

Datum: 2026-08-29 · Aufgabe 5a des Plans `260829-d71` (V5) · Quellenbasis: ESP-IDF 5.5.5
unter `/home/claude/eaton/.esphome-cache/idf/frameworks/5.5.5/components/` (im Folgenden
`<idf>/`), Komponente
`/home/claude/eaton/esphome-components/components/ups_hid/transport_esp32.cpp` und
`ups_hid.h`, Buildkonfiguration
`/home/claude/eaton/.esphome/build/eaton-ellipse-eco/sdkconfig.eaton-ellipse-eco`. Kein
Code angefasst, nichts gebaut, nichts geflasht.

**Namenswahl:** nicht `pruefung-v5-*.md`, weil die Reihe `pruefung-v1..v4` die Vermutungen
der Erstuntersuchung traegt (2026-08-23), waehrend V5 hier ein Vorschlag aus dem
29.08.-Bericht ist, der auf eine bereits bestehende Datei aus jener Reihe aufbaut
(`pruefung-v3-portpower.md`). Der Dateiname folgt deshalb dem Gegenstand (Stufe 3,
Stack-Wirkung), nicht dem Vorschlags-Kuerzel.

**Verhaeltnis zu `pruefung-v3-portpower.md` (2026-08-23):** jenes Dokument hat den
Port-Power-Zyklus bereits ausfuehrlich untersucht und kommt zum Urteil „TRAEGT MIT
VORBEHALT" — der Abraeumpfad funktioniert, hat aber zwei eigene Panik-Pfade
(`hub.c:666`, `hub.c:435`), die durch Reihenfolge und Vorbedingungen vermieden werden.
Diese Pruefung hier verifiziert die dafuer tragenden Zitate **selbststaendig** gegen den
lokalen 5.5.5-Baum (keine Zeile ungeprueft uebernommen) und beantwortet zusaetzlich die
engere, in D-V5 woertlich formulierte Frage: haengt der Stack-Effekt an einem echten
VBUS-Abfall, oder laeuft er unabhaengig davon?

---

## Zu pruefende Annahme (woertlich aus D-V5)

> Der stack-seitige Effekt der Stufe 3 (`EPn_HALT_FLUSH | EP0_FLUSH | EP0_DEQUEUE |
> PROP_GONE_EVT`, `transport_esp32.cpp:1403`) haengt an VBUS gar nicht — er laeuft im
> Host-Stack ab, unabhaengig davon, ob am Stecker Spannung abfaellt.

---

## F1 — Was tut das Abschalten auf Registerebene?

**Belegt.** Der Aufrufpfad ist vollstaendig und ausschliesslich Register-Schreibzugriff,
kein Schritt haengt an einer externen Leitung:

1. `usb_host_lib_set_root_port_power(false)` ist ein reiner Dispatcher auf
   `hub_root_stop()` (`<idf>/usb/usb_host.c:742-751`).
2. `hub_root_stop()` setzt `root_port_state` bedingungslos auf `NOT_POWERED`
   (`<idf>/usb/hub.c:660`, geprueft: Zeile trifft exakt) und ruft
   `hcd_port_command(..., HCD_PORT_CMD_POWER_OFF)`, mit
   `assert(ret == ESP_OK)` unmittelbar danach (`<idf>/usb/hub.c:666`, geprueft: Zeile
   trifft exakt).
3. `hcd_port_command()` fuehrt `_port_cmd_power_off()` aus
   (`<idf>/usb/hcd_dwc.c:1225-1236`), das zwei Dinge tut:
   `usb_dwc_hal_port_deinit(port->hal)` (maskiert nur `PRTINT | HCHINT | WKUPINT`,
   `<idf>/hal/include/hal/usb_dwc_hal.h:319-323`) und
   `usb_dwc_hal_port_toggle_power(port->hal, false)`.
4. `usb_dwc_hal_port_toggle_power(..., false)` ruft `usb_dwc_ll_hprt_dis_pwr()`
   (`<idf>/hal/include/hal/usb_dwc_hal.h:331-341`), und die setzt ausschliesslich
   `hprt.prtpwr = 0` und schreibt das Register zurueck — kein GPIO, kein externer
   Aufruf (`<idf>/hal/esp32s3/include/hal/usb_dwc_ll.h:573-579`, geprueft: `prtpwr = 0`
   steht exakt in Zeile 577, die Funktion beginnt bei 573 — deckt sich mit den vom
   Plan genannten Zeilen 569/577 fuer die Gegenstueck-Funktion `_en_pwr()`).

**Antwort:** ausschliesslich ein Bit im Controller (`HPRT.prtpwr`). Kein Schritt der
Aufrufkette fasst eine externe Leitung an.

---

## F2 — Erzeugt das Loeschen des Bits von sich aus das Trennungsereignis?

**Ueberwiegend belegt, ein Rest bleibt unbeweisbar aus lokalen Quellen — siehe unten.**

- Der Disconnect-Interrupt (`DISCONNINT`) ist ein **Core**-Interrupt
  (`CORE_INTRS_EN_MSK == USB_DWC_LL_INTR_CORE_DISCONNINT`,
  `<idf>/hal/usb_dwc_hal.c:43`) und wird von `usb_dwc_hal_port_deinit()` **nicht**
  maskiert (die maskiert nur `PRTINT | HCHINT | WKUPINT`, s. F1.3). Dekodiert wird er
  rein aus dem Register `GINTSTS` in `usb_dwc_hal_decode_intr()`
  (`<idf>/hal/usb_dwc_hal.c:447-465`, geprueft) — eine Register**lese**funktion, keine
  externe ISR-Quelle.
- **Entscheidender Fund, unabhaengig nachvollzogen:** im Host-Modus verdrahtet
  `phy_otg_iopins_configure_default()` die Eingaenge `vbusvalid` und `avalid` des
  Controllers fest auf `GPIO_MATRIX_CONST_ONE_INPUT`
  (`<idf>/usb/usb_phy.c:171-172`, geprueft: Zeilen treffen exakt, Kommentar im
  Quelltext selbst: „receiving a valid Vbus from host" / „HIGH to force USB host
  mode"). Diese Verdrahtung greift, **weil** `usb_host_install()` die PHY mit
  `otg_io_conf = NULL` anlegt (`<idf>/usb/usb_host.c:493-494`, geprueft) — nur ueber
  `otg_io_conf` wuerde `vbusvalid` je auf einen echten GPIO gelegt
  (`<idf>/usb/usb_phy.c:113-131`). Der Controller "sieht" also im Standard-Host-Setup
  **immer** gueltiges VBUS, unabhaengig von jeder externen Verkabelung — auf jedem
  Board, das die Standardinstallation nutzt, nicht nur auf diesem.
- Daraus folgt zwingend: die interne Disconnect-Logik des Controllers kann sich gar
  nicht auf eine externe VBUS-Messung stuetzen — sie hat keinen Zugriff darauf. Der
  Trigger fuer `DISCONNINT` beim Loeschen von `prtpwr` muss also aus der internen
  Zustandslogik des Controllers selbst kommen.
- **Was lokal nicht belegbar ist:** *warum* das Silizium `DISCONNINT` beim Loeschen von
  `prtpwr` auswirft. Der einzige direkte Beleg dafuer ist ein Kommentar der
  Treiberautoren selbst: „If a device is currently connected, this should trigger a
  disconnect event" (`<idf>/usb/hcd_dwc.c:1233`, geprueft: Zeile trifft exakt, Kommentar
  unmittelbar nach `usb_dwc_hal_port_toggle_power(port->hal, false);`). Das
  DWC-OTG-Databook (Synopsys, proprietaer) liegt in diesem Baum nicht vor — dieser
  Punkt ist *abgeleitet*, nicht *belegt*.

**Antwort:** *belegt* ist, dass die Erkennung strukturell nicht von einer externen
VBUS-Messung abhaengen **kann** (die Eingaenge sind fest verdrahtet). *Abgeleitet*
bleibt, ob das Silizium beim Bit-Loeschen zuverlaessig `DISCONNINT` ausloest — dafuer
gibt es nur den Treiberkommentar, kein Datenblatt und keine Messung auf dieser
Hardware (Stufe 3 lief hier nie).

---

## F3 — Laeuft die Aufraeumkette danach unabhaengig weiter, und steht `num_ctrl_xfers_inflight` auf 0 vor `DEV_GONE`?

**Belegt, unzweideutig — das ist die staerkste Antwort dieser Pruefung.**

1. `HCD_PORT_EVENT_DISCONNECTION` (aus `USB_DWC_HAL_PORT_EVENT_DISCONN`,
   `<idf>/hal/usb_dwc_hal.c:462-463`) fuehrt in `hub.c` zu
   `port_has_device = true` fuer `ROOT_PORT_STATE_NOT_POWERED`
   (`<idf>/usb/hub.c:423-427`, geprueft) und ruft
   `ESP_ERROR_CHECK(dev_tree_node_dev_gone(NULL, 0))` (`hub.c:435`, geprueft: Zeile
   trifft exakt).
2. `dev_tree_node_dev_gone()` feuert `HUB_EVENT_DISCONNECTED`
   (`<idf>/usb/hub.c:255-260`), dessen Callback in `usb_host.c` `usbh_devs_remove(uid)`
   ruft (`<idf>/usb/usb_host.c:371-374`, geprueft).
3. `usbh_devs_remove()` setzt bei offenem Geraet (`open_count > 0`, hier immer der Fall)
   **genau** die vier Action-Flags aus der Annahme:
   `DEV_ACTION_EPn_HALT_FLUSH | DEV_ACTION_EP0_FLUSH | DEV_ACTION_EP0_DEQUEUE |
   DEV_ACTION_PROP_GONE_EVT` (`<idf>/usb/usbh.c:913-918`, geprueft).
4. `usbh_process()` arbeitet sie **sequenziell und ohne Verzweigung** in genau dieser
   Reihenfolge ab (`<idf>/usb/usbh.c:743-758`, geprueft):
   `EPn_HALT_FLUSH` → `EP0_FLUSH` → `EP0_DEQUEUE` → `EP0_CLEAR` → `PROP_GONE_EVT`.
   `handle_ep0_dequeue()` zieht `num_ctrl_xfers_inflight -= num_urbs` **innerhalb**
   dieses Schritts (`<idf>/usb/usbh.c:543-563`, konkret Zeile 562, geprueft).
   `handle_prop_gone_evt()` — der Schritt, der `USBH_EVENT_DEV_GONE` tatsaechlich an den
   Client liefert — laeuft laut Quelltext **strikt danach**, nicht parallel und nicht
   vorher (`<idf>/usb/usbh.c:757-758` ruft ihn als letzten der vier Schritte auf; die
   Funktionsdefinition selbst steht bei `usbh.c:571-580`).

**Antwort:** Ja — durch die feste, unverzweigte Abarbeitungsreihenfolge in
`usbh_process()` ist strukturell garantiert, dass `num_ctrl_xfers_inflight` auf 0 steht,
**bevor** `DEV_GONE` beim Client ankommt. Genau das ist der Punkt, an dem V5 fuer die
Tore aus Aufgabe 2 etwas wert waere: liefe Stufe 3, wuerde `inflight_control()` (die
komponenteneigene Ausfuehrung desselben Mechanismus, gespeist aus demselben
Completion-Callback) wieder auf 0 fallen.

---

## F4 — Kommt das Geraet danach zurueck?

**Aus den lokalen Quellen fuer diese Hardware nicht entscheidbar — mit einem starken,
aber nicht uebertragbaren Indiz.**

- Der Wiedereinschaltpfad (`_port_cmd_power_on()`, `<idf>/usb/hcd_dwc.c:1210-1222`)
  setzt `port->state = HCD_PORT_STATE_DISCONNECTED`, ruft `usb_dwc_hal_port_init()`
  (reaktiviert die maskierten Interrupts) und danach `prtpwr = 1`. Ob das
  zuverlaessig `PRTCONNDET` (Connect Detected) ausloest, wenn der D+-Pull-Up der USV
  die ganze Zeit ueber durchgehend aktiv war (weil VBUS nie wirklich weg war, M1:
  konstant 4,8 V), sagt der lokale Baum nicht — dieselbe Luecke wie bei F2: das
  Databook fehlt.
- **Indiz aus Espressifs eigener CI, unabhaengig nachvollzogen:**
  `<idf>/usb/test_apps/usb_host/main/msc_client_async_dconn.c` loest die Trennung in
  seinem Test **ausschliesslich** ueber `usb_host_lib_set_root_port_power(false)`
  aus (Zeile 256, geprueft) und schaltet danach mit
  `usb_host_lib_set_root_port_power(true)` wieder ein (Zeile 273, geprueft), **drei
  Iterationen in Folge** (`TEST_DCONN_ITERATIONS = 3`, Zeile 39) — der Test erwartet
  bei jedem Durchlauf ein frisches `USB_HOST_CLIENT_EVENT_NEW_DEV` und prueft das mit
  `TEST_ASSERT_EQUAL(TEST_STAGE_WAIT_CONN, ...)`. Dieselbe Testfahrt nutzt dieselbe
  Standardinstallation (`otg_io_conf = NULL`) wie diese Firmware — die
  VBUS-Festverdrahtung aus F2 gilt also auch dort, das Testgeraet erlebt ebenfalls
  keinen echten VBUS-Abfall am Controller-Eingang.
- Das ist ein Indiz, kein Beweis fuer *dieses* Geraet: Espressifs Testaufbau nutzt ein
  anderes USB-Geraet (MSC) an anderer Hardware, und ob der D+-Pull-Up der Eaton-USV
  sich identisch verhaelt, ist offen.
- **Der Fehlausgang ist nachweislich harmlos**, das erfuellt die Bedingung aus D-V5
  fuer AUSGANG A: bleibt `USB_HOST_CLIENT_EVENT_NEW_DEV` aus, laeuft die
  Zustandsmaschine der Stufe 3 nach `PORT_POWER_NEW_DEV_MS` (10 s,
  `constants_ups.h:142`) in `finish_port_power_cycle(PortPowerResult::REBOOT_REQUIRED,
  "kein neues Geraet nach dem Einschalten -- die USV meldet sich nicht zurueck")`
  (`transport_esp32.cpp:1676-1679`, geprueft). `REBOOT_REQUIRED` beantragt bei Stufe 4
  einen Neustart, loest ihn aber **nicht selbst aus** — Sperrfrist und Budget der
  Stufe 4 bleiben in Kraft (`ups_hid.cpp:811-825`, geprueft). Das ist exakt der
  Zustand, den die Kette 1-2-4 heute ohnehin hat.

**Antwort:** unentscheidbar mit Sicherheit; die Beobachtung, die es entscheiden wuerde,
ist ein Flash mit Stufe 3 scharf und ein beobachteter Zyklus am echten Geraet (`New USB
device detected` im Log innerhalb weniger Sekunden nach dem Wiedereinschalten). Der
Fehlausgang ist aber belegt harmlos.

---

## F5 — Stimmen die beiden Assert-Pfade noch, und ist `ASSERTION_LEVEL` scharf?

**Belegt, beide Teile.**

- `hub.c:435`: `ESP_ERROR_CHECK(dev_tree_node_dev_gone(NULL, 0));` — geprueft, Zeile
  trifft exakt im 5.5.5-Baum.
- `hub.c:666`: `assert(ret == ESP_OK);` in `hub_root_stop()` — geprueft, Zeile trifft
  exakt. Die zugehoerige Vorbedingung (`event_pending`-Guard) steckt in
  `hcd_port_command()`, `<idf>/usb/hcd_dwc.c:1457` — ebenfalls geprueft, Zeile trifft
  exakt.
- `CONFIG_COMPILER_OPTIMIZATION_ASSERTIONS_ENABLE=y` und
  `CONFIG_COMPILER_OPTIMIZATION_ASSERTION_LEVEL=2` stehen in
  `/home/claude/eaton/.esphome/build/eaton-ellipse-eco/sdkconfig.eaton-ellipse-eco:604,609`
  (geprueft, exakt diese Zeilen) — dieselben Werte auch in
  `build/config/sdkconfig.json:84-87`. Die Asserts sind fuer diesen Build scharf.

**Antwort:** beide Zeilennummern treffen unveraendert, die Asserts sind scharf. Der
Blocker A1/A2 aus `.planning/STATE.md` bleibt trotzdem in seinem anderen Teil offen —
die Client-API-Mehrtask-Auditierung ist nicht Gegenstand dieser fuenf Fragen.

---

## Verdikt

### AUSGANG A

Die Annahme traegt: der Stack-Effekt der Stufe 3 ist strukturell VBUS-unabhaengig (F1
belegt: reiner Registerzugriff; F2 belegt, dass die Erkennung sich nicht auf externe
VBUS-Messung stuetzen *kann*, weil die Eingaenge im Standard-Host-Setup fest auf
"immer gueltig" verdrahtet sind), F3 ist positiv und unzweideutig belegt (die
Abarbeitungsreihenfolge in `usbh_process()` garantiert `num_ctrl_xfers_inflight == 0`
vor `DEV_GONE`), und F4s Fehlausgang ist nachweislich harmlos (`REBOOT_REQUIRED` fuehrt
zu genau dem Zustand, den die Kette 1-2-4 heute ohnehin hat, ohne die Sperrfrist der
Stufe 4 zu umgehen).

**Einschraenkungen, die stehen bleiben und die Aufgabe 5b (falls freigegeben) nicht
verschweigen darf:**

1. **F2** ist *abgeleitet*, nicht *gemessen*: dass `DISCONNINT` beim Loeschen von
   `prtpwr` zuverlaessig feuert, stuetzt sich auf einen Treiberkommentar
   (`hcd_dwc.c:1233`), nicht auf das Datenblatt. Auf dieser Hardware ist das nie
   beobachtet worden — Stufe 3 lief hier bislang kein einziges Mal.
2. **F4** ist *abgeleitet* mit Indiz (Espressifs eigener CI-Test, dieselbe
   VBUS-Festverdrahtung, aber ein anderes Geraet), nicht *belegt* fuer die Eaton-USV.
3. Zwei eigene Panik-Pfade bleiben real (`hub.c:435`, `hub.c:666`), auf scharfen
   Asserts (F5). Die bestehende Zustandsmaschine in `transport_esp32.cpp` schuetzt sich
   dagegen bereits durch Reihenfolge und Vorbedingungspruefung (Schritt 2:
   `num_devices == 1`; Schritt 3: kein vorheriges Schliessen) — das ist unveraendert
   Gegenstand der bestehenden Implementierung, nicht dieser Pruefung.
4. Diese Pruefung ist reine Codeinspektion. Nichts davon ist an diesem Geraet
   beobachtet worden.

Fuer Aufgabe 5b heisst das: der Schalter darf wieder scharf gestellt werden, aber die
Begruendung muss die Stack-Wirkung nennen (F1-F3), nicht einen Stromhub (der laut M1
weiterhin ausbleibt), und sie darf F2/F4 nicht als bewiesen ausgeben. Der Checkpoint
T5B-GATE entscheidet, ob das jetzt geschieht oder zurueckgestellt wird.
