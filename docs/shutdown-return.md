# shutdown.return: gesteuerter Power-Cycle bei Low Battery

Stand 2026-09-16, Phase 6 (`.planning/phases/06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return/`).

## Zweck

Bei Netzausfall mit Low Battery soll die Eaton-USV ihren Ausgang zuverlaessig abschalten und bei
vorhandenem Netz wieder einschalten -- auch dann, wenn das Netz zwischen Low Battery und
Batterieende zurueckkehrt. Ohne diesen Mechanismus faehrt der Router nur einmalig ueber `upsmon`
herunter und bleibt aus, weil kein Power-Cycle stattfindet (`06-BRIEF.md` § Ziel).

Am USV-Ausgang haengen PoE-Switch und Router. Nur der Router braucht einen geordneten Shutdown;
Switch und ESP werden hart abgeschaltet, das ist akzeptiert. Daraus folgt die zentrale
Einschraenkung dieser Phase: **das ESP stirbt waehrend des Countdowns mit.** Der Countdown muss
deshalb vollstaendig in der USV laufen -- das ESP setzt ihn nur ab, ueberwacht ihn nicht und kann
ihn nach dem eigenen Absterben nicht mehr beeinflussen.

## Ablauf eines Power-Cycles

Die USV kennt zwei Feature-Reports fuer den Countdown: `DelayBeforeStartup` (0x0A) und
`DelayBeforeShutdown` (0x09), beide in Sekunden, `-1` bedeutet "kein Countdown". `shutdown_return`
schreibt in fester Reihenfolge zuerst 0x0A, danach 0x09 (R1) -- erst der zweite Schreibzugriff
setzt den Countdown tatsaechlich in Gang.

Die Werte folgen der Entscheidung E-01, Variante **pause** (`06-CONTEXT.md` D-19,
`06-UNTERSUCHUNGSBERICHT.md` § Entscheidung E-01): "Start Delay" ist die Pause **nach** dem
Abschalten, nicht ein eigener, woertlich uebernommener Zeitgeber. Formel
(`shutdown_return.h::shutdown_return_berechne()`):

```
0x09 (DelayBeforeShutdown) = Shutdown Delay
0x0A (DelayBeforeStartup)  = Shutdown Delay + Start Delay
```

Vorgaben aus D-01: Shutdown Delay 60 s (R8, angehoben von den urspruenglichen 20 s -- 20 s lag im
Bereich der Router-Halt-Zeit), Start Delay 30 s. Eine Fehlkonfiguration "Start kleiner als
Shutdown" ist durch die Summenbildung strukturell ausgeschlossen; wird die Summe groesser als
600 s (Bereichsgrenze von `set_shutdown_delay()`/`set_start_delay()`), lehnt `shutdown_return` den
Aufruf komplett ab, statt einen abgeschnittenen Wert zu schreiben.

Nach dem Schreiben liest `shutdown_return_readback_()` beide Reports sofort zurueck (R7) --
Sperre, FSD (siehe unten) und Diagnose-Entities sehen den neuen Stand, ohne den naechsten
10-s-Poll abzuwarten.

## Bedienung in Home Assistant

| Entity (Name woertlich aus `eaton-ellipse-eco.yaml`) | Plattform | Bedeutung |
|---|---|---|
| `USV Power-Cycle starten` | button | Loest `shutdown_return` manuell aus (R1/R6) |
| `USV Power-Cycle abbrechen` | button | Schreibt `-1` auf 0x09 und 0x0A (Abbruch, R6) |
| `Shutdown Delay` | number | ESP-lokaler Sollwert in Sekunden, NVS-gespeichert, schreibt **nicht** in die USV |
| `Start Delay` | number | ESP-lokaler Sollwert in Sekunden, dito |
| `UPS Delay Shutdown` | sensor | Rohwert-Readback von 0x09 (Restsekunden, `-1` = kein Countdown) |
| `UPS Delay Start` | sensor | Rohwert-Readback von 0x0A |
| `USV-Ausgang an` | binary_sensor | Tatsaechlicher Ausgangszustand (siehe unten) |
| `Shutdown-Return Ausloeser` | text_sensor | `auto`/`boot`/`manuell`/`abbruch`, `keiner` seit dem Start |
| `Shutdown-Return Ergebnis` | text_sensor | Gesendete Werte, Readback, ggf. Ablehnungsgrund |
| `Shutdown-Return Restlaufzeit beim Ausloesen` | sensor | RunTimeToEmpty im Moment des letzten Aufrufs |
| `Shutdown-Return R8-Warnung` | binary_sensor | Shutdown Delay war `>=` RunTimeToEmpty |
| `Letzter Shutdown-Return` | sensor (Template) | Zeitpunkt des letzten Schreibzugriffs als Zeitstempel |

**Wichtiger Hinweis (F-01):** Der bestehende Button `Restart` ist ein **ESP-Neustart**, kein
USV-Befehl -- er hat mit `USV Power-Cycle starten`/`abbrechen` nichts zu tun. Wer versehentlich
`Restart` statt `USV Power-Cycle starten` druckt, startet nur die Bruecke neu; ein laufender
USV-Countdown bleibt davon unberuehrt (siehe § Zusammenspiel mit Erholungsstufe 4).

`Shutdown Delay`/`Start Delay` wirken erst beim naechsten `shutdown_return`-Aufruf -- eine
Aenderung dieser Numbers loest selbst keinen Schreibzugriff auf die USV aus (anders als vor
Phase 6, siehe `docs/hid-robustheit.md` fuer den Altstand).

## Konfiguration

```yaml
ups_hid:
  id: ups_monitor
  shutdown_return:
    auto_trigger: true     # Automatik ein (Komponenten-Vorgabe: aus, siehe unten)
    trigger_on_boot: true  # Vorgabe: an
```

`auto_trigger` schaltet den automatischen Trigger (R2-R4) frei; der Komponenten-Code selbst
liefert dafuer `default=False` (`CONF_AUTO_TRIGGER`) -- `eaton-ellipse-eco.yaml` setzt ihn
ausdruecklich auf `true`. `trigger_on_boot` ist eine bewusste Abweichung vom Wortlaut R4
(`06-CONTEXT.md` D-07, "Claude's Discretion"): R4 verlangt woertlich, dass ein ESP-Neustart
waehrend eines laufenden Countdowns nichts abbricht *und* nichts neu ausloest. Der zweite Teil
wird hier bewusst unterlaufen -- liegt die Ausloese-Bedingung bereits beim ersten Poll nach dem
Boot an und ist 0x09 == -1 (kein Countdown), wird trotzdem ausgeloest. Begruendung: der eigentliche
Zweck von R4 (ein PoE-Glitch darf den Power-Cycle nicht verhindern) ist durch die Sperre auf den
USV-Readback (D-05) bereits vollstaendig erfuellt -- mit der Vorgabe "beim Boot nichts tun" wuerde
ein PoE-Glitch kurz vor dem Trigger den Power-Cycle stattdessen ganz verhindern. Eine Schleife ist
dabei ausgeschlossen: kommt der Ausgang zurueck, ist Netz da, die Ausloese-Bedingung wird falsch.

## Regeln der Automatik

Die Automatik ist eine reine Zustandsmaschine (`shutdown_return.h::ShutdownReturnFlanke`), die nur
aus `evaluate_shutdown_return_trigger_()` gefuettert wird -- ausgewertet nach jedem erfolgreichen
Lesezyklus, ohne eigenen NVS-Merker. Regeln, jede durch einen eigenen Host-Test-Fall belegt
(`tests/shutdown_return_host_test.cpp`, geraetefrei, `tests/shutdown_return_host_test.sh`):

- **Nur bei der steigenden Flanke** von (auf Batterie UND Low Battery), nicht bei blossem
  Anliegen -- H1, H2. Nie bei LB allein (H3, R2/T5).
- **Entprellt: zwei aufeinanderfolgende gueltige Beobachtungen** (seit der Fehlausloesung vom
  2026-10-21, `.planning/debug/resolved/shutdown-return-fehlausloesung.md`): die Flanke gilt erst,
  wenn die Bedingung in zwei Lesezyklen hintereinander wahr ist (`BESTAETIGUNGEN = 2`), auch im
  Boot-Fall. Eine gueltige falsche Beobachtung setzt die Zaehlung zurueck, eine veraltete oder
  unplausible laesst sie stehen -- E1-E4, V1. Ein laufender Countdown braucht keine Bestaetigung
  (es wird ohnehin nichts geschrieben) und sperrt sofort; ein manueller Abbruch wird deshalb auch
  mit Entprellung nicht von der Automatik ueberschrieben -- C1, C2.
- **Plausibilitaet als Veto gegen eine wahre Bedingung** (`shutdown_return_widerspruch()`): eine
  wahre Beobachtung zaehlt wie eine veraltete, wenn der Statusrahmen sich selbst oder den
  uebrigen Reports desselben Zyklus widerspricht -- Charging ohne ACPresent (am Geraet belegt: im
  Batteriebetrieb kein CHRG), BelowRemainingCapacityLimit bei Ladung mehr als 5 Punkte ueber
  RemainingCapacityLimit, Overload bei unter 50 % Last -- P1-P6, PF1-PF3, V2. Bewusst keine
  Schwelle auf RunTimeToEmpty (echte Ausloesungen in T3 bei 2550 s und 2700 s) und keine Pruefung
  von ShutdownImminent; T3 Lauf 2 bleibt ausloesend (V3). Eine falsche Bedingung schaltet auch
  ohne Plausibilitaet neu scharf -- ein Fehlveto kann nur verzoegern.
- **Strukturelle Antwortpruefung davor** (`hid_antwort.h`, `EatonProtocol::read_hid_report()`):
  Byte 0 == Report-ID und Laenge == gelernte Laenge je (Typ, ID), sonst wird der Rahmen mit
  Hexdump verworfen und nicht auf den Input-Report zurueckgefallen
  (`tests/hid_antwort_host_test.sh` A1-A12, `tests/hid_antwort_verdrahtung_test.sh`).
- **Genau ein Trigger pro Ereignis** (D-08): laeuft bereits ein Countdown (Readback 0x09 != -1),
  loest die Flanke nicht erneut aus -- H4, H6 (T4: uebersteht auch einen ESP-Neustart mitten im
  Countdown, weil der Readback von der USV kommt, nicht aus dem RAM).
- **Nur bei frischen Daten** (D-06): eine veraltete Beobachtung setzt weder scharf noch aus --
  H8. Erst eine frische falsche Beobachtung, gefolgt von zwei frischen wahren (Entprellung,
  siehe oben), bildet eine echte Flanke.
- **Kein erneuter Trigger nach Rueckkehr im Netzbetrieb mit gesetztem LB-Flag** (H7, D-08): erst
  wenn die Bedingung frisch falsch **und** der Countdown beendet ist (0x09 == -1), wird die
  Flanke wieder scharf.
- **Boot-Fall** (D-07, siehe § Konfiguration): H5 (Automatik an), H10 (Automatik/`trigger_on_boot`
  aus -- kein Ausloeser beim Boot, aber danach ganz normal scharf).
- **Begrenzte Wiederholung bei Schreibfehlern** (P-06, T-06-36): hoechstens drei Versuche je
  Ereignis, danach gibt die Automatik auf, ohne den Countdown ein weiteres Mal zu versuchen --
  H11. Ein `BOOT`-Ausloeser behaelt seine Marke ueber Wiederholungen hinweg (H12).
- **R8-Warnung mit korrekter Einheitenumrechnung** (Pitfall 1, `06-RESEARCH.md`):
  `get_runtime_minutes()` liefert Minuten, die Delay-Werte Sekunden -- H13 belegt die Umrechnung
  fuer mehrere Kombinationen inkl. `NAN` (RunTimeToEmpty unbekannt: keine Warnung, kein Abbruch).

Der eigentliche Schreibzugriff laeuft nicht synchron in der Auswertung, sondern ueber `defer()`
im naechsten Loop-Durchlauf, unter einer eigenen `LoopBudget::EINZELAKTION`-Klammer (P-05) --
ohne Wartezeit auf den Router (D-11): der Shutdown Delay selbst ist dessen Halt-Zeit.

## Router ueber NUT

`nut_server` stellt `ups.status` ein `FSD` voran, solange der USV-Readback von 0x09 ungleich -1
ist (D-10) -- unabhaengig davon, ob der Countdown manuell, automatisch oder beim Boot ausgeloest
wurde, und unabhaengig von einem zwischenzeitlichen ESP-Neustart, weil die USV selbst die Quelle
der Wahrheit ist. `ups.delay.shutdown`/`ups.delay.start` liefern die ESP-lokalen Sollwerte (die
Numbers), `ups.timer.shutdown`/`ups.timer.start` den Rohwert-Readback inklusive `-1` -- dieselbe
Trennung wie NUTs eigene Treiber (`drivers/mge-hid.c`: `ups.delay.*` sind `HU_FLAG_ABSENT`, reine
Treibervariablen ohne eigenen HID-Speicher).

**Stand 2026-09-16 (`06-CONTEXT.md` D-20):** NUT am Router ist **dauerhaft deaktiviert** -- der
Router ist heute kein NUT-Client mehr und fuehrt weder bei `OB LB` noch bei FSD selbststaendig
einen Shutdown aus. FSD im `nut_server` wirkt deshalb ausschliesslich auf andere, tatsaechlich
angeschlossene NUT-Clients (Home Assistant im NUT-Mitschnitt, potenzielle kuenftige Clients), nicht
auf den Router. Die Ursache fuer diese Trennung (F-09: der Router fuhr frueher bei jedem `OB LB`
herunter und blieb aus) ist damit fuer den Router selbst gegenstandslos geworden.

**Ausdruecklich nicht Gegenstand dieser Phase (D-12):** Router- bzw. `upsmon`-Konfiguration
(`POLLFREQ`, `FINALDELAY`, `SHUTDOWNCMD` u. ae.) wird hier weder gelesen noch berechnet noch
geaendert -- das bleibt vollstaendig auf der Router-Seite.

## Zusammenspiel mit Erholungsstufe 4

Aus dem Kommentarblock zu D-09 in `ups_hid.cpp` (`evaluate_shutdown_return_trigger_()`, geprueft
in Plan 06-03 Aufgabe 2, nicht veraendert):

1. Die Automatik braucht frische Daten (`ups_data_fresh()`); dieselbe Sperre haelt
   `maybe_start_reboot()` (Erholungsstufe 4) bei frischem Low Battery von jedem automatischen
   Neustart ab -- beide Mechanismen greifen also nie gegeneinander.
2. Veralten die Daten waehrend eines laufenden Countdowns und startet Stufe 4 (`safe_reboot()`)
   dennoch neu, verhindert der Readback 0x09 != -1 nach dem Boot jeden erneuten Schreibzugriff der
   Automatik (D-05, T4) -- `ShutdownReturnFlanke::bewerte()` sieht als erste Beobachtung nach dem
   Neustart einen laufenden Countdown und wird nicht scharf.
3. Der Stromverlust am Ende des Countdowns (die USV schaltet den Ausgang ab) ist **kein**
   Stufe-4-Neustart und belastet das `RebootBudget` im NVS nicht -- `maybe_start_reboot()` sieht
   davon nichts, weil das ESP dabei nicht neu bootet, sondern mit dem USV-Ausgang mit stirbt.

## Outlet-Gruppen (nur dokumentiert)

Der Geraete-Deskriptor deklariert `UPS.OutletSystem` mit drei Outlet-Instanzen: Outlet `[1]`
(Main Outlet) traegt nur `Switchable`, Outlet `[2]`/`[3]` (PowerShare) tragen zusaetzlich
`SwitchOnOff`/`ECOControl`. **Keine** dieser Outlet-Collections hat einen eigenen
`DelayBeforeShutdown`/`DelayBeforeStartup` -- nur der eine globale `PowerSummary`-Countdown
existiert, den dieses Dokument beschreibt.

Eine Variante "Router auf einer schaltbaren PowerShare-Gruppe, Switch/ESP auf der festen
Main-Gruppe" waere technisch nur als **sofortiges Schalten ohne USV-Countdown** moeglich
(`SwitchOnOff`/`ECOControl` haben keinen eigenen Delay-Mechanismus) -- kein Ersatz fuer den hier
beschriebenen Power-Cycle, sondern ein eigenstaendiger, ungetesteter Mechanismus. Diese Variante
wird **nicht ohne Ruecksprache umgesetzt** (`06-CONTEXT.md` § Deferred Ideas).

## Grenzen der Beobachtbarkeit

- Alle Diagnose-Entities dieser Phase werden **vor** dem Abschalten veroeffentlicht (P-15) --
  Ausloeser/Zeitpunkt vor dem ersten Schreibzugriff, Ergebnis unmittelbar nach dem Readback. Das
  ESP kann trotzdem mit dem Power-Cycle mit sterben, sobald der Countdown ablaeuft; alles, was zu
  diesem Zeitpunkt noch nicht in HA angekommen ist, ist verloren.
- Ausloeser, Zeitpunkt und Ergebnis leben ausschliesslich im RAM -- ein ESP-Neustart loescht sie
  auf ihre Ruhewerte ("keiner"/"kein Vorgang seit dem Start") zurueck. Die HA-Historie haelt den
  vorherigen Stand als Kante fest; das ist die Absicht, kein Datenverlust im engeren Sinn
  (`docs/hid-robustheit.md` § 11).
- Das Zeitstempel-Template "Letzter Shutdown-Return" aktualisiert alle 5 s (statt der sonst
  ueblichen 10 s), damit der Zeitpunkt sicher vor dem Abschalten in HA steht.
- "Shutdown-Return Restlaufzeit beim Ausloesen" und "Letzter Shutdown-Return" bleiben bis zum
  ersten tatsaechlichen Vorgang **ohne Wert** -- das ist erwartetes Verhalten direkt nach einem
  Flash, siehe `docs/shutdown-return-geraetetests.md`.
- Ob die USV nach Ablauf des Start Delay automatisch wieder einschaltet oder eine Mindestladung
  fuer den Restart verlangt (`battery.charge.restart`), ist per HID nicht steuerbar -- der
  Deskriptor enthaelt kein `AutomaticRestart` (A3, ungeklaert). Nur ein Geraetetest (T1/T3) kann
  das beantworten.
- Ob `DelayBeforeStartup` ab dem Schreibbefehl oder ab der tatsaechlichen Abschaltung zu laufen
  beginnt, ist nicht gemessen -- diese Annahme traegt die Formel aus § Ablauf eines Power-Cycles
  und wird erst durch T1 belegt (`06-UNTERSUCHUNGSBERICHT.md` § Risiken und offene Punkte).

---
*Phase: 06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return*
*Stand: 2026-09-16*
