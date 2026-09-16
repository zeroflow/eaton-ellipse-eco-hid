# Phase 6 — Untersuchungsbericht: UPS-gesteuerter Power-Cycle (shutdown.return)

Erfolgskriterium 1 der Phase (ROADMAP.md § Phase 6). Beantwortet die vier Fragen aus
`06-BRIEF.md` Teil 1 Punkt 1 mit Fundstellen, haelt Luecken und den gewaehlten
Implementierungsweg fest und traegt die Entscheidung E-01. Grundlage: Deskriptor-Beleg
`tests/shutdown_return_deskriptor_test.sh`, Code-Lektuere `esphome-components/components/ups_hid/`
und `nut_server/`, `06-CONTEXT.md`, `06-RESEARCH.md`.

## Ist-Verhalten

**Was sendet der "Restart"-Button?** Nichts an die USV. In `eaton-ellipse-eco.yaml` ist er
`platform: restart` — ein ESP-Neustart, kein USV-Befehl (F-01). Es gibt heute keinen Weg, der
`shutdown.return` an die USV sendet.

**Werden Shutdown/Start Delay nur lokal gehalten oder sofort geschrieben? Persistiert?**
`UpsControlNumber::control()` (`control_number.cpp:20-58`) schreibt bei **jeder** Aenderung der
HA-Number sofort per `set_shutdown_delay()`/`set_start_delay()` in die USV und startet damit
einen echten Countdown (F-03, F-07). Nichts wird persistiert — die USV kennt keinen
Einstellungs-Speicher fuer diese Werte, nur den laufenden Countdown selbst. Der Number-Typ
`reboot` ruft `EatonProtocol::set_reboot_delay()` auf (`protocol_eaton.cpp:1678-1695`), die
intern `set_start_delay(seconds)` und `set_shutdown_delay(seconds)` mit **demselben** Wert
aufruft — ein verdeckter Power-Cycle-Schalter unter fremdem Namen (D-02 nennt das "ggf. reboot").

**SET_REPORT fuer Feature-Reports?** Ja, vorhanden und funktionsfaehig: `set_shutdown_delay()`
und `set_start_delay()` (`protocol_eaton.cpp:1573-1651`) validieren den Bereich -1..600 und
schreiben ueber `hid_set_report()` (`transport_esp32.cpp:479`, Control Transfer, bRequest 0x09,
5 Byte: Report-ID + int32 LE).

**Bricht die Komponente beim Boot einen laufenden Countdown ab?** Nein — `UpsControlNumber::setup()`
(`control_number.cpp:11-15`) ist ein reines Logging-Stub, schreibt nichts (F-04). Es gibt aber
auch keinen Cancel-Weg: die Numbers haben `min_value: 0`, `-1` ist nicht eingebbar, und
`nut_server` bietet kein `shutdown.stop` (F-05).

**Geraetetest 2026-09-16 (F-06, belegt):** HA-Number "Shutdown Delay" auf 600 gesetzt (Lasten an
der Wandsteckdose) → Sensor "UPS Delay Shutdown" zaehlte im 10-s-Poll von 600 herunter, bei 0
gingen alle Ausgaenge aus. Mit `DelayBeforeStartup = -1` kam der Ausgang bei vorhandenem Netz
**nicht von selbst** zurueck — erst per Tastendruck an der USV. Readback-Semantik damit belegt:
`0x09 = -1` → kein Countdown, `0x09 >= 0` → Restsekunden.

**LB- und Batteriebetrieb-Quelle (F-10, praezisiert gegen den Code):**
`is_on_battery()` = `!ups_data_.power.input_voltage_valid()` (`ups_hid.cpp:2977-2980`);
`input_voltage_valid()` prueft nur `input_voltage` aus Report 0x01 (ACPresent-Ableitung,
`data_power.h:32-34`). `is_low_battery()` = `ups_data_.battery.is_low()` (`ups_hid.cpp:2983-2986`);
`is_low()` (`data_battery.h:43-47`) ist wahr bei `low_battery_flag` (BelowRemainingCapacityLimit
ODER ShutdownImminent) **oder** `level <= charge_low`.

**Weitere Befunde:** Die angezeigten 20/30 s sind Attrappen — `parse_delay_shutdown_report()`/
`parse_delay_start_report()` (`protocol_eaton.cpp:979-1028`) ersetzen den Rohwert `-1` durch die
hartcodierten Konstanten `EATON_SHUTDOWN_DELAY_SEC=20`/`EATON_STARTUP_DELAY_SEC=30`
(`constants_ups.h:259-260`, F-02). `update_sensors()` (`ups_hid.cpp:2508` ff., Zweige
`UPS_DELAY_SHUTDOWN`/`UPS_DELAY_START`) spiegelt diesen (bereits Default-ersetzten) Readback in
die Delay-Numbers zurueck. `handle_fsd()` (`nut_server.cpp:679-684`) quittiert FSD-Befehle von
Clients nur, setzt aber nie selbst FSD in `ups.status` — FSD erscheint nie im Status (F-09). Auch
bei abgeschaltetem Ausgang meldet die USV bei Netz "online"; erkennbar war das Wiedereinschalten
im Vortest nur an "Output Voltage" 230 V (F-08).

## Deskriptor-Beleg

Geprueft in `tests/shutdown_return_deskriptor_test.sh` gegen `tests/fixtures/eaton-ellipse-eco.rdesc.hex`
(reales Geraet, erhoben 2026-08-21):

| Usage | Report | Typ | Bits | Offset | LogMin | LogMax | Unit | Exp |
|---|---|---|---|---|---|---|---|---|
| `UPS.PowerSummary.DelayBeforeShutdown` | 0x09 | feature | 32 | 0 | -1 | 2147483647 | 4097 | 0 |
| `UPS.PowerSummary.DelayBeforeStartup` | 0x0A | feature | 32 | 0 | -1 | 2147483647 | 4097 | 0 |
| `UPS.PowerSummary.RunTimeToEmpty` | 0x06 | feature | 32 | 8 | 0 | 2147483647 | 4097 | 0 |
| `PresentStatus.ACPresent` | 0x01 | feature | 1 | 0 | 0 | 1 | 0 | 0 |
| `PresentStatus.BelowRemainingCapacityLimit` | 0x01 | feature | 1 | 1 | 0 | 1 | 0 | 0 |
| `PresentStatus.Charging` | 0x01 | feature | 1 | 2 | 0 | 1 | 0 | 0 |
| `PresentStatus.Discharging` | 0x01 | feature | 1 | 4 | 0 | 1 | 0 | 0 |
| `PresentStatus.ShutdownImminent` | 0x01 | feature | 8 | 16 | 0 | 255 | 0 | 0 |
| `RemainingCapacityLimit` | 0x08 | feature | 8 | 0 | 0 | 255 | 0 | 0 |
| `PowerConverter.Output.Voltage` | 0x0E | feature | 8 | 0 | 0 | 255 | 15782177 | 7 |

Unit 4097 = 0x1001 (SI Linear, Zeit-Exponent 1) mit Unit Exponent 0 → **Rohwerte sind
unskalierte Sekunden**. `-1` ist im Deskriptor selbst als gueltiger Minimalwert deklariert, kein
Software-Zusatz. Outlet-Befund (F-11): `UPS.OutletSystem` deklariert drei Outlet-Instanzen
(`[1]`/`[2]`/`[3]`) — Outlet `[1]` (Main Outlet) traegt nur `Switchable`, `[2]`/`[3]` (PowerShare)
`SwitchOnOff`/`ECOControl`. **Keine** dieser Outlet-Collections traegt ein eigenes
`DelayBeforeShutdown`/`DelayBeforeStartup` — nur der eine globale `PowerSummary`-Countdown
existiert. Kein `DelayBeforeReboot` (0x84:0x55), kein `AutomaticRestart` im gesamten Deskriptor —
damit ist `ups.start.auto` fuer dieses Geraet nicht per HID setzbar (offen: ob die USV nach Start
Delay selbst wieder einschaltet oder eine Mindestladung verlangt, klaeren T1/T3).

`data_config.h` fuehrt `delay_shutdown`/`delay_start` als `int16_t`, obwohl der Deskriptor ein
volles 32-Bit-Feld deklariert (Pitfall 3 aus `06-RESEARCH.md`) — fuer den Wertebereich -1..600
folgenlos, zur Kenntnis genommen, kein Umbau in dieser Phase.

## NUT-Referenz

`drivers/usbhid-ups.c`, `instcmd()`: `shutdown.return` schreibt zuerst `load.on.delay`
(= `ups.delay.start`, Usage `DelayBeforeStartup`), wartet 125 ms, dann `load.off.delay`
(= `ups.delay.shutdown`, Usage `DelayBeforeShutdown`) — R1s Reihenfolge deckt sich damit exakt.
`shutdown.stayoff` schreibt `load.on.delay = -1`. `drivers/mge-hid.c`: `ups.delay.*` sind
`HU_FLAG_ABSENT` (reine Treibervariablen, kein eigener HID-Speicher), `ups.timer.*` lesen
dieselben Usages als Countdown-Readback. Die usbhid-ups-Manpage sagt zu `ondelay`: "Usually this
must be greater than offdelay", zu `offdelay`: "Usually this must be lower than ondelay" —
NUT-Defaults `offdelay=20`, `ondelay=30`.

## Luecken

1. Kein Weg, `shutdown.return` an die USV zu senden (kein Button/keine Action).
2. Kein Cancel-Weg (keine -1-Eingabe, kein `shutdown.stop`).
3. Die heutigen Number-Entities sind ein scharfer Aus-Schalter ohne Rueckweg — jede Aenderung
   schaltet die Produktivstrecke ab, inklusive des verdeckten `reboot`-Typs.
4. `update_sensors()` spiegelt den Default-ersetzten Readback zurueck in die Numbers — der
   laufende Countdown ist in HA nicht als solcher sichtbar.
5. Vorgabe-Ersatz (`EATON_SHUTDOWN_DELAY_SEC`/`EATON_STARTUP_DELAY_SEC`) verdeckt den Countdown-
   Zustand vollstaendig — `-1` sieht aus wie "20 s Vorgabe", nicht wie "kein Countdown".
6. Keine Gueltigkeitsmarke fuer den Readback: ein wegen `LOOP_BUDGET_MS` (2500 ms, nach dem
   Lesezyklus weitgehend verbraucht) uebersprungenes 0x09 laesst den zuletzt gelesenen Wert in
   `UpsData` stehen und saehe wie ein unveraenderter Zustand aus — ohne Marke nicht von einem
   frischen Ergebnis zu unterscheiden.
7. APC und CyberPower ersetzen -1 ebenfalls durch Vorgaben (`protocol_apc.cpp:~1494`,
   `protocol_cyberpower.cpp:~554/574`) — die Countdown-Readback-Semantik (D-05) gilt nur fuer
   Eaton; ein `supports_shutdown_return()`-Gate ist noetig, damit R1/R6/D-10 nicht versehentlich
   auf diese Protokolle wirken (P-03: shutdown_return, Cancel, Automatik, FSD und die neuen
   NUT-Werte gelten nur fuer Protokolle mit echtem Countdown-Readback, heute nur Eaton).
8. `runtime_minutes` ist in Minuten (`protocol_eaton.cpp:619`, `/60.0f`), die Delay-Werte in
   Sekunden — ein direkter R8-Vergleich vergleicht falsche Einheiten (Pitfall 1).
9. FSD wird von `handle_fsd()` nur quittiert, nie selbst gesetzt — der Router erkennt einen
   laufenden Countdown heute nicht ueber NUT.
10. `ups.delay.*` zeigt im NUT-Server denselben Default-ersetzten Attrappenwert wie die Sensoren.
11. Router ist NUT-Client und faehrt bei `OB LB` ueber `upsmon` herunter, auch in einer
    Testtopologie mit Router an der Wandsteckdose — ohne Absprache ein Fehlausloeser fuer T1/T2/T4.

Vorbefunde der Testsuite (vor Phase 6 bereits rot, ausdruecklich **nicht** Gegenstand dieser
Phase; tatsaechlich beobachtete Ausgabe beim Schreiben dieses Berichts):
- `tests/hid_coverage_test.sh`: 2 fehlende Tabellenzeilen (`sensor:reboot_window_remaining`,
  `sensor:recovery_errors_stage3`), Exitcode 0 trotz gemeldeter FAIL-Zeilen (Test zaehlt diese
  zwei nicht in den Exitcode).
- `tests/recovery_entkopplung_test.sh`: Pruefung 1 rot (Guard `UPS_HID_ENABLE_PORT_POWER_CYCLE`
  steht seit Plan 260829-d71/V5 auf 1, nicht mehr 0), 8 von 9 Pruefungen gruen, Exitcode 0.
- `tests/diagnose_entities_test.sh`: Pruefung 7 rot (`recovery_errors_stage3` vorhanden, obwohl
  Stufe 3 laut Testkommentar "nicht gebaut" markiert ist), 7 von 8 Pruefungen gruen, Exitcode 0.

## Gewaehlter Implementierungsweg

**06-02 (R1/R6, Button-Aktionstyp):** Neuer `UpsHidButton`-Aktionstyp `power_action` mit
`shutdown_return`/`cancel` (P-01, P-14), feste Reihenfolge `set_start_delay()` vor
`set_shutdown_delay()` fuer `shutdown_return` (R1, E-01 bestimmt die Werte), beide `-1` fuer
`cancel` (D-15). Ablehnungslogik nach P-07. `validate_button_config()` in `button.py` wird auf
"genau einer von drei" verallgemeinert (Pitfall 4).

**06-03 (D-01/D-02/D-03, Umbau der Numbers, Rohwert-Readback):** `shutdown`/`start`-Numbers
werden ESP-lokale NVS-Sollwerte (60/30 s), schreiben nicht mehr direkt in die USV; `reboot` wird
ebenfalls ESP-lokal (P-09), `set_reboot_delay()` schreibt nicht mehr in die USV. Delay-Parser
liefern den Rohwert (P-13), keine Default-Ersetzung mehr — D-03/P-02 (Gueltigkeitsmarke je
Lesezyklus). `update_sensors()` spiegelt keinen Readback mehr in die Delay-Numbers (P-10) — die
Numbers zeigen nur noch den lokalen Sollwert, den Countdown zeigt allein der Rohwert-Sensor.

**06-04 (D-06/D-07/D-08, Flankenlogik, R2-R4):** Trigger-Bedingung `ups_data_fresh() &&
is_on_battery() && is_low_battery()`, ausgewertet nach dem Lesezyklus im `update()`-Zyklus,
analog zur bestehenden LB-Sperre der Stufe 4 (`ups_hid.cpp:1128`). Boot-Fall per D-07 als
Spezialfall des Initialwerts `last_condition_seen_fresh_ = false`, abschaltbar ueber
`trigger_on_boot` (P-04). Sperre solange ein Countdown laeuft (Readback `!= -1`, D-05/D-08), kein
NVS-Merker (P-08). Automatischer Schreibzugriff ueber `defer()` im naechsten Loop-Durchlauf unter
eigener `LoopBudget::EINZELAKTION` (P-05, P-06 fuer Fehlerpfade).

**06-05 (D-10/D-11/D-20, NUT/FSD, R5, Router-Checkpoint):** `nut_server` setzt FSD in
`ups.status`, solange `0x09 != -1` (P-11); `ups.delay.*` = Soll, `ups.timer.*` = Rohwert-Readback
inkl. -1. Da D-20 den Router dauerhaft vom `nut_server` trennt, ist der Router-Umgang fuer die
Wandtests bereits entschieden (Marke `flash-b`); die eigentliche Rollout-Freigabe bleibt
Checkpoint (P-16).

**06-06 (D-13/D-14, Beobachtbarkeit, R7):** Diagnose-Entities fuer Ausloeser, Zeitpunkt,
RunTimeToEmpty beim Trigger, R8-Warnung, neue Binary-Entity "USV-Ausgang an" aus
`output_voltage_valid()` (P-12, A2 wird in T1 geprueft). Entities vor dem SET_REPORT
veroeffentlicht (P-15, D-13 — das ESP stirbt mit).

**06-07 (Gerätetests T1-T6):** T1 zuerst (D-17), an der Wandsteckdose wie T2/T4 (D-16); T3/T5 in
echter Topologie im Wartungsfenster; T6 eigene Checkliste, Produktivwert vor dem Test lesen
(D-18).

## Entscheidung E-01

Drei Varianten fuer das Verhaeltnis von Start Delay (0x0A) zu Shutdown Delay (0x09):

- **pause** (Empfehlung): Start Delay ist die Pause nach dem Abschalten. `shutdown_return`
  schreibt 0x0A = Shutdown Delay + Start Delay, danach 0x09 = Shutdown Delay. Vorgaben aus D-01
  (60/30) bleiben, R8 unveraendert, eine Fehlkonfiguration "Start kleiner als Shutdown" ist
  unmoeglich. Abweichung vom R1-Wortlaut der Wertzuordnung (0x0A traegt eine Summe); Summe ueber
  600 s wird von der bestehenden Bereichspruefung abgelehnt.
- **nut**: Start Delay woertlich nach 0x0A, Vorgabe 90 s. R1-Wortlaut und NUT-Semantik exakt,
  1:1 mit `upsc` vergleichbar. Abweichung von D-01 (Start-Vorgabe 90 statt 30); ist Start Delay
  nicht groesser als Shutdown Delay, lehnt `shutdown_return` ab (sonst bliebe der Ausgang aus).
- **wortlaut**: 0x0A = 30, 0x09 = 60 wie in D-01 beschlossen. Keine Abweichung von D-01/R1. Unter
  der NUT-Semantik bleibt der Ausgang nach dem Power-Cycle aus (nur eine Warnung im Log); zeigt
  T1 den Fehler, ist eine Neuplanung noetig.

E-01-Variante: pause
Entschieden 2026-09-16 vom Anwender: Empfehlung pause uebernommen (06-CONTEXT.md D-19).

## Risiken und offene Punkte

- **A2:** Output Voltage als Quelle fuer "USV-Ausgang an" (D-14) ist nicht am Geraet gegen echte
  Abschalt-/Einschalt-Flanken verifiziert — Pruefung in T1.
- **A3:** `battery.charge.restart` (Mindestladung fuer automatischen Restart) ist per HID nicht
  steuerbar (kein `AutomaticRestart` im Deskriptor). Ob die USV intern trotzdem eine
  Mindestladung durchsetzt, klaeren nur T1/T3, nicht der Deskriptor.
- **Zeitgeber-Semantik von `DelayBeforeStartup`:** ob der Zeitgeber ab dem Schreibbefehl oder ab
  der tatsaechlichen Abschaltung laeuft, ist nicht gemessen — Grundlage fuer E-01, geklaert erst
  durch T1.
- Router erhaelt laut D-20 kein FSD mehr (NUT am Router dauerhaft deaktiviert); der
  Router-Umgang fuer die Wandsteckdosen-Tests ist damit in 06-05 bereits entschieden
  (Marke `flash-b`), die Rollout-Freigabe selbst bleibt ein eigener Checkpoint.
- D-12: Router-/upsmon-Konfiguration bleibt in dieser Phase aussen vor — nicht lesen, nicht
  rechnen, nicht aendern.
- D-09: Zusammenspiel mit der LB-Sperre der Erholungsstufe 4 (`01-CONTEXT.md` D-07) wird in
  06-04 geprueft, nicht geaendert.
