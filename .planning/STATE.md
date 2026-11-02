---
gsd_state_version: "1.0"
milestone: v1.0
current_phase: 06
current_phase_name: UPS-gesteuerter Power-Cycle bei Low Battery (shutdown.return)
status: executing
stopped_at: Completed 06-07-PLAN.md
last_updated: "2026-11-02T22:14:32.704Z"
last_activity: 2026-09-17
last_activity_desc: Phase 06 execution started
progress:
  total_phases: 6
  completed_phases: 3
  total_plans: 17
  completed_plans: 17
milestone_name: milestone
---

# Project State

## Project Reference

See: .planning/PROJECT.md (aktualisiert 2026-08-23)

**Core value:** Die USV-Daten stehen dauerhaft und ohne manuelles Zutun im Netz — ein Aussetzer darf passieren, ein Hänger bis zum Neustart oder Umstecken nicht.
**Current focus:** Phase 06 — UPS-gesteuerter Power-Cycle bei Low Battery (shutdown.return)

## Current Position

Phase: 06 (UPS-gesteuerter Power-Cycle bei Low Battery (shutdown.return)) — 7 von 7 Plaenen abgeschlossen (alle SUMMARYs vorhanden)
Plan: 7 of 7
Status: Phase 06 execution complete -- ready for /gsd-verify-work 06
Last activity: 2026-11-02 - Completed quick task 261102-vj0: Dauermitschnitt sparsam umbauen (Tagesrotation mit xz, Filter, Plattenschutz)

Progress: [██████░░░░] 60%

## Performance Metrics

**Velocity:**

- Total plans completed: 4
- Average duration: —
- Total execution time: —

**By Phase:**

| Phase | Plans | Total | Avg/Plan |
|-------|-------|-------|----------|
| 01 | 4 | - | - |

**Recent Trend:**

- Last 5 plans: —
- Trend: —

*Wird nach jedem abgeschlossenen Plan aktualisiert*
**Per-Plan Metrics:**

| Plan | Duration | Tasks | Files |
|------|----------|-------|-------|
| Phase 01 P01 | 26min | 3 tasks | 5 files |
| Phase 01 P02 | 50min | 2 tasks | 6 files |
| Phase 01 P03 | ~25min | 3 tasks | 3 files |
| Phase 01 P04 | ~20min | 3 tasks | 5 files |
| Phase 02 P01 | ~50min | 3 tasks | 10 files |
| Phase 02 P02 | 50min | 3 tasks | 6 files |
| Phase 02 P03 | ~40min | 3 tasks | 3 files |
| Phase 02 P04 | 35min | 3 tasks | 1 files |
| Phase 02 P05 | ~20min | 3 tasks | 3 files |
| Phase 06 P01 | ~11min | 3 tasks | 2 files |
| Phase 06 P02 | ~20min | 3 tasks | 17 files |
| Phase 06 P03 | ~20min | 3 tasks | 11 files |
| Phase 06 P04 | ~35min | 3 tasks | 13 files |
| Phase 06 P05 | ~35min | 3 tasks | 1 files |
| Phase 06 P06 | ~15min | 3 tasks | 3 files |
| Phase 06 P07 | ~50min | 3 tasks | 1 files |

## Accumulated Context

### Roadmap Evolution

- Phase 6 added: Esphome definition and classes fixes (2026-09-05)
- Phase 6 edited: Ziel, Abhaengigkeit und Erfolgskriterien aus vier im Betrieb gemeldeten
  Entity-Befunden gefuellt; Abhaengigkeit von Phase 5 auf Phase 2 korrigiert (2026-09-05)
- Phase 6 removed: Esphome definition and classes fixes (2026-09-05) — vier Kosmetikbefunde
  rechtfertigen keinen dritten Upstream-Strang. Befunde, Belege und der YAML-seitige Weg ohne
  Upstream-Beruehrung sind erhalten in .planning/notes/2026-09-05-ha-entity-klassen-befunde.md
  und als ENT-01 unter den v2-Anforderungen.
- Phase 6 added: UPS-gesteuerter Power-Cycle bei Low Battery (shutdown.return) (2026-09-16) —
  Originalauftrag mit R1–R8 und T1–T6 in phases/06-.../06-BRIEF.md

### Decisions

Vollständiges Entscheidungsprotokoll in PROJECT.md (Key Decisions). Für die aktuelle Arbeit relevant:

- Erholungsstufe 3 bleibt dauerhaft aus (M1 durchgefallen: Root-Port nicht schaltbar, VBUS konstant 4,8 V) — der Schalter für Stufe 3 und Stufe 4 wird entkoppelt
- **Nachtrag 2026-08-29 (Plan 260829-d71, Aufgabe 5a/5b):** obiger Eintrag beschreibt einen ueberholten Stand und wird nicht geloescht, sondern korrigiert. M1 gilt unveraendert fuer die Wirkung *am USV-Ende* (VBUS bleibt konstant 4,8 V). Stufe 3 hat aber eine zweite, VBUS-unabhaengige Wirkung *am ESP32-Ende* im eigenen Host-Stack (AUSGANG A, docs/hid-robustheit/pruefung-stufe3-stackwirkung.md) — der Anwender hat sie nach Ruecksprache am T5B-Checkpoint freigegeben (scharf-schalten). UPS_HID_ENABLE_PORT_POWER_CYCLE steht seit Aufgabe 5b auf 1. Nichts davon ist gebaut oder geflasht.
- Erst ausrollen und beobachten, dann härten — die Altausfälle passierten ohne den Robustheits-Zweig
- Der gebündelte Gerätedurchgang des Deckungsabgleichs reist im Rollout-Termin mit (ein Produktivgerät, drei abhängige Verbraucher)
- Erfolg bei Upstream ist „PR gestellt", nicht „gemerged"
- Kein künstlich provozierter Ausfall vor der Beobachtungsfrist — der Preis ist bewusst gezahlt
- [Phase ?]: D-02/D-04/D-06: Schalter zu stage4_auto_reboot umbenannt, by_stage2_exhausted als eigener Stufe-4-Ausloeser (~3-4 min statt 30), stage3_reboot_request() als vollstaendig geschuetzte Helferfunktion mit ungeschuetztem Aufruf und #else-nullptr-Stub
- [Phase ?]: D-07: nur LB-Sperre, keine Sperre auf reinen Batteriebetrieb -- Abweichung von REQUIREMENTS.md/RECOV-05 im Code dokumentiert, Wortlautkorrektur folgt beim Phasenuebergang
- [Phase ?]: D-10/D-11 (01-02): Fehlerzaehler je Stufe speisen sich aus total_attempts (nicht attempts); letzter Fehlergrund geht zusaetzlich als stabiles Enum-Marken-Set neben dem bestehenden Freitextkanal last_recovery nach aussen
- [Phase ?]: 01-02: ups_hid.h inkludiert jetzt constants_ups.h -- RecoveryFailureReason wird als Member-/Parametertyp direkt im Header gebraucht
- [Phase ?]: [Phase 01] 01-03: debug:-Komponente deckt DIAG-04/05 vollstaendig als YAML ab, kein Kind-Repo-Code; entity_category/state_class direkt in der YAML gesetzt statt ueber eine Python-Typtabelle
- [Phase ?]: [Phase 01] 01-03: Zeitstempel-Sensor (device_class: timestamp) tritt neben seconds_since_last_read, nicht an dessen Stelle (D-12); traegt bewusst kein state_class
- [Phase ?]: [Phase 01] 01-03: Grenzen der Aussagekraft in docs/hid-robustheit.md § 11 dokumentiert, acht Punkte je mit Belegstatus gemessen/belegt/abgeleitet
- [Phase ?]: [Phase 01] 01-04: Provenienzkette (PROV-01..03) vollstaendig -- component-sha.sh, strukturelle Argumentreihenfolge in build.sh, upload.sh verweigert unklaren Checkout (Exitcode 6) und meldet abweichende SHA nach dem Flash (Exitcode 5), bestehende Exitcode-Systematik 0-4 unveraendert (D-15/D-16/D-17)
- [Phase ?]: 02-01: read_hid_report() bekommt keine _ex-Variante -- eaton_report_ids() erhebt Report-IDs per Regex, ein read_hid_report_ex(...)-Aufruf waere fuer HID-03 unsichtbar geblieben
- [Phase ?]: 02-01: 0x22-Verdikt in der Deckungstabelle bleibt ausdruecklich offen formuliert -- ob der Report antwortet, entscheidet erst Plan 02-04 am Geraet
- [Phase ?]: 02-02: Digest-Zugangsdaten in tools/ausfall-mitschnitt.sh und tools/entity-inventar.sh ueber curl --netrc-file statt -u nutzer:kennwort, sonst 14 Tage im Klartext in curls Prozessliste (T-02-03, empirisch am Geraet verifiziert)
- [Phase ?]: 02-02: SOAK-01 bleibt in REQUIREMENTS.md unmarkiert -- der woertliche HA-Recorder-Beleg (D-13) ist Plan 02-03s Aufgabe, dieser Plan liefert nur den zweiten Beobachtungskanal (D-14/D-15)
- [Phase ?]: 02-03: Ausfallbericht als einzige Analysestelle des 14:05-Ernstfalls (D-03), belegt/nicht-belegt sauber getrennt, alle drei D-16-Grenzen mit Codeverweis
- [Phase ?]: 02-03: SOAK-01 bleibt in REQUIREMENTS.md unmarkiert -- dieser Plan liefert nur Methode und Annahmekriterium fuer den SOAK-01-Beleg, der tatsaechliche Befund folgt in Plan 02-05
- [Phase ?]: 02-04: HID-01 entschieden -- Report 0x22 antwortet (75 saubere Lesezyklen, kein ESP_ERR_*), additiver Lesezweig aus 02-01 bleibt, kein Ruecknahmepaket noetig
- [Phase ?]: 02-04: NUT-Status-Timing in Home Assistant als offener Befund dokumentiert statt als Fehler/Fehlwahrnehmung gewertet -- vierte Beobachtbarkeitsgrenze (Port 3493 von keinem Kanal erfasst) festgehalten, Klaerung an 02-05/docs/offene-punkte.md verwiesen
- [Phase ?]: 02-05: 0x22-Verdikt umgesetzt (Ausgang A) -- Tabellenzeile bestaetigt exportiert, kein Code-Rueckbau, kein zweiter Flash, SHA 6b95b8b452ab bleibt final
- [Phase ?]: 02-05: docs/nut-variablen-abgleich.md und docs/offene-punkte.md auf Schlussstand gebracht (HID-04) -- battery.charge.low als Zwei-Report-Vergleich (0x22 vs 0x08), M1 durchgefallen dokumentiert, usb_recovery:true-Kopplung als gegenstandslos vermerkt, vierte Beobachtbarkeitsgrenze (NUT Port 3493) als offener Punkt aufgenommen, keine Zeile geloescht
- [Phase ?]: 02-05: SOAK-01-Wirkungsbeleg NICHT erbracht -- Abfrageversuch lief gegen nicht existierenden Pfad (~/home-assistant_v2.db), sqlite3 legte dort stillschweigend eine leere Datenbank an; Konfigurationsbeleg (purge_keep_days=31, gesetzt 2026-08-26) erbracht, Wirkungsbeleg als 'ausstehend' statt 'gemessen und zu gering' dokumentiert, Nachpruefung ca. 2026-08-30 vorgesehen (Arbeitsannahme, kein berechneter Termin)
- [Phase ?]: 02-05: Tag 0 zurueckgestellt (User-Entscheidung) -- Plan 02-06 wird NICHT ausgefuehrt, bis der SOAK-01-Wirkungsbeleg nachgereicht ist; Dauermitschnitt bleibt unabhaengig davon aktiv
- [Phase ?]: 02-06: Tag 0 weiterhin zurueckgestellt -- alle sechs Vorbedingungen erneut einzeln geprueft, fuenf erfuellt, SOAK-01 (Wirkungsbeleg) weiterhin offen, keine neue Blockade gefunden. Aufgabe 2 (Tag 0 festschreiben) nicht ausgefuehrt, kein Flash.
- [Phase ?]: 02-06: PROJECT.md und REQUIREMENTS.md unabhaengig von der Tag-0-Entscheidung nachgezogen -- D-01/D-02/D-14 in PROJECT.md verankert, RECOV-05 auf die ausgelieferte Low-Battery-Sperre gebracht (D-07-Verweis, bewusste Abweichung ausgewiesen)
- [Quick 260829-d71]: V1 -- Nutzdaten-Entities veralten bei ausbleibendem Lesezyklus (NAN bzw. Marke "veraltet"), Diagnose-Entities bleiben unberuehrt; binary_sensor kann die API nicht ungueltig machen (Grenze, nicht Versehen, docs/hid-robustheit.md §11 Punkt 9)
- [Quick 260829-d71]: V2 -- Erholungsstufe 1 bekommt STAGE1_INFLIGHT_WAIT_MS (20000 ms, wie Stufe 2), gemeinsame Zeitbasis fuer beide Tore (Eintritt und Fortsetzung); detect_failures_ gegengeprueft, keine Stufe-4-Kopplung
- [Quick 260829-d71]: V3 -- window_ms ueberlebt jetzt jeden geordneten Neustart (on_safe_shutdown(), Doppelbuchung per window_ms_gebucht_ ausgeschlossen) und wird bei jedem Poll ausgewertet, nicht nur im Ausfall; Fensterbehalten wie freigegeben
- [Quick 260829-d71]: V4 -- reboot_window_remaining als Diagnose-Entity ("Restfenster Neustart-Budget") verdrahtet; gefallene Praemisse aus D-V4 am Mitschnitt richtiggestellt: "USB Recovery Given Up" stand NICHT durchgehend OFF, sondern 61 min ON (03:07:43.701-04:08:53.768)
- [Quick 260829-d71]: V5 -- Aufgabe 5a: AUSGANG A (Stack-Effekt der Stufe 3 strukturell VBUS-unabhaengig, F3 unzweideutig belegt, F4-Fehlausgang belegt harmlos). T5B-GATE-Checkpoint vom Anwender mit "scharf-schalten" entschieden, Begruendung siehe Commit 1da7663 und ups_hid.h-Kommentarblock. F2/F4 bleiben *abgeleitet*, nicht *gemessen* -- als solche im Code und in offene-punkte.md benannt
- [Quick 260829-d71]: V7 -- docs/hid-robustheit.md §6 mit datiertem Richtigstellungsblock versehen (has_ups_data() haengt heute an ups_data_fresh(), nicht mehr allein an is_connected()); §11 um vier Punkte ergaenzt; Originaltexte ueberall stehen gelassen
- [Quick 260902-tx9]: Der Ausfall vom 2026-09-02 (19:19:20-19:22:59) ist als eigene Ausfallakte abgelegt (docs/hid-robustheit/ausfall-2026-09-02-bericht.md), Rohdaten eingefroren. Erholungsstufe 3 ist erstmals ueberhaupt gelaufen und hat gewirkt -- kein Neustart, Neustart-Budget unberuehrt. Zwei Beobachtungsluecken benannt statt behoben: DIAG-02-Marke blieb auf "none" (BLOCKED_INFLIGHT geht durch recovery_stage_end(), nicht durch abandon_recovery_stage()), und die Entities "Erholungsfehler Stufe N" zaehlen Anlaeufe statt Fehler -- die erfolgreiche Stufe 3 steht dort als "1 Fehler"
- [Quick 260916-ov0]: Anwenderentscheidung 2026-09-16, Dauerbetriebsnachweis als durchgefuehrt abgenommen; SOAK-01/03/04/05 erledigt; Phase 2 (02-06 Aufgabe 2 gegenstandslos) und Phase 5 geschlossen; Grundlage rund 18 Tage Betrieb seit Flash 2026-08-29 (`0e26297af7ab`) und die Ausfallakte 2026-09-02; ausdruecklich kein HA-Recorder-Nachweis, die SOAK-01-Wirkungshaelfte nie gemessen, keine lueckenlose Auswertung; A1/A2 unberuehrt offen; Verweis auf `docs/dauerbetrieb-abnahme.md`
- [Phase 06]: E-01 = pause: shutdown_return schreibt 0x0A = Shutdown Delay + Start Delay, danach 0x09 = Shutdown Delay; Vorgaben aus D-01 (60/30 s) bleiben unveraendert. — Bereits am 2026-09-16 vom Anwender entschieden (06-CONTEXT.md D-19); Plan 06-01 Aufgabe 3 traegt die Variante nur ein.
- [Phase 06]: E-01-Variante "pause" (aus 06-01) in shutdown_return_vorgaben::VARIANTE eingetragen, START_DELAY_SEC = 30 unveraendert aus D-01
- [Phase 06]: restore_value-Vorgabe (true) wird in number.py's Validator gesetzt statt als Schema-Default, damit battery_charge_low den Schluessel nicht sieht
- [Phase 06]: [Phase 06]: 06-03: ShutdownReturnFlanke (shutdown_return.h) als reine Zustandsmaschine fuer die Automatik loest shutdown_return genau einmal bei der steigenden Flanke (auf Batterie UND LB) aus, ueber defer()/LoopBudget::EINZELAKTION geschrieben, kein NVS-Merker (Readback 0x09 ist die Quelle der Wahrheit, D-05/D-08); Boot-Fall (D-07) per YAML trigger_on_boot schaltbar (Vorgabe an); fehlgeschlagene Schreibversuche werden hoechstens dreimal wiederholt (P-06/MAX_VERSUCHE=3)
- [Phase 06]: [Phase 06]: 06-03: nut_server meldet FSD in ups.status ausschliesslich aus dem USV-Readback des Countdowns (D-10), ueberlebt einen ESP-Neustart; ups.delay.*/ups.timer.* folgen der NUT-Treibersemantik (Soll vs. Readback, P-11), nur fuer Protokolle mit shutdown_return_supported() -- Fremdprotokolle behalten den alten Vorgabe-Ersatz-Zweig (P-03); kein NUT-Client kann ueber INSTCMD/SET/FSD einen Schreibzugriff auf 0x09/0x0A ausloesen (T-06-31)
- [Phase 06]: 06-04: shutdown_return_seit_start_ (bool) statt "0 heisst nie" fuer millis_since_shutdown_return() -- millis() kann frueh im Boot 0 sein, ein Schreibzugriff in genau dieser Millisekunde wuerde sonst als "nie" missgedeutet
- [Phase 06]: 06-05: Rollout-Freigabe flash-b (Anwender 2026-09-16) -- Router bleibt kein NUT-Client (D-20), kein Router-Ausfall in den Wandtests — R4 belegt (24 Lesungen a 5s nach dem Flash zeigen durchgehend keinen Countdown); upload_rc=0 im ersten und einzigen Anlauf
- [Phase 06]: 06-06: D-17-Verdikt: DelayBeforeStartup ausgefuehrt = ja -- Ausgang kam in T1 automatisch (ohne USV-Taster) zurueck (09:59:46.269 aus, 10:00:16.260 an, Aus->An exakt 30 s = Start Delay); T3 (06-07) ist freigegeben
- [Phase 06]: 06-06: FSD im NUT-Kanal fuer T1/T2/T4 bleibt unbelegt (dedizierter NUT-Status-Mitschnitt lief vor der Testsitzung ab); Nachbereitung (Switch/Router zurueck an den USV-Ausgang) ist noch nicht erledigt -- beides als offene Punkte/Vorbedingungen fuer 06-07 dokumentiert, nicht als erledigt behauptet
- [Phase 06]: 06-07: D-20 bewusst revidiert -- der Anwender hat NUT am Router dauerhaft wieder aktiviert; die D-20-Klausel des T3-Erfolgssatzes ("Router ist kein NUT-Client und faehrt nicht vorher herunter") ist dadurch ausdruecklich nicht erfuellt, T3-Kerneigenschaft (auto-Trigger, FSD, Power-Cycle trotz Netzrueckkehr) bleibt vollstaendig belegt (Lauf 2) — Anwenderentscheidung: geordneter Halt des Routers auf FSD ist besser als harter Stromverlust mitten im Betrieb
- [Phase 06]: 06-07: Keine Selbstheilung des Low Threshold -- der Wert wird nach einem ESP-Boot aus Flash/NVS restauriert (letzter persistierter Sollwert), nicht auf den Produktivwert zurueckgesetzt; die Rueckstellung nach einem Test bleibt zwingend manuell (T-06-71) — Beobachtet am Unterschied zwischen Lauf 1 (Post-Boot 20, bereits vor dem Test persistiert) und Lauf 2 (Post-Boot 85, der zuletzt geschriebene Testwert)

### Pending Todos

Keine.

### Blockers/Concerns

- **A0 (kritisch, vor Tag 0) — TEILWEISE ERLEDIGT:** Konfigurationsbeleg erbracht (`purge_keep_days=31`, gesetzt 2026-08-26). Der Wirkungsbeleg (tatsächlich gespeicherte Tiefe) ist noch offen — siehe den eigenen Blocker-Eintrag unten, Details in `docs/soak-01-recorder-nachweis.md`.
  - **Nachtrag 2026-09-16 (Quick 260916-ov0) — aufgelöst per Anwenderabnahme:** Der Wirkungsbeleg wurde nie gemessen; der Blocker ist durch die Anwenderabnahme gegenstandslos geworden. Verweis: `docs/dauerbetrieb-abnahme.md`.
- **A1/A2 (vor dem Rollout):** USB-Host-Client-API auf Aufrufer aus mehreren Tasks auditieren; `ASSERTION_LEVEL` klären und den `get_string_descriptor()`-Zwilling-Bug fixen, sonst reißt ein `abort()` an der Erholungsleiter vorbei
  - **Nachtrag 2026-08-29 (Plan 260829-d71):** `ASSERTION_LEVEL` ist geklärt -- `CONFIG_COMPILER_OPTIMIZATION_ASSERTION_LEVEL=2` in `sdkconfig.eaton-ellipse-eco`, Asserts scharf, siehe `docs/hid-robustheit/pruefung-stufe3-stackwirkung.md` (F5). Die Client-API-Mehrtask-Auditierung und der `get_string_descriptor()`-Zwilling-Bug bleiben offen. **Neu relevant:** Aufgabe 5b hat `UPS_HID_ENABLE_PORT_POWER_CYCLE` auf 1 gesetzt -- die beiden Panik-Pfade der Stufe 3 (`hub.c:435`, `hub.c:666`) sind damit zum ersten Mal überhaupt erreichbar, vorher lag der Code hinter einem nie gebauten Guard. Ob A1/A2 dadurch dringlicher wird, ist an T8 zu melden, nicht hier entschieden.
  - **Nachtrag 2026-08-29, 11:42 — der Rollout ist erfolgt, A1/A2 war dabei NICHT erledigt.** Dieser Blocker traegt die Auflage "vor dem Rollout"; sie ist nicht eingehalten worden. Ablauf, damit das nachvollziehbar bleibt: der Koordinator hat bei der T8-Durchsicht einen Compile *ohne* Upload angeboten, der Anwender hat auf "Compile, dann upload" erweitert, und der Koordinator hat geflasht, ohne diesen Blocker daneben zu stellen — ein Versaeumnis der Vorlage, keine Entscheidung des Anwenders gegen die Auflage. Sachstand seither: die zwei Panik-Pfade der Stufe 3 (`hub.c:435`, `hub.c:666`) sind auf dem Produktivgeraet scharf. **Eingrenzung:** Stufe 3 laeuft nur an, wenn die Erholungsleiter eskaliert, also ausschliesslich waehrend eines Ausfalls — im Normalbetrieb sind die Pfade nicht erreichbar. **Tragweite, falls sie doch greifen:** ein `abort()` startet das Geraet neu, ohne dass `RebootBudget` das mitzaehlt (das Budget bucht nur Stufe-4-Neustarts, siehe `maybe_start_reboot()`), eine Panikschleife waere also *nicht* begrenzt. Der Dauermitschnitt faengt so etwas ein (Abbruchmarke mit `curl_rc != 28` ohne vorangehende Stufe-4-Zeile). Zu entscheiden: Audit nachholen, Stufe 3 vorerst wieder auf 0 zuruecknehmen, oder bewusst beobachten.
- **Auflage während des Beobachtungsfensters:** `fix/hid-robustheit` darf nicht rebased werden, solange Phase 3 daraus PR-Zweige schneidet
  - **Nachtrag 2026-09-16 (Quick 260916-ov0):** Das Beobachtungsfenster ist per Anwenderabnahme geschlossen. Die Auflage gegen das Rebasen von `fix/hid-robustheit` gilt wegen Phase 3 unverändert fort.
- **Provenienz:** `external_components: type: local` pinnt keinen Git-Ref — ohne PROV-01..03 ließe sich der 14-Tage-Nachweis keinem Codestand zuordnen
- SOAK-01 (Wirkungsbeleg) offen: Recorder-Datenbankpfad im Gerätetermin nicht gefunden (Abfrage lief gegen nicht existierenden Pfad, sqlite3 legte stillschweigend eine leere DB an). Konfigurationsbeleg erbracht (purge_keep_days=31). Nachpruefung ca. 2026-08-30 vorgesehen -- Fundorte in docs/soak-01-recorder-nachweis.md. Plan 02-06 (Tag 0) bleibt bis dahin blockiert.
  - **Nachtrag 2026-09-16 (Quick 260916-ov0) — aufgelöst per Anwenderabnahme:** Die Nachprüfung ca. 2026-08-30 hat nicht stattgefunden, `purge_keep_days=31` bleibt der einzige Beleg. Plan 02-06 ist dadurch nicht mehr blockiert. Verweis: `docs/dauerbetrieb-abnahme.md`.
- **Laufzeitbeleg fuer Plan 260829-d71 (V1-V5, V7) steht weiterhin aus — trotz erfolgtem Flash.** Bis 2026-08-29 11:42 galt: nichts gebaut, geflasht oder beobachtet. Seither ist gebaut und geflasht (Compile fehlerfrei, `upload.sh` Exitcode 0, Bauzeit `2026-08-29 09:39:09 +0000` und Komponenten-SHA `0e26297af7ab` gegengeprueft). **Damit ist genau zweierlei belegt:** der Stand laeuft, und die zwei neuen Entities veroeffentlichen (`Erholungsfehler Stufe 3` = 0, `Restfenster Neustart-Budget` = 67432 s). *Gemessen* ist nach wie vor **keine** der sechs Wirkungen. Ausdruecklich: dieses OTA war kein V3-Nachweis — die zuvor laufende Firmware kannte `on_safe_shutdown()` nicht und hat die Fensterzeit ein letztes Mal verworfen; erst das *naechste* OTA prueft V3. **Aufgeloest (Nachtrag 2026-08-29, Hinweis des Anwenders):** die zunaechst ungedeutete `Restfenster`-Zahl ist ein Beleg fuer V3(b). Aus `uptime=60`/`rest=67482` folgt ein aus dem NVS uebernommener Fensterstand von 18858 s -- der Ueberlauf, den Stufe 4 um 04:08:53 gebucht hat. Das 24-h-Fenster war also schon am 2026-08-28 um 22:54:35 abgelaufen und wurde erst 5 h 14 min spaeter bemerkt, weil es nur im Ausfall ausgewertet wurde. Da die Werte bereits um 03:03:36 einfroren -- 4 h 09 min *nach* dem Fensterablauf -- haette eine Auswertung je Poll das Budget rechtzeitig zurueckgesetzt: Stufe 4 waere um 03:07:43 statt um 04:08:53 gelaufen, **der Ausfall haette rund 4 Minuten gedauert statt 65**. V3(b) ist damit die wirksamste der sechs Aenderungen fuer genau diesen Fall. Die Laufzeit-Gegenprobe bleibt dennoch offen. Guenstigste Nachweise ohne provozierten Ausfall: V3 (window_ms vor und nach einem OTA-Flash vergleichen -- gefahrlos am laufenden Geraet) und V5/F4 (beim naechsten *echten* Ausfall im Dauermitschnitt pruefen, ob Stufe 3 anlaeuft und die USV ohne Neustart der Stufe 4 zurueckkommt, siehe docs/offene-punkte.md). V1 braucht einen abgelaufenen Lesezyklus nach dem Flash (Messwert- gegen Diagnose-Entities halten, sobald das Alter die Frischeschwelle ueberschreitet).
  - **Nachtrag 2026-09-02 (Quick 260902-tx9) — drei der sechs Wirkungen sind jetzt *gemessen*.** Der echte Ausfall vom 2026-09-02, 19:19:20 bis 19:22:59, ist im Dauermitschnitt vollstaendig und lueckenlos erfasst; Analyse in `docs/hid-robustheit/ausfall-2026-09-02-bericht.md`, Rohdatenausschnitt in `docs/hid-robustheit/ausfall-2026-09-02-mitschnitt.log.gz`. **V1 belegt:** nach 37 s gingen die Messwert-Entities auf `NAN` bzw. auf die Marke `veraltet`, waehrend die Diagnose-Entities durchgehend im 10-s-Takt weiterschrieben. **V2 belegt:** Stufe 1 lief trotz sieben schwebender Control-Transfer(s) an, weil `STAGE1_INFLIGHT_WAIT_MS` ablief (`ups_hid:1405`) -- vor V2 haette sie hier unbegrenzt gewartet. **V5/F2 und V5/F4 belegt:** Stufe 3 ist erstmals gelaufen, der Disconnect feuerte 15 ms nach dem Loeschen von `prtpwr`, und das Geraet kam 1,2 s nach dem Wiedereinschalten unter neuer Busadresse zurueck -- genau die Beobachtung, die `pruefung-stufe3-stackwirkung.md` als die entscheidende benannt hatte. Der Ausfall endete **ohne** Stufe 4. **Weiterhin offen:** V3 (braucht den Vergleich von `window_ms` vor und nach dem naechsten OTA), V4 (die Entity veroeffentlichte durchgehend, ihr Rechenweg war in diesem Fall nicht auf der Probe), V7 (Doku, kein Laufzeitbeleg noetig).
- 06-05: HA-Number-Entities 'Shutdown Delay'/'Start Delay' zeigen 0 s statt 60/30 s nach dem Flash -- der intern fuer shutdown_return()/NUT verwendete Sollwert ist korrekt (60/90), nur die Entity-Anzeige ist falsch (Root-Cause-Hypothese: pref_.load() in control_number.cpp laedt einen alten NVS-Wert 0 unter demselben object_id-Hash, der interne atomare Sollwert bleibt beim Konstruktions-Default). Funktional unkritisch fuer R4, aber vor T1 (Plan 06-06) zu klaeren -- weder Number-Bedienung noch ein zweiter Flashversuch waren in Plan 06-05 erlaubt, siehe 06-05-SUMMARY.md Abschnitt Deviations.
  - **Nachtrag 2026-09-16 (Gap-Closure an Plan 06-05, Anwenderfreigabe) -- aufgelöst.** Root Cause bestätigt: `number.py`s `to_code()` rief nie `cg.register_component()`, obwohl `UpsControlNumber` von `Component` erbt -- ESPHome hat `setup()`/`dump_config()` nie aufgerufen (kein NVS-Restore, kein `publish_state()`). Fix in `esphome-components` (Commit `60d504e`) + Regressionspruefung im Eltern-Repo (Commit `42e476a`). Korrektur-Flash (`upload_rc=0`, SHA `60d504ec82fc`) belegt per Entity-Inventar: `number:shutdown = 60 s`, `number:start = 30 s` (vorher `0 s`). Sicherheitsnetz erneut ohne Countdown. Details: `docs/shutdown-return-geraetetests.md` § "Nach dem Korrektur-Flash (Number-Registrierung)", `06-05-SUMMARY.md` § "Nachtrag: Number-Registrierung".
- 06-06: Nachbereitung der Wandtests nicht erledigt -- Switch und Router haengen noch nicht wieder am USV-Ausgang (Anwender hat es bewusst zurueckgestellt, Homeoffice). Vorbedingung fuer 06-07 (echte Topologie in T3/T5). Siehe docs/shutdown-return-geraetetests.md Abschnitt 'Nachbereitung und offener Punkt'.
- 06-07: Brief-Risikopunkt "DelayBeforeStartup im Batteriebetrieb" bleibt unbeantwortet -- in keinem der drei belegten Laeufe (T1 06-06, T3-Lauf1, T3-Lauf2) war das Netz beim Wiedereinschalten tatsaechlich weg. Betriebsregel dokumentiert: Abbruch-Knopf nach einem Trigger nicht mehr druecken, solange NUT am Router aktiv ist (Router bliebe sonst ohne Power-Cycle unten). D-20 ("NUT am Router dauerhaft deaktiviert") ist durch bewusste Anwenderentscheidung dauerhaft revidiert -- 06-CONTEXT.md/PROJECT.md muessten das bei einem Phasenuebergang nachziehen.

### Quick Tasks Completed

| # | Description | Date | Commit | Directory |
|---|-------------|------|--------|-----------|
| 260829-d71 | Erholungsleiter-Fixes V1, V2, V3, V4, V5, V7 | 2026-08-29 | cdda0e6 | [260829-d71-erholungsleiter-fixes-v1-v2-v3-v4-v5-v7-](./quick/260829-d71-erholungsleiter-fixes-v1-v2-v3-v4-v5-v7-/) |
| 260902-tx9 | Ausfallakte 2026-09-02: erster Feldeinsatz der Erholungsstufe 3, Erholung ohne Neustart | 2026-09-02 | 6f9214b | [260902-tx9-ausfallakte-2026-09-02-erster-feldeinsat](./quick/260902-tx9-ausfallakte-2026-09-02-erster-feldeinsat/) |
| 260908-r7f | LED-Status und Charging-Entity korrigieren: charging device_class battery_charging; LED bei voller Batterie gruen statt gelb | 2026-09-08 | dac48ee | [260908-r7f-led-status-und-charging-entity-korrigier](./quick/260908-r7f-led-status-und-charging-entity-korrigier/) |
| 260916-kc9 | README-Korrekturen vor dem Push in beiden Repos (esphome-components: a62fdf2, 2c52a73, 4ea3889) | 2026-09-16 | 1012bb1 | [260916-kc9-readme-korrekturen-vor-dem-push-in-beide](./quick/260916-kc9-readme-korrekturen-vor-dem-push-in-beide/) |
| 260916-ov0 | Dauerbetriebsnachweis per Anwenderentscheidung abschliessen (SOAK-01/03/04/05, Phase 2 und 5 geschlossen, docs/dauerbetrieb-abnahme.md) | 2026-09-16 | 4eec9a1 | [260916-ov0-dauerbetriebsnachweis-per-anwenderentsch](./quick/260916-ov0-dauerbetriebsnachweis-per-anwenderentsch/) |
| 261102-vj0 | Dauermitschnitt sparsam umbauen: Tagesrotation mit xz, Filter, Plattenschutz | 2026-11-02 | 5e15448 | [261102-vj0-dauermitschnitt-sparsam-umbauen-tagesrot](./quick/261102-vj0-dauermitschnitt-sparsam-umbauen-tagesrot/) |

## Deferred Items

| Category | Item | Status | Deferred At |
|----------|------|--------|-------------|
| Upstream | PR-07: Erholungsleiter als eigener PR — Vorbedingung ist SOAK-03 — Nachtrag 2026-09-16: SOAK-03 per Anwenderabnahme erfüllt (kein Recorder-Nachweis), siehe docs/dauerbetrieb-abnahme.md | v2 | 2026-08-23 |
| Beobachtbarkeit | DIAG-08: Crash-Schnappschuss in RTC-noinit-Speicher | v2 | 2026-08-23 |
| Entity-Klassen | ENT-01: device_class/state_class/Icon-Durchsicht der HA-Entities — Befunde in .planning/notes/2026-09-05-ha-entity-klassen-befunde.md | v2 | 2026-09-05 |

## Session Continuity

Last session: 2026-09-17T19:08:26.102Z
Stopped at: Completed 06-07-PLAN.md
Resume file: None
