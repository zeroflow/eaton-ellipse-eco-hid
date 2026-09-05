# Phase 6: Esphome definition and classes fixes - Discussion Log

> **Nur Prüfspur.** Kein Eingangsmaterial für Planung, Recherche oder Ausführung —
> die Entscheidungen stehen in `06-CONTEXT.md`. Dieses Protokoll bewahrt auf,
> welche Alternativen zur Wahl standen und welche verworfen wurden.

**Datum:** 2026-09-05
**Phase:** 06-esphome-definition-and-classes-fixes
**Besprochene Bereiche:** Ersatzweg für ups_status, device_class der drei Binärsensoren,
Reichweite der Durchsicht, Historie/Statistik/Zeitpunkt

---

## Ersatzweg für `ups_status`

**Frage:** Was tritt an die Stelle des unmöglichen Enums auf `ups_status`?

| Option | Beschreibung | Gewählt |
|--------|--------------|---------|
| Belegen und umlenken | Wertevorrat dokumentieren, Unmöglichkeit mit Fundstelle belegen, auf `binary_sensor.ups_on_battery` verweisen. Kein Eingriff. | ✓ |
| HA-seitige Enum-Entity | Template-Sensor in HA mit `device_class: enum` und `options`, als YAML-Schnipsel im Repo. | |
| An der Wurzel: ESPHome erweitern | `text_sensor` um `enum` erweitern und upstream einreichen. | |
| Lass Claude entscheiden | | |

**Notiz:** Vorab belegt, dass ESPHome `text_sensor` nur `date`/`empty`/`timestamp` zulässt
(`esphome/components/text_sensor/__init__.py:32-36`) — Erfolgskriterium 1 läuft damit über
seinen zweiten Zweig.

---

**Frage:** Wie weit geht die Behandlung von `battery_status` und der Suffixe?

| Option | Beschreibung | Gewählt |
|--------|--------------|---------|
| Genauso: nur belegen | Die 12 Eaton-Werte aufzählen, Kombinatorik als Grund festhalten. Kein Eingriff. | ✓ |
| Suffixe als eigene Binärsensoren | `replace_battery` und `shutdown_imminent` als eigene `binary_sensor` mit `device_class: problem`, rein additiv. | |
| Gar nicht anfassen | Nur als „absichtlich unverändert" vermerken, Wertevorrat nicht erheben. | |
| Lass Claude entscheiden | | |

**Notiz:** Die verworfene zweite Option wurde als aufgeschobene Idee übernommen — sie wäre
historienneutral, aber neue Entities sind eine neue Fähigkeit.

---

**Frage:** Wo landet der Beleg — Wertevorräte und die geschlossene Durchsichtsliste?

| Option | Beschreibung | Gewählt |
|--------|--------------|---------|
| Ein Dokument im Eltern-Repo | Neu: `docs/ha-entities.md`, trägt beides. | ✓ |
| Doku im Eltern-Repo, Wertevorrat am Code | Tabelle als Doku, Wertevorräte als Kommentar an `TEXT_SENSOR_TYPES`. | |
| In `docs/nut-variablen-abgleich.md` | Bestehende Abgleichstabelle um eine HA-Spalte erweitern. | |
| Lass Claude entscheiden | | |

---

**Frage:** Was gilt als Beleg für den Wertevorrat?

| Option | Beschreibung | Gewählt |
|--------|--------------|---------|
| Codebeleg genügt | Fundstelle je Wert als `Datei:Zeile`; erfasst auch nie beobachtete Werte. | ✓ |
| Codebeleg plus HA-Gegenprobe | Zusätzlich die HA-Historie abfragen, welche Zustände tatsächlich auftraten. | |
| Am Gerät provozieren | Zustände am laufenden Gerät auslösen und ablesen. | |
| Lass Claude entscheiden | | |

---

## device_class der drei Binärsensoren

**Frage:** Welche `device_class` bekommt `on_battery`, nachdem `power` und `plug` als
invertiert ausscheiden?

| Option | Beschreibung | Gewählt |
|--------|--------------|---------|
| `problem` | „on means problem detected" — Richtung stimmt; löst zugleich B-04. | ✓ |
| Gar keine `device_class` | Neutrales Ein/Aus, Bedeutung über ein Icon. | |
| `power`, aber Logik umdrehen | Entity so umbauen, dass `on` = Netz vorhanden. Verstößt gegen D-12 (Phase 1). | |
| Lass Claude entscheiden | | |

**Notiz:** Vorab belegt, dass `power` („on means power detected") und `plug` („on means
plugged in") für `on_battery` invertiert wären — der Vorschlag aus `06-FINDINGS.md` trägt
an dieser Stelle nicht.

---

**Frage:** `low_battery` — `battery` ist semantisch richtig, wird aber von der Card
eingesammelt. Welches Kriterium gewinnt?

| Option | Beschreibung | Gewählt |
|--------|--------------|---------|
| `problem` — alle drei einheitlich raus | Erfolgskriterium 2 schlägt die HA-Semantik; die Ursache bleibt in der Komponente. | ✓ |
| `battery` behalten, Card ausschließen | Semantik behalten, Anzeige HA-seitig korrigieren. | |
| `battery_low` prüfen lassen | Erst recherchieren, ob eine dritte Klasse beides kann. | |
| Lass Claude entscheiden | | |

---

**Frage:** `charging` → `battery_charging` — gilt Erfolgskriterium 2 als erfüllt, wenn die
Card sie als Ladeanzeige einer Akku-Zeile führt?

| Option | Beschreibung | Gewählt |
|--------|--------------|---------|
| Ja — keine eigene Zeile genügt | Nach dem Rollout am Gerät nachsehen und vermerken. | ✓ |
| Nein — zusätzlich ausschließen | Entity in der Card-Konfiguration ausdrücklich ausschließen. | |
| Gar keine `device_class` | Sicherste Trennung, verwirft aber die einzig passende Klasse. | |
| Lass Claude entscheiden | | |

---

**Frage:** `online` trägt `connectivity`, obwohl `power` exakt passt — mitnehmen?

| Option | Beschreibung | Gewählt |
|--------|--------------|---------|
| Mitnehmen, gleiche Behandlung | `online` → `power`; derselbe Fehlertyp, den die Phase abstellen soll. | ✓ |
| Nur vermerken, nicht ändern | Als erkannt und absichtlich unverändert ablegen. | |
| Lass Claude entscheiden | | |

---

## Reichweite der Durchsicht

**Frage:** Wie weit wird die fehlende `state_class` nachgerüstet?

| Option | Beschreibung | Gewählt |
|--------|--------------|---------|
| Alle Messgrößen geschlossen | Auch die Stellgrößen (`*_delay_*`, `*_transfer_*`). | ✓ |
| Nur die echten Messwerte | Stellgrößen bleiben ohne, mit Grund in der Liste. | |
| Nur was Phase 5 braucht | Liefe praktisch auf „gar nichts ändern" hinaus. | |
| Lass Claude entscheiden | | |

---

**Frage:** `load_percent` trägt `device_class: power_factor` — was tritt an die Stelle?

| Option | Beschreibung | Gewählt |
|--------|--------------|---------|
| Keine `device_class` | Einheit `%` und `state_class: measurement` tragen die Bedeutung. | ✓ |
| `power_factor` behalten | Falsch, aber eingelebt; nur vermerken. | |
| Lass Claude entscheiden | | |

---

**Frage:** Icons nachrüsten?

| Option | Beschreibung | Gewählt |
|--------|--------------|---------|
| Ja, als neuer Vorgabeschlüssel | `icon` in `_TYPE_DEFAULT_KEYS` aller drei Plattformen, durch den Validator-Riegel. | (zunächst) |
| Nur wo eine Klasse fehlt | Derselbe Weg, aber nur für die neun klassenlosen Typen. | |
| Nicht in dieser Phase | Als aufgeschobene Idee vermerken. | |
| Lass Claude entscheiden | | |

**Notiz:** Diese Wahl wurde im Folgeschritt revidiert — siehe die beiden nächsten Fragen.

---

**Frage:** `text_sensor.py` hat überhaupt keine Vorgabetabelle. Icons dort zu setzen heißt,
die ganze Konstruktion nachzubauen. Wie weit geht das?

| Option | Beschreibung | Gewählt |
|--------|--------------|---------|
| Volle Konstruktion nachbauen | `TEXT_SENSOR_TYPES` als dict, `_TYPE_DEFAULT_KEYS`, `validate_type_defaults`. Bester Upstream-Beitrag. | |
| Nur `icon`, minimal | dict mit einem Schlüssel plus Riegel. | |
| Textsensoren ohne Icons lassen | `text_sensor.py` unangetastet. | |
| Lass Claude entscheiden | | ✓ |

**Antwort des Nutzers (Freitext):** *„selbst entscheiden, einfacher code oder kein code
gewinnt"*
**Entscheidung nach dieser Regel:** `text_sensor.py` bleibt unangetastet. Geprüft und
belegt, dass „kein Code" tatsächlich verfügbar ist: `icon` liegt im `ENTITY_BASE_SCHEMA`
(`esphome/config_validation.py:2274`) und ist je Entity direkt in der YAML setzbar.

---

**Frage:** Gilt „kein Code gewinnt" auch für die Icons in `sensor.py`/`binary_sensor.py`?

| Option | Beschreibung | Gewählt |
|--------|--------------|---------|
| Ja — Icons komplett in die YAML | Keine Zeile in den Typtabellen; keine neuen Vorgabeschlüssel. | ✓ |
| Nein — bei der Vorgabe bleiben | Dort existiert die Konstruktion bereits; die Vorgabe hätte Upstream-Wert. | |
| Lass Claude entscheiden | | |

**Notiz:** Die Asymmetrie zur vorigen Antwort wurde offengelegt und aufgelöst. Benannte
Folge: Erfolgskriterium 5 der ROADMAP wird gegenstandslos statt erfüllt, weil keine neuen
Vorgabeschlüssel entstehen — nachzuziehen beim Phasenübergang.

---

**Frage:** Namen und `entity_category` in dieser Phase?

| Option | Beschreibung | Gewählt |
|--------|--------------|---------|
| Ausdrücklich nicht | Weder Umbenennung noch `entity_category`. | |
| Nur prüfen und auflisten | Befunde ablegen, nichts ändern. | |
| `entity_category` ja, Namen nein | `entity_category` ändert die `entity_id` nicht. | ✓ |
| Lass Claude entscheiden | | |

---

**Frage:** Nach welchem Maßstab wird `entity_category` verschoben?

| Option | Beschreibung | Gewählt |
|--------|--------------|---------|
| `diagnostic` für beide Gruppen | Stammdaten und Stellgrößen gemeinsam. | ✓ |
| `diagnostic` für Stammdaten, `config` für Stellgrößen | Genauer, aber zwei Kategorien. | |
| Nur die Stammdaten | Kleinste sichtbare Veränderung. | |
| Lass Claude entscheiden | | |

---

## Historie, Statistik und Zeitpunkt

**Frage:** Wie wird Erfolgskriterium 4 belegt?

| Option | Beschreibung | Gewählt |
|--------|--------------|---------|
| Analyse vorher, Sichtprüfung nachher | Vorabanalyse gegen die HA-Doku, danach Nachschau in HA. | ✓ |
| Nur Sichtprüfung nachher | Ein Bruch wäre bereits passiert, wenn er auffällt. | |
| Analyse genügt | Verzicht auf die Nachprüfung. | |
| Lass Claude entscheiden | | |

**Notiz:** Vorab durchgerechnet, dass keine der beschlossenen Änderungen Historie oder
Statistik zerreißt — die Tabelle steht in `06-CONTEXT.md` D-14 und ist in der Recherche zu
bestätigen, nicht zu übernehmen.

---

**Frage:** Wo liegt Phase 6 relativ zu Tag 0?

| Option | Beschreibung | Gewählt |
|--------|--------------|---------|
| Vor Tag 0 | Entspricht der Ausführungsreihenfolge der ROADMAP; schiebt Tag 0 nach hinten. | |
| Nach der Frist | Nachweis startet frühestmöglich, Befunde bleiben zwei Wochen stehen. | |
| In die Frist hinein | Unter dem Vorbehalt aus D-12 (Phase 2). | ✓ |
| Lass Claude entscheiden | | |

---

**Frage:** Was macht der Flash mit der laufenden 14-Tage-Frist?

| Option | Beschreibung | Gewählt |
|--------|--------------|---------|
| Die Uhr läuft neu ab dem Flash | Buchstäbliche Erfüllung von SOAK-03, unangreifbar. | |
| Frist läuft weiter, Flash wird vermerkt | Benannte, begründete Unterbrechung ohne Rücksetzung. | ✓ |
| Zwei getrennte Abschnitte | Frist wird geschnitten, beide Abschnitte getrennt ausgewertet. | |
| Lass Claude entscheiden | | |

**Notiz:** Das Risiko wurde vor der Wahl benannt — diese Option legt SOAK-03 aus, statt es
buchstäblich zu erfüllen, und der Nachweis trägt danach zwei Codestände. Daraus folgt die
Auflage an Phase 5 in `06-CONTEXT.md` D-16.

---

**Frage:** Wie wird der Upstream-Anteil geschnitten?

| Option | Beschreibung | Gewählt |
|--------|--------------|---------|
| Eigener, lesbarer Commit im Fork | Direkt übernehmbar, wenn Phase 3 den PR schneidet. | ✓ |
| Normal committen, Phase 3 sortiert | Kein Sonderaufwand jetzt. | |
| Jetzt schon einreichen | Würde eine gesperrte Entscheidung aus PROJECT.md umkehren. | |
| Lass Claude entscheiden | | |

---

**Frage:** Bekommen die Befunde eigene IDs in `REQUIREMENTS.md`?

| Option | Beschreibung | Gewählt |
|--------|--------------|---------|
| Eigene Kategorie mit IDs | Neue Kategorie plus Rückverfolgbarkeit und Abdeckung. | ✓ |
| Keine IDs | ROADMAP-Kriterien und `06-FINDINGS.md` tragen die Nachverfolgbarkeit. | |
| Lass Claude entscheiden | | |

---

## Claude's Discretion

- Die `text_sensor.py`-Frage wurde ausdrücklich delegiert, mit der Regel *„einfacher Code
  oder kein Code gewinnt"* — entschieden als D-11.
- Nicht berührt und damit offen: `frequency` → `DEVICE_CLASS_FREQUENCY`, die konkreten
  mdi-Icon-Namen, Kürzel und Zuschnitt der neuen Anforderungskategorie, die
  `accuracy_decimals`-Vorgabe, Aufbau der Durchsichtstabelle, Plan-Zuschnitt der Phase.

## Deferred Ideas

- Umbenennung von Entities (D-12 schließt sie aus; gehört an eine Meilensteingrenze)
- Suffixe von `battery_status` als eigene Binärsensoren
- `device_class: enum` für `text_sensor` upstream bei ESPHome nachrüsten
- `entity_category: config` statt `diagnostic` für die Stellgrößen
- `fault` und `overload` instanziieren (heute nicht in der YAML)
