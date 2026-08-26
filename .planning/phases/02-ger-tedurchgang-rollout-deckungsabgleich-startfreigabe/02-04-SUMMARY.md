---
phase: 02-ger-tedurchgang-rollout-deckungsabgleich-startfreigabe
plan: 04
subsystem: hid-protocol
tags: [esphome, esp-idf, usb-hid, eaton, ups_hid, nut, home-assistant, ota]

requires:
  - phase: 02-ger-tedurchgang-rollout-deckungsabgleich-startfreigabe/02-01
    provides: additiver 0x22-Lesezweig, sensor:battery_charge_low_setting/_delta, vollstaendige Deckungstabelle
  - phase: 02-ger-tedurchgang-rollout-deckungsabgleich-startfreigabe/02-02
    provides: tools/ausfall-dauerlauf.sh (systemd-Waechter), tools/entity-inventar.sh (SOAK-02-Mechanik)
provides:
  - "Der in 02-01 gebaute Stand (6b95b8b452ab) laeuft belegt auf dem produktiven Geraet, geflasht mit upload.sh Exitcode 0"
  - "SOAK-02 mechanisch erfuellt: entity-inventar.sh nach dem Flash Exitcode 0, ok=49 SKIP=1 FAIL=0"
  - "HID-01 entschieden: Report 0x22 antwortet -- Lesezweig bleibt, kein Ruecknahmepaket noetig"
  - "HID-02 abgeschlossen: Tasks 6, 7, 8, 8a, 10, 11 je mit Geraetebeleg"
  - "docs/hid-robustheit/geraetedurchgang-befund.md -- kanonisches Befunddokument des Termins"
  - "Dauermitschnitt (D-14) laeuft seit dem Flash ununterbrochen weiter, Basis fuer Plan 02-06"
  - "Offener Befund: NUT-Status-Timing in Home Assistant waehrend des Netzausfalls -- vierte Beobachtbarkeitsgrenze (Port 3493 von keinem Kanal erfasst)"
affects: [02-05, 02-06]

tech-stack:
  added: []
  patterns:
    - "STALL-vs-Timeout-Unterscheidung ueber esp_err-Namen im DEBUG-Log statt Heuristik -- am Geraet bestaetigt: 0x22 lieferte 75 aufeinanderfolgende ESP_OK-Zyklen, keine einzige ESP_ERR_*-Zeile"
    - "Symmetrie als Lesehilfe bei mehrdeutiger Zeitevidenz: ein gleich grosser Verzug in beiden Richtungen (Ausfall UND Wiederkehr) spricht fuer ein eigenes Poll-Intervall auf der beobachtenden Seite, nicht fuer einen haengenden Zustand -- angewendet auf den NUT/HA-Befund, aber als Lesart benannt, nicht als Tatsache"

key-files:
  created:
    - docs/hid-robustheit/geraetedurchgang-befund.md
  modified: []

key-decisions:
  - "HID-01-Verdikt: Report 0x22 antwortet (75 konsekutive Lesezyklen, raw=20, delta zu 0x08 durchgehend 0%, kein ESP_ERR_* im gesamten 41k+-Zeilen-Mitschnitt) -- der additive Lesezweig aus 02-01 bleibt, kein Ruecknahme-Commit noetig, derselbe Flash (6b95b8b452ab) traegt spaeter Tag 0"
  - "NUT-Status-Anomalie in Home Assistant NICHT als Fehler und NICHT als Fehleinschaetzung des Nutzers gewertet, sondern als offener Befund mit einer plausiblen, aber nicht abschliessend belegten Lesart (HA-NUT-Poll-Intervall) dokumentiert -- Begruendung: das Projekt hat bereits einmal eine ueberdehnte Deutung mehrdeutiger Evidenz zuruecknehmen muessen (Commit 9317ee5), dieselbe Vorsicht gilt hier mit umgekehrtem Vorzeichen"
  - "Vierte Beobachtbarkeitsgrenze festgehalten: der NUT-Protokollverkehr auf Port 3493 wird von keinem der beiden Kanaele (Dauermitschnitt, HA-Historie) erfasst -- Kandidat fuer docs/offene-punkte.md, Entscheidung ueber eine Erweiterung liegt bei Plan 02-05 oder spaeter"
  - "Kein Quelltext geaendert -- weder im Eltern- noch im Kind-Repo. Das einzige neue Artefakt ist die Befunddatei; der 0x22-Verdikt wird hier nur FESTGESTELLT, seine Umsetzung in der Deckungstabelle bleibt Aufgabe von Plan 02-05"

patterns-established: []

requirements-completed: [SOAK-02, HID-01, HID-02]

coverage:
  - id: D1
    description: "Der in 02-01 gebaute Stand laeuft belegt auf dem produktiven Geraet: upload.sh Exitcode 0, Bauzeit und Komponenten-SHA (6b95b8b452ab) uebereinstimmend, Beleg ueber Entity 'Komponenten-SHA'"
    requirement: SOAK-02
    verification:
      - kind: manual_procedural
        ref: "./upload.sh eaton-ellipse-eco.yaml -- Exitcode 0, siehe docs/hid-robustheit/geraetedurchgang-befund.md#flash-und-provenienz"
        status: pass
    human_judgment: false
  - id: D2
    description: "tools/entity-inventar.sh --sekunden 60 endet nach dem Flash mit Exitcode 0 -- ok=49 SKIP=1 (begruendet) FAIL=0, beide neuen Entities aus 02-01 tragen Werte"
    requirement: SOAK-02
    verification:
      - kind: manual_procedural
        ref: "tools/entity-inventar.sh --sekunden 60 gegen das produktive Geraet -- Exitcode 0"
        status: pass
    human_judgment: false
  - id: D3
    description: "Report 0x22 antwortet -- 75 aufeinanderfolgende erfolgreiche Lesezyklen im Dauermitschnitt, kein ESP_ERR_* jemals beobachtet, Delta zu Report 0x08 durchgehend 0%"
    requirement: HID-01
    verification:
      - kind: manual_procedural
        ref: "Dauermitschnitt /home/claude/.local/state/eaton-ausfall/ausfall-dauerlauf.log, 75x '0x22-Gegenprobe: Eaton CapacityLimitSetting 20% (raw: 20)', siehe docs/hid-robustheit/geraetedurchgang-befund.md#hid-01-verdikt-zu-report-0x22"
        status: pass
    human_judgment: false
  - id: D4
    description: "Tasks 6, 7, 8, 8a, 10, 11 (HID-02) je mit Geraetebeleg abgeschlossen -- output.frequency.nominal, ups.power.nominal, drei Entities, Report-0x01/0x06-Parsing, on_battery/charging-Uebergaenge beim provozierten Netzausfall"
    requirement: HID-02
    verification:
      - kind: manual_procedural
        ref: "docs/hid-robustheit/geraetedurchgang-befund.md#hid-02-ergebnis-der-tasks-6-7-8-8a-10-11 -- Tabelle mit sechs Zeilen, je mit Logzeile/Entity-Wert/NUT-Variable als Beleg"
        status: pass
    human_judgment: false
  - id: D5
    description: "Provozierter Netzausfall (D-01) durchgefuehrt und ausgewertet: on_battery ON 15:09:17.728, charging ON 15:11:07.724, niedrigste Battery Charge 97%, Dauer ~110s, kein Abbruchkriterium gegriffen, kein USB-Abriss provoziert (D-02)"
    requirement: HID-02
    verification:
      - kind: manual_procedural
        ref: "Nutzerbericht + Dauermitschnitt-Zeitstempel, siehe docs/hid-robustheit/geraetedurchgang-befund.md#der-provozierte-netzausfall-d-01--ablauf-und-einhaltung-der-auflagen"
        status: pass
    human_judgment: true
    rationale: "Der Handgriff selbst (Stecker ziehen/stecken) ist nicht instrumentiert und stammt aus der Nutzerbeobachtung; die Zeitstempel der Entity-Uebergaenge sind zwar automatisiert belegt, die Einhaltung der Abbruchkriterien beruht aber auf der Rueckmeldung des am Geraet anwesenden Nutzers"
  - id: D6
    description: "Offener Befund zum NUT-Status-Timing in Home Assistant waehrend des Netzausfalls -- mit Lesart, Basis und ausdruecklich benannter Restunsicherheit dokumentiert, nicht durch Vermutung geschlossen; vierte Beobachtbarkeitsgrenze (Port 3493) festgehalten"
    verification: []
    human_judgment: true
    rationale: "Die entscheidende Einzelheit (Wert von sensor.eaton_status_data_3 um 15:09:47) beruht auf der Erinnerung des Nutzers, kein Protokoll deckt den NUT-Protokollverkehr auf Port 3493 ab; eine abschliessende technische Entscheidung ist mit den Mitteln dieses Termins nicht moeglich"

duration: ~35min
completed: 2026-08-26
status: complete
---

# Phase 2 Plan 4: Gerätedurchgang — Flash, Entity-Inventar, HID-01/HID-02-Verdikt, Netzausfall Summary

**Der in 02-01 gebaute Stand (`6b95b8b452ab`) läuft belegt auf dem produktiven Gerät; Report `0x22` antwortet (75 saubere Lesezyklen, kein einziger `ESP_ERR_*`), alle sechs zurückgestellten Geräteprüfungen sind mit Beleg abgeschlossen, und der einzige zugelassene Eingriff — ein 110-sekündiger Netzausfall — hat `on_battery` und `charging` belegt, ohne die Batterie unter 97 % zu fahren; ein NUT-Status-Timing in Home Assistant bleibt als offener, nicht durch Vermutung geschlossener Befund stehen.**

## Performance

- **Duration:** ~35 min (inkl. blockierender Checkpoint-Pause für den Netzausfall)
- **Completed:** 2026-08-26
- **Tasks:** 3/3 (Aufgabe 2 war ein `checkpoint:human-action`, vom Nutzer am Gerät durchgeführt)
- **Files modified:** 1 (neu angelegt)

## Accomplishments

- Vorflug bestätigt: beide Repos sauber, `tools/component-sha.sh` → `6b95b8b452ab` (kein `-dirty`/`unknown`), Vorzustand-Inventar vor dem Flash festgehalten (`ok=47 SKIP=1 FAIL=2`, die zwei `FAIL` waren die erwartungsgemäß noch fehlenden neuen Entities).
- Dauermitschnitt (D-14) vor dem Flash scharf gestellt (`tools/ausfall-dauerlauf.sh installieren && starten`), lief lückenlos durch Build, Flash, Netzausfall und Befunderhebung und blieb danach **aktiv** — Grundlage für Plan 02-06.
- `./build.sh compile` und `LOG_SECONDS=90 ./upload.sh eaton-ellipse-eco.yaml` — beide Exitcode 0. Bauzeit `2026-08-26 13:02:49 +0000`, Komponenten-SHA `6b95b8b452ab`, SHA-Beleg über die Entity `Komponenten-SHA`, `Boot seems successful`.
- `tools/entity-inventar.sh --sekunden 60` nach dem Flash: **Exitcode 0**, `ok=49 SKIP=1 FAIL=0`. Beide neuen Diagnose-Entities aus 02-01 tragen Werte (`battery_charge_low_setting = 20 %`, `battery_charge_low_delta = 0 %`) — **SOAK-02 mechanisch erfüllt**.
- **HID-01 entschieden: Report `0x22` antwortet.** 75 aufeinanderfolgende erfolgreiche `0x22-Gegenprobe`-Lesezyklen im Dauermitschnitt (15:05:07 bis 15:17:27, ~10s-Takt), durchgehend `raw: 20`, Delta zu Report `0x08` konstant `0 %`, kein einziges `ESP_ERR_*` im gesamten 41.000+-Zeilen-Mitschnitt. Der additive Lesezweig aus 02-01 **bleibt**; kein Rücknahmepaket, kein zweiter Flash für HID-01 nötig.
- **HID-02 abgeschlossen:** alle sechs zurückgestellten Tasks (6, 7, 8, 8a, 10, 11) mit Gerätebeleg — `output.frequency.nominal`/`ups.power.nominal` gegen die kanonische `usbhid-ups`-Referenz gehalten, drei Entities aus Task 8 bestätigt, keine Kürzungswarnung für Report `0x01`/`0x06`, `on_battery`-Wechsel um 15:09:17.728 und `charging`-Wechsel um 15:11:07.724 im Mitschnitt belegt.
- Provozierter Netzausfall (D-01, Aufgabe 2) durchgeführt: Netzstecker ~15:08 gezogen, `on_battery` ON 15:09:17, sofort wieder gesteckt, `charging` ON 15:11:07 — rund 110 s Gesamtdauer, niedrigste `Battery Charge` 97 %, kein Abbruchkriterium gegriffen, kein USB-Abriss provoziert (D-02).
- `docs/hid-robustheit/geraetedurchgang-befund.md` festgeschrieben — acht Abschnitte: Flash/Provenienz, SOAK-02, HID-01, HID-02, Netzausfall-Ablauf, ein offener NUT/HA-Befund, „Was dieser Durchgang nicht belegt", Dauermitschnitt-Status.
- Loop Time nach Flash gegen die Grundlinie 986–1838 ms (`01-UAT.md` Test 8) gehalten: 1178–1985 ms über 20 Messpunkte, obere Werte moderat (3–8 %) über der bisherigen Obergrenze — konsistent mit einem schnellen, erfolgreichen Zusatzlesevorgang, nicht mit einem Timeout.

## Task Commits

1. **Aufgabe 1: Vorflug, Flash und Entity-Inventar** — kein Repo-Commit (reine Mess-/Flash-Aufgabe, `<files>` im Plan ausdrücklich leer; `git status --porcelain` blieb in beiden Repos während der gesamten Aufgabe leer)
2. **Aufgabe 2: Der einzige Eingriff — Netzausfall provozieren (D-01)** — `checkpoint:human-action`, vom Nutzer am Gerät durchgeführt, kein Repo-Commit
3. **Aufgabe 3: Befund erheben und festschreiben** — `bbef46a` (docs) — `docs/hid-robustheit/geraetedurchgang-befund.md`

**Plan metadata:** *(nach diesem Dokument, siehe `<final_commit>`)*

## Files Created/Modified

- `docs/hid-robustheit/geraetedurchgang-befund.md` — neu; kanonisches Befunddokument des Gerätedurchgangs

## Decisions Made

- **HID-01-Verdikt „antwortet" statt „STALL" oder „unentschieden"** — 75 konsekutive Erfolgszyklen ohne eine einzige `ESP_ERR_*`-Zeile lassen keine andere Lesart zu; der additive Lesezweig aus 02-01 bleibt unverändert im Code, dieser Plan ändert keinen Quelltext.
- **NUT-Status-Timing in Home Assistant als offener Befund, nicht als Fehler oder Fehlwahrnehmung gewertet.** Nutzerbericht: `sensor.eaton_status_data_3` (HA-NUT-Integration) nahm während des Termins sowohl „Online" als auch „On Battery" an; die zeitliche Lage (~30 s Verzug beim Ausfall, ~40 s beim Wiedereinstecken, in beiden Richtungen ähnlich groß) spricht eher für ein eigenes Poll-Intervall der HA-Integration als für ein Hängenbleiben auf „Online" — das ist aber eine **Lesart**, keine belegte Tatsache, weil kein Protokoll den exakten Wert um 15:09:47 festgehalten hat. `nut_server.cpp` selbst (`ups_data_fresh()`, `get_ups_status()`) wurde gelesen und zeigt keinen strukturellen Zwischenspeicher, der eine veraltete Antwort über einen laufend erfolgreichen Lesezyklus hinweg halten könnte — das deckt aber nur den `nut_server`-Pfad ab, nicht die HA-NUT-Integration selbst.
- **Vierte Beobachtbarkeitsgrenze festgehalten:** Der NUT-Protokollverkehr auf Port 3493 ist von keinem der beiden Beobachtungskanäle erfasst (Dauermitschnitt: nur ESPHome-`/events`; HA-Historie: nur Entity-Zustände, nicht die Leitung). Genau deshalb ließ sich der NUT/HA-Befund nicht abschließend aus Belegen entscheiden.
- **Kein Rücknahmepaket, kein zweiter Flash.** Da HID-01 mit „antwortet" entschieden ist, bleibt der bereits geflashte Stand (`6b95b8b452ab`) unverändert und trägt später Tag 0 (D-10) — der im Plan vorgesehene Best-Case-Pfad aus D-04 ist eingetreten.

## Deviations from Plan

None — plan wie geschrieben ausgeführt. Der Netzausfall verlief exakt nach den in Aufgabe 2 vorgegebenen Schritten und Abbruchkriterien; keines der fünf Kriterien griff.

**Zusätzlich, außerhalb des ursprünglichen Plantexts, aber mit Deckung durch die Deviation-Regeln (Rule 2 — fehlende kritische Beobachtung ergänzt):** Der Orchestrator hat während der Befunderhebung eine Anomalie im NUT/HA-Status-Timing identifiziert (Nutzerbericht: NUT zeigte scheinbar verzögert „On Battery"). Das war im Plantext nicht vorgesehen, gehört aber zur Kernaussage von HID-02/SOAK-02 (Beobachtbarkeit der drei abhängigen Verbraucher) und wurde deshalb mit vollem Beleg, expliziter Lesart und ausdrücklich offen gehaltener Restunsicherheit im Befunddokument aufgenommen — kein Code wurde dafür geändert, die Klärung bleibt Plan 02-05 bzw. `docs/offene-punkte.md` überlassen.

## Issues Encountered

Keine technischen Probleme. Die einzige Besonderheit war die NUT/HA-Timing-Frage oben, die bewusst als offener Befund statt als abschließende Aussage dokumentiert wurde — das Projekt hat bereits einmal eine überdehnte Deutung mehrdeutiger Evidenz zurücknehmen müssen (Commit `9317ee5` zum 14:05-Ausfall vom 2026-08-25), dieselbe Vorsicht wurde hier von Anfang an angewendet.

## Threat Flags

| Flag | File | Description |
|------|------|--------------|
| threat_flag: unmonitored-protocol-surface | esphome-components/components/nut_server/nut_server.cpp (Port 3493) | Der NUT-Protokollverkehr, über den die drei abhängigen Verbraucher tatsächlich mit der USV sprechen, wird von keinem der beiden Beobachtungskanäle (Dauermitschnitt, HA-Historie) erfasst. Ein echtes Fehlverhalten auf dieser Schnittstelle während eines realen Ausfalls wäre im Nachhinein nicht rekonstruierbar. Nicht im ursprünglichen Bedrohungsregister dieses Plans erfasst — dort ging es nur um den ESPHome-`/events`-Kanal. Kandidat für `docs/offene-punkte.md`, Entscheidung bei Plan 02-05 oder später. |

## User Setup Required

None — keine externe Dienstkonfiguration nötig. Der Dauermitschnitt läuft bereits (`tools/ausfall-dauerlauf.sh installieren && starten`, aus 02-02 und dieser Aufgabe 1 heraus) und bleibt aktiv.

## Next Phase Readiness

- Das Gerät läuft belegt auf `6b95b8b452ab`; SOAK-02, HID-01 und HID-02 sind entschieden und in `docs/hid-robustheit/geraetedurchgang-befund.md` festgehalten.
- Der Dauermitschnitt (D-14) läuft ununterbrochen seit vor dem Flash weiter — `tools/ausfall-dauerlauf.sh status` meldet `active`. Plan 02-06 kann Tag 0 gegen denselben, seit diesem Termin laufenden Kanal ausrufen.
- **Offen für 02-05:** die Umsetzung des HID-01-Verdikts in `tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv` (Tabellenzeile bestätigen statt weiterhin offen formulieren), die Korrektur von `docs/offene-punkte.md`/`docs/nut-variablen-abgleich.md` auf den Schlussstand (HID-04), sowie die Entscheidung, ob der NUT/HA-Status-Befund weitere Beobachtbarkeit (Port 3493) oder nur eine Dokumentationsnotiz braucht.
- **Offen für 02-06:** Tag 0 selbst wird erst nach dem letzten Flash der Phase ausgerufen (D-10) — dieser Plan hat geflasht, aber Tag 0 noch nicht erklärt; das bleibt in der Plan-Reihenfolge dieser Phase so vorgesehen.

---
*Phase: 02-ger-tedurchgang-rollout-deckungsabgleich-startfreigabe*
*Completed: 2026-08-26*

## Self-Check: PASSED

Beide referenzierten Dateien vorhanden (`docs/hid-robustheit/geraetedurchgang-befund.md`,
diese SUMMARY.md), Commit-Hash `bbef46a` in der Git-Historie nachweisbar, Dauermitschnitt
zum Zeitpunkt dieser Prüfung weiterhin `active`.
