# Phase 6: Esphome definition and classes fixes - Context

**Gathered:** 2026-09-05
**Status:** Ready for planning

<domain>
## Phase Boundary

Jede Entity der Brücke trägt in Home Assistant die Klasse, die ihrer Bedeutung entspricht.
Vier im Betrieb gemeldete Fehlgriffe sind behoben, und der gesamte Bestand an Messwerten
(`sensor`, `binary_sensor`, `text_sensor`) ist einmal geschlossen gegen `device_class`,
`state_class`, Einheit und Icon durchgesehen — mit einem Ergebnis je Entity, auch für die
absichtlich unveränderten.

**Nicht in dieser Phase:** neue Entities, neue Messwerte, neue Fähigkeiten. Was hier
passiert, ist Metadatenkorrektur an bestehenden Entities plus die Doku dazu. Umbenennungen
sind ausdrücklich ausgeschlossen (D-12).

</domain>

<decisions>
## Implementation Decisions

### Ersatzweg für `ups_status` (B-01)

- **D-01:** **Kein Enum auf `ups_status` — belegen und umlenken.** Ein Enum ist mit
  ESPHome-Bordmitteln ausgeschlossen: `text_sensor` lässt genau `date`, `empty` und
  `timestamp` zu (`esphome/components/text_sensor/__init__.py:32-36`), und es gibt keinen
  Weg, eine `options`-Liste über die native API zu übertragen. Erfolgskriterium 1 wird
  deshalb über seinen zweiten Zweig eingelöst: die Unmöglichkeit wird mit Fundstelle
  belegt, der Wertevorrat dokumentiert, und als Ersatzweg für Automatisierungen wird auf
  `binary_sensor.ups_on_battery` verwiesen — der bietet in HA einen echten Ein/Aus-Selektor
  statt Freitext.

  **Der vollständige Wertevorrat von `ups_status`** (belegt, nicht vermutet):
  `Online` und `On Battery` (`protocol_eaton.cpp:672,675`), jeweils optional mit Suffix
  `" - Overload"` (`protocol_eaton.cpp:677-679`), dazu `veraltet` aus
  `publish_payload_staleness()` (`constants_ups.h:506`) und der leere Zustand vor dem
  ersten Lesezyklus. Also sechs Zustände.
  **Wichtige Korrektur zu 06-FINDINGS.md:** die dort aufgeführten Werte `Connected`,
  `Disconnected`, `Detection pending`, `YES`, `NO`, `None` aus dem `status`-Namensraum
  landen ausschließlich in `dump_config()`-Logzeilen (`ups_hid.cpp:1710-1754`) und
  **niemals** auf dieser Entity. Der Wertevorrat ist damit deutlich enger als angenommen.

- **D-02:** **`battery_status` wird genauso behandelt — nur belegt, nicht angefasst.**
  Für Eaton ist der Vorrat entgegen der Annahme in 06-FINDINGS.md endlich aufzählbar: drei
  Basiswerte (`Charging`, `Discharging`, `Normal`; `Fully Charged` ist auskommentiert,
  `protocol_eaton.cpp:684-691`) mal zwei optionale Suffixe in fester Reihenfolge
  (`" - Shutdown Imminent"`, `" - Replace Battery"`, `protocol_eaton.cpp:704,709`) = 12
  Werte. Sie werden aufgezählt und abgelegt; die Kombinatorik wird als zusätzlicher Grund
  festgehalten, warum auch hier kein Enum trüge. Kein Eingriff.

- **D-03:** **`docs/ha-entities.md` ist der eine Ort.** Neues Dokument im Eltern-Repo, nach
  dem Muster von `docs/nut-variablen-abgleich.md`. Es trägt beides: die belegten
  Wertevorräte der Textsensoren und die vollständige Durchsichtstabelle aller Messwerte —
  Zeile für Zeile mit Ergebnis und Grund, auch für die absichtlich unveränderten
  (Erfolgskriterium 3). Ein Ort, ein Verweis aus der ROADMAP.

- **D-04:** **Der Codebeleg ist der Maßstab.** Je Wert die Fundstelle als `Datei:Zeile`.
  Das ist stärker als eine Beobachtung, weil es auch die Werte erfasst, die im
  Beobachtungszeitraum nie auftraten (`" - Overload"` etwa). Keine Provokation am
  produktiven Gerät, keine HA-Gegenprobe verlangt.

### `device_class` der Binärsensoren (B-02 bis B-04)

- **D-05:** **`on_battery` → `problem`.** Der Vorschlag `power` aus 06-FINDINGS.md fällt
  aus: HA definiert `power` als *„on means power detected"*, bei `on_battery` bedeutet `on`
  aber gerade, dass das Netz **weg** ist — die Klasse wäre invertiert und behauptete in
  jeder Anzeige das Gegenteil. Dasselbe gilt für `plug` (*„on means plugged in"*).
  `problem` trifft die Richtung: Netz weg ist der abweichende Zustand, den eine
  Automatisierung sehen will. Löst zugleich B-04, weil die `battery-state-card` nach
  `device_class: battery` einsammelt.
  — **Reversibility:** reversible — reiner Metadatenwechsel, `entity_id` unberührt, per OTA
  zurücknehmbar.

- **D-06:** **`low_battery` → `problem`.** Hier kollidieren zwei Kriterien: `battery` ist
  laut HA-Definition semantisch korrekt (*„on means low"*), sammelt die Card aber genau
  danach ein. Erfolgskriterium 2 gewinnt — es verlangt ausdrücklich, dass die Card die drei
  nicht mehr einsammelt. `battery` zu behalten hieße, die Ursache dort zu lassen, wo sie
  nicht liegt, und das Kriterium über eine HA-seitige Card-Konfiguration zu erfüllen, die
  bei der nächsten Neukonfiguration verloren geht. `problem` ist zudem konsistent mit D-05:
  beide melden denselben Ausnahmezustand in verschiedener Schärfe.
  — **Reversibility:** reversible — wie D-05.

- **D-07:** **`charging` → `battery_charging`**, die einzige Klasse, die hier genau passt
  und heute schlicht nicht gesetzt ist. **Erfolgskriterium 2 gilt als erfüllt, wenn die
  Entity keine eigene Zeile mehr zwischen den Haushaltsakkus bekommt** — auch dann, wenn
  die Card sie noch als Ladesymbol an der USV-Akkuzeile führt; genau das war die
  Beschwerde. Nach dem Rollout in HA nachsehen und das Ergebnis in `docs/ha-entities.md`
  vermerken.
  — **Reversibility:** reversible.

- **D-08:** **`online` → `power`, mitgenommen.** Befund aus der Durchsicht, nicht aus den
  vier Meldungen: `online` trägt heute `connectivity`, eine Klasse für
  Netzwerkverbindungen. `power` passt exakt (`on` = Netz vorhanden), denn `online` leitet
  sich aus derselben Quelle ab wie `on_battery` und ist dessen Umkehrung
  (`ups_hid.cpp:2611-2614`: `online = input_voltage_valid()`,
  `on_battery = !input_voltage_valid()`). Denselben Fehlertyp beim Nachbarn stehen zu
  lassen, während drei andere korrigiert werden, wäre inkonsequent.
  — **Reversibility:** reversible.

### Reichweite der Durchsicht

- **D-09:** **`state_class: measurement` geschlossen für alle Messgrößen** — auch für die
  Stellgrößen (`*_delay_*`, `*_transfer_*`, `*_nominal`), die sich selten ändern. Ohne
  `state_class` legt HA keine Langzeitstatistik an; das ist die Linie aus D-13 (Phase 1),
  an der der ganze Beobachtbarkeitsstrang hängt. HA beginnt die Statistik ab dem Flash —
  rückwirkend füllt sich nichts, und es gibt auch nichts zu verwerfen.

- **D-10:** **`load_percent` verliert `power_factor` und bekommt keine `device_class`.**
  Ein Leistungsfaktor ist etwas anderes als eine prozentuale Auslastung; die Einheit passt
  zufällig, die Bedeutung nicht. HA kennt keine Klasse für „Auslastung in Prozent". Ohne
  Klasse sagt die Entity nichts Falsches; Einheit `%` und `state_class: measurement` (D-09)
  tragen die Bedeutung, ein Icon (D-11) macht sie sichtbar.
  — **Reversibility:** reversible — die Einheit bleibt `%`, und Statistik existierte hier
  bisher gar nicht (kein `state_class`), es kann also keine verworfen werden.

- **D-11:** **Icons kommen komplett in `eaton-ellipse-eco.yaml` — keine Zeile in den
  Typtabellen.** Entschieden unter der vom Nutzer gesetzten Regel *„einfacher Code oder
  kein Code gewinnt"*. `icon` liegt in ESPHome im `ENTITY_BASE_SCHEMA`
  (`esphome/config_validation.py:2274`) und ist für jede Entity direkt in der YAML
  setzbar; die Vorgabetabellen-Konstruktion dafür zu erweitern — und in `text_sensor.py`
  überhaupt erst zu bauen, wo sie heute vollständig fehlt — wäre der aufwendigere Weg zum
  gleichen Bild. **`text_sensor.py` bleibt damit unangetastet.**

  **Benannte Folge:** Es entstehen **keine neuen Vorgabeschlüssel**. `state_class` (D-09)
  und `device_class` (D-05..D-08, D-10) stehen in `_TYPE_DEFAULT_KEYS` von `sensor.py` und
  `binary_sensor.py` bereits und laufen durch den bestehenden Riegel. **Erfolgskriterium 5
  der ROADMAP wird dadurch gegenstandslos statt erfüllt** — die Gefahr, gegen die
  `validate_type_defaults()` steht, entsteht gar nicht erst. Das ist beim Phasenübergang in
  der ROADMAP nachzuziehen, damit es später nicht als Lücke gelesen wird.

- **D-12:** **Keine Umbenennung.** Namen und damit `entity_id` bleiben unangetastet — eine
  Umbenennung zerreißt die HA-Historie und ist der teuerste Eingriff, den diese Phase
  anbieten könnte. Auffälligkeiten werden in `docs/ha-entities.md` als erkannt und
  absichtlich unverändert abgelegt, damit die Frage nicht in der nächsten Phase erneut
  aufgemacht wird. Steht im Einklang mit D-12 (Phase 1).

- **D-13:** **`entity_category: diagnostic` für Stammdaten und Stellgrößen.** Betroffen:
  `manufacturer`, `model`, `serial_number`, `firmware_version`, `protocol` (Stammdaten)
  sowie `ups_delay_*`, `input_transfer_*`, `*_nominal`, `battery_charge_low`, `battery_type`,
  `ups_beeper_status` (Stellgrößen und Konfigurationswerte). Danach steht auf der
  Hauptseite nur noch, was sich im Betrieb bewegt. `entity_category` ändert die `entity_id`
  nicht — Historie und Statistik bleiben unberührt.
  — **Reversibility:** reversible — aber die Entities verschwinden aus der
  Standardansicht; ein Dashboard, das sie namentlich einbindet, zeigt sie weiter. Nach dem
  Rollout ist das mit zu sichten (D-14).

### Historie, Langzeitstatistik und Zeitpunkt

- **D-14:** **Erfolgskriterium 4 wird zweifach belegt: Analyse vorher, Sichtprüfung
  nachher.** Die Analyse wird in der Recherchephase gegen die HA-Dokumentation geprüft und
  in `docs/ha-entities.md` abgelegt; nach dem Rollout wird in HA nachgesehen, ob Historie
  und Statistik der betroffenen Entities durchlaufen, und das Ergebnis vermerkt.

  **Der Analysestand aus dieser Besprechung** — in der Recherche zu bestätigen, nicht zu
  übernehmen:

  | Änderung | Historie (`entity_id`) | Langzeitstatistik |
  |---|---|---|
  | `device_class` der vier Binärsensoren (D-05..D-08) | unberührt | existiert nicht — HA führt für Binärsensoren keine Statistik |
  | `state_class` nachrüsten (D-09) | unberührt | entsteht neu ab dem Flash; nichts zu verwerfen |
  | `load_percent` verliert `power_factor` (D-10) | unberührt | existierte nie (kein `state_class`); Einheit bleibt `%` |
  | `entity_category` setzen (D-13) | unberührt | unberührt |

  Der einzige Weg, auf dem HA eine bestehende Statistik verwirft, ist ein Wechsel von
  `state_class` oder Einheit an einer Entity, die heute schon Statistik führt. Genau diese
  Entities — die Diagnosezähler aus Phase 1 — werden hier nicht angefasst.

- **D-15:** **Phase 6 flasht in die laufende 14-Tage-Frist hinein.** Das ist der Fall, für
  den D-12 (Phase 2) bewusst keine Vorabregel gesetzt hat; der Beschluss fällt hier.

- **D-16:** **Die Frist läuft weiter — der Flash gilt als benannte, begründete
  Unterbrechung und setzt die Uhr nicht zurück.** Zeitpunkt, Anlass und Codestandwechsel
  (Komponenten-SHA vorher/nachher) werden erfasst und in der Auswertung mitgeführt.
  — **⚠ Benanntes Risiko:** Das **legt SOAK-03 aus, statt es buchstäblich zu erfüllen** —
  gefordert sind 14 Tage ohne manuellen Neustart, und ein OTA-Flash ist einer. Der Nachweis
  trägt danach zwei Codestände, was die Aussage „dieser Stand läuft 14 Tage" schwächt.
  **Auflage für Phase 5 (SOAK-05):** Dieser Beschluss ist in der Auswertung ausdrücklich
  mit abzulegen, samt Datum des Flashs und der Angabe, welcher Teil der Frist auf welchem
  Codestand lief — sonst ist der Nachweis angreifbar. Das ist genau die Folge, vor der
  D-12 (Phase 2) gewarnt hat.
  — **Reversibility:** one-way — eine Frist lässt sich nicht rückwirkend neu starten. Ist
  der Flash einmal in die laufende Frist gefallen, trägt der Nachweis unwiderruflich zwei
  Codestände; die einzige Alternative wäre, die Frist danach vollständig neu zu beginnen.

- **D-17:** **Die Komponentenänderungen gehen als eigener, für sich lesbarer Commit im
  Fork ein** — getrennt von allem Eaton-Spezifischen und von der YAML des Eltern-Repos.
  `binary_sensor.py` (D-05..D-08) und `sensor.py` (D-09, D-10) sind gemeinsamer, nicht
  Eaton-spezifischer Code und damit Phase-3-Material. Kostet hier nur Disziplin beim
  Committen und macht den PR-Schnitt in Phase 3 billiger. **Nicht** jetzt schon einreichen:
  PROJECT.md legt fest, dass zunächst nur Build-Fixes und das Eaton-Protokoll gehen.

- **D-18:** **Die Befunde bekommen eigene IDs in `REQUIREMENTS.md`** — neue Kategorie
  (Vorschlag: `ENT-*`), mit Eintrag in Rückverfolgbarkeit und Abdeckungstabelle. Sonst
  bliebe Phase 6 die einzige Phase ohne zugeordnete Anforderungen, was in der
  Abdeckungstabelle als Lücke gelesen wird.

### Claude's Discretion

Der Nutzer hat 18 Entscheidungen getroffen und diese Punkte delegiert bzw. nicht berührt —
hier ist Spielraum, solange das Ergebnis in `docs/ha-entities.md` begründet steht:

- **`frequency` → `DEVICE_CLASS_FREQUENCY`** (`sensor.py:69-72`: Einheit Hz, aber keine
  Klasse, obwohl die Konstante existiert). Unstrittiger Fall, läuft unter D-09 mit.
- **Welche Icons konkret** gesetzt werden (mdi-Namen) und für welche Entities. Mindestens
  die neun Typen ohne `device_class`, die heute das generische Standard-Icon erben:
  `usb_devices`, `seconds_since_last_read`, `free_heap_internal`, `recovery_errors_stage1`
  bis `stage4`, `usb_recovery_cycles`, `usb_recovery_reboots` — dazu `load_percent`, das
  seine Klasse nach D-10 verliert.
- **Kürzel und Zuschnitt der neuen Anforderungskategorie** aus D-18 (wie viele IDs, wie
  geschnitten).
- **Die `accuracy_decimals`-Vorgabe** (`sensor.py:_apply_type_defaults`, Bestandsverhalten
  mit Vorgabe 1 für Typen ohne eigenen Wert) — prüfen und, falls unauffällig, mit Grund als
  unverändert ablegen.
- **Aufbau und Spalten der Durchsichtstabelle** in `docs/ha-entities.md`.
- **Plan-Zuschnitt der Phase** (die ROADMAP schätzt 2–3 Pläne).

</decisions>

<canonical_refs>
## Canonical References

**Downstream agents MUST read these before planning or implementing.**

### Diese Phase
- `.planning/phases/06-esphome-definition-and-classes-fixes/06-FINDINGS.md` — die vier
  gemeldeten Befunde mit Codebezug und die Kandidatenliste der anschließenden Durchsicht.
  **Achtung:** D-01, D-02 und D-05 korrigieren Annahmen dieses Dokuments (Wertevorrat von
  `ups_status`, Aufzählbarkeit von `battery_status`, `power` für `on_battery`).
- `.planning/ROADMAP.md` § „Phase 6" — Erfolgskriterien 1 bis 5. Kriterium 5 wird durch
  D-11 gegenstandslos und ist beim Phasenübergang nachzuziehen.

### Vorphasen — was bereits gesperrt ist
- `.planning/phases/01-erholungsleiter-entkoppeln-und-beobachtbar-machen/01-CONTEXT.md` —
  D-12 (eine bestehende Entity darf nicht verschwinden oder ihre Quelle wechseln) und D-13
  (Diagnose-Entities tragen `entity_category: diagnostic` und die passende
  `state_class`/`device_class`; ohne `state_class` keine Langzeitstatistik)
- `.planning/phases/02-ger-tedurchgang-rollout-deckungsabgleich-startfreigabe/02-CONTEXT.md` —
  D-10 (Tag 0 erst nach dem letzten Flash), D-11 (ein automatischer `safe_reboot()`
  unterbricht die Frist nicht), **D-12 (für einen Flash innerhalb der Frist wurde bewusst
  keine Vorabregel gesetzt — D-15/D-16 dieser Phase sind der nachgeholte Beschluss)**
- `.planning/PROJECT.md` — Core Value, Constraints, Key Decisions; insbesondere „nur
  Build-Fixes und Eaton-Protokoll gehen jetzt an Upstream" (Grundlage von D-17) und die
  Sprachregel (Doku, Commits, Planung auf Deutsch; Code, Bezeichner, Pfade, Upstream-PRs
  englisch)
- `.planning/REQUIREMENTS.md` — 40 v1-Anforderungen in acht Kategorien mit
  Rückverfolgbarkeits- und Abdeckungstabelle; Ziel der Ergänzung aus D-18. SOAK-03 ist die
  Anforderung, die D-16 auslegt.

### Code — Fundstellen der Entscheidungen
- `esphome-components/components/ups_hid/binary_sensor.py:28-49` — `BINARY_SENSOR_TYPES`,
  Ort von D-05 bis D-08; Zeilen 57-65 der Validator-Riegel
- `esphome-components/components/ups_hid/sensor.py:40-246` — `SENSOR_TYPES`, Ort von D-09
  und D-10; Zeilen 250-268 die ausführliche Begründung des Riegels
- `esphome-components/components/ups_hid/text_sensor.py` — nach D-11 unverändert; heute
  ohne jede Vorgabetabelle (bloße Liste, kein `apply_type_defaults`, kein
  `validate_type_defaults`)
- `esphome-components/components/ups_hid/ups_hid.cpp:2605-2625` — Ableitung der
  Binärsensor-Zustände; Beleg für D-05 und D-08
- `esphome-components/components/ups_hid/ups_hid.cpp:2633-2672` — Veröffentlichung der
  Textsensoren; Beleg für D-01
- `esphome-components/components/ups_hid/ups_hid.cpp:2400-2440` — `publish_payload_staleness()`,
  Quelle des Wertes `veraltet` in D-01
- `esphome-components/components/ups_hid/protocol_eaton.cpp:665-712` — die einzige Stelle,
  an der `power.status` und `battery.status` bei Eaton gesetzt werden; Grundlage der
  Wertevorräte in D-01 und D-02
- `esphome-components/components/ups_hid/constants_ups.h:266-301` — Namensräume `status`
  und `battery_status`; Zeile 505-507 `payload_staleness::STALE_TEXT_MARKER`
- `eaton-ellipse-eco.yaml:164-520` — alle instanziierten Entities; Ort von D-11 (Icons) und
  D-13 (`entity_category`)

### ESPHome — belegte Grenzen
- `esphome/components/text_sensor/__init__.py:32-36` — `DEVICE_CLASSES = [date, empty,
  timestamp]`; der Beleg für die Unmöglichkeit aus D-01
- `esphome/config_validation.py:2269-2280` — `ENTITY_BASE_SCHEMA` mit `icon` und
  `entity_category`; die Grundlage von D-11 und D-13

### Zu erzeugen
- `docs/ha-entities.md` — neu, nach dem Muster von `docs/nut-variablen-abgleich.md`. Trägt
  Wertevorräte (D-01, D-02), die geschlossene Durchsichtstabelle (Erfolgskriterium 3) und
  die Historien-/Statistikanalyse (D-14).

</canonical_refs>

<code_context>
## Existing Code Insights

### Reusable Assets

- **`apply_type_defaults()` / `validate_type_defaults()`** (`ups_hid/__init__.py`) — die
  bestehende Konstruktion in `sensor.py` und `binary_sensor.py`. Nach D-11 wird sie nicht
  erweitert, aber alle Änderungen aus D-05 bis D-10 laufen durch sie hindurch, weil
  `device_class` und `state_class` dort bereits als Schlüssel eingetragen sind.
- **`docs/nut-variablen-abgleich.md`** — das Formatmuster für `docs/ha-entities.md`: eine
  Tabelle, in der jede Zeile eine Begründung trägt und eine ungemessene Begründung als
  offen gilt.
- **`binary_sensor.ups_on_battery`** — die bestehende Entity, die den Ersatzweg aus D-01
  trägt. Kein Neubau nötig.

### Established Patterns

- **Entities verschwinden nicht und wechseln nicht die Quelle** (D-12, Phase 1) — deshalb
  sind alle Änderungen dieser Phase Metadatenwechsel an bestehenden Entities, ohne
  Umbenennung (D-12) und ohne neue Messwerte.
- **Beleg statt Behauptung** — jede Zeile trägt eine Begründung. D-04 setzt den Maßstab
  für diese Phase: Fundstelle als `Datei:Zeile`.
- **Zwei Repos, getrennte Commits** — Komponentenänderungen sind Kind-Repo-Commits (D-17),
  YAML und Doku gehen ins Eltern-Repo. Commit-Text deutsch als
  `<type>(<phase>): <beschreibung>`.
- **Schmutziger Checkout: bauen ja, flashen nein** (D-16, Phase 1) — vor dem Flash muss in
  `esphome-components/` committet sein, sonst verweigert `upload.sh`.
- **Ein Vorgabewert kommt an keiner Prüfung mehr vorbei, wenn er nicht im Riegel steht**
  (`sensor.py:250-262`) — der Grund, warum D-11 keine neuen Schlüssel erzeugt und damit
  keine neue Angriffsfläche.

### Integration Points

- `binary_sensor.py` `BINARY_SENSOR_TYPES` — vier Zeilen ändern (D-05..D-08)
- `sensor.py` `SENSOR_TYPES` — `state_class` ergänzen (D-09), `power_factor` bei
  `load_percent` entfernen (D-10), `frequency` eine Klasse geben (Discretion)
- `eaton-ellipse-eco.yaml` — `icon` je Entity (D-11), `entity_category: diagnostic` für
  Stammdaten und Stellgrößen (D-13)
- `docs/ha-entities.md` — neu (D-03)
- `.planning/REQUIREMENTS.md` — neue Kategorie mit IDs, Rückverfolgbarkeit,
  Abdeckungstabelle (D-18)
- `.planning/ROADMAP.md` — Erfolgskriterium 5 nachziehen (D-11), Anforderungen von „TBD"
  auf die neuen IDs setzen (D-18)
- **Home Assistant nach dem Rollout** — Sichtprüfung: Card sammelt die drei nicht mehr ein
  (D-07), Historie und Statistik laufen durch (D-14), Dashboards zeigen die nach D-13
  verschobenen Entities weiter

</code_context>

<specifics>
## Specific Ideas

- **Die Regel des Nutzers für delegierte Entscheidungen in dieser Phase:** *„einfacher Code
  oder kein Code gewinnt."* Sie hat D-11 entschieden und gilt für jede weitere Wahl, die
  unter Claude's Discretion fällt.
- **Der Anlass von B-02 bis B-04 ist konkret:** `type: custom:battery-state-card` in Home
  Assistant sammelt nach `device_class: battery` ein und sortiert die drei USV-Zustände
  zwischen die echten Akkustände des Haushalts. Die Prüfung nach dem Rollout schaut genau
  dorthin.
- **Die Sichtprüfung in HA ist Teil der Phase**, nicht eine Nacharbeit: D-07 (Card),
  D-14 (Historie/Statistik) und D-13 (Dashboards) hängen alle daran.

</specifics>

<deferred>
## Deferred Ideas

- **Umbenennung von Entities und Angleichung der Namen** — durch D-12 ausgeschlossen. Der
  Eingriff ändert `entity_id` und zerreißt die HA-Historie; er gehört an eine
  Meilensteingrenze, wo der Bruch bewusst gewählt werden kann. Auffälligkeiten werden in
  `docs/ha-entities.md` mit dem Preis daneben abgelegt.
- **Suffixe von `battery_status` als eigene Binärsensoren** (`replace_battery`,
  `shutdown_imminent` mit `device_class: problem`) — wäre rein additiv und gäbe echte
  Selektoren für genau die beiden Zustände, die eine Automatisierung braucht. Durch D-02
  zurückgestellt: neue Entities sind eine neue Fähigkeit, nicht Metadatenkorrektur.
- **`device_class: enum` für `text_sensor` in ESPHome upstream nachrüsten** — löst B-01 an
  der Wurzel für alle Nutzer. Fremdes Repo, offen im Ausgang; passt allenfalls als
  notierter Weg neben Phase 3, nicht in diese Phase.
- **`entity_category: config` statt `diagnostic` für die Stellgrößen** — ESPHome kennt
  beide Kategorien und die Trennung wäre genauer. D-13 hat sich für die einfachere
  einheitliche Zuordnung entschieden; eine spätere Verfeinerung bleibt möglich.
- **`fault` und `overload`** (die beiden übrigen Typen in `BINARY_SENSOR_TYPES`) sind in
  `eaton-ellipse-eco.yaml` heute gar nicht instanziiert. Sie fallen unter die Durchsicht
  nach Erfolgskriterium 3 und sind dort mit Grund abzulegen — ob sie instanziiert werden
  sollten, ist eine andere Frage und gehört nicht in diese Phase.

</deferred>

---

*Phase: 6-esphome-definition-and-classes-fixes*
*Context gathered: 2026-09-05*
