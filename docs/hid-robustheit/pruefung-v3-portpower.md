# Pruefung v3 — Traegt der Port-Power-Zyklus als Rettungsmassnahme?

Datum: 2026-08-23 · Pruefagent · Quellenbasis: IDF 5.5.5 unter
`/home/claude/eaton/.esphome-cache/idf/frameworks/5.5.5/components/` (im Folgenden `<idf>/`),
Komponente `/home/claude/eaton/esphome-components/components/ups_hid/transport_esp32.cpp`,
Buildkonfiguration `/home/claude/eaton/.esphome/build/eaton-ellipse-eco/sdkconfig.eaton-ellipse-eco`.

## Urteil (ein Satz)

**TRAEGT MIT VORBEHALT** — der Port-Power-Zyklus ist ein von Espressif ausdruecklich
vorgesehener und in der eigenen CI genau fuer diesen Fall getesteter Weg, der eingereihte
Transfers **sauber** mit `USB_TRANSFER_STATUS_NO_DEVICE` abraeumt und damit weder in
`hcd_urb_dequeue()` noch in `usbh_dev_close()` in einen `assert` laeuft; er hat aber **zwei
eigene, im Quelltext belegbare Panik-Pfade** (`hub.c:666`, `hub.c:435`), die nur durch die
richtige Aufruf-Reihenfolge und zwei Vorbedingungspruefungen vermieden werden — also
„wirkt, kann aber panicken", und das Panicken ist vorhersagbar statt ueberraschend.

---

## 1. Ist der Aufruf zulaessig, und unter welchen Vorbedingungen?

### 1.1 Was der Aufruf tut

`usb_host_lib_set_root_port_power()` ist ein reiner Dispatcher
(`<idf>/usb/usb_host.c:742-752`):

```c
esp_err_t usb_host_lib_set_root_port_power(bool enable)
{
    esp_err_t ret;
    if (enable) { ret = hub_root_start(); } else { ret = hub_root_stop(); }
    return ret;
}
```

Die dokumentierte Semantik steht in `<idf>/usb/include/usb/usb_host.h:229-244`:

> „Powering OFF the root port will disconnect all devices downstream off the root port and
> prevent any further device connections."
> Rueckgabe: `ESP_OK` · `ESP_ERR_INVALID_STATE`: „Root port already powered or HUB driver
> not installed".

### 1.2 Darf es laufen, waehrend ein Client registriert und ein Geraet geoeffnet ist?

**Ja — genau dafuer ist es gedacht.** Drei unabhaengige Belege im Quelltext selbst:

1. `<idf>/usb/hub.c:424` — im Disconnect-Handler des Root-Ports steht der Fall explizit als
   eigener Zweig:
   ```c
   case ROOT_PORT_STATE_NOT_POWERED: // The user turned off ports' power. Indicate to USBH that the device is gone
   case ROOT_PORT_STATE_ENABLED:     // There is an enabled (active) device. Indicate to USBH that the device is gone
       port_has_device = true;
   ```
2. `<idf>/usb/hub.c:464-466` — der Port-Recovery-Pfad hat einen Sonderfall genau dafuer:
   „In case the port's power was turned off with `usb_host_lib_set_root_port_power(false)`
   we will not turn on the power during port recovery".
3. `<idf>/usb/hcd_dwc.c:1159-1163` — `_port_debounce()` beginnt mit
   „Disconnect event due to power off, no need to debounce or update port state."

Und Espressifs **eigener Test** fuehrt es mit geoeffnetem Geraet, beanspruchtem Interface und
**drei eingereihten Bulk-IN-Transfers** aus:
`<idf>/usb/test_apps/usb_host/main/msc_client_async_dconn.c:253-256`.

### 1.3 Von welchem Task?

| Aufruf | Dokumentierte Vorgabe | Praxis in Espressifs Tests |
|---|---|---|
| `hub_root_start()` (Power ON) | `<idf>/usb/private_include/hub.h:112` — „@note This function should only be called from the Host Library task" | `test_usb_host_plugging.c:62` (Lib-Task) **und** `msc_client_async_dconn.c:273` (Client-Task) |
| `hub_root_stop()` (Power OFF) | `hub.h:120-129` — **keine** solche Notiz | `test_usb_host_plugging.c:52` (Lib-Task), `msc_client_async_dconn.c:256`, `msc_client_async_enum.c:179` (Client-Task) |

Technisch ist `hcd_port_command()` durch `port->port_mux` gegen andere Port-Kommandos
serialisiert (`<idf>/usb/hcd_dwc.c:1454`, `:1487`). Der Grund fuer die Notiz an
`hub_root_start` ist nicht die Sperre, sondern das Rennen gegen `root_port_req()` im Lib-Task
(`hub.c:446-476`).

**Fuer dieses Projekt gilt trotzdem: nur aus `usb_lib_task`.** Der Grund ist nicht die Notiz,
sondern `hcd_port_command()` selbst — siehe 2.4. Der ESPHome-Loop-Task ist der falsche Ort,
der `usb_client_task` ebenfalls.

### 1.4 Was liefert es bei verletzter Vorbedingung?

Zwei Ebenen von Vorbedingungen, und sie verhalten sich **unterschiedlich**:

**Power OFF** — `<idf>/usb/hub.c:651-667`:
```c
esp_err_t hub_root_stop(void)
{
    HUB_DRIVER_CHECK_FROM_CRIT(p_hub_driver_obj != NULL, ESP_ERR_INVALID_STATE);
    if (root_port_state == ROOT_PORT_STATE_NOT_POWERED) { return ESP_OK; }   // idempotent
    root_port_state = ROOT_PORT_STATE_NOT_POWERED;
    const esp_err_t ret = hcd_port_command(root_port_hdl, HCD_PORT_CMD_POWER_OFF);
    assert(ret == ESP_OK);                                                    // hub.c:666
    return ret;
}
```
Ein zweiter Aufruf ist harmlos (fruehes `ESP_OK`). Ein fehlgeschlagenes `hcd_port_command()`
ist es **nicht**: `assert()` → Panik. Siehe 2.4.

**Power ON** — `<idf>/usb/hub.c:634-648`: verlangt `root_port_state == ROOT_PORT_STATE_NOT_POWERED`,
sonst `ESP_ERR_INVALID_STATE` ohne Nebenwirkung. Darunter verlangt
`_port_cmd_power_on()` (`<idf>/usb/hcd_dwc.c:1210-1223`) zusaetzlich
`port->state == HCD_PORT_STATE_NOT_POWERED`; ist der HCD-Port noch in `RECOVERY`, kommt
`ESP_ERR_INVALID_STATE` **zurueck** (kein Absturz), aber `root_port_state` bleibt
`NOT_POWERED` — der Aufruf muss also **wiederholt** werden, sonst bleibt der Port dauerhaft
stromlos. Das ist die stille Falle des Power-ON.

### 1.5 Muss vorher `usb_host_device_free_all()` oder ein Close laufen?

**Nein — und beides waere schaedlich.**

- `usb_host_device_close()` vorab ist genau der Pfad in den dritten `assert`:
  `<idf>/usb/usbh.c:1058` `assert(dev_obj->dynamic.num_ctrl_xfers_inflight == 0)`. Im
  Fehlerfall ist genau ein Control-Transfer eingereiht — der Aufruf wuerde sicher panicken.
- `usb_host_device_free_all()` markiert nur und verlangt anschliessend dasselbe Warten auf
  `ALL_FREE` (`<idf>/usb/usbh.c:977-983`), loest den eingereihten Transfer aber nicht auf.

Die Reihenfolge ist umgekehrt: **erst** Power OFF, das raeumt ab, **dann** kommt der Close
ueber `USB_HOST_CLIENT_EVENT_DEV_GONE` von selbst.

---

## 2. Die Gefahrenfrage: Raeumt der Power-Off-Pfad einen eingereihten EP0-Transfer sauber ab?

### 2.0 Warum die Frage scharf ist

`transfer->timeout_ms` ist in dieser IDF **nicht implementiert** —
`<idf>/usb/include/usb/usb_types_stack.h:175`:
```c
uint32_t timeout_ms;   /**< Timeout (in milliseconds) of the packet (currently not supported yet) */
```
Die Komponente setzt das Feld dreimal (`transport_esp32.cpp:197`, `:292`, `:736`), es hat
keine Wirkung. Der Semaphor-Timeout in `hid_get_report()` (`transport_esp32.cpp:224`) laesst
den Transfer bewusst eingereiht — richtig so, aber damit ist der wahrscheinlichste Zustand im
Fehlerfall: **ein per NAK gehaltener Control-Transfer auf EP0, fuer immer eingereiht.**

### 2.1 Der Pfad, Schritt fuer Schritt

**(a) `_port_cmd_power_off()`** — `<idf>/usb/hcd_dwc.c:1225-1238`:
```c
port->state = HCD_PORT_STATE_NOT_POWERED;
usb_dwc_hal_port_deinit(port->hal);
usb_dwc_hal_port_toggle_power(port->hal, false);
// If a device is currently connected, this should trigger a disconnect event   <- hcd_dwc.c:1233
```
Es fasst **weder Pipes noch URBs an**. Alles haengt daran, dass ein Disconnect-Ereignis
kommt.

**(b) Kommt es? Ja — die Maskierung trifft DISCONNINT nicht.**
`usb_dwc_hal_port_deinit()` maskiert nur `PRTINT | HCHINT | WKUPINT`
(`<idf>/hal/include/hal/usb_dwc_hal.h:319-322`). Der Disconnect ist aber ein eigener
Core-Interrupt: `CORE_INTRS_EN_MSK == USB_DWC_LL_INTR_CORE_DISCONNINT`
(`<idf>/hal/usb_dwc_hal.c:43`), einmalig freigeschaltet in `set_defaults()`
(`<idf>/hal/usb_dwc_hal.c:139`) und von `port_deinit` **nicht** angefasst. Dekodiert wird er
in `usb_dwc_hal_decode_intr()` (`<idf>/hal/usb_dwc_hal.c:462-465`) zu
`USB_DWC_HAL_PORT_EVENT_DISCONN`.

**(c) ISR** — `<idf>/usb/hcd_dwc.c:780-784`:
```c
case USB_DWC_HAL_PORT_EVENT_DISCONN:
    port->state = HCD_PORT_STATE_RECOVERY;
    port_event = HCD_PORT_EVENT_DISCONNECTION;
    port->flags.conn_dev_ena = 0;          // <- entscheidend fuer (e) und (f)
```

**(d) Hub** — `<idf>/usb/hub.c:412-436`: `root_port_state` ist durch `hub_root_stop()` auf
`NOT_POWERED` gesetzt → Zweig `hub.c:424` → `port_has_device = true` →
`ESP_ERROR_CHECK(dev_tree_node_dev_gone(NULL, 0))` (`hub.c:435`) → `HUB_EVENT_DISCONNECTED`
→ `usbh_devs_remove()`.

**(e) USBH raeumt EP0 ab** — `<idf>/usb/usbh.c:894-919`. Weil `open_count > 0` ist:
```c
_dev_set_actions(dev_obj, DEV_ACTION_EPn_HALT_FLUSH |
                          DEV_ACTION_EP0_FLUSH |
                          DEV_ACTION_EP0_DEQUEUE |
                          DEV_ACTION_PROP_GONE_EVT);
```
Abgearbeitet in dieser Reihenfolge in `<idf>/usb/usbh.c:745-760` — also **EP0 leer machen,
erst danach DEV_GONE melden**.

- `handle_ep0_flush()` (`usbh.c:537-541`): `HCD_PIPE_CMD_HALT` + `HCD_PIPE_CMD_FLUSH`.
- `handle_ep0_dequeue()` (`usbh.c:543-563`): dequeued in einer Schleife **alle** URBs,
  ruft fuer jeden den `USBH_EVENT_CTRL_XFER`-Callback und zieht danach
  `num_ctrl_xfers_inflight -= num_urbs` (`usbh.c:562`).

**(f) Kein Haenger, kein `assert` beim Halt.** `_pipe_cmd_halt()`
(`<idf>/usb/hcd_dwc.c:1771-1795`) wuerde nur dann auf einen Kanal-Interrupt **warten**
(`_internal_pipe_event_wait()`), wenn `pipe->port->flags.conn_dev_ena` noch gesetzt waere.
Der ISR aus (c) hat es geloescht, also geht es in den `else`-Zweig
(`usb_dwc_hal_chan_mark_halted()`) — ohne Warten. Das ist wichtig, weil `HCHINT` ja maskiert
ist und ein Warten sonst **nie** enden wuerde.

**(g) Welcher Status?** `_pipe_cmd_flush()` (`<idf>/usb/hcd_dwc.c:1798-1840`):
```c
bool canceled = pipe->port->flags.conn_dev_ena;                      // hcd_dwc.c:1807 -> false
...
urb->transfer.status = (canceled) ? USB_TRANSFER_STATUS_CANCELED
                                  : USB_TRANSFER_STATUS_NO_DEVICE;   // hcd_dwc.c:1820
```
→ **`USB_TRANSFER_STATUS_NO_DEVICE`**, `actual_num_bytes = 0`. Die Callbacks laufen an.

### 2.2 Antwort auf die Kernfrage

**Der Pfad raeumt sauber ab.** Dequeue findet statt, der Callback laeuft mit
`USB_TRANSFER_STATUS_NO_DEVICE`, die Referenzzaehlung der Komponente
(`ControlTransferCtx`, `transport_esp32.cpp:212-216`, `:243-246`) loest sich damit
selbsttaetig auf, der Transfer wird freigegeben, und `num_ctrl_xfers_inflight` steht auf 0,
**bevor** `USB_HOST_CLIENT_EVENT_DEV_GONE` beim Client ankommt. Der `assert` in
`usbh_dev_close()` (`<idf>/usb/usbh.c:1058`) kann daher beim Close aus
`handle_device_gone()` (`transport_esp32.cpp:881-882`) nicht mehr feuern. Der `assert` in
`hcd_urb_dequeue()` (`<idf>/usb/hcd_dwc.c:2661`) ebenfalls nicht — er verlangt
`urb->hcd_var == URB_HCD_STATE_DONE`, und genau das setzt `_pipe_cmd_flush()`
(`hcd_dwc.c:1817`), bevor die URBs auf die Done-Queue wandern.

Espressif dokumentiert und testet genau das:
`<idf>/usb/test_apps/usb_host/main/msc_client_async_dconn.c:32-33`
> „All of the transfers should be automatically dequeued / Then a
> `USB_HOST_CLIENT_EVENT_DEV_GONE` event should occur afterwards"

und `:89`
```c
TEST_ASSERT(transfer->status == USB_TRANSFER_STATUS_COMPLETED ||
            transfer->status == USB_TRANSFER_STATUS_NO_DEVICE);
```

Der Unterschied zu den beiden bisherigen Abstuerzen ist damit prinzipiell: dort hat **die
Komponente** einen noch laufenden Transfer freigegeben; hier gibt **der Stack** ihn frei und
sagt es der Komponente per Callback.

### 2.3 Was trotzdem panicken kann — Panik-Pfad 1: `hub.c:666`

`hcd_port_command()` fuehrt **kein** Kommando aus, wenn ein Port-Ereignis unbearbeitet
ansteht — `<idf>/usb/hcd_dwc.c:1457`:
```c
if (port->initialized && !port->flags.event_pending) { // Port events need to be handled first before issuing a command
```
sonst bleibt `ret = ESP_ERR_INVALID_STATE` (`hcd_dwc.c:1453`). Und `hub_root_stop()` haelt
das fuer unmoeglich: `assert(ret == ESP_OK);` (`<idf>/usb/hub.c:664-666`, mit dem Kommentar
„This should never happen").

`event_pending` wird im ISR gesetzt (`<idf>/usb/hcd_dwc.c:946`) und erst durch
`hcd_port_handle_event()` im Lib-Task geloescht (`hcd_dwc.c:1520-1521`). Wer aus dem
ESPHome-Loop-Task oder dem `usb_client_task` Power-OFF ruft, faengt sich also ein Rennen mit
dem Lib-Task ein, dessen Ausgang ein `abort()` ist.

Und die Asserts sind in diesem Build **scharf**:
`/home/claude/eaton/.esphome/build/eaton-ellipse-eco/sdkconfig.eaton-ellipse-eco:604,609`
```
CONFIG_COMPILER_OPTIMIZATION_ASSERTIONS_ENABLE=y
CONFIG_COMPILER_OPTIMIZATION_ASSERTION_LEVEL=2
```

→ **Gegenmassnahme:** ausschliesslich aus `usb_lib_task` rufen, und zwar unmittelbar
nachdem `usb_host_lib_handle_events()` zurueckgekehrt ist. Die Schleife dort laeuft, bis der
Ereignis-Semaphor leer ist (`<idf>/usb/usb_host.c:673-698`) — an dieser Stelle ist
`event_pending` mit hoher Wahrscheinlichkeit 0. Restrisiko bleibt (siehe R1).

### 2.4 Panik-Pfad 2: `hub.c:435`

`dev_tree_node_dev_gone()` gibt `ESP_ERR_NOT_FOUND` zurueck, wenn zum Port kein
Geraeteknoten existiert (`<idf>/usb/hub.c:250-253`). Der Aufrufer ist ein
`ESP_ERROR_CHECK()` (`hub.c:435`) → `abort()`. Das trifft jeden Fall, in dem nach einem
Power-OFF ein Disconnect-Ereignis kommt, ohne dass ein enumeriertes Geraet am Root-Port
haengt — denn `hub_root_stop()` setzt `root_port_state` **bedingungslos** auf `NOT_POWERED`
(`hub.c:660`), und der Handler leitet daraus „da war ein Geraet" ab (`hub.c:424`).

→ **Gegenmassnahme:** vor dem Power-OFF `usb_host_lib_info()` abfragen
(`<idf>/usb/include/usb/usb_host.h:227`) und nur ausloesen, wenn `num_devices == 1`. Und
niemals zweimal hintereinander.

### 2.5 Panik-Pfad 3: `hcd_port_recover()` zu frueh

`root_port_req()` ruft `ESP_ERROR_CHECK(hcd_port_recover(...))` (`<idf>/usb/hub.c:462`), und
`hcd_port_recover()` verlangt `state == HCD_PORT_STATE_RECOVERY`, `num_pipes_idle == 0`,
`num_pipes_queued == 0`, `flags.val == 0` (`<idf>/usb/hcd_dwc.c:1553-1555`). Diese Kette ist
nur dann erfuellt, wenn der Client das Geraet tatsaechlich geschlossen hat und es
freigegeben wurde. Bleibt der Close aus (Client-Task haengt, `device_mutex_` blockiert),
kommt es nie zur Recovery — der Port bleibt tot, **ohne** Panik, und ein spaeterer Power-ON
scheitert mit `ESP_ERR_INVALID_STATE`. Das ist der leise Fehlausgang, den der Watchdog
abfangen muss (siehe Ablauf, Schritt 7).

### 2.6 Zusammenfassende Bewertung

| Frage | Antwort | Beleg |
|---|---|---|
| Werden eingereihte URBs dequeued? | Ja | `usbh.c:543-563` |
| Laufen die Transfer-Callbacks an? | Ja | `usbh.c:556`, `hcd_dwc.c:1838` |
| Mit welchem Status? | `USB_TRANSFER_STATUS_NO_DEVICE` | `hcd_dwc.c:1807`, `:1820` |
| Wird `num_ctrl_xfers_inflight` korrekt auf 0 gezogen? | Ja, vor DEV_GONE | `usbh.c:562`, `:745-760` |
| Laeuft der Pfad in `hcd_urb_dequeue():2661`? | Nein | `hcd_dwc.c:1817` setzt `URB_HCD_STATE_DONE` |
| Laeuft der Pfad in `usbh.c:1058`? | Nein, wenn der Close aus DEV_GONE kommt | `usb_host.c:331-336` |
| Eigene Panik-Pfade? | **Ja, zwei** | `hub.c:666`, `hub.c:435` |

---

## 3. Die Hardware-Frage: reicht ein rein host-seitiger Power-Off?

### 3.1 Der Einwand ist richtig, aber er unterscheidet nichts

Der andere Agent hat recht, dass auf diesem Board `USB VCC` fest an `POE 5V` haengt
(`/home/claude/eaton/docs/hardware-esp32s3-eth-usb.md`, Abschnitt „VBUS": „Laut Schaltplan
ist das Netz `USB VCC` des USB-C-Ports direkt mit `POE 5V` verbunden"), der Power-Off also
keine reale Spannung abschaltet.

**Nur: das gilt fuer jedes Board mit der Standard-Host-Installation von IDF, auch fuer
Espressifs eigene Testhardware.** Zwei Belege:

1. `<idf>/usb/usb_host.c:488-495` — `usb_host_install()` legt die PHY selbst an, mit
   ```c
   .otg_io_conf = NULL,
   ```
   Nur ueber `otg_io_conf` wuerde das `drvvbus`-Signal ueberhaupt auf einen GPIO gelegt
   (`<idf>/usb/usb_phy.c:129-131`). Ohne das ist `PRTPWR` ein Registerbit **ohne jeden
   Ausgang**.
2. `<idf>/usb/usb_phy.c:168-172` — im Host-Modus werden die VBUS-Eingaenge des Cores fest
   verdrahtet:
   ```c
   esp_rom_gpio_connect_in_signal(GPIO_MATRIX_CONST_ONE_INPUT, otg_sig->vbusvalid, false);
   esp_rom_gpio_connect_in_signal(GPIO_MATRIX_CONST_ONE_INPUT, otg_sig->avalid, false);
   ```
   Der Core „sieht" also unabhaengig von der Verkabelung immer gueltiges VBUS.

Espressifs Disconnect-Tests (`test_usb_host_plugging.c:52,62`,
`msc_client_async_dconn.c:256,273`) erzeugen ihre Trennung ausschliesslich ueber dieses Bit
und erwarten anschliessend eine vollstaendige Neu-Enumeration. Sie laufen in Espressifs CI.
Daraus folgt: **die Erkennung haengt nicht davon ab, dass VBUS wirklich weg war** — sonst
wuerden diese Tests nirgends bestehen.

Fuer die konkrete Frage „reicht es bei einem self-powered Geraet" bedeutet das: der
Waveshare-Aufbau steht nicht schlechter da als Espressifs Referenzaufbau. Die USV haelt ihren
D+-Pull-Up, weil VBUS oben bleibt; der Core meldet den Disconnect aus eigener Logik und beim
Wiedereinschalten `PRTCONNDET` aus derselben Pull-Up-Erkennung.

### 3.2 Was die Quelle **nicht** hergibt — unbelegt

Der Quelltext sagt nirgends, **warum** `DISCONNINT` beim Loeschen von `PRTPWR` feuert. Der
einzige direkte Satz dazu ist ein Kommentar von Espressif
(`<idf>/usb/hcd_dwc.c:1233`: „If a device is currently connected, this should trigger a
disconnect event"). Das DWC-OTG-Databook liegt in diesem Baum nicht vor. Ebenso unbelegt
bleibt, ob `PRTCONNDET` beim Wiedereinschalten sicher feuert, wenn der D+-Pull-Up des Geraets
**durchgehend** aktiv war (bei Espressifs Tests ist er das auch, aber das ist ein Indiz, kein
Beweis fuer diese USV).

### 3.3 Der eigentliche Haken — und er ist keiner der genannten

Die Massnahme bildet die **Host-Haelfte** des Neusteckens nach, nicht die Geraete-Haelfte.
Beim Ziehen des Kabels von Hand verliert die USV ihr VBUS am USB-B-Port; ein self-powered
Geraet nutzt genau dieses Signal, um seinen USB-Stack zurueckzusetzen und den Pull-Up
abzuschalten. Der Firmware-Zyklus tut das nicht — und ein `App.safe_reboot()` ebenso wenig,
denn auch der ESP-Neustart laesst `POE 5V` und damit `USB VCC` stehen.

Daraus folgt eine klare Diagnose-Regel:
- Hat in der Vergangenheit ein **blosser Geraeteneustart** die USB-Verbindung
  wiederhergestellt, liegt der Fehler host-seitig, und der Port-Power-Zyklus sollte ihn
  ebenso beheben — schneller und ohne Neustart.
- War **nur das Umstecken des Kabels** wirksam, liegt der Fehler geraeteseitig, und weder
  der Port-Power-Zyklus noch ein Reboot koennen ihn beheben. Dann bliebe nur eine
  schaltbare VBUS-Leitung in Hardware.

`ARBEITSSTAND.md:452-455` haelt fest, dass die Ursache des USB-Ausfalls **nicht ermittelt**
ist und der Mensch ihn „durch Neustecken beheben musste". Welche der beiden Regeln greift,
ist damit heute offen.

---

## 4. Die Alternative: `usb_host_uninstall()` + `usb_host_install()` zur Laufzeit?

**Strikt schlechter.** Uninstall verlangt **alles**, was der Port-Power-Zyklus verlangt,
**und zusaetzlich** die Abmeldung des Clients — und jede Zwischenstufe ist ein `abort()`:

| Stufe | Vorbedingung | Verhalten bei Verletzung | Beleg |
|---|---|---|---|
| `usb_host_uninstall()` | `process_pending_flags == 0`, `lib_event_flags == 0`, `flags.val == 0` (heisst: `num_clients == 0`) | `ESP_ERR_INVALID_STATE` (sauber) | `<idf>/usb/usb_host.c:617-624` |
| `hub_root_stop()` | — | `assert(ret == ESP_OK)` → **Panik** | `<idf>/usb/hub.c:666` |
| `hub_uninstall()` | `root_port_state == NOT_POWERED` | `ESP_ERROR_CHECK` → **Panik** | `<idf>/usb/hub.c:618`, Aufruf `usb_host.c:645` |
| `hcd_port_deinit()` | `num_pipes_idle == 0 && num_pipes_queued == 0`, `state ∈ {NOT_POWERED, RECOVERY}` | `ESP_ERROR_CHECK` → **Panik** | `<idf>/usb/hcd_dwc.c:1437-1441`, Aufruf `hub.c:628` |

Der eingereihte EP0-Transfer haelt die EP0-Pipe am Leben; die Pipe wird erst beim Freigeben
des Geraeteobjekts abgebaut. Also muss **derselbe** Disconnect-/Close-/Free-Zyklus vorher
komplett durchgelaufen sein — den man aber gerade nur ueber den Port-Power-Zyklus (oder
echtes Abziehen) ausloesen kann. Uninstall ist damit kein Ersatz, sondern ein **Nachfolger**
mit mehr Panik-Pfaden. Dazu kaeme `usb_del_phy()` / `usb_new_phy()` (`usb_host.c:649-651`,
`:487-500`) und die Neuanlage beider Tasks.

Der aktuelle Code hat diesen Weg uebrigens schon eingebaut: `usb_tasks_running_ = false` →
`usb_host_uninstall()` in `usb_lib_task` (`transport_esp32.cpp:947-949`). Er scheitert an
denselben Vorbedingungen.

**Was bleibt, wenn beides nicht traegt:**
1. `App.safe_reboot()` — die heutige Handbehebung, in Software. Kostet ~15 s Datenluecke,
   raeumt aber alles ausser VBUS auf.
2. Hardware: eine schaltbare VBUS-Leitung (Lastschalter oder Low-Side-FET zwischen `POE 5V`
   und `USB VCC`, angesteuert von einem freien GPIO). Nur damit laesst sich das Neustecken
   vollstaendig nachbilden. Der `otg_io_conf.drvvbus_io_num`-Pfad
   (`<idf>/usb/usb_phy.c:129`) waere dann sogar der saubere Weg, ihn direkt an `PRTPWR` zu
   koppeln — setzt aber `skip_phy_setup = true` und eine eigene PHY-Installation voraus.
3. Nichts tun und den Ausfall nur **sichtbar** machen (v4-Pruefung, NUT-Stale-Pfad).

---

## Sichere Abfolge — wie die Massnahme zu implementieren waere

Vorbemerkung: die Zustandsmaschine gehoert **komplett in `usb_lib_task`**
(`transport_esp32.cpp:894-951`). Jeder andere Task setzt nur ein Flag.

| # | Wo | Was | Warum genau so |
|---|---|---|---|
| 1 | beliebiger Task (Loop) | Ausfall erkennen: N aufeinanderfolgende Fehlschlaege von `hid_get_report()` **oder** kein erfolgreicher Poll seit T Sekunden. `recovery_requested_` (atomar) setzen, dann `usb_host_lib_unblock()` (`usb_host.h:215`). | Der Lib-Task haengt in `usb_host_lib_handle_events(portMAX_DELAY, ...)` (`transport_esp32.cpp:922`) und muss geweckt werden. |
| 2 | `usb_lib_task`, direkt nach Rueckkehr aus `handle_events()` | Nur weitermachen, wenn `stage == IDLE`. `usb_host_lib_info(&info)` abfragen; **abbrechen, wenn `info.num_devices != 1`**. | Verhindert Panik-Pfad 2 (`hub.c:435`). |
| 3 | `usb_lib_task` | `usb_host_lib_set_root_port_power(false)`; `stage = WAIT_GONE`; Frist von 2 s notieren. **Vorher nichts schliessen, nichts freigeben.** | Die Ereignisschleife hat gerade geleert, `event_pending` ist mit hoher Wahrscheinlichkeit 0 → Panik-Pfad 1 (`hub.c:666`) minimiert. Ein Close vorab traefe `usbh.c:1058`. |
| 4 | Stack, `usb_lib_task` | Laeuft von selbst: DISCONNINT → `hub.c:424` → `usbh_devs_remove()` → EPn halt/flush, EP0 flush+dequeue mit `NO_DEVICE`, dann DEV_GONE an den Client. | `usbh.c:914-918`, `:745-760` |
| 5 | `usb_client_task` | Bestehendes `handle_device_gone()` (`transport_esp32.cpp:864-893`) gibt Interface frei und schliesst das Geraet. **Ohne diesen Close kein Free, kein Recycle, kein Wiedereinschalten.** | `hcd_port_recover()`-Vorbedingungen, `hcd_dwc.c:1553-1555` |
| 6 | `usb_lib_task` | Auf `USB_HOST_LIB_EVENT_FLAGS_ALL_FREE` warten. **Heute wird das Flag verworfen** — `transport_esp32.cpp:941` wertet es nur aus, wenn `has_devices` gesetzt ist, und das passiert nur nach `NO_CLIENTS`. Diese Kopplung muss weg. | `ALL_FREE` feuert, sobald `num_device == 0`, unabhaengig von Clients (`usbh.c:607`, `:622-627`; `usb_host.c:347-353`). |
| 7 | `usb_lib_task` | Kommt `ALL_FREE` nicht innerhalb der Frist (2 s): **nicht** erneut Power-OFF, **nicht** uninstall — direkt `App.safe_reboot()`. | Das ist der leise Fehlausgang aus 2.5. |
| 8 | `usb_lib_task` | Nach `ALL_FREE`: `usb_host_lib_set_root_port_power(true)`. Bei `ESP_ERR_INVALID_STATE` in der naechsten Schleifenrunde erneut versuchen, hoechstens ~10 × 100 ms. | `_port_cmd_power_on()` verlangt `HCD_PORT_STATE_NOT_POWERED`; die Recovery laeuft im selben `handle_events()`-Durchlauf, aber die Reihenfolge ist nicht garantiert genug, um auf den Retry zu verzichten (`hcd_dwc.c:1213`, `hub.c:462-473`). |
| 9 | `usb_client_task` | Erwartet `USB_HOST_CLIENT_EVENT_NEW_DEV` → bestehendes `handle_new_device()` (`transport_esp32.cpp:774`) oeffnet und claimt neu. | `transport_esp32.cpp:759` |
| 10 | `usb_lib_task` | Kein `NEW_DEV` innerhalb ~10 s → `App.safe_reboot()`. `stage = IDLE` erst nach erfolgreichem Claim. | |
| 11 | uebergreifend | Hoechstens **ein** Zyklus je 10 Minuten, Zaehler als Entity veroeffentlichen (analog zu den Entities aus `bd16ddd`). | Verhindert Dauerschleifen und macht die Massnahme im NUT-/ESPHome-Bild sichtbar. |

**Was danach zu pruefen ist (Logzeilen, die die Firmware schon ausgibt):**
- `[I][ups_hid.esp32_usb]: USB device disconnected` (`transport_esp32.cpp:764`) innerhalb 2 s
  nach dem Power-OFF → Beweis, dass DISCONNINT feuert.
- `[I][ups_hid.esp32_usb]: New USB device detected: address=N`
  (`transport_esp32.cpp:759`) innerhalb ~3 s nach dem Power-ON → Beweis fuer
  PRTCONNDET und Neu-Enumeration.
- `[I][ups_hid.eaton_hid]: Eaton HID protocol detected via report 0x06` und danach ein
  frischer `ups.load` → Beweis, dass die USV wieder antwortet.
- Kein `Fault`/`Guru`-Eintrag in `esp32.crash` beim naechsten Boot.

**Zusaetzlich zu beheben, sonst macht die Massnahme es schlimmer:** `hid_get_report()`
(`transport_esp32.cpp:138-141`) liest `device_.dev_hdl` **ohne** `device_mutex_`, waehrend
`handle_device_gone()` (`transport_esp32.cpp:867`, `:883`) es unter der Sperre nullt. Heute ist
das ein seltenes Rennen; mit einem automatischen Recovery-Zyklus wird es zum Regelfall.

---

## Restrisiken

| # | Risiko | Wirkung | Belegstelle | Restwahrscheinlichkeit nach der Abfolge |
|---|---|---|---|---|
| R1 | Ein Port-Ereignis trifft genau zwischen `handle_events()`-Rueckkehr und `hcd_port_command()` ein → `event_pending == 1` → `assert(ret == ESP_OK)` | **Panik-Reboot** | `hcd_dwc.c:1457`, `hub.c:666`, Asserts scharf laut `sdkconfig...:604,609` | klein, nicht null. Im Ausfallzustand laeuft kein Verkehr, also entstehen kaum Port-Ereignisse. Nicht vollstaendig ausschliessbar. |
| R2 | Power-OFF ohne enumeriertes Geraet → `dev_tree_node_dev_gone()` = `ESP_ERR_NOT_FOUND` → `ESP_ERROR_CHECK` | **Panik-Reboot** | `hub.c:250-253`, `hub.c:435` | durch die `num_devices == 1`-Pruefung (Schritt 2) und „nie zweimal" praktisch ausgeschlossen |
| R3 | DISCONNINT feuert auf dieser Hardware **nicht** → kein Ereignis, keine Aufraeumung; das alte Geraeteobjekt samt EP0-Pipe und eingereihtem URB bleibt liegen; ein spaeterer Close trifft `usbh.c:1058` | zunaechst stiller Stillstand, spaeter Panik | `hcd_dwc.c:1233` ist ein Kommentar, kein Datenblattbeleg | unbekannt. Genau dafuer ist Schritt 7 da: kein `ALL_FREE` in 2 s → `safe_reboot()` statt Wiedereinschalten. |
| R4 | Fehler liegt geraeteseitig (USB-Stack der USV haengt). Der Zyklus laesst VBUS oben, die USV setzt sich nicht zurueck, die Neu-Enumeration liefert dasselbe stumme Geraet | Massnahme wirkungslos, Recovery-Schleife bis zum Reboot | `usb_phy.c:129-131`, `usb_phy.c:168-172`, `docs/hardware-esp32s3-eth-usb.md` („VBUS") | offen; nur am Geraet zu klaeren (siehe unten) |
| R5 | Client-Task schliesst nicht (haengt in `device_mutex_` oder in einem blockierten Aufruf) → kein Free, kein Recycle, Port bleibt stromlos | stiller Totalausfall bis zum Reboot | `hcd_dwc.c:1553-1555`, `transport_esp32.cpp:864-893` | durch Frist + `safe_reboot()` (Schritt 7) abgefangen |
| R6 | Rennen zwischen Loop-Task in `hid_get_report()` und dem Nullen von `device_.dev_hdl` im Client-Task | Zugriff auf ein freigegebenes Handle | `transport_esp32.cpp:138-141` vs. `:883` | muss vor der Massnahme behoben werden, sonst steigt es von „selten" auf „bei jedem Zyklus" |
| R7 | Power-ON bleibt haengen, weil `_port_cmd_power_on()` `ESP_ERR_INVALID_STATE` liefert und nicht wiederholt wird | Port dauerhaft stromlos, kein Absturz, kein Log | `hcd_dwc.c:1213`, `hub.c:640-647` | durch den Retry in Schritt 8 abgefangen |

---

## Was nur am Geraet zu klaeren ist

### M1 — Feuert der Disconnect ueberhaupt? (entscheidet ueber R3)

**Messung, ohne Ausfall, mit gesunder Verbindung.** Einen manuellen Ausloeser bauen (analog
zum Neustart-Knopf aus Commit `bd16ddd`), der aus dem `usb_lib_task` genau Schritt 3 der
Abfolge ausfuehrt und danach anhaelt. Mitschneiden mit
`./build.sh logs eaton-ellipse-eco.yaml`.

- **Erwartet, wenn die Analyse stimmt:** innerhalb 2 s
  `[I][ups_hid.esp32_usb]: USB device disconnected`, danach `All devices freed`.
- **Wenn nichts kommt:** DISCONNINT feuert auf dieser Hardware nicht → die Massnahme
  **traegt nicht**, Schritt 7 muss zwingend greifen, und die Empfehlung reduziert sich auf
  `safe_reboot()`.

### M2 — Kommt das Geraet zurueck? (entscheidet ueber die Wirksamkeit)

Direkt im Anschluss an M1 den Power-ON ausloesen.
- **Erwartet:** `New USB device detected: address=N` innerhalb ~3 s, danach
  `Eaton HID protocol detected via report 0x06 (6 bytes)` und ein frischer `ups.load` ueber
  `tools/nut-vars.py`.
- **Wenn nicht:** `PRTCONNDET` feuert bei durchgaengig aktivem D+-Pull-Up nicht — dann hilft
  nur ein echter VBUS-Abfall.

### M3 — Faellt VBUS wirklich nicht? (bestaetigt 3.1 und schaerft R4)

USB-C-Power-Meter in die Strecke, wie in `docs/hardware-esp32s3-eth-usb.md` beschrieben (PoE
allein, kein USB-Kabel zum PC). Spannung und Strom ablesen **vor**, **waehrend** und **nach**
M1/M2.
- **Erwartet nach Quelltextlage:** 4,75–5,25 V durchgehend unveraendert, Strom unveraendert —
  `PRTPWR` ist ohne `otg_io_conf` ein reines Registerbit (`usb_host.c:494`,
  `usb_phy.c:129-131`).
- **Faellt die Spannung doch:** dann schaltet das Board VBUS wider Erwarten mit, die USV wird
  mit zurueckgesetzt, und R4 entfaellt — die Massnahme bildet das Neustecken dann
  vollstaendig nach.

### M4 — Die eigentliche Frage, nur im Fehlerfall beantwortbar

Erst wenn der Ausfall das naechste Mal auftritt, laesst sich sagen, ob der Zyklus ihn
behebt. Vor dem Auszug des Zyklus dokumentieren: `ups.status`, letzte erfolgreiche
Pollzeit, Verbindungsgrund aus `get_connection_reason()`. Danach dieselben Werte erneut.
Der Vergleich entscheidet zwischen host-seitigem und geraeteseitigem Fehler und damit
zwischen 3.3-Regel 1 und Regel 2.

**Reihenfolge:** M3 laeuft waehrend M1/M2 mit. M1+M2 zusammen sind ein einziger
Gerätedurchgang von wenigen Minuten und sollten **vor** jeder Automatik erfolgen — ein
Recovery-Zyklus, der ins Leere laeuft, ist schlimmer als keiner.
