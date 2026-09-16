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


Verdikt: offen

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


Verdikt: offen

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


Verdikt: offen

## D-17-Verdikt

D-17 (`06-CONTEXT.md`): T1 muss zuerst gefahren werden und entscheidet, ob die Ellipse ECO
`DelayBeforeStartup` ueberhaupt ausfuehrt -- **bevor** T3 in echter Topologie laeuft, sonst bleibt
die Produktivstrecke (Router) nach einem fehlgeschlagenen T3 dauerhaft aus. Faellt T1 negativ aus
(Ausgang kommt nicht von selbst zurueck), ist die Wiederherstellung notfalls per Taster direkt an
der USV moeglich (F-06, bereits am Geraet vorab-getestet).

D-17-Verdikt: offen

## T3

### Vorbedingungen
- **Nur nach positivem D-17-Verdikt** (T1 belegt, dass die USV zuverlaessig wieder einschaltet).
- Echte Topologie: Switch, ESP und Router am USV-Ausgang, angekuendigtes Wartungsfenster (D-16).
- Battery Charge Low Threshold temporaer auf 90 % gesetzt (D-18), damit LB ohne tatsaechlich
  entladene Batterie erreichbar ist. Produktivwert vorher ablesen und unter T6 festhalten.
- `auto_trigger: true` (Automatik aktiv, wie in `eaton-ellipse-eco.yaml` konfiguriert).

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


Verdikt: offen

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


Verdikt: offen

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


Verdikt: offen

## Entities erst nach dem ersten Vorgang belegt

Folgende Entities sind im Entity-Inventar **direkt nach dem Flash** (vor T1) ohne Wert -- das ist
erwartetes Verhalten, kein Befund:

- `sensor/Shutdown-Return Restlaufzeit beim Ausloesen` (kein Wert vor dem ersten
  `shutdown_return`-Aufruf, `NAN` wird nicht veroeffentlicht)
- `sensor/Letzter Shutdown-Return` (Template-Zeitstempel, leer solange
  `millis_since_shutdown_return()` `UINT32_MAX` liefert)

---
*Phase: 06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return*
*Testprotokoll angelegt: 2026-09-16, Geraetetermin: offen*
