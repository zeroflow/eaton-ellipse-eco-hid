# Roadmap: eaton-ellipse-eco-hid — „stabilisieren, zurückgeben, begehbar machen"

## Overview

Der Durchstich steht; was fehlt, ist Verlass. Dieser Meilenstein macht zuerst den vorhandenen
Robustheits-Stand produktiv wirksam und beobachtbar (Phase 1), bringt ihn in **einem einzigen
Gerätedurchgang** auf die produktive USV und schließt bei derselben Gelegenheit den offenen
Deckungsabgleich ab (Phase 2). Mit dem Abschluss von Phase 2 beginnt die 14-Tage-Uhr zu laufen —
Wanduhrzeit, keine Arbeit. Diese Wartezeit wird nicht abgesessen: In ihr laufen die beiden
gerätefernen Stränge, die Rückgabe an Upstream (Phase 3) und der begehbare Weg für fremde USVs
(Phase 4). Phase 5 wertet aus, was die Frist hergegeben hat, und legt den Nachweis ab.

**Nachtrag 2026-09-16:** Tag 0 wurde nie ausgerufen, die 14-Tage-Uhr ist formal nie gestartet.
Der Anwender hat den Dauerbetrieb nach rund 2,5 Wochen Produktivbetrieb seit dem Flash vom
2026-08-29 per Entscheidung abgenommen. Phase 2 und Phase 5 sind damit geschlossen, Phase 3 und
4 laufen ohne Beobachtungsfenster weiter. Grundlage und Grenzen: `docs/dauerbetrieb-abnahme.md`.

## Ausführungsreihenfolge und Parallelität

```
Phase 1  ──►  Phase 2  ──┬────────────────────────────────────────────►  Phase 5
(Code)       (ein Geräte- │   Tag 0 .......... 14 Tage Wanduhr ..........  (Auswertung)
             durchgang,   │
             Startfreigabe)│
                          ├──►  Phase 3  (Upstream-PRs, berührt das Gerät nicht)
                          └──►  Phase 4  (Werkzeuge + Methodendoku, berührt das Gerät nicht)
```

- **Phase 1 blockiert alles.** Ohne die Entkopplung der Erholungsleiter und ohne Diagnose-Entities
  ist die Frist weder wirksam abgesichert noch später lesbar.

- **Das Gerät wird genau einmal angefasst** (Phase 2). Der zurückgestellte Gerätedurchgang des
  Deckungsabgleichs reist in diesem Termin mit — ein zweiter Durchgang an einer Produktiv-USV mit
  drei abhängigen Verbrauchern wäre vermeidbarer Aufwand.

- **Phase 3 und Phase 4 laufen im Beobachtungsfenster.** Beide fassen weder den laufenden Checkout
  noch das Gerät an. Einzige Auflage: `fix/hid-robustheit` wird währenddessen nicht rebased.

- **Phase 5 ist überwiegend Warten und dann Auswerten.** Ihre Uhr läuft ab Abschluss von Phase 2,
  nicht ab Beginn ihrer eigenen Bearbeitung.

## Phases

**Phase Numbering:**

- Integer phases (1, 2, 3): geplante Meilensteinarbeit
- Decimal phases (2.1, 2.2): dringende Einschübe (mit INSERTED markiert)

- [x] **Phase 1: Erholungsleiter entkoppeln und beobachtbar machen** - Stufe 4 wird produktiv erreichbar, jeder Aussetzer wird in HA sichtbar, jeder Stand wird einem Commit zuordenbar (completed 2026-09-16)
- [x] **Phase 2: Gerätedurchgang — Rollout, Deckungsabgleich, Startfreigabe** - ein Termin am produktiven Gerät: flashen, Entities verifizieren, Deckungsabgleich abschließen, Tag 0 ausrufen (completed 2026-09-16) — per Anwenderabnahme, siehe docs/dauerbetrieb-abnahme.md
- [ ] **Phase 3: Upstream-Rückgabe** - Build-Fixes und Eaton-Protokoll als zwei getrennt lesbare PRs bei `bullshit/esphome-components`
- [ ] **Phase 4: Weg für neue USVs** - vendor-agnostische Werkzeuge und eine Methodendoku, mit der ein fremder Agent eine APC selbst analysiert
- [x] **Phase 5: Dauerbetriebsnachweis** - 14 Tage belegte HA-Historie, ausgewertet und im Repo abgelegt (completed 2026-09-16) — per Anwenderabnahme, siehe docs/dauerbetrieb-abnahme.md
- [ ] **Phase 6: UPS-gesteuerter Power-Cycle bei Low Battery (shutdown.return)** - bei LB im Batteriebetrieb setzt das ESP einen USV-internen Shutdown-Return-Countdown ab, der auch bei Netzrückkehr den Ausgang einmal aus- und wieder einschaltet

## Phase Details

### Phase 1: Erholungsleiter entkoppeln und beobachtbar machen

**Goal**: Der Firmware-Stand kann sich selbst aus einem Aussetzer holen, und jeder Aussetzer
hinterlässt eine Spur, die Tage später noch lesbar ist — beides als Vorbedingung dafür, dass die
Beobachtungsfrist überhaupt etwas belegen kann.
**Depends on**: Nothing (erste Phase)
**Requirements**: RECOV-01, RECOV-02, RECOV-03, RECOV-04, RECOV-05, DIAG-01, DIAG-02, DIAG-03, DIAG-04, DIAG-05, DIAG-06, DIAG-07, PROV-01, PROV-02, PROV-03
**Success Criteria** (what must be TRUE):

  1. Der gebaute Firmware-Stand hat Stufe 4 (`safe_reboot()`) scharf, während der Schalter für die
     hardwarebedingt untaugliche Stufe 3 aus bleibt — beide hängen nicht mehr an derselben
     Bedingung, und Stufe 3 lässt sich nicht versehentlich scharf schalten.

  2. Erschöpft sich Stufe 2, führt ein eigener Auslöser nach Stufe 4 — ohne Umweg über den auf
     dieser Hardware nie laufenden Stufe-3-Anlauf und ohne auf den 30-Minuten-Zeitauslöser zu warten.

  3. Stufe und Ergebnis des letzten Erholungsversuchs überstehen den Neustart und sind danach wieder
     auslesbar; der Neustart ist ratenbegrenzt und unterbleibt, solange die USV auf Batterie läuft
     oder Low-Battery meldet.

  4. Für jede Erholungsstufe, den letzten Fehlergrund (kurzes Enum, kein Freitext), den Zeitpunkt des
     letzten erfolgreichen Reads, den Reset-Grund sowie Heap und Schleifenlaufzeit existiert je eine
     Diagnose-Entity mit korrekter `entity_category`/`device_class`/`state_class`, sodass HA sie in
     die Langzeitstatistik übernimmt — und es ist dokumentiert, welche Reset-Ursachen auf diesem Chip
     nicht zuverlässig erkennbar sind.

  5. Build, Upload-Nachweis und HA-Entity tragen dieselbe Komponenten-SHA; `upload.sh` meldet eine
     Abweichung als Fehler, statt sie durchgehen zu lassen.
**Plans:** 4/4 plans complete

Plans:
**Wave 1**

- [x] 01-01-PLAN.md — Erholungsleiter entkoppeln: Stufe 3 hinter Compile-Guard, Stufe 4 an eigenen Schalter und eigenen Auslöser (RECOV-01..05)

**Wave 2** *(blocked on Wave 1 completion)*

- [x] 01-02-PLAN.md — Diagnose-Quellen im Kind-Repo: Fehlerzähler je Stufe und Fehlergrund als Enum (DIAG-01, DIAG-02)

**Wave 3** *(blocked on Wave 2 completion)*

- [x] 01-03-PLAN.md — Diagnose-Entities und Grenzen im Eltern-Repo: `debug:`, Zeitstempel, Klassifizierung, Dokumentation (DIAG-03..07)

**Wave 4** *(blocked on Wave 3 completion)*

- [x] 01-04-PLAN.md — Provenienzkette: SHA von `git rev-parse` über Build und Boot-Log bis in HA und `upload.sh` (PROV-01..03)

**Cross-cutting constraints:**

- ./build.sh config eaton-ellipse-eco.yaml und ./build.sh compile eaton-ellipse-eco.yaml enden mit Exitcode 0.

### Phase 2: Gerätedurchgang — Rollout, Deckungsabgleich, Startfreigabe

**Goal**: In einem einzigen Termin am produktiven Gerät läuft der neue Stand, liefern alle
Diagnose-Entities Werte, ist der offene Deckungsbefund entschieden — und die 14-Tage-Uhr darf zu
laufen beginnen.
**Depends on**: Phase 1
**Requirements**: SOAK-01, SOAK-02, HID-01, HID-02, HID-03, HID-04
**Success Criteria** (what must be TRUE):

  1. Der Robustheits-Stand läuft auf dem produktiven Gerät, und jede Diagnose-Entity liefert in HA
     einen Wert — keine steht auf `unknown`.

  2. Die HA-Recorder-Aufbewahrung ist belegt auf mindestens 14 Tage gestellt (die Recherche empfiehlt
     20), **bevor** Tag 0 ausgerufen wird.

  3. Für Report `0x22` ist am Gerät entschieden, ob er auf eine Leseanfrage antwortet; je nach
     Ergebnis ist der Lesepfad ergänzt oder die Tabellenzeile begründet auf `ausgelassen` gesetzt.

  4. Die zurückgestellten Geräteprüfungen der Tasks 6, 7, 8, 8a, 10 und 11 sind durchgeführt, ihr
     Ergebnis ist festgehalten, und `./tests/hid_coverage_test.sh` läuft grün.

  5. `docs/nut-variablen-abgleich.md` und `docs/offene-punkte.md` geben den Schlussstand wieder, und
     Tag 0 des Dauerbetriebs ist mit Datum und laufender Komponenten-SHA festgehalten.

**Nachtrag 2026-09-16 — per Anwenderabnahme geschlossen:** Kriterium 2 ist nur in der
Konfigurationshälfte belegt, der Wirkungsbeleg wurde nie gemessen; der Tag 0 aus Kriterium 5
wurde nie ausgerufen und ist gegenstandslos; Kriterien 1, 3 und 4 sind unverändert erfüllt.
Grundlage und Grenzen: `docs/dauerbetrieb-abnahme.md`.

**Plans:** 6/6 plans complete

Plans:
**Wave 1** *(drei Pläne parallel, keiner fasst das Gerät an)*

- [x] 02-01-PLAN.md — Gegenprobe `0x22` durch alle Schichten durchstechen und die Deckungstabelle schließen (HID-01, HID-03)
- [x] 02-02-PLAN.md — Beobachtungskanäle betriebsfest machen: Abbruchmarken, Dauerlauf-Wächter, Entity-Inventar (SOAK-01)
- [x] 02-03-PLAN.md — Aktenstand: Ausfallbericht zum 2026-08-25, UAT-Fortschreibung, SOAK-01-Methode (SOAK-01)

**Wave 2** *(blockiert auf Wave 1 — der eine Termin am Gerät)*

- [x] 02-04-PLAN.md — Gerätedurchgang: Flash, Entity-Inventar, `0x22`-Befund, provozierter Netzausfall (SOAK-02, HID-01, HID-02)

**Wave 3** *(blockiert auf Wave 2)*

- [x] 02-05-PLAN.md — Schlussstand: `0x22`-Verdikt umsetzen, Deckungsdokumente nachziehen, SOAK-01-Befund eintragen (HID-01, HID-03, HID-04, SOAK-01, SOAK-02)

**Wave 4** *(blockiert auf Wave 3 — Einbahnstraße)*

- [x] 02-06-PLAN.md — Tag 0 der Beobachtungsfrist ausrufen und PROJECT.md/REQUIREMENTS.md nachziehen (SOAK-01, SOAK-02) — **abgeschlossen 2026-09-16:** Tag 0 gegenstandslos, Anwenderabnahme (Aufgabe 2 nie ausgeführt, siehe docs/dauerbetrieb-abnahme.md)

### Phase 3: Upstream-Rückgabe

**Goal**: Die beiden abgeschlossenen, für sich lesbaren Teile des Forks liegen als getrennte PRs bei
`bullshit/esphome-components` — ohne Doppeleinreichung und ohne Regression bei anderen Herstellern.
**Depends on**: Phase 1 (deren Commits müssen auf `fix/hid-robustheit` gelandet sein, sonst müssten
die PR-Zweige erneut geschnitten werden). Berührt weder Gerät noch laufenden Checkout — planmäßig
**parallel zum Beobachtungsfenster** der Phase 5.
**Requirements**: PR-01, PR-02, PR-03, PR-04, PR-05, PR-06
**Success Criteria** (what must be TRUE):

  1. Die offenen PRs und Issues bei `bullshit/esphome-components` sind gesichtet und im Repo
     festgehalten, sodass belegt ist, was bereits eingereicht ist und was nicht.

  2. Zwei Zweige zweigen je direkt von `origin/main` ab: einer trägt ausschließlich die Build-Fixes
     (Plattform-Guards, Namensraumkollision im NUT-Server, entfernte Entity-Setter), der andere
     ausschließlich das Eaton/MGE-Protokoll für Vendor `0x0463` — keiner trägt Robustheits-Commits.

  3. Jeder der beiden Zweige kompiliert einzeln gegen die Testkonfiguration des Zielrepos, ohne den
     jeweils anderen.

  4. Es ist belegt — nicht behauptet —, dass die Protokollpfade anderer Hersteller (APC, CyberPower,
     Generic) durch die Änderungen nicht brechen.

  5. Beide PRs sind bei `bullshit/esphome-components` gestellt und erfüllen dessen eigene
     `CONTRIBUTING.md` (nicht strengere ESPHome-offizielle Maßstäbe).
**Plans**: TBD (voraussichtlich 3: Sichtung / Zweige schneiden und einzeln bauen / einreichen)

### Phase 4: Weg für neue USVs

**Goal**: Der Claude Code eines Dritten kann eine fremde USV (Anlass: eine APC) mit diesen
Werkzeugen und dieser Doku eigenständig analysieren — ohne Rüstzeit, ohne Eaton-Annahmen und ohne
sich in einem unmöglichen Schritt festzufahren.
**Depends on**: Nothing (berührt nur `tools/`, `tests/`, `docs/`, nie den USB-Stack oder die
Git-Historie des Kind-Repos) — planmäßig **parallel zum Beobachtungsfenster** der Phase 5.
Reihenfolge innerhalb der Phase: Werkzeuge (TOOL) vor Methodendoku (DOC) — eine Doku, die auf
Eaton-spezifische Werkzeugausgabe verweist, ist für den APC-Fall wertlos.
**Requirements**: TOOL-01, TOOL-02, TOOL-03, TOOL-04, DOC-01, DOC-02, DOC-03, DOC-04, DOC-05, DOC-06
**Success Criteria** (what must be TRUE):

  1. `tools/collect-hid-rdesc.sh`, `tools/parse-hid-rdesc.py` und `tests/hid_coverage.py` arbeiten
     gegen ein beliebiges USB-HID-USV-Gerät, ohne dass Eaton-Vorgaben als stiller Standard greifen;
     gerätespezifische Daten liegen ausschließlich in Fixture-Dateien.

  2. Die Werkzeuge laufen auf einem frischen Rechner ohne `pip install` — nur Python-Standardbibliothek.
  3. Ein Durchlauf gegen die vorhandene Eaton-Fixture liefert dasselbe Ergebnis wie vor der
     Generalisierung — die Verallgemeinerung hat nichts kaputt gemacht.

  4. Die Methodendoku führt von der Deskriptor-Erhebung bis zur fertigen Deckungstabelle in
     ausführbarer Reihenfolge; jeder Schritt nennt seine Vorbedingungen (zweiter Linux-Rechner,
     root-Rechte, debugfs, physischer Zugriff) und ein Abbruchkriterium, und jeder Entscheidungspunkt
     ist mit Logik hinterlegt statt dem Leserurteil überlassen.

  5. Die Doku markiert die Erhebung per `GET_DESCRIPTOR(0x22)` vom Mikrocontroller aus als
     ausdrückliches Verbot mit Absturzhistorie und benennt, wo der Weg für eine APC vom Eaton-Weg
     abweicht, soweit das ohne das Gerät bestimmbar ist.
**Plans**: TBD (voraussichtlich 2–3: Werkzeuge generalisieren und Regressionslauf / Methodendoku /
APC-Abweichungen und Abbruchkriterien)

### Phase 5: Dauerbetriebsnachweis

**Goal**: 14 Tage Dauerbetrieb ohne manuellen Neustart und ohne Umstecken sind über die HA-Historie
belegt, ausgewertet und einem eindeutigen Codestand zugeordnet — samt ehrlicher Aussage darüber, was
der Nachweis nicht hergibt.
**Depends on**: Phase 2 (die Uhr läuft ab deren Abschluss, nicht ab Beginn der Bearbeitung dieser
Phase). Phase 3 und Phase 4 liegen im selben Zeitfenster und blockieren nichts.
**Requirements**: SOAK-03, SOAK-04, SOAK-05
**Success Criteria** (what must be TRUE):

  1. Die HA-Historie reicht am Tag 14 lückenlos bis Tag 1 zurück und belegt 14 Tage Dauerbetrieb ohne
     manuellen Neustart und ohne Umstecken.

  2. Jeder in dieser Zeit aufgetretene Aussetzer ist in der Historie mit Grund, betroffener Stufe und
     Dauer auffindbar und endete ohne manuelles Zutun.

  3. Der Nachweis liegt als Auswertung im Repo — nicht nur als HA-Screenshot — und trägt die
     Komponenten-SHA, zu der er gehört.

  4. Die Auswertung benennt ausdrücklich ihre Grenze: Blieb die Frist störungsfrei, belegt sie „kein
     Ausfall aufgetreten", nicht „die Erholungsleiter greift".

**Nachtrag 2026-09-16 — ohne formale Frist per Anwenderentscheidung geschlossen:** keine Pläne,
kein Phasenverzeichnis; Kriterien 1 bis 3 sind nicht im Wortlaut erfüllt (keine HA-Historie
ausgewertet, keine Recorder-Auswertung mit SHA), sondern durch die Abnahme ersetzt; Kriterium 4
(Grenze benennen) leistet der Abschnitt „Grenzen" der Abnahmenotiz `docs/dauerbetrieb-abnahme.md`;
SOAK-03..05 sind erledigt per Abnahme.

**Plans**: TBD (voraussichtlich 1–2: Zwischenprüfung während der Frist / Auswertung und Ablage) — entfallen (Nachtrag 2026-09-16)

### Phase 6: UPS-gesteuerter Power-Cycle bei Low Battery (shutdown.return)

**Goal**: Bei Netzausfall mit Low Battery schaltet die USV ihren Ausgang selbst ab und bei
vorhandenem Netz wieder ein — auch wenn das Netz zwischen LB und Batterieende zurückkehrt. Das ESP
setzt den Countdown nur ab (es stirbt am USV-Ausgang mit); der Countdown läuft vollständig in der
USV. Heute fährt der Router in diesem Fall herunter und bleibt aus.
**Depends on**: Phase 1 (Komponentenstand mit Diagnose-Entities); berührt das produktive Gerät
(Tests T1–T6 am Gerät, Änderungen per OTA).
**Requirements**: TBD — Entwurf R1–R8 und T1–T6 im Phasenauftrag
`.planning/phases/06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return/06-BRIEF.md`
**Reihenfolge innerhalb der Phase**: Untersuchung (Ist-Verhalten des Restart-Buttons, Delay-Pfad,
Boot-Cancel ausschließen, HID-Deskriptor der Ellipse ECO gegen die Usages 0x84:0x55/56/57,
0x85:0xD0/44/45/42/29/68 und Outlet-Collections, NUT `mge-hid.c`) **vor** jeder Implementierung.
**Success Criteria** (what must be TRUE):

  1. Ein kurzer Untersuchungsbericht im Phasenverzeichnis benennt Ist-Verhalten, Lücken und den
     gewählten Implementierungsweg; Report-IDs, Einheiten und Skalierung der Delay-Reports sind aus
     dem Deskriptor belegt, nicht hartcodiert.

  2. `shutdown_return` schreibt DelayBeforeStartup vor DelayBeforeShutdown; ein Cancel-Button
     schreibt -1 auf beide (T1, T2).

  3. Der automatische Trigger feuert genau einmal an der steigenden Flanke von
     (on_battery AND low_battery) — nicht bei LB allein, nicht erneut solange die Bedingung anhält,
     und ein ESP-Reboot im Countdown bricht weder ab noch triggert er neu (T3, T4, T5).

  4. Trigger-Zeitpunkt, gesendete Werte, Readback der Delay-Reports und RunTimeToEmpty werden
     geloggt; Default Shutdown Delay ist 60 s, Shutdown Delay ≥ RunTimeToEmpty erzeugt eine Warnung.

  5. Der Low Threshold steht nach den Tests wieder auf dem Produktivwert (T6).

**Nicht-Ziele**: kein Router-Hang-Watchdog, keine Switch-Konfiguration; schaltbare Outlet-Gruppen
nur dokumentieren, nicht ohne Rücksprache umsetzen. Router-Shutdown-Hook (R5) ist optional.
**Plans:** 2/7 plans executed

Plans:
**Wave 1**

- [x] 06-01-PLAN.md — Untersuchung vor der Implementierung: Deskriptor-Beleg, Untersuchungsbericht, Entscheidung E-01 (Start-/Shutdown-Delay-Verhaeltnis) (R1, R6, R8)

**Wave 2** *(blocked on Wave 1 completion)*

- [x] 06-02-PLAN.md — Manuelle Bedienung: Tasten shutdown_return und Cancel, Readback als Rohwert mit Sperre, Delay-Numbers als ESP-lokale Sollwerte (R1, R6, R7, R8)

**Wave 3** *(blocked on Wave 2 completion)*

- [ ] 06-03-PLAN.md — Automatik an der LB-Flanke (host-getestet), Boot-Verhalten, R8-Warnung, FSD und ups.timer im NUT-Server (R2-R5, R7, R8, T5)

**Wave 4** *(blocked on Wave 3 completion)*

- [ ] 06-04-PLAN.md — Diagnose-Entities und "USV-Ausgang an", Betriebsdoku, Testprotokoll-Geruest, Vorflug-Skript (R5, R7, R8)

**Wave 5** *(blocked on Wave 4 completion)*

- [ ] 06-05-PLAN.md — Rollout: Vorflug und Ist-Aufnahme, Freigabe inkl. Router-Umgang, Flash mit Nachweis ohne Countdown (R4, T6)

**Wave 6** *(blocked on Wave 5 completion)*

- [ ] 06-06-PLAN.md — Geraetetests T1, T2, T4 an der Wandsteckdose mit NUT-Status-Mitschnitt, D-17-Verdikt (T1, T2, T4)

**Wave 7** *(blocked on Wave 6 completion)*

- [ ] 06-07-PLAN.md — T3/T5 in echter Topologie im Wartungsfenster, T6 Rueckstellung des Low Threshold (T3, T5, T6)

**Cross-cutting constraints:**

- Kind-Repo und Eltern-Repo getrennt committen; `fix/hid-robustheit` nicht rebasen.
- Geraetefreie Gates vor jedem Flash: `./tests/shutdown_return_vorflug.sh` endet mit `VORFLUG OK`.
- Keine Router-/upsmon-Konfiguration (D-12); Geraeteeingriffe nur an ausdruecklichen Checkpoints.

## Progress

**Execution Order:**
Numerisch: 1 → 2 → 3 → 4 → 5. Phase 3 und 4 sind bewusst so einsortiert, dass sie in die Wanduhrzeit
der Phase 5 fallen — deren Frist läuft ab Abschluss von Phase 2.

| Phase | Plans Complete | Status | Completed |
|-------|----------------|--------|-----------|
| 1. Erholungsleiter entkoppeln und beobachtbar machen | 4/4 | Complete    | 2026-09-16 |
| 2. Gerätedurchgang — Rollout, Deckungsabgleich, Startfreigabe | 6/6 | Complete | 2026-09-16 |
| 3. Upstream-Rückgabe | 0/TBD | Not started | - |
| 4. Weg für neue USVs | 0/TBD | Not started | - |
| 5. Dauerbetriebsnachweis | entfällt | Complete | 2026-09-16 |
| 6. UPS-gesteuerter Power-Cycle bei Low Battery | 2/7 | In Progress|  |

## Abdeckung

Alle 40 v1-Anforderungen sind genau einer Phase zugeordnet; keine ist doppelt vergeben, keine offen.

| Kategorie | Anforderungen | Phase |
|---|---|---|
| RECOV | 5 | Phase 1 |
| DIAG | 7 | Phase 1 |
| PROV | 3 | Phase 1 |
| SOAK | SOAK-01, SOAK-02 | Phase 2 |
| HID | 4 | Phase 2 |
| PR | 6 | Phase 3 |
| TOOL | 4 | Phase 4 |
| DOC | 6 | Phase 4 |
| SOAK | SOAK-03, SOAK-04, SOAK-05 | Phase 5 |

---
*Roadmap erstellt: 2026-08-23*
