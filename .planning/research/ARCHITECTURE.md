# Architecture Research

**Domain:** Long-run-stable ESP32-S3 USB-Host-HID-Bridge (Eaton-USV → NUT-Server) als ESPHome External Components
**Researched:** 2026-08-23
**Confidence:** HIGH für Erholungsleiter und Zwei-Repo-Workflow (aus dem tatsächlichen Code- und Git-Zustand abgeleitet, nicht aus generischer Doku); MEDIUM für die Agenten-Werkzeugkiste (Struktur ist im Code bereits weitgehend vorgezeichnet, die Methodendoku selbst existiert noch nicht)

Dieses Dokument baut auf `.planning/codebase/ARCHITECTURE.md` auf und wiederholt dessen Bestand nicht. Es beschreibt ausschließlich, wie die drei Zielfähigkeiten dieses Meilensteins **an den bestehenden Grenzen andocken** — jede Aussage unten ist am tatsächlichen Stand von `esphome-components/components/ups_hid/` und der beiden Git-Repos verifiziert (Stand 2026-08-23, `fix/hid-robustheit` bei `90e972b`, 58 Commits vor `origin/main`).

## Standard Architecture

### System Overview — wo die drei Fähigkeiten andocken

```
┌───────────────────────────────────────────────────────────────────────────────────┐
│  Eltern-Repo (dieses Repo)                                                          │
│  eaton-ellipse-eco.yaml  ─external_components(type: local, KEIN Git-Ref)──┐         │
│  tools/  tests/  docs/  .planning/                                        │         │
└─────────────────────────────────────────────────────────────────────────┼─────────┘
                                                                            │ Checkout
                                                                            ▼
┌───────────────────────────────────────────────────────────────────────────────────┐
│  Kind-Repo esphome-components/ (gitignored, 4 Remotes)                              │
│                                                                                       │
│  origin=bullshit  zeroflow  mikn  mundschenk        ← Fähigkeit 2 (Zwei-Repo)       │
│      │                                                                               │
│      main (== origin/main)                                                          │
│      │                                                                               │
│      ├── pr-31 (1 Commit, KEIN Vorfahr v. fix/hid-robustheit) ── Vorbild-Muster      │
│      │                                                                               │
│      └── fix/platform-guards-and-socket-namespace (36 Commits, Vorfahr!)            │
│              │  mischt: Build-Fixes + Eaton-Protokoll + lose Bugfixes               │
│              │  → HIER müssen zwei saubere upstream/*-Zweige herausgezogen werden    │
│              ▼                                                                       │
│          fix/hid-robustheit (60 Commits, "Alles"-Zweig, wird produktiv geflasht)     │
│              │                                                                       │
│              ▼                                                                       │
│  ┌─────────────────────────────────────────────────────────────────────┐            │
│  │ ups_hid.cpp/.h — RecoveryStage-Zustandsmaschine (Loop-Task)         │  ← Fähigkeit 1
│  │   NONE → REDETECT_PROTOCOL(1) → REOPEN_DEVICE(2) → [PORT_POWER(3)] → REBOOT(4)   │
│  │                                    ^^^^^^^^^^^^^^^^^^^^^^^^                       │
│  │                          heute: EIN Schalter (usb_recovery_) sperrt beide zugleich │
│  │                          Ziel: Stufe 4 unabhängig von der toten Stufe 3 erreichbar │
│  └──────────────────────┬──────────────────────────────────────────────┘            │
│                          │ Flags/Atomics (nie blockierend)                          │
│         ┌────────────────┼────────────────┐                                         │
│         ▼                ▼                ▼                                         │
│  usb_lib_task      usb_client_task    HA-Diagnose-Entities                          │
│  (Stufe 3, tot     (Stufe 2, lebt)    (usb_state, last_recovery,                    │
│   auf dieser HW)                       usb_recovery_cycles/_reboots/_given_up)      │
└───────────────────────────────────────────────────────────────────────────────────┘

┌───────────────────────────────────────────────────────────────────────────────────┐
│  Agenten-Werkzeugkiste                                                    ← Fähigkeit 3
│  tools/collect-hid-rdesc.sh   tools/parse-hid-rdesc.py   tests/hid_coverage.py      │
│  (heute schon generisch über CLI-Args, defaulten aber still auf Eaton)             │
│         │ erzeugt/prüft                                                             │
│         ▼                                                                           │
│  tests/fixtures/<device>.rdesc.hex + hid-coverage-<device>.tsv   ← geräte-spezifisch │
│         │ Zeilen mit Status "offen" zeigen auf                                      │
│         ▼                                                                           │
│  ups_hid/protocol_factory.{h,cpp}  ←  Erweiterungspunkt für protocol_<device>.cpp    │
│  (REGISTER_UPS_PROTOCOL_FOR_VENDOR / REGISTER_UPS_FALLBACK_PROTOCOL)                │
└───────────────────────────────────────────────────────────────────────────────────┘
```

### Component Responsibilities (Delta zur bestehenden Kartierung)

| Component | Verantwortung heute | Was dieser Meilenstein anfasst |
|-----------|----------------------|----------------------------------|
| `RecoveryStage`-Enum + `RECOVERY_POLICY` (`ups_hid.h`) | 5-stufige Eskalation, Index == Stufennummer | Nicht die Stufenliste selbst — die Erreichbarkeit von Stufe 4 |
| `usb_recovery_` (`ups_hid.h:268`, YAML-Option `usb_recovery`) | Ein Bool, gated Stufe 3 **und** 4 gemeinsam (`ups_hid.cpp:625`, `:922`, Kommentar „Derselbe Schalter wie Stufe 3, und das ist keine Bequemlichkeit") | Entkoppeln: Stufe 4 muss unabhängig von der (M1-widerlegten) Stufe 3 scharf stellbar sein |
| `maybe_start_reboot()` (`ups_hid.cpp:918`) | 4 Ausloeser, davon 3 (`by_stage3`, `by_stuck`, `by_stage3_done`) nur über einen tatsächlichen Stufe-3-Anlauf erreichbar, der auf dieser Hardware nie stattfindet | Braucht einen eigenständigen Ausloeser aus Stufe 2 heraus, analog zu `maybe_start_port_power_cycle()`s `by_stage2` |
| `RebootBudget` im NVS, LB-Sperre, dreifache Beweissicherung (`ups_hid.cpp:918-1116`) | Bereits vollständig implementiert: Ratenbegrenzung (2/Ausfall, 3/24h, 10 min Abstand), Sperre bei frischem LB, Log+NVS+Entity vor `App.safe_reboot()` | Unverändert — dies ist die konventionelle Sicherheitsmaschinerie, sie fehlt nicht, sie ist nur unerreichbar |
| `usb_lib_task` / `usb_client_task` (`transport_esp32.cpp:1686`, `:1783`) | Ausführende Tasks, reine Auftragsannahme über Flags, keine Entscheidungslogik | Struktur bleibt — Stufe-3-Code darin bleibt stehen, aber dauerhaft unerreichbar über den Schalter |
| `esphome-components/` (Kind-Repo, 4 Remotes) | Trägt `ups_hid`, `nut_server`, `ups_status_led`; `origin=bullshit` ist das PR-Ziel | Zwei saubere PR-Zweige aus `fix/platform-guards-and-socket-namespace` herausziehen, `fix/hid-robustheit` bleibt der konsumierte „Alles"-Zweig |
| `tools/`, `tests/hid_coverage.py`, `tests/fixtures/` | Deskriptor-Erhebung + Parser + Deckungsprüfer, bereits über CLI-Args parametrisiert (`--root`, `--table`, `VID:PID`), defaulten aber auf Eaton | Defaults explizit machen, Methodendoku als Bindeglied darüberlegen |
| `ups_hid/protocol_factory.{h,cpp}` | Selbstregistrierende Protokoll-Auswahl über Vendor-ID | Der Ort, an dem eine neue USV (APC) andockt — kein Neubau nötig |

## Fähigkeit 1: Erholungsleiter — die Lücke, wo Stufe 3 fehlt

### Befund (belegt, nicht vermutet)

`docs/hid-robustheit.md` empfahl ursprünglich einen einzigen Schalter für Stufe 3 und 4, mit der ausdrücklichen Begründung „Ein Gerät, auf dem der Port-Zyklus noch nicht gemessen ist (M1 bis M3), soll sich auch nicht von selbst neu starten." Das war vor der Messung sinnvoll vorsichtig. Nach M1 (VBUS bleibt konstant 4,8 V, Root-Port nicht schaltbar — `PROJECT.md`, Constraints) ist diese Kopplung aber zur **strukturellen Sackgasse** geworden: Stufe 3 kann auf dieser Hardware nie erfolgreich sein, der Schalter bleibt also für immer aus, und weil derselbe Schalter Stufe 4 sperrt, ist der Geräteneustart — die einzige Stufe, die tatsächlich jeden ESP32-seitigen Softwarezustand abdeckt — heute in der produktiven Konfiguration **unerreichbar**, obwohl ihr gesamter Code (Ratenbudget im NVS, LB-Sperre, Beweissicherung) bereits fertig implementiert ist.

Zusätzlich sind drei der vier Ausloeser von `maybe_start_reboot()` an einen tatsächlichen Anlauf von Stufe 3 gekoppelt:

- `by_stage3` — wird ausschließlich in `poll_port_power_cycle()`s `REBOOT_REQUIRED`-Zweig gesetzt; dieser Zweig läuft nie an, weil Stufe 3 nie startet.
- `by_stuck` — prüft `port_power_result() == PENDING`; bleibt für immer `IDLE`, da nie ein Auftrag erteilt wird.
- `by_stage3_done` — prüft `recovery_[3].attempts >= max_attempts`; `attempts` bleibt für immer 0.

Übrig bleibt genau **ein** unabhängig erreichbarer Ausloeser: `by_age` (30 min ohne erfolgreichen Read). Das ist strukturell dasselbe Problem, das die Stufe-3-Eskalation selbst schon einmal hatte und über einen `by_stage2`-Ausloeser gelöst wurde (`maybe_start_port_power_cycle()`, `ups_hid.cpp:~660`): eine Eskalationsleiter, deren nächste Stufe nur über eine feste Zeitspanne erreichbar ist und nicht über das Scheitern der Vorstufe, reagiert auf einen hängenden `usb_client_task` (Stufe 2 dauerhaft `PENDING`, siehe `by_stuck`-Muster) erst nach der vollen Frist statt sofort nach Erschöpfung.

### Wie so etwas konventionell strukturiert wird — angewandt auf diesen Fall

Eskalierende Recovery-State-Machines über ESP-IDF-Task-Grenzen hinweg (usb_lib_task / usb_client_task / Anwendungs-Loop-Task) folgen durchgängig demselben Muster, das dieser Code an den Stufen 0–2 bereits korrekt umsetzt und das für die Lücke fortgesetzt werden sollte:

1. **Entscheidung immer in genau einem Task.** Hier: dem ESPHome-Loop-Task, innerhalb von `update()` → `evaluate_recovery()`. `usb_lib_task` und `usb_client_task` bekommen nie eine Frage gestellt („soll ich jetzt eskalieren?"), sondern ausschließlich einen Auftrag („tu X, melde das Ergebnis"). Grund: beide Tasks müssen für die interne Buchführung des USB-Host-Stacks selbst reaktionsfähig bleiben (`usb_host_lib_handle_events()`, `usb_host_client_handle_events()`); Geschäftslogik darin zu verankern würde sie potenziell auf denselben Wegen blockieren, die die Eskalation gerade beheben soll.
2. **Zustand quert Task-Grenzen ausschließlich über Flags/Atomics, nie über blockierende Aufrufe.** Belegt an `recovery_stage_`, `reopen_blocked_inflight_`, `reboot_requested_`, den `device_mutex_`-geschützten Handle-Kopien und den `loop_budget_`-Plätzen. Jeder USB-Transfer vom Loop-Task aus ist durch das Zeitbudget-System gegen den 5-s-Watchdog abgesichert — das ist die vorhandene Antwort auf „wie poll-blockierende USB-Operationen vermeiden", dokumentiert als Anti-Pattern in der bestehenden Architektur-Karte.
3. **Publizieren nach außen passiert ausschließlich vom entscheidenden Task aus, auf jedem Zweig, auch dem, der zum Neustart führt.** `publish_usb_state()`, `publish_diagnostics()`, `publish_recovery_state()` laufen in `maybe_start_reboot()` **vor** `App.safe_reboot()` — das ist exakt die geforderte Reihenfolge „Grund veröffentlichen, bevor neu gestartet wird", und sie ist bereits umgesetzt, nicht offen.
4. **Rate-Limiting und Sicherheitssperren gehören in die tiefste erreichbare Stufe, nicht in die Eskalationslogik darüber.** `RebootBudget` (2 automatische Neustarts je Ausfall, 3 je 24 h, 10 min Mindestabstand, im NVS über einen Neustart hinweg gültig) und die LB-Sperre (`ups_data_fresh() && is_low_battery()`) sind bereits an der richtigen Stelle — direkt vor der eigentlichen Ausführung in `maybe_start_reboot()`, nicht in `evaluate_recovery()`.

### Was strukturell fehlt (das eigentliche Ziel dieser Fähigkeit)

- **Der Schalter muss entkoppelt werden.** Ein Bool für Stufe 4, unabhängig von Stufe 3. Da Stufe 3 auf dieser Hardware laut Messung nie wirken kann, ist die robustere Variante nicht ein zweiter YAML-Schalter (der versehentlich beide gemeinsam auf `true` gesetzt werden könnte), sondern: Stufe 3 bleibt Code (wertvoll für eine künftige Platine mit schaltbarem VBUS), aber ihre Ausführung wird durch etwas entkoppelt, das nicht dieselbe Laufzeit-Variable ist wie Stufe 4s Freigabe — z. B. ein eigener Compile-Time- oder Board-Capability-Schalter für Stufe 3, während `usb_recovery` (oder ein neuer, klar benannter Name) ausschließlich Stufe 4 meint. Die Umbenennung ist wichtig für die HA-Seite: `dump_config()` sagt heute wörtlich „USB Recovery (Stufen 3 und 4)" — dieser Text wird nach der Entkopplung falsch und muss mitgehen.
- **Ein `by_stage2_exhausted`-Ausloeser für Stufe 4**, analog zum bestehenden `by_stage2`-Muster in `maybe_start_port_power_cycle()`: `recovery_[REOPEN_DEVICE].attempts >= RECOVERY_POLICY[REOPEN_DEVICE].max_attempts`. Ohne ihn eskaliert die Leiter praktisch nur noch über die feste 30-Minuten-Frist, egal wie klar Stufe 2 vorher schon aufgegeben hat.
- **Alles unterhalb dieser beiden Punkte bleibt wie es ist.** Das ist der wichtigste Befund für die Roadmap: dies ist kein Neubau einer Sicherheitsmaschinerie, sondern das Freischalten einer bereits fertigen.

## Fähigkeit 2: Zwei-Repo-Workflow — Zweig-Topologie für saubere Upstream-PRs

### Ist-Zustand (aus dem Repo, nicht angenommen)

```
origin/main (bullshit/esphome-components, Upstream-Ziel)
    │
    ├── pr-31 ─── 1 Commit ─── kein Vorfahr von fix/hid-robustheit  ← bereits das Vorbild-Muster
    │
    └── fix/platform-guards-and-socket-namespace ─── 36 Commits ─── IST Vorfahr von fix/hid-robustheit
              (mischt: Plattform-Guards, Namensraumkollision NUT-Server, entfernte Entity-Setter,
               Eaton/MGE-Protokoll Vendor 0x0463, UND mehrere unabhängige Bugfixes — z. B.
               "on_battery kann jetzt true werden", "low-battery-flag nicht in charge_low schreiben")
                    │
                    └── fix/hid-robustheit ─── weitere 22 Commits (60 gesamt) ─── produktiv geflasht
```

Drei Dinge folgen direkt daraus:

1. **Der Kandidat für die Build-Fixes-PR und der Kandidat für die Eaton-Protokoll-PR liegen heute im selben 36-Commit-Zweig verwoben**, nicht schon getrennt. `fix/platform-guards-and-socket-namespace` ist eine *Integrationsbasis*, keine PR-Quelle — sie so einzureichen würde genau die unlesbare Sammel-PR erzeugen, die `PROJECT.md` ausdrücklich vermeiden will („eigen, für sich lesbarer PR").
2. **`pr-31` zeigt das Zielmuster bereits vor:** ein einzelner, thematisch geschlossener Commit, direkt Kind von `origin/main`, kein Vorfahr/Nachfahr von `fix/hid-robustheit`. Die beiden neuen PR-Zweige sollten genauso geschnitten werden — nicht als Rebase von `fix/platform-guards-and-socket-namespace`, sondern als frische, schmale Zweige direkt auf `origin/main`, befüllt per `git cherry-pick` (oder `git rebase -i --onto origin/main`) nur mit den zusammengehörigen Commits, in Originalreihenfolge, alles Fremde weggelassen.
3. **Es gibt keine Versionsverankerung zwischen den Repos.** `external_components: source: {type: local, path: esphome-components/components}` in `eaton-ellipse-eco.yaml` pinnt keinen Git-Ref — welcher Commit des Kind-Repos eine gegebene Firmware erzeugt hat, hängt ausschließlich vom Arbeitsverzeichnis-Stand beim Bauen ab. `upload.sh` fingerprinted nur `build_time_str` gegen das Boot-Banner, nicht die Komponenten-SHA. Das ist für den reinen Rollback-Nachweis ausreichend, aber für „welcher Commit von `fix/hid-robustheit` lief während des 14-Tage-Dauerbetriebs" gibt es aktuell keine automatische Spur — nur die manuelle Disziplin, es aufzuschreiben.

### Empfohlene Topologie

- **`main`/`origin/main` bleibt reine Spiegelung des Upstreams**, nie eigene Commits.
- **`fix/platform-guards-and-socket-namespace` bleibt Integrationsbasis**, wird aber selbst nie als PR eingereicht.
- **Zwei neue, schmale Zweige direkt von `origin/main`:**
  - `upstream/build-fixes` — Plattform-Guards, NUT-Server-Namensraumkollision, entfernte Entity-Setter. Nach dem Cherry-Pick eigenständig bauen lassen (`./build.sh config` bzw. `esphome config`), bevor der PR aufgemacht wird — eine sauber aussehende, aber nicht kompilierende Historie ist schlimmer als keine.
  - `upstream/eaton-protocol` — Vendor `0x0463`. Baut vermutlich auf `upstream/build-fixes` auf (falls das Protokoll ohne die Guards nicht kompiliert) oder direkt auf `main`, falls unabhängig — das entscheidet der erste Kompilierversuch, nicht Annahme.
- **`fix/hid-robustheit` bleibt der einzige tatsächlich konsumierte „Alles"-Zweig** unter `esphome-components/` im produktiven Checkout. Er wird **nicht** vor oder während des 14-Tage-Dauerbetriebs auf die neuen PR-Zweige rebased — ein Rebase des Zweigs, von dem das Produktivgerät abhängt, mitten in der Beobachtungsphase wäre genau das Risiko, das dieser Meilenstein zu vermeiden versucht. Ein Rebase auf einen aktualisierten `origin/main` (nach Merge oder endgültiger Ablehnung der PRs) ist erst zwischen zwei Beobachtungsfenstern sinnvoll, nicht währenddessen.
- **PR-Abgleich gegen bestehende offene Upstream-PRs** (Constraint aus `PROJECT.md`) gehört als Prüfschritt vor dem Öffnen jedes neuen PR-Zweigs, nicht danach — `gh pr list --repo bullshit/esphome-components` vor dem Cherry-Pick prüfen, nicht erst beim Einreichen.
- **Provenienz nachrüsten:** Da `type: local` keinen Ref pinnt, sollte die Commit-SHA von `esphome-components/` an derselben Stelle mitgeschrieben werden, die heute schon `build_time_str` für den Rollback-Nachweis trägt (oder in `dump_config()`), damit ein künftiger Rebase von `fix/hid-robustheit` rückverfolgbar bleibt, welcher Stand während des Dauerbetriebs tatsächlich lief.

## Fähigkeit 3: Agenten-Werkzeugkiste — Grenze zwischen generisch und geräte-spezifisch

### Ist-Zustand: die Grenze existiert bereits größtenteils, sie ist nur nicht explizit gezogen

| Datei | Heute generisch? | Kopplung an Eaton |
|-------|-------------------|--------------------|
| `tools/collect-hid-rdesc.sh` | Ja — nimmt `VID:PID` und Zielpfad als Argumente | Nur der Default (`0463:ffff`, `tests/fixtures/eaton-ellipse-eco.rdesc.hex`) |
| `tools/parse-hid-rdesc.py` | Ja — arbeitet gegen die USB-HID-PDC-1.0-Standardtabellen (Power Device Page `0x84`, Battery System Page `0x85`), nicht gegen Eaton-Reports | Keine — die Tabellen sind spezifiziert, nicht erraten |
| `tests/hid_coverage.py` | Ja — `--root` und `--table` sind Argumente, nicht fest verdrahtet | Nur die Defaults zeigen auf Eaton |
| `tests/fixtures/eaton-ellipse-eco.rdesc.hex`, `hid-coverage-eaton-ellipse-eco.tsv` | Nein, und soll es auch nicht sein | Vollständig geräte-spezifische Daten |
| `ups_hid/protocol_factory.{h,cpp}` | Ja — Selbstregistrierung über `REGISTER_UPS_PROTOCOL_FOR_VENDOR`/`REGISTER_UPS_FALLBACK_PROTOCOL`, trägt heute schon vier Protokolle (Eaton, APC, CyberPower, Generic) | Erweiterungspunkt, keine Anpassung nötig |
| `docs/hid-robustheit.md` Abschnitte 1–2 (Fehlerarten: hängender EP0-Transfer, `DEV_GONE` ohne Wiederanlauf) | Ja — das ist ESP-IDF-USB-Host-generisches Wissen | Keine |
| `docs/hid-robustheit.md` Abschnitt 8 (M1–M4) | Nein — das *Verfahren* ist generisch, das *Ergebnis von M1* (VBUS bleibt bei 4,8 V) ist eine Waveshare-ESP32-S3-ETH-spezifische Messung | Muss bei der Verallgemeinerung explizit als „Verfahren wiederholen, Ergebnis nicht annehmen" markiert werden |

Die eine echte Lücke: **die Coverage-Tabelle prüft bereits generisch gegen dieselben Entity-Tabellen** (`sensor.py`/`binary_sensor.py`/`text_sensor.py`/`number.py` von `ups_hid`), weil alle vier Protokolle in dieselbe `UpsCompositeData`-Struktur schreiben (siehe bestehende Architektur-Karte, Abschnitt „UpsData (UpsCompositeData)"). Ein neues Gerät (APC) braucht also **kein** neues Entity-Mapping, nur eine neue Fixture und — falls `GenericHidProtocol` nicht ausreicht — eine neue `protocol_apc.cpp`. Das ist bereits ein APC-Protokoll-Skelett im Baum (`protocol_apc.h/.cpp`); ob es für das konkrete Gerät des Freundes ausreicht, entscheidet erst der Deckungsabgleich am echten Deskriptor.

### Empfohlene Struktur

```
tools/                              # generisch, keine Eaton-Annahmen im Code (Defaults ja, Zwang nein)
├── collect-hid-rdesc.sh            # unverändert brauchbar; ggf. Default entfernen, --out erzwingen
├── parse-hid-rdesc.py              # unverändert brauchbar; ggf. Default entfernen, --out erzwingen
tests/
├── hid_coverage.py                 # unverändert brauchbar; --root/--table bleiben Pflichtargumente
├── fixtures/
│   ├── eaton-ellipse-eco.rdesc.hex + hid-coverage-eaton-ellipse-eco.tsv     # Eaton-Instanz
│   └── <neues-geraet>.rdesc.hex + hid-coverage-<neues-geraet>.tsv          # nächste Instanz, gleiche Werkzeuge
docs/
├── methodendoku (neu)              # Agenten-Runbook: Werkzeugreihenfolge, Abbruchkriterien, "fertig"-Definition
│                                    # verweist auf, statt dupliziert: docs/hid-robustheit.md §1-2 (generisch),
│                                    # §8 als wiederholbare Checkliste (Ergebnis NICHT übernehmen)
esphome-components/components/ups_hid/
└── protocol_<neues-geraet>.{h,cpp} # nur falls GenericHidProtocol im Deckungsabgleich durchfällt
```

Die Methodendoku ist damit kein neues Werkzeug, sondern die **Verklammerung** der drei bestehenden generischen Werkzeuge zu einer Reihenfolge mit Abbruchkriterien — genau das, was `PROJECT.md` als Zielleser-Anforderung nennt („Reihenfolge, Werkzeuge, Fallstricke, Abbruchkriterien", kein „Klick-Rezept").

## Data Flow

### Erholungsleiter (Fähigkeit 1)

```
update() [Loop-Task, alle 10s]
   → evaluate_recovery() [Loop-Task]
       → recovery_stage_ == NONE?
           → maybe_start_redetect()   [Stufe 1, Loop-Task, in Scheiben]
           → maybe_start_reopen()     [Stufe 2, setzt Auftragsflagge, usb_client_task führt aus]
           → maybe_start_port_power_cycle()  [Stufe 3, HEUTE: usb_recovery_ dauerhaft false → nie erreicht]
           → maybe_start_reboot()     [Stufe 4, HEUTE: derselbe Schalter → nie erreicht;
                                        ZIEL: eigener Schalter + eigener by_stage2_exhausted-Ausloeser]
   → publish_usb_state() / publish_diagnostics() / publish_recovery_state()  [jeder Zweig, auch vor Reboot]
   → [Stufe 4 bei Auslösung] App.safe_reboot()
```

Richtung: ausschließlich Loop-Task → ausführende Tasks (Auftrag) → Loop-Task (Ergebnis lesen via Flag/Atomic) → HA-Entity (Veröffentlichung). Nie umgekehrt, nie blockierend quer.

### Zwei-Repo (Fähigkeit 2)

```
esphome-components/ (Arbeitskopie, gitignored im Eltern-Repo)
   ← Commits landen zuerst auf fix/hid-robustheit (Entwicklung)
   → git cherry-pick ausgewählter Commits → upstream/build-fixes, upstream/eaton-protocol
       (frisch von origin/main, unabhängig von fix/hid-robustheit)
   → gh pr create --repo bullshit/esphome-components (je Zweig einzeln)
   → fix/hid-robustheit bleibt unverändert bis nach Merge/Ablehnung
```

Richtung: Entwicklung fließt in den „Alles"-Zweig; die PR-Zweige sind ein **Extrakt daraus in Richtung Upstream**, keine Quelle, aus der zurückgemischt wird (das wäre erst der nächste Zyklus, nach einem Rebase von `fix/hid-robustheit` auf einen aktualisierten `main`).

### Agenten-Werkzeugkiste (Fähigkeit 3)

```
Gerät am Linux-Rechner  → tools/collect-hid-rdesc.sh <VID:PID> <out.hex>
                        → tools/parse-hid-rdesc.py <out.hex> --format tsv > <coverage>.tsv (Skelett)
                        → von Hand/Agent: Zeilen zuordnen (exportiert/offen/ausgelassen + Begründung)
                        → tests/hid_coverage.py --root <repo> --table <coverage>.tsv   (grün/rot gegen Code)
                        → bei "offen"-Zeilen ohne Ziel: protocol_<geraet>.cpp gegen protocol_factory.h registrieren
```

Richtung: einmalig vom Gerät weg (Deskriptor ist unveränderlich), danach rein werkzeuggestützt gegen den Quellcode, ohne erneuten Gerätezugriff — dieselbe Eigenschaft, die schon die Eaton-Erhebung nutzt (`tests/hid_coverage_test.sh` läuft geräte- und netzlos).

## Build-Reihenfolge — welche Abhängigkeiten sie erzwingen

1. **Fähigkeit 1 (Erholungsleiter entkoppeln) zuerst.** Sie ist Vorbedingung für das zentrale Active-Requirement „14 Tage Dauerbetrieb" — mit dem heutigen Stand ist Stufe 4 in Produktion unerreichbar, ein Aussetzer, den Stufe 1/2 nicht fangen, bliebe also unbehoben genau wie in den beiden dokumentierten Vorfällen. Diese Arbeit ist die einzige der drei, die das Produktivgerät berührt und muss vor Beginn des 14-Tage-Fensters landen (nicht während).
2. **Fähigkeit 2 (Zwei-Repo/PR-Extraktion) ist unabhängig vom Gerätezustand**, reine Git-Historienarbeit im Kind-Repo. Sinnvolle Reihenfolge: **nach** den Commits aus Fähigkeit 1 auf `fix/hid-robustheit` landen (sonst müssten die PR-Zweige nach weiteren Commits erneut geschnitten werden), aber **parallel** zum 14-Tage-Beobachtungsfenster möglich, da sie den laufenden Checkout nicht anfasst — solange `fix/hid-robustheit` selbst währenddessen nicht rebased wird.
3. **Fähigkeit 3 (Agenten-Werkzeugkiste) ist vollständig unabhängig** von 1 und 2 — sie berührt nur `tools/`, `tests/`, `docs/`, nie den USB-Stack oder die Git-Historie des Kind-Repos. Kann jederzeit parallel begonnen werden; die einzige weiche Abhängigkeit ist, dass `protocol_factory.{h,cpp}` als Erweiterungspunkt stabil bleibt — was in diesem Meilenstein ohnehin nicht angetastet wird.

Damit: **1 blockiert den Start der 14-Tage-Uhr; 2 und 3 blockieren nichts und blockieren sich nicht gegenseitig.**

## Anti-Patterns (spezifisch für diese Integration)

### Anti-Pattern: ein Schalter für zwei unabhängige Rettungsstufen

**Was passiert:** Ein einziges Bool (`usb_recovery_`) entscheidet über zwei Stufen mit völlig unterschiedlicher Erfolgsvoraussetzung — eine hardwareabhängige (Port-Zyklus, braucht schaltbares VBUS) und eine rein softwareseitige (Neustart, braucht nur NVS und `App.safe_reboot()`).
**Warum das schadet:** Sobald die hardwareabhängige Stufe durch Messung als untauglich erwiesen ist, reißt sie die andere, funktionierende Stufe mit in die Dauersperre — ohne dass das aus der Konfiguration ersichtlich wäre.
**Stattdessen:** Freigaben so granular wie die Voraussetzungen, die sie prüfen. Eine Stufe, deren Vorbedingung durch Messung endgültig widerlegt ist, gehört nicht mehr hinter denselben Schalter wie eine, die noch etwas leisten kann.

### Anti-Pattern: Eskalations-Ausloeser, die nur über einen selbst nie laufenden Vorgänger erreichbar sind

**Was passiert:** Drei von vier Ausloesern für Stufe 4 setzen voraus, dass Stufe 3 tatsächlich einen Anlauf gemacht hat. Läuft Stufe 3 nie (weil gesperrt oder weil ihre Vorbedingung fehlt), bleiben diese drei Ausloeser für immer tot, ohne dass das im Log oder an einer Entity sichtbar würde.
**Stattdessen:** Jede Stufe braucht mindestens einen Ausloeser, der ausschließlich vom Verhalten der **direkten** Vorstufe abhängt (hier: Stufe 2s eigene Erschöpfung), nicht vom Verhalten einer übersprungenen Zwischenstufe.

### Anti-Pattern: PR-Kandidaten aus einer gemischten Integrationsbasis heraus einreichen

**Was passiert:** `fix/platform-guards-and-socket-namespace` trägt heute Build-Fixes, das Eaton-Protokoll und mehrere unabhängige Bugfixes in derselben linearen Historie. Direkt daraus einen PR zu öffnen zwingt die Maintainer, Themen zu entwirren, die nichts miteinander zu tun haben.
**Stattdessen:** Integrationsbasis und PR-Quelle trennen — die Integrationsbasis bleibt bestehen und wird weiter gebraucht, aber PR-Zweige werden frisch und thematisch sauber direkt von `origin/main` geschnitten (Vorbild: `pr-31`).

## Integration Points

### Internal Boundaries

| Grenze | Kommunikation | Hinweise |
|--------|----------------|----------|
| Loop-Task ↔ `usb_client_task` | Atomics/Flags (`recovery_stage_`, Auftragsflaggen), nie blockierender Aufruf | Bereits korrekt umgesetzt für Stufe 2; dasselbe Muster gilt für den neuen `by_stage2_exhausted`-Ausloeser der Stufe 4 |
| Loop-Task ↔ `usb_lib_task` | Wie oben, betrifft nur den (dauerhaft inaktiven) Stufe-3-Code | Nicht anfassen — Code bleibt als Referenz für künftige Hardware stehen |
| `ups_hid` ↔ HA-Diagnose-Entities | Einseitig, nur Veröffentlichung, nie Rücklesen | Einziger Beobachtungskanal laut Constraint — jede neue Zustandsunterscheidung (z. B. „Stufe 4 jetzt unabhängig scharf") muss hier sichtbar werden, sonst ist sie im Fehlerfall verloren |
| `ups_hid` ↔ `protocol_factory` | Statische Selbstregistrierung zur Compile-Zeit, keine Laufzeit-Kopplung | Erweiterungspunkt für neue Geräte, unverändert nutzbar |
| Eltern-Repo ↔ Kind-Repo (`esphome-components/`) | Lokaler Dateisystem-Checkout, **kein** Git-Ref-Pin | Provenienz-Lücke — sollte für Rückverfolgbarkeit nach einem künftigen Rebase geschlossen werden |
| Kind-Repo ↔ Upstream (`bullshit/esphome-components`) | PRs aus schmalen, frisch geschnittenen Zweigen | Nie direkt aus der Integrationsbasis oder dem „Alles"-Zweig |
| `tools/`/`tests/` ↔ neues Geräteprotokoll | Über Fixture-Dateien und die Coverage-Tabelle, nicht über Code-Änderung an den Werkzeugen | Werkzeuge bleiben unverändert je neuem Gerät |

## Sources

- `esphome-components/components/ups_hid/ups_hid.h`, `ups_hid.cpp`, `transport_esp32.h`, `transport_esp32.cpp`, `constants_ups.h`, `protocol_factory.{h,cpp}`, `__init__.py` — direkte Codeinspektion, Stand Commit `90e972b` auf `fix/hid-robustheit`
- `docs/hid-robustheit.md` (779 Zeilen, Abschnitte 1–10, insbesondere §5 Stufe 3/4, §9 Upstream, §10 Umsetzungsstand)
- `docs/offene-punkte.md`
- Git-Historie und -Topologie von `esphome-components/` (`git log`, `git branch -a`, `git remote -v`, `git merge-base --is-ancestor`) — direkte Erhebung, keine Annahme
- `eaton-ellipse-eco.yaml` (`external_components`-Block), `build.sh`, `upload.sh`
- `tools/collect-hid-rdesc.sh`, `tools/parse-hid-rdesc.py`, `tests/hid_coverage.py`, `tests/hid_coverage_test.sh`
- `.planning/PROJECT.md`, `.planning/codebase/ARCHITECTURE.md` (Grundlage, nicht dupliziert)
- Espressif ESP-IDF USB-Host-Task-Architektur (`usb_lib_task`/`usb_client_task`-Trennung, Event-Pump-Pattern) — konsistent mit den in `docs/hid-robustheit.md` zitierten IDF-5.5.5-Quellstellen (`usbh.c`, `hcd_dwc.c`, `hub.c`), gegengeprüft über Context7 `/espressif/esp-idf`

---
*Architecture research for: ESP32-S3 USB-Host-HID-Bridge / ESPHome External Components (Eaton-USV-Fork)*
*Researched: 2026-08-23*
