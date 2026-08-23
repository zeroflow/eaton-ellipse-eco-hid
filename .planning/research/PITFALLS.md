# Pitfalls Research

**Domain:** Langlauf-stabiler ESP32-S3 USB-Host-HID-Bridge (ESP-IDF 5.5) mit eingebettetem NUT-Server, als ESPHome External Components; plus Rückgabe an ein Dritt-Repo und Methodenübergabe an den Agenten eines Dritten
**Researched:** 2026-08-23
**Confidence:** MEDIUM-HIGH (projektspezifische Befunde aus `CONCERNS.md`/`PROJECT.md` sind belegt/HIGH; ESP-IDF-Verhalten aus offizieller Doku und GitHub-Issues ist HIGH; Aussagen über KI-Agenten-Runbooks sind Community-Konsens, MEDIUM)

Diese Recherche verdoppelt `CONCERNS.md` nicht. Sie nimmt dessen Befunde als Kalibrierung — welche Fehlerklasse hier real ist, statt hypothetisch — und beschreibt, welche *neuen* Fehler bei den drei Vorhaben dieses Meilensteins typischerweise passieren: Stabilisieren im Dauerbetrieb, Rückgabe an Upstream, Übergabe der Methode an einen fremden Agenten.

---

## Critical Pitfalls

### Gruppe A — USB-Host-Dauerbetrieb (Stabilisierung)

### A0: Der Nachweis für 14 Tage existiert nicht mehr, wenn er gebraucht wird — HA-Recorder-Purge

**What goes wrong:**
Home Assistants Recorder hält Rohhistorie standardmäßig nur 10 Tage vor (`purge_keep_days: 10`). Die aktive Anforderung „14 Tage Dauerbetrieb … mit belegter Historie in HA" verlangt aber mehr Historie, als der Standard-Recorder aufbewahrt. Wenn die Diagnose-Entities zusätzlich ohne `state_class` angelegt sind (reine Text-/Enum-Sensoren für „letzter Grund", „Reset-Grund"), greifen auch Long-Term-Statistics nicht — die würden Rohdaten überdauern, gelten aber nur für numerische Sensoren mit `state_class`. Am Tag 14 ist der Beleg für Tag 1–4 bereits gelöscht.

**Why it happens:**
Die Beobachtbarkeits-Entscheidung dieses Projekts (nur ein Kanal: HA-Diagnose-Entities) wird getroffen, ohne die Aufbewahrungskonfiguration dieses Kanals zu prüfen. Man verlässt sich auf „die Historie steht ja schon" (siehe Key Decision „Beobachtbarkeit ausschließlich über HA-Diagnose-Entities"), ohne zu verifizieren, dass sie lange genug steht.

**How to avoid:**
- `recorder: purge_keep_days` für die betroffene HA-Instanz auf ≥ 20 Tage setzen (Puffer über die geforderten 14 Tage hinaus), oder die relevanten Diagnose-Entities per `recorder: include` in eine eigene, länger laufende Konfiguration nehmen.
- Zusätzlich mindestens die zählenden Diagnose-Entities (Fehlerzähler je Stufe, Neustartzähler) als monoton steigende numerische Sensoren mit `state_class: total_increasing` anlegen — deren aktueller *Zustand* beantwortet „wie oft in den letzten 14 Tagen" auch dann noch, wenn die Rohhistorie schon purged wurde, solange kein Reset dazwischen lag.
- Vor dem Start der 14-Tage-Uhr einmal aktiv prüfen: HA-Einstellungen → Recorder-Konfiguration, nicht raten.

**Warning signs:**
An Tag ≥ 11 in der HA-Historie-Ansicht der Diagnose-Entities prüfen, ob Datenpunkte von Tag 1–3 noch sichtbar sind. Fehlen sie, ist der Nachweis bereits lückenhaft — nicht erst am Tag 14 nachsehen.

**Phase to address:**
„Beobachtbarkeit ausrollen" (vor Start der 14-Tage-Uhr, nicht danach)

---

### A1: USB-Host-Client-API aus mehr als einer Aufgabe angesprochen

**What goes wrong:**
Die ESP-IDF-USB-Host-Bibliothek verlangt, dass die meisten Client-API-Aufrufe ausschließlich aus der Aufgabe kommen, die den Client registriert hat — Verstöße führen zu unsynchronisierten Zugriffen auf interne Zustände der Bibliothek, nicht nur auf eigenen Code. `CONCERNS.md` dokumentiert bereits einen konkreten Fall: ein Race zwischen Loop-Task (liest `device_.dev_hdl` ohne Mutex) und `usb_client_task` (schreibt unter Mutex) wurde für *einen* Aufrufpfad gefixt (`96ed9a0`), mit der ausdrücklichen Notiz „andere Tasks rufen die öffentliche API auf" — der Rest ist nicht auditiert. Genau diese Klasse von Fehler zeigt sich in Dauerläufen typischerweise erst nach Tagen, wenn Timing-Fenster selten genug sind, dass Kurztests sie nicht treffen.

**Why it happens:**
Recovery-Logik wird meist dort angeflickt, wo der Fehler auffällt, nicht systematisch für alle Aufrufer der Transport-Schicht durchgezogen.

**How to avoid:**
Alle Aufrufer von `transfer_submit_*()`, `usb_host_device_open/close()`, `usb_host_interface_claim/release()` und `usb_host_transfer_submit_control()` auflisten und für jeden verifizieren: läuft er in der registrierten Client-Task? Wo nicht, entweder über eine Queue in diese Task verlagern oder explizit unter demselben Mutex serialisieren, den die Cleanup-Task nutzt — nicht nur den einen bereits gefundenen Pfad.

**Warning signs (nur über HA-Entities beobachtbar):**
Ein Diagnose-Entity, das *Art* des letzten Fehlers festhält (nicht nur Zähler), zeigt sporadische, sonst unerklärliche `ESP_ERR_INVALID_STATE`/`ESP_ERR_INVALID_ARG`-Rückgaben aus USB-Host-Aufrufen, die zeitlich nicht mit einem echten Gerätezustandwechsel korrelieren. Fehlerzähler „Stufe X" steigt ohne dass vorher ein `DEV_GONE`-Event oder ein Timeout-Log-Muster vorausging.

**Phase to address:**
„Beobachtbarkeit ausrollen" (Audit vor dem 14-Tage-Lauf, nicht erst danach — ein gefundenes Race nach dem Lauf zwingt zu einem neuen 14-Tage-Lauf)

---

### A2: Aktive Assertions (ASSERTION_LEVEL=2) reißen den Prozess ab, bevor die Erholungsleiter greift

**What goes wrong:**
Bei `CONFIG_COMPILER_OPTIMIZATION_ASSERTIONS_ENABLE` (Level 2) führt jede verletzte interne Invariante irgendwo im USB-Stack (`hcd_dwc.c`, `usbh`, `enum.c`) zu einem sofortigen `abort()` und Neustart — nicht zu einem Fehlercode, den die Erholungsleiter abfangen könnte. Genau ein solcher Fall ist bereits dokumentiert: `CONCERNS.md` Absturz 1 der Deskriptor-Spike („USB assertion in `hcd_urb_dequeue()` → Fault - IllegalInstruction"). Das ist keine Eigenheit der Deskriptor-Erhebung, sondern strukturell — jeder Pfad, der einen Transfer im Timeout-Fall falsch freigibt (siehe die noch offene Parallel-Baustelle `get_string_descriptor()` in `transport_esp32.cpp:300`), kann denselben Assertion-Abort auslösen.

**Why it happens:**
Assertions sind für den Entwickler gedacht, nicht für den Produktivbetrieb — bei Level 2 verhalten sie sich im Feld wie ein ungefiltertes `panic()`, das Stufen 1/2/4 der Erholungsleiter komplett umgeht.

**How to avoid:**
- Prüfen, welches `ASSERTION_LEVEL` der Build tatsächlich verwendet (`sdkconfig`), und bewusst entscheiden statt es implizit mitzuschleppen.
- Den bekannten Zwilling-Bug (`get_string_descriptor()`, Kontext auf dem Stack statt Heap) fixen, *bevor* der 14-Tage-Lauf beginnt — er ist derselbe Fehlerklasse wie der bereits gefixte `get_report_descriptor()`-Bug, nur noch nicht getroffen, weil String-Deskriptoren klein und schnell sind.
- `esp_reset_reason()` beim Boot auswerten und `ESP_RST_PANIC` von `ESP_RST_TASK_WDT`/`ESP_RST_INT_WDT`/`ESP_RST_BROWNOUT` unterscheiden — sonst sind Assertion-Abort und Watchdog-Reboot in der Diagnose nicht zu trennen.

**Warning signs:**
HA-Entity „Reset-Grund" zeigt `PANIC` statt `TASK_WDT`/`SW_RESET` bei einem unangekündigten Neustart, ohne dass vorher ein Erholungsstufen-Zähler hochgezählt hat — das ist die Signatur eines Assertion-Abbruchs, der die Leiter übersprungen hat.

**Phase to address:**
„Beobachtbarkeit ausrollen" (Reset-Grund-Klassifikation ist Vorbedingung für den Dauerlauf, nicht Nebenprodukt)

---

### A3: Task-Watchdog-Reserve erodiert unsichtbar, bis der Panic kommt

**What goes wrong:**
`CONCERNS.md` dokumentiert bereits, dass ein einzelner Lesezyklus >5 s dauern und den Loop-Task-Watchdog (Timeout 5 s) auslösen kann, sowie dass der erste Lesezyklus nach Boot 1207 ms statt ~140 ms braucht. Das eigentliche Risiko ist nicht der Einzelfall, sondern der Trend: wächst die Zykluszeit langsam über Wochen (mehr Report-IDs, langsameres Gerät, mehr NAK-Fälle im Blocklist-Randbereich), ist das reine Log-Zeile „took a long time" nutzlos, weil Logs nach einem Neustart nicht erhalten bleiben (siehe „No Preserved Crash Logs" in `CONCERNS.md`).

**Why it happens:**
Zeitbudgets werden gegen ein festes Limit geprüft (Alarm ja/nein), nicht als Zeitreihe beobachtet — der Abstand zum Limit ist unsichtbar, bis er negativ wird.

**How to avoid:**
Eine kontinuierlich aktualisierte HA-Entity für die maximale Zykluszeit der letzten N Läufe (nicht nur den Log-Alarm) führen; per-Report-Timeout (1 s) statt Gesamt-Timeout (15 s) einführen, wie in `hid-robustheit.md` Abschnitt 10.6 bereits vorgesehen.

**Warning signs:**
HA-Entity „max. Zyklusdauer" zeigt über Wochen einen steigenden Trend, auch wenn der Wert noch unter 5 s liegt — das ist der Vorbote, nicht der erste Watchdog-Neustart selbst.

**Phase to address:**
„Beobachtbarkeit ausrollen"

---

### A4: Erholungsstufen „erholen" das `update()`, aber nicht die Daten — Maskieren statt Beheben

**What goes wrong:**
Eine Erholungsstufe kann formal erfolgreich sein (Gerät neu enumeriert, `update()` läuft wieder ohne Fehler-Log) und trotzdem nie wieder echte Daten liefern, weil derselbe Report erneut hängt oder das Protokoll in einen Zustand fällt, den keine Stufe adressiert. Nach außen — NUT-Server, API, HA — sieht alles gesund aus, während `ups.status` und Co. auf Wochen alten Werten stehen bleiben. `CONCERNS.md` zeigt dasselbe Muster bereits woanders: das NUT-Retry-Workaround in `tools/nut-vars.py` „fixt nicht die Ursache, es maskiert das Symptom".

**Why it happens:**
Erfolg wird an „Prozess läuft, keine Exception" gemessen statt an „Daten sind frisch". Genau dafür existiert bereits die Anforderung „Alter des letzten erfolgreichen Reads" — das Risiko ist, dass sie nur geloggt, aber nicht gegen die Erholungsstufen-Ereignisse korreliert ausgewertet wird.

**How to avoid:**
Erholung erst als erfolgreich werten, wenn *danach* mindestens ein frischer, plausibler Read gelungen ist — nicht schon, wenn die Enumerierung durchläuft. Die Entity „Alter des letzten erfolgreichen Reads" muss weiterlaufen, auch während Stufe 1/2 aktiv „gesund" meldet.

**Warning signs:**
HA-Entity „Fehlerzähler Stufe X" steigt wiederholt, während „Alter des letzten erfolgreichen Reads" gleichzeitig ebenfalls monoton wächst statt auf null zu fallen — das ist die Signatur einer Erholung, die den Prozess, aber nicht den Datenfluss repariert.

**Phase to address:**
„Beobachtbarkeit ausrollen" / „Dauerbetrieb & Nachweis"

---

### A5: `safe_reboot()` trifft auf den App-Rollback-Mechanismus — stiller Downgrade

**What goes wrong:**
ESP-IDFs Anti-Rollback (`CONFIG_BOOTLOADER_APP_ROLLBACK_ENABLE`) verlangt, dass die neue Firmware sich nach dem Boot selbst als „valid" markiert; tut sie das nicht rechtzeitig, rollt der Bootloader beim nächsten Neustart auf das vorherige OTA-Image zurück — genau das ist im Projekt bereits einmal passiert: „Device crashed, rolled back, but `esphome upload` reported `OTA successful`" (`CONCERNS.md`, „No Preserved Crash Logs"). Wenn Erholungsstufe 4 (`safe_reboot()`) mehrfach kurz nach dem Boot feuert — etwa weil der Fehler, der zum Neustart führte, direkt beim nächsten Hochfahren erneut auftritt —, kann derselbe Mechanismus unbemerkt greifen: das Gerät läuft danach mit einer älteren Firmware weiter, ohne dass irgendetwas das laut meldet.

**Why it happens:**
Die Erholungsleiter ist als Antwort auf Anwendungsfehler entworfen (USB hängt), nicht als Interaktionspartner des Boot-/Rollback-Mechanismus mitgedacht.

**How to avoid:**
`upload.sh`s bereits vorhandenen `build_time_str`-Vergleich nicht nur beim Flashen nutzen, sondern denselben Wert kontinuierlich als HA-Entity exponieren („aktuell laufende Firmware-Version/Build-Zeit"). Ein Rollback wird dann als Sprung dieses Werts *rückwärts* in der HA-Historie sichtbar, unabhängig davon, ob er beim Flashen oder mitten im Dauerbetrieb passiert.

**Warning signs:**
HA-Entity „Firmware-Build-Zeit" fällt in der Historie auf einen älteren Wert zurück, ohne dass ein manuelles OTA-Update stattfand — eindeutiges Signal für einen stillen Rollback.

**Phase to address:**
„Beobachtbarkeit ausrollen" (Entity muss vor dem Dauerlauf existieren, sonst ist ein Rollback während der 14 Tage nicht von einem normalen Neustart zu unterscheiden)

---

### A6: Heap-Fragmentierung ist keine Heap-Erschöpfung — und wird mit den falschen Kennzahlen unsichtbar

**What goes wrong:**
`CONCERNS.md` beziffert bereits konkrete Leck-Größen pro hängendem Transfer (~280 B je `GET_REPORT`, ~470 B je String-Deskriptor) bei nur ~512 KB internem SRAM. Das ESP32-S3-Multi-Heap-Layout (mehrere physisch getrennte Regionen, die sich nicht gegenseitig defragmentieren können) bedeutet: „freier Heap" kann über Tage stabil aussehen, während der größte zusammenhängende freie Block schrumpft — bis eine einzelne größere Allokation (z. B. ein DMA-Puffer für einen selten angefragten Report) mit `NULL` fehlschlägt, obwohl genug *Gesamt*-Speicher frei ist.

**Why it happens:**
„Freier Heap" ist die naheliegende, aber falsche Kennzahl für Fragmentierung — sie bleibt bis kurz vor dem Ausfall unauffällig.

**How to avoid:**
Zusätzlich zu freiem Heap den größten zusammenhängenden freien Block (`heap_caps_get_largest_free_block()`) und den historischen Minimalwert (`esp_get_minimum_free_heap_size()`) als eigene HA-Entities führen — nicht nur den aktuellen Wert.

**Warning signs:**
HA-Entity „größter freier Block" fällt über Tage/Wochen, während „freier Heap gesamt" stabil bleibt — das ist die Fragmentierungssignatur, Wochen bevor eine konkrete Allokation fehlschlägt.

**Phase to address:**
„Beobachtbarkeit ausrollen"

---

### A7: Die Erholungsleiter wurde nie synthetisch ausgelöst, nur natürlich erlebt

**What goes wrong:**
Ein einziges Produktivgerät und teure Experimente am laufenden System (siehe Constraints) verleiten dazu, jede Erholungsstufe nur dann zu „testen", wenn sie zufällig durch einen echten Vorfall ausgelöst wird. Damit bleibt unklar, ob eine Stufe im Ernstfall überhaupt greift, oder ob sie seit der letzten Refaktorierung stiller Totcode ist — bis genau der Moment, in dem sie gebraucht würde.

**Why it happens:**
Die im Projekt bewusst gewählte Reihenfolge „erst ausrollen und beobachten, dann härten" wird leicht zu „nie mechanisch geprüft, nur hoffnungsvoll beobachtet" verengt.

**How to avoid:**
Das widerspricht der Beobachten-vor-Härten-Entscheidung nicht — es ergänzt sie: einen kompilierzeit- oder laufzeitgesteuerten Fehler-Injektions-Schalter einbauen, der jede Stufen-Auslösebedingung (simuliertes `DEV_GONE`, simulierter hängender Transfer) einmal gezielt auf der Werkbank durchspielt, *bevor* auf einen echten Vorfall gewartet wird. Das prüft den Mechanismus, nicht die Schwellenwerte — und bleibt damit im Rahmen von „nicht blind weiterhärten".

**Warning signs:**
Kein natürlicher Vorfall in den letzten Wochen bedeutet nicht „Leiter funktioniert" — ohne synthetischen Test bleibt es unbewiesen. Fehlender HA-Entity-Ausschlag für eine Stufe über den gesamten 14-Tage-Lauf ist doppeldeutig: entweder kein Fehler dieser Klasse aufgetreten, oder die Stufe feuert nie.

**Phase to address:**
„Beobachtbarkeit ausrollen" (vor dem 14-Tage-Lauf, als Vorbedingung, nicht als Nachtrag)

---

### A8: Nach einem Vorfall ohne Logmitschnitt bleibt nur „Reset-Grund" — das reicht nicht zur Klassifikation

**What goes wrong:**
Die aktive Anforderung, die beiden bisherigen Ausfälle nachträglich einer Fehlerklasse zuzuordnen, trifft auf ein Grundproblem: nach einem Neustart ist der Zustand vor dem Absturz weg. `esp_reset_reason()` allein unterscheidet Panic/Watchdog/Brownout/Power-On, aber nicht *welche* Erholungsstufe aktiv war, *welcher* Report-ID-Zugriff lief, oder *wie alt* der letzte erfolgreiche Read zu dem Zeitpunkt war. Ohne diesen Kontext bleibt jede zukünftige Klassifikation auf demselben Rateniveau wie die beiden bereits ungeklärten Fälle.

**Why it happens:**
Syslog, NVS-Ablage und Dauer-Logmitschnitt sind für dieses Projekt bewusst ausgeschlossen (Out of Scope) — das ist richtig für Dauerbetrieb-Logging, wird aber leicht fälschlich auf „gar kein Vor-Reboot-Kontext möglich" verengt.

**How to avoid:**
RTC-„noinit"-Speicher nutzen — er überlebt einen Soft-Reset/Panic-Reboot (nicht aber Stromverlust oder, unter Umständen, einen App-Rollback auf ein anderes Image; das ist vor dem produktiven Einsatz gezielt zu verifizieren, nicht anzunehmen) — um eine minimale Momentaufnahme zu halten: aktive Erholungsstufe, zuletzt angefragte Report-ID, Alter des letzten erfolgreichen Reads, freier Heap. Beim nächsten erfolgreichen Boot wird dieser Schnappschuss einmalig in HA-Entities veröffentlicht, bevor er überschrieben wird. Das ist kein zusätzlicher Beobachtungskanal — es ist ein Weg, mehr Information *in* den bereits beschlossenen einzigen Kanal (HA) zu bekommen, gerade weil kein Logmitschnitt existiert.

**Warning signs:**
Ein erneuter unaufgeklärter Ausfall ohne diesen Schnappschuss-Mechanismus wäre der dritte Vorfall in Folge, der Ursache „unbelegt" bleibt — das ist das Kriterium, an dem sich ablesen lässt, ob die Instrumentierung *vor* dem nächsten Vorfall stand oder erst danach nachgerüstet wurde.

**Phase to address:**
„Beobachtbarkeit ausrollen" (muss vor dem 14-Tage-Lauf stehen — genau der Fehler, den die beiden Altfälle bereits gemacht haben, war Instrumentierung *nach* dem Bedarf)

---

### Gruppe B — Rückgabe an Upstream

### B1: Eine PR, mehrere Anliegen — Build-Fix und Protokoll-Fix vermischen sich am Diff

**What goes wrong:**
Die Absicht, Build-Fixes und Eaton-Protokoll als zwei separate PRs einzureichen, ist bereits als Requirement festgehalten — der typische Fehler passiert nicht in der Absicht, sondern in der Ausführung: Commits, die während derselben Entwicklungssession entstehen, landen im falschen Branch, oder ein „während ich eh schon hier bin"-Fix (z. B. an `nut_server.cpp`, das von beiden Themen berührt wird) rutscht in den falschen PR. Maintainer von Fremd-Repos lehnen oder verzögern PRs überproportional, wenn ein Diff erkennbar mehrere unabhängige Anliegen vermischt, weil Review-Aufwand und Rollback-Risiko beide steigen.

**Why it happens:**
Der Entwicklungsverlauf ist chronologisch, nicht thematisch — Git-Historie folgt dem, was gerade dranstand, nicht der PR-Grenze.

**How to avoid:**
Vor dem Öffnen jeder PR: `git diff` gegen den jeweils *anderen* Themenbereich grep-prüfen (z. B. enthält der Build-Fix-Diff irgendeine Zeile aus `protocol_eaton.cpp`, die nicht rein strukturell ist?). Jede PR-Beschreibung nennt explizit, welche Dateien angefasst werden und warum — nicht nur „diverse Fixes".

**Warning signs:**
Kein HA-Signal — das ist ein Review-vor-Merge-Fehler. Detektierbar durch Diff-Review vor dem `git push`: Dateien im PR-Diff, die zum jeweils anderen Thema gehören, sind das Warnzeichen.

**Phase to address:**
„Upstream: Build-Fixes" und „Upstream: Eaton-Protokoll" (Trennung als Abnahmekriterium beider PRs, nicht nur als Absicht)

---

### B2: Doppelarbeit gegen bereits offene Upstream-PRs

**What goes wrong:**
`bullshit/esphome-components` hat laut Constraints bereits eigene offene PRs. Ohne aktiven Abgleich riskiert der Fork, denselben Bug unabhängig zu fixen — was für Maintainer entweder als Redundanz auffällt (Verzögerung) oder, schlimmer, unbemerkt bleibt und zu einem Merge-Konflikt führt, der erst beim Zusammenführen sichtbar wird.

**Why it happens:**
Die eigene Fork-Historie (~60 Commits vor `origin/main`) ist lang genug, dass sich während der Entwicklung leicht ein bereits von anderer Seite adressiertes Problem wiederholt löst, ohne dass das auffällt.

**How to avoid:**
Vor dem Öffnen jeder PR: `gh pr list` auf `bullshit/esphome-components` (und den anderen bekannten Fork-Remotes `zeroflow`, `mikn`, `mundschenk`) nach Stichworten aus dem eigenen Diff durchsuchen — Dateinamen, betroffene Funktionen. Das ist bereits als Requirement erkannt („Beide PRs sind gegen die bereits bestehenden Upstream-PRs abgeglichen") — der Pitfall ist, diesen Abgleich einmalig statt kurz vor dem tatsächlichen Öffnen der PR zu machen, wenn zwischenzeitlich neue Upstream-PRs entstanden sein können.

**Warning signs:**
Kein HA-Signal — Review-vor-Merge-Fehler. Detektierbar durch `gh pr list --search` unmittelbar vor dem Öffnen, nicht nur einmal zu Beginn der Arbeit.

**Phase to address:**
„Upstream: Build-Fixes" / „Upstream: Eaton-Protokoll" (unmittelbar vor PR-Erstellung, als letzter Schritt, nicht als Planungsschritt Wochen vorher)

---

### B3: Fehlende Plattform-Guards brechen Baukonfigurationen, die hier nie getestet werden

**What goes wrong:**
`CONCERNS.md` hat bereits einen konkreten Fall gefunden: `ups_status_led.h` inkludiert `time/real_time_clock.h` unbedingt, obwohl die `time:`-Komponente nicht automatisch geladen wird — Build bricht ohne `time:`-Komponente. Das ist kein Einzelfall, sondern eine Fehlerklasse: dieses Projekt baut ausschließlich gegen die eigene `eaton-ellipse-eco.yaml` (ESP-IDF, Ethernet+PoE, mit bestimmten Komponenten aktiviert) — jede stillschweigende Abhängigkeit, die in dieser einen Konfiguration zufällig erfüllt ist, bleibt unentdeckt, bis ein Upstream-Nutzer mit anderer Plattform (Arduino-Framework, WLAN statt Ethernet, ohne `time:`) baut.

**Why it happens:**
Es gibt nur eine getestete Build-Konfiguration im gesamten Projekt — das eigene Zielgerät. Andere Nutzer/Plattformen sind strukturell unsichtbar.

**How to avoid:**
Vor dem PR-Einreichen jede neue/geänderte `#include` und jede neue Abhängigkeit auf ein `USE_*`-Guard prüfen (Muster: `#ifdef USE_TIME`, analog zu `esphome/core/defines.h`). Wo möglich, eine zweite, minimale YAML-Konfiguration ohne die eigenen Zusatzkomponenten (`time:`, `ethernet:`) lokal durchbauen, um genau diese Klasse Fehler vor der PR zu fangen statt danach von einem Upstream-Nutzer gemeldet zu bekommen.

**Warning signs:**
Kein HA-Signal — reiner Build-Fehler bei Dritten. Detektierbar durch eine zweite, absichtlich abweichende Testkonfiguration vor jedem Upstream-PR.

**Phase to address:**
„Upstream: Build-Fixes"

---

### B4: Gemeinsamer Code für mehrere USV-Hersteller — Eaton-Fix regressiert stillschweigend andere Protokolle

**What goes wrong:**
`ups_hid` und `nut_server` sind für mehrere Hersteller gebaut (die Generic-HID-Fallback-Sperre in `eaton-ellipse-eco.yaml` deutet auf einen gemeinsamen Protokoll-Registry-Mechanismus hin). Ein Fix, der am eigenen Eaton-Gerät korrekt aussieht, kann einen Codepfad ändern, den andere Protokoll-Implementierungen im selben Repo mitbenutzen (z. B. das Namensraum-Problem im NUT-Server, oder generische Enumerierungs-/Cleanup-Logik in `transport_esp32.cpp`) — ohne dass hier ein Gerät eines anderen Herstellers zum Gegentest zur Verfügung steht.

**Why it happens:**
Der einzige Testkörper ist ein Eaton Ellipse ECO 1200. Jede Änderung an geteiltem Code ist gegen andere Hersteller ungetestet per Konstruktion.

**How to avoid:**
Vor dem PR: alle Aufrufer einer geänderten Funktion in `ups_hid`/`transport_esp32.cpp`/`nut_server.cpp` auflisten und explizit prüfen, ob ein anderer Protokoll-Handler (`protocol_*.cpp` für andere Hersteller) denselben Pfad nutzt. Wo eine Änderung eaton-spezifisches Verhalten in generischen Code einführt, per Bedingung/Registry sauber trennen statt inline verzweigen.

**Warning signs:**
Kein HA-Signal (keine Fremdgeräte im eigenen Betrieb). Detektierbar nur durch Code-Review-Checkliste: „Berührt dieser Diff eine Datei/Funktion, die von mehr als einem `protocol_*.cpp` aufgerufen wird?" — falls ja, gesonderte Begründung im PR-Text verlangen.

**Phase to address:**
„Upstream: Eaton-Protokoll" (bei jeder Änderung an geteiltem Code, nicht nur bei rein Eaton-lokalen Dateien)

---

### B5: Automatisierte Commit-/PR-Identität irritiert Maintainer oder wird ignoriert

**What goes wrong:**
`CONCERNS.md` benennt es bereits explizit: „Coordinate with upstream before PR submission (Claude bot identity issue for GitHub)". PRs, die erkennbar von einer Automations-/Bot-Identität statt einer Person kommen, werden von kleineren Fremd-Repos häufiger übersehen, mit geringerem Vertrauen behandelt oder ganz ignoriert — insbesondere wenn keine Offenlegung stattfindet, was Maintainer-Vertrauen zusätzlich kostet.

**Why it happens:**
Commit-Autorenschaft in diesem Setup ist technisch an eine Automations-Identität gebunden (`claude-bot`), nicht an die Person, die die Arbeit verantwortet.

**How to avoid:**
PR unter der menschlichen GitHub-Identität öffnen, nicht unter der Bot-Identität; im PR-Text kurz offenlegen, dass KI-gestützt entwickelt wurde, wenn das für den jeweiligen Maintainer relevant sein könnte — Vertrauen aufbauen statt riskieren, dass die PR wegen der Autorenschaft ignoriert wird, unabhängig vom Inhalt.

**Warning signs:**
Kein HA-Signal. Detektierbar durch schlicht: PR bleibt nach angemessener Zeit ohne jede Reaktion — bei kleinen Fremd-Repos oft auch bei guten PRs der Normalfall, aber bei Bot-Autorenschaft überproportional wahrscheinlicher.

**Phase to address:**
„Upstream: Build-Fixes" / „Upstream: Eaton-Protokoll" (vor dem ersten `gh pr create`)

---

### Gruppe C — Methodendoku für den Agenten eines Dritten

### C1: Der abgebrochene Pfad steht in der Doku wieder als gangbarer Schritt

**What goes wrong:**
Der Versuch, den HID-Report-Deskriptor per `GET_DESCRIPTOR(0x22)` direkt vom ESP32 abzurufen, hat dieses Projekt zweimal zum Geräteabsturz geführt (einer unaufgeklärt) und ist bewusst als Out-of-Scope geparkt. Eine Methodendoku, die den generischen Analyseablauf beschreibt, ohne diesen konkreten Pfad explizit und mit derselben Dringlichkeit auszuschließen, lässt einen fremden Agenten denselben naheliegenden, aber gefährlichen Schritt selbst „wiederentdecken" — diesmal an einem Gerät, über das dieses Projekt keine Kontrolle hat.

**Why it happens:**
Was für die Autoren „offensichtlich geparkt" ist, ist für einen Agenten ohne diese Vorgeschichte nur ein Weg unter mehreren plausiblen — Methodendokus beschreiben meist, was funktioniert, und lassen ausgeschlossene Wege implizit weg, statt sie aktiv als Sperre zu markieren.

**How to avoid:**
Die Methodendoku muss den Absturzweg als eigenen, strukturell markierten Abschnitt enthalten — nicht als Fußnote —, mit der konkreten Historie (drei Anläufe, zwei Abstürze, einer unaufgeklärt) und einer harten Umleitung auf den belegten Linux-/debugfs-Weg. Formulierung als Verbot mit Begründung, nicht als „nicht empfohlen".

**Warning signs:**
Kein HA-Signal — das Zielgerät ist nicht dieses Projekts Gerät. Detektierbar nur vorab durch Doku-Review: enthält die Methodendoku eine Passage, die `GET_DESCRIPTOR(0x22)` vom Zielgerät selbst als Option nennt, ohne die Absturzhistorie unmittelbar daneben zu zeigen?

**Phase to address:**
„Methodendoku für Fremdagenten"

---

### C2: Vorbedingungen (zweiter Rechner, physischer Zugriff, root/debugfs) werden nicht vorab geprüft

**What goes wrong:**
Der belegte Weg zur Deskriptor-Erhebung braucht einen Linux-Rechner mit physisch angeschlossener USV, root-Zugriff und `debugfs` (`/sys/kernel/debug/hid/*/rdesc`). Ein Agent, der nur Zugriff auf das Zielgerät (ESP32) oder nur auf eine Cloud-/Remote-Umgebung ohne physischen USB-Port hat, kann diese Vorbedingung nicht erfüllen — und wird, wenn die Doku das nicht vorab als Prüfpunkt benennt, versuchen, einen Ersatzweg zu finden. Der naheliegendste Ersatzweg ist exakt der gesperrte Pfad aus C1.

**Why it happens:**
Methodendokus beschreiben typischerweise den Ablauf ab Schritt 1, nicht die Umgebung, die Schritt 1 überhaupt ermöglicht — die Vorbedingung ist für den Autor selbstverständlich, weil er sie zufällig erfüllt.

**How to avoid:**
Der Doku eine Checkliste voranstellen, die vor Schritt 1 geprüft werden muss: physischer USB-Zugriff zu einem Linux-Host mit dem Zielgerät, root/`sudo`, `CONFIG_HID_SUPPORT`/debugfs verfügbar. Explizite Anweisung: „Ist eine dieser Bedingungen nicht erfüllt: stoppen und beim Menschen nachfragen, nicht improvisieren."

**Warning signs:**
Kein HA-Signal. Detektierbar durch Doku-Struktur-Review: existiert ein Vorbedingungs-Gate *vor* dem ersten technischen Schritt, oder beginnt die Doku direkt mit Werkzeugaufrufen?

**Phase to address:**
„Methodendoku für Fremdagenten"

---

### C3: Werkzeuge tragen stillschweigend Eaton-Annahmen, die bei einer APC falsch, aber nicht sichtbar falsch sind

**What goes wrong:**
`tools/collect-hid-rdesc.sh`, `tools/parse-hid-rdesc.py` und `tests/hid_coverage.py` sind gegen genau ein Gerät entwickelt und verifiziert (Eaton, Vendor `0x0463`, MGE-Protokoll-Layout). Werden Vendor-ID, Report-ID-Bereiche oder Usage-Tabellen-Annahmen dabei hart codiert statt aus dem tatsächlich eingelesenen Deskriptor abgeleitet, produzieren die Werkzeuge an einem APC-Gerät keinen Fehler, sondern ein *plausibel aussehendes, aber falsches* Ergebnis — der gefährlichste Fall für einen Agenten, der das Ergebnis nicht gegen eine ihm unbekannte Referenz prüfen kann.

**Why it happens:**
Werkzeuge, die an einem einzigen Gerät entstehen, verallgemeinern implizit über dieses eine Gerät hinaus, ohne dass das getestet wurde — genau das benennt die aktive Anforderung „ohne Eaton-Annahmen benutzbar" bereits als offenen Punkt.

**How to avoid:**
Vor Übergabe: `grep` über die Werkzeuge nach `0x0463`, `Eaton`, `MGE` und jeder hartcodierten Report-ID/Usage-Konstante außerhalb der explizit Eaton-benannten Dateien (`protocol_eaton.cpp` ist der korrekte Ort für Eaton-Spezifisches, die generischen Analysewerkzeuge nicht). Als Regressionstest: die generischen Werkzeuge gegen einen zweiten, nicht-Eaton-Deskriptor laufen lassen (notfalls ein öffentlich dokumentierter APC-`rdesc`-Dump aus der Linux-`usbhid-ups`-Referenz) und prüfen, ob das Ergebnis nicht heimlich in Eaton-Terminologie/-Struktur zurückfällt.

**Warning signs:**
Kein HA-Signal — Zielgerät ist fremd. Detektierbar durch den beschriebenen Regressionstest gegen einen zweiten Geräte-Deskriptor, *bevor* die Werkzeuge übergeben werden — nicht erst wenn der fremde Agent ein falsches Ergebnis meldet.

**Phase to address:**
„Weg für neue USVs" / „Methodendoku für Fremdagenten"

---

### C4: Kein Abbruchkriterium — der Agent variiert einen unmöglichen Schritt, bis das Kontextbudget alle ist

**What goes wrong:**
Ohne explizites Abbruchkriterium pro Schritt neigen Agenten dazu, einen fehlschlagenden Schritt mit leicht variierten Parametern erneut zu versuchen, statt den Schritt als grundsätzlich blockiert zu erkennen — besonders wenn der Fehler kein klares Fehlersignal liefert (z. B. ein Gerät, das bei einem bestimmten Report einfach nicht antwortet, statt einen Fehlercode zurückzugeben). Bei einem USB-HID-Gerät ist das nicht nur Zeitverschwendung: wiederholte Control-Transfer-Anfragen an ein Gerät, das bereits einmal in einen schlechten Zustand geraten ist, können den in C1 beschriebenen Absturzpfad wiederholt auslösen.

**Why it happens:**
Allgemeine Agenten-Runbooks ohne domänenspezifische Abbruchkriterien lassen dem Modell die Wahl, wann „genug versucht" ist — bei einem Hardware-Interaktionsschritt ist das die falsche Stelle für diese Entscheidung.

**How to avoid:**
Jeder Schritt der Methodendoku, der mit dem Gerät interagiert, bekommt ein explizites, zählbares Abbruchkriterium („maximal 1 Versuch — bei Fehlschlag: Punkt X, nicht wiederholen") statt eines offenen „bei Fehler erneut versuchen". Schritte, die *kein* Gerät berühren (Deskriptor-Parsing, Coverage-Abgleich), dürfen dagegen iterativ variiert werden — die Doku muss diese beiden Schrittarten sichtbar unterscheiden.

**Warning signs:**
Kein HA-Signal. Detektierbar nur im Doku-Review: hat jeder geräteberührende Schritt eine explizite Versuchsobergrenze, oder ist „bei Fehler: X versuchen" implizit unbegrenzt formuliert?

**Phase to address:**
„Methodendoku für Fremdagenten"

---

### C5: Kein definierter „Stuck"-Zustand, den ein Mensch bemerkt

**What goes wrong:**
Fehlt ein strukturiertes Ausgabeformat für „ich komme hier nicht weiter", declariert ein Agent typischerweise entweder stillen Teilerfolg (meldet fertig, obwohl nur ein Teil der Deckungstabelle steht) oder verstummt nach dem letzten Versuch, ohne dass der Mensch, der ihn gestartet hat, den Unterschied zwischen „fertig" und „hängt fest" erkennen kann.

**Why it happens:**
Narrative Abschlussmeldungen sind für Menschen einfacher zu schreiben als strukturierte Statuscodes — aber genau das macht „fertig" und „aufgegeben" ununterscheidbar für jemanden, der nur das Endergebnis liest.

**How to avoid:**
Die Methodendoku verlangt ein strukturiertes Abschlussartefakt mit explizitem Status (z. B. `DONE` / `BLOCKED: <Grund>` / `NEEDS_HUMAN: <was fehlt>`) statt einer freien Zusammenfassung — analog zur Deckungstabelle dieses Projekts selbst, die pro Zeile begründet ist statt pauschal „fertig".

**Warning signs:**
Kein HA-Signal — das ist ein Prozess außerhalb dieses Geräts. Detektierbar dadurch, dass die Methodendoku selbst ein Beispiel für das erwartete Abschlussformat enthält, gegen das ein Rückmeldeartefakt geprüft werden kann.

**Phase to address:**
„Methodendoku für Fremdagenten"

---

## Technical Debt Patterns

| Shortcut | Immediate Benefit | Long-term Cost | When Acceptable |
|----------|-------------------|-----------------|------------------|
| NUT-Client-Retry (`tools/nut-vars.py`, bis zu 3 Versuche) statt Ursache der Verbindungsabbrüche zu finden | Werkzeug funktioniert trotz unerklärter Disconnects | Externe Clients (`upsmon`) haben diese Retry-Logik nicht — Produktionsausfall bleibt möglich | Nur als Übergangsmaßnahme, nie als Ersatz für die Root-Cause-Untersuchung im NUT-Server |
| Erholungsstufen 3/4 pauschal aus, bis M1-M3 „irgendwann" nachgeholt werden | Kein Risiko durch ungetestete Hardware-Aktionen | Stufe 3 bleibt endgültig unerreichbar (Hardware kann's nicht) — wenn das nicht klar dokumentiert bleibt, wird sie später fälschlich als „nur noch nicht validiert" behandelt statt als „nie nutzbar" | M1 ist bereits gemessen und durchgefallen — der Schalter darf dauerhaft aus bleiben, aber muss als endgültig markiert sein, nicht als offen |
| Report-ID-Blockliste statt generischem Transfer-Timeout | Schnell wirksam gegen bekannte Absturzauslöser | Deckt nur die 5 bekannten IDs ab; 18 weitere ungetestete IDs können noch hängen | Nur als Sofortmaßnahme neben, nicht statt, einem echten Userspace-Timeout-Wrapper |

## Integration Gotchas

| Integration | Common Mistake | Correct Approach |
|-------------|-----------------|-------------------|
| NUT-Protokoll (`upsmon` bei HA/pfSense/Proxmox) | `has_ups_data()` prüft nur Verbindungsstatus, nicht Datenalter → `GET VAR` liefert `VAR-NOT-SUPPORTED` statt `DATA-STALE` bei veralteten Werten | Vor dem 14-Tage-Lauf verifizieren, dass der bereits committete Alterscheck (`adfefe7`, `6bdfd9e`, `fbc507e`) am Gerät tatsächlich `DATA-STALE` auslöst, nicht nur im Code existiert |
| ESP-IDF-USB-Host-Bibliothek | Annahme, `timeout_ms` im Transfer-Struct werde respektiert | Es ist laut IDF-Header „currently not supported" — eigener Timeout-Wrapper im Userspace ist Pflicht, kein optionales Hardening |
| ESPHome OTA/App-Rollback | Annahme, ein erfolgreicher `esphome upload`-Report bedeute, die neue Firmware laufe dauerhaft | `build_time_str` kontinuierlich als Entity exponieren (siehe A5), nicht nur beim Flash-Zeitpunkt prüfen |
| GitHub-Upstream (`bullshit/esphome-components`) | PR ohne vorherigen Abgleich gegen bestehende offene PRs öffnen | `gh pr list --search` unmittelbar vor jedem `gh pr create`, nicht nur einmalig in der Planungsphase |

## Performance Traps

| Trap | Symptoms | Prevention | When It Breaks |
|------|----------|------------|-----------------|
| Erster Lesezyklus nach Boot dauert ~1200 ms (Protokollerkennung + Report-Probing) | Log „took a long time … 1207 ms" beim Start, sonst ~140 ms | Timing pro Report-ID separat messen und loggen; Zeitbudget nach `hid-robustheit.md` §8 umsetzen | Wird kritisch, sobald weitere Report-IDs oder ein langsameres Gerät die 5 s Watchdog-Grenze real erreichen |
| Gesamt-Zyklus-Timeout (15 s) statt Pro-Report-Timeout (Ziel 1 s) | Einzelner hängender Report kann den ganzen Lesezyklus bis knapp unter Watchdog-Grenze verzögern | Pro-Report-Timeout implementieren (offene Aufgabe laut `hid-robustheit.md` §10.6) | Bricht, sobald zwei Reports in Folge nahe an ihr Einzel-Timeout kommen — Summe überschreitet dann die 5 s Watchdog-Grenze |
| Heap-Fragmentierung durch wiederholte, unterschiedlich große Transferpuffer über Tage | Freier Heap stabil, aber größte Einzelallokation schlägt plötzlich fehl | Größten freien Block separat beobachten (A6) | Bricht typischerweise erst nach Tagen bis Wochen Dauerbetrieb — in keinem Kurztest sichtbar |

## Security Mistakes

| Mistake | Risk | Prevention |
|---------|------|------------|
| NUT-`PASSWORD`-Argument wird bei `VERBOSE`-Loglevel weiterhin geloggt (laut `CONCERNS.md` nur bei DEBUG gefixt) | NUT-Zugangsdaten laufen im Klartext über die unverschlüsselte ESPHome-API, sobald jemand zu Diagnosezwecken auf VERBOSE hochschaltet | Zusätzlichen, loglevel-unabhängigen Schutz für das PASSWORD-Argument einziehen — nie loggen, unabhängig vom eingestellten Level |
| Upstream-PR trägt unbeabsichtigt interne Details (Hostnamen, IPs, Gerätenamen) aus der eigenen Entwicklungsdoku | Dieses Projekt hat bereits einmal reale Zugangsdaten über Dokumentation in ein öffentliches Repo gepusht (siehe `CONCERNS.md`, „Live Credentials Committed") — derselbe Reflex kann sich bei einer Upstream-PR-Beschreibung wiederholen | PR-Text und Commit-Messages vor dem Push gezielt auf Klartext-Secrets/interne Hostnamen durchsuchen, nicht nur den Code-Diff |
| Methodendoku für Dritte verweist auf oder enthält Beispieloutput vom eigenen Produktivgerät | Interne Kennungen (Seriennummern, IP, Firmware-Build-Hashes) könnten unbeabsichtigt in ein an Dritte weitergegebenes Dokument gelangen | Beispieloutput in der Methodendoku aus bereits anonymisiertem/synthetischem Material generieren, nicht aus einem Live-Dump kopieren |

## UX Pitfalls (Diagnose-UX in HA)

| Pitfall | User Impact | Better Approach |
|---------|-------------|-------------------|
| Diagnose-Entities als reine Text-/Enum-Sensoren ohne `state_class` angelegt | Long-Term-Statistics greifen nicht; nach Recorder-Purge ist die Historie unwiderruflich weg (siehe A0) | Zählende Werte als `state_class: total_increasing` numerische Sensoren führen |
| „Alter des letzten erfolgreichen Reads" nur als Momentaufnahme ohne Trendlinie interpretierbar | Ein Betrachter sieht in HA nur den aktuellen Wert, nicht ob er gerade zu wachsen beginnt | Als numerischer Sensor mit Verlauf führen, nicht nur als aktueller Zustand — Trend ist das eigentliche Warnsignal |
| Fehlerzähler ohne zugehörigen Zeitstempel „zuletzt erhöht" | Ein Zähler „3" sagt nichts darüber, ob die drei Vorfälle über 14 Tage verteilt oder alle in einer Stunde passiert sind | Zusätzlich Zeitstempel-Entity „letzter Vorfall Stufe X" führen, nicht nur den kumulierten Zähler |

## „Looks Done But Isn't" Checklist

- [ ] **Erholungsleiter läuft im Dauerbetrieb:** Prüfen, ob sie *auch synthetisch* ausgelöst wurde (A7) — ein stiller 14-Tage-Lauf ohne jeden Ausschlag beweist nicht, dass die Stufen funktionieren
- [ ] **14-Tage-Historie „belegt":** Prüfen, ob die Historie am Tag 14 tatsächlich noch bis Tag 1 zurückreicht, nicht nur, dass die Entities aktuell existieren (A0)
- [ ] **„Ursache nachträglich zugeordnet":** Prüfen, ob die Zuordnung auf einem tatsächlichen Vor-Reboot-Kontext beruht (RTC-Snapshot, A8) oder nur auf Plausibilitätsvermutung ohne belastbare Spur
- [ ] **Build-Fix-PR „für sich lesbar":** Diff tatsächlich gegen den Protokoll-Diff geprüft, nicht nur behauptet (B1)
- [ ] **Methodendoku „agentenfähig":** Tatsächlich an einem zweiten, nicht-Eaton-Deskriptor gegengetestet, nicht nur gegen das eigene Eaton-Gerät verifiziert (C3)
- [ ] **Alterscheck im NUT-Server „implementiert":** Am Gerät verifiziert, dass `DATA-STALE` bei echtem USB-Ausfall tatsächlich zurückkommt — Commits existieren laut `CONCERNS.md` bereits, Hardware-Verifikation steht laut dortigem Vermerk noch aus

## Recovery Strategies

| Pitfall | Recovery Cost | Recovery Steps |
|---------|----------------|------------------|
| A0 (Recorder-Purge hat Historie bereits gelöscht) | LOW, falls vor Tag 14 bemerkt | `purge_keep_days` sofort erhöhen, 14-Tage-Uhr ab dem Zeitpunkt neu starten; HIGH, falls erst am Tag 14 bemerkt — kompletter Lauf muss wiederholt werden |
| A2/A5 (Assertion-Abort oder stiller Rollback während des Laufs) | MEDIUM | `esp_reset_reason()`- und `build_time_str`-Entity retroaktiv einbauen, betroffenen Zeitraum aus der 14-Tage-Zählung ausklammern, Lauf ab Fix-Commit neu zählen |
| B2 (Doppelarbeit gegen bereits gemergte Upstream-Änderung entdeckt) | MEDIUM | Eigenen Diff auf den upstream gemergten Stand rebasen, überlappende Hunks entfernen, PR-Beschreibung um Verweis auf die bereits gemergte PR ergänzen |
| C1 (fremder Agent hat trotz Doku den gesperrten Pfad versucht) | HIGH für den Dritten (möglicher Geräteabsturz), LOW für dieses Projekt | Doku-Abschnitt schärfen (explizites Verbot statt Empfehlung), Rückmeldung vom Dritten einholen, was genau missverstanden wurde, bevor die Doku an eine weitere Person geht |

## Pitfall-to-Phase Mapping

| Pitfall | Prevention Phase | Verification |
|---------|-------------------|----------------|
| A0 – Recorder-Purge zerstört den Nachweis | Beobachtbarkeit ausrollen | Vor Start des 14-Tage-Laufs: `purge_keep_days` in HA geprüft, kritische Entities mit `state_class` versehen |
| A1 – USB-Host-API aus mehreren Tasks | Beobachtbarkeit ausrollen | Alle Aufrufer von `transfer_submit_*`/`usb_host_device_*` gegen die registrierte Client-Task auditiert, nicht nur der bereits gefixte Pfad |
| A2 – Aktive Assertions umgehen die Leiter | Beobachtbarkeit ausrollen | `ASSERTION_LEVEL` bekannt und bewusst gewählt; `get_string_descriptor()`-Zwilling-Bug gefixt; Reset-Grund-Entity unterscheidet `PANIC` von `TASK_WDT` |
| A3 – Watchdog-Reserve erodiert unsichtbar | Beobachtbarkeit ausrollen | Max-Zyklusdauer-Entity zeigt Trend über Wochen, nicht nur Alarmschwelle |
| A4 – Erholung maskiert statt behebt | Beobachtbarkeit ausrollen / Dauerbetrieb & Nachweis | „Alter des letzten erfolgreichen Reads" fällt nach jedem Erholungsereignis tatsächlich auf niedrige Werte zurück |
| A5 – Stiller App-Rollback | Beobachtbarkeit ausrollen | Firmware-Build-Zeit als kontinuierliche Entity, kein Rückwärtssprung ohne bewusstes OTA |
| A6 – Heap-Fragmentierung unsichtbar | Beobachtbarkeit ausrollen | Größter freier Block als eigene Entity neben freiem Gesamtheap |
| A7 – Leiter nie synthetisch getestet | Beobachtbarkeit ausrollen | Jede Stufe mindestens einmal gezielt auf der Werkbank ausgelöst, dokumentiert |
| A8 – Kein Vor-Reboot-Kontext | Beobachtbarkeit ausrollen | RTC-Snapshot-Mechanismus implementiert und mit einem gezielt provozierten Testabsturz verifiziert, bevor er für die Altfall-Klassifikation herangezogen wird |
| B1 – Vermischte PR-Anliegen | Upstream: Build-Fixes / Upstream: Eaton-Protokoll | Diff-Cross-Check vor jedem `git push` |
| B2 – Doppelarbeit gegen offene PRs | Upstream: Build-Fixes / Upstream: Eaton-Protokoll | `gh pr list --search` unmittelbar vor PR-Erstellung |
| B3 – Fehlende Plattform-Guards | Upstream: Build-Fixes | Zweite, abweichende Testkonfiguration baut durch |
| B4 – Regression bei anderen Herstellern | Upstream: Eaton-Protokoll | Aufrufer-Checkliste für jede Änderung an geteiltem Code |
| B5 – Bot-Identität irritiert Maintainer | Upstream: Build-Fixes / Upstream: Eaton-Protokoll | PR unter menschlicher Identität, mit Offenlegung |
| C1 – Gesperrter Pfad wieder gangbar in der Doku | Methodendoku für Fremdagenten | Doku-Review: Absturzhistorie unmittelbar neben jeder Erwähnung des Pfads |
| C2 – Vorbedingungen ungeprüft | Methodendoku für Fremdagenten | Checkliste vor Schritt 1 vorhanden und vollständig |
| C3 – Eaton-Annahmen in generischen Werkzeugen | Weg für neue USVs / Methodendoku für Fremdagenten | Regressionslauf gegen einen zweiten, nicht-Eaton-Deskriptor |
| C4 – Kein Abbruchkriterium | Methodendoku für Fremdagenten | Jeder geräteberührende Schritt hat explizite Versuchsobergrenze |
| C5 – Kein definierter Stuck-Zustand | Methodendoku für Fremdagenten | Strukturiertes Abschlussformat (`DONE`/`BLOCKED`/`NEEDS_HUMAN`) in der Doku vorgegeben |

## Sources

- `esaton`-Projekt intern: `/home/claude/eaton/.planning/codebase/CONCERNS.md` (HIGH — belegte Befunde am tatsächlichen Code, Datum 2026-08-23)
- `/home/claude/eaton/.planning/PROJECT.md` (HIGH — Projektkontext, Constraints, aktive Anforderungen)
- Espressif, „Watchdogs" — ESP-IDF Programming Guide (aktuell): https://docs.espressif.com/projects/esp-idf/en/stable/esp32/api-reference/system/wdts.html (HIGH, offizielle Doku)
- Espressif, „USB Host Maintainers Notes (DWC_OTG Controller)" — ESP-IDF Programming Guide: https://docs.espressif.com/projects/esp-idf/en/latest/esp32s3/api-reference/peripherals/usb_host/usb_host_notes_dwc_otg.html (HIGH, offizielle Doku)
- Espressif, „Heap Memory Debugging" — ESP-IDF Programming Guide: https://docs.espressif.com/projects/esp-idf/en/latest/esp32s3/api-reference/system/heap_debug.html (HIGH, offizielle Doku)
- `espressif/esp-idf` Issue #13588, „ESP32s3 heap capability allocator leads to memory fragmentation": https://github.com/espressif/esp-idf/issues/13588 (HIGH, Primärquelle Issue-Tracker)
- „ESP32 Memory Fragmentation: Why Your Device Crashes After Running for Days" — Hubble Network Community: https://hubble.com/community/guides/esp32-memory-fragmentation-why-your-device-crashes-after-running-for-days/ (MEDIUM, Community-Artikel, inhaltlich konsistent mit offizieller Doku)
- ESPHome Developer Documentation, „Contributing to ESPHome" / „Submitting your work": https://developers.esphome.io/contributing/code/ , https://developers.esphome.io/contributing/submitting-your-work/ (HIGH, offizielle Projekt-Doku — gilt hier als Referenzmuster für Fremd-Fork-Erwartungen, nicht als direkt bindend für `bullshit/esphome-components`)
- Allgemeine Praxis zu KI-Agenten-Runbooks (Abbruchkriterien, Aufgabenzerlegung, Stop-Regeln) — mehrere Community-Quellen, u. a. sitepoint.com, sema4.ai (MEDIUM, Branchenkonsens ohne einzelne Primärquelle, hier nur zur Einordnung der Gruppe-C-Pitfalls herangezogen, nicht für projektspezifische Fakten)

---
*Pitfalls research for: ESP32-S3 USB-Host-HID-Bridge für Eaton-USV mit eingebettetem NUT-Server*
*Researched: 2026-08-23*
