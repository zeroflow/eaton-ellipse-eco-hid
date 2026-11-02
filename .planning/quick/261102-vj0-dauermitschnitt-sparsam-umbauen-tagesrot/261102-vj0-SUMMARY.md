---
phase: quick-261102-vj0
plan: 01
subsystem: tools/ausfall-mitschnitt
tags: [bash, systemd, xz, dauermitschnitt, plattenschutz, tests]
requires: []
provides:
  - "Dauermitschnitt mit gefilterten Tagesdateien (dauerlauf-JJJJ-MM-TT.log), xz-Rotation, Plattenschutz, Sperre"
  - "--auswerten fuer .log/.log.xz/.log.gz, mehrere Dateien und Verzeichnisse (streamend)"
  - "tools/ausfall-mitschnitt.service als Repo-Kopie der neuen systemd-User-Unit"
affects:
  - tools/ausfall-mitschnitt.sh
  - tools/ausfall-dauerlauf.sh
key-files:
  created:
    - tools/ausfall-mitschnitt.service
  modified:
    - tools/ausfall-mitschnitt.sh
    - tools/ausfall-dauerlauf.sh
    - tests/ausfall_mitschnitt_test.sh
    - .gitignore
    - docs/offene-punkte.md
decisions:
  - "Kompression ausschliesslich 'nice -n 19 xz -6e --' ohne Erzwingen/Behalten (gesperrte Entscheidung); geloescht wird nie etwas"
  - "Zeitstempel ueber EPOCHREALTIME + printf-%()T-Builtin; shopt -s lastpipe haelt Zustand ueber die 300-s-Sitzungen, curl_rc per ${PIPESTATUS[0]}"
  - "Sperr-Deskriptor wird fuer curl, sed und xz geschlossen ({sperre_fd}>&-), damit ueberlebende Kinder die Sperre nicht festhalten"
  - "Plattenschutz: unbrauchbare Messung warnt und zeichnet weiter auf (lieber ENOSPC-Risiko als stiller Kanalausfall)"
status: complete
metrics:
  duration: "ca. 1 h"
  completed: 2026-11-02
plan_head_before: 9c6347b4e3a56fa97c569f2a8bc10c703a7420bc
plan_head_after: 5e15448b991bfc054ebf083d9b1d023b6bbf452e
commits: 3
actuals:
  tokens: 13800
  tasks: 3
  commits: 3
---

# Phase quick-261102-vj0 Plan 01: Dauermitschnitt sparsam umbauen Summary

Dauermitschnitt schreibt nur noch gefilterte `HH:MM:SS.mmm data:`-Zeilen und `###`-Marken ohne Prozessabspaltung je Zeile in Tagesdateien, packt Vortage per `nice -n 19 xz -6e`, pausiert bei knapper Platte und loescht nie etwas.

## Commits

| Task | Commit | Inhalt |
|------|--------|--------|
| 1 (tracer) | a8ff490 | sed-Vorfilter, abspaltungsfreie Uhr, Tagesdatei mit tagesbeginn-Marke, curl_rc per PIPESTATUS, streamendes --auswerten |
| 2 | 72edd73 | Tageswechsel + xz im Hintergrund, Altlasten beim Start, Plattenschutz, flock-Sperre (Exit 4), Zahlenpruefung |
| 3 | 5e15448 | Unit-Generator auf Tagesverzeichnis, Repo-Kopie der Unit, status, .gitignore, Pfad in docs/offene-punkte.md |

## Ergebnis

- `bash tests/ausfall_mitschnitt_test.sh` laeuft in ca. 14 s ohne Geraet und Netz gruen (23 ok-Meldungen, die Altpruefungen 1-7 unveraendert gruen, Pruefung 3 auf `${PIPESTATUS[0]}` angepasst).
- Neue Pruefungen (laufende Nummern im Testskript 8 bis 19): Filter und Format, Kurzmodus, Exit 2 bei Datei statt Verzeichnis, `--auswerten` auf .xz/.gz/mehrere/Verzeichnis/kaputtes Archiv, kein externes `date`, Tageswechsel + Altlasten + Nie-loeschen, Plattenschutz, Sperre, df-Messung, Zahlenpruefung inkl. Injektionsversuch, Quelltext-Nie-loeschen, Unit-Kopie gegen Generator, `status` mit systemctl-Attrappe.
- Nummerierung weicht vom Plan ab: die Plan-"Pruefung 8" (Unit-Kopie) ist im Testskript Pruefung 18, weil die Lauftests zuerst eingehaengt wurden.

## Deviations from Plan

### Auto-fixed / Ergaenzungen

**1. [Rule 2 - Missing critical functionality] --auswerten zeigt das Datum bei Mehrtagesauswertung**
- **Issue:** Bei mehreren Tagesdateien waeren Zeitstempel (nur HH:MM:SS) mehrdeutig.
- **Fix:** Nach einer `### tagesbeginn`-Marke setzt --auswerten das Datum vor die Uhrzeit; Dateien ohne diese Marke (Altmitschnitte) bleiben unveraendert.
- **Files:** tools/ausfall-mitschnitt.sh

**2. [Rule 2 - Robustheit] Sperr-Deskriptor auch fuer curl und sed geschlossen; Platzhalter im Kurzmodus**
- **Issue:** Ein ueberlebender curl-Prozess nach hartem Kill haette die Sperre bis zu 300 s weiter gehalten; im Kurzmodus gibt es keinen Sperr-Deskriptor, die Umleitung `{sperre_fd}>&-` waere dort ein Fehler.
- **Fix:** Umleitung an curl/sed/xz; im Kurzmodus oeffnet `exec {sperre_fd}</dev/null` einen Platzhalter.

**3. [Rule 2 - Testbarkeit] Zusaetzliche Tests**
- `status` wird mit einer `systemctl`-Attrappe auf PATH getestet (kein Zugriff auf das echte systemd); die df-Messung wird ueber eine unerreichbare Schwelle abgedeckt; ein Zahlen-Injektionsversuch (`x[$(touch ...)]`) belegt T-vj0-05.

**4. `status`: `du -sb` mit `|| true` gegen `set -e`** (kleiner Haertefall, keine Plan-Abweichung im Verhalten).

Sonst: Plan wie geschrieben ausgefuehrt. Keine Auth-Gates, keine Stubs.

## Threat Flags

Keine neue Angriffsflaeche ausser der im Plan modellierten (Sperrdatei im 700-Verzeichnis, `xz`-Kind). Mitigationen T-vj0-01 bis -07 sind umgesetzt und durch Tests belegt.

## Known Stubs

Keine.

## Nicht ausgefuehrt (bewusst, Plan-Grenzen)

Es wurde nichts installiert, kein `systemctl`/`loginctl` aufgerufen, nichts unter `~/.config/systemd/user/` oder `~/.local/state/eaton-ausfall/` geschrieben, das echte Geraet nicht kontaktiert. `~/.config/systemd/user/ausfall-mitschnitt.service` ist unveraendert (Stand 26. Aug., ExecStart zeigt noch auf die alte Einzeldatei). `esphome-components` ist unberuehrt.

## Schritte nach dem Merge (fuer den Orchestrator, NICHT vom Ausfuehrenden ausgefuehrt)

1. Unit installieren, entweder
   `cp /home/claude/eaton/tools/ausfall-mitschnitt.service ~/.config/systemd/user/ausfall-mitschnitt.service && chmod 600 ~/.config/systemd/user/ausfall-mitschnitt.service`
   oder `tools/ausfall-dauerlauf.sh installieren` (schreibt die Unit, legt `~/.local/state/eaton-ausfall/dauerlauf/` mit 700 an, aktiviert, setzt Linger).
2. `systemctl --user daemon-reload`
3. `systemctl --user restart ausfall-mitschnitt.service`
4. Pruefen: `tools/ausfall-dauerlauf.sh status` (Tagesdatei `dauerlauf-<heute>.log` mit `### tagesbeginn` als erster Zeile), `df -h ~/.local/state` (die Platte war am 2026-11-01 voll).
5. Die alte Einzeldatei `~/.local/state/eaton-ausfall/ausfall-dauerlauf.log` (13 GB) wird vom neuen Werkzeug NICHT angefasst. Sie bleibt liegen; Packen oder Archivieren ist eine bewusste Handentscheidung des Anwenders (z.B. `nice -n 19 xz -6e -- <datei>` bei ausreichend Platz, vorher Platz pruefen).

## Self-Check: PASSED

- tools/ausfall-mitschnitt.sh, tools/ausfall-mitschnitt.service, tools/ausfall-dauerlauf.sh, tests/ausfall_mitschnitt_test.sh vorhanden.
- Commits a8ff490, 72edd73, 5e15448 vorhanden; `git rev-list --count 9c6347b..HEAD` = 3.
- Alle Pruefungen in `tests/ausfall_mitschnitt_test.sh` gruen; `git status` zeigt nur die Fremdpfade.
