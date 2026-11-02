---
status: investigating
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
  Noch uncommittet — **im Rahmen dieser Session committen.**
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

- hypothesis: H1+H2 (Fehlzuordnung + fehlende Validierung) als Ursache, H3 als fehlende zweite Verteidigungslinie
- test: Codepfad hid_get_report-Timeout/Abbruch in transport_esp32.cpp und read_hid_report/Status-Parsing nachvollziehen
- expecting: kein Abgleich von Report-ID/Länge; abgebrochener Transfer kann nachträglich in den Puffer der nächsten Anfrage schreiben
- next_action: gather initial evidence

## Evidence

## Eliminated

## Resolution

- root_cause:
- fix:
- verification:
- files_changed:
