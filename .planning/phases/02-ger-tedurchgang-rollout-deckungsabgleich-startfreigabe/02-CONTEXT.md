# Phase 2: Gerätedurchgang — Rollout, Deckungsabgleich, Startfreigabe - Context

**Gathered:** 2026-08-25
**Status:** Ready for planning

<domain>
## Phase Boundary

Ein einziger Termin am produktiven Gerät. Am Ende läuft der Schlussstand der Firmware,
liefert jede Diagnose-Entity einen Wert, ist der offene Deckungsbefund entschieden, geben
`docs/nut-variablen-abgleich.md` und `docs/offene-punkte.md` den Schlussstand wieder — und
Tag 0 der 14-Tage-Frist ist mit Datum und laufender Komponenten-SHA ausgerufen.

**Anforderungen:** SOAK-01, SOAK-02, HID-01, HID-02, HID-03, HID-04.

**Der Phasenanfang liegt anders als die Roadmap annahm.** Zwei Ereignisse zwischen
Roadmap-Erstellung (2026-08-23) und dieser Besprechung (2026-08-25) verschieben ihn:

1. **Das Gerät ist bereits geflasht.** Im Rahmen der Phase-01-UAT lief am 2026-08-25 ein
   echter `./upload.sh eaton-ellipse-eco.yaml` gegen die produktive USV, Stand
   `f54bb6535670`, Exitcode 0, SHA-Beleg über die Entity `Komponenten-SHA`. Alle
   Diagnose-Entities wurden ausgelesen und liefern Werte (Grundlinie in `01-UAT.md`).
   **SOAK-02 ist damit faktisch erfüllt**; der „Rollout"-Teil dieser Phase hat außer der
   Reihe stattgefunden. Was Tag 0 noch verschiebt, sind allein die Firmware-Änderungen
   dieser Phase.

2. **Am 2026-08-25 gegen 14:05 ist ein echter Ausfall aufgetreten und die Erholungsleiter
   hat ihn gefangen** — ohne Zutun, in rund vier Minuten. Belegt über den NVS-String
   `Letzte Erholung`, der den Neustart überlebt hat:
   `#1 (0 je Ausfall, 1 je 24 h) | ausl=Stufe 2 erschoepft, kein Lesezyklus | cyc=25 rd=18
   det=0 conn=1 proto=1 dev=1 age=247s heap=285660 lb=0 frisch=0`, dazu
   `Reset Reason: Reboot request from ups_hid`.

   **Was der String belegt — und was nicht.** `build_recovery_evidence()`
   (`esphome-components/components/ups_hid/ups_hid.cpp:929-955`) liest `conn`, `proto` und
   `dev` **live im Moment des Neustartbeschlusses**. Der String ist damit eine
   Momentaufnahme am *Ende* der 247 Sekunden, kein Protokoll des Fehlerverlaufs.
   - **Belegt:** Zum Zeitpunkt des Beschlusses war das Gerät verbunden (`conn=1`),
     enumeriert (`dev=1`) und das Protokoll erkannt (`proto=1`), während 18 Lesevorgänge
     über 247 s gescheitert waren (`rd=18`) und keine Protokollerkennung fehlgeschlagen war
     (`det=0`).
   - **Nicht belegt:** dass die Verbindung *während* dieser 247 Sekunden durchgehend stand.
     Ein zwischenzeitlicher Abriss mit anschließender Wiederkehr erzeugt dieselbe
     Momentaufnahme. Eine frühere Fassung dieses Abschnitts las den Befund als „Hänger bei
     stehender Verbindung, kein Abriss" — **das trägt die Evidenz nicht.**
   - *Wie das auffiel:* Am Abend des 2026-08-25 hat der Anwender zu Prüfzwecken USB und
     später die Stromversorgung gezogen. Die dabei erzwungenen Erholungsereignisse tragen
     eine in `cyc`, `rd`, `det`, `conn`, `proto`, `dev` und `age` **identische** Signatur —
     weil beim Neustart wieder alles steckte. `cyc=25 rd=18 age=247s` sind ohnehin nur die
     deterministische Folge davon, dass Lesevorgänge aufhören, und tragen keine Information
     über die Ursache.

   Unangetastet bleibt: es war ein echter, nicht herbeigeführter Ausfall (vom Anwender
   bestätigt), die Leiter hat ihn ohne Zutun gefangen, und der Auslöser war der in Phase 1
   gebaute `by_stage2_exhausted` nach rund vier statt dreißig Minuten. Offen ist allein die
   **Art** des Ausfalls. Für die M1-Entscheidung ändert das nichts: Stufe 3 ist unabhängig
   davon durch die Messung widerlegt.

   **Der Beleg im Gerät ist seit dem Abend überschrieben.** `Letzte Erholung` trägt immer
   nur das jüngste Ereignis; nach den beiden provozierten Neustarts steht dort `#3`. Die
   einzigen verbliebenen Kopien des 14:05-Befunds sind
   `docs/hid-robustheit/ausfall-2026-08-25-mitschnitt.log.gz` und die Grundlinienwerte in
   `01-UAT.md`. Einzelheiten zum Abend in
   `.planning/notes/2026-08-25-netzwerkarbeit-erwartete-ausfaelle.md`.

Der Ernstfall liegt **vor Tag 0** und zählt damit nicht zur 14-Tage-Frist. Er belegt
Phase-1-Anforderungen (RECOV-01, RECOV-02, RECOV-04, DIAG-04), nicht SOAK-03/04.

**Ausdrücklich nicht in dieser Phase:** keine Härtung gegen den Hänger selbst (die Roadmap
legt Härtung hinter die Beobachtungsfrist — erst beobachten, dann härten, wo es nicht
reicht), keine Upstream-PRs (Phase 3), keine Generalisierung der Werkzeuge (Phase 4), keine
Auswertung der Frist (Phase 5).

</domain>

<decisions>
## Implementation Decisions

### Eingriff am produktiven Gerät

- **D-01:** **Ein Netzausfall wird provoziert.** Netzstecker der USV ziehen, bis
  `binary_sensor:on_battery` sicher `true` meldet, danach wieder stecken, bis
  `binary_sensor:charging` greift. Das ist die einzige Vorbedingung der HID-Tasks 10 und
  11, für die kein Ersatz vorliegt.
  — **⚠ Kehrt eine gesperrte Entscheidung aus PROJECT.md um:** „Künstlich provozierter
  Ausfall vor der Beobachtungsfrist" steht dort unter *Out of Scope*. Diese CONTEXT.md ist
  maßgeblich; PROJECT.md ist beim Phasenübergang nachzuziehen.

- **D-02:** **Kein provozierter USB-Abriss.** Ursprünglich beschlossen (kurzer Abriss, dann
  langer Abriss bis `given_up`), nach dem Ernstfall vom 2026-08-25 revidiert: der Beleg, den
  der Abriss beschaffen sollte, liegt vor. Unbelegt bleiben damit bewusst die
  Ratenbegrenzung (2 je Ausfall, 3 je 24 h) und der Zustand `usb_recovery_given_up` — beide
  sind nie echt ausgelöst worden.
  *Folge, die benannt sein muss:* Wer seine Alarmierung auf `given_up` legt (siehe
  `<specifics>`), legt sie auf einen Pfad, der nie gelaufen ist.

- **D-03:** **Der Ernstfall wird doppelt aktenkundig** — die Phase-01-UAT wird
  fortgeschrieben (Punkte 1 und 3 auf `pass`, 5 und 6 als teilbelegt mit dem tatsächlichen
  Befund) **und** ein eigener Ausfallbericht entsteht als Phase-2-Artefakt.
  **Auflage gegen Auseinanderlaufen:** Der Ausfallbericht ist die **einzige** Stelle, die
  die Analyse trägt; die UAT-Einträge verweisen nur darauf und wiederholen sie nicht.
  Der Rohmitschnitt liegt bereits als Beweisstück im Repo:
  `docs/hid-robustheit/ausfall-2026-08-25-mitschnitt.log.gz` (14:06–15:35, 249.525 Zeilen,
  gepackt 9:1 auf 1,1 MB). Er enthält den vollständigen NVS-String `Letzte Erholung` und
  den Reset-Grund. Arbeitsmitschnitte im Wurzelverzeichnis sind seit `afd7a85` ignoriert.

### Report 0x22 (HID-01)

- **D-04:** **Der Lesezweig für `0x22` wird spekulativ gebaut**, geflasht und am Gerät
  beobachtet. Antwortet `0x22`, ist HID-01 erledigt und derselbe Stand trägt Tag 0 — ein
  einziger Flash. Antwortet er nicht, kommt der Zweig wieder heraus, die Tabellenzeile
  bekommt Status `ausgelassen` mit der Begründung `Report 0x22 antwortet nicht, nur
  Schreibpfad`, und der zweite Flash trägt Tag 0. Kein Umstecken, keine Überwachungslücke.
  Voraussetzung: committen vor dem Flashen (D-16 aus Phase 1 — `upload.sh` verweigert einen
  schmutzigen Checkout).

- **D-05:** **`0x08` bleibt führend für die Schwelle; `0x22` wird nur als Gegenprobe
  gelesen, eine Abweichung wird als eigene Diagnose-Entity sichtbar.** Die bestehende Entity
  `sensor:battery_charge_low` behält Quelle, Wert und Bedeutung — keine Lücke in der
  HA-Historie, dieselbe Linie wie D-12 aus Phase 1. Die Änderung ist rein **additiv**.
  *Begründung (recherchiert, Belege in `<canonical_refs>`):*
  1. Der Deskriptor entscheidet es selbst: `0x08` ist `Feature(Cnst,Var,Abs,Vol)` — nach
     HID 1.11 §6.2.2.5 ein statisches, nicht beschreibbares Feld, ein `Set_Report` darauf
     hat keine definierte Wirkung. `0x22` ist `Feature(Data,Var,Abs,Vol)`. Über den ganzen
     909-Byte-Deskriptor ist die Trennung sauber (31× `0x83` Messwerte, 31× `0x03` statische
     Konfiguration, 9× `0x82` — und das sind genau die neun Stellgrößen).
  2. `RemainingCapacityLimitSetting` ist **kein Spec-Usage**. Das echte Spec-Usage ist
     `RemainingCapacityLimit` (Battery System Page 0x85, Usage 0x29) und das ist `0x08`.
     `0x22` liegt auf MGEs Herstellerseite `0xFFFF`, Usage `0x4D`; der Name stammt allein
     aus NUTs Nachschlagetabelle. Eaton selbst lässt das Usage unbenannt.
  3. Dass `usbhid-ups` auf diesem Gerät aus `0x22` liest und `0x08` nie anfasst, ist ein
     Artefakt von NUTs Architektur, kein Wahrheitsanspruch: `hid_info_t` koppelt Lese- und
     Schreibpfad in einer Struktur, deshalb muss der RW-Eintrag zuerst stehen, und
     `hid_ups_walk()` verwirft im INIT-Lauf den zweiten Eintrag zu derselben NUT-Variablen.
     Dieses Repo hat die Kopplung nicht — `parse_battery_capacity_report()` und
     `set_remaining_capacity_limit()` sind bereits getrennt — und kann deshalb in jeder
     Richtung das richtige Register nehmen.
  4. Die Messung liegt bereits vor: Commit `cf1a42c` dokumentiert zwei
     Schreib-Lese-Umläufe (Schreiben von 30 auf `0x22` → `0x08` las 30; Zurückstellen auf
     20 → `0x08` las 20). Die beiden Register spiegeln sich am Zielgerät.
  — **Reversibility:** reversible — die Abweichungs-Entity ist additiv; zeigt sie je einen
  Wert ungleich null, ist *das* die Messung, die die Frage neu eröffnet, und der Wechsel auf
  `0x22` wird dann an einer Meilensteingrenze bewusst vollzogen, nicht mitten in der Frist.

- **D-06:** **Der Schreibpfad bleibt auf `0x22`.** Nichts an der Recherche spricht dafür,
  `set_remaining_capacity_limit()` anzufassen; das `Cnst`-Bit auf `0x08` sagt, dass ein
  Schreibvorgang dorthin keine definierte Wirkung hätte.

- **D-07:** **`0x22` wird als letzter Report im Lesezyklus abgefragt**, hinter `0x01`,
  `0x06` und `0x08`. Bei `update_interval: 10s` gegen `protocol_timeout: 15s` verdrängt ein
  Report, der hängt statt schnell zu scheitern, jeden Lesevorgang hinter sich. Die
  budgetkritischen Reports gehören vor den neuen, nicht dahinter. Das gilt unabhängig davon,
  ob `0x22` antwortet.

- **D-08:** **Korrektur in `docs/nut-variablen-abgleich.md` (gehört zu HID-04):** Die Zeile
  `battery.charge.low` steht heute unter „Abgedeckt, Wert identisch". Sie ist in Wahrheit
  ein Vergleich **zweier verschiedener Reports** — die Referenz (`usbhid-ups`) las `0x22`,
  der ESP32 las `0x08`, beide meldeten 20. Damit ist diese Zeile bereits die stärkste
  Gegenprobe, die das Projekt zu dieser Frage hat, nur falsch abgelegt. Sie ist als solche
  auszuweisen.

- **D-09:** **`docs/offene-punkte.md` ist an mehreren Stellen veraltet** und gehört im
  selben Zug zu HID-04 mit korrigiert: der Abschnitt „Vorrang: M1 bis M3" führt Messungen
  als anstehend, die längst erledigt sind (M1 durchgefallen), und „Was danach zu tun ist"
  beschreibt ein Setzen von `usb_recovery: true`, das durch die Entkopplung aus Phase 1
  (Compile-Zeit-Guard, eigener Schalter für Stufe 4) gegenstandslos ist.

### Tag 0 und Provenienz

- **D-10:** **Tag 0 wird erst nach dem letzten Flash ausgerufen.** Erzwungen, nicht gewählt:
  SOAK-03 verlangt 14 Tage ohne **manuellen** Neustart, und ein OTA-Flash ist ein manueller
  Neustart. Daraus folgt die Reihenfolge des ganzen Termins — alle Firmware-Änderungen
  (`0x22`-Lesezweig, ggf. dessen Rücknahme) liegen vor der Startfreigabe.

- **D-11:** **Ein automatischer `safe_reboot()` unterbricht die Frist nicht.** Er ist der
  Beweisgegenstand, nicht ihre Störung.

- **D-12:** **Für einen Flash *innerhalb* der laufenden Frist wird bewusst keine Vorabregel
  gesetzt** — es wird entschieden, wenn der Fall eintritt.
  — **⚠ Benanntes Risiko:** Damit wird die Beweisregel nachträglich verhandelbar, also
  genau dann, wenn sie unbequem wird. Wer die Frist später auswertet (Phase 5, SOAK-05),
  muss den dann getroffenen Beschluss ausdrücklich mit ablegen, sonst ist der Nachweis
  angreifbar.

### Ausfallspur und Aufbewahrung (SOAK-01)

- **D-13:** **Die HA-Recorder-Aufbewahrung wird auf mindestens 20 Tage gestellt und belegt**
  — nicht angenommen — bevor Tag 0 ausgerufen wird. Der Puffer über die geforderten 14 Tage
  hinaus stammt aus der Projektrecherche.

- **D-14:** **Zusätzlich läuft `tools/ausfall-mitschnitt.sh` die ganze Frist über durch**,
  als zweiter Kanal neben den HA-Entities.
  — **⚠ Kehrt eine gesperrte Entscheidung aus PROJECT.md um:** dort steht „Syslog,
  NVS-Ablage, Dauer-Logmitschnitt" unter *Out of Scope*, mit der Begründung, die Spur laufe
  bewusst über einen einzigen Kanal.
  *Was die Umkehr trägt:* Der Ernstfall vom 2026-08-25 hat gezeigt, dass der Entity-Kanal
  sauber liefert, **dass** es hing und **dass** die Leiter es fing — aber nicht, **warum**.
  Der DEBUG-Log dieser vier Minuten existiert nicht. Das ist wörtlich der Satz, mit dem
  PROJECT.md den Anlass des Meilensteins beschreibt („Ursache unbelegt — es lag kein
  Logmitschnitt vor"), und er ist zum dritten Mal eingetreten. Der Preis der Umkehr liegt
  vollständig außerhalb des Geräts: ein Skript auf einer Kiste, kein Flash, kein Eingriff,
  kein Risiko für die USV.
  *Gemessene Kosten:* 6 MiB/h, 164 MiB/Tag, **2 GiB über 14 Tage** bei 76 GB frei. Ein
  Ringpuffer ist ausdrücklich **nicht** nötig.

- **D-15:** **Drei Auflagen an `tools/ausfall-mitschnitt.sh`, bevor der Dauerlauf beginnt:**
  1. **Falsche Abbruchmarken beheben.** Das Skript schreibt bei jedem Sitzungsende
     `### abgerissen`, und `--auswerten` überschreibt diese Marken mit
     „Verbindungsabbrüche (Neustart des Geräts?)". Die Sitzungen enden aber planmäßig alle
     300 s durch das eigene `curl --max-time 300`. Belegt am 2026-08-25: Marken um 14:11:44,
     14:16:45, 14:21:46, 14:26:47 — exakt 5:00 auseinander, ohne jeden Geräteneustart. Über
     14 Tage sind das rund **4.000 falsche Neustart-Anzeigen**, in denen die echten
     untergehen. Ein echter Abriss ist am ausbleibenden `data:`-Fluss zu erkennen, nicht am
     Sitzungsende.
  2. **Ablageort und `.gitignore`.** Das Skript schreibt per Default ins
     Repo-Wurzelverzeichnis. Ein 2-GiB-Protokoll darf nicht versehentlich in einen Commit
     geraten.
  3. **Neustartfestigkeit.** Der `MINUTEN`-Deckel muss 14 Tage tragen und einen Neustart der
     Hostkiste bzw. eine abgebrochene SSH-Sitzung überleben.

- **D-16:** **Beobachtbarkeitsgrenze, die aus dem Ernstfall folgt und in die Auswertung
  gehört:** Nach einem Stufe-4-Neustart stehen `Erholungsfehler Stufe 1/2/4` wieder auf 0
  und `Letzter Erholungsgrund` auf `none`. Das ist so gewollt und in
  `esphome-components/components/ups_hid/ups_hid.cpp:36-41` begründet — `Letzte Erholung`
  trägt die Beweissicherung über den Neustart, und sie hat getragen. Aber im NVS liegt nur
  das **letzte** Ereignis. Bei mehreren Ausfällen lebt der Detailbefund der früheren allein
  in der HA-Historie. **Damit ist SOAK-01 keine Formalie, sondern trägt SOAK-04 mit.**
  Am Abend des 2026-08-25 ist genau das eingetreten: zwei provozierte Neustarts haben den
  Beleg des 14:05-Ereignisses im Gerät überschrieben.

  Zwei weitere Grenzen sind seither belegt und gehören in dieselbe Auswertung:
  - **Der Beweis-String ist eine Momentaufnahme, kein Verlauf.** `conn`, `proto` und `dev`
    werden im Moment des Neustartbeschlusses gelesen (`ups_hid.cpp:929-955`), also am Ende
    der Fehlerserie. Ein zwischenzeitlicher Abriss ist von einem durchgehenden Ausbleiben
    der Reports darin **nicht unterscheidbar**. Wer aus `conn=1 proto=1 dev=1` auf den
    Verlauf schließt, überdehnt den Befund — siehe `<domain>`.
  - **Die Restlaufzeit des 24-h-Neustartfensters ist nirgends ablesbar.** Das Fenster misst
    aufsummierte Gerätelaufzeit, nicht Wanduhrzeit (`ups_hid.cpp:849-875`,
    `constants_ups.h:151-152`); `window_ms` erscheint weder als Entity noch in
    `dump_config()`, das nur `window_count` und `total` ausgibt. Ist das Budget erschöpft,
    lässt sich am Gerät nicht feststellen, wann Stufe 4 wieder scharf wird. Der Zustand
    selbst ist über `usb_recovery_given_up` und `Letzte Erholung` sichtbar, der Zeitpunkt
    seiner Aufhebung nicht.

### Claude's Discretion

Der Nutzer hat die vier Leitentscheidungen getroffen und in einem Fall („entscheide du") die
Sachfrage an eine Recherche delegiert. Frei entschieden werden dürfen:

- Die Form des SOAK-01-Belegs (Konfigurationsauszug, Abfrage des ältesten aufbewahrten
  Zustands, Ablageort im Repo)
- Name, ID und Typ der Abweichungs-Entity aus D-05, und ob die Abweichung als Zahl, als
  Bool oder als Text ausgewiesen wird
- Ablageort und Dateiname des Ausfallberichts und des Rohmitschnitts
- Zuschnitt und Reihenfolge der Pläne innerhalb der Phase
- Wie die Neustartfestigkeit aus D-15.3 hergestellt wird (systemd, `nohup` mit Wächter,
  Cron-Wiederanlauf)

**Leitlinie:** Was ohne Verlust im Eltern-Repo lösbar ist, gehört dorthin — was ins Kind-Repo
muss, geht später an Upstream und wird entsprechend geschrieben.

</decisions>

<canonical_refs>
## Canonical References

**Downstream agents MUST read these before planning or implementing.**

### Projektweite Festlegungen
- `.planning/PROJECT.md` — Core Value, Constraints, Key Decisions. **Achtung:** D-01, D-02
  und D-14 kehren dort gesperrte *Out of Scope*-Einträge um; der Nachzug beim
  Phasenübergang ist Pflicht.
- `.planning/REQUIREMENTS.md` — SOAK-01, SOAK-02, HID-01..04
- `.planning/ROADMAP.md` § „Phase 2" — Erfolgskriterien 1 bis 5
- `.planning/STATE.md` — Blocker A0 (Recorder-Aufbewahrung, hier als D-13 erledigt), A1/A2
  (weiterhin keiner Phase zugeordnet, siehe `<deferred>`), und die Auflage, dass
  `fix/hid-robustheit` während des Beobachtungsfensters nicht rebased wird

### Vorphase — was schon belegt ist
- `.planning/phases/01-erholungsleiter-entkoppeln-und-beobachtbar-machen/01-CONTEXT.md` —
  D-01..D-17 der Vorphase; insbesondere D-12 (eine bestehende Entity darf nicht verschwinden
  oder ihre Quelle wechseln, weil das eine nicht schließbare Lücke in die HA-Historie reißt)
  und D-16 (schmutziger Checkout: bauen ja, flashen nein)
- `.planning/phases/01-erholungsleiter-entkoppeln-und-beobachtbar-machen/01-UAT.md` — die
  zwölf menschlichen Prüfpunkte mit Grundlinienwerten vom 2026-08-25; Punkte 1, 3, 5, 6 sind
  durch den Ernstfall ganz oder teilweise einzulösen (D-03)
- `.planning/phases/01-erholungsleiter-entkoppeln-und-beobachtbar-machen/01-VERIFICATION.md`
- `docs/hid-robustheit/ausfall-2026-08-25-mitschnitt.log.gz` — Rohmitschnitt des
  Ernstfalls (14:06–15:35), enthält den vollständigen NVS-String `Letzte Erholung` und
  `Reset Reason` (Beweisstück zu D-03). Lesen mit `zcat`, auswerten mit
  `tools/ausfall-mitschnitt.sh --auswerten <entpackte datei>` — **Achtung:** dessen
  Abbruchmarken sind noch die falschen aus D-15.1

### Deckungsabgleich
- `docs/offene-punkte.md` — der eine offene Befund (Task 8b) und die zurückgestellten
  Geräteprüfungen der Tasks 6, 7, 8, 8a, 10, 11. **Veraltet in zwei Abschnitten, siehe D-09**
- `docs/nut-variablen-abgleich.md` — Ist-Zustand der NUT-Variablen; die Zeile
  `battery.charge.low` ist falsch abgelegt, siehe D-08
- `tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv` — 118 Zeilen, davon 34 exportiert,
  50 offen, 34 ausgelassen; die Zeilen zu `0x08` und `0x22` sind die von HID-01 betroffenen
- `tests/fixtures/eaton-ellipse-eco.rdesc.hex` — der erhobene 909-Byte-Deskriptor;
  auswerten mit `python3 tools/parse-hid-rdesc.py <datei>`
- `tests/hid_coverage_test.sh` — der geräteferne Prüfer; muss am Ende grün laufen (HID-03)
- `docs/superpowers/plans/2026-08-21-hid-deckungsabgleich.md` — Arbeitsschritte je Task

### Externe Belege zu D-05 (Autorität 0x08 gegen 0x22)
- USB HID Device Class Definition 1.11 §6.2.2.5 — `Constant` ist ein statisches, vom Host
  nicht beschreibbares Feld; ein `Set_Report` darauf hat keine definierte Wirkung.
  https://www.usb.org/sites/default/files/hid1_11.pdf
- USB Usage Tables for HID Power Devices 1.0 — `RemainingCapacityLimit` ist Battery System
  Page `0x85`, Usage `0x29`; ein Usage „…LimitSetting" existiert in den Tabellen nicht.
  https://www.usb.org/sites/default/files/documents/pdcv10.pdf
- NUT `drivers/mge-hid.c:1625` — `{ "RemainingCapacityLimitSetting", 0xffff004d }`: der
  Name stammt aus NUTs eigener Tabelle, das Usage liegt auf MGEs Herstellerseite
- NUT `drivers/mge-hid.c:2013-2014` — Doppelabbildung von `battery.charge.low`, Setting
  zuerst (RW), Limit danach (`/* Read only */`)
- NUT `drivers/usbhid-ups.c` `hid_ups_walk()` (HU_WALKMODE_INIT) — First-wins-Unterdrückung
  doppelter NUT-Variablen; deshalb liest NUT auf diesem Gerät `0x22` und nie `0x08`
- MGE-Referenzdeskriptoren, `NUT_MGE_USB_Devices_Draft_AA.pdf` — dieselbe `Cnst`/`Data`-
  Trennung; Usage `0x4D` bleibt unbenannt
- Commit `cf1a42c` in diesem Repo — die zwei Schreib-Lese-Umläufe 30 → 20, die belegen,
  dass `0x08` dem geschriebenen `0x22` folgt

### Bestehender Code (Kind-Repo, Zweig `fix/hid-robustheit`, Stand `f54bb65`)
- `esphome-components/components/ups_hid/protocol_eaton.cpp` — `read_data()`,
  `parse_battery_capacity_report()`, `set_remaining_capacity_limit()`; Einhängepunkt für
  D-04 und D-07
- `esphome-components/components/ups_hid/ups_hid.cpp:36-41` — begründet, warum
  `last_failure_reason_` den Neustart bewusst nicht überlebt (Grundlage von D-16)
- `esphome-components/components/ups_hid/data_battery.h` — `charge_low` und `is_low()`;
  dieses eine Feld speist Sensor, Number-Entity, NUT-Variable und die `LB`-Meldung
  gleichzeitig — der Grund, warum D-05 additiv bleiben muss

### Eltern-Repo
- `eaton-ellipse-eco.yaml` — `ups_hid:`-Block, Diagnose-Entities, `debug:`-Komponente
- `build.sh` / `upload.sh` / `tools/component-sha.sh` — Provenienzkette PROV-01..03;
  `upload.sh` belegt die SHA seit `a9f2223` über die Entity, nicht über das Boot-Log
- `tools/ausfall-mitschnitt.sh` — Mitschnittwerkzeug; drei Auflagen aus D-15
- `tools/nut-vars.py` — NUT-Abfrage, Host per `NUT_HOST` überschreibbar
- `.planning/codebase/TESTING.md` — Testmuster (`OK`/`FAIL`/`SKIP`, Exitcodes)
- `.planning/codebase/CONCERNS.md` — bekannte Robustheitsbefunde

</canonical_refs>

<code_context>
## Existing Code Insights

### Reusable Assets

- **Der Ernstfall-Mitschnitt** (`docs/hid-robustheit/ausfall-2026-08-25-mitschnitt.log.gz`) — das
  Werkzeug hat sich im Ernstfall bewährt und liefert Entity-Zustände und DEBUG-Log im selben
  Strom. Genau dieser Doppelstrom macht den Vergleich „was meldet die Entity" gegen „was
  sagt das Log" hinterher belegbar.
- **`tools/ausfall-mitschnitt.sh --auswerten`** — die Auswertefunktion existiert bereits
  (Verlauf, letzter Zustand, Abbrüche); sie braucht nur die Korrektur aus D-15.1.
- **`upload.sh` mit Exitcode-Systematik 0–6** — nach `a9f2223` prüft es die
  Komponenten-SHA über die Entity `Komponenten-SHA` und verweigert bei unklarem Checkout
  (Exitcode 6) bzw. meldet eine abweichende SHA nach dem Flash (Exitcode 5). Der
  Flash-Vorgang dieser Phase braucht keine neue Mechanik.
- **`tools/parse-hid-rdesc.py`** — beantwortet Deskriptorfragen geräteunabhängig aus der
  Fixture; hat in dieser Besprechung die `Cnst`/`Data`-Trennung geliefert, die D-05
  entscheidet.
- **`tests/hid_coverage_test.sh`** — der Prüfer ist bereits rot mit genau einem Befund. Das
  ist der Sollzustand; HID-03 heißt, diesen einen Befund zu schließen, nicht den Prüfer zu
  ändern.

### Established Patterns

- **Zwei-Repo-Trennung** — Code im gitignoreten `esphome-components/`, Konfiguration,
  Werkzeuge und Doku im Eltern-Repo. Commits gehen getrennt, Text auf Deutsch als
  `<type>(<phase>): <beschreibung>`.
- **Beleg statt Behauptung** — jede Zeile der Deckungstabelle trägt eine Begründung, und
  eine ungemessene Begründung gilt als offen. D-05 folgt derselben Regel: die Entscheidung
  ruht auf Deskriptor, Spezifikation und zwei vorhandenen Messungen, nicht auf Plausibilität.
- **Entities verschwinden nicht und wechseln nicht die Quelle** (D-12 aus Phase 1) — jede
  Änderung an einem bestehenden Messwert reißt eine Lücke in die HA-Historie, die sich
  nachträglich nicht schließen lässt. Deshalb ist D-05 additiv.
- **Zeitbudget im Loop-Task** — Watchdog 5 s bei `protocol_timeout` 15 s je Report. Jeder
  neue Lesevorgang muss sich in dieses Budget einfügen; daraus folgt D-07.

### Integration Points

- `protocol_eaton.cpp` `read_data()` — Ende der Reportkette, Ort des neuen `0x22`-Lesezweigs
  (D-04, D-07)
- `data_battery.h` `charge_low` — das Feld, das **nicht** angefasst wird; die Abweichung aus
  D-05 bekommt ein eigenes Feld daneben
- `eaton-ellipse-eco.yaml` — Ort der neuen Abweichungs-Entity, mit
  `entity_category: diagnostic` nach dem etablierten Muster
- `docs/nut-variablen-abgleich.md` und `docs/offene-punkte.md` — die beiden Dokumente, die
  HID-04 auf den Schlussstand bringt (D-08, D-09)
- `tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv` — die Zeilen zu `0x08` und `0x22`,
  deren Status und Begründung das Geräteergebnis setzt

### Vorsicht

- **Das Gerät ist produktiv, drei Verbraucher hängen daran.** Der Netzausfall aus D-01 ist
  der einzige zugelassene Eingriff; alles andere bleibt beobachtend.
- **Jeder Flash verschiebt die SHA**, an der Tag 0 hängt. Der Termin ist so zu planen, dass
  höchstens zwei Fläshe nötig sind (D-04) und der letzte davon Tag 0 trägt (D-10).
- **`external_components: type: local` pinnt keinen Git-Ref** — die Provenienzkette ist die
  einzige Zuordnung zwischen Nachweis und Codestand.

</code_context>

<specifics>
## Specific Ideas

- **Der Alarm gehört auf `given_up`, nicht auf `unavailable`.** Aus dem Ernstfall
  abgeleitet und vom Nutzer selbst gezogen: Während des Hängers ist Home Assistant gar nicht
  `unavailable` — die API stand die vollen vier Minuten, die Entities behielten ihre Werte.
  `unavailable` wird erst der Neustart selbst. Ein Alarm ohne Verzögerung meldet damit nicht
  den Ausfall, sondern die Heilung. Gemessene Größen für die Parametrierung: Hänger bis
  automatischer Neustart 247 s; Boot bis erster erfolgreicher Lesezyklus 13 s
  (UAT-Grundlinie); `unavailable`-Fenster abgeleitet ~20–40 s (nicht gemessen, die exakte
  Dauer steht in der HA-Historie); ein Ausfall, den die Leiter *nicht* fängt, dauert rund
  9–10 Minuten bis `given_up`. Empfohlene Auslöser: `binary_sensor/USB Recovery Given Up`
  → ON als Hauptalarm, `unavailable` mit `for: 15m` als Netz darunter,
  `sensor/Sekunden seit letztem Lesezyklus > 120` als Frühwarnung, `UPS On Battery` sofort.
  **Liegt außerhalb dieses Repos** — hier als Notiz festgehalten, nicht als Aufgabe.
- **Tempo vor Zurückhaltung, Härte beim Nachweis** — die Linie aus Phase 1 gilt weiter und
  hat sich im Ernstfall bestätigt: der aggressive Auslöser `by_stage2_exhausted` hat nach
  vier statt dreißig Minuten gegriffen.
- **Knappe Führung erwünscht.** Der Nutzer entscheidet die Leitfrage und delegiert die
  Sachfrage („entscheide du", „Recherche-Agent senden und entscheiden"). Downstream-Agenten
  sollen entscheiden, wo eine vertretbare Voreinstellung existiert, und nur dort nachfragen,
  wo ein Fehlgriff das produktive Gerät oder den Nachweis kostet.

</specifics>

<deferred>
## Deferred Ideas

- **Härtung gegen den Ausfall selbst** — der Ernstfall hat gezeigt, dass Lesevorgänge über
  247 s ausbleiben können, ohne dass die Protokollerkennung scheitert (`det=0`, `rd=18`);
  ob dabei die Verbindung stand, ist offen (siehe `<domain>`). Die
  Roadmap legt Härtung ausdrücklich hinter die Beobachtungsfrist: erst beobachten, dann
  härten, wo sich zeigt, dass es nicht reicht. Gehört nach Phase 5, nicht hierher.
- **Ratenbegrenzung und `given_up` bleiben unbelegt** — Folge von D-02. Beide sind nie echt
  ausgelöst worden. Falls die Frist einen zweiten Ausfall bringt, ist das die Gelegenheit;
  andernfalls gehört die Lücke in die Auswertung der Phase 5.
- **Vollständige Parser-Verifikation gegen `usbhid-ups -DDDDD`** — gäbe NUTs eigenen
  geparsten HID-Pfadbaum aus und hielte alle 94 Usage-Pfade gegen einen erprobten Parser
  statt stichprobenartig. Liegt außerhalb HID-01..04; der Gewinn läge in Phase 4
  (vendor-agnostische Werkzeuge). Verlangt Umstecken der USV an einen Linux-Rechner.
- **Blocker A1 und A2 aus `.planning/STATE.md`** (USB-Host-Client-API auf Aufrufer aus
  mehreren Tasks auditieren; `ASSERTION_LEVEL` klären und den
  `get_string_descriptor()`-Zwilling-Bug fixen) — in `01-CONTEXT.md` als „vor Phase 2 zu
  entscheiden" zurückgestellt und **bis heute keiner Phase zugeordnet**. Ein `abort()` aus
  einer USB-Stack-Assertion reißt an der Erholungsleiter vorbei. Weiterhin offen: als
  Anforderung nachtragen, als Zwischenphase einschieben, oder als Restrisiko annehmen.
- **HA-Alarmierung auf `given_up` umstellen** — siehe `<specifics>`; außerhalb dieses Repos.
- **Wortlaut von RECOV-05 korrigieren** — aus `01-CONTEXT.md` übernommen: die Anforderung
  verlangt eine Sperre auch bei reinem Batteriebetrieb, D-07 der Vorphase setzt bewusst nur
  die LB-Sperre. Beim Phasenübergang nachzuziehen.

### Beim Phasenübergang in PROJECT.md nachzuziehen

Drei Einträge unter *Out of Scope* sind durch diese Besprechung überholt:

1. „Künstlich provozierter Ausfall vor der Beobachtungsfrist" — durch D-01 für den
   Netzausfall aufgehoben, für den USB-Abriss durch D-02 bestätigt
2. „Syslog, NVS-Ablage, Dauer-Logmitschnitt" — durch D-14 für den Dauermitschnitt aufgehoben
3. Der Key-Decision-Eintrag „Kein künstlich provozierter Ausfall zum Beweis der
   Erholungsleiter" trägt die Begründung „eine störungsfreie Frist belegt nicht, dass die
   Leiter greift" — dieser Preis ist am 2026-08-25 hinfällig geworden, weil die Leiter im
   Ernstfall gegriffen hat. Der Eintrag gehört auf ✓ mit Verweis auf den Ausfallbericht.

</deferred>

---

*Phase: 2-Gerätedurchgang — Rollout, Deckungsabgleich, Startfreigabe*
*Context gathered: 2026-08-25*
