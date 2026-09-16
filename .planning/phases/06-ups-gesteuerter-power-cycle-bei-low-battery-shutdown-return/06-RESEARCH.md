# Phase 6: UPS-gesteuerter Power-Cycle bei Low Battery (shutdown.return) - Research

**Researched:** 2026-09-16
**Domain:** ESP32-S3 / ESPHome C++ (`ups_hid`, `nut_server`), USB-HID Power Device Class (Eaton/MGE), NUT-Protokoll
**Confidence:** HIGH (Code- und Deskriptor-Evidenz dieser Session), MEDIUM/LOW für Geräteverhalten außerhalb des dokumentierten Vortests (F-06)

## Summary

Der Deskriptor-Abgleich dieser Session (`tools/parse-hid-rdesc.py tests/fixtures/eaton-ellipse-eco.rdesc.hex`,
gegen das echte Gerät erhoben) belegt: `UPS.PowerSummary.DelayBeforeShutdown` (Report `0x09`) und
`DelayBeforeStartup` (Report `0x0A`) sind je ein 32-Bit-Feature-Feld, `logical_min=-1`,
`logical_max=2147483647`, HID-Unit `4097` (SI-Linear, Zeit-Exponent 1) mit `Unit Exponent=0` — die
Rohwerte sind Sekunden ohne Skalierung. Damit ist F-06 (Anwendertest: 0x09=600 zählt im 10-s-Poll
sekundengenau herunter) exakt durch den Deskriptor erklärt, nicht nur beobachtet. `-1` ist im
Deskriptor selbst als gültiger Minimalwert deklariert, kein Software-Zusatz — der Cancel-Wert -1 ist
also protokollkonform, nicht nur ein Erfahrungswert aus `mge-hid.c`.

Der komplette Schreibpfad existiert bereits und ist unverändert wiederverwendbar:
`EatonProtocol::set_shutdown_delay()`/`set_start_delay()` (`protocol_eaton.cpp:1573-1651`) validieren
-1..600, prüfen `is_connected()` und schreiben über `hid_set_report()` (Feature-Report, bRequest 0x09
lt. Doku, tatsächlicher Call in `transport_esp32.cpp:479`). Was fehlt, ist ausschließlich die
Verdrahtung: ein neuer Button-Typ für `shutdown_return` (Startup-Delay zuerst, dann Shutdown-Delay)
und Cancel (-1/-1), ein Umbau der beiden Numbers weg vom direkten USV-Schreiben (D-01/D-02), die
Flankenlogik im `update()`-Zyklus (D-06/D-07/D-08) und die FSD-Kopplung im `nut_server` (D-10). Die
größte Falle ist ein Einheiten-Mismatch, nicht ein HID-Problem: `RunTimeToEmpty` (Report `0x06`,
ebenfalls Sekunden laut Deskriptor) wird in `protocol_eaton.cpp:619` durch 60 geteilt und als
`data.battery.runtime_minutes` (Minuten) abgelegt — der R8-Vergleich `Shutdown Delay (s) >=
RunTimeToEmpty` braucht `runtime_minutes * 60.0f`, sonst vergleicht der Code Sekunden mit Minuten und
die Warnung feuert nie oder immer falsch.

Der bestehende `UpsHidButton`/`button.py` kennt heute nur `beeper_action` und `test_action` — es gibt
keinen dritten Aktionstyp für UPS-Power-Kommandos; R1/R6 brauchen eine neue, saubere Erweiterung
dieses Schemas (analog zum bestehenden Muster), keinen Umbau des Restart-Buttons (der bleibt
`platform: restart`, ESP-Neustart, F-01 bestätigt). Der Merker "Countdown läuft" ist laut D-05 die
Readback von `0x09`; das ist ohne Zusatzaufwand möglich, weil `read_data()` beide Delay-Reports
bereits **jeden Poll-Zyklus** liest (`protocol_eaton.cpp:347,352`) — es muss nichts neu abgefragt
werden, nur ausgewertet. `request_delay_refresh()` ist aktuell ein No-Op-Stub
(`ups_hid.h:339`) und bleibt es; er wird für D-05 nicht gebraucht.

**Primary recommendation:** Implementiere R1/R6 als neuen `UpsHidButton`-Aktionstyp (z. B.
`power_action: shutdown_return|cancel`), der `set_start_delay()` vor `set_shutdown_delay()` bzw.
`-1`/`-1` aufruft, unter `LoopBudget::Art::EINZELAKTION`. Werte die Flanke `is_on_battery() &&
is_low_battery()` ausschließlich bei `ups_data_fresh()` im `update()`-Zyklus nach dem Lesezyklus aus
(D-06), mit dem Readback von `config.delay_shutdown != -1` als alleinigem "läuft bereits"-Merker
(D-05) — kein NVS-Flag nötig. Baue die Numbers `shutdown`/`start` auf ESP-lokale NVS-Werte um (D-01),
korrigiere den Einheiten-Mismatch für R8 (`runtime_minutes * 60.0f`), und kopple `nut_server`s FSD an
dieselbe Readback-Bedingung (D-10). Keine neuen Fremdabhängigkeiten, kein neues Repo — alles bleibt in
`esphome-components/components/ups_hid/` und `nut_server/` plus `eaton-ellipse-eco.yaml`.

<user_constraints>
## User Constraints (from CONTEXT.md)

### Locked Decisions (Auszug, verbindlich — vollständig in 06-CONTEXT.md)

- **D-01/D-02:** Shutdown Delay (Default 60 s) und Start Delay (Default 30 s) sind ESP-lokale
  HA-Numbers im NVS (`restore_value`), schreiben **nicht** in die USV. In die USV geschrieben wird
  ausschließlich durch `shutdown_return` (0x0a dann 0x09) und Cancel (-1 auf beide). Die
  bestehenden Number-Typen `shutdown`/`start` werden **in dieser Phase umgebaut** (kein
  vorgezogener Flash zur Entschärfung von F-07).
- **D-03:** Sensoren „UPS Delay Shutdown/Start" zeigen künftig den Rohwert (-1 = inaktiv, sonst
  Restsekunden). Die -1→20/30-Umrechnung entfällt. `ups.delay.*` im `nut_server` und die
  `timer_*`-Ableitung in `protocol_eaton.cpp` sind darauf abzustimmen.
- **D-04:** Shutdown Delay ≥ RunTimeToEmpty beim Trigger → nur Warnung (Log + Entity), Countdown
  wird trotzdem gesetzt.
- **D-05:** Merker „bereits ausgelöst" ist der Readback von `0x09` aus der USV (≠ -1 → Countdown
  läuft). Kein NVS-Merker. Läuft ein Countdown, wird nichts geschrieben — weder Trigger noch
  Cancel.
- **D-06:** Trigger-Bedingung `is_on_battery() AND is_low_battery()`, ausgewertet nur bei frischen
  Daten (`ups_data_fresh()`).
- **D-07 (Claude's Discretion, bewusste Abweichung von R4):** Liegt die Bedingung beim Boot bei
  frischen Daten an und ist `0x09 = -1`, wird ausgelöst. Abschaltbar per YAML
  (`trigger_on_boot`, Default `true`).
- **D-08:** Kein erneuter Trigger, solange ein Countdown läuft. Neu scharf erst, wenn die
  Bedingung (frisch) falsch **und** `0x09 = -1` ist.
- **D-09:** R2/R3/T5 unverändert: nie bei LB allein, genau ein Trigger pro Ereignis.
- **D-10/D-11:** R5 über NUT: `nut_server` setzt FSD in `ups.status`, solange `0x09 ≠ -1`. Keine
  Wartezeit — Trigger schreibt sofort `shutdown_return`.
- **D-12:** Router-/upsmon-Konfiguration ist außerhalb der Phase.
- **D-13/D-14:** R7 als Entities + Log; neue Binary-Entity „USV-Ausgang an" (Quelle: Output
  Voltage bzw. Countdown-Zustand, Researcher/Planer wählt).
- **D-15:** Cancel-Button schreibt -1 auf 0x09 und 0x0a; eigener `shutdown_return`-Button/Action
  (nicht der ESP-Restart-Button).
- **D-16..D-18:** T1/T2/T4 mit Lasten an der Wandsteckdose; nur T3/T5 in echter Topologie in
  angekündigtem Wartungsfenster. T1 zuerst. T6 eigene Checkliste (Low Threshold vor dem Test
  ablesen und festhalten).

### Claude's Discretion

- D-07 (Boot-Verhalten) — vom Anwender delegiert, als Abweichung von R4 dokumentiert.
- Name/Form der YAML-Schlüssel und Entities, Quelle für „USV-Ausgang an".

### Deferred Ideas (OUT OF SCOPE)

- Router-Hang-Watchdog (Folgephase).
- Prüfung/Anpassung der upsmon-Konfiguration des Routers.
- Outlet-Gruppen-Variante (Switch/ESP fest, Router schaltbar) — nur dokumentieren.
- Generischer `on_shutdown_return:`-Automation-Hook für andere Verbraucher.
</user_constraints>

<phase_requirements>
## Phase Requirements

| ID | Description | Research Support |
|----|-------------|------------------|
| R1 | `shutdown_return`-Action: DelayBeforeStartup vor DelayBeforeShutdown | Schreibpfad existiert (`set_start_delay()`/`set_shutdown_delay()`); fehlt nur der neue Button-Aktionstyp und die feste Reihenfolge, siehe Architecture Patterns |
| R2/R3 | Automatischer Trigger nur an steigender Flanke, genau einmal | `is_on_battery()`/`is_low_battery()`/`ups_data_fresh()` bereits vorhanden; Flankenlogik nach D-06/D-08 im `update()`-Zyklus |
| R4/D-07 | Boot-Verhalten (kein Doppel-Trigger nach ESP-Reboot im Countdown) | D-05 (Readback 0x09 als Merker) macht dies reboot-sicher ohne NVS |
| R5/D-10 | Router-Shutdown optional über NUT/FSD | `nut_server::handle_fsd()` existiert bereits als Quittungs-Stub (`nut_server.cpp:679-684`), muss FSD in `ups.status` einspeisen |
| R6 | Cancel-Button (-1 auf beide Delays) | Gleicher neuer Button-Aktionstyp wie R1, mit Werten -1/-1 |
| R7 | Logging: Trigger-Zeitpunkt, gesendete Werte, Readback, RunTimeToEmpty | Diagnose-Entity-Muster aus Phase 1 wiederverwendbar; Werte vor Abschalten publizieren (ESP stirbt mit) |
| R8 | Default Shutdown Delay 60 s; Warnung bei Delay ≥ RunTimeToEmpty | **Einheiten-Pitfall**: `runtime_minutes` ist in Minuten, Delay in Sekunden — siehe Common Pitfalls |
| T1–T6 | Gerätetests, teils Wandsteckdose, teils echte Topologie | Testreihenfolge und Sicherheitsvorkehrungen in D-16..D-18 verbindlich |

</phase_requirements>

## Architectural Responsibility Map

| Capability | Primary Tier | Secondary Tier | Rationale |
|------------|-------------|----------------|-----------|
| Countdown-Zustand (Quelle der Wahrheit) | USV (Feature-Reports 0x09/0x0a) | — | Die USV, nicht das ESP, hält den laufenden Countdown; das ESP stirbt am eigenen Ausgang mit (D-05) |
| Flankenerkennung (on_battery AND low_battery) | ESP-Firmware (`ups_hid` C++, `update()`-Zyklus) | — | Einziger Ort mit Zugriff auf `ups_data_fresh()` und den letzten Poll-Zustand |
| Schreibpfad zu USV (SET_REPORT) | ESP-Firmware (`EatonProtocol`) | — | USB-HID-Transport existiert nur dort; kein Netzwerkpfad zur USV |
| Router-Shutdown-Auslösung | `nut_server` (ESP, FSD in `ups.status`) | Router `upsmon` (liest FSD, außerhalb der Phase) | D-10: FSD ist der einzige Kanal ohne Zusatzprotokoll; Router-seitige Konfiguration bleibt unverändert |
| Beobachtbarkeit (Logging, Entities) | ESP-Firmware (HA-Diagnose-Entities) | — | Einziger Beobachtungskanal laut Projekt-Constraint; Werte müssen vor dem Abschalten publiziert sein |
| Home-Assistant-Darstellung | HA (Entity-Konsument) | — | Reine Anzeige/Bedienoberfläche, keine eigene Logik für Trigger/Cancel |

## Standard Stack

Diese Phase installiert **keine** neuen Fremdabhängigkeiten. Die gesamte Implementierung nutzt
vorhandene ESPHome-Core-Komponenten (`button`, `number`, `binary_sensor`, `sensor`) und den
projekteigenen Code in `esphome-components/components/ups_hid/` und `nut_server/`. Es gibt daher
keine Standard-Stack-Tabelle im üblichen Sinn (keine `pip install`/`npm install`-Schritte).

### Wiederverwendbare Bausteine (statt neuer Bibliotheken)

| Baustein | Ort | Zweck für diese Phase |
|----------|-----|------------------------|
| `EatonProtocol::set_shutdown_delay()`/`set_start_delay()` | `protocol_eaton.cpp:1573-1651` | Fertige SET_REPORT-Pfade für 0x09/0x0a, Bereich -1..600 |
| `UpsHidComponent::LoopBudget` (`Art::EINZELAKTION`) | `ups_hid.h:839-851` | Watchdog-Klammer für Button-/Number-Aktionen mit mehreren Transfers |
| `ups_data_fresh()`, `is_on_battery()`, `is_low_battery()` | `ups_hid.cpp:962, 2977-2986` | Bausteine für die Flankenauswertung (D-06) |
| `ESPPreferenceObject` / `RebootBudget`-Muster | `ups_hid.h:211-222, 530-533` | Vorlage für die NVS-Ablage der neuen Soll-Werte (D-01), falls über den ESPHome-`number`-eigenen `restore_value` hinaus etwas Eigenes nötig wird |
| Diagnose-Entity-Muster (Phase 1) | `eaton-ellipse-eco.yaml` diagnostic-Sensoren | Vorlage für Trigger-Zeitpunkt/Auslöser/R8-Warnung als Entity |

## Package Legitimacy Audit

**Nicht anwendbar** — diese Phase installiert keine externen Pakete (kein `npm`/`pip`/`cargo`-Ziel).
Alle Änderungen sind C++/Python innerhalb des bestehenden, bereits vendorierten
`esphome-components/`-Baums bzw. YAML im Elternrepo.

## Architecture Patterns

### System Architecture Diagram

```
HA (Button/Number/Cancel)                Wandnetz / USV-Ausgang
        |                                        ^
        | press/set                              | (nach Ablauf Shutdown Delay,
        v                                         |  bzw. Rueckkehr Netz + Start Delay)
+----------------------------+                    |
| ESP32-S3 (ups_hid Loop)    |                    |
|                            |                    |
|  update() Poll-Zyklus      |                    |
|   1. read_data()           |<---- USB-HID ------+  Eaton/MGE UPS
|      -> liest 0x01,0x06,   |    Feature-Reports  (USB Power Device Class)
|         0x08,0x09,0x0a ... |    (Control Transfer,
|   2. is_on_battery()       |     bRequest 0x09/0x0a)
|      is_low_battery()      |
|      ups_data_fresh()      |
|   3. Flankenlogik (D-06/   |
|      D-07/D-08): steigende |
|      Flanke -> Trigger     |
|                            |
|  Button "shutdown_return"  |---- set_start_delay() dann
|  (R1, neuer Aktionstyp)    |     set_shutdown_delay() ----> USV SET_REPORT 0x0a, dann 0x09
|  Button "cancel" (R6)      |---- set_shutdown_delay(-1)
|                            |     set_start_delay(-1)   ----> USV SET_REPORT 0x09=-1, 0x0a=-1
|                            |
|  Readback 0x09 (D-05,      |
|  jeden Poll bereits         |
|  gelesen) = "Countdown     |
|  laeuft" Merker            |
|                            |
|  nut_server (FSD, D-10):   |---- ups.status += "FSD" solange 0x09 != -1 ----> Router (upsmon,
|  liest denselben Merker    |                                                  liest FSD ueber NUT,
|                            |                                                  faehrt selbst herunter)
|  HA-Entities (R7): Trigger-|
|  Zeitpunkt, Ausloeser,     |
|  Countdown-Rohwerte, R8-   |
|  Warnung -- vor Abschalten |
|  publiziert                |
+----------------------------+
        |
        v
   Home Assistant (Diagnose/Recorder)
```

Der Countdown selbst läuft **in der USV**, nicht im ESP — das ESP setzt ihn nur ab (schreibt) und
liest ihn zurück (Readback), es simuliert ihn nicht. Nach Ablauf schaltet die USV ihren Ausgang
selbst; das ESP verliert dabei seine eigene Stromversorgung und kann den zweiten Teil (Start Delay
abwarten, Ausgang wieder an) nicht mehr beobachten — das übernimmt vollständig die USV-Firmware.

### Recommended Project Structure

Keine neuen Verzeichnisse. Betroffene Dateien:

```
esphome-components/components/ups_hid/
├── control_button.h/.cpp    # neuer Aktionstyp (z.B. power_action) fuer R1/R6
├── button.py                 # Schema-Erweiterung: power_action neben beeper_action/test_action
├── control_number.h/.cpp     # Umbau shutdown/start auf ESP-lokale NVS-Werte (D-01)
├── number.py                 # ggf. neue Defaults (60s/30s), restore_value
├── protocol_eaton.h/.cpp      # parse_delay_*: Rohwert statt Default-Ersatz (D-03);
│                              # R8-Vergleich mit Einheitenkorrektur
├── ups_hid.h/.cpp             # Flankenlogik im update()-Zyklus (D-06/D-07/D-08),
│                              # neue Diagnose-Entities (R7/D-13/D-14)
├── sensor.py / binary_sensor.py  # neue/angepasste Entities ("USV-Ausgang an" D-14,
│                                  # Trigger-Zeitpunkt, Ausloeser, R8-Warnung)
└── constants_ups.h            # ggf. neue YAML-Schluesselnamen (trigger_on_boot)

esphome-components/components/nut_server/
└── nut_server.cpp             # handle_fsd()-Kopplung an Countdown-Readback (D-10),
                                # ups.delay.* Konsistenz mit Rohwert-Semantik (D-03)

eaton-ellipse-eco.yaml         # neue button:/number:/sensor:/binary_sensor:-Eintraege
docs/                          # kurzer Untersuchungsbericht (ROADMAP-Erfolgskriterium 1)
tests/                         # neue *_test.sh (statische Regressionstests, Muster unten)
```

### Pattern 1: Neuer Button-Aktionstyp statt Umbau des Restart-Buttons

**What:** `UpsHidButton` bekommt einen dritten Aktionstyp (parallel zu `BUTTON_TYPE_BEEPER` /
`BUTTON_TYPE_TEST`), z. B. `BUTTON_TYPE_POWER` mit Aktionen `shutdown_return` und `cancel`.
**When to use:** Für R1 und R6. Nicht den bestehenden `platform: restart`-Button anfassen — der ist
ein ESP-Neustart (F-01), semantisch etwas anderes, und wird von Anwendern bereits so verstanden.
**Example (Muster aus `control_button.cpp`, Aktionstyp-Dispatch):**
```cpp
// Quelle (Muster): esphome-components/components/ups_hid/control_button.cpp
// (BUTTON_TYPE_BEEPER / BUTTON_TYPE_TEST bestehen bereits so; neu waere BUTTON_TYPE_POWER)
UpsHidComponent::LoopBudget budget(parent_, UpsHidComponent::LoopBudget::Art::EINZELAKTION);

if (button_type_ == BUTTON_TYPE_POWER) {
  if (power_action_ == power::ACTION_SHUTDOWN_RETURN) {
    // R1: feste Reihenfolge -- erst Start-, dann Shutdown-Delay
    bool start_ok = active_protocol->set_start_delay(configured_start_delay_seconds());
    bool shutdown_ok = start_ok && active_protocol->set_shutdown_delay(configured_shutdown_delay_seconds());
    success = start_ok && shutdown_ok;
  } else if (power_action_ == power::ACTION_CANCEL) {
    bool s1 = active_protocol->set_shutdown_delay(-1);
    bool s2 = active_protocol->set_start_delay(-1);
    success = s1 && s2;
  }
}
```
Die feste Reihenfolge (`set_start_delay()` **vor** `set_shutdown_delay()`) ist R1 wörtlich; die
Reihenfolge bei Cancel ist laut D-15 „beide auf -1", die Brief-/NUT-Referenz (`mge-hid.c`,
`load.off`) nennt keine zwingende Reihenfolge für Cancel — beide Schreibvorgänge sind unabhängig.

### Pattern 2: Flankenerkennung im update()-Zyklus (D-06/D-07/D-08)

**What:** Zustandsvariable für "letzte gesehene (frische) Bedingung" wird nach jedem `read_data()`
aktualisiert; ein Trigger feuert nur beim Übergang `false -> true` bei frischen Daten, gesperrt
solange `config.delay_shutdown != -1` (Countdown läuft, D-05/D-08).
**When to use:** Direkt im `update()`-Zyklus von `ups_hid.cpp`, nach dem bestehenden Lesezyklus
(gleiche Stelle wie die LB-Sperre für Erholungsstufe 4, `ups_hid.cpp:1128`, die dieselben
Bausteine `ups_data_fresh()`/`is_low_battery()` verwendet).
**Example (Ablaufskizze, kein Copy-Paste-Code, da die Flanken-Statusvariable neu ist):**
```cpp
// Skizze, Namen sind Vorschlaege des Planers/Researchers, keine bestehenden Bezeichner:
bool condition_now = ups_data_fresh() && is_on_battery() && is_low_battery();
bool countdown_running = ups_data_fresh() && (get_ups_data().config.delay_shutdown != -1);

if (!countdown_running) {
  if (condition_now && !last_condition_seen_fresh_) {
    // steigende Flanke -> genau ein Trigger (R2/R3/D-06)
    trigger_shutdown_return();
  }
}
if (ups_data_fresh()) {
  last_condition_seen_fresh_ = condition_now;  // nur bei frischen Daten fortschreiben (D-06)
}
```
Der Boot-Fall (D-07) ist ein Sonderfall von `!last_condition_seen_fresh_` (Initialwert `false`):
liegt die Bedingung beim ersten frischen Poll nach Boot bereits an, entsteht automatisch eine
Flanke — genau das von D-07 gewünschte Verhalten, ohne Sondercode, solange `trigger_on_boot`
(Default `true`) das nicht unterdrückt.

### Anti-Patterns to Avoid

- **Countdown im ESP simulieren (Software-Timer statt Readback):** Das ESP stirbt am eigenen
  Ausgang mit; ein ESP-seitiger Timer überlebt einen Power-Cycle nicht und wäre nach jedem
  Neustart auf 0 — genau der in D-05 ausgeschlossene Fall. Die USV-Readback (`config.delay_shutdown
  != -1`) ist der einzige Reboot-sichere Merker.
- **NVS-Flag als "bereits ausgelöst"-Merker:** Verboten durch D-05 — ein NVS-Flag könnte nach
  einem PoE-Glitch veraltet oder inkonsistent mit dem tatsächlichen USV-Zustand sein; die USV
  selbst ist die Quelle der Wahrheit.
- **Trigger bei reiner LB ohne on_battery:** R2 schließt das ausdrücklich aus — LB kann nach einem
  Neustart im Netzbetrieb noch anstehen (Statusbit war zuletzt vor Netzrückkehr gesetzt) und würde
  sonst eine Reboot-Schleife erzeugen.
- **Delay-Werte bei jedem Boot an die USV schreiben:** Verstößt gegen R4/D-05 — jeder ungefragte
  Schreibzugriff beim Start könnte einen laufenden Countdown stören. Die Numbers schreiben nach
  D-01 grundsätzlich nicht mehr direkt in die USV.
- **R8-Vergleich ohne Einheitenumrechnung:** `data.battery.runtime_minutes` ist in Minuten
  (`protocol_eaton.cpp:619`, `/ 60.0f`), die Delay-Werte sind Sekunden. Ein direkter Vergleich
  `delay_shutdown >= runtime_minutes` vergleicht Äpfel mit Birnen und würde bei jeder normalen
  Restlaufzeit (typisch mehrere Minuten) fälschlich immer "größer" anzeigen.

## Don't Hand-Roll

| Problem | Don't Build | Use Instead | Why |
|---------|-------------|-------------|-----|
| Reboot-sicherer Zustandsmerker | Eigener NVS-Flag/State-Machine für "Countdown läuft" | Readback von Report 0x09 (`config.delay_shutdown != -1`), das ohnehin jeden Poll gelesen wird | USV ist die einzige Instanz, die den Countdown wirklich kennt; ein Duplikat im ESP kann veralten oder nach Neustart falsch sein (D-05) |
| SET_REPORT-Transport | Eigener Control-Transfer-Aufruf für 0x09/0x0a | `hid_set_report()` + `EatonProtocol::set_shutdown_delay()`/`set_start_delay()` | Bereits validiert (Bereichsprüfung -1..600, Verbindungsprüfung), inkl. Fehlerpfade für INPUT-ONLY-Geräte |
| Watchdog-Absicherung für Mehrfach-Transfers | Eigenes Timeout-Handling um die zwei/drei HID-Schreibzugriffe | `UpsHidComponent::LoopBudget(Art::EINZELAKTION)` | Bestehendes Muster, das den 5-s-Task-Watchdog bereits korrekt klammert (siehe `control_button.cpp`, `control_number.cpp`) |
| FSD-Weiterleitung an den Router | Eigenes HTTP/MQTT/SSH-Kommando zum Router | NUT `ups.status` mit FSD-Flag (`nut_server.cpp:679-684`), das `upsmon` bereits interpretiert | R5/D-10: Der Router ist bereits NUT-Client; ein zweiter Kanal wäre ein zweiter Fehlerpunkt und widerspricht D-12 (keine Router-Konfiguration in dieser Phase) |
| Diagnose-Entities | Neues Entity-Schema erfinden | Muster aus Phase 1 (`entity_category`, `device_class: timestamp` für Zeitpunkte) | Konsistenz mit bestehenden Diagnose-Entities, gleiche HA-Langzeitstatistik-Fähigkeit |

**Key insight:** Fast der gesamte Tiefbau (HID-Transport, Delay-Schreibpfad, Freshness-Check,
Watchdog-Klammer, FSD-Mechanik) existiert bereits und ist in dieser Phase nur zu **verdrahten**,
nicht neu zu bauen. Das Risiko liegt nicht im Fehlen von Bausteinen, sondern im falschen
Zusammenstecken (Einheiten, Reihenfolge, Merker-Semantik).

## HID-Deskriptor-Evidenz (Erfolgskriterium 1 der Phase)

Erhoben diese Session mit `python3 tools/parse-hid-rdesc.py tests/fixtures/eaton-ellipse-eco.rdesc.hex`
(Fixture stammt vom realen Gerät, siehe Kopfzeile der Deckungstabelle: „Quelle:
tests/fixtures/eaton-ellipse-eco.rdesc.hex"). Rohausgabe der Felder `unit`/`unit_exponent` (im
Standard-Report-Format des Tools nicht sichtbar, hier per direktem Aufruf von `parse()` erzeugt):

| Usage | Report | Typ | Bits | Bit-Offset | LogMin | LogMax | Unit | Exponent |
|---|---|---|---|---|---|---|---|---|
| `UPS.PowerSummary.DelayBeforeShutdown` | `0x09` | feature | 32 | 0 | **-1** | 2147483647 | 4097 | 0 |
| `UPS.PowerSummary.DelayBeforeStartup` | `0x0A` | feature | 32 | 0 | **-1** | 2147483647 | 4097 | 0 |
| `UPS.PowerSummary.RunTimeToEmpty` | `0x06` | feature+input | 32 | 8 | 0 | 2147483647 | 4097 | 0 |

`[VERIFIED: tools/parse-hid-rdesc.py gegen tests/fixtures/eaton-ellipse-eco.rdesc.hex, diese
Session ausgeführt]` — HID-Unit `4097` = `0x1001`: Nibble 0 = System `1` (SI Linear), Nibble 3 =
Zeit-Exponent `1` → Basiseinheit Sekunden; `Unit Exponent = 0` bedeutet Multiplikator `10^0 = 1`.
**Die Rohwerte von 0x09/0x0a/0x06 sind also unskalierte Sekunden**, keine Zehntel- oder
Hundertstelsekunden. Das deckt sich exakt mit F-06 (Anwendertest: Number=600 → Sensor zählt im
10-s-Poll von 600 herunter) und mit dem Code-Kommentar
`protocol_eaton.cpp:987-989`/`1012-1014` ("Path: ... DelayBeforeShutdown, Type: Feature, ReportID:
0x09 ... NUT debug: ReportID: 0x09, Value: -1").

`logical_min = -1` ist **im Deskriptor selbst deklariert**, nicht nur eine NUT-Konvention — der
Wertebereich, den das Gerät für dieses Feld ankündigt, schließt -1 ausdrücklich als gültigen
(kleinsten) Wert ein. Der bestehende Code-Bereichscheck `seconds < -1 || seconds > 600`
(`protocol_eaton.cpp:1580-1584`, `set_start_delay` analog) ist also eine engere, aber mit dem
Deskriptor verträgliche Selbstbeschränkung der Firmware, kein Widerspruch zum Gerät.

Report `0x01` (Statusbits) stimmt bitgenau mit dem Code überein: 8 Statusbits bei Offset 0-7 (Byte
1), `Overload` 8 Bit bei Offset 8 (Byte 2), `ShutdownImminent` 8 Bit bei Offset 16 (Byte 3) — exakt
`status_byte = data[1]`, `overload = data[2] != 0`, `shutdown_imminent = data[3] != 0`
(`protocol_eaton.cpp:648-666`). `[VERIFIED: gleiche Deskriptor-Parse-Session]` — bestätigt F-10
(`low_battery_flag = BelowRemainingCapacityLimit OR ShutdownImminent`).

**Outlet-Collections (F-11, offene Frage im Auftrag):** Der Deskriptor deklariert `UPS.OutletSystem`
mit drei Outlet-Instanzen (`[1]`, `[2]`, `[3]`) über die Reports `0x02`, `0x0B`, `0x0C`, `0x0F`,
`0x11`, `0x16`, `0x19` — Felder sind `ConfigApparentPower`, `FlowID`, `OutletID`,
`PresentStatus.{Present,Switchable,SwitchOnOff}`, `ECOControl`, `OutletSystemID`. **Keine** dieser
Outlet-Usages ist ein `DelayBeforeShutdown`/`DelayBeforeStartup` — die Ellipse ECO hat laut
Deskriptor **keine eigenen Verzögerungswerte je Outlet-Gruppe**, nur den einen globalen
`PowerSummary`-Countdown (0x09/0x0a). Damit ist die im Auftrag offene Frage nach schaltbaren
Outlet-Gruppen mit eigenem Delay für dieses Gerät beantwortet: nicht vorhanden. Das steht im
Einklang mit der Nicht-Ziel-Vorgabe ("Outlet-Gruppen nur dokumentieren").

## Existing Code Paths and Gaps

| Baustein | Status | Fundstelle |
|---|---|---|
| SET_REPORT 0x09/0x0a | Fertig, unverändert nutzbar | `protocol_eaton.cpp:1573-1651` |
| Delay-Readback (Rohwert vs. Default-Ersatz) | Muss geändert werden (D-03): `parse_delay_shutdown_report()`/`parse_delay_start_report()` ersetzen `-1` aktuell durch `EATON_SHUTDOWN_DELAY_SEC=20`/`EATON_STARTUP_DELAY_SEC=30` (`constants_ups.h:259-260`) | `protocol_eaton.cpp:979-1028` |
| Button-Aktionstyp für UPS-Power-Kommandos | **Fehlt vollständig** — `button.py`/`control_button.h/.cpp` kennen nur `beeper_action`/`test_action` | `button.py`, `control_button.h` |
| Number-Typen `shutdown`/`start` schreiben direkt in USV | Muss umgebaut werden (D-01/D-02) — heute schreibt `UpsControlNumber::control()` bei jeder Änderung sofort per `set_shutdown_delay()`/`set_start_delay()` | `control_number.cpp:19-58` |
| Boot-Verhalten der Numbers | Kein Schreibzugriff beim Start (`UpsControlNumber::setup()` ist ein reines Logging-Stub) — das ist bereits R4-konform und darf so bleiben, sofern D-01 nicht ein `restore_value`-Publish einführt, das versehentlich `control()` auslöst | `control_number.cpp:12-15` |
| `request_delay_refresh()` | No-Op-Stub, für D-05 nicht nötig (Readback kommt ohnehin jeden Poll) | `ups_hid.h:339` |
| `nut_server::handle_fsd()` | Quittiert FSD-Befehle von Clients, aber setzt selbst nie FSD in `ups.status` — muss für D-10 erweitert werden | `nut_server.cpp:679-684` |
| `ups.delay.shutdown`/`ups.delay.start` im NUT-Server | Liest aktuell `config.delay_shutdown`/`delay_start` nur wenn `>= 0` — muss mit D-03 (Rohwert inkl. -1) abgestimmt werden, sonst verschwindet die Variable genau dann aus `ups.status`, wenn ein Countdown läuft | `nut_server.cpp:890-894` |
| `read_timer_data()` / `ups.timer.*`-Ableitung | Vollständig auskommentierter Code, nie aufgerufen; die Ableitung `-delay_shutdown` würde ohnehin `-20`/`-30` statt der NUT-Konvention `-1` liefern | `protocol_eaton.cpp:1508-1571` (auskommentiert), bestätigt in `docs/nut-variablen-abgleich.md:100-101,265-272` |
| `RunTimeToEmpty` → `runtime_minutes` | Bereits korrekt als volle 32-Bit-Sekunden gelesen und durch 60 geteilt — **Einheit ist Minuten**, nicht Sekunden | `protocol_eaton.cpp:590-624` |

## Common Pitfalls

### Pitfall 1: Einheiten-Mismatch bei R8 (Sekunden vs. Minuten)
**What goes wrong:** Der Vergleich "Shutdown Delay ≥ RunTimeToEmpty" wird direkt gegen
`data.battery.runtime_minutes` gerechnet, ohne Umrechnung.
**Why it happens:** `RunTimeToEmpty` kommt aus dem HID-Report in Sekunden, wird aber in
`parse_battery_runtime_report()` (`protocol_eaton.cpp:619`, `/ 60.0f`) bewusst in Minuten
umgerechnet, weil ESPHomes `runtime`-Sensor-Konvention Minuten erwartet. Der Delay-Wert bleibt in
Sekunden.
**How to avoid:** Vergleich als `shutdown_delay_seconds >= data.battery.runtime_minutes * 60.0f`
(oder analog mit gerundeten Werten fürs Logging) formulieren. Beide Werte im Log mit Einheit
ausgeben, um stille Fehlinterpretation künftig auszuschließen.
**Warning signs:** Die R8-Warnung feuert nie (weil 60 mit z. B. 45 "Minuten" verglichen nie größer
ist) oder feuert praktisch immer (weil ein winziger Minutenwert mit 60 Sekunden verglichen wird).

### Pitfall 2: Rohwert-Sensor kollidiert mit bestehendem Default-Verhalten anderswo
**What goes wrong:** D-03 macht `parse_delay_*_report()` rohwertig (-1 bleibt -1). Das ändert
gleichzeitig den Wert, den `nut_server.cpp:890-894` für `ups.delay.shutdown`/`ups.delay.start`
liefert — heute wird dort implizit derselbe (bereits Default-ersetzte) Wert genutzt.
**Why it happens:** Beide Konsumenten (Sensor und NUT-Server) lesen `data.config.delay_shutdown`
aus derselben Quelle; eine Änderung an der Parse-Semantik wirkt auf beide, ohne dass das an der
Oberfläche offensichtlich ist.
**How to avoid:** Nach der Umstellung auf Rohwerte bewusst entscheiden, ob `ups.delay.shutdown`
weiterhin nur bei `>= 0` exportiert wird (aktuelle Bedingung, `nut_server.cpp:890`) oder ob NUT-
Clients auch `-1` sehen sollen (das wäre die tatsächliche NUT-Konvention für "kein Countdown
aktiv"). Für Router/`upsmon` ist ohnehin FSD (D-10) der maßgebliche Kanal, nicht `ups.delay.*`.
**Warning signs:** `ups.status`/`ups.delay.*` zeigen nach der Umstellung plötzlich fehlende oder
unerwartete Werte in bestehenden NUT-Clients (Router, `tools/nut-vars.py`).

### Pitfall 3: `int16_t` für ein 32-Bit-HID-Feld
**What goes wrong:** `data_config.h:11-12` deklariert `delay_shutdown`/`delay_start` als
`int16_t`, obwohl der HID-Report ein volles 32-Bit-Feld ist (`logmax=2147483647`) und
`parse_delay_*_report()` einen `int32_t` aus 4 Bytes zusammensetzt und dann in dieses `int16_t`
zuweist.
**Why it happens:** Für den bislang genutzten Wertebereich (-1..600, durch die Setter selbst
begrenzt) ist das folgenlos — `int16_t` deckt bis 32767 ab. Es ist trotzdem eine stille
Typreduktion, die bei einem unerwarteten Rohwert (Geräte-Fehlverhalten, Firmware-Bug am Gerät)
falsch umlaufen würde, statt sichtbar zu clippen.
**How to avoid:** Für diese Phase reicht Kenntnisnahme; ein Umbau auf `int32_t` ist optional und
nicht Teil der R1–R8-Anforderungen, aber der Planer sollte den Rohwert vor der Anzeige nicht
zusätzlich in ein noch kleineres Feld zwingen (z. B. HA-Sensor-`state_class`), sonst wächst das
Risiko.
**Warning signs:** Countdown-Sensor zeigt einen unplausiblen negativen oder gewrapten Wert
während des laufenden Countdowns.

### Pitfall 4: Neuer Button-Aktionstyp ohne bestehendes Schema-Muster
**What goes wrong:** `button.py` erzwingt aktuell "genau eine von zwei" Aktionen
(`validate_button_config()`, `button.py:29-36`). Ein neuer dritter Aktionstyp, der einfach
daneben eingefügt wird, ohne diese Validierung zu erweitern, lässt ungültige Kombinationen
(z. B. `beeper_action` + `power_action` gleichzeitig) unbemerkt durch.
**Why it happens:** Copy-Paste-Erweiterung ohne die bestehende XOR-Validierung mitzuziehen.
**How to avoid:** Die Validierungsfunktion für alle drei Aktionstypen verallgemeinern (genau
einer von `beeper_action`/`test_action`/`power_action` muss gesetzt sein), nicht nur einen
Sonderfall für den neuen Typ ergänzen.
**Warning signs:** `esphome config`/`build.sh config` akzeptiert eine YAML mit zwei gleichzeitig
gesetzten Aktionstypen, die zur Laufzeit undefiniert priorisiert werden.

### Pitfall 5: Restart-Button mit shutdown_return verwechseln
**What goes wrong:** Der bestehende Button "Restart" (`platform: restart`, `eaton-ellipse-eco.yaml:525-526`)
löst einen ESP-Neustart aus — F-01 stellt klar, dass er **nichts** an die USV sendet. Ein neuer
`shutdown_return`-Button muss klar anders benannt und beschrieben sein, sonst verwechseln
Anwender in HA künftig ESP-Neustart mit USV-Power-Cycle.
**Why it happens:** Beide Buttons stehen im selben YAML-Block und klingen ähnlich ("Neustart"
vs. "Power-Cycle bei Netzrückkehr").
**How to avoid:** Eindeutige Namen/Icons, ggf. `entity_category` und Kommentar im YAML wie beim
bestehenden Restart-Button (der seine Begründung direkt in einem Kommentar trägt).
**Warning signs:** Support-Anfrage "Restart-Knopf hat den Ausgang nicht abgeschaltet".

### Pitfall 6 (Produktionsrisiko, aus F-07 übernommen): Number-Entities als scharfer Aus-Schalter
**What goes wrong:** Vor D-01/D-02 löste jede Änderung der HA-Number "Shutdown Delay" sofort einen
echten Countdown an der Produktiv-USV aus — ein versehentlicher Tippfehler in HA schaltet die
gesamte Produktivstrecke ab, ohne Rückweg (kein Cancel existierte).
**Why it happens:** `UpsControlNumber::control()` schrieb bislang bei jeder Änderung direkt per
`set_shutdown_delay()` in die USV (`control_number.cpp:35-37`).
**How to avoid:** Nach dem Umbau (D-01) schreiben die Numbers nur noch lokale NVS-Sollwerte;
tatsächlich in die USV geschrieben wird ausschließlich über den expliziten
`shutdown_return`/`cancel`-Button. Bis zum Rollout dieser Phase bleibt die Falle laut D-02
bestehen — das ist eine bewusste Anwenderentscheidung, kein offener Punkt für den Planer.
**Warning signs:** Ausgang der USV schaltet ab, ohne dass jemand den `shutdown_return`-Button
gedrückt hat und ohne dass die Flankenbedingung (on_battery AND low_battery) vorlag.

## Test Strategy: Device-Free vs. Device Tests (T1–T6)

Dieses Projekt nutzt **keine** pytest/xUnit-Suite für `esphome-components`, sondern
bash+Python-Skripte unter `tests/*_test.sh`, die entweder (a) statisch gegen den Quelltext prüfen
(Regex-Assertions, < 1 s, kein Gerät/Docker) oder (b) `./build.sh config`/`compile` gegen die
YAMLs laufen lassen. Beispielmuster (bestehend, wiederverwendbar):

```bash
# Quelle (Muster): tests/recovery_entkopplung_test.sh
#!/usr/bin/env bash
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="${ROOT}/esphome-components/components/ups_hid"
python3 - "$ROOT" "$SRC" <<'PY'
import re, sys, pathlib
root = pathlib.Path(sys.argv[1]); src = pathlib.Path(sys.argv[2])
failures = 0
def ok(msg): print(f"ok   - {msg}")
def fail(msg):
    global failures
    print(f"FAIL - {msg}"); failures += 1
# ... Regex-Assertions gegen den Quelltext ...
sys.exit(1 if failures else 0)
PY
```

**Device-frei möglich (Kandidaten für neue `tests/*_test.sh`, Muster wie oben):**
- Deskriptor-Fakten (0x09/0x0a: 32 Bit, Unit=Sekunden, `logical_min=-1`) sind bereits über
  `./tests/hid_coverage_test.sh` bzw. `tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv`
  abgesichert — keine neue Fixture nötig, nur ggf. eine neue Tabellenzeile für den neuen
  Verwendungszweck (Cancel/Trigger), falls der Prüfer das verlangt.
  `./tests/hid_coverage_test.sh` läuft grün laut `docs/offene-punkte.md` (Stand 2026-08-26).
- Reihenfolge R1 (Start-Delay vor Shutdown-Delay im Button-Handler) — statischer Regex-Test auf
  die Aufrufreihenfolge im Quelltext, analog `recovery_entkopplung_test.sh`.
- Flankenlogik (D-06/D-07/D-08): reine Zustandsmaschine, testbar durch einen isolierten
  Unit-Test der Flankenfunktion mit simulierten `UpsData`-Zuständen — falls die Logik als eigene,
  von USB unabhängige Funktion geschrieben wird (empfohlen, statt inline in `update()`).
- `SimulationTransport` (bereits vorhanden, `transport_simulation.h/.cpp`) erlaubt
  Protokoll-Tests ohne echtes USB-Gerät — prüfen, ob sie sich für ein Simulations-Szenario
  "Netzausfall + LB + Netzrückkehr im Countdown" eignet, bevor ein neuer Mechanismus gebaut wird.
- Einheitenkorrektur R8 (Sekunden vs. Minuten) — reiner Funktions-/Wertetest ohne Gerät.
- `./tests/validate_configs.sh` deckt ab, dass die neuen YAML-Entities (`button:`, `number:`)
  syntaktisch gültig bleiben.

**Nur am echten Gerät sinnvoll (T1–T6, laut D-16/D-17):**
- T1 (manuell, Netz an: shutdown_return → Ausgang aus/an) — **zuerst**, klärt laut D-17, ob die
  Ellipse ECO `DelayBeforeStartup` überhaupt ausführt, bevor T3 in echter Topologie läuft.
- T2 (Cancel während des Countdowns) — an der Wandsteckdose, wie F-06-Vortest.
- T4 (ESP-Reboot während des Countdowns) — an der Wandsteckdose.
- T3/T5 (echter Netzausfall + Rückkehr, Router-Shutdown per FSD) — **einmal**, in echter
  Topologie, angekündigtes Wartungsfenster (D-16).
- T6 (Low Threshold zurück auf Produktivwert) — eigene Checkliste; **Produktivwert vor dem Test
  ablesen und dokumentieren** (D-18) — dieser Wert ist zum Zeitpunkt der Recherche nicht bekannt
  und muss am Gerät gelesen werden, nicht angenommen werden.

Kein `nyquist_validation`-Abschnitt in dieser Datei: `workflow.nyquist_validation` steht in
`.planning/config.json` explizit auf `false`. `[VERIFIED: .planning/config.json:26, diese Session
gelesen]`

## State of the Art

| Old Approach | Current Approach | When Changed | Impact |
|--------------|------------------|---------------|--------|
| Delay-Readback ersetzt `-1` durch hartcodierte NUT-Defaults (20 s/30 s) | Rohwert-Anzeige (-1 = inaktiv, sonst Restsekunden), D-03 | Diese Phase | Countdown wird in HA sichtbar; „UPS Delay Shutdown" zeigt künftig echte Restsekunden statt einer Attrappe |
| Numbers schreiben sofort in die USV bei jeder Änderung | Numbers halten ESP-lokale Sollwerte (NVS), Schreiben nur über `shutdown_return`/`cancel` | Diese Phase (D-01/D-02) | Entschärft F-07 (scharfer Aus-Schalter ohne Rückweg) |
| Kein Weg, `shutdown.return` an die USV zu senden | Neuer Button-Aktionstyp `power_action` | Diese Phase (R1) | Erst ab dieser Phase überhaupt möglich, was der Auftrag verlangt |
| `nut_server::handle_fsd()` quittiert nur, setzt nie selbst FSD | FSD wird bei laufendem Countdown in `ups.status` eingespeist | Diese Phase (D-10) | Router erkennt bevorstehenden Shutdown über den bestehenden NUT-Kanal, keine neue Router-Konfiguration nötig |

**Deprecated/outdated:**
- `read_timer_data()` (`protocol_eaton.cpp:1508-1571`, vollständig auskommentiert) und die
  `ups.timer.*`-Ableitung: liefern laut `docs/nut-variablen-abgleich.md:100-101` ohnehin einen
  NUT-widersprüchlichen Wert (`-delay_shutdown` statt `-1`) und sind toter Code. Für D-05 nicht
  reaktivieren — der Readback von `config.delay_shutdown` selbst genügt als Merker.

## Assumptions Log

| # | Claim | Section | Risk if Wrong |
|---|-------|---------|---------------|
| A1 | Ein neuer `UpsHidButton`-Aktionstyp (`power_action`/`BUTTON_TYPE_POWER`) ist der richtige Ort für R1/R6, statt eines eigenen neuen Entity-Typs (z. B. `switch`) | Architecture Patterns, Pattern 1 | Falls der Planer/Anwender eine andere Entity-Klasse bevorzugt (z. B. `button` je Aktion statt gemeinsamer Typ mit Parameter), ändert sich nur die YAML-Schnittstelle, nicht die zugrundeliegende SET_REPORT-Logik — geringes Risiko |
| A2 | „USV-Ausgang an" (D-14) lässt sich zuverlässig aus `Output Voltage > Schwelle` ableiten, ohne einen eigenen HID-Report zu benötigen | Architectural Responsibility Map, Don't Hand-Roll | F-08 zeigt, dass „online" dafür ungeeignet ist; Output Voltage wurde im Vortest F-06 tatsächlich als Indikator genutzt, aber die genaue Schwelle/Filterung ist nicht am Gerät gegen echte Abschalt-/Einschalt-Flanken verifiziert |
| A3 | `battery.charge.restart` (Mindestladung für automatischen Restart) existiert auf diesem Gerät nicht als eigene HID-Usage — im Deskriptor wurde keine passende Usage gefunden | HID-Deskriptor-Evidenz | Falls die USV intern trotzdem eine Mindestladung für den automatischen Wiederanlauf durchsetzt (Brief-Risiko, „Auto-Restart aktiv, Mindestladung 0 oder niedrig"), bliebe der Ausgang nach Start Delay trotzdem aus, bis nachgeladen wurde — nur durch T1/T3 am Gerät zu klären, nicht durch den Deskriptor |
| A4 | Kein Cross-Cutting-Sicherheitsrisiko durch die FSD-Kopplung (D-10), da `nut_server` bereits heute ohne Autorisierungsprüfung auf LIST/GET antwortet und FSD nur ein zusätzliches Statusbit ist, keine neue Steuerungsmöglichkeit für Clients | Security Domain | Falls ein NUT-Client die FSD-Anzeige missbrauchen könnte (z. B. andere Verbraucher fälschlich in Shutdown schicken), wäre das ein bestehendes, nicht neu eingeführtes Risiko — sollte trotzdem im Plan kurz gegengeprüft werden |

**Falls diese Tabelle für den Planer als vollständig gelten soll:** Alle vier Annahmen sind
`[ASSUMED]` und sollten vor der Ausführung entweder im Plan explizit bestätigt oder durch T1/T3
(A3), einen Geräteblick auf Output-Voltage-Flanken (A2) bzw. eine kurze Durchsicht von
`nut_server.cpp`s Auth-Modell (A4) abgesichert werden.

## Open Questions

1. **Führt die Ellipse ECO `DelayBeforeStartup` im Batteriebetrieb überhaupt aus, oder nur bei
   anliegendem Netz?**
   - What we know: F-06 (Vortest) zeigte, dass bei Netz vorhanden und `DelayBeforeStartup = -1`
     der Ausgang nicht von selbst zurückkam — der Test lief aber nicht im tatsächlichen
     LB-Batterie-Szenario mit anschließender Netzrückkehr.
   - What's unclear: Ob das Verhalten unter T3-Bedingungen (Netz weg → LB → Netz kommt vor
     Batterieende zurück) identisch ist, oder ob Eaton-Firmware `DelayBeforeStartup` nur bei
     bestimmten Zuständen respektiert (Brief-Risiko, „manche Eaton-Modelle ignorieren
     DelayBeforeStartup im Batteriebetrieb").
   - Recommendation: Genau der Zweck von T1 vor T3 (D-17) — T1 zuerst in sicherer Topologie
     (Wandsteckdose) fahren und das Ergebnis dokumentieren, bevor T3 die Produktivstrecke
     tatsächlich abschaltet.

2. **Welchen Wert hat der Produktiv-Low-Threshold aktuell?**
   - What we know: Werksdefault laut Brief war 20 %; T3 wird ihn temporär auf 90 % setzen (D-18).
   - What's unclear: Der tatsächlich aktuell konfigurierte Produktivwert wurde in dieser Recherche
     nicht am Gerät gelesen (kein Geräte-Zugriff in dieser Session).
   - Recommendation: T6-Checkliste beginnt mit „aktuellen Wert vor dem Test ablesen und
     festhalten" (D-18) — der Plan muss diesen Lese-Schritt als eigene, frühe Aufgabe vorsehen,
     nicht am Ende annehmen, der Wert sei noch 20 %.

3. **Soll `ups.delay.shutdown`/`ups.delay.start` im NUT-Server nach D-03 auch `-1` exportieren?**
   - What we know: Heute exportiert `nut_server.cpp:890-894` die Variable nur, wenn
     `config.delay_shutdown >= 0`; nach D-03 ist der Rohwert auch bei „inaktiv" `-1`.
   - What's unclear: Ob ein Verschwinden von `ups.delay.*` aus `ups.status`, sobald kein Countdown
     läuft, für den Router/`upsmon` oder andere NUT-Clients ein Problem ist.
   - Recommendation: Da R5/D-10 den Router ohnehin über FSD und nicht über `ups.delay.*` steuert,
     ist die einfachste konsistente Wahl, die bestehende `>= 0`-Bedingung unverändert zu lassen
     (Sensor zeigt den Rohwert für HA, NUT-Export bleibt wie heute) — der Planer sollte das als
     bewusste, dokumentierte Entscheidung festhalten statt stillschweigend zu ändern.

## Environment Availability

| Dependency | Required By | Available | Version | Fallback |
|------------|------------|-----------|---------|----------|
| Docker (für `./build.sh compile/config`) | Kompilieren/Validieren der YAMLs | nicht in dieser Recherche-Session geprüft (kein Gerätezugriff/Docker-Aufruf nötig für Research) | — | Der Plan sollte `./build.sh config eaton-ellipse-eco.yaml` als frühen Verifikationsschritt vorsehen, wie in `tests/validate_configs.sh` bereits etabliert |
| Physisches Eaton-Ellipse-ECO-Gerät | T1–T6 | einziges Produktivgerät, laut Projekt-Constraint teuer für Experimente | — | Keiner — T1–T6 sind ohne Gerät nicht durchführbar; `SimulationTransport` deckt nur die Logik, nicht das reale USV-Verhalten ab |
| Python 3 (stdlib only) | `tools/parse-hid-rdesc.py`, `tests/hid_coverage.py` | vorhanden, in dieser Session verwendet | 3.11 (siehe `__pycache__/parse-hid-rdesc.cpython-311.pyc`) | — |

**Missing dependencies with no fallback:**
- Physisches Gerät für T1–T6 — unvermeidbar, bereits in D-16/D-17/D-18 als Sicherheitsprotokoll
  eingeplant.

**Missing dependencies with fallback:**
- Docker/`./build.sh` wurde in dieser Recherche nicht ausgeführt; der Plan sollte einen
  `build.sh config`-Lauf als Teil der Verifikation vorsehen, bevor OTA geflasht wird.

## Security Domain

`security_enforcement: true`, `security_asvs_level: 1` laut `.planning/config.json`
`[VERIFIED: .planning/config.json:38-39, diese Session gelesen]`. Diese Firmware ist ein
Embedded-Gerät ohne Web-Login; die klassischen ASVS-Web-Kategorien (V2 Authentication, V3 Session
Management) sind für die HA-native-API-Seite bereits durch ESPHomes eigene Verschlüsselung
abgedeckt und nicht Gegenstand dieser Phase. Relevant für R1–R8/D-10 sind:

### Applicable ASVS Categories

| ASVS Category | Applies | Standard Control |
|---------------|---------|-------------------|
| V2 Authentication | nein (ESPHome-API-Verschlüsselung besteht bereits, unverändert) | — |
| V4 Access Control | ja, indirekt | `nut_server` hat laut `CLAUDE.md`/Code bewusst **kein** Per-Session-Berechtigungsmodell — jeder authentifizierte NUT-Client sieht alle Variablen inkl. des neuen FSD-Flags. Bestehendes, akzeptiertes Risiko, durch D-10 nicht vergrößert (FSD ist reine Statusanzeige, kein neues Kommando) |
| V5 Input Validation | ja | Bereichsprüfung -1..600 in `set_shutdown_delay()`/`set_start_delay()` (`protocol_eaton.cpp:1580-1584` u. analog) bleibt die einzige Instanz, die Werte vor dem HID-Schreiben validiert — neue Aufrufer (Button-Handler) dürfen diese Prüfung nicht umgehen, indem sie ungeprüfte YAML-Substitutionen oder Lambda-Werte direkt durchreichen |
| V6 Cryptography | nein | Keine neuen Secrets/Schlüssel in dieser Phase |

### Known Threat Patterns for eingebettete USB-HID/NUT-Firmware

| Pattern | STRIDE | Standard Mitigation |
|---------|--------|-----------------------|
| Ungültiger/außerhalb des Bereichs liegender Delay-Wert wird an die USV geschrieben (z. B. durch einen fehlerhaften Lambda-Ausdruck im neuen Button-Handler) | Tampering | Bestehende Bereichsprüfung in `set_shutdown_delay()`/`set_start_delay()` beibehalten; neue Aufrufer dürfen sie nicht umgehen (Pflicht-Verifikationsschritt im Plan) |
| Ungewollter Dauer-Abschalt-Trigger durch fehlerhafte HA-Automation auf der neuen Number/dem neuen Button | Denial of Service (auf die eigene Produktivstrecke) | D-01/D-02: Numbers schreiben nicht mehr direkt in die USV; nur der explizite Button löst tatsächlich einen USV-Schreibzugriff aus — reduziert die Angriffs-/Fehlerfläche gegenüber dem heutigen Zustand (F-07) |
| Unauthentifizierter NUT-Client liest FSD-Flag und leitet daraus (fälschlich) einen eigenen Shutdown ab, obwohl kein echter Countdown lief | Information Disclosure / Tampering (fremdgesteuert) | FSD wird ausschließlich aus dem echten Readback (`config.delay_shutdown != -1`) gebildet, nicht aus einem separat manipulierbaren Zustand — es gibt keinen Schreibpfad für Clients, der FSD ohne echten USV-Countdown setzen könnte |

## Sources

### Primary (HIGH confidence)
- `tests/fixtures/eaton-ellipse-eco.rdesc.hex` + `tools/parse-hid-rdesc.py`, ausgeführt diese
  Session — Report-IDs, Bit-Offsets, `logical_min`/`logical_max`, `unit`/`unit_exponent` für
  0x09/0x0a/0x06/0x01/Outlet-Usages
- `esphome-components/components/ups_hid/protocol_eaton.cpp` (gelesen: Zeilen 176-400, 590-780,
  975-1030, 1500-1710) — Schreibpfad, Parse-Pfad, Statusbits, Timer-Ableitung (auskommentiert)
- `esphome-components/components/ups_hid/{control_button,control_number,button,number}.{h,cpp,py}`
  — bestehende Entity-Muster
- `esphome-components/components/nut_server/nut_server.cpp` (gelesen: Zeilen um 383-410, 499,
  623, 679-684, 890-894) — FSD-Handling, `ups.delay.*`-Export
- `esphome-components/components/ups_hid/data_battery.h`, `data_config.h` — Feldtypen und
  Einheiten (`runtime_minutes`, `delay_shutdown`/`delay_start` als `int16_t`)
- `docs/nut-variablen-abgleich.md`, `docs/offene-punkte.md`, `tests/fixtures/hid-coverage-eaton-
  ellipse-eco.tsv` — bereits am Gerät verifizierter Deckungsabgleich (Stand 2026-08-26)
- `.planning/config.json` — `nyquist_validation: false`, `security_enforcement: true`,
  `security_asvs_level: 1`
- `06-CONTEXT.md`, `06-BRIEF.md`, `06-DISCUSSION-LOG.md` (Titel/Struktur gelesen), `ROADMAP.md`
  §Phase 6, `REQUIREMENTS.md` — Auftrags- und Entscheidungslage

### Secondary (MEDIUM confidence)
- `mge-hid.c`-Referenz aus `06-CONTEXT.md` (Canonical References) — nicht in dieser Session selbst
  gegengelesen, aber von der vorherigen Diskussion bereits gegen das Codeverhalten abgeglichen
  (F-06 deckt sich damit)

### Tertiary (LOW confidence)
- Keine reinen WebSearch-Befunde in dieser Recherche verwendet — alle Aussagen stammen aus
  Code/Deskriptor/Projektdokumenten dieser Session.

## Metadata

**Confidence breakdown:**
- HID-Deskriptor-Fakten (Report-IDs, Einheiten, -1-Semantik): HIGH — direkt aus der Geräte-Fixture
  geparst, diese Session ausgeführt
- Bestehender Code (Schreibpfad, Statusbits, Freshness/Battery-Helper): HIGH — Datei+Zeile gelesen
- Verhalten der USV unter T1/T3-Bedingungen (DelayBeforeStartup im Batteriebetrieb,
  Mindestladung für Restart): LOW — nur durch Gerätetest zu klären, siehe Open Questions
- Sicherheitsrisiko-Einschätzung: MEDIUM — auf bestehende, dokumentierte Projektentscheidungen
  gestützt (kein Per-Session-Berechtigungsmodell), nicht neu am Gerät geprüft

**Research date:** 2026-09-16
**Valid until:** Bis zum nächsten Codestand-Wechsel in `esphome-components/` (Branch
`fix/hid-robustheit`) oder bis T1/T3 neue Geräte-Erkenntnisse liefern — kein festes Ablaufdatum,
da die Kernaussagen (Deskriptor, Codepfade) sich nur durch Codeänderungen selbst ändern.

