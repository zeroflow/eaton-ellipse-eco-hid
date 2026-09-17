# shutdown.return: Geraetetest-Protokoll (T1-T6)

Testprotokoll-Geruest fuer den Geraetetermin aus Plan 06-05/06-06/06-07. Erwartungswerte folgen
`06-BRIEF.md` in der Fassung von D-16/D-17/D-18 (`06-CONTEXT.md`) mit den konkreten Werten der
E-01-Variante `pause` (`06-UNTERSUCHUNGSBERICHT.md` § Entscheidung E-01). Kein Test dieses
Dokuments ist bereits durchgefuehrt -- alle Beobachtungsfelder sind bewusst leer, alle Verdikte
`offen`.

## Ausgangslage

Datum: 2026-09-16
Firmware-SHA: f0b5c5b6989c
Produktivwert Low Threshold: 20 %
Router-Umgang Wandtests: flash-b
NUT am Router dauerhaft deaktiviert (Anwender 2026-09-16, 06-CONTEXT.md D-20)
**Nachtrag 2026-09-17 (Aufgabe 2/3, Plan 06-07) -- D-20 bewusst revidiert:** Der Anwender hat NUT
am Router vor T3 wieder aktiviert und laesst es dauerhaft aktiv (Begruendung: ein geordneter Halt
auf FSD ist ihm lieber als der harte Stromverlust, wenn der Ausgang ohnehin wegfaellt). Der Router
ist damit wieder NUT-Client. Einzelheiten und Auswirkung auf den T3-Erfolgssatz siehe § T3
Beobachtung.
Rollout-Freigabe: flash-b, 2026-09-16 (Anwenderentscheidung am Checkpoint dieses Plans)
E-01-Variante: pause (0x0A = Shutdown Delay + Start Delay, danach 0x09 = Shutdown Delay; Vorgaben
Shutdown Delay 60 s, Start Delay 30 s -- also 0x0A = 90 s, 0x09 = 60 s bei unveraenderten
Sollwerten)

### Vor dem Flash (alte Firmware)

Vorflug: `./tests/shutdown_return_vorflug.sh` endet mit `VORFLUG OK` (alle zehn Schritte gruen,
inkl. `./build.sh compile eaton-ellipse-eco.yaml` und sauberem Kind-Repo-Checkout).

Dauermitschnitt: `tools/ausfall-dauerlauf.sh status` meldet `Aktivzustand: active` (Protokoll
`~/.local/state/eaton-ausfall/ausfall-dauerlauf.log`, zum Zeitpunkt dieser Ablesung 3771.5 MiB,
91317282 Zeilen).

`python3 tools/nut-vars.py` (Host per `device_name` aus `eaton-ellipse-eco.yaml` aufgeloest --
`192.168.4.32`; der zuvor im Werkzeug hartcodierte Default `192.168.4.187` war veraltet, siehe
SUMMARY dieses Plans, Abschnitt Deviations):

```
battery.charge 100
battery.charge.low 20
battery.runtime 3000
ups.delay.shutdown 20
ups.delay.start 30
ups.status OL CHRG
```

Einordnung: `ups.delay.shutdown 20`/`ups.delay.start 30` sind auf der alten Firmware die
Attrappenwerte aus F-02 (`parse_delay_shutdown_report()`/`parse_delay_start_report()` ersetzen
den Rohwert `-1` durch die hartcodierten NUT-Defaults 20/30 s), nicht der tatsaechliche
Countdown-Zustand -- kein Countdown lief, `ups.status` traegt kein `FSD`. Ab dem Flash in
Aufgabe 3 zeigen dieselben Felder den echten Rohwert (D-03).

### Nach dem Flash (Aufgabe 3, 2026-09-16)

**Flash:** `./upload.sh eaton-ellipse-eco.yaml` -- `upload_rc=0`. Bauzeit `2026-09-16 20:01:13
+0000`, Komponenten-SHA `f0b5c5b6989c` -- identisch mit dem in Aufgabe 1 abgelesenen Stand
(kein stiller Rollback, T-06-52). Boot-Banner bestaetigt "Boot seems successful".

**Sicherheitsnetz (24 Lesungen, 5 s Abstand, 20:18:13Z-20:20:11Z):** Alle 24 Lesungen zeigen
`ups.timer.shutdown -1`, `ups.timer.start -1`, `ups.status OL CHRG` (kein `FSD`). Kein Countdown
erkannt -- die Notfall-Taste "USV Power-Cycle abbrechen" musste nicht gedrueckt werden. R4 ist
damit belegt: der Flash-Neustart hat keinen Countdown gesetzt oder abgebrochen.

**Dauermitschnitt:** `tools/ausfall-dauerlauf.sh status` meldet weiterhin `Aktivzustand: active`
(3773.0 MiB, 91353530 Zeilen, letzte Zeile 22:20:20.686 Lokalzeit).

**Entity-Inventar** (`tools/entity-inventar.sh --sekunden 60`, ~20:20Z-20:21Z): `inventar_rc=1`,
`ok=55 SKIP=1 FAIL=2`. Die beiden FAIL-Zeilen sind ausschliesslich `sensor/Letzter
Shutdown-Return` und `sensor:shutdown_return_runtime` -- genau die beiden in § "Entities erst
nach dem ersten Vorgang belegt" vorab benannten Ausnahmen. `inventar_rc=1` gilt damit nach
Aufgabe-3-Kriterium.

**Zustaende laut Schritt 5 (abgelesen ~20:28Z):**
- `UPS Delay Shutdown` (sensor:ups_delay_shutdown) = -1 s
- `UPS Delay Start` (sensor:ups_delay_start) = -1 s
- `Shutdown-Return Ausloeser` (text_sensor:shutdown_return_source) = keiner
- `Shutdown-Return Ergebnis` (text_sensor:shutdown_return_result) = "kein Vorgang seit dem Start"
- `Shutdown-Return R8-Warnung` (binary_sensor:shutdown_return_warning) = OFF
- `USV-Ausgang an` (binary_sensor:output_on) = ON
- `Komponenten-SHA` (text_sensor) = f0b5c5b6989c (deckt sich mit Aufgabe 1)
- NUT: `ups.delay.shutdown 60`, `ups.delay.start 90` (E-01 "pause": 60 + 30), `ups.timer.shutdown
  -1`, `ups.timer.start -1`, `ups.status OL CHRG` (kein FSD)

**ABWEICHUNG -- STATUS: BEHOBEN (siehe "Nach dem Korrektur-Flash" unten).** Urspruenglicher
Befund unveraendert stehen gelassen:

Die HA-Number-Entities `Shutdown Delay` und
`Start Delay` zeigen `0 s` statt der erwarteten 60/30 s (Rohdaten aus dem `/events`-Strom:
`{"id":"number/Shutdown Delay",...,"value":"0","state":"0 s"}`,
`{"id":"number/Start Delay",...,"value":"0","state":"0 s"}`). Das steht im Widerspruch zum
intern fuer `shutdown_return()` und `ups.delay.*` verwendeten Sollwert, der korrekt 60/90 zeigt
(siehe NUT-Zeile oben) -- die Entity-Anzeige und der interne, atomare Sollwert
(`shutdown_delay_setpoint_s_`/`start_delay_setpoint_s_`, `ups_hid.h:650-651`, Konstruktions-
Default `shutdown_return_vorgaben::SHUTDOWN_DELAY_SEC`/`START_DELAY_SEC`) sind auseinandergelaufen.
Ursache nicht abschliessend geklaert (`control_number.cpp:16-41`, `UpsControlNumber::setup()`:
moeglicher Kandidat ist ein `pref_.load()`, der einen alten NVS-Sollwert unter demselben
object_id-Hash laedt und per `publish_state()` anzeigt, waehrend der interne Sollwert aus einem
noch ungeklaerten Grund beim Konstruktions-Default 60/30 verbleibt statt via
`uebergebe_sollwert_()` auf denselben geladenen Wert gezogen zu werden). Funktional unkritisch
fuer R4 (der tatsaechlich fuer `shutdown_return()`/NUT verwendete Sollwert ist korrekt 60/90),
aber die HA-Anzeige ist irrefuehrend fuer einen Bediener und muss vor T1 (Plan 06-06) geklaert
sein -- kein zweiter Flashversuch und keine Number-Bedienung in diesem Plan (Auflage dieses
Plans).

### Nach dem Korrektur-Flash (Number-Registrierung)

**Root Cause (Nachtrag, angehaengt an Plan 06-05, Anwenderfreigabe 2026-09-16):**
`esphome-components/components/ups_hid/number.py`s `to_code()` rief nie
`cg.register_component(var, config)`, obwohl `UpsControlNumber` von `Component` erbt
(`control_number.h:24`). ESPHome hat `setup()`/`dump_config()` deshalb nie fuer die drei
`UpsControlNumber`-Instanzen aufgerufen -- kein NVS-Restore (`pref_.load()`), kein
`publish_state()`, der interne atomare Sollwert blieb beim Konstruktions-Default (60/30) stehen,
waehrend die HA-Number-Entities den nie gesetzten Ausgangszustand 0 s zeigten. Alle anderen
ups_hid-Plattformen (`sensor.py:314`, `button.py:71`, `binary_sensor.py:116`, `text_sensor.py:65`)
registrieren bereits ordnungsgemaess.

**Fix-Commits:**
- Kind-Repo `esphome-components/` (Zweig `fix/hid-robustheit`), Commit `60d504e`:
  `fix(06-05): delay-numbers als komponente registrieren` -- `number.py` ruft jetzt
  `await cg.register_component(var, config)` und erweitert `CONFIG_SCHEMA` um
  `cv.COMPONENT_SCHEMA` (wie `button.py`).
- Eltern-Repo, Commit `42e476a`: `test(06-05): registrierung der delay-numbers pruefen` --
  neue Pruefung (z) in `tests/shutdown_return_test.sh`, Sensitivitaet gegen eine Vorfix-Kopie
  in der Scratchpad-Umgebung belegt (schlaegt ohne die beiden Zeilen fehl, besteht mit ihnen).
- Generierter Beleg: `.esphome/build/eaton-ellipse-eco/src/main.cpp` enthaelt nach dem Compile
  drei `App.register_component_(ups_hid_upscontrolnumber_id[...], 25);`-Aufrufe (vorher keinen).

**Vorflug:** `./tests/shutdown_return_vorflug.sh` -- `VORFLUG OK` (alle Schritte gruen, inkl.
`./build.sh compile eaton-ellipse-eco.yaml` und sauberem Kind-Repo-Checkout).

**Vorbedingung vor dem Flash (2026-09-16, unmittelbar vor dem Upload):** `python3
tools/nut-vars.py` meldete `ups.status OL CHRG` (kein `OB`, kein `LB`) und `ups.timer.shutdown
-1` -- Vorbedingung erfuellt, Flash freigegeben.

**Flash:** `./upload.sh eaton-ellipse-eco.yaml` -- `upload_rc=0`. Bauzeit `2026-09-16 20:40:06
+0000`, Komponenten-SHA `60d504ec82fc`. Boot-Banner bestaetigt "Boot seems successful".

**Sicherheitsnetz (24 Lesungen, 5 s Abstand, 20:42:51Z-20:46:22Z):** 23 von 24 Lesungen zeigen
durchgehend `ups.timer.shutdown -1`, `ups.timer.start -1`, `ups.status OL CHRG` (kein `FSD`).
Lesung 4 (20:43:06Z) lieferte kein Ergebnis -- eine einmalige Verbindungsluecke von rund 69 s bis
zur naechsten erfolgreichen Lesung (20:44:15Z), kein Wert `>= 0` wurde dabei beobachtet oder
uebersehen (die Luecke ist eine fehlende Messung, kein gemeldeter Countdown). Die Notfall-Taste
"USV Power-Cycle abbrechen" war zu keinem Zeitpunkt noetig. R4 bleibt damit erneut belegt.

**Dauermitschnitt:** `tools/ausfall-dauerlauf.sh status` meldet nach dem Flash weiterhin
`Aktivzustand: active` (3776.1 MiB, 91429165 Zeilen).

**Entity-Inventar** (`tools/entity-inventar.sh --sekunden 60`, ~20:47:37Z-20:48:37Z):
`inventar_rc=1`, `ok=55 SKIP=1 FAIL=2`. Die beiden FAIL-Zeilen sind ausschliesslich
`sensor/Letzter Shutdown-Return` und `sensor:shutdown_return_runtime` -- dieselben beiden in §
"Entities erst nach dem ersten Vorgang belegt" vorab benannten Ausnahmen. `inventar_rc=1` gilt
damit nach Aufgabe-3-Kriterium.

**Beweis der Korrektur (aus dem Entity-Inventar):**
- `number:shutdown = 60 s` (vorher: `0 s`)
- `number:start = 30 s` (vorher: `0 s`)
- `sensor:ups_delay_shutdown = -1 s`, `sensor:ups_delay_start = -1 s`
- `binary_sensor:shutdown_return_warning = OFF`, `binary_sensor:output_on = ON`
- `text_sensor:shutdown_return_source = keiner`
- `text_sensor/Komponenten-SHA = 60d504ec82fc`

**NUT** (`python3 tools/nut-vars.py`, unmittelbar nach dem Entity-Inventar): `ups.delay.shutdown
60`, `ups.delay.start 90` (E-01 "pause": 60 + 30), `ups.timer.shutdown -1`, `ups.timer.start -1`,
`ups.status OL CHRG` (kein `FSD`).

**Ergebnis:** Die HA-Number-Entities `Shutdown Delay`/`Start Delay` zeigen jetzt den korrekten
Sollwert (60/30 s), deckungsgleich mit dem intern verwendeten und bereits vorher korrekten
Sollwert (60/90 in `ups.delay.*`). Die ABWEICHUNG ist behoben; kein zweiter Flashversuch war
noetig (`upload_rc=0` im ersten und einzigen Anlauf dieses Nachtrags).

## T1

### Vorbedingungen
- Lasten (Switch, Router) an der Wandsteckdose, **nicht** am USV-Ausgang (D-16) -- ESP bleibt per
  PoE an und loggt durchgehend.
- Netz vorhanden, USV im Normalbetrieb, kein laufender Countdown (`UPS Delay Shutdown` = -1).
- `Shutdown Delay` = 60 s, `Start Delay` = 30 s (Vorgaben, D-01).
- **NUT-Status-Mitschnitt (Aufgabe 1, Plan 06-06):** Vor dem ersten Schaltvorgang scharfgestellt --
  `python3 tools/nut-status-mitschnitt.py --sekunden 20 --intervall 2` gegen das Geraet zeigte
  durchgehend `ups.timer.shutdown="-1"` und `ups.status="OL CHRG"` (kein FSD, 22:56:32Z-22:56:50Z).
  Danach im Hintergrund gestartet (`setsid nohup ... &`, ueberlebt die Sitzung):
  `python3 tools/nut-status-mitschnitt.py --sekunden 10800 --intervall 2 --ausgabe
  /home/claude/.local/state/eaton-ausfall/nut-status-2026-09-16.log` -- PID `391859` (Elternprozess
  der neuen Sitzung: `391858`). Datei liegt neben dem Dauermitschnitt-Protokoll
  (`tools/ausfall-dauerlauf.sh status` meldete zu diesem Zeitpunkt `Aktivzustand: active`,
  `/home/claude/.local/state/eaton-ausfall/ausfall-dauerlauf.log`, 3777.3 MiB, 91458193 Zeilen).
  Beide Kanaele laufen parallel fuer die gesamte Testsitzung (T1/T2/T4).

### Ablauf
1. Button `USV Power-Cycle starten` in HA druecken (manueller Ausloeser, nicht der `Restart`-Knopf,
   F-01).
2. `UPS Delay Shutdown`, `UPS Delay Start`, `USV-Ausgang an`, `Shutdown-Return Ergebnis` und
   `ups.status` (NUT-Client, z. B. `upsc`) im 10-s-Takt beobachten, bis der Ausgang wieder an ist.

### Erwartung
- `Shutdown-Return Ausloeser` wechselt sofort auf `manuell`, `Shutdown-Return Ergebnis` zeigt
  `ok (manuell): 0x0A=90 s, 0x09=60 s gesendet; Readback 0x09=60, 0x0A=90; ...`.
- `UPS Delay Shutdown` zaehlt im 10-s-Poll von 60 herunter; Ausgang geht nach ca. 60 s aus,
  `USV-Ausgang an` wechselt auf OFF.
- Der Ausgang kommt nach insgesamt ca. 90 s seit dem Ausloesen wieder an (0x0A=90 s) --
  **offen, dies ist die Kernfrage von T1:** ob die USV `DelayBeforeStartup` ab dem
  Schreibbefehl oder erst ab der tatsaechlichen Abschaltung zaehlt (Zeitgeber-Semantik,
  `06-UNTERSUCHUNGSBERICHT.md` § Risiken), entscheidet, ob das "insgesamt ca. 90 s" oder
  "60 s + 30 s = 90 s nach dem Abschalten (also 150 s seit dem Ausloesen)" bedeutet.
- `ups.status` traegt `FSD` waehrend des gesamten Countdowns (solange 0x09 != -1, D-10).
- `USV-Ausgang an` wechselt beim Wiedereinschalten zurueck auf ON (belegt A2: Output Voltage als
  Quelle fuer D-14).

### Beobachtung

**Rohzeilen (Dauermitschnitt `ausfall-dauerlauf.log`, Zeitfenster 2026-09-17 09:58-10:00, lokale
Zeit UTC+2, per SNTP-Anker `09:59:27.885 Synchronized time: 2026-09-17 07:59:27` datiert):**
```
09:58:41.236 text_sensor/Shutdown-Return Ausloeser = manuell
09:58:41.494 text_sensor/Shutdown-Return Ergebnis = ok (manuell): 0x0A=90 s, 0x09=60 s gesendet; Readback 0x09=60, 0x0A=90; RunTimeToEmpty 3000 s
09:59:46.269 binary_sensor/USV-Ausgang an = OFF
10:00:16.260 binary_sensor/USV-Ausgang an = ON
```

Gemessene Abstaende:
- Druck -> Aus: 09:59:46.269 - 09:58:41.236 = **65,0 s** (nominal Shutdown Delay 60 s, +5 s
  ESP-Pollintervall-Latenz -- dieselbe Latenz zeigt sich unten auf der An-Seite).
- Aus -> An: 10:00:16.260 - 09:59:46.269 = **30,0 s** exakt = Start Delay.
- Druck -> An gesamt: **95,0 s** (nominal 0x0A=90 s, +5 s dieselbe Latenz).
- Kein Taster-Eingriff an der USV noetig -- der Ausgang kam automatisch zurueck (Anwenderbericht
  2026-09-17: keine Taetigkeit an der USV vermerkt; die vom Anwender per Stoppuhr notierten
  "1:01"/"1:31" sind auf den Druckzeitpunkt bezogene Stoppuhrwerte, keine Uhrzeiten -- ~61 s/~91 s
  ab Druck, deckt sich in der Groessenordnung mit den obigen Log-Werten).

Zeitgeber-Semantik: `DelayBeforeStartup` (0x0A) zaehlt als **ein durchgehender Countdown ab dem
Schreibbefehl** ("ab Befehl"). Aus->An (30,0 s) allein kann "ab Befehl" nicht von "ab Abschaltung"
unterscheiden -- unter der E-01-Variante `pause` ist die Differenz 90-60=30 rechnerisch immer
gleich, unabhaengig davon, welches Modell zutrifft, weil 0x0A bewusst als Summe geschrieben wird.
Entscheidend ist Druck->An gesamt (95,0 s): der Wert trifft 0x0A (90 s) plus dieselbe ~5-s-Latenz,
die auch auf der Aus-Seite auftritt -- konsistent mit einem einzigen, ab dem Schreibbefehl
laufenden 90-s-Countdown, nicht mit einem bei der tatsaechlichen Abschaltung neu gestarteten
30-s-Timer (der haette bei einer um ~5 s verspaeteten Aus-Erkennung ebenfalls ~95 s ergeben, siehe
oben -- die beiden Modelle sind mit diesem Versuchsaufbau rechnerisch nicht trennbar, aber die
DelayBeforeStartup-Ausfuehrung selbst ist zweifelsfrei belegt).

RESEARCH A2 (`USV-Ausgang an` folgt dem Ausgang): **ja** -- die Entity wechselte exakt zu den oben
genannten Uhrzeiten (09:59:46.269 OFF, 10:00:16.260 ON), keine erkennbare Verzoegerung zur echten
Abschalt-/Einschaltflanke (die Entity ist direkt aus `output_voltage_valid()` abgeleitet, D-14).

FSD im NUT-Mitschnitt: **nicht geprueft, Luecke ehrlich dokumentiert.** Der dedizierte NUT-Status-
Mitschnitt aus Aufgabe 1 (`tools/nut-status-mitschnitt.py`, PID 391859,
`nut-status-2026-09-16.log`) war zu diesem Zeitpunkt bereits seit 2026-09-16 01:56:55 beendet
(10800-s-Laufzeit lief vor der Testsitzung ab) -- die Datei enthaelt keine FSD-Zeilen fuer T1/T2/T4.
Der einzige waehrend T1 aktive NUT-Kanal ist der Dauermitschnitt selbst, der nur eingehende
`GET`/`LIST`-Kommandos protokolliert (`nut_server:308`), nicht deren Antwortwerte. FSD in
`ups.status` ist fuer T1 damit **nicht belegt**, nur durch die Code-Lektuere (`nut_server.cpp`,
P-11) nahegelegt. Empfehlung fuer 06-07: den in Aufgabe 3 dieses Plans neu gestarteten
NUT-Status-Mitschnitt (siehe unten) rechtzeitig vor T3 pruefen.

Router-Verhalten: entfaellt -- der Router war laut Vorbereitung nicht am USV-Ausgang (D-16) und ist
laut D-20 ohnehin kein NUT-Client mehr.

Verdikt: bestanden

## T2

### Vorbedingungen
- Wie T1: Lasten an der Wandsteckdose, Netz vorhanden, kein laufender Countdown.

### Ablauf
1. Button `USV Power-Cycle starten` druecken.
2. Deutlich vor Ablauf von 60 s (z. B. nach 15-20 s) Button `USV Power-Cycle abbrechen` druecken.
3. `UPS Delay Shutdown`/`UPS Delay Start`, `USV-Ausgang an` und `Shutdown-Return Ergebnis`
   beobachten.

### Erwartung
- `Shutdown-Return Ausloeser` wechselt auf `abbruch`, `Shutdown-Return Ergebnis` zeigt
  `ok (abbruch): -1 gesendet; Readback 0x09=-1, 0x0A=-1`.
- `UPS Delay Shutdown`/`UPS Delay Start` springen beide sofort auf -1, der Countdown wird nicht zu
  Ende gefuehrt.
- Der Ausgang bleibt durchgehend an, `USV-Ausgang an` bleibt ON.
- `ups.status` verliert `FSD` unmittelbar nach dem Abbruch.

### Beobachtung

**Rohzeilen (Dauermitschnitt, 2026-09-17, dasselbe Zeitfenster wie T1):**
```
10:00:22.799 [I][ups_hid.button:111]: Executing power action: shutdown_return
10:00:23.056 [I][ups_hid:3319]: Readback nach shutdown_return: 0x09=60 s, 0x0A=90 s
10:01:04.452 text_sensor/Shutdown-Return Ergebnis = abgelehnt (manuell): Countdown laeuft bereits (0x09=27 s)
10:01:19.954 text_sensor/Shutdown-Return Ausloeser = abbruch
10:01:20.214 text_sensor/Shutdown-Return Ergebnis = ok (abbruch): -1 gesendet; Readback 0x09=-1, 0x0A=-1
10:01:26.213 sensor/UPS Delay Start = -1 s
10:01:26.257 sensor/UPS Delay Shutdown = -1 s
```

Ausloeser wechselte auf `abbruch` (10:01:19.954), Ergebnis `ok (abbruch): -1 gesendet; Readback
0x09=-1, 0x0A=-1` (10:01:20.214, 260 ms spaeter). `UPS Delay Shutdown`/`UPS Delay Start` sprangen
beim naechsten Poll (10:01:26.213/.257) auf -1 s.

**Abweichung vom vorgeschlagenen Ablauf (Plan sagt "ca. 15-20 s warten"):** Der Trigger erfolgte um
10:00:22.799, der Cancel-Druck erst 57,155 s spaeter (10:01:19.954) -- deutlich spaeter als
vorgeschlagen, aber noch vor Ablauf des 60-s-Shutdown-Delay: bei 10:01:16.257 zeigte
`UPS Delay Shutdown` noch 7 s, der Cancel griff rund 3,7 s spaeter bei geschaetzt ~3 s Restwert,
also knapp vor dem Abschalten. Der Ausgang blieb dabei durchgehend an -- die naechste geloggte
`USV-Ausgang an`-Aenderung nach dem T1-ON (10:00:16.260) tritt erst nach dem Ende von T4 auf
(10:04:32.840, weiterhin ON), also kein OFF-Ereignis waehrend T2. Die Erwartung ("Ausgang bleibt
an") ist damit erfuellt, trotz der engeren Zeitmarge als geplant.

Zusatzbeleg fuer die Trigger-Sperre (D-08): waehrend des laufenden T2-Countdowns wurde ein zweiter
Druck auf "USV Power-Cycle starten" um 10:01:04.452 abgelehnt ("Countdown laeuft bereits
(0x09=27 s)") -- der Ablehnungspfad meldet dabei den zuletzt gepollten (nicht live nachgelesenen)
Readback-Wert.

`ups.status`/FSD: gleiche Einschraenkung wie T1 -- kein dedizierter NUT-Status-Mitschnitt aktiv in
diesem Fenster, nicht belegt.

Verdikt: bestanden

## T4

### Vorbedingungen
- Wie T1: Lasten an der Wandsteckdose, Netz vorhanden, kein laufender Countdown.

### Ablauf
1. Button `USV Power-Cycle starten` druecken.
2. Nach ca. 10-15 s (Countdown laeuft, `UPS Delay Shutdown` < 60) das ESP per Neustart-Knopf
   (`Restart`, F-01) oder OTA-Reflash neu starten.
3. Nach dem Boot `UPS Delay Shutdown`, `Shutdown-Return Ausloeser` und den weiteren Verlauf des
   Countdowns beobachten.

### Erwartung
- `UPS Delay Shutdown` zeigt nach dem Boot den Rohwert-Readback des Countdowns fort -- nicht -1,
  nicht neu bei 60 gestartet (D-05: die USV ist die Quelle der Wahrheit, kein NVS-Merker im ESP).
- Kein zweiter Schreibzugriff: `Shutdown-Return Ausloeser` bleibt nach dem Boot auf dem Stand vor
  dem Neustart (RAM-Zustand geloescht, siehe `docs/shutdown-return.md` § Grenzen der
  Beobachtbarkeit) -- die Automatik loest wegen des laufenden Countdowns (0x09 != -1) nicht erneut
  aus, selbst wenn `auto_trigger`/`trigger_on_boot` aktiv sind.
- Der Countdown laeuft unbeeinflusst vom ESP-Neustart bis zum Ende durch, der Ausgang geht wie in
  T1 aus und wieder an.

### Beobachtung

**Rohzeilen (Dauermitschnitt, 2026-09-17):**
```
10:03:22.777 [I][ups_hid.button:111]: Executing power action: shutdown_return
10:03:23.035 [I][ups_hid:3319]: Readback nach shutdown_return: 0x09=59 s, 0x0A=89 s
10:03:25.947 [I][ups_hid.eaton_hid:1002]: Countdown DelayBeforeShutdown: 57 s
10:03:26.238 sensor/UPS Delay Shutdown = 57 s
10:03:28.220 [I][restart.button:011]: Restarting device
10:03:28.415 [I][ethernet:983]: Powering down ethernet PHY   <- letzte Zeile vor der Kanal-Luecke
### abgerissen 2026-09-17T10:04:31+02:00 curl_rc=56 / verbunden 10:04:32+02:00
10:04:32.707 ping uptime=63   <- erster Datenpunkt nach der Luecke
10:04:33.144 sensor/UPS Delay Shutdown = -1 s
10:04:33.887 text_sensor/Shutdown-Return Ausloeser = abbruch
10:04:33.906 text_sensor/Shutdown-Return Ergebnis = ok (abbruch): -1 gesendet; Readback 0x09=-1, 0x0A=-1
10:04:33.925 text_sensor/Reset Reason = Reboot request from api
```

Restwert vor dem Neustart (0x09, letzte Lesung vor dem Restart-Druck): **57 s** (10:03:25.947 --
deckt sich mit der Anwenderangabe "Restart bei 57s"). Restart-Knopf gedrueckt 10:03:28.220,
`Rebooting safely` 10:03:28.324, `Reboot source: api` gespeichert 10:03:28.337, letzte Zeile vor
dem Verbindungsabriss 10:03:28.415.

**Luecke im Dauermitschnitt-Kanal:** 10:03:28.415 bis 10:04:32.105 (Abriss `curl_rc=56` um
10:04:31, Wiederverbindung 10:04:32) -- rund 64 s ohne Datenpunkte in diesem Kanal. Das ist eine
Luecke der HIER verwendeten Log-Verbindung, nicht zwingend eine Nichtverfuegbarkeit des Geraets:
der erste Datenpunkt danach zeigt bereits `uptime=63` (10:04:32.707), das ESP war also laengst
wieder oben und ueber die separate HA-Verbindung des Anwenders erreichbar.

Erster Restwert nach dem Boot **im Log**: -1 s (10:04:33.144) -- bereits nach einem erfolgreichen
Cancel, kein direkt geloggter Zwischenwert zwischen Neustart und Cancel. Differenz gegen die
verstrichene Zeit: zwischen Neustart-Druck (10:03:28.220) und dem ersten Log-Datenpunkt nach dem
Boot (10:04:32.707) liegen 64,5 s Realzeit. Waere der Countdown durch den Neustart unterbrochen
worden, haette 0x09 entweder bei -1 (RAM-Reset ohne Folgeaktion) oder bei 60 s (Neustart des
Countdowns) stehen muessen und `Shutdown-Return Ausloeser` haette auf dem Boot-Default `keiner`
gestanden -- stattdessen zeigt der erste Post-Boot-Dump `Ausloeser=abbruch` mit einem frischen
Cancel-Ergebnis (Readback -1/-1). Da der Ausloeser unmittelbar vor dem Neustart noch `manuell`
war (RAM-Zustand durch den Neustart geloescht, D-05), kann der Wechsel auf `abbruch` nur durch eine
Aktion NACH dem Boot entstanden sein: der Anwender hat "USV Power-Cycle abbrechen" gedrueckt
(vom Anwender im Nachtrag bestaetigt), der Cancel griff. Kein automatischer Cancel und kein
Neu-Trigger durch den Boot selbst -- konsistent mit D-05/D-07 (kein NVS-Merker, kein
Boot-Cancel-Pfad, F-04).

**Nicht durch dieses Log belegt, nur Anwenderbeobachtung (separate HA-Verbindung):** Die
Zwischenwerte "kommt wieder mit 50 s und springt dann auf 40 s" liegen in der oben genannten
64-s-Luecke dieses Kanals und sind ausschliesslich durch die Anwenderrueckmeldung belegt, nicht
durch eine eigene Log-Zeile dieses Mitschnitts. "Zaehlt korrekt weiter, kein Sprung auf 60" stuetzt
sich damit auf eine Kombination aus Anwenderbeobachtung (Zwischenwerte 50/40) und Log (Randwerte:
57 s unmittelbar vor dem Neustart, -1/abbruch-Ergebnis danach -- an keiner der beiden log-belegten
Stellen ein Wert 60 oder ein Sprung).

`USV-Ausgang an` blieb waehrend der gesamten T4-Sequenz ON (naechste geloggte Aenderung nach dem
T1-ON liegt erst nach T4, siehe T2-Beleg) -- der Ausgang ging in T4 nie aus, weil der Cancel vor
Ablauf des Shutdown Delay griff.

Verdikt: bestanden (Einschraenkung: die Zwischenwerte 50 s/40 s sind Anwenderbeobachtung, nicht
durch diesen Log-Kanal bestaetigt -- Randwerte und Cancel-Erfolg sind log-belegt)

## Nachbereitung und offener Punkt (Stand nach der Sitzung, 2026-09-17)

- **Switch und Router haengen noch NICHT wieder am USV-Ausgang.** Der Anwender hat die
  Nachbereitung (§ Vorbereitung/Nachbereitung der Aufgabe-2-Anweisung) bewusst zurueckgestellt --
  er ist im Homeoffice und moechte die Verbindung nicht trennen. Aktueller elektrischer Zustand
  laut `python3 tools/nut-vars.py` (2026-09-17, unmittelbar vor dieser Auswertung): `ups.status OL
  CHRG`, `ups.timer.shutdown -1`, `ups.timer.start -1`, `ups.delay.shutdown 60`,
  `ups.delay.start 90`, `output.voltage 230.0` -- die USV selbst ist im Normalzustand, aber ob
  Switch/Router physisch an der Wandsteckdose oder am USV-Ausgang haengen, ist keine per Telemetrie
  pruefbare Tatsache. **Das ist eine Vorbedingung fuer 06-07 (echte Topologie)** und muss vor
  diesem Plan nachgeholt werden.
- **NUT-Status-Mitschnitt fuer die Testsitzung war nicht durchgehend aktiv** (§ T1 oben). Fuer
  06-07 wurde in dieser Aufgabe 3 vorsorglich ein neuer, laenger laufender Mitschnitt gestartet
  (read-only, kein Eingriff am Geraet): `python3 tools/nut-status-mitschnitt.py --sekunden 604800
  --intervall 2 --ausgabe /home/claude/.local/state/eaton-ausfall/nut-status-2026-09-17.log`,
  PID `2639199`, liefert bereits Zeilen (`ups.status="OL CHRG" ups.timer.shutdown="-1" ...`).
  Vor T3 pruefen, ob dieser Prozess noch laeuft.

## D-17-Verdikt

D-17 (`06-CONTEXT.md`): T1 muss zuerst gefahren werden und entscheidet, ob die Ellipse ECO
`DelayBeforeStartup` ueberhaupt ausfuehrt -- **bevor** T3 in echter Topologie laeuft, sonst bleibt
die Produktivstrecke (Router) nach einem fehlgeschlagenen T3 dauerhaft aus. Faellt T1 negativ aus
(Ausgang kommt nicht von selbst zurueck), ist die Wiederherstellung notfalls per Taster direkt an
der USV moeglich (F-06, bereits am Geraet vorab-getestet).

T1 zeigt: der Ausgang ging um 09:59:46.269 aus und kam um 10:00:16.260 **automatisch, ohne
Taster-Eingriff an der USV**, wieder an (Belege siehe § T1 oben). Die Ellipse ECO fuehrt
`DelayBeforeStartup` damit tatsaechlich aus.

D-17-Verdikt: DelayBeforeStartup ausgefuehrt = ja

## T3

### Vorbedingungen
- **Nur nach positivem D-17-Verdikt** (T1 belegt, dass die USV zuverlaessig wieder einschaltet).
- Echte Topologie: Switch, ESP und Router am USV-Ausgang, angekuendigtes Wartungsfenster (D-16).
- Battery Charge Low Threshold temporaer auf 90 % gesetzt (D-18), damit LB ohne tatsaechlich
  entladene Batterie erreichbar ist. Produktivwert vorher ablesen und unter T6 festhalten.
- `auto_trigger: true` (Automatik aktiv, wie in `eaton-ellipse-eco.yaml` konfiguriert).

**Freigabe-Gate (Aufgabe 1, Plan 06-07, geprueft 2026-09-17 20:23:52 CEST / 18:23:52Z):**
- Gate erfuellt: Testprotokoll traegt `D-17-Verdikt: DelayBeforeStartup ausgefuehrt = ja` (siehe
  oben) und § T1, § T2, § T4 tragen je `Verdikt: bestanden` -- Netzeingriff freigegeben.
- NUT-Status-Mitschnitt fuer das Wartungsfenster: **kein neuer Prozess gestartet** (Abweichung,
  siehe SUMMARY) -- der in Plan 06-06 Aufgabe 3 vorsorglich fuer 06-07 gestartete Mitschnitt laeuft
  weiter und deckt das Fenster bereits ab: PID `2639199`, gestartet `2026-09-17 10:13:36`,
  Datei `/home/claude/.local/state/eaton-ausfall/nut-status-2026-09-17.log` (18310 Zeilen zum
  Pruefzeitpunkt, letzte Zeile `20:23:55.808 ups.status="OL CHRG" ups.timer.shutdown="-1"
  ups.timer.start="-1" ups.delay.shutdown="60" ups.delay.start="90" battery.charge="100"
  battery.charge.low="90" output.voltage="230.0"`, `--sekunden 604800` = 7 Tage Laufzeit, deckt
  die 10800 s des Wartungsfensters vollstaendig ab, Prozess laeuft laut `ps -p 2639199`).
- Dauermitschnitt (`tools/ausfall-dauerlauf.sh status`): `Aktivzustand: active`, 3970.1 MiB,
  96015809 Zeilen, letzte Zeile `20:23:52.914`.

**Ausgangswerte (`python3 tools/nut-vars.py`, 2026-09-17 20:23:52 CEST / 18:23:52Z):**
```
battery.charge 100
battery.charge.low 90
ups.status OL CHRG
ups.timer.shutdown -1
ups.timer.start -1
ups.delay.shutdown 60
ups.delay.start 90
output.voltage 230.0
```
`battery.charge` = 100 (>= 95, erfuellt). `ups.status` = `OL CHRG`, kein `OB`/`LB`/`FSD` -- das Netz
liegt zum Pruefzeitpunkt noch an, der Netzstecker ist noch nicht gezogen. `ups.timer.shutdown` =
`-1` -- kein laufender Countdown.

**Befund -- `battery.charge.low` ist zum Lesezeitpunkt bereits 90 %, nicht mehr der Produktivwert
20 %:** Aus dem Dauermitschnitt (`ausfall-dauerlauf.log`, Lokalzeit): `20:21:02.427 [I]
[ups_hid.number:074]: Setting battery charge low threshold to 90`, `20:21:02.485
number/Battery Charge Low Threshold = 90`, `20:21:10.739 [I][ups_hid.eaton_hid:1159]: Eaton
Battery charge low threshold: 90% (raw: 90)`. Das deckt sich exakt mit Aufgabe-2-Vorbereitung/
T3-Schritt 1 ("Battery Charge Low Threshold auf 90 setzen") aus der Anweisung dieses Plans und ist
damit erwuenscht fuer den bevorstehenden Test -- aber es ist **vor** dieser Aufgabe-1-Pruefung
geschehen, nicht danach, sodass die in der Aufgabenbeschreibung erwartete "saubere"
Ausgangsablesung mit `battery.charge.low` = Produktivwert (20 %) nicht mehr moeglich war. Der
Produktivwert 20 % ist unveraendert aus § Ausgangslage belegt (`Produktivwert Low Threshold: 20
%`, seit dem Korrektur-Flash in Plan 06-05 durchgehend unveraendert bis 20:21:02 heute, siehe
Dauermitschnitt-Auszug oben). Als ehrlicher Befund dokumentiert statt als erfuellt behauptet --
Details und Bewertung in der SUMMARY dieses Plans, Abschnitt Deviations. Netz war zu diesem
Zeitpunkt durchgehend vorhanden (`ups.status` ohne `OB`); kein Sicherheitsrisiko fuer die
Produktivstrecke ist daraus entstanden.

### Ablauf
1. Netzstecker der USV ziehen (echter Netzausfall). Battery-Betrieb beginnt, Low Battery wird bei
   90 % Ladung praktisch sofort erreicht.
2. `Shutdown-Return Ausloeser` (erwartet `auto`), `ups.status` (Router-seitig, sofern noch als
   NUT-Client konfiguriert -- Stand 2026-09-16 laut D-20 nicht der Fall, siehe
   `docs/shutdown-return.md` § Router ueber NUT) und den Router selbst beobachten.
3. Netz **vor** Ablauf des Shutdown Delay (60 s) wieder einstecken.
4. Weiterbeobachten, bis der Ausgang wieder an ist.

### Erwartung
- Der LB-Trigger wird automatisch ausgeloest und geloggt (`Shutdown-Return Ausloeser` = `auto`,
  `Shutdown-Return Ergebnis` mit RunTimeToEmpty zum Ausloese-Zeitpunkt).
- Der Router faehrt herunter (heutiger Stand D-20: nicht mehr ueber FSD/NUT, sondern weil er mit
  am USV-Ausgang haengt und stromlos wird, sobald der Countdown ablaeuft).
- Obwohl das Netz vor Ablauf des Delays zurueckkehrt, geht der Ausgang **trotzdem** fuer die
  restliche Countdown-Dauer aus (der Countdown laeuft unabhaengig vom Netzstatus in der USV) und
  kommt danach gemaess der in T1 geklaerten Zeitgeber-Semantik zurueck.

### Beobachtung

**ABWEICHUNG von D-20 (bewusste Anwenderentscheidung, siehe § Ausgangslage-Nachtrag):** Der
Anwender hat NUT am Router vor diesem Test wieder aktiviert und laesst es dauerhaft aktiv. Der
Router ist damit wieder NUT-Client und faehrt -- wie vor D-20 -- selbst herunter, sobald FSD
ansteht, statt erst mit dem Ausgang stromlos zu werden. **Die Klausel des T3-Erfolgssatzes "der
Router ist nach D-20 kein NUT-Client und faehrt nicht vorher herunter" ist damit nicht belegt,
sondern ausdruecklich widerlegt** -- dies ist keine Anwenderabweichung, sondern eine bewusste
Entscheidung, siehe SUMMARY. Der uebrige Erfolgssatz (Trigger `auto`, FSD, Power-Cycle trotz
Netzrueckkehr) bleibt unberuehrt und ist unten belegt.

**Lauf 1 (20:21-20:36) -- Vorlauf, belegt NUR den Normalfall, NICHT die T3-Kerneigenschaft:**
```
20:21:13.811 ups.status="OL CHRG" ups.timer.shutdown="-1" battery.charge.low="90"   (Threshold gesetzt)
20:27:43.806 ups.status="OB" battery.charge.low="90"                                (Netzstecker gezogen)
20:32:52.105 [W][ups_hid:3373]: shutdown_return automatisch ausgeloest (auto): auf Batterie, LB, 0x09=-1, RunTimeToEmpty=2700 s
20:32:52.478 Shutdown-Return Ergebnis = ok (auto): 0x0A=90 s, 0x09=60 s gesendet; Readback 0x09=60, 0x0A=90
20:32:53.815 ups.status="FSD OB LB" ups.timer.shutdown="60"
20:33:51.824 ups.status="FSD OB LB" ups.timer.shutdown="10"   (Netz beim Einstecken bereits weg, Restzeit < 20 s)
20:33:56.712 FEHLER timed out                                 (Ausgang aus, ESP stromlos)
20:36:34.054 ups.status="OL CHRG" ups.timer.shutdown="-1"     (alles zurueck, Anwender: "da war schon alles dunkel")
```
Der Anwender steckte erst ein, als der Ausgang schon aus war -- die Plan-Vorgabe (Einstecken bei
`timer.shutdown` >= 20) wurde verpasst. Lauf 1 belegt nur den Normalfall (Countdown laeuft ab,
Netz kommt danach zurueck, Ausgang bootet nach der Startverzoegerung), nicht die T3-Kerneigenschaft.

**Lauf 2 (20:46-20:52) -- die T3-Kerneigenschaft, vollstaendig belegt.** Abweichendes Verfahren
(Orchestrator-Vorschlag, schneller/batterieschonender): Threshold knapp unter die aktuelle Ladung
(85 statt 90) statt Entladung bis 90 % abzuwarten -- nur 3 % Entladung noetig.
```
20:46:53.810 ups.status="OB" battery.charge="88" battery.charge.low="85"           (Netzstecker gezogen)
20:48:23.825 ups.status="OB LB" battery.charge="85" battery.charge.low="85"        (LB erreicht)
20:48:23.633 [W][ups_hid:3373]: shutdown_return automatisch ausgeloest (auto): auf Batterie, LB, 0x09=-1, RunTimeToEmpty=2550 s
20:48:25.812 ups.status="FSD OB LB" ups.timer.shutdown="60"                        (Trigger 2 s nach LB)
20:48:43.808 ups.status="FSD OB LB" ups.timer.shutdown="41"                        (Anwender steckt hier wieder ein)
20:48:53.806 ups.status="FSD OL LB CHRG" ups.timer.shutdown="31"                   (Netz zurueck, FSD bleibt gesetzt)
20:49:03.809 ups.status="FSD OL LB CHRG" ups.timer.shutdown="21"
20:49:13.816 ups.status="FSD OL LB CHRG" ups.timer.shutdown="11"
20:49:23.808 ups.status="FSD OL LB CHRG" ups.timer.shutdown="1"
20:49:28.712 FEHLER timed out                                                       (Ausgang aus TROTZ anliegendem Netz)
20:51:57.265 ups.status="OL CHRG" ups.timer.shutdown="-1"                          (USV schaltete nach ca. 30 s selbst wieder ein)
```
Vier aufeinanderfolgende `FSD OL`-Messungen (20:48:53-20:49:23) sind der Kernbeleg: die
Netzrueckkehr zwischen LB und Ablauf des Shutdown Delay bricht die Abschaltung NICHT ab -- der
Ausgang geht trotzdem aus (20:49:28.712) und kommt danach von selbst wieder an (20:51:57.265).
`USV-Ausgang an` bestaetigt ON nach beiden Laeufen (Dauermitschnitt, `ausfall-dauerlauf.log`
20:41:50.305 bzw. 20:51:57.285).

**Zusatzbefund zum Abbruch-Knopf (Betriebsregel, siehe SUMMARY/Threat-Flags):** `FSD` in
`ups.status` entsteht ausschliesslich aus dem USV-Readback (`nut_server.cpp:1090-1096`, D-10) --
kein NUT-Client und keine Automatik kann es scharf setzen oder von sich aus abbrechen. Der einzige
erreichbare Pfad zu "FSD veroeffentlicht, aber kein Power-Cycle" ist der manuelle Abbruch
(`shutdown_return_cancel()`, Ergebnis `ok (abbruch)`, `ups_hid.cpp:3262`): FSD ist dann bereits
draussen, ein am NUT haengender Router haelt (weil er die FSD-Zeile bereits gesehen hat), `-1`
loescht den Countdown, der Strom faellt nie weg -- der Router bliebe unten, ohne den Power-Cycle,
der ihn zurueckholt. **Betriebsregel: bei aktivem NUT am Router den Abbruch-Knopf nach einem
Trigger nicht mehr druecken.**

**Offener Punkt (Brief-Risiko "DelayBeforeStartup im Batteriebetrieb"), bewusst als offen
gefuehrt:** Der Risikopunkt fragt, ob die Startverzoegerung auch greift, wenn das Netz beim
Wiedereinschalten noch WEG ist. In Lauf 1 lag das Netz seit ca. 20:34 an (vor dem Wiedereinschalten
um 20:36:34), in Lauf 2 seit 20:48:53 (vor dem Wiedereinschalten um 20:51:57). T1 (06-06) lief
ebenfalls mit anliegendem Netz. **In keinem der drei belegten Laeufe war das Netz beim
Wiedereinschalten weg** -- der Batteriebetriebsfall des Risikopunkts bleibt unbeantwortet, das
Wiedereinschalten ist nur mit anliegendem Netz belegt.

Verdikt: bestanden (Kerneigenschaft durch Lauf 2 vollstaendig belegt; D-20-Klausel des
Erfolgssatzes ausdruecklich nicht erfuellt -- bewusste Anwenderabweichung, siehe oben; Lauf 1
belegt nur den Vorlauf/Normalfall)

## T5

### Vorbedingungen
- Direkt im Anschluss an T3, Netz wieder vorhanden, Ausgang wieder an, Low Battery-Flag der USV
  ggf. noch gesetzt (haengt von der tatsaechlichen Nachladung ab).

### Ablauf
1. Nach der Rueckkehr in T3 mehrere Lesezyklen (mindestens 3-5 Polls, 30-50 s) abwarten.
2. `Shutdown-Return Ausloeser`/`Shutdown-Return Ergebnis` beobachten: bleibt der Ausloeser auf dem
   Stand aus T3 oder wechselt er erneut?

### Erwartung
- Kein erneuter Trigger, solange keine neue steigende Flanke (auf Batterie UND LB) auftritt --
  auch wenn das LB-Flag der USV nach der Rueckkehr im Netzbetrieb noch ansteht (H7/D-08, siehe
  `docs/shutdown-return.md` § Regeln der Automatik). `Shutdown-Return Ausloeser` bleibt auf `auto`
  aus T3 stehen, es entsteht keine Neustart-/Trigger-Schleife.

### Beobachtung

Fenster nach Lauf 1: 20:36:34.054 bis 20:41:35.807 (5 min 01 s), NUT-Status-Mitschnitt, 2-s-Takt:
```
20:36:34.054 ups.status="OL CHRG" ups.timer.shutdown="-1" battery.charge.low="20"
20:41:35.807 ups.status="OL CHRG" ups.timer.shutdown="-1" battery.charge.low="20"
```
Genau **ein** Zustand ueber das gesamte Fenster, kein einziger Wechsel, **0** Zeilen mit `FSD` oder
`LB`. `battery.charge.low` steht bereits wieder auf `20` (der interne Sollwert war seit dem letzten
ESP-Boot aus dem Flash restauriert -- siehe Befund unten). Da `battery.charge` (88) deutlich ueber
diesem Threshold liegt, war das LB-Flag im Netzbetrieb dieses Fensters nicht gesetzt -- nach der
Plan-Regel gilt damit die Verdikt-Variante fuer den ungesetzten Fall (H3, `docs/shutdown-return.md`
§ Regeln der Automatik).

**Befund, der eine frühere Annahme widerlegt:** Nach Lauf 1 stand `battery.charge.low` sofort nach
dem Boot auf `20` (sah wie eine Selbstheilung aus). Nach Lauf 2 (Threshold 85 vor dem Neustart)
stand es nach dem Boot auf `85` (siehe § T6). Der Wert wird also aus dem Flash/NVS restauriert
(letzter persistierter Sollwert), NICHT auf einen Produktivwert zurueckgesetzt -- in Lauf 1 war die
90 offenbar noch nicht persistiert. **Es gibt keine Selbstheilung des Low Threshold** -- die
Rueckstellung nach einem Test bleibt eine zwingend manuelle Handlung (siehe T-06-71).

Verdikt: bestanden (LB-Flag im Netzbetrieb nicht gesetzt; Regel durch Host-Test H3 belegt)

## T6

### Vorbedingungen
- T3/T5 abgeschlossen, Produktivwert des Low Threshold aus § Ausgangslage bekannt.

### Ablauf
1. Battery Charge Low Threshold in HA (Number `Battery Charge Low Threshold`) zurueck auf den
   unter § Ausgangslage notierten Produktivwert setzen.
2. `Battery Charge Low` (Readback-Sensor) pruefen: zeigt der geschriebene Wert den erwarteten
   Produktivwert?

### Erwartung
- Der Produktivwert ist wiederhergestellt, kein testbedingter Zustand (90 % Low Threshold) bleibt
  ueber den Testtermin hinaus aktiv.

### Beobachtung

Nach Lauf 2 blieb der Threshold zunaechst auf 85 (NUT-Mitschnitt `20:52:00.076 ...
battery.charge.low="85"`). Der Anwender hat daraufhin auf den Produktivwert 20 % zurueckgestellt:
```
20:55:05.826 ups.status="OL CHRG" ups.timer.shutdown="-1" battery.charge.low="20"
```
Live-Readback dieser Aufgabe (`python3 tools/nut-vars.py`, 2026-09-17 21:00:11 CEST):
```
battery.charge 86
battery.charge.low 20
ups.status OL CHRG
ups.timer.shutdown -1
```
`battery.charge.low` entspricht exakt dem in § Ausgangslage notierten Produktivwert
(`Produktivwert Low Threshold: 20 %`), kein `FSD`, kein laufender Countdown.

Verdikt: bestanden

## Beendigung des NUT-Status-Mitschnitts (Aufgabe 3)

Der in Plan 06-06 Aufgabe 3 vorsorglich fuer das Wartungsfenster gestartete NUT-Status-Mitschnitt
(PID `2639199`, `--sekunden 604800` = 7 Tage, gestartet `2026-09-17 10:13:36`) hat seinen Zweck --
FSD/Timer-Beobachtung fuer T3/T5/T6 -- vollstaendig erfuellt (siehe Rohzeilen oben, letzte Zeile vor
der Beendigung `21:02:01.830 ups.status="OL CHRG" ups.timer.shutdown="-1" battery.charge.low="20"`).
Da keine weiteren Geraetetests in dieser Phase anstehen, wurde der Prozess in dieser Aufgabe per
`kill -TERM 2639199` beendet (`ps -p 2639199` liefert danach keinen Treffer mehr) -- Weiterlaufen
waere Datensammlung ohne Zweck gewesen. Der Dauermitschnitt (`tools/ausfall-dauerlauf.sh`) laeuft
davon unberuehrt unveraendert weiter (zweiter, dauerhafter Beobachtungskanal, D-14). Ab
2026-09-17 21:02 CEST laeuft kein dedizierter NUT-Status-Mitschnitt mehr.

## Entities erst nach dem ersten Vorgang belegt

Folgende Entities sind im Entity-Inventar **direkt nach dem Flash** (vor T1) ohne Wert -- das ist
erwartetes Verhalten, kein Befund:

- `sensor/Shutdown-Return Restlaufzeit beim Ausloesen` (kein Wert vor dem ersten
  `shutdown_return`-Aufruf, `NAN` wird nicht veroeffentlicht)
- `sensor/Letzter Shutdown-Return` (Template-Zeitstempel, leer solange
  `millis_since_shutdown_return()` `UINT32_MAX` liefert)

---

Phase-6-Geraetetests abgeschlossen: 2026-09-17

## Uebersicht T1-T6

| Test | Verdikt | Kurzbeleg |
|------|---------|-----------|
| T1 | bestanden | DelayBeforeStartup ausgefuehrt (Aus->An 30,0 s = Start Delay), kein Taster noetig |
| T2 | bestanden | Cancel griff (`abbruch`, Readback -1/-1), Ausgang blieb an, Trigger-Sperre waehrend Countdown zusaetzlich bestaetigt |
| T3 | bestanden (D-20-Klausel des Erfolgssatzes ausdruecklich nicht erfuellt, siehe Beobachtung) | Lauf 2: Trigger `auto`, FSD ueber vier Messungen trotz `OL`, Ausgang aus und wieder an; Lauf 1 nur Vorlauf |
| T4 | bestanden (Einschraenkung: Zwischenwerte nur Anwenderbeobachtung) | Kein Sprung auf 60, kein Boot-Cancel/-Retrigger, Cancel nach dem Boot log-bestaetigt |
| T5 | bestanden (LB-Flag im Netzbetrieb nicht gesetzt; Regel durch Host-Test H3 belegt) | 5 min 01 s ohne einen einzigen Zustandswechsel, 0 Zeilen mit FSD/LB |
| T6 | bestanden | `battery.charge.low` = 20 % (Produktivwert) per Live-NUT-Readback bestaetigt |

Offene Punkte aus dieser Runde (kein Testverdikt, aber betrieblich relevant): die D-20-Klausel des
T3-Erfolgssatzes ist durch die bewusste Anwenderabweichung (NUT am Router dauerhaft wieder aktiv)
nicht erfuellt; der Brief-Risikopunkt "DelayBeforeStartup im Batteriebetrieb" bleibt unbeantwortet
(in keinem Lauf war das Netz beim Wiedereinschalten weg); es gibt keine Selbstheilung des Low
Threshold (T-06-71); Betriebsregel: bei aktivem NUT am Router den Abbruch-Knopf nach einem Trigger
nicht mehr druecken (siehe § T3 Beobachtung, SUMMARY dieses Plans).

---
*Phase: 06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return*
*Testprotokoll angelegt: 2026-09-16, Geraetetermin: 2026-09-17*
