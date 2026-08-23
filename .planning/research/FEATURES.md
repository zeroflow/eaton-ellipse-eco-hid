# Feature Research

**Domain:** Selbstheilender ESP32-S3 USB-Host-HID-Bridge mit eingebettetem NUT-Server (ESPHome External Components) — Meilenstein „stabilisieren, zurückgeben, begehbar machen"
**Researched:** 2026-08-23
**Confidence:** MEDIUM

Dieses Dokument deckt bewusst nur die drei Zielfähigkeiten dieses Meilensteins ab (Beobachtbarkeit/Selbstheilung, Upstream-Rückgabe, wiederverwendbare HID-Analysemethode) sowie den Kontext des NUT-Client-Verhaltens. Die bereits bewährten Basisfähigkeiten (HID-Auslesen, NUT-Server, HA-API, OTA) sind laut `PROJECT.md` „Validated" und werden hier nicht erneut recherchiert.

## Kontext: Verhalten der stromabwärtigen NUT-Clients bei Ausfall

Drei produktive Verbraucher hängen am NUT-Server dieses Geräts (HA, pfSense, Proxmox). Ihr Verhalten bei Serverausfall bestimmt, welche Diagnoseinformationen wirklich Wert haben:

- **upsmon (generisch, auch auf pfSense/Proxmox-Host relevant):** Ein Status-Poll, der ausbleibt, markiert die USV als *stale*; bleibt sie länger als `DEADTIME` stale, gilt sie als *dead* (`DEADUPS`). Eine tote USV, die zuletzt „on battery" war, wird als kritisch (Low-Battery) angenommen und kann ein `FSD` (Forced Shutdown) auslösen — Slaves warten dann bis `HOSTSYNC` auf das FSD-Flag vom Master und fahren sonst eigenständig herunter, weil sie den Master als kaputt annehmen. Notify-Klassen: `ONLINE`, `ONBATT`, `LOWBATT`, `FSD`, `COMMOK`, `COMMBAD`, `SHUTDOWN`, `REPLBATT`, `NOCOMM`.
- **pfSense-NUT-Paket:** Verbindungsverlust löst `COMMBAD` aus („Communications with UPS lost"); bekanntes Betriebsrisiko sind Paket-Restarts bei Interface-Linkwechseln, die NUT unnötig neu starten und Logs mit „Poll UPS failed – Driver not connected" fluten.
- **Home Assistant NUT-Integration:** Bei Verbindungsabbruch gehen die Entities auf `unavailable`; dokumentiert sind Fälle mit wiederholtem Verbindungsverlust (mehrfach täglich), die nur ein Reload der Integration oder ein Host-Neustart behebt. Diagnose-Entities der Integration selbst sind standardmäßig deaktiviert — nicht mit einem echten Verbindungsfehler verwechseln.

**Implikation für dieses Projekt:** Die bereits vorhandene `DATA-STALE`-Antwort des eigenen NUT-Servers ist genau der Mechanismus, den alle drei Clients erwarten (Analogon zu `stale`/`DEADTIME` bei upsmon) — sie verhindert ein stilles Erfinden von Werten und lässt die Clients ihr eigenes, bereits eingebautes Stale-Handling greifen. Ein Firmware-Reboot als tiefste Erholungsstufe ist aus Client-Sicht unkritisch, *solange er kurz genug bleibt, dass keine Seite in `DEADUPS`/`FSD`/`unavailable` läuft* — das begründet, warum `safe_reboot()` als akzeptierte Erholungsstufe gilt (Decision in `PROJECT.md`) und warum die Beobachtungsgrößen dieses Meilensteins auf „Alter des letzten erfolgreichen Reads" zielen sollten, nicht nur auf binäres Online/Offline.

## Feature Landscape

### Table Stakes (für dieses Meilenstein-Ziel unverzichtbar)

| Feature | Warum erwartet | Komplexität | Notes |
|---------|--------------|------------|-------|
| Diagnose-Entity „letzter Fehlergrund" je Erholungsstufe | Ohne einen lesbaren Grund ist ein Aussetzer im Nachhinein nicht erklärbar — genau die Lücke, die die zwei ungeklärten Ausfälle offengelegt haben | LOW | Als `text_sensor` mit `entity_category: diagnostic`; Werte sollten stabile, kurze Enum-Strings sein (kein Freitext), damit HA-Automationen/Verlauf darauf reagieren können |
| Getrennte Fehlerzähler je Erholungsstufe (Erkennung vs. Lesefehler, laut Projektstand bereits im Fork vorhanden) | Ein einzelner Gesamtzähler verschleiert, welche Stufe tatsächlich greift; Betriebspraxis bei vergleichbaren Embedded-Selbstheilungssystemen trennt Fehlerklassen konsequent | LOW | Als `sensor` mit `state_class: total_increasing`, `entity_category: diagnostic`; Zähler dürfen bei Reboot auf 0 fallen — das ist normkonform für `total_increasing`, HA erkennt den Reset |
| „Alter des letzten erfolgreichen Reads" als eigene Diagnose-Größe | Ist die konventionelle Ergänzung zu „online/offline" bei USB-Host-Bridges: zeigt schleichende Verschlechterung (immer länger werdende Lücken), bevor ein Aussetzer komplett ausfällt | LOW–MEDIUM | Zwei gängige Varianten: `device_class: timestamp` („Zeitpunkt des letzten Reads") oder `sensor` in Sekunden mit `state_class: measurement`. Für Langzeit-Trend (14-Tage-Nachweis) ist die Timestamp-Variante besser auswertbar, da HA daraus in Automationen/Templates die Dauer selbst ableiten kann |
| Reset-Grund als Diagnose-Entity | Ist das ESPHome-Standardmuster (`debug`-Komponente liefert `reset_reason` als `text_sensor`); unterscheidet „Watchdog/Panik-Reboot" von „bewusster `safe_reboot()`" — genau die Unterscheidung, die zur nachträglichen Fehlerklassifizierung gebraucht wird | LOW | Bekannte Lücke: nicht jede Reset-Ursache wird auf jedem Chip zuverlässig erkannt (dokumentierte Community-Berichte, z.B. ESP32-C6) — als Grenze der Aussagekraft dokumentieren, nicht stillschweigend hinnehmen |
| Korrekte `entity_category`/`device_class`/`state_class`-Zuordnung auf allen neuen Diagnose-Entities | Ohne `state_class` läuft keine Langzeitstatistik in HA (Recorder/History bleibt leer); `entity_category: diagnostic` hält die Entities aus dem normalen Dashboard fern, wo sie nicht hingehören | LOW | Zähler → `total_increasing`; Momentanwerte (z.B. „Sekunden seit letztem Read") → `measurement`; Zeitpunkte → `device_class: timestamp` ohne `state_class` |
| Erholungsleiter fängt einen Aussetzer ohne manuelles Zutun, letzte Stufe `safe_reboot()` | Ist der Kernwert des Meilensteins selbst (siehe „Core Value" in `PROJECT.md`) und deckt sich mit dem branchenüblichen Muster „eskalierende Recovery-Stufen, Reboot als letzte, nie übersprungene Stufe" | Bereits implementiert (Stufen 0,1,2,4) | Aus Recherche zu vergleichbaren Embedded-Systemen: ein finaler, unbedingter Reboot als Fallback ist Konvention, kein Notbehelf — deckt sich mit der Projektentscheidung, `safe_reboot()` „ohne Vorbehalt" zuzulassen |
| 14-Tage-Nachweis mit belegter HA-Historie | Ist die einzige Form von Beweis, die mit dem gewählten Einkanal-Ansatz (nur HA-Diagnose-Entities, kein Syslog) überhaupt möglich ist | Betrieblich, kein Code | Setzt voraus, dass alle obigen Diagnose-Entities *vor* Beginn der Beobachtungsfrist bereits scharf sind — sonst verstreicht die Frist ohne auswertbare Daten |
| Build-Fix-PR bei Upstream, für sich lesbar | Kleine, fokussierte PRs sind branchenweiter Konsens (Review-Aufwand wächst überproportional mit Umfang; Richtwert ~300–500 geänderte Zeilen); unrelated Fixes gehören in eigene Commits/PRs | LOW–MEDIUM | Deckt sich mit der bereits getroffenen Projektentscheidung, Build-Fixes und Eaton-Protokoll getrennt einzureichen |
| Eaton/MGE-Protokoll-PR bei Upstream, für sich lesbar | Gleiche Begründung; zusätzlich: ein Protokoll-Treiber ist inhaltlich unabhängig von Plattform-Guards/Namensraum-Fixes und sollte separat reviewbar sein | LOW–MEDIUM | — |
| Abgleich beider PRs gegen bereits offene Upstream-PRs vor Einreichung | Duplicate PRs sind ein bekanntes, dokumentiertes Ärgernis für Maintainer (verschwendete Reviewzeit, Frustration); Projekt-Constraint nennt explizit bereits offene PRs bei `bullshit/esphome-components` | LOW | Rein recherchierend (offene PRs/Issues durchsehen), kein Code |
| Vendor-agnostische Werkzeuge (`tools/collect-hid-rdesc.sh`, `tools/parse-hid-rdesc.py`, `tests/hid_coverage.py`) | Ohne Eaton-Annahmen nutzbar zu sein ist Vorbedingung dafür, dass ein Dritter (APC-Fall) sie überhaupt anwenden kann | MEDIUM | Betrifft eher Codeänderung (Parametrisierung statt harter Eaton-Konstanten) als Recherche — hier nur als Abhängigkeit vermerkt |
| Agenten-taugliche Methodendoku (Werkzeuge, Reihenfolge, Fallstricke, Abbruchkriterien) | Etablierte Praxis bei USB-HID-Reverse-Engineering ist ein fester Ablauf: Deskriptor extrahieren (`lsusb -v`, sysfs `report_descriptor`, `usbhid-dump`) → parsen/dekodieren (`hidrd`) → gegen bekannte Usage-Tables abgleichen → bei Bedarf Live-Traffic mitschneiden (Wireshark+USBPcap). Eine Agenten-SOP unterscheidet sich von einem Mensch-Tutorial dadurch, dass Entscheidungspunkte explizit mit Logik hinterlegt sind statt dem Leserurteil überlassen zu werden, und dass Stop-/Abbruchregeln benannt sind | MEDIUM | Konkretes Vorbild in diesem Projekt selbst: der eigene, bereits gescheiterte Versuch, den Deskriptor per `GET_DESCRIPTOR(0x22)` vom ESP32 zu holen (drei Anläufe, zwei Geräteabstürze) — genau ein Beispiel für ein Abbruchkriterium, das in die Methodendoku gehört |

### Differentiators (über das Nötige hinaus, aber wertvoll)

| Feature | Value Proposition | Komplexität | Notes |
|---------|-------------------|------------|-------|
| Nachträgliche Fehlerklassifizierung der zwei historischen Ausfälle | Schließt den Bogen zum eigentlichen Anlass des Meilensteins; falls die vorhandenen Spuren (Reset-Grund, Boot-Banner-Zeitstempel) das zulassen, liefert das echte Evidenz statt Vermutung | LOW (wenn Daten reichen) – nicht erzwingbar | Projekt erlaubt explizit auch das Ergebnis „nicht mehr rekonstruierbar, begründet festgehalten" — kein Blocker für den Meilenstein |
| `device_class: timestamp` statt reiner Sekunden-Zähler für „letzter Read" | Erlaubt HA-seitig direkte Nutzung in Vorlagen/Automationen (`now() - state`) ohne eigene Umrechnung — kleiner DX-Gewinn gegenüber der Minimalvariante | LOW | Kein Muss, aber conventioneller State-of-the-Art bei vergleichbaren „Zuletzt gesehen"-Diagnose-Entities in ESPHome-Projekten |
| Klare Enum-Werte für „letzter Fehlergrund" statt Freitext | Erlaubt spätere Auswertung/Automationen (z.B. „bei Stufe 4 benachrichtigen") ohne String-Parsing | LOW | Reine Konventionsfrage bei der Entity-Gestaltung, kein zusätzlicher Code |

### Anti-Features (bewusst nicht bauen)

Alle folgenden Punkte sind bereits in `PROJECT.md` unter „Out of Scope" oder als „Constraints"/„Key Decisions" festgehalten. Sie werden hier nur mit der recherchierten Begründung verknüpft, nicht neu vorgeschlagen:

| Anti-Feature | Warum es verlockend wirkt | Warum problematisch | Stattdessen |
|--------------|---------------|-------------------|-------------|
| Zusätzlicher Log-Kanal (Syslog, NVS-Ablage, Dauer-Mitschnitt) | Vergleichbare Embedded-Selbstheilungssysteme nutzen oft mehrgleisige Diagnose (lokales Log + Remote-Telemetrie) | Zusätzlicher Kanal für dieselbe Aussage, die HA-Entities bereits liefern; erhöht Flash-Verschleiß/Komplexität ohne neuen Erkenntnisgewinn, wenn der einzige Konsument ohnehin HA ist | HA-Diagnose-Entities als alleiniger Kanal (bereits Projekt-Constraint) |
| PR mit Robustheits-Ladder an Upstream jetzt einreichen | Der Code liegt bereits vollständig im Fork, „warum nicht gleich mit einreichen" | Unbewiesenes anbieten — die Erholungsleiter ist noch nie gegen den echten Fehlerfall angetreten; ein Merge unbewährten Codes wäre ein schlechter Dienst am Maintainer | Erst 14-Tage-Nachweis, PR erst im Folge-Meilenstein |
| Merge des eigenen PRs als Erfolgskriterium dieses Meilensteins behandeln | Naheliegende Definition von „fertig" | Liegt außerhalb der eigenen Kontrolle (Maintainer-Reaktionszeit, Reviewpräferenzen); ein extern kontrolliertes Kriterium blockiert den eigenen Meilenstein unnötig | Erfolg = „PR gestellt, gegen bestehende PRs abgeglichen" |
| Root-Port-Stromschaltung (Erholungsstufe 3) reparieren oder ersetzen | Naheliegende „vierte Stufe" einer Recovery-Leiter | Hardware-Messung (M1) ist durchgefallen: VBUS bleibt konstant bei 4,8 V, der Port ist auf dieser Hardware schlicht nicht schaltbar — kein Software-Problem, das sich lösen ließe | Als dauerhaft aus dokumentieren, nicht weiter verfolgen |
| Endnutzer-Tutorial (Klick-Rezept) für neue USV-Modelle | Klingt zugänglicher, breiteres Publikum | Zielleser ist ein Agent mit Werkzeugzugriff, kein Mensch ohne Vorwissen — ein Tutorial für Menschen bräuchte andere Erklärtiefe und würde die Abbruchkriterien/Entscheidungslogik verwässern, die ein Agent braucht | Agenten-SOP mit expliziten Entscheidungspunkten und Abbruchkriterien |
| APC-Treiber/-Unterstützung selbst entwickeln | Wäre die naheliegende Fortsetzung, wenn man schon die Methode hat | Verantwortungsverschiebung: der Freund kennt sein Gerät, wir liefern Werkzeug+Methode, nicht Domänenwissen über ein fremdes Produkt, das wir nicht besitzen | Werkzeuge + Methodendoku liefern, Analyse bleibt beim Gerätebesitzer |
| ESP32-seitiges `GET_DESCRIPTOR(0x22)` als Erhebungsweg (weiter-)verfolgen | Wäre „näher am Zielsystem", vermeintlich eleganter als ein Umweg über einen Linux-Rechner | Drei Anläufe, zwei Geräteabstürze, einer unaufgeklärt am produktiven Gerät — das Risiko steht in keinem Verhältnis zum Nutzen, wenn der Linux-Weg dasselbe Ergebnis liefert | debugfs-Erhebung am Linux-Rechner bleibt der belegte Weg |

**Nicht bereits in PROJECT.md, aber aus der Recherche als generische Fallstricke vergleichbarer Projekte ergänzenswert (zur Vermeidung von Scope-Creep im weiteren Verlauf, nicht als konkretes Out-of-Scope-Item):**

| Anti-Feature | Warum es verlockend wirkt | Warum problematisch | Stattdessen |
|--------------|---------------|-------------------|-------------|
| Automatischer Subdriver-Generator, der aus einem HID-Deskriptor „blind" eine NUT-Mapping-Tabelle erzeugt | Würde die Methodendoku scheinbar überflüssig machen | NUT-Konvention verlangt explizit *keine* erfundenen Namen, sondern Abgleich gegen `docs/nut-names.txt` — das ist eine Entscheidung, die Domänenwissen braucht und sich nicht automatisieren lässt, ohne stille Fehlzuordnungen zu riskieren | Methodendoku mit Entscheidungspunkten statt Automat |
| Web-Dashboard/GUI für Diagnose zusätzlich zu HA-Entities | Wirkt komfortabler als HA-YAML/Lovelace | Zweiter Beobachtungskanal, den Constraint „nur ein Kanal" bewusst ausschließt; pflegeintensiv auf einem Gerät mit begrenztem Flash/RAM | HA-Diagnose-Entities, ggf. eine Beispiel-Lovelace-Karte als Doku, kein eigener Server |

## Feature Dependencies

```
Diagnose-Entities (Fehlerzähler, letzter Grund, Alter, Reset-Grund)
    └──requires──> korrekte entity_category/device_class/state_class-Zuordnung
                       └──enables──> auswertbare HA-Langzeithistorie

14-Tage-Dauerbetriebsnachweis
    └──requires──> Diagnose-Entities (müssen VOR Beobachtungsbeginn scharf sein)
    └──requires──> Erholungsleiter läuft bereits auf dem produktiven Gerät

Nachträgliche Fehlerklassifizierung der 2 historischen Ausfälle
    └──depends on──> vorhandene Spuren (Reset-Grund, Boot-Banner-Zeitstempel) — evtl. nicht ausreichend

Build-Fix-PR ──unabhängig von──> Eaton-Protokoll-PR   (bewusst getrennt, siehe Key Decision)
Build-Fix-PR ──requires──> Abgleich gegen offene Upstream-PRs
Eaton-Protokoll-PR ──requires──> Abgleich gegen offene Upstream-PRs

Robustheits-PR an Upstream (künftiger Meilenstein) ──requires──> 14-Tage-Nachweis erfolgreich

Agenten-Methodendoku ──requires──> vendor-agnostische Werkzeuge (tools/*, tests/hid_coverage.py)
Agenten-Methodendoku ──enhances──> künftige APC-Analyse durch Dritten (liegt aber außerhalb dieses Repos)
```

### Dependency Notes

- **Diagnose-Entities requires korrekte entity_category/device_class/state_class:** Ohne `state_class` bleibt HAs Recorder/Statistics für den Wert leer — der 14-Tage-Nachweis wäre dann zwar technisch beobachtbar, aber nicht als Verlauf auswertbar. Diese Zuordnung ist deshalb keine Kosmetik, sondern Vorbedingung für den Nachweis selbst.
- **14-Tage-Nachweis requires Diagnose-Entities vor Beobachtungsbeginn:** Die Reihenfolge ist in `PROJECT.md` bereits als Entscheidung festgehalten („erst ausrollen und beobachtbar machen, dann beobachten"). Eine Verletzung dieser Reihenfolge (z.B. Beobachtungsfrist starten, während Entities noch nachgezogen werden) würde die ersten Tage der Frist entwerten.
- **Build-Fix-PR unabhängig von Eaton-Protokoll-PR:** Beide sind inhaltlich getrennt und sollten es auch als PRs bleiben — deckt sich mit der Branchenkonvention „ein Commit/eine PR = eine logische Änderung" und mit der bereits getroffenen Projektentscheidung.
- **Beide Upstream-PRs requires Abgleich gegen offene PRs:** Reine Rechercheaufgabe (GitHub-PR-Liste des Ziel-Repos durchsehen), aber zwingende Vorbedingung — Duplicate-PR-Einreichung ist ein dokumentiertes, vermeidbares Ärgernis.
- **Agenten-Methodendoku requires vendor-agnostische Werkzeuge:** Eine Methodendoku, die auf Eaton-spezifische Tool-Ausgaben verweist, ist für den APC-Fall wertlos. Die Werkzeuge müssen zuerst (oder parallel) generalisiert werden.
- **Robustheits-PR requires 14-Tage-Nachweis:** Explizit in `PROJECT.md` als Out-of-Scope-Reihenfolge festgehalten — dieser Meilenstein liefert die Vorbedingung, nicht den PR selbst.

## MVP Definition

*„MVP" bezieht sich hier auf den Umfang dieses Meilensteins, nicht auf das Gesamtprojekt — die Basisfähigkeiten sind bereits „Validated".*

### Launch With (dieser Meilenstein)

- [ ] Diagnose-Entities für jeden USB-Aussetzer: Fehlerzähler je Erholungsstufe, letzter Grund, Alter des letzten erfolgreichen Reads, Reset-Grund — mit korrektem `entity_category`/`device_class`/`state_class`
- [ ] Erholungsleiter läuft im Dauerbetrieb auf dem produktiven Gerät (Code bereits vorhanden, braucht Rollout+Beobachtung)
- [ ] 14 Tage Dauerbetrieb ohne manuellen Eingriff, mit belegter HA-Historie
- [ ] Build-Fix-PR bei Upstream, abgeglichen gegen offene PRs
- [ ] Eaton-Protokoll-PR bei Upstream, abgeglichen gegen offene PRs
- [ ] Vendor-agnostische Werkzeuge (ohne Eaton-Annahmen)
- [ ] Agenten-taugliche Methodendoku (Reihenfolge, Werkzeuge, Fallstricke, Abbruchkriterien)

### Add After Validation (falls Daten reichen)

- [ ] Nachträgliche Fehlerklassifizierung der zwei historischen Ausfälle — nur wenn vorhandene Spuren das zulassen; sonst begründet als „nicht rekonstruierbar" dokumentieren

### Future Consideration (expliziter künftiger Meilenstein, nicht dieser)

- [ ] Robustheits-PR an Upstream — gate: erfolgreicher 14-Tage-Nachweis

### Dauerhaft ausgeschlossen (kein „später", sondern hardwarebedingt/bewusst nie)

- Erholungsstufe 3 (Root-Port-Stromschaltung) — Hardware kann das nicht
- Endnutzer-Tutorial für neue USVs — falscher Zielleser
- Eigener APC-Treiber — falscher Verantwortungsträger
- Zusätzlicher Beobachtungskanal (Syslog/NVS/Mitschnitt) — bewusste Kanalbeschränkung

## Feature Prioritization Matrix

| Feature | User Value | Implementation Cost | Priority |
|---------|------------|---------------------|----------|
| Diagnose-Entities (Zähler, Grund, Alter, Reset-Grund) mit korrekter HA-Klassifizierung | HIGH | LOW | P1 |
| 14-Tage-Dauerbetriebsnachweis | HIGH | LOW (Betrieb, kein Code) | P1 |
| Build-Fix-PR bei Upstream | MEDIUM | LOW | P1 |
| Eaton-Protokoll-PR bei Upstream | MEDIUM | LOW–MEDIUM | P1 |
| Abgleich gegen offene Upstream-PRs | HIGH (verhindert verschwendete Arbeit) | LOW | P1 |
| Vendor-agnostische Werkzeuge | HIGH (Vorbedingung für Methodendoku) | MEDIUM | P1 |
| Agenten-Methodendoku | HIGH (konkreter externer Anlass: APC-Fall) | MEDIUM | P1 |
| Nachträgliche Fehlerklassifizierung der 2 Altfälle | LOW–MEDIUM (schließt Anlass-Bogen, aber nicht meilenstein-kritisch) | LOW, falls Daten reichen | P2 |
| `device_class: timestamp` statt Sekunden-Zähler | LOW (DX-Komfort) | LOW | P3 |

**Priority key:**
- P1: Muss für diesen Meilenstein erfüllt sein
- P2: Sollte erfüllt werden, blockiert Meilenstein aber nicht
- P3: Nice to have, keine Auswirkung auf Meilenstein-Erfolg

## Competitor / Comparable-System Feature Analysis

| Aspekt | NUT `usbhid-ups` (etablierter Referenztreiber) | Typisches ESPHome External Component (Diagnose-Konvention) | Dieses Projekt |
|--------|--------------|--------------|--------------|
| Fehlerdiagnose bei Verbindungsverlust | Syslog-Meldungen (`COMMBAD`/`COMMOK`/`NOCOMM`), kein persistenter Zähler im Treiber selbst | `debug`-Komponente mit `reset_reason`-Text-Sensor als Standardmuster; darüber hinaus meist projektspezifisch | Diagnose-Entities mit `entity_category: diagnostic`, `state_class`-konforme Zähler je Erholungsstufe — mehr Struktur als der NUT-Referenztreiber, weil hier Persistenz/Verlauf in HA das erklärte Ziel ist |
| Umgang mit veralteten Daten | `stale`/`dead`-Zustandsmaschine mit `DEADTIME`, propagiert über `DEADUPS`/`FSD` an Clients | kein Standardmuster, projektspezifisch | `DATA-STALE`-Antwort im eigenen NUT-Server (bereits „Validated") — kompatibel zum Erwartungsmuster der Clients |
| Erweiterbarkeit für neue Geräte | Formalisierter Subdriver-Mechanismus (`USBHID_UPS_SUBDRIVERS`, `hid2nut`-Mapping gegen `nut-names.txt`) | kein Standard — jedes External Component ist für sich | Ziel dieses Meilensteins: eigene, agenten-taugliche Methodik als Äquivalent zu NUTs Subdriver-Doku, aber auf Deskriptor-Analyse statt Mapping-Tabellen-Erstellung fokussiert |
| Beitrag an Upstream | N/A (ist selbst der Referenzpunkt) | Variiert stark; offizielles ESPHome-Ökosystem nutzt CODEOWNERS + Maintainer-Review, kleine fokussierte PRs bevorzugt | Übernimmt dieselbe Konvention (klein, fokussiert, gegen offene PRs abgeglichen) für einen Drittanbieter-Fork ohne formales CODEOWNERS |

## Sources

- Home Assistant Developer Docs — Sensor Entity, Entity-Eigenschaften (`entity_category`, `device_class`, `state_class`): https://developers.home-assistant.io/docs/core/entity/sensor/ , https://github.com/home-assistant/developers.home-assistant/blob/master/docs/core/entity.md — MEDIUM (offizielle Doku, per WebSearch abgerufen, nicht Context7-verifiziert)
- ESPHome Debug Component (`reset_reason`): https://esphome.io/components/debug/ — MEDIUM
- ESPHome Uptime Sensor/Text Sensor: https://esphome.io/components/sensor/uptime/ , https://esphome.io/components/text_sensor/index.html — MEDIUM
- ESP32-S3 USB-Host-Instabilitäten (Reset/CDC-Reconnect): https://github.com/espressif/esp-idf/issues/9826 , https://esp32.com/viewtopic.php?f=2&t=35000 , https://docs.espressif.com/projects/esp-idf/en/stable/esp32s3/api-reference/peripherals/usb_host.html — LOW/MEDIUM gemischt (Issue-Tracker + offizielle ESP-IDF-Doku)
- NUT `upsmon.conf` Manpage (stale/DEADTIME/DEADUPS/FSD/HOSTSYNC/Notify-Flags): https://manpages.debian.org/unstable/nut-client/upsmon.8.en.html , https://networkupstools.org/docs/user-manual.chunked/Configuration_notes.html — HIGH (offizielle Projekt-Doku)
- NUT Developer Guide, neue Treiber/Subdriver: https://networkupstools.org/docs/developer-guide.chunked/new-drivers.html — HIGH (offizielle Projekt-Doku)
- Home Assistant NUT-Integration, bekannte Verbindungsprobleme: https://github.com/home-assistant/core/issues/161259 , https://github.com/hassio-addons/addon-nut/issues/224 — LOW (Community-Issue-Reports, illustrieren aber ein reales, wiederkehrendes Muster)
- pfSense/NUT-Betriebspraxis: https://forum.netgate.com/topic/182641/nut-losing-connection-w-ups-when-wan-disconnects , https://nguvu.org/pfsense/network%20ups%20tools%20(nut)/pfsense-ups-nut/ — LOW (Community-Forum)
- PR-Best-Practices (Größe, ein Commit = eine Änderung, unrelated Fixes trennen): https://blog.ploeh.dk/2015/01/15/10-tips-for-better-pull-requests/ , https://mattermost.com/blog/submitting-great-prs/ — LOW/MEDIUM (Community-Blogposts, aber konsistent über mehrere unabhängige Quellen)
- ESPHome-Ökosystem CODEOWNERS/Contributing: https://developers.esphome.io/contributing/submitting-your-work/ , https://github.com/esphome/esphome/blob/dev/CODEOWNERS — MEDIUM (offizielle Doku des Referenz-Repos; gilt für den Drittanbieter-Fork nur sinngemäß)
- Duplicate-PR-Problematik: https://dl.acm.org/doi/10.1145/3131704.3131725 , https://docs.github.com/en/issues/tracking-your-work-with-issues/administering-issues/marking-issues-or-pull-requests-as-a-duplicate — MEDIUM (akademisch + offizielle GitHub-Doku)
- Agenten-SOP vs. Mensch-Tutorial: https://medium.com/@shyamkulkarni94/how-runbooks-turn-agentic-ai-into-a-reliable-incident-investigator-7a32dd2efdea , https://fin.ai/glossary/ai-agent-sop — LOW (Blog/Glossar-Quellen, thematisch aber deckungsgleich mit dem im Projekt selbst schon erprobten Methodik-Ansatz z.B. `tests/hid_coverage_test.sh`)
- USB-HID-Deskriptor-Reverse-Engineering-Methodik: https://popovicu.com/posts/how-to-reverse-engineer-usb-hid-on-linux/ , https://github.com/charlysan/pyrfidhid/wiki/Reverse-Engineering-A-USB-HID-RFID-Reader-Writer — LOW (Community-Tutorials, decken sich aber mit dem bereits im Projekt gewählten Linux/debugfs-Weg)
- NUT `usbhid-ups`-Subdriver-Mechanismus, `nut-names.txt`-Konvention: https://github.com/networkupstools/nut/blob/master/drivers/usbhid-ups.c , https://manpages.debian.org/trixie/nut-server/usbhid-ups.8.en.html — HIGH (offizieller Quellcode/Manpage)

Alle Funde wurden über den `websearch`-Provider (Confidence-Klassifizierung: LOW, unverifiziert) abgerufen; wo die zugrunde liegende Quelle selbst offizielle Projekt-/Herstellerdokumentation ist (NUT-Manpages, ESPHome-Doku, HA-Developer-Doku, offizieller NUT-Quellcode), ist das oben vermerkt und die inhaltliche Verlässlichkeit höher einzuschätzen als die reine Tool-Klassifizierung nahelegt. Reine Community-/Forum-/Blog-Quellen sind als solche markiert und sollten bei sicherheits- oder betriebskritischen Entscheidungen nicht alleinstehend als Beleg dienen.

---
*Feature research for: Selbstheilende USV-HID-Bridge — Beobachtbarkeit, Upstream-Rückgabe, wiederverwendbare Analysemethode*
*Researched: 2026-08-23*
