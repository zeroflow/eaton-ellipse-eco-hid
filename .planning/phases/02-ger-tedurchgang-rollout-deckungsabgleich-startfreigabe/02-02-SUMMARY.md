---
phase: 02-ger-tedurchgang-rollout-deckungsabgleich-startfreigabe
plan: 02
subsystem: observability
tags: [bash, python3, systemd, curl, digest-auth, esphome, home-assistant]

requires:
  - phase: 02-ger-tedurchgang-rollout-deckungsabgleich-startfreigabe/02-01
    provides: additiver 0x22-Lesezweig, sensor:battery_charge_low_setting/_delta, vollstaendige Deckungstabelle
provides:
  - "tools/ausfall-mitschnitt.sh: Abbruchmarken tragen curl-Exitcode (D-15.1), Dauerlaufmodus MINUTEN=0 (D-15.3), Digest-Zugangsdaten ueber netrc statt Kommandozeile (T-02-03)"
  - "tools/ausfall-dauerlauf.sh: systemd-User-Unit-Waechter (installieren/starten/status/stoppen/deinstallieren), ueberlebt Sitzungsende und ist architektonisch neustartfest (Restart=always, Linger)"
  - "tools/entity-inventar.sh: beantwortet SOAK-02 (liefert jede Diagnose-Entity einen Wert?) mechanisch aus dem /events-Strom, Ausnahmen ausschliesslich aus tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv"
  - "zwei geraeteferne Tests (tests/ausfall_mitschnitt_test.sh, tests/entity_inventar_test.sh), beide nachweislich rot vor der Aenderung"
affects: [02-03, 02-04, 02-05, 02-06]

tech-stack:
  added: []
  patterns:
    - "Digest-Auth ueber curl --netrc-file (Rechte 600, Verzeichnis 700, EXIT-Trap) statt '-u nutzer:kennwort' -- Kennwort nie in curls eigener Prozessliste"
    - "Zaehlungen aus grep-Pipelines vermeiden: grep/grep -c/-v beenden sich bei 0 Treffern mit Exitcode 1; unter set -e/pipefail reisst das nachgeschaltete '|| echo 0' das Skript trotz korrektem Ergebnis ab. awk zaehlt in einem Durchgang und liefert immer Exitcode 0"
    - "loginctl enable-linger nur aufrufen, wenn Linger tatsaechlich noch fehlt (loginctl show-user -p Linger --value) -- ein Access-denied auf einen bereits erreichten Zielzustand darf ein set -e-Skript nicht abbrechen"
    - "RED-dann-GREEN als zwei getrennte Commits je Aufgabe (test(...): ... (rot) / feat(...): ...), Testerweiterung fuer Aufgabe 2 in derselben Testdatei wie Aufgabe 1"
    - "Tabellenparser wiederverwendet statt verdoppelt: tools/entity-inventar.sh importiert tests/hid_coverage.py:load_table() fuer die Deckungstabelle"

key-files:
  created:
    - tools/ausfall-dauerlauf.sh
    - tools/entity-inventar.sh
    - tests/ausfall_mitschnitt_test.sh
    - tests/entity_inventar_test.sh
  modified:
    - tools/ausfall-mitschnitt.sh
    - .gitignore

key-decisions:
  - "Digest-Zugangsdaten ueber curl --netrc-file statt '-u nutzer:kennwort' -- in tools/ausfall-mitschnitt.sh UND tools/entity-inventar.sh, obwohl das Bedrohungsregister T-02-03 nur die systemd-Unit nannte: die Unit selbst gab nie Zugangsdaten weiter, aber der von ihr gestartete curl-Prozess tat es 14 Tage lang. Empirisch am produktiven Geraet nachgewiesen (siehe Deviations)"
  - "SOAK-01 bleibt NICHT als abgeschlossen markiert: der Anforderungstext verlangt einen HA-Recorder-Beleg (D-13), den dieser Plan nicht anfasst. Was hier geliefert wird, ist der zweite Beobachtungskanal (D-14/D-15) -- ein Teil der vom Planer per Hand abgeleiteten Praedikate, nicht die vollstaendige Anforderung"
  - "entity-inventar.sh unterscheidet 'kein Wert' zuverlaessig, kann aber strukturell nicht zwischen einem echten Lesezyklus-Wert und einem zuletzt bekannten/Platzhalter-Wert unterscheiden -- die Prohibition aus 02-02-PLAN.md bleibt bewusst 'status: unresolved'"

patterns-established:
  - "Netrc-Datei in mktemp -d (700) mit Datei-Rechten 600, EXIT-Trap zum Aufraeumen -- Vorlage fuer jedes kuenftige Werkzeug, das Digest-Auth gegen das Geraet braucht"
  - "awk statt grep -c/-v fuer Zaehlungen in set -e-Skripten"

requirements-completed: []  # SOAK-01 bleibt offen -- der HA-Recorder-Beleg (D-13, woertlicher Anforderungstext) ist nicht Teil dieses Plans; siehe key-decisions

coverage:
  - id: D1
    description: "Abbruchmarken tragen den curl-Exitcode; --auswerten trennt planmaessige Sitzungsenden (curl_rc=28) von moeglichen Geraeteneustarts, Mitschnitte ohne curl_rc gelten als unbekannt (D-15.1) -- verifiziert gegen den echten Ernstfall-Mitschnitt vom 2026-08-25 (17 Marken, alle unbekannt, keine als Neustart)"
    requirement: SOAK-01
    verification:
      - kind: unit
        ref: "tests/ausfall_mitschnitt_test.sh#Pruefungen 1-4"
        status: pass
    human_judgment: false
  - id: D2
    description: "tools/ausfall-dauerlauf.sh installiert/startet/befragt/stoppt/deinstalliert einen systemd-User-Dienst, der ohne angemeldete Sitzung laeuft (Restart=always, Linger, D-15.3); Zugangsdaten erscheinen nicht in der Prozessliste (T-02-03)"
    requirement: SOAK-01
    verification:
      - kind: unit
        ref: "tests/ausfall_mitschnitt_test.sh#Pruefungen 5-7"
        status: pass
      - kind: manual_procedural
        ref: "Smoke-Test installieren->starten->status->stoppen->deinstallieren am echten systemd-User-Dienst, ps-Beleg fuer T-02-03 (siehe Deviations)"
        status: pass
    human_judgment: true
    rationale: "Ein echter Hostneustart wurde bewusst NICHT getestet (Guardrail verlangt einen kurzen Smoke-Test, kein produktionsnahes Reboot-Experiment). Das Ueberleben eines Neustarts ist architektonisch durch systemd+Linger sichergestellt (Linger war bereits aktiv, WantedBy=default.target+enable), aber nicht empirisch durch einen tatsaechlichen Reboot verifiziert."
  - id: D3
    description: "tools/entity-inventar.sh beantwortet SOAK-02 mechanisch: jede Entity mit Wert = ok, ohne Wert + Tabellenstatus 'ausgelassen' = SKIP mit Begruendung, sonst FAIL; Buttons uebersprungen, Rueckrichtung YAML->Strom per --ohne-vollstaendigkeit abschaltbar"
    requirement: SOAK-02
    verification:
      - kind: unit
        ref: "tests/entity_inventar_test.sh#Pruefungen 1-6"
        status: pass
    human_judgment: true
    rationale: "Die Prohibition aus 02-02-PLAN.md (verification: judgment, status: unresolved) bleibt absichtlich offen: das Werkzeug erkennt fehlende/NA/unknown-Werte zuverlaessig, kann aber nicht strukturell unterscheiden, ob ein vorhandener Wert aus einem echten Lesezyklus stammt oder ein zuletzt bekannter/Platzhalter-Wert ist. Fuer die zwei betroffenen NAN-initialisierten Felder dieser Phase (battery_charge_low_setting/_delta) faengt der 'nan'-Zustandscheck den bekannten Fall ab; der allgemeine Fall bleibt ein Nachweis, den nur ein Mensch am Gerät (Plan 02-04) schliessen kann."

duration: 50min
completed: 2026-08-26
status: complete
---

# Phase 2 Plan 2: Dauermitschnitt-Härtung und Entity-Inventar Summary

**`tools/ausfall-mitschnitt.sh` weist Sitzungsenden korrekt als planmäßig aus (D-15.1), ein neuer systemd-Dauerlauf-Wächter (`tools/ausfall-dauerlauf.sh`) überlebt Sitzungsabbruch und ist neustartfest (D-15.3), und `tools/entity-inventar.sh` beantwortet SOAK-02 mechanisch aus dem `/events`-Strom statt per Augenschein.**

## Performance

- **Duration:** ~50 min
- **Tasks:** 3
- **Files created:** 4 (`tools/ausfall-dauerlauf.sh`, `tools/entity-inventar.sh`, `tests/ausfall_mitschnitt_test.sh`, `tests/entity_inventar_test.sh`)
- **Files modified:** 2 (`tools/ausfall-mitschnitt.sh`, `.gitignore`)

## Accomplishments

- `tools/ausfall-mitschnitt.sh` schreibt `curl_rc=<n>` in jede Abbruchmarke; `--auswerten` klassifiziert `curl_rc=28` als planmäßiges Sitzungsende (nur gezählt, nicht einzeln aufgeführt), `7/18/52/56` als möglichen Geräteneustart, fehlende Angabe als `unbekannt (Mitschnitt vor D-15.1)`. Gegen den echten Ernstfall-Mitschnitt vom 2026-08-25 verifiziert: 17 Marken, alle `unbekannt`, keine fälschlich als Neustart ausgewiesen.
- `MINUTEN=0` hält die Mitschnittschleife ohne Zeitdeckel am Laufen (Vorarbeit für den 14-Tage-Dauerlauf).
- `tools/ausfall-dauerlauf.sh` installiert eine systemd-User-Unit (`Restart=always`, `RestartSec=10`, `MINUTEN=0`, `WantedBy=default.target`), aktiviert Linger nur wenn nötig, und bietet `starten`/`status`/`stoppen`/`deinstallieren`. Real installiert, gestartet, befragt, gestoppt und deinstalliert (Smoke-Test) — der Kanal trägt tatsächlich, `status` meldet Größe/Zeilen/letzte Zeile/mögliche Neustarts korrekt.
- `tools/entity-inventar.sh` sammelt live oder wertet ein Protokoll aus, mappt jede `platform: ups_hid`-Entity aus der YAML auf ihre Kennung im Strom, und meldet `ok`/`SKIP`/`FAIL` je Entity. Gegen die Fixture verifiziert: 47 `ok`, 1 begründetes `SKIP` (`sensor:ups_realpower_nominal`), 0 `FAIL`; ein Rotbeweis (künstlich auf `unknown` gesetzte Entity) wird korrekt als `FAIL` erkannt.
- Zwei echte Sicherheitslücken/Bugs während der Umsetzung gefunden und behoben (siehe Deviations): Zugangsdaten in curls eigener Prozessliste (T-02-03) und ein `set -e`/`pipefail`-Abbruch in `status` trotz korrektem Zählwert.

## Task Commits

Jede Aufgabe folgt Rot-dann-Grün als zwei Commits (Vorgabe der Launch-Instruktionen):

1. **Aufgabe 1: Abbruchmarken wahrheitsfähig machen und Dauerlaufmodus ergänzen**
   - `afaf9cb` — test(02-02): Test rot gegen unverändertes Skript (4 FAIL)
   - `f514bdd` — feat(02-02): curl_rc-Klassifizierung, MINUTEN=0 (4/4 grün)
2. **Aufgabe 2: Dauerlauf-Wächter**
   - `4b30470` — test(02-02): Testerweiterung rot gegen fehlendes `tools/ausfall-dauerlauf.sh` (Exitcode 2)
   - `c6eee66` — feat(02-02): `tools/ausfall-dauerlauf.sh`, netrc-Härtung (T-02-03), awk-Zählung (7/7 grün)
3. **Aufgabe 3: Entity-Inventar**
   - `f9b9376` — test(02-02): Test rot gegen fehlendes `tools/entity-inventar.sh` (Exitcode 2)
   - `81b8d64` — feat(02-02): `tools/entity-inventar.sh` (6/6 grün)

**Plan metadata:** *(nach diesem Dokument, siehe `<final_commit>`)*

## Files Created/Modified

- `tools/ausfall-mitschnitt.sh` — curl_rc in Abbruchmarken, klassifizierende `auswerten()`, `MINUTEN=0`, netrc statt `-u`
- `tools/ausfall-dauerlauf.sh` — systemd-User-Unit-Wächter (neu)
- `tools/entity-inventar.sh` — mechanisches Entity-Inventar gegen SOAK-02 (neu)
- `tests/ausfall_mitschnitt_test.sh` — 7 Prüfungen, geräte-/netzfern (neu)
- `tests/entity_inventar_test.sh` — 6 Prüfungen, geräte-/netzfern (neu)
- `.gitignore` — `ausfall-dauerlauf.log`-Muster ergänzt

## Decisions Made

- **Netrc statt `-u nutzer:kennwort`** in beiden Werkzeugen (nicht nur, wie im Bedrohungsregister T-02-03 formuliert, in der systemd-Unit): die Unit selbst gab nie Zugangsdaten weiter, aber der von ihr gestartete `curl`-Prozess tat es über die gesamte Laufzeit des Dauermitschnitts. Empirisch am produktiven Gerät nachgewiesen (siehe Deviations).
- **`awk` statt einer `grep`-Pipeline** für die Zählung der Abbruchmarken in `status()`: `grep -c`/`grep -v` beenden sich bei null Treffern mit Exitcode 1; unter `pipefail` bestimmt der am weitesten rechts stehende *fehlgeschlagene* Schritt den Pipeline-Exitcode, nicht der zuletzt AUSGEFÜHRTE — ein nachgeschaltetes `wc -l`, das selbst immer 0 liefert, ändert daran nichts. Unter `set -e` riss das die Skriptausführung ab, obwohl der Zählwert im Ausgabepuffer bereits korrekt stand.
- **`loginctl enable-linger` nur bei Bedarf aufrufen**: ein `Access denied` auf einen bereits erreichten Zielzustand (Linger war schon `yes`) hätte das Skript sonst unter `set -e` abgebrochen, obwohl nichts zu tun war.
- **SOAK-01 nicht als abgeschlossen markiert** — siehe `requirements-completed`.

## Deviations from Plan

### Auto-fixed Issues

**1. [Rule 2 - Missing Critical/Security] Zugangsdaten aus `secrets.yaml` standen im Klartext in curls eigener Prozessliste**
- **Found during:** Aufgabe 2, beim ersten echten Smoke-Test des Dauerlauf-Wächters
- **Issue:** `tools/ausfall-mitschnitt.sh` baute `zugang=(--digest -u "${nutzer}:${kennwort}")` — dieses Argument ist über `ps(1)`/`/proc/<pid>/cmdline` für jeden lokalen Benutzer lesbar. Bei einem einmaligen, manuellen Lauf ist das Fenster kurz; beim 14-Tage-Dauerlauf (D-14) steht der `curl`-Prozess mit dem Kennwort im Klartext praktisch dauerhaft in der Prozessliste. Das Bedrohungsregister T-02-03 hatte nur die systemd-Unit selbst betrachtet (die korrekt keine Zugangsdaten übergibt) und den davon gestarteten `curl`-Kindprozess übersehen.
- **Fix:** `tools/ausfall-mitschnitt.sh` (im Rahmen von Aufgabe 2, obwohl die Datei dort nicht in `<files>` stand) und `tools/entity-inventar.sh` (Aufgabe 3, von Anfang an) bauen jetzt ein `--netrc-file` in einem `mktemp -d` (Rechte 700), die Datei selbst mit Rechten 600, `EXIT`-Trap zum Aufräumen. `curl` erhält `--digest --netrc-file <pfad>` statt des Kennworts direkt.
- **Files modified:** `tools/ausfall-mitschnitt.sh`, `tools/entity-inventar.sh`
- **Verification:** Am produktiven Gerät empirisch nachgewiesen — während der Dauermitschnitt lief:
  ```
  $ ps -eo pid,ppid,args | grep -E 'ausfall-mitschnitt|curl.*events'
   206636     199 bash /home/claude/eaton/tools/ausfall-mitschnitt.sh /home/claude/.local/state/eaton-ausfall/ausfall-dauerlauf.log
   206658  206636 curl -s -N --connect-timeout 3 --max-time 300 --digest --netrc-file /tmp/tmp.Qya9oUntdq/netrc http://eaton-ellipse-eco/events
  ```
  Zusätzlich per `/proc/<pid>/cmdline` (kernel-seitig, nicht nur `ps`-Formatierung) gegen den tatsächlichen `web_password`-Wert aus `secrets.yaml` geprüft — kein Treffer in einem der drei laufenden Prozesse. Die automatisierten Tests prüfen dieselbe Eigenschaft für die Unit-Datei (`tests/ausfall_mitschnitt_test.sh` Prüfung 7).
- **Committed in:** `c6eee66` (Aufgabe-2-Commit; die Änderung an `tools/ausfall-mitschnitt.sh` ist Teil dieses Commits, nicht des Aufgabe-1-Commits — die dortige `git diff --stat`-Abnahme galt zum Zeitpunkt jenes Commits und bleibt gültig)

**2. [Rule 1 - Bug] `status()` brach unter `set -e`/`pipefail` trotz korrekt berechnetem Zählwert ab**
- **Found during:** Aufgabe 2, Smoke-Test von `tools/ausfall-dauerlauf.sh status` gegen den echten laufenden Dienst
- **Issue:** `neustarts="$(grep '^### abgerissen' "$PROTOKOLL" | grep -vc 'curl_rc=28' || echo 0)"` — `grep -c`/`-v` beenden sich mit Exitcode 1, wenn die Trefferzahl 0 ist. Zu Beginn eines Dauerlaufs (noch keine abgeschlossene Sitzung) traf das zu; unter `pipefail` ist der Pipeline-Exitcode dann der des am weitesten rechts stehenden *fehlgeschlagenen* Gliedes, nicht der des zuletzt ausgeführten — ein nachgeschaltetes `wc -l` (das immer 0 zurückgibt) änderte daran nichts. Unter `set -e` beendete sich das gesamte Skript sofort nach der Zuweisung, ohne die restlichen `status`-Zeilen auszugeben.
- **Fix:** Zählung über einen einzigen `awk`-Durchgang (`awk '/^### abgerissen/ && $0 !~ /curl_rc=28/ { n++ } END { print n + 0 }'`), der immer Exitcode 0 liefert.
- **Files modified:** `tools/ausfall-dauerlauf.sh`
- **Verification:** `status` gegen den echten laufenden Dienst mehrfach aufgerufen (auch mit null Abbruchmarken), Ausgabe vollständig und Exitcode korrekt.
- **Committed in:** `c6eee66`

---

**Total deviations:** 2 auto-fixed (1 Sicherheit, 1 Bug)
**Impact on plan:** Beide Fixes waren für die Betriebsfestigkeit des 14-Tage-Dauerlaufs zwingend notwendig — kein Scope-Creep, beide direkt aus dem echten Smoke-Test hervorgegangen, den der Host-Guardrail ausdrücklich verlangt.

## Issues Encountered

- Ein Ad-hoc-Bug im eigenen Testskript (`tests/entity_inventar_test.sh`, Prüfung 5): das Kunst-Fixture-Skript mutierte die ERSTE Fundstelle des Zielzustands statt der LETZTEN — `tools/entity-inventar.sh` hält aber den *letzten* gesehenen Zustand je Kennung fest, sodass eine spätere unveränderte Zeile die künstliche Änderung wieder überschrieb. Kein Werkzeugfehler, sondern ein Testkonstruktionsfehler; korrigiert, bevor der Test committet wurde.

## Threat Flags

| Flag | File | Description |
|------|------|--------------|
| threat_flag: local-file-credential-exposure | tools/ausfall-mitschnitt.sh, tools/entity-inventar.sh | Die netrc-Datei liegt mit Klartext-Kennwort in `mktemp -d` (Rechte 700, Datei 600). Sie mindert das ps(1)-Leck aus T-02-03, verschiebt das Restrisiko aber auf Dateisystemzugriff während der Laufzeit — derselbe Bedrohungsrahmen wie `secrets.yaml` selbst, das bereits mit vergleichbaren Rechten im Repo-Arbeitsbaum liegt. Nicht im ursprünglichen Bedrohungsregister des Plans erfasst, da dieses nur die systemd-Unit betrachtete. |

## Host State Changes (vollständig zurückgebaut)

Für den Smoke-Test wurden folgende Host-Artefakte außerhalb des Repos erzeugt und **alle wieder entfernt**:

- `~/.config/systemd/user/ausfall-mitschnitt.service` — installiert, aktiviert, gestartet, gestoppt, deinstalliert (`systemctl --user list-unit-files | grep ausfall` meldet danach nichts)
- `~/.local/state/eaton-ausfall/ausfall-dauerlauf.log` — vom Dauermitschnitt während des Smoke-Tests geschrieben (~405 KB, ~9.250 Zeilen); nach dem Test manuell gelöscht (`tools/ausfall-dauerlauf.sh deinstallieren` lässt das Protokoll bewusst stehen — ein Beweisstück wird nicht automatisch gelöscht — daher der manuelle Zusatzschritt)
- `Linger` für den Benutzer `claude` war bereits vor diesem Plan `yes` gesetzt und wurde **nicht verändert** (das Skript erkennt den bereits erreichten Zustand und überspringt den `loginctl`-Aufruf)
- Kein `.planning/`- oder Repo-Artefakt betroffen; `git status --porcelain` blieb während und nach jedem Testlauf frei von unerwarteten Dateien (einzige verbliebene Modifikation: das vorbestehende, plan-fremde `.planning/config.json`)

Der 14-Tage-Dauerlauf selbst wurde **nicht** scharf gestellt — das ist Plan 02-04/02-06s Aufgabe mit dem Anwender anwesend (D-14, siehe Host-Guardrail).

## User Setup Required

None - keine externe Dienstkonfiguration nötig. Der Dauerlauf-Wächter braucht beim echten Einsatz lediglich `tools/ausfall-dauerlauf.sh installieren && tools/ausfall-dauerlauf.sh starten` auf der Hostkiste.

## Next Phase Readiness

- Der zweite Beobachtungskanal (D-14/D-15) ist betriebsfest: `tools/ausfall-dauerlauf.sh installieren && starten` kann den 14-Tage-Dauerlauf jederzeit scharf stellen, sobald Tag 0 ausgerufen wird (Plan 02-04/02-06).
- `tools/entity-inventar.sh` steht für den Gerätedurchgang (Plan 02-04) bereit, um SOAK-02 live gegen das echte Gerät zu prüfen, statt nur gegen die Fixture.
- **Offen für 02-03:** der HA-Recorder-Beleg (D-13, SOAK-01 wörtlich) ist nicht Teil dieses Plans.
- **Offen für 02-04:** ob Report `0x22` tatsächlich antwortet, entscheidet erst der Gerätedurchgang — `sensor:battery_charge_low_setting`/`_delta` haben bis dahin legitim keinen Wert (siehe D3-Rationale oben).

---
*Phase: 02-ger-tedurchgang-rollout-deckungsabgleich-startfreigabe*
*Completed: 2026-08-26*

## Self-Check: PASSED

All claimed files exist on disk (`tools/ausfall-dauerlauf.sh`, `tools/entity-inventar.sh`,
`tests/ausfall_mitschnitt_test.sh`, `tests/entity_inventar_test.sh`, `tools/ausfall-mitschnitt.sh`,
`.gitignore`, this SUMMARY.md) and all six claimed commit hashes
(`afaf9cb`, `f514bdd`, `4b30470`, `c6eee66`, `f9b9376`, `81b8d64`) are present in git history.
