# HA-Entity-Klassen — gemeldete Befunde, zurückgestellt

**Erfasst:** 2026-09-05 aus dem laufenden Betrieb in Home Assistant, am Code gegengeprüft.
**Status:** zurückgestellt. War kurzzeitig Phase 6 der ROADMAP; die Phase wurde am
2026-09-05 wieder entfernt, weil vier Kosmetikbefunde keinen dritten Upstream-Strang
rechtfertigen (PROJECT.md lässt für diesen Meilenstein nur Build-Fixes und das
Eaton-Protokoll an Upstream).
**Vorgeschichte im Git:** `06-FINDINGS.md`, `06-CONTEXT.md` und `06-DISCUSSION-LOG.md` der
entfernten Phase stehen in der Historie — die CONTEXT.md trägt 18 durchdiskutierte
Entscheidungen, falls das Thema je wieder aufgemacht wird.

## Die vier gemeldeten Befunde

**B-01 — `sensor.eaton_ellipse_eco_1200_ups_status` bietet in HA keine bekannten Werte an.**
Im HA-Selector muss der Zustand als Freitext eingetippt werden, mit Tippfehlerrisiko in
jeder Automatisierung. Ursache: `status` ist ein `text_sensor`
(`ups_hid/text_sensor.py:20`), und HA bietet eine Auswahlliste nur bei
`device_class: enum` mit `options`-Liste.

**B-02 bis B-04 — drei Binärsensoren landen in der `custom:battery-state-card`.**
`ups_low_battery`, `ups_charging` und `ups_on_battery` tragen alle `device_class: battery`
(`ups_hid/binary_sensor.py:30-46`) und werden von der Card zwischen die echten Akkustände
des Haushalts einsortiert. Ursache liegt in der Komponente, nicht in
`eaton-ellipse-eco.yaml` und nicht in der Card-Konfiguration.

## Drei Korrekturen, die in der Besprechung am 2026-09-05 belegt wurden

Sie sind der eigentliche Wert dieser Notiz — ohne sie führt eine spätere Wiederaufnahme
dieselben Irrtümer erneut mit.

1. **Ein Enum auf einem `text_sensor` ist mit ESPHome-Bordmitteln ausgeschlossen.**
   `esphome/components/text_sensor/__init__.py:32-36` lässt genau `date`, `empty` und
   `timestamp` zu; es gibt keinen Weg, eine `options`-Liste über die native API zu
   übertragen. B-01 ist firmwareseitig nicht lösbar — nur HA-seitig (Template-Entity mit
   `device_class: enum`) oder über einen PR an ESPHome selbst.

2. **Der Wertevorrat von `ups_status` ist sechselementig, nicht neun.** Belegt:
   `Online` und `On Battery` (`protocol_eaton.cpp:672,675`), jeweils optional mit Suffix
   `" - Overload"` (`protocol_eaton.cpp:677-679`), dazu `veraltet` aus
   `publish_payload_staleness()` (`constants_ups.h:506`) und der leere Zustand vor dem
   ersten Lesezyklus. Die Werte `Connected`, `Disconnected`, `Detection pending`, `YES`,
   `NO`, `None` aus dem `status`-Namensraum landen ausschließlich in
   `dump_config()`-Logzeilen (`ups_hid.cpp:1710-1754`) und **nie** auf dieser Entity.
   `battery_status` ist bei Eaton mit 12 Werten ebenfalls aufzählbar (drei Basiswerte mal
   zwei optionale Suffixe in fester Reihenfolge, `protocol_eaton.cpp:684-709`).

3. **`device_class: power` für `on_battery` wäre invertiert.** HA definiert `power` als
   „on means power detected"; bei `on_battery` heißt `on` gerade, dass das Netz weg ist.
   Dasselbe gilt für `plug`. `problem` trifft die Richtung. Nebenbefund: `online` ist die
   exakte Umkehrung von `on_battery` (`ups_hid.cpp:2611-2614`) und trägt heute
   `connectivity` — dort wäre `power` die passende Klasse.

## Der Weg, der ohne Upstream-Berührung auskäme

Falls das Thema wieder aufgemacht wird: **die gesamte Korrektur ist YAML-seitig möglich,
mit null Zeilen Custom Code.** Zwei Prüfungen belegen das:

- `apply_type_defaults()` (`ups_hid/__init__.py`) füllt eine Vorgabe nur, `if key not in
  config` — die YAML gewinnt immer.
- `device_class: ""` ist gültig, weil `DEVICE_CLASS_EMPTY` in den `DEVICE_CLASSES`-Listen
  von `sensor` und `binary_sensor` steht. Eine Vorgabe lässt sich aus der YAML also nicht
  nur überschreiben, sondern auch löschen.

Umfang dieses Wegs: rund 18 Zeilen in `eaton-ellipse-eco.yaml` (4 Binärsensoren,
13 `state_class`, 1 `device_class: ""` für `load_percent`), dazu Icons und
`entity_category` nach Bedarf.

**Was er nicht erreicht:** 10 der 34 in `SENSOR_TYPES` implementierten Messwerte sind in
`eaton-ellipse-eco.yaml` gar nicht instanziiert (`battery_voltage`,
`battery_voltage_nominal`, `input_voltage_nominal`, `frequency`, `battery_charge_warning`,
`battery_runtime_low`, `ups_delay_reboot`, `ups_timer_reboot`, `ups_timer_shutdown`,
`ups_timer_start`) und damit YAML-seitig unerreichbar. Betrifft insbesondere `frequency`
(Einheit Hz ohne `device_class`, obwohl `DEVICE_CLASS_FREQUENCY` existiert).

## Weitere Kandidaten aus derselben Durchsicht

- **Fehlende `state_class`**: 23 der 34 Typen in `SENSOR_TYPES` tragen keine — ohne sie
  legt HA keine Langzeitstatistik an.
- **`load_percent` als `power_factor`** (`sensor.py:60-64`): ein Leistungsfaktor ist etwas
  anderes als eine prozentuale Auslastung; die Einheit passt zufällig, die Bedeutung nicht.
- **Keine Icons in der gesamten Komponente**: die Typen ohne `device_class` erben das
  generische Standard-Icon. `icon` liegt in ESPHome im `ENTITY_BASE_SCHEMA`
  (`esphome/config_validation.py:2274`) und ist je Entity direkt in der YAML setzbar.
- **`text_sensor.py` ohne jede Vorgabetabelle** — kennt im Gegensatz zu `sensor.py` und
  `binary_sensor.py` weder Typvorgaben noch den Selbsttest `validate_type_defaults()`.
- **Namen und `entity_category`**: ein Umbenennen ändert die `entity_id` und zerreißt die
  HA-Historie — der teuerste Eingriff, gehört an eine Meilensteingrenze.

## Nachtrag 2026-09-08 (Quick-Task 260908-r7f)

Von B-03 ist der `device_class`-Teil erledigt: `charging` trägt jetzt
`DEVICE_CLASS_BATTERY_CHARGING` statt `DEVICE_CLASS_BATTERY`
(`ups_hid/binary_sensor.py`, Komponenten-Repo, Commit `c6dc951`). `on_battery` und
`low_battery` (B-02/B-04) sowie die oben unter „Der Weg, der ohne Upstream-Berührung
auskäme" beschriebene YAML-seitige Gesamtlösung bleiben unter **ENT-01** zurückgestellt.

**Ausdrücklich entgegen dem oben skizzierten YAML-Weg:** die Korrektur erfolgte in der
Komponente, nicht per YAML-Überschreiben (`device_class: battery_charging` in
`eaton-ellipse-eco.yaml`). Grund: `charging` ist der einzige der drei Binärsensoren, dessen
Vorgabe schlicht **falsch** ist statt nur ungünstig — `battery` rendert in HA als Low/Normal,
obwohl die Entity keinen Ladestand, sondern einen Ladevorgang meldet. `on_battery` und
`low_battery` sind dagegen nur unpassend einsortiert (Battery-Card), nicht falsch gelesen. Ein
YAML-Überschreiben hätte den Fehler im Upstream-Kandidaten (`fix/hid-robustheit`) stehen
lassen; die Komponente ist die richtige Stelle für einen Fehler, keine Ansichtssache.

Derselbe Quick-Task hat außerdem, unabhängig von B-03, die LED-Anzeigepolitik korrigiert
(`ups_status_led`, Commit `8358bef`): `CHARGING_SOLID` ist jetzt an „Akku nicht voll"
gebunden (`battery_full_threshold`, Default 99.0). Betrifft keinen der vier hier erfassten
Befunde, wird der Vollständigkeit halber vermerkt, weil beide Fixes im selben Vorgang liefen.
