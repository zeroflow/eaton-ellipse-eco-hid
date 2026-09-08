---
task: 260908-r7f
title: "LED-Status und Charging-Entity korrigieren"
status: complete
date: 2026-09-08
commits:
  - "c6dc951 (esphome-components) — fix: charging-entity mit device_class battery_charging"
  - "8358bef (esphome-components) — fix: led zeigt bei voller batterie gruen statt gelb"
  - "dac48ee (Hauptrepo) — fix: battery_full_threshold in der eaton-konfiguration setzen"
  - "99fcd36 (Hauptrepo) — docs: teilstand von b-03 in der entity-klassen-notiz vermerken"
---

# Zusammenfassung

Zwei Anzeigefehler behoben, die beide im Normalbetrieb dauerhaft sichtbar waren: die Entity
„UPS Charging" zeigte in Home Assistant „Low" statt „Charging"/„Not charging", und die
Status-LED war im Netzbetrieb dauerhaft gelb statt bei voller Batterie grün zu wechseln.
Beide Fixes sind implementiert, per `./build.sh config` und den Projekttests geprüft — **kein
Compile, kein OTA-Upload**, das Produktivgerät wurde nicht angefasst.

## Was gemacht wurde

### Task 1 — `charging` bekommt `device_class: battery_charging`
Repo: `esphome-components` (Branch `fix/hid-robustheit`), Commit `c6dc951`.

`DEVICE_CLASS_BATTERY_CHARGING` zusätzlich aus `esphome.const` importiert und in
`BINARY_SENSOR_TYPES["charging"]["device_class"]` (`components/ups_hid/binary_sensor.py`)
eingesetzt. `on_battery` und `low_battery` tragen unverändert `DEVICE_CLASS_BATTERY` — dort
ist die Lesart on=Low korrekt. Kommentar über dem `charging`-Eintrag hält das WARUM fest.

Verifiziert: `grep`-Zählungen wie geplant (1× `battery_charging`, 2× `battery` für
on_battery/low_battery), `./build.sh config eaton-ellipse-eco.yaml` → `Configuration is
valid!`, `battery_charging` erscheint in der expandierten Konfiguration.

### Task 2 — LED zeigt bei voller Batterie grün statt gelb
Repo: `esphome-components` (Branch `fix/hid-robustheit`), Commit `8358bef`.

`ups_status_led`: neue Methode `battery_is_full()` (mit Latch `battery_full_latched_` und
Hysterese `BATTERY_FULL_HYSTERESIS = 2.0f`) fragt `ups_hid_->get_battery_level()` ab. Ein
NAN-Ladestand oder fehlender `ups_hid_` gilt als „nicht voll" (Latch wird gelöscht) — ein
Datenausfall meldet nie fälschlich grün. `evaluate_pattern()` liefert `CHARGING_SOLID` jetzt
nur noch, wenn `is_charging() && !battery_is_full()`; ist der Akku voll, fällt die Auswertung
auf `is_online()` durch (grün). Die drei höher priorisierten Zweige (`OFFLINE_SOLID`,
`CRITICAL_SOLID`, `BATTERY_WARNING`) sind unverändert. Schwelle `battery_full_threshold_`
(Default 99.0f) ist per Setter/Schema konfigurierbar und erscheint in `dump_config()`.
`ups_hid`/`protocol_eaton` nicht angefasst — das Rohsignal (`is_charging()`, binary_sensor
`charging`, NUT-Export) bleibt unverändert.

Verifiziert: alle sechs geplanten `grep`-Prüfungen bestehen (gefilterter `is_charging()`-Aufruf,
`std::isnan`, `<cmath>`, Setter-Namensgleichheit Header/Codegen), `./build.sh config` →
`Configuration is valid!`, `battery_full_threshold` erscheint in der expandierten
Konfiguration.

**Eine Abweichung von der geplanten Verifikation:** `grep -c 'battery_full_threshold'
components/ups_status_led/__init__.py` liefert **2**, nicht die geplanten `>= 3`. Ursache:
die Schema-Zeile referenziert die Konstante `CONF_BATTERY_FULL_THRESHOLD` (Grossbuchstaben),
nicht den literalen Kleinbuchstaben-String — exakt dasselbe Muster wie bei den beiden
bereits vorhandenen Schwellen `battery_low_threshold`/`battery_warning_threshold`, die mit
demselben `grep` ebenfalls nur 2 statt 3 Treffer liefern. Die Planannahme war hier ungenau,
kein Implementierungsfehler; die eigentliche Absicherung (Setter-Namensgleichheit
Header/Codegen, `CONF_BATTERY_FULL_THRESHOLD` an allen drei Stellen: Konstante, Schema,
Codegen) ist erfüllt und per `git diff` gegengeprüft.

### Task 3 — Schwelle in der Gerätekonfiguration benennen, ENT-01 nachführen
Repo: Hauptrepo (Branch `claude/eaton-nut-ups-bridge`), Commits `dac48ee` und `99fcd36`.

`eaton-ellipse-eco.yaml`: `battery_full_threshold: 99` unter `ups_status_led:` ergänzt (mit
Kommentar), direkt hinter `battery_warning_threshold: 50`. `.planning/notes/2026-09-05-ha-entity-klassen-befunde.md`:
datierter Nachtrag (2026-09-08, Quick-Task 260908-r7f) angehängt, nichts gelöscht oder
umgeschrieben. Der Nachtrag hält fest: der `device_class`-Teil von B-03 ist erledigt
(`charging` trägt `battery_charging`), B-02/B-04 sowie die YAML-seitige Gesamtlösung bleiben
unter ENT-01 zurückgestellt, und die Korrektur erfolgte bewusst entgegen dem in der Notiz
skizzierten YAML-Weg direkt in der Komponente — `charging` ist der einzige der drei
Binärsensoren, dessen Vorgabe schlicht falsch statt nur ungünstig ist.

## Gesamtverifikation (nach allen drei Tasks, aus `/home/claude/eaton`)

| Prüfung | Ergebnis |
|---|---|
| `./build.sh config eaton-ellipse-eco.yaml` | `Configuration is valid!`, Exitcode 0 |
| `grep -E 'battery_charging\|battery_full_threshold'` in der expandierten Konfiguration | beide Werte vorhanden (`device_class: battery_charging`, `battery_full_threshold: 99.0`) |
| `tests/validate_configs.sh` | Exitcode 0 (beide Projekt-YAMLs gültig) |
| `tests/diagnose_entities_test.sh` | **Exitcode 1 — siehe „Bekannte, vorbestehende Testabweichung" unten** |
| `git -C esphome-components log --oneline -2` | zeigt die beiden Fix-Commits (`c6dc951`, `8358bef`) |
| `git -C esphome-components status --porcelain` | leer |
| `git status --porcelain` (Hauptrepo) | leer (nach den beiden Task-3-Commits) |

### Bekannte, vorbestehende Testabweichung — nicht durch diesen Vorgang verursacht

`tests/diagnose_entities_test.sh` schlägt bei **Prüfung 7** fehl:
„`recovery_errors_stage3` ist vorhanden, obwohl Stufe 3 nicht gebaut wird". Das ist **keine
Folge dieses Quick-Tasks**: die Sensor-Entity `recovery_errors_stage3` stammt aus dem
Komponenten-Commit `0e26297` („feat: fehlerzaehler fuer erholungsstufe 3"), der bereits der
Ausgangsstand (HEAD) von `esphome-components` vor diesem Vorgang war — bestätigt per
`git log -1 -- components/ups_hid/sensor.py`. Der Test selbst stammt aus Commit `65e21ec`
im Hauptrepo und wurde seither nicht an die (in einer früheren Sitzung getroffene und in
STATE.md dokumentierte) Entscheidung angepasst, Erholungsstufe 3 „scharf zu schalten". Beide
Änderungen liegen zeitlich und inhaltlich vollständig außerhalb dieses Vorgangs (Charging-
Entity und LED-Schwellwert). Die restlichen sieben Prüfungen (1–6, 8) bestehen unverändert.
Gemäß Scope-Regel wurde dieser vorbestehende, unabhängige Testdrift **nicht** repariert
(würde entweder den Test oder die Stufe-3-Entity ändern — beides außerhalb des Auftrags
dieses Vorgangs) — er wird hier ausdrücklich vermerkt statt stillschweigend übergangen.

## Laufzeitbeleg steht aus

Wie im Plan festgelegt: **kein Compile, kein Flash, keine Beobachtung am Gerät.** Der
C++-Teil aus Task 2 ist damit übersetzungsseitig **nicht** belegt — Ersatzbeleg ist die
namensgleiche Header/Codegen-Bindung (`set_battery_full_threshold`), mehr trägt dieser
Vorgang nicht. Die Wirkung an der LED (grün bei voller Batterie) und in Home Assistant
(„Charging"/„Not charging" statt „Low"/„Normal") sieht der Anwender erst nach dem nächsten
selbst ausgelösten Flash.

## Bezug zu ENT-01

Von den vier in `.planning/notes/2026-09-05-ha-entity-klassen-befunde.md` erfassten Befunden
ist mit diesem Vorgang **B-03 (device_class-Teil)** erledigt. **Weiterhin offen unter
ENT-01:** B-01 (Enum auf `status`-text_sensor, firmwareseitig nicht lösbar), B-02/B-04
(`on_battery`/`low_battery` landen in der Battery-Card, YAML-seitige Gesamtlösung
beschrieben aber nicht umgesetzt), sowie alle „weiteren Kandidaten" (fehlende
`state_class`, `load_percent` als `power_factor`, fehlende Icons, `text_sensor.py` ohne
Typvorgaben, Namens-/`entity_category`-Revision).

## Abweichungen vom Plan

**1. [Rule 4 — nicht angewendet, dokumentiert statt repariert] Vorbestehende Testabweichung
in `tests/diagnose_entities_test.sh` (Prüfung 7)**
- **Gefunden bei:** Gesamtverifikation nach Task 3
- **Befund:** Test erwartet, dass `recovery_errors_stage3` nicht existiert; die Entity
  existiert aber bereits seit einem früheren, unabhängigen Commit (`0e26297`), der die
  reaktivierte Erholungsstufe 3 abbildet
- **Nicht behoben:** außerhalb des Scopes dieses Vorgangs (Charging-Entity/LED), würde
  entweder den Test oder eine architektonische Entscheidung einer früheren Phase ändern
- **Aktion:** dokumentiert hier und im Testlauf-Ergebnis, keine Codeänderung

**2. [Planannahme ungenau, kein Implementierungsfehler] `grep`-Zählung in
`ups_status_led/__init__.py`**
- **Gefunden bei:** Task 2, Verifikationsschritt
- **Befund:** geplante Prüfung erwartete `>= 3` Treffer für `battery_full_threshold`,
  tatsächlich 2 — Schema-Zeile referenziert die Grossbuchstaben-Konstante, nicht den
  literalen String; identisches Muster bei den beiden bereits vorhandenen Schwellen
- **Aktion:** keine Codeänderung nötig, per `git diff` gegen das Muster der Datei bestätigt

---

**Total:** 0 Auto-Fixes nach Rule 1–3, 2 dokumentierte Abweichungen (1 vorbestehende
Testabweichung außerhalb des Scopes, 1 ungenaue Planannahme ohne Implementierungsfehler).
**Impact:** kein Scope Creep, keine ungeprüfte Behauptung.

## Nicht angefasst

`ups_hid`, `protocol_eaton`, das Rohsignal von `is_charging()`/`PresentStatus.Charging`,
`nut_server`. Kein Compile, kein `./upload.sh`, kein OTA, kein Zugriff auf das
Produktivgerät.

## Self-Check: PASSED

Alle sieben in dieser Zusammenfassung genannten Dateien existieren, alle vier genannten
Commits (`c6dc951`, `8358bef` in `esphome-components`; `dac48ee`, `99fcd36` im Hauptrepo)
sind per `git log --oneline --all` auffindbar.

---
*Quick Task: 260908-r7f*
*Completed: 2026-09-08*
