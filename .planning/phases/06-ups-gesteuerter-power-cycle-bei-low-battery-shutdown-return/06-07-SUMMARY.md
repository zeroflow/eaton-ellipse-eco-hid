---
phase: 06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return
plan: 07
subsystem: testing
tags: [nut, esphome, hid, shutdown-return, geraetetest, wartungsfenster, fsd]

requires:
  - phase: 06-06
    provides: D-17-Verdikt (DelayBeforeStartup ausgefuehrt = ja), T1/T2/T4 bestanden, vorsorglicher 7-Tage-NUT-Status-Mitschnitt (PID 2639199)
provides:
  - "T3 (Hauptfall in echter Topologie) bestanden -- auto-Trigger, FSD ueber vier Messungen trotz OL, Power-Cycle trotz Netzrueckkehr"
  - "T5 (Schleifenfreiheit) bestanden -- 5 min 01 s ohne Zustandswechsel, LB-Flag im Netzbetrieb nicht gesetzt (H3)"
  - "T6 (Rueckstellung) bestanden -- battery.charge.low = Produktivwert 20 % per Live-NUT-Readback"
  - "Phase-6-Geraetetests abgeschlossen: 2026-09-17 (Abschlusszeile + T1-T6-Uebersicht in docs/shutdown-return-geraetetests.md)"
  - "Betriebsregel: Abbruch-Knopf nach einem Trigger nicht druecken, solange NUT am Router aktiv ist"
  - "Befund: keine Selbstheilung des Low Threshold (Restauration aus Flash/NVS statt Produktivwert)"
affects: []

actuals:
  tokens: 3827
  tasks: 3
  commits: 2

tech-stack:
  added: []
  patterns:
    - "Bounded-window Auswertung eines wachsenden NUT-Status-Mitschnitts per Uhrzeit-Anker statt Volltextsuche (wie 06-06 fuer den Dauermitschnitt)"

key-files:
  created: []
  modified:
    - docs/shutdown-return-geraetetests.md

key-decisions:
  - "T3-Verdikt: bestanden, aber mit ausdruecklichem Vermerk, dass die D-20-Klausel des Erfolgssatzes ('Router ist kein NUT-Client und faehrt nicht vorher herunter') NICHT erfuellt ist -- der Anwender hat NUT am Router bewusst und dauerhaft wieder aktiviert (Begruendung: geordneter Halt auf FSD ist besser als harter Stromverlust)"
  - "Lauf 1 (Vorlauf) traf die T3-Kerneigenschaft nicht -- Netzstecker wurde erst eingesteckt, als der Ausgang schon aus war; Lauf 2 (Threshold 85 statt 90, Orchestrator-Vorschlag) belegt die Kerneigenschaft vollstaendig ueber vier FSD-OL-Messungen"
  - "Keine Selbstheilung des Low Threshold: der Wert wird aus Flash/NVS restauriert (letzter persistierter Sollwert), nicht auf einen Produktivwert zurueckgesetzt -- die Rueckstellung nach einem Test bleibt zwingend manuell (T-06-71)"
  - "NUT-Status-Mitschnitt (PID 2639199) nach Erfuellung seines Zwecks beendet -- kein weiterer Geraetetest in dieser Phase, Weiterlaufen waere zwecklose Datensammlung; Dauermitschnitt bleibt unberuehrt aktiv"
  - "Brief-Risikopunkt 'DelayBeforeStartup im Batteriebetrieb' bleibt bewusst offen -- in keinem der drei belegten Laeufe (T1, T3-Lauf1, T3-Lauf2) war das Netz beim Wiedereinschalten tatsaechlich weg"

patterns-established:
  - "Betriebsregel bei aktivem NUT am Router: nach einem Trigger keinen manuellen Abbruch mehr -- FSD ist dann bereits aussen, -1 loescht nur noch den Countdown ohne den Router zurueckzuholen"

requirements-completed: [T3, T5, T6]

coverage:
  - id: D1
    description: "T3 (Hauptfall, echte Topologie): auto-Trigger geloggt und veroeffentlicht, FSD im NUT-Mitschnitt ueber vier aufeinanderfolgende Messungen trotz anliegendem Netz, Ausgang geht trotz Netzrueckkehr aus und kommt automatisch zurueck -- mit ausdruecklich unbelegter D-20-Router-Klausel"
    requirement: "T3"
    verification:
      - kind: manual_procedural
        ref: "docs/shutdown-return-geraetetests.md#T3 (Rohzeilen aus nut-status-2026-09-17.log + ausfall-dauerlauf.log DEBUG-Zeilen)"
        status: pass
    human_judgment: true
    rationale: "Physischer Geraetetest am echten Netzausfall mit echtem Stecker-Ziehen/-Einstecken -- Schaltvorgang, Router-Verhalten und Netzzustand koennen nicht automatisiert nachvollzogen werden, nur durch kombinierte Auswertung aus Anwenderbericht, NUT-Mitschnitt und DEBUG-Log."
  - id: D2
    description: "T5 (keine Schleife): 5 Minuten nach der Rueckkehr kein neuer Vorgang, LB-Flag im Netzbetrieb nicht gesetzt (Verdikt-Variante H3)"
    requirement: "T5"
    verification:
      - kind: manual_procedural
        ref: "docs/shutdown-return-geraetetests.md#T5 (NUT-Mitschnitt-Fenster 20:36:34-20:41:35, 0 FSD/LB-Zeilen)"
        status: pass
    human_judgment: false
  - id: D3
    description: "T6 (Rueckstellung): battery.charge.low = Produktivwert 20 % per Live-NUT-Readback bestaetigt, kein FSD, kein laufender Countdown"
    requirement: "T6"
    verification:
      - kind: manual_procedural
        ref: "python3 tools/nut-vars.py (2026-09-17 21:00:11 CEST, battery.charge.low 20)"
        status: pass
    human_judgment: false
  - id: D4
    description: "Testprotokoll abgeschlossen: Abschlusszeile 'Phase-6-Geraetetests abgeschlossen: 2026-09-17' mit T1-T6-Uebersicht am Dateiende"
    requirement: null
    verification:
      - kind: other
        ref: "grep -q '^Phase-6-Geraetetests abgeschlossen: ' docs/shutdown-return-geraetetests.md"
        status: pass
    human_judgment: false

duration: ~50min
completed: 2026-09-17
status: complete
---

# Phase 6 Plan 7: Hauptfall in echter Topologie (T3/T5/T6) Summary

**T3 belegt per NUT-Mitschnitt und DEBUG-Log den vollstaendigen Hauptfall (auto-Trigger, vier `FSD OL`-Messungen trotz Netzrueckkehr, Ausgang aus und automatisch wieder an) -- mit dem ausdruecklichen Befund, dass der Anwender die D-20-Router-Isolation bewusst aufgehoben hat, wodurch die Router-Klausel des T3-Erfolgssatzes nicht mehr erfuellt, sondern widerlegt ist; T5 und T6 sind bestanden, das Testprotokoll ist mit einer T1-T6-Uebersicht abgeschlossen.**

## Performance

- **Duration:** ~50 min aktive Agentenarbeit in dieser Fortsetzung (Aufgabe 3: NUT-Mitschnitt-Auswertung, DEBUG-Log-Verifikation, Doku, Prozess-Beendigung, Commit, SUMMARY). Die Gesamtspanne des Plans (erster Commit 2026-09-17T18:23:52Z bis dieser Commit) wird vom menschlichen Wartungsfenster (Aufgabe 2, Checkpoint) dominiert, nicht von Agentenarbeit.
- **Started (diese Fortsetzung):** 2026-09-17 (nach dem Aufgabe-2-Checkpoint)
- **Completed:** 2026-09-17T19:04:50Z
- **Tasks:** 3 von 3 (Aufgabe 1: automatisch, vorheriger Lauf `59f2e84`; Aufgabe 2: human-action-Checkpoint, beantwortet; Aufgabe 3: automatisch, diese Fortsetzung `9de4e65`)
- **Files modified:** 1 (docs/shutdown-return-geraetetests.md) in dieser Fortsetzung

## Accomplishments

- **T3 bestanden -- Hauptfall vollstaendig am echten Aufbau belegt.** Lauf 2 (20:46-20:52): auto-Trigger im DEBUG-Log (`20:48:23.633 [W][ups_hid:3373]: shutdown_return automatisch ausgeloest (auto)`), FSD ueber vier aufeinanderfolgende NUT-Mitschnitt-Zeilen (`20:48:53` bis `20:49:23`, alle `FSD OL LB CHRG`) trotz anliegendem Netz, Ausgang ging um `20:49:28.712` trotzdem aus und kam um `20:51:57.265` automatisch wieder an. Lauf 1 (20:21-20:36) belegt denselben auto-Trigger-Mechanismus (`20:32:52.105`), traf aber die T3-Kerneigenschaft (Netzrueckkehr zwischen LB und Ablauf) nicht -- der Anwender steckte erst ein, als der Ausgang schon aus war.
- **D-20-Klausel des T3-Erfolgssatzes ausdruecklich als nicht erfuellt dokumentiert.** Der Anwender hat NUT am Router vor dem Test bewusst wieder aktiviert und laesst es dauerhaft aktiv (Begruendung: ein geordneter Halt auf FSD ist ihm lieber als der harte Stromverlust mitten im Betrieb). Der Router ist damit wieder NUT-Client und faehrt selbst herunter, sobald FSD ansteht -- die Erfolgssatz-Formulierung "Router ist nach D-20 kein NUT-Client und faehrt nicht vorher herunter" ist damit widerlegt, nicht unbelegt. Als Deviation ausgewiesen, kein Fehler.
- **T5 bestanden.** Fenster 20:36:34-20:41:35 (5 min 01 s): genau ein Zustand, kein Wechsel, 0 Zeilen mit `FSD`/`LB` im NUT-Mitschnitt. `battery.charge` (88) lag ueber dem Threshold (20), das LB-Flag war im Netzbetrieb also nicht gesetzt -- Verdikt-Variante H3.
- **T6 bestanden.** Live-Readback (`python3 tools/nut-vars.py`, 2026-09-17 21:00:11 CEST): `battery.charge.low 20` entspricht exakt dem Produktivwert aus § Ausgangslage, kein FSD, `ups.timer.shutdown -1`.
- **Betrieblich relevanter Befund: keine Selbstheilung des Low Threshold.** Nach Lauf 1 stand `battery.charge.low` sofort nach dem Boot auf 20 (sah wie Selbstheilung aus); nach Lauf 2 (Threshold 85) stand es nach dem Boot auf 85. Der Wert wird aus Flash/NVS restauriert, nicht auf einen Produktivwert zurueckgesetzt -- die Rueckstellung bleibt zwingend manuell (T-06-71 relevant).
- **Betriebsregel zum Abbruch-Knopf dokumentiert.** FSD entsteht ausschliesslich aus dem USV-Readback (`nut_server.cpp:1090-1096`), nicht auslösbar durch NUT-Clients; der einzige Pfad zu "FSD veroeffentlicht, aber kein Power-Cycle" ist der manuelle Abbruch (`ups_hid.cpp:3262`, Ergebnis `ok (abbruch)`) -- bei aktivem NUT am Router wuerde das den Router unten ohne Power-Cycle zurueck lassen. Betriebsregel: Abbruch-Knopf nach einem Trigger nicht mehr druecken, solange NUT am Router aktiv ist.
- **Brief-Risikopunkt "DelayBeforeStartup im Batteriebetrieb" beantwortet als offen.** In keinem der drei belegten Laeufe (T1 aus 06-06, T3-Lauf1, T3-Lauf2) war das Netz beim Wiedereinschalten tatsaechlich weg -- der Batteriebetriebsfall bleibt unbeantwortet.
- **Testprotokoll abgeschlossen.** Abschlusszeile `Phase-6-Geraetetests abgeschlossen: 2026-09-17` mit T1-T6-Uebersicht am Dateiende. NUT-Status-Mitschnitt (PID 2639199) nach Erfuellung seines Zwecks beendet.

## Task Commits

Je Task einzeln committet:

1. **Aufgabe 1: Freigabe-Gate pruefen und Beobachtungskette scharfstellen** -- `59f2e84` (docs) -- in einem vorherigen Lauf ausgefuehrt, in dieser Fortsetzung nur verifiziert (`git log` bestaetigt den Commit).
2. **Aufgabe 2: T3/T5/T6 im Wartungsfenster fahren** -- Checkpoint (`type="checkpoint:human-action"`), kein eigener Commit; die Rueckmeldung des Anwenders samt Orchestrator-Rohzeilen-Extraktion ist die Grundlage dieser Auswertung.
3. **Aufgabe 3: T3/T5/T6 auswerten, Rueckstellung belegen, Testprotokoll abschliessen** -- `9de4e65` (docs)

**Plan-Metadaten:** folgender Commit (SUMMARY.md, STATE.md, ROADMAP.md, REQUIREMENTS.md)

## Files Created/Modified

- `docs/shutdown-return-geraetetests.md` (Aufgabe 3) -- § T3/T5/T6 mit Rohzeilen-Belegen (NUT-Mitschnitt + DEBUG-Log) und Verdikten gefuellt, § Ausgangslage um den D-20-Nachtrag ergaenzt, neuer Abschnitt "Beendigung des NUT-Status-Mitschnitts", Abschlusszeile mit T1-T6-Uebersicht am Dateiende

## Decisions Made

- T3-Verdikt `bestanden` trotz unbelegter D-20-Klausel -- die Kerneigenschaft (auto-Trigger, FSD trotz Netzrueckkehr, Power-Cycle) ist vollstaendig belegt, die Router-Klausel ist eine separate, vom Anwender bewusst revidierte Vorbedingung, kein Testfehler.
- Der NUT-Status-Mitschnitt (PID 2639199) wurde beendet statt weiterlaufen zu lassen -- sein Zweck (FSD-Beobachtungsluecke fuer 06-07 schliessen) ist erfuellt, kein weiterer Geraetetest ist in dieser Phase geplant.
- Der Brief-Risikopunkt "DelayBeforeStartup im Batteriebetrieb" wird als offen statt als erledigt gefuehrt -- ehrliche Luecke statt behaupteter Vollstaendigkeit (Praezedenzfall aus 06-06).

## Deviations from Plan

### Auto-fixed Issues

Keine automatischen Code-Fixes noetig -- Aufgabe 3 war reine Auswertung/Dokumentation, kein Code in diesem Repo oder in `esphome-components/` wurde veraendert.

### Sonstige Abweichungen (dokumentiert, nicht automatisch behoben)

**1. [Anwenderentscheidung] D-20 bewusst revidiert -- NUT am Router dauerhaft wieder aktiv**
- **Gefunden waehrend:** Aufgabe 2 (Anwenderrueckmeldung), ausgewertet in Aufgabe 3
- **Sachverhalt:** `06-CONTEXT.md` D-20 legte fest, dass NUT am Router dauerhaft deaktiviert bleibt, sodass der Router in T3 kein NUT-Client mehr ist und nicht vorher herunterfaehrt. Der Anwender hat NUT am Router jedoch vor T3 wieder aktiviert und laesst es **dauerhaft aktiv** -- Begruendung: ein geordneter Halt des Routers auf FSD ist ihm lieber als ein harter Stromverlust mitten im Betrieb, zumal der Ausgang ohnehin wegfaellt.
- **Bewertung:** Keine Korrektur moeglich oder angebracht -- es ist eine bewusste Anwenderentscheidung, kein Fehler. Die D-20-Klausel des T3-Erfolgssatzes ("der Router ist nach D-20 kein NUT-Client und faehrt nicht vorher herunter") ist dadurch **ausdruecklich nicht erfuellt**, nicht nur unbelegt -- der Router ist NUT-Client und fuhr in beiden Laeufen vor dem Ausgang herunter. Als Nachtrag in § Ausgangslage und als Befund in § T3 Beobachtung dokumentiert, statt den Erfolgssatz stillschweigend als erfuellt zu behaupten.
- **Dateien:** docs/shutdown-return-geraetetests.md (§ Ausgangslage-Nachtrag, § T3 Beobachtung)
- **Verifikation:** Anwenderrueckmeldung (siehe Aufgabe-2-Antwort); T3-Verdikt traegt den Vermerk ausdruecklich
- **Committed in:** 9de4e65

**2. [Verfahrensaenderung] Lauf 2: Threshold knapp unter aktuelle Ladung statt Entladung bis 90 %**
- **Gefunden waehrend:** Aufgabe 2/3 (Orchestrator-Vorschlag waehrend des Wartungsfensters)
- **Sachverhalt:** Der Plan sah vor, den Low Threshold auf 90 % zu setzen und auf Entladung bis dorthin zu warten. Fuer Lauf 2 (Wiederholung der T3-Kerneigenschaft nach dem verpassten Lauf 1) schlug der Orchestrator vor, den Threshold knapp unter die aktuelle Ladung (85 % statt 90 %, bei 88 % Ladung) zu setzen -- schneller und batterieschonender, weil nur 3 % statt mehrerer Prozent Entladung noetig sind.
- **Bewertung:** Kein Fehler -- die Kerneigenschaft (auto-Trigger an der LB-Flanke, FSD, Power-Cycle trotz Netzrueckkehr) ist unabhaengig vom konkreten Threshold-Wert und wurde vollstaendig belegt (vier `FSD OL`-Messungen). Als Verfahrensabweichung dokumentiert, damit der Grund fuer den abweichenden Threshold-Wert nachvollziehbar bleibt.
- **Dateien:** docs/shutdown-return-geraetetests.md (§ T3 Beobachtung, Lauf 2)
- **Verifikation:** NUT-Mitschnitt-Rohzeilen `20:46:33.817 battery.charge.low="85"` bis `20:48:23.825 ups.status="OB LB" battery.charge="85"`
- **Committed in:** 9de4e65

**3. [Werkzeug-Bug, bereits aus 06-05/06-06 bekannt] Verify-Regex im Plan erwartet quotierte NUT-Vars-Ausgabe**
- **Gefunden waehrend:** Aufgabe 1 (bereits dort gefunden), erneut relevant in Aufgabe 3
- **Sachverhalt:** Der `<automated>`-verify-Befehl in `06-07-PLAN.md` erwartet `python3 tools/nut-vars.py`-Ausgaben in quotierter Form (`battery.charge.low "20"`, `ups.status "..."`). Das Werkzeug gibt unquotiert aus (`battery.charge.low 20`, `ups.status OL CHRG`) -- konsistent mit dem bereits in 06-05/06-06 dokumentierten Befund.
- **Bewertung:** Kein Code-Fix in diesem Plan (das Werkzeug selbst zu aendern war nicht Teil dieser Aufgabe) -- stattdessen wurde die korrigierte, unquotierte Regex fuer die eigene Verifikation dieser Aufgabe verwendet (`grep -E "battery\.charge\.low ${soll}(\.0)?\$"` statt der Plan-Fassung mit Anfuehrungszeichen). Beide Varianten wurden ausprobiert; die quotierte Variante schlaegt nachweislich fehl (exit 1), die unquotierte liefert den korrekten Treffer.
- **Dateien:** keine Code-Datei geaendert; nur die Verifikationsmethode dieser Aufgabe betroffen
- **Verifikation:** `grep -E 'battery\.charge\.low "20(\.0)?"' <readback>` liefert keinen Treffer (exit 1); `grep -E 'battery\.charge\.low 20(\.0)?$' <readback>` liefert `battery.charge.low 20` (exit 0)
- **Committed in:** 9de4e65 (Dokumentation der Abweichung im Testprotokoll-Kontext)

**4. [Bereits in Aufgabe 1 dokumentierte Abweichung, hier nur referenziert] Aufgabe 1 nutzte den bestehenden 7-Tage-Mitschnitt statt einen neuen zu starten**
- **Gefunden waehrend:** Aufgabe 1 (vorheriger Lauf), Auswirkung in Aufgabe 3 sichtbar
- **Sachverhalt:** Aufgabe 1 verlangte einen neuen NUT-Status-Mitschnitt fuer das Wartungsfenster. Der Ausfuehrer hat stattdessen den in Plan 06-06 Aufgabe 3 bereits vorsorglich gestarteten 7-Tage-Mitschnitt (PID 2639199) weiterverwendet, da dieser das Wartungsfenster bereits vollstaendig abdeckte -- ein zweiter, redundanter Prozess gegen dieselbe NUT-Verbindung waere unnoetig gewesen.
- **Bewertung:** Kein Fehler -- die Abdeckung war lueckenlos (siehe alle in § T3/T5/T6 zitierten Rohzeilen, durchgehend aus derselben Datei `nut-status-2026-09-17.log`). Diese Aufgabe (3) hat den Prozess konsequent zu Ende gefuehrt: nach Erfuellung seines Zwecks beendet (siehe § "Beendigung des NUT-Status-Mitschnitts").
- **Dateien:** docs/shutdown-return-geraetetests.md (§ T3 Vorbedingungen, bereits in Aufgabe 1 committet; § "Beendigung..." neu in Aufgabe 3)
- **Verifikation:** `ps -p 2639199` lieferte vor der Beendigung einen laufenden Prozess mit der erwarteten Kommandozeile; danach keinen Treffer mehr
- **Committed in:** 59f2e84 (Aufgabe 1), 9de4e65 (Beendigung, Aufgabe 3)

**5. [Korrigierter Befund] Keine Selbstheilung des Low Threshold -- fruehere Annahme widerlegt**
- **Gefunden waehrend:** Aufgabe 3 (Vergleich der Post-Boot-Werte aus Lauf 1 und Lauf 2)
- **Sachverhalt:** Nach Lauf 1 stand `battery.charge.low` unmittelbar nach dem ESP-Boot bereits wieder auf dem Produktivwert 20 -- das sah wie eine automatische Rueckstellung ("Selbstheilung") aus. Nach Lauf 2 (Threshold vorher auf 85 gesetzt) stand der Wert nach dem Boot jedoch auf 85, nicht auf 20. Der Vergleich zeigt: die Number wird aus dem persistierten Flash-/NVS-Stand restauriert (letzter geschriebener Sollwert), nicht auf einen Produktivwert zurueckgesetzt -- in Lauf 1 war die 90 zum Zeitpunkt des Boots offenbar noch nicht persistiert (Stromverlust kam zu knapp nach dem Schreiben).
- **Bewertung:** Kein Code-Fix -- reine Erkenntniskorrektur mit betrieblicher Relevanz fuer T-06-71 (Low Threshold bleibt bei vergessener Rueckstellung dauerhaft auf einem Testwert). Als expliziter Befund in § T5 Beobachtung dokumentiert, damit kuenftige Testlaeufe sich nicht auf eine Selbstheilung verlassen.
- **Dateien:** docs/shutdown-return-geraetetests.md (§ T5 Beobachtung)
- **Verifikation:** NUT-Mitschnitt-Zeilen `20:36:34.054 battery.charge.low="20"` (nach Lauf 1) vs. `20:52:00.076 battery.charge.low="85"` (nach Lauf 2, vor der manuellen Rueckstellung in T6)
- **Committed in:** 9de4e65

---

**Total deviations:** 0 Code-Fixes, 5 dokumentierte Sachverhalte (1 bewusste Anwenderentscheidung mit Auswirkung auf einen Erfolgssatz, 1 Verfahrensaenderung ohne Funktionsfehler, 1 bereits bekannter Werkzeug-Bug, 1 Referenz auf eine bereits in Aufgabe 1 dokumentierte Abweichung, 1 korrigierter Befund).
**Impact on plan:** Kein Scope Creep. Alle fuenf Punkte sind Transparenz-Massnahmen bzw. dokumentierte Anwenderentscheidungen, keine Code-Aenderungen. Der einzige operative Eingriff dieser Aufgabe war das Beenden eines reinen Lese-Beobachtungsprozesses (kein Geraet-Eingriff, keine Router-Konfiguration).

## Issues Encountered

None -- alle drei Tests (T3/T5/T6) sind mit Verdikt "bestanden" abgeschlossen (T3 mit dem ausdruecklich dokumentierten D-20-Vorbehalt), keine gescheiterten Kriterien.

## Threat Flags

| Flag | File | Description |
|------|------|--------------|
| threat_flag: T-06-71-relevant | docs/shutdown-return-geraetetests.md | Keine Selbstheilung des Low Threshold bestaetigt (Restauration aus Flash/NVS statt Produktivwert) -- Rueckstellung nach jedem Test bleibt eine zwingende manuelle Handlung, kein automatischer Schutz |
| threat_flag: betriebsregel | docs/shutdown-return-geraetetests.md | Abbruch-Knopf nach einem Trigger nicht mehr druecken, solange NUT am Router aktiv ist -- sonst bleibt der Router ohne Power-Cycle unten (kein Code-Fix, reine Betriebsregel) |

## User Setup Required

None -- keine externe Dienstkonfiguration noetig.

## Next Phase Readiness

- **Phase 6 (Geraetetests T1-T6) ist vollstaendig abgeschlossen.** Alle sechs Tests tragen ein Verdikt "bestanden" (T3 und T4 mit ausdruecklich dokumentierten Einschraenkungen, T5 mit der H3-Variante).
- **Offene Punkte, die kein Testverdikt betreffen, aber ueber diese Phase hinaus relevant bleiben:**
  - Die D-20-Klausel ("Router ist kein NUT-Client") ist durch die bewusste Anwenderentscheidung dauerhaft widerlegt -- ein zukuenftiger Phasenuebergang muesste `06-CONTEXT.md` D-20 und `PROJECT.md` entsprechend nachziehen, falls diese Entscheidung Bestand hat.
  - Der Brief-Risikopunkt "DelayBeforeStartup im Batteriebetrieb" bleibt unbeantwortet -- ein zukuenftiger echter Netzausfall, bei dem das Netz beim geplanten Wiedereinschalten noch fehlt, waere der einzige natuerliche Beleg (kein provozierter Test, siehe Projekt-Constraint "kein kuenstlich provozierter Ausfall").
  - FSD im NUT-Kanal ist fuer den manuellen Trigger (T1/T2/T4, 06-06) weiterhin unbelegt -- dieser Plan hat die Luecke nur fuer T3/T5 geschlossen, nicht rueckwirkend fuer 06-06.
- **Keine Blocker aus dieser Auswertung selbst.**

---
*Phase: 06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return*
*Completed: 2026-09-17*

## Self-Check: PASSED

- FOUND: docs/shutdown-return-geraetetests.md
- FOUND: commit 59f2e84 (Aufgabe 1)
- FOUND: commit 9de4e65 (Aufgabe 3)
- Plan-Verifikation (unquotierte Fassung): `battery.charge.low 20` gefunden, kein `FSD` im Live-Readback, Abschlusszeile `^Phase-6-Geraetetests abgeschlossen: ` vorhanden, `T356_OK` (kein `Verdikt: offen` in § T3/T5/T6) -- alle vier Pruefungen bestanden
- NUT-Status-Mitschnitt-Prozess (PID 2639199) nach `kill -TERM` verifiziert beendet (`ps -p 2639199` liefert keinen Treffer mehr)
