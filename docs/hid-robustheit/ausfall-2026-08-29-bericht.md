# Ausfallbericht: die 65-Minuten-Blockade vom 2026-08-29

Stand 2026-08-29. Dieses Dokument ist nach D-03 (`02-CONTEXT.md`) die **einzige** Stelle, die
den Ausfall vom 2026-08-29 analysiert.

Form wie `docs/hid-robustheit/ausfall-2026-08-25-bericht.md`: Prosa mit Codeverweisen
`datei.cpp:Zeile`, jede Aussage mit Belegstatus *gemessen* (aus dem Mitschnitt),
*belegt* (Codeinspektion oder Betriebshistorie) oder *abgeleitet* (Vermutung, nicht am
Gerät nachgewiesen).

Alle Zeitangaben sind Recorder-Zeit (Hostkiste). Die Geräte-Logzeilen laufen live über
`/events` durch und liegen im Millisekundenbereich daneben; wo es auf Gerätezeit ankommt,
steht es ausdrücklich dabei.

Rohdaten: `~/.local/state/eaton-ausfall/ausfall-dauerlauf.log` (Dauermitschnitt D-15.3,
Abdeckung 2026-08-26T15:02:32 bis mindestens 2026-08-29T08:00). Der Codestand des
laufenden Geräts ist mit dem Arbeitsstand in `esphome-components/`, Branch
`fix/hid-robustheit`, **zeilengleich**: die Zeilennummern der Logzeilen
(`ups_hid:1336`, `ups_hid.esp32_usb:459`, `ups_hid.esp32_usb:1327`) treffen im Arbeitsbaum
exakt auf die erzeugenden Anweisungen (*belegt*, Gegenprobe an drei unabhängigen Stellen).

Die beiden tragenden Codebehauptungen dieses Berichts — der selbstsperrende Torwächter vor
Stufe 1 (§ 3) und das Ausbleiben jeder Invalidierung der Nutzdaten-Entities (§ 8.2) — sind
am 2026-08-29 von einer zweiten, unabhängigen Instanz gegen den Quelltext nachgeprüft und
**beide bestätigt** worden. Die Nachprüfung hat mehrere Zeilenverweise um ein bis zwei
Zeilen korrigiert (hier eingearbeitet) und zwei Formulierungen als absoluter beanstandet,
als der Beleg trägt; beide sind jetzt qualifiziert (§ 3.2). An den Befunden selbst ändert
das nichts.

---

## 1 Hergang

Der Anwender hat am 2026-08-29 um 04:08:54 die USV-Entities in Home Assistant kurz als
`unavailable` gesehen, um 04:08:59 waren sie wieder da — ein Aussetzer von rund fünf
Sekunden (*gemessen*, Anwenderbeobachtung).

Das ist nicht der Ausfall. Der sichtbare Aussetzer ist die **Bootzeit** eines
Selbstneustarts. Davor liegen **65 Minuten und 17 Sekunden ohne einen einzigen gültigen
Lesezyklus** (*gemessen*, `age=3917s` im Neustart-Dump um 04:08:53.696).

| Zeit (2026-08-29) | Ereignis | Beleg |
|---|---|---|
| 03:03:33.881 | Feature Report 0x10 wird eingereiht — und kehrt nie zurück | `ups_hid.esp32_usb:379` |
| 03:03:36.202 | Aufrufer läuft in den Timeout (2,32 s) | `ups_hid.esp32_usb:459` |
| 03:03:36.221 | **letzter erfolgreicher Lesezyklus** (0x01 lag vor, gilt als Erfolg) | `ups_hid.eaton_hid:428` |
| 03:03:46.217 | erster gescheiterter Zyklus, `rd=1` | `ups_hid.eaton_hid:420` |
| 03:04:13.695 | erste Meldung „Erholung Stufe 1 verschoben", N=4 | `ups_hid:1336` |
| 03:05:03.700 | Stufe 2, Anlauf 1 → 03:05:23.757 erfolglos | `ups_hid:1539`, `esp32_usb:1327` |
| 03:07:03.700 | Stufe 2, Anlauf 2 → 03:07:23.770 erfolglos | dito |
| 03:07:43.699 | **Stufe 4 aufgegeben**: „drei automatische Neustarts in den letzten 24 h" | `ups_hid:1104` |
| 03:17:43 … 03:59:43 | Stufe 2, Anläufe 3 bis 7 — alle erfolglos, alle im 10-Minuten-Takt | `ups_hid:1539` |
| 04:08:53.681 | „das 24-h-Fenster ist abgelaufen, das Neustart-Budget fängt von vorn an" | `ups_hid:863` |
| 04:08:53.693 | Stufe 4 läuft an — **12 ms später** | `ups_hid:1539` |
| 04:08:53.772 | `Rebooting safely`, `Storing reboot source: ups_hid` | `app:271`, `debug:058` |
| 04:09:12 | Gerät wieder oben (`uptime: 18`), sofort Vollbetrieb | Ping |

Ausgang: Selbstheilung, aber erst nach 65 Minuten und ausschließlich über Stufe 4.

Über die gesamten 65 Minuten galt das Gerät als verbunden und das Protokoll als erkannt:
`conn=1 proto=1 dev=1`, `USB Devices: 1`, `Connected (VID 0x0463, PID 0xFFFF)`
(*gemessen*, durchgehend). Die USB-Enumeration stand; ausschließlich die
HID-Control-Transfers liefen in Timeouts.

Dass in diesen 65 Minuten **kein einziger** Lesezyklus geglückt ist, ist doppelt belegt
(*gemessen*): die Entity `Sekunden seit letztem Lesezyklus` steigt über 404 Stichproben
streng monoton von 7 auf 3917 und fällt kein einziges Mal zurück; und im gesamten Fenster
steht genau **eine** Erfolgsmarke im Log — die des letzten Zyklus um 03:03:36.221.

---

## 2 Die Leitfrage: warum erst 65 Minuten?

Nicht „warum kam der Neustart", sondern „warum ließ er 65 Minuten auf sich warten".

Die Erholungsleiter hat vier Stufen. Der Neustart-Dump um 04:08:53.696 zählt auf, was in
diesen 65 Minuten tatsächlich gelaufen ist (*gemessen*, `ups_hid:1172`):

```
Anlaeufe je Stufe seit dem letzten Erfolg: 1=0 2=7 3=0 (insgesamt 0/7/0)
```

**Stufe 1: null Anläufe. Stufe 3: null Anläufe. Stufe 2: sieben Anläufe, allesamt
wirkungslos.** Es gab in diesen 65 Minuten keine einzige Maßnahme, die den Bus auch nur
angefasst hätte.

Die Antwort ist nicht eine Ursache, sondern eine Kette aus vier, von denen jede für sich
allein harmlos wäre:

1. Stufe 1 hängt an einem Torwächter, der auf dieser Hardware per Software nicht wieder
   aufgeht — nur ein Neustart oder ein Umstecken von Hand öffnet ihn (§ 3).
2. Stufe 2 hängt am **selben** Torwächter und ist damit ein reiner Leerlauf (§ 4).
3. Stufe 3 — die einzige Stufe, die diesen Torwächter öffnen könnte — ist auf dieser
   Hardware nicht gebaut (§ 5).
4. Stufe 4 war durch ein 24-Stunden-Fenster gesperrt, das in Wanduhrzeit gerechnet seit
   über 60 Stunden hätte abgelaufen sein müssen und trotzdem noch zu war (§ 6).

Die Eskalationskette 1→2→3→4 ist auf dieser Hardware faktisch 1→2→4, und mit gesperrter
Stufe 1 bleibt 2→4. Da Stufe 2 nachweislich nichts tut, bleibt **allein Stufe 4** — und die
war gesperrt. Deshalb 65 Minuten. *Belegt.*

---

## 3 Ursache 1: der Schwebe-Torwächter vor Stufe 1 ist selbstsperrend

### 3.1 Der Befund im Mitschnitt

Über die 65 Minuten steht 367-mal dieselbe Zeile (*gemessen*):

```
[D][ups_hid:1336]: Erholung Stufe 1 verschoben: N Control-Transfer(s) noch in der Schwebe
```

N läuft von 4 (03:04:13.695) auf 371 (04:08:53.677) und ist über alle 367 Stichproben
**streng monoton steigend — kein einziger Rückgang** (*gemessen*, maschinell geprüft). N
folgt dem Lesefehlerzähler exakt als `rd+1`; Gegenprobe um 03:28:13: `rd=138`, N=139.

Die einzige Stufe von +2 statt +1 (03:28:53 N=140 → 03:29:13 N=142) ist ein
**Recorder-Artefakt**, kein Geräteereignis: der Recorder war um 03:29:03 gerade in seiner
planmäßigen 5-Minuten-Neuverbindung, die Logzeile jenes Polls ist ihm entgangen. Die
Entity `USB State` belegt für denselben Zeitraum lückenlos `rd=139 → 140 → 141`
(*gemessen*).

Unabhängig davon bestätigt eine **zweite** Logstelle dieselbe Monotonie
(`ups_hid.esp32_usb:1327`, *gemessen*): 9, 18, 79, 139, 199, 259, 319 schwebende Transfers
bei den sieben Stufe-2-Abbrüchen.

### 3.2 Der Mechanismus im Code

Der Torwächter steht in `ups_hid.cpp:1334-1337`:

```cpp
const int inflight = transport_->inflight_control();
if (inflight != 0) {
  ESP_LOGD(TAG, "Erholung Stufe 1 verschoben: %d Control-Transfer(s) noch in der Schwebe", inflight);
  return;
}
```

Ein bloßes `return`. Keine Frist, kein Zähler, kein Ausweg. Und es bleibt nicht bei dieser
einen Sperre: `redetect_protocol_slice()` prüft dieselbe Bedingung noch einmal und bricht
einen bereits **laufenden** Durchgang ab (`ups_hid.cpp:1391-1400`). Stufe 1 ist damit am
Eintritt *und* an der Fortsetzung blockiert.

Der Zähler `inflight_control_` (`transport_esp32.h:149`) wird an genau **drei** Stellen
erhöht und an genau **einer** verringert (*belegt*, vollständige Auswertung aller
Vorkommen in `transport_esp32.cpp` und `.h`):

- **Erhöht** im Konstruktor von `ControlTransferReservation`
  (`transport_esp32.cpp:72-74`), angelegt zu Beginn von `hid_get_report()` (`:337`),
  `hid_set_report()` (`:483`) und `get_string_descriptor()` (`:597`).
- **Verringert** im Completion-Callback `control_transfer_done()`
  (`transport_esp32.cpp:150-152`) — oder, falls es gar nicht zum Submit kam, durch den
  Destruktor der Reservierung (`:77-81`).

Entscheidend ist `reservation.commit()` unmittelbar nach dem geglückten Submit
(`transport_esp32.cpp:438`, `:562`, `:670` — je einmal in den drei Control-Pfaden). Ab
dieser Zeile gibt die Reservierung ihren Anspruch auf; der Destruktor zählt **nicht mehr**
herunter. Von da an kann den Zähler nur noch der Callback senken.

Und der Timeout-Pfad des Aufrufers (`transport_esp32.cpp:459-462`) lautet vollständig:

```cpp
} else {
    ESP_LOGW(ESP32_USB_TAG, "HID GET_REPORT timeout");
    ret = ESP_ERR_TIMEOUT;
    // Der Transfer bleibt eingereiht. Nicht auf data_buffer zugreifen und
    // nichts freigeben -- das erledigt der Callback ueber den Refcount.
}
```

Kein Abbruch, kein `usb_host_endpoint_halt/_flush/_clear`, keine Stornierung. Eine Suche
über den gesamten Transport nach `usb_host_endpoint_halt|_flush|_clear|transfer_cancel`
findet **null** Aufrufstellen; die einzige Erwähnung ist ein Kommentar
(`transport_esp32.cpp:1394`, *belegt*). Der Transfer bleibt beim Host-Stack eingereiht.
Bleibt der Bus verkeilt, läuft der Callback **nie** — und der Zähler kehrt nicht auf 0
zurück. Es existiert im gesamten Transport **keine** Stelle, die `inflight_control_`
zurücksetzt: kein `= 0`, kein `.store(0)`, kein Fehlerpfad, nichts beim Schließen des
Geräts, beim Neu-Öffnen oder in `deinitialize()` (*belegt*). Der Initialisierer `{0}`
(`transport_esp32.h:149`) greift nur bei einem **neu gebauten** `Esp32UsbTransport`, und
gebaut wird genau einer: `initialize_transport()` (`ups_hid.cpp:1881-1899`) hat eine
einzige Aufrufstelle, `setup()` (`ups_hid.cpp:50`); das einzige weitere
`transport_.reset()` steht in `cleanup()` (`ups_hid.cpp:2623-2626`), und `cleanup()` hat im
ganzen Projekt keinen Aufrufer — nur die Deklaration (`ups_hid.h:787`) und die Definition.
Der Code schreibt es selbst hin (`ups_hid.cpp:2104`).

Damit ist die Vorbedingung `inflight == 0` nach dem ersten dauerhaft hängenden Transfer
unerfüllbar. Beim Wachstum ist allerdings eine Genauigkeit nötig: der Zähler steigt
**nicht** bei jedem Fehlversuch, sondern nur bei denen, deren Submit `ESP_OK` lieferte und
die danach nie fertig wurden. Alle frühen Rückkehrpfade *vor* dem Submit rollen die
Reservierung korrekt zurück — fehlendes `dev_hdl` (`transport_esp32.cpp:349-354`), die
Eaton-Sperrliste (`:365-377`), eine fehlgeschlagene Allokation (`:399`) und ein
gescheitertes Submit (`:464-470`). Im gemessenen Verlauf traf beides zusammen, deshalb dort
sauber `rd+1`.

Zwei Ausgänge bleiben, und beide sind teuer:

- **Stufe 4 bleibt erreichbar.** Ein Neustart setzt den Zähler mit dem Chip zurück, und der
  Stufe-4-Auslöser `by_age` (`ups_hid.cpp:1029-1030`) hängt allein an `cycles_since_read_`
  und an der verstrichenen Zeit, **nicht** am Schwebe-Zähler. Die Leiter kommt also
  heraus — zum Preis eines Neustarts und vorbehaltlich des NVS-Budgets (§ 6) und der
  LB-Sperre (`ups_hid.cpp:1082`). Genau so ist dieser Fall auch ausgegangen.
- **Ein echtes Abmelden des Geräts** würde ihn ebenfalls senken: `handle_device_gone()`
  (`transport_esp32.cpp:1208`) läuft bei `DEV_GONE`, der Stack schließt die eingereihten
  Transfer mit `NO_DEVICE` ab, und der Callback zählt herunter. Auf dieser Hardware ist das
  ohne physisches Umstecken nicht auslösbar (M1, § 5).

Die genaue Fassung lautet deshalb: **auf dieser Hardware, per Software, bei weiterhin
angemeldetem Gerät gibt es keinen Weg, der den Zähler zurücksetzt** — die einzigen Ausgänge
sind ein Neustart oder ein Umstecken von Hand. Stufe 1 ist nicht langsam, sie ist bis zu
einem dieser beiden Ereignisse tot.
**Die Hypothese des Selbstblockierens ist damit bestätigt.**

### 3.3 Das war bekannt — an der falschen Stelle

Bemerkenswert: genau dieser Mechanismus steht bereits im Code beschrieben, in der
Begründung von `STAGE2_INFLIGHT_WAIT_MS` (`constants_ups.h:76-78`):

> Ohne Frist wäre die Stufe nicht bloß langsam, sondern tot: heruntergezählt wird
> `inflight_control_` ausschließlich vom Completion-Callback, und genau der bleibt bei
> einem hängenden EP0-Transfer aus.

Für **Stufe 2** wurde daraus eine 20-Sekunden-Frist gebaut (`STAGE2_INFLIGHT_WAIT_MS`,
`constants_ups.h:79`). Für **Stufe 1** nicht. Der Torwächter in `ups_hid.cpp:1334-1337` hat
dieselbe Falle und keine Frist. *Belegt.*

Für die Frage, was ein Test oder eine Zusicherung hier hätte finden müssen, ist genau das
der Punkt: der Mechanismus musste nicht erst entdeckt werden, er stand bereits im Repo
beschrieben — als Begründung einer Frist, die nur eine der beiden betroffenen Stufen
bekommen hat. Was fehlt, ist nicht die Erkenntnis, sondern eine geprüfte Invariante der
Form „jede Erholungsstufe, die auf eine Transportbedingung wartet, hat eine Frist". Diese
Invariante ist bei Stufe 2 eingehalten und bei Stufe 1 verletzt; ein Test darauf hätte U1
gefunden, ohne dass es dafür einen Ausfall gebraucht hätte.

---

## 4 Ursache 2: Stufe 2 ist am selben Zähler ein Leerlauf

Stufe 2 lief siebenmal (*gemessen*) — und hat das Gerät **kein einziges Mal angefasst**.

Jeder Anlauf endet nach 20 Sekunden mit derselben Zeile
(`transport_esp32.cpp:1327`, *gemessen*, 7×):

```
[W][ups_hid.esp32_usb:1327]: Erholungsstufe 2 aufgegeben: N Control-Transfer(s) auch nach
20000 ms noch in der Schwebe -- Schliessen waere ein sicherer Absturz
```

Der Code (`transport_esp32.cpp:1314-1333`) prüft vor dem Schließen `inflight_control_`,
wartet höchstens `STAGE2_INFLIGHT_WAIT_MS` = 20 000 ms (`constants_ups.h:79`) und kehrt
dann mit `BLOCKED_INFLIGHT` zurück — **vor** `release_and_close_device_locked()`. Das ist
sachlich richtig: `usbh_dev_close()` prüft beim Übergang auf `open_count == 0`
`assert(num_ctrl_xfers_inflight == 0)` (usbh.c:1058), und die Asserts sind auf diesem Build
scharf. Ein Schließen wäre ein sicherer Absturz.

Gegenprobe im Mitschnitt: im gesamten 65-Minuten-Fenster steht **keine einzige** Zeile über
ein geschlossenes Gerät, ein freigegebenes Interface oder ein „neu geöffnet"
(*gemessen*, 0 Treffer). Die sieben Anläufe waren sieben Leerläufe zu je 30 Sekunden.

Stufe 2 meldet das auch ehrlich (`ups_hid.cpp:631`, *gemessen*, 7×):

```
[W][ups_hid:631]: Erholung Stufe 2 kommt nicht zum Zug: ein Control-Transfer haengt
dauerhaft -- das loest erst Stufe 3
```

Der Entwurf verweist an dieser Stelle also selbst auf Stufe 3 — die es nicht gibt (§ 5).

### 4.1 Die Taktung stimmt mit dem Regelwerk überein

Sieben Anläufe über 65 Minuten legen einen Abstand um 9–10 Minuten nahe. Das rechnet sich
gegen `RECOVERY_POLICY` (`ups_hid.h:134-140`) exakt auf. Für `REOPEN_DEVICE` gilt
`{cooldown_ms = 90000, max_attempts = 2, backoff_ms = 600000}` (`ups_hid.h:137`), und
`recovery_stage_due()` (`ups_hid.cpp:1508-1521`) wählt:

```cpp
const uint32_t wait = state.attempts >= policy.max_attempts ? policy.backoff_ms : policy.cooldown_ms;
```

Der Zeitstempel wird zweimal gesetzt — bei `recovery_stage_begin()` (`ups_hid.cpp:1533`)
**und** bei `recovery_stage_end()` (`ups_hid.cpp:1557`). Maßgeblich ist das Ende. Da jeder
Anlauf 30 s bis zum Abbruch braucht, ergibt sich (*gemessen* gegen *belegt*):

| Anlauf | Beginn | Ende | Wartezeit | nächster fällig | tatsächlich |
|---|---|---|---|---|---|
| 1 | 03:05:03 | 03:05:33 | 90 s (cooldown) | 03:07:03 | **03:07:03** ✓ |
| 2 | 03:07:03 | 03:07:33 | 600 s (backoff) | 03:17:33 | **03:17:43** ✓ |
| 3 | 03:17:43 | 03:18:13 | 600 s | 03:28:13 | **03:28:13** ✓ |
| 4 | 03:28:13 | 03:28:43 | 600 s | 03:38:43 | **03:38:43** ✓ |
| 5 | 03:38:43 | 03:39:13 | 600 s | 03:49:13 | **03:49:13** ✓ |
| 6 | 03:49:13 | 03:49:43 | 600 s | 03:59:43 | **03:59:43** ✓ |
| 7 | 03:59:43 | 04:00:13 | 600 s | 04:10:13 | vom Neustart überholt |

Die Abweichungen sind die 10-Sekunden-Körnung des Polls. Die „9–10 Minuten" sind also
`backoff_ms` = 600 000 ms, nicht `cooldown_ms`: nach zwei erfolglosen Anläufen tritt die
Stufe planmäßig in den Backoff — damit die nächste Stufe zum Zug kommt. Nur kam keine
nächste Stufe. *Belegt.*

---

## 5 Ursache 3: Stufe 3 ist auf dieser Hardware nicht gebaut

Stufe 3 lief null-mal, weil sie im Binärcode nicht existiert. Der Compile-Schalter steht in
`ups_hid.h:82-84` auf 0:

```cpp
#ifndef UPS_HID_ENABLE_PORT_POWER_CYCLE
#define UPS_HID_ENABLE_PORT_POWER_CYCLE 0
#endif
```

Begründung im Code (`ups_hid.h:71-81`): Messung M1 hat bewiesen, dass der USB-Root-Port auf
dem Waveshare ESP32-S3-ETH nicht stromlos schaltbar ist — VBUS bleibt konstant bei 4,8 V
(`docs/hid-robustheit/pruefung-v3-portpower.md`). Die Stufe ist nicht „deaktiviert",
sondern nicht baubar, weil wirkungslos (D-01, D-03). In der YAML gibt es keinen
überschreibenden Build-Flag (*belegt*, geprüft).

Der Aufruf `maybe_start_port_power_cycle()` steht hinter demselben Guard
(`ups_hid.cpp:506-508`); die Stufe wird im laufenden Betrieb nie erreicht.

**Das ist der Kern des Problems, und er steht im Code ausgeschrieben** (`ups_hid.cpp:677-682`):

> Genau dafür gibt es diese Stufe: der Port-Zyklus ist der **einzige öffentliche Weg**,
> einen eingereihten EP0-Transfer wieder loszuwerden (`usb_host_endpoint_halt/_flush/_clear`
> lehnen Adresse 0 ab, usbh.c:197-207).

Die einzige *Erholungsmaßnahme*, die den Schwebe-Zähler senken könnte, ist auf dieser
Hardware nicht baubar. Damit ist der Zähler auf diesem Gerät per Software **nicht mehr auf
0 zu bringen** — es bleiben nur ein Neustart oder ein Umstecken von Hand (§ 3.2). Die
Stufen 1 und 2 warten also beide auf eine Bedingung, die auf dieser Hardware im laufenden
Betrieb nur Stufe 4 herstellen kann. *Belegt.*

---

## 6 Ursache 4: ein 24-Stunden-Fenster, das nicht vergeht

### 6.1 Der Befund

Um 03:07:43.699, also 4 Minuten nach Beginn der Fehlerserie, war Stufe 4 startbereit und
wurde abgelehnt (*gemessen*, `ups_hid:1104`):

```
[E][ups_hid:1104]: Erholung Stufe 4 aufgegeben (Stufe 2 erschoepft, kein Lesezyklus):
drei automatische Neustarts in den letzten 24 h -- ab hier hilft nur noch ein Eingriff
von Hand (Neustart-Knopf oder Umstecken)
```

Das ist Grenze 2 aus `reboot_budget_allows()` (`ups_hid.cpp:894-897`):
`window_count >= REBOOT_MAX_PER_WINDOW` (= 3, `constants_ups.h:151`).

61 Minuten später fiel die Sperre, und zwar in dem Augenblick, in dem das Fenster ablief
(*gemessen*):

- 04:08:53.681 — `Erholung Stufe 4: das 24-h-Fenster ist abgelaufen, das Neustart-Budget faengt von vorn an (3 Neustarts im abgelaufenen Fenster)` (`ups_hid:863`)
- 04:08:53.693 — `Erholung Stufe 4 laeuft an` (`ups_hid:1539`) — **12 Millisekunden später**

Damit ist bewiesen: Stufe 4 war die vollen 61 Minuten ab 03:07:43 allein durch dieses
Fenster gesperrt, und ausschließlich sein Ablauf hat sie freigegeben. Der Ausfall endete
nicht, weil die Erholung gegriffen hätte, sondern weil eine Uhr abgelaufen ist. *Belegt.*

### 6.2 Warum das Fenster 24 Stunden hieß und über 60 Stunden dauerte

Hier liegt der eigentlich beunruhigende Teil. Das Fenster misst **nicht** Wanduhrzeit,
sondern aufsummierte Gerätelaufzeit (`reboot_window_elapsed_ms()`, `ups_hid.cpp:849-873`):

```cpp
const uint32_t seit_basis = millis() - reboot_window_base_ms_;
```

`reboot_window_base_ms_` wird beim Laden des Budgets auf 0 gesetzt (`ups_hid.cpp:1215`),
`seit_basis` ist also schlicht die Laufzeit **dieses** Boots. Dazu addiert wird
`reboot_budget_.window_ms` aus dem NVS.

Zwei Eigenschaften machen daraus eine Sperre von unbestimmter Dauer:

**(a) `window_ms` wird nur von einem Stufe-4-Neustart fortgeschrieben.** Die einzige
Zuweisung steht in `ups_hid.cpp:1132` (`neu.window_ms = fenster_ms`), erreichbar allein
über den Buchungspfad eines automatischen Neustarts. Jeder **andere** Neustart — OTA-Flash,
Reset-Knopf, Stromausfall, Watchdog-Panik — setzt `seit_basis` auf 0 zurück, ohne die
verstrichene Laufzeit in `window_ms` zu retten. **Die Laufzeit dieses Boots wird
verworfen.** *Belegt.*

**(b) Das Fenster wird nur während eines Ausfalls überhaupt ausgewertet.** Der Aufrufgraph
ist eindeutig (*belegt*, vollständig geprüft): `reboot_window_elapsed_ms()` hat genau zwei
Aufrufstellen (`ups_hid.cpp:879` und `:1124`), beide innerhalb von `reboot_budget_allows()`
bzw. des Buchungspfads; `reboot_budget_allows()` hat genau eine Aufrufstelle
(`ups_hid.cpp:1094`), und die liegt in `maybe_start_reboot()` **hinter** dem Ausloeser-Check
(`ups_hid.cpp:1036-1038`), der ohne aktiven Stufe-4-Auslöser sofort zurückkehrt. Läuft das
Gerät gesund, wird die Zeile nie erreicht — und das Fenster rollt nie weiter, egal wie viel
Laufzeit vergeht.

Zusammen heißt das: **das Fenster läuft nur ab, wenn das Gerät lange genug am Stück läuft
UND zum richtigen Zeitpunkt gerade einen Ausfall hat.**

Die Zahlen dieses Falls (*gemessen* und *abgeleitet*):

- Letzter Boot: 2026-08-28 09:04:10, ausgelöst durch einen OTA-Flash
  (`Storing reboot source: esphome.ota`, Logzeile 7 460 883; Gegenprobe: Ping um
  09:05:11 meldet `uptime: 61`). *Gemessen.*
- Laufzeit beim Fensterablauf: 2026-08-28 09:04:10 → 2026-08-29 04:08:53 = 68 683 s
  = 19 h 04 m 43 s. *Gemessen* (Ping 03:28:12 meldet `uptime: 66242`, dazu 2 441 s).
- Daraus folgt `window_ms` ≈ 86 400 s − 68 683 s = **17 717 s ≈ 4 h 55 m**. *Abgeleitet*
  aus der Ablaufbedingung `window_ms + seit_basis >= REBOOT_WINDOW_MS`
  (`constants_ups.h:152`, 86 400 000 ms).
- Dieser Wert stammt aus dem dritten Stufe-4-Neustart und lag seither unverändert im NVS.

Der dritte automatische Neustart lag am Abend des 2026-08-25 (*belegt* über
`docs/hid-robustheit/ausfall-2026-08-25-bericht.md` § 5 und
`.planning/notes/2026-08-25-netzwerkarbeit-erwartete-ausfaelle.md`; im Mitschnitt selbst
nicht enthalten, der beginnt erst am 2026-08-26). Was der Mitschnitt allein trägt, ist
allerdings hart genug (*gemessen*): über die **gesamte** Aufzeichnung vom 2026-08-26
15:02:35 bis zum Ereignis trug die Entity `Letzte Erholung` durchgehend und ohne eine
einzige Abweichung

```
#3 (0 je Ausfall, 3 je 24 h) | ausl=Stufe 2 erschoepft, kein Lesezyklus | cyc=25 rd=18
det=0 conn=1 proto=1 dev=1 age=247s heap=285728 lb=0 frisch=0
```

Das sind **60 Stunden und 5 Minuten Wanduhrzeit**, in denen ein „24-Stunden-Fenster"
ununterbrochen geschlossen war und Stufe 4 — die einzige auf dieser Hardware wirksame
Erholungsstufe — durchgehend entwaffnet blieb. Grund: die vielen OTA-Flashes der Phase 02
haben die dazwischen aufgelaufene Laufzeit jeweils vernichtet (Eigenschaft (a)), und in den
gesunden Abschnitten wurde das Fenster nie ausgewertet (Eigenschaft (b)).

Nebenbefund zum Beweisstring: `cyc=25 rd=18 age=247s` ist zeichengleich mit der Signatur
des 14:05-Ereignisses vom 2026-08-25 (dort `heap=285660`, hier `heap=285728`). Das ist kein
Widerspruch, sondern genau das, was § 4 des 08-25-Berichts vorhergesagt hat: diese Felder
sind die deterministische Folge davon, dass Lesevorgänge aufhören, und tragen keine
Information über die Ursache.

---

## 7 Die Schranke, die dieser Entwurf zulässt

Die Frage „was wäre gewesen, wenn das Fenster erst um 05:30 abgelaufen wäre" hat eine
unangenehm einfache Antwort: **dann hätte der Ausfall bis 05:30 gedauert.** Es gibt im Code
nichts, was ihn vorher beendet hätte — Stufe 1 dauerhaft gesperrt, Stufe 2 nachweislich
wirkungslos, Stufe 3 nicht gebaut. *Belegt.*

Die Rechnung für die Obergrenze, explizit:

Stufe 4 wird wieder scharf, sobald

```
window_ms + Laufzeit_dieses_Boots  >=  REBOOT_WINDOW_MS = 86 400 000 ms
```

also sobald

```
Laufzeit_dieses_Boots  >=  86 400 s − window_ms
```

`window_ms` wird umso kleiner, je dichter die drei Neustarts am Fensterbeginn liegen. Die
Untergrenze setzt Grenze 3 (`ups_hid.cpp:906-909`): `REBOOT_MIN_SPACING_MS` = 600 000 ms
(`constants_ups.h:150`) zwischen zwei automatischen Neustarts. Für drei Neustarts sind das
mindestens 2 × 600 s = 1 200 s aufgelaufene Laufzeit, also `window_ms >= 1200 s`.

Daraus:

```
maximal nötige ununterbrochene Laufzeit = 86 400 s − 1 200 s = 85 200 s ≈ 23 h 40 min
```

**Schranke 1 (innerhalb eines Boots): rund 23 Stunden 40 Minuten Ausfall ohne jede
wirksame Erholungsmaßnahme.** Der Fall vom 2026-08-29 hat davon 65 Minuten realisiert —
reines Timing-Glück, weil das Fenster ohnehin kurz vor dem Ablauf stand.

**Schranke 2 (in Wanduhrzeit): keine.** Weil jeder Nicht-Stufe-4-Neustart die aufgelaufene
Laufzeit verwirft (§ 6.2 (a)), erreicht ein Gerät, das häufiger als etwa alle 23 h 40 min
neu gestartet oder geflasht wird, das Fensterende **nie**. Stufe 4 bliebe dauerhaft
entwaffnet und das Gerät dauerhaft ohne wirksame Erholung. Genau dieser Zustand hat hier
mindestens 60 Stunden angehalten (*gemessen*, § 6.2) und wurde nur dadurch beendet, dass
das Gerät nach dem OTA vom 2026-08-28 zufällig 19 Stunden am Stück durchlief.

Das ist die eigentliche Aussage dieses Berichts: der Selbstschutz gegen Neustartschleifen
ist auf einem Gerät, das regelmäßig geflasht wird, ein Selbstschutz gegen Erholung.

---

## 8 Datenintegrität: was die Verbraucher in diesen 65 Minuten gesehen haben

Der Neustart-Dump trägt `frisch=0` — die Komponente wusste also, dass ihre Daten veraltet
waren. Die Frage ist, ob sie das auch nach außen gesagt hat. **Die Antwort hängt vom Kanal
ab, und sie fällt für die beiden Kanäle unterschiedlich aus.**

### 8.1 NUT-Server (Port 3493): korrekt

Der NUT-Server hat in den 65 Minuten weitergearbeitet — 779 `GET VAR eaton ups.status` und
66 `LIST VAR eaton` von 192.168.4.37 (*gemessen*). Die Antworten stehen nicht im Log, aber
der Code lässt keinen Spielraum:

`get_ups_var()` (`nut_server.cpp:781`) beginnt mit einer unbedingten Frischeprüfung
(`nut_server.cpp:782-784`):

```cpp
std::string NutServerComponent::get_ups_var(const std::string &var_name) {
  if (!has_ups_data()) {
    return "";
  }
```

Die Prüfung geht nicht direkt auf `ups_data_fresh()`, sondern über `has_ups_data()`
(`nut_server.cpp:1049-1051`), einen Einzeiler auf `ups_data_fresh()`
(`nut_server.cpp:1031-1047`). Das prüft
`millis_since_last_read() <= max(update_interval * 3, 30000)`, bei `update_interval: 10s`
also 30 Sekunden. Das Alter lag durchgehend zwischen 7 s und 3 917 s und überschritt die
Schwelle nach spätestens 30 Sekunden dauerhaft (*gemessen*, § 1).

Bemerkenswert im Vergleich: das NUT-seitige `ups_data_fresh()` ist **strenger** als das
gleichnamige in `ups_hid` — es verlangt zusätzlich `ups_hid_->is_connected()`
(`nut_server.cpp:1032`). Der Unterschied ist Absicht und im Code begründet
(`ups_hid.cpp:921-925`): was Stufe 4 wissen will, ist ausschließlich, ob die zuletzt
gelesenen Werte noch etwas über den jetzigen Zustand aussagen, und das beantwortet das
Alter. Für diesen Ausfall macht es keinen Unterschied — beide Prüfungen schlugen an —, aber
der NUT-Kanal hätte auch dann gesperrt, wenn nur die Verbindung weggefallen wäre. *Belegt.*

Folglich lieferte `get_ups_var()` für **jede** Variable einen leeren String, und
`handle_get_var()` beantwortete das mit `ERR DATA-STALE` (`nut_server.cpp:529-534`),
`handle_list_var()` (`nut_server.cpp:477-480`) ebenso. Auch `get_ups_status()` prüft
unabhängig noch einmal (`nut_server.cpp:1056`) und gibt bei veralteten Daten ausdrücklich
`""` zurück, „damit aus frisch geleerten Nichtdaten kein OB ALARM entsteht".

**Der NUT-Kanal hat sich korrekt verhalten.** *Belegt* (Codeinspektion; die Antwortzeilen
selbst sind nicht mitgeschnitten — siehe § 10). Ein Indiz stützt es zusätzlich: in den
65 Minuten baute der Client neunmal die Verbindung neu auf und lief neunmal in
`Client timeout, disconnecting` (*gemessen*) — er bekam also erkennbar keine brauchbaren
Daten.

### 8.2 Home Assistant / ESPHome-API: **eingefrorene Werte, nicht `unavailable`**

Hier ist der Befund ein anderer, und er ist der ernsteste dieses Berichts.

`update_sensors()` (`ups_hid.cpp:2238`) wird ausschließlich im Erfolgszweig aufgerufen
(`ups_hid.cpp:202-203`):

```cpp
if (read_ups_data()) {
    update_sensors();
```

Der Aufrufgraph ist vollständig geprüft und kurz (*belegt*): `update_sensors()` hat genau
**zwei** Aufrufstellen — `ups_hid.cpp:203` direkt und `ups_hid.cpp:2677` innerhalb von
`check_and_update_timers()`, das seinerseits nur aus `ups_hid.cpp:221` gerufen wird, also
ebenfalls aus dem Erfolgszweig. Während eines Ausfalls läuft die Funktion daher **nie**.

Der Fehlerzweig (`ups_hid.cpp:222-236`) erhöht Zähler, schreibt eine Warnung — und fasst
die Entities **nicht an**. Es gibt keinen Invalidierungspfad: kein `publish_state(NAN)`,
keine Verfügbarkeitsflagge, nichts. Ein ESPHome-Sensor, der nicht veröffentlicht, behält in
Home Assistant seinen letzten Wert; `unavailable` entsteht erst, wenn die API-Verbindung
abreißt. *Belegt.*

Das ist keine Unachtsamkeit, sondern eine **bewusste Entwurfsentscheidung, die einen Schritt
zu kurz geführt wurde** — der Header schreibt sie zweimal aus:

> Bewusst getrennt von `update_sensors()`: das läuft nur nach einem erfolgreichen Read,
> also nie im Fehlerfall — genau dann ist der Grund aber interessant. (`ups_hid.h:519-521`)

> Wie `publish_usb_state()` unbedingt und getrennt von `update_sensors()`: genau im Ausfall
> läuft `update_sensors()` nie. (`ups_hid.h:652-653`)

Die Trennung ist also gewollt und für die *Diagnose*-Entities genau richtig — deshalb haben
die auch funktioniert. Nur wurde ihre Kehrseite nicht zu Ende geführt: wenn
`update_sensors()` im Ausfall nie läuft, braucht es einen zweiten, unbedingten Pfad, der
die **Nutzdaten**-Entities für ungültig erklärt. Den gibt es nicht.

Gegenprobe, dass ihn auch kein anderer Weg ersetzt (*belegt*, jeweils geprüft):
`publish_usb_state()` (`ups_hid.cpp:2079`) schreibt nur den `usb_state`-Textsensor;
`publish_diagnostics()` (`ups_hid.cpp:2160`) schreibt nur `seconds_since_last_read`,
`usb_devices`, `free_heap_internal` und `usb_recovery_cycles`; `publish_recovery_state()`
nur die Beweis-Entities der Stufe 4; `status_set_error()` / `status_clear_error()` setzen
die ESPHome-Komponentenflagge, die Entities **nicht** `unavailable` macht; in der YAML trägt
kein Nutzdatensensor ein `filters: - timeout:` (der einzige Filter in
`eaton-ellipse-eco.yaml` ist `- delta: 256` auf dem Heap-Sensor, `:287-288`); und die
API-Schicht meldet `unavailable` erst, wenn das ganze Gerät von der API fällt — der ESP war
durchgehend online.

Bemerkenswert dabei: der Mechanismus, der hier fehlt, existiert im selben Bauteil bereits
und wird dort richtig benutzt. `publish_diagnostics()` veröffentlicht `NAN`, wo ein Wert
„nicht feststellbar" ist, statt ihn wegzulassen (`ups_hid.cpp:2182`, `:2187`, `:2195`) —
ausdrücklich damit „nicht feststellbar" in der Historie nicht wie ein gemessener Wert
aussieht. Und `ups_data_fresh()` (`ups_hid.cpp:916-927`) beantwortet die Frage „sind diese
Werte noch etwas wert" bereits; benutzt wird es aber nur für die Stufe-4-Sperre (`:1082`)
und für ein Diagnosefeld (`:955`), nie zum Sperren der Sensorveröffentlichung. Beide
Bausteine für V1 (§ 12) liegen fertig da — sie sind an den Nutzdatenpfad nur nicht
angeschlossen. *Belegt.*

Der Mitschnitt bestätigt das direkt. In den 65 Minuten gab es für `sensor/Battery Charge`
genau **eine** reguläre Veröffentlichung — die letzte gültige um 03:03:36.225 — und
danach 13 vollständige Zustandsabzüge aus den Recorder-Neuverbindungen, **alle mit dem
Wert 100 %** (*gemessen*). Beispielhaft der Stand um 04:04:11/12, also 60 Minuten in den
Ausfall hinein (*gemessen*):

| Entity | Wert um 04:04 | tatsächlich bekannt seit |
|---|---|---|
| `Battery Charge` | `100 %` | 03:03:36 |
| `Battery Runtime` | `50 min` | 03:03:36 |
| `Input Voltage` | `230.0 V` | 03:03:36 |
| `UPS Load` | `7 %` | 03:03:36 |
| `UPS Status` | `Online` | 03:03:36 |
| `Battery Status` | `Charging` | 03:03:36 |

Keine dieser Entities war `unavailable`. Sie trugen 65 Minuten lang eine Stunde alte Werte
und gaben sie als aktuelle aus. Die Anwenderbeobachtung stützt das unabhängig: `unavailable`
war in Home Assistant nur zwischen 04:08:54 und 04:08:59 zu sehen — also ausschließlich
während der Bootzeit, nicht während des Ausfalls.

**Verdikt:** Die Diagnose-Entities (`Sekunden seit letztem Lesezyklus`, `USB State`,
`Erholungsfehler …`) haben den Ausfall korrekt und in Echtzeit angezeigt. Die
**Nutzdaten**-Entities haben ihn 65 Minuten lang verschwiegen und stattdessen plausible,
aber falsche Werte gezeigt. Wer eine Automatisierung auf `UPS Status == Online` oder
`Battery Charge` stützt, hätte in diesen 65 Minuten auf Werte reagiert, über deren Gültigkeit
das Gerät nachweislich nichts wusste — es hat es im selben Moment unter `frisch=0`
protokolliert.

Das ist schwerwiegender als der Ausfall selbst: ein Ausfall, der sich zeigt, ist ein
Betriebsereignis; ein Ausfall, der sich als Normalbetrieb ausgibt, ist eine Falschaussage
an drei abhängige Verbraucher. Der Core Value — „ein Aussetzer darf passieren, ein Hänger
bis zum Neustart nicht" — sagt nichts darüber, dass ein Hänger sich auch noch als
Normalbetrieb ausgeben darf.

---

## 9 Was den Ausfall ausgelöst hat

Der Beginn ist auf die Millisekunde belegt (*gemessen*):

```
03:03:33.877  [D][ups_hid.eaton_hid:466]: Attempting to read report 0x10 from parent device
03:03:33.881  [D][ups_hid.esp32_usb:379]: HID GET_REPORT: type=0x03, id=0x10, max_len=64
03:03:36.202  [W][ups_hid.esp32_usb:459]: HID GET_REPORT timeout
03:03:36.205  [D][ups_hid.eaton_hid:478]: Feature Report 0x10 failed: ESP_ERR_TIMEOUT
```

Der Feature-Report **0x10** wurde um 03:03:33.881 eingereiht und ist nie zurückgekehrt. Das
ist der erste hängende Transfer, der Schwebe-Zähler Nr. 1 und der Anfang der ganzen Kette.

Bemerkenswert an diesem Zyklus: er **galt trotzdem als Erfolg**
(`ups_hid.eaton_hid:420`, *gemessen*), weil der Pflichtreport 0x01 vorher gelesen war —
„Lesezyklus wegen Zeitbudget des Loop-Tasks abgebrochen — Pflichtreport 0x01 war gelesen,
der Zyklus gilt als Erfolg". Daher stammt der Bezugspunkt 03:03:36 für `age`. Ab dem
nächsten Poll (03:03:46) scheiterte bereits Report 0x01 selbst; der Bus war verkeilt.

Der Timeout schlug nach 2,32 s zu, nicht nach den konfigurierten 15 s `protocol_timeout` —
der Loop-Zeitdeckel (`ups_hid.cpp:1805`) hat vorher zugemacht. Das ist so gewollt und hat
funktioniert: der Watchdog blieb ruhig, `Loop Time` lag konstant bei rund 2 605 ms
(*gemessen*).

Report 0x10 ist unauffällig: unmittelbar davor, um 03:03:23.935 und 03:02:03.938, wurde er
noch fehlerfrei mit 7 Byte gelesen (*gemessen*). Er steht auch nicht auf der Sperrliste der
für Eaton bekannt gefährlichen Report-IDs 0x16/0x30/0x31/0x40/0x50
(`transport_esp32.cpp:364-378`).

**Nicht belegt** ist, ob Report 0x10 den Hänger *verursacht* hat oder nur das erste Opfer
eines bereits verkeilten Busses war. Der Mitschnitt kann das nicht unterscheiden: er zeigt
den letzten erfolgreichen Transfer um 03:03:33.871 (Report 0x08) und den ersten hängenden
zehn Millisekunden später, ohne ein Ereignis dazwischen. Was das entscheiden würde: ein
Mitschnitt mit USB-Transferstatus je Transfer (`ctx->status` statt nur `esp_err_t`) oder
eine Hardware-Aufzeichnung am Bus. Beides liegt nicht vor.

---

## 10 Was das Logvolumen sagt — die Vermutung war invertiert

Die Arbeitshypothese lautete, das Logvolumen sei ab 04:09 auf das Fünffache gesprungen und
das sei möglicherweise ein neues Problem. Die Messung dreht das um (*gemessen*, Zeilen je
5-Minuten-Block):

| Block | Zeilen | Zustand |
|---|---|---|
| 02:35–02:55 | 14 461 … 14 965 | **gesund** |
| 03:05–04:00 | 2 993 … 3 295 | **Ausfall** |
| 04:10–04:30 | 14 442 … 14 902 | **gesund** |

Vor dem Ausfall lag das Volumen bereits bei rund 14 500–15 000 Zeilen je Block. Der Sprung
um 04:09 ist keine Verfünffachung, sondern die **Rückkehr auf den Normalwert**; die
Anomalie war der Einbruch auf ein Fünftel um 03:05.

Die Erklärung ist trivial und stützt alles Übrige: ein gesunder Eaton-Lesezyklus liest
rund fünfzehn Reports und schreibt je Report drei bis vier DEBUG-Zeilen, macht rund 50–60
Zeilen je Poll. Ein gescheiterter Zyklus bricht nach dem ersten Timeout ab und schreibt
acht. Der Ausfall hat das Log verstummen lassen, nicht der Neustart es aufgedreht.
*Belegt.*

Nebenbefund zur Auswertbarkeit: der Mitschnitt trägt den `/events`-Doppelkanal aus
Entity-Zuständen und Geräte-DEBUG-Log, aber **nicht** den Netzwerkverkehr des NUT-Servers.
Die eingehenden Kommandos sind sichtbar (der Server loggt sie), die ausgehenden Antworten
nicht. Deshalb ist § 8.1 *belegt* (Code) und nicht *gemessen*.

---

## 11 Grenzen der Aussagekraft

1. **Die Art des Hängers ist unbelegt.** Ob Report 0x10 den EP0-Transfer verkeilt hat oder
   ob der Bus schon vorher stand, ist aus dem Mitschnitt nicht zu entscheiden (§ 9). Für
   die Erholungskette ändert das nichts — sie versagt in beiden Fällen gleich.

2. **Die NUT-Antworten sind nicht mitgeschnitten.** § 8.1 ruht auf Codeinspektion. Ein
   `upsc`-Mitschnitt oder ein Log der Serverantworten würde es zu *gemessen* heben.

3. **Die Herkunft der drei Neustarts im Fenster ist nur mittelbar belegt.** Der
   Dauermitschnitt beginnt am 2026-08-26 15:02, die Neustarts #1–#3 liegen davor. Dass es
   sich um das 14:05-Ereignis vom 2026-08-25 und die beiden am selben Abend provozierten
   Neustarts handelt, stützt sich auf den 08-25-Bericht und die Notizakte, nicht auf diesen
   Mitschnitt (D-16: der NVS trägt nur das jüngste Ereignis). Was dieser Mitschnitt allein
   trägt, ist die Dauer der Sperre — mindestens 60 h 05 min (§ 6.2).

4. **`window_ms` ≈ 17 717 s ist abgeleitet**, nicht abgelesen. Die Restlaufzeit des
   24-h-Fensters ist nirgends als Entity sichtbar (D-16, Punkt 3 des 08-25-Berichts). Die
   Ableitung stützt sich auf die Ablaufbedingung und die gemessene Boot-Laufzeit; sie ist
   auf wenige Sekunden genau, aber sie ist eine Rechnung.

5. **Toter Code am Rande:** `Esp32UsbTransport::submit_control_transfer()`
   (`transport_esp32.cpp:950`) reicht einen Control-Transfer **ohne** Reservierung und
   **ohne** Callback ein (`transfer->callback = nullptr`, `:987`). Die Funktion wird
   nirgends aufgerufen (*belegt*, geprüft) und hat auf dieses Ereignis keinen Einfluss.
   Würde sie je verdrahtet, wäre sie ein zweiter Weg, den Schwebe-Zähler zu verfälschen —
   diesmal nach unten.

---

## 12 Vorschläge — **nicht angewendet**

Dieser Bericht ist eine Diagnose. Es wurde **keine Codeänderung vorgenommen**, nichts
gebaut, nichts geflasht. Die folgenden Vorschläge sind Vorschläge; ihre Bewertung gehört in
die Phasenplanung, nicht hierher. Die Roadmap legt Härtung ausdrücklich hinter die
Beobachtungsfrist.

Nach Wirkung geordnet:

**V1 — Die Nutzdaten-Entities müssen veralten (§ 8.2).** Der schwerste Befund und der
einzige, bei dem heute falsche Werte nach außen gehen. Sobald `ups_data_fresh()`
(`ups_hid.cpp:916-927`) `false` meldet, sollten die Nutzdaten-Entities ungültig werden —
`publish_state(NAN)` für die numerischen, leerer String oder ein ausdrückliches „veraltet"
für die Text-Entities. Die Diagnose-Entities bleiben davon unberührt; sie sollen gerade
weitermelden. Der Präzedenzfall steht im selben Bauteil: `publish_diagnostics()`
veröffentlicht für „nicht feststellbar" bereits `NAN` (`ups_hid.cpp:2182`, `:2187`,
`:2195`). Der Baustein existiert also und wird an anderer Stelle richtig verwendet; er ist
an den Nutzdatenpfad nur nicht angeschlossen. Wirkt unabhängig von jeder Erholungsfrage und
ist die kleinste der vorgeschlagenen Änderungen.

**V2 — Stufe 1 vom Schwebe-Zähler entkoppeln (§ 3).** Stufe 1 baut ein Protokollobjekt neu
auf; sie schließt kein Gerät und läuft deshalb **nicht** in
`assert(num_ctrl_xfers_inflight == 0)`. Die Vorbedingung, die für Stufe 2 zwingend ist, ist
für Stufe 1 keine. Falls sie fachlich doch gewollt ist, gehört sie mindestens hinter
dieselbe Frist wie bei Stufe 2 (`STAGE2_INFLIGHT_WAIT_MS`, `constants_ups.h:79`) statt
hinter ein unbedingtes `return`. Zu prüfen wäre dabei, ob Stufe 1 bei verkeiltem EP0
überhaupt etwas ausrichten kann — vermutlich nicht, aber „läuft und hilft nicht" ist ein
diagnostisch besserer Zustand als „läuft nie".

**V3 — Das 24-h-Fenster ehrlich machen (§ 6.2, § 7).** Zwei getrennte Mängel:
(a) `window_ms` sollte auch von einem *nicht*-automatischen Neustart fortgeschrieben werden
— sonst verwirft jeder OTA-Flash Fensterlaufzeit und verlängert die Sperre; ein
Shutdown-Hook, der `window_ms += seit_basis` schreibt, würde genügen.
(b) Das Fenster sollte auch im gesunden Betrieb weiterrollen, nicht nur wenn
`maybe_start_reboot()` erreicht wird — ein Aufruf von `reboot_window_elapsed_ms()` je Poll
statt nur im Ausfall. Ohne (a) und (b) ist „drei Neustarts je 24 h" eine Zusage, die das
Gerät nicht einhält; die gemessene Sperrdauer betrug hier über 60 Stunden.

**V4 — Die Restlaufzeit sichtbar machen.** D-16, Punkt 3 des 08-25-Berichts hat es
vorhergesagt: „Ist das Budget erschöpft, lässt sich am Gerät nicht feststellen, wann Stufe 4
wieder scharf wird." Genau diese Blindstelle hat hier 65 Minuten gekostet, in denen niemand
hätte sagen können, wie lange es noch dauert. Eine Entity mit der Restlaufzeit des Fensters
wäre billig und hätte den Vorfall von Anfang an erklärbar gemacht.

**V5 — Für den verkeilten EP0 einen Ausweg schaffen, der ohne Stufe 3 auskommt (§ 5).**
Auf dieser Hardware ist der Port-Zyklus nicht baubar, und damit gibt es außer dem Neustart
keinen Weg, einen eingereihten EP0-Transfer loszuwerden (`ups_hid.cpp:677-682`). Solange das
so ist, sollte die Leiter das auch aussprechen: erkennt sie „EP0 verkeilt **und** Stufe 3
nicht gebaut", ist Stufe 4 die einzig mögliche Antwort und sollte ohne den Umweg über sieben
Leerläufe der Stufe 2 angesteuert werden. Das verkürzt den Ausfall nicht — Stufe 4 war ja
gesperrt —, macht aber die Diagnose ehrlich und spart 65 Minuten irreführender Anläufe.
Alternativ wäre zu prüfen, ob `usb_host_interface_release()` mit anschließendem
`usb_host_device_close()` auf einem *anderen* Weg als über `open_count == 0` erreichbar ist;
das ist offen und nicht untersucht.

**V6 — Den Transferstatus mitschneiden.** § 9 bleibt unentscheidbar, weil nur der
`esp_err_t` geloggt wird. `ctx->status` (`transport_esp32.cpp:143`) trägt die Unterscheidung
zwischen STALL, NO_DEVICE, CANCELED und ERROR bereits; sie wird im Timeout-Fall nur nicht
ausgegeben, weil der Callback nie lief. Zu überlegen wäre, den Status beim nächsten
Zählerstand-Log mitzuführen.

---

## 13 Einordnung in die Frist

Das Ereignis liegt weiterhin **vor Tag 0** der 14-Tage-Beobachtungsfrist (D-10, Tag 0 wird
erst nach dem letzten Flash der Phase ausgerufen) und zählt damit nicht zur Frist. Es
belegt allerdings unmittelbar, dass die Vorbedingung für Tag 0 noch nicht steht: eine
Erholungsleiter, deren wirksame Stufen sämtlich gesperrt oder nicht gebaut sind, und
Nutzdaten-Entities, die einen Ausfall als Normalbetrieb ausweisen, sind kein Zustand, auf
den man eine Beobachtungsfrist legt.

Für SOAK-01 ist das Ereignis der bislang deutlichste Beleg: **ohne den Dauermitschnitt wäre
von diesem Ausfall nichts übrig** außer einem fünf Sekunden langen `unavailable` in der
HA-Historie und einem NVS-String, der die 65 Minuten mit keinem Wort erwähnt. Die
Entity `Letzte Erholung` trägt heute `#4 … age=3917s` — die Zahl 3917 ist der einzige
Hinweis im Gerät selbst, und sie sagt nichts darüber, dass die Erholung in dieser Zeit
siebenmal ins Leere lief.
