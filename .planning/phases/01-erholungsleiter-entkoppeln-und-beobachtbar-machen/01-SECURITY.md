---
phase: "01"
slug: "erholungsleiter-entkoppeln-und-beobachtbar-machen"
status: verified
# threats_open = count of OPEN threats at or above workflow.security_block_on severity (the blocking gate)
threats_open: 0
asvs_level: 1
created: "2026-09-16"
---

# Phase 01 — Security

> Sicherheitsvertrag der Phase: Bedrohungsregister, akzeptierte Risiken, Prüfverlauf.
> Register aus den `<threat_model>`-Blöcken von 01-01..01-04-PLAN.md (zur Planzeit verfasst),
> ASVS Level 1, blockierend ab `high`. Prüftiefe: Quelltext-grep gegen Hauptrepo und
> `esphome-components/` am Stand 2026-09-16, dazu die drei Phasen-Testskripte.

---

## Trust Boundaries

| Boundary | Description | Data Crossing |
|----------|-------------|---------------|
| USV → Firmware (USB-HID) | Unvertraute Reportdaten, u. a. Low-Battery-Zustand, der die Neustart-Sperre steuert | HID-Reports, sicherheitsrelevant für Verfügbarkeit |
| Konfiguration → Firmware | `stage4_auto_reboot` entscheidet, ob sich das Gerät selbst neu starten darf | YAML-Schalter |
| Quelltext → Firmware-Abbild | Compile-Zeit-Guard bestimmt, welcher Erholungspfad existiert | Präprozessor-Define |
| Erholungsbuchführung → HA-Entity | Laufzeitzustand verlässt das Gerät über die native API und wird dauerhaft aufgezeichnet | Diagnosewerte, feste Marken |
| Python-Typtabelle → Codegenerierung | Vorgabewerte aus `SENSOR_TYPES` erreichen die erzeugte `main.cpp` | Codegen-Parameter |
| Loop-Task ↔ usb_client_task | `recovery_[]` wird im Loop-Task geschrieben und gelesen | Zähler |
| Firmware → Home Assistant / Weboberfläche (Digest-Auth) | Alle Diagnosewerte über native API und `web_server` | Speicher-, Zeit-, Reset-Kennzahlen |
| Konfiguration → Entity-Registry von HA | Umbenannte/entfernte Entities reißen Historienlücken | Entity-Namen |
| Arbeitsplatz → produktives Gerät (OTA) | `upload.sh` ist der einzige Weg auf die produktive Bridge | Firmware-Abbild |
| Git-Checkout → Firmware-Abbild | Commit-SHA ist die einzige Aussage über den gebauten Codestand | SHA |
| Firmware → Prüfskript (Rückweg) | Entscheidet, ob ein stiller Rollback auffällt | Bauzeit, Komponenten-SHA |

---

## Threat Register

| Threat ID | Category | Component | Severity | Disposition | Mitigation | Status |
|-----------|----------|-----------|----------|-------------|------------|--------|
| T-01-01 | Denial of Service | `maybe_start_reboot()`, Auslöser `by_stage2_exhausted` | high | mitigate | `ups_hid.cpp:1066-1101`: Auslöser läuft durch `recovery_stage_due(RecoveryStage::REBOOT)` (:1094), LB-Sperre und `reboot_budget_allows()` (:923); `tests/recovery_entkopplung_test.sh` Prüfung „maybe_start_reboot() enthält … reboot_budget_allows" ok. Feldbeleg der 3-je-24-h-Grenze: `docs/hid-robustheit/ausfall-2026-08-29-bericht.md` § 6 | closed |
| T-01-02 | Elevation of Privilege | Konfigurationsschlüssel `stage4_auto_reboot` | medium | mitigate | `__init__.py:185` `cv.Optional(CONF_STAGE4_AUTO_REBOOT, default=False)`; `nut-ups-hid.yaml` setzt ihn nicht; nur `eaton-ellipse-eco.yaml:109` schaltet bewusst ein | closed |
| T-01-03 | Tampering | Stufe-3-Pfad wird versehentlich gebaut | medium | mitigate | Guard ohne Config-Key besteht weiter (`ups_hid.h:137`, Test: kein Konfigurationsschlüssel ok). Default steht seit 260829-d71 V5 **bewusst** auf 1 (Stufe 3 für ihre Stackwirkung scharf, Feldwirkung belegt in `ausfall-2026-09-02-bericht.md` § 4) — „versehentlich" trifft nicht mehr zu. Folge: `tests/recovery_entkopplung_test.sh` (Guard-auf-0-Prüfung) und `tests/diagnose_entities_test.sh` Prüfung 7 sind veraltet und rot; in 260908-r7f-SUMMARY als vorbestehende Abweichung vermerkt | closed |
| T-01-04 | Repudiation | Grund und Stufe des letzten Neustarts gehen verloren | medium | mitigate | `build_recovery_evidence()` (`ups_hid.cpp:975`, Aufruf :1179 vor dem Neustart), `publish_recovery_state()` nach Boot (:83); UAT Test 3 am Gerät bestanden | closed |
| T-01-05 | Information Disclosure | Neue Log- und Beweistexte | low | accept | Feste Zeichenketten aus dem Quelltext, keine Zugangsdaten | closed |
| T-01-06 | Information Disclosure | `text_sensor` „Letzter Erholungsgrund" | high | mitigate | Veröffentlicht wird nur `recovery_failure_reason_token(last_failure_reason_)` (`ups_hid.cpp:2356`, `constants_ups.h:214`) — constexpr-Abbildung eines Enums auf feste Marken, kein Pfad für Laufzeitdaten | closed |
| T-01-07 | Tampering | Neue `SENSOR_TYPES`-Einträge | high | mitigate | `sensor.py:270` ruft `validate_type_defaults(...)` beim Laden der Plattform; Compile-Läufe der Phase 02 (OTA 2026-08-29) haben `to_code()` durchlaufen | closed |
| T-01-08 | Denial of Service | Neuer Getter/Publish-Zweig im Loop-Task | medium | mitigate | Konstantzeitige Feldlesevorgänge in `publish_diagnostics()`; Feld: Watchdog blieb am 2026-08-29 ruhig (Loop Time ~2605 ms < 5 s) | closed |
| T-01-09 | Repudiation | Fehlergrund wird zu früh überschrieben | medium | mitigate | `recovery_reset()` (`ups_hid.cpp:1656ff.`) leert `last_failure_reason_` nicht. Hinweis: `ausfall-2026-09-02-bericht.md` § 6.1 belegt, dass `BLOCKED_INFLIGHT` den Grund gar nicht erst setzt — Beobachtungslücke, keine Überschreibung; vom Anwender in UAT Test 6 bewusst nicht als Gap gewertet | closed |
| T-01-10 | Repudiation | Falsch klassifizierte Diagnose-Entity | high | mitigate | `tests/diagnose_entities_test.sh` Prüfungen 1-5 und 8 ok (Klassifizierung, `state_class`, timestamp); nur Prüfung 7 rot wegen T-01-03-Hinweis, nicht wegen Fehlklassifizierung | closed |
| T-01-11 | Tampering | Entfernte oder umbenannte Bestandsentity | high | mitigate | Prüfung 6 ok (`seconds_since_last_read` genau einmal); `free_heap_internal` (`eaton-ellipse-eco.yaml:293`) und `usb_recovery_cycles` (:307) vorhanden, mit Begründungskommentar | closed |
| T-01-12 | Information Disclosure | Neue `debug:`-Entities und template-Sensor | medium | mitigate | Nur Speicher-, Zeit-, Reset-Kennzahlen; Lambda liest `sntp_time` und `millis_since_last_read()`; `web_server` hinter Digest-Auth | closed |
| T-01-13 | Denial of Service | `debug:`-Kadenz und template-`update_interval` | medium | mitigate | template-Sensor `update_interval: 10s`, reine Feldlesevorgänge ohne USB-Zugriff | closed |
| T-01-14 | Spoofing | Zeitstempel ohne gültige Zeitquelle | medium | mitigate | `eaton-ellipse-eco.yaml:267-273`: `return {}` bei ungültiger SNTP-Zeit und bei `UINT32_MAX` (nie gelesen); UAT Test 10 bestanden | closed |
| T-01-15 | Tampering | Flash eines nicht nachvollziehbaren Codestands | high | mitigate | `upload.sh:127-137`: `*-dirty`, `unknown` und leere SHA → `exit 6` vor dem Upload; `tests/provenienz_test.sh` Exitcode 0 | closed |
| T-01-16 | Spoofing | Nachweis behauptet einen nicht belegten Codestand | high | mitigate | Zwei Merkmale (Bauzeit + Komponenten-SHA); SHA-Beleg seit a9f2223 über Entity `Komponenten-SHA` (`upload.sh:58-75`) statt Boot-Logzeile; Exitcode 4 unentschieden / 5 Alarm (`upload.sh:32-33`); UAT Test 11 am Gerät mit Exitcode 0 | closed |
| T-01-17 | Repudiation | Substitution kommt nicht an, Firmware trägt `unknown` | high | mitigate | `build.sh:100-112` übergibt `-s component_sha` strukturell; Entity meldete am Gerät `f54bb6535670` == Build-SHA (UAT Test 12) | closed |
| T-01-18 | Information Disclosure | Boot-Logzeile und Entity mit SHA | low | accept | Nur Commit-Kennung, kein Pfad/Benutzer/Zugangsdatum | closed |
| T-01-19 | Denial of Service | Klon ohne Kind-Repo bricht den Build | medium | mitigate | `tools/component-sha.sh:59-60` gibt `unknown` mit Exitcode 0 aus; `build.sh:100` übergibt Substitution nur bei `component_sha` in der Ziel-YAML | closed |
| T-01-SC | Tampering | npm/pip/cargo installs | low | accept | Keine Paketinstallation in Phase 01; alles aus gepinntem `ghcr.io/esphome/esphome:2026.8.0` | closed |

*Status: open · closed · open — below high threshold (non-blocking)*
*Severity: critical > high > medium > low — only open threats at or above workflow.security_block_on count toward threats_open*
*Disposition: mitigate (implementation required) · accept (documented risk) · transfer (third-party)*

---

## Accepted Risks Log

| Risk ID | Threat Ref | Rationale | Accepted By | Date |
|---------|------------|-----------|-------------|------|
| AR-01-01 | T-01-05 | Auslöser- und Beweistexte sind feste Quelltext-Zeichenketten ohne Zugangsdaten | Plan 01-01 (zur Planzeit) | 2026-08-23 |
| AR-01-02 | T-01-18 | Nur die Commit-Kennung wird ausgegeben; Boot-Log ist ohnehin über seriell und API zugänglich | Plan 01-04 (zur Planzeit) | 2026-08-23 |
| AR-01-03 | T-01-SC | Keine Paketinstallation in dieser Phase | Plan 01-01..01-04 (zur Planzeit) | 2026-08-23 |

---

## Security Audit Trail

| Audit Date | Threats Total | Closed | Open | Run By |
|------------|---------------|--------|------|--------|
| 2026-09-16 | 20 | 20 | 0 | /gsd-secure-phase 01 (L1 grep-Tiefe, Kurzschluss ohne Auditor: Register zur Planzeit verfasst, ASVS 1) |

**Nebenbefund (kein Sicherheitsthema, nicht blockierend):** `tests/recovery_entkopplung_test.sh`
und `tests/diagnose_entities_test.sh` enden mit Exitcode 1, weil sie noch den Stand „Stufe 3
nicht gebaut" festnageln. Seit 260829-d71 V5 ist Stufe 3 bewusst scharf. Die Tests brauchen
eine Nachführung, der Code nicht.

---

## Sign-Off

- [x] All threats have a disposition (mitigate / accept / transfer)
- [x] Accepted risks documented in Accepted Risks Log
- [x] `threats_open: 0` confirmed
- [x] `status: verified` set in frontmatter

**Approval:** verified 2026-09-16
