# Pruefung v1 — Ist der ESPHome-Loop-Task beim Task-Watchdog angemeldet?

Datum: 2026-08-23 · Pruefagent · Quellenbasis: Build-Baum `/home/claude/eaton/.esphome/build/`,
IDF 5.5.5 unter `/home/claude/eaton/.esphome-cache/idf/frameworks/5.5.5/`

## Entscheidung (ein Satz)

**Ja — der ESPHome-Loop-Task (`loopTask`) ist in genau diesem Build beim ESP-IDF-Task-Watchdog
angemeldet, und zwar nicht durch `CONFIG_ESP_TASK_WDT_INIT`, sondern durch einen expliziten
`esp_task_wdt_add(nullptr)` in `esphome::arch_init()`, der aus dem Loop-Task heraus laeuft; mit
`CONFIG_ESP_TASK_WDT_PANIC=y` und Timeout 5 s fuehrt ein `update()`, das laenger als ~5 s im
Loop-Task blockiert, zu einem Panic-Reboot.**

## Belegkette

### 1. sdkconfig dieses Builds

`/home/claude/eaton/.esphome/build/nut-ups-hid/sdkconfig.nut-ups-hid`:

```
1316: CONFIG_ESP_INT_WDT=y
1317: CONFIG_ESP_INT_WDT_TIMEOUT_MS=300
1319: CONFIG_ESP_TASK_WDT_EN=y
1320: CONFIG_ESP_TASK_WDT_INIT=y
1321: CONFIG_ESP_TASK_WDT_PANIC=y
1322: CONFIG_ESP_TASK_WDT_TIMEOUT_S=5
1323: # CONFIG_ESP_TASK_WDT_CHECK_IDLE_TASK_CPU0 is not set
1324: # CONFIG_ESP_TASK_WDT_CHECK_IDLE_TASK_CPU1 is not set
1493: # CONFIG_FREERTOS_UNICORE is not set
```

Identisch (nur Zeilennummern um 1–2 verschoben) in
`/home/claude/eaton/.esphome/build/eaton-ellipse-eco/sdkconfig.eaton-ellipse-eco:1318-1326`.

Diese Werte stammen aus ESPHome selbst:
`/home/claude/eaton/.esphome/build/nut-ups-hid/sdkconfig.nut-ups-hid.esphomeinternal:17-21`
(`..._CHECK_IDLE_TASK_CPU0=n`, `..._CPU1=n`, `_INIT=y`, `_PANIC=y`, `_TIMEOUT_S=5`).

Ins tatsaechlich compilierte Header uebernommen:
`/home/claude/eaton/.esphome/build/nut-ups-hid/build/config/sdkconfig.h:616-619`
(`#define CONFIG_ESP_TASK_WDT_EN 1`, `_INIT 1`, `_PANIC 1`, `_TIMEOUT_S 5`).

Target: `sdkconfig.nut-ups-hid:393` → `CONFIG_IDF_TARGET="esp32s3"`, Dual-Core.

### 2. Wo laeuft der ESPHome-Loop?

`/home/claude/eaton/.esphome/build/nut-ups-hid/src/esphome/components/esp32/core.cpp:24-41`:

```cpp
void loop_task(void *pv_params) {
  setup();
  while (true) { App.loop(); }
}
extern "C" void app_main() {
  initArduino();
  esp32::setup_preferences();
#if CONFIG_FREERTOS_UNICORE
  loop_task_handle = xTaskCreateStatic(loop_task, "loopTask", ...);
#else
  loop_task_handle = xTaskCreateStaticPinnedToCore(loop_task, "loopTask", ..., 1);
#endif
}
```

Also **nicht** der IDF-`main`-Task, sondern ein eigener Task `loopTask`, hier (UNICORE aus) auf
Core 1 gepinnt. Der `main`-Task endet nach `app_main()`
(`.../5.5.5/components/freertos/app_startup.c:215-217`: `app_main(); … vTaskDelete(NULL);`).

Der Task-Name `loopTask` ist im gelinkten Image vorhanden (`strings build/nut-ups-hid.elf`).

### 3. Wer meldet sich beim TWDT an?

**IDF meldet den `main`-Task nicht an.** `.../5.5.5/components/freertos/app_startup.c:185-207`:
`main_task()` ruft unter `#if CONFIG_ESP_TASK_WDT_INIT` nur `esp_task_wdt_init(&twdt_config)`;
das `idle_core_mask` wird ausschliesslich aus `CHECK_IDLE_TASK_CPU0/CPU1` gefuellt (Zeilen 200-205),
und beide sind hier **aus**. Es gibt dort **kein** `esp_task_wdt_add()`. `_INIT=y` initialisiert
den Watchdog also nur, es abonniert keinen Task.

**ESPHome meldet den Loop-Task selbst an.**
`/home/claude/eaton/.esphome/build/nut-ups-hid/src/esphome/components/esp32/hal.cpp:47-54`:

```cpp
void arch_init() {
  ...
  // Enable the task watchdog only on the loop task (from which we're currently running)
  esp_task_wdt_add(nullptr);
```

`arch_init()` wird aus `Application::pre_setup()` gerufen
(`src/esphome/core/application.h:73` bzw. `:93`), und `pre_setup()` steht in der generierten
`setup()`-Funktion: `src/main.cpp:111` → `App.pre_setup("nut-ups-hid", 11, ...)`. `setup()` wiederum
laeuft im Loop-Task (`core.cpp:25`). `esp_task_wdt_add(NULL)` nimmt laut
`.../esp_system/task_wdt/task_wdt.c:669-675` den **aktuellen** Task-Handle — also `loopTask`.

**Im tatsaechlichen Build vorhanden, nicht wegoptimiert:**
`riscv32-esp-elf-nm build/esp-idf/src/CMakeFiles/__idf_src.dir/esphome/components/esp32/hal.cpp.obj`
zeigt `U esp_task_wdt_add` und `T _ZN7esphome9arch_initEv`; im gelinkten
`build/nut-ups-hid.elf` sind `esp_task_wdt_add` (0x420338c0), `esp_task_wdt_reset` (0x42033a50) und
`esphome::arch_init()` (0x4200e75c) aufgeloest.

`hal.cpp` und `core.cpp` sind in beiden Builds byte-identisch (`diff -q` gegen
`.esphome/build/eaton-ellipse-eco/src/...`), das Ergebnis gilt also fuer beide Firmwares.

### 4. Was passiert bei Timeout?

`task_wdt.c:475-510` (`task_wdt_isr`) → `task_wdt_timeout_handling(cpus_fail, panic)`.
`task_wdt.c:406-431`: bei `panic == true` wird bei fehlendem Reset auf dem aktuellen Core
`task_wdt_timeout_abort(true)` gerufen, bei Fehler auf dem anderen Core
`esp_crosscore_int_send_twdt_abort(other_core)` — in beiden Faellen Panic → Reset.
`panic` ist `p_twdt_obj->panic` aus `esp_task_wdt_init()`, hier `true`
(`app_startup.c:196-198` unter `CONFIG_ESP_TASK_WDT_PANIC`).

### 5. Fuettert ESPHome den WDT waehrend eines `update()`?

`esp_task_wdt_reset()` markiert **nur den Eintrag des aufrufenden Tasks**
(`task_wdt.c:696-717`: `xTaskGetCurrentTaskHandle()` → `entry->has_reset = true`). Ein anderer Task
kann den Loop-Task also nicht freikaufen.

ESPHomes einziger Arch-Feed ist `arch_feed_wdt()` → `esp_task_wdt_reset()`
(`src/esphome/components/esp32/hal.h:44`). Aufgerufen wird er ausschliesslich aus
`Application::feed_wdt_slow_()` (`core/application.cpp:215-220`), und der wird nur ueber
`feed_wdt_with_time()` (`core/application.h:289-292`, rate-limitiert auf
`WDT_FEED_INTERVAL_MS = CONFIG_ESP_TASK_WDT_TIMEOUT_S*1000/5` = 1000 ms, `application.h:251-253`)
erreicht. Die Aufrufstellen liegen alle **zwischen** Komponenten-Aufrufen, nie innerhalb eines:

- `core/application.h:704` — ein Feed pro Loop-Tick, vor der Komponentenphase
- `core/application.h:742-747` — `component->loop()` steht in einem `LoopBlockingGuard`,
  `feed_wdt_with_time()` kommt **nach** `guard.finish()`
- `core/scheduler.cpp:642-649` — `item->callback()` (das ist der `update()`-Aufruf), dann erst
  `App.feed_wdt_with_time(end)`
- `core/application.cpp:77, 98` (setup-Phase) und `:351` (Teardown) — ebenfalls zwischen Aufrufen

`PollingComponent::update()` wird als Scheduler-Item dispatcht
(`core/component.cpp:390`: `set_interval(InternalSchedulerID::POLLING_UPDATE, get_update_interval(), [this]{ this->update(); })`),
laeuft also im Loop-Task und genau durch `Scheduler::execute_item_` — d.h. **waehrend** eines
blockierenden `update()` feedet niemand. Ausnahmen sind nur Komponenten, die selbst `App.feed_wdt()`
rufen (z. B. `components/esphome/ota/ota_esphome.cpp:440,556,584,689`); `ups_hid` tut das nirgends
(kein Treffer fuer `feed_wdt` unter `src/esphome/components/ups_hid/`).

### 6. Eigener ESPHome-Schutz gegen haengenden Loop?

Es gibt **nur eine Logwarnung, keinen Reset**. `LoopBlockingGuard::warn_blocking`
(`core/component.cpp:404-423`) loggt
`"%s took a long time for an operation (%u ms), max is %u ms"` ab
`WARN_IF_BLOCKING_OVER_CS = 5` cs = 50 ms (`core/component.h:100`, `component.cpp:80`), mit
ratchendem Schwellwert (`component.cpp:188-198`), damit dieselbe Komponente nicht dauernd spammt.
Kein `arch_restart()`, kein `mark_failed()`, kein Reset in diesem Pfad. `loop_interval`
(`application.h:216-220`) ist reine Taktung der Komponentenphase, kein Schutz.
**Diese Warnung ist kein Schutzmechanismus.**

Der `watchdog`-Komponent (`components/watchdog/watchdog.cpp`) ist ein reiner Timeout-Umschalter fuer
`http_request` (`WatchdogManager` RAII, `esp_task_wdt_reconfigure`, Zeile 39-53) und beeinflusst hier
nichts — in diesem Setup wird er nicht aktiviert.

## Wer hat in welchem Teil recht

- **Agent D hat im Ergebnis recht, aber die Begruendung war unvollstaendig.** Die zitierten Werte
  (`TIMEOUT_S=5`, `PANIC=y`) stimmen wortwoertlich mit dem Build ueberein. Der fehlende Baustein war
  die Anmeldung: aus der Timeout-Konfiguration allein folgt tatsaechlich noch nichts. Die Anmeldung
  gibt es aber — `hal.cpp:54`.
- **Agent A hat in seinen Teilaussagen recht, in der Schlussfolgerung aber nicht.**
  `CHECK_IDLE_TASK_CPU0/CPU1` sind wirklich aus, und `CONFIG_ESP_TASK_WDT_INIT` allein abonniert
  wirklich keinen Task (auch nicht den `main`-Task — siehe `app_startup.c:185-207`). Falsch ist die
  Behauptung, es gebe **keinen** `esp_task_wdt_add()`-Aufruf fuer den Loop-Task: ESPHome ruft ihn in
  `arch_init()` explizit, und der Aufruf ist im gelinkten Image vorhanden. Damit ist die
  Timeout-Konfiguration eben **nicht** irrelevant.
- Beide haben die Frage "konfiguriert" vs. "abonniert" nicht getrennt; die Antwort ist
  "abonniert — aber durch ESPHome, nicht durch IDF".

## Folge fuer die Ausgangsfrage

Ein `update()`, das minutenlang **im Loop-Task** blockiert, ist **nicht** stillschweigend moeglich:
nach ~5 s ohne `esp_task_wdt_reset()` schlaegt der TWDT zu und paniced (`PANIC=y`) → Reboot mit
`"Task watchdog got triggered..."` und `loopTask` in der Liste. Der ESPHome-eigene 1000-ms-Feed
laeuft nur zwischen Komponenten-/Scheduler-Aufrufen, verlaengert die 5 s also nicht.

Damit gilt: **kein Reboot im untersuchten Vorfall ⇒ der Loop-Task war nicht laenger als ~5 s am
Stueck blockiert.** Ein stiller Dauer-Hang muss deshalb woanders sitzen. Konkrete Kandidaten in
dieser Firmware, die **nicht** WDT-ueberwacht sind:

- `usb_lib_task` (`components/ups_hid/transport_esp32.cpp:430`) — enthaelt
  `usb_host_lib_handle_events(portMAX_DELAY, ...)` (`transport_esp32.cpp:817`), unbegrenzte Wartezeit
- `usb_client_task` (`transport_esp32.cpp:441`)
- `nut_server` (`components/nut_server/nut_server.cpp:118`)

Keiner dieser Tasks ruft `esp_task_wdt_add()`; ein Hang dort laeuft beliebig lange ohne Reboot.
Die Loop-seitigen USB-Wartepunkte sind dagegen alle mit endlichem Timeout versehen
(`transport_esp32.cpp:163, 261, 351`: `xSemaphoreTake(done_sem, pdMS_TO_TICKS(timeout_ms))`), was zur
Beobachtung "kein Reboot" passt.

## Nicht geklaert

- **Ob die geflashte Firmware dieser Build ist.** Belegt ist nur, dass der Build-Baum
  (`.esphome/build/nut-ups-hid`, letzter Stand 2026-08-21) diese Eigenschaften hat. Ein Abgleich mit
  dem Geraet (z. B. Build-Timestamp im Boot-Log) wurde nicht durchgefuehrt.
- **Der konkrete Vorfall selbst.** Es lagen mir keine Logs vor; die Aussage "kein Reboot" habe ich
  als Praemisse der Fragestellung uebernommen, nicht geprueft.
- **Ob die einzelnen `timeout_ms`-Werte tatsaechlich immer klein genug sind.** Die Wartepunkte sind
  endlich, aber ob eine Kette aus Retries innerhalb **eines** `update()` in Summe ueber 5 s kommt
  (dann: Reboot statt Hang), habe ich nicht durchgerechnet — z. B. `protocol_apc.cpp:1717`
  `vTaskDelay(pdMS_TO_TICKS(3000))` plus `:1726` `vTaskDelay(500)` liegen bereits bei 3,5 s in einem
  Aufruf. Achtung: `vTaskDelay` blockiert den TWDT genauso wie Rechenarbeit — der Task wird nicht
  gefeedet, nur suspendiert.
