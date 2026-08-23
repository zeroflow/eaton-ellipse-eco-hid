# Gegenpruefung: "Device Poisoning" durch fehlendes `usb_host_interface_release()`

Stand 2026-08-23. Adversarielle Pruefung eines einzelnen Review-Befunds zu
`esphome-components/components/ups_hid/transport_esp32.cpp`.

## Urteil

**TEILWEISE** — der Codefehler und beide API-Behauptungen sind belegt, aber der daraus
konstruierte Ausfallmechanismus **erklaert den Vorfall nicht**: sein Ausloeser liegt im
Verbindungsaufbau (nicht im laufenden Betrieb), die "dauerhafte Vergiftung derselben
Adresse" ist durch die IDF-Adressvergabe unerreichbar, und der beschriebene Zustand liegt
ausschliesslich im RAM des ESP32 und kann daher "erst der zweite Neustart half" nicht
erklaeren.

---

## Schritt 1 — Ist der Ablauf im Code erreichbar?

### 1a. Reihenfolge und fehlendes Release: **bestaetigt**

`transport_esp32.cpp:825` ruft `claim_interface()`, und erst bei `ESP_OK` folgt
`find_endpoints()` in Zeile 827. `claim_interface()` (Zeile 602-635) endet mit
`usb_host_interface_claim(...)` in Zeile 626 und liefert nur dann `ESP_OK`, wenn der Claim
geglueckt ist. Scheitert danach `find_endpoints()`, faellt der Ablauf ueber Zeile 836-838
in den gemeinsamen Aufraeumblock:

```
858    // Clean up on failure
859    usb_host_device_close(device_.client_hdl, device_.dev_hdl);
860    device_.dev_hdl = nullptr;
```

(Die Zeilennummern des Befunds, ~860/861, sind um eins verschoben; gemeint ist dieser
Block.) Ein `usb_host_interface_release()` fehlt hier tatsaechlich — beide anderen
Aufraeumstellen der Datei haben es: `teardown_usb_host()` Zeile 546-547 und
`handle_device_gone()` Zeile 881-882. Der Rueckgabewert von `usb_host_device_close()` wird
nicht geprueft. **Es gibt keinen uebersehenen Aufraeumpfad.** Insoweit ist der Befund korrekt.

Anzumerken ist: der Claim-Fehlerzweig (Zeile 840-842) und der Nicht-HID-Zweig laufen in
denselben Block, dort ist das fehlende Release harmlos, weil kein Claim steht. Nur der
Endpoint-Zweig ist betroffen.

### 1b. Kann `find_endpoints()` fuer dieses Geraet ueberhaupt scheitern? **praktisch nein**

`find_endpoints()` (Zeile 637-694) hat drei Fehlerausgaenge:

1. `usb_host_get_active_config_descriptor()` scheitert (Zeile 639-642). Dieselbe Funktion
   ist Sekundenbruchteile vorher in `claim_interface()` Zeile 603 erfolgreich gewesen; sie
   liefert nur den waehrend der Enumeration zwischengespeicherten Deskriptor. Nicht
   plausibel.
2. `usb_parse_interface_descriptor()` liefert NULL (Zeile 649-652). Die Nummer stammt aus
   `intf_desc->bInterfaceNumber` desselben Deskriptors (Zeile 617); der einzige weitere
   NULL-Grund ist `bNumEndpoints > USB_MAX_ENDPOINTS_PER_INTERFACE`
   (`.esphome-cache/idf/frameworks/5.5.5/components/usb/usb_helpers.c:141-144`) — der
   haette aber schon `claim_interface()` scheitern lassen, **bevor** geclaimt wurde, also
   ohne Leck.
3. `device_.ep_in == 0` (Zeile 673-676). Das setzt voraus, dass das HID-Interface keinen
   IN-Endpoint deklariert oder dessen Parsen scheitert.

Zu 3: Ein HID-Power-Device ohne Interrupt-IN-Endpoint ist nicht konfigurierbar; die
Ellipse ECO meldet sich als HID-Klasse mit einem Interface und einem Interrupt-IN-Endpoint.
**Belegluecke:** unter `tests/fixtures/` liegt *kein* Konfigurationsdeskriptor. Vorhanden
sind nur `eaton-ellipse-eco.rdesc.hex` (der HID-**Report**-Deskriptor, 909 Byte, aus
`/sys/kernel/debug/hid/0003:0463:FFFF.0001/rdesc`) und die Deckungstabelle
`hid-coverage-eaton-ellipse-eco.tsv`. Der Report-Deskriptor sagt nichts ueber Endpoints.
Die Aussage "Fehlerzweig ist fuer dieses Geraet toter Code" ist damit stark plausibel,
aber nicht aus den Fixtures beweisbar — siehe "Offen".

Ein realer, aber anders gelagerter Parse-Fehler steckt in Zeile 655/661: `ep_offset` wird
**nicht** je Index zurueckgesetzt. `usb_parse_endpoint_descriptor_by_index()`
(`usb_helpers.c:150-170`) laeuft intern immer ab `intf_desc` los und benutzt den
uebergebenen Offset nur als Grenzzaehler gegen `wTotalLength`
(`usb_helpers.c:20-41`). Der Offset waechst dadurch je Schleifendurchlauf zu weit und kann
den **zweiten** Endpoint faelschlich als NULL melden ("Failed to parse endpoint 1",
Zeile 668). Das trifft in aller Regel den OUT-Endpoint, den der Code toleriert
(Zeile 678-684) — es fuehrt also gerade *nicht* in den Fehlerzweig, sondern hoechstens zu
einem faelschlich als "INPUT-ONLY" eingestuften Geraet.

### 1c. Selbst wenn er scheitert: der Mechanismus traegt nichts bei

Nach einem Fehlschlag in `handle_new_device()` ist `connected_` false und es gibt
**keinen Wiederanlauf**: `handle_new_device()` wird nur aus
`usb_client_event_callback()` (Zeile 760, `NEW_DEV`) und einmalig aus
`find_and_open_device()` (Zeile 592) gerufen; `find_and_open_device()` laeuft nur aus
`initialize()` (Zeile 91), das `ups_hid.cpp:178` genau einmal aufruft. `update()` kehrt ab
`ups_hid.cpp:43` endlos frueh zurueck. Die "dauerhafte Stummheit" folgt also schon aus dem
**ersten** Fehlschlag allein. Die behauptete Vergiftung ist fuer das Symptom nicht noetig
und damit als Erklaerung nicht unterscheidbar von der trivialen Ursache.

---

## Schritt 2 — Stimmen die API-Behauptungen?

### 2a. Liefert `usb_host_device_close()` `ESP_ERR_INVALID_STATE`? **Ja, bestaetigt**

`.esphome-cache/idf/frameworks/5.5.5/components/usb/usb_host.c:1022-1062`:

```
1030    bool all_released = true;
1032    TAILQ_FOREACH(intf_obj, &client_obj->mux_protected.interface_tailq, ...) {
1033        if (intf_obj->constant.dev_hdl == dev_hdl) {
1034            all_released = false;
1039    if (!all_released) {
1040        ret = ESP_ERR_INVALID_STATE;
1041        goto exit;
```

Der `goto exit` springt **vor** `_clear_client_opened_device()` (Zeile 1054) und vor
`usbh_dev_close()` (Zeile 1057). Das Geraet bleibt beim Client als geoeffnet vermerkt, der
Referenzzaehler bleibt erhoeht, das Interface bleibt geclaimt. Insoweit: Befund bestaetigt.

### 2b. Heilt ein erneutes `usb_host_device_open()` sich selbst? **Nein — Befund haelt**

`usb_host.c:988-1020`:

```
1002    if (_check_client_opened_device(client_obj, dev_addr)) {
1003        // Client has already opened the device. Close it and return an error
1004        ret = ESP_ERR_INVALID_STATE;
1006        goto already_opened;
1016 already_opened:
1017    ESP_ERROR_CHECK(usbh_dev_close(dev_hdl));
```

Es wird also **nicht** dasselbe Handle zurueckgegeben; der Aufruf scheitert, und
`dev_hdl_ret` bleibt unberuehrt. Die Buchfuehrung ist eine reine Adress-Bitmap pro Client
(`usb_host.c:166-188`), Handle-unabhaengig. Der zweite moegliche Kipp-Punkt des Befunds
traegt nicht.

### 2c. Was passiert beim naechsten `NEW_DEV`? **Hier kippt der Mechanismus**

Der Befund setzt voraus, dass ein spaeteres `NEW_DEV` **dieselbe Adresse** meldet. Das kann
nicht eintreten, und zwar wegen genau desselben Lecks:

- Beim Abziehen markiert `usbh_devs_remove()` das Geraet nur als `is_gone` und gibt es
  **nur dann** frei, wenn `open_count == 0` (`usbh.c:906-916`). Unser Client haelt die
  Referenz weiter (der Close ist ja gescheitert), also bleibt das Geraeteobjekt mitsamt
  Adresse 1 alloziert.
- `handle_device_gone()` (Zeile 866-897) koennte es nicht mehr aufraeumen: der Vergleich
  `device_.dev_hdl == dev_hdl` in Zeile 871 schlaegt fehl, weil Zeile 860 das Handle schon
  auf `nullptr` gesetzt hat. Die Referenz ist unwiederbringlich verloren.
- Beim Wiederanstecken sucht `get_next_free_dev_addr()`
  (`.esphome-cache/idf/frameworks/5.5.5/components/usb/enum.c:191-207`) eine Adresse, fuer
  die `usbh_devs_open()` `ESP_ERR_NOT_FOUND` liefert. Fuer Adresse 1 liefert
  `usbh_devs_open()` wegen `is_gone` aber `ESP_ERR_INVALID_STATE` (`usbh.c:1005-1007`),
  also **nicht** NOT_FOUND — die Schleife vergibt Adresse 2.
- Fuer Adresse 2 ist das Bit im Client frei, `usb_host_device_open()` gelingt, der Ablauf
  **heilt sich beim Umstecken von selbst**.

Damit ist die Kernaussage des Befunds — "jeder spaetere `usb_host_device_open()` auf
dieselbe Adresse scheitert dauerhaft" — zwar fuer sich genommen wahr, aber unerreichbar:
dieselbe Referenz, die das Adressbit setzt, verhindert, dass die Adresse je wieder vergeben
wird. Es gibt keinen Ablauf, in dem der Client fuer eine vergiftete Adresse noch einmal ein
`NEW_DEV` bekaeme.

---

## Schritt 3 — Passt es zur Beobachtung? **Nein, an zwei Stellen**

Beobachtung laut `docs/superpowers/plans/2026-08-23-hid-robustheit.md:6-10` und
`eaton-ellipse-eco.yaml:234-241`: die Firmware lief weiter und "las **keine Daten mehr**";
behoben einmal durch Neustart — **erst im zweiten Anlauf** —, einmal durch Umstecken.

1. **Falscher Zeitpunkt.** "Las keine Daten mehr" heisst, die Verbindung stand vorher und
   lieferte. `handle_new_device()` laeuft nur beim Verbindungsaufbau (Boot bzw.
   Enumeration). Ein dort scheiternder Aufbau haette bedeutet, dass die USV in diesem Lauf
   **nie** Daten geliefert haette. Damit der Befund ueberhaupt zum Symptom passt, muesste
   dem Ausfall im laufenden Betrieb erst ein `DEV_GONE` mit anschliessender
   Neuenumerierung vorausgegangen sein, bei der dann `find_endpoints()` scheitert — eine
   dreifach unwahrscheinliche Kette, von der die Logs nichts hergeben.
2. **Der zweite Neustart ist das k.o.-Argument.** Saemtlicher Zustand des Mechanismus liegt
   im RAM des ESP32: die Adress-Bitmap `client_obj->dynamic.opened_dev_addr_map`
   (`usb_host.c:166-176`), die `interface_tailq` des Clients (`usb_host.c:1032`) und die
   Geraeteliste der USBH (`usbh.c`). Jeder Neustart — Soft-Reset wie Power-Cycle —
   loescht das restlos; der Client wird in `find_and_open_device()` Zeile 573 komplett neu
   registriert. **Der Befund sagt zwingend voraus, dass der erste Neustart hilft.**
   Beobachtet wurde das Gegenteil. Das spricht deutlich gegen ihn und deutet auf einen
   Zustand ausserhalb des ESP32-RAM — im Geraet selbst oder im Bus/Enumerationsverhalten
   nach einem Soft-Reset ohne VBUS-Unterbrechung.
3. Dass "Umstecken half", ist kein Beleg fuer den Befund: Umstecken heilt praktisch jeden
   denkbaren USB-Fehlermodus und unterscheidet nichts.

---

## Schritt 4 — Stiller Nebenpfad: was der fehlende Release trotzdem anrichtet

Der Codefehler ist real und sollte behoben werden, aber sein Schaden ist ein anderer als
behauptet:

1. **Dauerhaftes Ressourcenleck fuer den restlichen Lauf.** Das `interface_t`-Objekt bleibt
   in der `interface_tailq` des Clients, das Adressbit bleibt gesetzt, und das
   USBH-Geraeteobjekt wird nie freigegeben (`usbh.c:1059-1062` gibt es nur beim
   Herunterzaehlen auf 0 frei). `usb_host_client_deregister()` duerfte damit ebenfalls
   scheitern — relevant, sobald ein Wiederanlauf ueber `teardown_usb_host()` gebaut wird.
   **Fuer genau den Wiederanlauf, den Ziel 2 der Charta vorsieht, ist dieser Fehler ein
   Blocker.** Das ist der praktisch wichtigste Ertrag dieser Pruefung.
2. **Adressverbrauch.** Jeder Zyklus aus Fehlschlag + Umstecken verbrennt eine Busadresse
   dauerhaft (`enum.c:191-207` ueberspringt sie fuer immer).
3. **Uninitialisierter Zeiger in der IDF beim Umstecken (Fremdcode).**
   `get_next_free_dev_addr()` (`enum.c:191-203`) bricht die Schleife nur bei
   `ESP_ERR_NOT_FOUND` ab und ruft sonst `ESP_ERROR_CHECK(usbh_dev_close(dev_hdl))`. Fuer
   ein `is_gone`-Geraet liefert `usbh_devs_open()` aber `ESP_ERR_INVALID_STATE` und
   **schreibt `dev_hdl` nicht** — `dev_hdl` ist eine uninitialisierte lokale Variable. Der
   folgende `usbh_dev_close()` dereferenziert einen wilden Zeiger und dekrementiert dort
   `open_count`. Das ist undefiniertes Verhalten mit moeglicher Speicherbeschaedigung oder
   Panik beim naechsten Anstecken. Ausgeloest wird es exakt durch das hier beschriebene
   Leck. Nicht der behauptete Mechanismus, aber der ernsteste Folgeschaden.

---

## Falls doch: die genaue Vorbedingung und ihre Wahrscheinlichkeit

Der Mechanismus greift nur, wenn **alle** folgenden Punkte zutreffen:

1. `claim_interface()` gelingt (HID-Interface gefunden und geclaimt), **und**
2. `find_endpoints()` scheitert unmittelbar danach — praktisch nur ueber
   `ep_in == 0`, also ein HID-Interface ohne parsebaren IN-Endpoint, **und**
3. das geschieht bei einer Neuenumerierung *im laufenden Betrieb*, damit die
   Beobachtung "las keine Daten mehr" ueberhaupt passt, **und**
4. der Schaden geht ueber "kein Wiederanlauf vorhanden" hinaus — was er nicht tut, weil
   die Adresse nie wieder vergeben wird (Schritt 2c).

Punkte 2 und 3 sind je fuer sich unwahrscheinlich, Punkt 4 ist widerlegt.
Gesamtwahrscheinlichkeit als Erklaerung des Vorfalls: **sehr gering**.

## Was offen bleibt und wie es zu klaeren waere

1. **Der Konfigurationsdeskriptor der Ellipse ECO fehlt in den Fixtures.** Damit ist
   `bNumEndpoints` des HID-Interface und die Reihenfolge IN/OUT nicht belegt.
   Messung: `lsusb -v -d 0463:ffff` an einem Linux-Host, oder im Boot-Log das vorhandene
   `ESP_LOGD` "Interface has %d endpoints" (Zeile 653) und "Found IN endpoint" (Zeile 664)
   auf `DEBUG` mitschneiden. Das entscheidet Schritt 1b endgueltig und wuerde den Befund
   bei `bNumEndpoints == 1` restlos erledigen.
2. **Warum half der erste Neustart nicht?** Zu klaeren mit einem persistenten Log ueber den
   Neustart hinweg (der `usb_state`-Text-Sensor ist dafuer da) plus der Frage, ob
   `usb_state` nach dem ersten Neustart `NO_DEVICE` oder `CLAIM_FAILED`/`OPEN_FAILED`
   zeigte. `NO_DEVICE` deutet auf ein Enumerationsproblem ausserhalb dieses Befunds,
   `OPEN_FAILED` auf ein Geraeteproblem. Beides schliesst diesen Befund weiter aus.
3. **Ob der Ausfall ueberhaupt mit einem `DEV_GONE` einherging.** Ohne diesen Nachweis
   kommt jeder Mechanismus, der in `handle_new_device()` ansetzt, als Erklaerung nicht in
   Frage. Messung: `DEV_GONE`-Zaehler und Zeitstempel des letzten
   Verbindungswechsels nach aussen melden.
