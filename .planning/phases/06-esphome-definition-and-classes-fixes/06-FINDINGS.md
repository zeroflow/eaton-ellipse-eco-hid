# Phase 6 — Bekannte Befunde (Rohmaterial für Discuss/Plan)

Erfasst 2026-09-05 aus dem laufenden Betrieb in Home Assistant, anschließend am Code
gegengeprüft. Dieses Dokument ist Eingangsmaterial, kein Plan: es hält fest, WAS auffällt
und WO es herkommt, nicht wie es zu beheben ist. Die Entscheidung über die Behebung fällt
in `/gsd-discuss-phase 6`.

## Gemeldete Befunde

### B-01 — UPS Status bietet in HA keine bekannten Werte an

**Entity**: `sensor.eaton_ellipse_eco_1200_ups_status`
**Beobachtung**: Im HA-Selector (Automatisierung, Zustandsbedingung) werden keine
Vorgabewerte wie „Online" angeboten; der Zustand muss von Hand als Freitext eingetippt
werden — mit dem entsprechenden Tippfehlerrisiko in jeder Automatisierung.

**Befund am Code**: Der Typ `status` ist ein `text_sensor`
(`esphome-components/components/ups_hid/text_sensor.py:20`). `text_sensor.py` setzt für
keinen Typ eine `device_class` — anders als `sensor.py` und `binary_sensor.py` gibt es
dort gar keine Vorgabetabelle. HA kann einen Zustand nur dann als Auswahlliste anbieten,
wenn die Entity `device_class: enum` mit einer `options`-Liste trägt; ein ESPHome-
Textsensor kann das derzeit nicht ausdrücken.

**Wertevorrat, der tatsächlich veröffentlicht wird** (`constants_ups.h:267-277`,
Namespace `status`): `Online`, `On Battery`, `Unknown`, `Connected`, `Disconnected`,
`Detection pending`, `None`, `YES`, `NO`. Auffällig: das ist kein einheitlicher
Zustandsraum — `YES`/`NO` und `Connected`/`Disconnected` stammen erkennbar aus anderen
Verwendungen als `Online`/`On Battery`. Vor jeder Enum-Lösung ist zu klären, welche dieser
Werte auf `ups_status` überhaupt auftreten können.

Zu beachten: `battery_status` (`constants_ups.h:280-300`) hat zusätzlich Suffixe
(` - Replace Battery`, ` - Shutdown Imminent`, …), die an den Basiswert angehängt werden.
Der Wertevorrat dort ist damit kombinatorisch, nicht endlich aufzählbar — was für eine
Enum-Lösung dort ein eigenes Problem ist.

### B-02 bis B-04 — Drei Binärsensoren landen in der Battery-State-Card

**Entities**:
- `binary_sensor.eaton_ellipse_eco_1200_ups_low_battery`
- `binary_sensor.eaton_ellipse_eco_1200_ups_charging`
- `binary_sensor.eaton_ellipse_eco_1200_ups_on_battery`

**Beobachtung**: Alle drei werden von `type: custom:battery-state-card` eingesammelt und
zwischen die echten Akkustände des Haushalts einsortiert. Dort gehören sie nicht hin — es
sind Zustände einer USV, keine Ladestände eines Geräts.

**Befund am Code**: Alle drei tragen `device_class: battery`, gesetzt als Typvorgabe in
`esphome-components/components/ups_hid/binary_sensor.py:30-46`. Die Battery-State-Card
sammelt genau nach diesem Merkmal ein. Die Ursache liegt also in der Komponente, nicht in
`eaton-ellipse-eco.yaml` und nicht in der Card-Konfiguration.

**Was zur Wahl steht** (nicht entschieden):
- `low_battery`: `device_class: battery` ist hier laut HA-Definition sogar der
  vorgesehene Fall („on means low"). Der Konflikt mit der Card ist echt, aber die
  Semantik ist korrekt — hier ist eher die Card auszuschließen als die Klasse zu ändern,
  es sei denn `problem` wiegt schwerer.
- `charging`: HA kennt `device_class: battery_charging` — das passt genau und ist heute
  schlicht nicht gesetzt.
- `on_battery`: HA kennt `device_class: power` („on means power detected") und
  `plug`/`problem`. `battery` ist hier in jedem Fall falsch: die Entity sagt nichts über
  den Ladestand.

Eine Änderung der `device_class` ändert nicht die `entity_id` — die HA-Historie dieser
drei Entities bleibt also erhalten. Zu prüfen bleibt, ob HA die zugehörigen
Langzeitstatistiken bei einem Klassenwechsel verwirft.

## Anschließende Prüfung aller Messwerte

Der Auftrag ist ausdrücklich breiter als die vier Einzelbefunde: alle implementierten
Messwerte sind einmal vollständig durchzusehen. Beim Gegenlesen sind dabei bereits diese
Punkte aufgefallen — sie sind Kandidaten, keine bestätigten Fehler:

- **Icons**: In der gesamten Komponente ist kein einziges `icon` gesetzt (`grep -rn icon`
  über die Python-Dateien der drei Komponenten ist leer, ebenso `eaton-ellipse-eco.yaml`).
  Alle Entities erben das Icon ihrer `device_class`; die Typen ohne `device_class`
  (`usb_devices`, `seconds_since_last_read`, `free_heap_internal`, die vier
  `recovery_errors_stage*`, `usb_recovery_cycles`, `usb_recovery_reboots`) bekommen das
  generische Standard-Icon. `_TYPE_DEFAULT_KEYS` in `sensor.py:264` und
  `binary_sensor.py:64` kennt heute keinen `icon`-Schlüssel — ein Nachrüsten müsste durch
  denselben Validator-Riegel gehen wie die übrigen Vorgaben.

- **Fehlende `state_class`**: Die meisten Messgrößen mit `device_class` tragen keine
  `state_class` (`battery_level`, `input_voltage`, `output_voltage`, `load_percent`,
  `runtime`, alle `*_transfer_*`, alle `*_delay_*`; `sensor.py:40-160`). Ohne
  `state_class: measurement` legt HA für sie keine Langzeitstatistik an. Das betrifft
  unmittelbar Phase 5: der Dauerbetriebsnachweis stützt sich auf die HA-Historie.

- **`load_percent` als `power_factor`**: `sensor.py:60-64` setzt
  `device_class: power_factor` auf die USV-Auslastung. Ein Leistungsfaktor ist etwas
  anderes als eine prozentuale Auslastung; die Einheit passt zufällig, die Bedeutung
  nicht.

- **`frequency` ohne `device_class`**: `sensor.py:69-72` hat Einheit Hz, aber keine
  Klasse, obwohl `DEVICE_CLASS_FREQUENCY` existiert.

- **`text_sensor` ohne jede Vorgabetabelle**: `text_sensor.py` kennt im Gegensatz zu
  `sensor.py`/`binary_sensor.py` weder Typvorgaben noch den Selbsttest
  `validate_type_defaults()`. Wenn Textsensoren Vorgaben bekommen sollen, fehlt dort die
  ganze Konstruktion.

- **Offen**: Namen und `entity_category`. Ein Umbenennen ändert die `entity_id` und
  zerreißt die HA-Historie — das ist der teuerste Eingriff in dieser Phase und sollte
  gesondert entschieden werden.

## Randbedingungen für die Umsetzung

- Der Code liegt in `esphome-components/` (eigenes, hier gitignoretes Repo). Änderungen an
  `sensor.py`/`binary_sensor.py`/`text_sensor.py` sind Kind-Repo-Commits.
- Was hier an der Komponente geändert wird, geht potenziell an Upstream (Phase 3) — die
  Typvorgaben sind gemeinsamer Code für alle Hersteller, nicht Eaton-spezifisch.
- Der Selbsttest `validate_type_defaults()` (`__init__.py`) prüft jede Vorgabe gegen den
  Validator der jeweiligen ESPHome-Plattform. Jeder neue Vorgabeschlüssel muss dort
  eingetragen werden — die Begründung steht ausführlich in `sensor.py:250-262`
  (ein Enum-Schlüssel ohne Riegel erzeugt einen Übersetzungsfehler, der latent bleibt).
- Änderungen gehen per OTA auf ein einziges produktives Gerät mit drei abhängigen
  Verbrauchern.
