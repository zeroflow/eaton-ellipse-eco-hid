---
phase: "06"
slug: "ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return"
status: verified
# threats_open = count of OPEN threats at or above workflow.security_block_on severity (the blocking gate)
threats_open: 0
asvs_level: 1
created: "2026-09-17"
---

# Phase 06 — Security

> Per-phase security contract: threat register, accepted risks, and audit trail.

Register planungszeitlich verfasst (`register_authored_at_plan_time: true`) — die 39 eindeutigen
Threats stammen aus den `<threat_model>`-Bloecken der sieben Plaene 06-01 bis 06-07. T-06-SC steht
wortgleich in allen sieben Plaenen und zaehlt einmal.

Die Verifikation lief auf ASVS-L1-Tiefe. Der Auditor hat die Testlaeufe selbst ausgefuehrt statt sie
aus den SUMMARY-Dateien zu uebernehmen: `tests/shutdown_return_test.sh` (a)-(z),
`tests/shutdown_return_host_test.sh` H1-H13, `tests/nut_fsd_test.sh` (1)-(6),
`tests/shutdown_return_deskriptor_test.sh` und `tests/nut_read_commands_unauthenticated_test.sh` —
alle mit RC=0.

---

## Trust Boundaries

| Boundary | Description | Data Crossing |
|----------|-------------|---------------|
| HA-API / web_server (Digest) -> Button/Number | Authentifizierte Bedienung loest Schreibzugriffe an der USV aus | Steuerkommandos (Power-Cycle, Cancel), Delay-Sollwerte |
| ESP -> USV (USB-HID SET_REPORT) | Ein Schreibzugriff schaltet den Ausgang der Produktivstrecke ab | Report 0x09 (Shutdown-Delay), 0x0A (Start-Delay) |
| USV-Readback -> Sperrlogik | Der Readback entscheidet, ob geschrieben werden darf | 0x09/0x0A-Countdown, Gueltigkeitsmarken, 0x01-Statusbits |
| USV-Statusbits/Readback -> Automatik | Ein falsch gedeuteter Zustand schaltet die Produktivstrecke ab | `auf_batterie`, `low_battery`, `countdown_bekannt` |
| NUT-Client (Netz, Lesen ohne Anmeldung) -> nut_server | Router und andere Clients lesen `ups.status`; angemeldete Clients duerfen SET/INSTCMD/FSD senden | Statusvariablen (anonym), Schreibkommandos (nur angemeldet) |
| nut_server -> NUT-Clients (upsmon) | FSD faehrt angemeldete Clients herunter | FSD-Flag, `ups.timer.*` |
| Build-Host -> Geraet (OTA mit Passwort) | Neuer Stand ersetzt die Produktivfirmware | Firmware-Image, Bauzeit, Komponenten-SHA |
| Komponente -> HA-API | Diagnose-Entities sind der einzige Beobachtungskanal | Ausloeser, Zeitpunkt, Ergebnis, Readback |
| Doku -> Bediener | Falsch dokumentierte Tasten fuehren zu Fehlbedienung an der Produktivstrecke | Entity-Namen, Betriebsregeln |
| Bediener -> USV-Ausgang | Schaltvorgaenge an einem Ausgang mit drei abhaengigen Verbrauchern | physische Schalthandlungen |
| Fixture -> Test | Die Deskriptor-Fixture ist eingecheckte Grundwahrheit; der Test liest sie nur | HID-Report-Deskriptor |

---

## Threat Register

| Threat ID | Category | Component | Severity | Disposition | Mitigation | Status |
|-----------|----------|-----------|----------|-------------|------------|--------|
| T-06-01 | Denial of Service | E-01 Delay-Verhaeltnis | high | mitigate | `shutdown_return.h:54` `VARIANTE = "pause"`; E-01 vor 06-02 entschieden (D-19, `06-CONTEXT.md:125`); 0x0A = Summe ⇒ „Start < Shutdown" strukturell ausgeschlossen (`shutdown_return.h:86-100`) | closed |
| T-06-02 | Tampering | `tests/shutdown_return_deskriptor_test.sh` | medium | mitigate | `:180,202` fehlende Konstante/Bitmaske ⇒ `fail()`, kein Skip; `sys.exit(1)` `:215`; Gegenprobe rot belegt; Lauf RC=0 | closed |
| T-06-03 | Information Disclosure | Bericht im Repo | low | accept | Secrets-Grep ueber `06-UNTERSUCHUNGSBERICHT.md` = 0 Treffer | closed |
| T-06-10 | Denial of Service | `UpsControlNumber::control()` (F-07) | high | mitigate | `control_number.cpp:113,116` nur `set_*_delay_setpoint()`; kein `set_*_delay(` ausserhalb Kommentaren; Pruefung (m) gruen | closed |
| T-06-11 | Denial of Service | Taste „USV Power-Cycle starten" | high | mitigate | `eaton-ellipse-eco.yaml:625-641` `entity_category: config` + eindeutige Namen; Sperre bei laufendem Countdown `ups_hid.cpp:3055-3063`; Cancel-Taste vorhanden; Pruefung (e) belegt unveraenderten `platform: restart` | closed |
| T-06-12 | Tampering | `set_start_delay()`/`set_shutdown_delay()` Wertebereich | medium | mitigate | `ups_hid.cpp:2989-3005` klemmt 0..600; `protocol_eaton.cpp:1585,1644` lehnt `< -1 \|\| > 600` ab; `shutdown_return.h:88-99` lehnt negativ/Summe > 600 ab | closed |
| T-06-13 | Denial of Service | Veralteter/fehlender Readback | high | mitigate | `ups_hid.cpp:3026-3063` Reihenfolge `shutdown_return_supported()` → `ups_data_fresh()` → `delay_shutdown_valid` → `!= KEIN_COUNTDOWN`, alle vor der Berechnung; Pruefung (h) | closed |
| T-06-14 | Denial of Service | Cancel waehrend der Aus-Phase | high | mitigate | `ups_hid.cpp:3199-3215` lehnt ab bei 0x09=-1, 0x0A≠-1 und `!output_voltage_valid()` (P-07); Pruefung (i) gruen | closed |
| T-06-15 | Denial of Service | Task-Watchdog-Panik aus der Taste | medium | mitigate | `control_button.cpp:60` `LoopBudget(..., Art::EINZELAKTION)` umschliesst beide Power-Aktionen (`:113-116`) | closed |
| T-06-16 | Denial of Service | Fremdprotokolle mit Vorgabe-Ersatz im Readback | medium | mitigate | `ups_hid.h:1094` Default `false`, nur `protocol_eaton.h:68` gibt `true`; Sperre in `shutdown_return()` `:3026` und `shutdown_return_cancel()` `:3188` | closed |
| T-06-17 | Elevation of Privilege | web_server Port 80 | medium | accept | `eaton-ellipse-eco.yaml:63-68` Digest-Auth bereits vorhanden — kein neuer Zugangsweg | closed |
| T-06-30 | Denial of Service | `ShutdownReturnFlanke` Fehlausloesung | high | mitigate | `shutdown_return.h:144` `!frisch \|\| !countdown_bekannt` ⇒ KEINER ohne Zustandswechsel; `protocol_eaton.cpp:427-440` Zyklus gilt nur mit gelesenem 0x01 als Erfolg; H1/H8 gruen | closed |
| T-06-31 | Elevation of Privilege | nut_server INSTCMD/SET/FSD | high | mitigate | `nut_server.cpp:680-691` `handle_fsd()` wirkungslos (nur Quittung, kein `ups_hid_->`); Auth-Gate `:383-387`; nut_fsd_test (2)(3)(6) gruen | closed |
| T-06-32 | Denial of Service | Automatik-Schleife nach Rueckkehr mit LB | high | mitigate | `shutdown_return.h:148` Bedingung = `auf_batterie && low_battery` (R2); Neu-Scharfschalten nur Regel 6; H3/H7 gruen | closed |
| T-06-33 | Denial of Service | ESP-Neustart im Countdown | high | mitigate | `shutdown_return.h` Regel 4 — laufender Countdown bei erster Beobachtung ⇒ nicht scharf; Pruefung (f) belegt `setup()` ohne `set_*_delay`; H6 gruen | closed |
| T-06-34 | Denial of Service | Watchdog-Panik im erschoepften Lesebudget | medium | mitigate | `ups_hid.cpp:3383-3390` `defer("shutdown_return", …)` mit eigener `LoopBudget::Art::EINZELAKTION`; Pruefung (q) verlangt zusaetzlich kein NVS | closed |
| T-06-35 | Denial of Service | Dauer-FSD fuer Fremdprotokolle | high | mitigate | `nut_server.cpp:1096` FSD nur aus `shutdown_return_countdown_running()`, das `ups_hid.cpp:3277` auf `shutdown_return_supported()` prueft | closed |
| T-06-36 | Denial of Service | Endlose Schreibversuche bei defektem SET_REPORT | medium | mitigate | `shutdown_return.h:62` `MAX_VERSUCHE = 3`, Auswertung `:234-239`; H11 belegt Aufgabe nach dem 3. Fehlschlag | closed |
| T-06-37 | Information Disclosure | FSD/`ups.timer.*` fuer anonyme Leser | low | accept | Lesen anmeldefrei per Entscheidung, Schreiben nur angemeldet — `tests/nut_read_commands_unauthenticated_test.sh` RC=0 | closed |
| T-06-40 | Repudiation | Schreibzugriffe ohne Spur | high | mitigate | `ups_hid.cpp:3106-3109` Ausloeser + Zeitpunkt vor dem ersten SET_REPORT, `:3220-3223` dito im Cancel; Ergebnis nach `shutdown_return_readback_()` `:3134/:3177`; Pruefungen (v)+(x) gruen. Siehe Notiz WR-01 unten | closed |
| T-06-41 | Spoofing | „USV-Ausgang an" ohne Messwert | medium | mitigate | `ups_hid.cpp:2749-2758` `continue` solange `isnan(output_voltage)`, Zustand aus `output_voltage_valid()` (0x0E); T1-Geraetebeleg `06-06-SUMMARY.md:98` | closed |
| T-06-42 | Tampering | R8-Warnung je Poll zurueckgeschrieben | medium | mitigate | `ups_hid.cpp:2744-2748` `continue` fuer `SHUTDOWN_RETURN_WARNING`; Klassifikation `DIAGNOSE` `:2596`; Pruefung (w) gruen | closed |
| T-06-43 | Denial of Service | Fehlbedienung wegen verwechselter Tasten | medium | mitigate | Teilweise: `docs/shutdown-return.md:47-65` nennt Entity-Namen woertlich und trennt Restart (ESP) vom Power-Cycle (USV) — aber `:134-139` behauptet die widerrufene D-20-Praemisse, und die Betriebsregel zum Abbruch-Knopf fehlt in der Bedienerdoku (Grep = 0 Treffer) | open — below high threshold (non-blocking) |
| T-06-44 | Information Disclosure | Ergebnis-Text in HA | low | accept | `ups_hid.cpp:3177-3179` — nur 0x09/0x0A-Werte, Readback und Laufzeit | closed |
| T-06-50 | Denial of Service | Flash-Neustart setzt/bricht Countdown (R4) | high | mitigate | Vorbedingung „kein OB/LB" + Sicherheitsnetz 24 Lesungen/5 s ausgefuehrt, durchgehend `-1`, kein FSD (`06-05-SUMMARY.md:99`) | closed |
| T-06-51 | Denial of Service | Bedienung der alten Firmware vor dem Flash | high | mitigate | `06-05-PLAN.md:27-30` `must_haves.prohibitions` — Bedienverbot, `status: resolved` | closed |
| T-06-52 | Tampering | Stiller Rollback oder falscher Checkout | high | mitigate | `upload.sh:29,33,34` Exitcodes 1/5/6, `build_time_str`-Vergleich `:97/:179`, Komponenten-SHA `:118-139/:197-203`; Lauf mit SHA `f0b5c5b6989c` ohne Rollback | closed |
| T-06-53 | Denial of Service | Router faehrt in Wandtests per FSD herunter | medium | mitigate | Praemisse widerrufen: „Entfaellt durch D-20" gilt nicht mehr — NUT am Router seit 2026-09-17 bewusst dauerhaft reaktiviert (`docs/shutdown-return-geraetetests.md:16-17,502-506`). Zweiter Teil (blockierende Rollout-Freigabe P-16) erfuellt | open — below high threshold (non-blocking) |
| T-06-54 | Information Disclosure | Digest-Zugangsdaten im Notfall-POST | medium | mitigate | `tools/ausfall-mitschnitt.sh:177-183` temporaeres netrc (0600) + `--digest --netrc-file`, kein `-u` in der Prozessliste | closed |
| T-06-60 | Denial of Service | Produktivstrecke waehrend T1/T2/T4 | high | mitigate | T1/T2/T4 an der Wandsteckdose gefahren (`06-06-SUMMARY.md:12`, D-16); Topologie vor 06-07 wiederhergestellt (`docs/shutdown-return-geraetetests.md:405,432`) | closed |
| T-06-61 | Denial of Service | Ausgang bleibt nach T1 aus | medium | mitigate | USV-Taster als Rueckweg (F-06); Ausgang kam in T1 automatisch nach 30,0 s zurueck; D-17-Verdikt = ja (`06-06-SUMMARY.md:98`) | closed |
| T-06-62 | Denial of Service | Router faehrt per FSD herunter | medium | mitigate | Einzige Mitigation war „Entfaellt durch D-20" — dieselbe widerrufene Praemisse; kein Ersatz-Mitigat in Code oder Betriebsanweisung (`docs/shutdown-return-geraetetests.md:16-17,486,494,502-506`) | open — below high threshold (non-blocking) |
| T-06-63 | Information Disclosure | NUT-Mitschnitt | low | accept | `tools/nut-status-mitschnitt.py` liest anmeldefrei nur Statusvariablen; Secrets-Grep = 0 Treffer | closed |
| T-06-64 | Denial of Service | NUT-Server-Last durch 2-s-Mitschnitt | low | accept | Eine Verbindung, `GET VAR` je Intervall (`tools/nut-status-mitschnitt.py:90-116`); `eaton-ellipse-eco.yaml:132` `max_clients: 5` | closed |
| T-06-70 | Denial of Service | Produktivstrecke bleibt nach T3 aus | high | mitigate | Freigabe-Gate D-17=ja + T1-T4 bestanden vor T3 (`docs/shutdown-return-geraetetests.md:437`); Abbruchkriterium 5 min/USV-Taster; Ausgang kam in beiden Laeufen zurueck | closed |
| T-06-71 | Denial of Service | Low Threshold bleibt auf 90 % | high | mitigate | T6 in jedem Fall gefahren; `battery.charge.low 20` = Produktivwert per Live-NUT-Readback belegt (`06-07-SUMMARY.md:103`, 2026-09-17 21:00:11). Restrisiko: keine Selbstheilung, Rueckstellung bleibt manuell — siehe Accepted Risks AR-07 | closed |
| T-06-72 | Denial of Service | Tiefentladung bei ausbleibendem Trigger | medium | mitigate | Abbruchkriterien `06-07-PLAN.md:174-176` (< 60 % ohne LB; kein „auto" binnen zwei Polls/20 s); im Lauf griff der Trigger | closed |
| T-06-73 | Denial of Service | Dritte Verbraucher unangekuendigt stromlos | medium | mitigate | Angekuendigtes Wartungsfenster (`docs/shutdown-return-geraetetests.md:432`, D-16); Ablauf ueber `checkpoint:human-action` | closed |
| T-06-SC | Tampering | Paketinstallationen | low | accept | Keine `npm/pip/cargo/apt-get install` in den Phasen-Artefakten (Grep ueber `tests/*.sh`, `build.sh`, `upload.sh`, `tools/*.sh`) = 0 Treffer; Python-Werkzeuge stdlib-only | closed |

*Status: open · closed · open — below high threshold (non-blocking)*
*Severity: critical > high > medium > low — only open threats at or above `workflow.security_block_on` (`high`) count toward `threats_open`*
*Disposition: mitigate (implementation required) · accept (documented risk) · transfer (third-party)*

---

## Offene Threats — gemeinsamer Schliesspfad

T-06-43, T-06-53 und T-06-62 haben dieselbe Wurzel: die Entscheidung **D-20** („NUT am Router
dauerhaft deaktiviert") war die tragende Praemisse ihrer Minderung und wurde am **2026-09-17 vom
Anwender bewusst und dauerhaft widerrufen** — mit der Begruendung, ein geordneter Halt auf FSD sei
besser als ein harter Stromverlust. Der Router ist damit wieder NUT-Client und faehrt bei FSD
herunter.

Es ist **kein Implementierungsfehler** — der Code verhaelt sich wie geplant. Offen ist die
Dokumentation, und zwar an drei Stellen:

1. `06-CONTEXT.md:128-134` fuehrt D-20 unveraendert — die Revision ist dort nicht nachgezogen.
2. `docs/shutdown-return.md:134-139` behauptet gegenueber dem Bediener weiterhin den Stand
   2026-09-16 („NUT am Router ist **dauerhaft deaktiviert**").
3. Die Betriebsregel „bei aktivem NUT am Router den Abbruch-Knopf nach einem Trigger nicht mehr
   druecken" steht nur in `docs/shutdown-return-geraetetests.md:555-556,685-686`, nicht in der
   Bedienerdoku — ausgerechnet fuer die Taste `USV Power-Cycle abbrechen`, die dort auf Zeile 50
   beschrieben ist. Wird sie nach einem Trigger gedrueckt, ist FSD bereits aussen; `-1` loescht dann
   nur den Countdown, ohne den Router zurueckzuholen — der Router bleibt ohne Power-Cycle unten.

Die drei Threats bleiben bewusst **offen und nicht blockierend** statt als Restrisiko angenommen:
sie sollen beim naechsten Audit-Lauf wieder erscheinen, bis die Doku nachgezogen ist.

---

## Accepted Risks Log

| Risk ID | Threat Ref | Rationale | Accepted By | Date |
|---------|------------|-----------|-------------|------|
| AR-01 | T-06-03 | Der Untersuchungsbericht enthaelt nur Code-Fundstellen und Deskriptor-Fakten, keine Zugangsdaten (Secrets-Grep = 0 Treffer) | Anwender (Planung 06-01) | 2026-09-16 |
| AR-02 | T-06-17 | Die Digest-Authentisierung auf Port 80 besteht bereits und schuetzt heute schon die Restart-Taste; die neuen Tasten oeffnen keinen neuen Zugangsweg | Anwender (Planung 06-02) | 2026-09-16 |
| AR-03 | T-06-37 | Lesende NUT-Kommandos sind bewusst anmeldefrei (bestehende Entscheidung, durch `nut_read_commands_unauthenticated_test.sh` festgeschrieben); FSD ist dort reine Statusanzeige aus dem USV-Readback | Anwender (Planung 06-03) | 2026-09-16 |
| AR-04 | T-06-44 | Der Ergebnis-Text in Home Assistant enthaelt nur Delay-, Readback- und Laufzeitwerte, keine Zugangsdaten | Anwender (Planung 06-04) | 2026-09-16 |
| AR-05 | T-06-63 | Der NUT-Mitschnitt liest nur ohnehin anonym lesbare Statuswerte; Akzeptanzkriterium `grep secrets = 0` erfuellt | Anwender (Planung 06-06) | 2026-09-16 |
| AR-06 | T-06-64 | Eine Verbindung mit acht `GET VAR` je 2 s; bei `max_clients: 5` bleiben Router und HA unter der Grenze | Anwender (Planung 06-06) | 2026-09-16 |
| AR-07 | T-06-71 | Der Low Threshold heilt sich nicht selbst — er wird aus Flash/NVS restauriert (letzter persistierter Sollwert), nicht auf einen Produktivwert zurueckgesetzt. Die Rueckstellung nach einem Test bleibt eine zwingende manuelle Handlung ohne automatischen Schutz. Fuer diese Phase per Live-NUT-Readback als Produktivwert 20 % belegt | Anwender (Befund 06-07) | 2026-09-17 |
| AR-08 | T-06-SC | Nicht anwendbar: die Phase installiert keine Pakete (kein npm/pip/cargo/apt-get); die Python-Werkzeuge sind stdlib-only | Anwender (Planung 06-01) | 2026-09-16 |

---

## Notizen

**WR-01** (`ups_hid.cpp:3119-3128`, aus `06-REVIEW.md:163`) bleibt eine Warnung an T-06-40, kein
offener Threat: `fehlerschritt` behauptet die 0x0A-Ruecknahme auch dann, wenn diese selbst
fehlschlaegt. Die deklarierte Minderung — Spur vor dem Schreibzugriff, Ergebnis mit Readback danach —
ist nachweislich vorhanden und durch die Pruefungen (v)/(x) abgesichert; der mitveroeffentlichte
Readback-Teil traegt den wahren Stand.

**Unregistrierte Flags:** keine. Beide Flags aus `06-07-SUMMARY.md:190-191` sind zugeordnet —
`T-06-71-relevant` → AR-07, `betriebsregel` → T-06-43.

---

## Security Audit Trail

| Audit Date | Threats Total | Closed | Open | Run By |
|------------|---------------|--------|------|--------|
| 2026-09-17 | 39 | 36 | 3 (alle medium, nicht blockierend) | gsd-security-auditor (ASVS L1, block_on: high) |

---

## Sign-Off

- [x] All threats have a disposition (mitigate / accept / transfer)
- [x] Accepted risks documented in Accepted Risks Log
- [x] `threats_open: 0` confirmed — keine offenen Threats auf oder ueber der Schwelle `high`
- [x] `status: verified` set in frontmatter

**Approval:** verified 2026-09-17
