# Pruefung v4 — "NUT meldet nach USB-Ausfall eingefrorenes OL"

## Urteil: TEILWEISE

Der **Mechanismus** des Befunds ist widerlegt — `has_ups_data()` prueft `is_connected()`, und
genau dieses Flag faellt beim beobachtbaren USB-Verlust auf false, also meldet der Server nicht
`OL`, sondern `ERR DATA-STALE` bzw. (auf dem einzigen Pfad, den `upsmon` benutzt)
`ERR VAR-NOT-SUPPORTED`; die **Folge** des Befunds bleibt jedoch vollstaendig bestehen: es gibt
nirgends eine Alterspruefung, ein echtes `LB` erreicht den angeschlossenen Rechner auf keinem
Ausfallpfad, und er faehrt bei einem echten Stromausfall nicht herunter.

## Was der Code wirklich prueft

`nut_server.cpp:1026-1027` — `has_ups_data()` = `ups_hid_ && ups_hid_->is_connected()`.
`ups_hid.cpp:150-152` — `is_connected()` = `transport_ && transport_->is_connected()`.
`transport_esp32.cpp:124-126` — `connected_.load() && initialized_.load()`.
`connected_` wird nur an zwei Stellen gesetzt: `transport_esp32.cpp:829` (`true`, nach
erfolgreichem Claim) und `transport_esp32.cpp:871` in `handle_device_gone()` (`false`, ausgeloest
vom Host-Ereignis `dev_gone`, `transport_esp32.cpp:765`).

`get_ups_status()` (`nut_server.cpp:1030-1053`) leitet alles aus dem *aktuellen Inhalt* von
`ups_data_` ab: `is_online()` = `power.input_voltage_valid()` (`ups_hid.cpp:739-743`),
`is_on_battery()` = dessen Negation (`ups_hid.cpp:745-749`), `is_low_battery()` =
`battery.is_low()` (`ups_hid.cpp:751-755`).

**Es gibt keinen Zeitstempel und kein Gueltigkeitsflag in den Daten.** `data_power.h:32-35`,
`data_battery.h:37-45` und `data_composite.h:28-42` kennen nur Wertepruefungen (NaN, Bereich),
kein Alter. Ein Alterswert existiert genau einmal — `last_successful_read_ = millis()`
(`ups_hid.cpp:72`) — und wird **nirgends gelesen**: kein Getter in `ups_hid.h`, kein Aufrufer.
Das ist die halbfertige Vorstufe genau der Pruefung, die fehlt.

Insofern stimmt der Befund im Kern: geprueft wird der Link, nie das Alter. Falsch ist nur die
Behauptung, welchen Wert der Server daraufhin ausgibt.

## Aufloesung des Widerspruchs zu Befund 5 (docs/code-review-hid-nut.md:122-136)

Die vermutete Aufteilung stimmt, aber mit anderer Pointe als angenommen:

**Pfad A — `dev_gone`.** Der USB-Host meldet die Trennung, `connected_` faellt auf false
(`transport_esp32.cpp:864-892`). `update()` kehrt bei `ups_hid.cpp:41-47` frueh zurueck,
`read_ups_data()` laeuft nicht, `ups_data_` bleibt **mit gueltigen Altwerten stehen** — der
neue Befund hat diesen Teil richtig. Aber: `has_ups_data()` haengt an demselben Flag und ist
jetzt ebenfalls false. Die eingefrorenen Werte werden also gar nicht ausgeliefert. Kein `OL`.

**Pfad B — Link nominell da, Lesevorgaenge scheitern.** `read_ups_data()` laeuft,
`ups_data_.reset()` (`ups_hid.cpp:250`) leert die Daten **vor** dem Lesen; `input_voltage` ist
NaN bis Report `0x01` durchkommt (`protocol_eaton.cpp:444-450` synthetisiert die Spannung aus
`ACPresent`). `has_ups_data()` ist weiter true, weil `connected_` true ist. Ergebnis:
`is_online()` false → `OB`; `battery.is_low()` false (alles NaN, `low_battery_flag` false) →
**kein** `LB`; `has_fault()` true, weil weder `power` noch `battery` gueltig sind
(`ups_hid.cpp:768-772`) → `ALARM`. Der Server meldet **`OB ALARM`**. Befund 5 hat recht, sogar
schaerfer als dort formuliert: `update_sensors()` zu ueberspringen hilft nichts, weil
`get_ups_status()` an `ups_data_` vorbei an den Sensoren haengt.

Beide Befunde beschreiben also verschiedene Pfade, und **kein** Pfad erzeugt eingefrorenes `OL`:
- Pfad A blendet die eingefrorenen Daten aus (das ist die einzige Stelle, an der die
  `is_connected()`-Pruefung tatsaechlich schuetzt).
- Pfad B liefert frische Nichtdaten, nicht alte Daten.

Nachrangig, aber fuer das „dauerhaft" des Symptoms wichtig: In Pfad B setzt `ups_hid.cpp:80-84`
nach 6 Fehlversuchen (`max_consecutive_failures_{5}`, `ups_hid.h:159`, bei `update_interval: 10s`
also nach ~60 s) `active_protocol_` zurueck; scheitert danach auch die Erkennung 6-mal, ruft
`ups_hid.cpp:60-63` `mark_failed()`. Ab da wird `update()` vom ESPHome-Kern nicht mehr
aufgerufen (Kernwissen, ESPHome liegt nicht im Repo) — `ups_data_` bleibt **leer** eingefroren,
`connected_` bleibt true, und der NUT-Server meldet `OB ALARM` bis zum Neustart, auch wenn USB
zurueckkommt. Nicht eingefrorenes `OL`, sondern eingefrorenes `OB ALARM`.

**Pfad C — haengender Transfer.** `read_ups_data()` haelt `data_mutex_` ueber den gesamten
`read_data()` (`ups_hid.cpp:244`), `protocol_eaton.cpp:86-175` setzt 19 Reports mit je
`protocol_timeout: 15s` ab. Der NUT-Server laeuft in einem eigenen Task
(`nut_server.cpp:118`) und blockiert in `get_ups_status()` auf demselben Mutex: `upsc` haengt,
statt etwas Falsches zu melden (deckungsgleich mit Befund 4).

## Tabelle: Ausfallpfad → `upsc` → `upsmon`

| Pfad | Bedingung im Code | `upsc eaton` zeigt | `upsmon` tut |
|---|---|---|---|
| A — `dev_gone` | `connected_=false` (`transport_esp32.cpp:871`) → `has_ups_data()` false | `LIST VAR` → `ERR DATA-STALE` (`nut_server.cpp:477-479`); `GET VAR ups.status` → **`ERR VAR-NOT-SUPPORTED`** (`nut_server.cpp:525-530`); `LIST UPS` listet „eaton" weiter | Poll schlaegt fehl, aber **nicht** als `DATA-STALE` erkannt → „Poll UPS failed", nach `DEADTIME`/`NOCOMMWARNTIME` `NOTIFY_NOCOMM`. **Kein Shutdown.** (upsmon-Verhalten: externes Wissen) |
| B — Link da, Lesen scheitert | `reset()` vor dem Lesen (`ups_hid.cpp:250`) | `ups.status: OB ALARM`; `ups.mfr: Unknown`, `ups.model: Unknown UPS`, `device.type: ups`; alle Messwerte fehlen (leere Werte werden nicht gelistet, `nut_server.cpp:502-507`) | `NOTIFY_ONBATT`, Sirene; wartet auf `LB`. `LB` kommt nie. **Kein Shutdown.** |
| B′ — Teilerfolg ohne Report `0x01` | `success=true` schon bei einem gelesenen Report (`protocol_eaton.cpp:92-146`) | `ups.status: OB` mit plausiblem `battery.charge` | wie B: sieht einen Netzausfall bei voller Batterie. **Kein Shutdown.** |
| B″ — nach `mark_failed()` | `ups_hid.cpp:60-63`, ~120 s nach Beginn von B | `OB ALARM`, dauerhaft eingefroren, auch nach Wiederkehr von USB | Dauer-`ONBATT` ohne Ende. **Kein Shutdown.** |
| C — haengender Transfer | `data_mutex_` ueber 19 Reports á 15 s (`ups_hid.cpp:244`) | `upsc` blockiert bis zum Timeout | Poll-Timeout, wie A. **Kein Shutdown.** |
| — kein Pfad — | | eingefrorenes `OL` | — |

## Der Ernstfall, durchgespielt

Annahme Pfad A (saubere Trennung), `update_interval: 10s`:

- **t+0** USB faellt aus. `handle_device_gone()` setzt `connected_=false`.
- **t+10 s** erster `update()`-Durchlauf kehrt frueh zurueck; die USB-Zustands-Entity
  (`ups_hid.cpp:39`, `publish_usb_state()`) meldet „disconnected …" — das ist das einzige
  ehrliche Signal im ganzen Ablauf, und es geht nur an Home Assistant, nicht an NUT.
- **t+10 s … Stunden** `upsc` liefert `Error: Data stale`, `upsmon` loggt Poll-Fehler und
  `NOCOMM`. Niemand liest die Logs; der Rechner laeuft.
- **T+0 (Stunden spaeter) Netzausfall.** Die USV geht auf Batterie und meldet das ueber USB —
  an niemanden. Der ESP32 liest nichts, `ups_data_` aendert sich nicht.
- **T+wenige Minuten** die USV setzt `BelowRemainingCapacityLimit`. `low_battery_flag`
  (`data_battery.h:29`) wird nie gesetzt, weil `parse_present_status_report()` nie laeuft.
- **T+Batterieende** die USV schaltet die Last ab. Der Rechner verliert die Spannung im Betrieb.

Auf Pfad B derselbe Ausgang, nur laut statt still: der Rechner sieht seit Stunden `OB` ohne
`LB`, `upsmon` wartet auf ein `LB`, das aus leeren Daten nie entstehen kann.

**Faehrt der Rechner herunter, bevor die Batterie leer ist? Nein — auf keinem Pfad.**

## Was am NUT-Protokoll fehlt, und was es kostet

1. **Alterspruefung in `has_ups_data()`** (`nut_server.cpp:1026`). Der Zeitstempel existiert
   bereits (`ups_hid.cpp:72`), ihm fehlt nur ein Getter. `millis() - last_successful_read() >
   maxage` (NUT-Referenz: `MAXAGE`, Vorgabe 15 s — externes Wissen) schliesst Pfad B, B′ und B″:
   statt `OB ALARM` kaeme dann korrekt `DATA-STALE`. Aufwand: ein Getter, eine Bedingung,
   ein Konfigurationswert — unter 10 Zeilen.
2. **`GET VAR` muss `ERR DATA-STALE` senden**, nicht `ERR VAR-NOT-SUPPORTED`
   (`nut_server.cpp:529`). `LIST VAR` macht es richtig (`nut_server.cpp:477`), aber `upsmon`
   pollt `GET VAR <ups> ups.status`; genau der eine Pfad, auf den es ankommt, gibt den falschen
   Fehlercode. Aufwand: dieselbe `has_ups_data()`-Abfrage vor der Wertermittlung, ~4 Zeilen.
3. **Was das Protokoll nicht kann:** NUT kennt keine Variable, aus der ein Client das Alter
   selbst ableiten koennte — Veraltung ist ausschliesslich Serverpflicht (`upsd` fuehrt den
   Zeitpunkt der letzten Treiberaktualisierung und antwortet `DATA-STALE`; externes Wissen,
   deckt sich mit `docs/nut-variablen-abgleich.md:88`, wo `driver.name` bewusst nicht exportiert
   wird). Ein Client kann sich also nicht selbst schuetzen; dieser Server muss es tun.
4. **Auch ein korrektes `DATA-STALE` fuehrt zu keinem Shutdown.** `upsmon` faehrt ausschliesslich
   bei `OB`+`LB` oder `FSD` herunter, nie bei Veraltung oder Kommunikationsverlust — das ist
   Absicht in NUT (externes Wissen). Punkt 1 und 2 machen den Ausfall also ehrlich und alarmierbar,
   sie machen ihn nicht harmlos. Der einzige echte Schutz ist ein Alarm ausserhalb von NUT auf
   der USB-Zustands-Entity.

## Was offen bleibt

- **Welchen Pfad die beiden realen Ausfaelle genommen haben, ist unbelegt.**
  `ARBEITSSTAND.md:453-457` haelt fest, dass die Ursache nicht ermittelt ist; Logausschnitte
  liegen nicht im Repo. Pfad A und B unterscheiden sich fuer den Menschen deutlich
  (`DATA-STALE` gegen Dauer-`OB ALARM`) — die frisch angelegte USB-Zustands-Entity (Commit
  bd16ddd) beantwortet das beim naechsten Mal.
- **`upsmon`-Reaktion auf `VAR-NOT-SUPPORTED`** ist externes Wissen; die `upsmon`-Quellen liegen
  nicht im Repo. Dass *kein* Shutdown erfolgt, ist unabhaengig vom Fehlercode sicher.
- **ESPHome-Verhalten nach `mark_failed()`** (kein weiterer `update()`-Aufruf) ist Kernwissen,
  im Repo nicht nachpruefbar. Falls der Kern die Komponente doch weiter pollt, entfaellt nur
  Pfad B″, nicht das Urteil.
