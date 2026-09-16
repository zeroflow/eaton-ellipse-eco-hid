# Anforderungen: eaton-ellipse-eco-hid — Meilenstein „stabilisieren, zurückgeben, begehbar machen"

**Definiert:** 2026-08-23
**Core Value:** Die USV-Daten stehen dauerhaft und ohne manuelles Zutun im Netz — ein Aussetzer darf passieren, ein Hänger bis zum Neustart oder Umstecken nicht.

## v1-Anforderungen

### Erholungsleiter (RECOV)

- [x] **RECOV-01**: Erholungsstufe 4 (`safe_reboot()`) ist im Produktivbetrieb erreichbar, ohne dass der Schalter für die hardwareseitig untaugliche Stufe 3 aktiviert werden muss — die beiden Stufen hängen nicht mehr an derselben Bedingung
- [x] **RECOV-02**: Stufe 4 ist über einen von Stufe 3 unabhängigen Auslöser erreichbar, nicht nur über den 30-Minuten-Zeitauslöser
- [x] **RECOV-03**: Stufe 3 (Root-Port stromlos schalten) ist im Code als hardwarebedingt untauglich gekennzeichnet und kann nicht versehentlich scharf geschaltet werden
- [x] **RECOV-04**: Vor `safe_reboot()` sind Stufe und Ergebnis des letzten Erholungsversuchs abgelegt und nach dem Neustart wieder auslesbar
- [x] **RECOV-05**: Der Neustart ist ratenbegrenzt und unterbleibt, solange die USV Low-Battery
  meldet — **bewusste Abweichung vom ursprünglichen Wortlaut** (der eine Sperre auch bei reinem
  Batteriebetrieb verlangte), entschieden in D-07 aus
  `.planning/phases/01-erholungsleiter-entkoppeln-und-beobachtbar-machen/01-CONTEXT.md` und im
  Code kommentiert (`esphome-components/components/ups_hid/ups_hid.cpp`,
  `maybe_start_reboot()`, Kommentar „Abweichungsvermerk" vor Sperre 1). Begründung: bei einem
  mehrstündigen Netzausfall ist die Bridge am wichtigsten — eine Sperre auf „läuft auf Batterie"
  hieße, dass sich die Bridge genau im teuersten Moment nicht mehr selbst heilt; ein Gerät, das
  auf Batterie hängt und nicht mehr liest, könnte sonst gerade dann nicht mehr neu starten, wenn
  es das am nötigsten hätte. Die LB-Sperre bleibt hart, weil dort ein laufender Shutdown
  betroffen wäre. Ausgeliefert und tatsächlich gebaut ist damit ausschließlich die
  Low-Battery-Sperre, nicht die im ursprünglichen Text zusätzlich geforderte
  Batteriebetrieb-Sperre.

### Beobachtbarkeit (DIAG)

- [x] **DIAG-01**: Jede Erholungsstufe hat einen eigenen Fehlerzähler als HA-Entity (`state_class: total_increasing`, `entity_category: diagnostic`) — nicht nur die heutigen Summenzähler
- [x] **DIAG-02**: Der letzte Fehlergrund ist als `text_sensor` mit stabilen, kurzen Enum-Werten sichtbar (kein Freitext)
- [x] **DIAG-03**: Der Zeitpunkt des letzten erfolgreichen Reads ist als Entity mit `device_class: timestamp` sichtbar, sodass HA die Lücke selbst ableiten kann
- [x] **DIAG-04**: Der Reset-Grund des letzten Neustarts ist als HA-Entity sichtbar und unterscheidet Watchdog/Panik von bewusstem `safe_reboot()`
- [x] **DIAG-05**: Heap-Kennzahlen (freier Speicher, Fragmentierung) und Schleifenlaufzeit sind als Diagnose-Entities sichtbar, damit schleichende Verschlechterung vor dem Ausfall erkennbar wird
- [x] **DIAG-06**: Alle neuen Diagnose-Entities tragen korrekte `entity_category`, `device_class` und `state_class`, sodass HA sie in die Langzeitstatistik aufnimmt
- [x] **DIAG-07**: Die Grenzen der Aussagekraft sind dokumentiert — insbesondere welche Reset-Ursachen auf diesem Chip nicht zuverlässig erkannt werden

### Dauerbetriebsnachweis (SOAK)

- [x] **SOAK-01**: Die HA-Recorder-Aufbewahrung ist nachweislich auf mindestens 14 Tage eingestellt, bevor die Beobachtungsfrist beginnt
  — **Abgenommen per Anwenderentscheidung 2026-09-16**, nicht durch den ursprünglich geplanten
  HA-Recorder-Nachweis; Grundlage und Grenzen: `docs/dauerbetrieb-abnahme.md`. Konfigurationsbeleg
  `purge_keep_days=31` erbracht, Wirkungsbeleg nie gemessen.
- [x] **SOAK-02**: Der Robustheits-Stand läuft auf dem produktiven Gerät, und alle Diagnose-Entities liefern Werte, bevor die Frist zu zählen beginnt
- [x] **SOAK-03**: 14 Tage Dauerbetrieb ohne manuellen Neustart und ohne Umstecken sind über die HA-Historie belegt
  — **Abgenommen per Anwenderentscheidung 2026-09-16**, nicht durch den ursprünglich geplanten
  HA-Recorder-Nachweis; Grundlage und Grenzen: `docs/dauerbetrieb-abnahme.md`. Betriebsbeobachtung
  von rund 18 Tagen seit dem Flash vom 2026-08-29 (`0e26297af7ab`), ohne manuellen Neustart und
  ohne Umstecken laut Anwender, nicht über die HA-Historie ausgewertet.
- [x] **SOAK-04**: Jeder in dieser Zeit aufgetretene Aussetzer ist in der HA-Historie auffindbar, mit Grund, betroffener Stufe und Dauer — und endete ohne manuelles Zutun
  — **Abgenommen per Anwenderentscheidung 2026-09-16**, nicht durch den ursprünglich geplanten
  HA-Recorder-Nachweis; Grundlage und Grenzen: `docs/dauerbetrieb-abnahme.md`. Der einzige
  aktenkundige Aussetzer im Zeitraum (2026-09-02, Stufe 3, 3 min 39 s, ohne Neustart) endete ohne
  Zutun. Grund und Dauer stammen aus dem Dauermitschnitt, nicht aus HA (DIAG-02-Marke blieb
  „none"). Weitere Aussetzer wurden nicht systematisch gesucht.
- [x] **SOAK-05**: Der Nachweis ist als Auswertung im Repo abgelegt, nicht nur als HA-Screenshot
  — **Abgenommen per Anwenderentscheidung 2026-09-16**, nicht durch den ursprünglich geplanten
  HA-Recorder-Nachweis; Grundlage und Grenzen: `docs/dauerbetrieb-abnahme.md`. Im Repo liegen die
  Abnahmenotiz und die Ausfallakte, keine Auswertung über den ganzen Zeitraum.

### Provenienz (PROV)

- [x] **PROV-01**: Der Build bindet die Commit-SHA des `esphome-components`-Checkouts ein, sodass am Gerät ablesbar ist, welcher Fork-Stand läuft
- [x] **PROV-02**: `upload.sh` belegt nach dem Flashen neben `build_time_str` auch die Komponenten-SHA und meldet eine Abweichung als Fehler
- [x] **PROV-03**: Die laufende Komponenten-SHA ist als HA-Entity sichtbar, sodass sich der 14-Tage-Nachweis eindeutig einem Codestand zuordnen lässt

### Deckungsabgleich abschließen (HID)

- [x] **HID-01**: Im selben Gerätedurchgang ist geklärt, ob Report `0x22` auf eine Leseanfrage antwortet — je nach Ergebnis wird der Lesepfad ergänzt oder die Tabellenzeile begründet auf `ausgelassen` gesetzt
- [x] **HID-02**: Die zurückgestellten Geräteprüfungen der Tasks 6, 7, 8, 8a, 10 und 11 sind durchgeführt und ihr Ergebnis ist festgehalten
- [x] **HID-03**: `./tests/hid_coverage_test.sh` läuft grün — kein offener Befund mehr
- [x] **HID-04**: `docs/nut-variablen-abgleich.md` und `docs/offene-punkte.md` geben den Schlussstand wieder

### Upstream-Rückgabe (PR)

- [ ] **PR-01**: Die offenen PRs und Issues bei `bullshit/esphome-components` sind gesichtet und dokumentiert, damit nichts doppelt eingereicht wird
- [ ] **PR-02**: Die Build-Fixes (Plattform-Guards, Namensraumkollision im NUT-Server, entfernte Entity-Setter) liegen auf einem eigenen, direkt von `origin/main` abzweigenden Branch — frei von Robustheits- und Protokoll-Änderungen
- [ ] **PR-03**: Das Eaton/MGE-Protokoll für Vendor `0x0463` liegt auf einem eigenen, ebenso sauberen Branch
- [ ] **PR-04**: Beide Branches kompilieren einzeln gegen die Testkonfiguration des Zielrepos, ohne den jeweils anderen
- [ ] **PR-05**: Beide PRs sind bei `bullshit/esphome-components` gestellt und erfüllen dessen eigene `CONTRIBUTING.md`
- [ ] **PR-06**: Es ist belegt, dass die Änderungen die Protokollpfade anderer Hersteller (APC, CyberPower, Generic) nicht brechen

### Vendor-agnostische Werkzeuge (TOOL)

- [ ] **TOOL-01**: `tools/collect-hid-rdesc.sh` erhebt den Deskriptor eines beliebigen USB-HID-USV-Geräts, ohne Eaton-Vorgaben als stillen Standard
- [ ] **TOOL-02**: `tools/parse-hid-rdesc.py` und `tests/hid_coverage.py` arbeiten ohne Eaton-spezifische Annahmen; gerätespezifische Daten liegen ausschließlich in den Fixture-Dateien
- [ ] **TOOL-03**: Die Werkzeuge kommen weiterhin ohne Fremdabhängigkeiten aus (nur Python-Standardbibliothek) — kein `pip install` nötig
- [ ] **TOOL-04**: Ein Durchlauf gegen die vorhandene Eaton-Fixture belegt, dass die Generalisierung nichts kaputt gemacht hat

### Methodendoku für fremde Agenten (DOC)

- [ ] **DOC-01**: Eine Methodendoku beschreibt den Ablauf von der Deskriptor-Erhebung bis zur fertigen Deckungstabelle in ausführbarer Reihenfolge
- [ ] **DOC-02**: Jeder Schritt nennt seine Vorbedingungen ausdrücklich — zweiter Linux-Rechner, root-Rechte, debugfs, physischer Zugriff
- [ ] **DOC-03**: Jeder Schritt nennt ein Abbruchkriterium, sodass ein Agent nicht unbegrenzt weiterprobiert
- [ ] **DOC-04**: Die Erhebung per `GET_DESCRIPTOR(0x22)` vom Mikrocontroller aus ist als ausdrückliches Verbot mit Begründung markiert (drei Anläufe, zwei Geräteabstürze, einer unaufgeklärt)
- [ ] **DOC-05**: Die Entscheidungspunkte sind mit Logik hinterlegt statt dem Leserurteil überlassen — welcher Zweig unter welcher Beobachtung gilt
- [ ] **DOC-06**: Die Doku benennt, wo der Weg für eine APC vom Eaton-Weg abweicht, soweit das ohne das Gerät bestimmbar ist

## v2-Anforderungen

Zurückgestellt, nicht Teil dieses Meilensteins.

### Upstream

- **PR-07**: Die Erholungsleiter als eigener PR bei Upstream — Vorbedingung ist ein erfolgreicher 14-Tage-Nachweis (SOAK-03)
  **Nachtrag 2026-09-16:** Vorbedingung SOAK-03 gilt per Anwenderabnahme als erfüllt; ein
  14-Tage-Nachweis aus der HA-Historie liegt nicht vor — ein PR stützt sich auf
  Betriebsbeobachtung und Ausfallakten, siehe `docs/dauerbetrieb-abnahme.md`.

### Beobachtbarkeit

- **DIAG-08**: Ein Crash-Schnappschuss in RTC-noinit-Speicher, der einen Panik-Reboot übersteht — offen ist, ob er den hier genutzten Rollback-Mechanismus überlebt

### Entity-Klassen in Home Assistant

- **ENT-01**: Die vier aus dem Betrieb gemeldeten Fehlgriffe bei `device_class` (UPS-Status ohne bekannten Wertevorrat; `ups_low_battery`, `ups_charging` und `ups_on_battery` in der Battery-State-Card) sowie die geschlossene Durchsicht aller Messwerte gegen `device_class`, `state_class`, Einheit und Icon.
  Befunde, Belege und der YAML-seitige Weg ohne Upstream-Berührung: `.planning/notes/2026-09-05-ha-entity-klassen-befunde.md`.
  **Zurückgestellt am 2026-09-05:** War kurzzeitig Phase 6; wieder entfernt, weil vier Kosmetikbefunde keinen dritten Upstream-Strang rechtfertigen. Kein Betriebsrisiko — die Werte selbst sind richtig, nur ihre HA-Einordnung nicht.

## Nicht im Umfang

| Punkt | Begründung |
|---|---|
| Erholungsstufe 3 reparieren oder ersetzen | M1 gemessen und durchgefallen: Root-Port nicht schaltbar, VBUS konstant 4,8 V. Kein Softwareproblem. |
| Künstlich provozierter Ausfall vor der Beobachtungsfrist | Bewusst abgelehnt: kein absichtlicher Eingriff am produktiven Gerät. **Folge, ausdrücklich in Kauf genommen:** Bleibt die Frist störungsfrei, belegt sie „kein Ausfall aufgetreten", nicht „die Leiter greift". |
| Nachträgliche Klassifizierung der zwei Altausfälle | Ohne Logmitschnitt ist nichts zu holen. Der Aufwand fließt nach vorn statt rückwärts. |
| Syslog, NVS-Ablage als Beobachtungskanal, Dauer-Logmitschnitt | Bewusste Beschränkung auf einen Kanal. HA-Diagnose-Entities liefern dieselbe Aussage. |
| „Upstream hat gemerged" als Abnahmekriterium | Außerhalb eigener Kontrolle. Erfolg ist *PR gestellt*. |
| Endnutzer-Tutorial für neue USVs | Zielleser ist ein Agent mit Werkzeugzugriff, kein Mensch ohne Vorwissen. |
| Eigener APC-Treiber | Der Gerätebesitzer analysiert sein Gerät; wir liefern Werkzeug und Methode. |
| `GET_DESCRIPTOR(0x22)` vom ESP32 weiterverfolgen | Drei Anläufe, zwei Geräteabstürze, einer unaufgeklärt. Der Linux-Weg liefert dasselbe risikolos. |
| Automatischer Subdriver-Generator aus dem Deskriptor | NUT verlangt Abgleich gegen `nut-names.txt` statt erfundener Namen — braucht Domänenurteil, nicht Automatik. |
| Eigenes Web-Dashboard für Diagnose | Zweiter Beobachtungskanal, den die Kanalbeschränkung ausschließt. |
| `.clang-format`/CODEOWNERS-Konventionen des offiziellen ESPHome nachbauen | Das Zielrepo hat sie nicht. Maßstab ist dessen eigene `CONTRIBUTING.md`. |
| Neue Fremdabhängigkeiten in den Analysewerkzeugen (`hid-tools`, `pyusb`) | Die Abhängigkeitsfreiheit ist der Grund, warum ein fremder Agent die Werkzeuge ohne Rüstzeit ausführen kann. |

## Rückverfolgbarkeit

Bei der Roadmap-Erstellung gefüllt (2026-08-23). Jede v1-Anforderung ist genau einer Phase
zugeordnet; Phasendetails in `.planning/ROADMAP.md`.

| Anforderung | Phase | Status |
|---|---|---|
| RECOV-01 | Phase 1 | Offen |
| RECOV-02 | Phase 1 | Offen |
| RECOV-03 | Phase 1 | Offen |
| RECOV-04 | Phase 1 | Offen |
| RECOV-05 | Phase 1 | Offen |
| DIAG-01 | Phase 1 | Offen |
| DIAG-02 | Phase 1 | Offen |
| DIAG-03 | Phase 1 | Offen |
| DIAG-04 | Phase 1 | Offen |
| DIAG-05 | Phase 1 | Offen |
| DIAG-06 | Phase 1 | Offen |
| DIAG-07 | Phase 1 | Offen |
| PROV-01 | Phase 1 | Offen |
| PROV-02 | Phase 1 | Offen |
| PROV-03 | Phase 1 | Offen |
| SOAK-01 | Phase 2 | **Erledigt per Anwenderabnahme 2026-09-16** (Wirkungsbeleg nie gemessen, `docs/dauerbetrieb-abnahme.md`) — Stand bis dahin: Offen — Konfigurationsbeleg erbracht (`purge_keep_days=31`), Wirkungsbeleg ausstehend, siehe `docs/soak-01-recorder-nachweis.md` |
| SOAK-02 | Phase 2 | Erledigt |
| HID-01 | Phase 2 | Erledigt |
| HID-02 | Phase 2 | Erledigt |
| HID-03 | Phase 2 | Erledigt |
| HID-04 | Phase 2 | Erledigt |
| PR-01 | Phase 3 | Offen |
| PR-02 | Phase 3 | Offen |
| PR-03 | Phase 3 | Offen |
| PR-04 | Phase 3 | Offen |
| PR-05 | Phase 3 | Offen |
| PR-06 | Phase 3 | Offen |
| TOOL-01 | Phase 4 | Offen |
| TOOL-02 | Phase 4 | Offen |
| TOOL-03 | Phase 4 | Offen |
| TOOL-04 | Phase 4 | Offen |
| DOC-01 | Phase 4 | Offen |
| DOC-02 | Phase 4 | Offen |
| DOC-03 | Phase 4 | Offen |
| DOC-04 | Phase 4 | Offen |
| DOC-05 | Phase 4 | Offen |
| DOC-06 | Phase 4 | Offen |
| SOAK-03 | Phase 5 | Erledigt per Anwenderabnahme 2026-09-16 — kein HA-Recorder-Nachweis, siehe `docs/dauerbetrieb-abnahme.md` |
| SOAK-04 | Phase 5 | Erledigt per Anwenderabnahme 2026-09-16 — kein HA-Recorder-Nachweis, siehe `docs/dauerbetrieb-abnahme.md` |
| SOAK-05 | Phase 5 | Erledigt per Anwenderabnahme 2026-09-16 — kein HA-Recorder-Nachweis, siehe `docs/dauerbetrieb-abnahme.md` |

**Abdeckung:**

- v1-Anforderungen: 40 gesamt
- Phasen zugeordnet: 40 ✓
- Nicht zugeordnet: 0

**Je Phase:**

| Phase | Anforderungen | Anzahl |
|---|---|---|
| Phase 1 — Erholungsleiter entkoppeln und beobachtbar machen | RECOV-01..05, DIAG-01..07, PROV-01..03 | 15 |
| Phase 2 — Gerätedurchgang: Rollout, Deckungsabgleich, Startfreigabe | SOAK-01, SOAK-02, HID-01..04 | 6 |
| Phase 3 — Upstream-Rückgabe | PR-01..06 | 6 |
| Phase 4 — Weg für neue USVs | TOOL-01..04, DOC-01..06 | 10 |
| Phase 5 — Dauerbetriebsnachweis | SOAK-03, SOAK-04, SOAK-05 | 3 |

---
*Anforderungen definiert: 2026-08-23*
*Nachgetragen: 2026-09-16 — SOAK-01, SOAK-03..05 per Anwenderabnahme*
