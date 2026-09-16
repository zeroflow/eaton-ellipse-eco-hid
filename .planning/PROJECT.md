# eaton-ellipse-eco-hid — funktionaler Fork für Eaton-USVs

## What This Is

Ein gepflegter Fork von `esphome-components`, der Eaton-USVs per USB-HID ausliest und ihre
Messwerte über einen eingebetteten NUT-Server im Netz bereitstellt — dazu die ESPHome-Firmware
für die Zielhardware (Waveshare ESP32-S3-ETH mit PoE) und die Grundlagenarbeit am
HID-Report-Deskriptor. Der Durchstich am eigenen Gerät (Eaton Ellipse ECO 1200) ist gelungen;
dieser Meilenstein macht daraus etwas, auf das sich Produktivinfrastruktur verlassen kann,
gibt die tragfähigen Teile an Upstream zurück und hinterlässt einen begehbaren Weg für andere
USV-Modelle.

## Core Value

Die USV-Daten stehen dauerhaft und ohne manuelles Zutun im Netz — ein Aussetzer darf passieren,
ein Hänger bis zum Neustart oder Umstecken nicht.

## Requirements

### Validated

<!-- Bestehende Fähigkeiten, aus dem Codebase-Map abgeleitet und im Betrieb belegt. -->

- ✓ Eaton Ellipse ECO 1200 per USB-HID auslesen (Eaton/MGE-Protokoll, Vendor `0x0463`) — bestehend
- ✓ Messwerte über eingebetteten NUT-Server auf Port 3493 für Netzwerk-Clients bereitstellen — bestehend
- ✓ Dieselben Werte als ESPHome-Entities über die native API an Home Assistant liefern — bestehend
- ✓ Betrieb auf Waveshare ESP32-S3-ETH über Ethernet und PoE (kein WLAN nötig) — bestehend
- ✓ Firmware bauen ohne lokale ESPHome-Installation (Docker-Wrapper `build.sh`) — bestehend
- ✓ OTA-Flash mit Nachweis gegen stillen Rollback (`upload.sh` vergleicht `build_time_str` gegen das Boot-Banner) — bestehend
- ✓ HID-Report-Deskriptor am Gerät erheben, parsen und gegen die `usbhid-ups`-Referenz abgleichen — bestehend
- ✓ Deckungstabelle über alle 94 angebotenen Usages, je Zeile begründet, geräteloser Test (`tests/hid_coverage_test.sh`) — bestehend
- ✓ Veraltete Daten meldet der NUT-Server als `DATA-STALE`, statt sie zu erfinden — bestehend
- ✓ Erholungsstufe 4 (`safe_reboot()`) ist im Produktivbetrieb erreichbar, entkoppelt von Stufe 3 (`stage4_auto_reboot`) — Phase 1, am Gerät belegt am 2026-08-25
- ✓ Jeder USB-Aussetzer ist in Home Assistant als Diagnose-Entity sichtbar — Zähler je Stufe, letzter Grund, Alter des letzten Reads, Reset-Grund — Phase 1 (Hinweise aus `ausfall-2026-09-02-bericht.md` § 6: Zähler zählen Anläufe, `BLOCKED_INFLIGHT` setzt keinen Grund; bewusst kein Gap)
- ✓ Der laufende Fork-Stand ist am Gerät ablesbar (Entity `Komponenten-SHA`, `upload.sh` prüft Bauzeit und SHA) — Phase 1

### Active

<!-- Der aktuelle Meilenstein: stabilisieren, zurückgeben, begehbar machen. -->

**Stabilität**

- [ ] Der Robustheits-Stand (`fix/hid-robustheit`: Erholungsstufen 0, 1, 2, 4) läuft im Dauerbetrieb auf dem produktiven Gerät
- [ ] Ein Aussetzer endet ohne mein Zutun: die Erholungsleiter fängt ihn, notfalls über `safe_reboot()`
- [ ] Die HA-Recorder-Aufbewahrung reicht über die Beobachtungsfrist hinaus, bevor sie zu zählen beginnt (Standard sind 10 Tage, gebraucht werden 14)
- [x] 14 Tage Dauerbetrieb ohne manuellen Neustart und ohne Umstecken, mit belegter Historie in HA
  — **Nachtrag 2026-09-16:** per Anwenderentscheidung als durchgeführt abgenommen, nicht durch
  eine belegte HA-Historie. Grundlage und Grenzen: `docs/dauerbetrieb-abnahme.md` (nicht
  `docs/dauerbetrieb-tag0.md` — dieses Dokument wurde nie angelegt, Tag 0 wurde nie ausgerufen).

**Deckungsabgleich abschließen**

- [ ] Der offene Befund (Report `0x22` wird nicht zurückgelesen) ist am Gerät entschieden und die Tabellenzeile entsprechend begründet
- [ ] Die zurückgestellten Geräteprüfungen der Tasks 6–11 sind im selben Durchgang erledigt und `./tests/hid_coverage_test.sh` läuft grün

**Rückgabe an Upstream**

- [ ] Die Build-Fixes (Plattform-Guards, Namensraumkollision im NUT-Server, entfernte Entity-Setter) liegen als eigener, für sich lesbarer PR bei `bullshit/esphome-components`
- [ ] Das Eaton/MGE-Protokoll für Vendor `0x0463` liegt als eigener PR daneben
- [ ] Beide PRs sind gegen die bereits bestehenden Upstream-PRs abgeglichen, damit nichts doppelt eingereicht wird

**Weg für neue USVs**

- [ ] Die Werkzeuge zur Deskriptor-Analyse (`tools/collect-hid-rdesc.sh`, `tools/parse-hid-rdesc.py`, `tests/hid_coverage.py`) sind ohne Eaton-Annahmen benutzbar
- [ ] Eine Methodendoku beschreibt das Vorgehen so, dass der Claude Code eines Dritten damit eine fremde USV (Anlass: eine APC) eigenständig analysieren kann — Reihenfolge, Werkzeuge, Fallstricke, Abbruchkriterien

### Out of Scope

- **Erholungsstufe 3 (Root-Port stromlos schalten)** — Messung M1 ist durchgefallen: der Root-Port ist auf dieser Hardware nicht schaltbar, VBUS bleibt konstant bei 4,8 V. Der Schalter `usb_recovery` bleibt dauerhaft aus. Die Stufe wird nicht repariert, sondern als hardwarebedingt untragbar dokumentiert.
- **Robustheits-PR an Upstream** — erst nach belegter Bewährung im Dauerbetrieb. Bis dahin bleibt die Erholungsleiter im Fork.
- **„Upstream hat gemerged" als Erfolgskriterium** — liegt außerhalb der eigenen Kontrolle. Erfolg dieses Meilensteins ist *PR gestellt*.
- **Syslog, NVS-Ablage, Dauer-Logmitschnitt** — die Spur eines Ausfalls läuft ausschließlich über HA-Diagnose-Entities. Bewusste Beschränkung auf einen Kanal, der ohnehin schon steht.
  — **Fazit (Phase 2, D-14):** Für den **Dauermitschnitt** aufgehoben — `tools/ausfall-mitschnitt.sh`
  läuft seit dem Gerätetermin durchgehend als zweiter Kanal. Grund der Umkehr: der Entity-Kanal hat
  im Ernstfall vom 2026-08-25 sauber geliefert, **dass** es hing und **dass** die Leiter es fing —
  aber nicht, **warum**; der DEBUG-Log dieser vier Minuten existierte nicht, wörtlich der Anlass
  dieses Meilensteins (siehe „Der Anlass" unten). Der Preis der Umkehr liegt vollständig außerhalb
  des Geräts: ein Skript auf einer Kiste, kein Flash, kein Eingriff, kein Risiko für die USV.
  **Syslog und NVS-Ablage bleiben ausgeschlossen** — beide würden das Gerät selbst betreffen.
  Details: `.planning/phases/02-ger-tedurchgang-rollout-deckungsabgleich-startfreigabe/02-CONTEXT.md`
  D-14, `docs/dauerbetrieb-tag0.md`.
  **Nachtrag 2026-09-16:** `docs/dauerbetrieb-tag0.md` wurde nie angelegt — Tag 0 wurde nie
  ausgerufen. Die Abnahme des Dauerbetriebs per Anwenderentscheidung samt Grundlage und Grenzen
  steht stattdessen in `docs/dauerbetrieb-abnahme.md`.
- **Task 1: Deskriptor vom ESP32 aus per `GET_DESCRIPTOR(0x22)` abrufen** — drei Anläufe, zwei Geräteabstürze, der zweite unaufgeklärt. Die Erhebung am Linux-Rechner über debugfs ist der belegte Weg und genügt.
- **Endnutzer-Tutorial für neue USVs** — Zielleser der Methodendoku ist ein Agent mit Werkzeugzugriff, kein Mensch ohne Vorwissen. Kein Klick-Rezept.
- **Künstlich provozierter Ausfall vor der Beobachtungsfrist** — kein absichtlicher Eingriff am produktiven Gerät. Ausdrücklich in Kauf genommene Folge: bleibt die Frist störungsfrei, belegt sie „kein Ausfall aufgetreten", nicht „die Erholungsleiter greift".
  — **Fazit (Phase 2):** geteilt zu behandeln. Für den **Netzausfall** durch D-01
  (`02-CONTEXT.md`) aufgehoben — er hat am 2026-08-26 stattgefunden und war die einzige
  Vorbedingung für die HID-Tasks 10 und 11, für die kein Ersatz vorlag. Für den **USB-Abriss**
  durch D-02 bestätigt — er hat ausdrücklich nicht stattgefunden; Ratenbegrenzung und der Zustand
  `usb_recovery_given_up` bleiben deshalb weiterhin unbelegt.
- **Nachträgliche Klassifizierung der zwei Altausfälle** — ohne Logmitschnitt ist nichts zu holen; der Aufwand fließt nach vorn statt rückwärts.
- **APC-Unterstützung selbst bauen** — der Freund analysiert sein eigenes Gerät; wir liefern Werkzeug und Methode, keinen Treiber.

## Context

**Betriebsumgebung.** Das Gerät ist kein Versuchsaufbau. Home Assistant, pfSense und Proxmox
hängen produktiv am NUT-Server. Ein Ausfall der Firmware ist ein Ausfall der
USV-Überwachung dreier Systeme.

**Der Anlass.** Zwei Verbindungsverluste in zwei Tagen, jeweils nur durch Neustart oder
Umstecken behebbar. Ursache **unbelegt** — es lag kein Logmitschnitt vor. Entscheidend: auf dem
Gerät lief zu diesem Zeitpunkt ein Stand **ohne** den Robustheits-Zweig. Die Erholungsleiter
ist also nie gegen den echten Fehlerfall angetreten. Daraus folgt die Reihenfolge dieses
Meilensteins: erst ausrollen und beobachtbar machen, dann beobachten, und erst dort härten, wo
sich zeigt, dass es nicht reicht — nicht blind weiterbauen.

**Zwei Repos.** Der Fork `esphome-components` (Zweig `fix/hid-robustheit`, ~60 Commits vor
`origin/main`) trägt den eigentlichen Code: `ups_hid`, `nut_server`, `ups_status_led`. Er ist
ein eigenständiges Git-Repo mit vier Remotes (`origin` = `bullshit`, dazu `zeroflow`, `mikn`,
`mundschenk`) und liegt in diesem Repo unter `esphome-components/` — **gitignored**. Dieses Repo
trägt Firmware-Konfiguration, Werkzeuge, Tests und Doku. Beide werden in diesem Meilenstein
gleichrangig geplant.

**Vorarbeit, die schon liegt.** Die Erholungsstufen 0, 1, 2 und 4 sind im Fork implementiert,
ebenso Diagnose-Entities für den USB-Ausfall, getrennte Zähler für Erkennungs- und Lesefehler,
ein Zeitbudget für den Loop-Task und die Abfrage des Alters des letzten Lesevorgangs. Was fehlt,
ist nicht Code, sondern Nachweis im Dauerbetrieb.

**Deckungsabgleich.** Von 118 Tabellenzeilen sind 34 exportiert, 50 offen, 34 ausgelassen. Ein
Befund ist bewusst rot: Report `0x22` wird in `protocol_eaton.cpp` nicht zurückgelesen. Seine
Vorbedingung — ob `0x22` auf eine Leseanfrage überhaupt antwortet — kann nur das Gerät
beantworten. Details in `docs/offene-punkte.md`.

**Sprache.** Doku, Commits und Planung dieses Projekts sind auf Deutsch. Code, Bezeichner,
Pfade und Upstream-PRs bleiben englisch.

## Constraints

- **Hardware**: Der USB-Root-Port des Waveshare ESP32-S3-ETH ist nicht stromlos schaltbar (M1 durchgefallen, VBUS konstant 4,8 V) — jede Erholung, die einen echten VBUS-Abfall braucht, ist auf dieser Hardware unmöglich
- **Betrieb**: Ein einziges produktives Gerät, drei abhängige Verbraucher — Experimente am laufenden Gerät sind teuer, Änderungen gehen per OTA
- **Dependencies**: Der Code liegt in einem separaten, hier gitignoreten Repo (`esphome-components/`) — Planung und Commits müssen beide Repos sauber auseinanderhalten
- **Compatibility**: ESPHome 2026.8.0 auf ESP-IDF 5.5.5; ohne die Build-Fixes kompiliert der Upstream-Stand gar nicht durch
- **Upstream**: `bullshit/esphome-components` hat bereits eigene offene PRs — Doppeleinreichungen sind zu vermeiden
- **Beobachtbarkeit**: Zwei Kanäle seit Phase 2 (D-14) — HA-Diagnose-Entities und der Dauermitschnitt (`tools/ausfall-mitschnitt.sh` über `tools/ausfall-dauerlauf.sh`, außerhalb des Geräts); alles, was in keinem der beiden sichtbar ist, ist im Fehlerfall verloren

## Key Decisions

| Decision | Rationale | Outcome |
|----------|-----------|---------|
| Erholungsstufe 3 (Port-Zyklus) bleibt dauerhaft aus | M1 gemessen und durchgefallen: Root-Port nicht schaltbar, VBUS konstant 4,8 V. Die Stufe kann auf dieser Hardware nicht wirken. | ✓ Gemessen, entschieden |
| `safe_reboot()` als tiefste Erholungsstufe ohne Vorbehalt zugelassen | Ein kurzer Neustart ist für HA/pfSense/Proxmox verkraftbar; ein Hänger bis zum Umstecken ist es nicht. | — Pending |
| Erst ausrollen und beobachten, dann härten | Die Ausfälle passierten ohne den Robustheits-Zweig. Weiter zu härten, bevor der vorhandene Stand gegen den echten Fehlerfall angetreten ist, wäre blind. | — Pending |
| Erfolg bei Upstream ist „PR gestellt", nicht „gemerged" | Der Merge liegt außerhalb der eigenen Kontrolle und darf den Meilenstein nicht blockieren. | — Pending |
| Nur Build-Fixes und Eaton-Protokoll gehen jetzt an Upstream | Beide sind abgeschlossen und für sich lesbar. Die Robustheit ist noch nicht im Dauerbetrieb belegt — sie einzureichen hieße, Unbewiesenes anzubieten. | — Pending |
| Beobachtbarkeit ausschließlich über HA-Diagnose-Entities | Der Kanal steht bereits und wird von HA dauerhaft aufgezeichnet. Syslog, NVS und Dauermitschnitt wären zusätzliche Wege für dieselbe Aussage. | — Pending |
| Die Methodendoku richtet sich an einen Agenten, nicht an einen Menschen | Konkreter Anlass: der Claude Code eines Freundes soll eine APC analysieren. Das verlangt Werkzeuge und Abbruchkriterien, kein Tutorial. | — Pending |
| Der Schalter für Stufe 3 und Stufe 4 wird entkoppelt | `usb_recovery_` gated heute beide. Da der Schalter wegen M1 dauerhaft aus bleibt, ist auch der ausdrücklich zugelassene `safe_reboot()` produktiv unerreichbar. | ✓ Erledigt — Phase 1 (`stage4_auto_reboot`), UAT 2026-09-16 |
| Kein künstlich provozierter Ausfall zum Beweis der Erholungsleiter | Ein absichtlicher Eingriff am produktiven Gerät wiegt schwerer als die Beweiskraft. Der Preis ist bewusst gezahlt: eine störungsfreie Frist belegt nicht, dass die Leiter greift. | ✓ Erledigt — der Preis ist am 2026-08-25 hinfällig geworden, weil die Leiter im echten Ernstfall gegriffen hat, siehe `docs/hid-robustheit/ausfall-2026-08-25-bericht.md` |
| Der gebündelte Gerätedurchgang des Deckungsabgleichs wird mitgenommen | Das Gerät wird für die Beobachtbarkeit ohnehin neu geflasht — ein zweiter Durchgang wäre vermeidbarer Aufwand an der Produktiv-USV. | — Pending |
| Die Komponenten-SHA wandert in Build, Upload-Nachweis und HA-Entity | `external_components: type: local` pinnt keinen Git-Ref; ohne das ließe sich der 14-Tage-Nachweis keinem Codestand eindeutig zuordnen. | ✓ Erledigt — Phase 1, am Gerät belegt (UAT Test 11/12) |
| Deskriptor-Erhebung bleibt beim Linux-Weg über debugfs | Drei Anläufe über den ESP32, zwei Geräteabstürze, einer unaufgeklärt. Der Linux-Weg liefert dasselbe Ergebnis risikolos. | ✓ Belegt |

## Evolution

This document evolves at phase transitions and milestone boundaries.

**After each phase transition** (via `/gsd-transition`):
1. Requirements invalidated? → Move to Out of Scope with reason
2. Requirements validated? → Move to Validated with phase reference
3. New requirements emerged? → Add to Active
4. Decisions to log? → Add to Key Decisions
5. "What This Is" still accurate? → Update if drifted

**After each milestone** (via `/gsd-complete-milestone`):
1. Full review of all sections
2. Core Value check — still the right priority?
3. Audit Out of Scope — reasons still valid?
4. Update Context with current state

---
*Last updated: 2026-09-16 after Phase 1*
