# Stack Research

**Domain:** ESP32-S3 USB-Host-HID-Brücke → NUT-Server (ESPHome External Components) — Ausbau um
Dauerbetriebs-Beobachtbarkeit, Upstream-PR-Hygiene, agententaugliche Werkzeugverpackung
**Researched:** 2026-08-23
**Confidence:** MEDIUM (Kernaussagen gegen Primärquellen — ESP-IDF-API-Referenz, ESPHome-Contributor-Docs,
das echte `bullshit/esphome-components`-Repo, den eigenen Code — geprüft; einzelne WebSearch-Befunde
bleiben LOW und sind so gekennzeichnet)

**Vorbemerkung.** Dies ist kein Stack-Aufbau von null — der Stack (ESPHome 2026.8.0 / ESP-IDF 5.5.5 /
Waveshare ESP32-S3-ETH) steht bereits und ist in `.planning/codebase/STACK.md` erschöpfend erfasst.
Dieses Dokument beantwortet nur: **was kommt zusätzlich dazu**, um die drei Ziele dieses Meilensteins
zu erreichen — Beobachtbarkeit, saubere Upstream-PRs, agentennutzbare Deskriptor-Werkzeuge. Die
Kernaussage vorweg: **für keines der drei Ziele braucht es eine neue Abhängigkeit.** Alles, was fehlt,
ist bereits im verlinkten ESP-IDF, im ESPHome-Core oder im bestehenden Python-stdlib-Werkzeugkasten
vorhanden — es ist nur noch nicht verdrahtet.

---

## Recommended Stack

### Core Technologies (Ergänzungen zum bestehenden Stack)

| Technologie | Version | Zweck | Warum empfohlen |
|---|---|---|---|
| `esp_reset_reason()` (ESP-IDF System-API, `esp_system.h`) | bereits in ESP-IDF 5.5.5 gebunden, keine neue Version nötig | Unterscheidet beim Boot, **warum** neu gestartet wurde: `ESP_RST_TASK_WDT` (Panik-Neustart, Art I aus `docs/hid-robustheit.md`), `ESP_RST_SW` (eigener `App.safe_reboot()`, Erholungsstufe 4), `ESP_RST_POWERON`/`ESP_RST_BROWNOUT` (externes Ereignis) | Schließt die Lücke „Reset-Grund" aus den offenen Requirements direkt und ohne eigenen Code — siehe nächste Zeile |
| ESPHome-Core-Komponente `debug:` + `text_sensor: platform: debug, reset_reason:` | ESPHome 2026.8.0 (bereits gepinnt) | Veröffentlicht `esp_reset_reason()` als Text-Entity in Home Assistant, reines YAML, kein C++ in `ups_hid` nötig | Verifiziert gegen `esphome.io/components/debug`: existiert genau für diesen Zweck, ist Teil des ESPHome-Kerns (kein External-Component-PR nötig), reduziert Angriffsfläche auf `ups_hid.cpp` |
| ESPHome-Core-Komponente `debug:` + `sensor: platform: debug` (`min_free`, `fragmentation`, `loop_time`) | ESPHome 2026.8.0 | `min_free` = Heap-Tiefstwert seit Boot (Hochwassermarke, monoton fallend) — erkennt den in Art I beschriebenen stufenweisen Heap-Verlust über Tage, ohne Dauermitschnitt; `fragmentation` erkennt denselben Effekt auf Blockebene; `loop_time` zeigt, wie nah der Loop-Task an die 5-s-Watchdog-Schwelle kommt | Ergänzt den bereits vorhandenen `free_heap_internal`-Sensor (der pro Update-Zyklus den *aktuellen* Wert zeigt) um die *seit Boot schlechteste* Zahl — genau die Kennzahl, die eine Stufenverlust-Kurve von normalem Rauschen unterscheidet, ohne dass ein Mensch die HA-Historie manuell nach dem Minimum absucht |
| ESP-IDF-USB-Host-Task-Vertrag: `usb_host_lib_handle_events()` genau ein Task, `usb_host_client_handle_events()` genau ein (anderer) Task, keine Funktion je aus zwei Tasks gleichzeitig | ESP-IDF 5.5.5 (Vertrag unverändert seit 5.x) | Kein neuer Einsatz — **bereits korrekt umgesetzt**: `usb_lib_task` (transport_esp32.cpp:772) ruft `usb_host_lib_handle_events()`, `usb_client_task` (:783) ruft `usb_host_client_handle_events()`, getrennte Tasks, getrennte Prioritäten (2 bzw. 3) | Gegen die v5.5-API-Referenz geprüft: der Vertrag ist exakt das, „nie aus zwei Threads gleichzeitig aufrufen" steht wörtlich in der Doku zu beiden Funktionen. **Kein Änderungsbedarf — nur als Leitplanke für jeden künftigen Patch an dieser Stelle festhalten**, damit niemand aus Bequemlichkeit beide Aufrufe in einen Task zusammenlegt |
| Home Assistant `entity_category: diagnostic` + `state_class: total_increasing` (ESPHome-Sensor-Schema, kein separates Paket) | bereits in `sensor.py`/YAML verwendet | Diagnose-Entities bleiben aus dem Auto-Dashboard heraus, laufen aber ganz normal in HAs Recorder/Langzeitstatistik — das ist der einzige zulässige Beobachtbarkeitskanal laut Constraint | **Bereits korrekt umgesetzt** für `usb_recovery_cycles`/`usb_recovery_reboots` (`STATE_CLASS_TOTAL_INCREASING` in `sensor.py:184,192`) und für alle Diagnose-Sensoren in `eaton-ellipse-eco.yaml`. Empfehlung: **dieselbe Kombination für jeden neuen Zähler verwenden**, insbesondere für die noch fehlende Aufschlüsselung je Erholungsstufe (siehe Lücken unten) |

### Erkannte Lücken gegen die offenen Requirements (keine neue Technologie, nur Verdrahtung)

Der Code hat bereits `RecoveryState recovery_[RECOVERY_STAGE_COUNT]` (`ups_hid.h:306`) mit Zählern
je Stufe — aber nur die aggregierten `usb_recovery_cycles` (Stufe 3, dauerhaft 0) und
`usb_recovery_reboots` (Stufe 4) sind als HA-Entity draußen. Eine „Fehlerzähler je Stufe"-Anforderung
verlangt vier zusätzliche Zähler-Entities (Stufen 0/1/2/4), nicht vier neue Bibliotheken — dieselbe
`state_class: total_increasing`-Konvention reicht aus.

### Development Tools

| Werkzeug | Zweck | Hinweise |
|---|---|---|
| `bullshit/esphome-components`-eigenes `CONTRIBUTING.md` (direkt aus dem Repo gelesen) | Maßgeblich für PR-Konventionen bei **diesem** konkreten Upstream — nicht die offiziellen `esphome/esphome`-Regeln | Verlangt: Kompilierbarkeit gegen `configs/testing/simulation_test.yaml`, „ein Feature/Fix pro PR", README-Update bei Konfig-/Protokolländerung, Testergebnisse in der PR-Beschreibung. **Kein** `.clang-format`, **kein** CODEOWNERS, **keine** CI-Workflows im Repo sichtbar — anders als beim offiziellen ESPHome-Projekt gibt es hier keinen automatisierten Formatter, der eine Stilabweichung abfängt |
| `gh pr list --repo bullshit/esphome-components` (GitHub CLI) | Vor jeder Einreichung prüfen, ob ein PR dasselbe Problem schon behandelt | Bereits einmal von Hand gemacht (`ARBEITSSTAND.md`, Abgleich gegen PR #18/#25/#29/#30/#31) — als wiederholbarer Schritt vor **jeder** neuen Einreichung festhalten, nicht nur einmalig |
| `git format-patch` / `git cherry-pick` statt `git rebase -i` zum Aufteilen des ~60-Commit-Zweigs in separate PR-Branches | Zwei sauber trennbare PRs aus einem 60-Commit-Zweig herausschälen | **Wichtig für die eigene Ausführungsumgebung:** interaktive Git-Flags (`-i`, also auch `git rebase -i`) sind über das Bash-Tool dieses Agenten nicht verfügbar. Die PR-Aufteilung muss über nicht-interaktive Befehle laufen — neuer Branch von `origin/main`, gezielte Commits per `git cherry-pick <sha>` oder `git format-patch`/`git am` einspielen, nicht per interaktivem Rebase des bestehenden Zweigs |
| `esphome compile <config>.yaml` gegen die drei YAML-Testfixtures des Upstream-Repos (`configs/testing/`) | Entspricht dem einzigen von `bullshit/esphome-components` verlangten Testnachweis | Kein separates Testframework nötig — der bestehende `build.sh`-Docker-Wrapper aus diesem Repo reicht, solange gegen die Fixtures des **Ziel-Repos** (nicht die eigenen) kompiliert wird |

### HID-Deskriptor-Analyse — bestehende Werkzeuge bleiben, keine Bibliothek nachziehen

| Werkzeug | Status | Empfehlung |
|---|---|---|
| `tools/collect-hid-rdesc.sh` + `tools/parse-hid-rdesc.py` (dieses Repo) | Bereits vorhanden, **Python-stdlib-frei** (`argparse`, `collections` — keine Drittanbieter-Importe), liest über `debugfs`/`usbhid-dump` vom Linux-Host, keine Root-Rechte auf dem ESP32 nötig | **So lassen.** Genau diese Eigenschaft — kein `pip install`, kein `sudo` außer für den USB-Zugriff selbst, kein venv-Setup — ist der Grund, warum ein fremder Agent (Claude Code eines Dritten) das Werkzeug ohne Rückfragen ausführen kann. Jede neue Abhängigkeit wäre hier ein Rückschritt, kein Fortschritt |
| `hid-tools` (PyPI `hid-tools` 0.12, Nov. 2025; kanonisches Repo `gitlab.freedesktop.org/libevdev/hid-tools`) | Bekannt, **nicht übernehmen** | Liefert `hid-recorder`/`hid-replay`/`hid-decode` — funktional überlappend mit dem bereits vorhandenen `collect-hid-rdesc.sh`. Das Projekt selbst warnt: sein Python-Modul `hidtools` „is not to be used by external applications" und „does not provide any API stability guarantee" — es ist ein CLI-Werkzeug, keine Bibliothek zum Aufbauen. Höchstens als **manueller Gegencheck durch einen Menschen** brauchbar, nicht als Abhängigkeit in `tools/` |
| `hidrd` (`DIGImend/hidrd`) | Bekannt, **nicht übernehmen** | HID-Deskriptor-I/O-Bibliothek und `hidrd-convert`-Tool; seit Jahren kaum gepflegt (Confidence: LOW, einzelne WebSearch-Quelle). Bringt nichts, was `parse-hid-rdesc.py` nicht schon kann, bei schlechterer Pflegehistorie |
| `usbhid-ups -DDDDD` (Teil von NUT, bereits als Referenz in diesem Projekt genutzt) | Bereits im Methodenrepertoire (`ARBEITSSTAND.md` erwähnt den Abgleich gegen die `usbhid-ups`-Referenz) | Für die APC-Methodendoku empfehlenswert als **Referenzwerkzeug zum Gegenlesen**, nicht zum Ersetzen der eigenen Skripte: `-DDDDD` (Debug-Level 5) protokolliert exakt, welche Deskriptor-Usages die NUT-Referenzimplementierung sieht, aber nicht in eine Treibervariable abbildet — das ist konzeptionell dieselbe Deckungstabelle wie `tests/hid_coverage.py`, nur aus der Gegenperspektive der bereits existierenden Referenzimplementierung. Gut geeignet, um einen APC-Deckungsabgleich gegen eine zweite, unabhängige Quelle zu verifizieren |

---

## Installation

Keine neuen Pakete. Die einzigen Änderungen sind YAML-Ergänzungen in der bestehenden Firmware-Konfiguration:

```yaml
# Ergänzung zu eaton-ellipse-eco.yaml — ESPHome-Core-Komponente, kein External Component,
# kein Upstream-PR nötig.
debug:
  update_interval: 60s   # nicht den 5s-Default: zusätzliche Abfragen sind selbst Loop-Last

text_sensor:
  - platform: debug
    reset_reason:
      name: "Reset Reason"
      entity_category: diagnostic

sensor:
  - platform: debug
    min_free:
      name: "Heap Min Free"
      entity_category: diagnostic
    fragmentation:
      name: "Heap Fragmentation"
      entity_category: diagnostic
    loop_time:
      name: "Loop Time"
      entity_category: diagnostic
    # psram: absichtlich weggelassen — CONFIG_SPIRAM ist auf diesem Board nicht gesetzt,
    # der Sensor würde nur konstant 0 liefern.
```

Für die per-Stufe-Zähler ist kein neues Werkzeug nötig, nur die vorhandene
`state_class: total_increasing`-Konvention auf vier neue `sensor:`-Einträge im
`ups_hid`-External-Component angewendet (C++-seitig sind die Zähler bereits vorhanden,
`ups_hid.h:306`).

---

## Alternatives Considered

| Empfehlung | Alternative | Wann die Alternative sinnvoll wäre |
|---|---|---|
| ESPHome-Core-`debug:`-Komponente für Reset-Grund/Heap-Hochwassermarke | Eigener C++-Code in `ups_hid` für `esp_reset_reason()` | Nur, falls der Reset-Grund mit UPS-spezifischem Kontext verknüpft werden soll (z. B. „Reset X ms nach Erholungsstufe 4 ausgelöst") — dafür reicht aber die Kombination aus dem bereits vorhandenen NVS-gestützten `last_recovery`-Snapshot und dem neuen `reset_reason`-Sensor, kein eigener Code nötig |
| Python-stdlib-Skripte für Deskriptor-Analyse behalten | `hid-tools` als Abhängigkeit einziehen | Falls ein Mensch (nicht der Agent) am Linux-Rechner interaktiv mit `hid-recorder`/`hid-replay` experimentieren will — als **Ergänzung neben**, nicht **Ersatz für** die stdlib-Skripte |
| Aggregierte Zähler + neue per-Stufe-Zähler beide behalten | Aggregierte Zähler durch per-Stufe-Zähler ersetzen | Nie — `usb_recovery_reboots` ist bereits die einzige NVS-gestützte, neustartfeste Größe; sie ersetzen hieße, den einzigen Beleg zu verlieren, der einen automatischen Neustart selbst überlebt |
| `git format-patch`/`cherry-pick` für die PR-Aufteilung | `git rebase -i` | Nur außerhalb dieser Agentenumgebung — an einem Terminal, an dem interaktive Editoren tatsächlich verfügbar sind |

---

## What NOT to Use

| Vermeiden | Warum | Stattdessen |
|---|---|---|
| Syslog/Remote-Logging-Bibliotheken (z. B. `esp-idf` `esp_log` UDP-Backends, `syslog`-Komponenten) | Explizit Out-of-Scope laut `PROJECT.md` — der einzige zulässige Beobachtbarkeitskanal sind HA-Diagnose-Entities | ESPHome-native `debug:`-Sensoren + eigene `ups_hid`-Diagnose-Entities, beide bereits über die native API an HA angebunden |
| Allgemeine NVS-Logbibliotheken / Ringpuffer-Persistenz (z. B. eigene `nvs_flash`-Logsenken) | Ebenfalls Out-of-Scope — zu unterscheiden von der bereits bestehenden, **chirurgischen** NVS-Nutzung für genau zwei Felder (`usb_recovery_reboots`-Zähler, `last_recovery`-Snapshot), die absichtlich genau das Ereignis überlebt, das sie beschreibt. Diese bestehende Nutzung ist kein Verstoß gegen die Beschränkung — sie **ist** der Mechanismus, der die HA-Entity nach einem Neustart korrekt füllt | Die bestehenden zwei NVS-Felder unverändert lassen; keine dritte, vierte NVS-Struktur für allgemeine Logs einführen |
| Jede Erholungsmaßnahme, die einen echten VBUS-Abfall voraussetzt (Root-Port-Stromlosschaltung, externe schaltbare USB-Hubs als Firmware-Feature) | M1 gemessen und durchgefallen: VBUS liegt konstant bei 4,8 V, der Root-Port ist auf dieser Hardware nicht schaltbar | `usb_host_uninstall()`/Reinstall-Zyklus oder `App.safe_reboot()` als tiefste verfügbare Stufen — beide bereits im Code als Stufe 4 vorhanden |
| `pyusb`/`hid-tools` als Paketabhängigkeit in `tools/` | Bricht die Zero-Dependency-Eigenschaft, die ein fremder Agent ohne Rückfrage ausführen können muss; `hid-tools` selbst warnt, sein Python-Modul sei nicht für externe Nutzung gedacht | Python-stdlib (`argparse`, `collections`, `socket`, `re`) wie bisher |
| `.clang-format` als Voraussetzung für die eigenen PRs erfinden, weil das offizielle `esphome/esphome`-Projekt eines hat | `bullshit/esphome-components` hat selbst keinen automatisierten Formatter — eine erfundene Formatierungsvorgabe würde entweder ignoriert oder als unpassender Overhead zurückgewiesen | Am bestehenden Stil des Zielrepos orientieren (Google-C++-Style-artig, wie im eigenen Code auch schon verwendet), keinen Formatter-Zwang einführen, der dort nicht existiert |

---

## Stack Patterns by Variant

**Falls die Methodendoku für die APC-Analyse geschrieben wird (Ziel: fremder Claude Code, kein Mensch):**
- Referenz auf `usbhid-ups -DDDDD` als Gegenprüfung, aber Kernwerkzeug bleiben die eigenen
  stdlib-Skripte — ein dritter Agent soll nicht erst NUT samt `libusb`-Entwicklungspaketen
  installieren müssen, nur um einen Deskriptor abzugleichen.
- `hidrd`/`hid-tools` in der Doku höchstens als „falls verfügbar, zum Gegenlesen" erwähnen,
  nie als Voraussetzung — beide sind vom eigenen Zero-Dependency-Anspruch abweichende,
  optionale Werkzeuge.

**Falls künftig ein zweiter USB-Host-Task oder ein weiteres Protokoll den Transport-Layer anfasst:**
- Der Task-Vertrag (`usb_host_lib_handle_events()` exklusiv im Daemon-Task,
  `usb_host_client_handle_events()` exklusiv im Client-Task) ist **keine Empfehlung, sondern
  ESP-IDF-Vertrag** — jede Umstrukturierung, die beide Aufrufe in denselben Task oder in
  mehr als einen Task legt, ist laut API-Referenz ein Verstoß, kein Stilentscheid.

---

## Version Compatibility

| Paket A | Kompatibel mit | Hinweise |
|---|---|---|
| ESP-IDF 5.5.5 (dieses Projekt) | `esp_reset_reason()`, `esp_host_lib_handle_events()`/`usb_host_client_handle_events()`-Vertrag, `usb_host_uninstall()` | Alle gegen die `release-v5.5`-API-Referenz geprüft (Confidence MEDIUM, Context7/Espressif-Doku) — keine Versionsabweichung zwischen 5.5.5 und der dokumentierten 5.5-Reihe für diese APIs erkennbar. `transfer->timeout_ms` bleibt über die gesamte 5.5.x-Reihe unimplementiert (bereits in `docs/hid-robustheit.md` gegen den Quellcode belegt, nicht neu recherchiert) |
| ESPHome 2026.8.0 | ESPHome-Core-`debug:`-Komponente (`reset_reason`, `min_free`, `fragmentation`, `loop_time`) | Kernkomponente, kein Versionskonflikt mit dem gepinnten External-Component-Zweig zu erwarten — sie lebt im ESPHome-Core-Baum, nicht in `esphome-components/` |
| `bullshit/esphome-components` (Fork-Ziel) | Eigener `fix/hid-robustheit`-Zweig (~60 Commits vor `origin/main`) | Die PR-Aufteilung muss gegen den **aktuellen** `origin/main`-Stand von `bullshit/esphome-components` erfolgen, nicht gegen den eigenen, bereits stark abweichenden `zeroflow`-Zweig — vor dem Splitten `git fetch origin` gegen das Upstream-Remote laufen lassen |

---

## Sources

- ESP-IDF 5.5 USB-Host-API-Referenz (Context7 `/websites/espressif_projects_esp-idf_en_release-v5_5_esp32s3`, Quelle `docs.espressif.com/.../release-v5.5/esp32s3/api-reference/peripherals/usb_host.html`) — Confidence MEDIUM, Task-Vertrag für `usb_host_lib_handle_events`/`usb_host_client_handle_events`, `usb_host_endpoint_flush`, `usb_host_uninstall`
- ESP-IDF 5.5 System-API-Referenz (dieselbe Quelle, `misc_system_api.html`, `wdts.html`) — Confidence MEDIUM, `esp_reset_reason()`, `esp_reset_reason_t`, Task-Watchdog-API
- ESPHome Developer Docs (Context7 `/esphome/developers.esphome.io`, `contributing/code.md`, `architecture/ci/component_tests.md`) — Confidence MEDIUM, gilt für `esphome/esphome` selbst, hier nur als Kontrastfolie zum tatsächlichen Ziel-Repo verwendet
- `github.com/bullshit/esphome-components/CONTRIBUTING.md` (direkt per WebFetch gelesen) — Confidence LOW nach Tool-Einstufung, aber Primärquelle des tatsächlichen PR-Ziels; maßgeblich für die PR-Konventionen dieses Meilensteins
- `esphome.io/components/debug` (WebSearch) — Confidence LOW, `reset_reason`/`min_free`/`fragmentation`/`loop_time`/`psram`-Sensorkonfiguration
- PyPI `hid-tools` Projektseite (WebFetch) — Confidence LOW, Version 0.12 (20. Nov. 2025), Python ≥3.9, explizit als CLI-Werkzeug ohne API-Stabilität deklariert
- WebSearch zu `hidrd`/`DIGImend` — Confidence LOW, Pflegestatus „seit Jahren stagnierend"
- WebSearch zu `usbhid-ups -DDDDD` (Arch-/Debian-Manpages, NUT-Issue #3082) — Confidence LOW
- Eigener Code (`esphome-components/components/ups_hid/transport_esp32.cpp:772,783,1724,1791`; `ups_hid.h:82,114,306`; `constants_ups.h:346-392`; `eaton-ellipse-eco.yaml:180-330`; `sensor.py:22-24,163-212`) — Confidence HIGH (Primärquelle, direkt gelesen), Grundlage für alle „bereits korrekt umgesetzt"- und „Lücke"-Aussagen
- `docs/hid-robustheit.md` (eigenes, bereits verifiziertes Projektdokument) — Confidence HIGH, Grundlage für die Art-I/Art-II-Unterscheidung und den `transfer->timeout_ms`-Befund, hier nur referenziert, nicht neu recherchiert

---
*Stack research for: ESP32-S3 USB-Host-HID-Brücke — Beobachtbarkeit, Upstream-PR-Hygiene, Werkzeugverpackung*
*Researched: 2026-08-23*
