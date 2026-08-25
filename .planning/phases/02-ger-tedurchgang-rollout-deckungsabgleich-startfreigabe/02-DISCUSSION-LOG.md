# Phase 2: Gerätedurchgang — Rollout, Deckungsabgleich, Startfreigabe - Discussion Log

> **Nur Aktenlage.** Nicht als Eingabe für Planungs-, Recherche- oder Ausführungsagenten
> verwenden. Die Entscheidungen stehen in `02-CONTEXT.md` — dieses Protokoll bewahrt die
> verworfenen Alternativen.

**Datum:** 2026-08-25
**Phase:** 2-ger-tedurchgang-rollout-deckungsabgleich-startfreigabe
**Besprochene Bereiche:** Eingriffstiefe am Gerät, Report 0x22, Tag-0-Ankerung, SOAK-01 und HA-Aufbewahrung

**Besonderheit dieser Sitzung:** Die Besprechung wurde nach dem zweiten Bereich vom Nutzer
unterbrochen — das produktive Gerät war in Home Assistant auf `unavailable` gesprungen. Die
Untersuchung ergab einen echten Ausfall mit erfolgreicher Selbstheilung über Erholungsstufe 4
(Einzelheiten in `02-CONTEXT.md` `<domain>`). Dieser Befund hat eine bereits getroffene
Entscheidung revidiert und eine weitere neu begründet; beides ist unten festgehalten.

---

## Eingriffstiefe am Gerät

### Frage 1 — Wird im Gerätetermin ein Ausfall provoziert?

| Option | Beschreibung | Gewählt |
|--------|--------------|---------|
| Netzausfall + USB-Abriss | Beides provoziert, mit Mitschnitt. Entsperrt HID-Task 10/11 und die 9 blockierten Phase-01-UAT-Punkte. Kehrt die Sperre aus PROJECT.md um | ✓ (später revidiert) |
| Nur Netzausfall, kurz | Nur für HID-Task 10/11; UAT-Punkte blieben blockiert | |
| Netzausfall bis Low-Battery | Zusätzlich UAT-Punkt 2; kostet einen vollen Batteriezyklus | |
| Kein Eingriff, nur ablesen | Strikt nach PROJECT.md; HID-Task 10/11 blieben unbelegt | |

**Notiz:** Die Wahl kehrte eine gesperrte Entscheidung aus PROJECT.md um. Auslöser war das
frisch abgelegte `tools/ausfall-mitschnitt.sh`, das auf einen Sinneswandel hindeutete.

### Frage 2 — Wie tief wird die Erholungsleiter im Abriss getrieben?

| Option | Beschreibung | Gewählt |
|--------|--------------|---------|
| Kurz, dann lang bis `given_up` | Belegt Zählertrennung, Stufe-4-Auslöser, NVS-Persistenz und Ratenbegrenzung in einem Zug | ✓ (hinfällig) |
| Nur ein langer Abriss | Kette bis zum Neustart, ohne Ratenbegrenzung | |
| Nur ein kurzer Abriss | Zähler und Fehlergrund, kein Neustart | |
| Tiefe erst am Gerät entscheiden | Kein fester Ablauf, Executor bräuchte ein Abbruchkriterium | |

**Notiz:** Durch den Wegfall des USB-Abrisses (Frage 3) gegenstandslos geworden.

### Frage 3 — Bleibt der USB-Abriss, nachdem der Ernstfall den Beleg geliefert hat?

| Option | Beschreibung | Gewählt |
|--------|--------------|---------|
| Nur noch Netzausfall | Ernstfall belegt RECOV-01/02/04 und DIAG-04; Netzausfall bleibt für HID-Task 10/11 nötig | ✓ |
| Abriss bleibt wie beschlossen | Belegt zusätzlich Ratenbegrenzung und `given_up` | |
| Nur der `given_up`-Nachweis | Ein langer Abriss allein für `given_up`, weil der künftige Alarm daran hängt | |
| Gar kein Eingriff mehr | HID-Task 10/11 blieben unbelegt | |

**Notiz:** Bewusst in Kauf genommen — Ratenbegrenzung und `given_up` bleiben unbelegt,
obwohl der Nutzer seine HA-Alarmierung auf `given_up` legen will.

### Frage 4 — Wie wird der Ernstfall vom 25.08. aktenkundig?

| Option | Beschreibung | Gewählt |
|--------|--------------|---------|
| Phase-01-UAT fortschreiben + Rohlog | Fachlich richtiger Ort; Phase 2 verweist nur | |
| Eigener Ausfallbericht in Phase 2 | Sauber getrennt, aber UAT-Punkte blieben formal offen | |
| Beides | Vollständigste Aktenlage, doppelte Pflege | ✓ |
| Nur Rohlog ablegen | Billigste Variante, verliert den frischen Kontext | |

**Notiz:** Auflage gegen Auseinanderlaufen ergänzt — nur der Ausfallbericht trägt die
Analyse, die UAT-Einträge verweisen darauf.

---

## Report 0x22

### Frage 1 — Auf welchem Weg wird entschieden, ob `0x22` auf eine Leseanfrage antwortet?

| Option | Beschreibung | Gewählt |
|--------|--------------|---------|
| Lesepfad spekulativ bauen | Höchstens zwei Fläshe, kein Umstecken, keine Überwachungslücke | ✓ |
| Wegwerf-Diagnosebuild | Trennt Messung und Produktivcode, kostet garantiert zwei Fläshe | |
| Linux-Sitzung mit `usbhid-ups` | Ohne Flash, liefert nebenbei die volle Parser-Verifikation; Preis: Umstecken und Überwachungslücke | |
| Gar nicht prüfen, Zeile schließen | Kostet nichts, Begründung wäre behauptet statt belegt | |

### Frage 2 — Wenn `0x22` antwortet: welcher Report ist führend?

| Option | Beschreibung | Gewählt |
|--------|--------------|---------|
| `0x08` bleibt führend, Abweichung sichtbar | Keine Lücke in der HA-Historie; Befund wird beobachtbar statt aufgelöst | ✓ (durch Recherche) |
| `0x22` wird führend | Fachlich das Einstellregister; Preis ist ein Sprung in der HA-Historie | |
| Beide als eigene Entities | Transparent, kostet eine Entity für einen Wert, der sich nie unterscheidet | |
| Entscheidest du am Gerät | Verschiebt die Festlegung in den Termin | |

**Antwort des Nutzers (Freitext):** „Sonst recherche-agent senden und entscheiden."

**Notiz:** Ein `gsd-advisor-researcher` wurde beauftragt. Ergebnis eindeutig zugunsten der
ersten Option, in beide Richtungen belegt: der Deskriptor deklariert `0x08` als
`Feature(Cnst,…)` (nach HID 1.11 §6.2.2.5 nicht beschreibbar) und `0x22` als
`Feature(Data,…)`; `RemainingCapacityLimitSetting` ist kein Spec-Usage, sondern NUTs Name
für ein herstellerdefiniertes Usage auf Seite `0xFFFF`; dass `usbhid-ups` aus `0x22` liest,
folgt aus NUTs First-wins-Regel für doppelte Variablen, nicht aus einem Wahrheitsanspruch;
und Commit `cf1a42c` dieses Repos enthält bereits zwei Schreib-Lese-Umläufe, die zeigen, dass
`0x08` dem geschriebenen `0x22` folgt. Vollständige Belegliste in `02-CONTEXT.md`
`<canonical_refs>`.

**Zwei Folgeentscheidungen aus der Recherche, ohne Rückfrage übernommen:** der Schreibpfad
bleibt auf `0x22` (D-06), und `0x22` wird als letzter Report im Zyklus gelesen, damit ein
hängender Report nicht die budgetkritischen verdrängt (D-07). Dazu ein Nebenbefund: die
Zeile `battery.charge.low` in `docs/nut-variablen-abgleich.md` ist falsch abgelegt (D-08).

---

## Tag-0-Ankerung

**Vorbemerkung, nicht zur Abstimmung gestellt:** Die Reihenfolge ist durch SOAK-03 erzwungen
— 14 Tage ohne *manuellen* Neustart, und ein OTA-Flash ist ein manueller Neustart. Tag 0
kann erst nach dem letzten Flash ausgerufen werden.

### Frage — Was passiert mit der Uhr, wenn während der Frist geflasht werden muss?

| Option | Beschreibung | Gewählt |
|--------|--------------|---------|
| Uhr startet neu | Nachweis gehört eindeutig einer SHA; Preis bis zu 14 weitere Tage | |
| Dokumentierte Unterbrechung | „14 Tage über zwei Stände"; billiger, schwächer | |
| Neustart nur bei Code an der USB-Strecke | Mittelweg, verlangt bei jedem Flash ein Urteil | |
| Entscheiden, wenn es eintritt | Keine Vorabregel | ✓ |

**Notiz:** Der Nachteil wurde vor der Wahl benannt — die Beweisregel wird damit nachträglich
verhandelbar, also genau dann, wenn sie unbequem wird. Der Nutzer hat sie trotzdem gewählt;
das Risiko ist in `02-CONTEXT.md` als D-12 mit Auflage für Phase 5 festgehalten.

---

## SOAK-01 und HA-Aufbewahrung

**Auslöser dieser Frage:** Der Ernstfall hat den Widerspruch konkret gemacht. Bekannt ist,
*dass* die USV vier Minuten bei stehender Verbindung hing; nicht bekannt ist, *warum* — der
DEBUG-Log dieser vier Minuten existiert nicht, der Mitschnitt lief erst danach. Das ist
wörtlich der Satz, mit dem PROJECT.md den Anlass des Meilensteins beschreibt, zum dritten Mal
eingetreten.

### Frage — Wie wird die Ausfallspur während der 14 Tage gesichert?

| Option | Beschreibung | Gewählt |
|--------|--------------|---------|
| HA-Recorder + Dauermitschnitt | Recorder ≥20 Tage und Dauermitschnitt; kehrt die Ein-Kanal-Entscheidung um, Preis liegt außerhalb des Geräts | ✓ |
| Nur HA-Recorder | PROJECT.md unverändert; Grund bleibt die Erholungsstufe, nicht die Ursache | |
| Recorder + Mitschnitt erst nach dem ersten Ereignis | Verliert genau das erste Ereignis | |
| Recorder + Mitschnitt nur mit Ringpuffer | Behebt die Platzfrage, verlangt eine Werkzeugerweiterung | |

**Notiz:** Der Ringpuffer erwies sich als unnötig — die Kosten wurden nach der Entscheidung
gemessen: 6 MiB/h, 164 MiB/Tag, 2 GiB über 14 Tage bei 76 GB frei.

**Werkzeugbefund während der Sitzung:** Der laufende Mitschnitt zeigte vier
Verbindungsabbrüche im Abstand von exakt 5:00 (14:11:44, 14:16:45, 14:21:46, 14:26:47). Das
sind keine Geräteneustarts, sondern das eigene `curl --max-time 300` des Skripts — die
Auswertefunktion beschriftet sie aber als „Neustart des Geräts?". Über 14 Tage rund 4.000
falsche Anzeigen. Als D-15 mit zwei weiteren Auflagen (`.gitignore`, Neustartfestigkeit) in
den Kontext übernommen.

---

## Claude's Discretion

Der Nutzer hat die vier Leitentscheidungen getroffen und in einem Fall die Sachfrage an eine
Recherche delegiert („Sonst recherche-agent senden und entscheiden"). Frei entschieden werden
dürfen:

- Form des SOAK-01-Belegs (Konfigurationsauszug, Abfrage des ältesten aufbewahrten Zustands,
  Ablageort)
- Name, ID und Typ der Abweichungs-Entity aus D-05
- Ablageort und Dateiname von Ausfallbericht und Rohmitschnitt
- Zuschnitt und Reihenfolge der Pläne innerhalb der Phase
- Wie die Neustartfestigkeit des Dauermitschnitts hergestellt wird

## Deferred Ideas

- Härtung gegen den Hänger selbst — die Roadmap legt Härtung hinter die Beobachtungsfrist
- Ratenbegrenzung und `given_up` bleiben unbelegt (Folge des Wegfalls des USB-Abrisses)
- Vollständige Parser-Verifikation gegen `usbhid-ups -DDDDD` — Gewinn läge in Phase 4
- Blocker A1/A2 aus STATE.md — weiterhin keiner Phase zugeordnet
- HA-Alarmierung auf `given_up` statt `unavailable` umstellen — außerhalb dieses Repos
- Wortlaut von RECOV-05 korrigieren — aus Phase 1 übernommen

## Beim Phasenübergang in PROJECT.md nachzuziehen

Drei *Out of Scope*-Einträge sind durch diese Besprechung überholt: der provozierte
Netzausfall (D-01), der Dauer-Logmitschnitt (D-14), und der Key-Decision-Eintrag „Kein
künstlich provozierter Ausfall zum Beweis der Erholungsleiter", dessen Begründung („eine
störungsfreie Frist belegt nicht, dass die Leiter greift") am 2026-08-25 hinfällig geworden
ist — die Leiter hat im Ernstfall gegriffen.
