---
task: 260916-kc9
title: "README-Korrekturen vor dem Push in beiden Repos"
status: complete
date: 2026-09-16
commits:
  - "a62fdf2 (esphome-components) — docs: ups_hid-readme auf stage4_auto_reboot und die heutige erholungsleiter bringen"
  - "2c52a73 (esphome-components) — docs: nut_server-readme auf lesen ohne anmeldung und data-stale bringen"
  - "4ea3889 (esphome-components) — docs: led-readmes nennen gruen bei voller batterie und battery_full_threshold"
  - "1012bb1 (Hauptrepo) — docs: readme auf fix/hid-robustheit, erholungsleiter und werkzeuge bringen"
actuals:
  tokens: 5505
  tasks: 3
  commits: 4
---

# Zusammenfassung

Fünf READMEs (vier in `esphome-components`, eines im Hauptrepo) auf den tatsächlichen
Codestand von `fix/hid-robustheit` gebracht, bevor der Anwender beide Repos pusht. Reine
Dokumentationsänderung — kein Code, kein Compile, kein Flash, nichts gepusht.

## Was gemacht wurde

### Task 1 — `components/ups_hid/README.md` (Repo A)
Commit `a62fdf2`.

YAML-Beispiel und Überschrift von `usb_recovery` auf `stage4_auto_reboot` umgestellt; der
entfernte Schalter (aus `6ffc21d`, ersetzt in `edb5a03`) wird nirgends mehr erwähnt. Stufe
3 als Compile-Zeit-Guard `UPS_HID_ENABLE_PORT_POWER_CYCLE` (aktuell `1`, gesetzt in
`1da7663`) beschrieben — Wirkung im ESP32-Host-Stack (`HPRT.prtpwr` löscht den
festsitzenden EP0-Transfer), kein VBUS-Abfall. Die alte M1–M3-Messtabelle samt
"Erst messen, dann einschalten" entfernt; Messung M1 ist gemessen und durchgefallen
(VBUS konstant 4,8 V), das steht jetzt so da. Restrisiko F4 (Rückkehr der USV nach dem
Wiedereinschalten unentscheidbar, Fehlausgang belegt harmlos) in einem Satz benannt.
Stufe-4-Auslöser (`by_stage2_exhausted`, Stufe-3-Antrag über `stage3_reboot_request()`,
30-min-Alterskriterium) gegen `maybe_start_reboot()` abgeglichen; Budgettabelle stimmt
mit `constants_ups.h` überein (`REBOOT_MAX_CONSECUTIVE=2`, `REBOOT_MIN_SPACING_MS=10min`,
`REBOOT_MAX_PER_WINDOW=3`, `REBOOT_WINDOW_MS=24h`), ergänzt um `c465c6e`: das Fenster
rollt bei jedem Poll und überlebt geordnete Neustarts über `on_safe_shutdown()`.
Beobachtbarkeitstabelle und Platform Types um `recovery_errors_stage1`–`stage4`,
`last_recovery_reason`, `reboot_window_remaining`, `battery_charge_low_setting`/`_delta`
ergänzt — jeder Name gegen `sensor.py`/`text_sensor.py`/`binary_sensor.py` abgeschrieben.

### Task 2 — `components/nut_server/README.md`, `components/ups_status_led/README.md`, `esphome-components/README.md` (Repo A)
Commits `2c52a73`, `4ea3889`.

**nut_server:** Kommandotabellen an `process_command()` (`9983711`) angeglichen — `LIST`,
`GET` und der Legacy-Pfad (UPS-Name direkt als Kommando) brauchen keine Anmeldung mehr,
`SET`/`INSTCMD`/`FSD` weiterhin (`ERR ACCESS-DENIED` ohne Login bei gesetztem Passwort);
unbekannte Kommandos bekommen immer `ERR UNKNOWN-COMMAND`. `SET VAR` und `FSD` als eigene
Zeilen in der Control-Tabelle ergänzt, mit ihrem tatsächlichen Verhalten (`SET VAR` ist
geparst, aber `handle_set_var()` liefert immer `CMD-NOT-SUPPORTED`; `FSD` bestätigt nur,
löst keinen echten Shutdown aus). Neuer Abschnitt "Data Freshness" zu `adfefe7`:
`ERR DATA-STALE` statt erfundener alter Werte, Schwelle aus `ups_data_fresh()`
(`max(3 × update_interval, 30 s)`), plus Sicherheitshinweis, dass das Passwort nur
schreibende Kommandos schützt und Port 3493 nur im vertrauenswürdigen Netz erreichbar
sein sollte. Roadmap-Eintrag zu `SET VAR` richtiggestellt (existiert bereits, aber
ungebaut).

**ups_status_led + Top-Level:** Charging-Muster fällt bei voller Batterie auf Normal
(grün) zurück (`8358bef`, `battery_is_full()`); `battery_full_threshold` (Default 99.0)
im Konfigurationsbeispiel ergänzt samt Hysterese-Erklärung (`BATTERY_FULL_HYSTERESIS`,
2.0 Prozentpunkte) und Klarstellung, dass nur die LED gefiltert ist — `binary_sensor
charging` und der NUT-Status zeigen weiter das Rohsignal. Top-Level-README: Farbliste der
Status-LED nennt jetzt den grünen Fallback und `battery_full_threshold`.

### Task 3 — `README.md` (Repo B)
Commit `1012bb1`.

Klonanweisung auf `git clone -b fix/hid-robustheit ...` umgestellt. Erklärt, dass der
Branch auf `fix/platform-guards-and-socket-namespace` aufsetzt und dessen Build-Fixes
unverändert mitbringt, plus was obendrauf kommt (Erholungsleiter mit selbstbegrenztem
Neustart, offener NUT-Lesezugriff mit `DATA-STALE`-Meldung, 0x22-Gegenprobe, grüne LED
bei voller Batterie). Hinweis, dass `eaton-ellipse-eco.yaml` Schlüssel nutzt, die es nur
auf diesem Branch gibt (`stage4_auto_reboot`, `recovery_errors_stage1..4`,
`battery_full_threshold` — gegen die YAML geprüft, alle drei vorhanden). Neutral
formuliert, ohne zu behaupten, der Branch sei schon gepusht. Ein Satz zu
`tools/component-sha.sh`. Neuer Abschnitt "HID-Robustheit" mit Link auf
`docs/hid-robustheit.md`, der vierstufigen Leiter, dem Hinweis auf die reine
Stack-Wirkung der Stufe 3 (Link auf `pruefung-stufe3-stackwirkung.md`) und den drei
Beobachtungs-Entities `usb_recovery_given_up`/`usb_state`/`last_recovery` (plus
`last_recovery_reason`). Neue Tabelle "Werkzeuge und Tests" für die bislang
unerwähnten `tools/ausfall-mitschnitt.sh`, `tools/ausfall-dauerlauf.sh`,
`tools/entity-inventar.sh`, `tools/component-sha.sh`, `tools/collect-hid-rdesc.sh`,
`tools/nut-vars.py` (`tools/parse-hid-rdesc.py` bleibt allein in der bestehenden
Kopftabelle, keine Dopplung), plus Hinweis, dass `tests/*.sh` ohne Gerät laufen —
Ausnahme `build_sh_test.sh` (startet für `version` einen Docker-Container).

## Gesamtverifikation

| Prüfung | Ergebnis |
|---|---|
| Alle drei `<automated>`-Verify-Blöcke aus dem Plan | grün |
| `tests/nut_read_commands_unauthenticated_test.sh` (Repo B) | besteht (12/12 ok) |
| `git -C esphome-components log --oneline 8358bef..HEAD` | 3 docs-Commits |
| `git -C esphome-components status --porcelain` | leer |
| `git -C esphome-components status -sb` | `fix/hid-robustheit`, kein Push erfolgt |
| `git log --oneline -3 -- README.md` (Hauptrepo) | zeigt `1012bb1` |
| `git status --porcelain` (Hauptrepo) | nur `.gsd/` und der Quick-Task-Ordner selbst als untracked, sonst leer |

## Folgebefund außerhalb des Auftrags (nicht behoben)

`docs/hid-robustheit.md` in Repo B, Abschnitt 10 (um Zeile 777–795), führt Stufe 3/4 noch
als "standardmäßig aus bis M1–M3" samt dem alten Schalter — ein überholter Stand, der
nicht Gegenstand dieses Auftrags war (nur die fünf READMEs). Sollte in einem eigenen
Durchgang korrigiert werden, bevor jemand diesen Abschnitt als aktuell liest.

## Abweichungen vom Plan

Keine — Plan wie geschrieben ausgeführt. Alle Tatsachenaussagen (Guard-Werte,
Auslöser, Budgetzahlen, Kommando-Anmeldepflicht, YAML-Schlüssel, Entity-Typnamen) wurden
vor dem Schreiben am Code/an der YAML/an den Commits nachgeprüft, nicht aus der Planung
übernommen.

## Nicht angefasst

Kein Code, keine YAML, kein `docs/hid-robustheit.md` (siehe Folgebefund oben). Kein
Compile, kein `./build.sh`, kein `./upload.sh`, kein Zugriff auf das Produktivgerät. Kein
`git push` in keinem der beiden Repos.

## Self-Check: PASSED

Alle fünf in dieser Zusammenfassung genannten README-Dateien existieren
(`components/ups_hid/README.md`, `components/nut_server/README.md`,
`components/ups_status_led/README.md`, `esphome-components/README.md` in Repo A;
`README.md` in Repo B). Alle vier genannten Commits (`a62fdf2`, `2c52a73`, `4ea3889` in
`esphome-components`; `1012bb1` im Hauptrepo) sind per `git log --oneline --all`
auffindbar.

---
*Quick Task: 260916-kc9*
*Completed: 2026-09-16*
