# Phase 2: Gerätedurchgang — Rollout, Deckungsabgleich, Startfreigabe - Research

**Researched:** 2026-08-26
**Domain:** Home-Assistant-Recorder-Konfiguration, USB-HID-Control-Transfer-Semantik (ESP-IDF), NUT-Variablenkonvention, ESPHome-OTA-Rollout, Log-Mitschnitt-Betriebsfestigkeit
**Confidence:** MEDIUM-HIGH (die harten technischen Fragen sind aus Code oder offizieller Doku belegt; die Speicherkosten-Schätzung und der genaue STALL-Antwortzeitbereich sind Näherungen)

<user_constraints>
## User Constraints (from CONTEXT.md)

### Locked Decisions

- **D-01:** Ein Netzausfall wird provoziert (Netzstecker ziehen bis `on_battery=true`, dann
  zurückstecken bis `charging` greift) — die einzige Vorbedingung für HID-Tasks 10/11, für die
  kein Ersatz vorliegt. Kehrt eine Out-of-Scope-Sperre aus PROJECT.md um.
- **D-02:** Kein provozierter USB-Abriss mehr — der Ernstfall vom 25.08. hat den benötigten Beleg
  bereits geliefert. Ratenbegrenzung und `usb_recovery_given_up` bleiben bewusst unbelegt.
- **D-03:** Der Ernstfall wird doppelt aktenkundig: Phase-01-UAT fortschreiben (Punkte 1/3 auf
  `pass`, 5/6 teilbelegt) **und** ein eigener Ausfallbericht als Phase-2-Artefakt. Der
  Ausfallbericht trägt allein die Analyse; UAT-Einträge verweisen nur darauf.
- **D-04:** Der Lesezweig für `0x22` wird spekulativ gebaut, geflasht, am Gerät beobachtet.
  Antwortet er → HID-01 erledigt, derselbe Stand trägt Tag 0 (ein Flash). Antwortet er nicht →
  Zweig kommt wieder heraus, Tabellenzeile bekommt `ausgelassen` mit Begründung
  `Report 0x22 antwortet nicht, nur Schreibpfad`, zweiter Flash trägt Tag 0. Voraussetzung:
  sauberer Checkout vor jedem Flash (D-16 aus Phase 1).
- **D-05:** `0x08` bleibt führend für die Schwelle; `0x22` wird nur als Gegenprobe gelesen, eine
  Abweichung wird additiv als eigene Diagnose-Entity sichtbar. Bestehende Entity
  `sensor:battery_charge_low` behält Quelle und Bedeutung.
- **D-06:** Der Schreibpfad bleibt auf `0x22` (`set_remaining_capacity_limit()` unverändert).
- **D-07:** `0x22` wird als letzter Report im Lesezyklus abgefragt, hinter `0x01`, `0x06`, `0x08`.
- **D-08:** `docs/nut-variablen-abgleich.md`, Zeile `battery.charge.low`: als Vergleich zweier
  verschiedener Reports (`0x22` Referenz, `0x08` ESP32) ausweisen statt als „Wert identisch".
- **D-09:** `docs/offene-punkte.md` in zwei veralteten Abschnitten korrigieren (M1-Status,
  `usb_recovery: true`-Passage gegenstandslos).
- **D-10:** Tag 0 erst nach dem letzten Flash ausrufen — SOAK-03 verlangt 14 Tage ohne
  *manuellen* Neustart, ein OTA-Flash ist einer.
- **D-11:** Ein automatischer `safe_reboot()` unterbricht die Frist nicht — er ist Beweisgegenstand.
- **D-12:** Für einen Flash *innerhalb* der laufenden Frist wird bewusst keine Vorabregel gesetzt
  — Entscheidung fällt, wenn der Fall eintritt. Risiko für Phase 5 benannt.
- **D-13:** HA-Recorder-Aufbewahrung wird auf **mindestens 20 Tage** gestellt und **belegt**, nicht
  angenommen, bevor Tag 0 ausgerufen wird.
- **D-14:** Zusätzlich läuft `tools/ausfall-mitschnitt.sh` die ganze Frist über durch, als zweiter
  Kanal neben den HA-Entities. Kehrt eine Out-of-Scope-Sperre aus PROJECT.md um.
- **D-15:** Drei Auflagen an `tools/ausfall-mitschnitt.sh` vor dem Dauerlauf:
  1. Falsche Abbruchmarken beheben — das Skript markiert jedes planmäßige `curl --max-time 300`-
     Sitzungsende fälschlich als möglichen Geräteneustart.
  2. Ablageort/`.gitignore` — **bereits erledigt**, siehe `<code_context>` unten.
  3. Neustartfestigkeit — der `MINUTEN`-Deckel muss 14 Tage tragen und einen Hostneustart bzw.
     eine abgebrochene SSH-Sitzung überleben.
- **D-16:** Beobachtbarkeitsgrenzen aus dem Ernstfall (NVS trägt nur das letzte Ereignis, der
  Beweis-String ist eine Momentaufnahme kein Verlauf, die Restlaufzeit des 24h-Fensters ist
  nirgends ablesbar) gehören dokumentiert in die Auswertung — SOAK-01 trägt damit SOAK-04 mit.

### Claude's Discretion

- Form des SOAK-01-Belegs (Konfigurationsauszug, Abfrage des ältesten aufbewahrten Zustands,
  Ablageort im Repo)
- Name, ID und Typ der Abweichungs-Entity aus D-05 (Zahl/Bool/Text)
- Ablageort und Dateiname des Ausfallberichts und des Rohmitschnitts
- Zuschnitt und Reihenfolge der Pläne innerhalb der Phase
- Wie die Neustartfestigkeit aus D-15.3 hergestellt wird (systemd, `nohup` mit Wächter,
  Cron-Wiederanlauf)

**Leitlinie:** Was ohne Verlust im Eltern-Repo lösbar ist, gehört dorthin — was ins Kind-Repo
muss, geht später an Upstream und wird entsprechend geschrieben.

### Deferred Ideas (OUT OF SCOPE)

- Härtung gegen den Hänger selbst (gehört nach Phase 5)
- Ratenbegrenzung und `given_up` bleiben unbelegt (Folge von D-02)
- Vollständige Parser-Verifikation gegen `usbhid-ups -DDDDD` (Phase 4)
- Blocker A1/A2 aus STATE.md (USB-Host-Client-API-Audit, `ASSERTION_LEVEL`) — weiterhin keiner
  Phase zugeordnet, **nicht** eigenmächtig in dieser Phase mitzunehmen
- HA-Alarmierung auf `given_up` umstellen — außerhalb dieses Repos
- Wortlaut von RECOV-05 korrigieren — Nachzug bei PROJECT.md/REQUIREMENTS.md, kein Phase-2-Code
</user_constraints>

<phase_requirements>
## Phase Requirements

| ID | Description | Research Support |
|----|-------------|------------------|
| SOAK-01 | HA-Recorder-Aufbewahrung nachweislich ≥14 Tage (Projekt: ≥20) vor Fristbeginn | `## HA-Recorder-Aufbewahrung`: offizielle Defaults, Belegmethode per SQL-Abfrage statt Annahme |
| SOAK-02 | Robustheits-Stand läuft produktiv, alle Diagnose-Entities liefern Werte | `## Rollout am Einzelgerät`: Ist bereits faktisch erfüllt (Flash vom 25.08., Baseline in `01-UAT.md`) — verbleibende Arbeit ist der Re-Flash nach den Firmware-Änderungen dieser Phase |
| HID-01 | Geklärt, ob Report `0x22` antwortet; Lesepfad ergänzt oder Zeile `ausgelassen` | `## Report 0x22`: STALL- vs. Timeout-Unterscheidung im Transport bereits verifiziert im Code |
| HID-02 | Zurückgestellte Geräteprüfungen der Tasks 6, 7, 8, 8a, 10, 11 durchgeführt | `## Deferred Device Checks`: Tabelle mit Beobachtungsgegenstand je Task |
| HID-03 | `./tests/hid_coverage_test.sh` läuft grün | `## Deferred Device Checks`: Prüfer-Mechanik, was ihn grün macht |
| HID-04 | `docs/nut-variablen-abgleich.md` und `docs/offene-punkte.md` auf Schlussstand | `## NUT-Variablen-Abgleich`: kanonische Variablennamen aus offizieller NUT-Doku |
</phase_requirements>

## Summary

Diese Phase ist überwiegend eine **Belegphase**, kein Neubau: der Robustheits-Stand ist bereits
einmal geflasht (25.08., `f54bb6535670`), der Ernstfall hat die Erholungsleiter im Feld bestätigt,
und der HID-Deckungsprüfer hat noch genau einen offenen Befund (`0x22`). Recherche-Aufwand lohnt
sich dort, wo eine Behauptung sonst unbelegt bliebe: die HA-Recorder-Aufbewahrung (SOAK-01), das
Antwortverhalten von Report `0x22` (HID-01) und die kanonischen NUT-Variablennamen (HID-04). Für
alle drei liefert dieses Dokument geprüfte, zitierfähige Grundlagen statt Vermutung.

Der wichtigste Einzelbefund: **der ESP32-USB-Transport unterscheidet bereits heute STALL von
Timeout** (`transport_esp32.cpp:104-115`, `control_transfer_status_to_err()`). Ein `GET_REPORT` auf
`0x22`, das der Vendor-Deskriptor nicht kennt, sollte ein schnelles `USB_TRANSFER_STATUS_STALL` →
`ESP_ERR_INVALID_RESPONSE` liefern — schnell und eindeutig, kein 15-Sekunden-Timeout. Damit lässt
sich am Gerät in einem einzigen Poll-Zyklus unterscheiden: "Gerät stallt sofort" (Report existiert
nicht) gegen "Anfrage hängt/timeoutet" (Bug im Lesepfad oder Gerät gerade nicht erreichbar) gegen
"`ESP_OK` mit plausiblen Daten" (Report existiert). Das ist keine neue Erkenntnis, die einen
zusätzlichen Baustein braucht — es ist bereits vorhandene Infrastruktur, die der neue Lesezweig nur
nutzen und loggen muss.

Für SOAK-01 bestätigt die offizielle Home-Assistant-Dokumentation den in Phase-1-Recherche
vermuteten Default (`purge_keep_days: 10`) und liefert außerdem einen Weg, die *tatsächliche*
Aufbewahrungstiefe **aus HA selbst** zu belegen statt nur die Konfiguration zu zitieren: die
offizielle `sql:`-Integration kann `MIN(last_updated_ts)` der ältesten noch gespeicherten
Zustandsänderung einer Diagnose-Entity als eigenen Sensor ausgeben — ein Nachweis, der mit der
Zeit selbst mitwächst, nicht nur eine Momentaufnahme der Konfigurationsdatei.

Für HID-04 liefert die offizielle NUT-Entwicklerdokumentation die exakten Variablennamen und
-bedeutungen, gegen die `docs/nut-variablen-abgleich.md` abgeglichen werden kann, statt sich auf
die vorhandene `upsc`-Referenzausgabe allein zu verlassen.

Für den Rollout (SOAK-02) liegt der eigentliche Wert der Recherche nicht in externer
ESPHome-OTA-Doku — die deckt Rollback/Sicherheit kaum ab —, sondern im bereits vorhandenen
`upload.sh`-Mechanismus aus Phase 1 (Exitcode-Systematik, SHA-Beleg über Entity). Es gibt hier
nichts Neues zu bauen, nur korrekt zu reihen: Firmware-Änderungen zuerst, letzter Flash zuletzt,
Tag 0 danach.

**Primary recommendation:** Diese Phase in drei Plänen bauen — (1) Firmware-Änderungen und
Gerätetermin (0x22-Lesezweig speculativ, provozierter Netzausfall, alle Task-6/7/8/8a/10/11-Prüfungen,
Re-Flash-Entscheidung), (2) SOAK-01-Beleg und `ausfall-mitschnitt.sh`-Härtung (unabhängig vom
Gerätetermin, kann vorher oder parallel laufen), (3) Dokumentations-Schlussstand und Tag-0-Ausrufung
(hängt an beiden vorigen). Plan 2 hat keine Gerätabhängigkeit und kann zuerst fertig werden.

## Architectural Responsibility Map

| Capability | Primary Tier | Secondary Tier | Rationale |
|------------|-------------|----------------|-----------|
| Report-`0x22`-Lesezweig | Kind-Repo (`protocol_eaton.cpp`) | — | Gerätespezifisches HID-Parsing gehört zur Protokollschicht, nicht ins Eltern-Repo |
| Abweichungs-Entity (D-05) | Kind-Repo (Sensorregistrierung) + Eltern-Repo (YAML-Instanziierung) | — | Folgt dem etablierten Muster aller bestehenden Diagnose-Entities |
| HA-Recorder-Konfiguration | Externe Instanz (Home Assistant, nicht Teil dieses Repos) | Eltern-Repo (Beleg-Dokument) | `recorder:` lebt in der HA-`configuration.yaml` des Anwenders; dieses Repo dokumentiert nur den Beleg |
| `tools/ausfall-mitschnitt.sh` | Eltern-Repo (Bash/Python-Tooling) | Host-Betriebssystem (systemd, für Neustartfestigkeit) | Läuft außerhalb des Geräts, auf der Kiste, die den Web-Server abfragt |
| `docs/nut-variablen-abgleich.md`, `docs/offene-punkte.md` | Eltern-Repo (Dokumentation) | — | Reiner Doku-Abgleich, kein Code |
| NUT-Variablenmapping (`nut_server.cpp`) | Kind-Repo | — | Bereits vollständig für die exportierten Variablen; diese Phase ändert daran nichts, nur die Doku |
| Provenienzkette (Tag 0) | Eltern-Repo (`upload.sh`, `build.sh`) | Kind-Repo (Commit-SHA) | Bereits aus Phase 1 fertig; diese Phase nutzt sie nur |

## Standard Stack

**Diese Phase installiert keine neuen Abhängigkeiten.** Sie nutzt ausschließlich bereits
vorhandene Bausteine: ESPHome 2026.8.0 / ESP-IDF 5.5.5 (Kind-Repo), Bash + Python 3 Standardbibliothek
(Eltern-Repo-Tooling), und externe, bereits betriebene Software (Home Assistant Recorder, NUT via
`usbhid-ups`) als Referenz bzw. Konfigurationsziel — keine davon wird von diesem Repo aus installiert
oder verwaltet.

### Core (bereits vorhanden, keine neue Installation)

| Komponente | Version | Zweck | Fundstelle |
|---|---|---|---|
| ESPHome `debug:`-Komponente | 2026.8.0 | Heap/Loop-Diagnose, bereits verdrahtet | `eaton-ellipse-eco.yaml:154,325,454` |
| `CAPACITY_LIMIT_SETTING_REPORT_ID` | — | Konstante `0x22` existiert bereits in `protocol_eaton.h:86`, wird heute nur zum Schreiben benutzt | `protocol_eaton.cpp:877-899` |
| `control_transfer_status_to_err()` | — | Bildet `USB_TRANSFER_STATUS_STALL` bereits auf `ESP_ERR_INVALID_RESPONSE` ab, getrennt von `ESP_ERR_TIMEOUT` | `transport_esp32.cpp:104-115` |
| Home Assistant `sql:`-Integration | — (offizielle HA-Integration) | Kann `MIN(last_updated_ts)` aus der `states`-Tabelle als Sensor exponieren — Beleg für SOAK-01 direkt aus HA | [CITED: home-assistant.io/integrations/sql] |

### Package Legitimacy Audit

**Entfällt.** Diese Phase führt keine neuen Fremdabhängigkeiten ein — weder im Kind-Repo (C++,
kein neuer Header/Library-Import), noch im Eltern-Repo (kein `pip install`, kein `npm install`).
`tools/ausfall-mitschnitt.sh` bleibt bei Bash + `python3` Standardbibliothek (bereits Konvention,
siehe `TOOL-03`). Die einzige zusätzliche externe Abhängigkeit ist eine bereits vorhandene,
offizielle Home-Assistant-Kernintegration (`sql:`), keine PyPI/npm-Fremdpaket.

## Architecture Patterns

### System-Diagramm: Ablauf des Gerätedurchgangs

```
                         ┌─────────────────────────────┐
                         │  Vorbereitung (kein Gerät)   │
                         │  - 0x22-Lesezweig bauen      │
                         │  - Abweichungs-Entity in YAML│
                         │  - committen (D-16 Pflicht)  │
                         └──────────────┬──────────────┘
                                        │ build.sh compile (Exitcode 0)
                                        ▼
                         ┌─────────────────────────────┐
                         │   Flash 1: ./upload.sh       │
                         │   SHA-Beleg über Entity      │
                         │   (Exitcode 0 erwartet)      │
                         └──────────────┬──────────────┘
                                        │
                 ┌──────────────────────┼───────────────────────┐
                 ▼                      ▼                       ▼
        ┌─────────────────┐   ┌──────────────────┐   ┌────────────────────┐
        │ 0x22 beobachten │   │ Netzausfall (D-01)│   │ Alle Entities auf   │
        │ STALL(schnell)  │   │ on_battery=true → │   │ Wert prüfen (kein   │
        │  = "ausgelassen"│   │ charging=true     │   │ "unknown") -> SOAK02│
        │ TIMEOUT/Daten   │   │ → binary_sensor:  │   └────────────────────┘
        │  = weiter unten │   │   on_battery,     │
        └────────┬────────┘   │   charging (10/11)│
                 │             └──────────────────┘
     ┌───────────┴───────────┐
     ▼                       ▼
"ausgelassen"          "0x22 antwortet"
 Zeile in TSV auf        → Abweichungs-Entity zeigt
 Status setzen,           |0x08 - 0x22| an
 kein 2. Flash nötig      → ggf. 2. Flash zum
 (Stand von Flash 1        Entfernen des toten Zweigs
  trägt Tag 0)             oder Behalten (D-05 additiv)
     │                       │
     └───────────┬───────────┘
                 ▼
      ┌──────────────────────────┐
      │ hid_coverage_test.sh grün │
      │ docs/*.md auf Schlussstand│
      └─────────────┬────────────┘
                     ▼
      ┌──────────────────────────┐
      │ HA-Recorder ≥20 Tage      │
      │ belegt (SQL-Sensor-Query) │
      │  — unabhängig vom Gerät,  │
      │  vor Tag 0 abgeschlossen  │
      └─────────────┬────────────┘
                     ▼
      ┌──────────────────────────┐
      │ Tag 0 ausrufen:           │
      │ Datum + laufende SHA      │
      │ (letzter Flash!)          │
      └──────────────────────────┘
```

### Pattern 1: STALL-vs-Timeout als Entscheidungskriterium für "antwortet nicht"

**Was:** Ein `GET_REPORT`-Control-Transfer auf eine dem Deskriptor unbekannte Report-ID endet nach
USB-HID-Spezifikation typischerweise mit einem Protocol-STALL auf dem Control-Endpoint — das ist
die vom Standard vorgesehene Art, "unsupported request" zu signalisieren, und es ist eine
*schnelle*, definitive Antwort (das Gerät antwortet, nur ablehnend), kein Ausbleiben jeder Antwort.
[CITED: allgemeine USB-Verhaltensbeschreibung, Community-/Kernel-Quellen zu HID GET_REPORT-Stalls]
Ein echtes Time-out (keine Antwort binnen `protocol_timeout_ms_`) ist davon zu unterscheiden — es
deutet auf einen hängenden Transfer, eine Verbindungsstörung oder einen Bug im Lesepfad hin, nicht
auf "Report existiert nicht".

**Warum das hier zählt:** Dieses Repo hat die Unterscheidung bereits gebaut, bevor diese Phase
begonnen hat — nicht als neue Recherche-Erkenntnis, sondern als bestehender Code:

```cpp
// Source: esphome-components/components/ups_hid/transport_esp32.cpp:104-115
static esp_err_t control_transfer_status_to_err(usb_transfer_status_t status) {
    switch (status) {
        case USB_TRANSFER_STATUS_COMPLETED:
            return ESP_OK;
        case USB_TRANSFER_STATUS_NO_DEVICE:
            return ESP_ERR_NOT_FOUND;
        case USB_TRANSFER_STATUS_STALL:
            return ESP_ERR_INVALID_RESPONSE;   // <- unterscheidbar von TIMEOUT
        case USB_TRANSFER_STATUS_CANCELED:
            return ESP_ERR_INVALID_STATE;
        default:
            return ESP_FAIL;
    }
}
```

**Wann anwenden:** Der neue `0x22`-Lesezweig (D-04) sollte den konkreten `esp_err_t`-Rückgabewert
von `hid_get_report()` mitloggen (nicht nur bool Erfolg/Misserfolg), damit am Gerät im ersten
Poll-Zyklus zwischen drei Fällen unterschieden werden kann:

| Beobachtung | Bedeutung | Folge für HID-01 |
|---|---|---|
| `ESP_ERR_INVALID_RESPONSE` (STALL), schnell | Gerät lehnt den Report explizit ab — existiert nicht | Zweig raus, Tabellenzeile `ausgelassen` mit Begründung „Report 0x22 antwortet nicht, nur Schreibpfad" (D-04) |
| `ESP_ERR_TIMEOUT`, nach voller `protocol_timeout_ms_` | Unklar — könnte Verbindungsproblem oder Lesepfad-Bug sein, **nicht** beweisend für "existiert nicht" | Nicht vorschnell als „ausgelassen" werten; erneut versuchen, ggf. mit `read_hid_report()`-Fallback auf Input-Report prüfen (die bestehende Zwei-Versuchs-Logik greift bereits) |
| `ESP_OK` mit plausiblen Daten (Wert 0-100, wie `0x08`) | Report existiert und antwortet | Lesezweig bleibt, Abweichungs-Entity wird aktiv (D-05) |

Da `read_hid_report()` (siehe `protocol_eaton.cpp:432-472`) bereits zwei Versuche macht (erst
`HID_REPORT_TYPE_FEATURE`, dann `HID_REPORT_TYPE_INPUT`) und beide bis zu `protocol_timeout_ms_`
warten können, ist der Timeout-Fall im ungünstigsten Fall bis zu ~2×15s teuer — das ist exakt die
in D-07 bereits verankerte Begründung, `0x22` als letzten Report zu fragen: ein einzelner
timeoutender Report darf die budgetkritischen Reports (`0x01`, `0x06`, `0x08`) nicht verdrängen.

### Pattern 2: Beleg statt Behauptung — auch für SOAK-01

**Was:** Ein SQL-Sensor über die offizielle HA-`sql:`-Integration kann den ältesten noch
gespeicherten Zeitstempel einer Diagnose-Entity direkt aus der laufenden `states`-Tabelle
exponieren.

```yaml
# Source: https://www.home-assistant.io/integrations/sql/ (offizielle HA-Doku, Format angepasst)
sql:
  - name: "SOAK-01 aeltester Zustand USV-Diagnose"
    query: >
      SELECT MIN(states.last_updated_ts) AS oldest
      FROM states
      LEFT JOIN states_meta ON states.metadata_id = states_meta.metadata_id
      WHERE states_meta.entity_id = 'sensor.freier_interner_heap'
    column: "oldest"
    unit_of_measurement: "s"
```

**Wann anwenden:** Vor Tag 0 einmalig ausführen (Entwicklertools → Vorlagen oder als temporärer
Sensor), das Ergebnis zusammen mit dem `recorder:`-Konfigurationsauszug (`purge_keep_days: 20`) im
Repo dokumentieren. Das erfüllt „belegt, nicht angenommen" (D-13) direkter als ein bloßer
Konfigurationsauszug: es zeigt, dass HA zum Zeitpunkt der Prüfung tatsächlich mindestens X Tage alte
Zustände hält — Konfiguration *und* Wirkung, nicht nur Absicht. **Diese Prüfung findet außerhalb
dieses Repos statt** (in der HA-Instanz des Anwenders); dieses Repo dokumentiert nur das Ergebnis
und ggf. den `recorder:`-Konfigurationsschnipsel als Referenz.

**Praktikablere Variante ohne SQL-Integration:** Falls der Anwender keine dauerhafte SQL-Sensor-
Entity anlegen will, genügt eine einmalige manuelle Abfrage über HA Studio Code Server / die
`sqlite3`-CLI direkt gegen `home-assistant_v2.db` (`SELECT MIN(last_updated_ts) FROM states ...`)
mit Zeitstempel und Ergebnis im Beleg-Dokument. Beide Wege sind gleichwertig für den Nachweis;
welcher gewählt wird, ist Claude's Discretion.

### Recommended Project Structure (Ergänzung, keine Neustrukturierung)

```
docs/
├── nut-variablen-abgleich.md          # HID-04: Korrektur battery.charge.low-Zeile
├── offene-punkte.md                   # HID-04: zwei veraltete Abschnitte korrigieren
├── hid-robustheit/
│   ├── ausfall-2026-08-25-mitschnitt.log.gz   # bereits abgelegt (afd7a85)
│   └── ausfall-<datum>-bericht.md             # NEU: eigener Ausfallbericht (D-03)
└── soak-01-recorder-nachweis.md       # NEU: Konfigurationsauszug + SQL-Belegabfrage
tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv   # Zeile 0x22: Status nach Gerätebefund setzen
```

### Anti-Patterns to Avoid

- **Aus `conn=1 proto=1 dev=1` im Ernstfall-String auf einen durchgehenden Verbindungserhalt
  schließen** — der String ist eine Momentaufnahme am *Ende* der Fehlerserie
  (`ups_hid.cpp:929-955`), kein Verlauf. Ein zwischenzeitlicher Abriss mit Wiederkehr erzeugt
  dieselbe Signatur (bereits in CONTEXT.md korrigiert, hier als Anti-Pattern für den
  Ausfallbericht wiederholt, damit es nicht erneut passiert).
- **`ESP_ERR_TIMEOUT` bei `0x22` als „existiert nicht" werten** — nur `ESP_ERR_INVALID_RESPONSE`
  (STALL) ist dafür beweiskräftig; ein Timeout ist mehrdeutig (siehe Pattern 1).
- **Jede `### abgerissen`-Marke aus `ausfall-mitschnitt.sh` als Geräteneustart lesen** — das
  eigene `curl --max-time 300` beendet jede Sitzung nach 300s planmäßig; das ist keine
  Störung. Siehe `## Common Pitfalls` unten für die Unterscheidung per `curl`-Exitcode.
- **HA-Recorder-Aufbewahrung aus der `configuration.yaml` zitieren, ohne die tatsächliche
  Datenverfügbarkeit zu prüfen** — eine nachträglich geänderte Einstellung sagt nichts darüber,
  wie weit die *bereits gespeicherten* Daten zurückreichen. Erst die SQL-Abfrage schließt diese
  Lücke.

## Don't Hand-Roll

| Problem | Don't Build | Use Instead | Why |
|---|---|---|---|
| Nachweis der HA-Aufbewahrungstiefe | Eigenes Skript, das per REST-API Statistiken abfragt | Offizielle `sql:`-Integration mit `MIN(last_updated_ts)` | Bereits Kernbestandteil von HA, per SQLAlchemy an dieselbe Recorder-DB angebunden, keine neue Abhängigkeit |
| Unterscheidung "Report existiert nicht" vs. "Lesepfad hängt" | Eigene Heuristik über Wiederholversuche/Zeitmessung | Vorhandene `control_transfer_status_to_err()`-Abbildung (STALL ≠ TIMEOUT) auslesen und loggen | Die Unterscheidung existiert bereits auf Transportebene; sie muss nur bis in den Lesezweig durchgereicht werden |
| Erkennung echter Verbindungsabbrüche im Dauermitschnitt | Eigene Heuristik über Datenlücken im Log | `curl`-Exitcode nach jeder `/events`-Sitzung auswerten (28 = planmäßiges `--max-time`, alles andere = echte Störung) | `curl` liefert diese Unterscheidung bereits über seinen Exitcode; das Skript muss ihn nur festhalten |
| Kanonische NUT-Variablennamen | Eigene Namenskonvention oder Vermutung aus vorhandener `upsc`-Ausgabe allein | Offizielle NUT-Entwicklerdokumentation (`_variables.html`) als Referenz | Vermeidet stille Abweichungen von der Spezifikation, die erst bei einem anderen NUT-Client auffallen würden |

**Key insight:** Diese Phase braucht praktisch keinen neuen Mechanismus — jedes offene Problem hat
bereits eine vorhandene, offizielle oder codierte Lösung. Der Recherche-Wert liegt darin, das zu
*belegen*, nicht darin, etwas Neues zu entwerfen.

## Common Pitfalls

### Pitfall 1: `ausfall-mitschnitt.sh` markiert planmäßige Sitzungsenden als Geräteneustart

**What goes wrong:** `--auswerten` betitelt jede `### abgerissen`-Zeile als „Verbindungsabbrüche
(Neustart des Geräts?)". Über 14 Tage bei 300s-Sitzungen sind das rund **4.000** solcher Marken,
die den seltenen echten Abriss unauffindbar machen (bereits am 25.08. belegt: vier Marken exakt
5:00 auseinander ohne jeden Geräteneustart).

**Why it happens:** Das Skript startet nach jedem `curl --max-time 300`-Ablauf eine neue Sitzung
und schreibt die Marke unabhängig vom *Grund* des Sitzungsendes.

**How to avoid:** `curl`s eigenen Exitcode nach der Pipeline festhalten (mit `set -o pipefail`
bereits gesetzt, der Exitcode der Pipeline ist bei `pipefail` der erste ungleich Null in der Kette
— verifiziert):

| `curl`-Exitcode | Bedeutung | Ist das ein echter Abriss? |
|---|---|---|
| `28` | Operation timeout — die gesetzte `--max-time`-Frist wurde erreicht | **Nein** — planmäßiges Sitzungsende |
| `7` | Failed to connect to host | Ja — Gerät nicht erreichbar |
| `18` | Partial file — Transfer wurde mittendrin abgebrochen | Ja — echter Abriss während der Sitzung |
| `52` | Empty reply from server | Ja — Verbindung brach serverseitig ab |
| `56` | Failure in receiving network data | Ja — Übertragungsfehler |

[VERIFIED: curl(1) man page, Exitcodes lokal nachgeschlagen] Die Marke sollte den Exitcode
mitschreiben (`echo "### abgerissen $(date -Iseconds) curl_rc=${rc}"`), und `--auswerten` sollte
nur `curl_rc` ≠ `28` als „möglicher Geräteneustart" ausweisen.

**Warning signs:** Marken, die exakt im Abstand von `MINUTEN`×60 bzw. der `--max-time`-Konstante
auftreten, sind praktisch immer planmäßig, nicht ereignisgetrieben.

### Pitfall 2: `.gitignore` für `ausfall-*.log` — bereits erledigt, nicht erneut planen

**What goes wrong:** D-15.2 verlangt, dass ein mehrere-GiB-Protokoll nicht versehentlich committet
wird. Ein Blick ins Repo zeigt: **das ist bereits erledigt.**

```
# .gitignore, seit Commit afd7a85 (2026-08-25)
ausfall-*.log
```

Das deckt das Default-Ablagemuster von `ausfall-mitschnitt.sh`
(`ausfall-$(date +%Y%m%d-%H%M%S).log`) bereits ab. [VERIFIED: `.gitignore` im Repo, Commit-Historie]

**Why it happens (als Planungsrisiko):** Ohne diesen Check würde ein Plan diese Auflage erneut
als offene Aufgabe einplanen und Zeit auf etwas Erledigtes verwenden.

**How to avoid:** Im Plan nur noch prüfen, ob ein *abweichender* Ablageort (per Kommandozeilen-
Parameter) ebenfalls unter ein Ignore-Muster fällt — der Default ist bereits sicher.

### Pitfall 3: Zwei-Versuchs-Timeout-Kosten bei `0x22` unterschätzen

**What goes wrong:** `read_hid_report()` probiert bei jedem Fehlschlag zusätzlich
`HID_REPORT_TYPE_INPUT` — bei einem echten Timeout (kein STALL) kostet das im ungünstigsten Fall
zweimal `protocol_timeout_ms_` (Default 15s je Versuch, durch `loop_budget_remaining()` gekürzt).

**Why it happens:** Die Fallback-Logik ist für Geräte gedacht, die einen Report nur als Input statt
Feature anbieten — sie unterscheidet nicht zwischen "Feature-Report existiert nicht" (STALL, schnell)
und "Feature-Report antwortet nicht" (Timeout, langsam).

**How to avoid:** D-07 (letzter Report im Zyklus) fängt das bereits strukturell ab. Zusätzlich:
loggen, ob der erste Versuch (Feature) bereits ein STALL liefert — dann lohnt sich der zweite
Versuch (Input) wahrscheinlich nicht (ein Vendor-Deskriptor, der `0x22` nicht kennt, kennt es meist
auch nicht als Input-Report), aber die bestehende Logik sollte aus Konsistenzgründen nicht
sonderbehandelt werden, nur beobachtet.

**Warning signs:** Ein einzelner Poll-Zyklus dauert nach Einbau des `0x22`-Zweigs spürbar länger
als vorher (Baseline: Loop Time 986-1838ms, siehe `01-UAT.md` Test 8) — das wäre ein Hinweis auf
Timeout statt STALL.

### Pitfall 4: Speicherkosten der Diagnose-Entities über 20 Tage ungeprüft annehmen

**What goes wrong:** Die 20-Tage-Empfehlung aus der Phase-1-Recherche
(`.planning/research/SUMMARY.md:74`) bezieht sich auf die *Retention-Einstellung*, nicht auf
gemessenen Speicherbedarf. Community-Berichte zu HA-Datenbankwachstum schwanken zwischen ~50 und
~160 MB/Tag für *volle* HA-Installationen mit vielen häufig wechselnden Entities [CITED:
smarthomescene.com, szimnau.dk — Community-Erfahrungswerte, keine offizielle Kennzahl] — das ist
für die ~21 Diagnose-Entities dieses Projekts (10s-Poll-Intervall, viele davon selten wechselnde
Zähler) nicht direkt übertragbar.

**Why it happens:** Es gibt keine offizielle HA-Kennzahl „Bytes pro Entity pro Tag" — Wachstum
hängt an Änderungsfrequenz, Attributgröße und Datenbank-Engine. [CITED: home-assistant.io/
integrations/recorder — Dokumentation nennt keine Größenkennzahl]

**How to avoid:** Nicht schätzen, sondern **messen** — genau die Linie, die dieses Projekt bei
`tools/ausfall-mitschnitt.sh` bereits gezogen hat (6 MiB/h *gemessen*, nicht angenommen). Für
SOAK-01 genügt die Prüfung, dass 76 GB freier Speicher (bereits verifiziert, siehe unten) jede
plausible Größenordnung um Größenordnungen übersteigt — eine exakte Bytes/Tag-Zahl ist für diese
Phase nicht entscheidungsrelevant.

## Code Examples

### `0x22` spekulativ lesen — Einhängepunkt

```cpp
// Einhängepunkt: EatonProtocol::read_data(), nach dem bestehenden 0x08-Lesezweig,
// als letzter Report im Zyklus (D-07). CAPACITY_LIMIT_SETTING_REPORT_ID existiert
// bereits in protocol_eaton.h:86 -- kein neuer Report-ID-Konstante noetig.
HidReport capacity_limit_setting_report;
if (budget_reicht() && read_hid_report(CAPACITY_LIMIT_SETTING_REPORT_ID, capacity_limit_setting_report)) {
  parse_capacity_limit_setting_report(capacity_limit_setting_report, data);  // NEU
  any_report = true;
}
// Bei Fehlschlag: den konkreten esp_err_t aus hid_get_report() mitloggen (siehe
// Pattern 1), nicht nur das bool-Ergebnis von read_hid_report() -- sonst geht die
// STALL/TIMEOUT-Unterscheidung an genau der Stelle verloren, an der sie entschieden wird.
```

### HA-Belegabfrage (SQL-Sensor)

Siehe Pattern 2 oben — vollständiges YAML-Beispiel dort.

### `curl`-Exitcode in `ausfall-mitschnitt.sh` festhalten

```bash
# Nach der bestehenden Pipeline in tools/ausfall-mitschnitt.sh:
curl -s -N --connect-timeout 3 --max-time 300 "${zugang[@]}" "http://${geraet}/events" \
     | while IFS= read -r zeile; do printf '%s %s\n' "$(date +%H:%M:%S.%3N)" "$zeile"; done >> "$protokoll"
rc=$?   # dank "set -o pipefail" bereits der Exitcode von curl, falls curl fehlschlaegt
echo "### abgerissen $(date -Iseconds) curl_rc=${rc}" >> "$protokoll"
```

## State of the Art

| Old Approach | Current Approach | When Changed | Impact |
|---|---|---|---|
| `0x22` nur als Schreibpfad, Schwelle wird ausschließlich aus `0x08` gelesen | `0x22` zusätzlich spekulativ gelesen, additive Gegenprobe | Diese Phase (HID-01) | Schließt den letzten offenen Befund von `hid_coverage_test.sh`, ohne die bestehende `battery.charge_low`-Historie zu brechen |
| `battery.charge.low` in `nut-variablen-abgleich.md` als „Wert identisch" geführt | Als Vergleich zweier verschiedener Reports (`0x22` vs. `0x08`) ausgewiesen | Diese Phase (D-08/HID-04) | Macht sichtbar, dass diese Zeile bereits die stärkste vorhandene Gegenprobe zu D-05 ist |
| HA-Recorder-Aufbewahrung angenommen | Nachweislich per SQL-Abfrage belegt | Diese Phase (SOAK-01) | Verhindert, dass der 14-Tage-Nachweis durch einen 10-Tage-Default-Purge vorzeitig gelöscht wird |
| Nur HA-Entities als Beobachtungskanal | HA-Entities + `ausfall-mitschnitt.sh`-Dauermitschnitt als zweiter Kanal | Diese Phase (D-14) | Behebt die dreimal wiederholte Lücke „Ursache unbelegt, kein Logmitschnitt" |

**Deprecated/outdated:**
- Die Annahme, `usbhid-ups`s Wahl von `0x22` über `0x08` sei ein fachlicher Vorrang, ist durch die
  Phase-1.5-Recherche (siehe D-05-Begründung in CONTEXT.md) widerlegt — sie ist ein Artefakt der
  First-Wins-Regel in `hid_ups_walk()`, kein Wahrheitsanspruch.

## Assumptions Log

| # | Claim | Section | Risk if Wrong |
|---|-------|---------|---------------|
| A1 | Ein `GET_REPORT` auf `0x22` löst bei diesem Gerät ein STALL aus (nicht Timeout oder falsche Daten), wenn der Report nicht existiert | Pattern 1 | Falls das Gerät stattdessen einen Timeout liefert (kein STALL), verlängert sich der Poll-Zyklus wie in Pitfall 3 beschrieben, aber die Unterscheidungslogik bleibt trotzdem gültig — nur langsamer. Kein Blocker, nur ein Zeitkostenrisiko |
| A2 | Community-Werte zu HA-Datenbankwachstum (50-160 MB/Tag für volle Installationen) sind für die Größenordnungsabschätzung dieses Projekts (21 Entities, 10s-Poll) grob übertragbar | Pitfall 4 | Sehr gering — selbst eine 10x-Überschätzung bliebe weit unter den 76 GB freiem Speicher; keine Handlungsrelevanz |
| A3 | Ein STALL-Antwort ist grundsätzlich schneller als der volle `protocol_timeout_ms_` (15s) — auf Hardware-Ebene ist ein Protocol-STALL eine sofortige Handshake-Antwort, kein Warten auf Daten | Pattern 1, Pitfall 3 | Falls die ESP32-USB-Host-Stack-Implementierung STALL intern dennoch erst nach einer Wartezeit meldet, bliebe die Unterscheidung STALL-vs-TIMEOUT trotzdem gültig (unterschiedlicher `esp_err_t`), nur der Zeitvorteil entfiele |

**Wenn diese Tabelle leer wäre:** Wäre sie nicht — A1 und A3 betreffen den Kern von HID-01 und
sollten im Gerätetermin selbst durch Beobachtung (Log-Zeitstempel um den `0x22`-Poll) verifiziert
werden, nicht nur angenommen bleiben.

## Open Questions

1. **Löst `0x22` bei diesem konkreten Gerät tatsächlich ein STALL aus, oder etwas anderes?**
   - What we know: Der Deskriptor deklariert `0x22` als eigenständiges Feature-Usage auf MGEs
     Herstellerseite (`0xFFFF`, Usage `0x4D`) — das Gerät *kennt* das Register, weil der
     Schreibpfad (`set_remaining_capacity_limit()`) bereits erfolgreich darauf schreibt
     (Commit `cf1a42c`, zwei verifizierte Schreib-Lese-Umläufe).
   - What's unclear: Ob ein Feature-Report, der geschrieben werden kann, deshalb auch lesbar ist
     — HID erlaubt asymmetrische Feature-Reports (nur `Set`, kein `Get`, oder umgekehrt), und
     `docs/offene-punkte.md` (Task 8b) hält genau das als offene Vorbedingung fest.
   - Recommendation: Das ist genau die Frage, die D-04 im Gerätetermin beantwortet — kein
     Recherche-Gap, sondern der Kern der geplanten Beobachtung. Diese Recherche liefert nur das
     Werkzeug (STALL-vs-Timeout-Unterscheidung), um die Beobachtung eindeutig auszuwerten.

2. **Erreicht die tatsächlich schon gespeicherte HA-Historie am Tag der Prüfung wirklich ≥20 Tage,
   oder wurde `purge_keep_days` erst kürzlich erhöht?**
   - What we know: Ein reiner Konfigurationsauszug zeigt nur die *aktuelle Einstellung*, nicht ob
     sie schon lange genug gilt, um tatsächlich 20 Tage Historie zu halten.
   - What's unclear: Seit wann `purge_keep_days` in der HA-Instanz des Anwenders auf dem
     gewünschten Wert steht.
   - Recommendation: Die SQL-Abfrage aus Pattern 2 beantwortet das direkt — sie zeigt, wie weit
     die *tatsächlich gespeicherten* Daten zurückreichen, unabhängig davon, seit wann die
     Einstellung gilt. Falls die Abfrage weniger als 20 Tage zurückreicht, obwohl
     `purge_keep_days: 20` konfiguriert ist, bedeutet das lediglich, dass die Einstellung erst vor
     kurzem geändert wurde — die Historie wächst dann von selbst nach.

## Environment Availability

| Dependency | Required By | Available | Version | Fallback |
|------------|------------|-----------|---------|----------|
| systemd (Nutzer-Linger) | D-15.3, Neustartfestigkeit von `ausfall-mitschnitt.sh` | ✓ | systemd 252 | `nohup` + Cron-Wächter, falls kein systemd-Zugriff auf der Zielkiste |
| Docker | `build.sh`/`upload.sh` (bereits Phase-1-Infrastruktur) | ✓ | vorhanden | — |
| Freier Speicherplatz (Hostkiste für Dauermitschnitt) | D-14, 2 GiB über 14 Tage | ✓ | 76 GB frei (`df -h /`) | — |
| Home Assistant `sql:`-Integration | SOAK-01-Beleg (Pattern 2) | Nicht in diesem Repo prüfbar — externe HA-Instanz | — | Manuelle `sqlite3`-Abfrage gegen `home-assistant_v2.db` als gleichwertiger Ersatz |
| `curl` mit `--digest`-Unterstützung | `ausfall-mitschnitt.sh` (bereits im Einsatz) | ✓ | curl 7.88.1 | — |

**Missing dependencies with no fallback:** keine.

**Missing dependencies with fallback:** HA-`sql:`-Integration (falls der Anwender sie nicht
einrichten will) → manuelle SQLite-Abfrage liefert denselben Beleg ohne dauerhafte Sensor-Entity.

## Security Domain

### Applicable ASVS Categories

| ASVS Category | Applies | Standard Control |
|---------------|---------|-----------------|
| V2 Authentication | teilweise | `ausfall-mitschnitt.sh` verwendet bereits HTTP-Digest-Auth gegen den ESPHome-Web-Server (`--digest -u user:pass` aus `secrets.yaml`) — unverändert in dieser Phase |
| V3 Session Management | nein | Kein Session-Konzept in diesem Werkzeugkontext |
| V4 Access Control | nein | Keine neue Zugriffsebene eingeführt |
| V5 Input Validation | ja | Neuer `0x22`-Lesezweig muss dieselbe Längenprüfung wie bestehende Parser anwenden (`report.data.size() < N` vor jedem Byte-Zugriff — etabliertes Muster, siehe `parse_battery_capacity_report()`) |
| V6 Cryptography | nein | Keine neue Kryptografie; Digest-Auth ist bereits bestehende Infrastruktur, nicht Teil dieser Phase |

### Known Threat Patterns for diese Phase

| Pattern | STRIDE | Standard Mitigation |
|---------|--------|---------------------|
| Zu kurzer/garbled `0x22`-Report führt zu Out-of-Bounds-Lesezugriff beim Parsen | Tampering | Längenprüfung vor jedem Byte-Zugriff, exakt wie bei allen bestehenden `parse_*_report()`-Funktionen (`if (report.data.size() < N) { ESP_LOGW(...); return; }`) |
| Hängender `0x22`-Transfer verdrängt budgetkritische Reports und löst über Umwege einen Watchdog-Reset aus | Denial of Service | Bereits durch D-07 (letzter Report im Zyklus) und die bestehende `loop_budget_remaining()`-Mechanik mitigiert — keine neue Maßnahme nötig, nur korrekte Reihenfolge |
| `ausfall-mitschnitt.sh`-Protokoll enthält unbeabsichtigt sensible Werte (z. B. wenn künftig neue Entities Zugangsdaten spiegeln) | Information Disclosure | Für den aktuellen Entity-Bestand nicht der Fall (nur Betriebszustände, keine Secrets); bei künftigen neuen Diagnose-Entities prüfen, ob sie etwas Sensibles exponieren, bevor sie in den Dauermitschnitt aufgenommen werden |

Keine neue Angriffsfläche wird durch diese Phase strukturell eröffnet — sie ergänzt einen additiven
Lesezweig nach etabliertem Muster und ein Bash-Tooling ohne neue Netzwerk-Exposition (es fragt
denselben bereits authentifizierten `/events`-Endpunkt ab, den es schon kennt).

## Sources

### Primary (HIGH confidence)
- `esphome-components/components/ups_hid/transport_esp32.cpp:104-115` — `control_transfer_status_to_err()`, STALL-vs-TIMEOUT-Abbildung [VERIFIED: Codebase]
- `esphome-components/components/ups_hid/protocol_eaton.cpp:432-472` — `read_hid_report()`, Zwei-Versuchs-Logik [VERIFIED: Codebase]
- `esphome-components/components/ups_hid/protocol_eaton.h:75,86` — bestehende Report-ID-Konstanten `0x08`/`0x22` [VERIFIED: Codebase]
- `.gitignore` Commit `afd7a85` — `ausfall-*.log` bereits ignoriert [VERIFIED: Codebase/git log]
- `curl(1)` man page — Exitcodes 7/18/28/52/56 [VERIFIED: lokale man-Page]
- systemd/Docker/Freier-Speicher-Check — lokale Umgebungsprüfung [VERIFIED: `systemctl --version`, `df -h`]

### Secondary (MEDIUM confidence)
- https://www.home-assistant.io/integrations/recorder/ — `purge_keep_days` Default 10, `auto_purge`, `commit_interval` [CITED]
- https://www.home-assistant.io/integrations/sql/ — `sql:`-Integration, Beispielkonfiguration [CITED]
- https://networkupstools.org/docs/developer-guide.chunked/_variables.html — kanonische NUT-Variablennamen [CITED]
- https://esphome.io/components/ota/, https://esphome.io/components/safe_mode/ — OTA-Rollback-Mechanik, Safe Mode [CITED]
- `.planning/research/SUMMARY.md` (Phase-1-Recherche) — Ursprung der 20-Tage-Empfehlung, `purge_keep_days`-Default bereits dort vermutet [CITED: interne Vorrecherche]

### Tertiary (LOW confidence)
- Community-Werte zu HA-Datenbankwachstum (smarthomescene.com, szimnau.dk) — nicht offiziell, nur Größenordnung [siehe Assumptions Log A2]
- Allgemeine Aussagen zu USB-HID-GET_REPORT-STALL-Verhalten aus Foren/Kernel-Mailinglisten — plausibel und mit dem Code-Verhalten konsistent, aber nicht geräteherstellerspezifisch verifiziert [siehe Assumptions Log A1, A3]

## Metadata

**Confidence breakdown:**
- HA-Recorder-Beleg (SOAK-01): HIGH — offizielle Doku plus im Code bereits vorhandener SQL-Integrationsweg
- Report-0x22-Unterscheidung (HID-01): MEDIUM-HIGH — Transportmechanik im eigenen Code verifiziert (HIGH), gerätespezifisches STALL-Verhalten noch unbeobachtet (Assumption, siehe A1/A3)
- NUT-Variablenabgleich (HID-04): HIGH — offizielle Entwicklerdokumentation direkt abgerufen
- Rollout/Provenienz (SOAK-02): HIGH — vollständig aus Phase-1-Infrastruktur, bereits ein Mal real durchgeführt
- Deferred Device Checks (HID-02/03): HIGH — direkt aus `docs/offene-punkte.md` und `01-UAT.md` extrahiert, keine externe Unsicherheit

**Research date:** 2026-08-26
**Valid until:** ~14 Tage (bis Tag 0 dieser Phase) — danach ist der Gerätezustand ohnehin neu zu
bewerten; die HA-/NUT-Doku-Referenzen sind stabil (ca. 90 Tage gültig, HA-Recorder-API ändert sich
selten grundlegend)

---

## Anhang: Deferred Device Checks (HID-02, HID-03)

Aus `docs/offene-punkte.md` extrahiert — exakt das, was jeder der sechs Tasks am Gerät noch
braucht, um als geprüft zu gelten:

| Task | Code-Änderung (bereits erledigt) | Was am Gerät noch zu prüfen ist |
|---|---|---|
| Task 6 | Report `0x0D` liest jetzt über benannte Konstante; Wert korrekt als `output.frequency.nominal` statt `input.frequency` geführt | Byte-Offset und Wert von `output.frequency.nominal` am realen Gerät ablesen und mit dem erwarteten Nennwert (50 Hz) vergleichen |
| Task 7 | Lesezweig für `ups.power.nominal` ergänzt (Bytes 1-2 von Report `0x0D`, `ConfigApparentPower`) | Den neuen Wert gegen die `usbhid-ups`-Referenz (`ups.power.nominal`) vergleichen; sechs Karteileichen-Begründungen in der Whitelist am Gerät nicht erneut prüfbar (Code-Review bereits abgeschlossen) |
| Task 8 | Drei neue Entities instanziiert: `sensor:output_voltage_nominal`, `number:start`, `text_sensor:battery_status` | In der ESPHome-Entity-Liste (HA oder `/events`) bestätigen, dass alle drei einen Wert liefern, nicht `unknown`/`NA` |
| Task 8a | Report `0x01` prüft auf 4 statt 3 Byte, Report `0x06` auf 6 statt 5 Byte | Bestätigen, dass beide Reports am Gerät weiterhin erfolgreich geparst werden (keine Regression durch die strengere Längenprüfung) — sichtbar als unveränderte `battery.charge`/`ACPresent`-Werte |
| Task 10 | `binary_sensor:on_battery` hat jetzt einen Zweig für Netzausfall | Netzstecker ziehen (D-01) und beobachten, dass `on_battery` auf `true` wechselt |
| Task 11 | `binary_sensor:charging` hat einen Zweig für `battery_status::CHARGING` | Nach dem Netzausfall wieder einstecken und beobachten, dass `charging` während des Ladevorgangs `true` zeigt |

**`./tests/hid_coverage_test.sh` wird grün, wenn:** die Zeilen zu `0x08` und `0x22` in
`tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv` einen definitiven Status tragen (`exportiert`
oder `ausgelassen` mit Begründung) — aktuell ist `0x22` (Zeile `UPS.PowerSummary.
RemainingCapacityLimitSetting`) bereits als `exportiert` mit Begründung „Nur Schreibpfad" geführt;
HID-01 entscheidet, ob diese Zeile so bleibt oder eine zusätzliche Lese-Zeile ergänzt wird. Der
Prüfer selbst (`tests/hid_coverage.py`) ändert sich nicht — er ist bereits fertig, das Ziel ist,
den einen verbleibenden inhaltlichen Befund zu schließen, nicht den Prüfer anzupassen.
