# SOAK-01: Beleg der HA-Recorder-Aufbewahrung

Stand 2026-08-26. Dieses Dokument ist der Beleg zu SOAK-01: Methode, Abfrage und
Annahmekriterium stehen hier fest; der Abschnitt „Befund" wird in Plan 02-05 am Gerätetermin
ausgefüllt — der eigentliche Wert liegt in der Home-Assistant-Instanz des Anwenders und damit
außerhalb dieses Repos.

## Warum das nicht bloß Formalie ist

Der Recorder von Home Assistant hält standardmäßig **zehn Tage** vor. Bliebe es dabei, wäre der
14-Tage-Nachweis der Beobachtungsfrist gelöscht, bevor er gebraucht wird — das ist Blocker A0 aus
`.planning/STATE.md`.

Dazu kommt die Tragweite aus D-16 (`02-CONTEXT.md`): der NVS im Gerät trägt nur das jüngste
Erholungsereignis. Bei mehreren Ausfällen lebt der Detailbefund der früheren allein in der
HA-Historie. **SOAK-01 trägt damit SOAK-04 mit** — nicht als abstrakte Sorge, sondern belegt:
am Abend des 25.08. haben zwei provozierte Neustarts den Beleg des echten 14:05-Ausfalls im
Gerät bereits überschrieben (siehe `docs/hid-robustheit/ausfall-2026-08-25-bericht.md`, Abschnitt
6). Ohne ausreichende Recorder-Tiefe wäre dieser Fall in der HA-Historie ebenso verloren
gegangen, wie er im Gerät verloren gegangen ist.

## Methode

Zwei Belege sind erforderlich, weil je einer allein eine Lücke lässt.

**Erstens der Konfigurationsbeleg.** Der `recorder:`-Block der Home-Assistant-Konfiguration
trägt `purge_keep_days` auf mindestens **20** Tage (D-13; die 14 der Anforderung plus Puffer aus
der Projektrecherche, siehe `.planning/research/SUMMARY.md`). Dieser Auszug zeigt aber nur die
*aktuelle Einstellung* — nicht, wie weit die *bereits gespeicherten* Daten tatsächlich
zurückreichen. Eine kürzlich geänderte Einstellung sagt nichts darüber, ob die vorhandene
Historie schon so tief ist. Der Konfigurationsauszug allein reicht deshalb **nicht**.

**Zweitens der Wirkungsbeleg.** Eine Abfrage gegen die laufende Recorder-Datenbank liefert den
ältesten noch gespeicherten Zeitstempel einer dauerhaft vorhandenen Diagnose-Entity:

```sql
SELECT MIN(states.last_updated_ts) AS oldest
FROM states
LEFT JOIN states_meta ON states.metadata_id = states_meta.metadata_id
WHERE states_meta.entity_id = 'sensor.freier_interner_heap'
```

`last_updated_ts` ist ein Unix-Zeitstempel (Sekunden); die Aufbewahrungstiefe in Tagen ergibt
sich aus `(jetzt - oldest) / 86400`.

Zwei gleichwertige Ausführungswege — welcher gewählt wird, ist Claude's Discretion (`02-CONTEXT.md`,
Abschnitt „Claude's Discretion"):

- **Über die offizielle `sql:`-Integration** (https://www.home-assistant.io/integrations/sql/)
  als temporären Sensor in der HA-Konfiguration anlegen, den Wert in den Entwicklertools
  auslesen, danach wieder entfernen:

  ```yaml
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

- **Einmalig über die `sqlite3`-Kommandozeile** direkt gegen `home-assistant_v2.db`, ohne die
  HA-Konfiguration zu ändern:

  ```bash
  sqlite3 home-assistant_v2.db "SELECT MIN(states.last_updated_ts) FROM states \
    LEFT JOIN states_meta ON states.metadata_id = states_meta.metadata_id \
    WHERE states_meta.entity_id = 'sensor.freier_interner_heap';"
  ```

Beide Wege sind für den Nachweis gleichwertig; keiner ist vorgeschrieben.

**Speicherplatz ist ausdrücklich kein Entscheidungskriterium.** Die Größenordnung der
zusätzlichen Historie liegt gegenüber dem freien Plattenplatz um Größenordnungen kleiner
(vergleichbar mit den 2 GiB über 14 Tage, die für den Dauermitschnitt aus D-14 gemessen wurden);
eine genaue Bytes-pro-Tag-Zahl für die Recorder-Datenbank ist für diese Entscheidung nicht
relevant.

## Annahmekriterium

Der Beleg gilt als erbracht, wenn **beides** zutrifft:

1. `purge_keep_days` steht auf mindestens 20.
2. Die Abfrage liefert einen ältesten Zustand, der mindestens 14 Tage zurückliegt.

**Sonderfall — Einstellung stimmt, Tiefe fehlt noch:** Liefert die Abfrage eine geringere
Tiefe als 14 Tage, obwohl `purge_keep_days` bereits korrekt auf mindestens 20 steht, ist das
**kein Fehlschlag**. Es heißt nur, dass die Einstellung erst kürzlich geändert wurde und die
Historie noch nachwächst. In diesem Fall ist der Konfigurationsbeleg zusammen mit dem Datum der
Änderung zu dokumentieren; die tatsächliche Tiefe wächst von selbst bis zur nötigen Marke nach.
Dieser Ausgang ist hier ausdrücklich als eigener, gültiger Fall benannt, damit der Ausführende im
Gerätetermin nicht raten muss, ob eine noch zu geringe gemessene Tiefe die Prüfung durchfallen
lässt.

## Befund

Wird im Gerätetermin erhoben und in Plan 02-05 eingetragen. Die folgende Tabelle nennt die
einzutragenden Felder; die Wertespalte ist bewusst leer.

| Feld | Wert |
|---|---|
| Datum und Uhrzeit der Erhebung | |
| Gewählter Ausführungsweg (`sql:`-Integration oder `sqlite3`-CLI) | |
| `purge_keep_days`-Wert | |
| Rohergebnis der Abfrage (`oldest`, Unix-Zeitstempel) | |
| Daraus abgeleitete Aufbewahrungstiefe in Tagen | |
| Annahmekriterium erfüllt? | |

Der Konfigurationsbeleg selbst — der `recorder:`-Block der Home-Assistant-Konfiguration — gehört
nicht in dieses Repo; er lebt in der Home-Assistant-Instanz des Anwenders. Dieses Dokument hält
nur den Auszug und das Ergebnis fest, keine vollständige Konfigurationsdatei und keine
Zugangsdaten.
