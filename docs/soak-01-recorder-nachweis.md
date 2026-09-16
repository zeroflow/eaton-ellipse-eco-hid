# SOAK-01: Beleg der HA-Recorder-Aufbewahrung

Stand 2026-08-26. Dieses Dokument ist der Beleg zu SOAK-01: Methode, Abfrage und
Annahmekriterium stehen hier fest; der Abschnitt „Befund" wird in Plan 02-05 am Gerätetermin
ausgefüllt — der eigentliche Wert liegt in der Home-Assistant-Instanz des Anwenders und damit
außerhalb dieses Repos.

**Fortgeschrieben 2026-08-26 (Plan 02-05):** Der Konfigurationsbeleg liegt vor, der Wirkungsbeleg
ist **ausstehend** — der Erhebungsversuch lief gegen einen nicht existierenden Datenbankpfad, siehe
Abschnitt „Befund". SOAK-01 gilt damit weiterhin als **nicht erfüllt**; eine Nachprüfung ist für
ca. 2026-08-30 vorgesehen. Tag 0 ist deshalb zurückgestellt — Einzelheiten siehe
`02-05-SUMMARY.md`.

**Fortgeschrieben 2026-09-16 (Quick 260916-ov0):** SOAK-01 ist per Anwenderabnahme
geschlossen. Die Nachprüfung ca. 2026-08-30 hat nicht stattgefunden, die Wirkungshälfte bleibt
unvermessen — der Befund unten gilt unverändert. Grundlage und Grenzen der Abnahme:
`docs/dauerbetrieb-abnahme.md`.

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

  > **Falle (belegt am 2026-08-26, siehe „Befund" unten):** Läuft dieser Befehl gegen einen
  > **nicht existierenden** Pfad, legt `sqlite3` dort stillschweigend eine **neue, leere**
  > Datenbankdatei an, statt einen Fehler zu melden. Die Abfrage liefert daraufhin
  > `no such table: states` — das **sieht** wie ein negativer Befund aus („keine Historie
  > vorhanden"), ist aber nur das Ergebnis der leeren Neuanlage und sagt über die tatsächliche
  > Recorder-Datenbank **gar nichts** aus, weil diese nie geöffnet wurde. Vor der Abfrage den
  > realen Pfad bestätigen (siehe „Befund", Abschnitt Nachprüfung) — sonst wird ein
  > Methodenfehler versehentlich als „Tiefe = 0" in den Befund übernommen.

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

Erhoben im Gerätetermin, Plan 02-05, 2026-08-26.

| Feld | Wert |
|---|---|
| Datum und Uhrzeit der Erhebung | 2026-08-26 (Gerätetermin; Uhrzeit nicht gesondert protokolliert) |
| Gewählter Ausführungsweg (`sql:`-Integration oder `sqlite3`-CLI) | `sqlite3`-CLI (Versuch) — lief gegen einen falschen Pfad, siehe unten |
| `purge_keep_days`-Wert | 31, gesetzt am 2026-08-26 |
| Rohergebnis der Abfrage (`oldest`, Unix-Zeitstempel) | nicht ermittelt — die Abfrage lief gegen `~/home-assistant_v2.db`, einen Pfad ohne existierende Datenbank |
| Daraus abgeleitete Aufbewahrungstiefe in Tagen | nicht ableitbar ohne Rohergebnis |
| Annahmekriterium erfüllt? | Nein — nicht erfüllt, weil eine der beiden Hälften unvermessen ist (nicht: weil sie gemessen wurde und zu gering ausfiel) |

### Konfigurationsbeleg: erbracht

`purge_keep_days` steht auf **31**, gesetzt am 2026-08-26 — über der geforderten Marke von
mindestens 20 (D-13).

### Wirkungsbeleg: ausstehend

Der Abfrageversuch im Gerätetermin lief gegen `~/home-assistant_v2.db` im Home-Verzeichnis des
Nutzers — einen Pfad, unter dem keine Recorder-Datenbank existiert. `sqlite3` legt bei einem
fehlenden Pfad stillschweigend eine **neue, leere** Datenbankdatei an, statt einen Fehler über den
fehlenden Pfad zu melden; die daraufhin erschienene Meldung `no such table: states` stammt von
dieser leeren Neuanlage, **nicht** von der tatsächlichen Recorder-Datenbank, die nie geöffnet
wurde. Es wurde **kein Wert** aus der echten Datenbank gelesen. Die Stray-Datei wurde dem Nutzer
zum Löschen mitgeteilt (siehe die Falle im Abschnitt „Methode" oben).

**Deshalb ausdrücklich NICHT eingetragen:** eine Tiefe von 10 Tagen, eine unzureichende Tiefe,
oder ein gemessenes-aber-durchgefallenes Ergebnis. Keine dieser Aussagen ist durch diesen Versuch
belegt — sie würden einen Methodenfehler in einen inhaltlichen Befund verwandeln, genau die
Verwechslung, vor der dieses Dokument warnt.

### Annahmekriterium: nicht erfüllt — mit Unterschied zum Sonderfall oben

Das Kriterium ist nicht erfüllt, aber **nicht**, weil eine Messung eine zu geringe Tiefe ergeben
hätte (das wäre der oben beschriebene Sonderfall „Einstellung stimmt, Tiefe fehlt noch"), sondern
weil die zweite Hälfte des Kriteriums — die tatsächlich gespeicherte Tiefe — in diesem Termin
**überhaupt nicht gemessen wurde**. Ein unvermessener Wert darf nicht stillschweigend als
vermessener in diese Tabelle einlaufen; das ist der Zweck dieses Dokuments. **SOAK-01 bleibt
unerfüllt.**

### Nachprüfung vorgesehen für ca. 2026-08-30

> **Fortgeschrieben 2026-09-16:** Diese Nachprüfung hat nicht stattgefunden. SOAK-01 ist per
> Anwenderabnahme geschlossen, siehe `docs/dauerbetrieb-abnahme.md`.

Grundlage dieses Datums ist eine **Arbeitsannahme, kein berechneter Termin**: der vorherige Wert
von `purge_keep_days` wurde nie bestätigt. War er der Home-Assistant-Standardwert von 10 Tagen,
reicht die heute bereits gespeicherte Historie höchstens rund 10 Tage zurück; das Anheben auf 31
stoppt den Purge ab dem Änderungsdatum (2026-08-26), sodass die geforderten 14 Tage etwa am
2026-08-30 erreicht wären. War der vorherige Wert höher, kann die Marke früher erreicht sein;
liegt die tatsächliche Tiefe beim nächsten Versuch bereits über 14 Tagen, gilt der Wirkungsbeleg
sofort als erbracht.

**Fundort für die Nachprüfung — damit dieselbe Blockade nicht wiederholt wird.** Die
Recorder-Datenbank liegt, je nach Installationsart:
- unter `/config/home-assistant_v2.db` bei HA OS/Supervised — erreichbar über das Add-on
  „Terminal & SSH", **nicht** vom Proxmox-Host aus,
- im gemappten Config-Volume bei einer Docker-Installation,
- oder unter `~/.homeassistant/` bei einer venv-Installation.

`sudo find / -name 'home-assistant_v2.db' -size +1M` findet die echte Datei und filtert dabei
leere Attrappen wie die aus diesem Versuch heraus (die 1-MB-Schwelle schließt eine gerade erst
angelegte leere Datei aus).

---

Der Konfigurationsbeleg selbst — der `recorder:`-Block der Home-Assistant-Konfiguration — gehört
nicht in dieses Repo; er lebt in der Home-Assistant-Instanz des Anwenders. Dieses Dokument hält
nur den Auszug und das Ergebnis fest, keine vollständige Konfigurationsdatei und keine
Zugangsdaten.
