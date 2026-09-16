# Phase 6: UPS-gesteuerter Power-Cycle bei Low Battery (shutdown.return) - Context

**Gathered:** 2026-09-16
**Status:** Ready for planning

<domain>
## Phase Boundary

Bei Netzausfall mit Low Battery setzt das ESP einen **USV-internen** Shutdown-Return-Countdown
ab (DelayBeforeStartup, dann DelayBeforeShutdown). Die USV schaltet ihren Ausgang danach selbst
ab und bei vorhandenem Netz wieder ein — auch wenn das Netz zwischen LB und Batterieende
zurückkehrt. Das ESP stirbt am USV-Ausgang mit; es setzt den Countdown nur ab.

Auftrag mit R1–R8 und T1–T6: `06-BRIEF.md` (Originalwortlaut). Dieses Dokument hält fest, was
die Diskussion daran **präzisiert, korrigiert oder entschieden** hat.

**Berührte Repos:** Kind-Repo `esphome-components/` (Zweig `fix/hid-robustheit`, C++: `ups_hid`,
`nut_server`) und Eltern-Repo (`eaton-ellipse-eco.yaml`, `docs/`). Getrennt committen.

**Nicht in dieser Phase:** kein Router-Hang-Watchdog, keine Switch-Konfiguration, **keine
Router-Konfiguration** (upsmon-Einstellungen auf dem Router bleiben außen vor), schaltbare
Outlet-Gruppen nur dokumentieren.

</domain>

<findings>
## Befunde vor der Diskussion (Code + Gerätetest 2026-09-16)

Diese Befunde widerlegen bzw. schärfen Annahmen aus `06-BRIEF.md` und sind für Research und
Planung verbindlich:

- **F-01 — „Restart"-Button ist kein USV-Befehl.** In `eaton-ellipse-eco.yaml` ist er
  `platform: restart` (ESP-Neustart). Es gibt heute **keinen** Weg, der shutdown.return an die
  USV sendet.
- **F-02 — Die angezeigten 20 s / 30 s sind Attrappen.** `parse_delay_shutdown_report()` /
  `parse_delay_start_report()` (`protocol_eaton.cpp` ~994/~1020) ersetzen den Rohwert `-1` durch
  die hartcodierten NUT-Defaults `EATON_SHUTDOWN_DELAY_SEC=20` / `EATON_STARTUP_DELAY_SEC=30`
  (`constants_ups.h:259-260`). Die USV speichert keine Delay-„Einstellung".
- **F-03 — SET_REPORT existiert und funktioniert.** `set_shutdown_delay()` / `set_start_delay()`
  schreiben Feature-Report 0x09 / 0x0a (5 Byte: ID + int32 LE) über `hid_set_report()`
  (`transport_esp32.cpp:479`, bRequest 0x09).
- **F-04 — Kein Boot-Cancel.** `UpsControlNumber::setup()` schreibt nichts; beim Boot geht
  nichts an die USV.
- **F-05 — Kein Cancel-Weg vorhanden.** Numbers haben `min_value: 0`, `-1` ist nicht eingebbar;
  `nut_server` bietet kein `shutdown.stop`.
- **F-06 — GERÄTETEST BELEGT: Schreiben auf 0x09 startet sofort den Countdown.** Anwendertest
  2026-09-16 (Lasten an Wandsteckdose, HA-Number „Shutdown Delay" = 600): Sensor „UPS Delay
  Shutdown" zählte im 10-s-Poll von 600 herunter, bei 0 gingen **alle Ausgänge aus**. Mit
  DelayBeforeStartup = -1 kam der Ausgang **nicht von selbst** zurück (Netz vorhanden) — erst
  per Tastendruck an der USV. Die Readback-Semantik ist damit: `0x09 = -1` → kein Countdown,
  `0x09 ≥ 0` → Restsekunden. Deckt sich mit NUT `mge-hid.c`: `ups.delay.*` sind
  `HU_FLAG_ABSENT` (reine Treibervariablen), `load.off.delay`/`shutdown.stop` schreiben
  `UPS.PowerSummary.DelayBeforeShutdown`, `ups.timer.*` lesen dieselbe Usage als Countdown.
- **F-07 — Die heutigen Number-Entities sind ein scharfer Aus-Schalter ohne Rückweg.** Jede
  Änderung von „Shutdown Delay" in HA schaltet die Produktivstrecke nach Ablauf ab und lässt
  sie aus. (Anwenderentscheidung: kein Sofort-Flash, Umbau in dieser Phase, siehe D-02.)
- **F-08 — „online" sagt nichts über den Ausgang.** Auch bei abgeschaltetem Ausgang meldet die
  USV bei Netz „online"; erkennbar war das Wiedereinschalten nur an „Output Voltage" (230 V).
- **F-09 — Der Router ist NUT-Client am `nut_server`** und fährt heute per upsmon bei `OB LB`
  herunter (deshalb „fährt herunter und bleibt aus"). `nut_server` kennt FSD nur als Befehl, den
  er quittiert und ignoriert (`handle_fsd()`, `nut_server.cpp:680`); FSD erscheint nie in
  `ups.status`.
- **F-10 — LB-Quelle im Code:** `low_battery_flag` = Statusbit BelowRemainingCapacityLimit **oder**
  ShutdownImminent (`protocol_eaton.cpp:701`); „auf Batterie" = `!ac_present || discharging`
  (`is_on_battery()`).
- **F-11 — NUT kennt für MGE/Eaton Outlet-Collections** (`UPS.OutletSystem.Outlet.[2..4]` mit
  eigenen DelayBeforeShutdown/Startup). Ob die Ellipse ECO sie hat, klärt der Deskriptor.

</findings>

<decisions>
## Implementation Decisions

### Delay-Werte und Number-Entities

- **D-01:** Die Soll-Werte für Shutdown Delay (Default **60 s**, R8) und Start Delay (Default
  30 s) sind **ESP-lokale HA-Numbers**, im NVS gespeichert (restore_value), und schreiben
  **nicht** in die USV. In die USV geschrieben wird ausschließlich durch `shutdown_return`
  (0x0a dann 0x09) und Cancel (-1 auf beide). Entspricht der NUT-Semantik (F-06).
  — **Reversibility:** costly — ändert das Verhalten eines bestehenden Upstream-Number-Typs.
- **D-02:** Die bestehenden Number-Typen `shutdown`/`start` (ggf. `reboot`) werden **in Phase 6
  umgebaut** auf D-01 — kein vorgezogener Quick-Task/Flash zur Entschärfung (Anwenderentscheidung
  im Wissen um F-07). Die Falle bleibt bis zum Rollout von Phase 6 bestehen.
- **D-03:** Die Sensoren „UPS Delay Shutdown/Start" zeigen künftig den **Rohwert**: `-1` als
  inaktiv/unknown, sonst die echten Restsekunden. Die Umrechnung von -1 auf 20/30 entfällt.
  Damit ist der laufende Countdown in HA sichtbar (T2/T4). Auch `ups.delay.*` im `nut_server`
  (`nut_server.cpp:890`) und `timer_*`-Ableitung in `protocol_eaton.cpp` ~1520 sind darauf
  abzustimmen (Researcher prüft Konsistenz mit NUT: `ups.delay.*` = Soll, `ups.timer.*` = Readback).
- **D-04:** R8: Ist Shutdown Delay ≥ RunTimeToEmpty beim Trigger → **nur Warnung** (Log +
  Entity), Countdown wird trotzdem gesetzt.

### Trigger, Boot und Flanke

- **D-05:** Der Merker „bereits ausgelöst" ist der **Readback von 0x09 aus der USV** (≠ -1 →
  Countdown läuft). Kein NVS-Merker. Läuft ein Countdown, wird nichts geschrieben — weder
  Trigger noch Cancel. Voraussetzung: D-03 (Rohwert).
- **D-06:** Trigger-Bedingung: `is_on_battery() AND is_low_battery()`, ausgewertet **nur bei
  frischen Daten** (`ups_data_fresh()`). Veraltete Daten sind weder „wahr" noch „falsch"; eine
  Flanke entsteht nur zwischen zwei frisch gesehenen Zuständen (bzw. nach D-07 beim Boot).
- **D-07 (Claude's Discretion, bewusste Abweichung vom Wortlaut R4):** Liegt die Bedingung beim
  **Boot** bei frischen Daten an und ist `0x09 = -1`, **wird ausgelöst**. Abschaltbar per YAML
  (`trigger_on_boot`, Default `true`). Begründung: Der Zweck von R4 (ESP-Reboot im Countdown
  bricht weder ab noch startet neu) ist durch D-05 vollständig erfüllt; mit Default „nichts tun"
  würde ein PoE-Glitch kurz vor dem Trigger den Power-Cycle ganz verhindern. Keine Schleife
  möglich: Kommt der Ausgang zurück, ist Netz da, die Bedingung falsch.
- **D-08:** Kein erneuter Trigger, solange ein Countdown läuft. Neu scharf wird der Trigger erst,
  wenn die Bedingung (frisch) falsch **und** `0x09 = -1` ist. Netzflattern im Countdown
  verlängert den Shutdown also nicht.
- **D-09:** R2/R3/T5 unverändert: nie bei LB allein, genau ein Trigger pro Ereignis.
  Zusammenspiel mit der LB-Sperre der Stufe 4 (01-CONTEXT D-07) prüfen, aber nicht ändern.

### Router-Einbindung (R5)

- **D-10:** R5 wird **über NUT** umgesetzt, nicht über HTTP/MQTT/SSH: `nut_server` setzt **FSD**
  in `ups.status`, **solange 0x09 ≠ -1** (Countdown läuft). Gilt damit auch für manuelles
  `shutdown_return` (T1) und überlebt einen ESP-Neustart, weil die USV die Quelle ist. upsmon auf
  dem Router fährt bei FSD sofort herunter — keine zusätzliche LB-Logik auf dem Router.
- **D-11:** Keine Wartezeit auf den Router: Trigger → sofort `shutdown_return` schreiben. Der
  Shutdown Delay (60 s) ist die Halt-Zeit des Routers.
- **D-12:** Router-/upsmon-Konfiguration (POLLFREQ, FINALDELAY, SHUTDOWNCMD) ist **außerhalb** der
  Phase — nicht lesen, nicht rechnen, nicht ändern.

### Anwenderentscheidungen nach der Planung (2026-09-16)

- **D-19 (E-01):** Variante **`pause`**. „Start Delay" ist die Pause nach dem Abschalten;
  `shutdown_return` schreibt 0x0A = Shutdown Delay + Start Delay, danach 0x09 = Shutdown Delay.
  Vorgaben aus D-01 (60/30) bleiben. Plan 06-01 Aufgabe 3 trägt die Variante ohne Rückfrage ein.
- **D-20:** **NUT am Router ist dauerhaft deaktiviert.** Der Router ist kein NUT-Client mehr und
  fährt weder bei `OB LB` noch bei FSD herunter (F-09 ist damit überholt). D-10 bleibt umgesetzt
  (FSD im `nut_server` für beliebige NUT-Clients); R5 wird am `nut_server` belegt (`ups.status`
  trägt FSD im NUT-Mitschnitt), nicht am Router. In 06-05 ist der Router-Umgang für die Wandtests
  damit entschieden (Marke `flash-b`: Router nicht am NUT-Server); die Rollout-Freigabe selbst
  bleibt ein Checkpoint. In T3 (06-07) hängt der Router weiter am USV-Ausgang und wird mit
  stromlos, fährt aber nicht vorher herunter.

### Beobachtbarkeit (R7)

- **D-13:** R7 als **Entities + Log**. Diagnose-Entities mindestens: Zeitpunkt letzter
  shutdown_return, Auslöser (auto / boot / manuell), RunTimeToEmpty beim Trigger, Countdown
  Shutdown/Start (Rohwert, D-03), R8-Warnung. Das Log trägt gesendete Werte und Readback.
  Werte müssen **vor** dem Abschalten veröffentlicht sein (ESP stirbt mit).
- **D-14:** Neue Entity **„USV-Ausgang an"** (Binary) wegen F-08 — abgeleitet aus Output Voltage
  bzw. Countdown-Zustand (Researcher/Planer wählt die belastbare Quelle).
- **D-15:** R6: eigener Cancel-Button schreibt -1 auf 0x09 und 0x0a. R1: eigener
  `shutdown_return`-Button/Action (nicht der ESP-Restart-Button, F-01).

### Gerätetests

- **D-16:** T1, T2, T4 laufen **mit Lasten an der Wandsteckdose** (Switch + Router nicht am
  USV-Ausgang, ESP bleibt per PoE an und loggt) — wie der Vorabtest F-06. Nur T3/T5 (echter
  Netzausfall + Rückkehr, Router-Shutdown per FSD) einmal in **echter Topologie** in einem
  angekündigten Wartungsfenster.
- **D-17:** T1 ist zuerst zu fahren und entscheidet, ob die Ellipse ECO DelayBeforeStartup
  überhaupt ausführt (Brief-Risiko) — **bevor** T3 in echter Topologie läuft, sonst bleibt die
  Produktivstrecke aus. Wiederherstellung notfalls per Taster an der USV (F-06).
- **D-18:** LB für T3 über Low Threshold 90 %; T6 als eigene Checkliste: zurück auf den
  Produktivwert (vor dem Test ablesen und festhalten).

### Claude's Discretion

- D-07 (Boot-Verhalten) — vom Anwender delegiert, als Abweichung von R4 dokumentiert.
- Name/Form der YAML-Schlüssel und Entities, Quelle für „USV-Ausgang an".

</decisions>

<canonical_refs>
## Canonical References

**Downstream agents MUST read these before planning or implementing.**

### Auftrag
- `.planning/phases/06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return/06-BRIEF.md` — Originalauftrag R1–R8, T1–T6, Risiken
- `.planning/ROADMAP.md` § Phase 6 — Ziel und Erfolgskriterien

### Vorentscheidungen
- `.planning/phases/01-erholungsleiter-entkoppeln-und-beobachtbar-machen/01-CONTEXT.md` — D-07 (LB-Sperre Stufe 4), Diagnose-Entity-Muster
- `.planning/PROJECT.md` — Constraints (ein Produktivgerät, Beobachtbarkeit nur über Entities)

### Referenzimplementierung
- `https://github.com/networkupstools/nut/blob/master/drivers/mge-hid.c` Z. ~2080–2084, ~2343–2366 — `ups.delay.*` (HU_FLAG_ABSENT), `ups.timer.*`, `load.off.delay`, `load.on.delay`, `shutdown.stop`, Outlet-Delays; `shutdown.return`-Reihenfolge in `drivers/usbhid-ups.c`

### Code (Kind-Repo `esphome-components/`)
- `components/ups_hid/protocol_eaton.cpp` — Delay-Parser (~980–1030), Timer-Ableitung (~1520–1570), `set_*_delay()` (~1576–1700), Statusbits (~650–720)
- `components/ups_hid/control_number.cpp`, `number.py` — heutige Delay-Numbers
- `components/ups_hid/control_button.cpp`, `button.py` — Button-Muster inkl. `LoopBudget`
- `components/ups_hid/constants_ups.h:259-260` — hartcodierte Delay-Defaults
- `components/nut_server/nut_server.cpp` — `ups.status`-Bildung, `handle_fsd()` (~680), `ups.delay.*` (~890)

### Konfiguration (Eltern-Repo)
- `eaton-ellipse-eco.yaml` — `button:` (Restart = ESP), `number:` (Shutdown/Start Delay, Battery Charge Low Threshold), Delay-Sensoren

</canonical_refs>

<code_context>
## Existing Code Insights

### Reusable Assets
- `EatonProtocol::set_shutdown_delay()` / `set_start_delay()`: fertige SET_REPORT-Pfade für 0x09/0x0a, Bereich -1..600
- `UpsHidComponent::LoopBudget(..., Art::EINZELAKTION)`: Watchdog-Klammer für Aktionen aus der API-Schleife — für shutdown_return/Cancel (zwei Transfers + Readback) zwingend
- `ups_data_fresh()`, `is_on_battery()`, `is_low_battery()`: Bausteine für D-06
- Diagnose-Entity-Muster aus Phase 1 (entity_category, device_class timestamp)

### Established Patterns
- Buttons: `UpsHidButton` mit `button_type_` + Aktionsstring; neue Aktion reiht sich dort ein
- Kommentare/Commits deutsch, `feat: …`-Präfix
- Keine Logs in statischer Initialisierung (Test `static_init_no_logging_test.sh`)

### Integration Points
- `update()`-Zyklus in `ups_hid.cpp`: Flankenauswertung nach dem Lesezyklus
- `nut_server` Statusstring: FSD-Flag aus Countdown-Readback (D-10)
- Readback 0x09/0x0a wird bereits je Poll gelesen (Timer-Pfad)

</code_context>

<specifics>
## Specific Ideas

- Die USV ist die Quelle der Wahrheit für „Countdown läuft" — sowohl für den Trigger-Merker (D-05)
  als auch für FSD (D-10).
- Testablauf wie Vorabtest F-06 (Lasten an die Wand, HA-Sensor im 10-s-Takt beobachten) als
  Vorlage für T1/T2/T4.

</specifics>

<deferred>
## Deferred Ideas

- Router-Hang-Watchdog (Brief: Folgephase)
- Prüfung/Anpassung der upsmon-Konfiguration des Routers gegen die 60-s-Halt-Zeit (D-12)
- Outlet-Gruppen-Variante (Switch/ESP fest, Router schaltbar) — nur dokumentieren, Umsetzung nach Rücksprache
- Generischer `on_shutdown_return:`-Automation-Hook für andere Verbraucher — nicht gewählt, ggf. für Upstream

</deferred>

---

*Phase: 06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return*
*Context gathered: 2026-09-16*
