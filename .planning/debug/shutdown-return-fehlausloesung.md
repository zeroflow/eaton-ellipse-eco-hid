---
status: resolved
trigger: |
  DATA_START
  shutdown_return Fehlausloesung am 2026-10-21 23:13:05 auf dem Produktivgeraet: ein einzelner
  Status-Report 0x01 kam mit 6 statt 4 Bytes (937 ms statt ~50 ms) und raw 0xE6 (=230, passt zu
  Report 0x03 Eingangsspannung, der immer 6 Bytes hat) zurueck, wurde als
  OnBatt+Overload+ShutdownImm+LB+ReplaceBattery dekodiert, und die Auto-Ausloesung schrieb sofort
  0x0A=90 s / 0x09=60 s -> Verbraucher ca. 2 min stromlos. Vorher (23:12:55) Timeout bei Report
  0x12, Zyklus per Zeitbudget abgebrochen. Folgezyklus 23:13:14 wieder normal raw 0x25.
  Anwender bestaetigt: Batterie war danach einwandfrei.
  DATA_END
created: 2026-11-02
updated: 2026-11-02
goal: find_and_fix
---

# Debug: shutdown_return-Fehlauslösung durch fehlzugeordneten HID-Report (2026-10-21)

## Symptome

- **Erwartet:** `shutdown_return (auto)` löst nur bei echtem Low-Battery auf Batterie aus.
  Ein einzelner unplausibler Lesezyklus darf keinen Power-Cycle der Verbraucher auslösen
  (Core Value: Produktivinfrastruktur, drei abhängige Verbraucher).
- **Tatsächlich:** Am 2026-10-21 um 23:13:05 hat die Auto-Auslösung nach **einem** Zyklus
  `0x0A=90 s` / `0x09=60 s` geschrieben (Readback bestätigt). Die USV hat ~23:14:05 den
  Ausgang abgeschaltet, der ESP bootete ~23:16:08 neu (`uptime=54` um 23:17:02). Verbraucher
  ~2 min stromlos. Netz war die ganze Zeit da.
- **Fehlermeldungen / Logzeilen** (Recorder-Zeit, Europe/Vienna):
  - 23:12:53.719 `HID GET_REPORT: type=0x03, id=0x12` → 23:12:55.306 `HID GET_REPORT timeout`
    (`esp32_usb:459`), `Feature Report 0x12 failed: ESP_ERR_TIMEOUT`, `Zeitbudget aufgebraucht`
    (`ups_hid:1989`), `Input Report 0x12 failed`, `Lesezyklus wegen Zeitbudget ... abgebrochen
    -- Pflichtreport 0x01 war gelesen, der Zyklus gilt als Erfolg` (`eaton_hid:420`),
    `ups_hid took a long time (2622 ms)`.
  - 23:13:02.819 `HID GET_REPORT: type=0x03, id=0x01, max_len=64` → 23:13:03.756
    `received 6 bytes` (sonst immer 4 Bytes in ~50 ms) → `Status: AC:No Charging:Yes
    Discharging:No OnBatt:Yes Overload:Yes BattStatus:"Charging - Shutdown Imminent - Replace
    Battery" ShutdownImm:Yes (raw: 0xE6)` (`eaton_hid:712`).
  - Gleicher Zyklus: Battery 100 %, Runtime 3000 s, Input voltage status good, Output 230 V,
    Load 8 %.
  - 23:13:05.098 `shutdown_return automatisch ausgeloest (auto): auf Batterie, LB, 0x09=-1,
    RunTimeToEmpty=3000 s` (`ups_hid:3373`), 23:13:05.129 `ups_hid:3089`, Readback ok
    (`ups_hid:3319`, `:3182`).
  - 23:13:14 nächster Zyklus wieder normal (`raw 0x25`, On Battery OFF, LB OFF).
- **Zeitlinie:** Einmalig im Dauermitschnitt 26.08.–02.11. (68 Tage). Firmware mit Phase-06-
  Auto-Auslösung lief seit ~17.09.
- **Reproduktion:** Nicht direkt. Bedingung: ein Report läuft in Timeout/Zeitbudget-Abbruch,
  die nächste GET_REPORT-Anfrage bekommt eine Antwort fremder Länge/fremden Inhalts.

## Statistik aus dem Mitschnitt (Fenster 23:07–23:22)

| Report | Länge | Anzahl |
|---|---|---|
| 0x01 | 4 Bytes | 72× (raw immer 0x25) |
| 0x01 | **6 Bytes** | **1× (raw 0xE6)** |
| 0x03 | 6 Bytes | 73× |
| 0x12 | 2 Bytes | 72× |

0xE6 = 230 = Eingangsspannung → Antwort hat die Form von Report 0x03, nicht 0x01.

## Beleg

- Rohausschnitt: `docs/hid-robustheit/ausfall-2026-10-21-fehlausloesung-mitschnitt.log.gz`
  (Recorder-Sitzungen 23:07:00–23:22:02, NUT-Passwort im Log bereits `<redacted>`).
  Committet in `481e69c` (äußeres Repo).
- Dauermitschnitt selbst wurde am 2026-11-02 gelöscht (13 GB); Ereignis-Zeitleiste liegt in
  `~/.local/state/eaton-ausfall/dauerlauf-2026-08-26-bis-11-02-zeitleiste.txt.gz`.

## Hypothesen (Ausgangslage)

1. **H1 Fehlzuordnung im Transport:** Eine verspätete Antwort eines abgebrochenen/getimeouteten
   Control-Transfers wird der nächsten Anfrage zugeordnet (`transport_esp32.cpp`,
   `hid_get_report`, Timeout-Pfad `esp32_usb:459`).
2. **H2 Fehlende Validierung im Protokoll:** `EatonProtocol::read_hid_report()`
   (`protocol_eaton.cpp:454`) prüft weder Länge noch Report-ID (Byte 0) der Antwort.
3. **H3 Auslöselogik ohne Entprellung/Plausibilität:** Auto-Auslösung (`shutdown_return.h`,
   `ups_hid.cpp` ~3089/3373) greift auf Einzelsample; T-06-30 (`!frisch || !countdown_bekannt`)
   hat den Fall nicht abgefangen. Widersprüche (AC:No bei guter Eingangsspannung, Overload bei
   8 % Last, 100 %/3000 s) werden nicht geprüft.

## Hinweise für den Fix

- Code liegt im separaten, gitignoreten Repo `esphome-components/` — Commits dort getrennt
  vom Planungsrepo halten (Konventionen: deutsche Commit-Messages `<type>: <beschreibung>`).
- Produktivgerät nicht flashen ohne Rückfrage beim Anwender (OTA, ein einziges Gerät).
- Defense in depth gewünscht: Antwortvalidierung (Länge/ID) **und** Entprellung der Auslösung
  (z. B. zwei aufeinanderfolgende Zyklen) **und** Plausibilitätsprüfung.

## Current Focus

- bug_class: Mandelbug auf Geräteseite (selten, nicht willentlich reproduzierbar) — die *Auswirkung* im
  Code ist aber ein Bohrbug: ein gegebener fremder Rahmen wird deterministisch angenommen und löst
  deterministisch aus. Reproduktion daher per Host-Test mit dem rekonstruierten Rahmen, nicht am Gerät.
  SBFL übersprungen (Mandelbug-Anteil, kein laufender Testfall, der den Rahmen erzeugt).
- known_pattern_candidate: keiner (kein knowledge-base.md, kein MemPalace)
- commits: esphome-components e5c01f2 (Code, Branch fix/hid-robustheit, nicht gepusht);
  äußeres Repo e15c3bb (Tests), 9c6347b (Doku). Kind-Repo sauber → upload.sh-Provenienz erfüllt.
- next_action: Anwender flasht per ./upload.sh (OTA) und prüft am Gerät (human-verify): nach dem
  Boot je Report eine Zeile „Laenge N Byte gelernt", KEINE Zeile „Antwort verworfen" und KEINE
  „unplausibel, nicht gewertet" im Normalbetrieb; Entities unverändert. Danach archive_session.

reasoning_checkpoint:
  hypothesis: >
    Die Fehlauslösung braucht drei gleichzeitige Bedingungen: (1) das Gerät beantwortet nach einem
    hängenden 0x12-Control-Transfer die 0x01-Anfrage einmalig mit einem fremden 6-Byte-Rahmen
    (Byte1=0xE6); (2) EatonProtocol::read_hid_report() reicht jeden nichtleeren Rahmen ungeprüft an
    parse_present_status_report() weiter, das nur size<4 ablehnt; (3) ShutdownReturnFlanke::bewerte()
    löst bei der ersten frischen Beobachtung „auf Batterie && LB" nach einer falschen aus, ohne
    Bestätigung und ohne Querprüfung gegen die übrigen Reports desselben Zyklus.
  confirming_evidence:
    - "Mitschnitt: 0x01 einmalig 6 statt 4 Byte (937 ms statt ~50 ms) direkt nach 0x12-Timeout; Folgereports desselben Zyklus normal"
    - "Längenstatistik über ~1.900 Zyklen in drei Mitschnitten: jede (Typ,ID) genau eine Länge, einzige Ausnahme dieser Rahmen"
    - "Code: read_hid_report() ohne ID-/Längenprüfung; bewerte() Regel 10 löst an der ersten wahren Beobachtung aus"
    - "Rahmeninhalt 0xE6 widerspricht sich selbst (Charging ohne ACPresent) und dem Zyklus (BelowRemainingCapacityLimit bei 100 % gegen Grenze 20 %, Overload bei 8 % Last)"
  falsification_test: >
    Host-Test spielt den rekonstruierten Rahmen ab: (a) HidAntwortPruefung nach 4-Byte-Lernphase
    muss den 6-Byte-0x01-Rahmen verwerfen, ein Rahmen mit Byte0 != 0x01 ebenso; (b) die Flanke mit
    Folge F, T(0xE6-Zeugen), F darf nie auslösen, weder über Entprellung noch über Plausibilität
    allein; (c) echte Folgen aus T3 (85 %/85 %, Runtime 2550 s, Charging=0) müssen weiter auslösen.
    Würde (c) blockiert oder (a)/(b) durchgelassen, ist der Fix falsch.
  fix_rationale: >
    Ursache (1) ist Geräteverhalten und im Host-Code nicht abstellbar — darum Verteidigung in der
    Tiefe gegen beide Code-Ursachen: Schicht 1 (Antwortvalidierung, strukturell, schützt ALLE
    Verbraucher inkl. NUT): Byte0 == angefragte Report-ID und Länge == die je (Typ,ID) gelernte
    Länge (modellunabhängig; Umlernen erst nach 3 gleichen Abweichungen in Folge). Ein verworfener
    Feature-Rahmen fällt NICHT auf den Input-Report zurück (verwirrtes Gerät, Input-Tabelle sonst mit
    Müll angelernt). Schicht 2 (Entprellung): Auslösung erst nach 2 aufeinanderfolgenden gültigen
    wahren Beobachtungen, auch im Boot-Fall. Schicht 3 (Plausibilität, semantisch, nur als Veto
    gegen eine WAHRE Bedingung): Charging-Bit ohne ACPresent; BelowRemainingCapacityLimit bei
    Ladung > Grenze + 5 %; Overload bei Last < 50 %. Unplausibel = Beobachtung zählt wie veraltet
    (weder wahr noch falsch) — ein Fehlveto verzögert höchstens, es schaltet nie scharf/unscharf.
  blind_spots: >
    Byte 0 des echten Rahmens ist unbekannt — ob die ID-Prüfung allein gegriffen hätte, ist offen;
    die Längenprüfung greift sicher. Ein Geräterahmen mit richtiger ID, richtiger Länge und
    plausiblem, aber falschem Inhalt würde Schicht 1 und 3 passieren — dann bleibt nur die
    Entprellung (zwei unabhängige Rahmen). NUT-Clients sehen einen solchen Rahmen weiterhin einen
    Zyklus lang. Andere Eaton-Modelle: Länge wird gelernt, nicht vorgegeben; Plausibilitätszeugen
    greifen nur, wo das Protokoll die Rohbits liefert (sonst Verhalten wie bisher). Die Entprellung
    verzögert eine echte Auslösung um ein Poll-Intervall (~10 s) — bei 60 s Shutdown Delay und
    Minuten Restlaufzeit an LB unkritisch.
  candidate_causes:
    - "environment/device: Eaton-Firmware liefert nach hängendem Control-Transfer einen fremden Rahmen (bestätigt, nicht behebbar)"
    - "code: fehlende Antwortvalidierung in EatonProtocol::read_hid_report() (bestätigt)"
    - "code: Auslöselogik auf Einzelbeobachtung ohne Entprellung/Plausibilität (bestätigt)"
    - "code (Host-Transport): verspätete Antwort im Puffer der Folgeanfrage (eliminiert, siehe Eliminated)"
    - "config: Budgetkürzung der Frist auf ~1,6 s lässt den 0x12-URB in der Pipe zurück (Bedingung für (1), aber gewollt — Watchdog-Schutz; nicht Ursache, sondern Auslösebedingung des Geräteverhaltens)"
    - "data: Report 0x03 als Quelle (eliminiert, Byte1 von 0x03 ist 0)"
  and_gate: >
    ja — der Ausfall verlangt (1) UND (2) UND (3). Jede der Code-Ursachen allein abgestellt hätte
    den Power-Cycle verhindert; deshalb werden beide abgestellt (plus Plausibilität als dritte
    Linie), Ursache (1) wird dokumentiert, nicht behoben.

## Evidence

- timestamp: 2026-11-02
  checked: Mitschnitt 23:12:53–23:13:05 (docs/hid-robustheit/ausfall-2026-10-21-fehlausloesung-mitschnitt.log.gz)
  found: 0x12 um 23:12:53.719 angefragt, Semaphor-Timeout 23:12:55.306 (Frist auf Budgetrest ~1,59 s
    gekürzt). Rest des Zyklus per Budget übersprungen, kein weiterer Submit. Nächster Submit 0x01 um
    23:13:02.819 → 6 Bytes nach 937 ms (sonst 4 Bytes in ~50 ms). Byte1=0xE6, Byte2≠0 (Overload),
    Byte3≠0 (ShutdownImm). Byte 0 wird nirgends geloggt. Derselbe Zyklus: 0x06=100 %/3000 s,
    0x03 „good" (Byte1=Byte2=0), 0x0E=230 V, 0x07=8 %, 0x09=-1 — alles normal.
  implication: Genau ein Rahmen ist fremd; die Folge-Reports sind wieder korrekt zugeordnet (keine
    dauerhafte Verschiebung um eins).

- timestamp: 2026-11-02
  checked: Report-Layout aus tests/fixtures/eaton-ellipse-eco.rdesc.hex (tools/parse-hid-rdesc.py)
  found: 0x01 = [01, Statusbits, Overload, ShutdownImm] = 4 Byte. 0x03 = [03, VTH, VTL, InvIF, OutSC,
    DCBU] = 6 Byte, normal Byte1=0. 0x06 = [06, 0x64, B8 0B 00 00] = 6 Byte. 0x12 = [12, E6] = 2 Byte.
    Kein deklarierter 6-Byte-Report (0x03, 0x06, 0x0C, 0x17) hat regulär 0xE6 in Byte 1.
  implication: Die Ausgangshypothese „Antwort hat die Form von Report 0x03" trägt nicht (0x03 hat
    Byte1=VoltageTooHigh=0). 0xE6 ist der Wert des abgebrochenen 0x12 (bzw. 0x0E). Der Rahmen ist
    ein fremder/vermischter Rahmen, z. B. vereinbar mit [12 E6 | B8 0B 00 00] (0x12-Nutzlast über
    einem 0x06-großen Puffer) — beweisbar ist das ohne Byte 0 nicht.

- timestamp: 2026-11-02
  checked: ESP-IDF 5.5.5 (.esphome-cache/idf/frameworks/5.5.5/components/usb): usb_types_stack.h:175,
    usbh.c:1526-1556, hcd_dwc.c:2381-2406; transport_esp32.cpp:325-476 (hid_get_report)
  found: usb_transfer_t.timeout_ms ist „currently not supported yet" — ein per Semaphor aufgegebener
    URB bleibt in der EP0-Warteschlange, bis das Gerät antwortet; Folge-URBs reihen sich dahinter
    (FIFO je Pipe). Jeder Transfer hat einen eigenen Heap-Puffer und eigenen Kontext/Semaphor
    (ControlTransferCtx mit Refcount). actual_num_bytes = num_bytes - rem_len der Datenphase *dieses*
    URB.
  implication: Host-seitig kann eine verspätete 0x12-Antwort nicht im Puffer der 0x01-Anfrage
    landen. Die 6 Bytes hat das Gerät in der Datenphase der 0x01-Anfrage selbst geschickt. Die 937 ms
    passen dazu, dass der 0x12-URB bis ~23:13:03.7 vorne in der Pipe hing.

- timestamp: 2026-11-02
  checked: protocol_eaton.cpp:454-500 (read_hid_report), :633-720 (parse_present_status_report)
  found: read_hid_report() übernimmt jede Antwort mit buffer_len > 0 ungeprüft (weder Byte 0 ==
    report_id noch Länge). parse_present_status_report() prüft nur size < 4 — 6 Bytes passieren.
    0xE6 → ACPresent=0 (→ input_voltage=NAN → is_on_battery()=true), BelowRemainingCapacityLimit=1
    und ShutdownImminent=1 (→ low_battery_flag=true → is_low()=true), Charging=1, NeedReplacement=1.
  implication: H2 bestätigt. Beide Auslösebedingungen stammen aus genau diesem einen Rahmen.

- timestamp: 2026-11-02
  checked: ups_hid.cpp:3326-3392 (evaluate_shutdown_return_trigger_), shutdown_return.h:135-217
    (ShutdownReturnFlanke::bewerte)
  found: Die Flanke löst bei der ersten frischen Beobachtung „auf Batterie && LB" nach einer
    falschen aus (Regel 10), ohne Bestätigung durch einen zweiten Zyklus und ohne
    Querprüfung. Im Zyklus 23:12:55 war 0x09 nicht gelesen (Budgetabbruch vor 0x09) →
    countdown_bekannt=false → übersprungen; Referenz blieb FALSCH aus 23:12:45. 23:13:05: 0x09=-1
    gelesen → steigende Flanke → AUTO. Die Sperre T-06-30 (!frisch || !countdown_bekannt) greift
    nicht, weil der Zyklus formal frisch und 0x09 gelesen war.
  implication: H3 bestätigt.

- timestamp: 2026-11-02
  checked: Antwortlängen je (Typ, ID) über alle drei eingecheckten Mitschnitte (2026-08-25,
    2026-09-02, 2026-10-21), ~1.900 Lesezyklen
  found: Jede (Typ, ID) hat genau eine Länge (0x01=4, 0x03=6, 0x06=6, 0x07=2, 0x08=2, 0x09=5,
    0x0A=5, 0x0D=4, 0x0E=2, 0x10=7, 0x12=2, 0x13=3, 0x14=2, 0x1F=2, 0x22=2), deckungsgleich mit dem
    Deskriptor. Einzige Abweichung im gesamten Material: der eine 6-Byte-0x01-Rahmen.
  implication: Eine gelernte Länge je (Typ, ID) hätte genau diesen Rahmen verworfen und sonst
    keinen. Modellunabhängig (keine fest verdrahtete Ellipse-Tabelle).

- timestamp: 2026-11-02
  checked: Byte 0 == Report-ID auf diesem Gerät (docs/nut-variablen-abgleich.md:145 „[0E:E6]";
    0x08 ist 2 Byte und liefert data[1]=20 % korrekt)
  found: Das Gerät stellt die Report-ID als Byte 0 voran; alle Parser setzen das bereits voraus.
  implication: Eine ID-Prüfung verschärft nur eine schon getroffene Annahme, sie führt keine neue ein.

- timestamp: 2026-11-02
  checked: Gerätetests T3 (docs/shutdown-return-geraetetests.md:510-540): echte Auslösungen
  found: Auf Batterie meldet der NUT-Status „OB" ohne „CHRG" (Charging-Bit 0 im Batteriebetrieb).
    Echte Auslösungen bei RunTimeToEmpty 2700 s bzw. 2550 s und Ladung 85 % = charge_low 85 %.
  implication: (a) „Charging && !ACPresent" ist ein physikalisch unmöglicher Rahmen (Ladegerät
    braucht Netz) und am Gerät belegt — taugt als Plausibilitätszeuge. (b) Eine Restlaufzeit-
    Schwelle als Plausibilität würde echte Auslösungen blockieren — ausgeschlossen.
    (c) BelowRemainingCapacityLimit ist per HID-PDC-Definition RemainingCapacity <
    RemainingCapacityLimit; am Gerät bei 85/85 gesetzt. Gesetzt bei 100 % gegen Grenze 20 % ist ein
    Widerspruch innerhalb desselben Zyklus.

- timestamp: 2026-11-02
  checked: Log-Text „Input voltage status: good" (protocol_eaton.cpp:745)
  found: Report 0x03 ist laut Deskriptor UPS.BatterySystem.Charger.PresentStatus.VoltageTooHigh/
    TooLow — Ladegerät-Spannung, nicht Netzeingang. Die Logzeile ist irreführend beschriftet.
  implication: „AC:No bei guter Eingangsspannung" ist KEIN tauglicher Widerspruchszeuge; 0x03 sagt
    nichts über das Netz.

- timestamp: 2026-11-02
  checked: ups_hid.cpp:254-300 (update()), :1440 (STAGE1_TRIGGER_INTERVALS=3)
  found: Ein gescheiterter Lesezyklus lässt die letzten guten Daten stehen (read_ups_data() übernimmt
    nur bei Erfolg) und zählt read_failures_ hoch; Erholungsstufe 1 erst nach 3 Intervallen ohne
    Erfolg.
  implication: Einen fremden 0x01-Rahmen zu verwerfen kostet höchstens einen Zyklus, eskaliert nicht.
    Zusätzlich: read_hid_report() versucht nach einem verworfenen Feature-Rahmen den Input-Report —
    ein sauberer zweiter Rahmen rettet den Zyklus.

## Eliminated

- hypothesis: H1 in der Form „Host-Transport ordnet eine verspätete Antwort dem Puffer der nächsten
    Anfrage zu" (Speicher-/Zuordnungsfehler in transport_esp32.cpp)
  evidence: Je URB eigener Puffer und Kontext, IDF arbeitet die EP0-Pipe streng der Reihe nach ab,
    Byte-Anzahl stammt aus der Datenphase des 0x01-URB. Der fremde Inhalt kam vom Gerät. Der
    Mechanismus „hängender Transfer → nächste Antwort fremd" bleibt als Geräteverhalten bestehen
    (siehe Evidence), ist aber nicht im Host-Code behebbar.
  timestamp: 2026-11-02

## Resolution

root_cause: >
  Ursachenmenge (AND-Gate ja, alle drei mussten zusammentreffen):
  (1) Gerät (Umgebung, nicht behebbar): nach einem hängenden GET_REPORT 0x12 (Semaphor-Frist auf
  Budgetrest ~1,6 s gekürzt, URB bleibt in der EP0-Pipe, IDF 5.5.5 kennt kein Transfer-Timeout)
  beantwortete die USV die nächste Anfrage nach 0x01 einmalig mit einem fremden 6-Byte-Rahmen
  (Byte1=0xE6). Der Host hat nichts falsch zugeordnet.
  (2) Code: EatonProtocol::read_hid_report() übernahm jeden nichtleeren Rahmen ungeprüft (weder
  Byte0 == Report-ID noch Länge); parse_present_status_report() lehnte nur size<4 ab.
  (3) Code: ShutdownReturnFlanke::bewerte() löste an der ersten frischen Beobachtung „auf Batterie
  && LB" nach einer falschen aus — ohne Bestätigung durch einen zweiten Zyklus und ohne Querprüfung
  gegen die übrigen Reports desselben Zyklus (Charging ohne ACPresent, BelowRemainingCapacityLimit
  bei 100 % gegen Grenze 20 %, Overload bei 8 % Last).

fix: >
  Drei unabhängige Schichten gegen (2) und (3); (1) wird erkannt, nicht abgestellt.
  Schicht 1 Antwortprüfung (neu hid_antwort.h, verdrahtet in EatonProtocol::read_hid_report() über
  antwort_annehmen_()): Byte0 muss die angefragte Report-ID sein, Länge muss die je (Typ, ID)
  gelernte sein (Umlernen erst nach 3 gleichen Abweichungen in Folge). Verworfene Rahmen werden mit
  vollem Hexdump geloggt; ein verworfener Feature-Rahmen fällt nicht auf den Input-Report zurück.
  Schicht 2 Entprellung (shutdown_return.h, Regel 3a/9a): Auslösung erst nach BESTAETIGUNGEN=2
  aufeinanderfolgenden gültigen wahren Beobachtungen, auch im Boot-Fall; laufender Countdown sperrt
  weiterhin sofort (Abbruch bleibt Abbruch).
  Schicht 3 Plausibilität (shutdown_return_widerspruch(), Regel 3): Veto nur gegen eine wahre
  Bedingung, gewertet wie eine veraltete Beobachtung. Zeugen: Charging ohne ACPresent;
  BelowRemainingCapacityLimit bei Ladung > Grenze + 5 Punkte; Overload bei Last < 50 %. Rohbits dafür
  neu in PowerData::present_status (nur Eaton füllt sie, andere Protokolle unverändert).

verification:
  target_test: { result: pass, test: "tests/shutdown_return_host_test.sh#V1 (vor dem Fix ROT, danach grün), V2, V3; tests/hid_antwort_host_test.sh#A2" }
  oracle_type: specified (Sollfolge aus dem Mitschnitt und aus T3) + derived (HID-PDC-Definition BelowRemainingCapacityLimit, HID 1.11 Report-ID in Byte 0)
  boundary_neighbors: "P3 LB-Spielraum 25/26 gegen 20; P4 Overload 49/50 %; A3 Umlernen beim 2./3. Abweichler; A11 Report-ID 0xFF"
  mutation_check:
    result: pass
    reason_if_skipped: "Stryker nicht anwendbar (C++); ersetzt durch 15 manuelle Mutanten an den Fix-Stellen + 6 Verdrahtungsmutanten"
    mutant_killed: "15/15 Logik (M1-M10 shutdown_return.h, A1-A5 hid_antwort.h), 6/6 Verdrahtung (W1-W6 gegen tests/hid_antwort_verdrahtung_test.sh)"
  no_op_deletion: { result: pass, deletion_justified_by_rca: n/a, note: "rein additiv, keine Zweige entfernt" }
  adjacent_tests:
    result: pass
    suites_run: [shutdown_return_host_test.sh (85), hid_antwort_host_test.sh (36), hid_antwort_verdrahtung_test.sh (6), shutdown_return_test.sh, shutdown_return_deskriptor_test.sh, static_init_no_logging_test.sh, hid_coverage_test.sh, hid_coverage_selftest.sh, gegenprobe_0x22_test.sh, nut_fsd_test.sh, nut_*_test.sh, entity_inventar_test.sh, ausfall_mitschnitt_test.sh, provenienz_test.sh, parse_hid_rdesc_test.sh]
    preexisting_failures: "diagnose_entities_test.sh (Prüfung 7, Stufe 3) und recovery_entkopplung_test.sh (Guard UPS_HID_ENABLE_PORT_POWER_CYCLE) — schlagen identisch auch OHNE den Fix fehl (git stash gegengeprüft), nicht im Vorflug, unabhängig von dieser Session"
  revert_and_reconfirm:
    result: pass
    bug_returned_on_revert: true
    fixed_on_reapply: true
    note: "Wiedergabe 23:12:45 F / 23:12:55 0x09 unbekannt / 23:13:05 fremder Rahmen T / 23:13:14 F nur mit Vor-Fix-API: gegen HEAD-shutdown_return.h -> auto um 23:13:05 (FEHLAUSLOESUNG), gegen den Fix -> keine Auslösung"
  firmware_compile: { result: pass, command: "./build.sh compile eaton-ellipse-eco.yaml", note: "ESPHome 2026.8.0, RAM 22.2 %, Flash 12.6 %; keine neue Warnung auf geänderten Zeilen (git blame gegengeprüft)" }
  on_device: { result: pass, note: "Fix läuft seit 2026-11-03 auf dem Gerät. Mitschnitt bis 2026-12-23: Längen gelernt, 0 Auslösungen, 0-mal unplausibel, 3 fremde Rahmen auf 0x01 verworfen (2026-11-12 04:44:33 [09:FF:01:25:00:00], 2026-11-14 20:28:13 [03:00:01:25:00:00], 2026-11-29 10:42:11 [10:01:25:00:00])" }
  guardrail_verdict: accepted

files_changed:
  - esphome-components/components/ups_hid/hid_antwort.h (neu)
  - esphome-components/components/ups_hid/protocol_eaton.h
  - esphome-components/components/ups_hid/protocol_eaton.cpp
  - esphome-components/components/ups_hid/data_power.h
  - esphome-components/components/ups_hid/shutdown_return.h
  - esphome-components/components/ups_hid/ups_hid.cpp
  - esphome-components/components/ups_hid/README.md
  - tests/shutdown_return_host_test.cpp
  - tests/hid_antwort_host_test.cpp (neu)
  - tests/hid_antwort_host_test.sh (neu)
  - tests/hid_antwort_verdrahtung_test.sh (neu)
  - tests/shutdown_return_vorflug.sh
  - docs/shutdown-return.md
