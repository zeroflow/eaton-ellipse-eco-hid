# Gerätedurchgang 2026-08-26 — Befund

**Stand:** 2026-08-26, Plan 02-04 (`02-ger-tedurchgang-rollout-deckungsabgleich-startfreigabe`)

Der eine Termin am produktiven Gerät: Flash des in 02-01 gebauten Stands, Entity-Inventar,
Verdikt zu Report `0x22`, provozierter Netzausfall (D-01) für die Tasks 10 und 11. Jede Aussage
unten nennt ihre Quelle — eine Logzeile mit Zeitstempel aus dem Dauermitschnitt
(`/home/claude/.local/state/eaton-ausfall/ausfall-dauerlauf.log`, außerhalb des Repos, weiterhin
aktiv), ein Entity-Wert, eine NUT-Variable oder ein Werkzeug-Exitcode.

---

## Flash und Provenienz

**Vor dem Flash:** Eltern-Repo-HEAD `41349508913c`, Kind-Repo-HEAD (`esphome-components`)
`6b95b8b452ab`. Beide Arbeitsbäume sauber (`git status --porcelain` leer in beiden Repos).
`tools/component-sha.sh` lieferte `6b95b8b452ab` — zwölf Hexziffern, weder `-dirty` noch
`unknown`.

**Build:** `./build.sh compile eaton-ellipse-eco.yaml` — Exitcode 0, `config_hash=0x5c4126fd
build_time_str=2026-08-26 13:02:49 +0000`, „Successfully compiled program."

**Flash:** `LOG_SECONDS=90 ./upload.sh eaton-ellipse-eco.yaml` — Exitcode 0. Meldung wörtlich:

```
==> Konfiguration pruefen
==> Bauen
    Bauzeit dieses Builds: 2026-08-26 13:02:49 +0000
    Komponenten-SHA dieses Builds: 6b95b8b452ab
==> OTA-Upload
    INFO Upload took 5.40 seconds, waiting for result...
    INFO OTA successful
==> Boot-Banner abwarten (bis zu 90s) -- "OTA successful" allein beweist nichts

    Banner: ESPHome version 2026.8.0 compiled on 2026-08-26 13:02:49 +0000

OK: Das Geraet faehrt den soeben gebauten Stand (2026-08-26 13:02:49 +0000, 6b95b8b452ab).
    SHA-Beleg aus: Entity 'Komponenten-SHA'.
    Zusaetzlich bestaetigt: 'Boot seems successful' -- der Bootzaehler ist zurueckgesetzt.
```

Bauzeit und Komponenten-SHA stimmen überein; der SHA-Beleg kam über die Entity, nicht über das
Boot-Log (erwartetes Verhalten, siehe Kommentar in `upload.sh` zur `on_boot`-Priorität).
`tools/ausfall-dauerlauf.sh status` fing den durch den Flash verursachten Verbindungsabriss
korrekt als **eine** Abbruchmarke ein und blieb danach `active` — der Dauermitschnitt hat den
Flash lückenlos begleitet.

Es wurden im gesamten Verlauf dieses Plans **keine weiteren Commits** in einem der beiden Repos
nötig — Task 1 hat kein Quelltext-/Konfigurations-Datei verändert, nur geflasht und gemessen.

---

## SOAK-02: Entity-Inventar

**Vor dem Flash** (Vergleichslinie, Vorzustand): `tools/entity-inventar.sh --sekunden 30` —
Exitcode 1, `ok=47 SKIP=1 FAIL=2`. Die beiden `FAIL`-Zeilen betrafen exakt die beiden aus 02-01
neuen Entities (`sensor:battery_charge_low_setting`, `sensor:battery_charge_low_delta`), die auf
dem alten Firmwarestand (`f54bb6535670`) naturgemäß noch nicht existierten — der erwartete
Vorzustand, kein Befund.

**Nach dem Flash** (mind. 60 s gewartet, Grundlinie 13 s bis zum ersten Lesezyklus, doppelter
Poll-Abstand): `tools/entity-inventar.sh --sekunden 60` — **Exitcode 0**, `ok=49 SKIP=1 FAIL=0`.
Genau eine begründete `SKIP`-Zeile (`sensor:ups_realpower_nominal` — keine `ConfigActivePower` im
Deskriptor, unverändert seit 02-02), keine `FAIL`-Zeile. Die beiden neuen Entities tragen jetzt
Werte:

```
ok   - sensor:battery_charge_low_setting = 20 %
ok   - sensor:battery_charge_low_delta = 0 %
```

**Loop Time gegen die Grundlinie (986–1838 ms, `01-UAT.md` Test 8):** Über den gesamten
Mitschnitt (20 Messpunkte, vor und nach dem Netzausfall) `min=1178 ms max=1985 ms
avg≈1628 ms`. Die oberen Werte (1894–1985 ms) liegen rund 50–150 ms (3–8 %) über der bisherigen
Obergrenze — eine moderate, aber keine dramatische Verschiebung. Das passt zu einem **schnellen,
erfolgreichen** Zusatzlesevorgang für `0x22` (siehe HID-01 unten), nicht zu einem Timeout: ein
`protocol_timeout_ms_`-Ausschlag hätte die Loop Time in den Sekundenbereich getrieben, nicht um
niedrige zweistellige Prozent verschoben.

---

## HID-01: Verdikt zu Report 0x22

**Report `0x22` antwortet.** Von den drei vorab festgelegten Ausgängen (antwortet / STALL /
Timeout, siehe `02-CONTEXT.md` D-04 und `02-RESEARCH.md` Pattern 1) trifft der erste zu.

**Beleg:** Der Dauermitschnitt enthält **75 aufeinanderfolgende** `0x22-Gegenprobe`-Zeilen im
Abstand von je ~10 s (ein Poll-Zyklus), von der ersten bis zur letzten zum Zeitpunkt der
Befunderhebung:

```
15:05:07.971 data: [I][ups_hid.eaton_hid:1208]: 0x22-Gegenprobe: Eaton CapacityLimitSetting 20% (raw: 20)
...
15:17:27.678 data: [I][ups_hid.eaton_hid:1208]: 0x22-Gegenprobe: Eaton CapacityLimitSetting 20% (raw: 20)
```

Jede einzelne der 75 Zeilen meldet denselben Wert (`20%`, `raw: 20`); `sensor:battery_charge_low_setting`
zeigt durchgehend 20 %, `sensor:battery_charge_low_delta` durchgehend 0 % — Report `0x22` und
Report `0x08` (`battery_charge_low` = 20 %) stimmen überein, wie bereits die beiden
Schreib-Lese-Umläufe aus Commit `cf1a42c` es vorwegnahmen (D-05).

**Beobachteter `esp_err`:** Über den gesamten Mitschnitt (41.059 Zeilen zum Zeitpunkt der
Auswertung) kommt **kein einziges** `ESP_ERR_*` vor (`grep -c ESP_ERR_ … → 0`) und **keine
einzige** Fehlzeile der Form `Feature Report 0x22 failed: …` (`grep -i failed … | grep -i
'0x22\|capacity' … → leer`). Der interne `hid_get_report()`-Aufruf schlägt bei einem STALL oder
Timeout fehl und erzeugt in dem Fall genau diese Fehlzeile (siehe `protocol_eaton.cpp`,
`transport_esp32.cpp:104-115`); ihr durchgehendes Ausbleiben über 75 Zyklen ist der Beleg für
einen durchgehend erfolgreichen Transfer — entsprechend `USB_TRANSFER_STATUS_COMPLETED` →
`ESP_OK` in `control_transfer_status_to_err()`. Weder die STALL- noch die Timeout-Deutung war
hier zu ziehen; beide Zweige der Prohibition aus `must_haves.prohibitions` blieben unbetreten,
weil der Report sauber geantwortet hat.

**Konsequenz (D-04):** Der additive Lesezweig **bleibt**. Kein Rücknahmepaket nötig, kein
zweiter Flash für HID-01 — derselbe bereits geflashte Stand (`6b95b8b452ab`) trägt Tag 0. Die
Tabellenzeile zu `sensor:battery_charge_low_setting` in
`tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv` bleibt wie in 02-01 gesetzt (offen formuliert
bis zum Geräteverdikt — dieses Dokument liefert das Verdikt; die Tabellenkorrektur selbst gehört
laut Plan-Abgrenzung zu 02-05, nicht hierher).

---

## HID-02: Ergebnis der Tasks 6, 7, 8, 8a, 10, 11

| Task | Beobachtungsgegenstand | Ergebnis | Beleg |
|---|---|---|---|
| Task 6 | `output.frequency.nominal` gegen Nennwert 50 Hz | **bestätigt** — 50,0 Hz | `python3 tools/nut-vars.py` (live, Gerät wieder am Netz): `output.frequency.nominal 50.0`; Referenz `docs/superpowers/specs/2026-08-21-eaton-nut-ups-esp32s3-eth.md:46`: `output.frequency.nominal 50` |
| Task 7 | `ups.power.nominal` gegen `usbhid-ups`-Referenz | **bestätigt** — 1200 W, deckungsgleich | `python3 tools/nut-vars.py` (live): `ups.power.nominal 1200`; Referenz `docs/superpowers/specs/2026-08-21-eaton-nut-ups-esp32s3-eth.md:46`: `ups.power.nominal 1200`. Die sechs Karteileichen-Begründungen der Whitelist sind am Gerät nicht prüfbar — das Code-Review dazu ist in 02-01/vorherigen Plänen abgeschlossen und wird hier als solches vermerkt, nicht erneut als Geräteergebnis ausgegeben |
| Task 8 | Drei Entities `sensor:output_voltage_nominal`, `number:start`, `text_sensor:battery_status` | **bestätigt**, alle drei mit Wert | Entity-Inventar nach dem Flash: `sensor:output_voltage_nominal = 230 V`, `number:start = 30 s`, `text_sensor:battery_status = Charging` |
| Task 8a | Reports `0x01`/`0x06` weiterhin geparst, keine Kürzungswarnung | **bestätigt** | `grep` über den vollständigen 41.059-Zeilen-Mitschnitt auf Warnzeilen zu einem zu kurzen Report `0x01`/`0x06` → kein Treffer; `battery.charge` trägt durchgehend Werte (97–100 %, `python3 tools/nut-vars.py`), und der ACPresent-abhängige Zustand (`binary_sensor:on_battery`/`online`) wechselt beim Netzausfall und bei dessen Ende korrekt (siehe Task 10/11) |
| Task 10 | `binary_sensor:on_battery` → ON beim Netzausfall | **bestätigt** — 15:09:17.728 | Mitschnitt: `15:09:17.728 data: {"id":"binary_sensor/UPS On Battery","value":true,"state":"ON"}`; Nutzerbericht deckungsgleich („15:09:17 ESPHome on-battery"). Latenz zum Handgriff: Nutzer nennt den Steckerzug mit „~15:08" (ungenaue Eigenangabe) — daraus folgt eine Latenz in der Größenordnung 60–80 s, exakter Wert wegen der ungenauen Ausgangszeit nicht bestimmbar |
| Task 11 | `binary_sensor:charging` → ON nach dem Wiedereinstecken | **bestätigt** — 15:11:07.724 | Mitschnitt: `15:11:07.724 data: {"id":"binary_sensor/UPS Charging","value":true,"state":"ON"}` (im selben Batch: `binary_sensor/UPS On Battery` → OFF um 15:11:07.728, `binary_sensor/UPS Online` → ON um 15:11:07.731). Der Nutzer hat `charging` nicht namentlich zurückgemeldet (nur „15:11:07 ESPHome online"), der Mitschnitt bestätigt den Charging-Wechsel jedoch unabhängig davon zeitgleich |

---

## Der provozierte Netzausfall (D-01) — Ablauf und Einhaltung der Auflagen

Vom Nutzer zurückgemeldet und gegen den Mitschnitt gegengeprüft:

| Ereignis | Nutzerangabe | Mitschnitt |
|---|---|---|
| Netzstecker gezogen | ~15:08 | (kein Entity-Ereignis unmittelbar — Handgriff selbst nicht instrumentiert) |
| `on_battery` → ON | 15:09:17 | **15:09:17.728**, deckungsgleich |
| Netzstecker wieder gesteckt | ca. 15:10–15:11 | (Handgriff selbst nicht instrumentiert) |
| `charging` → ON | (nicht namentlich berichtet) | **15:11:07.724**, siehe Task 11 |
| `on_battery` → OFF / online | 15:11:07 („ESPHome online") | **15:11:07.731** (`UPS Online` → ON) |
| niedrigste `Battery Charge` | 97 % | `python3 tools/nut-vars.py` bestätigt nach Rückkehr: `battery.charge 97` im Verlauf |
| Abbruchkriterium gegriffen? | nein | keine der fünf Bedingungen (siehe Aufgabe 2) im Mitschnitt erkennbar erfüllt |

**Auflage aus D-01/Prohibition eingehalten:** Der Ausfall dauerte von 15:09:17 (on_battery ON)
bis 15:11:07 (online wieder ON) — rund **110 s**, deutlich unter zwei Minuten, und die Batterie
fiel nur auf 97 % statt in Richtung Tiefentladung. Der Eingriff endete, sobald `charging`
angesprochen hatte, wie gefordert.

**Der einzige Eingriff war der Netzstecker.** Kein USB-Abriss wurde provoziert (D-02) — die
Momentaufnahme um 15:10:03 im Mitschnitt (vollständiger Zustands-Dump) stammt vom **planmäßigen**
Sitzungswechsel des Mitschnitt-Werkzeugs selbst (`### abgerissen … curl_rc=28`, D-15.1 —
`curl_rc=28` heißt „eigenes `--max-time` erreicht", kein Geräteneustart) und nicht von einem
USB- oder Geräteereignis. `text_sensor/Reset Reason` blieb während des gesamten Fensters
unverändert auf `Reboot request from esphome.ota` (vom Flash in Aufgabe 1) — das Gerät hat sich
während des Netzausfalls **nicht** neu gestartet, was auch nicht nötig war, da die Lesezyklen
durchgehend erfolgreich blieben (siehe die 0x22-Gegenprobe-Zeilen im selben Fenster, HID-01
oben).

---

## Offener Befund: NUT-Status während des Netzausfalls (Home Assistant)

Der Nutzer berichtete zunächst, die NUT-Integration innerhalb von Home Assistant habe um
**15:09:47** — rund 30 s, nachdem das Gerät selbst bereits auf Batteriebetrieb umgeschaltet hatte
(15:09:17.728) — noch „Online" angezeigt. Auf Nachfrage hat er beide beteiligten Entities benannt
und präzisiert, dass die NUT-seitige Entity im Verlauf **beide** Werte angenommen hat:

| Pfad | Entity | Beobachtete Werte |
|---|---|---|
| ESPHome | `sensor.eaton_ellipse_eco_1200_ups_status` | „Online", „On Battery", jetzt wieder „Online" |
| NUT (HA-NUT-Integration) | `sensor.eaton_status_data_3` | „Online", „On Battery", jetzt „Online, Battery Charging" |

Damit ist die ursprüngliche Lesart („NUT blieb während des ganzen Ausfalls auf 'Online' hängen")
nicht mehr die einzig mögliche — die NUT-Entity **hat** irgendwann „On Battery" angenommen; die
Frage ist nur noch, **wann genau** relativ zum ESPHome-Zeitpunkt, und was exakt um 15:09:47 in der
Entity stand.

**Zeitliche Lage (Lesart, keine belegte Tatsache):**

| Übergang | ESPHome | NUT (Nutzerangabe) | Verzug |
|---|---|---|---|
| Netzausfall → Batteriebetrieb | 15:09:17 | 15:09:47 | ~30 s |
| Netzwiederkehr → Online | 15:11:07 | 15:11:47 | ~40 s |

Die naheliegendste Lesart: Das um 15:09:47 beobachtete Ereignis war der Übergang **zu** „On
Battery", nicht — wie der erste, ungenauere Bericht nahelegte — ein Verharren auf „Online". Die
Stütze dafür ist die **Symmetrie**: In beiden Richtungen (Ausfall wie Wiederkehr) liegt ein
Verzug in derselben Größenordnung (30–40 s), was zum Bild eines eigenen, von ESPHome
unabhängigen Poll-Intervalls der HA-NUT-Integration passt. Eine Entity, die während eines
Ausfalls tatsächlich fälschlich auf „Online" hängen bliebe, würde bei der Wiederkehr keinen
vergleichbar symmetrischen Verzug erzeugen — dort gäbe es nichts „nachzuholen". Der aktuelle,
zusammengesetzte Wert „Online, Battery Charging" (entspricht `OL CHRG`) bestätigt zusätzlich,
dass die NUT-Seite den Charging-Zustand mitführt.

**Diese Lesart ist damit plausibler als die ursprüngliche, aber sie ist ausdrücklich eine
Lesart, keine belegte Tatsache** — die entscheidende Einzelheit (was exakt um 15:09:47 in
`sensor.eaton_status_data_3` stand) beruht auf der Erinnerung des Nutzers an einen Moment, den
kein Protokoll aufgezeichnet hat. Genau dieses Projekt musste bereits einmal eine überdehnte
Deutung einer mehrdeutigen Evidenz zurücknehmen (Commit `9317ee5`, zum 14:05-Ausfall vom
2026-08-25); dieselbe Vorsicht gilt hier, nur mit umgekehrtem Vorzeichen — die einladende
Lesart ist diesmal die beruhigende, nicht die alarmierende, und genau das macht sie ebenso
prüfungsbedürftig.

**Was dieser Durchgang unabhängig davon mit harten Belegen zeigt:**

- **ESPHome-seitig war die Lage im selben Fenster eindeutig:** `text_sensor/UPS Status` wechselte
  um 15:09:17.743 direkt von `"Online"` auf `"On Battery"` (kein Zwischenzustand) und blieb bis
  15:11:07.741 durchgehend `"On Battery"` — einschließlich des vollständigen Zustands-Dumps beim
  planmäßigen Mitschnitt-Sitzungswechsel um 15:10:03.760–786 (der ebenfalls `On Battery`/`OFF`
  für `UPS Online`/`UPS Charging` zeigte). Zu keinem Zeitpunkt zwischen 15:09:17 und 15:11:07
  meldete die ESPHome-Seite `Online`.
- **Live-Nachprüfung nach Rückkehr ans Netz:** `python3 tools/nut-vars.py` liefert aktuell
  `ups.status OL CHRG` — deckungsgleich mit dem tatsächlichen Zustand und mit der vom Nutzer
  zuletzt berichteten HA-Anzeige „Online, Battery Charging". Der NUT-Pfad funktioniert also
  grundsätzlich und meldet im Moment dieser Prüfung korrekt; das beweist aber nur den
  gegenwärtigen (Online-)Fall, nicht rückwirkend den exakten Zustand um 15:09:47.
- **Code-Lektüre `nut_server.cpp`:** `ups_data_fresh()` (Zeile ~1031) liefert nur dann einen
  leeren Status, wenn entweder der Transport getrennt ist oder die letzte erfolgreiche Lesung
  älter als `max(update_interval * 3, 30000 ms)` — bei `update_interval = 10 s` also **30.000 ms**
  — ist. Keine der beiden Bedingungen traf während des Ausfalls zu: der Transport blieb laut
  allen Belegen (u. a. den durchgehenden `0x22-Gegenprobe`-Zeilen im selben Fenster) verbunden,
  und die Lesezyklen liefen alle ~10 s erfolgreich weiter. `get_ups_status()` selbst berechnet den
  Status bei **jedem** Aufruf frisch aus `ups_data_` — demselben mutex-geschützten Datensatz, den
  auch `is_online()`/`is_on_battery()` lesen (beide über `power.input_voltage_valid()`, exakt
  dieselbe Quelle wie der ESPHome-`binary_sensor`, siehe `ups_hid.cpp:2701-2711`). Es gibt in
  diesem Pfad **keinen** Zwischenspeicher, der eine veraltete `"OL"`-Antwort über einen laufend
  erfolgreichen Lesezyklus hinweg festhalten könnte, solange NUT direkt gegen `nut_server.cpp`
  abgefragt wird. Diese Analyse deckt aber nur den `nut_server`-seitigen Pfad ab — sie kann die
  HA-NUT-**Integration** selbst (deren eigenes Poll-Intervall, ihre eigene Zwischenspeicherung)
  nicht mit einschließen, weil deren Quelltext nicht in diesem Repo liegt.
- **Was hier ausdrücklich NICHT gefolgert wird:** weder dass `nut_server.cpp` fehlerhaft ist,
  noch dass der Nutzer sich geirrt hat. Beide bleiben offen.

**Vierte Beobachtbarkeitsgrenze (im Geiste von D-16 aus `02-CONTEXT.md`):** Der NUT-Verkehr auf
Port 3493 wird von **keinem** der beiden Beobachtungskanäle erfasst. Der Dauermitschnitt (D-14)
zeichnet ausschließlich den ESPHome-`/events`-Strom auf; die HA-Historie hält die
Entity-Zustände der HA-NUT-Integration fest, nicht aber den tatsächlichen NUT-Protokollaustausch
auf der Leitung. Genau deshalb ließ sich diese Frage nicht aus Belegen entscheiden und musste auf
die menschliche Erinnerung zurückfallen. Die Konsequenz reicht über diesen einen Vorfall hinaus:
ein echtes Fehlverhalten auf der NUT-Seite während eines realen Ausfalls wäre im Nachhinein
**unsichtbar** — und NUT ist die Schnittstelle, über die die drei abhängigen Verbraucher
tatsächlich mit der USV sprechen, nicht die ESPHome-API.

**Offen bleibt:** der exakte Wert von `sensor.eaton_status_data_3` um 15:09:47, und ob die
HA-NUT-Integration während einer künftigen, längeren Störung einen irreführenden Zwischenwert
zeigen könnte. Diese Frage ist mit den Mitteln dieses Termins **nicht entschieden** worden — sie
wird hier als offener Befund und als Kandidat für `docs/offene-punkte.md` festgehalten, nicht
durch Vermutung geschlossen. Weder eine Korrektur am NUT-Server noch eine Erweiterung der
Beobachtbarkeit auf Port 3493 ist Teil dieses Plans (der ändert keinen Quelltext und ergänzt
keine Werkzeuge) — beides gehört, falls nötig, in Plan 02-05 oder eine spätere Phase.

## Was dieser Durchgang nicht belegt

- **Die Ratenbegrenzung der automatischen Neustarts und der Zustand `usb_recovery_given_up`
  bleiben unbelegt** — kein USB-Abriss wurde provoziert (D-02). `binary_sensor:usb_recovery_given_up`
  stand während des gesamten Termins auf `OFF`; das ist keine Prüfung, sondern der unveränderte
  Ruhezustand.
- **Die Low-Battery-Sperre bleibt unbelegt** — der Netzausfall wurde bewusst kurz gehalten
  (~110 s, Batterie nur bis 97 %), wie von D-01/der Prohibition gefordert. Ein Test der
  Low-Battery-Schwelle hätte einen vollen Batteriezyklus verlangt, der hier ausdrücklich nicht
  vorgesehen war.
- **Ein Timeout auf `0x22` wurde nicht beobachtet** und ist damit auch kein Beleg dafür, dass der
  Report nicht existiert — dieser Fall trat schlicht nicht ein, siehe HID-01.
- **Ein störungsfrei verlaufener Termin belegt nichts über die Erholungsleiter** — kein
  Erholungsereignis war während dieses Durchgangs nötig oder zu erwarten, da der USB-Transport
  während des reinen Netzausfalls durchgehend verbunden blieb. Der einzige Beleg für die
  Erholungsleiter im Feld bleibt der Ernstfall vom 2026-08-25
  (`docs/hid-robustheit/ausfall-2026-08-25-bericht.md`).
- **Der NUT-Protokollverkehr auf Port 3493 ist von keinem der beiden Beobachtungskanäle
  erfasst** (vierte Beobachtbarkeitsgrenze, siehe der offene Befund oben) — weder der
  Dauermitschnitt (nur ESPHome-`/events`) noch die HA-Historie (nur die Entity-Zustände der
  HA-NUT-Integration, nicht die Leitung selbst) belegen, was ein NUT-Client während des
  Netzausfalls tatsächlich empfangen hat.
- **Die sechs Karteileichen-Begründungen aus Task 7 wurden hier nicht erneut gemessen** — das
  Code-Review dazu ist bereits in einem früheren Plan abgeschlossen; dieser Durchgang wiederholt
  es nicht.

---

## Dauermitschnitt

Der Dauermitschnitt (D-14) läuft nach Abschluss dieses Plans **weiter** —
`tools/ausfall-dauerlauf.sh status` meldet einen aktiven Dienst. Plan 02-06 erklärt Tag 0 gegen
denselben, seit diesem Termin ununterbrochen laufenden Kanal.
