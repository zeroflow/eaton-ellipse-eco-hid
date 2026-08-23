# Phase 1: Erholungsleiter entkoppeln und beobachtbar machen - Research

**Researched:** 2026-08-23
**Domain:** ESP32-S3 / ESP-IDF 5.5.5 USB-Host-HID-Bridge als ESPHome 2026.8.0 External Component; Home-Assistant-Diagnose-Entities; Build-/Upload-Provenienz
**Confidence:** HIGH (Recovery-Leiter, NVS-Muster, build.sh/upload.sh: direkte Codeinspektion; ESPHome-/ESP-IDF-API-Verhalten: offizielle Doku via Context7/WebFetch; Reset-Ursachen-Feinheiten: MEDIUM, siehe Abschnitt Sources)

<user_constraints>
## User Constraints (from CONTEXT.md)

### Locked Decisions

**Stufe 3 stilllegen (RECOV-03)**
- **D-01:** Stufe-3-Code bleibt im Repo, hinter einem **Compile-Zeit-Guard**, per Default nicht gebaut. Kein YAML-Schlüssel darf sie scharf schalten. Reversibel (Präprozessor-Bedingung).
- **D-02:** `usb_recovery_` gated heute genau zwei Stellen (`ups_hid.cpp:625` Stufe 3, `:922` Stufe 4). Die Entkopplung trennt diese Bedingungen; der YAML-Schlüssel `usb_recovery` verliert seine Doppelbedeutung und wird neu benannt bzw. ersetzt. Kostet Reversibilität — der Name steht in Produktiv-YAML und `dump_config()`.
- **D-03:** `dump_config()` und Doku weisen aus: Stufe 3 ist auf dieser Hardware **hardwarebedingt untauglich** (Messung M1: VBUS konstant 4,8 V) — „nicht baubar, weil wirkungslos", nicht „deaktiviert".

**Auslöser und Tempo der Stufe 4 (RECOV-01, RECOV-02, RECOV-05)**
- **D-04:** Neuer Auslöser `by_stage2_exhausted`: Ist Stufe 2 erschöpft (2 Anläufe je `RECOVERY_POLICY[REOPEN_DEVICE]`), darf Stufe 4 **sofort** anlaufen (~3–4 min statt 30). `RebootBudget` im NVS (2 je Ausfall, 3 je 24 h) verhindert die Neustartschleife.
- **D-05:** Der bestehende 30-Minuten-Zeitauslöser (`by_age`) bleibt daneben bestehen (fängt den Fall, dass Stufe 2 gar nicht anläuft).
- **D-06:** `by_stage3`, `by_stuck`, `by_stage3_done` verlieren mit dem Guard ihre Grundlage und sind **mit stillzulegen**, nicht stehenzulassen.
- **D-07:** **Neustart-Sperre nur bei Low-Battery, nicht bei reinem Batteriebetrieb.** Heutiger Code (`maybe_start_reboot()`, Sperre 1) bleibt inhaltlich unverändert.
  **⚠ Abweichung von REQUIREMENTS.md:** RECOV-05 verlangt wörtlich Sperre bei „Batterie **oder** Low-Battery". CONTEXT.md ist maßgeblich; der Anforderungstext ist beim Phasenübergang zu korrigieren.
- **D-08:** Die Altersprüfung (nicht der blanke Statuswert) bleibt maßgeblich für die LB-Sperre — bereits im Code, nicht anfassen.

**Diagnose-Entities (DIAG-01..07)**
- **D-09:** Reset-Grund, freier Heap, Fragmentierung, Schleifenlaufzeit kommen über ESPHomes eingebaute `debug:`-Komponente als **reines YAML**, kein eigener C++-Code im Kind-Repo.
- **D-10:** Fehlerzähler je Stufe (DIAG-01) aus `RecoveryState::total_attempts` (monoton), nicht `attempts` (wird zurückgesetzt).
- **D-11:** Letzter Fehlergrund (DIAG-02) als `text_sensor` mit kurzem, stabilem Enum, gespeist aus den Gründen in `abandon_recovery_stage()`. Der bestehende `last_recovery`-Sensor mit Freitext bleibt zusätzlich bestehen.
- **D-12:** DIAG-03 (Zeitpunkt letzter erfolgreicher Read) verlangt `device_class: timestamp`. Der bestehende `seconds_since_last_read` darf **nicht ersatzlos verschwinden** (Reversibilität teuer — Lücke in HA-Historie).
- **D-13:** Alle neuen Entities: `entity_category: diagnostic` plus passende `state_class`/`device_class` (DIAG-06).
- **D-14:** DIAG-07 (Grenzen der Aussagekraft) als Abschnitt in `docs/hid-robustheit.md`, kein neues Dokument.

**Provenienz (PROV-01..03)**
- **D-15:** Kette: `build.sh` ermittelt SHA per `git -C esphome-components rev-parse` → Substitution in den Build → `upload.sh` vergleicht sie nach dem Flashen neben `build_time_str` → `text_sensor` in HA. Abweichung ist Fehler mit eigenem Exitcode.
- **D-16:** **Schmutziger Checkout: bauen ja, flashen nein.** `-dirty`-Suffix an der SHA; `build.sh` läuft durch, `upload.sh` verweigert den Flash.
- **D-17:** `upload.sh` behält seine Exitcode-Systematik (0/1/2/3/4); neue Fehlerfälle bekommen eigene Codes.

### Claude's Discretion
- Genaue Entity-Namen, IDs, Anzeigenamen
- Compile-Zeit-Guard: ESPHome-Config-Flag oder reines `#define`
- Zuschnitt und Reihenfolge der Pläne innerhalb der Phase
- Ablageort der DIAG-02-Enum-Werte (`constants_ups.h` oder eigener Header)
- Technischer Weg der SHA-Übergabe in den Build (Substitution, Build-Flag, generierte Header-Datei)

**Leitlinie:** Was ins Kind-Repo geht, wird potenziell Upstream-PR-Material (Phase 3) — zurückhaltend anfassen. Was verlustfrei als YAML im Eltern-Repo lösbar ist, gehört dorthin.

### Deferred Ideas (OUT OF SCOPE)
- Blocker A1 (USB-Host-Client-API-Audit über mehrere Tasks) und A2 (`ASSERTION_LEVEL` klären, `get_string_descriptor()`-Zwilling-Bug fixen) — in `STATE.md` als „vor dem Rollout" geführt, aber keiner Phase als Anforderung zugeordnet. **Nicht Teil dieser Phase.** Vor Phase 2 zu entscheiden.
- Wortlaut-Korrektur RECOV-05 in REQUIREMENTS.md — Phasenübergang, nicht diese Phase.
- DIAG-08 (RTC-noinit-Crash-Schnappschuss) — v2.
- PR-07 (Erholungsleiter als Upstream-PR) — v2, Vorbedingung SOAK-03.
- A0 (HA-Recorder-Aufbewahrung ≥14 Tage) — gehört zu Phase 2 (SOAK-01).
- Stufe 3 auf anderer Hardware — der Guard erhält den Pfad, in diesem Meilenstein passiert nichts damit.
- Kein Anfassen des Geräts in dieser Phase (das ist Phase 2). Kein Deckungsabgleich, keine Upstream-PRs, keine Auswertung der Beobachtungsfrist.
</user_constraints>

<phase_requirements>
## Phase Requirements

| ID | Beschreibung | Research Support |
|----|-------------|------------------|
| RECOV-01 | Stufe 4 erreichbar ohne Stufe-3-Schalter | Abschnitt „Architecture Patterns / Recovery-Leiter entkoppeln" — exakte Codestellen, Guard-Design, Aufrufkette in `update()` |
| RECOV-02 | Stufe 4 über eigenen, von Stufe 3 unabhängigen Auslöser | `by_stage2_exhausted`-Design mit Codebeleg der Zeitrechnung (~3–4 min, gegen `RECOVERY_POLICY`/`constants_ups.h` gegengerechnet) |
| RECOV-03 | Stufe 3 gekennzeichnet + nicht versehentlich scharfschaltbar | Compile-Guard-Pattern, Vergleich `#define` vs. `cg.add_define`, Auswirkung auf `dump_config()`-Text |
| RECOV-04 | Stufe/Ergebnis überlebt Neustart | Bestehender NVS-Mechanismus (`RebootBudget`, `build_recovery_evidence()`, `publish_recovery_state()`) bereits vorhanden — Änderungsbedarf nur am Inhalt der Auslöser-Zeichenkette |
| RECOV-05 | Ratenbegrenzt, LB-Sperre | Bestehende Budget-/LB-Sperrlogik verifiziert; Abweichung von REQUIREMENTS.md dokumentiert (siehe D-07) |
| DIAG-01 | Fehlerzähler je Stufe | `RecoveryState::total_attempts`-Quelle, neue Sensor-Typen, Validator-Pflicht (`validate_type_defaults()`) |
| DIAG-02 | Letzter Fehlergrund als Enum-text_sensor | `abandon_recovery_stage()` als Quelle, TEXT_SENSOR_TYPES-Erweiterung, HA-Statistik-Grenzen von text_sensor |
| DIAG-03 | Timestamp letzter erfolgreicher Read | `device_class: timestamp`-Mechanik verifiziert (numerischer Epoch-Sensor **oder** ISO-8601-text_sensor), Template-Sensor-Lösung ohne Kind-Repo-Änderung |
| DIAG-04 | Reset-Grund unterscheidet Watchdog/Panik von `safe_reboot()` | `esp_reset_reason()`-Enum vollständig, ESP-IDF-Doku zu TWDT/IWDT-Interaktion |
| DIAG-05 | Heap/Fragmentierung/Schleifenlaufzeit | `debug:`-Komponente, exakte YAML-Felder (`free`, `block`, `min_free`, `fragmentation`, `loop_time`) |
| DIAG-06 | Korrekte `entity_category`/`device_class`/`state_class` | Schema-Vererbung über `sensor_schema()`/`text_sensor_schema()` bestätigt, kein Python-Zusatzaufwand für Standardattribute |
| DIAG-07 | Grenzen der Aussagekraft dokumentiert | Konkrete, belegte Lücken: TWDT/IWDT-Verwechslung, stiller Rollback unsichtbar für `esp_reset_reason()` |
| PROV-01 | Build bindet Komponenten-SHA ein | `-s/--substitution`-Flag-Mechanik, Positionsproblem in `build.sh` identifiziert |
| PROV-02 | `upload.sh` prüft SHA neben `build_time_str` | Bestehendes Banner-Vergleichsmuster als Vorlage, `logger.log`-Boot-Aktion als Transportweg |
| PROV-03 | SHA als HA-Entity | Template-`text_sensor` mit Substitution — kein Kind-Repo-Code nötig |
</phase_requirements>

## Summary

Phase 1 baut überwiegend **keine neue Maschinerie** — sie schaltet Vorhandenes frei, benennt es korrekt und macht es sichtbar. Die Recovery-Leiter (Stufen 0/1/2/4, Stufe 3 vollständig implementiert aber M1-widerlegt) steht bereits in `esphome-components/components/ups_hid/ups_hid.cpp`; NVS-Persistenz für das Reboot-Budget steht bereits; die Diagnose-Entity-Muster (`entity_category: diagnostic`, `state_class`) stehen bereits für sechs Werte. Was fehlt, ist an drei Stellen präzise umrissen: (1) `usb_recovery_` entkoppeln, (2) sechs neue bzw. veränderte Diagnose-Entities korrekt klassifizieren, (3) eine SHA-Kette von `git rev-parse` bis zur HA-Entity ziehen.

Die Recherche fand zwei Stellen, an denen die naheliegende Annahme falsch ist und die deshalb den Plan am ehesten kosten würden, wenn sie übersehen werden:

**Erstens:** Die ESPHome-CLI-Option `-s/--substitution KEY VALUE`, mit der `build.sh` die Komponenten-SHA in den Build tragen soll, ist ein **globales** Flag und muss laut offizieller CLI-Syntax (`esphome [OPTIONS] <COMMAND> <CONFIGURATION>`) **vor** dem Subcommand stehen. `build.sh` hängt zusätzliche Argumente heute aber **hinter** `$cmd $yaml` an (`docker run ... "$IMAGE" "$cmd" "$yaml" "$@"`). Ein naiver Patch, der die SHA einfach an `"$@"` anhängt, würde vom ESPHome-CLI-Parser stillschweigend falsch interpretiert oder verworfen. `build.sh` braucht eine strukturelle Änderung der Argumentreihenfolge, kein Anhängen.

**Zweitens:** `SimulatedTransport` (bereits im Kind-Repo, `transport_simulation.h/.cpp`) täuscht keinen Erfolg für Stufe 2/3 vor — `request_device_reopen()` und `request_port_power_cycle()` geben beide hartcodiert `false` zurück, mit einem Kommentar, der genau das begründet („kein vorgetäuschter Erfolg"). Die Recovery-Leiter ist damit **nicht** über die vorhandene Simulation gerätefern behaviorial testbar; jede echte Verifikation von RECOV-01/02 jenseits von Compile-Erfolg und Quelltext-Grep bleibt Phase 2 vorbehalten. Das ist keine Lücke, die diese Phase schließen muss (Pitfall A7 aus den Vorrecherchen benennt das bereits als strukturelles Risiko über die ganze Roadmap hinweg) — aber jede Planannahme "wir testen das am Rechner durch" wäre falsch.

**Primärempfehlung:** Alle drei Stränge (Entkopplung, Diagnose, Provenienz) sind größtenteils **YAML- und Wiring-Arbeit im Eltern-Repo plus ein eng begrenzter, gut lokalisierter C++-Eingriff im Kind-Repo** (zwei Aufrufstellen für den Guard, ein neuer Auslöser, ein neues Enum-Feld, drei neue Getter). Für DIAG-03 und alle drei PROV-Punkte lässt sich sogar **komplett ohne Kind-Repo-Änderung** auskommen (Template-Sensoren + `debug:` + `logger.log` im Eltern-Repo) — das passt zur CONTEXT.md-Leitlinie, das Kind-Repo zurückhaltend anzufassen.

## Architectural Responsibility Map

| Capability | Primary Tier | Secondary Tier | Rationale |
|------------|-------------|----------------|-----------|
| Recovery-Stufen-Zustandsmaschine (0/1/2/4, Guard für 3) | Firmware / Kind-Repo (`ups_hid.cpp/.h`) | — | Zeitkritische Zustandsführung über mehrere FreeRTOS-Tasks hinweg, gehört zwingend in den C++-Kern |
| Reboot-Budget-Persistenz (NVS) | Firmware / Kind-Repo | ESP-IDF NVS (Flash) | Muss den Neustart überleben, der den RAM löscht — ausschließlich über `ESPPreferences`/NVS lösbar |
| Diagnose-Sensor-**Definition** (Typen, Enum-Werte) | Firmware / Kind-Repo (`sensor.py`, `text_sensor.py`, `constants_ups.h`) | — | Nur dort, wo der Wert wirklich entsteht (Fehlerzähler je Stufe, Enum-Fehlergrund) |
| Diagnose-Sensor-**Wiring** (welche Entity, welcher Name, `entity_category`) | Eltern-Repo YAML (`eaton-ellipse-eco.yaml`) | — | Reine Konfiguration, kein Code |
| Reset-Grund, Heap, Fragmentierung, Loop-Zeit | Eltern-Repo YAML (`debug:`-Komponente) | ESP-IDF (`esp_reset_reason()`, Heap-Caps-API) | ESPHome-Core deckt das bereits vollständig ab — kein Kind-Repo-Code nötig (D-09) |
| Timestamp „letzter erfolgreicher Read" | Eltern-Repo YAML (Template-`sensor`) | Firmware (liest `millis_since_last_read()`, bereits public) | Öffentlicher Getter existiert bereits; die ISO-Zeitrechnung braucht nur `time:` + Lambda, kein neuer C++-Code |
| Komponenten-SHA-Ermittlung | Build-Tooling (`build.sh`, Bash + `git`) | — | SHA ist ein Build-Zeit-Fakt des Kind-Repo-Checkouts, keine Firmware-Logik |
| Komponenten-SHA-**Transport** in die Firmware | Eltern-Repo YAML (ESPHome-Substitution) | Firmware (`logger.log`-Boot-Aktion, Template-`text_sensor`) | Substitution ist ein YAML-Textersetzungsmechanismus, kein C++ nötig |
| SHA-Abgleich nach dem Flash | Build-Tooling (`upload.sh`) | — | Gleiche Rolle wie der bestehende `build_time_str`-Vergleich |

## Standard Stack

Für diese Phase werden **keine neuen externen Pakete** installiert. Alle benötigten Fähigkeiten stecken bereits in ESPHome 2026.8.0 (Core-Komponente `debug:`, Substitutionsmechanik, `template`-Sensor-Plattformen) bzw. ESP-IDF 5.5.5 (`esp_reset_reason()`, `heap_caps_*`), die beide bereits gepinnt sind (`build.sh: ESPHOME_VERSION=2026.8.0`).

### Core (bereits vorhanden, keine Neuinstallation)
| Komponente | Version | Zweck | Beleg |
|---|---|---|---|
| ESPHome `debug:`-Komponente | Core-Bestandteil von 2026.8.0 | Reset-Grund, Heap (`free`/`block`/`min_free`/`fragmentation`), Loop-Zeit | [CITED: esphome.io/components/debug — via Context7 `/esphome/esphome.io`] |
| ESPHome `sensor: platform: template` | Core-Bestandteil | DIAG-03-Timestamp, PROV-03-SHA-Anzeige ohne Kind-Repo-Code | [CITED: esphome.io/components/sensor — Basis-Schema, siehe Belege unten] |
| ESPHome CLI `-s/--substitution` | Core-CLI-Feature | SHA-Injektion in `build.sh` | [CITED: esphome.io/guides/cli — Flag-Syntax und Positionsregel bestätigt] |
| ESP-IDF `esp_reset_reason()` | Teil von ESP-IDF 5.5.5 | Reset-Ursache (DIAG-04) | [CITED: docs.espressif.com/.../release-v5.5/esp32s3/.../misc_system_api.html] |
| `global_preferences->make_preference<T>()` (ESPHome Preferences/NVS) | bereits im Kind-Repo genutzt (`RebootBudget`) | RECOV-04-Persistenz — **kein neuer Code nötig**, nur Inhalt anpassen | [VERIFIED: `ups_hid.cpp:1119-1180`, Codeinspektion] |

**Installation:** keine — reine YAML-Erweiterung im Eltern-Repo plus ~5 eng lokalisierte C++-Änderungen im bereits vorhandenen `ups_hid`-Kind-Repo.

### Alternativen erwogen
| Statt | Könnte man | Tradeoff |
|---|---|---|
| `debug:`-Komponente (D-09) | Eigener C++-Code für Reset-Grund/Heap im Kind-Repo | Mehr Code im Repo, das später an Upstream geht; ESPHome deckt es bereits vollständig und wartungsfrei ab — klar zu verwerfen |
| Template-`sensor` für DIAG-03/PROV-03 | Neuer `sensor_type`/`text_sensor_type` im Kind-Repo | Beides funktioniert; Template-Lösung braucht keinen Kind-Repo-Commit und ist damit reversibler — Empfehlung, kein Zwang |
| `#define`-Guard für Stufe 3 (D-01) | `cg.add_define()` aus einem Python-Konstanten-Flag heraus | Beides erfüllt „kein YAML-Schlüssel"; `#define` ist die einfachere, in einer Datei sichtbare Lösung (Empfehlung), `cg.add_define` folgt eher dem `USE_*`-Konventionsstil des restlichen Kind-Repos |

## Package Legitimacy Audit

**Nicht anwendbar.** Diese Phase installiert keine neuen npm-/pip-/cargo-Pakete oder sonstigen Fremdabhängigkeiten. Alle verwendeten Bausteine (`debug:`, `template`-Sensor, `-s`-CLI-Flag, `esp_reset_reason()`) sind Bestandteil der bereits im Projekt gepinnten ESPHome-2026.8.0-/ESP-IDF-5.5.5-Distribution und werden über den vorhandenen `build.sh`-Docker-Wrapper bezogen (`ghcr.io/esphome/esphome:2026.8.0` — bereits im Einsatz, kein neues Image).

## Architecture Patterns

### System Architecture Diagram — Recovery-Leiter nach der Entkopplung

```
                                   update() — Loop-Task, 10s-Zyklus
                                             │
                              ┌──────────────┴──────────────┐
                              │ Laeuft schon eine Stufe?     │
                              │ (recovery_stage_ != NONE)    │
                              └──────────────┬──────────────┘
                                             │ nein
             ┌───────────────────────────────┼───────────────────────────────┐
             ▼                               ▼                               ▼
  maybe_start_protocol_       maybe_start_device_reopen()      maybe_start_reboot()
  redetect()  [Stufe 1]       [Stufe 2]                        [Stufe 4]
  Auslöser: Alter/Stufe1-      Auslöser: Alter/Stufe1-           Auslöser (NEU):
  erschöpft                    erschöpft                        - by_stage2_exhausted (NEU, D-04)
             │                               │                  - by_age (30 min, unveraendert)
             ▼                               ▼                  Sperren: LB-Alterspruefung (D-07/D-08),
       (acht Scheiben,                 (usb_client_task,        RebootBudget im NVS
        Loop-Task)                      90s Cooldown, 2 Anlaeufe)          │
                                               │                            ▼
                        ┌──────────────────────┘                 RebootBudget-Schreibversuch
                        │ 2 Anlaeufe ohne Erfolg                  (persist_reboot_budget, NVS)
                        │ = recovery_[2].attempts                          │
                        │   >= max_attempts  ─────────────────────────────►│ Erfolg
                        │   (== by_stage2_exhausted)                       ▼
                        │                                        App.safe_reboot()
                        ▼                                        (geordneter Shutdown,
      ┌─────────────────────────────────────┐                    ESP_RST_SW beim
      │ #if UPS_HID_ENABLE_PORT_POWER_CYCLE  │  ── AUS (Default) ► naechsten Boot)
      │ maybe_start_port_power_cycle()       │
      │ [Stufe 3 — auf dieser HW M1-         │  Guard EIN (andere HW mit
      │  widerlegt, Root-Port nicht          │  schaltbarem VBUS): Stufe 3
      │  stromlos schaltbar]                 │  laeuft wie bisher, kann bei
      │ #endif                               │  Fehlschlag reboot_requested_
      └─────────────────────────────────────┘  setzen -> zusaetzlicher
                                                 by_stage3-Pfad (heute
                                                 vorhanden, bleibt hinter
                                                 demselben Guard)

  Nach jedem erfolgreichen Read: recovery_reset() setzt attempts (nicht total_attempts)
  zurueck — total_attempts speist die neuen DIAG-01-Zaehler und ueberlebt jeden
  Einzelausfall.
```

### Recommended Project Structure (nur betroffene Dateien)
```
esphome-components/components/ups_hid/
├── ups_hid.h              # RecoveryStage/-Policy/-State unveraendert; neuer Guard-Define,
│                           # neue Getter fuer DIAG-01/02, ggf. usb_recovery_ -> Umbenennung
├── ups_hid.cpp             # maybe_start_reboot(): by_stage2_exhausted statt by_stage3/
│                           # by_stuck/by_stage3_done; maybe_start_port_power_cycle() +
│                           # PORT_POWER_CYCLE-Poll-Zweig in update() hinter Guard;
│                           # abandon_recovery_stage(): Enum-Fehlergrund setzen
├── constants_ups.h         # ggf. neuer enum class RecoveryFailureReason (DIAG-02) hier
│                           # oder in einem eigenen Header (Claude's Discretion)
├── sensor.py                # neue SENSOR_TYPES: Fehlerzaehler je Stufe (DIAG-01)
├── text_sensor.py           # neuer TEXT_SENSOR_TYPES-Eintrag: last_recovery_reason (DIAG-02)
└── __init__.py               # falls Guard ueber cg.add_define statt reinem #define

eaton-ellipse-eco.yaml      # debug:-Block (D-09), neue sensor/text_sensor-Eintraege,
                             # Template-sensor fuer DIAG-03 + PROV-03, ups_hid:-Block:
                             # umbenannter Schalter, aktualisierter Kommentar

build.sh                    # SHA-Ermittlung + Argumentreihenfolge-Fix fuer -s
upload.sh                   # SHA-Vergleich neben build_time_str, neue Exitcodes
docs/hid-robustheit.md      # neuer Abschnitt DIAG-07
```

### Pattern 1: Compile-Zeit-Guard für Stufe 3 (RECOV-01, RECOV-03)

**Was:** Der Root-Port-Zyklus-Code (Stufe 3) bleibt vollständig im Repo, wird aber nur gebaut, wenn ein C-Preprozessor-Symbol gesetzt ist. Ohne YAML-Schlüssel, ohne Laufzeit-Zweig.

**Wann verwenden:** Wenn eine Fähigkeit auf der Zielhardware nachweislich (nicht vermutet) wirkungslos ist, aber für andere Hardware-Varianten erhaltenswert bleibt.

**Beispiel (empfohlene, einfachste Variante — reines `#define`):**
```cpp
// ups_hid.h, nahe der RecoveryStage-Deklaration
//
// Kompilierzeit-Schalter fuer Erholungsstufe 3 (Root-Port stromlos schalten).
// Default AUS: Messung M1 hat bewiesen, dass der USB-Root-Port auf der
// Zielhardware (Waveshare ESP32-S3-ETH) nicht stromlos schaltbar ist -- VBUS
// bleibt laut Messung konstant bei 4,8 V (docs/hid-robustheit/pruefung-v3-
// portpower.md). Die Stufe ist auf dieser Hardware nicht "deaktiviert",
// sondern nicht baubar, weil wirkungslos (D-03).
//
// Fuer eine kuenftige Platine mit schaltbarem VBUS: diese eine Zeile auf 1
// setzen. Kein YAML-Schluessel dafuer -- ein Laufzeit-Schalter mit Default
// false erfuellt "kann nicht versehentlich scharf geschaltet werden" nur dem
// Buchstaben nach, ein nicht gebauter Pfad hart (D-01).
#ifndef UPS_HID_ENABLE_PORT_POWER_CYCLE
#define UPS_HID_ENABLE_PORT_POWER_CYCLE 0
#endif
```
Aufrufstellen in `ups_hid.cpp` entsprechend wrappen:
```cpp
// In update(), Ersatz fuer den bisherigen PORT_POWER_CYCLE-Poll-Zweig:
#if UPS_HID_ENABLE_PORT_POWER_CYCLE
  if (recovery_stage_ == RecoveryStage::PORT_POWER_CYCLE) {
    // ... bestehende Logik unveraendert ...
  }
#endif

  maybe_start_protocol_redetect();
  maybe_start_device_reopen();
#if UPS_HID_ENABLE_PORT_POWER_CYCLE
  maybe_start_port_power_cycle();
#endif
  maybe_start_reboot();
```
`maybe_start_port_power_cycle()` selbst (Definition, nicht nur Aufruf) ebenfalls in `#if UPS_HID_ENABLE_PORT_POWER_CYCLE` einschliessen, damit kein toter Code kompiliert wird, der einen leeren Frueh-Return hat (das waere nur die weichere Variante, die D-01 ausdruecklich verwirft).

**Wichtig fuer `dump_config()` (D-03):** Der bestehende Kommentar an `set_usb_recovery()` ("Stufe 3 ... Standard ist aus, und das ist keine Vorsicht auf Verdacht") beschreibt einen Zustand, der nach der Entkopplung nicht mehr stimmt — er muss mit der Aenderung mitgezogen werden (explizit in CONTEXT.md unter "Established Patterns" verlangt). `dump_config()` sollte im `#if`-Zweig einen Satz wie "Stufe 3 (Root-Port-Zyklus): auf dieser Hardware nicht gebaut, M1 widerlegt" ausgeben.

### Pattern 2: Unabhängiger Stufe-4-Auslöser `by_stage2_exhausted` (RECOV-02)

**Was:** Ein neuer boolescher Auslöser in `maybe_start_reboot()`, der direkt an die Buchführung von Stufe 2 anknüpft, ohne über Stufe 3 zu laufen.

**Zeitrechnung (gegen `constants_ups.h` verifiziert):** Stufe 2 startet nach `STAGE2_TRIGGER_INTERVALS = 9` Intervallen (bei `update_interval: 10s` = 90 s). `RECOVERY_POLICY[REOPEN_DEVICE] = {cooldown_ms: 90000, max_attempts: 2, ...}`. Der erste Anlauf startet bei ~90 s; scheitert er, sperrt `recovery_stage_due()` für `cooldown_ms` (90 s, da `attempts(1) < max_attempts(2)`), der zweite Anlauf also bei ~180 s. Nach dessen Scheitern gilt `attempts(2) >= max_attempts(2)` → `by_stage2_exhausted` wird wahr. Das deckt sich exakt mit D-04s Angabe „~3–4 Minuten" [VERIFIED: Codeinspektion `constants_ups.h:60-65`, `ups_hid.h` `RECOVERY_POLICY`, `ups_hid.cpp` `recovery_stage_due()`].

**Beispiel:**
```cpp
// In maybe_start_reboot(), Ersatz fuer den bisherigen Block "Ausloeser 1/3/4"
// (by_stage3, by_stuck, by_stage3_done) -- diese drei sind mit dem Guard aus
// Pattern 1 gemeinsam stillzulegen (D-06), nicht als toter Code stehenzulassen.

// Ausloeser (NEU, D-04): Stufe 2 hat ihre Anlaeufe verbraucht -- Stufe 3 wird
// auf dieser Hardware nie laufen, also darf Stufe 4 direkt aus Stufe 2s
// Erschoepfung heraus anlaufen, ohne auf einen nie stattfindenden
// Stufe-3-Anlauf zu warten.
const uint8_t stage2 = static_cast<uint8_t>(RecoveryStage::REOPEN_DEVICE);
const bool by_stage2_exhausted =
    recovery_[stage2].attempts >= RECOVERY_POLICY[stage2].max_attempts;

// Ausloeser 2 (unveraendert, D-05): 30 min ohne erfolgreichen Lesezyklus --
// faengt den Fall ab, dass Stufe 2 aus irgendeinem Grund gar nicht erst
// anlaeuft (z.B. Transport meldet durchgehend getrennt).
const uint32_t age_ms = millis_since_last_read();
const uint32_t ohne_read_ms = (age_ms == UINT32_MAX) ? millis() : age_ms;
const bool by_age = cycles_since_read_ >= recovery::STAGE4_TRIGGER_INTERVALS &&
                    ohne_read_ms >= recovery::STAGE4_TRIGGER_MS;

if (!by_stage2_exhausted && !by_age) {
  return;
}
// ... restliche Sperr- und Budget-Logik (Sperre 1 LB, Sperre 2 Budget,
// persist_reboot_budget(), App.safe_reboot()) bleibt strukturell unveraendert.
```
`reboot_requested_`/`reboot_request_reason_` (bisher der Weg, wie Stufe 3 Stufe 4 "beauftragt") bleiben **nur** innerhalb des `#if UPS_HID_ENABLE_PORT_POWER_CYCLE`-Zweigs relevant — auf dieser Hardware bleibt `reboot_requested_` für immer `false`, weil `maybe_start_port_power_cycle()` gar nicht existiert.

### Pattern 3: `debug:`-Komponente für DIAG-04/05 (reines YAML)

**Was:** ESPHomes eingebaute Diagnose-Komponente, deckt Reset-Grund, Heap-Kennzahlen und Loop-Zeit ab.

**Beispiel** [CITED: esphome.io/components/debug via Context7 `/esphome/esphome.io`]:
```yaml
debug:
  update_interval: 60s     # eigene Kadenz, unabhaengig von ups_hid: update_interval

text_sensor:
  - platform: debug
    reset_reason:
      name: "Reset Reason"
      entity_category: diagnostic   # nicht automatisch gesetzt -- explizit noetig,
                                      # siehe Pitfall unten

sensor:
  - platform: debug
    free:
      name: "Heap Free"
      entity_category: diagnostic
    block:            # A6-relevant: groesster zusammenhaengender freier Block --
      name: "Heap Max Block"   # deckt Fragmentierung ab, die "freier Heap" allein verdeckt
      entity_category: diagnostic
    min_free:         # historisches Minimum seit Boot -- Hochwassermarke
      name: "Heap Min Free"
      entity_category: diagnostic
    fragmentation:
      name: "Heap Fragmentation"
      entity_category: diagnostic
      unit_of_measurement: "%"
    loop_time:
      name: "Loop Time"
      entity_category: diagnostic
      unit_of_measurement: "ms"
```
Alle Felder sind auf ESP32/ESP32-S3 mit ESP-IDF verfuegbar (`min_free`, `fragmentation` seit ESPHome 2026.2.0, deutlich vor der hier gepinnten 2026.8.0) [CITED: esphome.io changelog 2026.2.0 via Context7].

### Pattern 4: DIAG-03-Timestamp ohne Kind-Repo-Änderung

**Was:** `device_class: timestamp` funktioniert in ESPHome sowohl auf `text_sensor` (ISO-8601-String, "nur timestamp/date" laut Doku, HA ≥2024.3) als auch — bereits demonstriert am eingebauten `sensor: platform: uptime, type: timestamp` — auf einem **numerischen** `sensor` mit Unix-Epoch-Wert, den die ESPHome-HA-Integration automatisch in ein `datetime`-Objekt uebersetzt [CITED: esphome.io/components/text_sensor (device_class-Einschraenkung), esphome.io/components/sensor/uptime (Timestamp-Variante des eingebauten Musters)]. Damit lässt sich der Zeitpunkt aus dem bereits **public** `millis_since_last_read()`-Getter berechnen, ganz ohne Kind-Repo-Änderung:

```yaml
time:
  - platform: sntp
    id: sntp_time     # bereits vorhanden fuer ups_status_led

sensor:
  - platform: template
    name: "Letzter erfolgreicher Lesezyklus"
    device_class: timestamp
    entity_category: diagnostic
    update_interval: 10s
    lambda: |-
      if (!id(sntp_time).now().is_valid()) {
        return {};                          // SNTP noch nicht synchron
      }
      uint32_t age_ms = id(ups_monitor)->millis_since_last_read();
      if (age_ms == UINT32_MAX) {
        return {};                          // noch nie erfolgreich gelesen
      }
      return (float) (id(sntp_time).now().timestamp - age_ms / 1000);
```
**Wichtig:** `seconds_since_last_read` bleibt zusätzlich bestehen (D-12) — beide Entities haben unterschiedliche Aussagekraft: die eine ist die "gerade Rampe" für den Blick auf einen einzelnen Ausfall, die andere ist der absolute Zeitpunkt, den HA für Lückenerkennung (`device_class: timestamp`) selbst auswertet.

### Pattern 5: Provenienz-Kette (PROV-01..03)

**Was:** SHA von `git rev-parse` bis zur HA-Entity, ohne Kind-Repo-Code.

**Kritischer Befund zur Argumentreihenfolge** [VERIFIED: esphome.io/guides/cli via WebFetch — Syntax `esphome [OPTIONS] <COMMAND> <CONFIGURATION>`]: `-s|--substitution KEY VALUE` ist ein **globales** Flag und muss **vor** dem Subcommand stehen (`esphome -s component_sha abc123 compile eaton-ellipse-eco.yaml`), nicht danach. `build.sh` baut den Docker-Aufruf heute als:
```bash
docker run "${docker_args[@]}" "$IMAGE" "$cmd" ${yaml:+"$yaml"} "$@"
```
Ein Anhängen von `-s component_sha "$sha"` an `"$@"` landete **hinter** `$yaml` — falsche Position, vom ESPHome-Parser nicht als globale Option erkannt. `build.sh` braucht eine strukturelle Änderung:
```bash
# Vor dem docker run, nur fuer compile/upload/run und nur wenn esphome-components/
# ein Git-Checkout ist (fresh clone ohne das Kind-Repo darf nicht hart brechen):
sub_args=()
if [[ "$cmd" =~ ^(compile|upload|run)$ ]] && [[ -d "${PROJECT_DIR}/esphome-components/.git" ]]; then
  sha="$(git -C "${PROJECT_DIR}/esphome-components" rev-parse --short=12 HEAD)"
  if ! git -C "${PROJECT_DIR}/esphome-components" diff --quiet HEAD 2>/dev/null || \
     ! git -C "${PROJECT_DIR}/esphome-components" diff --cached --quiet HEAD 2>/dev/null; then
    sha="${sha}-dirty"
  fi
  sub_args=( -s component_sha "$sha" )
fi
...
docker run "${docker_args[@]}" "$IMAGE" "${sub_args[@]}" "$cmd" ${yaml:+"$yaml"} "$@"
```
Substitution mit Default in `eaton-ellipse-eco.yaml`, damit `esphome config` auch ohne `-s` gueltig bleibt:
```yaml
substitutions:
  component_sha: "unknown"   # von build.sh per -s ueberschrieben
```
**Transport in den Boot-Log (fuer `upload.sh`s Vergleich, analog zum bestehenden `build_time_str`/Banner-Muster)** [VERIFIED: esphome.io/components/logger + esphome.io/components/esphome (`on_boot`) via Context7]:
```yaml
esphome:
  # ...
  on_boot:
    priority: 600
    then:
      - logger.log: "Component SHA: ${component_sha}"

text_sensor:
  - platform: template
    name: "Component SHA"
    entity_category: diagnostic
    lambda: |-
      return {"${component_sha}"};
```
`upload.sh` erweitert den bestehenden Banner-Vergleich um dieselbe Grep-Logik wie für `build_time` — Vorlage ist der vorhandene Block ab `banner="$(grep -a -m1 'compiled on' "$boot_log")"`. Ein `-dirty`-Suffix in der SHA sollte `upload.sh` **vor** dem Bauen abfangen (D-16: bauen ja, flashen nein) — am saubersten als eigene Prüfung direkt nach dem Kompilieren, per `grep -a 'Component SHA:' "$compile_log"` oder erneutem `git status --porcelain` in `upload.sh` selbst, mit eigenem Exitcode (D-17: neue Fehlerfälle, nicht bestehende Codes umdeuten — Vorschlag: Exitcode 5, da 0–4 bereits belegt sind).

## Don't Hand-Roll

| Problem | Nicht selbst bauen | Stattdessen | Warum |
|---|---|---|---|
| Reset-Grund/Heap/Fragmentierung/Loop-Zeit erfassen | Eigener C++-Code im Kind-Repo, der `esp_reset_reason()`/`heap_caps_*` selbst aufruft und published | ESPHomes `debug:`-Komponente (Pattern 3) | Vollständig abgedeckt, wartungsfrei, kein zusätzlicher Code im Repo, das an Upstream geht (D-09) |
| ISO-8601/Timestamp-Formatierung | Eigene `strftime`-Logik im Kind-Repo | Template-`sensor` mit `device_class: timestamp` + numerischem Epoch (Pattern 4) | Die HA-seitige Umwandlung geschieht bereits automatisch für diesen device_class; eigene Formatierung wäre eine Fehlerquelle ohne Mehrwert |
| Größter freier Heap-Block / Fragmentierungsverlauf | Eigene `heap_caps_get_largest_free_block()`-Aufrufe | `debug:` → `block`/`min_free` (deckt Pitfall A6 aus den Vorrecherchen bereits ab) | Bereits Bestandteil derselben Komponente wie der Reset-Grund — ein zusätzlicher YAML-Block, kein zweiter Mechanismus |
| Git-SHA-Ermittlung mit Dirty-Erkennung | Eigenes Python-/Node-Tool | `git rev-parse --short` + `git diff --quiet` in Bash (Pattern 5) | Standardwerkzeug, bereits im Projekt an anderer Stelle (`build.sh`) etabliert, keine neue Abhängigkeit |
| Type-Default-Validierung für neue Sensor-Typen | Eigene Ad-hoc-Prüfung | Bestehendes `validate_type_defaults()`-Selbsttest-Muster aus `sensor.py`/`__init__.py` wiederverwenden | Genau dafür gebaut — ein neuer Sensor-Typ, der `state_class`/`device_class` falsch (roh statt validiert) setzt, brach den Build zuvor bereits einmal unbemerkt (siehe ARBEITSSTAND.md, `accuracy_decimals`-Befund) |

**Kerneinsicht:** In dieser Phase ist die grösste Falle nicht fehlender Code, sondern **zusätzlicher** Code, wo ESPHome-Core-Komponenten und bereits bestehende Getter/Muster ausreichen. Jede vermiedene Zeile im Kind-Repo ist eine Zeile, die Phase 3 (Upstream-Rückgabe) nicht rechtfertigen muss.

## Runtime State Inventory

> Diese Phase benennt einen produktiven YAML-Konfigurationsschlüssel um (`usb_recovery` → neuer Name, D-02). Trigger für diese Inventur.

| Kategorie | Gefundene Elemente | Aktion nötig |
|---|---|---|
| Gespeicherte Daten (Datenbanken/Datastores) | **Keine.** Der NVS-Preference-Key heißt `"ups_hid_reboot_budget"` (`fnv1_hash()`-Hash), nicht `usb_recovery` — unabhängiger Bezeichner, von der Umbenennung nicht betroffen [VERIFIED: `ups_hid.cpp:1120`] | Keine |
| Live-Service-Konfiguration außerhalb Git (HA-UI, Dashboards etc.) | **Keine gefunden.** `usb_recovery` ist ein reiner ESPHome-YAML-Schlüssel, keine HA-Entity trägt diesen Namen — die HA-Entity-IDs leiten sich von `name:`-Feldern der einzelnen Sensor-Plattform-Einträge ab ("USB Recovery Cycles" etc.), nicht vom Komponenten-Konfigurationsschlüssel | Keine — Umbenennung erzeugt **keine** HA-Entity-Registry-Churn |
| OS-registrierte Zustände (Task Scheduler, pm2, launchd, systemd) | Nicht zutreffend — ESP32-Firmware, kein Host-Betriebssystem-Prozess | Keine |
| Secrets/Env-Vars | **Keine.** `usb_recovery` ist kein `!secret`-referenzierter Schlüssel, kein Eintrag in `secrets.yaml.example` | Keine |
| Build-Artefakte / installierte Pakete | `usb_recovery: false` steht **nur** in `eaton-ellipse-eco.yaml:87`. Zusätzlich referenziert in **Dokumentation** (nicht Laufzeitzustand): `docs/hid-robustheit.md:606,768`, `docs/offene-punkte.md:54`, `docs/superpowers/plans/2026-08-23-hid-robustheit-umsetzung.md` (mehrfach), `.planning/research/*.md`, `.planning/PROJECT.md:66,129` [VERIFIED: `grep -rn usb_recovery`] | Code-Edit an genau einer YAML-Zeile plus `dump_config()`-Text plus Kommentare in `ups_hid.h/.cpp`; Dokumentation ist Nice-to-have-Nachzug, kein Blocker für die Umbenennung selbst |

**Fazit:** Die Umbenennung ist funktional risikoarm — sie betrifft ausschließlich eine YAML-Zeile, den zugehörigen Python-Config-Key (`CONF_USB_RECOVERY` in `esphome-components/components/ups_hid/__init__.py:21`) und Kommentartext, keine persistente oder extern registrierte Zustandsgröße. Der einzige „teure" Aspekt aus D-02 (Reversibilität) ist rein sozial/dokumentarisch: eine spätere zweite Umbenennung würde erneut alle diese Stellen anfassen müssen.

## Common Pitfalls

### Pitfall 1: `-s/--substitution` an falscher Position in `build.sh`
**Was schiefgeht:** SHA-Substitution wird nicht angewendet, still und ohne Fehlermeldung (ESPHome nimmt das unerkannte Extra-Argument möglicherweise als ungültiges Positional-Argument nach der Config-Datei und bricht mit einem Nutzungsfehler ab, oder — je nach Parser-Verhalten — ignoriert es lautlos).
**Warum:** `build.sh` hängt heute alle Zusatzargumente ans Ende an (`"$cmd" "$yaml" "$@"`), das CLI verlangt sie aber vor `$cmd`.
**Vermeidung:** Siehe Pattern 5 — Substitutionsargumente separat vor `$cmd` einfügen, mit einem einfachen manuellen Testlauf (`./build.sh config eaton-ellipse-eco.yaml` mit und ohne gesetzter SHA vergleichen, Ausgabe der aufgelösten Substitution prüfen) vor dem ersten echten `compile`.
**Warnzeichen:** `esphome config` zeigt `component_sha: unknown` statt der erwarteten Git-SHA, obwohl `build.sh` sie eigentlich gesetzt haben sollte.

### Pitfall 2: `entity_category`/`unit_of_measurement` bei `debug:`-Sensoren werden für „automatisch" gehalten
**Was schiefgeht:** Die `debug:`-Komponente selbst setzt laut Dokumentation **kein** `entity_category: diagnostic` und keine Einheiten automatisch — das gehört, wie bei jedem anderen ESPHome-Sensor auch, explizit in die YAML-Instanz. Wird das übersehen, tauchen Reset-Grund/Heap/Loop-Zeit im normalen HA-Dashboard zwischen den USV-Messwerten auf, nicht als Diagnose-Entities.
**Warum:** Der Doku-Auszug listet die Felder ohne `entity_category`-Beispiel in der Kurzfassung; leicht zu übersehen, wenn man die Konfigurationsvariablen-Tabelle nicht vollständig liest.
**Vermeidung:** Jede `debug:`-Sensor-Instanz explizit mit `entity_category: diagnostic` versehen — wie in Pattern 3 gezeigt, konsistent mit dem bereits etablierten Muster der bestehenden `ups_hid`-Diagnose-Entities.
**Warnzeichen:** Nach dem ersten Flash tauchen „Reset Reason"/„Heap Free" im HA-Standarddashboard statt unter „Diagnose" auf.

### Pitfall 3: `text_sensor` unterstützt nur `device_class: timestamp`/`date`, keine anderen Klassen
**Was schiefgeht:** Ein Versuch, DIAG-02 (Fehlergrund-Enum) mit `device_class` zu versehen (z. B. in der Annahme, HA kenne dafür eine passende Klasse), schlägt bei der Config-Validierung fehl oder wird stillschweigend ignoriert — `text_sensor` erlaubt laut ESPHome-Doku **nur** `timestamp` und `date` als `device_class`.
**Warum:** Die Einschränkung ist nicht offensichtlich, weil `sensor:` (numerisch) sehr viel mehr `device_class`-Werte kennt.
**Vermeidung:** DIAG-02 braucht **keinen** `device_class` — nur `entity_category: diagnostic`, das reicht für „sichtbar, aber kein Auto-Dashboard-Eintrag". Kein Versuch, hier eine HA-„enum"-Semantik nachzubilden.
**Warnzeichen:** `esphome config` meldet einen Schema-Fehler bei `device_class` auf dem neuen Enum-`text_sensor`.

### Pitfall 4: `text_sensor`-Entities landen nicht in HAs Long-Term-Statistics
**Was schiefgeht:** DIAG-02 (Fehlergrund) und DIAG-04 (Reset-Grund über `debug:`) sind beide `text_sensor`. HAs Long-Term-Statistics (die den Recorder-Purge überdauern) funktionieren nur für **numerische** Sensoren mit `state_class`. Ein `text_sensor` bleibt auf die reguläre Recorder-Historie angewiesen, die beim Standard-`purge_keep_days` (10 Tage) *vor* Ende der 14-Tage-Beobachtungsfrist gelöscht wird (Pitfall A0 aus den Vorrecherchen, `.planning/research/PITFALLS.md`).
**Warum:** DIAG-06 verlangt „korrekte" Klassifizierung — bei text_sensor-Typen ist die korrekte Klassifizierung schlicht „kein `state_class`", was aber *nicht* dasselbe Sicherheitsnetz bietet wie bei den numerischen Zählern.
**Vermeidung:** Nicht Aufgabe dieser Phase (die Recorder-Konfiguration selbst ist SOAK-01/Phase 2) — aber die Diagnose-Entity-Auswahl in dieser Phase sollte, wo immer sachlich möglich, den **numerischen** Zähler (DIAG-01, bereits `total_increasing`) als das primäre, LTS-fähige Signal behandeln und die Enum-`text_sensor` (DIAG-02) explizit als ergänzenden, aber purge-gefährdeten Kanal dokumentieren (gehört inhaltlich zu DIAG-07).
**Warnzeichen:** Keines in dieser Phase beobachtbar — wird erst in Phase 2/5 sichtbar, wenn die Historie geprüft wird.

### Pitfall 5: `SimulatedTransport` täuscht Stufen-2/3-Erfolg nicht vor — Recovery-Leiter ist nicht gerätefern testbar
**Was schiefgeht:** Ein Plan, der annimmt, `simulation_mode: true` (bereits vorhandenes Feature) liesse sich nutzen, um RECOV-01/02 ohne Hardware zu verifizieren, scheitert an der Realität des Codes: `SimulatedTransport::request_device_reopen()` und `::request_port_power_cycle()` geben beide hart `false`/`UNSUPPORTED` zurück (mit explizitem Kommentar „kein vorgetäuschter Erfolg") [VERIFIED: `transport_simulation.h:48-58`]. Die Zustandsmaschine lässt sich damit zwar kompilieren und die Sensordaten-Erzeugung testen, aber **keine** Stufen-Eskalation real durchlaufen.
**Warum:** Die Simulation wurde für UI-/Sensor-Entwicklung gebaut, nicht für Recovery-Verhalten — bewusst, laut Kommentar im Code.
**Vermeidung:** Verifikation dieser Phase auf Compile-Erfolg (`build.sh compile`), statische Quelltext-Prüfung (grep-/Struktur-Tests nach dem Muster von `tests/static_init_no_logging_test.sh`) und Code-Review gegen die in dieser Recherche dokumentierten Zeitrechnungen beschränken. Echte Verhaltensverifikation bleibt Phase 2 (Gerätedurchgang) vorbehalten — das deckt sich mit der CONTEXT.md-Vorgabe „kein Anfassen des Geräts" in dieser Phase.
**Warnzeichen:** Ein Plan-Task, der „Stufe 4 am Gerät/in Simulation auslösen und beobachten" als Erfolgskriterium für Phase 1 formuliert, überschreitet die Phasengrenze.

## Code Examples

### Neuer Getter für DIAG-01 (Fehlerzähler je Stufe)
```cpp
// ups_hid.h, public-Bereich, nahe millis_since_last_read()
//
// Fehlerzaehler je Erholungsstufe fuer DIAG-01. total_attempts statt attempts:
// attempts wird nach jedem erfolgreichen Read zurueckgesetzt (recovery_reset())
// und ist mit state_class: total_increasing unbrauchbar (D-10).
uint32_t get_recovery_total_attempts(RecoveryStage stage) const {
  const uint8_t idx = static_cast<uint8_t>(stage);
  if (idx == 0 || idx >= RECOVERY_STAGE_COUNT) {
    return 0;
  }
  return recovery_[idx].total_attempts;
}
```
Sensor-Wiring in `sensor.py` (drei neue Einträge, Muster identisch zu `usb_recovery_cycles`):
```python
"recovery_errors_stage1": {
    "state_class": STATE_CLASS_TOTAL_INCREASING,
    "accuracy_decimals": 0,
},
"recovery_errors_stage2": {
    "state_class": STATE_CLASS_TOTAL_INCREASING,
    "accuracy_decimals": 0,
},
# Stufe 3 entfaellt (D-01) -- kein Sensor-Typ dafuer auf dieser Hardware.
"recovery_errors_stage4": {
    "state_class": STATE_CLASS_TOTAL_INCREASING,
    "accuracy_decimals": 0,
},
```

### Neues Enum für DIAG-02
```cpp
// constants_ups.h (oder eigener Header -- Claude's Discretion)
enum class RecoveryFailureReason : uint8_t {
  NONE = 0,
  TRANSPORT_DISCONNECTED,      // "Transport meldet getrennt, es kommt keine Scheibe mehr"
  NO_TRANSPORT,                 // "kein Transport mehr, der den Zyklus beantworten koennte"
  TIME_BUDGET_EXCEEDED,         // "Zeitdeckel ueberschritten, die Stufe kommt nicht zum Ende"
  CLIENT_TASK_UNRESPONSIVE,     // "der usb_client_task antwortet nicht"
  // ... weitere Werte 1:1 aus den bestehenden Freitext-Gruenden in
  // abandon_recovery_stage() abgeleitet, nicht neu erfunden
};
```
`abandon_recovery_stage()` bekommt ein zusätzliches Enum-Argument (oder leitet es intern aus dem bestehenden `grund`-Parameter ab); ein neues privates Member `RecoveryFailureReason last_failure_reason_{RecoveryFailureReason::NONE};` wird dort gesetzt und über einen neuen `get_last_failure_reason_text()`-Getter als `text_sensor` publiziert.

## State of the Art

| Alter Ansatz | Aktueller Ansatz | Wann geändert | Bedeutung |
|---|---|---|---|
| `App.get_compilation_time()` / `get_compilation_time_ref()` für Build-Zeit im Firmware-Code | `constexpr App.get_build_time()` (Unix-Timestamp) + `App.get_build_time_string()` (formatierter String) | ESPHome 2026.1.0 (neue API), alte API entfernt in 2026.7.0 [CITED: developers.esphome.io/blog/2026/01/12/build-info-and-compilation_time-api-changes] | **Nicht direkt relevant für diese Phase** — das Projekt nutzt bereits die CLI-seitige `build_time_str=`-Ausgabe (Build-Log, nicht Laufzeit-API) und das Boot-Banner „compiled on ...", beide unabhängig von dieser Runtime-API-Änderung. Relevant nur, falls ein künftiger Kind-Repo-Commit `App.get_compilation_time()` direkt aufruft — dann bricht der Build gegen 2026.8.0, weil die alte API bereits entfernt ist |
| Einzelner `usb_recovery_`-Schalter für Stufe 3+4 | Entkoppelt: Compile-Guard für Stufe 3, eigener (umbenannter) Laufzeit-Schalter nur für Stufe 4 | Diese Phase | Kern des RECOV-Strangs |
| Nur aggregierte Zähler (`usb_recovery_cycles`/`_reboots`) sichtbar | Zusätzlich Zähler je Stufe (DIAG-01) | Diese Phase | Feinere Diagnose je Eskalationsstufe |
| „Freier Heap" als einzige Speicherkennzahl | Zusätzlich `block` (größter zusammenhängender Block) und `min_free` (Hochwassermarke) über `debug:` | ESPHome 2026.2.0 führte `min_free`/`fragmentation` für ESP32 ein [CITED: esphome.io changelog 2026.2.0] | Deckt Fragmentierung ab, die „freier Heap" allein verdeckt (Pitfall A6 der Vorrecherche) |

## Assumptions Log

| # | Claim | Section | Risiko bei Irrtum |
|---|---|---|---|
| A1 | `esp_reset_reason()` kann `ESP_RST_TASK_WDT` fälschlich als `ESP_RST_INT_WDT` melden, wenn der Panic-Handler selbst zu lange braucht (abgeleitet aus der offiziellen Beschreibung der Interrupt-Watchdog-Eskalationskette, nicht aus einem expliziten „diese beiden werden verwechselt"-Satz der Doku) | Common Pitfalls-Kontext / DIAG-07-Vorarbeit (nicht als eigener Pitfall-Eintrag ausformuliert, aber Grundlage für die DIAG-07-Dokuempfehlung) | Gering — betrifft nur die Formulierung von DIAG-07 in `docs/hid-robustheit.md`; falsch dokumentierte Nuance, keine Fehlfunktion |
| A2 | Ein `-s`-Argument, das ESPHome nicht vor dem Subcommand erhält, führt zu einem Parserfehler oder wird ignoriert (exaktes Fehlverhalten nicht selbst reproduziert, nur aus der CLI-Syntax-Dokumentation abgeleitet) | Pattern 5 / Pitfall 1 | Mittel — falls ESPHome das Argument tatsächlich anders behandelt als angenommen, ist nur die Fehlermeldung anders, die strukturelle Notwendigkeit der Positionsänderung bleibt aus der offiziellen Syntaxdefinition bestehen |

**Alle übrigen Kernaussagen dieser Recherche (Recovery-Ladder-Verhalten, NVS-Muster, `debug:`-Komponente, `device_class`-Einschränkungen, `-s`-Flag-Syntax selbst, `SimulatedTransport`-Verhalten) sind [VERIFIED] durch Codeinspektion oder [CITED] durch offizielle Dokumentation — kein Nutzerentscheid nötig, um sie zu bestätigen.**

## Open Questions

1. **Genauer Exitcode für den neuen PROV-02-Fehlerfall in `upload.sh`**
   - Was wir wissen: Bestehende Codes 0–4 sind belegt (D-17), neue Fehlerfälle brauchen eigene Codes.
   - Was unklar ist: Ob EIN neuer Code für „SHA-Mismatch" reicht oder ob „dirty checkout verweigert" (D-16) einen eigenen zweiten Code braucht.
   - Empfehlung: Zwei neue Codes (z. B. 5 = SHA-Mismatch nach Flash, 6 = Flash wegen dirty Checkout verweigert) — konsistent mit der bestehenden Praxis, unterschiedliche Fehlerursachen nicht in einem Code zu bündeln (vgl. bestehende Unterscheidung zwischen Code 1 „Rollback" und Code 4 „unentschieden").

2. **Ob der Compile-Guard als reines `#define` oder als `cg.add_define()` aus `__init__.py` realisiert wird**
   - Was wir wissen: Beide erfüllen D-01 hart (kein YAML-Schlüssel).
   - Was unklar ist: Ob die Konsistenz mit dem bestehenden `USE_*`-Guard-Stil des restlichen Kind-Repos (siehe CLAUDE.md-Konventionen: „Conditional includes: #ifdef USE_SENSOR") ein wichtigeres Kriterium ist als „geringstmögliche Diff-Größe".
   - Empfehlung: Reines `#define` in `ups_hid.h` (Pattern 1) — kleinster Diff, keine Python-Codegenerierungs-Änderung nötig, gleich leicht für eine künftige andere Hardware umzuschalten. Explizit als Claude's Discretion an den Planner delegiert, siehe CONTEXT.md.

## Environment Availability

| Abhängigkeit | Benötigt für | Verfügbar | Version | Fallback |
|---|---|---|---|---|
| Docker | `build.sh`-Wrapper (alle ESPHome-Aufrufe) | ✓ (in dieser Recherche-Umgebung geprüft: 29.2.1) | 29.2.1 | — |
| Git | SHA-Ermittlung (`build.sh`), Kind-Repo-Checkout | ✓ | 2.39.5 | — |
| `esphome-components/`-Checkout | Alle Kind-Repo-Änderungen, SHA-Quelle | ✓ (Git-Checkout vorhanden, Zweig `fix/hid-robustheit`) | — | Falls ein Klon `esphome-components/` fehlt: `build.sh` muss SHA-Ermittlung graceful überspringen (`component_sha: unknown`), nicht hart abbrechen — siehe Pattern 5 |
| `ghcr.io/esphome/esphome:2026.8.0` (Docker-Image) | ESPHome-CLI selbst, inkl. `debug:`-Komponente, `-s`-Flag | Wird bei Bedarf von Docker gezogen (in `build.sh` bereits als `IMAGE` referenziert) | 2026.8.0 | — |

**Fehlende Abhängigkeiten ohne Fallback:** keine.
**Fehlende Abhängigkeiten mit Fallback:** keine (Docker/Git/Checkout waren zum Recherchezeitpunkt alle vorhanden).

## Security Domain

### Anwendbare ASVS-Kategorien (Level 1)

| ASVS-Kategorie | Zutreffend | Standard-Kontrolle |
|---|---|---|
| V1 Architektur | ja | Compile-Zeit-Guard statt Laufzeit-Schalter für Stufe 3 (D-01) ist selbst eine Sicherheitskontrolle im ASVS-V1-Sinn: eine physisch wirkungslose, aber potenziell schädliche Aktion (Port-Power-Zyklus ins Leere, verbrennt Neustart-Budget) wird strukturell statt durch Konfiguration verhindert |
| V5 Eingabevalidierung | ja | Neue Sensor-/Text-Sensor-Typen (DIAG-01/02) laufen zwingend durch `validate_type_defaults()` (bestehendes Muster) — verhindert reproduktion des historischen `accuracy_decimals`-Bugs (unvalidierter roher Wert erreicht Codegenerierung) |
| V7 Fehlerbehandlung/Logging | ja | Neue Diagnose-Strings (Enum-Fehlergrund DIAG-02, SHA-Log-Zeile PROV-02) dürfen **keine** Zugangsdaten/Geheimnisse enthalten — Anschlussrisiko an den bereits dokumentierten NUT-`PASSWORD`-Logging-Befund (`.planning/codebase/CONCERNS.md`, „High: Password Logging Risk") ist strukturell gering, da diese Phase keine Passwort-Pfade berührt, aber jede neue `ESP_LOGx`/`logger.log`-Zeile ist gegen dieses bekannte Muster zu prüfen |
| V14 Konfiguration | ja | Sichere Voreinstellung: der umbenannte Stufe-4-Schalter sollte einen bewussten, dokumentierten Default tragen (nicht stillschweigend von `false` auf `true` wechseln, ohne dass das im `dump_config()`-Text und in der YAML-Kommentierung ausgewiesen ist) |
| V2/V3/V4/V6 | nein | Diese Phase führt keine neue Authentifizierung, Session-Verwaltung, Zugriffskontrolle oder Kryptographie ein — die bestehenden NUT-/API-/OTA-Auth-Mechanismen bleiben unverändert |

### Bekannte Bedrohungsmuster für diesen Stack

| Muster | STRIDE | Standard-Gegenmaßnahme |
|---|---|---|
| Geheimniswert landet unbeabsichtigt in einer neuen Diagnose-Entity oder im Boot-Log (z. B. wenn ein künftiger Fehlergrund-String rohe USB-Deskriptor-Daten oder Ähnliches enthielte) | Information Disclosure | Enum-basiert statt Freitext für DIAG-02 (bereits Locked Decision D-11) — Enum-Werte sind aus dem Code kontrolliert, keine Laufzeitdaten aus externen Quellen |
| Ein Build mit unklarer Provenienz (dirty/fremder Checkout) wird versehentlich auf das einzige Produktivgerät geflasht | Tampering / Repudiation | `upload.sh` verweigert den Flash bei `-dirty`-SHA (D-16) — das ist der Kern von PROV-01..03 selbst, kein Zusatz |
| Ein neuer YAML-Konfigurationsschlüssel (umbenannter Stufe-4-Schalter) wird mit unsicherem Default ausgeliefert (z. B. `true` ohne Kenntnisnahme) | Elevation of Privilege (im weiteren Sinn: unbeabsichtigt aktivierte automatische Neustart-Fähigkeit) | Default und Kommentartext im YAML explizit dokumentieren; `dump_config()` gibt den aktiven Zustand klar aus (bereits bestehendes Muster) |

## Sources

### Primary (HIGH confidence)
- Direkte Codeinspektion: `esphome-components/components/ups_hid/ups_hid.h`, `.cpp` (RecoveryStage/-Policy/-State, `maybe_start_reboot()`, `maybe_start_port_power_cycle()`, `abandon_recovery_stage()`, `recovery_stage_due/begin/end()`, `load_reboot_budget()`), `constants_ups.h`, `sensor.py`, `text_sensor.py`, `transport_simulation.h`
- Direkte Inspektion: `/home/claude/eaton/build.sh`, `/home/claude/eaton/upload.sh`, `/home/claude/eaton/eaton-ellipse-eco.yaml`
- `/home/claude/eaton/.planning/phases/01-.../01-CONTEXT.md`, `01-DISCUSSION-LOG.md`, `/home/claude/eaton/.planning/REQUIREMENTS.md`, `ROADMAP.md`, `STATE.md`, `PROJECT.md`
- `/home/claude/eaton/ARBEITSSTAND.md` (belegte Vorfälle: stiller Rollback, `accuracy_decimals`-Bug, statische Initialisierung/Logging)
- `/home/claude/eaton/.planning/codebase/CONCERNS.md`, `/home/claude/eaton/.planning/research/PITFALLS.md`, `SUMMARY.md` (Vorrecherchen, als Kalibrierung verwendet, nicht dupliziert)
- Context7 `/esphome/esphome.io`: `debug`-Komponente, `logger.log`-Action, `esphome: on_boot`
- WebFetch `esphome.io/guides/cli` (Syntax `-s/--substitution`, Positionsregel vor Subcommand)
- WebFetch `docs.espressif.com/.../release-v5.5/esp32s3/.../misc_system_api.html` (vollständige `esp_reset_reason_t`-Enum-Liste)
- Context7 `/websites/espressif_projects_esp-idf_en_release-v5_5_esp32s3`: TWDT/IWDT-Eskalationskette (`wdts.html`)

### Secondary (MEDIUM confidence)
- WebSearch „esphome text_sensor device_class timestamp entity_category diagnostic" (Einschränkung auf timestamp/date für text_sensor, kombiniertes Praxisbeispiel)
- WebSearch „esp_reset_reason ESP32-S3 brownout" (ESP32-S3-Brownout-Bug-Artikel productionesp32.com — bestätigt, dass `esp_reset_reason()` selbst in diesem Fall korrekt bleibt, nur der ROM-Boot-Hinweis am oberen Seriellrand nicht)
- developers.esphome.io Blogpost zur `App.get_build_time()`-API-Änderung (2026.1.0/2026.7.0) — für diese Phase nur Kontext, nicht direkt genutzt

### Tertiary (LOW confidence)
- Keine — alle in dieser Recherche verwendeten Aussagen sind entweder durch Codeinspektion verifiziert oder durch mindestens eine offizielle/autoritative Quelle belegt. Verbleibende Unsicherheiten sind im Assumptions Log ausgewiesen.

## Metadata

**Confidence breakdown:**
- Standard Stack: HIGH — keine neuen Pakete, alle Bausteine bereits gepinnt und dokumentiert
- Architecture (Recovery-Ladder-Entkopplung): HIGH — vollständige Codeinspektion der betroffenen Funktionen, Zeitrechnung gegen `constants_ups.h` gegengeprüft
- Architecture (Diagnose-Entities/Provenienz): HIGH-MEDIUM — Mechanismen durch offizielle Doku belegt; die exakte Fehlerbehandlung des ESPHome-CLI-Parsers bei falsch positionierten Argumenten (Pitfall 1) ist aus der Syntaxdefinition abgeleitet, nicht selbst reproduziert (siehe Assumptions Log A2)
- Pitfalls: HIGH — überwiegend aus direkter Codeinspektion (`SimulatedTransport`, `-s`-Flag-Position, `debug:`-Attribute) statt aus Vermutung

**Research date:** 2026-08-23
**Valid until:** 30 Tage (ESPHome-Version ist fest gepinnt auf 2026.8.0; bei einem Versions-Bump vor Phasenabschluss sind insbesondere die `-s`-Flag-Syntax und die `debug:`-Feldliste erneut zu prüfen)
