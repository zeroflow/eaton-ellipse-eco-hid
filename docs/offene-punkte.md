# Offene Punkte — HID-Deckungsabgleich

**Stand:** 2026-08-21, Commit `18a799d`

**Fortgeschrieben:** 2026-08-26, Plan 02-05 (`02-ger-tedurchgang-rollout-deckungsabgleich-startfreigabe`,
Commit-Basis `1ed5868`) — Schlussstand nach dem Gerätedurchgang (Plan 02-04). Überholte Aussagen
unten sind nicht gelöscht, sondern mit einem **Fazit** versehen; die Historie bleibt lesbar.

Diese Datei listet, was am Deckungsabgleich noch offen ist. Der ausführliche Plan mit den
Arbeitsschritten je Task steht in
[`docs/superpowers/plans/2026-08-21-hid-deckungsabgleich.md`](superpowers/plans/2026-08-21-hid-deckungsabgleich.md),
die Anforderungen in der zugehörigen Spec, der Ist-Zustand der Variablen in
[`docs/nut-variablen-abgleich.md`](nut-variablen-abgleich.md).

## Wo wir stehen

Das Gerät bietet laut Report-Deskriptor **94 Usages** an. Das ist eine andere Zählung als die
der Deckungstabelle: `tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv` hat **132 Zeilen**
(Stand 2026-08-26), davon **104** mit einer echten Deskriptor-Usage (**74** unterschiedliche
Pfade darunter — manche Usage steht in mehreren Zeilen) und **28** für abgeleitete oder konstante
Werte ohne eigene Usage. Nach Status aufgeschlüsselt: **48** `exportiert`, **50** `offen`, **34**
`ausgelassen`.

Der Abgleich läuft ohne Gerät:

```bash
./tests/hid_coverage_test.sh
```

Er war bis Plan 02-01 **rot mit einem Befund**. Das war zu jenem Zeitpunkt der Sollzustand: der
Befund *war* der letzte Eintrag der damaligen Arbeitsliste, alle anderen waren erledigt.

**Fazit (Plan 02-05, 2026-08-26):** Der Prüfer läuft **grün**. Zwischenzeitlich (zwischen dieser
Datei und Plan 02-01) waren es tatsächlich **zwölf** Verstöße, nicht einer — der Befund zu Report
`0x22` unten und **elf** in `eaton-ellipse-eco.yaml` instanziierte Diagnose-Entities ohne eigene
Zeile in der Deckungstabelle, vier davon durch Phase 1 hinzugekommen. Alle zwölf sind in Plan
02-01 geschlossen (`tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv`, 132 Zeilen), ohne den
Prüfer selbst zu ändern. Der Gerätedurchgang (Plan 02-04) hat danach den 0x22-Befund am Gerät
entschieden, und Plan 02-05 hat die Tabellenzeile mit dem Geräteergebnis nachgezogen (siehe „Der
eine offene Befund des Prüfers" unten).

## Der eine offene Befund des Prüfers

| Befund | Zuständiger Task |
|---|---|
| Report `0x22` wird in `protocol_eaton.cpp` nicht gelesen | Task 8b |

**Fazit (Plan 02-05, 2026-08-26):** Dieser Befund existiert nicht mehr. Report `0x22` **antwortet**
(Gerätedurchgang, Plan 02-04 — 75 aufeinanderfolgende Lesezyklen, kein einziges `ESP_ERR_*`, siehe
`docs/hid-robustheit/geraetedurchgang-befund.md#hid-01-verdikt-zu-report-0x22`). Die Tabellenzeile
zu `sensor:battery_charge_low_setting` in `tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv` steht
auf Status `exportiert` mit dem Geräteergebnis in der Begründung; kein Code-Rückbau war nötig
(Ausgang A aus D-04, `02-CONTEXT.md`). Task 8b gilt damit als abgeschlossen, siehe unten.

## Offene Tasks

Alle Codeänderungen der Tasks 6, 7, 8, 8a, 10, 11 und 12 sind erledigt (siehe „Erledigt" unten).
Was von ihnen offen blieb, ist ausschließlich der jeweilige „Am Gerät prüfen"-Schritt — der wurde
bewusst nicht einzeln nachgeholt, sondern in einen einzigen gebündelten Gerätedurchgang
verschoben, damit die USV nicht für jeden Task einzeln neu geflasht werden muss.

### Gebündelter Gerätedurchgang

**Vorrang: M1 bis M3 aus dem HID-Robustheits-Zyklus.** Sie gehören an den Anfang desselben
Durchgangs, weil an ihnen ein Schalter hängt, der bis dahin aus bleiben muss. Herleitung und
Erwartungswerte stehen in [`hid-robustheit.md`](hid-robustheit.md), Abschnitt 8.

| # | Was messen | Womit | Was es entscheidet |
|---|---|---|---|
| M1 | Feuert der Disconnect beim Abschalten des Root-Ports überhaupt? | Power-OFF aus dem `usb_lib_task` auslösen und anhalten, `./build.sh logs eaton-ellipse-eco.yaml` mitschneiden. Erwartet binnen 2 s: `USB device disconnected`, danach `All devices freed` | Bleibt es aus, trägt Erholungsstufe 3 auf dieser Hardware nicht — dann bleibt nur `safe_reboot()` — **Fazit (Phase 1, `docs/hid-robustheit/pruefung-v3-portpower.md`): durchgefallen.** VBUS bleibt konstant bei 4,8 V, der Root-Port ist auf dieser Hardware nicht stromlos schaltbar |
| M2 | Kommt das Gerät nach dem Power-ON zurück? | Direkt danach Power-ON. Erwartet: `New USB device detected` binnen ~3 s, danach `Eaton HID protocol detected via report 0x06` und ein frischer `ups.load` über `tools/nut-vars.py` | Wirksamkeit der Stufe 3 — **Fazit: gegenstandslos.** M1 ist durchgefallen; es gibt keine erfolgreich abgeschaltete Stufe 3, deren Rückkehr M2 noch prüfen könnte |
| M3 | Fällt VBUS wirklich nicht? | USB-C-Power-Meter in die Strecke (PoE allein, kein USB-Kabel zum PC); vor, während und nach M1/M2 ablesen. Erwartet 4,75–5,25 V durchgehend unverändert | Fällt die Spannung doch, wird die USV mit zurückgesetzt, und „Fehler liegt geräteseitig" entfällt als Restrisiko — **Fazit: gegenstandslos, Ergebnis bereits in M1 enthalten.** Dieselbe Messung, die M1 beantwortet (VBUS konstant 4,8 V), beantwortet auch M3 mit |

**Was danach zu tun ist.** Gehen M1 und M2 auf, wird in `eaton-ellipse-eco.yaml`
`usb_recovery: true` gesetzt — und erst dann. Bis dahin schlafen die Erholungsstufen 3
(Port-Zyklus) und 4 (selbstbegrenzter Neustart); die Stufen 1 und 2 laufen unabhängig davon.
Fällt M1 durch, bleibt der Schalter dauerhaft aus, und der Abschnitt „Stufe 3" in
`hid-robustheit.md` bekommt das als Ergebnis eingetragen.

**Fazit (Phase 1, Plan 01-01 — durch D-09/HID-04 hier nachgezogen):** Genau dieser Fall ist
eingetreten — M1 ist durchgefallen. Der oben beschriebene gemeinsame Schalter `usb_recovery: true`
ist seither gegenstandslos: Stufe 3 liegt hinter dem Compile-Zeit-Guard
`UPS_HID_ENABLE_PORT_POWER_CYCLE` (Default aus, `ups_hid.h:82-83`) und ist über die Konfiguration
gar nicht mehr erreichbar; Stufe 4 (selbstbegrenzter Neustart) hängt seit der Phase-1-Entkopplung
an ihrem eigenen Schalter `stage4_auto_reboot` (`eaton-ellipse-eco.yaml`) und ist im
Produktivbetrieb scharf (`stage4_auto_reboot: true`). Der Absatz oben beschreibt damit einen
Zustand vor der Entkopplung; Einzelheiten zum Guard-Muster in `01-PATTERNS.md`.

**Danach**, im selben Durchgang, für jeden zurückgestellten Task des Deckungsabgleichs die
zugehörige Prüfung am laufenden Gerät:
Byte-Offset und Wert von `output.frequency.nominal` (Task 6), die korrigierten Whitelist-
Begründungen inklusive des neuen Lesezweigs für `ups.power.nominal` (Task 7), die drei neuen
Entities in der `upsc`-Ausgabe bzw. den ESPHome-Entities (Task 8), dass die geänderten
Längenprüfungen keine Reports mehr verwerfen (Task 8a), `binary_sensor:on_battery` beim Trennen
der Netzspannung und `binary_sensor:charging` während des Ladens (Task 10, 11). Task 12 braucht
keine eigene Geräteprüfung — dort wurde nur eine tote Begründung präzisiert.

### Task 8b — Report `0x22` zurücklesen
`RemainingCapacityLimitSetting` ist heute reiner Schreibpfad. Gelesen wird die Schwelle aus
Report `0x08`. Solange beide denselben Wert führen, fällt eine Abweichung nicht auf.

**Vorbedingung, die nur das Gerät beantworten kann:** ob Report `0x22` auf eine Leseanfrage
überhaupt antwortet. Tut er es nicht, entfällt der Task, und die Tabellenzeile bekommt die
Begründung `Report 0x22 antwortet nicht, nur Schreibpfad` mit Status `ausgelassen`. Diese Prüfung
läuft im gebündelten Gerätedurchgang mit; erst danach lässt sich Task 8b entscheiden.

**Fazit (Plan 02-04/02-05, 2026-08-26):** Report `0x22` **antwortet** — 75 aufeinanderfolgende
Lesezyklen ohne ein einziges `ESP_ERR_*`, `raw=20%` durchgehend
(`docs/hid-robustheit/geraetedurchgang-befund.md#hid-01-verdikt-zu-report-0x22`). Der additive
Lesezweig aus Plan 02-01 bleibt unverändert im Code; `sensor:battery_charge_low_setting` liest
`0x22` als Gegenprobe neben der weiterhin führenden Schwelle `sensor:battery_charge_low` aus
Report `0x08` (D-05, `02-CONTEXT.md`). Kein Rückbau, kein zweiter Flash nötig. Task 8b ist
abgeschlossen.

### Task 9 — Abschluss
Doku fortschreiben, Schlussstand am Gerät erheben, Upstream-Kandidaten notieren. Hängt an Task 8b,
weil der Schlussstand erst feststeht, wenn dessen Vorbedingung geklärt ist.

**Fazit (Plan 02-05, 2026-08-26):** Task 8b ist geklärt, der Schlussstand steht fest. Diese Datei
und `docs/nut-variablen-abgleich.md` sind darauf nachgezogen (HID-04). Upstream-Kandidaten notieren
bleibt Phase 3 (`.planning/ROADMAP.md`) — Task 9 gilt damit im Rahmen dieser Phase als
abgeschlossen.

### Ergebnis des gebündelten Gerätedurchgangs (Plan 02-04)

Alle sechs zurückgestellten Geräteprüfungen (Tasks 6, 7, 8, 8a, 10, 11) sind mit Gerätebeleg
abgeschlossen. Einzelheiten und Belege stehen ausschließlich in
[`docs/hid-robustheit/geraetedurchgang-befund.md`](hid-robustheit/geraetedurchgang-befund.md#hid-02-ergebnis-der-tasks-6-7-8-8a-10-11)
und werden hier nicht wiederholt — dieselbe Auflage gegen Auseinanderlaufen wie bei D-03
(`02-CONTEXT.md`).

**Neuer offener Punkt aus dem Gerätedurchgang — vierte Beobachtbarkeitsgrenze.** Der
NUT-Protokollverkehr auf Port 3493 wird von **keinem** der beiden Beobachtungskanäle erfasst: der
Dauermitschnitt (D-14) zeichnet ausschließlich den ESPHome-`/events`-Strom auf, die HA-Historie
hält nur die Entity-Zustände der HA-NUT-Integration, nicht den tatsächlichen Protokollaustausch auf
der Leitung. Konkret geworden ist das beim provozierten Netzausfall des Gerätedurchgangs: der
Nutzer berichtete ein NUT-Status-Timing in Home Assistant mit rund 30–40 s Verzug gegenüber der
ESPHome-Seite in beiden Richtungen (Ausfall und Wiederkehr). Die naheliegendste Lesart — ein
eigenes, von ESPHome unabhängiges Poll-Intervall der HA-NUT-Integration, gestützt auf die
Symmetrie des Verzugs in beiden Richtungen — ist **plausibler als die ursprüngliche Deutung, aber
ausdrücklich eine Lesart, keine belegte Tatsache**: kein Protokoll hat festgehalten, was exakt zum
fraglichen Zeitpunkt in der HA-Entity stand. Einzelheiten, Zeittabelle und der vollständige
Code-Befund zu `nut_server.cpp` stehen in
`docs/hid-robustheit/geraetedurchgang-befund.md#offener-befund-nut-status-waehrend-des-netzausfalls-home-assistant`.

Diese Grenze ist damit **offen** und wird hier bewusst nicht geschlossen: weder eine Korrektur am
NUT-Server noch eine Erweiterung der Beobachtbarkeit auf Port 3493 ist Teil dieses Plans oder
dieser Phase — beides gehört, falls nötig, in eine spätere Phase. Betroffen ist die Schnittstelle,
über die die drei tatsächlich abhängigen Verbraucher mit der USV sprechen, nicht die ESPHome-API;
ein reales Fehlverhalten auf dieser Strecke während eines echten Ausfalls wäre im Nachhinein nicht
rekonstruierbar.

## Erledigt

- **Task 1** — Deskriptor erhoben, aber **auf anderem Weg**: `tools/collect-hid-rdesc.sh` am
  Linux-Rechner über debugfs, 909 Byte. Die Erhebung über `GET_DESCRIPTOR(0x22)` vom ESP32
  aus bleibt **ungelöst** — siehe Warnung unten.
- **Task 2** — Deskriptor-Parser (`tools/parse-hid-rdesc.py`), inklusive Instanzindizes in
  NUT-Schreibweise (`Outlet.[2].OutletID`).
- **Task 3** — Deckungsprüfer (`tests/hid_coverage.py`), 16 Selbsttestfälle.
- **Task 4** — Deckungstabelle, 114 Zeilen.
- **Task 5** — **entfällt.** Der Deskriptor deklariert keine `ConfigActivePower`; die eigene
  Vorbedingung des Tasks ist nie erfüllt. Der auskommentierte Lesezweig hätte nie funktioniert.
- **Task 6** — Report `0x0D` liest jetzt über eine benannte Konstante. Der Wert heißt richtig
  `output.frequency.nominal` statt fälschlich `input.frequency` — dieselbe Fehlerklasse wie
  Commit `5c2cbe8`, diesmal vollständig behoben.
- **Task 7** — Alle sieben Karteileichen einzeln geprüft: sechs sind tatsächlich unbelegt vom
  Eaton-Protokoll, werden aber von `protocol_apc.cpp`/`protocol_cyberpower.cpp` befüllt und
  bleiben zu Recht in der Whitelist — nur ihre Begründung war ungenau. `ups.power.nominal` war
  die einzige echte Lücke: Bytes 1–2 von Report `0x0D` (`ConfigApparentPower`) wurden nie
  gelesen; jetzt ein Lesezweig ergänzt. Keine Zeile entfernt.
- **Task 8** — Die drei fehlenden Entities (`sensor:output_voltage_nominal`, `number:start`,
  `text_sensor:battery_status`) sind in `eaton-ellipse-eco.yaml` instanziiert.
- **Task 8a** — Report `0x01` prüft jetzt auf 4 statt 3 Byte (kein Lesezugriff mehr hinter dem
  Puffer bei `data[3]`), Report `0x06` auf 6 statt 5 Byte. Der dadurch tote Rückfallzweig für die
  Kurzform von `0x06` wurde entfernt.
- **Task 10** — `binary_sensor:on_battery` hat jetzt einen Zweig, der bei Netzausfall `true`
  liefert (`ups_hid.cpp`).
- **Task 11** — `binary_sensor:charging` hat einen Zweig in `update_sensors()` bekommen, der
  denselben Vergleichswert wie `protocol_eaton.cpp` (`battery_status::CHARGING`) verwendet.
- **Task 12** — `EatonProtocol::read_missing_dynamic_values()` bleibt unaufgerufener toter Code;
  die Begründung für das Auslassen von `ups.timer.*` in `nut-variablen-abgleich.md` wurde
  präzisiert, damit sie das nicht mehr verschweigt.

## Warnung: Task 1 nicht blind wiederholen

Drei Anläufe, zwei Geräteabstürze. Der zweite Absturz ist **nicht** aufgeklärt. Ursache des
ersten: `get_report_descriptor()` gab bei Zeitüberschreitung einen noch laufenden USB-Transfer
frei, `assert()` in `hcd_urb_dequeue()` (`hcd_dwc.c:2661`). Vor einem vierten Versuch ist die
Architekturfrage zu klären — der Abruf hängt in `detect_protocol()` während `setup()`.

Einzelheiten in [`ARBEITSSTAND.md`](../ARBEITSSTAND.md), Abschnitt „HID-Deckungsabgleich".
Der Wegwerf-Zweig `spike/hid-report-descriptor` in `esphome-components` bleibt zum Nachlesen
liegen.

## Aus dem HID-Robustheits-Zyklus (Plan `260829-d71`, 2026-08-29)

Sechs Korrekturen an der USB-Erholungsleiter aus der Ursachenanalyse des 65-Minuten-Ausfalls
vom 2026-08-29 (`docs/hid-robustheit/ausfall-2026-08-29-bericht.md`). Details, Verdikt und
Belegstellen stehen dort und in `docs/hid-robustheit.md` (§6, §11); hier nur die drei Punkte,
die eigens als offen festzuhalten sind.

### Gefallene Prämisse aus D-V4 — "USB Recovery Given Up" stand NICHT durchgehend OFF

Der Kontext des Plans (`CONTEXT.md`, D-V4) ging davon aus, die Entity habe während des
Ausfalls vom 29.08. durchgehend `OFF` gestanden. Der Dauermitschnitt widerlegt das: sie ging
um **03:07:43.701** (relative Zeile 6990 im Fenster `10650000,10700000`) auf **ON** und fiel
erst um **04:08:53.768** (relative Zeile 46045) wieder auf **OFF** — 61 Minuten lang ON. Der
Code stützt den Befund: `maybe_start_reboot()` setzt `given_up` und ruft
`publish_recovery_state()` (`ups_hid.cpp`), sobald Stufe 4 durch das 24-h-Fenster gesperrt
wird. Das „DASS" war also sichtbar — nur falsch benannt.

**Nicht freigegeben und deshalb nicht umgesetzt:** die Entity und die zugehörige Logzeile
(`ups_hid.cpp:1101-1105` zum Codestand `4a95ad6`) nennen einen befristeten Zustand
„aufgegeben" und behaupten, ab hier helfe nur noch ein Eingriff von Hand. Am 29.08. war
genau das unzutreffend — der Zustand löste sich 61 Minuten später von selbst. Dieselbe Art
Falschaussage nach außen wie V1 (Nutzdaten-Entities, siehe `hid-robustheit.md` §11 Punkt 9),
aber ausdrücklich ein eigener, dem Anwender vorzulegender Befund, nicht hier nebenbei
behoben.

### Grundregel 6 — Zeilenverweise der Altdokumente gelten vor diesem Plan

Plan `260829-d71` verschiebt Zeilen in `constants_ups.h` und `ups_hid.cpp`. Die
Zeilenverweise in `.planning/debug/usb-erholung-65min-blockade.md` und
`docs/hid-robustheit/ausfall-2026-08-29-bericht.md` beschreiben den Codestand, der am
2026-08-29 lief (`HEAD 4a95ad6`), und werden **bewusst nicht nachgezogen** — das fälschte
einen Beleg. Konkret betroffen: `STAGE2_INFLIGHT_WAIT_MS` stand dort auf
`constants_ups.h:79`; nach Aufgabe 2 (die neue `STAGE1_INFLIGHT_WAIT_MS` daneben einführt)
steht `STAGE2_INFLIGHT_WAIT_MS` weiterhin auf Zeile 79 (unverändert, weil die neue Konstante
danach eingefügt wurde), `STAGE1_INFLIGHT_WAIT_MS` selbst auf Zeile 103. Der in der
Debug-Akte vermerkte Nebenbefund zur Zeilenangabe (`:78` laut Review vs. `:79` im
Arbeitsbaum) ist damit erledigt — der Arbeitsbaum hatte recht.

### F4 aus Aufgabe 5a — offener Wirkungsnachweis für die scharf geschaltete Stufe 3

`UPS_HID_ENABLE_PORT_POWER_CYCLE` steht seit Aufgabe 5b wieder auf 1
(`docs/hid-robustheit/pruefung-stufe3-stackwirkung.md`, AUSGANG A). Ob die USV nach dem
Wiedereinschalten des Root-Ports sauber neu enumeriert, ist aus den lokalen ESP-IDF-Quellen
nicht entscheidbar — der Bus-Reset läuft über die Datenleitungen, nicht über VBUS, und die
USV *sollte* antworten, aber das ist *abgeleitet* (Espressifs eigener CI-Test mit derselben
VBUS-Festverdrahtung, ein anderes Gerät), nicht *gemessen*. Am Produktivgerät wird das nicht
provoziert (unverändert `.planning/PROJECT.md`, „Out of Scope").

**Billigster Wirkungsnachweis, ohne provozierten Ausfall:** beim nächsten *echten* Ausfall im
Dauermitschnitt prüfen (Verzeichnis `~/.local/state/eaton-ausfall/dauerlauf/` mit Tagesdateien
`dauerlauf-JJJJ-MM-TT.log`, Vortage als `.log.xz`; auswerten mit
`tools/ausfall-mitschnitt.sh --auswerten <verzeichnis>`; bis 2026-11-02 war es die Einzeldatei
`ausfall-dauerlauf.log`),
1. ob Stufe 3 überhaupt anläuft (`Erholungsstufe 3 beauftragt: Root-Port stromlos schalten`
   im Log bzw. `usb_recovery_cycles` steigt), und
2. ob die USV danach **ohne** einen Neustart der Stufe 4 zurückkommt (`New USB device
   detected` bzw. ein frischer `ups.load`, ohne dass zuvor `Erholung Stufe 4: automatischer
   Neustart` geloggt wurde).

Beides ist reines Beobachten des ohnehin laufenden Betriebs — kein zusätzlicher Eingriff,
kein zweiter Flash nötig. Bis dahin bleibt der Fehlerfall (Timeout →
`PortPowerResult::REBOOT_REQUIRED` → Antrag bei Stufe 4) die begrenzte, bereits vorhandene
Rückfallebene.

## Zurückgestellt, ohne Task

- **`tools/nut-vars.py`** — **erledigt**, außerhalb eines eigenen Tasks nachgezogen: der Host
  ist jetzt per Umgebungsvariable `NUT_HOST` überschreibbar (`--host` hat weiterhin Vorrang vor
  dem eingebauten Default), die Anmeldung wird bis zu dreimal versucht, und Fehler erscheinen als
  kurze deutsche Meldung ohne Traceback. Der Neuversuch federt den unerklärten
  Verbindungsabbruch beim Login ab, siehe ARBEITSSTAND.md, sechster Upstream-Befund.
- **Upstream-Befund 5:** `get_string_descriptor()` (`transport_esp32.cpp:300`) hat denselben
  Eigentumsfehler wie der behobene `get_report_descriptor()` — er löst nur nie aus, weil
  String-Deskriptoren klein sind und sofort beantwortet werden.
- **Vollständige Parser-Verifikation:** Falls die USV ohnehin einmal an einem Linux-Rechner
  hängt, wäre `sudo usbhid-ups -DDDDD -a <name>` wertvoll. Es gibt NUTs eigenen geparsten
  HID-Pfadbaum aus; damit ließen sich alle 94 Usage-Pfade gegen einen erprobten Parser halten
  statt nur stichprobenartig. Kein Grund, dafür allein umzustecken.
