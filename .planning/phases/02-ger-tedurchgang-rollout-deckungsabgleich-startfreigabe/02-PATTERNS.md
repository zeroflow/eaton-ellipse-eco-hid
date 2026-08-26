# Phase 2: Gerätedurchgang — Rollout, Deckungsabgleich, Startfreigabe - Pattern Map

**Mapped:** 2026-08-26
**Files analyzed:** 9
**Analogs found:** 9 / 9 (überwiegend Erweiterung Bestehender Dateien, wie bereits Phase 1)

**Zwei Repos:** Kind-Repo `esphome-components/` (C++/Python, gitignored, Zweig `fix/hid-robustheit`) trägt den `0x22`-Lesezweig; Eltern-Repo trägt YAML-Wiring, Doku-Korrekturen, den Ausfallbericht und die `ausfall-mitschnitt.sh`-Härtung. Konsistent mit `01-PATTERNS.md`: Commits gehen getrennt, deutsche Kommentare bei substantieller Begründung.

**Stand aus `01-PATTERNS.md` gilt unverändert weiter** — insbesondere `budget_reicht()`-Guard-Konvention, `ESP_LOGW`-Längenprüfung vor Byte-Zugriff, `entity_category: diagnostic`-Pflicht für neue Diagnose-Entities, und die Regel „bestehende Entity verschwindet nie, wechselt nie die Quelle" (D-12 Phase 1 → hier D-05 additiv).

## File Classification

| New/Modified File | Role | Data Flow | Closest Analog | Match Quality |
|---|---|---|---|---|
| `esphome-components/components/ups_hid/protocol_eaton.cpp` | service (HID-Lesezweig, additiv) | request-response (Poll-Zyklus) | dieselbe Datei — `read_data()` Report-Ketten-Muster (Z. 254–377), `parse_battery_capacity_report()` (Z. 1149–1169) | exact |
| `esphome-components/components/ups_hid/protocol_eaton.h` | config (Report-ID-Konstanten) | — | dieselbe Datei — `CAPACITY_LIMIT_SETTING_REPORT_ID = 0x22` bereits vorhanden (Z. 86), kein neuer Konstantenbedarf | exact (bereits vorhanden — nur nutzen) |
| `esphome-components/components/ups_hid/data_battery.h` | model (Composite-Datenstruktur) | — | dieselbe Datei — `charge_low`/`is_low()`-Feldmuster | exact (nur additives Feld, `charge_low` bleibt unangetastet — D-05) |
| `esphome-components/components/ups_hid/sensor.py` | route/config (ESPHome-Plattform-Schema) | request-response (Config → Codegen) | dieselbe Datei — `"battery_charge_low"` (Z. 121–125), `_TYPE_DEFAULT_KEYS`-Validator (siehe `01-PATTERNS.md`) | exact |
| `/home/claude/eaton/eaton-ellipse-eco.yaml` | config (YAML-Wiring) | request-response | dieselbe Datei — `sensor:`-Block mit `entity_category: diagnostic` (Z. 212–314), `number:`-Block `battery_charge_low` (Z. 494–509) | exact |
| `/home/claude/eaton/docs/nut-variablen-abgleich.md` | doc | — | dieselbe Datei — Abschnittsstruktur „Abgedeckt, Wert identisch" / „Abgedeckt, Wert weicht ab" (Z. 22–38), `battery.charge.low`-Eintrag (Z. 24) | exact |
| `/home/claude/eaton/docs/offene-punkte.md` | doc | — | dieselbe Datei — Abschnitte „Vorrang: M1 bis M3" und „Was danach zu tun ist" (M1-Ergebnis, `usb_recovery: true`-Passage) | exact |
| `/home/claude/eaton/docs/hid-robustheit/ausfall-<datum>-bericht.md` (NEU) | doc | — | `docs/hid-robustheit.md` § 5/§ 7/§ 8/§ 10.6 Prosa-mit-Codeverweis-Format; inhaltlich die Anti-Pattern-Warnung aus CONTEXT.md `<domain>` (Momentaufnahme vs. Verlauf) | role-match (kein direktes Vorbild-Dokument gleicher Gattung, Format übernommen) |
| `/home/claude/eaton/tools/ausfall-mitschnitt.sh` | utility (Bash, Dauermitschnitt) | streaming/batch | dieselbe Datei — `curl -N --max-time 300`-Pipeline (Z. 128–131), `auswerten()`-Funktion (Z. 31 ff.) | exact |

## Pattern Assignments

### `esphome-components/components/ups_hid/protocol_eaton.cpp` (service, request-response)

**Analog:** dieselbe Datei, Report-Ketten-Muster in `read_data()` und `parse_battery_capacity_report()`

**Einhängepunkt — letzter Report im Zyklus (D-07), hinter `0x08`** (Analog: Z. 274–275, unmittelbar nach `BATTERY_CAPACITY_REPORT_ID`-Zweig, aber als letzter Aufruf der ganzen Kette ans Ende von `read_data()` gesetzt, nicht direkt nach `0x08`):
```cpp
// Vorlage: read_data(), Z. 274-275
if (budget_reicht() && read_hid_report(BATTERY_CAPACITY_REPORT_ID, battery_capacity_report)) {
  parse_battery_capacity_report(battery_capacity_report, data);
}
```
Neuer Zweig, ganz am Ende der Kette (nach dem letzten bestehenden `budget_reicht()`-Aufruf, hinter `0x01`/`0x06`/`0x08`, siehe D-07):
```cpp
HidReport capacity_limit_setting_report;
esp_err_t capacity_limit_setting_err = ESP_FAIL;
if (budget_reicht() &&
    read_hid_report_ex(CAPACITY_LIMIT_SETTING_REPORT_ID, capacity_limit_setting_report,
                        &capacity_limit_setting_err)) {
  parse_capacity_limit_setting_report(capacity_limit_setting_report, data);
} else {
  // STALL vs. TIMEOUT unterscheiden (RESEARCH.md Pattern 1) -- nur das Log traegt die
  // Unterscheidung, read_hid_report() selbst gibt nur bool zurueck.
  ESP_LOGD(EATON_TAG, "Report 0x%02X (CapacityLimitSetting) ohne Antwort: %s",
           CAPACITY_LIMIT_SETTING_REPORT_ID, esp_err_to_name(capacity_limit_setting_err));
}
```
**Achtung:** `read_hid_report()` (Z. 432–472) gibt heute nur `bool` zurück und verschluckt den
konkreten `esp_err_t` beider Versuche (Feature dann Input, Z. 447 und Z. 466). Für die
STALL-vs-TIMEOUT-Unterscheidung aus HID-01/RESEARCH.md Pattern 1 muss entweder eine
`_ex`-Variante mit `esp_err_t*`-Ausgabeparameter ergänzt werden (kleinste Änderung, Signatur
additiv) oder der bestehende `ESP_LOGD(EATON_TAG, "Feature Report 0x%02X failed: %s", ...)`
(Z. 456) und sein Pendant für Input (Z. 475) genügen bereits als Logquelle — dann reicht ein
Blick ins DEBUG-Log ohne Codeänderung an `read_hid_report()`. Planner-Entscheidung: welche
Variante genügt für „im Gerätetermin beobachtbar" (D-04), ohne Signatur-Bruch an bestehenden
sechzehn Aufrufstellen.

**Neue Parse-Funktion, Vorlage `parse_battery_capacity_report()`** (Z. 1149–1169) — exaktes
Längenprüfungs- und Log-Muster:
```cpp
void EatonProtocol::parse_battery_capacity_report(const HidReport &report, UpsData &data) {
  if (report.data.size() < 2) {
    ESP_LOGW(EATON_TAG, "Battery capacity limits report too short: %zu bytes", report.data.size());
    return;
  }
  // Path: UPS.PowerSummary.RemainingCapacityLimit, Type: Feature, ReportID: 0x08, Offset: 0, Size: 8
  uint8_t remaining_limit = report.data[1];
  data.battery.charge_low = static_cast<float>(remaining_limit);
  ESP_LOGI(EATON_TAG, "Eaton Battery charge low threshold: %.0f%% (raw: %d)",
            data.battery.charge_low, remaining_limit);
}
```
→ `parse_capacity_limit_setting_report()` folgt derselben Form, schreibt aber **nicht**
`data.battery.charge_low` (D-05: additiv, `0x08` bleibt führend), sondern ein neues Feld, z. B.
`data.battery.charge_low_setting` in `data_battery.h`, plus optional eine Abweichungs-Entity
(Betrag `|0x08 - 0x22|`), Name/Typ Claude's Discretion:
```cpp
void EatonProtocol::parse_capacity_limit_setting_report(const HidReport &report, UpsData &data) {
  if (report.data.size() < 2) {
    ESP_LOGW(EATON_TAG, "Capacity limit setting report too short: %zu bytes", report.data.size());
    return;
  }
  // Path: UPS.PowerSummary.RemainingCapacityLimitSetting, Type: Feature, ReportID: 0x22
  // Nur Gegenprobe (D-05) -- data.battery.charge_low bleibt von Report 0x08 gesetzt.
  uint8_t setting = report.data[1];
  data.battery.charge_low_setting = static_cast<float>(setting);
  ESP_LOGI(EATON_TAG, "Eaton CapacityLimitSetting (Gegenprobe, Report 0x22): %.0f%% (raw: %d)",
            data.battery.charge_low_setting, setting);
}
```

**Schreibpfad unverändert (D-06)** — `set_remaining_capacity_limit()` (Z. 877–899) bleibt exakt
wie es ist, keine Änderung nötig:
```cpp
// Z. 877-899, unveraendert uebernehmen
bool EatonProtocol::set_remaining_capacity_limit(uint8_t percent) {
  ...
  uint8_t capacity_limit_data[2] = {CAPACITY_LIMIT_SETTING_REPORT_ID, percent};
  esp_err_t ret = parent_->hid_set_report(HID_REPORT_TYPE_FEATURE, CAPACITY_LIMIT_SETTING_REPORT_ID,
                                           capacity_limit_data, sizeof(capacity_limit_data),
                                           parent_->get_protocol_timeout());
  ...
}
```

**Falls `0x22` nicht antwortet (D-04, Rücknahmefall):** Der komplette neue Lesezweig (Aufruf in
`read_data()` + `parse_capacity_limit_setting_report()`) wird wieder entfernt; `set_remaining_capacity_limit()`
bleibt unberührt, da nie Teil der Änderung.

---

### `esphome-components/components/ups_hid/data_battery.h` (model)

**Analog:** bestehendes `charge_low`-Feld

Additives Feld nach demselben Namensschema (`snake_case_`ohne führenden Unterstrich bei
öffentlichen Struct-Feldern, siehe bestehende Konvention in `data_battery.h`):
```cpp
float charge_low{NAN};           // bestehend, aus Report 0x08 -- Quelle bleibt unveraendert (D-05)
float charge_low_setting{NAN};   // NEU, aus Report 0x22 -- reine Gegenprobe, speist keine bestehende Entity
```

---

### `esphome-components/components/ups_hid/sensor.py` (config, request-response)

**Analog:** `"battery_charge_low"`-Eintrag (Z. 121–125)

```python
"battery_charge_low": {
    "unit": UNIT_PERCENT,
    "device_class": DEVICE_CLASS_BATTERY,
    "accuracy_decimals": 0,
},
```
Neuer Typ für die additive Abweichungs-Entity (D-05, Name/Typ Claude's Discretion — Zahl
empfohlen, folgt exakt demselben Schema):
```python
"battery_charge_low_setting": {
    "unit": UNIT_PERCENT,
    "device_class": DEVICE_CLASS_BATTERY,
    "accuracy_decimals": 0,
},
```
**Validator-Pflicht unverändert aus `01-PATTERNS.md`:** jeder neue Schlüssel muss in
`_TYPE_DEFAULT_KEYS` vorkommen, sonst bricht `validate_type_defaults()` beim Laden.

`to_code()` (siehe `01-PATTERNS.md`) bleibt unverändert — reine Erweiterung der `type:`-Werte.

---

### `/home/claude/eaton/eaton-ellipse-eco.yaml` (config, request-response)

**Analog:** bestehender `sensor:`-Block, `entity_category: diagnostic`-Muster (Z. 212–314), `number:`-Block (Z. 494–509)

```yaml
# Analog-Ausschnitt, Muster fuer jede neue Diagnose-Entity
  - platform: ups_hid
    ups_hid_id: my_ups
    type: battery_charge_low
    name: "Battery Charge Low Threshold"
    entity_category: diagnostic
```
Neue Entity folgt demselben Block, additiv, ohne bestehende Zeilen zu verändern:
```yaml
  - platform: ups_hid
    ups_hid_id: my_ups
    type: battery_charge_low_setting
    name: "Battery Charge Low Setting (0x22, Gegenprobe)"
    entity_category: diagnostic
```

---

### `/home/claude/eaton/docs/nut-variablen-abgleich.md` (doc)

**Analog:** dieselbe Datei, Abschnitte „Abgedeckt, Wert identisch" (Z. 22–27) und „Abgedeckt, Wert weicht ab" (Tabellenformat Z. 29–34)

**D-08-Korrektur:** `battery.charge.low` aus der flachen Liste „Wert identisch" (Z. 24) entfernen
und als eigene Tabellenzeile unter „Wert weicht ab" (gleiche Spaltenform wie `ups.beeper.status`)
neu einordnen:
```markdown
| Variable | Referenz | ESP32 | Grund |
|---|---|---|---|
| `battery.charge.low` | 20 (Report 0x22) | 20 (Report 0x08) | Vergleich zweier verschiedener Reports, kein Zufall: die Referenz (`usbhid-ups`) liest `0x22`, dieses Projekt liest `0x08` — beide melden 20, siehe HID-01/D-05 in 02-CONTEXT.md |
```
Format-Vorbild exakt aus der bestehenden Zeile:
```markdown
| `ups.beeper.status` | disabled | enabled | Kein Zuordnungsfehler. ... |
```

---

### `/home/claude/eaton/docs/offene-punkte.md` (doc)

**Analog:** dieselbe Datei, Abschnitte „Vorrang: M1 bis M3" und „Was danach zu tun ist"

**D-09-Korrektur:** Die Tabelle unter „Vorrang: M1 bis M3" (M1/M2/M3-Zeilen) auf den
tatsächlichen Stand bringen — M1 ist bereits durchgefallen (siehe `01-UAT.md`), nicht mehr
„anstehend" formulieren. Gleiches Tabellenformat beibehalten, nur Spalte „Was es entscheidet"
um das gemessene Ergebnis ergänzen (Analog-Stil: knappe Inline-Ergänzung, kein neuer Abschnitt).

Der Absatz „Was danach zu tun ist" (aktuell: „wird `usb_recovery: true` gesetzt — und erst
dann") ist durch die Phase-1-Entkopplung (Compile-Zeit-Guard, eigener Schalter für Stufe 4)
gegenstandslos — als erledigt/überholt kennzeichnen, mit Verweis auf `01-PATTERNS.md`
Guard-Muster, nicht löschen (Konvention aus Phase 1: Historie bleibt lesbar, „Fazit"-Sätze
statt Streichung, siehe `docs/offene-punkte.md` Abschnitt „Erledigt" als Vorbild für den
Ablagestil).

Am Ende: Zeile „Report `0x22` wird in `protocol_eaton.cpp` nicht gelesen" aus der Tabelle „Der
eine offene Befund des Prüfers" auf das Gerätefundergebnis aktualisieren (`ausgelassen` mit
Begründung, oder entfernt weil jetzt gelesen — abhängig vom D-04-Ausgang).

---

### `/home/claude/eaton/docs/hid-robustheit/ausfall-<datum>-bericht.md` (NEU, doc)

**Analog:** kein wortgleiches Vorbild-Dokument; Format übernommen aus `docs/hid-robustheit.md`
(Prosa mit Codeverweisen `datei.cpp:Zeile`, Abschnittsnummerierung `§ N`) und inhaltlich direkt
aus CONTEXT.md `<domain>` (bereits fertig formulierter Text zum Ernstfall vom 2026-08-25).

**Pflichtinhalt (aus D-03, muss die einzige Analysestelle sein):**
- Der NVS-String `Letzte Erholung` vollständig zitiert (siehe CONTEXT.md Z. 30–32)
- Was der String belegt / nicht belegt (Momentaufnahme vs. Verlauf — CONTEXT.md Z. 34–51,
  Anti-Pattern aus RESEARCH.md Zeile „Aus `conn=1 proto=1 dev=1` ... schließen")
- Verweis auf Rohmitschnitt `docs/hid-robustheit/ausfall-2026-08-25-mitschnitt.log.gz` und
  Auswertebefehl `tools/ausfall-mitschnitt.sh --auswerten <entpackte datei>`
- Die drei Beobachtbarkeitsgrenzen aus D-16 (NVS trägt nur letztes Ereignis, Momentaufnahme
  kein Verlauf, 24h-Fenster-Restlaufzeit nirgends ablesbar)

`01-UAT.md`-Einträge (Punkte 1, 3, 5, 6) **verweisen nur** auf diesen Bericht, wiederholen die
Analyse nicht — Format-Vorbild: bestehende UAT-Einträge in `01-UAT.md` als knappe
Ergebniszeile + Link, nicht als Fließtext.

---

### `/home/claude/eaton/tools/ausfall-mitschnitt.sh` (utility, streaming)

**Analog:** dieselbe Datei — `curl`-Pipeline (Z. 126–131), `auswerten()`-Funktion (Z. 31 ff.), `set -uo pipefail` bereits gesetzt (Z. 22)

**D-15.1 — `curl`-Exitcode statt Pauschalmarke** (Vorlage: bestehende Zeile Z. 128–131):
```bash
# Bestehend, Z. 126-131
curl -s -N --connect-timeout 3 --max-time 300 ${zugang[@]+"${zugang[@]}"} \
     "http://${geraet}/events" | tee -a "$protokoll" ...
echo "### abgerissen $(date -Iseconds)" >> "$protokoll"
```
Korrigiert (RESEARCH.md „`curl`-Exitcode in `ausfall-mitschnitt.sh` festhalten", exakt
übernehmbares Code-Beispiel):
```bash
curl -s -N --connect-timeout 3 --max-time 300 ${zugang[@]+"${zugang[@]}"} \
     "http://${geraet}/events" \
     | while IFS= read -r zeile; do printf '%s %s\n' "$(date +%H:%M:%S.%3N)" "$zeile"; done >> "$protokoll"
rc=$?   # pipefail ist bereits gesetzt (Z. 22)
echo "### abgerissen $(date -Iseconds) curl_rc=${rc}" >> "$protokoll"
```
`auswerten()` (Python-Heredoc ab Z. 31) muss die neue `curl_rc=`-Angabe parsen und nur
`curl_rc` ≠ `28` als „möglicher Geräteneustart" ausweisen — Referenztabelle exakt aus
RESEARCH.md „Pitfall 1" übernehmbar (7=nicht erreichbar, 18=Partial File, 28=planmäßig,
52/56=echter Abriss).

**D-15.3 — Neustartfestigkeit:** kein Vorbild im Repo (Skript läuft heute manuell im
Vordergrund); Claude's Discretion zwischen systemd-User-Unit (`~/.config/systemd/user/`,
`systemctl --user enable --now`, verifiziert verfügbar: systemd 252) oder `nohup` +
Cron-Wächter. Shell-Konventionen aus `build.sh`/`upload.sh` (siehe `01-PATTERNS.md`) gelten
weiter: `set -euo pipefail` für neue Wrapper-Skripte, `UPPER_CASE`-Konstanten, Exitcode-Systematik
dokumentiert im Kopfkommentar.

**D-15.2 — bereits erledigt, nicht erneut planen:** `.gitignore`-Muster `ausfall-*.log` seit
Commit `afd7a85`. Nur prüfen, ob ein per Kommandozeilen-Parameter abweichender Ablageort
(`tools/ausfall-mitschnitt.sh /pfad/protokoll.log`, Z. 18) ebenfalls unter ein Ignore-Muster
fällt.

---

## Shared Patterns

### Längenprüfung vor jedem Byte-Zugriff (Kind-Repo)
**Source:** `esphome-components/components/ups_hid/protocol_eaton.cpp:1150-1153` (`parse_battery_capacity_report()`), durchgängig in allen `parse_*_report()`-Funktionen
**Apply to:** `parse_capacity_limit_setting_report()` (neu)
```cpp
if (report.data.size() < 2) {
  ESP_LOGW(EATON_TAG, "... report too short: %zu bytes", report.data.size());
  return;
}
```

### `budget_reicht()`-Guard und Reihenfolge im Poll-Zyklus (Kind-Repo)
**Source:** `esphome-components/components/ups_hid/protocol_eaton.cpp:254-377` (`read_data()`)
**Apply to:** neuer `0x22`-Lesezweig, zwingend als letzter Aufruf (D-07)
```cpp
if (budget_reicht() && read_hid_report(REPORT_ID, report)) {
  parse_x_report(report, data);
}
```

### Additive Diagnose-Entity, bestehende Entity bleibt unangetastet (Kind- + Eltern-Repo)
**Source:** D-12 aus `01-CONTEXT.md`, hier fortgeschrieben als D-05; Vorbild-Struktur
`data_battery.h` `charge_low`/`is_low()`
**Apply to:** `data_battery.h`, `sensor.py`, `eaton-ellipse-eco.yaml` — neues Feld/Entity
daneben, nie Umwidmung eines bestehenden Feldes

### `entity_category: diagnostic` für jede neue Diagnose-Entity (Eltern-Repo)
**Source:** `eaton-ellipse-eco.yaml:212-314`
**Apply to:** jede neue `sensor:`/`number:`/`text_sensor:`-Instanziierung dieser Phase

### Deutsche Doku, Beleg-statt-Behauptung, Tabellenformat für Vergleiche (Eltern-Repo Doku)
**Source:** `docs/nut-variablen-abgleich.md:29-34` (Tabellenform „Abgedeckt, Wert weicht ab"),
`docs/offene-punkte.md` Gesamtstruktur (§-artige Abschnitte, „Erledigt"-Ablagestil statt Löschen)
**Apply to:** `docs/nut-variablen-abgleich.md` (D-08), `docs/offene-punkte.md` (D-09), neuer
Ausfallbericht (D-03)

### Shell-Konventionen für Bash-Tooling (Eltern-Repo)
**Source:** `tools/ausfall-mitschnitt.sh` Kopfkommentar + `set -uo pipefail` (Z. 8-22),
`tests/hid_coverage_test.sh` (`set -uo pipefail`, Exitcodes 0/1/2/3 dokumentiert im Kopf)
**Apply to:** jede Änderung an `tools/ausfall-mitschnitt.sh`; Exitcode-Doku im Kopfkommentar
konsistent halten, wenn sich Fehlerpfade ändern

## No Analog Found

Keine Datei dieser Phase ist ohne Analog — alle neun Ziele sind additive Erweiterungen
bestehender Dateien oder folgen einem klaren Prosa-Vorbild (`docs/hid-robustheit.md` für den
neuen Ausfallbericht).

## Metadata

**Analog search scope:** `esphome-components/components/ups_hid/` (protocol_eaton.*, data_battery.h,
sensor.py), `/home/claude/eaton/` (eaton-ellipse-eco.yaml, docs/, tools/, tests/), plus
`01-PATTERNS.md` als Vorphasen-Referenz
**Files scanned:** protocol_eaton.cpp, protocol_eaton.h, transport_esp32.cpp, sensor.py,
data_battery.h (Existenz verifiziert per grep), eaton-ellipse-eco.yaml,
docs/nut-variablen-abgleich.md, docs/offene-punkte.md, tools/ausfall-mitschnitt.sh,
tests/hid_coverage_test.sh
**Pattern extraction date:** 2026-08-26
