# Phase 1: Erholungsleiter entkoppeln und beobachtbar machen - Context

**Gathered:** 2026-08-23
**Status:** Ready for planning

<domain>
## Phase Boundary

Diese Phase macht den bereits gebauten Robustheits-Stand produktiv wirksam und
beobachtbar. Sie baut keine neue Sicherheitsmaschinerie — sie schaltet die
vorhandene frei, ergänzt den einen fehlenden Auslöser und legt die Spur, die ein
Aussetzer hinterlassen muss, damit die spätere Beobachtungsfrist überhaupt etwas
belegen kann.

**Drei Stränge, 15 Anforderungen:**

1. **Erholungsleiter entkoppeln (RECOV-01..05)** — Stufe 4 (`safe_reboot()`) wird
   produktiv erreichbar, ohne dass die hardwarebedingt untaugliche Stufe 3 dafür
   scharf geschaltet werden muss; Stufe 4 bekommt einen eigenen Auslöser aus der
   erschöpften Stufe 2.
2. **Beobachtbarkeit (DIAG-01..07)** — je Stufe ein Fehlerzähler, letzter
   Fehlergrund als Enum, Zeitpunkt des letzten erfolgreichen Reads, Reset-Grund,
   Heap und Schleifenlaufzeit; alle mit korrekter HA-Klassifizierung, damit die
   Langzeitstatistik greift. Dazu die dokumentierte Grenze der Aussagekraft.
3. **Provenienz (PROV-01..03)** — Build, Upload-Nachweis und HA-Entity tragen
   dieselbe Komponenten-SHA, damit der spätere 14-Tage-Nachweis eindeutig einem
   Codestand gehört.

**Berührte Repos:** Kind-Repo `esphome-components/` (Zweig `fix/hid-robustheit`,
C++) und Eltern-Repo (`eaton-ellipse-eco.yaml`, `build.sh`, `upload.sh`, `docs/`).
Beide werden gleichrangig geplant und getrennt committet.

**Ausdrücklich nicht in dieser Phase:** kein Anfassen des Geräts (das ist Phase 2,
ein einziger Gerätedurchgang), kein Deckungsabgleich, keine Upstream-PRs, keine
Auswertung der Beobachtungsfrist.

</domain>

<decisions>
## Implementation Decisions

### Stufe 3 stilllegen (RECOV-03)

- **D-01:** Der Code der Stufe 3 (Root-Port stromlos schalten) bleibt im Repo,
  wird aber hinter einen **Compile-Zeit-Guard** gelegt und per Default gar nicht
  gebaut. Kein YAML-Schlüssel darf sie scharf schalten können.
  *Begründung:* RECOV-03 verlangt „kann nicht versehentlich scharf geschaltet
  werden" — ein Laufzeit-Schalter mit Default `false` erfüllt das nur dem
  Buchstaben nach, ein nicht gebauter Pfad hart. Löschen wurde verworfen: auf
  Hardware mit schaltbarem Root-Port ist die Stufe sinnvoll, und Phase 3 gibt
  Teile dieses Codes an Upstream zurück.
  — **Reversibility:** reversible — der Guard ist eine Präprozessor-Bedingung,
  das Wiedereinschalten kostet eine Zeile.

- **D-02:** `usb_recovery_` gated heute an genau zwei Stellen
  (`ups_hid.cpp:625` Stufe 3, `ups_hid.cpp:922` Stufe 4). Die Entkopplung trennt
  diese beiden Bedingungen; der YAML-Schlüssel `usb_recovery` in
  `eaton-ellipse-eco.yaml` verliert seine Doppelbedeutung und ist entsprechend
  neu zu benennen bzw. zu ersetzen.
  — **Reversibility:** costly — der Schlüsselname steht in der produktiven YAML
  und in `dump_config()`; eine spätere Umbenennung bricht bestehende Konfigurationen.

- **D-03:** In `dump_config()` und in der Doku wird ausgewiesen, dass Stufe 3 auf
  dieser Hardware hardwarebedingt untauglich ist (Messung M1: VBUS konstant
  4,8 V) — nicht „deaktiviert", sondern „nicht baubar, weil wirkungslos".

### Auslöser und Tempo der Stufe 4 (RECOV-01, RECOV-02, RECOV-05)

- **D-04:** **Neuer Auslöser `by_stage2_exhausted`:** Ist Stufe 2 (Gerät schließen
  und neu öffnen) erschöpft — 2 Anläufe je `RECOVERY_POLICY[REOPEN_DEVICE]` —,
  darf Stufe 4 **sofort** anlaufen. Das sind rund 3–4 Minuten ohne Lesezyklus
  statt der heutigen 30.
  *Begründung:* Core Value — ein Aussetzer darf passieren, ein Hänger bis zum
  Neustart nicht. 20 s Neustart wiegen leichter als 26 Minuten blinde
  USV-Überwachung für HA, pfSense und Proxmox. Die Neustartschleife verhindert
  das bereits gebaute `RebootBudget` im NVS (2 je Ausfall, 3 je 24 h), nicht eine
  lange Wartefrist.
  — **Reversibility:** reversible — der Auslöser ist eine zusätzliche Bedingung in
  `maybe_start_reboot()`.

- **D-05:** Der bestehende 30-Minuten-Zeitauslöser (`by_age`) **bleibt daneben
  bestehen**. Er fängt den Fall ab, in dem Stufe 2 gar nicht erst anläuft.

- **D-06:** Die drei heute an Stufe 3 gekoppelten Auslöser (`by_stage3`,
  `by_stuck`, `by_stage3_done`) verlieren mit dem Compile-Zeit-Guard ihre
  Grundlage. Sie sind zusammen mit dem Guard stillzulegen, nicht stehenzulassen —
  ein Auslöser, der auf ein nie laufendes Ereignis wartet, ist toter Code, der wie
  eine geltende Regel aussieht.

- **D-07:** **Neustart-Sperre nur bei Low-Battery, nicht bei reinem
  Batteriebetrieb.** Der heutige Code (`maybe_start_reboot()`, Sperre 1) bleibt
  inhaltlich, wie er ist.
  *Begründung:* Bei einem mehrstündigen Netzausfall ist die Bridge am wichtigsten.
  Eine Sperre auf „läuft auf Batterie" hieße, dass sich die Bridge genau im
  teuersten Moment nicht mehr selbst heilt. Die LB-Sperre bleibt hart, weil dort
  ein laufender Shutdown betroffen wäre.
  — **⚠ Abweichung von REQUIREMENTS.md:** RECOV-05 ist heute formuliert als
  „unterbleibt, solange die USV auf Batterie läuft **oder** Low-Battery meldet".
  Diese Entscheidung setzt die schwächere Sperre. **Diese CONTEXT.md ist
  maßgeblich**; der Wortlaut von RECOV-05 ist beim Phasenübergang entsprechend zu
  korrigieren.

- **D-08:** Die Alterprüfung bleibt maßgeblich statt des blanken Statuswerts —
  `ups_data_` hält nach einem Abriss die letzten guten Werte weiter, und ein LB
  daraus zu lesen hieße, auf einem Zustand zu sperren, den es womöglich seit
  Stunden nicht mehr gibt. Diese Logik steht bereits im Code und wird nicht
  angefasst.

### Diagnose-Entities (DIAG-01..07)

- **D-09:** **Reset-Grund, freier Heap, Fragmentierung und Schleifenlaufzeit
  kommen über ESPHomes eingebaute `debug:`-Komponente** als reines YAML, nicht
  über eigenen C++-Code im Kind-Repo.
  *Begründung:* Deckt DIAG-04 und DIAG-05 vollständig ab, ohne eine Zeile in dem
  Repo zu ändern, das später an Upstream geht. `esp_reset_reason()` unterscheidet
  `ESP_RST_TASK_WDT` (Panik) von `ESP_RST_SW` (eigener `safe_reboot()`) — genau
  die von DIAG-04 verlangte Unterscheidung.
  — **Reversibility:** reversible — ein YAML-Block.

- **D-10:** **Fehlerzähler je Erholungsstufe (DIAG-01) speisen sich aus dem
  vorhandenen `RecoveryState::total_attempts`**, nicht aus `attempts`.
  *Begründung:* `attempts` wird nach einem erfolgreichen Read zurückgesetzt und
  ist mit `state_class: total_increasing` unbrauchbar; `total_attempts` steigt
  monoton über die Laufzeit. Ein Zähler je Stufe (1, 2, 4) — Stufe 3 entfällt mit
  dem Compile-Zeit-Guard.

- **D-11:** **Letzter Fehlergrund (DIAG-02) als `text_sensor` mit kurzem, stabilem
  Enum**, gespeist aus den Gründen, die `abandon_recovery_stage()` heute schon als
  Freitext führt. Der Freitext wandert in ein Enum; die ausführliche
  Beweissicherung bleibt im bestehenden `last_recovery`-Sensor.

- **D-12:** DIAG-03 (Zeitpunkt des letzten erfolgreichen Reads) ist über den
  bestehenden `seconds_since_last_read` faktisch vorhanden. Die Anforderung
  verlangt `device_class: timestamp`, damit HA die Lücke selbst ableitet — zu
  prüfen ist, ob der vorhandene Sekundenzähler ergänzt oder ersetzt wird. Die
  bestehende Entity darf nicht ersatzlos verschwinden: ihre Rampe im Ausfall ist
  die dokumentierte Ablesehilfe.
  — **Reversibility:** costly — eine entfernte Entity reißt eine Lücke in die
  HA-Historie, die sich nachträglich nicht schließen lässt.

- **D-13:** Alle neuen Entities tragen `entity_category: diagnostic` und die
  passende `state_class`/`device_class` (DIAG-06). Ohne `state_class` läuft die
  HA-Langzeitstatistik nicht — das ist der Punkt, an dem der ganze
  Beobachtbarkeitsstrang steht oder fällt.

- **D-14:** DIAG-07 (Grenzen der Aussagekraft) wird als Abschnitt in
  `docs/hid-robustheit.md` abgelegt, nicht als neues Dokument. Inhalt: welche
  Reset-Ursachen `esp_reset_reason()` auf dem ESP32-S3 nicht zuverlässig
  unterscheidet, und dass ein stiller Bootloader-Rollback als normaler Boot
  erscheint.

### Provenienz (PROV-01..03)

- **D-15:** **Kette:** `build.sh` ermittelt die SHA per
  `git -C esphome-components rev-parse` und gibt sie als Substitution in den
  Build → `upload.sh` vergleicht sie nach dem Flashen neben dem bestehenden
  `build_time_str`-Vergleich gegen das Boot-Banner → ein `text_sensor` zeigt sie
  in HA. Eine Abweichung ist ein Fehler mit eigenem Exitcode, kein Hinweis.

- **D-16:** **Schmutziger Checkout: bauen ja, flashen nein.** Uncommittete
  Änderungen in `esphome-components/` hängen der SHA ein `-dirty` an; `build.sh`
  läuft durch, `upload.sh` verweigert den Flash.
  *Begründung:* Während der Entwicklung nicht im Weg, schützt aber genau das, was
  zählt — kein produktives Nachweisgerät auf einem Codestand, den es in keiner
  Historie gibt.
  — **Reversibility:** reversible — eine Prüfung in `upload.sh`.

- **D-17:** `upload.sh` behält seine bestehende Exitcode-Systematik (0 Erfolg,
  1 stiller Rollback, 2 Aufruffehler, 3 Bauen/Upload gescheitert, 4
  unentschieden). Neue Fehlerfälle bekommen eigene Codes, statt bestehende
  umzudeuten.

### Claude's Discretion

Der Nutzer hat vier Entscheidungen getroffen und den Rest ausdrücklich delegiert
(„entscheide du. strikt notwendig?"). Frei entschieden werden dürfen:

- Genaue Entity-Namen, IDs und Anzeigenamen
- Ob der Compile-Zeit-Guard über ein ESPHome-Config-Flag oder ein reines
  `#define` realisiert wird
- Zuschnitt und Reihenfolge der Pläne innerhalb der Phase
- Ob die Enum-Werte für DIAG-02 in `constants_ups.h` oder in einem eigenen Header
  liegen
- Wie die Substitution die SHA konkret in die Firmware trägt (Substitution,
  Build-Flag oder generierte Header-Datei)

**Leitlinie für alle Ermessensentscheidungen:** Was im Kind-Repo landet, wird
später zu einem Upstream-PR (Phase 3, bzw. v2 für die Robustheit). Was ohne
Verlust im Eltern-Repo als YAML lösbar ist, gehört dorthin.

</decisions>

<canonical_refs>
## Canonical References

**Downstream agents MUST read these before planning or implementing.**

### Projektweite Festlegungen
- `.planning/PROJECT.md` — Core Value, Constraints, Key Decisions; insbesondere
  „Erholungsstufe 3 bleibt dauerhaft aus" und „Der Schalter für Stufe 3 und
  Stufe 4 wird entkoppelt"
- `.planning/REQUIREMENTS.md` — RECOV-01..05, DIAG-01..07, PROV-01..03.
  **Achtung:** RECOV-05 weicht von D-07 ab, siehe dort
- `.planning/ROADMAP.md` § „Phase 1" — Erfolgskriterien 1 bis 5
- `.planning/STATE.md` — offene Blocker A0/A1/A2 und die Auflage, dass
  `fix/hid-robustheit` nicht rebased werden darf

### Erholungsleiter und USB-Robustheit
- `docs/hid-robustheit.md` — Herleitung der Erholungsstufen; § 5 Abfolge der
  Stufen, § 7 Messinstrumente (Grundlage der bestehenden Diagnose-Entities),
  § 8 Messungen M1–M8, § 10.6 offenes Zeitbudget. Ziel für DIAG-07
- `docs/hid-robustheit/adjudikation.md` — Entscheidung zwischen den
  Robustheits-Berichten
- `docs/hid-robustheit/pruefung-v1-watchdog.md` — Watchdog-Interaktion, relevant
  für die Schleifenlaufzeit-Entity
- `docs/hid-robustheit/pruefung-v3-portpower.md` — Prüfung des Port-Zyklus,
  Grundlage für die Stilllegung der Stufe 3
- `docs/superpowers/plans/2026-08-23-hid-robustheit-umsetzung.md` — Umsetzungsstand
  der Stufen im Kind-Repo
- `docs/offene-punkte.md` — Messungen M1–M3 und offene Gerätepunkte

### Bestehender Code (Kind-Repo, Zweig `fix/hid-robustheit`)
- `esphome-components/components/ups_hid/ups_hid.h` Z. 66–160 — `RecoveryStage`,
  `RecoveryPolicy`, `RecoveryState`, `RebootBudget`; Z. 188 `set_usb_recovery()`
  samt der Begründung, warum Stufe 3 und 4 heute gekoppelt sind
- `esphome-components/components/ups_hid/ups_hid.cpp:625` — Gate der Stufe 3
- `esphome-components/components/ups_hid/ups_hid.cpp:918-1000` —
  `maybe_start_reboot()` mit allen vier Auslösern und der LB-Sperre
- `esphome-components/components/ups_hid/ups_hid.cpp:318` —
  `abandon_recovery_stage()`, Quelle der Fehlergründe für DIAG-02
- `esphome-components/components/ups_hid/sensor.py` Z. 150–195 — bestehende
  Diagnose-Sensortypen und das Vorgaben-/Validator-Muster
- `esphome-components/components/ups_hid/text_sensor.py` — `usb_state`,
  `last_recovery`
- `esphome-components/components/ups_hid/binary_sensor.py` —
  `usb_recovery_given_up`

### Eltern-Repo
- `eaton-ellipse-eco.yaml` Z. 60–86 (`ups_hid:`-Block mit `usb_recovery: false`),
  Z. 181–235 (Diagnose-Sensoren), Z. 288–312 (Diagnose-Text-Sensoren)
- `build.sh` — Docker-Wrapper, Einhängepunkt für die SHA-Ermittlung
- `upload.sh` — bestehender `build_time_str`-Nachweis und Exitcode-Systematik
- `.planning/codebase/CONCERNS.md` — bekannte Robustheitsbefunde
- `.planning/research/SUMMARY.md` — Empfehlung `debug:`-Komponente,
  `esp_reset_reason()`, Pitfalls A0/A1/A2/A4

</canonical_refs>

<code_context>
## Existing Code Insights

### Reusable Assets

- **`RecoveryState::total_attempts`** (`ups_hid.h`) — steigt monoton über die
  Laufzeit und wird nie gelöscht. Fertige Quelle für die Fehlerzähler je Stufe
  (DIAG-01); es braucht nur die Sensor-Verdrahtung.
- **`RebootBudget` im NVS** (`ups_hid.h`, `REBOOT_BUDGET_MAGIC`) — trägt
  `consecutive`, `window_count`, `total`, `given_up` und ein 128-Zeichen-Feld
  `reason` als Beweissicherung. Überlebt den Neustart. Die Ratenbegrenzung aus
  RECOV-05 ist damit bereits gebaut.
- **`abandon_recovery_stage(stage, grund)`** (`ups_hid.cpp:318`) — einziger
  Ausgang für gescheiterte Stufen, bereits mit Grund-Zeichenkette. Der natürliche
  Ort, an dem das Enum für DIAG-02 gesetzt wird.
- **Bestehende Diagnose-Entities** — `seconds_since_last_read`, `usb_devices`,
  `free_heap_internal`, `usb_recovery_cycles`, `usb_recovery_reboots`,
  `usb_state`, `last_recovery`, `usb_recovery_given_up`. Das Muster
  (`entity_category: diagnostic`, `state_class`) ist etabliert und wird
  fortgeschrieben, nicht neu erfunden.
- **`upload.sh`-Rollback-Nachweis** — der `build_time_str`-Vergleich gegen das
  Boot-Banner ist die fertige Vorlage für den SHA-Vergleich; dieselbe Mechanik,
  ein zweites Feld.
- **Validator-Muster in `sensor.py`/`binary_sensor.py`** — `_TYPE_DEFAULT_KEYS`
  plus `validate_type_defaults()` schickt jede Vorgabe durch denselben Validator,
  den auch das Schema benutzt. Neue Typen müssen diesem Muster folgen, sonst
  bricht der Build (ESPHome hat die Laufzeit-Setter entfernt).

### Established Patterns

- **Getrennte Buchführung je Stufe** — `recovery_[RECOVERY_STAGE_COUNT]` statt
  eines gemeinsamen Zählers. Der Sammelzähler war ein bereits behobener Fehler;
  neue Zähler dürfen ihn nicht wieder einführen.
- **Zwei-Repo-Trennung** — Code im gitignoreten `esphome-components/`,
  Konfiguration und Werkzeuge im Eltern-Repo. Commits gehen getrennt, Commit-Text
  auf Deutsch mit `<type>: <beschreibung>`.
- **Kein Logging in statischer Initialisierung** — von
  `tests/static_init_no_logging_test.sh` erzwungen.
- **Deutsche Kommentare mit Begründung** — der bestehende Code begründet jede
  nicht offensichtliche Entscheidung ausführlich im Kommentar. Neuer Code hält
  dieses Niveau; insbesondere die Kommentare an `set_usb_recovery()` und
  `maybe_start_reboot()`, die die heutige Koppelung begründen, müssen mit der
  Entkopplung mitgezogen werden — sonst steht dort eine Begründung für einen
  Zustand, den es nicht mehr gibt.

### Integration Points

- `ups_hid.cpp:625` und `ups_hid.cpp:922` — die genau zwei Stellen, an denen
  `usb_recovery_` heute wirkt. Die Entkopplung ist ein eng begrenzter Eingriff.
- `ups_hid.cpp:918-1000` (`maybe_start_reboot()`) — Einhängepunkt für
  `by_stage2_exhausted` und Ort der LB-Sperre.
- `eaton-ellipse-eco.yaml` `ups_hid:`-Block — Ort des alten `usb_recovery`-
  Schlüssels und seines ausführlichen Kommentars, der mit umzuschreiben ist.
- `build.sh` vor dem `docker run` — Ort der SHA-Ermittlung; die Substitution muss
  in den Container hineinreichen.
- `upload.sh` nach dem Banner-Vergleich — Ort des SHA-Vergleichs.

### Vorsicht

- **`external_components: type: local`** pinnt keinen Git-Ref. Genau deshalb
  existiert der Provenienz-Strang; er ist kein Beiwerk, sondern die Bedingung
  dafür, dass der spätere Nachweis überhaupt etwas belegt.
- **Watchdog 5 s, `PANIC=y`** bei einem `protocol_timeout` von 15 s je Report.
  Jeder neue Code im Loop-Task muss das Zeitbudget respektieren, das
  `c00859b`/`90e972b` eingeführt haben.

</code_context>

<specifics>
## Specific Ideas

- **Tempo vor Zurückhaltung.** Der Nutzer hat bei der Stufe-4-Frage die
  aggressivste angebotene Variante gewählt und bei der Batteriesperre die
  schwächere. Beide Male dieselbe Linie: die Bridge soll sich lieber einmal zu
  oft neu starten als einmal zu lange hängen. Bei künftigen Zweifelsfragen in
  dieser Phase gilt diese Linie als Vorgabe.
- **Härte an der Stelle, wo der Nachweis entsteht.** Bei der Provenienz dagegen
  die strengere Variante: der Flash auf das produktive Gerät wird verweigert,
  wenn der Codestand nicht eindeutig ist. Entwicklungsbequemlichkeit ja,
  Nachweisweichheit nein.
- **Knappe Führung erwünscht.** Der Nutzer hat die erste, breite Fragerunde
  abgebrochen und nach dem strikt Notwendigen gefragt. Downstream-Agenten sollen
  entscheiden, wo eine vertretbare Voreinstellung existiert, und nur dort
  nachfragen, wo ein Fehlgriff das produktive Gerät oder den Nachweis kostet.

</specifics>

<deferred>
## Deferred Ideas

- **Blocker A1 (USB-Host-Client-API-Audit) und A2 (`ASSERTION_LEVEL` klären,
  `get_string_descriptor()`-Zwilling-Bug fixen)** — `.planning/STATE.md` führt
  beide als „vor dem Rollout" zu erledigen, aber **keine Phase der Roadmap hat
  sie als Anforderung**. Phase 1 ist die einzige reine Code-Phase vor dem
  Gerätedurchgang; Phase 2 ist ein Gerätetermin, keine Code-Phase. Damit fallen
  A1/A2 derzeit zwischen die Phasen.
  *Bedeutung:* Ein `abort()` aus einer USB-Stack-Assertion reißt an der
  Erholungsleiter vorbei — die Leiter, die diese Phase gerade freischaltet, wäre
  in genau dem Fall wirkungslos.
  **Zu entscheiden vor Phase 2:** als Anforderung in Phase 1 nachtragen (via
  `/gsd-phase`), als eigene Zwischenphase einschieben, oder bewusst als
  Restrisiko akzeptieren. Nicht in dieser Phase eigenmächtig mitgemacht — das
  wäre Scope-Erweiterung an einer Phasengrenze, die die Roadmap gezogen hat.

- **Wortlaut von RECOV-05 korrigieren** — die Anforderung verlangt eine Sperre
  auch bei reinem Batteriebetrieb, D-07 setzt bewusst nur die LB-Sperre. Beim
  Phasenübergang in `.planning/REQUIREMENTS.md` nachziehen.

- **DIAG-08 (Crash-Schnappschuss in RTC-noinit-Speicher)** — bereits als v2
  zurückgestellt (`.planning/REQUIREMENTS.md`, `.planning/STATE.md`). Bleibt
  draußen; die `debug:`-Komponente deckt den Reset-Grund ohne ihn ab.

- **PR-07 (Erholungsleiter als Upstream-PR)** — v2, Vorbedingung ist SOAK-03.

- **A0 (HA-Recorder-Aufbewahrung auf ≥14 Tage)** — gehört zu Phase 2 (SOAK-01)
  und wird dort vor dem Ausrufen von Tag 0 erledigt.

- **Stufe 3 auf anderer Hardware** — der Compile-Zeit-Guard erhält den Pfad
  bewusst. Für ein Board mit schaltbarem Root-Port wäre er wieder einschaltbar;
  in diesem Meilenstein passiert damit nichts.

</deferred>

---

*Phase: 1-Erholungsleiter entkoppeln und beobachtbar machen*
*Context gathered: 2026-08-23*
