# Project Research Summary

**Project:** eaton-ellipse-eco-hid — Selbstheilende ESP32-S3 USB-Host-HID-Bridge für Eaton-USVs  
**Domain:** Embedded Systems (ESP32-S3), USB-Host-Protokoll-Parsing, Long-run Stabilität, ESPHome External Components  
**Researched:** 2026-08-23  
**Confidence:** MEDIUM-HIGH (projektspezifische Befunde belegt/HIGH; Stack und Pitfalls gegen Quellcode und offizielle Doku geprüft; Feature-Dependencies und Methodologie aus Community-Konsens)

---

## Executive Summary

Dieser Meilenstein macht einen funktionierenden, aber untesteten Robustheits-Zweig (60 Commits, Stufen 0–2 und 4 implementiert) produktionsreif durch einen durchlaufenden 14-Tage-Dauerbetrieb und ein Audit auf kritische Blindstellen. Das Projekt hat drei datengestützte Befunde bereits vorliegen: (1) der USB-Host-Code ist gegen die ESP-IDF-API korrekt strukturiert, (2) die Diagnose-Entitäten sind in Home Assistant bereits eingebunden, (3) ein Aussetzer ohne die Erholungsleiter ist bereits zweimal dokumentiert. Was fehlt, ist nicht Code, sondern Nachweis im Feld.

**Die zentrale technische Blocksituation:** Der Schalter `usb_recovery_` sperrt derzeit beide Erholungsstufen 3 und 4 gemeinsam. Messung M1 hat bewiesen, dass der Root-Port auf dieser Hardware nicht stromlos schaltbar ist (VBUS bleibt konstant bei 4,8 V) — Stufe 3 kann also nie wirken. Die Entkopplung dieses Schalters ist eine Vorbedingung für die Stabilität, ohne die der Gedanke, Stufe 4 (Neustart) als tiefste verfügbare Rettung einzusetzen, strukturell zur Sackgasse wird. **Parallel dazu** muss vor Beginn des 14-Tage-Fensters geprüft werden, dass Home Assistants Recorder-Purge (Standard: 10 Tage) nicht die Evidenz löscht, bevor die 14-Tage-Frist endet — die Beobachtbarkeitsanforderung bleibt sonst ein leeres Versprechen.

Der Rückgabe-Teil (zwei separate PRs an `bullshit/esphome-components`) folgt etablierter Branchenpraxis, hat aber **eine kritische Eigenheit:** Das Ziel-Repo hat deutlich lockerere Konventionen als das offizielle ESPHome-Projekt (kein clang-format, kein CODEOWNERS, keine sichtbare CI) — die PR-Qualität wird danach beurteilt, was *dieses* Repo selbst in seinem CONTRIBUTING.md verlangt, nicht nach strengeren externen Maßstäben. Das verhindert, dass Anforderungen erfunden werden, die der Upstream gar nicht hat.

---

## Key Findings

### Recommended Stack

Für diesen Meilenstein **braucht es keine neuen Abhängigkeiten** — alles Fehlende existiert bereits in ESP-IDF, ESPHome-Core oder dem bestehenden Python-stdlib-Werkzeugkasten. Die Ergänzungen sind ausschließlich YAML- und Verdrahtungsarbeit.

**Core technologies (Ergänzungen zum bestehenden Stack):**

- **`esp_reset_reason()` (ESP-IDF System-API, bereits in 5.5.5)** — unterscheidet beim Boot, warum neu gestartet wurde (`ESP_RST_TASK_WDT` = Panik-Neustart, `ESP_RST_SW` = eigener `App.safe_reboot()`, `ESP_RST_POWERON`/`ESP_RST_BROWNOUT` = externes Ereignis). Schließt die Lücke „Reset-Grund" direkt, ohne eigenen C++-Code.

- **ESPHome-Core `debug:` Komponente** — veröffentlicht `esp_reset_reason()` als `text_sensor` in HA (reines YAML, kein External-Component-PR nötig) und liefert gleichzeitig `min_free`, `fragmentation`, `loop_time` als numerische Sensoren — genau die Hochwassermarke (monoton fallend), die einen stufenweisen Heap-Verlust über Tage ohne Dauermitschnitt erkennt.

- **HA-Entitäts-Klassifizierung (`entity_category: diagnostic`, `state_class: total_increasing`)** — Diagnose-Entities bleiben aus dem Auto-Dashboard, laufen aber in der HA-Langzeitstatistik. Das ist bereits korrekt umgesetzt für die Zähler, muss aber für vier neue Zähler (Fehler je Erholungsstufe 0/1/2/4) gelten.

- **Bestehende HID-Deskriptor-Werkzeuge** — `tools/collect-hid-rdesc.sh`, `tools/parse-hid-rdesc.py`, `tests/hid_coverage.py` sind bereits gegen CLI-Args parametrisiert (keine Eaton-Hartcodierung im Code), brauchen aber explizite Standardwert-Behandlung für die Methodendoku.

**Development Tools (Upstream-Prozess):**

- **`gh pr list --repo bullshit/esphome-components` vor jedem PR-Einreichen** — deklarierte Anforderung: Duplikat-Vermeidung gegen offene PRs. Das Zielrepo selbst hat sein eigenes `CONTRIBUTING.md` (kein clang-format, kein CODEOWNERS, keine sichtbare CI) — die PR-Qualität wird danach beurteilt, nicht nach strengeren ESPHome-offiziellen Standards.

### Expected Features

**Muss haben (Tabelle-Stakes für diesen Meilenstein):**

1. **Diagnose-Entitäten für jeden USB-Aussetzer** — Fehlerzähler je Erholungsstufe (0, 1, 2, 4), letzter Grund (Enum), Alter des letzten erfolgreichen Reads, Reset-Grund. Alle mit korrektem `entity_category`/`device_class`/`state_class`. **Kritisch:** Ohne `state_class` läuft HA-Langzeitstatistik nicht.

2. **Erholungsleiter läuft im Produktivbetrieb** — bereits im Zweig implementiert; braucht Rollout und Beobachtung, nicht Neubau.

3. **14 Tage Dauerbetrieb ohne manuellen Eingriff, mit belegter HA-Historie** — das zentrale Active-Requirement.

4. **Schalter-Entkopplung (Stufe 3 vs. 4)** — `usb_recovery_` muss aufgeteilt werden, damit Stufe 4 unabhängig von der toten Stufe 3 erreichbar ist. Hauptbefund: drei von vier Ausloesern für Stufe 4 sind derzeit an einen Stufe-3-Anlauf gekoppelt, der auf dieser Hardware nie stattfindet.

5. **Build-Fixes und Eaton-Protokoll als zwei separate Upstream-PRs** — bereits als Anforderung erkannt, braucht aber Git-Historienaufteilung.

6. **Vendor-agnostische Werkzeuge** — ohne Eaton-Annahmen im Code benutzbar (Defaults ja, Zwang nein).

7. **Agenten-taugliche Methodendoku** — mit Reihenfolge, Werkzeugen, Fallstricken, Abbruchkriterien.

### Architecture Approach

Das Projekt wird als zwei Repos verwaltet: Der Produktiv-Checkout unter `esphome-components/` (gitignored, vier Remotes) trägt den USB-Stack. Der Parent-Repo trägt Firmware-Config, Werkzeuge, Tests, Doku.

Dieser Meilenstein deckt drei architektonische Lücken:

1. **Erholungsleiter entkoppeln:** `usb_recovery_` ist derzeit Single Point of Failure für zwei Eskalationsstufen mit völlig unterschiedlichen Vorbedingungen. Nach M1 (Messung durchgefallen: VBUS nicht schaltbar) ist diese Koppelung zur Blocksituation geworden. **Lösung:** Entkopplung durch Board-Capability oder Compile-Time-Schalter für Stufe 3. Zusätzlich: `by_stage2_exhausted`-Ausloeser für Stufe 4.

2. **Zwei-Repo-Workflow:** Der Entwicklungszweig trägt heute ~60 Commits, die Build-Fixes, Eaton-Protokoll und lose Bugfixes vermischt. Aus diesem Fluss müssen zwei saubere Upstream-PR-Branches direkt von `origin/main` geschnitten werden.

3. **Agenten-Werkzeugkiste:** Die generischen Werkzeuge sind größtenteils vorhanden, aber die Grenze zwischen generisch und Eaton-spezifisch ist nicht explizit gezogen.

### Critical Pitfalls

Die fünf kritischsten Fehlerklassen:

1. **A0 — HA-Recorder-Purge zerstört den Nachweis:** Standard ist 10 Tage (`purge_keep_days: 10`), braucht aber ≥20 für 14-Tage-Nachweis. **Vermeidung:** Wert vor der Beobachtungsfrist prüfen und korrigieren.

2. **A1 — USB-Host-Client-API aus mehreren Tasks angesprochen:** Ein bereits gefixter Race wird nicht nach anderen Stellen auditiert. **Vermeidung:** Alle Aufrufer verifizieren, nicht nur den bereits gefixten Pfad.

3. **A2 — Aktive Assertions umgehen die Erholungsleiter:** Bei Compile-Level 2 führt jede USB-Stack-Invariantenverletzung zu `abort()` — nicht zu einem Fehlercode, den die Leiter abfangen kann. **Vermeidung:** ASSERTION_LEVEL klären, `get_string_descriptor()`-Zwilling-Bug fixen.

4. **A4 — Erholung maskiert statt behebt:** Stufe kann formal erfolgreich sein (Gerät neu enumeriert) und trotzdem nie wieder Daten liefern. **Vermeidung:** Erholung erst als erfolgreich werten, wenn danach mindestens ein frischer Read gelungen ist.

5. **B2 — Doppelarbeit gegen bereits offene Upstream-PRs:** Ohne Abgleich riskiert der Fork, denselben Bug unabhängig zu fixen. **Vermeidung:** `gh pr list --search` unmittelbar vor jedem PR-Öffnen.

---

## Implications for Roadmap

Basierend auf den Befunden schlägt die Recherche fünf aufeinander abgestimmte Phasen vor. Die Ordnung ist nicht beliebig — Fähigkeit 1 blockiert das zentrale Deliverable (14-Tage-Nachweis).

### Phase 1: Erholungsleiter entkoppeln

**Rationale:** Voraussetzung für das zentrale Active-Requirement. Ohne Entkopplung ist Stufe 4 in Produktion unerreichbar. Ein Aussetzer, den Stufe 1/2 nicht fangen, bleibt unbehoben.

**Delivers:**
- `usb_recovery_` in zwei Laufzeit-/Compile-Zeit-Variablen aufgeteilt
- Neuer `by_stage2_exhausted`-Ausloeser für Stufe 4
- Aktualisierte HA-Diagnose-Meldung
- Kein Neubau der Sicherheitsmaschinerie, nur Freischaltung

**Research notes:** Architekturanalyse bestätigt, dass derzeit 3 von 4 Stufe-4-Ausloesern an einen nie laufenden Stufe-3-Anlauf gekoppelt sind (HIGH confidence, Code-Inspektion).

---

### Phase 2: Beobachtbarkeit ausrollen

**Rationale:** Diagnostische Voraussetzung für den 14-Tage-Lauf.

**Delivers:**
- ESPHome-Core `debug:` Komponente einziehen
- Vier neue Zähler-Entities je Erholungsstufe mit korrektem `state_class: total_increasing`
- Entity „Alter des letzten erfolgreichen Reads"
- **Home Assistant Recorder-Konfiguration korrigieren** — `purge_keep_days` auf ≥20 Tage (KRITISCH)
- RTC-Snapshot-Mechanismus implementieren

**Approval gate vor dem Start der 14-Tage-Uhr:** Alle Entities existieren und publizieren, HA-Konfiguration verifiziert, RTC-Snapshot getestet.

---

### Phase 3: Produktiv-Lauf & Nachweis (14 Tage)

**Rationale:** Der einzige Ort, wo die Erholungsleiter gegen ihren echten Fehlerfall antreten kann.

**Delivers:**
- 14 Tage ununterbrochener Betrieb ohne manuellen Neustart
- Belegte HA-Historie (Tag 1–14 alle noch im Recorder vorhanden)
- Dokumentation: welche Erholungsstufen wurden ausgelöst, wann
- Nachträgliche Fehlerklassifizierung der zwei Altfälle (falls Daten reichen)

**Approval gate:** Richtlinienstart („Tag 0"), alle Entities aktualisiert sich, kein Datenschaden zwischen Tag 1–3.

---

### Phase 4: Upstream — Build-Fixes PR

**Rationale:** Erste thematisch separate Upstream-PR. Unabhängig von Robustheit, kann parallel zum 14-Tage-Lauf laufen.

**Delivers:**
- Ein fokussierter Commit/PR: Plattform-Guards, NUT-Server Namensraum-Kollision, entfernte Entity-Setter
- Kompatibilität gegen multiple Test-Konfigurationen geprüft
- Abgleich gegen offene Upstream-PRs (vor dem Öffnen via `gh pr list --search`)
- PR unter menschlicher Identität, mit Offenlegung

**Uses:** Zielrepo `bullshit/esphome-components` eigenes `CONTRIBUTING.md` als Maßstab, nicht strengere ESPHome-Regeln.

---

### Phase 5: Upstream — Eaton-Protokoll PR

**Rationale:** Zweite thematisch separate Upstream-PR. Folgt Phase 4, Abhängigkeit auf Code-Ebene testen.

**Delivers:**
- Ein fokussierter Commit/PR: Eaton/MGE Vendor `0x0463` Protokoll
- Falls abhängig von Phase 4: Abhängigkeit dokumentieren; Basis-Branch ggf. auf `upstream/build-fixes` statt `main`
- Aufrufer-Checkliste für Änderungen an geteiltem Code durchgehen
- Abgleich gegen offene Upstream-PRs (vor dem Öffnen)
- PR unter menschlicher Identität

---

### Phase 6: Weg für neue USVs — Methodendoku

**Rationale:** Abschluss-Phase. Vollständig unabhängig von Phasen 3–5, aber erst freigeben nachdem Phasen 1–3 beendet sind.

**Delivers:**
- Werkzeuge generalisiert: `collect-hid-rdesc.sh`, `parse-hid-rdesc.py`, `hid_coverage.py` ohne Hart-Eaton-Codierung
- Methodendoku mit Vorbedingungs-Checkliste, Schritte mit expliziten Versuchsobergrenzen, strukturiertes Abschlussformat
- Explizites Verbot des Absturzpfads (`GET_DESCRIPTOR(0x22)`), mit Absturzhistorie
- Beispiel-Ausgabe aus anonymisiertem Material
- Regressionslauf gegen einen zweiten, nicht-Eaton-Deskriptor

**Approval gate:** Methodendoku an einer zweiten Person verifiziert, Werkzeuge gegen nicht-Eaton-Deskriptor ohne Fehler.

---

### Phase Ordering Rationale

1. **Fähigkeit 1 (Entkopplung) muss Phase 1 sein** — einzige technische Voraussetzung für das zentrale Deliverable.

2. **Beobachtbarkeit (Phase 2) muss vor dem 14-Tage-Lauf stehen** — ohne Entities ist der Nachweis unlesbar.

3. **Der 14-Tage-Lauf selbst (Phase 3) ist das Herzstück** — alles vorher ist Vorbereitung, alles nachher folgt daraus.

4. **Upstream-PRs (Phasen 4–5) können parallel zum Lauf laufen** — berühren nicht den produktiven Checkout.

5. **Methodendoku (Phase 6) ist letzte** — verweist auf den dann stabilen Stand.

---

### Research Flags

**Phasen mit hohem Forschungsbedarf während der Planung:**

- **Phase 1:** Detailliertes Code-Audit der USB-Host-Task-Grenzen (Pitfall A1). ASSERTION_LEVEL klären, `get_string_descriptor()`-Bug validieren (A2).

- **Phase 2:** HA Recorder-Konfiguration *am echten Gerät* prüfen (Pitfall A0 ist kritisch). RTC-Snapshot-Persistenz über Neustart verifizieren.

**Phasen mit etabliertem Muster:**

- **Phase 3:** Dauerlauf ist operativ, keine Design-Probleme. Pattern ist etabliert.

- **Phasen 4–5:** Git Workflow branchenweit Standard. Upstream-PR-Status muss kurz vor Öffnen aktuell sein.

- **Phase 6:** Doku-Struktur ist aus Agent-Runbook-Best-Practice etabliert (MEDIUM confidence).

---

## Confidence Assessment

| Area | Confidence | Notes |
|------|------------|-------|
| **Stack** | MEDIUM-HIGH | Keine neuen Abhängigkeiten; alle Komponenten gegen Quellcode und offizielle Doku verifiziert. Bullshit/esphome-components Konventionen aus Repo selbst abgeleitet. Unsicherheit: Status offener PRs kann sich ändern. |
| **Features** | MEDIUM | Active-Requirements sind explizit; Diagnose-Entity-Pattern ist HA-Standard. RTC-Snapshot-Persistenz noch praktisch zu verifizieren. |
| **Architecture** | HIGH | Alle drei Fähigkeiten gegen tatsächlichen Code-Stand (90e972b) verifiziert. Zwei-Repos-Workflow aus Git-Historie gewonnen. Einzige Unsicherheit: Race-Conditions (A1) erfordern detailliertes Audit. |
| **Pitfalls** | MEDIUM-HIGH | Critical Pitfalls aus Projekt-eigenem CONCERNS.md/PROJECT.md (HIGH, belegt). ESP-IDF-Verhalten gegen offizielle Doku (HIGH). Agent-Runbooks aus Community-Konsens (MEDIUM). |

**Gesamt-Konfidenz: MEDIUM-HIGH**

Das Projekt hat einen ausdokumentierten Code-Stand, belegt mit Messergebnissen und operativen Befunden. Hauptunsicherheiten sind Rausch-Fehler (Race-Conditions, Timing-Fenster in Langzeitläufen), nicht architektonische Unklarheiten.

### Gaps to Address

1. **USB-Host-Task-API-Audit (A1):** Alle Aufrufer auflisten und verifizieren — nicht nur den bereits gefixten Pfad.

2. **`get_string_descriptor()` Zwilling-Bug (A2):** Gleiche Klasse wie bereits gefixter `get_report_descriptor()`-Bug, muss vor 14-Tage-Lauf gefixt sein.

3. **RTC-Snapshot-Persistenz:** Praktische Verifizierung mit Testabsturz steht aus.

4. **HA Recorder-Konfiguration:** Muss am echten Gerät geprüft werden, nicht angenommen.

5. **Upstream-PR-Status:** Unmittelbar vor Phasen 4–5 aktuell abfragen.

---

## Sources

### Primary (HIGH confidence)

- Projektcode (esphome-components, 90e972b, `fix/hid-robustheit`) — direkte Inspektion
- Projektdokumentation (PROJECT.md, CONCERNS.md, docs/hid-robustheit.md)
- ESP-IDF API-Referenz (v5.5.x) — Espressif offizielle Doku
- ESPHome Documentation (esphome.io)
- Home Assistant Developer Docs
- Zielrepo `bullshit/esphome-components` CONTRIBUTING.md

### Secondary (MEDIUM confidence)

- Community-Beiträge zu ESP32-Stability (Issues, Blogs, Foren)
- NUT Upstream-Dokumentation
- ESPHome Ecosystem-Konventionen (mehrere Community-Quellen)

---

*Research Summary completed: 2026-08-23*  
*Ready for Roadmap: yes*
