# Bericht D — Passt die Erklärung zum beobachteten Verhalten?

Blickwinkel: von der Beobachtung her, nicht vom Code her. Ich melde keine Codebefunde mit
Schweregrad — das ist Aufgabe von A/B/C. Ich prüfe, welche Randbedingungen das beobachtete
Verhalten für jede Erklärung setzt, und was fehlt, um zwischen Kandidaten zu entscheiden.

## Zeitleiste der Vorfälle

| Datum/Zeit | Ereignis | Quelle |
|---|---|---|
| 2026-08-21 | `ARBEITSSTAND.md` verfasst — kein Wort zu einem USB-Hang der USV. Dort dokumentierte Abstürze betreffen einen anderen Vorgang (Report-Deskriptor-Abruf per `GET_DESCRIPTOR(0x22)`, siehe unten). | `ARBEITSSTAND.md:495-527`, `docs/offene-punkte.md` „Warnung: Task 1" |
| „Stand 2026-08-22" | `docs/code-review-hid-nut.md` erstellt, markiert Befunde 1 (LB-Unterdrückung) und 2 (UAF beim Transfer-Timeout) als „behoben". **Widerspruch:** die zugehörigen Fix-Commits (`660185f`, `d338c7b`) sind auf **2026-08-23 09:50** datiert — einen Tag nach dem im Dokument genannten Stand. | `docs/code-review-hid-nut.md:3,8`; `git log` esphome-components |
| 2026-08-23, Uhrzeit unbekannt | **Vorfall A:** USB-Verbindung zur USV fällt aus. Firmware läuft normal weiter (Ethernet/API/Webserver/NUT antworten), liest aber keine UPS-Daten mehr. Behoben durch ESP32-Neustart — **nicht beim ersten, erst beim zweiten Versuch.** Einziger Vorfall mit eigenem, detailliertem Beleg im Repo. | `eaton-ellipse-eco.yaml:225-241`; Commit-Body `bd16ddd` |
| 2026-08-23, Uhrzeit/Datum unbekannt | **Vorfall B:** dieselbe äußere Symptomatik, behoben durch Abziehen und erneutes Anstecken des USB-Kabels. **Keine eigene Primärquelle im Repo** — nur als zusammenfassende Nebenerwähnung in der Zyklus-Charta und in `kontext.md`, ohne Datum, Uhrzeit, Firmware-Stand, Dauer oder Begründungstext. | `docs/superpowers/plans/2026-08-23-hid-robustheit.md:7-10`; `kontext.md` |
| 2026-08-23, 09:48–09:51 | Commit-Burst über beide Repos: `e5ecfb6`, `bd16ddd` (Hauptrepo) sowie `660185f`, `e3dfc2c`, `d338c7b`, `35251da` (esphome-components) — alle innerhalb von drei Minuten. Dazu `docs/code-review-hid-nut.md` (Commit `e56ea5a`, ebenfalls 09:51). | `git log --pretty=format:'%h %ad %s' --date=iso` in beiden Repos |
| 2026-08-23, aktueller Zyklus | Charta `docs/superpowers/plans/2026-08-23-hid-robustheit.md` stellt „Ursache eingrenzen" als Ziel 1 — die Ursache ist zu diesem Zeitpunkt weiterhin nicht geklärt. | `docs/superpowers/plans/2026-08-23-hid-robustheit.md:17-19` |

## Was gesichert ist

1. Während beider Ausfälle lief die Firmware weiter: Ethernet, API, Webserver und NUT-Server
   antworteten. `kontext.md`, YAML-Kommentar `eaton-ellipse-eco.yaml:235-236`.
2. Kein Absturz, kein Watchdog-Reboot, kein Log-Sturm — das steht so, wörtlich, im
   gemeinsamen Kontext. `kontext.md` Abschnitt „Der Vorfall".
3. Nur **ein** Vorfall ist mit Reparaturmethode und Begründung im Detail dokumentiert
   (Vorfall A, Neustart-Fix). Für den zweiten Vorfall (Kabel-Fix) existiert im gesamten
   durchsuchten Repo keine eigenständige Aufzeichnung — er ist nur eine Zusammenfassungszeile.
4. Der tatsächliche Build hat den Task-Watchdog mit **5 Sekunden Timeout und `PANIC=y`**
   konfiguriert: `.esphome/build/eaton-ellipse-eco/sdkconfig.eaton-ellipse-eco:1321-1324`
   (`CONFIG_ESP_TASK_WDT_TIMEOUT_S=5`). Das ist keine Annahme aus der Charta, sondern am
   tatsächlichen Build-Artefakt nachgesehen.
5. Weder für Vorfall A noch B liegt ein Boot- oder Crash-Log im Repository. Das
   `grep -rl "GET_REPORT\|Guru Meditation\|task_wdt\|rst:0x"` aus dem Auftrag trifft nur auf
   `ARBEITSSTAND.md` und `docs/code-review-hid-nut.md` — beide beziehen sich auf **andere**,
   ältere Abstürze (den Report-Deskriptor-Abruf, siehe unten), nicht auf diesen Vorfall. Der
   YAML-Kommentar selbst hält fest, dass der Boot-Log, der den genauen Fehlerzweig gezeigt
   hätte, „nach einem Neustart weg ist" (`eaton-ellipse-eco.yaml:228-229`).
6. `usb_state` (Text-Sensor) und der Restart-Button existierten zum Zeitpunkt **beider**
   Vorfälle noch nicht — sie wurden als Reaktion auf Vorfall A eingeführt, im selben
   Commit-Burst (`bd16ddd`). Für keinen der beiden Vorfälle gibt es also eine Live-Diagnose aus
   dieser Entity.
7. Die USV ist laut Hardware-Dokumentation ein „self-powered" USB-Gerät, das über VBUS
   „praktisch nichts" zieht; `USB VCC` und `POE 5V` sind laut Schaltplan direkt verbunden.
   `docs/hardware-esp32s3-eth-usb.md:31-34,67-69`.

## Was Interpretation ist

1. **„`update()` kehrt endlos früh zurück"** (Commit-Body `bd16ddd`) gilt nachweislich nur für
   den Zweig, in dem `transport_->is_connected()` dauerhaft `false` bleibt
   (`ups_hid.cpp:41-47`, gelesen am Bestandscode). Bleibt `connected_` hingegen wahr — kein
   `DEV_GONE`-Event lief —, nimmt `update()` den anderen Zweig: es zählt
   `consecutive_failures_` hoch und setzt `active_protocol_` alle fünf gescheiterten Polls
   zurück (`ups_hid.cpp:60-86`). Das ist kein endloses frühes Zurückkehren, sondern ein
   wirkungsloser, aber aktiver Wiederholungsversuch. **Welcher der beiden Zweige beim
   tatsächlichen Vorfall lief, ist in keiner Quelle festgehalten** — das ist eine Lücke, keine
   Interpretation, die ich auflösen kann.
2. **„Ein Neustart enumeriert den USB-Bus neu und hat es behoben"**
   (`eaton-ellipse-eco.yaml:238-239`) ist eine Erklärung für das *Warum*, keine Beobachtung.
   Beobachtet ist nur: Neustart (2. Versuch) → Fehler weg. Ob tatsächlich die Busenumeration
   half oder z. B. schlicht der komplette Reset des ESP32-seitigen USB-Host-Treiberzustands
   (unabhängig von einer echten Busenumeration), ist unbelegt.
3. Dass Vorfall A und B **denselben** Fehlermechanismus hatten, ist eine Setzung der Charta
   („Symptom beide Male") — belegt ist nur dasselbe äußere Symptombild (Firmware lebt, USB-Daten
   fehlen), nicht dieselbe Ursache.
4. `docs/code-review-hid-nut.md:72-75` nennt Befund 2 (UAF) den „wahrscheinlichen Mechanismus"
   hinter einem Watchdog-Reboot — das bezieht sich auf den **anderen, älteren** Vorfall (den
   Report-Deskriptor-Absturz aus `docs/offene-punkte.md`, „Warnung: Task 1"), der tatsächlich
   mit einem Reboot endete. Der hier untersuchte Vorfall verlief ausdrücklich **ohne** Reboot.
   Befund 2 unbesehen auf diesen Vorfall zu übertragen wäre ein Fehlschluss, wenn er nicht
   zusätzlich einen stillen (nicht-crashenden) Fehlerpfad hat — das ist nicht durch dieselbe
   Evidenz gedeckt wie der Crash-Fall.
5. Ob der Transferkontext-Fix `d338c7b` während eines der beiden Vorfälle bereits auf dem
   Gerät lief, ist **nicht feststellbar**. Alle Commits des Bursts liegen innerhalb von drei
   Minuten (09:48:52–09:51:43) — das riecht nach einer gebündelten Dokumentations-/Fix-Sitzung,
   nicht nach einem Echtzeitprotokoll der Vorfälle selbst. Da der Restart-Button/`usb_state`
   (Reaktion auf Vorfall A) im selben Burst wie `d338c7b` liegt, aber laut Commit-Body als
   Reaktion auf einen bereits geschehenen Vorfall geschrieben wurde, ist die naheliegendste
   Lesart, dass **beide Vorfälle auf einem Stand ohne `d338c7b` liefen** — das bleibt aber eine
   Lesart, kein Beleg, weil der Zeitpunkt der tatsächlichen OTA-Auslieferung an das Gerät
   nirgends festgehalten ist (dieselbe Lücke, die `ARBEITSSTAND.md` selbst schon einmal zu
   einem stillen Bootloader-Rollback geführt hat, Abschnitt „Warum das unsichtbar war").

## Ausschlusskriterien für Erklärungen

1. **Der Loop-Task war nicht dauerhaft blockiert.** Ethernet, API, Webserver und NUT-Server
   antworteten durchgehend (gesicherte Beobachtung, s. o.) — das allein schließt jeden
   Mechanismus aus, der den `ESPHome`-Loop-Task minutenlang hängen lässt (z. B.
   `docs/code-review-hid-nut.md` Befund 4: bis zu neun Minuten bei 19 Reports × 15 s Timeout).
   Bestätigt durch den tatsächlichen Build: `CONFIG_ESP_TASK_WDT_TIMEOUT_S=5`,
   `CONFIG_ESP_TASK_WDT_PANIC=y` — eine Blockade über 5 s hätte, sofern der Loop-Task am TWDT
   angemeldet ist, einen Panic-Reboot ausgelöst, den es nicht gab. (Ob der Loop-Task tatsächlich
   angemeldet ist, ist eine IDF-Vertragsfrage für Blickwinkel C — die direkte Beobachtung
   „alle Dienste antworteten" braucht diese Frage aber gar nicht, um den Ausschluss zu tragen.)
2. **Kein Crash, keine Exception.** Das schließt jeden Mechanismus aus, der zwingend zu einem
   Speicherfehler/Assert/Fault führt — es sei denn, er hat *zusätzlich* einen stillen,
   nicht-crashenden Pfad. Das bekannte UAF (Befund 2) hat einen belegten Crash-Fall (Report-
   Deskriptor-Abruf, zweimal reproduziert), aber keinen belegten stillen Fall für *diesen*
   Vorfall — beides zu vermengen ist der Fehlschluss aus „Was Interpretation ist", Punkt 4.
3. **Der erste Neustart half nicht, erst der zweite.** Ein reiner ESP32-Software-Zustand
   (gehängter Task, erschöpftes Handle-Kontingent im ESP32-eigenen USB-Host-Stack) wird durch
   einen vollständigen Neustart vollständig zurückgesetzt — beim ersten Versuch. Dass der erste
   Versuch nicht half, schließt eine Erklärung aus, die *ausschließlich* einen ESP32-internen
   Software-Zustand voraussetzt, der durch Reboot restlos verschwindet. Das deutet auf einen
   Zustand, der einen ESP32-Neustart übersteht — auf der Geräteseite (USV-USB-Controller) oder
   im Bus-/Spannungsversorgungspfad (VBUS, Steckkontakt) —, den ein reiner Soft-Reboot nicht
   berührt. (Alternative, ebenfalls nicht auszuschließende Lesart: der erste Neustart traf einen
   Zustand, der sich erst kurz danach wieder einstellte, bevor der zweite Neustart fasste — dann
   wäre die Ursache periodisch/zeitgesteuert statt zustandsbehaftet. Aus den Quellen nicht
   unterscheidbar.)
4. **Der Kabel-Fix (Vorfall B) engt allein nicht zwischen Host- und Geräteseite ein.**
   Physisches Neustecken erzwingt einen vollständigen Disconnect/Reconnect auf **beiden** Enden
   gleichzeitig — es kann daher nicht zeigen, ob die eigentliche Ursache im ESP32-Host, im
   USV-Controller oder im Steckkontakt selbst lag. In Kombination mit Kriterium 3 (Reboot allein
   reichte nicht) stützt es aber die Aussage, dass ein reiner Software-Neustart des ESP32-Treibers
   *ohne* physischen Bus-Reset nicht ausreichte — das ist der einzige belastbare Schluss aus
   Vorfall B.

## Hardware-Hypothesen

| # | Hypothese | Stützende Beobachtung | Widerlegende/schwächende Beobachtung | Prüfkriterium |
|---|---|---|---|---|
| 1 | **VBUS-/PoE-Einbruch.** `USB VCC` liegt direkt an `POE 5V`. Ein kurzer Spannungseinbruch/Rauschen auf der PoE-Schiene erreicht VBUS; die self-powered USV interpretiert das als Host-Trennung und reinitialisiert ihren eigenen USB-Controller, ohne dass der ESP32 ein `DEV_GONE`-Event sieht (aus ESP32-Sicht läuft der Bus weiter) — Ergebnis: dauerhaft „verbunden", aber stumm. | Erklärt zwanglos, warum ein reiner ESP32-Reboot (ändert nichts an VBUS) beim ersten Versuch nicht half, während Kabel-Neustecken (erzwingt vollständigen Disconnect auf beiden Seiten) half. Passt zu Ausschlusskriterium 3+4. | `docs/hardware-esp32s3-eth-usb.md:68` hält fest, die USV ziehe „über VBUS praktisch nichts" — spricht gegen eine *lastbedingte* Einbruchsursache, sagt aber nichts über kurzzeitiges Schaltrauschen des PoE-Injektors oder Ethernet-Störungen. | Nur am Gerät zu klären: VBUS-Spannung mit Logger/Oszilloskop während eines künftigen Vorfalls; ersatzweise Korrelation der Ausfallzeitpunkte mit Netzereignissen der überwachten USV (Netzausfall/-Wiederkehr) oder mit PoE-Switch-Lastwechseln. |
| 2 | **USB-OTG/USB-Serial-JTAG-Pin-Sharing (GPIO19/20).** | Kontext nennt es ausdrücklich als zu prüfende Hypothese. | Der Logger läuft laut Konfiguration durchgehend auf UART0, nicht über USB (`ARBEITSSTAND.md:104-106`, `docs/hardware-esp32s3-eth-usb.md:20-27`) — ein aktiver Pin-Konflikt zur Laufzeit ist ohne einen Code-Pfad, der zur Laufzeit auf USB-Serial-JTAG zugreift, nicht plausibel. Kein Beleg für einen solchen Pfad in den durchsuchten Quellen. | Eher an B/C zu klären: gibt es überhaupt einen Laufzeitzugriff auf USB-Serial-JTAG-Register? Aus Beobachtungssicht: kein Log-Hinweis auf ein JTAG/Serial-Ereignis vorhanden — diese Hypothese hat die schwächste Beobachtungsstütze der vier. |
| 3 | **Wackelkontakt am Kabel/OTG-Adapter.** Eine kurze Unterbrechung von D+/D−/VBUS am Steckverbinder. | Erklärt zwanglos, warum Neustecken half (der Fix *ist* das erneute Herstellen des Kontakts). | Erklärt schlecht, warum sich die Firmware nicht von selbst neu verband, sobald der Wackelkontakt sich löste (kein Mensch griff ein) — es sei denn, die Unterbrechung war zu kurz für einen vollständigen USB-Reset/Re-Enumerationszyklus und störte nur die Signalqualität eines einzelnen Control-Transfers (vom Host als Timeout, nicht als Disconnect gelesen). | `usb_state` beim nächsten Vorfall: bleibt der Wert auf „Connected" stehen, spricht das gegen einen vollständigen Wackelkontakt-Disconnect und für ein stilles Timeout/Protokollproblem; ein Wechsel auf „Disconnected" stützt diese Hypothese. |
| 4 | **Suspend-/Power-Management-Zustand der USV.** Der ESP32-USB-Host-Treiber könnte bei Bus-Inaktivität ungewollt ein USB-Suspend auslösen; die USV reagiert danach nicht mehr auf Control-Transfers, bis ein vollständiger Bus-Reset (Neustecken) sie weckt, während ein reiner ESP32-Neustart u. U. keinen sauberen Resume-Zyklus erzeugt. | Passt ebenfalls zu Ausschlusskriterium 3+4. | Reine Spekulation ohne jeden Beleg im Repo — im Gegensatz zu 1–3 nirgends auch nur ansatzweise dokumentiert. | Nur am Gerät/im IDF-Quelltext zu klären (an C zu verweisen): ist automatisches Suspend im verwendeten `usb_host`-Treiberpfad aktiv? Ein USB-Bus-Analyzer während eines künftigen Vorfalls wäre der direkte Beleg. |

## Die fehlende Messung

Konkret, nicht „mehr Logging":

1. **Sekunden seit letztem erfolgreichen UPS-Lesevorgang**, aus `last_successful_read_`
   (existiert bereits im Code, wird laut `docs/code-review-hid-nut.md` Befund 12 geschrieben,
   aber nie gelesen) als eigener Zahlensensor exportiert, alle 10 s aktualisiert, über
   Home-Assistant-Recorder historisiert — damit die Historie einen Neustart überlebt und sich
   Beginn und exakte Dauer des nächsten Ausfalls rückwirkend rekonstruieren lassen, statt nur
   „irgendwann an diesem Tag".
2. **Ein zweiter, feiner aufgelöster Verbindungszustand** neben `usb_state`: `usb_state`
   spiegelt ausschließlich Übergänge aus `handle_new_device()`/`handle_device_gone()` wider und
   ändert sich nicht, solange kein `DEV_GONE`/`NEW_DEV`-Event läuft. Ein zusätzlicher, bei jedem
   `update()`-Durchlauf aktualisierter Sensor, der `connected_` getrennt von
   „`active_protocol_` vorhanden" und `consecutive_failures_` exportiert, würde beim nächsten
   Vorfall live zeigen, welcher der beiden in „Was Interpretation ist" Punkt 1 genannten Zweige
   tatsächlich lief — die zentrale offene Frage dieses Berichts.
3. **VBUS-Spannungslog** am USB-C-Port (per ADC an einem freien Pin mit Spannungsteiler, sonst
   extern per protokollierendem USB-C-Meter), alle paar Sekunden erhoben und mit Zeitstempel im
   Recorder abgelegt — die einzige Möglichkeit, Hypothese 1 (PoE/VBUS-Einbruch) direkt zu prüfen
   statt nur indirekt zu vermuten.
4. **Firmware-Build-Zeitstempel/Version als exportierter Sensor**, nicht nur im flüchtigen
   Boot-Log — analog zur bereits in `ARBEITSSTAND.md` etablierten Technik „Boot-Banner gegen
   Build-Info gegenprüfen". Ohne das lässt sich rückwirkend nicht klären, ob `d338c7b` während
   eines Vorfalls schon aktiv war; bei einem dritten Vorfall wiederholt sich sonst dieselbe
   Lücke.
5. **Zähler der `USB_HOST_CLIENT_EVENT_DEV_GONE`/`NEW_DEV`-Ereignisse seit Boot**, als Sensor
   exportiert — trennt Hypothese 3 (Wackelkontakt mit echtem, vom Host erkanntem Disconnect) von
   den Hypothesen 1/4 (stilles Timeout ohne sichtbares Disconnect-Event).

---

**Nicht klärbar aus den vorliegenden Quellen:** ob Vorfall B überhaupt eine eigene, von Vorfall A
verschiedene Ursache hatte — dafür fehlt jede Primärquelle. Ebenso nicht klärbar: welcher
Firmware-Stand (insbesondere bezüglich `d338c7b`) während der beiden Vorfälle tatsächlich auf
dem Gerät lief.
